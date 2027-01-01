/* More drums: thirty-two kinds next to the original eight (drums.c). Every one
 * is worked out from sines, noise and filters; nothing is sampled.
 *
 * tune: 1 = as designed, 2 = an octave up. dec and tone: 0 to 1. */
#include "sprocket.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

typedef struct { float *b; int n; } buf_t;
typedef struct { double ic1, ic2; } mem_t;

static buf_t make(double seconds)
{
    buf_t b;
    b.n = (int)(seconds * SRATE);
    b.b = calloc((size_t)b.n + 1, sizeof(float));
    return b;
}
static double white(pcg_t *r) { return pcg_randf(r) * 2.0 - 1.0; }
static double fall(double t, double tau) { return exp(-t / tau); }

/* a filter for one sample: what 0 low, 1 band, 2 high */
static double filt(mem_t *m, double x, double fc, double damping, int what)
{
    double g = tan(PI * clampd(fc, 10.0, SRATE * 0.45) / SRATE), a1 = 1.0 / (1.0 + g * (g + damping));
    double v3 = x - m->ic2, v1 = a1 * m->ic1 + g * a1 * v3, v2 = m->ic2 + g * a1 * m->ic1 + g * g * a1 * v3;
    m->ic1 = 2.0 * v1 - m->ic1;
    m->ic2 = 2.0 * v2 - m->ic2;
    return what == 0 ? v2 : what == 1 ? v1 * damping : x - damping * v1 - v2;
}

/* six square waves that share no common rhythm: the metal in a machine's cymbals */
static double metal(double *ph, double mult)
{
    static const double F[6] = {205.3, 304.4, 369.6, 522.7, 540.0, 800.0};
    double m = 0.0;
    int q;
    for (q = 0; q < 6; q++) {
        ph[q] += F[q] * mult / SRATE;
        ph[q] -= floor(ph[q]);
        m += ph[q] < 0.5 ? 1.0 : -1.0;
    }
    return m / 6.0;
}

/* ------------------------------------------------------------------ kicks */

static buf_t boom(double tune, double dec, double tone, pcg_t *r)          /* long and round */
{
    double tau = 0.12 + 1.0 * dec * dec, f0 = 49.0 * tune, ph = 0.0;
    buf_t o = make(tau * 4.5 + 0.05);
    int i;
    (void)r;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, s;
        ph += TAU * f0 * (1.0 + 1.6 * fall(t, 0.007) + 0.25 * fall(t, 0.06)) / SRATE;
        s = sin(ph) * fall(t, tau) + (0.25 + tone) * 0.6 * fall(t, 0.003);
        o.b[i] = (float)tanh(s * (1.1 + 2.4 * tone));
    }
    return o;
}

static buf_t punch(double tune, double dec, double tone, pcg_t *r)          /* a knock, then a body */
{
    double tau = 0.04 + 0.34 * dec, f0 = 52.0 * tune, ph = 0.0, g;
    mem_t m = {0};
    buf_t o = make(tau * 5.0 + 0.05);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, s;
        ph += TAU * f0 * (1.0 + 4.4 * fall(t, 0.024) + 5.0 * fall(t, 0.0045)) / SRATE;
        s = sin(ph) * (t < 0.03 ? 1.0 : fall(t - 0.03, tau));
        g = filt(&m, white(r), 3200.0, 1.2, 0) * fall(t, 0.005);
        s += g * (0.35 + 1.5 * tone);
        o.b[i] = (float)tanh(s * 2.1);
    }
    return o;
}

static buf_t knock(double tune, double dec, double tone, pcg_t *r)          /* small and dry */
{
    double tau = 0.035 + 0.2 * dec, p1 = 0.0, p2 = 0.0;
    mem_t m = {0};
    buf_t o = make(tau * 6.0 + 0.04);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, s;
        p1 += TAU * 64.0 * tune * (1.0 + 1.6 * fall(t, 0.012)) / SRATE;
        p2 += TAU * 178.0 * tune * (1.0 + 0.6 * fall(t, 0.01)) / SRATE;
        s = sin(p1) * fall(t, tau) + 0.45 * sin(p2) * fall(t, tau * 0.4);
        s += filt(&m, white(r), 2600.0, 1.1, 0) * fall(t, 0.004) * (0.4 + 1.6 * tone);
        o.b[i] = (float)tanh(s * 1.7);
    }
    return o;
}

