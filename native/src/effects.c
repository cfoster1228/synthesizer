/* The one-per-sound effect (echo, chorus, crush, sweep) and the Space reverb.
 * The same sums as core/audio/fx.gd and core/audio/reverb.gd. */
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
    memset(f->line, 0, SFX_LINE * sizeof(float));
    f->lp = f->ic1 = f->ic2 = 0.0f;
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
    default: sweep(f, buf, n); break;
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
