/* Sprocket's sound engine, in plain C with no dependencies.
 *
 * One engine_t is one instrument: synth, drums, FAM, tape, effects and the
 * conductor that keeps them in step. The app talks to it through the small set
 * of functions at the bottom of this file. Everything that touches the engine
 * while sound is running takes its lock, and holds it only for a moment. */
#pragma once
#include <stddef.h>
#include <stdint.h>
#ifdef _WIN32
typedef struct { void *p; } lock_t;
#else
#include <pthread.h>
typedef pthread_mutex_t lock_t;
#endif
void lock_init(lock_t *l);
void lock_free(lock_t *l);
void lock_take(lock_t *l);
void lock_give(lock_t *l);
double seconds_now(void);

#define SRATE 44100             /* samples per second; tape is stored at this rate */
#define BLOCK 128               /* samples worked out at a time */
#ifdef SPROCKET_EXACT
#undef SEG
#define SEG 128                 /* (test build: same steps as the original engine) */
#else
#undef SEG
#define SEG 32                  /* envelopes and filters are updated this often */
#endif
#define VOICES 16               /* synth notes that can sound at once */
#define DRUMS 8
#define STEPS 16                /* sixteenth notes in a bar */
#define PBARS 4                 /* a pattern is 1, 2 or 4 bars long */
#define PSTEPS (STEPS * PBARS)
#define PATTERNS 16
#define SLOTS 8                 /* sounds in a project */
#define LANES 4                 /* note tracks of the sequencer, each with a sound of its own */
#define SONG_BARS 512           /* the longest song, in bars */
#define TRACKS 4
#define CHUNK 65536             /* tape is stored in pieces of this many samples */
#define TAPE_SECONDS 480
#define TAPE_MAX (TAPE_SECONDS * SRATE)
#define TAPE_CHUNKS (TAPE_MAX / CHUNK + 1)
#define TAPE_BLOCKS (TAPE_MAX / BLOCK + 2)
#define SCOPE 2048
#define NOTICES 32

#define TAU 6.283185307179586
#define PI 3.141592653589793

/* ---------------------------------------------------------------- helpers */

static inline float clampf(float x, float a, float b) { return x < a ? a : x > b ? b : x; }
static inline double clampd(double x, double a, double b) { return x < a ? a : x > b ? b : x; }
static inline int clampi(int x, int a, int b) { return x < a ? a : x > b ? b : x; }
static inline float flush(float x) { return (x < 1e-20f && x > -1e-20f) ? 0.0f : x; }
static inline uint32_t xr32(uint32_t *s)
{
    uint32_t x = *s;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    return *s = x;
}
static inline float noise1(uint32_t *s) { return (float)(int32_t)xr32(s) * (1.0f / 2147483648.0f); }

/* the same random numbers Godot's RandomNumberGenerator gives for a seed */
typedef struct { uint64_t state, inc; } pcg_t;
void pcg_seed(pcg_t *r, uint64_t seed);
double pcg_randf(pcg_t *r);

/* ------------------------------------------------------------- wavetables */

#define TSIZE 2048
#define TMASK 2047
#define BANDS 9
#define MAX_HARM 128
typedef float table_t[TSIZE + 1];       /* one spare sample, equal to the first */
enum { T_TRI, T_SAW, T_SQUARE, T_PULSE, T_SETS };
extern table_t tab_sine;
extern table_t tab_sets[T_SETS][BANDS];
void tables_init(void);
int table_band(double freq);
void table_additive(table_t out, const float *amps, int n);

#ifdef SPROCKET_EXACT
static inline float tread(const float *t, double ph) { return t[(int)ph]; }
#else
static inline float tread(const float *t, double ph)
{
    int i = (int)ph;
    return t[i] + (t[i + 1] - t[i]) * (float)(ph - i);
}
#endif

/* ------------------------------------------------------------------ synth */

