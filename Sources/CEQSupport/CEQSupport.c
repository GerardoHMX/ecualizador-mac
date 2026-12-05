#include "CEQSupport.h"

#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

// ---------------------------------------------------------------------------
// Ring buffer SPSC (estéreo intercalado)
// ---------------------------------------------------------------------------

#define RING_FRAMES 65536u  // potencia de 2 (~1.3 s a 48 kHz)
#define RING_MASK (RING_FRAMES - 1u)

typedef struct {
    float data[RING_FRAMES * 2];
    _Atomic uint64_t w;
    _Atomic uint64_t r;
} eq_ring;

static void ring_write(eq_ring *rb, const float *l, const float *r, uint32_t n) {
    uint64_t w = atomic_load_explicit(&rb->w, memory_order_relaxed);
    uint64_t rd = atomic_load_explicit(&rb->r, memory_order_acquire);
    uint64_t space = RING_FRAMES - (w - rd);
    if (n > space) n = (uint32_t)space;  // el lector va atrasado: se descarta
    for (uint32_t i = 0; i < n; i++) {
        uint64_t idx = ((w + i) & RING_MASK) * 2;
        rb->data[idx] = l[i];
        rb->data[idx + 1] = r[i];
    }
    atomic_store_explicit(&rb->w, w + n, memory_order_release);
}

static uint32_t ring_read(eq_ring *rb, float *dst, uint32_t maxFrames) {
    uint64_t r = atomic_load_explicit(&rb->r, memory_order_relaxed);
    uint64_t w = atomic_load_explicit(&rb->w, memory_order_acquire);
    uint64_t avail = w - r;
    if (avail > maxFrames) {
        r = w - maxFrames;
        avail = maxFrames;
    }
    for (uint64_t i = 0; i < avail; i++) {
        uint64_t idx = ((r + i) & RING_MASK) * 2;
        dst[i * 2] = rb->data[idx];
        dst[i * 2 + 1] = rb->data[idx + 1];
    }
    atomic_store_explicit(&rb->r, r + avail, memory_order_release);
    return (uint32_t)avail;
}

// ---------------------------------------------------------------------------
// Kernel DSP
// ---------------------------------------------------------------------------

struct eq_kernel {
    _Atomic uint32_t seq;  // seqlock
    eq_params shared;
    eq_params local;
    double z[EQ_MAX_FILTERS][2][2];  // estado DF2T por filtro / canal
    _Atomic uint32_t agBits;
    _Atomic uint32_t limBits;
    float agCur;
    float limGain;
    float inL[EQ_MAX_FRAMES], inR[EQ_MAX_FRAMES];
    float outL[EQ_MAX_FRAMES], outR[EQ_MAX_FRAMES];
    eq_ring pre, post;
};

static inline uint32_t f2u(float f) { union { float f; uint32_t u; } x; x.f = f; return x.u; }
static inline float u2f(uint32_t u) { union { float f; uint32_t u; } x; x.u = u; return x.f; }

eq_kernel *eq_kernel_create(void) {
    eq_kernel *k = calloc(1, sizeof(eq_kernel));
    if (!k) return NULL;
    k->local.preamp = 1.0f;
    k->local.ceiling = 1.0f;
    k->shared = k->local;
    k->agCur = 1.0f;
    k->limGain = 1.0f;
    atomic_store(&k->agBits, f2u(1.0f));
    atomic_store(&k->limBits, f2u(1.0f));
    return k;
}

void eq_kernel_destroy(eq_kernel *k) { free(k); }

void eq_kernel_set_params(eq_kernel *k, const eq_params *p) {
    uint32_t s = atomic_load_explicit(&k->seq, memory_order_relaxed);
    atomic_store_explicit(&k->seq, s + 1, memory_order_relaxed);
    atomic_thread_fence(memory_order_release);
    memcpy(&k->shared, p, sizeof(eq_params));
    atomic_store_explicit(&k->seq, s + 2, memory_order_release);
}

void eq_kernel_set_autogain(eq_kernel *k, float linear) {
    atomic_store_explicit(&k->agBits, f2u(linear), memory_order_relaxed);
}

