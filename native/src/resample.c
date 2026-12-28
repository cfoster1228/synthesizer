/* From Sprocket's 44.1 kHz to whatever rate the sound card runs at.
 *
 * A windowed-sinc filter in 256 finely spaced versions, with a line drawn
 * between neighbours: 24 multiplies per sample and side. */
#include "sprocket.h"
#include <math.h>
#include <string.h>

#define TAPS 24
#define PHASES 256
#define PULL 32

static float fir[PHASES + 1][TAPS];
static float hist[2][TAPS * 2];         /* kept twice over, so the last 24 samples are always in one piece */
static int hist_at;
static double phase, ratio;
static float pulled[PULL * 2];
static int have, at;

void resample_setup(double out_rate)
{
    double cut = (out_rate < SRATE ? out_rate / SRATE : 1.0) * 0.94;
    int p, t;
    for (p = 0; p <= PHASES; p++) {
        double sum = 0.0, c[TAPS];
        for (t = 0; t < TAPS; t++) {
            double x = t - (TAPS / 2 - 1) - (double)p / PHASES, u = (x + TAPS / 2) / TAPS;
            double w = 0.35875 - 0.48829 * cos(TAU * u) + 0.14128 * cos(2 * TAU * u) - 0.01168 * cos(3 * TAU * u);
            c[t] = (fabs(x) < 1e-9 ? cut : sin(PI * x * cut) / (PI * x)) * w;
            sum += c[t];
        }
        for (t = 0; t < TAPS; t++)
            fir[p][t] = (float)(c[t] / sum);
    }
    ratio = SRATE / out_rate;
    phase = 1.0;
    hist_at = have = at = 0;
    memset(hist, 0, sizeof hist);
}

void resample_pull(engine_t *e, float *out, int frames)
{
    int i, t;
    if (ratio == 1.0) {
        engine_pull(e, out, frames);
        return;
    }
    for (i = 0; i < frames; i++) {
        float fr, l = 0.0f, r = 0.0f;
        const float *a, *b, *hl, *hr;
        int p;
        while (phase >= 1.0) {
            if (at >= have) {
                engine_pull(e, pulled, PULL);
                have = PULL;
                at = 0;
            }
            hist[0][hist_at] = hist[0][hist_at + TAPS] = pulled[2 * at];
            hist[1][hist_at] = hist[1][hist_at + TAPS] = pulled[2 * at + 1];
            hist_at = (hist_at + 1) % TAPS;
            at++;
            phase -= 1.0;
        }
        fr = (float)(phase * PHASES);
        p = (int)fr;
        if (p > PHASES - 1)             /* a hair below 1.0 can round up to it */
            p = PHASES - 1;
        fr -= (float)p;
        a = fir[p];
        b = fir[p + 1];
        hl = hist[0] + hist_at;
        hr = hist[1] + hist_at;
        for (t = 0; t < TAPS; t++) {
            float c = a[t] + (b[t] - a[t]) * fr;
            l += hl[t] * c;
            r += hr[t] * c;
        }
        out[2 * i] = l;
        out[2 * i + 1] = r;
        phase += ratio;
    }
}
