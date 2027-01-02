/* The effects a sound can have, and the Space reverb. Echo, chorus, crush, sweep
 * and the reverb are the same sums as core/audio/fx.gd and core/audio/reverb.gd. */
#include "sprocket.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

void sfx_init(sfx_t *f)
{
    memset(f, 0, sizeof *f);
    f->line = calloc(SFX_LINE, sizeof(float));
    f->bpm = 100.0;
}

void sfx_set_type(sfx_t *f, int type)
{
    type = clampi(type, 0, SFX_COUNT - 1);
    if (type == f->type)
        return;
    f->type = type;
    sfx_hush(f);
}

/* forget everything that still rings */
void sfx_hush(sfx_t *f)
{
    memset(f->line, 0, SFX_LINE * sizeof(float));
    f->lp = f->ic1 = f->ic2 = f->last = f->hold = f->gate = 0.0f;
    memset(f->ap, 0, sizeof f->ap);
    memset(f->bp, 0, sizeof f->bp);
    f->lfo = f->hold_count = 0.0;
    f->w = 0;                           /* where it writes matters too: the chorus reads between two samples */
    f->tail = 0;
}

static void echo(sfx_t *f, float *buf, int n)
{
    static const float DIVS[6] = {0.25f, 0.5f, 0.75f, 1.0f, 1.5f, 2.0f};
    double div = DIVS[clampi((int)(f->p[0] * 6.0f), 0, 5)];
    int delay = clampi((int)(div * 60.0 / f->bpm * SRATE), 64, SFX_LINE - 256), i;
    float fb = f->p[1] * 0.92f, a = 0.08f + 0.92f * f->p[2] * f->p[2], mix = f->p[3], lp = f->lp;
    uint32_t w = f->w, r = (w - (uint32_t)delay) & SFX_MASK;
    for (i = 0; i < n; i++) {
        float x = buf[i];
        lp += a * (f->line[r] - lp);
        f->line[w] = x + lp * fb;
        r = (r + 1) & SFX_MASK;
        w = (w + 1) & SFX_MASK;
        buf[i] = x + lp * mix;
    }
    f->w = w;
    f->lp = flush(lp);
}

static void chorus(sfx_t *f, float *buf, int n)
{
    double rate = 0.1 * pow(60.0, f->p[0]), base = (0.004 + 0.02 * f->p[2]) * SRATE, depth = f->p[1] * 0.004 * SRATE;
    double d, dd, l0 = sin(f->lfo);
    float mix = f->p[3] * 0.5f;
    uint32_t w = f->w;
    int i;
    f->lfo += TAU * rate * n / SRATE;
    if (f->lfo > TAU)
        f->lfo -= TAU;
    d = base + depth * l0;
    dd = (base + depth * sin(f->lfo) - d) / n;
    for (i = 0; i < n; i++) {
        float x = buf[i], y;
        double rp;
        int i0;
        f->line[w] = x;
        d += dd;
        rp = (double)w - d;
        if (rp < 0.0)
            rp += SFX_LINE;
        i0 = (int)rp;
        y = f->line[i0];
        y += (f->line[(i0 + 1) & SFX_MASK] - y) * (float)(rp - i0);
        w = (w + 1) & SFX_MASK;
        buf[i] = x * (1.0f - mix * 0.4f) + y * mix * 1.4f;
    }
    f->w = w;
}

static void crush(sfx_t *f, float *buf, int n)
{
    double levels = pow(2.0, 1.5 + f->p[0] * 10.0), step = pow(f->p[1], 2.0) * 0.98 + 0.02, drive = 1.0 + f->p[2] * 8.0;
    float mix = f->p[3];
    int i;
    for (i = 0; i < n; i++) {
        float x = buf[i];
        f->hold_count += step;
        if (f->hold_count >= 1.0) {
            f->hold_count -= 1.0;
            f->hold = (float)(round(clampd(x * drive, -1.0, 1.0) * levels) / levels / sqrt(drive));
        }
        buf[i] = x + (f->hold - x) * mix;
    }
}

