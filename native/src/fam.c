/* SPDX-License-Identifier: MPL-2.0
 *
 * FAM inside Sprocket: David Amo's MY-FAM voice and drum, and his FM-KICK
 * kicks, played by Sprocket's conductor.
 *
 * His files are used exactly as he published them. MY-FAM's sound code keeps
 * one voice in file-wide variables, so this file includes it whole and swaps
 * those variables in and out: that gives one voice for notes played by hand
 * and one for the pattern, which the tape needs to keep them apart. */
#include "../amo/my-fam/dsp.c"
#undef SR
#include "sprocket.h"
#include "../amo/fm-kick/dsp.h"
#include <stdlib.h>
#include <string.h>

#define GHOST 530               /* a cut-off hit fades out over 12 ms, so it never clicks */

typedef struct {
    __typeof__(sy) sy;
    __typeof__(cs) cs;
    float pw, pph;
    uint8_t eff[NSYN], src[NPATCH], amt[NPATCH];
    fstep_t locks;
    float note, level;
    int held;
} voice_state;

typedef struct {
    /* FAM's own drum */
    __typeof__(kk) kk, kk_ghost;
    uint8_t p[NKICK], p_ghost[NKICK];
    float dgain, dgain_ghost;
    int dghost;
    /* FM-KICK */
    kick_t k, k_ghost;
    kparm_t eff, eff_ghost;
    float kgain, kgain_ghost;
    int kghost;
    fstep_t locks;
    int last;                   /* the kind that was hit last */
} kick_state;

struct fam {
    voice_state v[2];
    kick_state k[2];
};

fam_t *fam_new(void)
{
    fam_t *f = calloc(1, sizeof *f);
    int c;
    dsp_init();
    for (c = 0; c < 2; c++) {
        f->v[c].sy.silent = 1;
        f->v[c].pw = 0.5f;
        f->v[c].level = 1.0f;
        kdsp_init(&f->k[c].k, 0x1234u + (uint32_t)c);
        kdsp_init(&f->k[c].k_ghost, 0x4321u + (uint32_t)c);
    }
    return f;
}

void fam_free(fam_t *f) { free(f); }

static void v_in(const voice_state *s)
{
    sy = s->sy;
    cs = s->cs;
    pwm_w = s->pw;
    pwm_ph = s->pph;
    memcpy(syn_eff, s->eff, NSYN);
    memcpy(patch_src, s->src, NPATCH);
    memcpy(patch_amt, s->amt, NPATCH);
}

static void v_out(voice_state *s)
{
    s->sy = sy;
    s->cs = cs;
    s->pw = pwm_w;
    s->pph = pwm_ph;
}

static void voice_knobs(voice_state *s, const fpat_t *p)
{
    int i;
    memcpy(s->eff, p->voice, NSYN);
    memcpy(s->src, p->src, NPATCH);
    memcpy(s->amt, p->amt, NPATCH);
    for (i = 0; i < s->locks.nlock; i++)
        if (s->locks.lock_id[i] < NSYN)
            s->eff[s->locks.lock_id[i]] = s->locks.lock_val[i];
    s->level = p->vlevel;
}

void fam_voice_on(fam_t *f, int chain, const fpat_t *p, float note, float seqp, float vel, int accent, float gate, const fstep_t *locks)
{
    voice_state *s = &f->v[chain];
    if (locks)
        s->locks = *locks;
    else
        s->locks.nlock = 0;
    voice_knobs(s, p);
    v_in(s);
    dsp_syn_trig(note, clampf(vel, 0.0f, 1.0f), accent, seqp, gate);
    v_out(s);
    s->note = note;
    s->held = 1;
}

void fam_voice_off(fam_t *f, int chain, float note)
{
    voice_state *s = &f->v[chain];
    if (s->held && (note < 0.0f || s->note == note)) {
        s->held = 0;
        s->sy.rel = 1;
        s->sy.atk = 0;
    }
}

/* the kinds (of click, sub, distortion, filter) change only with a new hit: swapped while it rings they would click */
static const uint8_t KINDS[5] = {KP_TYPE, KP_CTYPE, KP_SINT, KP_DTYPE, KP_FTYPE};

