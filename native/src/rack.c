/* SPDX-License-Identifier: MPL-2.0
 *
 * The FX rack: David Amo's FM-KICK effects, run on Sprocket's whole mix.
 *
 * His file is used exactly as he published it. In FM-KICK the rack takes one
 * kick in; here it takes the stereo mix, so this file has its own version of
 * his fx_process() that feeds his effects both sides. The echo is Sprocket's
 * own, with a line long enough for one beat at slow tempos. */
#define clampf amo_clampf
#include "../amo/fm-kick/fx.c"
#undef clampf
#undef FS
#include "sprocket.h"
#include <stdlib.h>
#include <string.h>

#define ECHO_LINE 131072
#define ECHO_MASK 131071u

struct rack {
    fxset_t set;
    float *el, *er;
    uint32_t ew;
    float ef1[2], ef2[2];
    int quiet;
};

rack_t *rack_new(void)
{
    rack_t *r = calloc(1, sizeof *r);
    fx_defaults(&r->set);
    fx_reset();
    memset(st_rec, 0, sizeof st_rec);
    r->el = calloc(ECHO_LINE, sizeof(float));
    r->er = calloc(ECHO_LINE, sizeof(float));
    return r;
}

void rack_free(rack_t *r)
{
    if (!r)
        return;
    free(r->el);
    free(r->er);
    free(r);
}

void rack_set(rack_t *r, const float *knobs)
{
    int f, k;
    for (f = 0; f < FX_N; f++)
        for (k = 0; k < 4; k++)
            r->set.p[f][k] = (uint8_t)clampf(knobs[f * 4 + k] + 0.5f, 0.0f, 127.0f);
}

void rack_defaults(float *knobs)
{
    fxset_t s;
    int f, k;
    fx_defaults(&s);
    for (f = 0; f < FX_N; f++)
        for (k = 0; k < 4; k++)
            knobs[f * 4 + k] = s.p[f][k];
}

void rack_step(rack_t *r, uint32_t sixteenth)
{
    (void)r;
    fx_step(sixteenth);
}

/* ping-pong echoes on the beat; the same four knobs as FM-KICK's DELAY: time, repeats, mix, tone */
static void echo(rack_t *r, const uint8_t *p, float *l, float *rt, uint32_t n, float spb)
{
    uint32_t d = (uint32_t)(DELAY_BEATS[fx_idx(p[0], FX_NDIV)] * spb), i, w = r->ew;
    float fb = 0.9f * u01(p[1]), mx = u01(p[2]) * 1.4f, v = bip(p[3]), g = 0.0f, h = 0.0f, k = 1.2f;
    int filt = !(v > -0.02f && v < 0.02f), hp = v > 0.0f, c;
    d = d < 1u ? 1u : d > ECHO_LINE - 4u ? ECHO_LINE - 4u : d;
    if (filt) {
        float fc = hp ? 20.0f * fm_exp2f(v * 9.5f) : 20000.0f * fm_exp2f(v * 9.5f);
        g = fm_tanf(PI_F * clampf(fc, 20.0f, 18000.0f) * INV_FS);
        h = 1.0f / (1.0f + g * (g + k));
    }
    for (i = 0; i < n; i++) {
        uint32_t rd = (w - d) & ECHO_MASK;
        float y[2], m = (l[i] + rt[i]) * 0.5f * ga[i];
        y[0] = r->el[rd];
        y[1] = r->er[rd];
        if (filt)
            for (c = 0; c < 2; c++) {
                float hpv = (y[c] - (g + k) * r->ef1[c] - r->ef2[c]) * h, bp = g * hpv + r->ef1[c], lp;
                r->ef1[c] = bp + g * hpv;
                lp = g * bp + r->ef2[c];
                r->ef2[c] = lp + g * bp;
                y[c] = hp ? hpv : lp;
            }
        r->el[w] = clampf(m + y[1] * fb, -4.0f, 4.0f);
        r->er[w] = clampf(y[0] * fb, -4.0f, 4.0f);
        w = (w + 1u) & ECHO_MASK;
        l[i] += y[0] * mx;
        rt[i] += y[1] * mx;
    }
    r->ew = w;
    for (c = 0; c < 2; c++) {
        r->ef1[c] = fm_flush(r->ef1[c]);
        r->ef2[c] = fm_flush(r->ef2[c]);
    }
}

static void echo_clear(rack_t *r)
{
    memset(r->el, 0, ECHO_LINE * sizeof(float));
    memset(r->er, 0, ECHO_LINE * sizeof(float));
    r->ef1[0] = r->ef1[1] = r->ef2[0] = r->ef2[1] = 0.0f;
}

