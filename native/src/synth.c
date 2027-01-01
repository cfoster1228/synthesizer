/* The melodic synthesizer: a set of voices, each playing one note with the
 * current sound engine. The same sums as core/audio/synth.gd, with smoother
 * wave reading and envelopes updated four times as often. */
#include "sprocket.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

/* ---------------------------------------------------------- random numbers */

static uint32_t pcg_next(pcg_t *r)
{
    uint64_t old = r->state;
    uint32_t x, rot;
    r->state = old * 6364136223846793005ULL + (r->inc | 1);
    x = (uint32_t)(((old >> 18u) ^ old) >> 27u);
    rot = (uint32_t)(old >> 59u);
    return (x >> rot) | (x << ((-rot) & 31));
}

void pcg_seed(pcg_t *r, uint64_t seed)
{
    r->state = 0;
    r->inc = (1442695040888963407ULL << 1u) | 1u;
    pcg_next(r);
    r->state += seed;
    pcg_next(r);
}

double pcg_randf(pcg_t *r)
{
    uint32_t e = pcg_next(r);
    if (e == 0)
        return 0.0;
    return ldexpf((float)(pcg_next(r) | 0x80000001u), -32 - __builtin_clz(e));
}

/* -------------------------------------------------------------- wavetables */

table_t tab_sine;
table_t tab_sets[T_SETS][BANDS];

int table_band(double freq)
{
    int b = 0;
    double top = 55.0;
    while (freq > top && b < BANDS - 1) {
        top *= 2.0;
        b++;
    }
    return b;
}

static int band_harmonics(int b)
{
    return clampi((int)(0.45 * SRATE / (55.0 * pow(2.0, b))), 1, MAX_HARM);
}

static void build_bands(table_t *out, const float *sa, const float *ca)
{
    static float acc[TSIZE];
    int done = 0, quarter = TSIZE >> 2, b, h, i;
    double peak = 0.0001;
    float g;
    memset(acc, 0, sizeof acc);
    for (b = BANDS - 1; b >= 0; b--) {      /* the highest band has the fewest overtones */
        int want = band_harmonics(b);
        for (h = done + 1; h <= want; h++) {
            if (sa[h] != 0.0f)
                for (i = 0; i < TSIZE; i++)
                    acc[i] += sa[h] * tab_sine[(h * i) & TMASK];
            if (ca[h] != 0.0f)
                for (i = 0; i < TSIZE; i++)
                    acc[i] += ca[h] * tab_sine[(h * i + quarter) & TMASK];
        }
        if (want > done)
            done = want;
        memcpy(out[b], acc, sizeof acc);
    }
    for (i = 0; i < TSIZE; i++)
        if (fabs(out[0][i]) > peak)
            peak = fabs(out[0][i]);
    g = (float)(1.0 / peak);
    for (b = 0; b < BANDS; b++) {
        for (i = 0; i < TSIZE; i++)
            out[b][i] *= g;
        out[b][TSIZE] = out[b][0];
    }
}

void tables_init(void)
{
    static int ready;
    float tri[MAX_HARM + 1] = {0}, saw[MAX_HARM + 1] = {0}, sqr[MAX_HARM + 1] = {0};
    float pul[MAX_HARM + 1] = {0}, pul_c[MAX_HARM + 1] = {0}, zero[MAX_HARM + 1] = {0};
    int h, i;
    if (ready)
        return;
    ready = 1;
    voices_init();
    for (i = 0; i <= TSIZE; i++)
        tab_sine[i] = (float)sin(TAU * (i & TMASK) / TSIZE);
    for (h = 1; h <= MAX_HARM; h++) {
        int odd = h & 1;
        saw[h] = (float)((odd ? 1.0 : -1.0) / h);
        if (odd) {
            sqr[h] = (float)(1.0 / h);
            tri[h] = (float)((((h >> 1) & 1) == 0 ? 1.0 : -1.0) / ((double)h * h));
        }
        pul[h] = (float)((1.0 - cos(TAU * h * 0.2)) / h);
        pul_c[h] = (float)(sin(TAU * h * 0.2) / h);
    }
    build_bands(tab_sets[T_TRI], tri, zero);
    build_bands(tab_sets[T_SAW], saw, zero);
    build_bands(tab_sets[T_SQUARE], sqr, zero);
    build_bands(tab_sets[T_PULSE], pul, pul_c);
}

void table_additive(table_t out, const float *amps, int n)
{
    double total = 0.0001;
    float g;
    int h, i;
    memset(out, 0, sizeof(table_t));
    for (h = 1; h < n; h++) {
        if (amps[h] <= 0.0f)
            continue;
        total += amps[h];
        for (i = 0; i < TSIZE; i++)
            out[i] += amps[h] * tab_sine[(h * i) & TMASK];
    }
    g = (float)(1.0 / (total > 1.0 ? total : 1.0));
    for (i = 0; i < TSIZE; i++)
        out[i] *= g;
    out[TSIZE] = out[0];
}