enum {
    E_SAWMILL, E_GLASS, E_STRING, E_PIPES, E_SAMPLER, E_DRAW, E_STORM, E_ACID, E_SWARM, E_CHOIR, E_CHOPPER, E_DUO, E_BUZZ, E_COUNT
};
enum { ST_IDLE, ST_ATTACK, ST_DECAY, ST_SUSTAIN, ST_RELEASE };
enum { NOTE_LEGATO = 1, NOTE_ACCENT = 2 };      /* slide over from the note before; hit harder */
#define STRING_LEN 4096
/* patch cables: each socket can have one, from any source. They pull at every note by itself */
enum { SRC_NONE, SRC_NOTE, SRC_TOUCH, SRC_VOLUME, SRC_SNAP, SRC_WOBBLE, SRC_TIDE, SRC_STAIRS, SRC_RANDOM, SRC_KICK, SRC_COUNT };
enum { SOCK_PITCH = 8, SOCK_LEVEL, SOCKETS };   /* the first eight are the knobs */

typedef struct {
    int active, gate, note;
    float vel;
    uint64_t born;
    double freq, freq_cur, slide;       /* slide: seconds to glide, 0 = as MOTION says */
    int stage;
    double env, menv;
    double ph, ph2, ph3;
    float ic1, ic2;
    int life;
    int r, r2;
    float s_prev, s_apx, s_apy, t_prev, t_apx, t_apy;
    double spos;
    /* the newer sound engines */
    double sph[7], swoop;
    float hp1, hp2, lad[4], form[8], accent, fcut;
    int from, to, dir, fade;            /* the slice of the chopper, and which way it runs */
    float luck, snap, level;            /* for the cables: this note's chance, its first moment, how loud it just was */
    float dl[STRING_LEN], dl2[STRING_LEN];
} voice_t;

typedef struct {
    voice_t v[VOICES];
    int nvoices;
    uint64_t clock;
    int engine;
    float k[8], envk[4], mot[4], vol;
    double att, dec, rel, sus, lfo_rate, glide_t, lfo_ph, lfo, last_freq;
    int glide_on;
    int mono;                           /* 0 many notes, 1 one at a time, 2 one, tied: a new key only changes the pitch */
    int held[16], nheld;                /* the keys that are down then, the newest last */
    table_t pipes[2];
    int pipes_cur;
    table_t *draw;                      /* a wave drawn by hand, one table for each band (not owned) */
    const float *sample;                /* (not owned) */
    int sample_len;
    pcg_t rng;
    uint32_t nrng;
    int ncables, src[SOCKETS];          /* what is plugged in where, and how strongly it pulls (-1 to 1) */
    float amt[SOCKETS];
    float kick, tide, stairs;           /* sources from outside: the last kick, a wave of four bars, a new height each step */
    double bend;                        /* what the cables do to the pitch right now */
    uint32_t notes;                     /* notes so far; each has a chance of its own */
} synth_t;

void synth_init(synth_t *s);
void synth_derive(synth_t *s);
void synth_set_engine(synth_t *s, int engine);
void synth_set_mono(synth_t *s, int how);
void synth_note_on(synth_t *s, int note, float vel, int flags);
void synth_note_off(synth_t *s, int note);
void synth_all_off(synth_t *s);
void synth_panic(synth_t *s);
int synth_render(synth_t *s, float *out, int n);
void synth_set_cables(synth_t *s, const float *pairs);      /* for every socket: source, amount */
float synth_source(const synth_t *s, const voice_t *v, int which);
float chance_of(uint32_t n);                                /* -1 to 1, always the same for the same number */
double synth_knob_time(double x, double lo, double hi);
#define VOICE_GAIN 0.32
/* voices.c: the engines added in version 0.3 */
void voices_init(void);
void voice_start(synth_t *s, voice_t *v, int flags);
void render_storm(synth_t *s, voice_t *v, float *out, int n, double f, double e0, double e1);
void render_acid(synth_t *s, voice_t *v, float *out, int n, double f, double e0, double e1);
void render_swarm(synth_t *s, voice_t *v, float *out, int n, double f, double e0, double e1);
void render_choir(synth_t *s, voice_t *v, float *out, int n, double f, double e0, double e1);
void render_chopper(synth_t *s, voice_t *v, float *out, int n, double e0, double e1);
void render_duo(synth_t *s, voice_t *v, float *out, int n, double f, double e0, double e1);
void render_buzz(synth_t *s, voice_t *v, float *out, int n, double f, double e0, double e1);
void draw_tables(table_t *out, const float *points, int n);

/* ------------------------------------------------------------------ drums */

