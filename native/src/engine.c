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
static float *trash[TAPE_CHUNKS * 16];
static int ntrash;
static void tape_drop(float *p)
{
    if (p && ntrash < (int)(sizeof trash / sizeof trash[0]))
        trash[ntrash++] = p;
}

static void tape_forget_undo(tape_t *t)
{
    int i, k;
    for (i = 0; i < TAPE_CHUNKS; i++) {
        tape_drop(t->undo[i]);
        t->undo[i] = NULL;
        t->undo_has[i] = 0;
        for (k = 0; k < TRACKS; k++) {
            tape_drop(t->trick[k][i]);
            t->trick[k][i] = NULL;
            t->trick_has[k][i] = 0;
        }
    }
    t->undo_track = -1;
    t->undo_all = 0;
    t->trick_mask = 0;
}

static int tape_can_undo(const tape_t *t)
{
    int i;
    if (t->trick_mask)
        return 1;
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
    int i, k, track = t->undo_track;
    if (!tape_can_undo(t))
        return 0;
    if (t->trick_mask) {
        for (k = 0; k < TRACKS; k++) {
            for (i = 0; i < TAPE_CHUNKS; i++)
                if (t->trick_has[k][i]) {
                    tape_drop(t->chunk[k][i]);
                    t->chunk[k][i] = t->trick[k][i];
                    t->trick[k][i] = NULL;
                    t->trick_has[k][i] = 0;
                }
            if (t->trick_mask >> k & 1u)
                t->version[k]++;
        }
        t->trick_mask = 0;
        return 1;
    }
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

static int tape_read(tape_t *t, int64_t pos, float *l, float *r, int n, uint32_t solo)
{
    int ci = (int)(pos / CHUNK), off = (int)(pos % CHUNK), k, i, any = 0;
    if (pos < 0 || ci >= TAPE_CHUNKS)
        return 0;
    for (k = 0; k < TRACKS; k++) {
        const float *ch = t->chunk[k][ci];
        float lv, gl, gr, pk = 0.0f;
        if (!ch || t->mute[k] || (solo && !((solo >> (PARTS + k)) & 1u)))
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
    /* (a track erased while the take runs has UNDO to itself) */
    if (t->take_open && t->undo_track == track && !t->undo_all && !t->undo_has[ci]) {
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
static int rests(const engine_t *e, int part);

static void tell(engine_t *e, int what)
{
    if (e->nnotices < NOTICES)
        e->notices[e->nnotices++] = what;
}

static void lane_init(lane_t *n)
{
    int i;
    n->synth = calloc(1, sizeof *n->synth);
    synth_init(n->synth);
    memcpy(n->k, n->synth->k, sizeof n->k);
    memcpy(n->envk, n->synth->envk, sizeof n->envk);
    memcpy(n->mot, n->synth->mot, sizeof n->mot);
    for (i = 0; i < 2; i++)
        sfx_init(&n->fx[i]);
    n->arp.octaves = 1;
    n->arp.rate = 3;
    n->arp.gate = 0.6f;
    n->arp.dice = 0x1D872B41u;
    n->step = -1;
}

static void lane_free(lane_t *n)
{
    int i;
    free(n->synth);
    for (i = 0; i < 2; i++)
        free(n->fx[i].line);
}

engine_t *engine_new(void)
{
    static const float CRASH[4] = {0.5f, 0.55f, 0.5f, 0.75f};
    engine_t *e = calloc(1, sizeof *e);
    int i;
    tables_init();
    lock_init(&e->lock);
    lane_init(&e->live);
    for (i = 0; i < LANES; i++)
        lane_init(&e->lane[i]);
    drums_init(&e->drums);
    for (i = 0; i < 2; i++)
        sfx_init(&e->fam_fx[i]);
    for (i = 0; i < PARTS; i++) {
        e->part[i].level = 0.8f;
        e->part[i].gain = 1.0f;
        e->part[i].send = 1.0f;
        e->part[i].pump = i != PT_DRUMS && i != PT_KICK;
    }
    e->reverb.size = 0.6f;
    e->fam = fam_new();
    e->rack = rack_new();
    e->rack2 = rack2_new();
    e->wall = wall_new();
    e->tape.undo_track = -1;
    for (i = 0; i < TRACKS; i++)
        e->tape.level[i] = 0.8f;
    e->fx_lane = calloc(TAPE_BLOCKS, sizeof *e->fx_lane);
    e->fx_undo = calloc(TAPE_BLOCKS, sizeof *e->fx_undo);
    e->loop_on = e->metronome = 1;
    e->loop_bars = 4;
    e->count_in_beats = 4;
    e->bpm = 100.0;
    e->cur_step = e->pat_step = e->fam_step = e->kick_step = -1;
    e->queued = -1;
    e->take_left = -1;
    e->drum_on = e->seq_on = e->fam_on = e->kick_on = 1;
    e->master = 0.8f;
    e->space = 0.25f;
    e->click_pos = e->crash_pos = e->rising = e->section = -1;
    e->sweep_now = 1.0;
    e->cut_gain = e->pump_gain = 1.0f;
    e->pump_time = 0.75f;
    e->pump_pos = 1e9;
    e->rise_rng = 0x7F4A7C15u;
    e->dice = 0x9E3779B9u;
    e->out_at = BLOCK;
    make_click(e->click_lo, 1100.0);
    make_click(e->click_hi, 1650.0);
    e->click = e->click_lo;
    e->crash.buf = drum_make(25, CRASH, &e->crash.len);
    for (i = 0; i < PATTERNS; i++) {
        default_fpat(&e->fpat[i]);
        e->pat[i].bars = 1;
    }
    update_loop(e);
    resync(e);
    engine_house(e);
    return e;
}

void engine_free(engine_t *e)
{
    int i;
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
    free(e->crash.buf);
    lane_free(&e->live);
    for (i = 0; i < LANES; i++)
        lane_free(&e->lane[i]);
    for (i = 0; i < 2; i++)
        free(e->fam_fx[i].line);
    for (i = 0; i < SLOTS; i++) {
        free(e->samples[i].data);
        free(e->draws[i]);
    }
    fam_free(e->fam);
    rack_free(e->rack);
    rack2_free(e->rack2);
    wall_free(e->wall);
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
    void *wall;
    engine_lock(e);
    wall = wall_rest(e->wall);
    want = POOL - e->tape.npool;
    while (n < 16 && ntrash > 0)
        old[n++] = trash[--ntrash];
    engine_unlock(e);
    for (i = 0; i < n; i++)
        free(old[i]);
    wall_drop(wall);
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

/* ============================================================== tape tricks
 *
 * What can be done to a stretch of tape once something is on it. The work is done
 * beside the tape, by the main thread: new pieces are made and then exchanged for the
 * old ones in one go, so playback never waits. Only a take writes to the tape in the
 * meantime, and while one runs there are no tricks. */

#define HB 12
/* How much the samples to the left and right count for the place halfway between two. */
static const float *half_way(void)
{
    static float h[HB];
    int k;
    if (h[0] == 0.0f) {
        double sum = 0.0, v[HB];
        for (k = 0; k < HB; k++) {
            double x = k + 0.5;
            v[k] = sin((TAU * 0.5) * x) / ((TAU * 0.5) * x) * (0.42 + 0.5 * cos((TAU * 0.5) * x / HB) + 0.08 * cos(2.0 * (TAU * 0.5) * x / HB));
            sum += v[k];
        }
        for (k = 0; k < HB; k++)
            h[k] = (float)(v[k] * 0.5 / sum);
    }
    return h;
}

/* src has n samples, at least 256 */
static void trick_on(int what, const float *src, float *out, int64_t n, int64_t step)
{
    const float *h = half_way();
    int64_t i;
    int k;
#define AROUND(p) src[(p) < 0 ? (p) + n : (p) >= n ? (p) - n : (p)]
    switch (what) {
    case TRICK_BACK:
        for (i = 0; i < n; i++)
            out[i] = src[n - 1 - i];
        break;
    case TRICK_HALF:                    /* the first half takes twice as long, an octave lower */
        for (i = 0; i < n; i++) {
            int64_t p = i / 2;
            float s = 0.0f;
            if (i & 1)
                for (k = 0; k < HB; k++)
                    s += h[k] * (src[p < k ? 0 : p - k] + src[p + 1 + k]);
            else
                s = src[p];
            out[i] = s;
        }
        {                               /* its end was the middle: lead it gently to the beginning */
            int m = n < 256 ? (int)n / 2 : 128;
            float gap = out[0] - out[n - 1];
            for (k = 0; k < m; k++)
                out[n - m + k] += gap * 0.5f * (1.0f - (float)cos((TAU * 0.5) * (k + 1) / m));
        }
        break;
    case TRICK_DOUBLE:                  /* all of it twice, an octave higher; it goes round as in a loop */
        for (i = 0; i < n; i++) {
            int64_t p = 2 * i % n;
            float s = 0.5f * src[p];
            for (k = 0; k < HB; k++)
                s += 0.5f * h[k] * (AROUND(p - 2 * k - 1) + AROUND(p + 2 * k + 1));
            out[i] = s;
        }
        break;
    case TRICK_TURN:                    /* later by so many samples, or earlier; what falls off comes in again */
        step = (step % n + n) % n;
        for (i = 0; i < n; i++)
            out[i] = src[i < step ? i - step + n : i - step];
        break;
    case TRICK_FADE_IN:
    case TRICK_FADE_OUT:
        for (i = 0; i < n; i++) {
            double u = (double)(what == TRICK_FADE_IN ? i : n - 1 - i) / (double)(n - 1);
            out[i] = src[i] * (float)(u * u * (3.0 - 2.0 * u));
        }
        break;
    default:
        memcpy(out, src, (size_t)n * sizeof(float));
    }
#undef AROUND
}

static void tape_copy(const tape_t *t, int track, int64_t from, int64_t n, float *out)
{
    while (n > 0) {
        int off = (int)(from % CHUNK), len = CHUNK - off < n ? CHUNK - off : (int)n;
        const float *ch = from / CHUNK < TAPE_CHUNKS ? t->chunk[track][from / CHUNK] : NULL;
        if (ch)
            memcpy(out, ch + off, (size_t)len * sizeof(float));
        else
            memset(out, 0, (size_t)len * sizeof(float));
        out += len;
        from += len;
        n -= len;
    }
}

/* Do something to the samples from..to of a track, or with all tracks (TRICK_AGAIN puts the
 * stretch once more behind itself, TRICK_BOUNCE puts everything that is heard onto this
 * track). 0 if there is nothing there, no room, or a take is running. UNDO takes it back. */
int engine_trick(engine_t *e, int what, int track, int64_t from, int64_t to, int64_t step)
{
    static float *made[TRACKS][TAPE_CHUNKS];
    static uint8_t swap[TRACKS][TAPE_CHUNKS];
    tape_t *t = &e->tape;
    int64_t n = to - from, lo = from, len = n, i;
    uint32_t mask = 0;
    float gain[TRACKS] = {0}, *src, *out;
    int k, c, ok = 1;
    if (e->recording || e->count_in_left > 0 || track < 0 || track >= TRACKS || what < 0 || what >= TRICKS)
        return 0;
    memset(made, 0, sizeof made);
    memset(swap, 0, sizeof swap);
    if (what == TRICK_BOUNCE) {
        int any = 0;
        for (k = 0; k < TRACKS; k++)
            if (!t->mute[k] && t->level[k] > 0.0f && tape_has(t, k)) {
                gain[k] = t->level[k] * t->level[k] * 1.5625f * (1.0f - 0.5f * fabsf(t->pan[k]));
                mask |= 1u << k;
                any = 1;
            }
        if (!any)
            return 0;
        mask |= 1u << track;
        for (c = 0; c < TAPE_CHUNKS && ok; c++) {
            float *m = NULL;
            int j;
            for (k = 0; k < TRACKS; k++) {
                const float *ch = t->chunk[k][c];
                if (!(mask >> k & 1u) || !ch)
                    continue;
                swap[k][c] = 1;
                if (gain[k] <= 0.0f)
                    continue;
                if (!m && !(m = calloc(CHUNK, sizeof(float)))) {
                    ok = 0;
                    break;
                }
                for (j = 0; j < CHUNK; j++)
                    m[j] += ch[j] * gain[k];
            }
            if (m) {
                made[track][c] = m;
                swap[track][c] = 1;
            }
        }
    } else {
        if (from < 0 || n < 2 * BLOCK || to > TAPE_MAX)
            return 0;
        if (what == TRICK_AGAIN) {      /* a block more: loops end on whole blocks, and two rounds can be one block longer */
            lo = to;
            len = n + BLOCK;
            if (lo + len > TAPE_MAX)
                return 0;
        }
        src = malloc((size_t)n * sizeof(float));
        out = malloc((size_t)len * sizeof(float));
        for (k = 0; k < TRACKS && src && out; k++) {
            int any = 0;
            if (what != TRICK_AGAIN && k != track)
                continue;
            tape_copy(t, k, from, n, src);
            for (i = 0; i < n && !any; i++)
                any = src[i] != 0.0f;
            if (!any)
                continue;
            mask |= 1u << k;
            trick_on(what, src, out, n, step);
            memcpy(out + n, src, (size_t)(len - n) * sizeof(float));
            for (c = (int)(lo / CHUNK); c <= (int)((lo + len - 1) / CHUNK) && ok; c++) {
                int64_t base = (int64_t)c * CHUNK, a = lo > base ? lo : base;
                int64_t b = lo + len < base + CHUNK ? lo + len : base + CHUNK;
                float *m = malloc(CHUNK * sizeof(float));
                if (!m) {
                    ok = 0;
                    break;
                }
                tape_copy(t, k, base, CHUNK, m);
                memcpy(m + (a - base), out + (a - lo), (size_t)(b - a) * sizeof(float));
                made[k][c] = m;
                swap[k][c] = 1;
            }
        }
        ok = ok && src && out;
        free(src);
        free(out);
    }
    for (k = 0; k < TRACKS; k++)        /* out of memory: as if nothing had happened */
        for (c = 0; c < TAPE_CHUNKS && !ok; c++)
            free(made[k][c]);
    if (!ok || !mask)
        return 0;
    engine_lock(e);
    tape_forget_undo(t);
    for (k = 0; k < TRACKS; k++) {
        for (c = 0; c < TAPE_CHUNKS; c++)
            if (swap[k][c]) {
                t->trick[k][c] = t->chunk[k][c];
                t->trick_has[k][c] = 1;
                t->chunk[k][c] = made[k][c];
            }
        if (mask >> k & 1u)
            t->version[k]++;
    }
    t->trick_mask = mask;
    e->fx_undo_ok = 0;
    if (what == TRICK_BOUNCE) {         /* as loud as before, in the middle */
        t->level[track] = 0.8f;
        t->pan[track] = 0.0f;
        t->mute[track] = 0;
    }
    if (what == TRICK_AGAIN && e->fx_lane_used) {       /* the pads that were recorded, too */
        memcpy(e->fx_undo, e->fx_lane, TAPE_BLOCKS * sizeof *e->fx_lane);
        for (i = 0; i < n / BLOCK && (to + i * BLOCK) / BLOCK < TAPE_BLOCKS; i++)
            e->fx_lane[to / BLOCK + i] = e->fx_lane[from / BLOCK + i];
        e->fx_undo_ok = 1;
        e->fx_version++;
    }
    engine_unlock(e);
    while (ntrash > 0)
        engine_house(e);
    return 1;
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

static int pat_steps(const pat_t *p) { return clampi(p->bars, 1, PBARS) * STEPS; }
static int lane_steps(const pat_t *p, int lane) { return p->len[lane] > 0 ? clampi(p->len[lane], 1, PSTEPS) : pat_steps(p); }
static int wrap(int64_t k, int n) { return (int)(((k % n) + n) % n); }

/* the bar of the song a sixteenth belongs to; NULL when no song is running, or outside it */
static const songbar_t *song_bar(const engine_t *e, int64_t k)
{
    int64_t bar = k < 0 ? 0 : k / STEPS;
    return e->song_on && bar < e->song_bars ? &e->song[bar] : NULL;
}

static void arp_clear(arp_t *a)
{
    a->nheld = a->non = 0;
    a->count = 0;
}

static void fam_from(engine_t *e, int64_t k)
{
    k -= e->origin;
    e->fam_c[0] = e->fam_c[1] = (uint32_t)(k < 0 ? 0 : k);
}

/* Pick up where the song says we are: which pattern, counted from where, and who rests. */
static void settle(engine_t *e, int64_t k)
{
    const songbar_t *b = song_bar(e, k);
    int section = b ? b->section : -1, i;
    uint32_t rest = b ? b->off : e->song_on ? ~0u : 0u;
    if (b && b->pat != e->pattern) {
        e->pattern = b->pat;
        apply_fam_fx(e);
        tell(e, N_PATTERN);
        section = -2;
    }
    e->origin = b ? (k / STEPS - b->at) * STEPS : 0;
    if (section == e->section && rest == e->resting)
        return;
    e->section = b ? b->section : -1;
    e->resting = rest;
    fam_from(e, k);
    for (i = 0; i < LANES; i++)
        if ((rest >> (PT_A + i)) & 1u) {
            arp_clear(&e->lane[i].arp);
            synth_all_off(e->lane[i].synth);
            wall_let_go(e->wall, WALL_A + i);
        }
    if ((rest >> PT_FAM) & 1u)
        fam_voice_off(e->fam, 1, -1.0f);
    tell(e, N_SECTION);
}

static void resync(engine_t *e)
{
    double sps = step_len(e);
    int64_t k = (int64_t)floor((double)e->pos / sps);
    while (step_time(e, k, sps) < (double)e->pos)
        k++;
    e->next_k = k;
    if (e->song_on)
        settle(e, k);
}

/* ---- knobs that move by themselves */

/* where a knob of a track is set, and where its value goes */
static float knob_set(const engine_t *e, int lane, int id)
{
    const lane_t *n = &e->lane[lane];
    const part_t *p = &e->part[PT_A + lane];
    switch (id) {
    case MV_PART: return p->level;
    case MV_PART + 1: return p->pan * 0.5f + 0.5f;
    case MV_PART + 2: return p->width;
    case MV_PART + 3: return p->send * 0.5f;
    default: break;
    }
    return id < MV_ENV ? n->k[id] : id < MV_MOTION ? n->envk[id - MV_ENV] : id < MV_FX ? n->mot[id - MV_MOTION] : n->fxp[(id - MV_FX) / 4][(id - MV_FX) % 4];
}

static void synth_knob(synth_t *y, int id, float v)
{
    if (id < MV_ENV)
        y->k[id] = v;
    else if (id < MV_MOTION)
        y->envk[id - MV_ENV] = v;
    else
        y->mot[id - MV_MOTION] = v;
}

static void knob_to(engine_t *e, int lane, int id, float v)
{
    lane_t *n = &e->lane[lane];
    part_t *p = &e->part[PT_A + lane];
    if (id < MV_FX)
        synth_knob(n->synth, id, v);
    else if (id < MV_PART)
        n->fx[(id - MV_FX) / 4].p[(id - MV_FX) % 4] = v;
    else
        p->mv[id - MV_PART] = id == MV_PART + 1 ? v * 2.0f - 1.0f : id == MV_PART + 3 ? v * 2.0f : v;
}

/* Once for every block: each movement of this pattern sets its knob, and a knob whose movement has ended glides home. */
static void lane_moves(engine_t *e, int lane, int rolling)
{
    lane_t *n = &e->lane[lane];
    const pat_t *pat = &e->pat[e->pattern];
    uint32_t was = n->moving, now = 0, bit;
    int i, id, tune = 0;
    if (!was && !(rolling && pat->nmoves[lane]))
        return;
    if (rolling && e->seq_on && !rests(e, PT_A + lane)) {
        int len = lane_steps(pat, lane) * MOVE_RES, a;
        double at = ((double)e->pos / step_len(e) - (double)e->origin) * MOVE_RES;
        float u;
        at -= floor(at / len) * len;
        a = clampi((int)at, 0, len - 1);
        u = (float)(at - a);
        for (i = 0; i < pat->nmoves[lane]; i++) {
            const move_t *m = &pat->moves[lane][i];
            float x = m->v[a], y = m->v[(a + 1) % len];
            id = m->id;
            bit = 1u << id;
            if (x < 0.0f || (n->grabbed & bit))
                continue;
            if (y >= 0.0f)
                x += (y - x) * u;
            if (!(was & bit))
                n->now[id] = knob_set(e, lane, id);
            n->now[id] += (x - n->now[id]) * 0.4f;
            now |= bit;
        }
    }
    for (id = 0; id < MV_COUNT; id++) {
        bit = 1u << id;
        if (!((was | now) & bit))
            continue;
        if (!(now & bit)) {
            float home = knob_set(e, lane, id);
            n->now[id] += (home - n->now[id]) * 0.4f;
            if (fabsf(n->now[id] - home) > 0.002f && !(n->grabbed & bit))
                now |= bit;
            else
                n->now[id] = home;
        }
        if (!(n->lockmask & bit))
            knob_to(e, lane, id, n->now[id]);
        tune |= id < MV_FX;
    }
    n->moving = now;
    e->part[PT_A + lane].moving = now >> MV_PART;
    if (tune) {
        if (n->synth->engine != E_PIPES)
            synth_derive(n->synth);
        else if (--n->pipes_wait <= 0 || !now) {            /* mixing pipes takes a while: a hundred times a second is enough */
            n->pipes_wait = 3;
            synth_derive(n->synth);
        }
    }
}

/* the sound as it was set, or moved to */
static void lane_fill(lane_t *n)
{
    synth_t *y = n->synth;
    int id;
    memcpy(y->k, n->k, sizeof n->k);
    memcpy(y->envk, n->envk, sizeof n->envk);
    memcpy(y->mot, n->mot, sizeof n->mot);
    for (id = 0; n->moving && id < MV_FX; id++)
        if ((n->moving >> id) & 1u)
            synth_knob(y, id, n->now[id]);
}

/* the same, when a step gives its own knobs back */
static void lane_base(lane_t *n)
{
    lane_fill(n);
    if (n->locked)
        synth_derive(n->synth);
    n->locked = 0;
    n->lockmask = 0;
}

static void pattern_silence(engine_t *e)
{
    int i;
    for (i = 0; i < LANES; i++) {
        arp_clear(&e->lane[i].arp);
        synth_all_off(e->lane[i].synth);
        e->lane[i].sliding = 0;
        e->lane[i].step = -1;
        lane_base(&e->lane[i]);
        wall_let_go(e->wall, WALL_A + i);
    }
    wall_let_go(e->wall, WALL_FAM);
    fam_voice_off(e->fam, 1, -1.0f);
    e->noffs = 0;
    e->npend = 0;
    e->cutting = 0;
    e->rising = -1;
}

static void lanes_off(engine_t *e)
{
    int i;
    for (i = 0; i < LANES; i++) {
        arp_clear(&e->lane[i].arp);
        synth_all_off(e->lane[i].synth);
        e->lane[i].sliding = 0;
        wall_let_go(e->wall, WALL_A + i);
    }
    e->noffs = 0;
}

/* everything that counts its rounds begins again */
static void from_the_top(engine_t *e)
{
    int i;
    e->round = ~0u;
    for (i = 0; i < LANES; i++)
        e->lane[i].round = ~0u;
    fam_from(e, e->next_k);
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
    memcpy(e->fx_undo, e->fx_lane, TAPE_BLOCKS * sizeof *e->fx_lane);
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
        lanes_off(e);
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
    e->origin = 0;
    resync(e);
    from_the_top(e);
    wall_start(e->wall);
    e->playing = 1;
}

/* ================================================================ sequencer */

typedef struct { int off, kind, a, step, flags; float vel, gate; } ev_t;
#define EVENTS 512
typedef struct { ev_t e[EVENTS]; int n; } evs_t;

static ev_t *add_ev(evs_t *q, int off, int kind, int a, float vel)
{
    int i;
    ev_t x = {clampi(off, 0, BLOCK - 1), kind, a, 0, 0, vel, 0.0f};
    static ev_t spare;
    if (q->n >= EVENTS)
        return &spare;
    for (i = q->n++; i > 0 && (q->e[i - 1].off > x.off || (q->e[i - 1].off == x.off && q->e[i - 1].kind > kind)); i--)
        q->e[i] = q->e[i - 1];
    q->e[i] = x;
    return &q->e[i];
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

/* something a little later than this block; found again when its time has come */
static void later(engine_t *e, double in_samples, int kind, int a, int step, float vel, float gate)
{
    fpend_t *p;
    if (e->npend >= FPEND)
        return;
    p = &e->pend[e->npend++];
    p->at = e->clock + (uint64_t)(in_samples > 0.0 ? in_samples : 0.0);
    p->kind = (uint8_t)kind;
    p->a = (uint16_t)a;
    p->step = (uint8_t)step;
    p->vel = vel;
    p->gate = gate;
}

static int rests(const engine_t *e, int part) { return (e->resting >> part) & 1u; }

static void fam_lane_step(engine_t *e, evs_t *q, int lane, int off, double from_now, double dur)
{
    const fpat_t *p = &e->fpat[e->pattern];
    int len = clampi(lane ? p->klen : p->vlen, 1, STEPS), i, hits, r;
    uint32_t c = e->fam_c[lane]++;
    const fstep_t *s;
    float vel, gate;
    ev_t *v;
    i = (int)(c % (uint32_t)len);
    if (lane)
        e->kick_step = i;
    else
        e->fam_step = i;
    if (!(lane ? e->kick_on : e->fam_on) || rests(e, lane ? PT_KICK : PT_FAM))
        return;
    s = lane ? &p->k[i] : &p->v[i];
    if (!s->on || !cond_ok(e, s->cond, c / (uint32_t)len))
        return;
    e->take_had_fam = 1;
    hits = 1 + (s->rat & 3);
    vel = s->vel;
    gate = s->gate <= 0.0f ? 0.0f : (float)(s->gate * dur / hits);
    v = add_ev(q, off, lane ? EV_KICK : EV_VOICE, i, vel);
    v->flags = s->on == 2;
    v->gate = lane ? 0.0f : gate;
    for (r = 1; r < hits; r++)          /* repeats: a touch quieter, evenly spread over the step */
        later(e, from_now + dur * r / hits, lane ? EV_KICK : EV_VOICE, i, 0, vel * (lane ? 0.85f : 0.9f), lane ? 1.0f : gate);
}

static void drum_step(engine_t *e, evs_t *q, int step, uint32_t round, int off, double from_now, double dur)
{
    int d, r;
    if (!e->drum_on || rests(e, PT_DRUMS))
        return;
    for (d = 0; d < DRUMS; d++) {
        const dstep_t *s = &e->pat[e->pattern].drums[d][step];
        int hits = 1 + (s->rat & 3);
        float vel;
        if (!s->hit || !cond_ok(e, s->cond, round))
            continue;
        vel = s->vel > 0.0f ? clampf(s->vel * (s->hit == 1 ? 1.0f : 1.35f), 0.0f, 1.0f) : s->hit == 1 ? 0.72f : 1.0f;
        add_ev(q, off, EV_DRUM, d, vel);
        for (r = 1; r < hits; r++)
            later(e, from_now + dur * r / hits, EV_DRUM, d, 0, vel * 0.85f, 0.0f);
        e->take_had_drum = 1;
    }
}

static void note_off_at(engine_t *e, double at, int lane, int note)
{
    int j;
    for (j = e->noffs - 1; j >= 0; j--)
        if (e->offs[j].note == note && e->offs[j].lane == lane)
            e->offs[j] = e->offs[--e->noffs];
    if (e->noffs < 128) {
        e->offs[e->noffs].at = at;
        e->offs[e->noffs].lane = lane;
        e->offs[e->noffs++].note = note;
    }
}

/* does the note of this step run into its neighbor? (sounds that are tied; the same key twice starts anew) */
static int tied(const lane_t *n, const pat_t *pat, int lane, int i)
{
    const nstep_t *s = &pat->notes[lane][i], *next;
    int k = i + (int)(s->len + 0.5f);
    if (n->synth->mono != 2 || s->n != 1 || k <= i || k >= lane_steps(pat, lane))
        return 0;
    next = &pat->notes[lane][k];
    return next->n == 1 && next->note[0] != s->note[0];
}

/* one step of one note track */
static void lane_step(engine_t *e, evs_t *q, int lane, int64_t rel, int off, double t, double dur)
{
    const pat_t *pat = &e->pat[e->pattern];
    lane_t *n = &e->lane[lane];
    int len = lane_steps(pat, lane), i = wrap(rel, len), j, r, hits, was;
    const nstep_t *s = &pat->notes[lane][i];
    double sps = step_len(e), held;
    n->step = i;
    if (i == 0 || n->round == ~0u)
        n->round++;
    was = n->sliding;
    if (was > 0)
        n->sliding = was - 1;
    if (!e->seq_on || rests(e, PT_A + lane) || !s->n || !cond_ok(e, s->cond, e->song_on ? (uint32_t)(rel / len) : n->round))
        return;
    hits = n->arp.mode ? 1 : 1 + (s->rat & 3);
    held = s->len * sps;
    for (j = 0; j < s->n; j++) {
        ev_t *v = add_ev(q, off, EV_NOTE, s->note[j] | lane << 8, s->vel);
        v->step = i;
        v->flags = (s->accent ? NOTE_ACCENT : 0) | (was == 1 && s->n == 1 ? NOTE_LEGATO : 0);
        /* a note that slides, or is tied to its neighbor, lasts into the next one; repeats share the step's time */
        note_off_at(e, hits > 1 ? t + dur * 0.8 / hits : s->slide || tied(n, pat, lane, i) ? t + held + 96.0 : t + held * 0.92, lane, s->note[j]);
        for (r = 1; r < hits; r++)
            later(e, t - (double)e->pos + dur * r / hits, EV_NOTE, s->note[j] | lane << 8, i, s->vel * 0.9f, (float)(dur * 0.8 / hits));
    }
    n->sliding = s->slide && hits == 1 && !n->arp.mode ? (int)(s->len + 0.5f) : 0;
    e->take_had_seq = 1;
}

/* What the end of a section does: a fill, a roll that doubles and doubles, rising noise, a held breath. */
static void endings(engine_t *e, evs_t *q, int64_t k, int step, int off, double from_now, double sps)
{
    const songbar_t *b = song_bar(e, k);
    int left, total;
    if (!b)
        return;
    left = b->of - b->at;
    total = b->of * STEPS;
    if (step == 0) {
        e->cutting = 0;
        if (b->at == 0) {
            const songbar_t *was = song_bar(e, k - 1);
            e->rising = -1;
            if (k > 0 && was && (was->end & END_CRASH))
                add_ev(q, off, EV_CRASH, 0, 1.0f);
        }
        if ((b->end & END_RISE) && (left == (b->of < 8 ? b->of : 8) || (e->rising < 0 && left <= 8))) {
            e->rising = 0;
            e->rise_len = (int64_t)(left * STEPS * sps);
        }
    }
    if ((b->end & END_CUT) && left == 1 && step == 12)
        e->cutting = 1;
    if ((b->end & END_FILL) && left == 1 && step >= 8 && ((0xFD >> (step - 8)) & 1))
        add_ev(q, off, EV_ROLL, 0, 0.5f + 0.07f * (float)(step - 8));
    if (b->end & END_ROLL) {
        int at = b->at * STEPS + step, every = at * 2 < total ? 4 : at * 4 < total * 3 ? 2 : 1;
        float vel = 0.28f + 0.62f * (float)at / (float)total;
        if (at % every == 0)
            add_ev(q, off, EV_ROLL, 0, vel);
        if (at * 8 >= total * 7)
            later(e, from_now + sps * 0.5, EV_ROLL, 0, 0, vel * 0.9f, 0.0f);
    }
}

/* Find everything that starts or stops inside this block. Returns the click to
 * play (-1 none, 0 beat, 1 first beat of the bar). */
static int sequence(engine_t *e, evs_t *q, int n)
{
    double sps = step_len(e), end = (double)(e->pos + n);
    int click = -1, i;
    for (;;) {
        int64_t k = e->next_k, rel;
        double t = step_time(e, k, sps), dur, from_now;
        int step, off, steps;
        if (t >= end)
            break;
        off = (int)ceil(t - (double)e->pos);
        off = clampi(off, 0, n - 1);
        step = wrap(k, STEPS);
        if (step == 0) {
            if (e->song_on) {
                if (k / STEPS >= e->song_bars && !e->loop_on) {
                    e->song_over = 1;
                    break;
                }
                settle(e, k);
            } else if (e->queued >= 0) {        /* the next pattern begins at its first step */
                if (e->pattern != e->queued) {
                    e->pattern = e->queued;
                    e->origin = k;
                    e->next_k = k;
                    from_the_top(e);
                    apply_fam_fx(e);
                }
                e->queued = -1;
                tell(e, N_PATTERN);
            }
        }
        rel = k - e->origin;
        steps = pat_steps(&e->pat[e->pattern]);
        e->cur_step = step;
        e->pat_step = wrap(rel, steps);
        if (e->pat_step == 0 || e->round == ~0u)
            e->round++;
        if ((k & 3) == 0) {
            click = step == 0 ? 1 : 0;
            add_ev(q, off, EV_BEAT, 0, 1.0f);
        }
        dur = step_time(e, k + 1, sps) - t;
        from_now = t - (double)e->pos;
        wall_tick(e->wall, off, k, dur);
        if (e->song_on)
            endings(e, q, k, step, off, from_now, sps);
        drum_step(e, q, e->pat_step, e->song_on ? (uint32_t)(rel / steps) : e->round, off, from_now, dur);
        for (i = 0; i < LANES; i++)
            lane_step(e, q, i, rel, off, t, dur);
        fam_lane_step(e, q, 1, off, from_now, dur);
        fam_lane_step(e, q, 0, off, from_now, dur);
        e->next_k = k + 1;
    }
    for (i = 0; i < e->noffs;) {
        if (e->offs[i].at < end) {
            add_ev(q, (int)(e->offs[i].at - (double)e->pos), EV_OFF, e->offs[i].note | e->offs[i].lane << 8, 0.0f);
            e->offs[i] = e->offs[--e->noffs];
        } else {
            i++;
        }
    }
    for (i = 0; i < e->npend;) {
        fpend_t p = e->pend[i];
        if (p.at < e->clock + (uint64_t)n) {
            int off = (int)(p.at > e->clock ? p.at - e->clock : 0);
            ev_t *v = add_ev(q, off, p.kind, p.a, p.vel);
            v->step = p.step;
            v->gate = p.gate;
            e->pend[i] = e->pend[--e->npend];
            if (p.kind == EV_NOTE)
                note_off_at(e, (double)e->pos + off + p.gate, p.a >> 8, p.a & 255);
        } else {
            i++;
        }
    }
    return click;
}

/* -------------------------------------------------------------- arpeggios */

/* how long one note of it lasts, in sixteenths: 1/4 1/8 1/8T 1/16 1/16T 1/32 */
static const double ARP_STEPS[ARP_RATES] = {4.0, 2.0, 4.0 / 3.0, 1.0, 2.0 / 3.0, 0.5};

static double arp_time(const engine_t *e, int rate, int64_t k, double sps)
{
    switch (rate) {
    case 0: return step_time(e, k * 4, sps);
    case 1: return step_time(e, k * 2, sps);
    case 3: return step_time(e, k, sps);
    default: return (double)k * ARP_STEPS[rate] * sps;
    }
}

static void arp_add(engine_t *e, arp_t *a, int note, float vel, int by_hand)
{
    int i;
    for (i = 0; i < a->nheld; i++)
        if (a->held[i].note == note)
            return;
    if (a->nheld >= 24)
        return;
    if (a->nheld == 0) {
        a->count = 0;
        a->start = by_hand ? e->clock : 0;      /* a hand should hear its first note at once */
        if (by_hand)
            a->fired = 0;
    }
    a->held[a->nheld].note = (uint8_t)note;
    a->held[a->nheld].vel = vel;
    a->held[a->nheld++].stamp = a->stamp++;
}

static void arp_remove(arp_t *a, int note)
{
    int i;
    for (i = 0; i < a->nheld; i++)
        if (a->held[i].note == note) {
            for (; i + 1 < a->nheld; i++)
                a->held[i] = a->held[i + 1];
            a->nheld--;
            return;
        }
}

static lane_t *lane_of(engine_t *e, int which) { return which == LANES ? &e->live : &e->lane[which]; }

/* the moments of all arpeggios that fall into this block */
static void arp_ticks(engine_t *e, evs_t *q, int n, int rolling)
{
    double sps = step_len(e);
    int w;
    for (w = 0; w <= LANES; w++) {
        arp_t *a = &lane_of(e, w)->arp;
        double unit = ARP_STEPS[a->rate] * sps, now;
        int64_t k;
        if (a->non && a->off_at < e->clock + (uint64_t)n)
            add_ev(q, (int)(a->off_at > e->clock ? a->off_at - e->clock : 0), EV_ARP_OFF, w, 0.0f);
        if (!a->mode)
            continue;
        if (w == LANES && a->nheld && !a->fired) {
            add_ev(q, 0, EV_ARP, w, 0.0f);
            continue;
        }
        if (rolling)
            now = (double)e->pos;
        else if (w == LANES && a->nheld)
            now = (double)(e->clock - a->start);
        else
            continue;
        k = (int64_t)floor(now / unit) - 2;
        if (k < 0)
            k = 0;
        for (;; k++) {
            double t = rolling ? arp_time(e, a->rate, k, sps) : (double)k * unit;
            if (t >= now + n)
                break;
            if (t >= now)
                add_ev(q, (int)ceil(t - now), EV_ARP, w, 0.0f);
        }
    }
}

/* a note of a track, for the wall: it may be listening */
static void tell_wall(engine_t *e, int lane, int off, int note, float vel)
{
    if (lane < LANES)
        wall_note(e->wall, WALL_A + lane, off, note, vel);
}

static void arp_fire(engine_t *e, evs_t *q, int w, int off)
{
    lane_t *lane = lane_of(e, w);
    arp_t *a = &lane->arp;
    uint64_t now = e->clock + (uint64_t)off;
    double unit = ARP_STEPS[a->rate] * step_len(e);
    int order[24], n = a->nheld, i, j, many, at, oct, gate;
    if (!n || !a->mode)
        return;
    if (a->fired && now - a->fired < (uint64_t)(unit * 0.45))   /* just played, before the beat got here */
        return;
    for (i = 0; i < n; i++)
        order[i] = i;
    if (a->mode != ARP_ORDER)
        for (i = 1; i < n; i++)
            for (j = i; j > 0 && a->held[order[j - 1]].note > a->held[order[j]].note; j--) {
                int t = order[j];
                order[j] = order[j - 1];
                order[j - 1] = t;
            }
    many = n * clampi(a->octaves, 1, 4);
    at = (int)(a->count % (uint32_t)many);
    if (a->mode == ARP_DOWN)
        at = many - 1 - at;
    else if (a->mode == ARP_BOTH && many > 1) {
        at = (int)(a->count % (uint32_t)(2 * many - 2));
        if (at >= many)
            at = 2 * many - 2 - at;
    } else if (a->mode == ARP_DICE)
        at = (int)(xr32(&a->dice) % (uint32_t)many);
    for (i = 0; i < a->non; i++) {
        synth_note_off(lane->synth, a->on[i]);
        tell_wall(e, w, off, a->on[i], 0.0f);
    }
    a->non = 0;
    oct = at / n;
    if (a->mode == ARP_CHORD) {
        for (i = 0; i < n; i++) {
            synth_note_on(lane->synth, a->held[i].note, a->held[i].vel, 0);
            tell_wall(e, w, off, a->held[i].note, a->held[i].vel);
            a->on[a->non++] = a->held[i].note;
        }
    } else {
        int note = a->held[order[at % n]].note + 12 * oct;
        if (note <= 127) {
            synth_note_on(lane->synth, note, a->held[order[at % n]].vel * (a->count % 4 == 0 ? 1.0f : 0.9f), 0);
            tell_wall(e, w, off, note, a->held[order[at % n]].vel);
            a->on[a->non++] = (uint8_t)note;
        }
    }
    a->count++;
    a->fired = now ? now : 1;
    gate = (int)(unit * clampf(a->gate, 0.05f, 1.0f) * 0.98);
    a->off_at = now + (uint64_t)(gate > 32 ? gate : 32);
    if (a->off_at < e->clock + BLOCK)
        add_ev(q, (int)(a->off_at - e->clock), EV_ARP_OFF, w, 0.0f);
}

/* ---------------------------------------------------------------- playing */

#ifdef SPROCKET_SPY
void (*engine_spy)(int kind, int what, uint64_t when, float vel);     /* for the timing checks */
#endif

static void pump_hit(engine_t *e, int *hits, int *n, int off, int from_kick)
{
    if (from_kick)
        e->thump = 1.0f;
    if (e->pump_src == (from_kick ? 0 : 1) && *n < 16)
        hits[(*n)++] = off;
}

/* a step may hold on to up to four knobs of its own */
static void lane_locks(lane_t *n, const nstep_t *s)
{
    synth_t *y = n->synth;
    int i;
    if (!s->nlock && !n->locked)
        return;
    lane_base(n);
    for (i = 0; i < s->nlock; i++) {
        int id = s->lock_id[i];
        n->lockmask |= 1u << id;
        if (id < 8)
            y->k[id] = s->lock_val[i];
        else if (id < 12)
            y->envk[id - 8] = s->lock_val[i];
        else if (id < 16)
            y->mot[id - 12] = s->lock_val[i];
    }
    n->locked = s->nlock > 0;
    if (n->locked)
        synth_derive(y);
}

static void fire(engine_t *e, evs_t *q, const ev_t *v, int *hits, int *nhits)
{
    const fpat_t *p = &e->fpat[e->pattern];
#ifdef SPROCKET_SPY
    if (engine_spy)
        engine_spy(v->kind, v->a, e->clock + (uint64_t)v->off, v->vel);
#endif
    switch (v->kind) {
    case EV_OFF: {
        lane_t *n = &e->lane[(v->a >> 8) & (LANES - 1)];
        if (n->arp.mode)
            arp_remove(&n->arp, v->a & 255);
        else {
            synth_note_off(n->synth, v->a & 255);
            tell_wall(e, (v->a >> 8) & (LANES - 1), v->off, v->a & 255, 0.0f);
        }
        break;
    }
    case EV_NOTE: {
        int which = (v->a >> 8) & (LANES - 1);
        lane_t *n = &e->lane[which];
        lane_locks(n, &e->pat[e->pattern].notes[which][v->step]);
        if (n->arp.mode)
            arp_add(e, &n->arp, v->a & 255, clampf(v->vel * (v->flags & NOTE_ACCENT ? 1.2f : 1.0f), 0.0f, 1.0f), 0);
        else {
            synth_note_on(n->synth, v->a & 255, v->vel, v->flags);
            tell_wall(e, which, v->off, v->a & 255, v->vel > 0.01f ? v->vel : 0.01f);
        }
        break;
    }
    case EV_DRUM:
        drums_trigger(&e->drums, v->a, v->vel, 1);
        wall_hit(e->wall, v->off, v->a, v->vel);
        if (drum_is_kick(e->drums.kind[v->a]))
            pump_hit(e, hits, nhits, v->off, 1);
        break;
    case EV_ROLL:
        drums_trigger(&e->drums, 1, v->vel, 1);
        wall_hit(e->wall, v->off, 1, v->vel);
        break;
    case EV_CRASH:
        e->crash_pos = 0;
        break;
    case EV_BEAT:
        pump_hit(e, hits, nhits, v->off, 0);
        break;
    case EV_KICK: {
        const fstep_t *s = &p->k[v->a];
        /* (a repeat is always a fresh hit, never a slide) */
        fam_kick_on(e->fam, 1, p, s->note, 1.0f, v->vel, v->flags, v->gate > 0.0f ? s->flags & 2 : s->flags, s);
        pump_hit(e, hits, nhits, v->off, 1);
        break;
    }
    case EV_VOICE: {
        const fstep_t *s = &p->v[v->a];
        fam_voice_on(e->fam, 1, p, s->note, s->seqp, v->vel, v->flags, v->gate, s);
        if (e->wall_on) {
            int note = clampi((int)(s->note + 0.5f), 0, 127);
            wall_note(e->wall, WALL_FAM, v->off, note, v->vel > 0.01f ? v->vel : 0.01f);
            later(e, v->off + (v->gate > 0.0f ? v->gate : step_len(e)), EV_WALL_OFF, note, 0, 0.0f, 0.0f);
        }
        break;
    }
    case EV_WALL_OFF:
        wall_note(e->wall, WALL_FAM, v->off, v->a, 0.0f);
        break;
    case EV_ARP_OFF: {
        lane_t *n = lane_of(e, v->a);
        int i;
        for (i = 0; i < n->arp.non; i++) {
            synth_note_off(n->synth, n->arp.on[i]);
            tell_wall(e, v->a, v->off, n->arp.on[i], 0.0f);
        }
        n->arp.non = 0;
        break;
    }
    case EV_ARP:
        arp_fire(e, q, v->a, v->off);
        break;
    default:
        break;
    }
}

/* =================================================================== render */

/* the sweep of a section: a filter over everything melodic that opens (or closes) as the bars go by */
static float sweep_low(float *ic, float x, float a1, float a2, float a3)
{
    float v3 = x - ic[1], v1 = a1 * ic[0] + a2 * v3, v2 = ic[1] + a2 * ic[0] + a3 * v3;
    ic[0] = 2.0f * v1 - ic[0];
    ic[1] = 2.0f * v2 - ic[1];
    return v2;
}

/* a part's fader: three quarters up is as loud as the sound was made */
static float part_gain(const engine_t *e, int p)
{
    const part_t *t = &e->part[p];
    float level = t->moving & 1u ? t->mv[0] : t->level;
    if (p == PT_WALL && rests(e, PT_WALL))
        return 0.0f;
    return t->mute || (e->solo && !((e->solo >> p) & 1u)) || ((e->wall_alone >> p) & 1u) ? 0.0f : level * level * 1.5625f;
}

/* the sources of the patch cables that come from outside a note: the kick, a slow
 * tide of four bars, and stairs, for which every sixteenth has a height of its own */
static void pulls(engine_t *e, double music, int n)
{
    float slow = 1.0f - expf(-(float)n / (0.002f * SRATE)), tide = (float)sin(TAU * music / 64.0);
    uint32_t step = (uint32_t)(int64_t)floor(music);
    int i;
    e->thump_now += (e->thump - e->thump_now) * (1.0f - expf(-(float)n / (0.006f * SRATE)));     /* (any faster, and it clicks) */
    e->thump *= expf(-(float)n / (0.13f * SRATE));
    for (i = 0; i <= LANES; i++) {
        synth_t *s = lane_of(e, i)->synth;
        s->kick = e->thump_now;
        s->tide = tide;
        s->stairs += (chance_of(step * 5u + (uint32_t)i) - s->stairs) * slow;
    }
}

void engine_render_block(engine_t *e)
{
    enum { N = BLOCK };
    static float sp[N], ss[N], l[N], r[N], rv[N], tl[N], tr[N], pump[N];
    static float played[PARTS][N], seq[PARTS][N], m[5][N];      /* m: the melodic parts: left, right, sequenced, played, send */
    static float wl[N], wr[N], aside[N], ears[WALL_EARS][N];     /* the wall: its two sides, half their difference, what it listens to */
    evs_t q;
    int click = -1, counting = e->count_in_left > 0, at = 0, i = 0, j, p, fam_act = 0, dact = 0, nhits = 0, hits[16];
    int live, act_p = 0, act_s = 0, tape_on = 0, rolling = 0, act[PARTS] = {0}, acts[PARTS] = {0};
    uint32_t bits;
    float g, pk = 0.0f;
    double music;
    q.n = 0;
    memset(sp, 0, sizeof sp);
    memset(ss, 0, sizeof ss);
    memset(l, 0, sizeof l);
    memset(r, 0, sizeof r);
    memset(rv, 0, sizeof rv);
    memset(played, 0, sizeof played);
    memset(seq, 0, sizeof seq);
    memset(m, 0, sizeof m);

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
    arp_ticks(e, &q, N, rolling);
    for (j = 0; j < LANES; j++)
        lane_moves(e, j, rolling);
    if (e->playing)
        e->lead = (double)e->pos - (double)e->clock;
    music = ((double)e->clock + e->lead) / step_len(e);     /* after STOP slow things go on from there */

    while (at < N) {
        int to = at + SEG;
        while (i < q.n && q.e[i].off <= at) {
            ev_t v = q.e[i++];
            fire(e, &q, &v, hits, &nhits);
        }
        if (to > N)
            to = N;
        if (i < q.n && q.e[i].off < to)
            to = q.e[i].off;
        pulls(e, music, to - at);
        act[PT_KEYS] |= synth_render(e->live.synth, played[PT_KEYS] + at, to - at);
        for (j = 0; j < LANES; j++)
            acts[PT_A + j] |= synth_render(e->lane[j].synth, seq[PT_A + j] + at, to - at);
        dact |= drums_render(&e->drums, played[PT_DRUMS] + at, seq[PT_DRUMS] + at, to - at);
        fam_act |= fam_render(e->fam, &e->fpat[e->pattern], played[PT_FAM] + at, seq[PT_FAM] + at, played[PT_KICK] + at, seq[PT_KICK] + at, to - at);
        at = to;
    }

    /* every sound's own effects */
    for (j = 0; j <= LANES; j++) {
        lane_t *n = lane_of(e, j);
        float *buf = j == LANES ? played[PT_KEYS] : seq[PT_A + j];
        int *a = j == LANES ? &act[PT_KEYS] : &acts[PT_A + j], k;
        if (n->synth->vol != 1.0f && *a)
            for (k = 0; k < N; k++)
                buf[k] *= n->synth->vol;
        for (k = 0; k < 2; k++) {
            n->fx[k].at = music;
            *a = sfx_process(&n->fx[k], buf, N, *a);
        }
    }
    e->fam_fx[0].at = e->fam_fx[1].at = music;
    act[PT_FAM] = sfx_process(&e->fam_fx[0], played[PT_FAM], N, (fam_act & 1) != 0);
    acts[PT_FAM] = sfx_process(&e->fam_fx[1], seq[PT_FAM], N, (fam_act & 2) != 0);
    act[PT_KICK] = (fam_act & 4) != 0;
    acts[PT_KICK] = (fam_act & 8) != 0;
    act[PT_DRUMS] = dact & 1;
    acts[PT_DRUMS] = (dact & 2) != 0;

    /* what the end of a section adds: a crash, rising noise */
    if (e->crash_pos >= 0) {
        int count = e->crash.len - e->crash_pos < N ? e->crash.len - e->crash_pos : N;
        for (j = 0; j < count; j++)
            seq[PT_DRUMS][j] += e->crash.buf[e->crash_pos + j] * 0.6f;
        e->crash_pos = e->crash_pos + count < e->crash.len ? e->crash_pos + count : -1;
        acts[PT_DRUMS] = 1;
    }
    if (e->rising >= 0) {
        double u = clampd((double)e->rising / (double)e->rise_len, 0.0, 1.0), w = tan(PI * 260.0 * pow(34.0, u) / SRATE), a1 = 1.0 / (1.0 + w * (w + 0.5));
        float loud = (float)(0.03 + 0.42 * u * u);
        for (j = 0; j < N; j++) {
            float v3 = noise1(&e->rise_rng) - e->rise_ic2, v1 = (float)(a1 * e->rise_ic1 + w * a1 * v3), v2 = (float)(e->rise_ic2 + w * a1 * e->rise_ic1 + w * w * a1 * v3);
            e->rise_ic1 = 2.0f * v1 - e->rise_ic1;
            e->rise_ic2 = 2.0f * v2 - e->rise_ic2;
            seq[PT_DRUMS][j] += v1 * loud;
        }
        e->rising = e->rising + N < e->rise_len ? e->rising + N : -1;
        acts[PT_DRUMS] = 1;
    }

    if (rolling) {
        memset(tl, 0, sizeof tl);
        memset(tr, 0, sizeof tr);
        tape_on = tape_read(&e->tape, e->pos, tl, tr, N, e->solo);
    }

    /* the wall: it may listen to everything that has sounded so far */
    if (e->wall_on || e->wall_was) {
        static const uint8_t PART_OF[WALL_EARS] = {PT_DRUMS, PT_A, PT_B, PT_C, PT_D, PT_FAM, PT_KICK, PT_KEYS, 31};
        uint32_t alone, listens = wall_ears(e->wall, &alone);
        wall_air_t air;
        memset(&air, 0, sizeof air);
        e->wall_alone = 0;
        for (p = 0; p < WALL_EARS; p++) {
            if ((alone >> p) & 1u)
                e->wall_alone |= 1u << PART_OF[p];
            if (!((listens >> p) & 1u))
                continue;
            for (j = 0; j < N; j++)
                ears[p][j] = p == EAR_TAPE ? (rolling ? (tl[j] + tr[j]) * 0.5f : 0.0f) : played[PART_OF[p]][j] + seq[PART_OF[p]][j];
            air.tap[p] = ears[p];
        }
        for (p = 0; p < DRUMS; p++)
            air.drum[p] = &e->drums.pool[e->drums.cur[p]];
        for (p = 0; p < SLOTS; p++) {
            air.sample[p] = e->samples[p].data;
            air.sample_len[p] = e->samples[p].len;
        }
        air.playing = rolling;
        air.music = music;
        air.sixteenth = step_len(e);
        memset(aside, 0, sizeof aside);
        if (wall_render(e->wall, &air, wl, wr, N)) {
            float *mid = wall_by_hand(e->wall) ? played[PT_WALL] : seq[PT_WALL];
            *(wall_by_hand(e->wall) ? &act[PT_WALL] : &acts[PT_WALL]) = 1;
            for (j = 0; j < N; j++) {
                mid[j] = (wl[j] + wr[j]) * 0.5f;
                aside[j] = (wl[j] - wr[j]) * 0.5f;
            }
        }
        e->wall_was = e->wall_on;
    } else
        wall_render(e->wall, NULL, wl, wr, 0);      /* (only so that changes still arrive) */

    /* the pump */
    if (e->pump_amt > 0.001f) {
        double len = clampd(e->pump_time, 0.1, 2.0) * step_len(e) * 4.0;
        int h = 0;
        for (j = 0; j < N; j++) {
            float want = 1.0f;
            while (h < nhits && hits[h] <= j) {
                e->pump_pos = 0.0;
                h++;
            }
            if (e->pump_pos < len) {
                float u = (float)(e->pump_pos / len);
                want = 1.0f - e->pump_amt * (1.0f - u * u * (3.0f - 2.0f * u));
                e->pump_pos += 1.0;
            }
            e->pump_gain += 0.02f * (want - e->pump_gain);
            pump[j] = e->pump_gain;
        }
    } else {
        for (j = 0; j < N; j++)
            pump[j] = 1.0f;
        e->pump_gain = 1.0f;
    }

    /* the mixer: every part through its fader into the drum bus or the melodic one */
    for (p = 0; p < PARTS; p++) {
        part_t *t = &e->part[p];
        const float *a = played[p], *b = seq[p], *duck = t->pump ? pump : NULL;
        int tuned = p != PT_DRUMS && p != PT_KICK;
        float *bl = tuned ? m[0] : l, *br = tuned ? m[1] : r, *bs = tuned ? m[2] : ss, *bp = tuned ? m[3] : sp, *bv = tuned ? m[4] : rv;
        float want = part_gain(e, p), now = t->gain, step = (want - now) / N;
        float pan = t->moving & 2u ? t->mv[1] : t->pan, width = t->moving & 4u ? t->mv[2] : t->width, send = t->moving & 8u ? t->mv[3] : t->send;
        float pl = pan > 0.0f ? 1.0f - pan : 1.0f, pr = pan < 0.0f ? 1.0f + pan : 1.0f, top = 0.0f, wide = width * 0.85f;
        t->gain = want;
        if (!act[p] && !acts[p] && wide <= 0.0f)
            continue;
        for (j = 0; j < N; j++) {
            float x, y, z;
            now += step;
            x = b[j] * now;
            y = a[j] * now;
            if (duck) {
                x *= duck[j];
                y *= duck[j];
            }
            z = x + y;
            bs[j] += x;
            bp[j] += y;
            bv[j] += z * send;
            if (p == PT_WALL) {
                float s = aside[j] * now * (duck ? duck[j] : 1.0f);
                bl[j] += s;
                br[j] -= s;
            }
            if (wide > 0.0f) {          /* the same sound a moment later, added on one side and taken away on the other */
                float d = t->wd[(t->wi - 487) & 1023];
                t->wd[t->wi & 1023] = z;
                t->wi++;
                t->wh += 0.045f * (d - t->wh);
                d = (d - t->wh) * wide;
                bl[j] += z * pl + d;
                br[j] += z * pr - d;
            } else {
                bl[j] += z * pl;
                br[j] += z * pr;
            }
            if (z > top)
                top = z;
        }
        if (top > t->peak)
            t->peak = top;
        act_p |= act[p];
        act_s |= acts[p];
    }

    /* the section's sweep goes over the melodic bus */
    {
        const songbar_t *b = rolling ? song_bar(e, e->next_k > 0 ? e->next_k - 1 : 0) : NULL;
        double want = 1.0;
        if (b && b->sweep) {
            double bar = (double)e->pos / (step_len(e) * STEPS), u = clampd((b->at + bar - floor(bar)) / b->of, 0.0, 1.0);
            want = b->sweep == SWEEP_OPEN ? u : 1.0 - u;
        }
        e->sweep_now += (want - e->sweep_now) * (want > e->sweep_now + 0.3 ? 0.4 : 0.06);
        if (e->sweep_now < 0.985 && rolling) {
            double w = tan(PI * 170.0 * pow(2.0, 6.7 * e->sweep_now) / SRATE), k = 1.05, a1 = 1.0 / (1.0 + w * (w + k));
            float f1 = (float)a1, f2 = (float)(w * a1), f3 = (float)(w * w * a1);
            for (p = 0; p < 5; p++)
                for (j = 0; j < N; j++)
                    m[p][j] = sweep_low(&e->sw[2 * p], m[p][j], f1, f2, f3);
        } else if (e->sweep_now > 0.985) {
            memset(e->sw, 0, sizeof e->sw);
        }
    }
    for (j = 0; j < N; j++) {
        l[j] += m[0][j];
        r[j] += m[1][j];
        ss[j] += m[2][j];
        sp[j] += m[3][j];
        rv[j] += m[4][j];
    }

    bits = e->fx_held;
    if (rolling) {
        int64_t block = e->pos / N;
        if (tape_on && !(e->wall_alone >> 31))
            for (j = 0; j < N; j++) {
                l[j] += tl[j];
                r[j] += tr[j];
                rv[j] += (tl[j] + tr[j]) * 0.5f;
            }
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
                e->fx_lane[wp / N] |= e->fx_held;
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
    if (e->cutting || e->cut_gain < 0.999f)        /* a held breath before the next section */
        for (j = 0; j < N; j++) {
            e->cut_gain += 0.006f * ((e->cutting ? 0.0f : 1.0f) - e->cut_gain);
            l[j] *= e->cut_gain;
            r[j] *= e->cut_gain;
            rv[j] *= e->cut_gain;
        }

    live = act_p || act_s;
    if (click >= 0 && (e->metronome || counting)) {
        e->click = click == 1 ? e->click_hi : e->click_lo;
        e->click_pos = 0;
    }

    /* the way out: room, FX racks, click, volume, limiter */
    if (live || tape_on || e->click_pos >= 0)
        e->idle_blocks = 0;
    else
        e->idle_blocks++;
    if (e->idle_blocks > 2600) {        /* silent for a good while: nothing left to ring */
        memset(e->out, 0, sizeof e->out);
        e->out_peak *= 0.9f;
        for (j = 0; j < N; j++)
            e->scope[(e->scope_w++) & (SCOPE - 1)] = 0.0f;
        if (bits >> RACK_LIVE)          /* RISER and BOOM make sound out of nothing */
            e->idle_blocks = 1300;
    } else {
        double beats = music * 0.25;
        int64_t sixteenth = (int64_t)floor(music);
        reverb_process(&e->reverb, rv, l, r, N, powf(e->space, 1.5f), live || tape_on);
        if (sixteenth != e->fx_16th) {
            e->fx_16th = sixteenth;
            rack_step(e->rack, (uint32_t)sixteenth);
        }
        /* echoes and the hall ring on after a pad is let go: stay awake for them */
        if (rack_process(e->rack, bits & ((1u << RACK_LIVE) - 1u), e->fx_final, l, r, N, e->bpm, fmod(beats, 4096.0) * 960.0) > 1 && e->idle_blocks > 1300)
            e->idle_blocks = 1300;
        if (rack2_process(e->rack2, bits >> RACK_LIVE, l, r, N, e->bpm, fmod(music, 65536.0)) > 1 && e->idle_blocks > 1300)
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
        if (e->song_over) {
            if (e->recording)
                finish_take(e, 0);
            e->song_over = 0;
            e->playing = 0;
            pattern_silence(e);
            e->pos = 0;
            e->section = -1;
            tell(e, N_SONG_END);
        } else if (e->loop_on) {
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

static void hush(engine_t *e)               /* everything stops at once, echoes included */
{
    int i, j;
    for (i = 0; i <= LANES; i++) {
        lane_t *n = lane_of(e, i);
        synth_panic(n->synth);
        arp_clear(&n->arp);
        n->sliding = 0;
        for (j = 0; j < 2; j++)
            sfx_hush(&n->fx[j]);
    }
    for (i = 0; i < 2; i++)
        sfx_hush(&e->fam_fx[i]);
    drums_panic(&e->drums);
    fam_panic(e->fam);
    wall_fresh(e->wall);
    e->noffs = e->npend = 0;
    e->crash_pos = e->rising = -1;
    e->cutting = 0;
}

/* Chance, slow waves and echoes begin the same way for every export: a song
 * comes out the same each time, and its parts add up to the whole. */
static void same_start(engine_t *e)
{
    int i;
    hush(e);
    for (i = 0; i <= LANES; i++) {
        lane_t *n = lane_of(e, i);
        synth_t *s = n->synth;
        pcg_seed(&s->rng, 12345u + (uint64_t)i);
        s->nrng = 0x2545F491u;
        s->lfo_ph = s->lfo = s->last_freq = 0.0;
        s->stairs = 0.0f;
        s->notes = 0;
        memset(s->v, 0, sizeof s->v);
        s->nheld = 0;
        n->moving = n->grabbed = 0;
        n->pipes_wait = 0;
        n->arp.dice = 0x1D872B41u;
        n->arp.count = 0;
    }
    e->dice = 0x9E3779B9u;
    e->thump = e->thump_now = 0.0f;
    e->rise_rng = 0x7F4A7C15u;
    e->rise_ic1 = e->rise_ic2 = 0.0f;
    e->pump_gain = e->cut_gain = 1.0f;
    e->sweep_now = 1.0;
    e->fx_16th = -1;
    fam_fresh(e->fam);
    rack_hush(e->rack);
    rack2_hush(e->rack2);
    memset(e->reverb.d, 0, sizeof e->reverb.d);
    memset(e->reverb.a1, 0, sizeof e->reverb.a1);
    memset(e->reverb.a2, 0, sizeof e->reverb.a2);
    memset(e->reverb.l, 0, sizeof e->reverb.l);
    memset(e->sw, 0, sizeof e->sw);
    for (i = 0; i < PARTS; i++) {
        memset(e->part[i].wd, 0, sizeof e->part[i].wd);
        e->part[i].wh = 0.0f;
        e->part[i].moving = 0;
    }
    for (i = 0; i < LANES; i++) {
        int j;
        for (j = 0; j < MV_PART; j++)   /* every knob where it was set */
            knob_to(e, i, j, knob_set(e, i, j));
        synth_derive(e->lane[i].synth);
        e->lane[i].locked = 0;
        e->lane[i].lockmask = 0;
    }
}

static void export_begin(engine_t *e, int64_t from, int use_loop)
{
    int i;
    e->offline = 1;
    e->saved.playing = e->playing;
    e->saved.pos = e->pos;
    e->saved.loop_on = e->loop_on;
    e->saved.metronome = e->metronome;
    e->saved.drum_on = e->drum_on;
    e->saved.seq_on = e->seq_on;
    e->saved.fam_on = e->fam_on | e->kick_on << 1;
    e->saved.fx_held = e->fx_held;
    e->saved.pattern = e->pattern;
    e->saved.song_on = e->song_on;
    if (e->recording)
        finish_take(e, 0);
    same_start(e);
    e->count_in_left = 0;
    e->metronome = 0;
    e->fx_held = 0;
    e->loop_on = use_loop;
    e->pump_pos = 1e9;
    for (i = 0; i < PARTS; i++)
        e->part[i].gain = part_gain(e, i);
    e->pos = floor_block((double)from);
    start_rolling(e);
    e->idle_blocks = 0;
}

static void export_end(engine_t *e)
{
    hush(e);
    e->playing = e->recording = e->song_over = 0;
    e->pos = e->saved.pos;
    e->loop_on = e->saved.loop_on;
    e->metronome = e->saved.metronome;
    e->drum_on = e->saved.drum_on;
    e->seq_on = e->saved.seq_on;
    e->fam_on = e->saved.fam_on & 1;
    e->kick_on = e->saved.fam_on >> 1;
    e->fx_held = e->saved.fx_held;
    e->song_on = e->saved.song_on;
    if (e->pattern != e->saved.pattern) {
        e->pattern = e->saved.pattern;
        apply_fam_fx(e);
    }
    e->solo = 0;
    e->cur_step = e->pat_step = e->fam_step = e->kick_step = -1;
    resync(e);
    e->nnotices = 0;                    /* what happened during the export is not news */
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

static void set_pattern(engine_t *e, int pattern)
{
    if (e->pattern == pattern)
        return;
    e->pattern = pattern;
    apply_fam_fx(e);
}

static void set_field(engine_t *e, int f, double v)
{
    int on = v != 0.0;
    switch (f) {
    case F_METRONOME: e->metronome = on; break;
    case F_COUNT_IN: e->count_in_beats = clampi((int)v, 0, 16); break;
    case F_REC_TRACK: e->rec_track = clampi((int)v, 0, TRACKS - 1); break;
    case F_PATTERN: set_pattern(e, clampi((int)v, 0, PATTERNS - 1)); break;
    case F_QUEUED: e->queued = clampi((int)v, -1, PATTERNS - 1); break;
    case F_DRUM_ON: e->drum_on = on; break;
    case F_SEQ_ON:
        e->seq_on = on;
        if (!on)
            lanes_off(e);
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
    case F_SOLO: e->solo = (uint32_t)v; break;
    case F_PLAYING:                     /* export: the song is over, let the echoes ring */
        if (!on) {
            int i;
            e->playing = 0;
            for (i = 0; i <= LANES; i++) {
                arp_clear(&lane_of(e, i)->arp);
                synth_all_off(lane_of(e, i)->synth);
            }
            fam_voice_off(e->fam, 1, -1.0f);
            wall_let_go(e->wall, -1);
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
    case F_PSTEP: return e->pat_step;
    case F_FAM_STEP: return e->fam_step;
    case F_KICK_STEP: return e->kick_step;
    case F_PEAK: return e->out_peak;
    case F_LOAD: return e->load;
    case F_FX_NOW: return e->fx_now;
    case F_FX_USED: return e->fx_lane_used;
    case F_FX_VERSION: return e->fx_version;
    case F_CLOCK: return (double)e->clock;
    case F_LOOP_ON: return e->loop_on;
    case F_SOLO: return e->solo;
    case F_SECTION: return e->section;
    case F_SONG_BARS: return e->song_bars;
    case F_SONG_ON: return e->song_on;
    case F_SWEEP: return e->sweep_now;
    case F_PUMP_NOW: return e->pump_gain;
    case F_WALL_ON: return e->wall_on;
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
    if (op == OP_TRICK)                 /* which one + 16 * track, from, to, by how much */
        return engine_trick(e, (int)a % 16, (int)a / 16, (int64_t)b, (int64_t)c, (int64_t)d);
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
    case OP_NOTE_ON:                    /* note, loudness, flags */
        i = clampi((int)a, 0, 127);
        if (e->live.arp.mode)
            arp_add(e, &e->live.arp, i, (float)b, 1);
        else
            synth_note_on(e->live.synth, i, (float)b, (int)c);
        break;
    case OP_NOTE_OFF:
        if (e->live.arp.mode)
            arp_remove(&e->live.arp, (int)a);
        else
            synth_note_off(e->live.synth, (int)a);
        break;
    case OP_DRUM_HIT:
        i = clampi((int)a, 0, DRUMS - 1);
        drums_trigger(&e->drums, i, (float)b, 0);
        wall_hit(e->wall, 0, i, (float)b);
        if (drum_is_kick(e->drums.kind[i])) {
            e->thump = 1.0f;
            if (e->pump_src == 0)
                e->pump_pos = 0.0;
        }
        break;
    case OP_PANIC:
        hush(e);
        e->fx_held = 0;
        break;
    case OP_ALL_OFF:                    /* 0: the keys, 1: the pattern, -1: both */
        if (a <= 0.0) {
            arp_clear(&e->live.arp);
            synth_all_off(e->live.synth);
            wall_let_go(e->wall, WALL_KEYS);
        }
        if (a != 0.0)
            lanes_off(e);
        break;
    case OP_TEMPO:
        e->bpm = clampd(a, 40.0, 240.0);
        for (i = 0; i < 2 * (LANES + 1); i++)
            lane_of(e, i >> 1)->fx[i & 1].bpm = e->bpm;
        for (i = 0; i < 2; i++)
            e->fam_fx[i].bpm = e->bpm;
        update_loop(e);
        resync(e);
        break;
    case OP_LOOP:
        e->loop_on = a != 0.0;
        e->loop_start = (int)b > 0 ? (int)b : 0;
        e->loop_bars = clampi((int)c, 1, SONG_BARS);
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
        e->cur_step = e->pat_step = e->fam_step = e->kick_step = -1;
        e->section = -1;
        break;
    case OP_SEEK: {
        int64_t top = floor_block(TAPE_MAX) - BLOCK, p = floor_block(a);
        e->pos = p < 0 ? 0 : p > top ? top : p;
        pattern_silence(e);
        wall_start(e->wall);
        e->origin = 0;
        resync(e);
        from_the_top(e);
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
    case OP_SONG_ON:
        if (e->song_on == (a != 0.0))
            break;
        e->song_on = a != 0.0;
        e->origin = 0;
        e->resting = 0;
        e->section = -1;
        e->queued = -1;
        e->cutting = 0;
        e->rising = -1;
        resync(e);
        from_the_top(e);
        break;
    case OP_MIX:
        i = clampi((int)a, 0, TRACKS - 1);
        e->tape.level[i] = (float)b;
        e->tape.pan[i] = (float)c;
        e->tape.mute[i] = d != 0.0;
        break;
    case OP_PART: {                     /* part, which setting, value */
        part_t *p = &e->part[clampi((int)a, 0, PARTS - 1)];
        switch ((int)b) {
        case PF_LEVEL: p->level = clampf((float)c, 0.0f, 1.0f); break;
        case PF_PAN: p->pan = clampf((float)c, -1.0f, 1.0f); break;
        case PF_WIDTH: p->width = clampf((float)c, 0.0f, 1.0f); break;
        case PF_SEND: p->send = clampf((float)c, 0.0f, 2.0f); break;
        case PF_PUMP: p->pump = c != 0.0; break;
        case PF_MUTE: p->mute = c != 0.0; break;
        default: break;
        }
        break;
    }
    case OP_GRAB: {                     /* track, knob, 1 while a finger is on it */
        lane_t *n = &e->lane[clampi((int)a, 0, LANES - 1)];
        uint32_t bit = 1u << clampi((int)b, 0, MV_COUNT - 1);
        n->grabbed = c != 0.0 ? n->grabbed | bit : n->grabbed & ~bit;
        break;
    }
    case OP_PUMP:                       /* how deep, how long (beats), 0 kick or 1 every beat */
        e->pump_amt = clampf((float)a, 0.0f, 1.0f);
        e->pump_time = clampf((float)b, 0.1f, 2.0f);
        e->pump_src = c != 0.0;
        break;
    case OP_CAN_UNDO: out = tape_can_undo(&e->tape) || e->fx_undo_ok; break;
    case OP_UNDO:
        out = tape_undo(&e->tape);
        if (e->fx_undo_ok) {
            uint32_t *t = e->fx_lane;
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
    case OP_CLEAR_FX:                   /* undo brings it back */
        memcpy(e->fx_undo, e->fx_lane, TAPE_BLOCKS * sizeof *e->fx_lane);
        tape_forget_undo(&e->tape);
        e->fx_undo_ok = 1;
        memset(e->fx_lane, 0, TAPE_BLOCKS * sizeof *e->fx_lane);
        e->fx_lane_used = 0;
        e->fx_version++;
        break;
    case OP_CLEAR_TAPE:
        tape_clear(&e->tape);
        memset(e->fx_lane, 0, TAPE_BLOCKS * sizeof *e->fx_lane);
        e->fx_lane_used = e->fx_undo_ok = 0;
        e->fx_version++;
        break;
    case OP_EXPORT_BEGIN: export_begin(e, (int64_t)a, b != 0.0); break;
    case OP_EXPORT_END: export_end(e); break;
    case OP_FAM_ON: fam_voice_on(e->fam, 0, &e->fpat[e->pattern], (float)a, (float)c, (float)b, d != 0.0, 0.0f, NULL); break;
    case OP_FAM_OFF: fam_voice_off(e->fam, 0, (float)a); break;
    case OP_FAM_KICK:
        fam_kick_on(e->fam, 0, &e->fpat[e->pattern], (float)b, 1.0f, (float)a, c != 0.0, 0, NULL);
        e->thump = 1.0f;
        if (e->pump_src == 0)
            e->pump_pos = 0.0;
        break;
    case OP_WALL_ON:
        e->wall_on = a != 0.0;
        wall_power(e->wall, e->wall_on);
        if (!e->wall_on)
            e->wall_alone = 0;
        break;
    case OP_WALL_NOTE: wall_note(e->wall, WALL_KEYS, 0, clampi((int)a, 0, 127), (float)b); break;      /* loudness 0: let go */
    case OP_WALL_KNOB: wall_knob(e->wall, (int)a, (int)b, (float)c); break;
    case OP_WALL_DATA: wall_data(e->wall, (int)a, (int)b, (float)c); break;
    case OP_WALL_PULL: wall_pull(e->wall, (int)a, (int)b, (float)c); break;
    case OP_WALL_SCALE: wall_scale(e->wall, (int)a, (uint32_t)b, (uint32_t)c); break;
    case OP_WALL_VALUE: out = wall_value(e->wall, (int)a, (int)b); break;
    case OP_FX_HELD: e->fx_held = (uint32_t)a & ((1u << (RACK_LIVE + RACK2_N)) - 1u); break;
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

/* the sound slot a lane plays decides which sample and which drawn wave it uses */
static void use_slot(engine_t *e, lane_t *n, int slot)
{
    synth_t *s = n->synth;
    int i;
    n->slot = clampi(slot, 0, SLOTS - 1);
    if (s->sample != e->samples[n->slot].data) {
        if (s->engine == E_SAMPLER || s->engine == E_CHOPPER)
            for (i = 0; i < VOICES; i++)
                s->v[i].active = 0;
        s->sample = e->samples[n->slot].data;
    }
    s->sample_len = e->samples[n->slot].len;
    s->draw = e->draws[n->slot];
}

static void put_patch(engine_t *e, lane_t *n, const float *f)
{
    synth_t *s = n->synth;
    int i, j, mode;
    synth_set_engine(s, (int)f[0]);
    use_slot(e, n, (int)f[1]);
    s->vol = clampf(f[2], 0.0f, 8.0f);
    f += 3;
    memcpy(n->k, f, sizeof n->k);
    memcpy(n->envk, f + 8, sizeof n->envk);
    memcpy(n->mot, f + 12, sizeof n->mot);
    if (!n->locked) {                   /* (a step's own knobs stay until the next step) */
        lane_fill(n);
        synth_derive(s);
    }
    f += 16;
    mode = clampi((int)f[0], 0, ARP_CHORD);
    if (!mode != !n->arp.mode) {
        arp_clear(&n->arp);
        synth_all_off(s);
    }
    n->arp.mode = mode;
    n->arp.rate = clampi((int)f[1], 0, ARP_RATES - 1);
    n->arp.octaves = clampi((int)f[2], 1, 4);
    n->arp.gate = clampf(f[3], 0.05f, 1.0f);
    f += 4;
    for (i = 0; i < 2; i++, f += 5) {
        sfx_set_type(&n->fx[i], (int)f[0]);
        for (j = 0; j < 4; j++) {
            n->fxp[i][j] = clampf(f[1 + j], 0.0f, 1.0f);
            if (!((n->moving >> (MV_FX + 4 * i + j)) & 1u))
                n->fx[i].p[j] = n->fxp[i][j];
        }
    }
    synth_set_mono(s, (int)(f[0] + 0.5f));
    synth_set_cables(s, f + 1);
}

/* the steps of one note track that have notes, each: step, how many, loudness, length, 1 slide + 2 accent,
 * repeats, condition, how many locks, the notes, the locks (knob, value) */
static void read_lane(nstep_t *steps, const float *f, int n)
{
    int at = 0, j;
    memset(steps, 0, PSTEPS * sizeof *steps);
    while (at + 8 <= n) {
        nstep_t t;
        int step = (int)f[at], count = (int)f[at + 1], locks = (int)f[at + 7];
        if (step < 0 || step >= PSTEPS || count < 0 || locks < 0 || at + 8 + count + 2 * locks > n)
            break;
        memset(&t, 0, sizeof t);
        t.vel = clampf(f[at + 2], 0.0f, 1.0f);
        t.len = clampf(f[at + 3], 0.05f, (float)PSTEPS);
        t.slide = ((int)f[at + 4] & 1) != 0;
        t.accent = ((int)f[at + 4] & 2) != 0;
        t.rat = (uint8_t)clampf(f[at + 5], 0.0f, 3.0f);
        t.cond = (uint8_t)clampf(f[at + 6], 0.0f, 10.0f);
        at += 8;
        for (j = 0; j < count; j++)
            if (t.n < MAX_CHORD)
                t.note[t.n++] = (uint8_t)clampf(f[at + j], 0.0f, 127.0f);
        at += count;
        for (j = 0; j < locks; j++)
            if (t.nlock < LOCKS) {
                t.lock_id[t.nlock] = (uint8_t)clampf(f[at + 2 * j], 0.0f, 15.0f);
                t.lock_val[t.nlock++] = clampf(f[at + 2 * j + 1], -1.0f, 1.0f);
            }
        at += 2 * locks;
        steps[step] = t;
    }
}

int engine_put(engine_t *e, int op, int index, const float *f, int n)
{
    int i, j;
    if (op == PUT_WALL) {               /* what hangs on the wall, see wall_make() */
        void *made = wall_make(f, n), *back, *rest;
        engine_lock(e);
        back = wall_swap(e->wall, made);
        rest = wall_rest(e->wall);
        engine_unlock(e);
        wall_drop(back);
        wall_drop(rest);
        return made != NULL;
    }
    if (op == PUT_DRUM && n >= 5) {     /* kind, tune, decay, tone, level */
        int len, kind = clampi((int)f[0], 0, DRUM_KINDS - 1);
        float *b = drum_make(kind, f + 1, &len);
        engine_lock(e);
        drums_swap(&e->drums, clampi(index, 0, DRUMS - 1), kind, f + 1, b, len);
        engine_unlock(e);
        return 1;
    }
    if (op == PUT_SLOT_BEAT) {          /* length in samples; then each hit: kind, tune, decay, tone, loudness, when */
        int len = clampi(n > 0 ? (int)f[0] : 0, 256, SRATE * 12);
        float *b = calloc((size_t)len, sizeof(float));
        double pk = 0.001;
        for (i = 1; b && i + 6 <= n; i += 6) {
            int hl, at = (int)f[i + 5];
            float p[4] = {f[i + 1], f[i + 2], f[i + 3], 0.8f}, *h = drum_make(clampi((int)f[i], 0, DRUM_KINDS - 1), p, &hl);
            for (j = 0; j < hl; j++)    /* what rings past the end comes round to the front */
                if (at + j >= 0)
                    b[(at + j) % len] += h[j] * f[i + 4];
            free(h);
        }
        if (!b)
            return 0;
        for (i = 0; i < len; i++) {     /* pressed a little, as if it came off a record */
            b[i] = tanhf(b[i] * 1.8f);
            pk = fmax(pk, fabs(b[i]));
        }
        for (i = 0; i < len; i++)
            b[i] *= (float)(0.8 / pk);
        engine_put(e, PUT_SLOT_SAMPLE, index, b, len);
        free(b);
        return 1;
    }
    if (op == PUT_SLOT_SAMPLE || op == PUT_WAVE) {
        int slot = clampi(index, 0, SLOTS - 1);
        void *old;
        if (op == PUT_SLOT_SAMPLE) {
            float *b = n > 0 ? calloc((size_t)n + 2, sizeof(float)) : NULL;
            if (b)
                memcpy(b, f, (size_t)n * sizeof(float));
            engine_lock(e);
            old = e->samples[slot].data;
            e->samples[slot].data = b;
            e->samples[slot].len = b ? n : 0;
        } else {
            table_t *t = n > 1 ? calloc(BANDS, sizeof(table_t)) : NULL;
            if (t)
                draw_tables(t, f, n);
            engine_lock(e);
            old = e->draws[slot];
            e->draws[slot] = t;
        }
        for (i = 0; i <= LANES; i++)
            use_slot(e, lane_of(e, i), lane_of(e, i)->slot);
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
    if (op == PUT_LANE) {               /* index: pattern * 4 + track */
        static nstep_t steps[PSTEPS];
        i = clampi(index, 0, PATTERNS * LANES - 1);
        read_lane(steps, f, n);
        engine_lock(e);
        memcpy(e->pat[i / LANES].notes[i % LANES], steps, sizeof steps);
        engine_unlock(e);
        return 1;
    }
    if (op == PUT_MOVES) {              /* index: pattern * 4 + track; for each moving knob: which, then all its points */
        static move_t moves[MOVES];
        int count = 0;
        for (i = 0; i + 1 + MOVE_POINTS <= n && count < MOVES; i += 1 + MOVE_POINTS) {
            move_t *m = &moves[count++];
            m->id = clampi((int)f[i], 0, MV_COUNT - 1);
            for (j = 0; j < MOVE_POINTS; j++)
                m->v[j] = f[i + 1 + j] < 0.0f ? -1.0f : clampf(f[i + 1 + j], 0.0f, 1.0f);
        }
        i = clampi(index, 0, PATTERNS * LANES - 1);
        engine_lock(e);
        memcpy(e->pat[i / LANES].moves[i % LANES], moves, sizeof moves);
        e->pat[i / LANES].nmoves[i % LANES] = count;
        engine_unlock(e);
        return 1;
    }
    engine_lock(e);
    if (op == PUT_PATCH) {
        if (n >= PATCH_NUMS)
            put_patch(e, index <= 0 ? &e->live : &e->lane[clampi(index, 1, LANES) - 1], f);
        engine_unlock(e);
        return n >= PATCH_NUMS;
    }
    index = clampi(index, 0, PATTERNS - 1);
    switch (op) {
    case PUT_DRUMS:                     /* the hits: drum, step, 1 or 2 for an accent, repeats, condition, loudness */
        memset(e->pat[index].drums, 0, sizeof e->pat[index].drums);
        for (i = 0; i + 6 <= n; i += 6) {
            dstep_t *s;
            if (f[i] < 0.0f || f[i] >= DRUMS || f[i + 1] < 0.0f || f[i + 1] >= PSTEPS)
                continue;
            s = &e->pat[index].drums[(int)f[i]][(int)f[i + 1]];
            s->hit = (uint8_t)clampf(f[i + 2], 0.0f, 2.0f);
            s->rat = (uint8_t)clampf(f[i + 3], 0.0f, 3.0f);
            s->cond = (uint8_t)clampf(f[i + 4], 0.0f, 10.0f);
            s->vel = clampf(f[i + 5], 0.0f, 1.0f);
        }
        break;
    case PUT_SHAPE:                     /* bars, then the length of each note track in steps (0 = as long as the pattern) */
        if (n >= 1 + LANES) {
            e->pat[index].bars = clampi((int)f[0], 1, PBARS);
            for (i = 0; i < LANES; i++)
                e->pat[index].len[i] = clampi((int)f[1 + i], 0, PSTEPS);
        }
        break;
    case PUT_SONG:                      /* bar by bar: pattern, sweep, ending, who rests, bar of the section, of how many, section */
        e->song_bars = 0;
        for (i = 0; i + 7 <= n && e->song_bars < SONG_BARS; i += 7) {
            songbar_t *b = &e->song[e->song_bars++];
            b->pat = (uint8_t)clampf(f[i], 0.0f, PATTERNS - 1);
            b->sweep = (uint8_t)clampf(f[i + 1], 0.0f, SWEEP_CLOSE);
            b->end = (uint8_t)clampf(f[i + 2], 0.0f, 31.0f);
            b->off = (uint16_t)clampf(f[i + 3], 0.0f, 65535.0f);
            b->at = (uint16_t)clampf(f[i + 4], 0.0f, SONG_BARS);
            b->of = (uint16_t)clampf(f[i + 5], 1.0f, SONG_BARS);
            b->section = (uint16_t)clampf(f[i + 6], 0.0f, SONG_BARS);
        }
        if (e->song_on)
            settle(e, e->next_k > 0 ? e->next_k - 1 : 0);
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
            for (i = 0; i < 4; i++)
                p->fxp[i] = clampf(f[3 + i], 0.0f, 1.0f);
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
    case PUT_RACK2:
        if (n >= RACK2_N * 4)
            rack2_set(e->rack2, f);
        break;
    case PUT_FX_LANE:                   /* pairs: how many blocks, which pads */
        memset(e->fx_lane, 0, TAPE_BLOCKS * sizeof *e->fx_lane);
        e->fx_lane_used = e->fx_undo_ok = 0;
        for (i = 0, j = 0; i + 1 < n; i += 2) {
            int count = (int)f[i];
            uint32_t bits = (uint32_t)clampf(f[i + 1], 0.0f, 16777215.0f);
            for (; count > 0 && j < TAPE_BLOCKS; count--)
                e->fx_lane[j++] = bits;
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

/* How loud is a sound? Plays one note of the lane's sound in a synth of its own, effects left out, and
 * gives the highest peak, the loudest 100 ms, the first half second, and how far it leans off center. */
static void measure_patch(engine_t *e, const lane_t *n, int note, float *out)
{
    enum { LONG = SRATE * 3 / 2, WINDOW = SRATE / 10 };
    static float buf[LONG + BLOCK];
    synth_t *s = calloc(1, sizeof *s);
    double sum = 0.0, best = 0.0, half = 0.0, lean = 0.0, pk = 0.0;
    int i;
    if (!s)
        return;
    synth_init(s);
    memcpy(s->k, n->k, sizeof n->k);
    memcpy(s->envk, n->envk, sizeof n->envk);
    memcpy(s->mot, n->mot, sizeof n->mot);
    synth_set_engine(s, n->synth->engine);
    s->sample = e->samples[n->slot].data;
    s->sample_len = e->samples[n->slot].len;
    s->draw = e->draws[n->slot];
    memset(buf, 0, sizeof buf);
    synth_note_on(s, note, 0.8f, 0);
    for (i = 0; i < LONG; i += SEG) {
        if (i >= SRATE && i < SRATE + SEG)
            synth_note_off(s, note);
        synth_render(s, buf + i, SEG);
    }
    for (i = 0; i < LONG; i++) {
        double x = buf[i];
        pk = fmax(pk, fabs(x));
        lean += x;
        sum += x * x;
        if (i >= WINDOW)
            sum -= (double)buf[i - WINDOW] * buf[i - WINDOW];
        best = fmax(best, sum);
        if (i < SRATE / 2)
            half += x * x;
    }
    out[0] = (float)pk;
    out[1] = (float)sqrt(best / WINDOW);
    out[2] = (float)sqrt(half / (SRATE / 2));
    out[3] = (float)(lean / LONG);
    free(s);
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
    case GET_SLOT_SAMPLE:               /* (only the main thread ever replaces a sample) */
        a = clampi(a, 0, SLOTS - 1);
        if (out && e->samples[a].data)
            memcpy(out, e->samples[a].data, (size_t)e->samples[a].len * sizeof(float));
        return e->samples[a].len;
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
            memcpy(out, e->live.synth->pipes[e->live.synth->pipes_cur], TSIZE * sizeof(float));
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
    case GET_STEPS:                     /* what is playing: the pattern's step, the four note tracks', FAM's, its kick's */
        if (out) {
            out[0] = (float)e->pat_step;
            for (i = 0; i < LANES; i++)
                out[1 + i] = e->playing ? (float)e->lane[i].step : -1.0f;
            out[1 + LANES] = (float)e->fam_step;
            out[2 + LANES] = (float)e->kick_step;
        }
        return 3 + LANES;
    case GET_MOVING: {                  /* track: which knobs are being moved (-1: none), and where they are */
        const lane_t *t = &e->lane[clampi(a, 0, LANES - 1)];
        if (out)
            for (i = 0; i < MV_COUNT; i++)
                out[i] = (t->moving >> i) & 1u ? t->now[i] : -1.0f;
        return MV_COUNT;
    }
    case GET_SOURCES: {                 /* 0 the keys, 1-4 the tracks: what the cables' sources give the newest note */
        const synth_t *s = (a <= 0 ? &e->live : &e->lane[clampi(a, 1, LANES) - 1])->synth;
        const voice_t *v = NULL;
        for (i = 0; i < s->nvoices; i++)
            if (s->v[i].active && (!v || s->v[i].born > v->born))
                v = &s->v[i];
        if (out)
            for (i = 0; i < SRC_COUNT; i++)
                out[i] = v || i == SRC_WOBBLE || i == SRC_TIDE || i == SRC_STAIRS || i == SRC_KICK ? synth_source(s, v, i) : 0.0f;
        return SRC_COUNT;
    }
    case GET_WALL_LIGHTS:               /* for every module, see wall_lights() */
        engine_lock(e);
        i = wall_lights(e->wall, out);
        engine_unlock(e);
        return i;
    case GET_WALL_SCOPE:                /* the module's number */
        engine_lock(e);
        i = wall_scope(e->wall, a, out);
        engine_unlock(e);
        return i;
    case GET_PART_PEAKS:                /* the loudest in each part since last asked */
        if (out)
            for (i = 0; i < PARTS; i++) {
                out[i] = e->part[i].peak;
                e->part[i].peak = 0.0f;
            }
        return PARTS;
    case GET_PATCH_LOUDNESS:            /* 0 the keys, 1-4 the note tracks; note */
        if (out)
            measure_patch(e, a <= 0 ? &e->live : &e->lane[clampi(a, 1, LANES) - 1], clampi(b, 0, 127), out);
        return 4;
    case GET_DRUM_KIND: {               /* kind, then tune, decay and tone in thousandths: how it sounds */
        float p[4] = {b / 1000.0f, c / 1000.0f, d / 1000.0f, 0.8f}, *h;
        int len;
        h = drum_make(clampi(a, 0, DRUM_KINDS - 1), p, &len);
        if (out)
            memcpy(out, h, (size_t)len * sizeof(float));
        free(h);
        return len;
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
