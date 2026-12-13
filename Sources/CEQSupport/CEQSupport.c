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
// Bloques de efectos (tamaños fijos: nada de memoria dinámica en el hilo de audio)
// ---------------------------------------------------------------------------

#define RV_COMBS 8
#define RV_ALLP 4
#define RV_COMB_MAX 16384u
#define RV_AP_MAX 8192u
#define DL_FRAMES 32768u            // potencia de 2 (~170 ms a 192 kHz)
#define DL_MASK (DL_FRAMES - 1u)
#define ITD_FRAMES 256u
#define ITD_MASK (ITD_FRAMES - 1u)

// Afinación de Freeverb (muestras a 44.1 kHz).
static const int kCombTune[RV_COMBS] = {1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617};
static const int kApTune[RV_ALLP] = {556, 441, 341, 225};
#define RV_SPREAD 23

// Reflexiones tempranas: tiempos (ms) y ganancias; los impares cruzan de canal.
#define SP_TAPS 6
static const float kSpTapMs[SP_TAPS] = {7.3f, 11.9f, 17.1f, 23.7f, 31.3f, 41.9f};
static const float kSpTapG[SP_TAPS] = {0.50f, 0.42f, 0.36f, 0.30f, 0.24f, 0.20f};
#define RV_TAPS 8
static const float kRvTapMs[RV_TAPS] = {4.1f, 7.9f, 12.7f, 17.3f, 23.9f, 31.1f, 38.3f, 47.9f};
static const float kRvTapG[RV_TAPS] = {0.62f, 0.55f, 0.48f, 0.42f, 0.36f, 0.30f, 0.25f, 0.20f};

typedef struct { float buf[RV_COMB_MAX]; uint32_t len, idx; float store; } rv_comb;
typedef struct { float buf[RV_AP_MAX]; uint32_t len, idx; } rv_ap;
typedef struct { float l[DL_FRAMES], r[DL_FRAMES]; uint32_t w; } st_delay;

static inline float undenorm(float v) { return fabsf(v) < 1e-20f ? 0.0f : v; }

static inline float comb_tick(rv_comb *c, float in, float fb, float damp) {
    float out = c->buf[c->idx];
    c->store = undenorm(out * (1.0f - damp) + c->store * damp);
    c->buf[c->idx] = undenorm(in + c->store * fb);
    if (++c->idx >= c->len) c->idx = 0;
    return out;
}

static inline float ap_tick(rv_ap *a, float in) {
    float b = a->buf[a->idx];
    a->buf[a->idx] = undenorm(in + b * 0.5f);
    if (++a->idx >= a->len) a->idx = 0;
    return b - in;
}

static inline void dl_write(st_delay *d, float l, float r) {
    d->w = (d->w + 1u) & DL_MASK;
    d->l[d->w] = l;
    d->r[d->w] = r;
}

static inline uint32_t dl_index(const st_delay *d, float samples) {
    uint32_t n = samples < 0 ? 0u : (uint32_t)samples;
    if (n > DL_FRAMES - 1u) n = DL_FRAMES - 1u;
    return (d->w - n) & DL_MASK;
}

static inline double bq_tick(const eq_coef *c, double *z, double x) {
    double y = c->b0 * x + z[0];
    z[0] = c->b1 * x - c->a1 * y + z[1];
    z[1] = c->b2 * x - c->a2 * y;
    return y;
}

static inline double fo_tick(float b0, float b1, float a1, double *z, double x) {
    double y = b0 * x + *z;
    *z = b1 * x - a1 * y;
    return y;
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

    float volCur;
    float balLCur, balRCur;          // ganancias de balance suavizadas
    float boostLim;                  // limitador de seguridad del volumen > 100 %
    float tapCur[EQ_MAX_TAPS];       // ganancias por captura, suavizadas

    // Mejoras
    double enZ[4][2][2];
    double dlgZ[2];
    float compEnv;                   // envolvente del detector (dB)

    // Audio espacial
    float itdL[ITD_FRAMES], itdR[ITD_FRAMES];
    uint32_t itdW;
    double hsZ[4];
    double spZ[3][2][2];
    st_delay spEr;

    // Entorno acústico
    rv_comb comb[2][RV_COMBS];
    rv_ap ap[2][RV_ALLP];
    st_delay rvPre;
    double rvFs;
    float rvScaleCur;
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
    k->local.volume = 1.0f;
    k->local.eqEnabled = 1;
    k->shared = k->local;
    k->volCur = 1.0f;
    k->balLCur = 1.0f;
    k->balRCur = 1.0f;
    k->boostLim = 1.0f;
    for (int t = 0; t < EQ_MAX_TAPS; t++) k->tapCur[t] = 1.0f;
    k->compEnv = -120.0f;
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
    if (tmp.tapCount < 0) tmp.tapCount = 0;
    if (tmp.tapCount > EQ_MAX_TAPS) tmp.tapCount = EQ_MAX_TAPS;
    k->local = tmp;
}

