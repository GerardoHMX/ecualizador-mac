#pragma once

#include <stdint.h>
#include <CoreAudio/CoreAudioTypes.h>

#ifdef __cplusplus
extern "C" {
#endif

#define EQ_MAX_FILTERS 24           // 20 bandas del modo avanzado + 3 de tono
#define EQ_MAX_FRAMES 8192
#define EQ_MAX_TAPS 16             // capturas (taps) que se mezclan en la entrada

/// Coeficientes normalizados de un biquad (a0 = 1).
typedef struct {
    double b0, b1, b2, a1, a2;
} eq_coef;

/// Parámetros que el hilo principal publica al hilo de audio.
typedef struct {
    int32_t count;                 // filtros activos
    eq_coef coef[EQ_MAX_FILTERS];
    float preamp;                  // lineal
    int32_t bypass;                // 1 = señal sin procesar
    int32_t limiter;               // 1 = limitador activo
    float ceiling;                 // techo lineal del limitador
    float volume;                  // volumen general lineal (se aplica al final, tras el analizador)
    double sampleRate;

    int32_t eqEnabled;             // 1 = aplicar las bandas (coef)

    // Mejoras de audio
    int32_t enhance;
    int32_t enCount;               // filtros estéreo de mejora (graves, claridad)
    eq_coef enCoef[4];
    int32_t dialog;                // realce de diálogos sobre el canal medio
    eq_coef dialogCoef;
    float dialogSide;              // ganancia lineal del canal lateral
    int32_t comp;                  // compresor (modo nocturno)
    float compThresh;              // dB
    float compRatio;
    float compMakeup;              // dB

    // Audio espacial (virtualización binaural)
    int32_t spatial;
    float spIpsiB0, spIpsiB1, spIpsiA1;      // sombra de cabeza, oído del mismo lado
    float spContraB0, spContraB1, spContraA1; // sombra de cabeza, oído opuesto
    float spItd;                   // diferencia interaural de tiempo (muestras)
    float spGain;                  // ganancia directa (distancia)
    float spEarly;                 // nivel de reflexiones tempranas
    float spErScale;               // muestras por milisegundo × escala de distancia
    eq_coef spCoef[3];             // pinna / elevación / absorción del aire

    // Efectos de sonido (entorno acústico)
    int32_t surround;
    float rvFeedback, rvDamp, rvWet, rvDry, rvWidth;
    float rvScale;                 // tamaño de sala (escala de retardos)
    float rvPredelay;              // muestras
    float rvEarly;                 // nivel de reflexiones tempranas
    float stWidth;                 // ancho estéreo M/S del sonido directo

    // Salida
    float balance;                 // −1 = sólo izquierda · 0 = centro · +1 = sólo derecha

    // Entrada: varias capturas (una por app con volumen propio + el resto), cada una con su ganancia.
    // Son los últimos `tapCount` buffers de la entrada, en el mismo orden. 0 = una sola captura a 1.0.
    int32_t tapCount;
    float tapGain[EQ_MAX_TAPS];
} eq_params;

typedef struct eq_kernel eq_kernel;

eq_kernel *eq_kernel_create(void);
void eq_kernel_destroy(eq_kernel *k);

/// Publica parámetros (solo desde un hilo escritor). Sin bloqueos para el hilo de audio.
void eq_kernel_set_params(eq_kernel *k, const eq_params *p);
/// Ganancia automática (lineal) calculada por el analizador.
void eq_kernel_set_autogain(eq_kernel *k, float linear);
/// Reduce de ganancia actual del limitador (lineal, 1 = sin reducción).
float eq_kernel_limiter_gain(eq_kernel *k);

/// Procesa un bloque. Seguro para tiempo real: sin memoria dinámica ni bloqueos.
/// Toma el tap (últimos buffers de entrada) y escribe los dos primeros canales de salida.
void eq_kernel_process(eq_kernel *k, const AudioBufferList *input, AudioBufferList *output);

/// Lee audio estéreo intercalado (antes / después del EQ) para el analizador.
uint32_t eq_kernel_read_pre(eq_kernel *k, float *dst, uint32_t maxFrames);
uint32_t eq_kernel_read_post(eq_kernel *k, float *dst, uint32_t maxFrames);

/// ---- Medición ITU-R BS.1770 ----
typedef struct eq_meter eq_meter;

typedef struct {
    double kSum;       // suma de cuadrados ponderada K (L + R)
    double sum;        // suma de cuadrados sin ponderar (L + R)
    float peakL, peakR;
    float truePeak;    // sobremuestreo 4x
} eq_meter_result;

eq_meter *eq_meter_create(double sampleRate);
void eq_meter_destroy(eq_meter *m);
/// Acumula en `acc` el resultado de `frames` muestras estéreo intercaladas.
void eq_meter_process(eq_meter *m, const float *interleaved, uint32_t frames, eq_meter_result *acc);

#ifdef __cplusplus
}
#endif
