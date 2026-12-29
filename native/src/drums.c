/* The drum kit. Every drum is worked out from scratch: sine waves that drop in
 * pitch for the thumps, filtered noise for the sizzles. A hit is worked out
 * once when its knobs change and then simply played back. Sample for sample
 * the same as core/audio/drums.gd. */
#include "sprocket.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

enum { D_KICK, D_SNARE, D_HAT, D_OPEN_HAT, D_CLAP, D_TOM, D_TICK, D_BELL };
static const float DEFAULTS[DRUMS][4] = {
    {0.5f, 0.32f, 0.4f, 0.9f}, {0.5f, 0.45f, 0.55f, 0.8f}, {0.5f, 0.3f, 0.5f, 0.55f}, {0.5f, 0.5f, 0.5f, 0.5f},
    {0.5f, 0.45f, 0.5f, 0.7f}, {0.45f, 0.5f, 0.3f, 0.8f}, {0.5f, 0.3f, 0.5f, 0.6f}, {0.5f, 0.45f, 0.5f, 0.55f},
};

void drums_init(drums_t *d)
{
    int i, len;
    memset(d, 0, sizeof *d);
    for (i = 0; i < DRUMS; i++) {
        float *b = drum_make(i, DEFAULTS[i], &len);
        d->pool[i].buf = b;
        d->pool[i].len = len;
        d->cur[i] = d->kind[i] = i;
        memcpy(d->params[i], DEFAULTS[i], sizeof DEFAULTS[i]);
        d->v[0][i].pos = d->v[1][i].pos = -1;
    }
}

/* Put a freshly made hit in place. A hit that is still ringing keeps the old
 * sound until it ends, so turning a knob never clicks. */
void drums_swap(drums_t *d, int drum, int kind, const float *p, float *buf, int len)
{
    int i, c, k, slot = -1;
    for (i = 0; i < HIT_POOL && slot < 0; i++) {
        int busy = 0;
        for (k = 0; k < DRUMS; k++) {
            busy |= d->cur[k] == i;
            for (c = 0; c < 2; c++)
                busy |= d->v[c][k].pos >= 0 && d->v[c][k].hit == i;
        }
        if (!busy)
            slot = i;
    }
    /* there are always more slots (32) than sounds in use (at most 8 + 16) */
    free(d->pool[slot].buf);
    d->pool[slot].buf = buf;
    d->pool[slot].len = len;
    d->cur[drum] = slot;
    d->kind[drum] = kind;
    memcpy(d->params[drum], p, 4 * sizeof(float));
}

void drums_trigger(drums_t *d, int drum, float vel, int origin)
{
    int i;
    if (drum < 0 || drum >= DRUMS)
        return;
    d->v[origin][drum].hit = d->cur[drum];
    d->v[origin][drum].pos = 0;
    d->v[origin][drum].gain = clampf(vel, 0.0f, 1.0f);
    d->flash[drum] = 1.0f;
    if (d->kind[drum] == 2 || d->kind[drum] == 19 || d->kind[drum] == 21)
        for (i = 0; i < DRUMS; i++)     /* a closed hat silences a ringing open hat, like the pedal */
            if (d->kind[i] == 3 || d->kind[i] == 20 || d->kind[i] == 22)
                d->v[0][i].pos = d->v[1][i].pos = -1;
}

int drum_is_kick(int kind) { return kind == 0 || (kind >= 8 && kind <= 13); }

void drums_panic(drums_t *d)
{
    int i;
    for (i = 0; i < DRUMS; i++)
        d->v[0][i].pos = d->v[1][i].pos = -1;
}

int drums_render(drums_t *d, float *out_played, float *out_seq, int n)
{
    int any = 0, c, k, i;
    for (c = 0; c < 2; c++) {
        float *out = c ? out_seq : out_played;
        for (k = 0; k < DRUMS; k++) {
            int p = d->v[c][k].pos, count;
            const hit_t *h;
            float g;
            if (p < 0)
                continue;
            any |= 1 << c;
            h = &d->pool[d->v[c][k].hit];
            g = d->v[c][k].gain;
            count = n < h->len - p ? n : h->len - p;
            for (i = 0; i < count; i++)
                out[i] += h->buf[p + i] * g;
            p += count;
            d->v[c][k].pos = p < h->len ? p : -1;
        }
    }
    return any;
}

/* ------------------------------------------------------------- making hits */