typedef struct { float *buf; int len; int uses; } hit_t;
#define HIT_POOL 32
#define DRUM_KINDS 40
typedef struct {
    hit_t pool[HIT_POOL];               /* finished drum sounds, current and still ringing */
    int cur[DRUMS], kind[DRUMS];        /* which of the 40 kinds each pad is */
    struct { int hit, pos; float gain; } v[2][DRUMS];
    float params[DRUMS][4];
    float flash[DRUMS];
} drums_t;

void drums_init(drums_t *d);
float *drum_make(int kind, const float *p, int *len);     /* caller frees */
float *drum_kind_make(int kind, double tune, double dec, double tone, int *len);     /* drumkinds.c: kinds 8 and up */
int drum_is_kick(int kind);
void drums_swap(drums_t *d, int drum, int kind, const float *p, float *buf, int len);
void drums_trigger(drums_t *d, int drum, float vel, int origin);
void drums_panic(drums_t *d);
int drums_render(drums_t *d, float *out_played, float *out_seq, int n);

/* ---------------------------------------------------------------- effects */

enum { SFX_OFF, SFX_ECHO, SFX_CHORUS, SFX_CRUSH, SFX_SWEEP, SFX_PHASER, SFX_FUZZ, SFX_GATE, SFX_RING, SFX_TALK, SFX_COUNT };
#define SFX_LINE 131072
#define SFX_MASK 131071
typedef struct {
    int type;
    float p[4];
    double bpm;
    float *line;
    uint32_t w;
    float lp, hold;
    double lfo, hold_count;
    float ic1, ic2;
    double at;                          /* where the music is, in sixteenths */
    float ap[8], bp[8], gate, last;
    int tail;
} sfx_t;

void sfx_init(sfx_t *f);
void sfx_set_type(sfx_t *f, int type);
void sfx_hush(sfx_t *f);
int sfx_process(sfx_t *f, float *buf, int n, int fresh);

typedef struct {
    float size;
    float d[4][1024], a1[1024], a2[1024];
    int i[4], j1, j2, tail;
    float l[4];
} reverb_t;
void reverb_process(reverb_t *r, const float *src, float *left, float *right, int n, float amount, int fresh);

/* ------------------------------------------------------------------- tape */

#define POOL 12
typedef struct {
    float *chunk[TRACKS][TAPE_CHUNKS];
    float level[TRACKS], pan[TRACKS], peak[TRACKS];
    int mute[TRACKS];
    uint32_t version[TRACKS];
    /* the last take, for undo */
    int undo_track, undo_all, take_open;
    uint8_t undo_has[TAPE_CHUNKS];
    float *undo[TAPE_CHUNKS];
    /* ... or what was there before a trick, which can be about all tracks at once */
    uint32_t trick_mask;
    uint8_t trick_has[TRACKS][TAPE_CHUNKS];
    float *trick[TRACKS][TAPE_CHUNKS];
    /* silent pieces kept ready, so recording never waits for memory */
    float *pool[POOL];
    int npool;
} tape_t;

/* ----------------------------------------------- FAM: David Amo's voices */

#define FAM_SYN 24              /* knobs of the FAM voice (P_* in amo/my-fam/dsp.h) */
#define FAM_DRUM 12             /* knobs of the FAM drum (K_*) */
#define FAM_JACKS 8             /* patch bay inputs */
#define KICK_KNOBS 48           /* knobs of the FM-KICK voice (KP_*) */
#define LOCKS 4                 /* knobs one step can hold on to */
#define KIND_FAM 7              /* kick kind 0..6 are FM-KICK's, 7 is FAM's own drum */

typedef struct {
    uint8_t on, cond, rat, nlock;       /* on: 0 off, 1 on, 2 accent */
    uint8_t flags;                      /* kick only: 1 slide, 2 reversed */
    float note, seqp, vel, gate;        /* note: MIDI note (kick: semitones); gate in steps, 0 = ring out */
    uint8_t lock_id[LOCKS], lock_val[LOCKS];
} fstep_t;

typedef struct {
    fstep_t v[STEPS], k[STEPS];
    int vlen, klen;
    uint8_t voice[FAM_SYN];
    uint8_t src[FAM_JACKS], amt[FAM_JACKS];
    int kind;
    uint8_t drum[FAM_DRUM];
    float kick[KICK_KNOBS];
    float vlevel, klevel;
    int fx;
    float fxp[4];
} fpat_t;