/* a sine that needs no math library: phase in radians, 0..2 pi and beyond */
static inline float sinr(double x)
{
#ifdef SPROCKET_EXACT
    return (float)sin(x);
#else
    double p = x * (TSIZE / TAU);
    int64_t i = (int64_t)floor(p);
    float f = (float)(p - (double)i);
    int j = (int)(i & TMASK);
    /* a line between two table points, plus the curve the line cuts off */
    float a = tab_sine[j], b = tab_sine[j + 1];
    return a + (b - a) * f + f * (1.0f - f) * (a + b) * 2.3531e-6f;
#endif
}

/* ---------------------------------------------------------------- settings */

double synth_knob_time(double x, double lo, double hi)
{
    return lo * pow(hi / lo, clampd(x, 0.0, 1.0));
}
#define knob_time synth_knob_time

void synth_init(synth_t *s)
{
    float pipes[7] = {0.0f, 0.3f, 1.0f, 0.0f, 0.5f, 0.0f, 0.2f};
    static const float K[8] = {0.4f, 0.3f, 0.7f, 0.2f, 0.3f, 0.0f, 0.0f, 0.0f};
    static const float EV[4] = {0.02f, 0.3f, 0.7f, 0.3f};
    memset(s, 0, sizeof *s);
    s->nvoices = VOICES;
    memcpy(s->k, K, sizeof K);
    memcpy(s->envk, EV, sizeof EV);
    s->mot[0] = 0.5f;
    s->vol = 1.0f;
    s->nrng = 0x2545F491u;
    s->bend = 1.0;
    pcg_seed(&s->rng, 12345);
    table_additive(s->pipes[0], pipes, 7);
    memcpy(s->pipes[1], s->pipes[0], sizeof(table_t));
    synth_derive(s);
}

void synth_set_engine(synth_t *s, int engine)
{
    int i;
    engine = clampi(engine, 0, E_COUNT - 1);
    if (engine != s->engine) {
        s->engine = engine;
        for (i = 0; i < VOICES; i++)
            s->v[i].active = s->v[i].gate = 0;
        s->nheld = 0;
    }
    synth_derive(s);
}

/* one note at a time: a new note takes over from the old one, and when it is
 * let go the key still held below it comes back */
void synth_set_mono(synth_t *s, int how)
{
    if (!how != !s->mono)
        synth_all_off(s);
    s->mono = clampi(how, 0, 2);
}

static void forget(synth_t *s, int note)
{
    int i, j = 0;
    for (i = 0; i < s->nheld; i++)
        if (s->held[i] != note)
            s->held[j++] = s->held[i];
    s->nheld = j;
}

static void remember(synth_t *s, int note)
{
    forget(s, note);
    if (s->nheld == 16) {
        memmove(s->held, s->held + 1, 15 * sizeof s->held[0]);
        s->nheld = 15;
    }
    s->held[s->nheld++] = note;
}

void synth_derive(synth_t *s)
{
    s->att = knob_time(s->envk[0], 0.002, 3.0);
    s->dec = knob_time(s->envk[1], 0.02, 5.0);
    s->rel = knob_time(s->envk[3], 0.02, 6.0);
    s->sus = clampd(s->envk[2], 0.0, 1.0);
    s->lfo_rate = knob_time(s->mot[0], 0.1, 14.0);
    s->glide_on = s->mot[3] >= 0.01f;
    s->glide_t = knob_time(s->mot[3], 0.01, 1.5);
    if (s->engine == E_PIPES) {
        float amps[7] = {0.0f, s->k[0], s->k[1], 0.0f, s->k[2], 0.0f, s->k[3]};
        int next = s->pipes_cur ^ 1;
        table_additive(s->pipes[next], amps, 7);
        s->pipes_cur = next;
    }
}

/* ------------------------------------------------------------------ cables */

/* (the starting point is one where neighbors differ clearly from the first number on) */
float chance_of(uint32_t n)
{
    n = (n + 0x69C18566u) * 0x85EBCA6Bu;
    n ^= n >> 15;
    n *= 0xC2B2AE35u;
    n ^= n >> 13;
    return (float)(int32_t)(n * 0x27D4EB2Fu) * (1.0f / 2147483648.0f);
}

void synth_set_cables(synth_t *s, const float *pairs)
{
    int j;
    s->ncables = 0;
    for (j = 0; j < SOCKETS; j++) {
        s->src[j] = clampi((int)pairs[2 * j], 0, SRC_COUNT - 1);
        s->amt[j] = clampf(pairs[2 * j + 1], -1.0f, 1.0f);
        s->ncables += s->src[j] != SRC_NONE && s->amt[j] != 0.0f;
    }
}

