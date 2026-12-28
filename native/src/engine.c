/* The conductor: transport, sequencers, tape, mix and export.
 *
 * engine_render_block() makes 128 samples of the whole instrument. Notes and
 * drum hits land on the exact sample they belong to: the block is worked out
 * in short stretches that end wherever something starts or stops. */
#include "sprocket.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

/* ==================================================================== tape */

static float *tape_piece(tape_t *t)
{
    if (t->npool > 0)
        return t->pool[--t->npool];
    return calloc(CHUNK, sizeof(float));        /* only if the app has been asleep */
}

/* pieces nobody needs any more; freed by the main thread */
static float *trash[TAPE_CHUNKS * 8];
static int ntrash;
static void tape_drop(float *p)
{
    if (p && ntrash < (int)(sizeof trash / sizeof trash[0]))
        trash[ntrash++] = p;
}

static void tape_forget_undo(tape_t *t)
{
    int i;
    for (i = 0; i < TAPE_CHUNKS; i++) {
        tape_drop(t->undo[i]);
        t->undo[i] = NULL;
        t->undo_has[i] = 0;
    }
    t->undo_track = -1;
    t->undo_all = 0;
}

static int tape_can_undo(const tape_t *t)
{
    int i;
    if (t->undo_track < 0)
        return 0;
    if (t->undo_all)
        return 1;
    for (i = 0; i < TAPE_CHUNKS; i++)
        if (t->undo_has[i])
            return 1;
    return 0;
}

static int tape_undo(tape_t *t)
{
    int i, track = t->undo_track;
    if (!tape_can_undo(t))
        return 0;
    for (i = 0; i < TAPE_CHUNKS; i++)
        if (t->undo_all || t->undo_has[i]) {
            tape_drop(t->chunk[track][i]);
            t->chunk[track][i] = t->undo[i];
            t->undo[i] = NULL;
            t->undo_has[i] = 0;
        }
    t->undo_track = -1;
    t->undo_all = 0;
    t->version[track]++;
    return 1;
}

static void tape_erase(tape_t *t, int track)
{
    int i;
    tape_forget_undo(t);
    t->undo_track = track;
    t->undo_all = 1;
    for (i = 0; i < TAPE_CHUNKS; i++) {
        t->undo[i] = t->chunk[track][i];
        t->chunk[track][i] = NULL;
    }
    t->version[track]++;
}

static void tape_clear(tape_t *t)
{
    int i, k;
    tape_forget_undo(t);
    for (k = 0; k < TRACKS; k++) {
        for (i = 0; i < TAPE_CHUNKS; i++) {
            tape_drop(t->chunk[k][i]);
            t->chunk[k][i] = NULL;
        }
        t->version[k]++;
    }
}

static int tape_has(const tape_t *t, int track)
{
    int i;
    for (i = 0; i < TAPE_CHUNKS; i++)
        if (t->chunk[track][i])
            return 1;
    return 0;
}

static int64_t tape_end(const tape_t *t)
{
    int k, i, last = 0;
    for (k = 0; k < TRACKS; k++)
        for (i = TAPE_CHUNKS - 1; i >= last; i--)
            if (t->chunk[k][i]) {
                last = i + 1;
                break;
            }
    return (int64_t)last * CHUNK;
}

static int tape_read(tape_t *t, int64_t pos, float *l, float *r, int n)
{
    int ci = (int)(pos / CHUNK), off = (int)(pos % CHUNK), k, i, any = 0;
    if (pos < 0 || ci >= TAPE_CHUNKS)
        return 0;
    for (k = 0; k < TRACKS; k++) {
        const float *ch = t->chunk[k][ci];
        float lv, gl, gr, pk = 0.0f;
        if (!ch || t->mute[k])
            continue;
        ch += off;
        lv = t->level[k] * t->level[k] * 1.5625f;
        gl = lv * (t->pan[k] > 0.0f ? 1.0f - t->pan[k] : 1.0f);
        gr = lv * (t->pan[k] < 0.0f ? 1.0f + t->pan[k] : 1.0f);
        for (i = 0; i < n; i++) {
            float s = ch[i];
            l[i] += s * gl;
            r[i] += s * gr;
            if (s > pk)
                pk = s;
        }
        if (pk * lv > t->peak[k])
            t->peak[k] = pk * lv;
        any = 1;
    }
    return any;
}

static void tape_write(tape_t *t, int track, int64_t pos, const float *src, int n)
{
    int ci, off, i;
    float *ch;
    if (pos < 0 || pos + n > TAPE_MAX)
        return;
    ci = (int)(pos / CHUNK);
    off = (int)(pos % CHUNK);
    ch = t->chunk[track][ci];
    if (t->take_open && !t->undo_has[ci]) {
        t->undo_has[ci] = 1;
        if (ch) {
            float *copy = tape_piece(t);
            if (copy)
                memcpy(copy, ch, CHUNK * sizeof(float));
            t->undo[ci] = copy;
        } else {
            t->undo[ci] = NULL;
        }
    }
    if (!ch) {
        ch = tape_piece(t);
        if (!ch)
            return;
        t->chunk[track][ci] = ch;
    }
    for (i = 0; i < n; i++)
        ch[off + i] += src[i];
    t->version[track]++;
}

/* =============================================================== life cycle */

static void make_click(float *out, double freq)
{
    int i;
    for (i = 0; i < 1323; i++)
        out[i] = (float)(sin(TAU * freq * i / SRATE) * exp(-(double)i / (SRATE * 0.006)) * 0.5);
}

static void default_fpat(fpat_t *p)
{
    static const uint8_t BASS[FAM_SYN] = {64, 12, 100, 20, 62, 12, 80, 20, 0, 0, 0, 50, 40, 55, 0, 80, 60, 0, 75, 100, 30, 80, 0, 64};
    static const uint8_t DRUM[FAM_DRUM] = {30, 40, 45, 70, 20, 20, 100, 0, 0, 0, 0, 0};
    int i;
    memset(p, 0, sizeof *p);
    p->vlen = p->klen = STEPS;
    memcpy(p->voice, BASS, sizeof BASS);
    memcpy(p->drum, DRUM, sizeof DRUM);
    memcpy(p->kick, KICK_SAFE, sizeof KICK_SAFE);
    for (i = 0; i < FAM_JACKS; i++)
        p->amt[i] = 64;
    p->vlevel = p->klevel = 1.0f;
}

static void update_loop(engine_t *e);
static void resync(engine_t *e);
static void apply_fam_fx(engine_t *e);