static void kick_knobs(kick_state *s, const fpat_t *p, int fresh)
{
    float hold[5];
    int i;
    for (i = 0; i < 5; i++)
        hold[i] = s->eff.p[KINDS[i]];
    memcpy(s->p, p->drum, NKICK);
    memcpy(s->eff.p, p->kick, sizeof s->eff.p);
    for (i = 0; i < s->locks.nlock; i++) {
        int id = s->locks.lock_id[i];
        if (p->kind == KIND_FAM) {
            if (id < NKICK)
                s->p[id] = s->locks.lock_val[i];
        } else if (id < KP_N) {
            s->eff.p[id] = s->locks.lock_val[i];
        }
    }
    for (i = 0; i < KP_N; i++)
        s->eff.p[i] = clampf(s->eff.p[i], (float)kp_lo(i), (float)kp_hi(i));
    if (!fresh && s->k.active)
        for (i = 0; i < 5; i++)
            s->eff.p[KINDS[i]] = hold[i];
}

void fam_kick_on(fam_t *f, int chain, const fpat_t *p, float semis, float vel, float gain, int accent, int flags, const fstep_t *locks)
{
    kick_state *s = &f->k[chain];
    int slide = (flags & KH_SLIDE) && s->k.active && p->kind != KIND_FAM;
    if (s->kk.live) {                   /* whatever still rings fades out under the new hit */
        s->kk_ghost = s->kk;
        memcpy(s->p_ghost, s->p, NKICK);
        s->dgain_ghost = s->dgain;
        s->dghost = GHOST;
        s->kk.live = 0;
    }
    if (s->k.active && !slide) {
        s->k_ghost = s->k;
        s->eff_ghost = s->eff;
        s->kgain_ghost = s->kgain;
        s->kghost = GHOST;
        if (p->kind == KIND_FAM)
            s->k.active = 0;
    }
    if (locks)
        s->locks = *locks;
    else
        s->locks.nlock = 0;
    kick_knobs(s, p, !slide);
    s->last = p->kind;
    if (p->kind == KIND_FAM) {
        kk = s->kk;
        memcpy(kick_p, s->p, NKICK);
        dsp_kick_hit(clampf(vel, 0.0f, 1.0f), accent, semis, clampf(gain, 0.0f, 1.0f));
        s->kk = kk;
        s->dgain = p->klevel;
    } else {
        kdsp_hit(&s->k, &s->eff, semis, clampf(vel, 0.0f, 1.0f), (flags & (KH_SLIDE | KH_REV)) | (accent ? KH_ACC : 0));
        if (s->kghost == GHOST)
            s->k.tail = 0.0f;           /* the fading old hit already hides the step */
        s->kgain = p->klevel * clampf(gain, 0.0f, 1.0f);
    }
}

void fam_live_knobs(fam_t *f, const fpat_t *p)
{
    int c;
    for (c = 0; c < 2; c++) {
        voice_knobs(&f->v[c], p);
        kick_knobs(&f->k[c], p, 0);
        f->k[c].dgain = p->klevel;
    }
}

void fam_panic(fam_t *f)
{
    int c;
    for (c = 0; c < 2; c++) {
        f->v[c].sy.aeg = 0.0f;
        f->v[c].sy.silent = 1;
        f->v[c].held = 0;
        f->k[c].kk.live = 0;
        f->k[c].k.active = 0;
        f->k[c].kghost = f->k[c].dghost = 0;
    }
}

/* every voice as it was when the instrument was switched on; the sounds stay */
void fam_fresh(fam_t *f)
{
    int c;
    fam_panic(f);
    for (c = 0; c < 2; c++) {
        memset(&f->v[c].sy, 0, sizeof f->v[c].sy);
        memset(&f->v[c].cs, 0, sizeof f->v[c].cs);
        f->v[c].sy.silent = 1;
        f->v[c].pw = 0.5f;
        f->v[c].pph = 0.0f;
        memset(&f->k[c].kk, 0, sizeof f->k[c].kk);
        memset(&f->k[c].kk_ghost, 0, sizeof f->k[c].kk_ghost);
        kdsp_init(&f->k[c].k, 0x1234u + (uint32_t)c);
        kdsp_init(&f->k[c].k_ghost, 0x4321u + (uint32_t)c);
    }
}