static buf_t hard(double tune, double dec, double tone, pcg_t *r)           /* overdriven until its tail is a note */
{
    double tau = 0.09 + 0.55 * dec, f0 = 52.0 * tune, ph = 0.0, push = 2.0 + 9.0 * tone;
    mem_t m = {0}, h = {0};
    buf_t o = make(tau * 4.0 + 0.05);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, s, e = t < 0.05 ? 1.0 : fall(t - 0.05, tau);
        ph += TAU * f0 * (1.0 + 6.5 * fall(t, 0.017) + 0.9 * fall(t, 0.07)) / SRATE;
        s = sin(ph) * e + white(r) * 0.35 * fall(t, 0.004);
        s = tanh(s * push);
        s = tanh((s + 0.25 * e) * (1.0 + push * 0.5));
        s = filt(&m, s, 900.0 + 5200.0 * tone, 1.1, 0);
        o.b[i] = (float)filt(&h, s, 34.0, 1.2, 2);
    }
    return o;
}

static buf_t stomp(double tune, double dec, double tone, pcg_t *r)          /* a kick with a rumbling room under it */
{
    double f0 = 47.0 * tune, ph = 0.0, tail = 0.12 + 0.36 * dec;
    mem_t a = {0}, b = {0}, c = {0};
    buf_t o = make(0.55 + tail * 1.5);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, k, rum, swell;
        ph += TAU * f0 * (1.0 + 4.0 * fall(t, 0.02) + 2.5 * fall(t, 0.004)) / SRATE;
        k = tanh(sin(ph) * (t < 0.04 ? 1.0 : fall(t - 0.04, 0.075)) * (1.8 + 3.0 * tone) + white(r) * 0.4 * fall(t, 0.003));
        swell = (1.0 - fall(t, 0.09)) * fall(t, tail);
        rum = filt(&b, filt(&a, white(r), f0 * 1.05, 0.35, 0), f0 * 2.4, 1.0, 0);
        o.b[i] = (float)(k + filt(&c, tanh(rum * 14.0), 26.0, 1.2, 2) * swell * (0.35 + 1.1 * dec));
    }
    return o;
}

static buf_t dust_kick(double tune, double dec, double tone, pcg_t *r)      /* as if lifted off an old record */
{
    double tau = 0.05 + 0.16 * dec, ph = 0.0, hold = 0.0;
    mem_t m = {0}, room = {0};
    buf_t o = make(tau * 5.0 + 0.1);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, s;
        ph += TAU * 72.0 * tune * (1.0 + 1.1 * fall(t, 0.016)) / SRATE;
        s = sin(ph) * fall(t, tau) + 0.35 * sin(ph * 2.02) * fall(t, 0.03) + filt(&m, white(r), 2400.0, 0.9, 1) * 1.6 * fall(t, 0.008) * (0.3 + tone);
        s += filt(&room, white(r), 700.0, 1.0, 1) * 0.22 * fall(t, 0.07);
        if (i % 2 == 0)
            hold = round(tanh(s * 1.5) * 90.0) / 90.0;
        o.b[i] = (float)hold;
    }
    return o;
}

/* ----------------------------------------------------------------- snares */

static buf_t snap(double tune, double dec, double tone, pcg_t *r)
{
    double tau = 0.05 + 0.22 * dec, p1 = 0.0, p2 = 0.0;
    mem_t m = {0};
    buf_t o = make(tau * 5.0 + 0.08);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, body;
        p1 += TAU * 238.0 * tune / SRATE;
        p2 += TAU * 476.0 * tune / SRATE;
        body = sin(p1) * fall(t, 0.055) + 0.6 * sin(p2) * fall(t, 0.028);
        o.b[i] = (float)(body * (1.1 - 0.7 * tone) + filt(&m, white(r), 1900.0, 0.9, 2) * fall(t, tau) * (0.25 + 0.9 * tone));
    }
    return o;
}

