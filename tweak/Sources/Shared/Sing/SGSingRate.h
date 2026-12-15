// The separator takes exactly two seconds at 44.1 kHz. Convert only its inputs and the
// predicted voice on the worker. Playback samples never make this round trip.
#ifndef SG_SING_RATE_H
#define SG_SING_RATE_H

#include <math.h>
#include <stdint.h>

enum {
    kSGSingHighRate = 48000,
    kSGSingMaxWindow = 2 * kSGSingHighRate,
    kSGSingTaps = 48,
    // 147 samples at 44.1 kHz and 160 at 48 kHz cover the same interval.
    kSGSingModelPhases = 147, kSGSingHighPhases = 160,
    kSGSingClock = 7056000,   // exact common timebase, including across output changes
};

static inline uint64_t SGSingTicks(uint64_t frames, unsigned rate) {
    return frames * (kSGSingClock / rate);
}

typedef struct {
    float down[kSGSingModelPhases][kSGSingTaps], up[kSGSingHighPhases][kSGSingTaps];
    float scratch[2][kSGSingMaxWindow];
} SGSingConverter;

// One normalized Blackman-windowed sinc per fractional position. Both passes are
// centred on the same instants so subtracting the voice adds no filter delay.
static inline void SGSingFilter(float table[][kSGSingTaps], int phases) {
    const double pi = 3.141592653589793, half = kSGSingTaps / 2;
    const double cutoff = 0.95 * phases / kSGSingHighPhases;
    for (int p = 0; p < phases; p++) {
        double sum = 0;
        for (int i = 0; i < kSGSingTaps; i++) {
            double x = i + 1 - half - (double)p / phases;
            double sinc = x == 0 ? cutoff : sin(pi * cutoff * x) / (pi * x);
            double window = 0.42 + 0.5 * cos(pi * x / half) + 0.08 * cos(2 * pi * x / half);
            table[p][i] = (float)(sinc * window);
            sum += table[p][i];
        }
        for (int i = 0; i < kSGSingTaps; i++) table[p][i] /= sum;
    }
}

static inline void SGSingConvertWindow(const float *input, float *output, const float table[][kSGSingTaps],
                                       int source, int phases) {
    // Two seconds are exactly 600 periods. Integer phase prevents drift between overlapping windows.
    int count = source * 600;
    for (int i = 0; i < phases * 600; i++) {
        int start = (i * source) / phases - (kSGSingTaps / 2 - 1);
        const float *coeff = table[(i * source) % phases];
        float sum = 0;
        if (start >= 0 && start + kSGSingTaps <= count) {
            for (int k = 0; k < kSGSingTaps; k++) sum += input[start + k] * coeff[k];
        } else {
            for (int k = 0; k < kSGSingTaps; k++) {
                int at = start + k;
                sum += input[at < 0 ? 0 : at >= count ? count - 1 : at] * coeff[k];
            }
        }
        output[i] = sum;
    }
}
#endif