static void sweep(sfx_t *f, float *buf, int n)
{
    double rate = 0.05 * pow(200.0, f->p[0]), fc, g, kq = 0.35;
    float a1, a2, a3, mix = f->p[3], ic1 = f->ic1, ic2 = f->ic2;
    int i;
    f->lfo += TAU * rate * n / SRATE;
    if (f->lfo > TAU)
        f->lfo -= TAU;
    fc = clampd(150.0 * pow(2.0, f->p[2] * 6.0 + sin(f->lfo) * f->p[1] * 3.0), 40.0, SRATE * 0.45);
    g = tan(PI * fc / SRATE);
    a1 = (float)(1.0 / (1.0 + g * (g + kq)));
    a2 = (float)(g * a1);
    a3 = (float)(g * a2);
    for (i = 0; i < n; i++) {
        float x = buf[i], v3 = x - ic2, v1 = a1 * ic1 + a2 * v3, v2 = ic2 + a2 * ic1 + a3 * v3;
        ic1 = 2.0f * v1 - ic1;
        ic2 = 2.0f * v2 - ic2;
        buf[i] = x + (v2 * 0.8f - x) * mix;
    }
    f->ic1 = flush(ic1);
    f->ic2 = flush(ic2);
}

/* six filters that shift time instead of loudness; where they cancel, a notch wanders through the sound */
static void phaser(sfx_t *f, float *buf, int n)
{
    double rate = 0.04 * pow(120.0, f->p[0]);
    float fb = f->p[2] * 0.85f, mix = f->p[3] * 0.5f, a, da, last = f->last;
    int i, q;
    double hz = 180.0 * pow(2.0, 2.6 + (0.4 + 2.0 * f->p[1]) * sin(f->lfo)), g = tan(PI * clampd(hz, 60.0, 9000.0) / SRATE);
    a = (float)((g - 1.0) / (g + 1.0));
    f->lfo += TAU * rate * n / SRATE;
    if (f->lfo > TAU)
        f->lfo -= TAU;
    hz = 180.0 * pow(2.0, 2.6 + (0.4 + 2.0 * f->p[1]) * sin(f->lfo));
    g = tan(PI * clampd(hz, 60.0, 9000.0) / SRATE);
    da = ((float)((g - 1.0) / (g + 1.0)) - a) / n;
    for (i = 0; i < n; i++) {
        float x = buf[i], y = x + last * fb;
        a += da;
        for (q = 0; q < 6; q++) {
            float v = a * (y - f->bp[q]) + f->ap[q];
            f->ap[q] = y;
            f->bp[q] = v;
            y = v;
        }
        last = clampf(y, -4.0f, 4.0f);
        buf[i] = x * (1.0f - mix) + y * mix;
    }
    f->last = flush(last);
}

/* A pedal. Shape goes from a warm push over a hard edge to folding the wave back on itself. Worked out at
 * twice the speed, so that less of the grit is false. */
static float bend(float x, float shape)
{
    float warm = x > 3.0f ? 1.0f : x < -3.0f ? -1.0f : x * (27.0f + x * x) / (27.0f + 9.0f * x * x);
    if (shape < 0.5f)
        return warm + (clampf(x, -1.0f, 1.0f) - warm) * shape * 2.0f;
    else {
        float hard = clampf(x, -1.0f, 1.0f), y = x * 0.25f + 0.25f;
        y = 4.0f * fabsf(y - floorf(y) - 0.5f) - 1.0f;
        return hard + (-y - hard) * (shape - 0.5f) * 2.0f;
    }
}
static void fuzz(sfx_t *f, float *buf, int n)
{
    float drive = 1.5f * powf(60.0f, f->p[0]), comp = 0.52f / powf(drive, 0.19f), mix = f->p[3], shape = f->p[2], prev = f->last;
    float a = (float)(1.0 - exp(-TAU * 500.0 * pow(36.0, f->p[1]) / SRATE)), dc = 0.9985f;
    int i;
    for (i = 0; i < n; i++) {
        float x = buf[i], y = (bend((x + prev) * 0.5f * drive, shape) + bend(x * drive, shape)) * 0.5f * comp;
        prev = x;
        f->lp += a * (y - f->lp);
        f->hold = f->lp - f->ap[0] + dc * f->hold;      /* keep the middle in the middle */
        f->ap[0] = f->lp;
        buf[i] = x + (f->hold - x) * mix;
    }
    f->last = prev;
    f->lp = flush(f->lp);
    f->hold = flush(f->hold);
}