engine_t *engine_new(void)
{
    engine_t *e = calloc(1, sizeof *e);
    int i;
    tables_init();
    lock_init(&e->lock);
    e->synth = calloc(1, sizeof *e->synth);
    synth_init(e->synth);
    drums_init(&e->drums);
    for (i = 0; i < 2; i++) {
        sfx_init(&e->fx[i]);
        sfx_init(&e->fam_fx[i]);
    }
    e->reverb.size = 0.6f;
    e->fam = fam_new();
    e->rack = rack_new();
    e->tape.undo_track = -1;
    for (i = 0; i < TRACKS; i++)
        e->tape.level[i] = 0.8f;
    e->fx_lane = calloc(TAPE_BLOCKS, sizeof(uint16_t));
    e->fx_undo = calloc(TAPE_BLOCKS, sizeof(uint16_t));
    e->loop_on = e->metronome = 1;
    e->loop_bars = 4;
    e->count_in_beats = 4;
    e->bpm = 100.0;
    e->cur_step = e->fam_step = e->kick_step = -1;
    e->queued = -1;
    e->take_left = -1;
    e->drum_on = e->seq_on = e->fam_on = e->kick_on = 1;
    e->master = 0.8f;
    e->space = 0.25f;
    e->click_pos = -1;
    e->dice = 0x9E3779B9u;
    e->out_at = BLOCK;
    make_click(e->click_lo, 1100.0);
    make_click(e->click_hi, 1650.0);
    e->click = e->click_lo;
    for (i = 0; i < PATTERNS; i++)
        default_fpat(&e->fpat[i]);
    update_loop(e);
    resync(e);
    engine_house(e);
    return e;
}

void engine_free(engine_t *e)
{
    int i, k;
    if (!e)
        return;
    tape_clear(&e->tape);
    for (i = 0; i < ntrash; i++)
        free(trash[i]);
    ntrash = 0;
    for (i = 0; i < e->tape.npool; i++)
        free(e->tape.pool[i]);
    for (i = 0; i < HIT_POOL; i++)
        free(e->drums.pool[i].buf);
    for (k = 0; k < 2; k++) {
        free(e->fx[k].line);
        free(e->fam_fx[k].line);
    }
    free(e->synth->sample);
    free(e->synth);
    fam_free(e->fam);
    rack_free(e->rack);
    free(e->fx_lane);
    free(e->fx_undo);
    lock_free(&e->lock);
    free(e);
}

void engine_lock(engine_t *e) { lock_take(&e->lock); }
void engine_unlock(engine_t *e) { lock_give(&e->lock); }

/* keep silent tape ready, throw away what is no longer needed */
void engine_house(engine_t *e)
{
    float *old[16];
    int n = 0, i, want;
    engine_lock(e);
    want = POOL - e->tape.npool;
    while (n < 16 && ntrash > 0)
        old[n++] = trash[--ntrash];
    engine_unlock(e);
    for (i = 0; i < n; i++)
        free(old[i]);
    for (i = 0; i < want; i++) {
        float *p = calloc(CHUNK, sizeof(float));
        if (!p)
            break;
        p[0] = 0.0f;
        for (n = 0; n < CHUNK; n += 1024)
            ((volatile float *)p)[n] = 0.0f;    /* touch it now, not while recording */
        engine_lock(e);
        if (e->tape.npool < POOL) {
            e->tape.pool[e->tape.npool++] = p;
            p = NULL;
        }
        engine_unlock(e);
        free(p);
    }
}

static void tell(engine_t *e, int what)
{
    if (e->nnotices < NOTICES)
        e->notices[e->nnotices++] = what;
}

/* ================================================================ transport */

static double step_len(const engine_t *e) { return SRATE * 15.0 / e->bpm; }
static double step_time(const engine_t *e, int64_t k, double sps)
{
    return (double)k * sps + ((k & 1) ? e->swing * sps * 0.5 : 0.0);
}
static int64_t floor_block(double x) { return (int64_t)floor(x / BLOCK) * BLOCK; }

static void update_loop(engine_t *e)
{
    double bar = step_len(e) * STEPS;
    int64_t top = floor_block(TAPE_MAX);
    e->loop_a = floor_block(e->loop_start * bar);
    e->loop_b = floor_block((e->loop_start + e->loop_bars) * bar);
    if (e->loop_b > top)
        e->loop_b = top;
    if (e->loop_b <= e->loop_a)
        e->loop_b = e->loop_a + BLOCK * 8;
}

static void resync(engine_t *e)
{
    double sps = step_len(e);
    int64_t k = (int64_t)floor((double)e->pos / sps);
    while (step_time(e, k, sps) < (double)e->pos)
        k++;
    e->next_k = k;
}

static void pattern_silence(engine_t *e)
{
    synth_all_off(e->synth, 1);
    fam_voice_off(e->fam, 1, -1.0f);
    e->noffs = 0;
    e->npend = 0;
}

static void fam_lanes_from(engine_t *e)
{
    e->fam_c[0] = e->fam_c[1] = (uint32_t)(e->next_k < 0 ? 0 : e->next_k);
}

static void into_loop(engine_t *e)
{
    if (e->loop_on && (e->pos < e->loop_a || e->pos >= e->loop_b))
        e->pos = e->loop_a;
}

static void begin_take(engine_t *e)
{
    tape_forget_undo(&e->tape);
    e->tape.undo_track = e->rec_track;
    e->tape.take_open = 1;
    e->recording = 1;
    e->take_left = e->loop_on ? e->loop_b - e->loop_a : -1;
    e->take_had_drum = e->take_had_seq = e->take_had_fam = 0;
    memcpy(e->fx_undo, e->fx_lane, TAPE_BLOCKS * sizeof(uint16_t));
    e->fx_undo_ok = 0;
}

static void finish_take(engine_t *e, int lap_done)
{
    e->recording = 0;
    e->tape.take_open = 0;
    tell(e, N_TAKE_DONE);
    if (!lap_done)
        return;
    /* the patterns are on tape now: rest the live copies so nothing is heard twice */
    if (e->take_had_drum && e->drum_on) {
        e->drum_on = 0;
        tell(e, N_DRUMS_PRINTED);
    }
    if (e->take_had_seq && e->seq_on) {
        e->seq_on = 0;
        synth_all_off(e->synth, 1);
        e->noffs = 0;
        tell(e, N_SEQ_PRINTED);
    }
    if (e->take_had_fam && (e->fam_on || e->kick_on)) {
        e->fam_on = e->kick_on = 0;
        fam_voice_off(e->fam, 1, -1.0f);
        e->npend = 0;
        tell(e, N_FAM_PRINTED);
    }
}

static void start_rolling(engine_t *e)
{
    resync(e);
    fam_lanes_from(e);
    e->playing = 1;
}

/* ================================================================ sequencer */

enum { EV_OFF, EV_NOTE, EV_DRUM, EV_KICK, EV_VOICE, EV_VOICE_OFF };
typedef struct { int off, kind, a, accent; float vel, gate; } ev_t;
typedef struct { ev_t e[192]; int n; } evs_t;

static void add_ev(evs_t *q, int off, int kind, int a, float vel, int accent, float gate)
{
    int i;
    ev_t x = {off, kind, a, accent, vel, gate};
#ifdef SPROCKET_EXACT
    x.off = 0;
#else
    x.off = clampi(off, 0, BLOCK - 1);
#endif
    if (q->n >= 192)
        return;
    for (i = q->n++; i > 0 && (q->e[i - 1].off > x.off || (q->e[i - 1].off == x.off && q->e[i - 1].kind > kind)); i--)
        q->e[i] = q->e[i - 1];
    q->e[i] = x;
}

