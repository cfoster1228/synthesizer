/* The sound engines added in version 0.3.
 *
 *   Storm     seven saw waves, almost in tune: the wide lead and pad of trance
 *   Acid      one wave through a filter that wants to whistle, with slides and accents
 *   Swarm     a wave whose width keeps moving, swooping up to its note: rave's hoover
 *   Choir     waves through the resonances of a mouth
 *   Chopper   a recording cut into slices, one for each key
 *   Duo       two waves, the second tuned as far away as you like, driven hard together
 *   Buzzer    a thin pulse through a tiny loudspeaker, on a battery that may be nearly flat
 *
 * Each works on short stretches (32 samples) and keeps its memory in the voice. */
#include "sprocket.h"
#include <math.h>
#include <string.h>

/* close to tanh, a good deal cheaper, and it never goes past 1 */
static inline float soft(float x)
{
    if (x > 3.0f)
        return 1.0f;
    if (x < -3.0f)
        return -1.0f;
    return x * (27.0f + x * x) / (27.0f + 9.0f * x * x);
}

/* two-pole filter (the same one Saw Mill has) */
typedef struct { float a1, a2, a3; } svf_t;
static svf_t svf(double fc, double damping)
{
    double g = tan(PI * clampd(fc, 20.0, SRATE * 0.45) / SRATE), a1 = 1.0 / (1.0 + g * (g + damping));
    svf_t f = {(float)a1, (float)(g * a1), (float)(g * g * a1)};
    return f;
}
static inline float svf_low(const svf_t *f, float *ic1, float *ic2, float x)
{
    float v3 = x - *ic2, v1 = f->a1 * *ic1 + f->a2 * v3, v2 = *ic2 + f->a2 * *ic1 + f->a3 * v3;
    *ic1 = 2.0f * v1 - *ic1;
    *ic2 = 2.0f * v2 - *ic2;
    return v2;
}
static inline float svf_band(const svf_t *f, float *ic1, float *ic2, float x)
{
    float v3 = x - *ic2, v1 = f->a1 * *ic1 + f->a2 * v3, v2 = *ic2 + f->a2 * *ic1 + f->a3 * v3;
    *ic1 = 2.0f * v1 - *ic1;
    *ic2 = 2.0f * v2 - *ic2;
    return v1;
}
static inline double turn(double ph, double inc)
{
    ph += inc;
    return ph >= TSIZE ? ph - TSIZE : ph;
}

/* from twice the speed back to the normal one, without folding what is too high
 * back into the music: a half-band filter, every second number of it is zero */
#define HALF 46
static float half_band[HALF + 1];
void voices_init(void)
{
    double sum = 0.0;
    int i;
    for (i = 0; i <= HALF; i++) {
        double t = i - HALF / 2, w = 0.42 - 0.5 * cos(TAU * i / HALF) + 0.08 * cos(2.0 * TAU * i / HALF);
        half_band[i] = (float)((t == 0.0 ? 0.5 : sin(PI * t * 0.5) / (PI * t)) * w);
        sum += half_band[i];
    }
    for (i = 0; i <= HALF; i++)
        half_band[i] = (float)(half_band[i] / sum);
}

static int slices_of(const synth_t *s)
{
    static const int N[4] = {4, 8, 16, 32};
    return N[clampi((int)(s->k[0] * 4.0f), 0, 3)];
}