/* what a source gives a note at this moment: 0 to 1, or -1 to 1 */
float synth_source(const synth_t *s, const voice_t *v, int which)
{
    switch (which) {
    case SRC_NOTE: return clampf((float)(v->note - 60) / 24.0f, -1.0f, 1.0f);
    case SRC_TOUCH: return v->vel;
    case SRC_VOLUME: return (float)v->env;
    case SRC_SNAP: return v->snap;
    case SRC_WOBBLE: return (float)s->lfo;
    case SRC_TIDE: return s->tide;
    case SRC_STAIRS: return s->stairs;
    case SRC_RANDOM: return v->luck;
    case SRC_KICK: return s->kick;
    default: return 0.0f;
    }
}

/* Turn the knobs to where the cables pull them for this one note. Returns how loud
 * that makes it; the caller puts the knobs back when the note is done. */
static float plug_in(synth_t *s, const voice_t *v)
{
    float level = 1.0f;
    int j;
    s->bend = 1.0;
    for (j = 0; j < SOCKETS; j++) {
        float x;
        if (s->src[j] == SRC_NONE || s->amt[j] == 0.0f)
            continue;
        x = synth_source(s, v, s->src[j]) * s->amt[j];
        if (j < 8)
            s->k[j] = clampf(s->k[j] + x, 0.0f, 1.0f);
        else if (j == SOCK_PITCH)       /* fine at first, an octave at the end */
            s->bend = pow(2.0, x * fabsf(s->amt[j]));
        else
            level = clampf(1.0f + x, 0.0f, 2.0f);
    }
    return level;
}

/* ------------------------------------------------------------------- notes */

static double string_damping(const synth_t *s)
{
    return 0.5 * pow(1.0 - clampd(s->k[0], 0.0, 1.0), 1.5);
}

/* the length of the loop of memory for a string, and its fine tuning filter */
static int string_tuning(double f, double b, double *c)
{
    double w = TAU * f / SRATE, period = SRATE / f;
    double d_fir = atan2(b * sin(w), (1.0 - b) + b * cos(w)) / w;
    double rest = period - d_fir, delta;
    int length = clampi((int)floor(rest - 0.1), 2, STRING_LEN - 2);
    delta = clampd(rest - length, 0.05, 1.6);
    *c = sin((1.0 - delta) * w * 0.5) / sin((1.0 + delta) * w * 0.5);
    return length;
}

static void pluck(synth_t *s, voice_t *v)
{
    double c, hard = 0.06 + 0.94 * s->k[2] * s->k[2], lp = 0.0, mean = 0.0, peak = 0.0001, g;
    int length = string_tuning(v->freq * s->bend, string_damping(s), &c), i;
    v->from = v->to = length;
    for (i = 0; i < length; i++) {
        lp += hard * ((pcg_randf(&s->rng) * 2.0 - 1.0) - lp);
        v->dl[i] = (float)lp;
        mean += lp;
    }
    mean /= length;
    for (i = 0; i < length; i++) {
        v->dl[i] = (float)(v->dl[i] - mean);
        if (fabs(v->dl[i]) > peak)
            peak = fabs(v->dl[i]);
    }
    g = v->vel / peak;
    for (i = 0; i < length; i++)
        v->dl[i] = (float)(v->dl[i] * g);
    if (s->k[3] > 0.01f) {
        int length2 = string_tuning(v->freq * s->bend * 1.004, string_damping(s), &c);
        v->to = length2;
        for (i = 0; i < length2; i++)
            v->dl2[i] = v->dl[i % length];
    }
    v->r = v->r2 = 0;
    v->s_prev = v->s_apx = v->s_apy = v->t_prev = v->t_apx = v->t_apy = 0.0f;
    v->env = 1.0;
    v->stage = ST_SUSTAIN;
    v->life = (int)(knob_time(s->k[1], 0.25, 10.0) * SRATE * 1.6);
}

static voice_t *pick_voice(synth_t *s, int note)
{
    voice_t *free_v = NULL, *quiet = NULL, *oldest = &s->v[0];
    int i;
    if (s->engine == E_ACID || (s->mono && s->engine != E_CHOPPER))     /* one voice, like the box Acid is modeled on */
        return &s->v[0];
    for (i = 0; i < s->nvoices; i++) {
        voice_t *v = &s->v[i];
        if (v->active && v->note == note)
            return v;
        if (!v->active) {
            if (!free_v)
                free_v = v;
        } else {
            if (!v->gate && (!quiet || v->env < quiet->env))
                quiet = v;
            if (v->born < oldest->born)
                oldest = v;
        }
    }
    return free_v ? free_v : quiet ? quiet : oldest;
}