/* the odds and the "every so many times round" conditions, as on FAM: 1:1 1:2 2:2 1:3 2:3 3:3 1:4 2:4 3:4 4:4 50% */
static int cond_ok(engine_t *e, int cond, uint32_t pass)
{
    static const uint8_t WHICH[10] = {1, 1, 2, 1, 2, 3, 1, 2, 3, 4}, OF[10] = {1, 2, 2, 3, 3, 3, 4, 4, 4, 4};
    if (cond <= 0)
        return 1;
    if (cond >= 10)
        return (int)(xr32(&e->dice) & 1u);
    return pass % OF[cond] == (uint32_t)(WHICH[cond] - 1);
}

static void later(engine_t *e, double in_samples, int kind, int step, float vel, float gate)
{
    fpend_t *p;
    if (e->npend >= FPEND)
        return;
    p = &e->pend[e->npend++];
    p->at = e->clock + (uint64_t)(in_samples > 0.0 ? in_samples : 0.0);
    p->kind = (uint8_t)kind;
    p->step = (uint8_t)step;
    p->accent = 0;
    p->vel = vel;
    p->gate = gate;
}

static void fam_lane_step(engine_t *e, evs_t *q, int lane, int off, double from_now, double dur)
{
    const fpat_t *p = &e->fpat[e->pattern];
    int len = clampi(lane ? p->klen : p->vlen, 1, STEPS), i, hits, r;
    uint32_t c = e->fam_c[lane]++;
    const fstep_t *s;
    float vel, gate;
    i = (int)(c % (uint32_t)len);
    if (lane)
        e->kick_step = i;
    else
        e->fam_step = i;
    if (!(lane ? e->kick_on : e->fam_on))
        return;
    s = lane ? &p->k[i] : &p->v[i];
    if (!s->on || !cond_ok(e, s->cond, c / (uint32_t)len))
        return;
    e->take_had_fam = 1;
    hits = 1 + (s->rat & 3);
    vel = s->vel;
    gate = s->gate <= 0.0f ? 0.0f : (float)(s->gate * dur / hits);
    add_ev(q, off, lane ? EV_KICK : EV_VOICE, i, vel, s->on == 2, lane ? 0.0f : gate);
    for (r = 1; r < hits; r++)          /* repeats: a touch quieter, evenly spread over the step */
        later(e, from_now + dur * r / hits, lane ? EV_KICK : EV_VOICE, i, vel * (lane ? 0.85f : 0.9f), lane ? 1.0f : gate);
}

/* Find everything that starts or stops inside this block. Returns the click to
 * play (-1 none, 0 beat, 1 first beat of the bar). */
static int sequence(engine_t *e, evs_t *q, int n)
{
    double sps = step_len(e), end = (double)(e->pos + n);
    int click = -1, i, j, d;
    for (;;) {
        int64_t k = e->next_k;
        double t = step_time(e, k, sps), dur;
        int step, off;
        if (t >= end)
            break;
        off = (int)ceil(t - (double)e->pos);
        off = clampi(off, 0, n - 1);
        step = (int)(((k % STEPS) + STEPS) % STEPS);
        if (step == 0 && e->queued >= 0) {
            if (e->pattern != e->queued)
                e->fam_c[0] = e->fam_c[1] = 0;
            e->pattern = e->queued;
            e->queued = -1;
            apply_fam_fx(e);
            tell(e, N_PATTERN);
        }
        e->cur_step = step;
        if ((k & 3) == 0)
            click = step == 0 ? 1 : 0;
        if (e->drum_on)
            for (d = 0; d < DRUMS; d++) {
                int v = e->pat[e->pattern].drums[d][step];
                if (v) {
                    add_ev(q, off, EV_DRUM, d, v == 1 ? 0.72f : 1.0f, 0, 0.0f);
                    e->take_had_drum = 1;
                }
            }
        if (e->seq_on) {
            const nstep_t *st = &e->pat[e->pattern].notes[step];
            double off_at = (double)e->pos + floor(st->len * sps * 0.92);
#ifndef SPROCKET_EXACT
            off_at = t + st->len * sps * 0.92;
#endif
            for (i = 0; i < st->n; i++) {
                for (j = e->noffs - 1; j >= 0; j--)
                    if (e->offs[j].note == st->note[i])
                        e->offs[j] = e->offs[--e->noffs];
                add_ev(q, off, EV_NOTE, st->note[i], st->vel, 0, 0.0f);
                if (e->noffs < 64) {
                    e->offs[e->noffs].at = off_at;
                    e->offs[e->noffs++].note = st->note[i];
                }
                e->take_had_seq = 1;
            }
        }
        dur = step_time(e, k + 1, sps) - t;
        fam_lane_step(e, q, 1, off, t - (double)e->pos, dur);
        fam_lane_step(e, q, 0, off, t - (double)e->pos, dur);
        e->next_k = k + 1;
    }
    for (i = 0; i < e->noffs;) {
        if (e->offs[i].at < end) {
            add_ev(q, (int)(e->offs[i].at - (double)e->pos), EV_OFF, e->offs[i].note, 0.0f, 0, 0.0f);
            e->offs[i] = e->offs[--e->noffs];
        } else {
            i++;
        }
    }
    for (i = 0; i < e->npend;) {
        fpend_t *p = &e->pend[i];
        if (p->at < e->clock + (uint64_t)n) {
            add_ev(q, (int)(p->at > e->clock ? p->at - e->clock : 0), p->kind, p->step, p->vel, 0, p->gate);
            e->pend[i] = e->pend[--e->npend];
        } else {
            i++;
        }
    }
    return click;
}

#ifdef SPROCKET_SPY
void (*engine_spy)(int kind, int what, uint64_t when, float vel);     /* for the timing checks */
#endif

static void fire(engine_t *e, const ev_t *v)
{
    const fpat_t *p = &e->fpat[e->pattern];
#ifdef SPROCKET_SPY
    if (engine_spy)
        engine_spy(v->kind, v->a, e->clock + (uint64_t)v->off, v->vel);
#endif
    switch (v->kind) {
    case EV_OFF:
        synth_note_off(e->synth, v->a, 1);
        break;
    case EV_NOTE:
        synth_note_on(e->synth, v->a, v->vel, 1);
        break;
    case EV_DRUM:
        drums_trigger(&e->drums, v->a, v->vel, 1);
        break;
    case EV_KICK: {
        const fstep_t *s = &p->k[v->a];
        /* (a repeat is always a fresh hit, never a slide) */
        fam_kick_on(e->fam, 1, p, s->note, 1.0f, v->vel, v->accent, v->gate > 0.0f ? s->flags & 2 : s->flags, s);
        break;
    }
    case EV_VOICE: {
        const fstep_t *s = &p->v[v->a];
        fam_voice_on(e->fam, 1, p, s->note, s->seqp, v->vel, v->accent, v->gate, s);
        break;
    }
    default:
        break;
    }
}