void voice_start(synth_t *s, voice_t *v, int flags)
{
    int i;
    (void)flags;
    if (!v->active) {
        for (i = 0; i < 7; i++)
            v->sph[i] = pcg_randf(&s->rng) * TSIZE;
        v->hp1 = v->hp2 = 0.0f;
        memset(v->lad, 0, sizeof v->lad);
        memset(v->form, 0, sizeof v->form);
        if (s->engine == E_DUO || s->engine == E_BUZZ)
            memset(v->dl, 0, HALF * sizeof(float));
    }
    if (s->engine == E_BUZZ) {
        v->sph[0] = v->sph[3] = 0.0;
        v->fcut = 1.0f;                 /* the tick of the contact */
    }
    if (s->engine == E_DUO) {           /* every note starts at the same point of both waves, so all sound alike */
        v->ph = 0.0;
        v->sph[1] = 0.5 * TSIZE;
    }
    v->swoop = 1.0;
    v->fade = 0;
    if (s->engine == E_CHOPPER) {
        int n = slices_of(s), which = (((v->note - 48) % n) + n) % n;
        double each = (double)s->sample_len / n;
        v->from = (int)(which * each);
        v->to = (int)(v->from + each * (0.04 + 0.96 * s->k[2]));
        v->dir = pcg_randf(&s->rng) < s->k[3] * 0.999 ? -1 : 1;
        v->spos = 0.0;
        v->env = 0.0;
    }
}

/* ------------------------------------------------------------------ Storm */

void render_storm(synth_t *s, voice_t *v, float *out, int n, double f, double e0, double e1)
{
    /* knobs: 0 Spread  1 Blend  2 Cutoff  3 Reso  4 Snap  5 Sub  6 Thin  7 Drive */
    static const double OFF[7] = {0.0, -0.1066, 0.1091, -0.0613, 0.0637, -0.0192, 0.0207};
    const float *k = s->k, *saw;
    double x = clampd(k[0], 0.0, 1.0), spread = 0.28 * x + 0.72 * x * x * x, inc[7], isub = f * 0.5 * TSIZE / SRATE, fc;
    float mid = 1.0f - 0.55f * k[1], side = 0.05f + 0.9f * k[1] - 0.35f * k[1] * k[1];
    float sub = k[5], drive = 1.0f + k[7] * 7.0f, gain, e, de, hp;
    svf_t lp;
    int i, q;
    saw = tab_sets[T_SAW][table_band(f * (1.0 + 0.11 * spread))];
    for (q = 0; q < 7; q++)
        inc[q] = f * (1.0 + OFF[q] * spread) * TSIZE / SRATE;
    gain = (float)(VOICE_GAIN * v->vel * 1.05 / (mid + 2.3f * side + 0.5f * sub)) * (1.0f + 0.25f * v->accent);
    fc = 40.0 * pow(2.0, k[2] * 9.0) * pow(f / 261.6, 0.35);
    fc *= pow(2.0, k[4] * 6.0 * (e0 + e1) * 0.5 + s->lfo * s->mot[2] * 2.5 + v->accent * 0.4);
    lp = svf(clampd(fc, 30.0, SRATE * 0.45), 2.0 - 1.85 * clampd(k[3], 0.0, 1.0));
    hp = (float)(1.0 - exp(-TAU * clampd(f * (0.35 + 6.0 * k[6] * k[6]), 20.0, 9000.0) / SRATE));
    e = (float)(e0 * gain);
    de = (float)((e1 * gain - e0 * gain) / n);
    for (i = 0; i < n; i++) {
        float a, b = 0.0f;
        for (q = 0; q < 7; q++)
            v->sph[q] = turn(v->sph[q], inc[q]);
        a = tread(saw, v->sph[0]) * mid;
        for (q = 1; q < 7; q++)
            b += tread(saw, v->sph[q]);
        a += b * side;
        /* the copies beat against each other far below the note; that only muddies things */
        v->hp1 += hp * (a - v->hp1);
        a -= v->hp1;
        v->hp2 += hp * (a - v->hp2);
        a -= v->hp2;
        if (sub > 0.0f) {
            v->ph3 = turn(v->ph3, isub);
            a += tread(tab_sine, v->ph3) * sub * 1.4f;
        }
        if (drive > 1.001f) {
            a *= drive;
            a = a / (1.0f + fabsf(a) * (drive - 1.0f) * 0.25f);
        }
        e += de;
        out[i] += svf_low(&lp, &v->ic1, &v->ic2, a) * e;
    }
    v->ic1 = flush(v->ic1);
    v->ic2 = flush(v->ic2);
}

/* ------------------------------------------------------------------- Acid */

