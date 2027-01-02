/* The wall: modules joined by cables.
 *
 * Every cable carries one number for each sample, whether that is a sound, a slow wave, a
 * note or the moment a key goes down, so any output fits any input. Sounds and slow waves
 * go from -1 to 1, gates and envelopes from 0 to 1. A pitch is 0 at middle C and 1 an
 * octave higher. The modules are worked out one sample after the other, in the order the
 * cables run; where they run in a circle, one of them is a sample late.
 *
 * What hangs on the wall is a wset_t. Whoever changes it makes a new one. The side that
 * makes the sound then fades out for a moment, lets the modules that stay hand over their
 * memory, and fades in again: nothing clicks, and an echo goes on ringing. */
#include "sprocket.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

#define WMEMO 8
#define GRAINS 14
#define COLUMNS 96              /* of the scope's picture */
#define CODE_LEN 160            /* the longest formula, in steps */
#define CODE_REGS 16

typedef struct { int op; float x; } wcode_t;

typedef struct {
    int kind, id;
    float k[WALL_KNOBS], kn[WALL_KNOBS];        /* the knobs: where they are set, and where they are by now */
    float d[WALL_DATA];                         /* sliders, switches, and what fingers do */
    const float *src[WALL_IN];                  /* what is plugged in (or a nought), how strongly it pulls ... */
    float amt[WALL_IN], an[WALL_IN];            /* ... and how strongly by now */
    int from[WALL_IN];                          /* module * 16 + output, or -1 */
    uint32_t plugged;
    float in[WALL_IN], out[WALL_OUT], peak[WALL_OUT], show[2];
    uint32_t rng;
    float mx[WMEMO], my[WMEMO];                 /* sums that take long and seldom change */
    float *buf;                                 /* a delay line, for those that need one */
    int room;
    wcode_t *code;
    int ncode;
    union {
        struct { double ph[3]; float last, bell; } wave;
        struct { float p[3], pop; } noise;
        struct { float a[2]; float drive; } filter;
        struct { float u, dc, y; } fold;
        struct { int w, burst; float last, lp, hp, n; } string;
        struct { float a[3][2], g[3][3], gain[3]; int wait; } mouth;
        struct { float x; int stage, once; uint8_t on, hit; } env;
        struct { double ph; uint8_t again; } tide;
        struct { int at; float mem[8], val, smooth, step; uint32_t since; uint8_t on, coin; } dice;
        struct { int note; uint32_t new_at; uint8_t first; } scale;
        struct { int at, ago; uint8_t next, start; } count;
        struct { uint32_t seen, left; float pitch; uint8_t fresh; } notes;
        struct { uint16_t left[DRUMS + 1]; float v[DRUMS + 1]; } hits;
        struct { double pos; float gain; uint8_t on; } drum;
        struct { double pos, end; float gain, ramp; uint8_t on; } sample;
        struct { float fast, slow; int left; } listen;
        struct { int w; float dly, lp; } echo;
        struct { int w; float lp[8], g[8], len[8]; } room;
        struct { int w; double ph; } wide;
        struct { int w; float wait; struct { double pos; float rate, age, len, l, r; int on; } g[GRAINS]; } grains;
        struct { int col, count, every, wait; float last; } scope;
        struct { float dcx[2], dcy[2]; } out;
        struct { float r[CODE_REGS]; double ph[4]; double t; } code;
        struct { float x; uint8_t on; } simple;
    } s;
} wmod_t;

typedef struct {
    int n, order[WALL_MODULES], out;            /* out: which one is OUT, -1 for none */
    wmod_t m[WALL_MODULES];
} wset_t;

typedef struct {
    int n;
    uint8_t note[16];
    float last, touch;
    uint32_t hits;
} player_t;

typedef struct { int off, kind, a, b; float v; } wev_t;
enum { WEV_ON, WEV_OFF, WEV_HIT, WEV_TICK, WEV_START };
#define WEVENTS 256

struct wall {
    wset_t *now, *next, *old;
    int on, was_on, sounding;
    int looked;                                 /* somebody has seen the lamps: the next block starts them anew */
    float gain;
    player_t who[WALL_PLAYERS];
    wev_t ev[WEVENTS];
    int nev;
    /* the clock: which sixteenth, how long it has lasted, how long it will; and one that runs without PLAY */
    int64_t k, k2;
    double t, dur, t2;
    int key, notes_up;                          /* the key, and how many notes its scale has */
    uint32_t mask, chords;                      /* the scale and the one for chords: bit i = i half steps above the key */
};

static const float nought = 0.0f;

/* ----------------------------------------------------------------- helpers */

static inline float tanh_r(float x)
{
    float q;
    if (x > 3.0f) return 1.0f;
    if (x < -3.0f) return -1.0f;
    q = x * x;
    return x * (27.0f + q) / (27.0f + 9.0f * q);
}
/* clean as long as it is not much louder than it should be, and never beyond 3 */
static inline float sat(float x) { return 3.0f * tanh_r(x * (1.0f / 3.0f)); }

static inline float rnd(wmod_t *m) { return (float)(xr32(&m->rng) >> 8) * (1.0f / 16777216.0f); }    /* 0 to 1 */
static inline float fsin(double turns)                                                                  /* of 0 to 1 */
{
    double x = (turns - floor(turns)) * TSIZE;
    int i = (int)x;
    return tab_sine[i & TMASK] + (tab_sine[(i & TMASK) + 1] - tab_sine[i & TMASK]) * (float)(x - i);
}
/* has it just gone up? */
static inline int edge(float x, uint8_t *on)
{
    if (*on) {
        if (x < 0.35f)
            *on = 0;
        return 0;
    }
    return *on = x > 0.5f;
}
static inline float stick(float seconds) { return seconds <= 0.0f ? 1.0f : 1.0f - expf(-1.0f / (seconds * SRATE)); }
static inline int choice(float v, int n) { return clampi((int)(v * (float)n), 0, n - 1); }

/* (only worked out anew when x has changed) */
#define MEMO(i, x, sum) (m->mx[i] == (x) ? m->my[i] : (m->mx[i] = (x), m->my[i] = (float)(sum)))
#define PLUGGED(j) ((m->plugged >> (j)) & 1u)

static inline float hz(wmod_t *m, int memo, float pitch) { return MEMO(memo, pitch, 261.62557f * exp2f(clampf(pitch, -10.0f, 6.0f))); }

/* rounds the corner of a jump; t: how long ago it was, in cycles */
static inline float blep(float t, float dt)
{
    if (t < dt) {
        t /= dt;
        return t + t - t * t - 1.0f;
    }
    if (t > 1.0f - dt) {
        t = (t - 1.0f) / dt;
        return t * t + t + t + 1.0f;
    }
    return 0.0f;
}

/* ------------------------------------------------------------------- scale */

static int in_scale(uint32_t mask, int key, int note) { return (mask >> (((note - key) % 12 + 12) % 12)) & 1u; }

static int nearest(uint32_t mask, int key, float note)
{
    int n = (int)floorf(note + 0.5f), i;
    for (i = 0; i < 12; i++) {
        int up = note >= (float)n ? n + i : n - i, down = note >= (float)n ? n - i : n + i;
        if (in_scale(mask, key, up))
            return up;
        if (in_scale(mask, key, down))
            return down;
    }
    return n;
}

static int walk(uint32_t mask, int key, int note, int steps)
{
    int dir = steps < 0 ? -1 : 1, guard = 200;
    for (steps = abs(steps); steps > 0 && guard > 0; guard--) {
        note += dir;
        steps -= in_scale(mask, key, note);
    }
    return note;
}

/* a height from 0 to 1 as a note of the scale, `octaves` high, from the key's note below middle C on */
static float step_pitch(const wall_t *w, float height, int octaves)
{
    return (float)(walk(w->mask, w->key, 48 + w->key, (int)(height * (float)(octaves * w->notes_up) + 0.5f)) - 60) / 12.0f;
}

/* ---------------------------------------------------------------- formulas */

static inline float finite_or_0(float x) { return x > -1e6f && x < 1e6f ? x : 0.0f; }

