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