void render_acid(synth_t *s, voice_t *v, float *out, int n, double f, double e0, double e1)
{
    /* knobs: 0 Cutoff  1 Reso  2 Snap  3 Decay  4 Wave  5 Accent  6 Slide  7 Bite */
    const float *k = s->k;
    int band = table_band(f), i, j;
    const float *saw = tab_sets[T_SAW][band], *sq = tab_sets[T_SQUARE][band];
    double inc = f * TSIZE / SRATE, acc = v->accent * k[5], tau = synth_knob_time(k[3], 0.04, 1.8), m0 = v->menv, m1, base, push;
    float wave = clampf(k[4], 0.0f, 1.0f), fb = 4.15f * powf(clampf(k[1] + 0.12f * (float)acc, 0.0f, 1.0f), 0.8f);
    float bite = 1.0f + 14.0f * k[7] * k[7], comp = 1.0f / powf(bite, 0.62f), gain, e, de, g, dg, g1, prev = v->hp1;
    if (acc > 0.0)
        tau = tau * (1.0 - 0.75 * acc) + 0.11 * 0.75 * acc;     /* an accent snaps shut quickly */
    m1 = m0 * exp(-n / (tau * SRATE));
    v->menv = m1;
    base = 45.0 * pow(2.0, k[0] * 7.6) * pow(f / 130.8, 0.2) * pow(2.0, s->lfo * s->mot[2] * 2.0);
    push = k[2] * 4.6 * (1.0 + 0.45 * acc) + 0.9 * acc;
    g = (float)tan(PI * clampd(base * pow(2.0, push * m0), 20.0, SRATE * 0.42) / (2.0 * SRATE));
    g1 = (float)tan(PI * clampd(base * pow(2.0, push * m1), 20.0, SRATE * 0.42) / (2.0 * SRATE));
    dg = (g1 - g) / n;
    gain = (float)(VOICE_GAIN * v->vel * (1.0 + 0.5 * acc) * 1.5);
    e = (float)e0;
    de = (float)((e1 - e0) / n);
    for (i = 0; i < n; i++) {
        float x, y = 0.0f, G;
        v->ph = turn(v->ph, inc);
        x = tread(saw, v->ph);
        x += (tread(sq, v->ph) * 0.8f - x) * wave;
        x *= 0.7f * (1.0f + 0.35f * fb);        /* a whistling filter loses its low end; give some back */
        g += dg;
        G = g / (1.0f + g);
        for (j = 0; j < 2; j++) {               /* twice the speed, so that it squelches cleanly */
            float in = j ? x : (x + prev) * 0.5f, st, u, d;
            st = (1.0f - G) * (G * G * G * v->lad[0] + G * G * v->lad[1] + G * v->lad[2] + v->lad[3]);
            u = soft((in - fb * st) / (1.0f + fb * G * G * G * G));
            d = (u - v->lad[0]) * G; u = d + v->lad[0]; v->lad[0] = u + d;
            d = (u - v->lad[1]) * G; u = d + v->lad[1]; v->lad[1] = u + d;
            d = (u - v->lad[2]) * G; u = d + v->lad[2]; v->lad[2] = u + d;
            d = (u - v->lad[3]) * G; u = d + v->lad[3]; v->lad[3] = u + d;
            y += u;
        }
        prev = x;
        e += de;
        y *= 0.5f * e;
        if (bite > 1.001f)                      /* the pedal comes after everything else */
            y = (soft(y * bite + 0.12f * (bite > 3.0f ? 1.0f : 0.0f) * e) - (bite > 3.0f ? 0.1195f * e : 0.0f)) * comp * 1.1f;
        out[i] += y * gain;
    }
    v->hp1 = prev;
    for (j = 0; j < 4; j++)
        v->lad[j] = flush(v->lad[j]);
}

/* ------------------------------------------------------------------ Swarm */