static void run_code(const wall_t *w, wmod_t *m, const wall_air_t *air)
{
    float st[24], *r = m->s.code.r;
    int i, n = 0, ph = 0;
#define TOP st[n - 1]
#define BIN(sum) { float b = st[n - 1], a = st[n - 2]; n--; st[n - 1] = (float)(sum); break; }
    for (i = 0; i < m->ncode; i++) {
        const wcode_t *c = &m->code[i];
        if (n > 20 || (n < 1 && c->op >= WC_STORE) || (n < 2 && c->op >= WC_ADD) || (n < 3 && c->op >= WC_PICK))
            return;
        switch (c->op) {
        case WC_NUMBER: st[n++] = c->x; break;
        case WC_IN: st[n++] = m->in[clampi((int)c->x, 0, 3)]; break;
        case WC_KNOB: st[n++] = m->kn[clampi((int)c->x, 0, 3)]; break;
        case WC_LOAD: st[n++] = r[clampi((int)c->x, 0, CODE_REGS - 1)]; break;
        case WC_TIME: st[n++] = (float)fmod(m->s.code.t, 65536.0); break;
        case WC_BEAT: st[n++] = (float)fmod(air->music * 0.25, 65536.0); break;
        case WC_NOISE: st[n++] = rnd(m) * 2.0f - 1.0f; break;
        case WC_STORE: r[clampi((int)c->x, 0, CODE_REGS - 1)] = finite_or_0(st[--n]); break;
        case WC_NEG: TOP = -TOP; break;
        case WC_NOT: TOP = TOP > 0.0f ? 0.0f : 1.0f; break;
        case WC_SIN: TOP = sinf(TOP); break;
        case WC_COS: TOP = cosf(TOP); break;
        case WC_TANH: TOP = tanhf(TOP); break;
        case WC_ABS: TOP = fabsf(TOP); break;
        case WC_FLOOR: TOP = floorf(TOP); break;
        case WC_SQRT: TOP = sqrtf(fabsf(TOP)); break;
        case WC_EXP2: TOP = exp2f(clampf(TOP, -40.0f, 40.0f)); break;
        case WC_HZ: TOP = 261.62557f * exp2f(clampf(TOP, -10.0f, 6.0f)); break;
        case WC_PHASE: {                /* a counter from 0 to 1, so many times a second */
            double *p = &m->s.code.ph[ph++ & 3];
            *p += clampf(finite_or_0(TOP), -20000.0f, 20000.0f) / SRATE;
            *p -= floor(*p);
            TOP = (float)*p;
            break;
        }
        case WC_ADD: BIN(a + b)
        case WC_SUB: BIN(a - b)
        case WC_MUL: BIN(a * b)
        case WC_DIV: BIN(b != 0.0f ? a / b : 0.0f)
        case WC_MOD: BIN(b != 0.0f ? a - b * floorf(a / b) : 0.0f)
        case WC_POW: BIN(powf(fabsf(a), b))
        case WC_MIN: BIN(a < b ? a : b)
        case WC_MAX: BIN(a > b ? a : b)
        case WC_LESS: BIN(a < b)
        case WC_MORE: BIN(a > b)
        case WC_AND: BIN(a > 0.0f && b > 0.0f)
        case WC_OR: BIN(a > 0.0f || b > 0.0f)
        case WC_PICK: n -= 2; st[n - 1] = st[n - 1] > 0.0f ? st[n] : st[n + 1]; break;
        default: return;
        }
    }
#undef TOP
#undef BIN
    m->s.code.t += 1.0 / SRATE;
    for (i = 0; i < 3; i++)             /* the first three are the outputs */
        m->out[i] = clampf(r[i], -10.0f, 10.0f);
    (void)w;
}

/* ----------------------------------------------------------------- modules */

static inline void run_wave(wmod_t *m)
{
    /* knobs: Tune Fine Width Fat; in: Pitch Bend Bell Width Sync; out: Sine Saw Square */
    float p = m->in[0] + m->in[1] + (roundf(m->k[0] * 48.0f) - 24.0f) / 12.0f + (m->kn[1] - 0.5f) / 6.0f;
    float dt = clampf(hz(m, 0, p) / SRATE, 0.0f, 0.45f), pw = clampf(0.5f + (m->kn[2] - 0.5f) * 0.94f + m->in[3] * 0.47f, 0.03f, 0.97f);
    float bell = m->in[2] * 0.5f, turn = bell - m->s.wave.bell, sine = 0.0f, saw = 0.0f, square = 0.0f, fat = m->kn[3];
    int i, n = fat > 0.01f ? 3 : 1;
    if (PLUGGED(4) && m->in[4] > 0.0f && m->s.wave.last <= 0.0f)
        m->s.wave.ph[0] = m->s.wave.ph[1] = m->s.wave.ph[2] = 0.0;
    m->s.wave.last = m->in[4];
    m->s.wave.bell = bell;
    for (i = 0; i < n; i++) {
        float apart = i == 0 ? 1.0f : i == 1 ? 1.0f + 0.022f * fat : 1.0f - 0.0215f * fat, d = dt * apart, q, dd, g = i ? fat : 1.0f, back;
        double ph = m->s.wave.ph[i] + d;
        ph -= floor(ph);
        m->s.wave.ph[i] = ph;
        ph += bell;
        q = (float)(ph - floor(ph));
        dd = clampf(fabsf(d + turn), 1e-6f, 0.45f);
        sine += fsin(q) * g;
        saw += (2.0f * q - 1.0f - blep(q, dd)) * g;
        back = q - pw + 1.0f;
        back -= floorf(back);
        square += ((q < pw ? 1.0f : -1.0f) + blep(q, dd) - blep(back, dd) + 1.0f - 2.0f * pw) * g;
    }
    if (n > 1) {
        float g = 1.0f / (1.0f + 1.1f * fat);
        sine *= g;
        saw *= g;
        square *= g;
    }
    m->out[0] = sine;
    m->out[1] = saw;
    m->out[2] = square;
}

static inline void run_noise(wmod_t *m)
{
    /* knob: Crackle; out: White Soft Crackle */
    float x = rnd(m) * 2.0f - 1.0f, *p = m->s.noise.p;
    p[0] = 0.99765f * p[0] + x * 0.0990460f;
    p[1] = 0.96300f * p[1] + x * 0.2965164f;
    p[2] = 0.57000f * p[2] + x * 1.0526913f;
    m->out[0] = x;
    m->out[1] = (p[0] + p[1] + p[2] + x * 0.1848f) * 0.2f;
    if (rnd(m) < MEMO(0, m->kn[0], 0.6f * powf(1500.0f, m->kn[0]) / SRATE))
        m->s.noise.pop = (rnd(m) < 0.5f ? -1.0f : 1.0f) * (0.3f + 0.7f * rnd(m));
    m->out[2] = m->s.noise.pop;
    m->s.noise.pop = flush(m->s.noise.pop * 0.9f);
}

static inline float svf(float *s, float x, float g, float k, float *band)
{
    float a1 = 1.0f / (1.0f + g * (g + k)), v3 = x - s[1], v1 = a1 * (s[0] + g * v3), v2 = s[1] + g * v1;
    s[0] = flush(2.0f * v1 - s[0]);
    s[1] = flush(2.0f * v2 - s[1]);
    *band = v1;
    return v2;
}

static inline void run_filter(wmod_t *m)
{
    /* knobs: Cutoff Reso Drive; in: In Cutoff Reso; out: Low Band High */
    float oct = clampf(m->kn[0] * 9.0f + m->in[1], -1.5f, 8.9f), res = clampf(m->kn[1] + m->in[2], 0.0f, 1.0f), drive = m->kn[2];
    float g = MEMO(0, oct, tanf((float)PI * 40.0f * exp2f(oct) / SRATE)), k = 2.0f - 2.02f * res * (2.0f - res), x = m->in[0], low, band;
    if (drive > 0.005f)
        x = tanh_r(x * (1.0f + 7.0f * drive * drive)) * (1.0f + 0.6f * (1.0f - drive)) * 0.9f;
    low = svf(m->s.filter.a, x, g, k, &band);
    m->s.filter.a[0] = 1.6f * tanh_r(m->s.filter.a[0] * 0.625f);    /* this keeps it from howling ever louder */
    m->out[0] = low;
    m->out[1] = band;
    m->out[2] = x - k * band - low;
}

static inline void run_fold(wmod_t *m)
{
    /* knobs: Fold Tilt; in: In Fold; out: Out. A sine folds the wave; the mean between two samples keeps it clean */
    float f = clampf(m->kn[0] + m->in[1], 0.0f, 1.0f), u = (m->in[0] * (1.0f + 9.0f * f * f) + (m->kn[1] - 0.5f) * 1.8f) * 1.5707963f, d = u - m->s.fold.u;
    float y = fabsf(d) > 2e-3f ? (cosf(m->s.fold.u) - cosf(u)) / d : sinf(u - 0.5f * d);
    m->s.fold.u = u;
    m->s.fold.dc += (y - m->s.fold.dc) * 0.0007f;       /* a tilted wave leans; stand it up again */
    m->out[0] = y - m->s.fold.dc;
}