/* =================================================================== render */

void engine_render_block(engine_t *e)
{
    enum { N = BLOCK };
    static float sp[N], ss[N], dp[N], ds[N], fp[N], fs[N], l[N], r[N], mono[N];
    evs_t q;
    int click = -1, counting = e->count_in_left > 0, at = 0, i = 0, j, act, act_p, act_s, fam_act = 0, dact = 0;
    int live, tape_on = 0, rolling = 0;
    uint32_t bits;
    float g, pk = 0.0f;
    q.n = 0;
    memset(sp, 0, sizeof sp);
    memset(ss, 0, sizeof ss);
    memset(dp, 0, sizeof dp);
    memset(ds, 0, sizeof ds);
    memset(fp, 0, sizeof fp);
    memset(fs, 0, sizeof fs);
    memset(l, 0, sizeof l);
    memset(r, 0, sizeof r);

    if (counting) {
        double spb = step_len(e) * 4.0;
        if (e->ci_elapsed == 0 || (int)((double)(e->ci_elapsed + N) / spb) > (int)((double)e->ci_elapsed / spb))
            click = e->ci_elapsed == 0 ? 1 : 0;
        e->ci_elapsed += N;
        e->count_in_left -= N;
        if (e->count_in_left <= 0) {
            e->count_in_left = 0;
            start_rolling(e);
            begin_take(e);
        }
    } else if (e->playing) {
        rolling = 1;
        click = sequence(e, &q, N);
    }

    act = 0;
    while (at < N) {
        int to = at + SEG;
        while (i < q.n && q.e[i].off <= at)
            fire(e, &q.e[i++]);
        if (to > N)
            to = N;
        if (i < q.n && q.e[i].off < to)
            to = q.e[i].off;
        act |= synth_render(e->synth, sp + at, ss + at, to - at);
        dact |= drums_render(&e->drums, dp + at, ds + at, to - at);
        fam_act |= fam_render(e->fam, &e->fpat[e->pattern], fp + at, fs + at, dp + at, ds + at, to - at);
        at = to;
    }
    act_p = sfx_process(&e->fx[0], sp, N, (act & 1) != 0);
    act_s = sfx_process(&e->fx[1], ss, N, (act & 2) != 0);
    act_p |= sfx_process(&e->fam_fx[0], fp, N, (fam_act & 1) != 0);
    act_s |= sfx_process(&e->fam_fx[1], fs, N, (fam_act & 2) != 0);
    act_p |= (dact & 1) != 0 || (fam_act & 4) != 0;
    act_s |= (dact & 2) != 0 || (fam_act & 8) != 0;
    for (j = 0; j < N; j++) {
        sp[j] += dp[j] + fp[j];
        ss[j] += ds[j] + fs[j];
    }

    bits = e->fx_held;
    if (rolling) {
        int64_t block = e->pos / N;
        tape_on = tape_read(&e->tape, e->pos, l, r, N);
        if (block < TAPE_BLOCKS)
            bits |= e->fx_lane[block];
        if (e->recording) {
            int64_t wp = e->pos - e->comp;
            if (e->loop_on && wp < e->loop_a)
                wp += e->loop_b - e->loop_a;
            if (act_s)
                tape_write(&e->tape, e->rec_track, e->pos, ss, N);
            if (act_p)
                tape_write(&e->tape, e->rec_track, wp, sp, N);
            if (e->fx_held && wp >= 0 && wp / N < TAPE_BLOCKS) {
                e->fx_lane[wp / N] |= (uint16_t)e->fx_held;
                e->fx_undo_ok = 1;
                e->fx_lane_used = 1;
                e->fx_version++;
            }
            /* with the loop on, a take is exactly one lap long, wherever it started */
            if (e->take_left > 0) {
                e->take_left -= N;
                if (e->take_left <= 0)
                    finish_take(e, 1);
            }
        }
    }
    e->fx_now = bits;

    live = act_p || act_s;
    if (click >= 0 && (e->metronome || counting)) {
        e->click = click == 1 ? e->click_hi : e->click_lo;
        e->click_pos = 0;
    }

    /* the mix: live sound, tape, room, FX rack, click, volume, limiter */
    if (live)
        for (j = 0; j < N; j++) {
            float m = sp[j] + ss[j];
            l[j] += m;
            r[j] += m;
        }
    for (j = 0; j < N; j++)
        mono[j] = (l[j] + r[j]) * 0.5f;
    if (live || tape_on || e->click_pos >= 0)
        e->idle_blocks = 0;
    else
        e->idle_blocks++;
    if (e->idle_blocks > 2600) {        /* silent for a good while: nothing left to ring */
        memset(e->out, 0, sizeof e->out);
        e->out_peak *= 0.9f;
        for (j = 0; j < N; j++)
            e->scope[(e->scope_w++) & (SCOPE - 1)] = 0.0f;
    } else {
        double beats = e->playing ? (double)e->pos / (step_len(e) * 4.0) : (double)e->clock / (step_len(e) * 4.0);
        int64_t sixteenth = (int64_t)floor(beats * 4.0);
        reverb_process(&e->reverb, mono, l, r, N, powf(e->space, 1.5f), live || tape_on);
        if (sixteenth != e->fx_16th) {
            e->fx_16th = sixteenth;
            rack_step(e->rack, (uint32_t)sixteenth);
        }
        /* echoes and the hall ring on after a pad is let go: stay awake for them */
        if (rack_process(e->rack, bits, e->fx_final, l, r, N, e->bpm, fmod(beats, 4096.0) * 960.0) > 1 && e->idle_blocks > 1300)
            e->idle_blocks = 1300;
        for (j = 0; j < N; j++)
            e->scope[(e->scope_w++) & (SCOPE - 1)] = (l[j] + r[j]) * 0.5f;
        if (e->click_pos >= 0) {
            int count = 1323 - e->click_pos < N ? 1323 - e->click_pos : N;
            for (j = 0; j < count; j++) {
                l[j] += e->click[e->click_pos + j];
                r[j] += e->click[e->click_pos + j];
            }
            e->click_pos = e->click_pos + count < 1323 ? e->click_pos + count : -1;
        }
        g = e->master * e->master * 1.25f;
        for (j = 0; j < N; j++) {       /* gentle limiter: untouched below 0.8, squeezed smoothly above */
            float a = l[j] * g, b = r[j] * g;
            if (a > 0.8f)
                a = 0.8f + 0.2f * tanhf((a - 0.8f) * 5.0f);
            else if (a < -0.8f)
                a = -0.8f - 0.2f * tanhf((-a - 0.8f) * 5.0f);
            if (b > 0.8f)
                b = 0.8f + 0.2f * tanhf((b - 0.8f) * 5.0f);
            else if (b < -0.8f)
                b = -0.8f - 0.2f * tanhf((-b - 0.8f) * 5.0f);
            e->out[2 * j] = a;
            e->out[2 * j + 1] = b;
            if (a > pk)
                pk = a;
        }
        e->out_peak = e->out_peak * 0.97f > pk ? e->out_peak * 0.97f : pk;
    }

    e->clock += N;
    if (rolling && e->playing) {
        e->pos += N;
        if (e->loop_on) {
            if (e->pos >= e->loop_b) {
                e->pos = e->loop_a;
                for (j = 0; j < e->noffs; j++)
                    e->offs[j].at -= (double)(e->loop_b - e->loop_a);
                resync(e);
            }
        } else if (e->pos + N >= TAPE_MAX) {
            if (e->recording)
                finish_take(e, 0);
            e->playing = 0;
            pattern_silence(e);
            tell(e, N_TAPE_END);
        }
    }
}