/* as if nothing had ever gone through it */
void rack_hush(rack_t *r)
{
    fx_reset();
    memset(st_rec, 0, sizeof st_rec);
    echo_clear(r);
    r->ew = 0;
    r->quiet = 0;
}

int rack_process(rack_t *k, uint32_t live, uint32_t final, float *l, float *r, int count, double bpm, double tick)
{
    const fxset_t *s = &k->set;
    uint32_t i, n = (uint32_t)count, bits = (live & 0xFFFu) | (final & 0x1Fu) << FX_NLIVE;
    float spb = (float)(60.0 / (bpm > 20.0 ? bpm : 20.0) * SRATE), inc = (float)(bpm * 960.0 / 60.0 / SRATE);
    int f, any = 0;                      /* 1: only finishing effects, 2: something held or ringing */
    for (i = 0; i < n; i++) {            /* STUTTER listens all the time */
        st_rec[0][z.st_w] = to16(l[i]);
        st_rec[1][z.st_w] = to16(r[i]);
        z.st_w = (z.st_w + 1u) % SLEN;
    }
    if (!bits && k->quiet) {
        z.st_grab = 0;
        return 0;
    }
    fx_begin();
    for (f = 0; f < FX_N; f++) {
        const uint8_t *p = s->p[f];
        int target = (int)(bits >> f & 1u), full, start;
        float g0 = z.g[f], g1 = g0 + ((float)target - g0 > 0.0f ? 1.0f : -1.0f) * (float)n / 220.0f, *xl, *xr;
        start = g0 == 0.0f && target;
        if (target ? g1 > 1.0f : g1 < 0.0f)
            g1 = target ? 1.0f : 0.0f;
        if (g0 == (float)target)
            g1 = g0;
        z.g[f] = g1;
        if (g0 != 0.0f || g1 != 0.0f) {
            float st = (g1 - g0) / (float)n;
            any |= f < FX_NLIVE ? 2 : 1;
            for (i = 0; i < n; i++)
                ga[i] = g0 + st * (float)(i + 1u);
        } else if (f == FX_DELAY || f == FX_VERB) {
            for (i = 0; i < n; i++)
                ga[i] = 0.0f;
        }
        if (f == FX_DELAY || f == FX_VERB) {     /* these ring on after the pad is let go */
            if (g0 > 0.0f || g1 > 0.0f)
                z.tail[f] = (uint32_t)((f == FX_VERB ? verb_rt(p) + 0.3f : 6.0f) * SRATE);
            if (!z.tail[f])
                continue;
            any |= 2;
            if (f == FX_DELAY)
                echo(k, p, l, r, n, spb);
            else
                do_verb(p, l, r, n);
            if (g1 == 0.0f) {
                z.tail[f] = z.tail[f] > n ? z.tail[f] - n : 0u;
                if (!z.tail[f]) {
                    if (f == FX_DELAY)
                        echo_clear(k);
                    else
                        tail_clear(f);
                }
            }
            continue;
        }
        if (g0 == 0.0f && g1 == 0.0f) {
            if (f == FX_STUTTER)
                z.st_have = 0;
            continue;
        }
        full = g0 == 1.0f && g1 == 1.0f;
        xl = full ? l : tl;
        xr = full ? r : tr;
        if (!full)
            for (i = 0; i < n; i++) {
                tl[i] = l[i];
                tr[i] = r[i];
            }
        switch (f) {
        case FX_DIST: do_dist(p, xl, xr, n); break;
        case FX_CRUSH: do_crush(p, xl, xr, n); break;
        case FX_FILT: do_filt(p, xl, xr, n); break;
        case FX_RING: do_ring(p, xl, xr, n); break;
        case FX_CHORUS: do_chorus(p, xl, xr, n); break;
        case FX_PHASER: do_phaser(p, xl, xr, n); break;
        case FX_FLANGER: do_flanger(p, xl, xr, n); break;
        case FX_STUTTER: do_stutter(p, xl, xr, n, spb, start); break;
        case FX_GATE: do_gate(p, xl, xr, n, (float)tick, inc, 1); break;
        case FX_WIDTH: do_width(p, xl, xr, n); break;
        case FX_TRANS: do_trans(p, xl, xr, n); break;
        case FX_COMP: do_comp(p, xl, xr, n); break;
        case FX_EQ: do_eq(p, xl, xr, n); break;
        case FX_DRIVE: do_drive(p, xl, xr, n); break;
        case FX_LIMIT: do_limit(p, xl, xr, n); break;
        default: break;
        }
        if (!full)
            for (i = 0; i < n; i++) {
                l[i] += (tl[i] - l[i]) * ga[i];
                r[i] += (tr[i] - r[i]) * ga[i];
            }
    }
    z.st_grab = 0;
    k->quiet = !any;
    return any;
}