typedef struct { uint64_t at; uint8_t kind, step; uint16_t a; float vel, gate; } fpend_t;
#define FPEND 96
typedef struct fam fam_t;       /* the running voices; see fam.c */

#define VOICE_LEVEL 0.55f       /* brings his levels in line with Sprocket's other sounds */
#define DRUM_LEVEL 0.62f
#define KICK_LEVEL 1.2f

fam_t *fam_new(void);
void fam_free(fam_t *f);
void fam_panic(fam_t *f);
void fam_fresh(fam_t *f);
/* chain 0: played by hand, 1: by the sequencer */
void fam_voice_on(fam_t *f, int chain, const fpat_t *p, float note, float seqp, float vel, int accent, float gate_samples, const fstep_t *locks);
void fam_voice_off(fam_t *f, int chain, float note);
void fam_kick_on(fam_t *f, int chain, const fpat_t *p, float semis, float vel, float gain, int accent, int flags, const fstep_t *locks);
void fam_live_knobs(fam_t *f, const fpat_t *p);           /* a knob moved: the sound follows */
int fam_render(fam_t *f, const fpat_t *p, float *voice0, float *voice1, float *kick0, float *kick1, int n);
float fam_wave(int type, float ph);
void fam_kick_picture(const fpat_t *p, float semis, float *out, int n);
void fam_measure(const fpat_t *p, int kick, float note, float out[4]);
float kick_range(int knob, int hi);
extern const float KICK_SAFE[KICK_KNOBS];

/* --------------------------------------------- the FX rack (FM-KICK's own) */

#define RACK_LIVE 12
#define RACK_N 17
typedef struct rack rack_t;
rack_t *rack_new(void);
void rack_free(rack_t *r);
void rack_hush(rack_t *r);
void rack_set(rack_t *r, const float *knobs17x4);
void rack_defaults(float *knobs17x4);
/* live: bit i = effect i held; final: bit i = finishing effect i on. Returns 0 if it had nothing to do. */
int rack_process(rack_t *r, uint32_t live, uint32_t final, float *left, float *right, int n, double bpm, double tick);
void rack_step(rack_t *r, uint32_t sixteenth);

/* the second dozen pads, Sprocket's own (rack2.c) */
#define RACK2_N 12
enum { R2_RISER, R2_BOOM, R2_STOP, R2_BACK, R2_FREEZE, R2_THIN, R2_PITCH, R2_PUMP, R2_TALK, R2_ROLL, R2_VINYL, R2_CUT };
typedef struct rack2 rack2_t;
rack2_t *rack2_new(void);
void rack2_free(rack2_t *r);
void rack2_hush(rack2_t *r);
void rack2_set(rack2_t *r, const float *knobs12x4);
/* sixteenths: where the music is. Returns 0 if it had nothing to do, 2 if something is still ringing. */
int rack2_process(rack2_t *r, uint32_t held, float *left, float *right, int n, double bpm, double sixteenths);

/* ------------------------------------------- the wall of cables (wall.c) */