/* the note that sounded last and is still held */
static voice_t *held_voice(synth_t *s)
{
    voice_t *best = NULL;
    int i;
    for (i = 0; i < s->nvoices; i++)
        if (s->v[i].active && s->v[i].gate && (!best || s->v[i].born > best->born))
            best = &s->v[i];
    return best;
}

/* flags: NOTE_LEGATO slides over from the note that is sounding, NOTE_ACCENT hits harder */
void synth_note_on(synth_t *s, int note, float vel, int flags)
{
    voice_t *v;
    double f = 440.0 * pow(2.0, (note - 69) / 12.0);
    int tie = (flags & NOTE_LEGATO) == 0;
    float keep[8];
    if (s->engine == E_ACID && s->v[0].active && s->v[0].gate)
        flags |= NOTE_LEGATO;           /* a key pressed while another is down */
    if (s->mono == 2 && s->v[0].active && s->v[0].gate && s->v[0].note != note)
        flags |= NOTE_LEGATO;           /* tied: the tone goes on, only its pitch changes */
    if (s->mono)
        remember(s, note);
    if ((flags & NOTE_LEGATO) && s->engine != E_STRING && s->engine != E_CHOPPER && (v = held_voice(s))) {
        v->note = note;
        v->freq = f;
        v->slide = s->engine == E_ACID ? 0.02 + 0.25 * s->k[6] : s->glide_on ? s->glide_t : tie ? 0.0 : 0.09;
        v->fcut = s->engine == E_BUZZ ? 1.0f : v->fcut;         /* the contact ticks again */
        v->born = s->clock;
        v->accent = (flags & NOTE_ACCENT) ? 1.0f : 0.0f;
        v->luck = chance_of(s->notes++);
        s->last_freq = f;
        return;
    }
    if (s->engine == E_CHOPPER) {       /* a new slice cuts off the one before, as when chopping a record */
        int i;
        for (i = 0; i < s->nvoices; i++)
            if (s->v[i].active && !s->v[i].fade)
                s->v[i].fade = 96;
    }
    v = pick_voice(s, note);
    if (s->engine == E_CHOPPER) {
        int i;
        for (i = 0; i < s->nvoices; i++)
            if (!s->v[i].active) {
                v = &s->v[i];
                break;
            }
    }
    v->note = note;
    v->vel = clampf(vel, 0.05f, 1.0f);
    v->freq = f;
    v->freq_cur = (!s->glide_on || s->last_freq <= 0.0) ? f : s->last_freq;
    v->slide = 0.0;
    v->accent = (flags & NOTE_ACCENT) ? 1.0f : 0.0f;
    s->last_freq = f;
    v->gate = 1;
    v->stage = ST_ATTACK;
    v->born = s->clock;
    v->menv = 1.0;
    if (!v->active) {
        v->env = 0.0;
        v->ph = 0.0;
        v->ph2 = pcg_randf(&s->rng) * TSIZE;
        v->ph3 = 0.0;
        v->ic1 = v->ic2 = 0.0f;
        v->level = -1.0f;
    }
    v->luck = chance_of(s->notes++);
    v->snap = 1.0f;
    memcpy(keep, s->k, sizeof keep);
    if (s->ncables)                     /* some knobs only count at the start of a note */
        plug_in(s, v);
    if (s->engine > E_DRAW)
        voice_start(s, v, flags);
    v->active = 1;
    switch (s->engine) {
    case E_STRING:
        pluck(s, v);
        break;
    case E_SAMPLER:
        v->spos = s->k[0] * (double)(s->sample_len > 64 ? s->sample_len - 64 : 0);
        v->env = 0.0;
        break;
    case E_GLASS:
        v->ph = v->ph2 = v->ph3 = 0.0;
        break;
    default:
        break;
    }
    memcpy(s->k, keep, sizeof keep);
    s->bend = 1.0;
}

void synth_note_off(synth_t *s, int note)
{
    int i;
    if (s->mono) {
        voice_t *v = &s->v[0];
        forget(s, note);
        if (s->nheld > 0 && v->active && v->gate && v->note == note && s->engine != E_STRING && s->engine != E_CHOPPER) {
            v->note = s->held[s->nheld - 1];            /* back to the key that is still down */
            v->freq = 440.0 * pow(2.0, (v->note - 69) / 12.0);
            v->slide = 0.0;
            s->last_freq = v->freq;
            return;
        }
    }
    for (i = 0; i < s->nvoices; i++) {
        voice_t *v = &s->v[i];
        if (v->active && v->gate && v->note == note) {
            v->gate = 0;
            v->stage = ST_RELEASE;
        }
    }
}