void engine_pull(engine_t *e, float *stereo, int frames)
{
    double t0 = seconds_now(), spent;
    int total = frames;
    engine_lock(e);
    while (frames > 0) {
        int have, n;
        if (e->offline) {
            memset(stereo, 0, (size_t)frames * 2 * sizeof(float));
            break;
        }
        if (e->out_at >= BLOCK) {
            engine_render_block(e);
            e->out_at = 0;
        }
        have = BLOCK - e->out_at;
        n = frames < have ? frames : have;
        memcpy(stereo, e->out + 2 * e->out_at, (size_t)n * 2 * sizeof(float));
        e->out_at += n;
        stereo += 2 * n;
        frames -= n;
    }
    engine_unlock(e);
    if (total > 0) {
        spent = (seconds_now() - t0) / ((double)total / SRATE);
        e->load += (float)((spent - e->load) * 0.02);
    }
}

/* =================================================================== export */

static void export_begin(engine_t *e, int64_t from, int use_loop)
{
    e->offline = 1;
    e->saved.playing = e->playing;
    e->saved.pos = e->pos;
    e->saved.loop_on = e->loop_on;
    e->saved.metronome = e->metronome;
    e->saved.drum_on = e->drum_on;
    e->saved.seq_on = e->seq_on;
    e->saved.fam_on = e->fam_on | e->kick_on << 1;
    e->saved.fx_held = e->fx_held;
    if (e->recording)
        finish_take(e, 0);
    synth_panic(e->synth);
    drums_panic(&e->drums);
    fam_panic(e->fam);
    e->noffs = e->npend = 0;
    e->count_in_left = 0;
    e->metronome = 0;
    e->fx_held = 0;
    e->loop_on = use_loop;
    e->pos = floor_block((double)from);
    start_rolling(e);
    e->idle_blocks = 0;
}

static void export_end(engine_t *e)
{
    synth_panic(e->synth);
    drums_panic(&e->drums);
    fam_panic(e->fam);
    e->noffs = e->npend = 0;
    e->playing = e->recording = 0;
    e->pos = e->saved.pos;
    e->loop_on = e->saved.loop_on;
    e->metronome = e->saved.metronome;
    e->drum_on = e->saved.drum_on;
    e->seq_on = e->saved.seq_on;
    e->fam_on = e->saved.fam_on & 1;
    e->kick_on = e->saved.fam_on >> 1;
    e->fx_held = e->saved.fx_held;
    e->cur_step = e->fam_step = e->kick_step = -1;
    resync(e);
    e->offline = 0;
}

void engine_export_pcm(engine_t *e, int16_t *out, int blocks)
{
    int b, i;
    for (b = 0; b < blocks; b++) {
        engine_render_block(e);
        for (i = 0; i < BLOCK * 2; i++)
            *out++ = (int16_t)(clampf(e->out[i], -1.0f, 1.0f) * 32767.0f);
    }
}

/* ================================================== what the app can ask for */

static void apply_fam_fx(engine_t *e)
{
    const fpat_t *p = &e->fpat[e->pattern];
    int i;
    for (i = 0; i < 2; i++) {
        sfx_set_type(&e->fam_fx[i], p->fx);
        memcpy(e->fam_fx[i].p, p->fxp, sizeof p->fxp);
    }
}

static void set_field(engine_t *e, int f, double v)
{
    int on = v != 0.0;
    switch (f) {
    case F_METRONOME: e->metronome = on; break;
    case F_COUNT_IN: e->count_in_beats = clampi((int)v, 0, 16); break;
    case F_REC_TRACK: e->rec_track = clampi((int)v, 0, TRACKS - 1); break;
    case F_PATTERN:
        if (e->pattern != clampi((int)v, 0, PATTERNS - 1)) {
            e->pattern = clampi((int)v, 0, PATTERNS - 1);
            apply_fam_fx(e);
        }
        break;
    case F_QUEUED: e->queued = clampi((int)v, -1, PATTERNS - 1); break;
    case F_DRUM_ON: e->drum_on = on; break;
    case F_SEQ_ON:
        e->seq_on = on;
        if (!on)
            synth_all_off(e->synth, 1);
        break;
    case F_FAM_ON:
        e->fam_on = on;
        if (!on)
            fam_voice_off(e->fam, 1, -1.0f);
        break;
    case F_KICK_ON: e->kick_on = on; break;
    case F_MASTER: e->master = clampf((float)v, 0.0f, 1.0f); break;
    case F_SPACE: e->space = clampf((float)v, 0.0f, 1.0f); break;
    case F_ROOM: e->reverb.size = clampf((float)v, 0.0f, 1.0f); break;
    case F_COMP: e->comp = floor_block(clampd(v, 0.0, SRATE)); break;
    case F_PLAYING:                     /* export: the song is over, let the echoes ring */
        if (!on) {
            e->playing = 0;
            synth_all_off(e->synth, -1);
            fam_voice_off(e->fam, 1, -1.0f);
            e->noffs = e->npend = 0;
        }
        break;
    default: break;
    }
}

static double get_field(engine_t *e, int f)
{
    switch (f) {
    case F_METRONOME: return e->metronome;
    case F_COUNT_IN: return e->count_in_beats;
    case F_REC_TRACK: return e->rec_track;
    case F_PATTERN: return e->pattern;
    case F_QUEUED: return e->queued;
    case F_DRUM_ON: return e->drum_on;
    case F_SEQ_ON: return e->seq_on;
    case F_FAM_ON: return e->fam_on;
    case F_KICK_ON: return e->kick_on;
    case F_MASTER: return e->master;
    case F_SPACE: return e->space;
    case F_ROOM: return e->reverb.size;
    case F_COMP: return (double)e->comp;
    case F_PLAYING: return e->playing;
    case F_RECORDING: return e->recording;
    case F_POS: return (double)e->pos;
    case F_LOOP_A: return (double)e->loop_a;
    case F_LOOP_B: return (double)e->loop_b;
    case F_COUNT_LEFT: return (double)e->count_in_left;
    case F_STEP: return e->cur_step;
    case F_FAM_STEP: return e->fam_step;
    case F_KICK_STEP: return e->kick_step;
    case F_PEAK: return e->out_peak;
    case F_LOAD: return e->load;
    case F_FX_NOW: return e->fx_now;
    case F_FX_USED: return e->fx_lane_used;
    case F_FX_VERSION: return e->fx_version;
    case F_CLOCK: return (double)e->clock;
    case F_LOOP_ON: return e->loop_on;
    default: return 0.0;
    }
}