void render_swarm(synth_t *s, voice_t *v, float *out, int n, double f, double e0, double e1)
{
    /* knobs: 0 Buzz  1 Swoop  2 Cutoff  3 Reso  4 Swoop time  5 Low  6 Crowd  7 Drive */
    const float *k = s->k, *saw, *sq;
    double tau = synth_knob_time(k[4], 0.02, 0.9), fc, inc[3], isub, pw[3];
    float low = k[5], drive = 1.0f + k[7] * 7.0f, gain, e, de;
    svf_t lp;
    int i, q;
    f *= pow(2.0, -1.6 * k[1] * v->swoop);
    v->swoop *= exp(-n / (tau * SRATE));
    saw = tab_sets[T_SAW][table_band(f * 1.02)];
    sq = tab_sets[T_SQUARE][table_band(f * 0.5)];
    /* sph[3] is a slow wave: it moves the width of the pulses, each copy at its own moment */
    v->sph[3] = fmod(v->sph[3] + (double)n * TSIZE * (4.6 + 1.2 * k[0]) / SRATE, TSIZE);
    for (q = 0; q < 3; q++) {
        inc[q] = f * (1.0 + (q - 1) * (0.002 + 0.016 * k[6])) * TSIZE / SRATE;
        pw[q] = TSIZE * (0.5 + 0.44 * k[0] * tab_sine[((int)v->sph[3] + q * 683) & TMASK]);
    }
    isub = f * 0.5 * TSIZE / SRATE;
    fc = 40.0 * pow(2.0, k[2] * 9.0) * pow(f / 261.6, 0.35) * pow(2.0, s->lfo * s->mot[2] * 2.5 + v->accent * 0.5);
    lp = svf(clampd(fc, 30.0, SRATE * 0.45), 2.0 - 1.85 * clampd(k[3], 0.0, 1.0));
    gain = (float)(VOICE_GAIN * v->vel * 0.62 / (1.0 + 0.5 * low)) * (1.0f + 0.25f * v->accent);
    e = (float)(e0 * gain);
    de = (float)((e1 * gain - e0 * gain) / n);
    for (i = 0; i < n; i++) {
        float a = 0.0f;
        for (q = 0; q < 3; q++) {
            double at;
            float w;
            v->sph[q] = turn(v->sph[q], inc[q]);
            at = v->sph[q] + pw[q];
            if (at >= TSIZE)
                at -= TSIZE;
            w = tread(saw, v->sph[q]);
            a += w * 0.45f + (w - tread(saw, at)) * 0.6f;
        }
        v->ph3 = turn(v->ph3, isub);
        a += tread(sq, v->ph3) * low * 1.3f;
        a *= drive;
        if (drive > 1.001f)
            a = a / (1.0f + fabsf(a) * (drive - 1.0f) * 0.25f);
        e += de;
        out[i] += svf_low(&lp, &v->ic1, &v->ic2, a) * e;
    }
    v->ic1 = flush(v->ic1);
    v->ic2 = flush(v->ic2);
}

/* ------------------------------------------------------------------ Choir */