void synth_all_off(synth_t *s)
{
    int i;
    s->nheld = 0;
    for (i = 0; i < s->nvoices; i++)
        if (s->v[i].active) {
            s->v[i].gate = 0;
            s->v[i].stage = ST_RELEASE;
        }
}

void synth_panic(synth_t *s)
{
    int i;
    s->nheld = 0;
    for (i = 0; i < s->nvoices; i++) {
        s->v[i].active = s->v[i].gate = 0;
        s->v[i].env = 0.0;
    }
}

/* ------------------------------------------------------------------ render */

static double advance_env(synth_t *s, voice_t *v, int n)
{
    double e = v->env;
    if (s->engine == E_STRING) {        /* a string rings by itself; the envelope only damps it at the end */
        if (v->stage == ST_RELEASE) {
            e *= exp(-5.0 * n / (s->rel * SRATE));
            if (e < 0.0005) {
                e = 0.0;
                v->stage = ST_IDLE;
            }
        } else {
            v->life -= n;
            if (v->life <= 0)
                v->stage = ST_RELEASE;
        }
        return e;
    }
    switch (v->stage) {
    case ST_ATTACK:
        e += n / (s->att * SRATE);
        if (e >= 1.0) {
            e = 1.0;
            v->stage = ST_DECAY;
        }
        break;
    case ST_DECAY:
        e = s->sus + (e - s->sus) * exp(-4.0 * n / (s->dec * SRATE));
        if (fabs(e - s->sus) < 0.001) {
            e = s->sus;
            v->stage = ST_SUSTAIN;
        }
        break;
    case ST_SUSTAIN:
#ifdef SPROCKET_EXACT
        e = s->sus;
#else
        e += (s->sus - e) * 0.05;       /* the knob may move while the note is held */
#endif
        if (s->sus <= 0.0005)
            v->stage = ST_IDLE;
        break;
    case ST_RELEASE:
        e *= exp(-5.0 * n / (s->rel * SRATE));
        if (e < 0.0005) {
            e = 0.0;
            v->stage = ST_IDLE;
        }
        break;
    default:
        break;
    }
    return e;
}

/* one wave (or a mix of two), a second copy slightly out of tune, and a filter that carves it */
typedef struct { double fat; float cutoff, reso, snap, sub, noise, drive; } carve_t;
static void render_carved(synth_t *s, voice_t *v, float *out, int n, double f, double e0, double e1, const float *ta, const float *tb,
                          float mix, const carve_t *c)
{
    int i;
    double fat = c->fat, det = fat * 0.012;
    double inc = f * (1.0 - det) * TSIZE / SRATE, inc2 = f * (1.0 + det) * TSIZE / SRATE, inc3 = f * 0.5 * TSIZE / SRATE;
    float lvl2 = (float)(clampd(fat * 5.0, 0.0, 1.0) * 0.8), sub = c->sub, noise = c->noise * 0.6f, drive = 1.0f + c->drive * 7.0f;
    int full = lvl2 > 0.0f || sub > 0.0f || noise > 0.0f || c->drive > 0.0f;
    double norm = 1.0 / (1.0 + lvl2 * 0.6 + sub * 0.5), emid = (e0 + e1) * 0.5, fc, g, kq, gain;
    float a1, a2, a3, ic1 = v->ic1, ic2 = v->ic2, e, de;
    double ph = v->ph, ph2 = v->ph2, ph3 = v->ph3;
    fc = 40.0 * pow(2.0, c->cutoff * 9.0) * pow(f / 261.6, 0.4);
    fc *= pow(2.0, c->snap * 6.0 * emid + s->lfo * s->mot[2] * 2.5);
    fc = clampd(fc, 30.0, SRATE * 0.45);
    g = tan(PI * fc / SRATE);
    kq = 2.0 - 1.9 * clampd(c->reso, 0.0, 1.0);
    a1 = (float)(1.0 / (1.0 + g * (g + kq)));
    a2 = (float)(g * a1);
    a3 = (float)(g * a2);
    gain = VOICE_GAIN * v->vel * norm;
    e = (float)(e0 * gain);
    de = (float)((e1 * gain - e0 * gain) / n);
    for (i = 0; i < n; i++) {
        float smp, v1, v2, v3;
        ph += inc;
        if (ph >= TSIZE)
            ph -= TSIZE;
        smp = tread(ta, ph);
        smp += (tread(tb, ph) - smp) * mix;
        if (full) {
            float s2;
            ph2 += inc2;
            if (ph2 >= TSIZE)
                ph2 -= TSIZE;
            ph3 += inc3;
            if (ph3 >= TSIZE)
                ph3 -= TSIZE;
            s2 = tread(ta, ph2);
            s2 += (tread(tb, ph2) - s2) * mix;
            smp += s2 * lvl2 + tread(tab_sine, ph3) * sub;
            if (noise > 0.0f)
                smp += noise1(&s->nrng) * 0.5f * noise;
            smp *= drive;
            smp = smp / (1.0f + fabsf(smp) * (drive - 1.0f) * 0.25f);
        }
        v3 = smp - ic2;
        v1 = a1 * ic1 + a2 * v3;
        v2 = ic2 + a2 * ic1 + a3 * v3;
        ic1 = 2.0f * v1 - ic1;
        ic2 = 2.0f * v2 - ic2;
        e += de;
        out[i] += v2 * e;
    }
    v->ph = ph;
    v->ph2 = ph2;
    v->ph3 = ph3;
    v->ic1 = flush(ic1);
    v->ic2 = flush(ic2);
}