#define WALL_MODULES 64
#define WALL_IN 6
#define WALL_OUT 9
#define WALL_KNOBS 4
#define WALL_DATA 16            /* sliders, switches, and what fingers do */
#define WALL_LIGHTS (WALL_OUT + 2)
/* a module as numbers: id, kind, knobs, data, inputs (from where, how strongly), how long its formula is */
#define WALL_NUMS (2 + WALL_KNOBS + WALL_DATA + 2 * WALL_IN + 1)
/* (the same order as in core/wall.gd) */
enum {
    WM_OUT, WM_NOTES, WM_CLOCK, WM_HITS, WM_STEPS, WM_RHYTHM, WM_DIVIDE, WM_WAVE, WM_NOISE, WM_DRUM, WM_SAMPLE, WM_LISTEN,
    WM_FILTER, WM_LEVEL, WM_FOLD, WM_TIMES, WM_STRING, WM_MOUTH, WM_ENVELOPE, WM_TIDE, WM_FINGER, WM_TILT, WM_DICE, WM_SCALE,
    WM_CHORD, WM_SLIDE, WM_PLUS, WM_ABOVE, WM_SWITCH, WM_ECHO, WM_ROOM, WM_WIDE, WM_GRAINS, WM_MIX, WM_SCOPE, WM_CODE, WM_KINDS
};
/* the steps of a formula: what needs nothing, one, two or three numbers before it */
enum {
    WC_NUMBER, WC_IN, WC_KNOB, WC_LOAD, WC_TIME, WC_BEAT, WC_NOISE,
    WC_STORE, WC_NEG, WC_NOT, WC_SIN, WC_COS, WC_TANH, WC_ABS, WC_FLOOR, WC_SQRT, WC_EXP2, WC_HZ, WC_PHASE,
    WC_ADD, WC_SUB, WC_MUL, WC_DIV, WC_MOD, WC_POW, WC_MIN, WC_MAX, WC_LESS, WC_MORE, WC_AND, WC_OR,
    WC_PICK, WC_COUNT
};
/* who can play notes on it, and what it can listen to */
enum { WALL_KEYS, WALL_A, WALL_B, WALL_C, WALL_D, WALL_FAM, WALL_PLAYERS };
enum { EAR_DRUMS, EAR_A, EAR_B, EAR_C, EAR_D, EAR_FAM, EAR_KICK, EAR_KEYS, EAR_TAPE, WALL_EARS };
/* what it needs to know of the world for one block */
typedef struct {
    int playing;
    double music, sixteenth;            /* where the music is, in sixteenths; how many samples one lasts */
    const float *tap[WALL_EARS];
    const hit_t *drum[DRUMS];
    const float *sample[8];
    int sample_len[8];
} wall_air_t;
typedef struct wall wall_t;
wall_t *wall_new(void);
void wall_free(wall_t *w);
void *wall_make(const float *f, int n);
void *wall_swap(wall_t *w, void *made);
void *wall_rest(wall_t *w);
void wall_drop(void *set);
void wall_knob(wall_t *w, int id, int knob, float v);
void wall_data(wall_t *w, int id, int at, float v);
void wall_pull(wall_t *w, int id, int in, float amount);
void wall_scale(wall_t *w, int key, uint32_t mask, uint32_t chords);
void wall_power(wall_t *w, int on);
void wall_fresh(wall_t *w);
void wall_note(wall_t *w, int who, int off, int note, float vel);
void wall_hit(wall_t *w, int off, int pad, float vel);
void wall_tick(wall_t *w, int off, int64_t k, double dur);
void wall_start(wall_t *w);
void wall_let_go(wall_t *w, int who);
uint32_t wall_ears(const wall_t *w, uint32_t *alone);
int wall_by_hand(const wall_t *w);
int wall_render(wall_t *w, const wall_air_t *air, float *left, float *right, int n);
int wall_lights(wall_t *w, float *out);
int wall_scope(wall_t *w, int id, float *out);
float wall_value(const wall_t *w, int id, int out);

/* ----------------------------------------------------------- the conductor */

#define MAX_CHORD 12
typedef struct {
    uint8_t n, note[MAX_CHORD];
    uint8_t slide, accent, rat, cond, nlock, lock_id[LOCKS];
    float vel, len, lock_val[LOCKS];    /* locks: 0-7 the sound's knobs, 8-11 envelope, 12-15 motion */
} nstep_t;
typedef struct { uint8_t hit, rat, cond; float vel; } dstep_t;     /* hit: 0 off, 1 on, 2 accent; vel 0 = as usual */

/* knobs that move by themselves while a pattern plays: some for each note track, as a line through points */
#define MOVES 8
#define MOVE_RES 4              /* points for each sixteenth */
#define MOVE_POINTS (PSTEPS * MOVE_RES)
enum { MV_SOUND = 0, MV_ENV = 8, MV_MOTION = 12, MV_FX = 16, MV_FX2 = 20, MV_PART = 24, MV_COUNT = 28 };
typedef struct {
    int id;                     /* which knob, see above; those of the part: level, pan, width, space */
    float v[MOVE_POINTS];       /* 0 to 1, or less than 0: the knob stays where it is */
} move_t;
typedef struct {
    int bars, len[LANES];               /* a lane may be shorter than the pattern and drift against it */
    dstep_t drums[DRUMS][PSTEPS];
    nstep_t notes[LANES][PSTEPS];
    int nmoves[LANES];
    move_t moves[LANES][MOVES];
} pat_t;