void render_choir(synth_t *s, voice_t *v, float *out, int n, double f, double e0, double e1)
{
    /* knobs: 0 Vowel  1 Size  2 Breath  3 Crowd */
    /* ah, eh, ee, oh, oo: the four strongest resonances of a singer's mouth, in Hz and in loudness */
    static const float HZ[5][4] = {{690, 1130, 2600, 3300}, {450, 1750, 2550, 3300}, {290, 2050, 2900, 3500}, {430, 820, 2600, 3200}, {330, 640, 2500, 3200}};
    static const float AMP[5][4] = {{1.0f, 0.55f, 0.28f, 0.18f}, {1.0f, 0.42f, 0.32f, 0.18f}, {1.0f, 0.30f, 0.30f, 0.20f}, {1.0f, 0.50f, 0.10f, 0.06f}, {1.0f, 0.30f, 0.05f, 0.03f}};
    static const float LEVEL[5] = {1.45f, 1.35f, 1.4f, 1.3f, 1.15f};
    const float *k = s->k, *saw = tab_sets[T_SAW][table_band(f * 1.02)];
    double x = clampd(k[0] + s->lfo * s->mot[2] * 0.35 + v->accent * 0.1, 0.0, 1.0) * 4.0, size = pow(2.0, (k[1] - 0.5) * 1.1), inc[3];
    int a = (int)x < 3 ? (int)x : 3, i, q;
    float mix = (float)(x - a), amp[4], breath = k[2] * k[2] * 0.8f, voiced = 1.0f - 0.7f * k[2], gain, e, de;
    svf_t b[4];
    for (q = 0; q < 4; q++) {
        double hz = HZ[a][q] * pow(HZ[a + 1][q] / HZ[a][q], mix) * size, damping = q ? 0.13 + 0.02 * q : 0.30;
        if (q == 0 && hz < f * 1.02)
            hz = f * 1.02;              /* singers open their mouth for high notes */
        b[q] = svf(hz, damping);
        amp[q] = (AMP[a][q] + (AMP[a + 1][q] - AMP[a][q]) * mix) * (q ? 1.0f : 1.0f);
    }
    for (q = 0; q < 3; q++) {           /* every singer wavers a little, and not together */
        double waver = tab_sine[((int)(v->sph[3] * (1.0 + 0.13 * q)) + q * 700) & TMASK];
        inc[q] = f * (1.0 + (q - 1) * 0.011 * k[3] + waver * 0.0045) * TSIZE / SRATE;
    }
    v->sph[3] += (double)n * TSIZE * 5.1 / SRATE;
    if (v->sph[3] > TSIZE * 1000.0)
        v->sph[3] -= TSIZE * 1000.0;
    /* (high notes land on the mouth's resonances more squarely: even that out) */
    gain = (float)(VOICE_GAIN * v->vel * 0.42 * pow(clampd(f, 40.0, 3000.0) / 262.0, -0.4) * (LEVEL[a] + (LEVEL[a + 1] - LEVEL[a]) * mix)) * (1.0f + 0.25f * v->accent);
    e = (float)(e0 * gain);
    de = (float)((e1 * gain - e0 * gain) / n);
    for (i = 0; i < n; i++) {
        float w = 0.0f, y = 0.0f;
        for (q = 0; q < 3; q++) {
            v->sph[q] = turn(v->sph[q], inc[q]);
            w += tread(saw, v->sph[q]);
        }
        w = w * 0.4f * voiced + noise1(&s->nrng) * breath;
        for (q = 0; q < 4; q++)
            y += svf_band(&b[q], &v->form[2 * q], &v->form[2 * q + 1], w) * amp[q];
        e += de;
        out[i] += y * e;
    }
    for (q = 0; q < 8; q++)
        v->form[q] = flush(v->form[q]);
}

/* ---------------------------------------------------------------- Chopper */

void render_chopper(synth_t *s, voice_t *v, float *out, int n, double e0, double e1)
{
    /* knobs: 0 Slices  1 Tune  2 Length  3 Flip (how often a slice runs backwards) */
    const float *smp = s->sample;
    double rate = pow(2.0, round((s->k[1] - 0.5) * 24.0) / 12.0) * (1.0 + s->lfo * s->mot[1] * s->mot[1] * 0.06) * s->bend, pos = v->spos;
    int len = v->to - v->from, i;
    float gain = (float)(VOICE_GAIN * v->vel * 1.45) * (1.0f + 0.25f * v->accent), e = (float)(e0 * gain), de = (float)((e1 - e0) * gain / n);
    if (!smp || s->sample_len < 256 || len < 64 || v->to >= s->sample_len) {
        if (!smp || s->sample_len < 256 || len < 64) {
            v->stage = ST_IDLE;
            return;
        }
        len = s->sample_len - 2 - v->from;
    }
    for (i = 0; i < n; i++) {
        double at;
        float a, edge;
        int j;
        if (pos >= len - 1) {
            v->stage = ST_IDLE;
            break;
        }
        at = v->dir > 0 ? v->from + pos : v->from + len - 1 - pos;
        j = (int)at;
        a = smp[j];
        a += (smp[j + 1] - a) * (float)(at - j);
        edge = clampf((float)(pos + 1.0) / 24.0f, 0.0f, 1.0f) * clampf((float)(len - pos) / 128.0f, 0.0f, 1.0f);
        if (v->fade > 0) {
            edge *= v->fade / 96.0f;
            if (--v->fade == 0) {
                v->stage = ST_IDLE;
                break;
            }
        }
        pos += rate;
        e += de;
        out[i] += a * edge * e;
    }
    v->spos = pos;
}