double engine_cmd(engine_t *e, int op, double a, double b, double c, double d)
{
    double out = 0.0;
    int i;
    if (op == OP_HOUSE) {
        engine_house(e);
        android_audio_poll(e);
        return 0.0;
    }
    if (op == OP_AUDIO_OPEN)
        return android_audio_open(e);
    if (op == OP_AUDIO_CLOSE) {
        android_audio_close();
        return 0.0;
    }
    if (op == OP_AUDIO_INFO)
        return android_audio_info((int)a);
    if (op == OP_GET)
        return get_field(e, (int)a);
    if (op == OP_TAPE_VERSION)
        return e->tape.version[clampi((int)a, 0, TRACKS - 1)];
    if (op == OP_TAPE_HAS)
        return tape_has(&e->tape, clampi((int)a, 0, TRACKS - 1));
    if (op == OP_TAPE_END)
        return (double)tape_end(&e->tape);
    engine_lock(e);
    switch (op) {
    case OP_NOTE_ON: synth_note_on(e->synth, clampi((int)a, 0, 127), (float)b, 0); break;
    case OP_NOTE_OFF: synth_note_off(e->synth, (int)a, 0); break;
    case OP_DRUM_HIT: drums_trigger(&e->drums, (int)a, (float)b, 0); break;
    case OP_PANIC:
        synth_panic(e->synth);
        drums_panic(&e->drums);
        fam_panic(e->fam);
        e->noffs = e->npend = 0;
        e->fx_held = 0;
        break;
    case OP_ALL_OFF:
        synth_all_off(e->synth, (int)a);
        break;
    case OP_ENGINE: synth_set_engine(e->synth, (int)a); break;
    case OP_SYNTH_FX:
        for (i = 0; i < 2; i++)
            sfx_set_type(&e->fx[i], (int)a);
        break;
    case OP_TEMPO:
        e->bpm = clampd(a, 40.0, 240.0);
        for (i = 0; i < 2; i++)
            e->fx[i].bpm = e->fam_fx[i].bpm = e->bpm;
        update_loop(e);
        resync(e);
        break;
    case OP_LOOP:
        e->loop_on = a != 0.0;
        e->loop_start = (int)b > 0 ? (int)b : 0;
        e->loop_bars = clampi((int)c, 1, 64);
        update_loop(e);
        if (e->loop_on && (e->pos < e->loop_a || e->pos >= e->loop_b)) {
            e->pos = e->loop_a;
            resync(e);
        }
        break;
    case OP_SWING:
        e->swing = clampf((float)a, 0.0f, 0.9f);
        if (e->playing) {               /* never play a step twice because it moved */
            int64_t k = e->next_k;
            resync(e);
            if (e->next_k < k)
                e->next_k = k;
        }
        break;
    case OP_PLAY:
        if (!e->playing && e->count_in_left <= 0) {
            into_loop(e);
            start_rolling(e);
        }
        break;
    case OP_STOP:
        if (e->recording)
            finish_take(e, 0);
        if (!e->playing && e->count_in_left <= 0)       /* stop while stopped rewinds */
            e->pos = e->loop_on ? e->loop_a : 0;
        e->playing = 0;
        e->count_in_left = 0;
        pattern_silence(e);
        e->cur_step = e->fam_step = e->kick_step = -1;
        break;
    case OP_SEEK: {
        int64_t top = floor_block(TAPE_MAX) - BLOCK, p = floor_block(a);
        e->pos = p < 0 ? 0 : p > top ? top : p;
        pattern_silence(e);
        resync(e);
        fam_lanes_from(e);
        break;
    }
    case OP_RECORD:
        if (e->recording) {
            finish_take(e, 0);
        } else if (e->count_in_left > 0) {
            e->count_in_left = 0;
        } else if (e->playing) {
            begin_take(e);
        } else {
            into_loop(e);
            if (e->count_in_beats > 0) {
                e->count_in_left = floor_block(e->count_in_beats * step_len(e) * 4.0);
                e->ci_elapsed = 0;
            } else {
                start_rolling(e);
                begin_take(e);
            }
        }
        break;
    case OP_MIX:
        i = clampi((int)a, 0, TRACKS - 1);
        e->tape.level[i] = (float)b;
        e->tape.pan[i] = (float)c;
        e->tape.mute[i] = d != 0.0;
        break;
    case OP_CAN_UNDO: out = tape_can_undo(&e->tape) || e->fx_undo_ok; break;
    case OP_UNDO:
        out = tape_undo(&e->tape);
        if (e->fx_undo_ok) {
            uint16_t *t = e->fx_lane;
            e->fx_lane = e->fx_undo;
            e->fx_undo = t;
            e->fx_undo_ok = 0;
            e->fx_version++;
            e->fx_lane_used = 0;
            for (i = 0; i < TAPE_BLOCKS && !e->fx_lane_used; i++)
                e->fx_lane_used = e->fx_lane[i] != 0;
            out = 1;
        }
        break;
    case OP_ERASE:
        tape_erase(&e->tape, clampi((int)a, 0, TRACKS - 1));
        e->fx_undo_ok = 0;
        break;
    case OP_CLEAR_FX:                   /* a: from, b: to (samples); undo brings it back */
        memcpy(e->fx_undo, e->fx_lane, TAPE_BLOCKS * sizeof(uint16_t));
        tape_forget_undo(&e->tape);
        e->fx_undo_ok = 1;
        memset(e->fx_lane, 0, TAPE_BLOCKS * sizeof(uint16_t));
        e->fx_lane_used = 0;
        e->fx_version++;
        break;
    case OP_CLEAR_TAPE:
        tape_clear(&e->tape);
        memset(e->fx_lane, 0, TAPE_BLOCKS * sizeof(uint16_t));
        e->fx_lane_used = e->fx_undo_ok = 0;
        e->fx_version++;
        break;
    case OP_EXPORT_BEGIN: export_begin(e, (int64_t)a, b != 0.0); break;
    case OP_EXPORT_END: export_end(e); break;
    case OP_FAM_ON: fam_voice_on(e->fam, 0, &e->fpat[e->pattern], (float)a, (float)c, (float)b, d != 0.0, 0.0f, NULL); break;
    case OP_FAM_OFF: fam_voice_off(e->fam, 0, (float)a); break;
    case OP_FAM_KICK: fam_kick_on(e->fam, 0, &e->fpat[e->pattern], (float)b, 1.0f, (float)a, c != 0.0, 0, NULL); break;
    case OP_FX_HELD: e->fx_held = (uint32_t)a & 0xFFFu; break;
    case OP_FX_FINAL: e->fx_final = (uint32_t)a & 0x1Fu; break;
    case OP_SET: set_field(e, (int)a, b); break;
    default: break;
    }
    engine_unlock(e);
    return out;
}