/* everything that has a fader of its own */
enum { PT_DRUMS, PT_A, PT_B, PT_C, PT_D, PT_FAM, PT_KICK, PT_WALL, PT_KEYS, PARTS };
typedef struct {
    float level, pan, width, send;      /* send: how much of it reaches the Space */
    int mute, pump;                     /* pump: gives way to the kick */
    float peak, gain;                   /* gain: what is applied right now; it never jumps */
    uint32_t moving;                    /* bit i: this one of level, pan, width, send is moved by the pattern ... */
    float mv[4];                        /* ... to here */
    float wd[1024];                     /* a short delay that makes one sound two sides wide */
    int wi;
    float wh;
} part_t;

/* holding a chord plays its notes one after the other */
enum { ARP_OFF, ARP_UP, ARP_DOWN, ARP_BOTH, ARP_DICE, ARP_ORDER, ARP_CHORD };
#define ARP_RATES 6
typedef struct {
    int mode, rate, octaves;
    float gate;
    struct { uint8_t note; float vel; uint32_t stamp; } held[24];
    int nheld;
    uint32_t count, stamp, dice;
    uint64_t start, off_at, fired;      /* on the clock that never jumps */
    uint8_t on[24];
    int non;
} arp_t;

typedef struct {
    synth_t *synth;
    sfx_t fx[2];
    arp_t arp;
    int slot;                           /* which of the project's sounds it plays */
    float k[8], envk[4], mot[4];        /* the sound as it is without a step's own knobs */
    float fxp[2][4];                    /* its effects, as they are set */
    int locked, step;                   /* step: what is playing, for the display */
    uint32_t lockmask;                  /* bit i: this knob belongs to the step right now */
    uint32_t moving, grabbed;           /* bit i: the pattern moves this knob; a finger is on it, and the movement waits */
    float now[MV_COUNT];                /* where the movements have brought the knobs */
    int pipes_wait;                     /* blocks until the pipes may be tuned again */
    int sliding;                        /* the last step runs into the next one */
    uint32_t round;                     /* how often it has been through its steps */
} lane_t;

/* what the conductor calls out, in the order it happens when things fall together */
enum { EV_OFF, EV_ARP_OFF, EV_WALL_OFF, EV_NOTE, EV_DRUM, EV_KICK, EV_VOICE, EV_ROLL, EV_CRASH, EV_BEAT, EV_ARP };

/* one bar of a song */
enum { SWEEP_NONE, SWEEP_OPEN, SWEEP_CLOSE };
enum { END_FILL = 1, END_CRASH = 2, END_CUT = 4, END_ROLL = 8, END_RISE = 16 };
typedef struct {
    uint8_t pat, sweep, end;
    uint16_t off;                       /* bit p: part p rests */
    uint16_t at, of;                    /* this is bar `at` of a section of `of` bars */
    uint16_t section;
} songbar_t;

enum { N_TAKE_DONE = 1, N_DRUMS_PRINTED, N_SEQ_PRINTED, N_FAM_PRINTED, N_TAPE_END, N_PATTERN, N_SONG_END, N_SECTION };