/* ------------------------------------------------------------------- Draw */

/* Turn a drawing (n points, one cycle) into one table for every band, so that
 * high notes leave out the overtones that no longer fit. */
void draw_tables(table_t *out, const float *p, int n)
{
    static float co[MAX_HARM + 1], si[MAX_HARM + 1];
    int top = MAX_HARM < n * 2 ? MAX_HARM : n * 2, b, h, i;
    float peak = 0.0001f;
    for (h = 1; h <= top; h++) {
        double c = 0.0, s = 0.0;
        for (i = 0; i < TSIZE; i += 4) {        /* the points joined by straight lines */
            double at = (double)i * n / TSIZE;
            int j = (int)at;
            float y = p[j % n] + (p[(j + 1) % n] - p[j % n]) * (float)(at - j);
            c += y * tab_sine[(h * i + (TSIZE >> 2)) & TMASK];
            s += y * tab_sine[(h * i) & TMASK];
        }
        co[h] = (float)(c * 8.0 / TSIZE);
        si[h] = (float)(s * 8.0 / TSIZE);
    }
    for (b = BANDS - 1; b >= 0; b--) {
        int want = clampi((int)(0.45 * SRATE / (55.0 * pow(2.0, b))), 1, top);
        memset(out[b], 0, sizeof(table_t));
        for (h = 1; h <= want; h++)
            for (i = 0; i < TSIZE; i++)
                out[b][i] += co[h] * tab_sine[(h * i + (TSIZE >> 2)) & TMASK] + si[h] * tab_sine[(h * i) & TMASK];
    }
    for (i = 0; i < TSIZE; i++)
        peak = fmaxf(peak, fabsf(out[0][i]));
    for (b = 0; b < BANDS; b++) {
        for (i = 0; i < TSIZE; i++)
            out[b][i] /= peak;
        out[b][TSIZE] = out[b][0];
    }
}

/* -------------------------------------------------------------------- Duo */

/* an octave down to three octaves up, in half steps */
static int duo_semitones(float knob)
{
    return clampi((int)(knob * 49.0f), 0, 48) - 12;
}