static buf_t buzz(double tune, double dec, double tone, pcg_t *r)
{
    double tau = 0.05 + 0.2 * dec, p1 = 0.0, p2 = 0.0;
    mem_t lo = {0}, hi = {0};
    buf_t o = make(tau * 5.0 + 0.08);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, body, w = white(r), n;
        p1 += TAU * 186.0 * tune * (1.0 + 0.7 * fall(t, 0.012)) / SRATE;
        p2 += TAU * 332.0 * tune * (1.0 + 0.5 * fall(t, 0.010)) / SRATE;
        body = sin(p1) * fall(t, 0.07) + 0.55 * sin(p2) * fall(t, 0.045);
        n = filt(&lo, w, 5200.0, 0.8, 0) * fall(t, tau) * 0.7 + filt(&hi, w, 2600.0, 0.8, 2) * fall(t, tau * 0.7) * 0.9;
        o.b[i] = (float)tanh((body * (1.2 - 0.6 * tone) + n * (0.35 + 1.0 * tone)) * 1.5);
    }
    return o;
}

static buf_t rim(double tune, double dec, double tone, pcg_t *r)
{
    double tau = 0.006 + 0.03 * dec, p1 = 0.0, p2 = 0.0;
    mem_t m = {0};
    buf_t o = make(tau * 7.0 + 0.02);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, s;
        p1 += TAU * 455.0 * tune / SRATE;
        p2 += TAU * 1667.0 * tune / SRATE;
        s = (sin(p1) + (0.5 + tone) * sin(p2)) * fall(t, tau) + white(r) * 0.4 * fall(t, 0.0012);
        o.b[i] = (float)filt(&m, tanh(s * 2.5), 320.0, 1.0, 2);
    }
    return o;
}

static buf_t dust_snare(double tune, double dec, double tone, pcg_t *r)     /* a real drum in a small room, badly recorded */
{
    double tau = 0.06 + 0.17 * dec, p[3] = {0}, hold = 0.0;
    mem_t a = {0}, b = {0}, c = {0};
    buf_t o = make(tau * 5.0 + 0.1);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, w = white(r), s;
        p[0] += TAU * 196.0 * tune * (1.0 + 0.25 * fall(t, 0.01)) / SRATE;
        p[1] += TAU * 287.0 * tune / SRATE;
        p[2] += TAU * 431.0 * tune / SRATE;
        s = sin(p[0]) * fall(t, 0.06) + 0.45 * sin(p[1]) * fall(t, 0.05) + 0.25 * sin(p[2]) * fall(t, 0.03);
        s += (filt(&a, w, 2100.0, 0.7, 1) * 1.5 + filt(&b, w, 5200.0, 0.7, 1) * 1.2) * fall(t, tau) * (0.5 + 0.8 * tone);
        s += filt(&c, white(r), 900.0, 1.1, 1) * 0.35 * fall(t, 0.11);
        if (i % 2 == 0)
            hold = round(tanh(s * 1.4) * 110.0) / 110.0;
        o.b[i] = (float)hold;
    }
    return o;
}

static buf_t big_snare(double tune, double dec, double tone, pcg_t *r)      /* a great hall, with the door slammed shut */
{
    double shut = 0.14 + 0.3 * dec, p1 = 0.0, hall[1700] = {0}, lp = 0.0;
    mem_t m = {0};
    buf_t o = make(shut + 0.08);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, s, w = white(r), h;
        p1 += TAU * 180.0 * tune * (1.0 + 0.6 * fall(t, 0.014)) / SRATE;
        s = sin(p1) * fall(t, 0.09) + filt(&m, w, 1500.0 + 1800.0 * tone, 0.8, 2) * fall(t, 0.09) * 0.9;
        h = hall[i % 1700];
        lp += 0.5 * (h - lp);
        hall[i % 1700] = s * 0.5 + white(r) * fabs(s) * 0.4 + lp * 0.82;
        s = tanh((s + h * 0.9) * 1.4);
        o.b[i] = (float)(s * (t < shut ? 1.0 : fall(t - shut, 0.012)));
    }
    return o;
}

/* ---------------------------------------------------------------- cymbals */

static buf_t tin(double tune, double tau, double tone, pcg_t *r)
{
    double ph[6] = {0};
    mem_t a = {0}, b = {0};
    buf_t o = make(tau * 6.0 + 0.02);
    int i;
    (void)r;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, x = metal(ph, 1.0 * tune);
        x = filt(&a, x, 6200.0 + 2600.0 * tone, 0.55, 1);
        x = filt(&b, x, 5200.0, 1.0, 2);
        o.b[i] = (float)(tanh(x * 3.0) * fall(t, tau));
    }
    return o;
}