#define STRING_MASK 8191
static inline void run_string(wmod_t *m)
{
    /* knobs: Ring Bright Tune; in: In Pitch; out: Out. A delay as long as one wave, going round */
    float *b = m->buf, f = clampf(hz(m, 0, m->in[1] + (roundf(m->k[2] * 24.0f) - 12.0f) / 12.0f), 12.0f, 7000.0f), y, x, d, t;
    float damp = 0.62f - 0.6f * m->kn[1], len = SRATE / f - damp / (1.0f - damp) - 1.0f, c0, c1, c2, c3;
    float keep;
    int i, w = m->s.string.w;
    if (!b)
        return;
    if (m->mx[1] != m->kn[0] || m->mx[2] != f) {
        m->mx[1] = m->kn[0];
        m->mx[2] = f;
        m->my[1] = expf(-6.9f / (f * 0.12f * powf(100.0f, m->kn[0])));
    }
    keep = m->my[1];
    len = clampf(len, 2.0f, (float)STRING_MASK - 8.0f);
    i = (int)len;
    d = len - (float)i + 1.0f;                          /* between the second and the third of four points */
    c0 = -(d - 1.0f) * (d - 2.0f) * (d - 3.0f) * (1.0f / 6.0f);
    c1 = d * (d - 2.0f) * (d - 3.0f) * 0.5f;
    c2 = -d * (d - 1.0f) * (d - 3.0f) * 0.5f;
    c3 = d * (d - 1.0f) * (d - 2.0f) * (1.0f / 6.0f);
    y = b[(w - i + 1) & STRING_MASK] * c0 + b[(w - i) & STRING_MASK] * c1 + b[(w - i - 1) & STRING_MASK] * c2 + b[(w - i - 2) & STRING_MASK] * c3;
    m->s.string.lp += (1.0f - damp) * (y - m->s.string.lp);
    y = m->s.string.lp * keep;
    /* whatever comes in sets it off; a gate does by the noise of a pick */
    x = m->in[0];
    m->s.string.hp += 0.02f * (x - m->s.string.hp);
    t = x - m->s.string.last;
    m->s.string.last = x;
    if (t > 0.3f)
        m->s.string.burst = (int)(SRATE / f);
    x = (x - m->s.string.hp) * 0.25f;
    if (m->s.string.burst > 0) {
        m->s.string.burst--;
        m->s.string.n += (0.15f + 0.85f * m->kn[1]) * (rnd(m) * 2.0f - 1.0f - m->s.string.n);
        x += m->s.string.n * 0.8f;
    }
    b[w & STRING_MASK] = flush(clampf(y + x, -4.0f, 4.0f));
    m->s.string.w = (w + 1) & STRING_MASK;
    m->out[0] = y * 1.25f;
}

static void run_mouth(wmod_t *m)
{
    /* knobs: Vowel Size; in: In Vowel; out: Out. Three narrow filters where a mouth has them */
    static const float AT[5][3] = {{730, 1090, 2440}, {530, 1840, 2480}, {300, 2290, 3010}, {450, 800, 2410}, {325, 700, 2530}};
    static const float LOUD[5][3] = {{1.0f, 0.6f, 0.25f}, {1.0f, 0.5f, 0.3f}, {1.0f, 0.35f, 0.3f}, {1.0f, 0.4f, 0.1f}, {1.0f, 0.25f, 0.06f}};
    float y = 0.0f, band;
    int i;
    if (m->s.mouth.wait-- <= 0) {
        float v = clampf(m->kn[0] + m->in[1], 0.0f, 1.0f) * 4.0f, size = exp2f((0.5f - m->kn[1]) * 1.4f), u;
        int a = clampi((int)v, 0, 3);
        m->s.mouth.wait = 15;
        u = v - (float)a;
        for (i = 0; i < 3; i++) {
            m->s.mouth.g[i][0] = tanf((float)PI * clampf((AT[a][i] + (AT[a + 1][i] - AT[a][i]) * u) * size, 60.0f, 9000.0f) / SRATE);
            m->s.mouth.gain[i] = LOUD[a][i] + (LOUD[a + 1][i] - LOUD[a][i]) * u;
        }
    }
    for (i = 0; i < 3; i++) {
        svf(m->s.mouth.a[i], m->in[0], m->s.mouth.g[i][0], 0.11f, &band);
        y += band * 0.11f * m->s.mouth.gain[i];
    }
    m->out[0] = y * 3.4f;
}

static inline void run_envelope(wmod_t *m)
{
    /* knobs: Attack Decay Sustain Release; in: Gate Hit; out: Out Turned */
    float x = m->s.env.x;
    const int gate = m->in[0] > (m->s.env.on ? 0.35f : 0.5f);
    if (gate && !m->s.env.on) {
        m->s.env.stage = ST_ATTACK;
        m->s.env.once = 0;
    } else if (!gate && m->s.env.on && !m->s.env.once) {
        m->s.env.stage = ST_RELEASE;
    }
    m->s.env.on = (uint8_t)gate;
    if (edge(m->in[1], &m->s.env.hit)) {                /* up and down once, however short the hit */
        m->s.env.stage = ST_ATTACK;
        m->s.env.once = !gate;
    }
    switch (m->s.env.stage) {
    case ST_ATTACK:
        x += (1.3f - x) * MEMO(0, m->k[0], stick((float)synth_knob_time(m->k[0], 0.002, 3.0) / 1.47f));
        if (x >= 1.0f) {
            x = 1.0f;
            m->s.env.stage = ST_DECAY;
        }
        break;
    case ST_DECAY: x += ((m->s.env.once ? 0.0f : m->kn[2]) - x) * MEMO(1, m->k[1], stick((float)synth_knob_time(m->k[1], 0.02, 5.0) / 4.5f)); break;
    case ST_RELEASE: x -= x * MEMO(2, m->k[3], stick((float)synth_knob_time(m->k[3], 0.02, 6.0) / 4.5f)); break;
    default: break;
    }
    x = flush(x);
    m->s.env.x = x;
    m->out[0] = x;
    m->out[1] = 1.0f - x;
    m->show[0] = x;
    m->show[1] = (float)m->s.env.stage;
}

/* in sixteenths: eight bars down to a sixteenth */
static const float TIDES[8] = {128.0f, 64.0f, 32.0f, 16.0f, 8.0f, 4.0f, 2.0f, 1.0f};
static inline void run_tide(wmod_t *m, const wall_air_t *air)
{
    /* knobs: Speed, In time; in: Speed Again; out: Sine Ramp Square */
    double ph = m->s.tide.ph;
    if (m->k[1] > 0.5f) {
        double len = TIDES[choice(m->k[0], 8)];
        ph = air->playing ? air->music / len : ph + 1.0 / (len * air->sixteenth);
    } else {
        ph += MEMO(0, m->kn[0] * 10.0f + m->in[0], 0.02f * exp2f(clampf(m->kn[0] * 10.0f + m->in[0], -8.0f, 15.0f)) / SRATE);
        if (edge(m->in[1], &m->s.tide.again))
            ph = 0.0;
    }
    ph -= floor(ph);
    m->s.tide.ph = ph;
    m->out[0] = fsin(ph);
    m->out[1] = (float)(2.0 * ph - 1.0);
    m->out[2] = ph < 0.5 ? 1.0f : -1.0f;
    m->show[0] = (float)ph;
}

static inline void run_dice(wmod_t *m)
{
    /* knobs: Range Repeat Chance; in: Next In; out: Value Smooth Coin */
    float range = m->k[0];
    m->s.dice.since++;
    if (edge(m->in[0], &m->s.dice.on)) {
        float fresh = PLUGGED(1) ? m->in[1] : rnd(m) * 2.0f - 1.0f;
        int at = m->s.dice.at = (m->s.dice.at + 1) & 7;
        if (rnd(m) >= m->k[1] * 1.02f)
            m->s.dice.mem[at] = fresh;
        m->s.dice.val = m->s.dice.mem[at] * (PLUGGED(1) ? 1.0f : range);
        m->s.dice.step = (m->s.dice.val - m->s.dice.smooth) / (float)(m->s.dice.since < SRATE * 4 ? m->s.dice.since : SRATE / 4);
        m->s.dice.since = 0;
        m->s.dice.coin = rnd(m) < m->k[2];
    }
    if (fabsf(m->s.dice.val - m->s.dice.smooth) > fabsf(m->s.dice.step))
        m->s.dice.smooth += m->s.dice.step;
    else
        m->s.dice.smooth = m->s.dice.val;
    m->out[0] = m->s.dice.val;
    m->out[1] = m->s.dice.smooth;
    m->out[2] = m->s.dice.on && m->s.dice.coin ? 1.0f : 0.0f;
    m->show[0] = (float)m->s.dice.at;
    m->show[1] = m->s.dice.val;
}

static inline void run_scale(const wall_t *w, wmod_t *m)
{
    /* knob: Shift; in: In; out: Out New */
    float note = m->in[0] * 12.0f + 60.0f;
    int shift = (int)roundf(m->k[0] * 14.0f) - 7;
    if (!m->s.scale.first || fabsf(note - (float)m->s.scale.note) > 0.55f || !in_scale(w->mask, w->key, m->s.scale.note)) {
        int n = nearest(w->mask, w->key, clampf(note, -60.0f, 180.0f));
        /* clearly nearer than the one it is on, or it would flutter between two */
        if (!m->s.scale.first || !in_scale(w->mask, w->key, m->s.scale.note) || fabsf(note - (float)n) + 0.12f < fabsf(note - (float)m->s.scale.note)) {
            m->s.scale.new_at = SRATE / 100;
            m->s.scale.note = n;
            m->s.scale.first = 1;
        }
    }
    m->out[0] = (float)((shift ? walk(w->mask, w->key, m->s.scale.note, shift) : m->s.scale.note) - 60) / 12.0f;
    m->show[0] = m->out[0] * 12.0f + 60.0f;
    m->out[1] = m->s.scale.new_at > 0 ? 1.0f : 0.0f;
    if (m->s.scale.new_at > 0)
        m->s.scale.new_at--;
}