typedef struct {
    lock_t lock;
    lane_t live, lane[LANES];           /* the keys, and the sequencer's four note tracks */
    drums_t drums;
    sfx_t fam_fx[2];
    part_t part[PARTS];
    uint32_t solo;                      /* bits; 0 = everything (for exporting parts one by one) */
    reverb_t reverb;
    tape_t tape;
    fam_t *fam;
    rack_t *rack;
    rack2_t *rack2;
    wall_t *wall;
    int wall_on, wall_was;
    uint32_t wall_alone;                /* bit p: this part is only to be heard through the wall (bit 31: the tape) */

    /* transport */
    int playing, recording, loop_on, metronome;
    int64_t pos, loop_a, loop_b;
    double bpm;
    float swing;
    int loop_start, loop_bars, rec_track, count_in_beats;
    int64_t count_in_left, ci_elapsed;
    int64_t comp;                       /* how far hand-played sound is shifted back on tape */
    int64_t next_k;
    int cur_step, pat_step;             /* where we are in the bar, and in the pattern */
    uint32_t round;                     /* how often the pattern has been played */
    int64_t take_left;
    int take_had_drum, take_had_seq, take_had_fam;
    uint64_t clock;                     /* samples since the start; never jumps */
    double lead;                        /* how far the music is ahead of it */

    /* patterns */
    pat_t pat[PATTERNS];
    fpat_t fpat[PATTERNS];
    int pattern, queued, drum_on, seq_on, fam_on, kick_on;
    struct { double at; int note, lane; } offs[128];
    int noffs;
    int64_t origin;                     /* the sixteenth a pattern counts from: 0, or where a section of the song begins */

    /* the song: which pattern in which bar */
    songbar_t song[SONG_BARS];
    int song_bars, song_on, section, song_over;
    uint32_t resting;                   /* bit p: part p rests in this section */
    double sweep_now;                   /* 0 dark .. 1 open */
    float sw[10];                       /* memory of the sweep's filters */
    int cutting, rising;                /* rising: samples since the riser began, -1 = none */
    int64_t rise_len;
    float cut_gain, rise_ic1, rise_ic2;
    uint32_t rise_rng;
    hit_t crash;
    int crash_pos;

    /* the pump: everything melodic gives way when the kick lands */
    float pump_amt, pump_time;
    int pump_src;                       /* 0: the kick drums, 1: every beat */
    double pump_pos;                    /* samples since the last kick */
    float thump, thump_now;             /* 1 when a kick hits, then falling: a source for the cables */
    float pump_gain;
    uint32_t fam_c[2];                  /* steps played so far: FAM's voice, FAM's kick */
    fpend_t pend[FPEND];
    int npend;
    uint32_t dice;
    int fam_step, kick_step;            /* what is playing now, for the display */

    /* the FX rack: pads held now, pads recorded on tape, finishing effects */
    uint32_t fx_held, fx_final, fx_now;
    int fx_latched_take;
    uint32_t *fx_lane, *fx_undo;
    int fx_undo_ok, fx_lane_used;
    uint32_t fx_version;
    int64_t fx_16th;

    /* master */
    float master, space;
    float out_peak;
    float scope[SCOPE];
    uint32_t scope_w;
    int idle_blocks;
    const float *click;
    int click_pos;
    float click_lo[1323], click_hi[1323];

    /* notes to the app */
    int notices[NOTICES];
    int nnotices;

    /* export */
    int offline;
    struct { int playing, loop_on, metronome, drum_on, seq_on, fam_on, pattern, song_on; int64_t pos; uint32_t fx_held; } saved;

    /* the block being handed out */
    float out[BLOCK * 2];
    int out_at;
    float load;                         /* share of real time spent, smoothed */

    /* sounds from outside, shared by all synths: one sample and one drawn wave for each sound slot */
    struct { float *data; int len; } samples[SLOTS];
    table_t *draws[SLOTS];
} engine_t;

engine_t *engine_new(void);
void engine_free(engine_t *e);
void engine_lock(engine_t *e);
void engine_unlock(engine_t *e);
void engine_render_block(engine_t *e);                       /* fills e->out; call with the lock held */
void engine_pull(engine_t *e, float *stereo, int frames);    /* for the sound card; takes the lock */
void engine_house(engine_t *e);                              /* now and then from the main thread */

double engine_cmd(engine_t *e, int op, double a, double b, double c, double d);
int engine_trick(engine_t *e, int what, int track, int64_t from, int64_t to, int64_t step);
int engine_put(engine_t *e, int op, int index, const float *data, int n);
/* asks how many floats a fetch will give (out = NULL), then gives them */
int engine_fetch(engine_t *e, int op, int a, int b, int c, int d, float *out);
void engine_export_pcm(engine_t *e, int16_t *out, int blocks);

/* from 44.1 kHz to the sound card's own rate */
void resample_setup(double out_rate);
void resample_pull(engine_t *e, float *stereo, int frames);

/* ------------------------------------------- the phone's own sound output */

int android_audio_open(engine_t *e);                         /* 1 if the fast path is running */
void android_audio_close(void);
void android_audio_poll(engine_t *e);
double android_audio_info(int what);