static buf_t crisp(double tune, double tau, double tone, pcg_t *r)
{
    double ph[6] = {0};
    mem_t a = {0}, b = {0};
    buf_t o = make(tau * 6.0 + 0.02);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, x = metal(ph, 3.7 * tune) * 0.5 + white(r) * 0.9;
        x = filt(&a, x, 7000.0 * (0.7 + 0.6 * tone), 0.8, 2);
        x = filt(&b, x, 12500.0, 0.9, 0);
        o.b[i] = (float)(x * (0.35 * fall(t, 0.004) + fall(t, tau)));
    }
    return o;
}

static buf_t shaker(double tune, double dec, double tone, pcg_t *r)
{
    double rise = 0.012 + 0.03 * dec, tau = 0.02 + 0.07 * dec;
    mem_t a = {0};
    buf_t o = make(rise + tau * 6.0);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, e = t < rise ? pow(t / rise, 1.6) : fall(t - rise, tau);
        o.b[i] = (float)(filt(&a, white(r), (4200.0 + 4200.0 * tone) * tune, 0.75, 1) * e * (0.75 + 0.25 * fabs(white(r))));
    }
    return o;
}

static buf_t ride(double tune, double dec, double tone, pcg_t *r)
{
    double ph[6] = {0}, p1 = 0.0, p2 = 0.0, tau = 0.25 + 1.1 * dec;
    mem_t a = {0}, b = {0};
    buf_t o = make(tau * 4.0 + 0.05);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, x = metal(ph, 2.63 * tune) + white(r) * 0.25, ping;
        p1 += TAU * 3170.0 * tune / SRATE;
        p2 += TAU * 4730.0 * tune / SRATE;
        ping = (sin(p1) + 0.7 * sin(p2)) * fall(t, 0.05 + 0.14 * dec) * (0.25 + 0.7 * tone);
        x = filt(&a, x, 5600.0, 0.7, 2) * fall(t, tau) * 0.6 + filt(&b, x, 3900.0, 0.4, 1) * fall(t, tau * 0.6) * 0.5;
        o.b[i] = (float)(x + ping + white(r) * 0.3 * fall(t, 0.002));
    }
    return o;
}

static buf_t crash(double tune, double dec, double tone, pcg_t *r)
{
    double ph[6] = {0}, tau = 0.3 + 1.0 * dec;
    mem_t a = {0}, b = {0}, c = {0};
    buf_t o = make(tau * 3.6 + 0.05);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, w = white(r), x = metal(ph, 2.17 * tune) * 0.7 + w;
        x = filt(&a, x, 3000.0 + 2400.0 * tone, 0.8, 2) * (0.5 * fall(t, 0.05) + fall(t, tau)) + filt(&b, w, 1500.0 * tune, 0.8, 1) * 0.6 * fall(t, 0.12);
        o.b[i] = (float)filt(&c, x, 14000.0 - 7000.0 * (1.0 - fall(t, tau * 1.5)), 1.0, 0);
    }
    return o;
}

static buf_t tambourine(double tune, double dec, double tone, pcg_t *r)
{
    static const double F[5] = {5400.0, 6700.0, 7900.0, 9300.0, 10900.0};
    double tau = 0.03 + 0.16 * dec, ph[5] = {0};
    mem_t a = {0};
    buf_t o = make(tau * 5.0 + 0.06);
    int i, q;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, x = 0.0, e = fall(t, tau) + 0.7 * (t > 0.022 ? fall(t - 0.022, tau * 0.8) : 0.0) + 0.4 * (t > 0.041 ? fall(t - 0.041, tau) : 0.0);
        for (q = 0; q < 5; q++) {
            ph[q] += TAU * F[q] * tune / SRATE;
            x += sin(ph[q] + 0.5 * sin(ph[q] * 0.317));
        }
        o.b[i] = (float)((x * 0.2 * (0.5 + tone) + filt(&a, white(r), 7200.0, 0.8, 2) * 0.8) * e);
    }
    return o;
}

/* ------------------------------------------------------------------ hands */