static void run_chord(const wall_t *w, wmod_t *m)
{
    /* knobs: Turn Open; in: Pitch; out: One Three Five Seven */
    float note = m->in[0] * 12.0f + 60.0f;
    int i, n, turn = choice(m->k[0], 4), open = m->k[1] > 0.5f;
    if (note == m->mx[0] && m->k[0] == m->mx[1] && m->k[1] == m->mx[2] && (float)w->chords == m->mx[3] && (float)w->key == m->mx[4])
        return;
    m->mx[0] = note; m->mx[1] = m->k[0]; m->mx[2] = m->k[1]; m->mx[3] = (float)w->chords; m->mx[4] = (float)w->key;
    n = nearest(w->chords, w->key, clampf(note, -60.0f, 180.0f));
    m->show[0] = (float)n;
    for (i = 0; i < 4; i++) {
        int up = walk(w->chords, w->key, n, 2 * i) + (i < turn ? 12 : 0) + (open && i == 1 ? 12 : 0);
        m->out[i] = (float)(up - 60) / 12.0f;
    }
}

/* in sixteenths; before them, times too short to be heard as an echo */
static const float ECHOES[8] = {0.5f, 1.0f, 4.0f / 3.0f, 2.0f, 3.0f, 4.0f, 6.0f, 8.0f};
#define ECHO_MASK 262143
static inline void run_echo(wmod_t *m, const wall_air_t *air)
{
    /* knobs: Time Again Mix; in: In Time; out: Out Echo */
    float *b = m->buf, v = m->k[0], want, pos, y, mix = m->kn[2], fb = m->kn[1] * 1.04f;
    int w = m->s.echo.w, i;
    if (!b)
        return;
    want = v < 0.35f ? MEMO(0, v, 0.001f * powf(60.0f, v / 0.35f) * SRATE) : ECHOES[choice((v - 0.35f) / 0.65f, 8)] * (float)air->sixteenth;
    want = clampf(want * clampf(1.0f + 0.5f * m->in[1], 0.02f, 2.0f), 8.0f, (float)ECHO_MASK - 8.0f);
    m->s.echo.dly = m->s.echo.dly <= 0.0f ? want : m->s.echo.dly + (want - m->s.echo.dly) * (v < 0.35f ? 0.002f : 0.0004f);
    i = (int)m->s.echo.dly;
    pos = m->s.echo.dly - (float)i;
    y = b[(w - i) & ECHO_MASK] * (1.0f - pos) + b[(w - i - 1) & ECHO_MASK] * pos;
    m->s.echo.lp += 0.55f * (y - m->s.echo.lp);
    b[w] = flush(sat(m->in[0] + m->s.echo.lp * fb));
    m->s.echo.w = (w + 1) & ECHO_MASK;
    m->out[1] = y;
    m->out[0] = m->in[0] * (mix < 0.5f ? 1.0f : 2.0f - 2.0f * mix) + y * (mix > 0.5f ? 1.0f : 2.0f * mix);
}

#define ROOM_LINE 4096
static void run_room(wmod_t *m)
{
    /* knobs: Size Bright Mix; in: In; out: Left Right. Eight delays that feed each other */
    static const float LEN[8] = {1117, 1277, 1423, 1579, 1733, 1877, 2039, 2203};
    float *b = m->buf, y[8], sum = 0.0f, l = 0.0f, r = 0.0f, x = m->in[0], mix = m->kn[2], dry, wet, soft = 0.12f + 0.8f * m->kn[1] * m->kn[1];
    int w = m->s.room.w, i;
    if (!b)
        return;
    if (m->mx[0] != m->kn[0] && (w & 31) == 0) {
        float scale = 0.3f + 1.52f * m->kn[0], t60 = 0.3f * powf(45.0f, m->kn[0]), g = powf(10.0f, -3.0f * 1656.0f * scale / (t60 * SRATE));
        m->mx[0] = m->kn[0];
        m->my[0] = 0.62f * powf(1.0f - g * g, 0.38f);       /* the longer it rings, the more piles up: take less in */
        for (i = 0; i < 8; i++) {
            m->s.room.g[i] = powf(10.0f, -3.0f * LEN[i] * scale / (t60 * SRATE));
            m->s.room.len[i] = LEN[i] * scale;
        }
    }
    for (i = 0; i < 2; i++) {                           /* two small ones first, to blur what comes in */
        float *a = b + 8 * ROOM_LINE + i * 1024, d = a[(w - (i ? 556 : 225)) & 1023], v = x - 0.6f * d;
        a[w & 1023] = flush(v);
        x = d + 0.6f * v;
    }
    for (i = 0; i < 8; i++) {
        float *line = b + i * ROOM_LINE, at = m->s.room.len[i], f;
        int a = (int)at;
        f = at - (float)a;
        y[i] = line[(w - a) & (ROOM_LINE - 1)] * (1.0f - f) + line[(w - a - 1) & (ROOM_LINE - 1)] * f;
        m->s.room.lp[i] += soft * (y[i] * m->s.room.g[i] - m->s.room.lp[i]);
        y[i] = m->s.room.lp[i];
        sum += y[i];
    }
    sum *= 0.25f;
    for (i = 0; i < 8; i++) {
        b[i * ROOM_LINE + (w & (ROOM_LINE - 1))] = flush(clampf(y[i] - sum + (i & 2 ? -x : x) * m->my[0], -8.0f, 8.0f));
        if (i & 1)
            r += y[i];
        else
            l += y[i];
    }
    m->s.room.w = (w + 1) & (ROOM_LINE - 1);
    dry = mix < 0.5f ? 1.0f : 2.0f - 2.0f * mix;
    wet = (mix > 0.5f ? 1.0f : 2.0f * mix) * 0.85f;
    m->out[0] = m->in[0] * dry + l * wet;
    m->out[1] = m->in[0] * dry + r * wet;
}

#define WIDE_MASK 4095
static inline void run_wide(wmod_t *m)
{
    /* knobs: Speed Depth Mix; in: In; out: Left Right. Two copies, always a little late, never the same */
    float *b = m->buf, deep = (0.0004f + 0.005f * m->kn[1]) * SRATE, mid = 0.012f * SRATE, mix = m->kn[2] * 0.5f;
    int w = m->s.wide.w, i;
    if (!b)
        return;
    m->s.wide.ph += MEMO(0, m->kn[0], 0.08f * powf(60.0f, m->kn[0]) / SRATE);
    m->s.wide.ph -= floor(m->s.wide.ph);
    b[w] = m->in[0];
    for (i = 0; i < 2; i++) {
        float at = mid + deep * fsin(m->s.wide.ph + 0.25 * i), f;
        int a = (int)at;
        f = at - (float)a;
        m->out[i] = m->in[0] * (1.0f - mix) + (b[(w - a) & WIDE_MASK] * (1.0f - f) + b[(w - a - 1) & WIDE_MASK] * f) * mix * 1.6f;
    }
    m->s.wide.w = (w + 1) & WIDE_MASK;
}

#define GRAIN_MASK 131071
static void run_grains(wmod_t *m)
{
    /* knobs: Size Crowd Pitch Scatter; in: In Freeze Pitch; out: Left Right */
    float *b = m->buf, l = 0.0f, r = 0.0f;
    int i, w = m->s.grains.w;
    if (!b)
        return;
    if (m->in[1] < 0.5f) {
        b[w] = m->in[0];
        m->s.grains.w = (w + 1) & GRAIN_MASK;
    }
    if (--m->s.grains.wait <= 0.0f) {
        float crowd = 2.0f * powf(40.0f, m->k[1]), len = 0.012f * powf(40.0f, m->k[0]) * SRATE, rate, back, pan = (rnd(m) - 0.5f) * m->k[3];
        m->s.grains.wait = SRATE / crowd * (1.0f + (rnd(m) - 0.5f) * 1.2f * m->k[3]);
        rate = exp2f(clampf((roundf(m->k[2] * 24.0f) - 12.0f) / 12.0f + m->in[2], -3.0f, 3.0f));
        /* (it must not overtake what is being written) */
        back = (m->in[1] >= 0.5f ? len * rate : rate > 1.0f ? len * (rate - 1.0f) : 0.0f) + 64.0f + rnd(m) * m->k[3] * m->k[3] * 1.8f * SRATE;
        for (i = 0; i < GRAINS && m->s.grains.g[i].on; i++)
            ;
        if (i < GRAINS) {
            m->s.grains.g[i].on = 1;
            m->s.grains.g[i].pos = (double)w - clampf(back, 64.0f, (float)GRAIN_MASK - len * (rate > 1.0f ? rate : 1.0f) - 64.0f);
            m->s.grains.g[i].rate = rate;
            m->s.grains.g[i].age = 0.0f;
            m->s.grains.g[i].len = len;
            m->s.grains.g[i].l = 0.7f - pan;
            m->s.grains.g[i].r = 0.7f + pan;
        }
        /* many at a time are louder than a few */
        m->my[5] = 1.0f / sqrtf(fmaxf(1.0f, crowd * len / SRATE));
    }
    for (i = 0; i < GRAINS; i++) {
        float u, win, x, f;
        int a;
        if (!m->s.grains.g[i].on)
            continue;
        u = m->s.grains.g[i].age / m->s.grains.g[i].len;
        win = 4.0f * u * (1.0f - u);
        win *= win;
        a = (int)floor(m->s.grains.g[i].pos);
        f = (float)(m->s.grains.g[i].pos - a);
        x = (b[a & GRAIN_MASK] * (1.0f - f) + b[(a + 1) & GRAIN_MASK] * f) * win;
        l += x * m->s.grains.g[i].l;
        r += x * m->s.grains.g[i].r;
        m->s.grains.g[i].pos += m->s.grains.g[i].rate;
        m->s.grains.g[i].age += 1.0f;
        m->s.grains.g[i].on = m->s.grains.g[i].age < m->s.grains.g[i].len;
    }
    m->my[6] += 0.001f * (m->my[5] - m->my[6]);
    m->out[0] = l * m->my[6] * 1.9f;
    m->out[1] = r * m->my[6] * 1.9f;
}