/// Ajusta las longitudes de la reverberación a la frecuencia de muestreo y al tamaño de sala.
static void reverb_tune(eq_kernel *k, double fs, float scale) {
    if (fs <= 0) fs = 48000;
    if (scale < 0.3f) scale = 0.3f;
    if (scale > 2.0f) scale = 2.0f;
    if (fs == k->rvFs && scale == k->rvScaleCur) return;
    double f = fs / 44100.0 * scale;
    for (int c = 0; c < 2; c++) {
        for (int i = 0; i < RV_COMBS; i++) {
            uint32_t len = (uint32_t)((kCombTune[i] + (c ? RV_SPREAD : 0)) * f);
            if (len < 16) len = 16;
            if (len > RV_COMB_MAX) len = RV_COMB_MAX;
            k->comb[c][i].len = len;
            if (k->comb[c][i].idx >= len) k->comb[c][i].idx = 0;
        }
        for (int i = 0; i < RV_ALLP; i++) {
            uint32_t len = (uint32_t)((kApTune[i] + (c ? RV_SPREAD : 0)) * f);
            if (len < 8) len = 8;
            if (len > RV_AP_MAX) len = RV_AP_MAX;
            k->ap[c][i].len = len;
            if (k->ap[c][i].idx >= len) k->ap[c][i].idx = 0;
        }
    }
    k->rvFs = fs;
    k->rvScaleCur = scale;
}

/// Mejoras: graves / claridad (estéreo), diálogos (canal medio) y compresor.
static inline void enhance_tick(eq_kernel *k, const eq_params *p, double *l, double *r) {
    int n = p->enCount > 4 ? 4 : p->enCount;
    for (int f = 0; f < n; f++) {
        *l = bq_tick(&p->enCoef[f], k->enZ[f][0], *l);
        *r = bq_tick(&p->enCoef[f], k->enZ[f][1], *r);
    }
    if (p->dialog) {
        double m = 0.5 * (*l + *r), sd = 0.5 * (*l - *r) * p->dialogSide;
        m = bq_tick(&p->dialogCoef, k->dlgZ, m);
        *l = m + sd;
        *r = m - sd;
    }
    if (p->comp) {
        double pk = fabs(*l) > fabs(*r) ? fabs(*l) : fabs(*r);
        float db = pk > 1e-6 ? (float)(20.0 * log10(pk)) : -120.0f;
        // ataque ~5 ms, liberación ~200 ms (a 48 kHz)
        float coef = db > k->compEnv ? 0.004f : 0.0001f;
        k->compEnv += (db - k->compEnv) * coef;
        float over = k->compEnv - p->compThresh;
        float gr = over > 0 ? -over * (1.0f - 1.0f / p->compRatio) : 0.0f;
        double g = pow(10.0, (gr + p->compMakeup) / 20.0);
        *l *= g;
        *r *= g;
    }
}

/// Virtualización binaural: dos altavoces virtuales a ±azimut, con elevación y distancia.
static inline void spatial_tick(eq_kernel *k, const eq_params *p, double *l, double *r) {
    k->itdW = (k->itdW + 1u) & ITD_MASK;
    k->itdL[k->itdW] = (float)*l;
    k->itdR[k->itdW] = (float)*r;
    float d = p->spItd < 0 ? 0 : (p->spItd > ITD_FRAMES - 2 ? ITD_FRAMES - 2 : p->spItd);
    uint32_t i0 = (uint32_t)d;
    float fr = d - (float)i0;
    uint32_t a = (k->itdW - i0) & ITD_MASK, b = (k->itdW - i0 - 1u) & ITD_MASK;
    double dl = k->itdL[a] * (1.0f - fr) + k->itdL[b] * fr;
    double dr = k->itdR[a] * (1.0f - fr) + k->itdR[b] * fr;

    double eL = fo_tick(p->spIpsiB0, p->spIpsiB1, p->spIpsiA1, &k->hsZ[0], *l)
              + fo_tick(p->spContraB0, p->spContraB1, p->spContraA1, &k->hsZ[1], dr);
    double eR = fo_tick(p->spIpsiB0, p->spIpsiB1, p->spIpsiA1, &k->hsZ[2], *r)
              + fo_tick(p->spContraB0, p->spContraB1, p->spContraA1, &k->hsZ[3], dl);
    for (int f = 0; f < 3; f++) {
        eL = bq_tick(&p->spCoef[f], k->spZ[f][0], eL);
        eR = bq_tick(&p->spCoef[f], k->spZ[f][1], eR);
    }
    eL *= p->spGain;
    eR *= p->spGain;

    double erL = 0, erR = 0;
    for (int t = 0; t < SP_TAPS; t++) {
        uint32_t ix = dl_index(&k->spEr, kSpTapMs[t] * p->spErScale);
        float g = kSpTapG[t];
        if (t & 1) { erL += g * k->spEr.r[ix]; erR += g * k->spEr.l[ix]; }
        else { erL += g * k->spEr.l[ix]; erR += g * k->spEr.r[ix]; }
    }
    dl_write(&k->spEr, (float)eL, (float)eR);
    *l = eL + p->spEarly * erL;
    *r = eR + p->spEarly * erR;
}