static void render_sawmill(synth_t *s, voice_t *v, float *out, int n, double f, double e0, double e1)
{
    /* knobs: 0 Shape  1 Fat  2 Cutoff  3 Reso  4 Snap  5 Sub  6 Noise  7 Drive */
    const float *k = s->k;
    double x = clampd(k[0], 0.0, 1.0) * 3.0;
    int seg = (int)x < 2 ? (int)x : 2, band = table_band(f * (1.0 + k[1] * 0.012));
    carve_t c = {k[1], k[2], k[3], k[4], k[5], k[6], k[7]};
    render_carved(s, v, out, n, f, e0, e1, tab_sets[seg][band], tab_sets[seg + 1][band], (float)(x - seg), &c);
}

static void render_draw(synth_t *s, voice_t *v, float *out, int n, double f, double e0, double e1)
{
    /* knobs: 0 Fat  1 Cutoff  2 Reso  3 Snap  4 Bend  5 Sub  6 Noise  7 Drive. Bend slides the drawing towards a sine */
    const float *k = s->k;
    int band = table_band(f * (1.0 + k[0] * 0.012));
    carve_t c = {k[0], k[1], k[2], k[3], k[5], k[6], k[7]};
    const float *t = s->draw ? s->draw[band] : tab_sets[T_SAW][band];
    render_carved(s, v, out, n, f, e0, e1, t, tab_sine, clampf(k[4], 0.0f, 1.0f), &c);
}

static const float FM_RATIOS[10] = {0.5f, 1.0f, 1.5f, 2.0f, 3.0f, 3.5f, 4.0f, 5.0f, 7.0f, 9.0f};

static void render_glass(synth_t *s, voice_t *v, float *out, int n, double f, double e0, double e1)
{
    /* knobs: 0 Ratio  1 Depth  2 Fade  3 Shimmer: one sine wobbles another so fast that the tone changes */
    const float *k = s->k;
    double ratio = FM_RATIOS[clampi((int)(k[0] * 10.0f), 0, 9)], m0 = v->menv, m1 = m0, key, depth, idx, didx;
    double cinc = TAU * f / SRATE, minc = cinc * ratio, shim = k[3], cinc2 = cinc * (1.0 + shim * 0.006);
    double cp = v->ph, mp = v->ph2, cp2 = v->ph3, gain;
    float e, de;
    int i, two = shim > 0.01;
    if (k[2] < 0.97f)
        m1 = m0 * exp(-4.0 * n / (knob_time(k[2], 0.04, 6.0) * SRATE));
    v->menv = m1;
    key = sqrt(700.0 / f);
    if (key > 1.0)
        key = 1.0;
    depth = k[1] * k[1] * 9.0 * key * (0.4 + 0.6 * v->vel) * (1.0 + s->lfo * s->mot[2] * 0.6);
    idx = depth * m0;
    didx = (depth * m1 - idx) / n;
    gain = VOICE_GAIN * v->vel * (two ? 0.5 : 0.75);
    e = (float)(e0 * gain);
    de = (float)((e1 * gain - e0 * gain) / n);
    for (i = 0; i < n; i++) {
        float m;
        mp += minc;
        while (mp > TAU)
            mp -= TAU;
        cp += cinc;
        if (cp > TAU)
            cp -= TAU;
        idx += didx;
        m = (float)idx * sinr(mp);
        e += de;
        if (two) {
            cp2 += cinc2;
            if (cp2 > TAU)
                cp2 -= TAU;
            out[i] += (sinr(cp + m) + sinr(cp2 + m)) * e;
        } else {
            out[i] += sinr(cp + m) * e;
        }
    }
    v->ph = cp;
    v->ph2 = mp;
    v->ph3 = cp2;
}