static void run_scope(wmod_t *m)
{
    /* knob: Time; in: One Two. For every column of the picture the lowest and the highest of each */
    float *b = m->buf;
    int col = m->s.scope.col, j;
    if (!b)
        return;
    if (m->s.scope.wait > 0) {                          /* wait until the wave comes up through the middle */
        int go = (m->in[0] > 0.0f && m->s.scope.last <= 0.0f) || --m->s.scope.wait == 0;
        m->s.scope.last = m->in[0];
        if (!go)
            return;
        m->s.scope.wait = 0;
        col = m->s.scope.col = m->s.scope.count = 0;
    }
    if (m->s.scope.count == 0) {
        m->s.scope.every = clampi((int)(0.004f * powf(1500.0f, m->k[0]) * SRATE / COLUMNS), 1, SRATE);
        for (j = 0; j < 2; j++) {
            b[4 * col + 2 * j] = m->in[j];
            b[4 * col + 2 * j + 1] = m->in[j];
        }
    }
    for (j = 0; j < 2; j++) {
        b[4 * col + 2 * j] = fminf(b[4 * col + 2 * j], m->in[j]);
        b[4 * col + 2 * j + 1] = fmaxf(b[4 * col + 2 * j + 1], m->in[j]);
    }
    if (++m->s.scope.count >= m->s.scope.every) {
        m->s.scope.count = 0;
        if (++m->s.scope.col >= COLUMNS) {
            memcpy(b + 4 * COLUMNS, b, 4 * COLUMNS * sizeof(float));
            m->s.scope.col = 0;
            m->s.scope.last = 1.0f;
            m->s.scope.wait = m->s.scope.every < 200 ? SRATE / 12 : 0;
        }
    }
    m->show[0] = (float)m->s.scope.col;
    m->show[1] = (float)m->s.scope.every;
}

static inline void run_notes(const wall_t *w, wmod_t *m)
{
    /* knobs: From Takes Glide; out: Pitch Gate Touch Hit */
    const player_t *p = &w->who[choice(m->k[0], WALL_PLAYERS)];
    int takes = choice(m->k[1], 5), gate = p->n > 0, i, j, note;
    float want = m->s.notes.pitch;
    if (m->s.notes.seen != p->hits) {
        m->s.notes.seen = p->hits;
        m->s.notes.left = SRATE / 100;
    }
    if (takes == 0) {
        if (p->hits)
            want = ((gate ? (float)p->note[p->n - 1] : p->last) - 60.0f) / 12.0f;
    } else if (gate) {                  /* lowest, highest, or the second or third from below */
        int order = takes == 1 ? 0 : takes == 2 ? p->n - 1 : takes - 2;
        gate = order < p->n;
        for (i = 0; gate && i < p->n; i++) {
            int below = 0;
            note = p->note[i];
            for (j = 0; j < p->n; j++)
                below += p->note[j] < note || (p->note[j] == note && j < i);
            if (below == order)
                want = (float)(note - 60) / 12.0f;
        }
    }
    m->s.notes.pitch = want;
    if (!m->s.notes.fresh || m->k[2] < 0.01f)
        m->out[0] = want;
    else
        m->out[0] += (want - m->out[0]) * MEMO(0, m->k[2], stick((float)synth_knob_time(m->k[2], 0.01, 1.5) / 3.0f));
    m->s.notes.fresh = p->hits > 0;
    m->show[0] = p->hits > 0 ? want * 12.0f + 60.0f : -1.0f;
    m->out[1] = gate ? 1.0f : 0.0f;
    m->out[2] = p->touch;
    m->out[3] = m->s.notes.left > 0 && gate ? 1.0f : 0.0f;
    if (m->s.notes.left > 0)
        m->s.notes.left--;
}

static inline void run_clock(const wall_t *w, wmod_t *m, const wall_air_t *air)
{
    /* knob: Runs; out: Bar Beat Eighth Sixteenth */
    int64_t k = air->playing ? w->k : w->k2;
    double t = air->playing ? w->t : w->t2, dur = air->playing ? w->dur : air->sixteenth;
    if (k < 0 || (!air->playing && m->k[0] < 0.5f)) {
        m->out[0] = m->out[1] = m->out[2] = m->out[3] = 0.0f;
        m->show[0] = -1.0f;
        return;
    }
    m->out[0] = (k & 15) < 8 ? 1.0f : 0.0f;
    m->out[1] = (k & 3) < 2 ? 1.0f : 0.0f;
    m->out[2] = (k & 1) == 0 ? 1.0f : 0.0f;
    m->out[3] = t < dur * 0.5 ? 1.0f : 0.0f;
    m->show[0] = (float)(k & 15);
}

/* counters: what STEPS, RHYTHM, DIVIDE and SWITCH have in common. Start takes them back to
 * before the first, so that the next Next (or one at this very moment) is the first. */
static inline int count_on(wmod_t *m, float next, float start, int of)
{
    int again = edge(start, &m->s.count.start), up = edge(next, &m->s.count.next);
    if (again)                          /* (a Start that comes a hair after its Next still means this one) */
        m->s.count.at = !up && m->s.count.next && m->s.count.ago < 60 ? 0 : -1;
    if (up)
        m->s.count.at = (m->s.count.at + 1) % (of > 0 ? of : 1);
    m->s.count.ago = up ? 0 : m->s.count.ago + (m->s.count.ago < 1000);
    return up;
}