/// Entorno acústico: ancho M/S + reflexiones tempranas + reverberación (Freeverb).
static inline void surround_tick(eq_kernel *k, const eq_params *p, double *l, double *r) {
    double m = 0.5 * (*l + *r), sd = 0.5 * (*l - *r) * p->stWidth;
    double dL = m + sd, dR = m - sd;

    dl_write(&k->rvPre, (float)*l, (float)*r);
    uint32_t pi = dl_index(&k->rvPre, p->rvPredelay);
    float inL = k->rvPre.l[pi], inR = k->rvPre.r[pi];

    float erL = 0, erR = 0;
    float msScale = (float)(k->rvFs / 1000.0) * k->rvScaleCur;
    for (int t = 0; t < RV_TAPS; t++) {
        uint32_t ix = dl_index(&k->rvPre, p->rvPredelay + kRvTapMs[t] * msScale);
        float g = kRvTapG[t];
        if (t & 1) { erL += g * k->rvPre.r[ix]; erR += g * k->rvPre.l[ix]; }
        else { erL += g * k->rvPre.l[ix]; erR += g * k->rvPre.r[ix]; }
    }

    float in = (inL + inR) * 0.015f;
    float wl = 0, wr = 0;
    for (int i = 0; i < RV_COMBS; i++) {
        wl += comb_tick(&k->comb[0][i], in, p->rvFeedback, p->rvDamp);
        wr += comb_tick(&k->comb[1][i], in, p->rvFeedback, p->rvDamp);
    }
    for (int i = 0; i < RV_ALLP; i++) {
        wl = ap_tick(&k->ap[0][i], wl);
        wr = ap_tick(&k->ap[1][i], wr);
    }
    float w1 = p->rvWet * (p->rvWidth * 0.5f + 0.5f);
    float w2 = p->rvWet * ((1.0f - p->rvWidth) * 0.5f);
    *l = dL * p->rvDry + wl * w1 + wr * w2 + erL * p->rvEarly;
    *r = dR * p->rvDry + wr * w1 + wl * w2 + erR * p->rvEarly;
}

static void clean_state(double *z, int n) {
    for (int i = 0; i < n; i++)
        if (!isfinite(z[i]) || fabs(z[i]) < 1e-25) z[i] = 0.0;
}

static uint32_t buffer_frames(const AudioBuffer *b) {
    uint32_t ch = b->mNumberChannels ? b->mNumberChannels : 1;
    return b->mDataByteSize / (uint32_t)(sizeof(float) * ch);
}

/// Suma una captura (intercalada estéreo o mono) a la entrada, con su ganancia suavizada (~10 ms).
static void mix_tap(eq_kernel *k, const AudioBuffer *b, uint32_t frames, float target, float *cur) {
    float g = *cur;
    if (!b->mData) { *cur = target; return; }
    uint32_t ch = b->mNumberChannels ? b->mNumberChannels : 1;
    uint32_t n = buffer_frames(b);
    if (n > frames) n = frames;
    const float *src = (const float *)b->mData;
    for (uint32_t i = 0; i < n; i++) {
        g += (target - g) * 0.002f;
        float l = src[i * ch];
        float r = ch >= 2 ? src[i * ch + 1] : l;
        k->inL[i] += l * g;
        k->inR[i] += r * g;
    }
    *cur = fabsf(g - target) < 1e-6f ? target : g;
}