static void string_loop(float *dl, int length, float b, float c, float fb, int *pr, float *pprev, float *papx, float *papy,
                        float *out, int n, float e, float de)
{
    int r = *pr, i;
    float prev = *pprev, apx = *papx, apy = *papy;
    if (r >= length)
        r = 0;
    for (i = 0; i < n; i++) {
        float y0 = dl[r], d = y0 + (prev - y0) * b, ap;
        prev = y0;
        ap = c * (d - apy) + apx;
        apx = d;
        apy = ap;
        dl[r] = ap * fb;
        if (++r >= length)
            r = 0;
        e += de;
        out[i] += ap * e;
    }
    *pr = r;
    *pprev = prev;
    *papx = apx;
    *papy = flush(apy);
}

/* A cable makes the string longer while it rings: what comes next is what came one round before. */
static void longer(float *dl, int *was, int length)
{
    int i;
    for (i = *was > 0 ? *was : length; i < length; i++)
        dl[i] = dl[i - *was];
    *was = length;
}

static void render_string(synth_t *s, voice_t *v, float *out, int n, double e0, double e1)
{
    /* knobs: 0 Bright  1 Sustain  2 Pick  3 Twin */
    double b = string_damping(s), c, t60 = knob_time(s->k[1], 0.25, 10.0), fb = exp(-6.9 / (v->freq * t60));
    double gain = VOICE_GAIN * 0.9, twin = s->k[3], f = v->freq * s->bend;
    int length = string_tuning(f, b, &c);
    if (s->ncables)
        longer(v->dl, &v->from, length);
    string_loop(v->dl, length, (float)b, (float)c, (float)fb, &v->r, &v->s_prev, &v->s_apx, &v->s_apy, out, n,
                (float)(e0 * gain), (float)((e1 - e0) * gain / n));
    if (twin > 0.01) {
        length = string_tuning(f * 1.004, b, &c);
        if (s->ncables)
            longer(v->dl2, &v->to, length);
        gain *= twin;
        string_loop(v->dl2, length, (float)b, (float)c, (float)fb, &v->r2, &v->t_prev, &v->t_apx, &v->t_apy, out, n,
                    (float)(e0 * gain), (float)((e1 - e0) * gain / n));
    }
}

static void render_table(synth_t *s, voice_t *v, float *out, int n, double f, double e0, double e1, const float *table)
{
    double inc = f * TSIZE / SRATE, ph = v->ph, gain = VOICE_GAIN * v->vel * (1.0 + s->lfo * s->mot[2] * 0.5);
    float e = (float)(e0 * gain), de = (float)((e1 * gain - e0 * gain) / n);
    int i;
    for (i = 0; i < n; i++) {
        ph += inc;
        if (ph >= TSIZE)
            ph -= TSIZE;
        e += de;
        out[i] += tread(table, ph) * e;
    }
    v->ph = ph;
}

/* the same pipes when cables pull at them: every note has a mixture of its own */
static void render_pipes(synth_t *s, voice_t *v, float *out, int n, double f, double e0, double e1)
{
    const float *k = s->k;
    double inc = f * TSIZE / SRATE, ph = v->ph, gain = VOICE_GAIN * v->vel * (1.0 + s->lfo * s->mot[2] * 0.5);
    double total = 0.0001 + k[0] + k[1] + k[2] + k[3];
    float e, de;
    int i;
    gain /= total > 1.0 ? total : 1.0;
    e = (float)(e0 * gain);
    de = (float)((e1 * gain - e0 * gain) / n);
    for (i = 0; i < n; i++) {
        double p2, p4, p6;
        ph += inc;
        if (ph >= TSIZE)
            ph -= TSIZE;
        p2 = ph * 2.0 < TSIZE ? ph * 2.0 : ph * 2.0 - TSIZE;
        p4 = p2 * 2.0 < TSIZE ? p2 * 2.0 : p2 * 2.0 - TSIZE;
        p6 = p2 + p4 < TSIZE ? p2 + p4 : p2 + p4 - TSIZE;
        e += de;
        out[i] += (tread(tab_sine, ph) * k[0] + tread(tab_sine, p2) * k[1] + tread(tab_sine, p4) * k[2] + tread(tab_sine, p6) * k[3]) * e;
    }
    v->ph = ph;
}