typedef struct { float *b; int n; } buf_t;
static buf_t make(double seconds)
{
    buf_t b;
    b.n = (int)(seconds * SRATE);
    b.b = calloc((size_t)b.n + 1, sizeof(float));
    return b;
}
static double rnd(pcg_t *r) { return pcg_randf(r); }

static buf_t kick(double tune, double dec, double tone, pcg_t *r)
{
    double tau = 0.07 + 0.4 * dec, f_end = 55.0 * tune, f_start = f_end * (3.0 + 6.0 * tone), ph = 0.0;
    buf_t o = make(tau * 5.0 + 0.05);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, f = f_end + (f_start - f_end) * exp(-t / 0.03), s;
        ph += TAU * f / SRATE;
        s = sin(ph) * exp(-t / tau);
        if (t < 0.004)
            s += (rnd(r) - 0.5) * tone * (1.0 - t / 0.004);
        o.b[i] = (float)tanh(s * 2.2);
    }
    return o;
}

static buf_t snare(double tune, double dec, double tone, pcg_t *r)
{
    double tau = 0.06 + 0.28 * dec, p1 = 0.0, p2 = 0.0, hp = 0.0, prev = 0.0, lpn = 0.0;
    buf_t o = make(tau * 5.0 + 0.05);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, body, w;
        p1 += TAU * 185.0 * tune * (1.0 + 0.5 * exp(-t / 0.01)) / SRATE;
        p2 += TAU * 331.0 * tune / SRATE;
        body = (sin(p1) + 0.5 * sin(p2)) * exp(-t / 0.085);
        w = rnd(r) * 2.0 - 1.0;
        hp = 0.86 * (hp + w - prev);
        prev = w;
        lpn += 0.55 * (hp - lpn);
        o.b[i] = (float)(body * (1.0 - tone * 0.7) + lpn * 1.4 * exp(-t / tau) * (0.35 + tone));
    }
    return o;
}

static buf_t hat(double tune, double tau, double tone, pcg_t *r)
{
    static const float F[6] = {205.3f, 304.4f, 369.6f, 522.7f, 540.0f, 800.0f};
    float ph[6] = {0};
    double hp1 = 0.0, hp2 = 0.0, prev1 = 0.0, prev2 = 0.0, mult = 2.1 * tune, c = 0.6 + 0.3 * tone;
    buf_t o = make(tau * 6.0 + 0.03);
    int i, q;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, m = 0.0, x;
        for (q = 0; q < 6; q++) {
            ph[q] = (float)(ph[q] + F[q] * mult / SRATE);
            if (ph[q] >= 1.0f)
                ph[q] = (float)(ph[q] - 1.0);
            m += ph[q] < 0.5f ? 1.0 : -1.0;
        }
        x = m / 6.0 + (rnd(r) - 0.5) * (0.6 + tone);
        hp1 = c * (hp1 + x - prev1);
        prev1 = x;
        hp2 = c * (hp2 + hp1 - prev2);
        prev2 = hp1;
        o.b[i] = (float)(hp2 * exp(-t / tau));
    }
    return o;
}

static buf_t clap(double tune, double dec, double tone, pcg_t *r)
{
    double tau = 0.05 + 0.25 * dec, fc = 1100.0 * tune * (0.7 + tone * 0.8), g = tan(PI * fc / SRATE), kq = 0.7;
    double a1 = 1.0 / (1.0 + g * (g + kq)), a2 = g * a1, a3 = g * a2, ic1 = 0.0, ic2 = 0.0;
    buf_t o = make(tau * 5.0 + 0.06);
    int i, b;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, e = 0.0, tt = t - 0.03, x, v1, v2, v3;
        for (b = 0; b < 3; b++) {
            double tb = t - b * 0.011;
            if (tb >= 0.0)
                e = fmax(e, exp(-tb / 0.006));
        }
        if (tt >= 0.0)
            e = fmax(e, exp(-tt / tau));
        x = rnd(r) * 2.0 - 1.0;
        v3 = x - ic2;
        v1 = a1 * ic1 + a2 * v3;
        v2 = ic2 + a2 * ic1 + a3 * v3;
        ic1 = 2.0 * v1 - ic1;
        ic2 = 2.0 * v2 - ic2;
        o.b[i] = (float)(v1 * e);
    }
    return o;
}