/* the numbers the app uses to ask for things (mirrored in core/audio/native_engine.gd) */
enum {
    OP_NOTE_ON = 1, OP_NOTE_OFF, OP_DRUM_HIT, OP_PANIC, OP_ALL_OFF, OP_TEMPO, OP_LOOP, OP_SWING,
    OP_PLAY, OP_STOP, OP_SEEK, OP_RECORD, OP_MIX, OP_UNDO, OP_ERASE, OP_CLEAR_TAPE, OP_TAPE_VERSION, OP_TAPE_HAS,
    OP_TAPE_END, OP_EXPORT_BEGIN, OP_EXPORT_END, OP_FAM_ON, OP_FAM_OFF, OP_FAM_KICK, OP_FX_HELD, OP_FX_FINAL,
    OP_AUDIO_OPEN, OP_AUDIO_CLOSE, OP_AUDIO_INFO, OP_HOUSE, OP_SET, OP_GET, OP_CLEAR_FX, OP_CAN_UNDO,
    OP_PART, OP_PUMP, OP_SONG_ON, OP_GRAB, OP_TRICK,
    OP_WALL_ON, OP_WALL_NOTE, OP_WALL_KNOB, OP_WALL_DATA, OP_WALL_PULL, OP_WALL_SCALE, OP_WALL_VALUE,
};
/* what can be done to a stretch of tape afterwards, see engine_trick() */
enum { TRICK_BACK, TRICK_HALF, TRICK_DOUBLE, TRICK_TURN, TRICK_FADE_IN, TRICK_FADE_OUT, TRICK_AGAIN, TRICK_BOUNCE, TRICKS };
enum { PF_LEVEL, PF_PAN, PF_WIDTH, PF_SEND, PF_PUMP, PF_MUTE };
enum {
    F_METRONOME = 1, F_COUNT_IN, F_REC_TRACK, F_PATTERN, F_QUEUED, F_DRUM_ON, F_SEQ_ON, F_FAM_ON, F_KICK_ON,
    F_MASTER, F_SPACE, F_ROOM, F_COMP, F_PLAYING, F_RECORDING, F_POS, F_LOOP_A, F_LOOP_B, F_COUNT_LEFT, F_STEP,
    F_FAM_STEP, F_KICK_STEP, F_PEAK, F_LOAD, F_FX_NOW, F_FX_USED, F_FX_VERSION, F_CLOCK, F_LOOP_ON, F_SOLO, F_SECTION,
    F_SONG_BARS, F_SWEEP, F_PUMP_NOW, F_PSTEP, F_SONG_ON, F_WALL_ON,
};
enum {
    PUT_PATCH = 1, PUT_DRUM, PUT_LANE, PUT_DRUMS, PUT_SHAPE, PUT_SONG, PUT_TRACK, PUT_FAM_STEPS, PUT_FAM_SOUND,
    PUT_RACK, PUT_RACK2, PUT_FX_LANE, PUT_WAVE, PUT_SLOT_SAMPLE, PUT_SLOT_BEAT, PUT_MOVES, PUT_WALL,
};
enum {
    GET_SCOPE = 1, GET_SLOT_SAMPLE, GET_TRACK, GET_OVERVIEW, GET_TABLE, GET_PIPES, GET_NOTICES, GET_FLASH, GET_PEAKS,
    GET_FX_LANE, GET_FX_VIEW, GET_FAM_WAVE, GET_KICK_WAVE, GET_RACK_DEFAULTS, GET_KICK_RANGES, GET_DRUM_HIT, GET_LOUDNESS,
    GET_STEPS, GET_PART_PEAKS, GET_PATCH_LOUDNESS, GET_DRUM_KIND, GET_MOVING, GET_SOURCES, GET_WALL_LIGHTS, GET_WALL_SCOPE,
};
/* PUT_PATCH: index 0 the keys, 1-4 the lanes; numbers: engine, slot, volume, 8 knobs, 4 envelope, 4 motion, 4 arp,
 * effect 1 and its 4 knobs, effect 2 and its 4 knobs, many notes or one (see mono), and for each socket what is
 * plugged in and how strongly */
#define PATCH_NUMS (3 + 8 + 4 + 4 + 4 + 5 + 5 + 1 + 2 * SOCKETS)