/* chops a held sound in time with the music */
const uint16_t GATES[12] = {
    0x5555, 0xFFFF, 0x7777, 0xB6DB, 0x5B5B, 0xEEEE, 0xD5D5, 0x2D6D, 0x3737, 0xBBAB, 0x1111, 0xAD5B,
};
static void gate(sfx_t *f, float *buf, int n)
{
    uint16_t bits = GATES[clampi((int)(f->p[0] * 12.0f), 0, 11)];
    double at = f->at, step = f->bpm * 4.0 / 60.0 / SRATE;
    float depth = f->p[1], open = 0.1f + 0.9f * f->p[2], a = (float)(1.0 - exp(-1.0 / (SRATE * (0.0006 + 0.03 * f->p[3] * f->p[3])))), g = f->gate;
    int i;
    for (i = 0; i < n; i++, at += step) {
        int64_t k = (int64_t)floor(at);
        float want = ((bits >> (k & 15)) & 1) && at - (double)k < open ? 1.0f : 0.0f;
        g += a * (want - g);
        buf[i] *= 1.0f - depth + depth * g;
    }
    f->gate = g;
}

/* multiplies the sound by a tone: bells, robots, broken radios */
static void ring(sfx_t *f, float *buf, int n)
{
    double hz = 20.0 * pow(150.0, f->p[0]), wob = 0.0;
    float a = (float)(1.0 - exp(-TAU * 700.0 * pow(24.0, f->p[2]) / SRATE)), mix = f->p[3];
    int i;
    f->hold_count = fmod(f->hold_count + 0.9 * n / SRATE, 1.0);
    wob = tab_sine[(int)(f->hold_count * TSIZE) & TMASK];
    hz *= pow(2.0, wob * f->p[1] * 1.5);
    for (i = 0; i < n; i++) {
        float x = buf[i], y;
        f->lfo += hz / SRATE;
        if (f->lfo >= 1.0)
            f->lfo -= 1.0;
        y = x * tab_sine[(int)(f->lfo * TSIZE) & TMASK] * 1.35f;
        f->lp += a * (y - f->lp);
        buf[i] = x + (f->lp - x) * mix;
    }
    f->lp = flush(f->lp);
}