static uint8_t knob7(float v) { return (uint8_t)clampf(v + 0.5f, 0.0f, 127.0f); }

/* one step of FAM is 16 numbers: on, note, seqp, vel, gate, repeats, condition, flags, then 4 locks (knob or -1, value) */
#define STEP_NUMS 16
static void read_steps(fstep_t *s, const float *f)
{
    int i, j;
    for (i = 0; i < STEPS; i++, f += STEP_NUMS) {
        fstep_t t;
        memset(&t, 0, sizeof t);
        t.on = (uint8_t)clampf(f[0], 0.0f, 2.0f);
        t.note = f[1];
        t.seqp = f[2];
        t.vel = clampf(f[3], 0.0f, 1.0f);
        t.gate = clampf(f[4], 0.0f, 16.0f);
        t.rat = (uint8_t)clampf(f[5], 0.0f, 3.0f);
        t.cond = (uint8_t)clampf(f[6], 0.0f, 10.0f);
        t.flags = (uint8_t)clampf(f[7], 0.0f, 3.0f);
        for (j = 0; j < LOCKS; j++)
            if (f[8 + 2 * j] >= 0.0f) {
                t.lock_id[t.nlock] = (uint8_t)f[8 + 2 * j];
                t.lock_val[t.nlock++] = knob7(f[9 + 2 * j]);
            }
        s[i] = t;
    }
}

int engine_put(engine_t *e, int op, int index, const float *f, int n)
{
    int i, j;
    if (op == PUT_DRUM && n >= 4) {
        int len;
        float *b = drum_make(clampi(index, 0, DRUMS - 1), f, &len);
        engine_lock(e);
        drums_swap(&e->drums, clampi(index, 0, DRUMS - 1), f, b, len);
        engine_unlock(e);
        return 1;
    }
    if (op == PUT_SAMPLE) {
        float *b = calloc((size_t)n + 2, sizeof(float)), *old;
        memcpy(b, f, (size_t)n * sizeof(float));
        engine_lock(e);
        old = e->synth->sample;
        if (e->synth->engine == E_SAMPLER)
            for (i = 0; i < VOICES; i++)
                e->synth->v[i].active = 0;
        e->synth->sample = b;
        e->synth->sample_len = n;
        engine_unlock(e);
        free(old);
        return 1;
    }
    if (op == PUT_TRACK) {
        static float *next[TAPE_CHUNKS];
        int t = clampi(index, 0, TRACKS - 1);
        memset(next, 0, sizeof next);
        for (i = 0; i < TAPE_CHUNKS && i * CHUNK < n; i++) {
            int len = n - i * CHUNK < CHUNK ? n - i * CHUNK : CHUNK, any = 0;
            for (j = 0; j < len && !any; j++)
                any = f[i * CHUNK + j] != 0.0f;
            if (!any)
                continue;               /* silent stretches take no memory */
            next[i] = calloc(CHUNK, sizeof(float));
            if (next[i])
                memcpy(next[i], f + i * CHUNK, (size_t)len * sizeof(float));
        }
        engine_lock(e);
        if (e->tape.undo_track == t)
            tape_forget_undo(&e->tape);
        for (i = 0; i < TAPE_CHUNKS; i++) {
            float *old = e->tape.chunk[t][i];
            e->tape.chunk[t][i] = next[i];
            next[i] = old;
        }
        e->tape.version[t]++;
        engine_unlock(e);
        for (i = 0; i < TAPE_CHUNKS; i++)
            free(next[i]);
        return 1;
    }
    engine_lock(e);
    index = clampi(index, 0, PATTERNS - 1);
    switch (op) {
    case PUT_SOUND:
        for (i = 0; i < 8 && i < n; i++)
            e->synth->k[i] = f[i];
        synth_derive(e->synth);
        break;
    case PUT_ENV:
        for (i = 0; i < 4 && i < n; i++)
            e->synth->envk[i] = f[i];
        synth_derive(e->synth);
        break;
    case PUT_MOTION:
        for (i = 0; i < 4 && i < n; i++)
            e->synth->mot[i] = f[i];
        synth_derive(e->synth);
        break;
    case PUT_SFX:
        for (i = 0; i < 4 && i < n; i++)
            e->fx[0].p[i] = e->fx[1].p[i] = f[i];
        break;
    case PUT_DRUM_ROWS:
        for (i = 0; i < DRUMS * STEPS && i < n; i++)
            e->pat[index].drums[i / STEPS][i % STEPS] = (uint8_t)f[i];
        break;
    case PUT_NOTES:                     /* per step: how many, loudness, length, then the notes */
        for (i = 0; i < STEPS && (i + 1) * (3 + MAX_CHORD) <= n; i++) {
            const float *s = f + i * (3 + MAX_CHORD);
            nstep_t *st = &e->pat[index].notes[i];
            st->n = (uint8_t)clampf(s[0], 0.0f, MAX_CHORD);
            st->vel = s[1];
            st->len = s[2];
            for (j = 0; j < st->n; j++)
                st->note[j] = (uint8_t)clampf(s[3 + j], 0.0f, 127.0f);
        }
        break;
    case PUT_FAM_STEPS:                 /* two lengths, voice steps, kick steps */
        if (n >= 2 + 2 * STEPS * STEP_NUMS) {
            e->fpat[index].vlen = clampi((int)f[0], 1, STEPS);
            e->fpat[index].klen = clampi((int)f[1], 1, STEPS);
            read_steps(e->fpat[index].v, f + 2);
            read_steps(e->fpat[index].k, f + 2 + STEPS * STEP_NUMS);
        }
        break;
    case PUT_FAM_SOUND:                 /* voice, cables (from, amount), kick kind, FAM drum, FM-KICK, levels, effect */
        if (n >= FAM_SYN + 2 * FAM_JACKS + 1 + FAM_DRUM + KICK_KNOBS + 2 + 5) {
            fpat_t *p = &e->fpat[index];
            for (i = 0; i < FAM_SYN; i++)
                p->voice[i] = knob7(*f++);
            for (i = 0; i < FAM_JACKS; i++)
                p->src[i] = (uint8_t)clampf(*f++, 0.0f, 7.0f);
            for (i = 0; i < FAM_JACKS; i++)
                p->amt[i] = knob7(*f++);
            p->kind = clampi((int)*f++, 0, KIND_FAM);
            for (i = 0; i < FAM_DRUM; i++)
                p->drum[i] = knob7(*f++);
            for (i = 0; i < KICK_KNOBS; i++)
                p->kick[i] = *f++;
            if (p->kind != KIND_FAM)
                p->kick[0] = (float)p->kind;
            p->vlevel = clampf(f[0], 0.0f, 2.0f);
            p->klevel = clampf(f[1], 0.0f, 2.0f);
            p->fx = clampi((int)f[2], 0, SFX_COUNT - 1);
            memcpy(p->fxp, f + 3, 4 * sizeof(float));
            if (index == e->pattern) {
                fam_live_knobs(e->fam, p);
                apply_fam_fx(e);
            }
        }
        break;
    case PUT_RACK:
        if (n >= RACK_N * 4)
            rack_set(e->rack, f);
        break;
    case PUT_FX_LANE:                   /* pairs: how many blocks, which pads */
        memset(e->fx_lane, 0, TAPE_BLOCKS * sizeof(uint16_t));
        e->fx_lane_used = e->fx_undo_ok = 0;
        for (i = 0, j = 0; i + 1 < n; i += 2) {
            int count = (int)f[i], bits = (int)f[i + 1];
            for (; count > 0 && j < TAPE_BLOCKS; count--)
                e->fx_lane[j++] = (uint16_t)bits;
            if (bits)
                e->fx_lane_used = 1;
        }
        e->fx_version++;
        break;
    default: break;
    }
    engine_unlock(e);
    return 1;
}