static void run(const wall_t *w, wmod_t *m, const wall_air_t *air, int i)
{
    int j;
    switch (m->kind) {
    case WM_OUT: {
        /* knob: Level; in: Left Right */
        float l = m->in[0], r = PLUGGED(1) ? m->in[1] : l, g = m->kn[0] * m->kn[0] * 0.5f, x[2];
        if (!PLUGGED(0))
            l = r;
        x[0] = l;
        x[1] = r;
        for (j = 0; j < 2; j++) {       /* nothing that stands still, and nothing that hurts */
            float y = x[j] - m->s.out.dcx[j] + 0.9985f * m->s.out.dcy[j];
            m->s.out.dcx[j] = x[j];
            m->s.out.dcy[j] = y = flush(clampf(y, -50.0f, 50.0f));
            y *= g;
            m->out[j] = fabsf(y) < 0.5f ? y : (y > 0.0f ? 0.5f + 0.4f * tanh_r((y - 0.5f) * 2.5f) : -0.5f - 0.4f * tanh_r((-y - 0.5f) * 2.5f));
        }
        break;
    }
    case WM_NOTES: run_notes(w, m); break;
    case WM_CLOCK: run_clock(w, m, air); break;
    case WM_HITS:                       /* out: the eight pads, and any of them */
        for (j = 0; j <= DRUMS; j++) {
            m->out[j] = m->s.hits.left[j] > 0 ? m->s.hits.v[j] : 0.0f;
            if (m->s.hits.left[j] > 0)
                m->s.hits.left[j]--;
        }
        break;
    case WM_STEPS: {                    /* knobs: Length Range; in: Next Start; out: Pitch Gate */
        int at;
        count_on(m, m->in[0], m->in[1], 1 + choice(m->k[0], 8));
        at = m->s.count.at < 0 ? 0 : m->s.count.at;
        if (m->mx[0] != m->d[at] || m->mx[1] != m->k[1] || m->mx[2] != (float)w->key || m->mx[3] != (float)w->mask) {
            m->mx[0] = m->d[at]; m->mx[1] = m->k[1]; m->mx[2] = (float)w->key; m->mx[3] = (float)w->mask;
            m->out[0] = step_pitch(w, clampf(m->d[at], 0.0f, 1.0f), 1 + choice(m->k[1], 3));
        }
        m->out[1] = m->s.count.next && m->s.count.at >= 0 && m->d[8 + at] > 0.5f ? 1.0f : 0.0f;
        m->show[0] = (float)m->s.count.at;
        break;
    }
    case WM_RHYTHM: {                   /* knobs: Hits Of Turn; in: Next Start; out: Hit Rest */
        int of = 1 + choice(m->k[1], 16), hits = (int)roundf(m->k[0] * 16.0f), at, on;
        hits = hits < of ? hits : of;
        count_on(m, m->in[0], m->in[1], of);
        at = ((m->s.count.at < 0 ? 0 : m->s.count.at) + choice(m->k[2], 16)) % of;
        on = (at * hits) % of < hits;
        m->out[0] = m->s.count.next && m->s.count.at >= 0 && on ? 1.0f : 0.0f;
        m->out[1] = m->s.count.next && m->s.count.at >= 0 && !on ? 1.0f : 0.0f;
        m->show[0] = (float)m->s.count.at;
        break;
    }
    case WM_DIVIDE: {                   /* knob: Every; in: In Start; out: Second Fourth Every */
        int at;
        count_on(m, m->in[0], m->in[1], 7207200);       /* (whatever you divide it by, it comes out even) */
        at = m->s.count.at;
        m->out[0] = m->s.count.next && at >= 0 && at % 2 == 0 ? 1.0f : 0.0f;
        m->out[1] = m->s.count.next && at >= 0 && at % 4 == 0 ? 1.0f : 0.0f;
        m->out[2] = m->s.count.next && at >= 0 && at % (1 + choice(m->k[0], 16)) == 0 ? 1.0f : 0.0f;
        m->show[0] = (float)at;
        break;
    }
    case WM_WAVE: run_wave(m); break;
    case WM_NOISE: run_noise(m); break;
    case WM_DRUM: {                     /* knobs: Which Pitch; in: Hit Pitch; out: Out */
        const hit_t *h = air->drum[choice(m->k[0], DRUMS)];
        if (edge(m->in[0], &m->s.drum.on)) {
            m->s.drum.pos = 0.0;
            m->s.drum.gain = clampf(m->in[0], 0.5f, 1.0f);
        }
        m->out[0] = 0.0f;
        if (h && m->s.drum.gain > 0.0f) {
            int a = (int)m->s.drum.pos;
            if (a + 1 < h->len) {
                float f = (float)(m->s.drum.pos - a);
                m->out[0] = (h->buf[a] * (1.0f - f) + h->buf[a + 1] * f) * m->s.drum.gain * 1.6f;
                m->s.drum.pos += MEMO(0, m->in[1] + (roundf(m->k[1] * 24.0f) - 12.0f) / 12.0f, exp2f(clampf(m->in[1] + (roundf(m->k[1] * 24.0f) - 12.0f) / 12.0f, -4.0f, 4.0f)));
            } else
                m->s.drum.gain = 0.0f;
        }
        break;
    }
    case WM_SAMPLE: {                   /* knobs: Which Start Length; in: Hit Pitch Start; out: Out */
        int s = choice(m->k[0], SLOTS), len = air->sample_len[s];
        const float *d = air->sample[s];
        if (edge(m->in[0], &m->s.sample.on) && d && len > 256) {
            float from = clampf(m->k[1] + m->in[2], 0.0f, 0.98f);
            m->s.sample.pos = from * (float)len;
            m->s.sample.end = m->s.sample.pos + fmaxf(0.01f, m->k[2] * m->k[2]) * (float)len;
            if (m->s.sample.end > len - 2)
                m->s.sample.end = len - 2;
            m->s.sample.gain = 1.0f;
            m->s.sample.ramp = 0.0f;
        }
        m->out[0] = 0.0f;
        if (m->s.sample.gain > 0.0f && d && m->s.sample.pos < (double)(len - 2)) {
            int a = (int)m->s.sample.pos;
            float f = (float)(m->s.sample.pos - a);
            int ending = m->s.sample.pos >= m->s.sample.end;
            m->s.sample.ramp = clampf(m->s.sample.ramp + (ending ? -0.008f : 0.02f), 0.0f, 1.0f);
            m->out[0] = (d[a] * (1.0f - f) + d[a + 1] * f) * m->s.sample.ramp * 1.2f;
            m->s.sample.pos += MEMO(0, m->in[1], exp2f(clampf(m->in[1], -4.0f, 4.0f)));
            if (ending && m->s.sample.ramp <= 0.0f)
                m->s.sample.gain = 0.0f;
        }
        break;
    }
    case WM_LISTEN: {                   /* knobs: What Direct; out: Sound Loud Hit */
        const float *tap = air->tap[choice(m->k[0], WALL_EARS)];
        float x = tap ? tap[i] * 2.5f : 0.0f, a = fabsf(x);
        m->s.listen.fast += (a - m->s.listen.fast) * (a > m->s.listen.fast ? 0.01f : 0.00025f);
        m->s.listen.slow += (a - m->s.listen.slow) * 0.00012f;
        if (m->s.listen.left > 0)
            m->s.listen.left--;
        else if (m->s.listen.left < 0)
            m->s.listen.left++;
        else if (a > 0.08f && a > m->s.listen.slow * 3.2f + 0.05f)
            m->s.listen.left = SRATE / 100;
        m->out[0] = x;
        m->out[1] = clampf(m->s.listen.fast, 0.0f, 1.0f);
        m->show[0] = m->out[1];
        m->out[2] = m->s.listen.left > 0 ? 1.0f : 0.0f;
        if (m->s.listen.left == 1)
            m->s.listen.left = -(SRATE / 14);           /* then deaf for a moment, or one drum would count twice */
        break;
    }
    case WM_FILTER: run_filter(m); break;
    case WM_LEVEL: {                    /* knob: Level; in: In By; out: Out */
        float by = PLUGGED(1) ? (m->in[1] > 0.0f ? m->in[1] : 0.0f) : 1.0f;
        m->out[0] = m->in[0] * m->kn[0] * m->kn[0] * 1.5625f * by;
        m->show[0] = by;
        break;
    }
    case WM_FOLD: run_fold(m); break;
    case WM_TIMES: m->out[0] = m->in[0] * m->in[1]; break;
    case WM_STRING: run_string(m); break;
    case WM_MOUTH: run_mouth(m); break;
    case WM_ENVELOPE: run_envelope(m); break;
    case WM_TIDE: run_tide(m, air); break;
    case WM_FINGER: case WM_TILT:       /* what the app says; it only does so now and then, so glide there */
        for (j = 0; j < 2; j++)
            m->out[j] += (m->d[j] - m->out[j]) * 0.0015f;
        if (m->kind == WM_TILT)
            m->out[2] += (m->d[2] - m->out[2]) * 0.0015f;
        else
            m->out[2] = m->d[2];
        m->show[0] = m->out[0];
        m->show[1] = m->out[1];
        break;
    case WM_DICE: run_dice(m); break;
    case WM_SCALE: run_scale(w, m); break;
    case WM_CHORD: run_chord(w, m); break;
    case WM_SLIDE: {                    /* knobs: Up Down; in: In; out: Out */
        float d = m->in[0] - m->out[0];
        j = d < 0.0f;
        m->out[0] += d * (m->k[j] < 0.01f ? 1.0f : MEMO(j, m->k[j], stick((float)synth_knob_time(m->k[j], 0.005, 4.0) / 3.0f)));
        break;
    }
    case WM_PLUS:                       /* knobs: Times Plus; in: One Two; out: Out */
        m->out[0] = (m->in[0] + m->in[1]) * (m->kn[0] * 4.0f - 2.0f) + m->kn[1] * 2.0f - 1.0f;
        break;
    case WM_ABOVE: {                    /* knob: Line; in: In Line; out: Above Below */
        float line = m->kn[0] * 2.0f - 1.0f + m->in[1];
        m->s.simple.on = m->in[0] > line + (m->s.simple.on ? -0.01f : 0.01f);
        m->out[0] = m->s.simple.on ? 1.0f : 0.0f;
        m->out[1] = 1.0f - m->out[0];
        break;
    }
    case WM_SWITCH: {                   /* knob: Ways; in: Next One Two Three Four; out: Out */
        int at;
        count_on(m, m->in[0], 0.0f, 2 + choice(m->k[0], 3));
        at = m->s.count.at < 0 ? 0 : m->s.count.at;
        m->out[0] = m->in[1 + at];
        m->show[0] = (float)at;
        break;
    }
    case WM_ECHO: run_echo(m, air); break;
    case WM_ROOM: run_room(m); break;
    case WM_WIDE: run_wide(m); break;
    case WM_GRAINS: run_grains(m); break;
    case WM_MIX: {                      /* four knobs, four ins, one out */
        float x = 0.0f;
        for (j = 0; j < 4; j++)
            x += m->in[j] * m->kn[j] * m->kn[j] * 1.5625f;
        m->out[0] = x;
        break;
    }
    case WM_SCOPE: run_scope(m); break;
    case WM_CODE: run_code(w, m, air); break;
    default: break;
    }
}

/* ------------------------------------------------------------ what hangs there */

static int line_of(int kind)            /* how much memory a module needs beside its own */
{
    switch (kind) {
    case WM_STRING: return STRING_MASK + 1;
    case WM_ECHO: return ECHO_MASK + 1;
    case WM_ROOM: return 8 * ROOM_LINE + 2 * 1024;
    case WM_WIDE: return WIDE_MASK + 1;
    case WM_GRAINS: return GRAIN_MASK + 1;
    case WM_SCOPE: return 8 * COLUMNS;
    default: return 0;
    }
}

static void set_free(wset_t *s)
{
    int i;
    if (!s)
        return;
    for (i = 0; i < WALL_MODULES; i++) {
        free(s->m[i].buf);
        free(s->m[i].code);
    }
    free(s);
}