void render_duo(synth_t *s, voice_t *v, float *out, int n, double f, double e0, double e1)
{
    /* knobs: 0 Pitch 2  1 Mix  2 Cutoff  3 Drive  4 Wave 1  5 Wave 2  6 Reso  7 Snap */
    const float *k = s->k, *h = half_band;
    int away = duo_semitones(k[0]), i, j, m = n * 2;
    /* at a whole octave two waves would stand still against each other, so there the second is a hair off */
    double f2 = f * pow(2.0, (away + (away % 12 == 0 ? 0.05 : 0.0)) / 12.0), inc = f * 0.5 * TSIZE / SRATE, inc2 = f2 * 0.5 * TSIZE / SRATE, fc;
    double w1 = clampd(k[4], 0.0, 1.0) * 3.0, w2 = clampd(k[5], 0.0, 1.0) * 3.0;
    int s1 = (int)w1 < 2 ? (int)w1 : 2, s2 = (int)w2 < 2 ? (int)w2 : 2, b1 = table_band(f), b2 = table_band(f2);
    const float *a0 = tab_sets[s1][b1], *a1 = tab_sets[s1 + 1][b1], *c0 = tab_sets[s2][b2], *c1 = tab_sets[s2 + 1][b2];
    float x1 = (float)(w1 - s1), x2 = (float)(w2 - s2), mix = clampf(k[1], 0.0f, 1.0f), push = powf(25.0f, k[3]);
    /* driven sounds are denser, so they come back quieter */
    float comp = 0.95f / powf(push, 0.62f), gain, e, de, buf[HALF + 2 * 128];
    svf_t lp;
    if (f2 > SRATE * 0.45)
        mix = 0.0f;
    fc = 40.0 * pow(2.0, k[2] * 9.0) * pow(f / 261.6, 0.35);
    fc *= pow(2.0, k[7] * 6.0 * (e0 + e1) * 0.5 + s->lfo * s->mot[2] * 2.5 + v->accent * 0.4);
    lp = svf(clampd(fc, 30.0, SRATE * 0.45) * 0.5, 2.0 - 1.85 * clampd(k[6], 0.0, 1.0));
    gain = VOICE_GAIN * v->vel * (1.0f + 0.25f * v->accent);
    memcpy(buf, v->dl, HALF * sizeof(float));
    for (i = 0; i < m; i++) {
        float a, b;
        v->ph = turn(v->ph, inc);
        v->sph[1] = turn(v->sph[1], inc2);
        a = tread(a0, v->ph);
        a += (tread(a1, v->ph) - a) * x1;
        b = tread(c0, v->sph[1]);
        b += (tread(c1, v->sph[1]) - b) * x2;
        a += (b - a) * mix;
        a = svf_low(&lp, &v->ic1, &v->ic2, a);
        buf[HALF + i] = soft(a * push) * comp;
    }
    memcpy(v->dl, buf + m, HALF * sizeof(float));
    e = (float)(e0 * gain);
    de = (float)((e1 * gain - e0 * gain) / n);
    for (i = 0; i < n; i++) {
        const float *x = buf + 2 * i + 1;
        float y = h[HALF / 2] * x[HALF / 2];
        for (j = 0; j < HALF / 2; j += 2)
            y += h[j] * (x[j] + x[HALF - j]);
        v->hp1 += 0.0015f * (y - v->hp1);       /* keep the middle in the middle */
        e += de;
        out[i] += (y - v->hp1) * e;
    }
    v->ic1 = flush(v->ic1);
    v->ic2 = flush(v->ic2);
    v->hp1 = flush(v->hp1);
}

/* ----------------------------------------------------------------- Buzzer */

/* a pulse: two saws, one upside down and a little later */
static inline float pulse(const float *saw, double ph, double w)
{
    double q = ph + w;
    return tread(saw, ph) - tread(saw, q >= TSIZE ? q - TSIZE : q);
}