static buf_t fingers(double tune, double dec, double tone, pcg_t *r)
{
    double tau = 0.012 + 0.05 * dec;
    mem_t a = {0}, b = {0};
    buf_t o = make(tau * 7.0 + 0.09);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, w = white(r), e = 0.35 * fall(t, 0.0025) + (t > 0.013 ? fall(t - 0.013, tau) : 0.0);
        o.b[i] = (float)((filt(&a, w, 2300.0 * tune, 0.28, 1) * 2.2 + filt(&b, w, 5100.0 * tune, 0.5, 1) * tone) * e);
    }
    return o;
}

static buf_t stack(double tune, double dec, double tone, pcg_t *r)          /* many hands, and the room they are in */
{
    double tau = 0.05 + 0.22 * dec;
    mem_t a = {0}, b = {0}, c = {0};
    buf_t o = make(tau * 5.0 + 0.1);
    int i, q;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, w = white(r), e = 0.0, x;
        for (q = 0; q < 4; q++)
            if (t >= q * 0.0095)
                e = fmax(e, fall(t - q * 0.0095, q == 3 ? 0.03 : 0.0045));
        x = filt(&a, w, 1050.0 * tune, 0.5, 1) * 1.4 + filt(&b, w, 2300.0 * tune, 0.8, 1) * (0.4 + tone);
        o.b[i] = (float)tanh((x * e + filt(&c, white(r), 1300.0 * tune, 0.9, 1) * 0.55 * fall(t, tau) * (t > 0.02 ? 1.0 : t / 0.02)) * 1.6);
    }
    return o;
}

/* ------------------------------------------------------------- percussion */

static buf_t conga(double tune, double dec, double tone, pcg_t *r)
{
    double tau = 0.05 + 0.25 * dec, p1 = 0.0, p2 = 0.0;
    mem_t a = {0};
    buf_t o = make(tau * 5.0 + 0.05);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE;
        p1 += TAU * 218.0 * tune * (1.0 + 0.12 * fall(t, 0.02)) / SRATE;
        p2 += TAU * 218.0 * 2.41 * tune / SRATE;
        o.b[i] = (float)(sin(p1) * fall(t, tau) + 0.35 * sin(p2) * fall(t, tau * 0.3) + filt(&a, white(r), 2600.0, 0.8, 1) * (0.3 + 1.4 * tone) * fall(t, 0.007));
    }
    return o;
}

static buf_t clave(double tune, double dec, double tone)
{
    double tau = 0.012 + 0.06 * dec, p = 0.0;
    buf_t o = make(tau * 7.0 + 0.02);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE;
        p += TAU * 2480.0 * tune / SRATE;
        o.b[i] = (float)((sin(p) + tone * 0.6 * sin(p * 2.76)) * fall(t, tau) * (1.0 - fall(t, 0.0004)));
    }
    return o;
}

static buf_t wood(double tune, double dec, double tone, pcg_t *r)
{
    double tau = 0.016 + 0.07 * dec, p1 = 0.0, p2 = 0.0;
    buf_t o = make(tau * 6.0 + 0.02);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE;
        p1 += TAU * 612.0 * tune / SRATE;
        p2 += TAU * 1490.0 * tune / SRATE;
        o.b[i] = (float)tanh((sin(p1) * fall(t, tau) + (0.4 + tone) * sin(p2) * fall(t, tau * 0.4) + white(r) * 0.3 * fall(t, 0.0015)) * 1.4);
    }
    return o;
}

static buf_t zap(double tune, double dec, double tone)
{
    double tau = 0.03 + 0.22 * dec, p = 0.0;
    buf_t o = make(tau * 4.5 + 0.04);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, s;
        p += TAU * tune * (70.0 + (1800.0 + 5200.0 * tone) * fall(t, tau * 0.32)) / SRATE;
        s = sin(p);
        o.b[i] = (float)(tanh(s * (1.0 + 3.0 * tone)) * fall(t, tau));
    }
    return o;
}

static buf_t blip(double tune, double dec, double tone)
{
    double len = 0.03 + 0.16 * dec, p = 0.0, y = 0.0;
    buf_t o = make(len + 0.02);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, f = t < len * 0.4 ? 880.0 : 1318.5, w = 0.5 - 0.35 * tone, s;
        p += f * tune / SRATE;
        p -= floor(p);
        s = (p < w ? 1.0 : -1.0) - (2.0 * w - 1.0);     /* (a narrow pulse leans to one side; stand it up) */
        y += 0.6 * (s - y);
        o.b[i] = (float)(y * (t < len ? 1.0 : fall(t - len, 0.003)) * (0.35 + 0.65 * fall(t, len * 0.6)));
    }
    return o;
}