static void forget(wmod_t *m)           /* as if it had just been put up */
{
    int i;
    memset(&m->s, 0, sizeof m->s);
    memset(m->out, 0, sizeof m->out);
    memset(m->in, 0, sizeof m->in);
    memset(m->show, 0, sizeof m->show);
    for (i = 0; i < WMEMO; i++) {
        m->mx[i] = NAN;
        m->my[i] = 0.0f;
    }
    memcpy(m->kn, m->k, sizeof m->kn);
    memcpy(m->an, m->amt, sizeof m->an);
    m->rng = 0x9E3779B9u ^ ((uint32_t)m->id * 2654435761u);
    if (!m->rng)
        m->rng = 1;
    if (m->buf)
        memset(m->buf, 0, (size_t)m->room * sizeof(float));
    if (m->kind == WM_STEPS || m->kind == WM_RHYTHM || m->kind == WM_DIVIDE || m->kind == WM_SWITCH)
        m->s.count.at = -1;
    if (m->kind == WM_DICE) {
        m->s.dice.at = -1;
        for (i = 0; i < 8; i++)
            m->s.dice.mem[i] = rnd(m) * 2.0f - 1.0f;
    }
    if (m->kind == WM_TIDE)
        m->show[0] = 0.0f;
    if (m->kind == WM_GRAINS)
        m->my[6] = 0.5f;
}

static void visit(wset_t *s, int i, uint8_t *seen)
{
    int j;
    if (seen[i])
        return;
    seen[i] = 1;
    for (j = 0; j < WALL_IN; j++)
        if (s->m[i].from[j] >= 0)
            visit(s, s->m[i].from[j] >> 4, seen);
    s->order[s->n - 1 - --s->out] = i;  /* (s->out counts down while this runs) */
}

/* the numbers: how many modules; each: id, kind, the knobs, the data, for every input where its cable comes
 * from (module * 16 + output, or -1) and how strongly it pulls, how many steps its formula has, and those */
static wset_t *set_make(const float *f, int n)
{
    wset_t *s = calloc(1, sizeof *s);
    uint8_t seen[WALL_MODULES] = {0};
    int at = 1, i, j, count = n > 0 ? clampi((int)f[0], 0, WALL_MODULES) : 0;
    if (!s)
        return NULL;
    for (i = 0; i < count && at + WALL_NUMS <= n; i++) {
        wmod_t *m = &s->m[i];
        m->id = (int)f[at];
        m->kind = clampi((int)f[at + 1], 0, WM_KINDS - 1);
        at += 2;
        for (j = 0; j < WALL_KNOBS; j++)
            m->k[j] = clampf(f[at++], 0.0f, 1.0f);
        for (j = 0; j < WALL_DATA; j++)
            m->d[j] = clampf(f[at++], -1.0f, 1.0f);
        for (j = 0; j < WALL_IN; j++) {
            m->from[j] = (int)f[at++];
            m->amt[j] = clampf(f[at++], -10.0f, 10.0f);
        }
        m->ncode = clampi((int)f[at++], 0, CODE_LEN);
        if (m->ncode > 0 && at + 2 * m->ncode <= n) {
            m->code = calloc((size_t)m->ncode, sizeof *m->code);
            for (j = 0; m->code && j < m->ncode; j++) {
                m->code[j].op = (int)f[at + 2 * j];
                m->code[j].x = f[at + 2 * j + 1];
            }
            at += 2 * m->ncode;
        }
        if (!m->code)
            m->ncode = 0;
        m->room = line_of(m->kind);
        if (m->room)
            m->buf = calloc((size_t)m->room, sizeof(float));
        s->n++;
    }
    for (i = 0; i < s->n; i++) {
        wmod_t *m = &s->m[i];
        for (j = 0; j < WALL_IN; j++) {
            int a = m->from[j];
            if (a < 0 || (a >> 4) >= s->n || (a & 15) >= WALL_OUT) {
                m->from[j] = -1;
                m->src[j] = &nought;
            } else {
                m->src[j] = &s->m[a >> 4].out[a & 15];
                m->plugged |= 1u << j;
            }
        }
        forget(m);                      /* (also touches all of its memory: not while sound is being made) */
    }
    s->out = s->n;
    for (i = 0; i < s->n; i++)          /* whatever reaches OUT first, then the rest */
        if (s->m[i].kind == WM_OUT)
            visit(s, i, seen);
    for (i = 0; i < s->n; i++)
        visit(s, i, seen);
    s->out = -1;
    for (i = 0; i < s->n; i++)
        if (s->m[i].kind == WM_OUT && s->out < 0)
            s->out = i;
    return s;
}

/* a module that was there before goes on where it was */
static void take_over(wset_t *s, wset_t *old)
{
    int i, j;
    for (i = 0; old && i < s->n; i++) {
        wmod_t *m = &s->m[i];
        for (j = 0; j < old->n; j++) {
            wmod_t *o = &old->m[j];
            float *b = m->buf;
            int q;
            if (o->id != m->id || o->kind != m->kind)
                continue;
            m->buf = o->buf;
            o->buf = b;
            m->s = o->s;
            m->rng = o->rng;
            memcpy(m->kn, o->kn, sizeof m->kn);
            memcpy(m->out, o->out, sizeof m->out);
            memcpy(m->show, o->show, sizeof m->show);
            memcpy(m->mx, o->mx, sizeof m->mx);
            memcpy(m->my, o->my, sizeof m->my);
            for (q = 0; q < WALL_IN; q++)
                if (o->from[q] >= 0 && m->from[q] >= 0)
                    m->an[q] = o->an[q];
            break;
        }
    }
}

/* -------------------------------------------------------------- the wall */

wall_t *wall_new(void)
{
    wall_t *w = calloc(1, sizeof *w);
    w->mask = w->chords = 0xAB5;        /* major */
    w->notes_up = 7;
    w->k = w->k2 = -1;
    w->dur = 1000.0;
    return w;
}

void wall_free(wall_t *w)
{
    if (!w)
        return;
    set_free(w->now);
    set_free(w->next);
    set_free(w->old);
    free(w);
}

/* Changing what hangs there takes three steps: make it (no lock needed), hand it over (with the engine's
 * lock), and throw away what comes back (no lock). */
void *wall_make(const float *f, int n) { return set_make(f, n); }

void *wall_swap(wall_t *w, void *made)
{
    void *back = w->next;
    w->next = made;
    return back;
}

void *wall_rest(wall_t *w)              /* what the sound has let go of */
{
    void *back = w->old;
    w->old = NULL;
    return back;
}

void wall_drop(void *set) { set_free(set); }

static wmod_t *find(wset_t *s, int id)
{
    int i;
    for (i = 0; s && i < s->n; i++)
        if (s->m[i].id == id)
            return &s->m[i];
    return NULL;
}

void wall_knob(wall_t *w, int id, int knob, float v)
{
    wmod_t *a = find(w->now, id), *b = find(w->next, id);
    knob = clampi(knob, 0, WALL_KNOBS - 1);
    if (a)
        a->k[knob] = clampf(v, 0.0f, 1.0f);
    if (b)
        b->k[knob] = clampf(v, 0.0f, 1.0f);
}

void wall_data(wall_t *w, int id, int at, float v)
{
    wmod_t *a = find(w->now, id), *b = find(w->next, id);
    at = clampi(at, 0, WALL_DATA - 1);
    if (a)
        a->d[at] = clampf(v, -1.0f, 1.0f);
    if (b)
        b->d[at] = clampf(v, -1.0f, 1.0f);
}

void wall_pull(wall_t *w, int id, int in, float amount)
{
    wmod_t *a = find(w->now, id), *b = find(w->next, id);
    in = clampi(in, 0, WALL_IN - 1);
    if (a)
        a->amt[in] = clampf(amount, -10.0f, 10.0f);
    if (b)
        b->amt[in] = clampf(amount, -10.0f, 10.0f);
}

void wall_scale(wall_t *w, int key, uint32_t mask, uint32_t chords)
{
    int i;
    w->key = ((key % 12) + 12) % 12;
    w->mask = mask & 0xFFFu ? mask & 0xFFFu : 0xFFFu;
    w->chords = chords & 0xFFFu ? chords & 0xFFFu : w->mask;
    for (w->notes_up = i = 0; i < 12; i++)
        w->notes_up += (w->mask >> i) & 1u;
}

void wall_power(wall_t *w, int on) { w->on = on; }

/* everything begins again, always in the same way: for an export, and when all has to be quiet */
void wall_fresh(wall_t *w)
{
    int i;
    if (w->next && !w->old) {
        w->old = w->now;
        w->now = w->next;
        w->next = NULL;
    }
    for (i = 0; w->now && i < w->now->n; i++)
        forget(&w->now->m[i]);
    memset(w->who, 0, sizeof w->who);
    w->nev = 0;
    w->k = w->k2 = -1;
    w->t = w->t2 = 0.0;
    w->gain = w->on ? 1.0f : 0.0f;
}

static void add(wall_t *w, int off, int kind, int a, int b, float v)
{
    wev_t *e;
    if (w->nev >= WEVENTS)
        return;
    e = &w->ev[w->nev++];
    e->off = off;
    e->kind = kind;
    e->a = a;
    e->b = b;
    e->v = v;
}