float eq_kernel_limiter_gain(eq_kernel *k) {
    return u2f(atomic_load_explicit(&k->limBits, memory_order_relaxed));
}

static void pull_params(eq_kernel *k) {
    uint32_t s1 = atomic_load_explicit(&k->seq, memory_order_acquire);
    if (s1 & 1u) return;  // escritura en curso: conservar los anteriores
    eq_params tmp;
    memcpy(&tmp, &k->shared, sizeof(tmp));
    atomic_thread_fence(memory_order_acquire);
    uint32_t s2 = atomic_load_explicit(&k->seq, memory_order_relaxed);
    if (s1 != s2) return;
    if (tmp.count < 0) tmp.count = 0;
    if (tmp.count > EQ_MAX_FILTERS) tmp.count = EQ_MAX_FILTERS;
    k->local = tmp;
}

static uint32_t buffer_frames(const AudioBuffer *b) {
    uint32_t ch = b->mNumberChannels ? b->mNumberChannels : 1;
    return b->mDataByteSize / (uint32_t)(sizeof(float) * ch);
}

void eq_kernel_process(eq_kernel *k, const AudioBufferList *input, AudioBufferList *output) {
    if (!output || output->mNumberBuffers == 0) return;

    // Frames del bloque según la salida.
    uint32_t frames = buffer_frames(&output->mBuffers[0]);
    if (frames > EQ_MAX_FRAMES) frames = EQ_MAX_FRAMES;

    // --- Entrada: el tap va en los últimos buffers del agregado ---
    memset(k->inL, 0, frames * sizeof(float));
    memset(k->inR, 0, frames * sizeof(float));
    if (input && input->mNumberBuffers > 0) {
        uint32_t nb = input->mNumberBuffers;
        const AudioBuffer *last = &input->mBuffers[nb - 1];
        if (last->mData && last->mNumberChannels >= 2) {
            uint32_t ch = last->mNumberChannels;
            uint32_t n = buffer_frames(last);
            if (n > frames) n = frames;
            const float *src = (const float *)last->mData;
            for (uint32_t i = 0; i < n; i++) {
                k->inL[i] = src[i * ch];
                k->inR[i] = src[i * ch + 1];
            }
        } else if (last->mData && nb >= 2 && input->mBuffers[nb - 2].mData &&
                   input->mBuffers[nb - 2].mNumberChannels == 1) {
            const AudioBuffer *lb = &input->mBuffers[nb - 2];
            uint32_t n = buffer_frames(last);
            uint32_t n2 = buffer_frames(lb);
            if (n2 < n) n = n2;
            if (n > frames) n = frames;
            memcpy(k->inL, lb->mData, n * sizeof(float));
            memcpy(k->inR, last->mData, n * sizeof(float));
        } else if (last->mData) {
            uint32_t n = buffer_frames(last);
            if (n > frames) n = frames;
            memcpy(k->inL, last->mData, n * sizeof(float));
            memcpy(k->inR, last->mData, n * sizeof(float));
        }
    }

    pull_params(k);
    const eq_params *p = &k->local;
    const float agTarget = u2f(atomic_load_explicit(&k->agBits, memory_order_relaxed));

    ring_write(&k->pre, k->inL, k->inR, frames);

    if (p->bypass) {
        memcpy(k->outL, k->inL, frames * sizeof(float));
        memcpy(k->outR, k->inR, frames * sizeof(float));
    } else {
        const float pre = p->preamp;
        const int nf = p->count;
        float ag = k->agCur;
        float lim = k->limGain;
        const float ceil = p->ceiling > 0.0f ? p->ceiling : 1.0f;
        for (uint32_t i = 0; i < frames; i++) {
            double l = (double)k->inL[i] * pre;
            double r = (double)k->inR[i] * pre;
            for (int f = 0; f < nf; f++) {
                const eq_coef *c = &p->coef[f];
                double *zl = k->z[f][0];
                double *zr = k->z[f][1];
                double yl = c->b0 * l + zl[0];
                zl[0] = c->b1 * l - c->a1 * yl + zl[1];
                zl[1] = c->b2 * l - c->a2 * yl;
                l = yl;
                double yr = c->b0 * r + zr[0];
                zr[0] = c->b1 * r - c->a1 * yr + zr[1];
                zr[1] = c->b2 * r - c->a2 * yr;
                r = yr;
            }
            ag += (agTarget - ag) * 0.0004f;  // ~50 ms
            l *= ag;
            r *= ag;
            if (p->limiter) {
                double pk = fabs(l) > fabs(r) ? fabs(l) : fabs(r);
                float gt = pk > ceil ? (float)(ceil / pk) : 1.0f;
                if (gt < lim) lim = gt;                    // ataque instantáneo
                else lim += (gt - lim) * 0.0003f;          // liberación ~70 ms
                l *= lim;
                r *= lim;
            } else {
                lim = 1.0f;
            }
            k->outL[i] = (float)l;
            k->outR[i] = (float)r;
        }
        k->agCur = ag;
        k->limGain = lim;
        atomic_store_explicit(&k->limBits, f2u(lim), memory_order_relaxed);

        // Higiene numérica: desnormales / NaN.
        for (int f = 0; f < nf; f++) {
            for (int c = 0; c < 2; c++) {
                for (int s = 0; s < 2; s++) {
                    double v = k->z[f][c][s];
                    if (!isfinite(v) || fabs(v) < 1e-25) k->z[f][c][s] = 0.0;
                }
            }
        }
        for (uint32_t i = 0; i < frames; i++) {
            if (!isfinite(k->outL[i])) k->outL[i] = 0.0f;
            if (!isfinite(k->outR[i])) k->outR[i] = 0.0f;
        }
    }

    ring_write(&k->post, k->outL, k->outR, frames);

    // --- Salida: limpiar todo y escribir canales 1-2 ---
    for (uint32_t b = 0; b < output->mNumberBuffers; b++) {
        if (output->mBuffers[b].mData) memset(output->mBuffers[b].mData, 0, output->mBuffers[b].mDataByteSize);
    }
    AudioBuffer *o0 = &output->mBuffers[0];
    if (!o0->mData) return;
    if (o0->mNumberChannels >= 2) {
        uint32_t ch = o0->mNumberChannels;
        float *dst = (float *)o0->mData;
        uint32_t n = buffer_frames(o0);
        if (n > frames) n = frames;
        for (uint32_t i = 0; i < n; i++) {
            dst[i * ch] = k->outL[i];
            dst[i * ch + 1] = k->outR[i];
        }
    } else {
        uint32_t n = buffer_frames(o0);
        if (n > frames) n = frames;
        if (output->mNumberBuffers >= 2 && output->mBuffers[1].mData) {
            memcpy(o0->mData, k->outL, n * sizeof(float));
            uint32_t n1 = buffer_frames(&output->mBuffers[1]);
            if (n1 > frames) n1 = frames;
            memcpy(output->mBuffers[1].mData, k->outR, n1 * sizeof(float));
        } else {
            float *dst = (float *)o0->mData;
            for (uint32_t i = 0; i < n; i++) dst[i] = 0.5f * (k->outL[i] + k->outR[i]);
        }
    }
}

