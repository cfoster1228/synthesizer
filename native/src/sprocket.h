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
#define STEPS 16
#define PATTERNS 8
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

enum { E_SAWMILL, E_GLASS, E_STRING, E_PIPES, E_SAMPLER, E_DRAW, E_COUNT };
enum { ST_IDLE, ST_ATTACK, ST_DECAY, ST_SUSTAIN, ST_RELEASE };
#define STRING_LEN 4096

typedef struct {
    int active, gate, note, origin;     /* origin 0: played by hand, 1: by the sequencer */
    float vel;
    uint64_t born;
    double freq, freq_cur;
    int stage;
    double env, menv;
    double ph, ph2, ph3;
    float ic1, ic2;
    int life;
    int r, r2;
    float s_prev, s_apx, s_apy, t_prev, t_apx, t_apy;
    double spos;
    float dl[STRING_LEN], dl2[STRING_LEN];
} voice_t;

typedef struct {
    voice_t v[VOICES];
    int nvoices;
    uint64_t clock;
    int engine;
    float k[8], envk[4], mot[4];
    double att, dec, rel, sus, lfo_rate, glide_t, lfo_ph, lfo, last_freq;
    int glide_on;
    table_t pipes[2];
    int pipes_cur;
    float *sample;
    int sample_len;
    pcg_t rng;
    uint32_t nrng;
} synth_t;

void synth_init(synth_t *s);
void synth_derive(synth_t *s);
void synth_set_engine(synth_t *s, int engine);
void synth_note_on(synth_t *s, int note, float vel, int origin);
void synth_note_off(synth_t *s, int note, int origin);
void synth_all_off(synth_t *s, int origin);
void synth_panic(synth_t *s);
int synth_render(synth_t *s, float *out_played, float *out_seq, int n);

/* ------------------------------------------------------------------ drums */

typedef struct { float *buf; int len; int uses; } hit_t;
#define HIT_POOL 32
typedef struct {
    hit_t pool[HIT_POOL];               /* finished drum sounds, current and still ringing */
    int cur[DRUMS];
    struct { int hit, pos; float gain; } v[2][DRUMS];
    float params[DRUMS][4];
    float flash[DRUMS];
} drums_t;

void drums_init(drums_t *d);
float *drum_make(int drum, const float *p, int *len);     /* caller frees */
void drums_swap(drums_t *d, int drum, const float *p, float *buf, int len);
void drums_trigger(drums_t *d, int drum, float vel, int origin);
void drums_panic(drums_t *d);
int drums_render(drums_t *d, float *out_played, float *out_seq, int n);

/* ---------------------------------------------------------------- effects */

enum { SFX_OFF, SFX_ECHO, SFX_CHORUS, SFX_CRUSH, SFX_SWEEP, SFX_COUNT };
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
    int tail;
} sfx_t;

void sfx_init(sfx_t *f);
void sfx_set_type(sfx_t *f, int type);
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

typedef struct { uint64_t at; uint8_t kind, step, accent; float vel, gate; } fpend_t;
#define FPEND 24
typedef struct fam fam_t;       /* the running voices; see fam.c */

#define VOICE_LEVEL 0.55f       /* brings his levels in line with Sprocket's other sounds */
#define DRUM_LEVEL 0.62f
#define KICK_LEVEL 1.2f

fam_t *fam_new(void);
void fam_free(fam_t *f);
void fam_panic(fam_t *f);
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
void rack_set(rack_t *r, const float *knobs17x4);
void rack_defaults(float *knobs17x4);
/* live: bit i = effect i held; final: bit i = finishing effect i on. Returns 0 if it had nothing to do. */
int rack_process(rack_t *r, uint32_t live, uint32_t final, float *left, float *right, int n, double bpm, double tick);
void rack_step(rack_t *r, uint32_t sixteenth);

/* ----------------------------------------------------------- the conductor */

#define MAX_CHORD 12
typedef struct { uint8_t n; uint8_t note[MAX_CHORD]; float vel, len; } nstep_t;
typedef struct { uint8_t drums[DRUMS][STEPS]; nstep_t notes[STEPS]; } pat_t;

enum { N_TAKE_DONE = 1, N_DRUMS_PRINTED, N_SEQ_PRINTED, N_FAM_PRINTED, N_TAPE_END, N_PATTERN };