/* who: WALL_KEYS, WALL_A to WALL_D, WALL_FAM; off: when, in samples from the beginning of the next block */
void wall_note(wall_t *w, int who, int off, int note, float vel) { add(w, off, vel > 0.0f ? WEV_ON : WEV_OFF, who, note, vel); }
void wall_hit(wall_t *w, int off, int pad, float vel) { add(w, off, WEV_HIT, pad, 0, vel); }
void wall_tick(wall_t *w, int off, int64_t k, double dur) { add(w, off, WEV_TICK, (int)(k & 0x3FFFFFFF), 0, (float)dur); }
void wall_start(wall_t *w) { add(w, 0, WEV_START, 0, 0, 0.0f); }
/* nobody holds a key any more; who: -1 for everybody */
void wall_let_go(wall_t *w, int who)
{
    int i;
    for (i = 0; i < WALL_PLAYERS; i++)
        if (who < 0 || who == i)
            w->who[i].n = 0;
}

static void happen(wall_t *w, const wev_t *e)
{
    int i, j;
    wset_t *s = w->now;
    switch (e->kind) {
    case WEV_ON: case WEV_OFF: {
        player_t *p = &w->who[e->a];
        for (i = j = 0; i < p->n; i++)
            if (p->note[i] != e->b)
                p->note[j++] = p->note[i];
        p->n = j;
        if (e->kind == WEV_ON) {
            if (p->n == 16) {
                memmove(p->note, p->note + 1, 15);
                p->n = 15;
            }
            p->note[p->n++] = (uint8_t)e->b;
            p->last = (float)e->b;
            p->touch = e->v;
            p->hits++;
        } else if (p->n > 0)
            p->last = (float)p->note[p->n - 1];
        break;
    }
    case WEV_HIT:
        for (i = 0; i < s->n; i++)
            if (s->m[i].kind == WM_HITS) {
                int which[2] = {clampi(e->a, 0, DRUMS - 1), DRUMS};
                for (j = 0; j < 2; j++) {
                    s->m[i].s.hits.left[which[j]] = SRATE / 80;
                    s->m[i].s.hits.v[which[j]] = 0.55f + 0.45f * clampf(e->v, 0.0f, 1.0f);
                }
            }
        break;
    case WEV_TICK:
        w->k = e->a;
        w->t = 0.0;
        w->dur = e->v;
        break;
    case WEV_START:
        for (i = 0; i < s->n; i++) {
            int kind = s->m[i].kind;
            if (kind == WM_STEPS || kind == WM_RHYTHM || kind == WM_DIVIDE || kind == WM_SWITCH) {
                s->m[i].s.count.at = -1;
                s->m[i].s.count.next = 0;
            } else if (kind == WM_DICE)
                s->m[i].s.dice.at = -1;
        }
        w->k = w->k2 = -1;
        break;
    default: break;
    }
}

/* Which parts it listens to (bits), and which of them are then not to be heard directly. */
uint32_t wall_ears(const wall_t *w, uint32_t *alone)
{
    uint32_t bits = 0;
    int i;
    *alone = 0;
    if (!w->on || !w->now)
        return 0;
    for (i = 0; i < w->now->n; i++) {
        const wmod_t *m = &w->now->m[i];
        if (m->kind == WM_LISTEN) {
            uint32_t bit = 1u << choice(m->k[0], WALL_EARS);
            bits |= bit;
            if (m->k[1] < 0.5f)
                *alone |= bit;
        }
    }
    return bits;
}

/* Is it only played by hand? Then a recording of it is moved back by the time the sound takes to be heard. */
int wall_by_hand(const wall_t *w)
{
    int i, keys = 0;
    for (i = 0; w->now && i < w->now->n; i++) {
        const wmod_t *m = &w->now->m[i];
        if (m->kind == WM_CLOCK || m->kind == WM_HITS || m->kind == WM_LISTEN || (m->kind == WM_NOTES && choice(m->k[0], WALL_PLAYERS) != WALL_KEYS))
            return 0;
        keys |= m->kind == WM_NOTES;
    }
    return keys;
}

/* One block of it. Returns 0 if there was nothing to hear. Without air it is off, and this is only
 * there so that changes still arrive. */
int wall_render(wall_t *w, const wall_air_t *air, float *left, float *right, int n)
{
    wset_t *s;
    int i, j, q, e = 0, loud = 0, changing;
    float want, step;
    if (!air)
        w->gain = 0.0f;
    if (w->next && !w->old && (!w->now || w->gain <= 0.0f)) {           /* nobody hears it: change at once */
        take_over(w->next, w->now);
        w->old = w->now;
        w->now = w->next;
        w->next = NULL;
    }
    s = w->now;
    if (w->looked && s)
        for (i = 0; i < s->n; i++)
            memset(s->m[i].peak, 0, sizeof s->m[i].peak);
    w->looked = 0;
    if (!s || !air || (!w->on && w->gain <= 0.0f)) {
        for (i = 0; s && i < w->nev; i++)               /* (keys that go up now are up when it is turned on again) */
            happen(w, &w->ev[i]);
        w->nev = 0;
        return 0;
    }
    if (air->playing)                   /* the clock that runs without PLAY begins at one when the music stops */
        w->k2 = -1;
    changing = w->next && !w->old;
    want = w->on && !changing ? 1.0f : 0.0f;
    step = (want - w->gain) / (float)n;
    for (i = 0; i < n; i++) {
        float l = 0.0f, r = 0.0f;
        while (e < w->nev && w->ev[e].off <= i)
            happen(w, &w->ev[e++]);
        if (!air->playing) {
            w->t2 += 1.0;
            if (w->k2 < 0 || w->t2 >= air->sixteenth) {
                w->t2 = w->k2 < 0 ? 0.0 : w->t2 - air->sixteenth;
                w->k2++;
            }
        }
        for (q = 0; q < s->n; q++) {
            wmod_t *m = &s->m[s->order[q]];
            for (j = 0; j < WALL_IN; j++) {
                m->an[j] += (m->amt[j] - m->an[j]) * 0.004f;
                m->in[j] = *m->src[j] * m->an[j];
            }
            for (j = 0; j < WALL_KNOBS; j++)
                m->kn[j] += (m->k[j] - m->kn[j]) * 0.003f;
            run(w, m, air, i);
        }
        w->t += 1.0;
        if (s->out >= 0) {
            l = s->m[s->out].out[0];
            r = s->m[s->out].out[1];
        }
        w->gain += step;
        left[i] = l * w->gain;
        right[i] = r * w->gain;
        loud |= fabsf(l) + fabsf(r) > 2e-5f;
        if ((i & 7) == 0)
            for (q = 0; q < s->n; q++)
                for (j = 0; j < WALL_OUT; j++) {
                    float a = fabsf(s->m[q].out[j]);
                    if (a > s->m[q].peak[j])
                        s->m[q].peak[j] = a;
                }
    }
    while (e < w->nev)
        happen(w, &w->ev[e++]);
    w->nev = 0;
    w->gain = want;
    for (q = 0; q < s->n; q++)          /* whatever went wrong in a circle of cables must not stay */
        for (j = 0; j < WALL_OUT; j++)
            if (!(fabsf(s->m[q].out[j]) < 1e4f)) {
                forget(&s->m[q]);
                break;
            }
    if (changing) {
        take_over(w->next, w->now);
        w->old = w->now;
        w->now = w->next;
        w->next = NULL;
    }
    w->sounding = loud;
    return loud;
}

/* ------------------------------------------------------------ for pictures */

/* for each module, in the order they were handed over: the highest at every output since last asked, and two
 * numbers of its own (which step, how high the envelope is ...) */
int wall_lights(wall_t *w, float *out)
{
    wset_t *s = w->next ? w->next : w->now;
    int i, j, n = s ? s->n : 0;
    if (out)
        for (i = 0; i < n; i++) {
            wmod_t *m = find(w->now, s->m[i].id);
            for (j = 0; j < WALL_OUT; j++)
                out[i * WALL_LIGHTS + j] = m ? m->peak[j] : 0.0f;
            out[i * WALL_LIGHTS + WALL_OUT] = m ? m->show[0] : 0.0f;
            out[i * WALL_LIGHTS + WALL_OUT + 1] = m ? m->show[1] : 0.0f;
        }
    if (out)
        w->looked = 1;
    return n * WALL_LIGHTS;
}

/* the picture of a SCOPE: for every column lowest and highest of One, then of Two; at the end how far a slow
 * one has come (-1: the picture is whole) */
int wall_scope(wall_t *w, int id, float *out)
{
    const wmod_t *m = find(w->now, id);
    int slow;
    if (!out)
        return 4 * COLUMNS + 1;
    memset(out, 0, (4 * COLUMNS + 1) * sizeof(float));
    out[4 * COLUMNS] = -1.0f;
    if (!m || m->kind != WM_SCOPE || !m->buf)
        return 4 * COLUMNS + 1;
    slow = m->s.scope.every >= 200;
    memcpy(out, m->buf + (slow ? 0 : 4 * COLUMNS), 4 * COLUMNS * sizeof(float));
    if (slow)
        out[4 * COLUMNS] = (float)m->s.scope.col;
    return 4 * COLUMNS + 1;
}

/* what an output gives right now */
float wall_value(const wall_t *w, int id, int out)
{
    const wmod_t *m = find(w->now, id);
    return m ? m->out[clampi(out, 0, WALL_OUT - 1)] : 0.0f;
}