uint32_t eq_kernel_read_pre(eq_kernel *k, float *dst, uint32_t maxFrames) { return ring_read(&k->pre, dst, maxFrames); }
uint32_t eq_kernel_read_post(eq_kernel *k, float *dst, uint32_t maxFrames) { return ring_read(&k->post, dst, maxFrames); }

// ---------------------------------------------------------------------------
// Medidor BS.1770: ponderación K + true peak (sobremuestreo 4x)
// ---------------------------------------------------------------------------

#define TP_TAPS 48
#define TP_PHASES 4
#define TP_HIST (TP_TAPS / TP_PHASES)

struct eq_meter {
    double pb[3], pa[3], rb[3], ra[3];
    double s1[2][2], s2[2][2];
    float hist[2][TP_HIST];
    float h[TP_TAPS];
};

eq_meter *eq_meter_create(double fs) {
    eq_meter *m = calloc(1, sizeof(eq_meter));
    if (!m) return NULL;
    // Coeficientes K (libebur128), válidos para cualquier frecuencia de muestreo.
    double f0 = 1681.974450955533, G = 3.999843853973347, Q = 0.7071752369554196;
    double K = tan(M_PI * f0 / fs);
    double Vh = pow(10.0, G / 20.0);
    double Vb = pow(Vh, 0.4996667741545416);
    double a0 = 1.0 + K / Q + K * K;
    m->pb[0] = (Vh + Vb * K / Q + K * K) / a0;
    m->pb[1] = 2.0 * (K * K - Vh) / a0;
    m->pb[2] = (Vh - Vb * K / Q + K * K) / a0;
    m->pa[0] = 1.0;
    m->pa[1] = 2.0 * (K * K - 1.0) / a0;
    m->pa[2] = (1.0 - K / Q + K * K) / a0;
    f0 = 38.13547087602444;
    Q = 0.5003270373238773;
    K = tan(M_PI * f0 / fs);
    m->rb[0] = 1.0; m->rb[1] = -2.0; m->rb[2] = 1.0;
    m->ra[0] = 1.0;
    m->ra[1] = 2.0 * (K * K - 1.0) / (1.0 + K / Q + K * K);
    m->ra[2] = (1.0 - K / Q + K * K) / (1.0 + K / Q + K * K);

    // FIR de interpolación (sinc con ventana Blackman).
    double total = 0.0;
    for (int n = 0; n < TP_TAPS; n++) {
        double t = (n - (TP_TAPS - 1) / 2.0) / TP_PHASES;
        double sinc = fabs(t) < 1e-9 ? 1.0 : sin(M_PI * t) / (M_PI * t);
        double w = 0.42 - 0.5 * cos(2 * M_PI * n / (TP_TAPS - 1)) + 0.08 * cos(4 * M_PI * n / (TP_TAPS - 1));
        m->h[n] = (float)(sinc * w);
        total += m->h[n];
    }
    for (int n = 0; n < TP_TAPS; n++) m->h[n] = (float)(m->h[n] * TP_PHASES / total);
    return m;
}

