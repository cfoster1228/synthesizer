/* The second dozen FX pads: things to do to the whole mix at the end of a bar.
 *
 * RISER, BOOM add a sound of their own. STOP, BACK, FREEZE and ROLL play the
 * last moments of the mix again in some other way, from a line of about three
 * seconds. PITCH, TALK, THIN, VINYL, PUMP and CUT change what passes through.
 * Every pad comes and goes over a few milliseconds, so nothing clicks. */
#include "sprocket.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

#define LINE 131072
#define LMASK 131071u
#define WIN 2646                /* 60 ms: the pieces PITCH is made of */

struct rack2 {
    float k[RACK2_N][4];        /* 0..1 */
    float *l, *r;               /* the mix, as it was */
    uint32_t w;
    float mix[RACK2_N];
    uint32_t was;
    /* riser */
    double rise, rph[2];
    float rf[2];
    /* boom */
    double boom, bph;
    float bl;
    /* stop */
    double stop_at, stop_t;
    /* back */
    uint32_t back_from;
    int back_i;
    /* freeze */
    uint32_t froze;
    struct { double at, i; } g[3];
    /* roll */
    uint32_t roll_from;
    double roll_t;
    int roll_i, roll_len;
    /* pitch */
    double pp;
    /* filters: thin, talk, vinyl; left and right */
    float ic[2][12], thin_hz;
    double tph, wow, flutter;
    uint32_t rng;
    float crack;
};

rack2_t *rack2_new(void)
{
    static const float START[RACK2_N][4] = {
        {0.5f, 0.6f, 0.55f, 0.4f}, {0.4f, 0.5f, 0.5f, 0.7f}, {0.4f, 0, 0, 0}, {0.5f, 1, 0, 0}, {0.5f, 0.3f, 1, 0.8f}, {0.55f, 0.3f, 0, 0},
        {1, 1, 0, 0}, {0.8f, 0.6f, 0, 0}, {0.4f, 0.8f, 0.5f, 1}, {0.5f, 0.5f, 0.0f, 1}, {0.5f, 0.4f, 0.5f, 1}, {0, 0, 0, 0},
    };
    rack2_t *r = calloc(1, sizeof *r);
    memcpy(r->k, START, sizeof START);
    r->l = calloc(LINE + 4, sizeof(float));
    r->r = calloc(LINE + 4, sizeof(float));
    r->rng = 0x51F15EEDu;
    r->boom = -1.0;
    return r;
}

void rack2_free(rack2_t *r)
{
    if (!r)
        return;
    free(r->l);
    free(r->r);
    free(r);
}

/* as if nothing had ever gone through it */
void rack2_hush(rack2_t *r)
{
    float *l = r->l, *rt = r->r, k[RACK2_N][4];
    memcpy(k, r->k, sizeof k);
    memset(r, 0, sizeof *r);
    memcpy(r->k, k, sizeof k);
    r->l = l;
    r->r = rt;
    memset(l, 0, (LINE + 4) * sizeof(float));
    memset(rt, 0, (LINE + 4) * sizeof(float));
    r->rng = 0x51F15EEDu;
    r->boom = -1.0;
}

void rack2_set(rack2_t *r, const float *knobs)
{
    int p, i;
    for (p = 0; p < RACK2_N; p++)
        for (i = 0; i < 4; i++)
            r->k[p][i] = clampf(knobs[p * 4 + i] / 127.0f, 0.0f, 1.0f);
}

static inline float tap(const float *line, double at)
{
    double f = floor(at);
    uint32_t i = (uint32_t)(int64_t)f;
    float a = line[i & LMASK], b = line[(i + 1) & LMASK];
    return a + (b - a) * (float)(at - f);
}

/* what: 0 low, 1 band (unity at its middle), 2 high */
static float svf2(float *ic, float x, float g, float k, int what)
{
    float a1 = 1.0f / (1.0f + g * (g + k)), a2 = g * a1, a3 = g * a2, v3 = x - ic[1], v1 = a1 * ic[0] + a2 * v3, v2 = ic[1] + a2 * ic[0] + a3 * v3;
    ic[0] = 2.0f * v1 - ic[0];
    ic[1] = 2.0f * v2 - ic[1];
    return what == 0 ? v2 : what == 1 ? k * v1 : x - k * v1 - v2;
}
static float warp(double hz) { return (float)tan(PI * clampd(hz, 15.0, SRATE * 0.45) / SRATE); }

