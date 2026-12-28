/* SPDX-License-Identifier: MPL-2.0
 *
 * Pictures of FAM sounds for the screen. This is a second, separate copy of
 * David Amo's MY-FAM sound code (same file, other names), so drawing a kick
 * never disturbs the one that is playing. */
#define syn_eff view_syn_eff
#define kick_p view_kick_p
#define fx_p view_fx_p
#define patch_src view_patch_src
#define patch_amt view_patch_amt
#define fx_en view_fx_en
#define dsp_init view_dsp_init
#define dsp_tempo view_dsp_tempo
#define dsp_syn_trig view_dsp_syn_trig
#define dsp_kick_trig view_dsp_kick_trig
#define dsp_kick_hit view_dsp_kick_hit
#define dsp_stutter view_dsp_stutter
#define dsp_wave view_dsp_wave
#define dsp_render view_dsp_render
#define dsp_panic view_dsp_panic
#include "../amo/my-fam/dsp.c"
#undef SR
#include "sprocket.h"
#include "../amo/fm-kick/dsp.h"
#include <math.h>
#include <string.h>

float fam_wave(int type, float ph) { return view_dsp_wave((uint32_t)clampi(type, 0, 15), ph); }

/* n points, 32 samples apart, each the largest swing in its stretch */
void fam_kick_picture(const fpat_t *p, float semis, float *out, int n)
{
    static kick_t k;
    static kparm_t eff;
    float buf[32];
    int i, j;
    if (p->kind == KIND_FAM) {
        memcpy(view_kick_p, p->drum, NKICK);
        view_dsp_kick_hit(1.0f, 0, semis, 1.0f);
    } else {
        kdsp_init(&k, 7u);
        memcpy(eff.p, p->kick, sizeof eff.p);
        for (i = 0; i < KP_N; i++)
            eff.p[i] = clampf(eff.p[i], (float)kp_lo(i), (float)kp_hi(i));
        kdsp_hit(&k, &eff, semis, 1.0f, 0);
    }
    for (i = 0; i < n; i++) {
        float big = 0.0f;
        if (p->kind == KIND_FAM) {
            for (j = 0; j < 32; j++) {
                noise_next();
                buf[j] = kick_sample();
            }
        } else {
            kdsp_render(&k, &eff, buf, 32);
        }
        for (j = 0; j < 32; j++)
            if (fm_fabsf(buf[j]) > fm_fabsf(big))
                big = buf[j];
        out[i] = big;
    }
}

/* One hit of the voice (a quarter second long) or of the kick, listened to for
 * 0.55 s. out: highest peak; loudness (RMS) of the loudest 100 ms, of the first
 * half second, and of the 100 ms around the half-second mark. */
void fam_measure(const fpat_t *p, int kick, float note, float out[4])
{
    enum { PART = 441, PARTS = 55 };        /* 10 ms each */
    static kick_t k;
    static kparm_t eff;
    float power[PARTS], buf[PART], src[NSRC] = {0}, sum = 0.0f, best = 0.0f;
    int i, j;
    if (!kick) {
        view_dsp_panic();
        memcpy(view_syn_eff, p->voice, NSYN);
        memcpy(view_patch_src, p->src, NPATCH);
        memcpy(view_patch_amt, p->amt, NPATCH);
        view_dsp_syn_trig(note, 0.8f, 0, 0.0f, 0.0f);
    } else if (p->kind == KIND_FAM) {
        memcpy(view_kick_p, p->drum, NKICK);
        view_dsp_kick_hit(1.0f, 0, 0.0f, 1.0f);
    } else {
        kdsp_init(&k, 7u);
        memcpy(eff.p, p->kick, sizeof eff.p);
        for (i = 0; i < KP_N; i++)
            eff.p[i] = clampf(eff.p[i], (float)kp_lo(i), (float)kp_hi(i));
        kdsp_hit(&k, &eff, 0.0f, 1.0f, 0);
    }
    out[0] = 0.0f;
    for (i = 0; i < PARTS; i++) {
        if (kick && p->kind != KIND_FAM)
            kdsp_render(&k, &eff, buf, PART);
        if (!kick && i == 25) {
            sy.rel = 1;
            sy.atk = 0;
        }
        power[i] = 0.0f;
        for (j = 0; j < PART; j++) {
            float x;
            if (!kick) {
                noise_next();
                src[S_SEQV] = sy.vel;
                src[S_NSE] = sy.sh;
                src[S_VEG] = sy.veg;
                src[S_FEG] = sy.feg;
                src[S_AEG] = sy.aeg;
                x = sy.silent ? 0.0f : synth_sample(src) * VOICE_LEVEL;
            } else if (p->kind == KIND_FAM) {
                noise_next();
                x = kick_sample() * DRUM_LEVEL;
            } else {
                x = buf[j] * KICK_LEVEL;
            }
            if (fm_fabsf(x) > out[0])
                out[0] = fm_fabsf(x);
            power[i] += x * x * (1.0f / PART);
        }
    }
    for (i = 0; i < 50; i++)
        sum += power[i];
    for (i = 0; i + 10 <= PARTS; i++) {
        float w = 0.0f;
        for (j = 0; j < 10; j++)
            w += power[i + j];
        if (w > best)
            best = w;
    }
    out[1] = sqrtf(best * 0.1f);
    out[2] = sqrtf(sum * 0.02f);
    for (sum = 0.0f, i = 45; i < 55; i++)
        sum += power[i];
    out[3] = sqrtf(sum * 0.1f);
    if (!kick)
        view_dsp_panic();
}