/* two of a mouth's resonances, moving from ah to ee to oo */
static void talk(sfx_t *f, float *buf, int n)
{
    static const double A[6] = {700, 560, 400, 300, 400, 330}, B[6] = {1150, 1650, 2000, 2200, 850, 640};
    double rate = 0.06 * pow(100.0, f->p[2]), x, hz[2], a1[2], a2[2], a3[2], k = 0.16;
    float mix = f->p[3];
    int i, q, v;
    f->lfo += TAU * rate * n / SRATE;
    if (f->lfo > TAU)
        f->lfo -= TAU;
    x = clampd(f->p[0] + sin(f->lfo) * f->p[1] * 0.5, 0.0, 1.0) * 5.0;
    v = (int)x < 4 ? (int)x : 4;
    hz[0] = A[v] + (A[v + 1] - A[v]) * (x - v);
    hz[1] = B[v] + (B[v + 1] - B[v]) * (x - v);
    for (q = 0; q < 2; q++) {
        double g = tan(PI * hz[q] / SRATE);
        a1[q] = 1.0 / (1.0 + g * (g + k));
        a2[q] = g * a1[q];
        a3[q] = g * a2[q];
    }
    for (i = 0; i < n; i++) {
        float in = buf[i], y = 0.0f;
        for (q = 0; q < 2; q++) {
            float v3 = in - f->bp[q], v1 = (float)(a1[q] * f->ap[q] + a2[q] * v3), v2 = (float)(f->bp[q] + a2[q] * f->ap[q] + a3[q] * v3);
            f->ap[q] = 2.0f * v1 - f->ap[q];
            f->bp[q] = 2.0f * v2 - f->bp[q];
            y += v1 * (q ? 0.56f : 0.48f);
        }
        buf[i] = in + (y + in * 0.12f - in) * mix;
    }
    for (q = 0; q < 2; q++) {
        f->ap[q] = flush(f->ap[q]);
        f->bp[q] = flush(f->bp[q]);
    }
}

/* fresh: something was added to the block this time. When the input has been
 * silent long enough the effect skips its work. */
int sfx_process(sfx_t *f, float *buf, int n, int fresh)
{
    if (f->type == SFX_OFF)
        return fresh;
    if (fresh)
        f->tail = f->type == SFX_ECHO ? SRATE * 8 : SRATE / 4;
    else if (f->tail <= 0)
        return 0;
    else
        f->tail -= n;
    switch (f->type) {
    case SFX_ECHO: echo(f, buf, n); break;
    case SFX_CHORUS: chorus(f, buf, n); break;
    case SFX_CRUSH: crush(f, buf, n); break;
    case SFX_SWEEP: sweep(f, buf, n); break;
    case SFX_PHASER: phaser(f, buf, n); break;
    case SFX_FUZZ: fuzz(f, buf, n); break;
    case SFX_GATE: gate(f, buf, n); break;
    case SFX_RING: ring(f, buf, n); break;
    default: talk(f, buf, n); break;
    }
    return 1;
}

/* "Space": four delay lines feeding each other, at half the sample rate */
void reverb_process(reverb_t *r, const float *src, float *left, float *right, int n, float amount, int fresh)
{
    static const int LEN[4] = {443, 631, 829, 1021};
    float g = 0.72f + 0.22f * r->size, damp = 0.6f - 0.3f * r->size, wet = amount * 1.25f;
    int i, q;
    if (amount <= 0.001f)
        return;
    if (fresh)
        r->tail = SRATE * 6;
    else if (r->tail <= 0)
        return;
    else
        r->tail -= n;
    for (i = 0; i < n; i += 2) {
        float x = (src[i] + src[i + 1]) * 0.5f, y, s, a, b;
        y = r->a1[r->j1] - 0.6f * x;
        r->a1[r->j1] = x + 0.6f * y;
        if (++r->j1 >= 113)
            r->j1 = 0;
        x = r->a2[r->j2] - 0.6f * y;
        r->a2[r->j2] = y + 0.6f * x;
        if (++r->j2 >= 173)
            r->j2 = 0;
        for (q = 0; q < 4; q++)
            r->l[q] += damp * (r->d[q][r->i[q]] - r->l[q]);
        s = (r->l[0] + r->l[1] + r->l[2] + r->l[3]) * 0.5f;
        for (q = 0; q < 4; q++) {
            r->d[q][r->i[q]] = x + (r->l[q] - s) * g;
            if (++r->i[q] >= LEN[q])
                r->i[q] = 0;
        }
        a = (r->l[0] - r->l[2]) * wet;
        b = (r->l[1] - r->l[3]) * wet;
        left[i] += a;
        left[i + 1] += a;
        right[i] += b;
        right[i + 1] += b;
    }
    for (q = 0; q < 4; q++)
        r->l[q] = flush(r->l[q]);
}