int engine_fetch(engine_t *e, int op, int a, int b, int c, int d, float *out)
{
    int i, j;
    switch (op) {
    case GET_SCOPE: {
        uint32_t w = e->scope_w;
        if (out)
            for (i = 0; i < SCOPE; i++)
                out[i] = e->scope[(w + (uint32_t)i) & (SCOPE - 1)];
        return SCOPE;
    }
    case GET_SAMPLE:                    /* (only the main thread ever replaces the sample) */
        if (out && e->synth->sample)
            memcpy(out, e->synth->sample, (size_t)e->synth->sample_len * sizeof(float));
        return e->synth->sample_len;
    case GET_TRACK: {
        int last = 0;
        a = clampi(a, 0, TRACKS - 1);
        for (i = 0; i < TAPE_CHUNKS; i++)
            if (e->tape.chunk[a][i])
                last = i + 1;
        if (b > 0 && b < last)          /* (so a take in progress cannot outgrow the space asked for) */
            last = b;
        if (out)
            for (i = 0; i < last; i++) {
                const float *ch = e->tape.chunk[a][i];
                if (ch)
                    memcpy(out + (size_t)i * CHUNK, ch, CHUNK * sizeof(float));
                else
                    memset(out + (size_t)i * CHUNK, 0, CHUNK * sizeof(float));
            }
        return last * CHUNK;
    }
    case GET_OVERVIEW: {                /* track, from, to, columns: the loudest sample in each column */
        double span = (double)(c - b) / (d > 0 ? d : 1);
        int probes = clampi((int)(span / 24.0), 12, 220);
        if (!out)
            return d;
        a = clampi(a, 0, TRACKS - 1);
        for (i = 0; i < d; i++) {
            double at = b + i * span;
            float pk = 0.0f;
            for (j = 0; j < probes; j++) {
                int64_t p = (int64_t)(at + j * span / probes);
                const float *ch;
                if (p < 0 || p >= TAPE_MAX || !(ch = e->tape.chunk[a][p / CHUNK]))
                    continue;
                pk = fmaxf(pk, fabsf(ch[p % CHUNK]));
            }
            out[i] = pk;
        }
        return d;
    }
    case GET_TABLE:
        if (out)
            memcpy(out, a >= T_SETS ? tab_sine : tab_sets[clampi(a, 0, T_SETS - 1)][clampi(b, 0, BANDS - 1)], TSIZE * sizeof(float));
        return TSIZE;
    case GET_PIPES:
        if (out)
            memcpy(out, e->synth->pipes[e->synth->pipes_cur], TSIZE * sizeof(float));
        return TSIZE;
    case GET_NOTICES: {
        int n;
        if (!out)
            return NOTICES;
        engine_lock(e);
        n = e->nnotices;
        for (i = 0; i < NOTICES; i++)
            out[i] = i < n ? (float)e->notices[i] : 0.0f;
        e->nnotices = 0;
        engine_unlock(e);
        return NOTICES;
    }
    case GET_FLASH:                     /* drums hit since last asked */
        if (out)
            for (i = 0; i < DRUMS; i++) {
                out[i] = e->drums.flash[i];
                e->drums.flash[i] = 0.0f;
            }
        return DRUMS;
    case GET_PEAKS:                     /* the loudest on each track since last asked */
        if (out)
            for (i = 0; i < TRACKS; i++) {
                out[i] = e->tape.peak[i];
                e->tape.peak[i] = 0.0f;
            }
        return TRACKS;
    case GET_FX_LANE: {                 /* pairs: how many blocks, which pads */
        int n = 0, run = 0, last = 0;
        for (i = 0; i < TAPE_BLOCKS; i++)
            if (e->fx_lane[i])
                last = i + 1;
        for (i = 0; i < last; i++) {
            run++;
            if (i + 1 == last || e->fx_lane[i + 1] != e->fx_lane[i]) {
                if (out) {
                    if (c > 0 && n + 2 > c)
                        return n;
                    out[n] = (float)run;
                    out[n + 1] = (float)e->fx_lane[i];
                }
                n += 2;
                run = 0;
            }
        }
        return n;
    }
    case GET_FX_VIEW: {                 /* from, to, columns: the pads recorded in each column */
        double span = (double)(b - a) / (c > 0 ? c : 1) / BLOCK, from = (double)a / BLOCK;
        if (!out)
            return c;
        for (i = 0; i < c; i++) {
            uint32_t bits = 0;
            int p = (int)(from + i * span), q = (int)(from + (i + 1) * span);
            for (j = p; j <= (q > p ? q - 1 : p); j++)
                if (j >= 0 && j < TAPE_BLOCKS)
                    bits |= e->fx_lane[j];
            out[i] = (float)bits;
        }
        return c;
    }
    case GET_FAM_WAVE:                  /* type, points: one cycle of a FAM oscillator */
        if (out)
            for (i = 0; i < b; i++)
                out[i] = fam_wave(a, (float)i / (float)b);
        return b;
    case GET_KICK_WAVE:                 /* pattern, points */
        if (out)
            fam_kick_picture(&e->fpat[clampi(a, 0, PATTERNS - 1)], (float)c, out, b);
        return b;
    case GET_RACK_DEFAULTS:
        if (out)
            rack_defaults(out);
        return RACK_N * 4;
    case GET_KICK_RANGES:
        if (out)
            for (i = 0; i < KICK_KNOBS; i++) {
                out[2 * i] = kick_range(i, 0);
                out[2 * i + 1] = kick_range(i, 1);
            }
        return KICK_KNOBS * 2;
    case GET_DRUM_HIT: {
        const hit_t *h = &e->drums.pool[e->drums.cur[clampi(a, 0, DRUMS - 1)]];
        if (out)
            memcpy(out, h->buf, (size_t)h->len * sizeof(float));
        return h->len;
    }
    case GET_LOUDNESS:                  /* pattern, 0 voice or 1 kick, note */
        if (out)
            fam_measure(&e->fpat[clampi(a, 0, PATTERNS - 1)], b, (float)c, out);
        return 4;
    default:
        return 0;
    }
}