void eq_meter_destroy(eq_meter *m) { free(m); }

static inline double df2t(const double *b, const double *a, double *z, double x) {
    double y = b[0] * x + z[0];
    z[0] = b[1] * x - a[1] * y + z[1];
    z[1] = b[2] * x - a[2] * y;
    return y;
}

void eq_meter_process(eq_meter *m, const float *x, uint32_t frames, eq_meter_result *acc) {
    double kSum = 0.0, sum = 0.0;
    float pkL = acc->peakL, pkR = acc->peakR, tp = acc->truePeak;
    for (uint32_t i = 0; i < frames; i++) {
        for (int c = 0; c < 2; c++) {
            float v = x[i * 2 + c];
            if (!isfinite(v)) v = 0.0f;
            double y = df2t(m->pb, m->pa, m->s1[c], v);
            y = df2t(m->rb, m->ra, m->s2[c], y);
            kSum += y * y;
            sum += (double)v * v;
            float a = fabsf(v);
            if (c == 0) { if (a > pkL) pkL = a; } else { if (a > pkR) pkR = a; }

            float *hst = m->hist[c];
            memmove(hst + 1, hst, (TP_HIST - 1) * sizeof(float));
            hst[0] = v;
            for (int p = 0; p < TP_PHASES; p++) {
                float s = 0.0f;
                for (int t = 0; t < TP_HIST; t++) s += m->h[t * TP_PHASES + p] * hst[t];
                float as = fabsf(s);
                if (as > tp) tp = as;
            }
        }
    }
    for (int c = 0; c < 2; c++)
        for (int s = 0; s < 2; s++) {
            if (!isfinite(m->s1[c][s])) m->s1[c][s] = 0;
            if (!isfinite(m->s2[c][s])) m->s2[c][s] = 0;
        }
    acc->kSum += kSum;
    acc->sum += sum;
    acc->peakL = pkL;
    acc->peakR = pkR;
    acc->truePeak = tp;
}