void eq_kernel_process(eq_kernel *k, const AudioBufferList *input, AudioBufferList *output) {
    if (!output || output->mNumberBuffers == 0) return;

    // Frames del bloque según la salida.
    uint32_t frames = buffer_frames(&output->mBuffers[0]);
    if (frames > EQ_MAX_FRAMES) frames = EQ_MAX_FRAMES;

    // --- Entrada: el tap va en los últimos buffers del agregado ---
    memset(k->inL, 0, frames * sizeof(float));
    memset(k->inR, 0, frames * sizeof(float));
    pull_params(k);
    const int taps = k->local.tapCount;
    if (taps > 1 && input && input->mNumberBuffers > 0) {
        // Varias capturas: una por app con volumen propio (y el resto), cada una con su ganancia.
        uint32_t nb = input->mNumberBuffers;
        uint32_t n = (uint32_t)taps < nb ? (uint32_t)taps : nb;
        for (uint32_t t = 0; t < n; t++) {
            float target = k->local.tapGain[t] < 0 ? 0 : (k->local.tapGain[t] > 4 ? 4 : k->local.tapGain[t]);
            mix_tap(k, &input->mBuffers[nb - n + t], frames, target, &k->tapCur[t]);
        }
    } else if (input && input->mNumberBuffers > 0) {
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

    // Una sola captura con ganancia propia (p. ej. todas las apps elegidas con el mismo volumen).
    if (taps == 1) {
        float target = k->local.tapGain[0] < 0 ? 0 : (k->local.tapGain[0] > 4 ? 4 : k->local.tapGain[0]);
        float g = k->tapCur[0];
        for (uint32_t i = 0; i < frames; i++) {
            g += (target - g) * 0.002f;
            k->inL[i] *= g;
            k->inR[i] *= g;
        }
        k->tapCur[0] = fabsf(g - target) < 1e-6f ? target : g;
    }

    const eq_params *p = &k->local;
    const float agTarget = u2f(atomic_load_explicit(&k->agBits, memory_order_relaxed));

    ring_write(&k->pre, k->inL, k->inR, frames);

    if (p->bypass) {
        memcpy(k->outL, k->inL, frames * sizeof(float));
        memcpy(k->outR, k->inR, frames * sizeof(float));
    } else {
        const float pre = p->preamp;
        const int nf = p->eqEnabled ? p->count : 0;
        if (p->surround) reverb_tune(k, p->sampleRate, p->rvScale);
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
            if (p->enhance) enhance_tick(k, p, &l, &r);
            if (p->spatial) spatial_tick(k, p, &l, &r);
            if (p->surround) surround_tick(k, p, &l, &r);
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
        clean_state(&k->enZ[0][0][0], 4 * 2 * 2);
        clean_state(k->dlgZ, 2);
        clean_state(k->hsZ, 4);
        clean_state(&k->spZ[0][0][0], 3 * 2 * 2);
        if (!isfinite(k->compEnv)) k->compEnv = -120.0f;
        for (uint32_t i = 0; i < frames; i++) {
            if (!isfinite(k->outL[i])) k->outL[i] = 0.0f;
            if (!isfinite(k->outR[i])) k->outR[i] = 0.0f;
        }
    }

    ring_write(&k->post, k->outL, k->outR, frames);

    // Volumen general y balance: después del analizador, para que la medición y la auto-ganancia no lo compensen.
    // Hasta 4× (+12 dB). Con refuerzo (> 100 %), un limitador de seguridad evita la saturación.
    {
        float vt = p->volume < 0 ? 0 : (p->volume > 4 ? 4 : p->volume);
        float b = p->balance < -1 ? -1 : (p->balance > 1 ? 1 : p->balance);
        float blt = b > 0 ? 1.0f - b : 1.0f;
        float brt = b < 0 ? 1.0f + b : 1.0f;
        const float ceil = p->limiter && p->ceiling > 0.0f ? p->ceiling : 0.98f;
        float v = k->volCur, bl = k->balLCur, br = k->balRCur, lim = k->boostLim;
        for (uint32_t i = 0; i < frames; i++) {
            v += (vt - v) * 0.002f;  // ~10 ms, sin chasquidos
            bl += (blt - bl) * 0.002f;
            br += (brt - br) * 0.002f;
            float l = k->outL[i] * v * bl;
            float r = k->outR[i] * v * br;
            if (v > 1.0f) {
                // Sólo con refuerzo: hasta 100 % el volumen no puede saturar más que la señal original.
                float pk = fabsf(l) > fabsf(r) ? fabsf(l) : fabsf(r);
                float gt = pk > ceil ? ceil / pk : 1.0f;
                if (gt < lim) lim = gt;                    // ataque instantáneo
                else lim += (gt - lim) * 0.0003f;          // liberación ~70 ms
            } else {
                lim = 1.0f;
            }
            k->outL[i] = l * lim;
            k->outR[i] = r * lim;
        }
        k->volCur = fabsf(v - vt) < 1e-6f ? vt : v;
        k->balLCur = fabsf(bl - blt) < 1e-6f ? blt : bl;
        k->balRCur = fabsf(br - brt) < 1e-6f ? brt : br;
        k->boostLim = isfinite(lim) ? lim : 1.0f;
    }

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