static buf_t clang(double tune, double dec, double tone)
{
    double tau = 0.05 + 0.5 * dec, p1 = 0.0, p2 = 0.0;
    buf_t o = make(tau * 4.5 + 0.03);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE;
        p1 += TAU * 517.0 * tune / SRATE;
        p2 += TAU * 517.0 * 2.76 * tune / SRATE;
        o.b[i] = (float)(sin(p1 + (1.5 + 7.0 * tone) * fall(t, tau * 0.6) * sin(p2 + 1.2 * sin(p2 * 0.731))) * fall(t, tau));
    }
    return o;
}

static buf_t blast(double tune, double dec, double tone, pcg_t *r)          /* white noise and a thud: something heavy has landed */
{
    double tau = 0.15 + 0.9 * dec, ph = 0.0;
    mem_t a = {0};
    buf_t o = make(tau * 4.0 + 0.05);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, s;
        ph += TAU * 44.0 * tune * (1.0 + 2.6 * fall(t, 0.05)) / SRATE;
        s = sin(ph) * fall(t, tau * 0.8) + filt(&a, white(r), (500.0 + 9000.0 * tone) * (0.12 + 0.88 * fall(t, tau * 0.6)), 0.9, 0) * 1.1 * fall(t, tau * 0.7);
        o.b[i] = (float)tanh(s * 1.6);
    }
    return o;
}

static buf_t fall_down(double tune, double dec, double tone)                /* a low note falling out of the bottom */
{
    double len = 0.5 + 2.0 * dec, ph = 0.0;
    buf_t o = make(len);
    int i;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, u = t / len;
        ph += TAU * tune * (26.0 + 92.0 * pow(1.0 - u, 2.2)) / SRATE;
        o.b[i] = (float)(tanh(sin(ph) * (1.1 + 4.0 * tone)) * (1.0 - fall(t, 0.004)) * pow(1.0 - u, 0.7));
    }
    return o;
}

static buf_t backwards(double tune, double dec, double tone, pcg_t *r)      /* a crash cymbal, played from its end */
{
    buf_t o = crash(tune, 0.05 + 0.6 * dec, tone, r);
    int i;
    for (i = 0; i < o.n / 2; i++) {
        float t = o.b[i];
        o.b[i] = o.b[o.n - 1 - i];
        o.b[o.n - 1 - i] = t;
    }
    return o;
}

static buf_t stab(double tune, double dec, double tone, pcg_t *r)           /* one short minor chord, the kind raves were built on */
{
    static const double N[5] = {1.0, 1.1892, 1.4983, 2.0, 2.3784};
    double tau = 0.06 + 0.35 * dec, ph[10];
    mem_t a = {0}, b = {0};
    buf_t o = make(tau * 5.0 + 0.04);
    int i, q;
    for (q = 0; q < 10; q++)
        ph[q] = pcg_randf(r);
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, x = 0.0, e = (1.0 - fall(t, 0.0015)) * fall(t, tau);
        for (q = 0; q < 10; q++) {
            double inc = 220.0 * tune * N[q / 2] * (q & 1 ? 1.006 : 0.995) / SRATE, p, y;
            ph[q] += inc;
            ph[q] -= floor(ph[q]);
            p = ph[q];
            y = 2.0 * p - 1.0;
            if (p < inc)                /* round the corner off, or it would hiss */
                y -= (2.0 * p / inc - p * p / (inc * inc) - 1.0);
            else if (p > 1.0 - inc)
                y -= ((p - 1.0) / inc) * ((p - 1.0) / inc) + 2.0 * (p - 1.0) / inc + 1.0;
            x += y;
        }
        x = filt(&a, x * 0.18, 350.0 + (900.0 + 7000.0 * tone) * fall(t, tau * 0.7), 0.7, 0);
        o.b[i] = (float)(tanh(filt(&b, x, 140.0, 1.2, 2) * 1.8) * e);
    }
    return o;
}