int rack2_process(rack2_t *r, uint32_t held, float *l, float *rt, int n, double bpm, double at)
{
    double beat = SRATE * 60.0 / bpm, sixteenth = beat * 0.25;
    uint32_t fresh = held & ~r->was;
    int i, p, c, busy = held != 0 || r->boom >= 0.0;
    float target[RACK2_N];
    for (p = 0; p < RACK2_N; p++) {
        target[p] = (held >> p) & 1u ? 1.0f : 0.0f;
        busy |= r->mix[p] > 0.0005f;
    }
    if (!busy) {                        /* only remember */
        for (i = 0; i < n; i++, r->w++) {
            r->l[r->w & LMASK] = l[i];
            r->r[r->w & LMASK] = rt[i];
        }
        r->was = held;
        return 0;
    }
    if (fresh & (1u << R2_RISER))
        r->rise = 0.0;
    if (fresh & (1u << R2_BOOM)) {
        r->boom = 0.0;
        r->bph = 0.0;
    }
    if (fresh & (1u << R2_STOP)) {
        r->stop_at = (double)r->w - 1.0;
        r->stop_t = 0.0;
    }
    if (fresh & (1u << R2_BACK)) {
        r->back_from = r->w;
        r->back_i = 0;
    }
    if (fresh & (1u << R2_FREEZE)) {
        r->froze = r->w;
        for (c = 0; c < 3; c++) {
            r->g[c].i = c / 3.0;
            r->g[c].at = (double)(r->froze - 16000u);
        }
    }
    if (fresh & (1u << R2_ROLL)) {
        r->roll_t = 0.0;
        r->roll_i = 0;
        r->roll_from = r->w;
        r->roll_len = 0;
    }
    if (fresh & (1u << R2_THIN))
        r->thin_hz = 20.0f;
    r->was = held;
    {
        /* knobs, in useful units */
        static const double SLICE[4] = {0.5, 1.0, 2.0, 4.0};            /* beats: BACK */
        double rise_len = beat * pow(2.0, floor(1.0 + r->k[R2_RISER][0] * 3.99)), stop_len = beat * (0.35 + 3.0 * r->k[R2_STOP][0] * r->k[R2_STOP][0]);
        int back_len = clampi((int)(beat * SLICE[clampi((int)(r->k[R2_BACK][0] * 4.0f), 0, 3)] * 0.5), 512, LINE - 4096);
        double grain = SRATE * (0.06 + 0.24 * r->k[R2_FREEZE][0]), ratio = pow(2.0, round(r->k[R2_PITCH][0] * 24.0 - 12.0) / 12.0);
        double roll_first = beat / pow(2.0, floor(r->k[R2_ROLL][0] * 3.99)), roll_every = beat * pow(2.0, floor(r->k[R2_ROLL][1] * 3.99));
        double boom_len = SRATE * (0.5 + 2.2 * r->k[R2_BOOM][1]), pump_len = r->k[R2_PUMP][1] * 0.9 + 0.1, tv, thz[2];
        float thin_to = (float)(60.0 * pow(90.0, r->k[R2_THIN][0])), thin_k = 1.4f - 1.15f * r->k[R2_THIN][1], tg[2], vg1, vg2, fz = warp(400.0 * pow(35.0, r->k[R2_FREEZE][3]));
        static const double A[6] = {700, 560, 400, 300, 400, 330}, B[6] = {1150, 1650, 2000, 2200, 850, 640};
        float a = (float)(1.0 - exp(-1.0 / (SRATE * 0.0025)));
        r->tph += TAU * 0.25 * pow(24.0, r->k[R2_TALK][2]) * n / SRATE;
        tv = clampd(r->k[R2_TALK][0] + 0.5 * r->k[R2_TALK][1] * sin(r->tph), 0.0, 1.0) * 5.0;
        c = (int)tv < 4 ? (int)tv : 4;
        thz[0] = A[c] + (A[c + 1] - A[c]) * (tv - c);
        thz[1] = B[c] + (B[c + 1] - B[c]) * (tv - c);
        tg[0] = warp(thz[0]);
        tg[1] = warp(thz[1]);
        vg1 = warp(90.0 + 260.0 * r->k[R2_VINYL][2]);
        vg2 = warp(9000.0 - 6200.0 * r->k[R2_VINYL][2]);
        for (i = 0; i < n; i++) {
            float x[2] = {l[i], rt[i]}, add[2] = {0.0f, 0.0f}, m;
            const float *line[2] = {r->l, r->r};
            r->l[r->w & LMASK] = x[0];
            r->r[r->w & LMASK] = x[1];
            r->w++;
            for (p = 0; p < RACK2_N; p++)
                r->mix[p] += a * (target[p] - r->mix[p]);

            /* ---- playing the last moments again */
            if ((m = r->mix[R2_ROLL]) > 0.0005f) {
                double len = roll_first / pow(2.0, floor(r->roll_t / roll_every));
                float edge;
                while (len < sixteenth * 0.24)
                    len *= 2.0;
                if (r->roll_i >= r->roll_len) {         /* the first slice is what comes after the finger, then it repeats */
                    r->roll_len = (int)len;
                    r->roll_i = 0;
                }
                edge = clampf(r->roll_i / 60.0f, 0.0f, 1.0f) * clampf((r->roll_len - r->roll_i) / 120.0f, 0.0f, 1.0f);
                for (c = 0; c < 2; c++) {
                    float y = r->roll_t < r->roll_len ? x[c] : tap(line[c], (double)(r->roll_from + (uint32_t)r->roll_i)) * edge;
                    x[c] += (y - x[c]) * m * r->k[R2_ROLL][3];
                }
                r->roll_i++;
                r->roll_t += 1.0;
            }
            if ((m = r->mix[R2_BACK]) > 0.0005f) {
                float edge = clampf(r->back_i / 90.0f, 0.0f, 1.0f) * clampf((back_len - r->back_i) / 180.0f, 0.0f, 1.0f);
                for (c = 0; c < 2; c++)
                    x[c] += (tap(line[c], (double)(r->back_from - 2u - (uint32_t)r->back_i)) * edge * r->k[R2_BACK][1] - x[c] * r->k[R2_BACK][1]) * m;
                if (++r->back_i >= back_len) {
                    r->back_i = 0;
                    r->back_from = r->w;
                }
            }
            if ((m = r->mix[R2_FREEZE]) > 0.0005f) {
                float y[2] = {0.0f, 0.0f};
                int q;
                for (q = 0; q < 3; q++) {
                    float win;
                    r->g[q].i += 1.0 / grain;
                    if (r->g[q].i >= 1.0) {
                        r->g[q].i -= 1.0;
                        r->g[q].at = (double)(r->froze - (uint32_t)(grain * 1.05)) - 1000.0 - fabs(noise1(&r->rng)) * r->k[R2_FREEZE][1] * 12000.0;
                    }
                    win = tab_sine[(int)(r->g[q].i * TSIZE * 0.5) & TMASK];
                    win *= win;
                    for (c = 0; c < 2; c++)
                        y[c] += tap(line[c], r->g[q].at + r->g[q].i * grain) * win * 0.8f;
                }
                for (c = 0; c < 2; c++)
                    x[c] += (svf2(&r->ic[c][10], y[c], fz, 1.4f, 0) - x[c]) * m * r->k[R2_FREEZE][2];
            }
            if ((m = r->mix[R2_STOP]) > 0.0005f) {
                double u = clampd(1.0 - r->stop_t / stop_len, 0.0, 1.0);
                r->stop_at += u;
                r->stop_t += 1.0;
                for (c = 0; c < 2; c++)
                    x[c] += (tap(line[c], r->stop_at) * (float)(u > 0.04 ? 1.0 : u * 25.0) - x[c]) * m;
            }

            /* ---- changing what passes */
            if ((m = r->mix[R2_PITCH]) > 0.0005f) {
                float y[2] = {0.0f, 0.0f};
                r->pp += (1.0 - ratio) / WIN;
                r->pp -= floor(r->pp);
                for (p = 0; p < 2; p++) {
                    double u = r->pp + 0.5 * p;
                    float win;
                    u -= floor(u);
                    win = tab_sine[(int)(u * TSIZE * 0.5) & TMASK];
                    for (c = 0; c < 2; c++)
                        y[c] += tap(line[c], (double)r->w - 2.0 - u * WIN) * win * win;
                }
                for (c = 0; c < 2; c++)
                    x[c] += (y[c] - x[c]) * m * r->k[R2_PITCH][1];
            }
            if ((m = r->mix[R2_TALK]) > 0.0005f)
                for (c = 0; c < 2; c++) {
                    float y = svf2(&r->ic[c][0], x[c], tg[0], 0.22f, 1) * 2.9f + svf2(&r->ic[c][2], x[c], tg[1], 0.2f, 1) * 3.2f + x[c] * 0.18f;
                    x[c] += (y - x[c]) * m * r->k[R2_TALK][3];
                }
            if ((m = r->mix[R2_THIN]) > 0.0005f) {
                float g;
                r->thin_hz += 0.00035f * ((target[R2_THIN] > 0.0f ? thin_to : 20.0f) - r->thin_hz);
                g = (float)PI * r->thin_hz / SRATE;
                g *= 1.0f + g * g * 0.34f;
                for (c = 0; c < 2; c++)
                    x[c] += (svf2(&r->ic[c][4], x[c], g, thin_k, 2) - x[c]) * m;
            }
            if ((m = r->mix[R2_VINYL]) > 0.0005f) {
                float hiss = noise1(&r->rng), mid;
                double d;
                r->wow += TAU * 0.55 / SRATE;
                r->flutter += TAU * 6.3 / SRATE;
                d = 90.0 + r->k[R2_VINYL][1] * (75.0 * sin(r->wow) + 4.0 * sin(r->flutter));
                if (hiss > 1.0f - 0.00035f * r->k[R2_VINYL][0])
                    r->crack = noise1(&r->rng) * 0.5f;
                r->crack *= 0.86f;
                for (c = 0; c < 2; c++) {
                    float y = tap(line[c], (double)r->w - 2.0 - d);
                    y = svf2(&r->ic[c][6], y, vg1, 1.3f, 2);
                    x[c] += (svf2(&r->ic[c][8], y, vg2, 1.3f, 0) * 1.2f + r->crack * r->k[R2_VINYL][0] + hiss * 0.004f * r->k[R2_VINYL][0] - x[c]) * m * r->k[R2_VINYL][3];
                }
                mid = (x[0] + x[1]) * 0.5f;
                x[0] += (mid - x[0]) * 0.5f * m;
                x[1] += (mid - x[1]) * 0.5f * m;
            }
            if ((m = r->mix[R2_PUMP]) > 0.0005f) {
                double u = fmod(at + i / sixteenth, 4.0) / 4.0 / pump_len;
                float g = u < 1.0 ? (float)(u * u * (3.0 - 2.0 * u)) : 1.0f;
                g = 1.0f - r->k[R2_PUMP][0] * (1.0f - g);
                x[0] += (x[0] * g - x[0]) * m;
                x[1] += (x[1] * g - x[1]) * m;
            }
            if ((m = r->mix[R2_CUT]) > 0.0005f) {
                x[0] *= 1.0f - m * (1.0f - r->k[R2_CUT][0]);
                x[1] *= 1.0f - m * (1.0f - r->k[R2_CUT][0]);
            }

            /* ---- adding something */
            if ((m = r->mix[R2_RISER]) > 0.0005f) {
                double u = clampd(r->rise / rise_len, 0.0, 1.0), f1;
                float y, g = warp(300.0 * pow(12.0 + 22.0 * r->k[R2_RISER][1], u)), loud = (float)(0.06 + 0.94 * u * u) * r->k[R2_RISER][2] * 0.75f;
                r->rise += 1.0;
                y = svf2(r->rf, noise1(&r->rng), g, 0.55f, 1) * 2.2f * (1.0f - 0.7f * r->k[R2_RISER][3]);
                f1 = 110.0 * pow(2.0, 2.6 * u) * TSIZE / SRATE;
                for (c = 0; c < 2; c++) {
                    r->rph[c] = fmod(r->rph[c] + f1 * (c ? 1.007 : 0.996), TSIZE);
                    add[c] += (y + tread(tab_sets[T_SAW][4], r->rph[c]) * 0.30f * r->k[R2_RISER][3]) * loud * m;
                }
            }
            if (r->boom >= 0.0) {
                double t = r->boom / SRATE, e = exp(-r->boom / (boom_len * 0.35)), f0 = 26.0 * pow(2.6, r->k[R2_BOOM][0]);
                float y, nz;
                r->bph += TAU * f0 * (1.0 + 2.4 * exp(-t / 0.13)) / SRATE;
                y = (float)(sin(r->bph) * e * (1.0 - exp(-t / 0.0015)));
                nz = noise1(&r->rng);
                r->bl += (0.03f + 0.55f * (float)exp(-t / (0.12 + boom_len / SRATE * 0.16))) * (nz - r->bl);
                y = y * 0.95f + r->bl * r->k[R2_BOOM][2] * (float)exp(-r->boom / (boom_len * 0.3)) * 0.9f;
                y *= r->k[R2_BOOM][3];
                add[0] += y;
                add[1] += y;
                r->boom += 1.0;
                if (r->boom > boom_len * 2.2)
                    r->boom = -1.0;
            }
            l[i] = x[0] + add[0];
            rt[i] = x[1] + add[1];
        }
    }
    for (c = 0; c < 2; c++)
        for (i = 0; i < 12; i++)
            r->ic[c][i] = flush(r->ic[c][i]);
    r->rf[0] = flush(r->rf[0]);
    r->rf[1] = flush(r->rf[1]);
    return r->boom >= 0.0 || held ? 2 : 1;
}