void render_buzz(synth_t *s, voice_t *v, float *out, int n, double f, double e0, double e1)
{
    /* knobs: 0 Width  1 Reeds  2 Speaker  3 Battery  4 Octave  5 Bright  6 Grit  7 Tick */
    const float *k = s->k, *h = half_band, *saw, *low;
    double w = 0.5 * pow(0.06, clampd(k[0], 0.0, 1.0)), flat = k[3] * k[3], beat, inc, inc2, inc3, incl, fc, t0 = v->menv;
    float two = clampf(k[1] * 2.0f, 0.0f, 1.0f) * 0.85f, three = clampf(k[1] * 2.0f - 1.0f, 0.0f, 1.0f) * 0.85f, sub = k[4];
    float push = 1.0f + 16.0f * k[6] * k[6], comp, gain, e, de, tick, buf[HALF + 2 * 128];
    svf_t lp, hi, lo;
    int i, j, m = n * 2;
    /* a tired battery: the pitch sags while the note sounds, and never quite holds still */
    v->menv = t0 * exp(-n / (0.35 * SRATE));
    v->ph3 += n / (double)SRATE;
    f *= pow(2.0, -flat * (1.6 * (1.0 - t0) + 0.35 * sin(v->ph3 * 15.1) + 0.3 * sin(v->ph3 * 24.7 + 1.0)) / 12.0);
    beat = (0.8 + 4.5 * k[1]) * pow(f / 440.0, 0.4);
    saw = tab_sets[T_SAW][table_band(f + beat)];
    low = tab_sets[T_SAW][table_band(f * 0.5)];
    inc = f * 0.5 * TSIZE / SRATE;
    inc2 = (f + beat) * 0.5 * TSIZE / SRATE;
    inc3 = (f - beat * 0.9) * 0.5 * TSIZE / SRATE;
    incl = f * 0.25 * TSIZE / SRATE;
    w *= TSIZE;
    fc = 180.0 * pow(2.0, k[5] * 6.6) * pow(f / 261.6, 0.35) * pow(2.0, s->lfo * s->mot[2] * 2.5 + v->accent * 0.4);
    lp = svf(clampd(fc, 60.0, SRATE * 0.45) * 0.5, 1.3);
    /* a tiny loudspeaker has no lows, few highs, and a honk of its own at both ends */
    hi = svf(25.0 * pow(2.0, k[2] * 4.9), 1.5 - 0.75 * k[2]);
    lo = svf(17000.0 * pow(2.0, -k[2] * 2.2), 1.5 - 0.85 * k[2]);
    /* thin pulses carry less, more reeds and more push carry more */
    comp = (float)(1.0 / pow(2.0 * sqrt(w / TSIZE * (1.0 - w / TSIZE)), 0.75)) / sqrtf(1.0f + two * two + three * three + sub * sub);
    gain = (float)(VOICE_GAIN * v->vel * (1.0 + 0.25 * v->accent) * (1.0 + 0.55 * k[2]) * 0.62 / pow(push, 0.55) * (1.0 - 0.45 * flat * (1.0 - t0)));
    memcpy(buf, v->dl, HALF * sizeof(float));
    for (i = 0; i < m; i++) {
        float a;
        v->sph[0] = turn(v->sph[0], inc);
        a = pulse(saw, v->sph[0], w);
        if (two > 0.0f) {
            v->sph[1] = turn(v->sph[1], inc2);
            a += pulse(saw, v->sph[1], w) * two;
        }
        if (three > 0.0f) {
            v->sph[2] = turn(v->sph[2], inc3);
            a += pulse(saw, v->sph[2], w) * three;
        }
        if (sub > 0.0f) {
            v->sph[3] = turn(v->sph[3], incl);
            a += pulse(low, v->sph[3], w) * sub;
        }
        a = svf_low(&lp, &v->ic1, &v->ic2, a * comp);
        buf[HALF + i] = soft(a * push);
    }
    memcpy(v->dl, buf + m, HALF * sizeof(float));
    e = (float)(e0 * gain);
    de = (float)((e1 * gain - e0 * gain) / n);
    tick = v->fcut * k[7] * 2.2f;
    for (i = 0; i < n; i++) {
        const float *x = buf + 2 * i + 1;
        float y = h[HALF / 2] * x[HALF / 2], v1, v2, v3;
        for (j = 0; j < HALF / 2; j += 2)
            y += h[j] * (x[j] + x[HALF - j]);
        if (tick > 0.001f) {
            y += (pcg_randf(&s->rng) * 2.0f - 1.0f) * tick;
            tick *= 0.965f;
        }
        v3 = y - v->form[1];            /* what the lows leave behind */
        v1 = hi.a1 * v->form[0] + hi.a2 * v3;
        v2 = v->form[1] + hi.a2 * v->form[0] + hi.a3 * v3;
        v->form[0] = 2.0f * v1 - v->form[0];
        v->form[1] = 2.0f * v2 - v->form[1];
        y = y - (1.5f - 0.75f * k[2]) * v1 - v2;
        y = svf_low(&lo, &v->form[2], &v->form[3], y);
        e += de;
        out[i] += y * e;
    }
    v->fcut *= powf(0.965f, (float)n);
    if (v->fcut < 0.001f)
        v->fcut = 0.0f;
    v->ic1 = flush(v->ic1);
    v->ic2 = flush(v->ic2);
    for (i = 0; i < 4; i++)
        v->form[i] = flush(v->form[i]);
}