static int drum_part(__typeof__(kk) *state, const uint8_t *p, float gain, int *ghost, float *out, int n)
{
    int i;
    if (!state->live)
        return 0;
    kk = *state;
    memcpy(kick_p, p, NKICK);
    for (i = 0; i < n; i++) {
        float g = gain;
        if (ghost) {
            if (*ghost <= 0) {
                kk.live = 0;
                break;
            }
            g *= (float)(*ghost)-- * (1.0f / GHOST);
        }
        noise_next();
        out[i] += kick_sample() * g;
    }
    *state = kk;
    return 1;
}

static int kick_render(kick_state *s, float *out, int n)
{
    float buf[BLOCK];
    int any = 0, i;
    any |= drum_part(&s->kk, s->p, s->dgain * DRUM_LEVEL, NULL, out, n);
    if (s->dghost > 0)
        any |= drum_part(&s->kk_ghost, s->p_ghost, s->dgain_ghost * DRUM_LEVEL, &s->dghost, out, n);
    if (s->k.active) {
        kdsp_render(&s->k, &s->eff, buf, (uint32_t)n);
        for (i = 0; i < n; i++)
            out[i] += buf[i] * s->kgain * KICK_LEVEL;
        any = 1;
    }
    if (s->kghost > 0) {
        int m = n < s->kghost ? n : s->kghost;
        kdsp_render(&s->k_ghost, &s->eff_ghost, buf, (uint32_t)m);
        for (i = 0; i < m; i++) {
            float x = (float)(s->kghost - i) * (1.0f / GHOST);
            out[i] += buf[i] * x * x * (3.0f - 2.0f * x) * s->kgain_ghost * KICK_LEVEL;
        }
        s->kghost -= m;
        any = 1;
    }
    return any;
}

static float kick_env(const kick_state *s)
{
    if (s->last == KIND_FAM)
        return s->kk.live ? s->kk.aenv : 0.0f;
    return s->k.active ? clampf(s->k.amp, 0.0f, 1.0f) : 0.0f;
}

/* bits: 1 voice by hand, 2 voice by pattern, 4 kick by hand, 8 kick by pattern */
int fam_render(fam_t *f, const fpat_t *p, float *voice0, float *voice1, float *kick0, float *kick1, int n)
{
    int act = 0, c, i;
    float ke, ke1;
    (void)p;
    act |= kick_render(&f->k[0], kick0, n) ? 4 : 0;
    act |= kick_render(&f->k[1], kick1, n) ? 8 : 0;
    ke = kick_env(&f->k[0]);
    ke1 = kick_env(&f->k[1]);
    if (ke1 > ke)
        ke = ke1;
    for (c = 0; c < 2; c++) {
        voice_state *s = &f->v[c];
        float *out = c ? voice1 : voice0, src[NSRC] = {0}, g = s->level * VOICE_LEVEL;
        if (s->sy.silent)
            continue;
        act |= 1 << c;
        v_in(s);
        src[S_SEQP] = sy.seqp * (1.0f / 24.0f);
        src[S_SEQV] = sy.vel;
        src[S_NSE] = sy.sh;
        src[S_KEG] = ke;
        for (i = 0; i < n; i++) {
            noise_next();
            src[S_VEG] = sy.veg;
            src[S_FEG] = sy.feg;
            src[S_AEG] = sy.aeg;
            out[i] += synth_sample(src) * g;
        }
        v_out(s);
    }
    return act;
}

float kick_range(int knob, int hi) { return (float)(hi ? kp_hi(knob) : kp_lo(knob)); }

/* the plainest kick (FM-KICK's own starting point), for a pattern that has none yet */
const float KICK_SAFE[KICK_KNOBS] = {0,  31, 100, 110, 55, 70, 52, 45, 0, 60, 64, 0,  64, 40, 0,   0,
                                     0,  0,  64,  0,   0,  0,  80, 40, 0, 1,  64, 0,  0,  80, 40,  64,
                                     0,  0,  0,   127, 0, 127, 0,  64, 64, 64, 64, 64, 110, 64, 64, 0};