static buf_t shout(double tune, double dec, double tone, pcg_t *r)          /* a crowd's "hey" */
{
    static const double F0[3][4] = {{420.0, 1850.0, 2600.0, 3400.0}, {480.0, 1700.0, 2500.0, 3400.0}, {330.0, 2100.0, 2850.0, 3600.0}};
    double len = 0.12 + 0.22 * dec, ph[4] = {0.1, 0.4, 0.6, 0.9};
    mem_t m[4] = {{0}};
    buf_t o = make(len + 0.12);
    int i, q;
    for (i = 0; i < o.n; i++) {
        double t = (double)i / SRATE, u = clampd(t / len, 0.0, 1.0), src = 0.0, y = 0.0, e;
        double pitch = 205.0 * tune * (1.0 + 0.16 * sin(PI * u) - 0.12 * u);
        for (q = 0; q < 4; q++) {
            ph[q] += pitch * (1.0 + (q - 1.5) * 0.03) / SRATE;
            ph[q] -= floor(ph[q]);
            src += 1.0 - 2.0 * ph[q];
        }
        src = src * 0.22 + white(r) * (0.12 + 0.5 * tone + 0.8 * fall(t, 0.02));
        for (q = 0; q < 4; q++) {
            double a = F0[u < 0.5 ? 0 : 1][q], b = F0[u < 0.5 ? 1 : 2][q], v = u < 0.5 ? u * 2.0 : u * 2.0 - 1.0;
            y += filt(&m[q], src, (a + (b - a) * v) * pow(tune, 0.25), 0.16 + 0.03 * q, 1) * (q == 0 ? 1.0 : 0.75 - 0.13 * q) * 6.0;
        }
        e = (1.0 - fall(t, 0.008)) * (t < len ? 1.0 : fall(t - len, 0.022));
        o.b[i] = (float)(tanh(y * 1.2) * e);
    }
    return o;
}

float *drum_kind_make(int kind, double tune, double dec, double tone, int *len)
{
    pcg_t r;
    buf_t o;
    pcg_seed(&r, (uint64_t)(1000 + kind));
    switch (kind) {
    case 8: o = boom(tune, dec, tone, &r); break;
    case 9: o = punch(tune, dec, tone, &r); break;
    case 10: o = knock(tune, dec, tone, &r); break;
    case 11: o = hard(tune, dec, tone, &r); break;
    case 12: o = stomp(tune, dec, tone, &r); break;
    case 13: o = dust_kick(tune, dec, tone, &r); break;
    case 14: o = snap(tune, dec, tone, &r); break;
    case 15: o = buzz(tune, dec, tone, &r); break;
    case 16: o = rim(tune, dec, tone, &r); break;
    case 17: o = dust_snare(tune, dec, tone, &r); break;
    case 18: o = big_snare(tune, dec, tone, &r); break;
    case 19: o = tin(tune, 0.012 + 0.07 * dec, tone, &r); break;
    case 20: o = tin(tune, 0.09 + 0.5 * dec, tone, &r); break;
    case 21: o = crisp(tune, 0.01 + 0.06 * dec, tone, &r); break;
    case 22: o = crisp(tune, 0.07 + 0.42 * dec, tone, &r); break;
    case 23: o = shaker(tune, dec, tone, &r); break;
    case 24: o = ride(tune, dec, tone, &r); break;
    case 25: o = crash(tune, dec, tone, &r); break;
    case 26: o = tambourine(tune, dec, tone, &r); break;
    case 27: o = fingers(tune, dec, tone, &r); break;
    case 28: o = stack(tune, dec, tone, &r); break;
    case 29: o = conga(tune, dec, tone, &r); break;
    case 30: o = clave(tune, dec, tone); break;
    case 31: o = wood(tune, dec, tone, &r); break;
    case 32: o = zap(tune, dec, tone); break;
    case 33: o = blip(tune, dec, tone); break;
    case 34: o = clang(tune, dec, tone); break;
    case 35: o = blast(tune, dec, tone, &r); break;
    case 36: o = fall_down(tune, dec, tone); break;
    case 37: o = backwards(tune, dec, tone, &r); break;
    case 38: o = stab(tune, dec, tone, &r); break;
    default: o = shout(tune, dec, tone, &r); break;
    }
    *len = o.n;
    return o.b;
}