static buf_t tom(double tune, double dec, double tone, pcg_t *r)
{
    double tau = 0.1 + 0.45 * dec, f0 = 105.0 * tune, ph = 0.0;
    buf_t o = make(tau * 5.0 + 0.05);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, s;
        ph += TAU * f0 * (1.0 + 0.7 * exp(-t / 0.05)) / SRATE;
        s = sin(ph) * exp(-t / tau);
        if (t < 0.006)
            s += (rnd(r) - 0.5) * tone * (1.0 - t / 0.006);
        o.b[i] = (float)s;
    }
    return o;
}

static buf_t tick(double tune, double dec, double tone, pcg_t *r)
{
    double tau = 0.008 + 0.06 * dec, p1 = 0.0, p2 = 0.0;
    buf_t o = make(tau * 6.0 + 0.02);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, s;
        p1 += TAU * 1720.0 * tune / SRATE;
        p2 += TAU * 2540.0 * tune / SRATE;
        s = (sin(p1) + tone * sin(p2)) * exp(-t / tau);
        if (t < 0.001)
            s += (rnd(r) - 0.5) * 0.8;
        o.b[i] = (float)s;
    }
    return o;
}

static buf_t bell(double tune, double dec, double tone)
{
    double tau = 0.08 + 0.5 * dec, ph1 = 0.0, ph2 = 0.0, g = tan(PI * 850.0 * tune / SRATE), kq = 0.5 - 0.3 * tone;
    double a1 = 1.0 / (1.0 + g * (g + kq)), a2 = g * a1, a3 = g * a2, ic1 = 0.0, ic2 = 0.0;
    buf_t o = make(tau * 5.0 + 0.05);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, x, v1, v2, v3;
        ph1 += 540.0 * tune / SRATE;
        if (ph1 >= 1.0)
            ph1 -= 1.0;
        ph2 += 800.0 * tune / SRATE;
        if (ph2 >= 1.0)
            ph2 -= 1.0;
        x = (ph1 < 0.5 ? 1.0 : -1.0) + (ph2 < 0.5 ? 1.0 : -1.0);
        v3 = x - ic2;
        v1 = a1 * ic1 + a2 * v3;
        v2 = ic2 + a2 * ic1 + a3 * v3;
        ic1 = 2.0 * v1 - ic1;
        ic2 = 2.0 * v2 - ic2;
        o.b[i] = (float)(v1 * (0.4 * exp(-t / 0.012) + 0.6 * exp(-t / tau)));
    }
    return o;
}

/* kinds 0 to 7 are the original drums below, the others are in drumkinds.c */
float *drum_make(int drum, const float *p, int *len)
{
    double tune = pow(2.0, (clampf(p[0], 0.0f, 1.0f) - 0.5) * 2.0), dec = clampf(p[1], 0.0f, 1.0f), tone = clampf(p[2], 0.0f, 1.0f), peak = 0.0001, g;
    pcg_t r;
    buf_t o;
    int i, fade;
    pcg_seed(&r, (uint64_t)(1000 + drum));
    switch (drum) {
    case D_KICK: o = kick(tune, dec, tone, &r); break;
    case D_SNARE: o = snare(tune, dec, tone, &r); break;
    case D_HAT: o = hat(tune, 0.018 + 0.09 * dec, tone, &r); break;
    case D_OPEN_HAT: o = hat(tune, 0.12 + 0.6 * dec, tone, &r); break;
    case D_CLAP: o = clap(tune, dec, tone, &r); break;
    case D_TOM: o = tom(tune, dec, tone, &r); break;
    case D_TICK: o = tick(tune, dec, tone, &r); break;
    case D_BELL: o = bell(tune, dec, tone); break;
    default: o.b = drum_kind_make(drum, tune, dec, tone, &o.n); break;
    }
    for (i = 0; i < o.n; i++)
        peak = fmax(peak, fabs(o.b[i]));
    g = 0.9 / peak * clampf(p[3], 0.0f, 1.0f) * clampf(p[3], 0.0f, 1.0f) * 0.85;
    for (i = 0; i < o.n; i++)
        o.b[i] = (float)(o.b[i] * g);
    fade = o.n < 256 ? o.n : 256;
    for (i = 0; i < fade; i++)
        o.b[o.n - 1 - i] = (float)(o.b[o.n - 1 - i] * ((double)i / fade));
    *len = o.n;
    return o.b;
}