static void render_sampler(synth_t *s, voice_t *v, float *out, int n, double e0, double e1)
{
    /* knobs: 0 Start  1 Length  2 Tune  3 Loop */
    const float *k = s->k, *smp = s->sample;
    double start, end, tune, rate, pos = v->spos, gain;
    float e, de;
    int i, looping = k[3] > 0.5f;
    if (s->sample_len < 64) {
        v->stage = ST_IDLE;
        return;
    }
    start = k[0] * (double)(s->sample_len - 64);
    end = start + (k[1] > 0.01f ? k[1] : 0.01) * (s->sample_len - start);
    if (end > s->sample_len - 1.0)
        end = s->sample_len - 1.0;
    if (end < start + 32.0)
        end = start + 32.0;
    tune = round((k[2] - 0.5) * 24.0);
    rate = pow(2.0, (v->note - 60 + tune) / 12.0) * (v->freq_cur / v->freq);
    rate *= (1.0 + s->lfo * s->mot[1] * s->mot[1] * 0.06) * s->bend;
    gain = VOICE_GAIN * v->vel * 1.3;
    e = (float)(e0 * gain);
    de = (float)((e1 * gain - e0 * gain) / n);
    for (i = 0; i < n; i++) {
        int j;
        float a;
        if (pos >= end) {
            if (!looping) {
                v->stage = ST_IDLE;
                break;
            }
            pos = start + fmod(pos - start, end - start);
        }
        j = (int)pos;
        a = smp[j];
        a += (smp[j + 1] - a) * (float)(pos - j);
        pos += rate;
        e += de;
        out[i] += a * e;
    }
    v->spos = pos;
}

int synth_render(synth_t *s, float *into, int n)
{
    int act = 0, i, j, pipes_live = s->ncables && (s->src[0] || s->src[1] || s->src[2] || s->src[3]);
    float keep[8], apart[BLOCK], fading = 0.0f;
    memcpy(keep, s->k, sizeof keep);
    s->clock++;
    s->lfo_ph += TAU * s->lfo_rate * n / SRATE;
    if (s->lfo_ph > TAU)
        s->lfo_ph -= TAU;
    s->lfo = sin(s->lfo_ph);
    for (i = 0; i < s->nvoices; i++) {
        voice_t *v = &s->v[i];
        double f, e0, e1;
        float *out = into, level = 1.0f;
        if (!v->active)
            continue;
        act = 1;
        if (s->ncables) {
            level = plug_in(s, v);
            if (s->src[SOCK_LEVEL]) {   /* (beside the others, so that it can be made louder or quieter) */
                out = apart;
                memset(apart, 0, (size_t)n * sizeof(float));
            }
        }
        if (v->slide > 0.0)
            v->freq_cur = v->freq * pow(v->freq_cur / v->freq, exp(-n / (v->slide * SRATE * 0.25)));
        else if (s->glide_on)
            v->freq_cur = v->freq + (v->freq_cur - v->freq) * exp(-n / (s->glide_t * SRATE * 0.3));
        else
            v->freq_cur = v->freq;
        f = v->freq_cur * (1.0 + s->lfo * s->mot[1] * s->mot[1] * 0.06);
        if (s->ncables)
            f *= s->bend;
        e0 = v->env;
        e1 = advance_env(s, v, n);
        switch (s->engine) {
        case E_SAWMILL: render_sawmill(s, v, out, n, f, e0, e1); break;
        case E_GLASS: render_glass(s, v, out, n, f, e0, e1); break;
        case E_STRING: render_string(s, v, out, n, e0, e1); break;
        case E_PIPES:
            if (pipes_live)
                render_pipes(s, v, out, n, f * 0.5, e0, e1);
            else
                render_table(s, v, out, n, f * 0.5, e0, e1, s->pipes[s->pipes_cur]);
            break;
        case E_SAMPLER: render_sampler(s, v, out, n, e0, e1); break;
        case E_DRAW: render_draw(s, v, out, n, f, e0, e1); break;
        case E_STORM: render_storm(s, v, out, n, f, e0, e1); break;
        case E_ACID: render_acid(s, v, out, n, f, e0, e1); break;
        case E_SWARM: render_swarm(s, v, out, n, f, e0, e1); break;
        case E_CHOIR: render_choir(s, v, out, n, f, e0, e1); break;
        case E_CHOPPER: render_chopper(s, v, out, n, e0, e1); break;
        case E_DUO: render_duo(s, v, out, n, f, e0, e1); break;
        case E_BUZZ: render_buzz(s, v, out, n, f, e0, e1); break;
        default: v->stage = ST_IDLE; break;
        }
        v->env = e1;
        if (v->stage == ST_IDLE)
            v->active = 0;
        if (s->ncables) {
            memcpy(s->k, keep, sizeof keep);
            s->bend = 1.0;
            if (fading == 0.0f)
                fading = expf(-(float)n / (0.11f * SRATE));
            v->snap *= fading;
            if (out == apart) {
                float now = v->level < 0.0f ? level : v->level, step = (level - now) / (float)n;
                for (j = 0; j < n; j++) {
                    now += step;
                    into[j] += apart[j] * now;
                }
                v->level = level;
            }
        }
    }
    return act;
}