typedef struct {
    lock_t lock;
    synth_t *synth;
    drums_t drums;
    sfx_t fx[2], fam_fx[2];
    reverb_t reverb;
    tape_t tape;
    fam_t *fam;
    rack_t *rack;

    /* transport */
    int playing, recording, loop_on, metronome;
    int64_t pos, loop_a, loop_b;
    double bpm;
    float swing;
    int loop_start, loop_bars, rec_track, count_in_beats;
    int64_t count_in_left, ci_elapsed;
    int64_t comp;                       /* how far hand-played sound is shifted back on tape */
    int64_t next_k;
    int cur_step;
    int64_t take_left;
    int take_had_drum, take_had_seq, take_had_fam;
    uint64_t clock;                     /* samples since the start; never jumps */

    /* patterns */
    pat_t pat[PATTERNS];
    fpat_t fpat[PATTERNS];
    int pattern, queued, drum_on, seq_on, fam_on, kick_on;
    struct { double at; int note; } offs[64];
    int noffs;
    uint32_t fam_c[2];                  /* steps played so far: FAM's voice, FAM's kick */
    fpend_t pend[FPEND];
    int npend;
    uint32_t dice;
    int fam_step, kick_step;            /* what is playing now, for the display */

    /* the FX rack: pads held now, pads recorded on tape, finishing effects */
    uint32_t fx_held, fx_final, fx_now;
    int fx_latched_take;
    uint16_t *fx_lane, *fx_undo;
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
    struct { int playing, loop_on, metronome, drum_on, seq_on, fam_on; int64_t pos; uint32_t fx_held; } saved;

    /* the block being handed out */
    float out[BLOCK * 2];
    int out_at;
    float load;                         /* share of real time spent, smoothed */
} engine_t;

engine_t *engine_new(void);
void engine_free(engine_t *e);
void engine_lock(engine_t *e);
void engine_unlock(engine_t *e);
void engine_render_block(engine_t *e);                       /* fills e->out; call with the lock held */
void engine_pull(engine_t *e, float *stereo, int frames);    /* for the sound card; takes the lock */
void engine_house(engine_t *e);                              /* now and then from the main thread */

double engine_cmd(engine_t *e, int op, double a, double b, double c, double d);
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
    OP_NOTE_ON = 1, OP_NOTE_OFF, OP_DRUM_HIT, OP_PANIC, OP_ALL_OFF, OP_ENGINE, OP_TEMPO, OP_LOOP, OP_SWING,
    OP_PLAY, OP_STOP, OP_SEEK, OP_RECORD, OP_MIX, OP_UNDO, OP_ERASE, OP_CLEAR_TAPE, OP_TAPE_VERSION, OP_TAPE_HAS,
    OP_TAPE_END, OP_EXPORT_BEGIN, OP_EXPORT_END, OP_FAM_ON, OP_FAM_OFF, OP_FAM_KICK, OP_FX_HELD, OP_FX_FINAL,
    OP_SYNTH_FX, OP_AUDIO_OPEN, OP_AUDIO_CLOSE, OP_AUDIO_INFO, OP_HOUSE, OP_SET, OP_GET, OP_CLEAR_FX, OP_CAN_UNDO,
};
enum {
    F_METRONOME = 1, F_COUNT_IN, F_REC_TRACK, F_PATTERN, F_QUEUED, F_DRUM_ON, F_SEQ_ON, F_FAM_ON, F_KICK_ON,
    F_MASTER, F_SPACE, F_ROOM, F_COMP, F_PLAYING, F_RECORDING, F_POS, F_LOOP_A, F_LOOP_B, F_COUNT_LEFT, F_STEP,
    F_FAM_STEP, F_KICK_STEP, F_PEAK, F_LOAD, F_FX_NOW, F_FX_USED, F_FX_VERSION, F_CLOCK, F_LOOP_ON,
};
enum {
    PUT_SOUND = 1, PUT_ENV, PUT_MOTION, PUT_SFX, PUT_DRUM, PUT_SAMPLE, PUT_DRUM_ROWS, PUT_NOTES, PUT_TRACK,
    PUT_FAM_STEPS, PUT_FAM_SOUND, PUT_RACK, PUT_FX_LANE,
};
enum {
    GET_SCOPE = 1, GET_SAMPLE, GET_TRACK, GET_OVERVIEW, GET_TABLE, GET_PIPES, GET_NOTICES, GET_FLASH, GET_PEAKS,
    GET_FX_LANE, GET_FX_VIEW, GET_FAM_WAVE, GET_KICK_WAVE, GET_RACK_DEFAULTS, GET_KICK_RANGES, GET_DRUM_HIT, GET_LOUDNESS,
};
