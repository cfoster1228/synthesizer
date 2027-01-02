/* Checks for the sound engine that need no phone and no Godot:
 *   native/build.sh test
 * Prints what it measured and ends with the number of problems. */
#include "../src/sprocket.h"
#include "../amo/fm-kick/dsp.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int problems;
static void want(int ok, const char *what) { if (!ok) { problems++; printf("   PROBLEM: %s\n", what); } }
#define CMD(op, a, b, c, d) engine_cmd(e, op, a, b, c, d)

static float left[SRATE * 60], right[SRATE * 60];
static int got;
static void run(engine_t *e, int blocks)
{
    int b, i;
    for (b = 0; b < blocks; b++) {
        engine_render_block(e);
        for (i = 0; i < BLOCK && got < SRATE * 60; i++, got++) {
            left[got] = e->out[2 * i];
            right[got] = e->out[2 * i + 1];
        }
    }
}
static double peak(const float *x, int n) { double p = 0; int i; for (i = 0; i < n; i++) p = fmax(p, fabs(x[i])); return p; }
static double rms(const float *x, int n) { double s = 0; int i; for (i = 0; i < n; i++) s += x[i] * x[i]; return sqrt(s / (n ? n : 1)); }
static double apart(const float *x, const float *y, int n) { double d = 0; int i; for (i = 0; i < n; i++) d = fmax(d, fabs(x[i] - y[i])); return d; }
static int sane(const float *x, int n) { int i; for (i = 0; i < n; i++) if (!(fabsf(x[i]) < 8.0f)) return 0; return 1; }

static const uint8_t VOICES16[16][FAM_SYN] = {
    {64, 12, 100, 20, 62, 12, 80, 20, 0, 0, 0, 50, 40, 55, 0, 80, 60, 0, 75, 100, 30, 80, 0, 64}, {80, 4, 90, 127, 70, 20, 60, 110, 70, 127, 0, 45, 100, 40, 70, 60, 40, 0, 55, 100, 20, 80, 0, 64},
    {64, 4, 70, 20, 90, 4, 70, 20, 100, 0, 10, 60, 85, 30, 40, 40, 70, 0, 85, 100, 10, 80, 0, 64}, {64, 12, 110, 10, 64, 4, 0, 0, 0, 0, 0, 40, 35, 95, 0, 110, 45, 0, 70, 100, 40, 120, 20, 64},
    {78, 4, 70, 60, 100, 20, 40, 20, 0, 0, 110, 28, 100, 20, 100, 30, 30, 0, 40, 110, 10, 100, 0, 64}, {52, 4, 110, 60, 64, 4, 0, 0, 0, 0, 5, 40, 90, 10, 40, 30, 40, 0, 65, 105, 10, 80, 0, 64},
    {70, 20, 80, 30, 93, 20, 80, 30, 90, 127, 40, 40, 110, 30, 100, 30, 40, 0, 50, 90, 30, 80, 0, 64}, {64, 12, 90, 0, 65, 12, 90, 0, 20, 0, 0, 40, 50, 50, 0, 20, 120, 40, 120, 90, 20, 60, 40, 64},
    {64, 68, 90, 0, 88, 68, 50, 0, 0, 0, 0, 60, 100, 20, 0, 20, 40, 0, 90, 100, 10, 60, 0, 64}, {64, 76, 100, 0, 66, 76, 70, 0, 0, 0, 5, 60, 90, 30, 0, 30, 50, 0, 80, 100, 10, 60, 0, 64},
    {64, 84, 100, 30, 64, 84, 80, 30, 0, 0, 0, 45, 50, 25, 0, 90, 55, 15, 85, 100, 20, 70, 0, 64}, {64, 124, 90, 0, 76, 124, 60, 0, 40, 0, 0, 100, 110, 10, 0, 10, 80, 0, 110, 90, 0, 60, 0, 64},
    {64, 92, 100, 0, 65, 92, 60, 0, 20, 0, 0, 70, 80, 40, 0, 60, 80, 0, 90, 100, 40, 80, 20, 64}, {64, 100, 100, 0, 64, 100, 70, 0, 10, 0, 0, 40, 95, 20, 0, 40, 45, 0, 70, 100, 20, 80, 0, 64},
    {64, 44, 90, 0, 63, 44, 90, 0, 0, 0, 0, 100, 60, 20, 0, 20, 100, 30, 120, 90, 0, 60, 30, 64}, {64, 52, 100, 0, 64, 52, 100, 0, 0, 0, 0, 80, 85, 20, 0, 30, 90, 0, 100, 90, 10, 70, 0, 64},
};

static void sound(engine_t *e, int pattern, const uint8_t *voice, int kind, float decay)
{
    float f[FAM_SYN + 2 * FAM_JACKS + 1 + FAM_DRUM + KICK_KNOBS + 7];
    static const uint8_t DRUM[FAM_DRUM] = {34, 70, 30, 55, 60, 50, 105, 22, 0, 0, 0, 0};
    int i, n = 0;
    for (i = 0; i < FAM_SYN; i++) f[n++] = voice[i];
    for (i = 0; i < FAM_JACKS; i++) f[n++] = 0;
    for (i = 0; i < FAM_JACKS; i++) f[n++] = 64;
    f[n++] = (float)kind;
    for (i = 0; i < FAM_DRUM; i++) f[n++] = DRUM[i];
    for (i = 0; i < KICK_KNOBS; i++) f[n++] = KICK_SAFE[i];
    f[n - KICK_KNOBS + KP_DEC] = decay;
    if (kind > 0) { f[n - KICK_KNOBS + KP_BEND] = 53; f[n - KICK_KNOBS + KP_TIME] = 62; }
    f[n++] = 1; f[n++] = 1; f[n++] = 0; f[n++] = 0; f[n++] = 0; f[n++] = 0; f[n++] = 0;
    engine_put(e, PUT_FAM_SOUND, pattern, f, n);
}

static float steps[2 + 2 * STEPS * 16];
static void clear_steps(void)
{
    int i, j;
    memset(steps, 0, sizeof steps);
    steps[0] = steps[1] = STEPS;
    for (i = 0; i < 2 * STEPS; i++) {
        steps[2 + i * 16 + 3] = 0.8f;
        for (j = 0; j < 4; j++) steps[2 + i * 16 + 8 + 2 * j] = -1;
    }
}
static float *vstep(int i) { return steps + 2 + i * 16; }
static float *kstep(int i) { return steps + 2 + (STEPS + i) * 16; }

/* every note and hit the conductor fires, with the exact sample it lands on */
extern void (*engine_spy)(int kind, int what, uint64_t when, float vel);
static struct { int kind, what; uint64_t when; float vel; } ev[16384];
static int nev, only;                 /* only: listen for this kind of event, 0 = all */
static void spy(int kind, int what, uint64_t when, float vel)
{
    if (nev < 16384 && (!only || kind == only)) { ev[nev].kind = kind; ev[nev].what = what; ev[nev].when = when; ev[nev++].vel = vel; }
}

static void test_fam(void)
{
    int i, k;
    printf("FAM voices, one note each (peak, loudness)\n");
    for (i = 0; i < 16; i++) {
        engine_t *e = engine_new();
        CMD(OP_SET, F_SPACE, 0, 0, 0);
        sound(e, 0, VOICES16[i], KIND_FAM, 80);
        got = 0;
        CMD(OP_FAM_ON, 48, 0.8, 0, 0);
        run(e, 200);
        printf("  %2d %.2f %.3f%s", i, peak(left, got), rms(left, 8000), i % 4 == 3 ? "\n" : "");
        want(sane(left, got) && peak(left, got) > 0.05 && peak(left, got) < 0.98, "FAM voice level");
        CMD(OP_FAM_OFF, 48, 0, 0, 0);
        run(e, 60);
        got = 0;
        run(e, 40);
        want(peak(left, got) < 0.002, "FAM voice stops when the key is let go");
        engine_free(e);
    }
    printf("Kicks by kind (peak, loudness)\n");
    for (k = 0; k <= KIND_FAM; k++) {
        engine_t *e = engine_new();
        CMD(OP_SET, F_SPACE, 0, 0, 0);
        sound(e, 0, VOICES16[0], k, 80);
        got = 0;
        CMD(OP_FAM_KICK, 0.9, 0, 0, 0);
        run(e, 300);
        printf("  %d %.2f %.3f%s", k, peak(left, got), rms(left, 12000), k % 4 == 3 ? "\n" : "");
        want(sane(left, got) && peak(left, got) > 0.2 && peak(left, got) < 0.98, "kick level");
        engine_free(e);
    }
}

/* the loudness meter: every kind of sound, then wild ones, never anything but sensible numbers */
static void test_loudness(void)
{
    engine_t *e = engine_new();
    enum { SOUND = FAM_SYN + 2 * FAM_JACKS + 1 + FAM_DRUM + KICK_KNOBS + 7 };
    float m[4], f[SOUND];
    int i, j, bad = 0;
    printf("Loudness meter: loudest 100 ms, first half second\n");
    for (i = 0; i < 24; i++) {
        sound(e, 1, VOICES16[i & 15], i < 16 ? 0 : i - 16, 60);
        engine_fetch(e, GET_LOUDNESS, 1, i >= 16, 48, 0, m);
        printf("  %.3f %.3f%s", m[1], m[2], i % 8 == 7 ? "\n" : "");
        want(m[0] > 0.01f && m[0] < 2.0f && m[1] <= m[0] && m[2] <= m[1] * 1.01f && m[1] > 0.001f, "loudness of a sound");
    }
    srand(7);
    for (i = 0; i < 300; i++) {
        for (j = 0; j < SOUND; j++)
            f[j] = (float)(rand() % 128);
        engine_put(e, PUT_FAM_SOUND, 1, f, SOUND);
        for (j = 0; j < 2; j++) {
            engine_fetch(e, GET_LOUDNESS, 1, j, rand() % 128, 0, m);
            bad += !(m[0] >= 0.0f && m[0] < 8.0f && m[1] >= 0.0f && m[2] >= 0.0f && m[3] >= 0.0f && m[1] < 8.0f);
        }
    }
    printf("  300 random sounds: %d bad readings\n", bad);
    want(bad == 0, "loudness of random sounds");
    engine_free(e);
}

static void test_timing(void)
{
    engine_t *e = engine_new();
    int i, n = 0, bar;
    double sps = SRATE * 15.0 / 117.0, worst = 0;
    CMD(OP_SET, F_METRONOME, 0, 0, 0);
    CMD(OP_TEMPO, 117, 0, 0, 0);
    CMD(OP_SWING, 0.3, 0, 0, 0);
    CMD(OP_LOOP, 0, 0, 4, 0);
    clear_steps();
    for (i = 0; i < 16; i++) kstep(i)[0] = 1;
    kstep(3)[5] = 3;                    /* four hits in one step */
    engine_put(e, PUT_FAM_STEPS, 0, steps, 2 + 2 * STEPS * 16);
    nev = 0;
    only = EV_KICK;
    engine_spy = spy;
    CMD(OP_PLAY, 0, 0, 0, 0);
    run(e, 345 * 4);
    engine_spy = NULL;
    only = 0;
    for (bar = 0; bar < 2; bar++)
        for (i = 0; i < 16; i++) {
            double t = (bar * 16 + i) * sps + ((i & 1) ? 0.3 * sps * 0.5 : 0), dur = sps * ((i & 1) ? 1 - 0.15 : 1 + 0.15);
            int r, hits = i == 3 ? 4 : 1;
            for (r = 0; r < hits; r++, n++)
                worst = fmax(worst, fabs((double)ev[n].when - (t + r * dur / hits)));
        }
    printf("Timing with swing and repeats: worst error %.1f samples (%.3f ms)\n", worst, worst / 44.1);
    want(worst <= 1.0, "steps and repeats land on time");
    engine_free(e);
}

static void test_conditions(void)
{
    engine_t *e = engine_new();
    int i, k, q[8][3] = {{0}}, coin = 0;
    CMD(OP_TEMPO, 240, 0, 0, 0);
    CMD(OP_LOOP, 1, 0, 1, 0);
    clear_steps();
    steps[0] = 5;                       /* the voice goes round every 5 steps, the kick every 16 */
    vstep(0)[0] = 1;
    kstep(0)[0] = 1; kstep(0)[6] = 2;   /* 2:2, every second time round */
    kstep(8)[0] = 1; kstep(8)[6] = 6;   /* 1:4, the first of every four */
    kstep(12)[0] = 1; kstep(12)[6] = 10; /* a coin toss */
    engine_put(e, PUT_FAM_STEPS, 0, steps, 2 + 2 * STEPS * 16);
    nev = 0;
    engine_spy = spy;
    CMD(OP_PLAY, 0, 0, 0, 0);
    run(e, 344 * 8);
    printf("Conditions over 8 bars:  every 2nd");
    for (i = 0; i < nev; i++) {
        int b = (int)(ev[i].when / (344 * BLOCK));
        if (b < 8 && (ev[i].kind == EV_VOICE || ev[i].kind == EV_KICK))
            q[b][ev[i].kind == EV_VOICE ? 2 : ev[i].what == 0 ? 0 : 1] += ev[i].kind == EV_VOICE || ev[i].what != 12;
    }
    for (k = 0; k < 2; k++) {
        for (i = 0; i < 8; i++) printf(" %d", q[i][k]);
        printf(k ? "   voice of 5 steps, hits per bar" : "   first of 4");
    }
    for (i = 0; i < 8; i++) printf(" %d", q[i][2]);
    nev = 0;
    run(e, 344 * 64);
    for (i = 0; i < nev; i++) coin += ev[i].kind == EV_KICK && ev[i].what == 12;
    engine_spy = NULL;
    printf("   coin: %d of 64\n", coin);
    want(!q[0][0] && q[1][0] && !q[2][0] && q[3][0], "2:2 condition");
    want(q[0][1] && !q[1][1] && !q[2][1] && !q[3][1] && q[4][1], "1:4 condition");
    want(coin > 18 && coin < 46, "the coin is fair");
    engine_free(e);
}

/* ---- patterns, sounds and songs in the words the app uses */
static float words[60000];
static int nw;
static void word(float x) { words[nw++] = x; }
static void hit(int drum, int step, int how) { word((float)drum); word((float)step); word((float)how); word(0); word(0); word(0); }
/* a note on a track: step, note, length, flags (1 slide, 2 accent), repeats, condition */
static void note(int step, int n, float len, int flags, int rat, int cond) { word((float)step); word(1); word(0.8f); word(len); word((float)flags); word((float)rat); word((float)cond); word(0); word((float)n); }
static void put(engine_t *e, int op, int index) { engine_put(e, op, index, words, nw); nw = 0; }
static void shape(engine_t *e, int pattern, int bars, int len_a) { word((float)bars); word((float)len_a); word(0); word(0); word(0); put(e, PUT_SHAPE, pattern); }
typedef struct { int engine; float k[8], env[4], mot[4], arp[4]; int fx; float fxp[4]; float mono; float cable[2 * SOCKETS]; } patch_t;
static const patch_t PLAIN = {E_SAWMILL, {0.4f, 0.3f, 0.7f, 0.2f, 0.3f}, {0.02f, 0.3f, 0.7f, 0.3f}, {0.5f}, {0, 3, 1, 0.6f}, 0, {0}, 0, {0}};
static void patch(engine_t *e, int lane, const patch_t *p)
{
    int i;
    word((float)p->engine); word(0); word(1);
    for (i = 0; i < 8; i++) word(p->k[i]);
    for (i = 0; i < 4; i++) word(p->env[i]);
    for (i = 0; i < 4; i++) word(p->mot[i]);
    for (i = 0; i < 4; i++) word(p->arp[i]);
    word((float)p->fx);
    for (i = 0; i < 4; i++) word(p->fxp[i]);
    for (i = 0; i < 5; i++) word(0);
    word(p->mono);
    for (i = 0; i < 2 * SOCKETS; i++) word(p->cable[i]);
    want(nw == PATCH_NUMS, "a sound is as many numbers as it says");
    put(e, PUT_PATCH, lane);
}
static void drum(engine_t *e, int pad, int kind) { word((float)kind); word(0.5f); word(0.5f); word(0.5f); word(0.8f); put(e, PUT_DRUM, pad); }
static void quiet(engine_t *e, double bpm) { CMD(OP_SET, F_METRONOME, 0, 0, 0); CMD(OP_SET, F_SPACE, 0, 0, 0); CMD(OP_TEMPO, bpm, 0, 0, 0); }
static double db(double a, double b) { return 20 * log10((a + 1e-9) / (b + 1e-9)); }

static void band(engine_t *e)               /* something to put through the effects */
{
    int i;
    for (i = 0; i < 16; i += 4) hit(0, i, 2);
    hit(1, 4, 1); hit(1, 12, 1);
    for (i = 0; i < 16; i += 2) hit(2, i, 1);
    put(e, PUT_DRUMS, 0);
    for (i = 0; i < 16; i += 4) { word((float)i); word(3); word(0.7f); word(3); word(0); word(0); word(0); word(0); word(48 + i / 2); word(55); word(60); }
    put(e, PUT_LANE, 0);
    quiet(e, 100);
    CMD(OP_LOOP, 1, 0, 1, 0);
}

static void test_rack(void)
{
    static const char *NAME[RACK_N] = {"distort", "crush", "filter", "ring", "chorus", "phaser", "flanger", "echo", "hall", "stutter", "gate", "width", "transient", "comp", "eq", "drive", "limit"};
    static float dry[SRATE * 12];
    int f, i, n;
    engine_t *e = engine_new();
    band(e);
    got = 0;
    CMD(OP_PLAY, 0, 0, 0, 0);
    run(e, 827 * 3);
    n = got;
    memcpy(dry, left, (size_t)n * sizeof(float));
    printf("FX rack on a small band, held for one bar (peak while held; loudness against dry; back to normal after)\n");
    engine_free(e);
    for (f = 0; f < RACK_N; f++) {
        double d = 0, pk, lv, back = 0;
        e = engine_new();
        band(e);
        got = 0;
        CMD(OP_PLAY, 0, 0, 0, 0);
        run(e, 200);
        if (f < RACK_LIVE) CMD(OP_FX_HELD, 1 << f, 0, 0, 0); else CMD(OP_FX_FINAL, 1 << (f - RACK_LIVE), 0, 0, 0);
        run(e, 827);
        CMD(OP_FX_HELD, 0, 0, 0, 0);
        CMD(OP_FX_FINAL, 0, 0, 0, 0);
        run(e, 827 * 3 - 1027);
        pk = peak(left + 200 * BLOCK, 827 * BLOCK);
        lv = 20 * log10(rms(left + 200 * BLOCK, 827 * BLOCK) / rms(dry + 200 * BLOCK, 827 * BLOCK));
        for (i = 200 * BLOCK; i < 1027 * BLOCK; i++) d += fabs(left[i] - dry[i]) + fabs(right[i] - dry[i]);
        for (i = n - 20000; i < n; i++) back = fmax(back, fabs(left[i] - dry[i]));
        printf("  %-9s %.2f %+5.1f dB  %s%s", NAME[f], pk, lv, back < 0.02 ? "yes" : (f == 7 || f == 8) ? "ringing" : "NO", f % 3 == 2 ? "\n" : "");
        want(sane(left, got), "effect stays in bounds");
        want(d > 100.0 || f == 14, "effect does something");       /* the EQ starts flat */
        want(back < 0.02 || f == 7 || f == 8, "effect lets go cleanly");
        engine_free(e);
    }
    printf("\n");
}

static void test_fx_tape(void)
{
    engine_t *e = engine_new();
    float view[16];
    static float first[SRATE * 6];
    int n, i;
    double worst = 0;
    band(e);
    CMD(OP_SET, F_COUNT_IN, 0, 0, 0);
    CMD(OP_RECORD, 0, 0, 0, 0);
    got = 0;
    run(e, 300);
    CMD(OP_FX_HELD, 1 << 9, 0, 0, 0);
    run(e, 200);
    CMD(OP_FX_HELD, 0, 0, 0, 0);
    run(e, 826 - 500);
    n = got;
    memcpy(first, left, (size_t)n * sizeof(float));
    engine_fetch(e, GET_FX_VIEW, 0, 826 * BLOCK, 16, 0, view);
    printf("Pads on tape, by sixteenth:");
    for (i = 0; i < 16; i++) printf(" %d", (int)view[i]);
    got = 0;
    run(e, 826);
    for (i = 0; i < n; i++) worst = fmax(worst, fabs(left[i] - first[i]));
    printf("\n  recorded %d, live patterns rested: %d; played back, differs from the performance by at most %.4f\n", (int)CMD(OP_TAPE_HAS, 0, 0, 0, 0), !e->drum_on && !e->seq_on, worst);
    want(CMD(OP_TAPE_HAS, 0, 0, 0, 0) == 1 && !e->drum_on, "a lap is recorded and the patterns rest");
    want(view[6] == 512 && view[0] == 0, "held pads are remembered on tape");
    CMD(OP_UNDO, 0, 0, 0, 0);
    engine_fetch(e, GET_FX_VIEW, 0, 826 * BLOCK, 16, 0, view);
    want(view[6] == 0 && CMD(OP_TAPE_HAS, 0, 0, 0, 0) == 0, "undo takes back sound and pads");
    engine_free(e);
}

static void test_speed(void)
{
    static const int LANE_ENGINE[4] = {E_ACID, E_STORM, E_CHOIR, E_SWARM};
    engine_t *e = engine_new();
    int i, j, b, blocks = 827 * 8;
    double t, worst = 0, sum = 0;
    patch_t p = PLAIN;
    band(e);
    for (i = 0; i < DRUMS * STEPS; i++) hit(i / STEPS, i % STEPS, 2);
    put(e, PUT_DRUMS, 0);
    p.k[0] = 0.8f; p.k[1] = 0.6f; p.k[2] = 0.5f; p.k[3] = 0.7f; p.k[4] = 0.8f; p.k[5] = 0.5f; p.k[6] = 0.3f; p.k[7] = 0.6f;
    p.fx = SFX_ECHO; p.fxp[0] = 0.4f; p.fxp[1] = 0.5f; p.fxp[2] = 0.5f; p.fxp[3] = 0.4f;
    patch(e, 0, &p);
    for (j = 0; j < LANES; j++) {
        p.engine = LANE_ENGINE[j];
        p.fx = SFX_CHORUS + j;
        patch(e, 1 + j, &p);
        for (i = 0; i < 16; i += 2) { word((float)i); word(4); word(0.7f); word(2); word(0); word(0); word(0); word(0); for (b = 0; b < 4; b++) word((float)(45 + b * 4 + i % 5)); }
        put(e, PUT_LANE, j);
    }
    for (i = 0; i < PARTS; i++) CMD(OP_PART, i, PF_WIDTH, 0.5, 0);
    CMD(OP_PUMP, 0.8, 0.75, 0, 0);
    CMD(OP_SET, F_SPACE, 0.4, 0, 0);
    sound(e, 0, VOICES16[15], 6, 110);
    clear_steps();
    for (i = 0; i < 16; i++) { kstep(i)[0] = 1; vstep(i)[0] = 1; vstep(i)[1] = 48; }
    engine_put(e, PUT_FAM_STEPS, 0, steps, 2 + 2 * STEPS * 16);
    for (i = 0; i < 12; i++) CMD(OP_NOTE_ON, 40 + i * 3, 0.8, 0, 0);
    CMD(OP_FX_HELD, 0xFFFFFF, 0, 0, 0);
    CMD(OP_FX_FINAL, 0x1F, 0, 0, 0);
    CMD(OP_PLAY, 0, 0, 0, 0);
    for (b = 0; b < blocks; b++) {
        t = seconds_now();
        engine_render_block(e);
        t = seconds_now() - t;
        sum += t;
        worst = fmax(worst, t);
    }
    printf("Speed with everything on at once (12 held notes, 4 tracks of chords, all drums, FAM, 29 effects): %.1f%% of one core, slowest block %.0f%%\n",
           100 * sum / (blocks * (double)BLOCK / SRATE), 100 * worst / ((double)BLOCK / SRATE));
    engine_free(e);
}

static void test_resample(void)
{
    /* a pure tone through the rate converter: what is left after taking the tone away? */
    static float out[96000 * 2];
    double tones[3] = {440, 5000, 15000};
    int q, i, rate;
    for (rate = 48000; rate <= 96000; rate *= 2)
        for (q = 0; q < 3; q++) {
            engine_t *e = engine_new();
            double f = tones[q], c = 0, s = 0, cc = 0, ss = 0, cs = 0, err = 0, sig = 0, a, b, det;
            int n = rate / 2, len = SRATE * 2;
            float *tape = malloc((size_t)len * sizeof(float));
            for (i = 0; i < len; i++) tape[i] = (float)(0.5 * sin(TAU * f * i / SRATE));
            engine_put(e, PUT_TRACK, 0, tape, len);
            CMD(OP_SET, F_SPACE, 0, 0, 0); CMD(OP_SET, F_METRONOME, 0, 0, 0); CMD(OP_LOOP, 0, 0, 4, 0);
            CMD(OP_MIX, 0, 0.8, 0, 0);
            CMD(OP_PLAY, 0, 0, 0, 0);
            resample_setup(rate);
            resample_pull(e, out, rate / 4);
            resample_pull(e, out, n);
            for (i = 0; i < n; i++) { double w = TAU * f * i / rate, x = cos(w), y = sin(w); c += out[2 * i] * x; s += out[2 * i] * y; cc += x * x; ss += y * y; cs += x * y; }
            det = cc * ss - cs * cs; a = (c * ss - s * cs) / det; b = (s * cc - c * cs) / det;
            for (i = 0; i < n; i++) { double w = TAU * f * i / rate, m = a * cos(w) + b * sin(w), d = out[2 * i] - m; err += d * d; sig += m * m; }
            printf("  %5.0f Hz to %d: level %.3f, unwanted %.0f dB\n", f, rate, sqrt(a * a + b * b), 10 * log10(err / sig));
            want(10 * log10(err / sig) < -70, "rate conversion is clean");
            free(tape);
            engine_free(e);
        }
}

/* ---------------------------------------------------------------- new in 0.3 */

static const char *ENGINE_NAMES[E_COUNT] = {"Saw Mill", "Glass", "String", "Pipes", "Sampler", "Draw", "Storm", "Acid", "Swarm", "Choir", "Chopper", "Duo", "Buzzer"};
static double mean(const float *x, int n) { double s = 0; int i; for (i = 0; i < n; i++) s += x[i]; return s / (n ? n : 1); }

/* every sound engine: knobs in the middle and at their ends, single notes and chords */
static void test_engines(void)
{
    static float wave[64], samp[SRATE];
    int g, i, q;
    for (i = 0; i < 64; i++) wave[i] = (float)(i < 20 ? 1.0 : i < 40 ? -0.3 : -0.8);
    for (i = 0; i < SRATE; i++) samp[i] = (float)(0.6 * sin(i * 0.05) * exp(-(i % 11025) / 5000.0));
    printf("Sound engines (one note: loudest 100 ms and lean at low, middle and high; then the worst peak of 60 wild settings)\n");
    for (g = 0; g < E_COUNT; g++) {
        engine_t *e = engine_new();
        patch_t p = PLAIN;
        double worst = 0, lean = 0;
        float m[4];
        p.engine = g;
        engine_put(e, PUT_WAVE, 0, wave, 64);
        engine_put(e, PUT_SLOT_SAMPLE, 0, samp, SRATE);
        for (i = 0; i < 8; i++) p.k[i] = 0.5f;
        if (g == E_SAMPLER) { p.k[0] = 0; p.k[1] = 1; }
        if (g == E_CHOPPER) p.k[3] = 0;
        patch(e, 0, &p);
        printf("  %-9s", ENGINE_NAMES[g]);
        for (i = 36; i <= 84; i += 24) {
            engine_fetch(e, GET_PATCH_LOUDNESS, 0, i, 0, 0, m);
            printf(" %.3f (%+.3f)", m[1], m[3]);
            want(m[0] > 0.01f && m[0] < 2.0f, "a sound is neither silent nor wild");
            want(fabsf(m[3]) < 0.02f, "a sound does not lean off center");
        }
        quiet(e, 120);
        srand(11);
        for (q = 0; q < 60; q++) {
            for (i = 0; i < 8; i++) p.k[i] = (rand() & 3) ? (float)(rand() % 101) / 100 : (float)(rand() & 1);
            for (i = 0; i < 4; i++) { p.env[i] = (float)(rand() % 60) / 100; p.mot[i] = (float)(rand() % 101) / 100; }
            p.env[3] = 0.1f;
            patch(e, 0, &p);
            got = 0;
            CMD(OP_NOTE_ON, 24 + rand() % 80, 1.0, 0, 0);
            if (q & 1) CMD(OP_NOTE_ON, 24 + rand() % 80, 1.0, 0, 0);
            run(e, 60);
            CMD(OP_ALL_OFF, -1, 0, 0, 0);
            run(e, 250);
            want(sane(left, got), "a wild sound stays in bounds");
            worst = fmax(worst, peak(left, got));
            if (fabs(mean(left, 60 * BLOCK)) > lean) lean = fabs(mean(left, 60 * BLOCK));
            want(rms(left + 290 * BLOCK, 20 * BLOCK) < 0.004, "a wild sound ends");
        }
        printf("   wild: peak %.2f, lean %.3f\n", worst, lean);
        engine_free(e);
    }
}

/* the strength of one frequency */
static double tone(const float *x, int n, double f)
{
    double c = 0, s = 0;
    int i;
    for (i = 0; i < n; i++) { double w = 0.5 - 0.5 * cos(TAU * i / n); c += w * x[i] * cos(TAU * f * i / SRATE); s += w * x[i] * sin(TAU * f * i / SRATE); }
    return 4 * sqrt(c * c + s * s) / n;
}

/* Duo: the second wave is where the knob says, distortion does not fold back; and one note at a time */
static void test_duo(void)
{
    engine_t *e = engine_new();
    patch_t p = PLAIN;
    static const float LEAD[8] = {43.5f / 49, 0.5f, 0.86f, 0.68f, 0.3334f, 0.6667f, 0.2f, 0};
    double f = 440 * pow(2, 7 / 12.0), all, rest = 0;
    int i, k;
    p.engine = E_DUO;
    memcpy(p.k, LEAD, sizeof LEAD);
    p.env[0] = 0; p.env[2] = 1; p.env[3] = 0; p.mono = 1;
    patch(e, 0, &p);
    CMD(OP_SET, F_SPACE, 0, 0, 0);
    got = 0;
    CMD(OP_NOTE_ON, 76, 0.8, 0, 0);
    run(e, 400);
    all = rms(left + 60 * BLOCK, 340 * BLOCK);
    printf("Duo, E5 with a pulse 31 half steps above, overtones in dB:");
    for (k = 1; k <= 12; k++) {
        double best = 0, q;
        for (q = -6; q <= 6; q += 0.7) best = fmax(best, tone(left + 60 * BLOCK, 340 * BLOCK, k * f + q));
        printf(" %.0f", 20 * log10(best / (all * 1.414)));
        if (k == 6) want(best > all * 1.0, "the second wave stands out six times as high");
    }
    {   /* everything that is not near an overtone (two waves 2 cents apart beat with each other close by), up to 18 kHz (a Hann window counts each strength 1.5 times) */
        int n = 100 * BLOCK;
        double at, step = (double)SRATE / n;
        for (at = 40; at < 18000; at += step)
            if (fabs(at / f - floor(at / f + 0.5)) * f > 120) rest += pow(tone(left + 60 * BLOCK, n, at), 2) / 2 / 1.5;
    }
    printf("\n  between them %.0f dB\n", 10 * log10(rest / (all * all)));
    want(10 * log10(rest / (all * all)) < -60, "driven hard, and still clean between the overtones");
    /* the same key twice gives the same wave twice: a hammering line must not change its color by chance */
    {
        static float one[40 * BLOCK];
        double apart = 0;
        CMD(OP_ALL_OFF, -1, 0, 0, 0); run(e, 300);
        got = 0; CMD(OP_NOTE_ON, 40, 0.8, 0, 0); run(e, 40);
        memcpy(one, left, sizeof one);
        CMD(OP_NOTE_OFF, 40, 0, 0, 0); run(e, 317);
        got = 0; CMD(OP_NOTE_ON, 40, 0.8, 0, 0); run(e, 40);
        for (i = 0; i < 40 * BLOCK; i++) apart = fmax(apart, fabs(one[i] - left[i]));
        printf("  the same key twice: %.5f apart, loudness %.3f\n", apart, rms(left, 40 * BLOCK));
        want(rms(left, 40 * BLOCK) > 0.01 && apart < 0.002, "every note of Duo starts alike");
        CMD(OP_NOTE_OFF, 40, 0, 0, 0);
    }
    /* a second key takes over, letting it go brings the first one back */
    p.k[1] = 0; p.k[3] = 0; p.k[4] = 0; p.k[2] = 1; p.k[6] = 0;
    CMD(OP_ALL_OFF, -1, 0, 0, 0); run(e, 200);
    patch(e, 0, &p);
    CMD(OP_NOTE_ON, 57, 0.8, 0, 0); run(e, 60);
    got = 0; CMD(OP_NOTE_ON, 69, 0.8, 0, 0); run(e, 200);
    want(tone(left + 60 * BLOCK, 140 * BLOCK, 440) > 20 * tone(left + 60 * BLOCK, 140 * BLOCK, 220), "mono: the new note is alone");
    got = 0; CMD(OP_NOTE_OFF, 69, 0, 0, 0); run(e, 200);
    want(tone(left + 60 * BLOCK, 140 * BLOCK, 220) > 0.02, "mono: the key still down comes back");
    CMD(OP_NOTE_OFF, 57, 0, 0, 0); run(e, 200); got = 0; run(e, 40);
    want(rms(left, 40 * BLOCK) < 0.001, "mono: nothing hangs");
    /* and any other sound can do it */
    for (k = 0; k < E_COUNT; k++) {
        if (k == E_SAMPLER || k == E_CHOPPER || k == E_DRAW) continue;
        p = (patch_t)PLAIN; p.engine = k; p.mono = 1; p.env[3] = 0;
        patch(e, 0, &p);
        for (i = 0; i < 5; i++) { CMD(OP_NOTE_ON, 50 + 3 * i, 0.8, 0, 0); run(e, 9); }
        for (i = 0; i < 5; i++) { CMD(OP_NOTE_OFF, 50 + 3 * ((i * 3) % 5), 0, 0, 0); run(e, 5); }
        run(e, 260); got = 0; run(e, 40);
        want(rms(left, 40 * BLOCK) < 0.002, "mono: nothing hangs, whatever the sound");
    }
    engine_free(e);
}

/* how loud each drum kind is, how long, and where its weight lies */
static void test_drums(void)
{
    static const char *N[DRUM_KINDS] = {"kick", "snare", "hat", "open hat", "clap", "tom", "tick", "bell", "boom", "punch", "knock", "hard", "stomp", "dust kick", "snap", "buzz", "rim", "dust snare", "big snare", "tin hat", "tin open", "crisp hat", "crisp open", "shaker", "ride", "crash", "tambourine", "fingers", "stack", "conga", "clave", "wood", "zap", "blip", "clang", "blast", "fall down", "backwards", "stab", "shout"};
    static float h[SRATE * 8];
    engine_t *e = engine_new();
    int k, i, n;
    printf("Drums (peak, loudest 50 ms, length, share below 150 Hz)\n");
    for (k = 0; k < DRUM_KINDS; k++) {
        double best = 0, sum = 0, low = 0, all = 0, y = 0, w = 1 - exp(-TAU * 150 / SRATE), y2 = 0;
        int last = 0;
        n = engine_fetch(e, GET_DRUM_KIND, k, 500, 500, 500, NULL);
        want(n > 0 && n < SRATE * 8, "a drum has a length");
        engine_fetch(e, GET_DRUM_KIND, k, 500, 500, 500, h);
        for (i = 0; i < n; i++) {
            sum += h[i] * h[i];
            if (i >= 2205) sum -= h[i - 2205] * h[i - 2205];
            best = fmax(best, sum);
            y += w * (h[i] - y); y2 += w * (y - y2);
            low += y2 * y2; all += h[i] * h[i];
            if (fabsf(h[i]) > 0.002f) last = i;
        }
        printf("  %2d %-10s %.2f %.3f %5.2fs %3.0f%%%s", k, N[k], peak(h, n), sqrt(best / 2205), last / (double)SRATE, 100 * low / all, k % 4 == 3 ? "\n" : "");
        want(sane(h, n) && peak(h, n) > 0.1, "a drum sounds");
        want(fabs(mean(h, n)) < 0.01, "a drum does not lean off center");
        want(fabsf(h[n - 1]) < 0.001f, "a drum ends quietly");
    }
    for (k = 0; k < DRUM_KINDS; k++)
        for (i = 0; i < 8; i++) {
            n = engine_fetch(e, GET_DRUM_KIND, k, i & 1 ? 1000 : 0, i & 2 ? 1000 : 0, i & 4 ? 1000 : 0, NULL);
            want(n > 0 && n < SRATE * 8, "a drum at its extremes has a length");
            if (n <= 0 || n >= SRATE * 8) { printf("   (kind %d, corner %d: %d)\n", k, i, n); continue; }
            engine_fetch(e, GET_DRUM_KIND, k, i & 1 ? 1000 : 0, i & 2 ? 1000 : 0, i & 4 ? 1000 : 0, h);
            want(sane(h, n) && peak(h, n) < 1.0, "a drum at its extremes stays in bounds");
        }
    engine_free(e);
}

/* a sound's own effects, on held chords */
static void test_sfx(void)
{
    static const char *N[SFX_COUNT] = {"none", "echo", "chorus", "crush", "sweep", "phaser", "fuzz", "gate", "ring", "talk"};
    static float dry[SRATE * 4];
    int f, i, c;
    double base = 0;
    printf("Effects on a sound (loudness against dry, difference; worst peak of all 16 corners)\n");
    for (f = 0; f < SFX_COUNT; f++) {
        double d = 0, worst = 0, lv;
        engine_t *e = engine_new();
        patch_t p = PLAIN;
        p.fx = f;
        for (i = 0; i < 4; i++) p.fxp[i] = 0.5f;
        quiet(e, 120);
        patch(e, 0, &p);
        got = 0;
        for (i = 0; i < 3; i++) CMD(OP_NOTE_ON, 48 + 4 * i, 0.7, 0, 0);
        run(e, 600);
        CMD(OP_ALL_OFF, -1, 0, 0, 0);
        run(e, 600);
        if (!f) { memcpy(dry, left, (size_t)got * sizeof(float)); base = rms(left, 600 * BLOCK); }
        for (i = 0; i < 600 * BLOCK; i++) d += fabs(left[i] - dry[i]);
        lv = db(rms(left, 600 * BLOCK), base);
        for (c = 0; c < 16; c++) {
            for (i = 0; i < 4; i++) p.fxp[i] = (float)((c >> i) & 1);
            patch(e, 0, &p);
            got = 0;
            for (i = 0; i < 3; i++) CMD(OP_NOTE_ON, 48 + 4 * i, 0.7, 0, 0);
            run(e, 200);
            CMD(OP_ALL_OFF, -1, 0, 0, 0);
            run(e, 100);
            want(sane(left, got), "a sound's effect stays in bounds");
            worst = fmax(worst, peak(left, got));
        }
        printf("  %-7s %+5.1f dB %6.0f  peak %.2f%s", N[f], lv, d, worst, f % 3 == 2 ? "\n" : "");
        want(f == 0 || d > 200, "a sound's effect does something");
        want(lv > -9 && lv < 7, "a sound's effect keeps its loudness");
        engine_free(e);
    }
    printf("\n");
}

/* the second dozen pads: held for one bar, then let go */
static void test_rack2(void)
{
    static const char *N[RACK2_N] = {"riser", "boom", "stop", "back", "freeze", "thin", "pitch", "pump", "talk", "roll", "vinyl", "cut"};
    static float dry[SRATE * 12];
    int f, i, n;
    engine_t *e = engine_new();
    band(e);
    got = 0;
    CMD(OP_PLAY, 0, 0, 0, 0);
    run(e, 827 * 4);
    n = got;
    memcpy(dry, left, (size_t)n * sizeof(float));
    engine_free(e);
    printf("The second dozen pads, held for one bar (peak; loudness against dry; biggest jump against the dry sound's; back to normal after)\n");
    for (f = 0; f < RACK2_N; f++) {
        double d = 0, pk, lv, back = 0, jump = 0, jump0 = 0;
        e = engine_new();
        band(e);
        got = 0;
        CMD(OP_PLAY, 0, 0, 0, 0);
        run(e, 827);
        CMD(OP_FX_HELD, 1 << (RACK_LIVE + f), 0, 0, 0);
        run(e, 827);
        CMD(OP_FX_HELD, 0, 0, 0, 0);
        run(e, 827 * 2);
        pk = peak(left + 827 * BLOCK, 827 * BLOCK);
        lv = db(rms(left + 827 * BLOCK, 827 * BLOCK), rms(dry + 827 * BLOCK, 827 * BLOCK));
        for (i = 827 * BLOCK; i < 1654 * BLOCK; i++) d += fabs(left[i] - dry[i]);
        for (i = 1; i < n; i++) { jump = fmax(jump, fabs(left[i] - left[i - 1])); jump0 = fmax(jump0, fabs(dry[i] - dry[i - 1])); }
        for (i = n - 20000; i < n; i++) back = fmax(back, fabs(left[i] - dry[i]));
        printf("  %-7s %.2f %+6.1f dB  jump %.2f/%.2f  %s%s", N[f], pk, lv, jump, jump0, back < 0.02 ? "yes" : "NO", f % 3 == 2 ? "\n" : "");
        want(sane(left, got), "pad stays in bounds");
        want(d > 100.0, "pad does something");
        want(back < 0.02, "pad lets go cleanly");
        engine_free(e);
    }
}

/* four note tracks: time, length, slides, repeats, the odds, knobs of their own */
static void test_tracks(void)
{
    engine_t *e = engine_new();
    patch_t p = PLAIN;
    int i, n[8] = {0}, bar;
    double sps = SRATE * 15.0 / 125.0, worst = 0;
    quiet(e, 125);
    CMD(OP_LOOP, 0, 0, 4, 0);
    p.env[0] = 0; p.env[3] = 0;
    for (i = 1; i <= LANES; i++) patch(e, i, &p);
    shape(e, 0, 2, 12);                         /* two bars; track A goes round every 12 steps */
    note(0, 60, 1, 0, 0, 0); put(e, PUT_LANE, 0);
    note(4, 62, 1, 0, 2, 0); note(20, 63, 1, 0, 0, 0); put(e, PUT_LANE, 1);    /* three times in one step; one in the second bar */
    note(8, 64, 2, 0, 0, 2); put(e, PUT_LANE, 2);          /* every second time round */
    for (i = 0; i < 32; i++) { word((float)i); word(2); word(0.5f); word(1); word(0); word(0); word(0); word(1); word(65); word(69); word(2); word(i & 1 ? 1.0f : 0.1f); }
    put(e, PUT_LANE, 3);
    nev = 0; only = EV_NOTE; engine_spy = spy;
    CMD(OP_PLAY, 0, 0, 0, 0);
    run(e, (int)(sps * 16 * 8 / BLOCK));
    engine_spy = NULL; only = 0;
    for (i = 0; i < nev; i++) {
        int lane = ev[i].what >> 8;
        double at = ev[i].when / sps;
        if (lane == 0) worst = fmax(worst, fabs(ev[i].when - round(at / 12) * 12 * sps));
        if (lane == 3) worst = fmax(worst, fabs(ev[i].when - round(at) * sps));
        n[lane]++;
        if (lane == 2) { bar = (int)(at / 16); want(bar == 2 || bar == 6, "every second time, on a track"); }
    }
    printf("Tracks over 8 bars: A of 12 steps %d notes, B %d, C %d, D %d; worst error %.1f samples\n", n[0], n[1], n[2], n[3], worst);
    want(n[0] == 11 && n[1] == 16 && n[2] == 2 && n[3] == 256, "each track plays what it should");
    want(worst <= 1.0, "tracks are on time");
    want(e->lane[3].locked && e->lane[3].synth->k[2] != p.k[2], "a step has a knob of its own");
    CMD(OP_STOP, 0, 0, 0, 0);
    want(!e->lane[3].locked && e->lane[3].synth->k[2] == p.k[2], "and gives it back");
    run(e, 200);
    want(rms(left + got - 40 * BLOCK, 40 * BLOCK) < 0.001 || got >= SRATE * 60, "tracks fall silent on stop");
    engine_free(e);
}

/* how high is it? counts the zero crossings of a plain tone */
static double pitch_of(const float *x, int n)
{
    int i, c = 0, first = -1, last = 0;
    for (i = 1; i < n; i++) if (x[i - 1] < 0 && x[i] >= 0) { if (first < 0) first = i; last = i; c++; }
    return c > 1 ? (c - 1) * (double)SRATE / (last - first) : 0;
}

static void test_slides(void)
{
    engine_t *e = engine_new();
    patch_t p = PLAIN;
    double sps = SRATE * 15.0 / 120.0, a, b, c;
    int i, att = 0;
    p.engine = E_ACID;
    p.k[0] = 0.0f; p.k[1] = 0; p.k[2] = 0; p.k[3] = 0.5f; p.k[4] = 0; p.k[5] = 1; p.k[6] = 0.2f; p.k[7] = 0;
    p.env[0] = 0; p.env[2] = 1; p.env[3] = 0;
    quiet(e, 120);
    patch(e, 1, &p);
    note(0, 57, 4, 1, 0, 0); note(4, 69, 4, 0, 0, 0); note(8, 69, 4, 0, 0, 0); note(12, 69, 4, 2, 0, 0);
    put(e, PUT_LANE, 0);
    got = 0;
    nev = 0; engine_spy = spy;
    CMD(OP_PLAY, 0, 0, 0, 0);
    run(e, 690);
    engine_spy = NULL; only = 0;
    a = pitch_of(left + (int)(sps * 2), (int)sps);
    b = pitch_of(left + (int)(sps * 4) + 60, 500);
    c = pitch_of(left + (int)(sps * 6), (int)sps);
    for (i = 0; i < nev; i++) att += ev[i].kind == EV_OFF && ev[i].when < sps * 7;
    printf("Slides: from %.0f Hz over %.0f to %.0f Hz; notes let go by then: %d\n", a, b, c, att);
    want(att == 1, "the first note is let go only after the second has begun");
    want(fabs(a - 220) < 6 && fabs(c - 440) < 10, "the pitches before and after a slide");
    want(b > 225 && b < 432, "the pitch glides");
    want(rms(left + (int)(sps * 12.2), (int)sps) > 1.12 * rms(left + (int)(sps * 8.2), (int)sps), "an accent is louder");
    engine_free(e);
}

/* ---- knobs that move by themselves */
static double bright(const float *x, int n) { double d = 0; int i; for (i = 1; i < n; i++) d += (x[i] - x[i - 1]) * (x[i] - x[i - 1]); return sqrt(d / n) / (rms(x, n) + 1e-9); }
static void test_moves(void)
{
    engine_t *e = engine_new();
    patch_t p = PLAIN;
    double sps = SRATE * 15.0 / 120.0, a, b, c, loud, soft;
    float at4, at12, held, now[MV_COUNT];
    int i;
    quiet(e, 120);
    CMD(OP_LOOP, 0, 0, 4, 0);
    p.k[2] = 0.3f; p.k[1] = 0; p.env[0] = 0; p.env[2] = 1; p.env[3] = 0;
    patch(e, 1, &p);
    note(0, 45, 16, 0, 0, 0); put(e, PUT_LANE, 0);
    word(2); for (i = 0; i < MOVE_POINTS; i++) word(i < 64 ? i / 63.0f : -1);                       /* the filter opens over the bar */
    word(MV_PART); for (i = 0; i < MOVE_POINTS; i++) word(i >= 32 && i < 40 ? 0.2f : -1);           /* and half way a dip in the loudness */
    put(e, PUT_MOVES, 0);
    got = 0;
    CMD(OP_PLAY, 0, 0, 0, 0);
    run(e, (int)(sps * 4 / BLOCK)); at4 = e->lane[0].synth->k[2];
    run(e, (int)(sps * 8 / BLOCK)); at12 = e->lane[0].synth->k[2];
    run(e, (int)(sps * 4 / BLOCK) - 8);
    a = bright(left + (int)(sps * 2), (int)sps); b = bright(left + (int)(sps * 14), (int)sps);
    loud = rms(left + (int)(sps * 6.5), (int)sps); soft = rms(left + (int)(sps * 8.5), (int)sps);
    printf("Moving knobs: the filter at 0.3, moved to %.2f after a quarter of the bar and to %.2f after three; %.1f times brighter at the end; the dip is %.1f dB\n", at4, at12, b / a, db(soft, loud));
    want(fabsf(at4 - 0.25f) < 0.02f && fabsf(at12 - 0.75f) < 0.02f, "a movement is where it should be");
    want(b > 2 * a, "and it can be heard");
    want(fabs(db(soft, loud) + 24) < 3, "a part's loudness moves as well");
    engine_fetch(e, GET_MOVING, 0, 0, 0, 0, now);
    want(now[2] > 0.9f && now[3] < 0 && now[MV_PART] < 0, "the app is told which knobs are on the move");
    CMD(OP_GRAB, 0, 2, 1, 0);                   /* a finger on the knob: the movement waits */
    run(e, 200); held = e->lane[0].synth->k[2];
    CMD(OP_GRAB, 0, 2, 0, 0);
    want(held == p.k[2], "a hand is stronger than the movement");
    p.k[3] = 0.9f; patch(e, 1, &p);             /* another knob can still be turned */
    run(e, 30);
    want(e->lane[0].synth->k[3] == 0.9f && e->lane[0].synth->k[2] != p.k[2], "the others can still be turned");
    CMD(OP_STOP, 0, 0, 0, 0);
    run(e, 40);
    want(e->lane[0].synth->k[2] == p.k[2] && !e->lane[0].moving, "after stop every knob is back in its place");
    /* a step that holds on to the same knob wins for as long as it lasts */
    for (i = 0; i < 16; i += 8) { word((float)i); word(1); word(0.8f); word(8); word(0); word(0); word(0); word(i ? 1 : 0); word(45); if (i) { word(2); word(0.05f); } }
    put(e, PUT_LANE, 0);
    CMD(OP_SEEK, 0, 0, 0, 0);
    CMD(OP_PLAY, 0, 0, 0, 0);
    run(e, (int)(sps * 10 / BLOCK)); c = e->lane[0].synth->k[2];
    run(e, (int)(sps * 9 / BLOCK));
    want(fabs(c - 0.05) < 1e-6 && e->lane[0].synth->k[2] > 0.06f, "a step's own knob goes before the movement, until the next step");
    want(sane(left, got), "no nonsense");
    engine_free(e);
}

/* the longest stretch, in samples, that is quieter than `level` */
static int gap_in(const float *x, int n, float level)
{
    int i, run = 0, best = 0;
    for (i = 0; i < n; i++) {
        run = fabsf(x[i]) < level ? run + 1 : 0;
        if (run > best) best = run;
    }
    return best;
}

/* Buzzer, and notes that are tied: the tone goes on and only its pitch changes */
static void test_buzz(void)
{
    engine_t *e = engine_new();
    patch_t p = PLAIN;
    static const float BEE[8] = {0.5f, 0, 0.5f, 0, 0, 0.8f, 0.1f, 0};
    double f = 440 * pow(2, 7 / 12.0), all, rest = 0, at, sharp, step;
    int i, k;
    p.engine = E_BUZZ;
    memcpy(p.k, BEE, sizeof BEE);
    p.env[0] = 0; p.env[2] = 1; p.env[3] = 0; p.mono = 2;
    patch(e, 0, &p);
    CMD(OP_SET, F_SPACE, 0, 0, 0);
    got = 0; CMD(OP_NOTE_ON, 76, 0.8, 0, 0); run(e, 300);
    all = rms(left + 60 * BLOCK, 200 * BLOCK);
    step = SRATE / (100.0 * BLOCK);
    for (at = 40; at < 18000; at += step)
        if (fabs(at / f - floor(at / f + 0.5)) * f > 30) rest += pow(tone(left + 60 * BLOCK, 100 * BLOCK, at), 2) / 2 / 1.5;
    printf("Buzzer at E5: loudness %.3f, between the overtones %.0f dB\n", all, 10 * log10(rest / (all * all)));
    want(10 * log10(rest / (all * all)) < -60, "the buzzer has nothing between its overtones");
    /* tied: no dip where the second key takes over, and only the new pitch is left */
    got = 0; CMD(OP_NOTE_ON, 81, 0.8, 0, 0); CMD(OP_NOTE_OFF, 76, 0, 0, 0); run(e, 200);
    k = gap_in(left, 30 * BLOCK, (float)all * 0.25f);
    printf("  tied: quiet for %d samples at the most\n", k);
    want(k < 100, "tied: no gap between two notes");
    want(tone(left + 60 * BLOCK, 100 * BLOCK, 880) > 10 * tone(left + 60 * BLOCK, 100 * BLOCK, f), "tied: the new pitch is alone");
    /* a second key over a held one, and back */
    got = 0; CMD(OP_NOTE_ON, 69, 0.8, 0, 0); run(e, 100); CMD(OP_NOTE_OFF, 69, 0, 0, 0); run(e, 200);
    want(tone(left + 160 * BLOCK, 100 * BLOCK, 880) > 0.02, "tied: the key still held comes back");
    CMD(OP_NOTE_OFF, 81, 0, 0, 0); run(e, 200); got = 0; run(e, 40);
    want(rms(left, 40 * BLOCK) < 0.001, "tied: nothing hangs");
    /* a flat battery drags the pitch down */
    p.k[3] = 1; patch(e, 0, &p);
    got = 0; CMD(OP_NOTE_ON, 69, 0.8, 0, 0); run(e, 600);
    for (sharp = 0, at = 380, all = 0; at < 450; at += 1) if (tone(left + 400 * BLOCK, 190 * BLOCK, at) > all) { all = tone(left + 400 * BLOCK, 190 * BLOCK, at); sharp = at; }
    printf("  flat battery: A4 sags to %.0f Hz\n", sharp);
    want(sharp > 385 && sharp < 420, "a flat battery sags by about a step");
    CMD(OP_NOTE_OFF, 69, 0, 0, 0);
    /* written music: full-length neighbors are tied, the same key twice is struck twice */
    for (k = 0; k < 2; k++) {
        static const int TUNE[2][4] = {{69, 72, 76, 72}, {69, 69, 69, 69}};
        engine_free(e);
        e = engine_new();
        p.k[3] = 0;
        quiet(e, 120);
        patch(e, 1, &p);
        for (i = 0; i < 4; i++) note(i * 4, TUNE[k][i], 4, 0, 0, 0);
        put(e, PUT_LANE, 0);
        got = 0;
        CMD(OP_PLAY, 0, 0, 0, 0);
        run(e, 600);
        i = gap_in(left + 30 * BLOCK, 480 * BLOCK, 0.01f);
        printf("  written, %s: longest silence %.0f ms\n", k ? "the same key four times" : "four different keys", i * 1000.0 / SRATE);
        want(k ? i > 1000 : i < 200, "written notes are tied when they differ and struck when they repeat");
    }
    engine_free(e);
}

static void test_arp(void)
{
    static const double LEN[ARP_RATES] = {4, 2, 4.0 / 3, 1, 2.0 / 3, 0.5};
    int rate, mode, i;
    printf("Arpeggio, notes in two beats by hand and by the pattern:");
    for (rate = 0; rate < ARP_RATES; rate++) {
        engine_t *e = engine_new();
        patch_t p = PLAIN;
        double sps = SRATE * 15.0 / 120.0, worst = 0;
        int hand, pat;
        quiet(e, 120);
        p.arp[0] = ARP_UP; p.arp[1] = (float)rate;
        patch(e, 0, &p); patch(e, 1, &p);
        run(e, 7);
        nev = 0; only = EV_ARP; engine_spy = spy;
        CMD(OP_NOTE_ON, 60, 0.8, 0, 0); CMD(OP_NOTE_ON, 64, 0.8, 0, 0);
        run(e, 343);
        hand = nev;
        for (i = 1; i < nev; i++) worst = fmax(worst, fabs((double)(ev[i].when - ev[0].when) - i * LEN[rate] * sps));
        CMD(OP_ALL_OFF, 0, 0, 0, 0);
        run(e, 100);
        nev = 0;
        for (i = 0; i < 2; i++) { word((float)(i * 8)); word(3); word(0.8f); word(8); word(0); word(0); word(0); word(0); word(48); word(52); word(55); }
        put(e, PUT_LANE, 0);
        CMD(OP_PLAY, 0, 0, 0, 0);
        run(e, 343);
        for (i = 0, pat = 0; i < nev; i++) pat += ev[i].what == 0;
        printf(" %d/%d", hand, pat);
        want(hand == (int)ceil(8 / LEN[rate] - 1e-9), "an arpeggio by hand keeps its pace");
        want(worst <= 1.5, "an arpeggio is on time");
        want(pat == hand, "an arpeggio from the pattern");
        engine_spy = NULL; only = 0;
        engine_free(e);
    }
    printf("\n  orders of C E G over two octaves:");
    for (mode = ARP_UP; mode <= ARP_CHORD; mode++) {
        engine_t *e = engine_new();
        patch_t p = PLAIN;
        int seen[8], ns = 0;
        quiet(e, 120);
        p.arp[0] = (float)mode; p.arp[2] = 2;
        patch(e, 0, &p);
        CMD(OP_NOTE_ON, 67, 0.8, 0, 0); CMD(OP_NOTE_ON, 60, 0.8, 0, 0); CMD(OP_NOTE_ON, 64, 0.8, 0, 0);
        for (i = 0; i < 400 && ns < 8; i++) {
            uint32_t c = e->live.arp.count;
            run(e, 1);
            if (e->live.arp.count != c) seen[ns++] = e->live.arp.non == 1 ? e->live.arp.on[0] : 100 + e->live.arp.non;
        }
        printf("  %d:", mode);
        for (i = 0; i < ns; i++) printf(" %d", seen[i]);
        if (mode == ARP_UP) want(seen[0] == 60 && seen[1] == 64 && seen[2] == 67 && seen[3] == 72 && seen[5] == 79 && seen[6] == 60, "up");
        if (mode == ARP_DOWN) want(seen[0] == 79 && seen[1] == 76 && seen[5] == 60, "down");
        if (mode == ARP_BOTH) want(seen[5] == 79 && seen[6] == 76, "up and down");
        if (mode == ARP_ORDER) want(seen[0] == 67 && seen[1] == 60 && seen[2] == 64, "as played");
        if (mode == ARP_CHORD) want(seen[0] == 103, "all at once");
        engine_free(e);
    }
    printf("\n");
}

/* a song: the right pattern in the right bar, parts that rest, sweeps and endings, and an end */
static void songbar(int pat, int sweep, int end, int off, int at, int of, int section)
{
    word((float)pat); word((float)sweep); word((float)end); word((float)off); word((float)at); word((float)of); word((float)section);
}
static void test_song(void)
{
    engine_t *e = engine_new();
    int i, bar, n[8][3] = {{0}}, over = 0, sections = 0;
    double sps = SRATE * 15.0 / 120.0, r[8];
    float notes[NOTICES];
    quiet(e, 120);
    CMD(OP_LOOP, 0, 0, 4, 0);
    hit(0, 0, 1); hit(0, 8, 1); put(e, PUT_DRUMS, 0);
    for (i = 0; i < 16; i++) hit(2, i, 1);
    for (i = 0; i < 4; i++) hit(4, 16 + i, 1);
    put(e, PUT_DRUMS, 5);
    shape(e, 5, 2, 0);
    for (i = 0; i < 16; i += 2) note(i, 48, 2, 0, 0, 0);
    put(e, PUT_LANE, 0);
    for (i = 0; i < 32; i += 2) note(i, 48, 2, 0, 0, 0);
    put(e, PUT_LANE, 5 * LANES);
    songbar(0, 0, 0, 1 << PT_DRUMS, 0, 1, 0);                      /* no drums */
    songbar(5, SWEEP_OPEN, END_FILL | END_CUT | END_CRASH, 0, 0, 3, 1);
    songbar(5, SWEEP_OPEN, END_FILL | END_CUT | END_CRASH, 0, 1, 3, 1);
    songbar(5, SWEEP_OPEN, END_FILL | END_CUT | END_CRASH, 0, 2, 3, 1);
    songbar(0, 0, END_ROLL | END_RISE, 1 << PT_A, 0, 2, 2);
    songbar(0, 0, END_ROLL | END_RISE, 1 << PT_A, 1, 2, 2);
    put(e, PUT_SONG, 0);
    CMD(OP_SONG_ON, 1, 0, 0, 0);
    got = 0; nev = 0; engine_spy = spy;
    CMD(OP_PLAY, 0, 0, 0, 0);
    run(e, (int)(sps * 16 * 7 / BLOCK));
    engine_spy = NULL;
    for (i = 0; i < nev; i++) {
        bar = (int)((ev[i].when + 1) / (16 * sps));
        if (bar < 8 && ev[i].kind == EV_DRUM) n[bar][0]++;
        if (bar < 8 && ev[i].kind == EV_NOTE) n[bar][1]++;
        if (bar < 8 && ev[i].kind == EV_ROLL) n[bar][2]++;
        if (ev[i].kind == EV_CRASH) want(bar == 4, "the crash opens the next section");
    }
    for (bar = 0; bar < 7; bar++) r[bar] = rms(left + (int)(bar * 16 * sps), (int)(16 * sps) - 200);
    printf("A song of 6 bars, bar by bar: drums");
    for (bar = 0; bar < 7; bar++) printf(" %d", n[bar][0]);
    printf(", notes");
    for (bar = 0; bar < 7; bar++) printf(" %d", n[bar][1]);
    printf(", fills and rolls");
    for (bar = 0; bar < 7; bar++) printf(" %d", n[bar][2]);
    want(n[0][0] == 0 && n[1][0] == 16 && n[2][0] == 4 && n[3][0] == 16 && n[4][0] == 2 && n[6][0] == 0, "patterns count from the start of their section, and the drums rest");
    want(n[0][1] == 8 && n[1][1] == 8 && n[4][1] == 0, "a track rests");
    want(n[3][2] == 7 && n[4][2] >= 4 && n[5][2] > n[4][2], "a fill, and a roll that grows");
    want(peak(left + (int)((3 * 16 + 13.3) * sps), (int)(2.5 * sps)) < 0.003, "a held breath before the next section");
    engine_fetch(e, GET_NOTICES, 0, 0, 0, 0, notes);
    for (i = 0; i < NOTICES; i++) { over += notes[i] == N_SONG_END; sections += notes[i] == N_SECTION; }
    printf("\n  loudness");
    for (bar = 0; bar < 7; bar++) printf(" %.3f", r[bar]);
    printf("; sections announced %d, end announced %d, stopped %d\n", sections, over, !CMD(OP_GET, F_PLAYING, 0, 0, 0));
    want(over == 1 && sections >= 3 && !CMD(OP_GET, F_PLAYING, 0, 0, 0), "a song ends by itself");
    /* the same song from the middle */
    CMD(OP_SEEK, 2 * 16 * sps, 0, 0, 0);
    nev = 0; only = EV_DRUM; engine_spy = spy;
    CMD(OP_PLAY, 0, 0, 0, 0);
    run(e, 40);
    engine_spy = NULL; only = 0;
    want(CMD(OP_GET, F_PATTERN, 0, 0, 0) == 5 && nev >= 1 && ev[0].what == 4, "a song can start in the middle");
    engine_free(e);
}

/* the pump: held notes give way when the kick lands, and come back */
static void test_pump(void)
{
    engine_t *e = engine_new();
    patch_t p = PLAIN;
    double sps = SRATE * 15.0 / 120.0, deep, back, plain;
    int i;
    quiet(e, 120);
    CMD(OP_LOOP, 1, 0, 1, 0);
    p.env[0] = 0; p.env[2] = 1;
    p.k[1] = 1;
    patch(e, 1, &p);
    for (i = 0; i < 16; i += 4) hit(0, i, 1);
    put(e, PUT_DRUMS, 0);
    note(0, 57, 16, 0, 0, 0); put(e, PUT_LANE, 0);
    CMD(OP_PART, PT_DRUMS, PF_MUTE, 1, 0);
    CMD(OP_PLAY, 0, 0, 0, 0);
    got = 0; run(e, 690);
    plain = rms(left + (int)(4.2 * sps), 1000);
    CMD(OP_PUMP, 0.9, 1.0, 0, 0);
    run(e, 690);
    got = 0; run(e, 690);
    deep = 1; back = 0;
    for (i = 0; i < 64; i++) {
        double x = rms(left + (int)((4 + i * 4 / 64.0) * sps), 400);
        if (i < 32) deep = fmin(deep, x); else back = fmax(back, x);
    }
    printf("Pump at 90%%: down to %.0f%%, back up to %.0f%%\n", 100 * deep / plain, 100 * back / plain);
    want(deep < 0.25 * plain && back > 0.85 * plain, "the pump breathes");
    engine_free(e);
}

/* parts: faders, balance, width; and one by one they add up to the whole */
static void test_parts(void)
{
    static float whole[SRATE * 3], sum[SRATE * 3];
    static int16_t pcm[BLOCK * 2 * 1000];
    engine_t *e = engine_new();
    double a, b, mono, wide, worst = 0;
    patch_t glass = PLAIN;
    int i, p, blocks = 700;
    band(e);
    glass.engine = E_GLASS;             /* (no chance in it: the same every time) */
    patch(e, 1, &glass);
    CMD(OP_PART, PT_DRUMS, PF_MUTE, 1, 0);
    CMD(OP_PLAY, 0, 0, 0, 0);
    CMD(OP_SET, F_MASTER, 0.6, 0, 0);
    run(e, 827); got = 0; run(e, 827); a = rms(left, got);
    CMD(OP_PART, PT_A, PF_LEVEL, 0.4, 0); run(e, 827); got = 0; run(e, 827); b = rms(left, got);
    printf("Parts: half the fader is %.1f dB", db(b, a));
    want(fabs(db(b, a) + 12) < 0.5, "a fader at half");
    CMD(OP_PART, PT_A, PF_LEVEL, 0.8, 0); CMD(OP_PART, PT_A, PF_PAN, 1, 0); run(e, 827); got = 0; run(e, 827);
    want(rms(left, got) < 0.001 && rms(right, got) > 0.8 * a, "all the way to one side");
    CMD(OP_PART, PT_A, PF_PAN, 0, 0); CMD(OP_PART, PT_A, PF_WIDTH, 1, 0); run(e, 827); got = 0; run(e, 827);
    for (i = 0, mono = wide = 0; i < got; i++) { mono += (left[i] + right[i]) * (left[i] + right[i]) / 4; wide += (left[i] - right[i]) * (left[i] - right[i]) / 4; }
    printf(", at full width the sides carry %.0f%% and the middle keeps %+.1f dB", 100 * sqrt(wide / mono), db(sqrt(mono / got), a));
    want(wide > 0.02 * mono && fabs(db(sqrt(mono / got), a)) < 0.3, "wide, and still whole on a phone speaker");
    engine_free(e);
    /* exported part by part (master low, so nothing is squeezed) */
    e = engine_new();
    band(e);
    patch(e, 1, &glass);
    CMD(OP_SET, F_MASTER, 0.4, 0, 0);
    CMD(OP_PUMP, 0.7, 0.75, 0, 0);
    memset(sum, 0, sizeof sum);
    for (p = -1; p < PARTS; p++) {
        CMD(OP_SET, F_SOLO, p < 0 ? 0 : 1 << p, 0, 0);
        CMD(OP_EXPORT_BEGIN, 0, 0, 0, 0);
        engine_export_pcm(e, pcm, blocks);
        CMD(OP_EXPORT_END, 0, 0, 0, 0);
        for (i = 0; i < blocks * BLOCK; i++) { float x = pcm[2 * i] / 32767.0f; if (p < 0) whole[i] = x; else sum[i] += x; }
    }
    for (i = 0; i < blocks * BLOCK; i++) worst = fmax(worst, fabs(whole[i] - sum[i]));
    printf("\n  exported one by one they add up to the whole within %.4f (its peak is %.2f)\n", worst, peak(whole, blocks * BLOCK));
    want(worst < 0.01, "parts add up");
    engine_free(e);
}

/* the same song twice, with something else played in between: chance and slow
 * waves included, it has to come out the same */
static void test_same(void)
{
    static int16_t one[BLOCK * 2 * 700], two[BLOCK * 2 * 700];
    static float sum[SRATE * 3];
    static const int WHAT[5] = {E_DUO, E_BUZZ, E_SWARM, E_ACID, E_STRING};
    engine_t *e = engine_new();
    int i, k, p, blocks = 700, diff = 0;
    double worst = 0;
    band(e);
    CMD(OP_SET, F_MASTER, 0.35, 0, 0);
    for (k = 0; k < LANES; k++) {           /* and knobs that move */
        static const int KNOB[4] = {2, 9, 17, MV_PART};
        word((float)KNOB[k]);
        for (i = 0; i < MOVE_POINTS; i++) word(i % 50 < 9 ? -1.0f : 0.5f + 0.4f * sinf(i * 0.2f));
        put(e, PUT_MOVES, k);
    }
    for (k = 0; k < 5; k++) {
        patch_t s = PLAIN;
        s.engine = WHAT[k];
        s.mot[1] = 0.3f;
        s.mot[2] = 0.4f;
        for (i = 0; i < SOCKETS; i++) { s.cable[2 * i] = (float)(1 + (i + 2 * k) % (SRC_COUNT - 1)); s.cable[2 * i + 1] = i % 2 ? 0.3f : -0.2f; }
        patch(e, 1 + k % 4, &s);
        CMD(OP_SET, F_SOLO, 0, 0, 0);
        CMD(OP_EXPORT_BEGIN, 0, 0, 0, 0);
        engine_export_pcm(e, one, blocks);
        CMD(OP_EXPORT_END, 0, 0, 0, 0);
        for (i = 0; i < 6; i++) {           /* some playing about, with an echo left hanging */
            CMD(OP_NOTE_ON, 50 + 5 * i, 0.8, 0, 0);
            CMD(OP_FX_HELD, 1 << (7 + i), 0, 0, 0);
            run(e, 37);
            CMD(OP_NOTE_OFF, 50 + 5 * i, 0, 0, 0);
        }
        CMD(OP_FX_HELD, 0, 0, 0, 0);
        CMD(OP_EXPORT_BEGIN, 0, 0, 0, 0);
        engine_export_pcm(e, two, blocks);
        CMD(OP_EXPORT_END, 0, 0, 0, 0);
        for (i = 0; i < blocks * BLOCK * 2; i++) diff += one[i] != two[i];
        memset(sum, 0, sizeof sum);
        for (p = 0; p < PARTS; p++) {
            CMD(OP_SET, F_SOLO, 1 << p, 0, 0);
            CMD(OP_EXPORT_BEGIN, 0, 0, 0, 0);
            engine_export_pcm(e, two, blocks);
            CMD(OP_EXPORT_END, 0, 0, 0, 0);
            for (i = 0; i < blocks * BLOCK; i++) sum[i] += two[2 * i] / 32767.0f;
        }
        for (i = 0; i < blocks * BLOCK; i++) worst = fmax(worst, fabs(one[2 * i] / 32767.0f - sum[i]));
    }
    printf("Exported twice: %d of %d numbers differ; in parts it is off by %.4f at most\n", diff, 5 * blocks * BLOCK * 2, worst);
    want(diff == 0, "the same song, the same file");
    want(worst < 0.01, "parts add up whatever makes the sound");
    engine_free(e);
}

/* ... and with everything that sits between the sounds and the way out: each effect,
 * the pump, sweeps, held breaths, risers, finishing effects. In between the same song
 * plays and is stopped somewhere, each time at a worse moment. */
static void test_same_mix(void)
{
    static int16_t one[BLOCK * 2 * 900], two[BLOCK * 2 * 900];
    engine_t *e = engine_new();
    int i, k, blocks = 900, diff[SFX_COUNT] = {0}, all = 0, most = 0;
    band(e);
    CMD(OP_TEMPO, 170, 0, 0, 0);
    CMD(OP_LOOP, 0, 0, 4, 0);
    CMD(OP_SET, F_MASTER, 0.35, 0, 0);
    CMD(OP_SET, F_SPACE, 0.4, 0, 0);
    CMD(OP_PUMP, 0.9, 1.0, 0, 0);
    CMD(OP_FX_FINAL, 0x1F, 0, 0, 0);
    songbar(0, SWEEP_OPEN, END_FILL | END_CUT | END_CRASH, 0, 0, 1, 0);
    songbar(0, SWEEP_CLOSE, END_ROLL | END_RISE, 0, 0, 1, 1);
    songbar(0, 0, 0, 0, 0, 1, 2);
    put(e, PUT_SONG, 0);
    CMD(OP_SONG_ON, 1, 0, 0, 0);
    {   /* and a wall full of chance */
        static const int WHAT[] = {WM_OUT, WM_CLOCK, WM_DICE, WM_SCALE, WM_WAVE, WM_NOISE, WM_GRAINS, WM_TIDE, WM_ROOM, WM_ECHO, WM_STRING, WM_LISTEN, WM_MIX, WM_STEPS, WM_WIDE};
        float wf[1 + 15 * WALL_NUMS] = {15}, *w = wf + 1;
        for (k = 0; k < 15; k++, w += WALL_NUMS) {
            w[0] = (float)(k + 1); w[1] = (float)WHAT[k];
            for (i = 0; i < WALL_KNOBS; i++) w[2 + i] = 0.5f;
            for (i = 0; i < WALL_IN; i++) {
                w[2 + WALL_KNOBS + WALL_DATA + 2 * i] = (float)(((k * 7 + i * 3 + 4) % 15) * 16 + i % 3);
                w[3 + WALL_KNOBS + WALL_DATA + 2 * i] = 0.5f;
            }
            if (k == 0) w[2 + WALL_KNOBS + WALL_DATA] = 12 * 16;
        }
        memcpy(words, wf, sizeof wf); nw = 1 + 15 * WALL_NUMS;
        put(e, PUT_WALL, 0);
        CMD(OP_WALL_ON, 1, 0, 0, 0);
    }
    for (k = 0; k < SFX_COUNT; k++) {
        patch_t s = PLAIN;
        s.fx = k;
        s.fxp[0] = 0.4f; s.fxp[1] = 0.6f; s.fxp[2] = 0.5f; s.fxp[3] = 0.6f;
        for (i = 0; i <= LANES; i++) patch(e, i, &s);
        CMD(OP_EXPORT_BEGIN, 0, 0, 0, 0);
        engine_export_pcm(e, one, blocks);
        CMD(OP_EXPORT_END, 0, 0, 0, 0);
        CMD(OP_SEEK, 0, 0, 0, 0);
        CMD(OP_PLAY, 0, 0, 0, 0);
        run(e, 3 + 61 * k);
        CMD(OP_NOTE_ON, 50 + k, 0.8, 0, 0);
        run(e, 2);
        CMD(OP_EXPORT_BEGIN, 0, 0, 0, 0);
        engine_export_pcm(e, two, blocks);
        CMD(OP_EXPORT_END, 0, 0, 0, 0);
        CMD(OP_NOTE_OFF, 50 + k, 0, 0, 0);
        for (i = 0; i < blocks * BLOCK * 2; i++) {
            diff[k] += one[i] != two[i];
            most = abs(one[i] - two[i]) > most ? abs(one[i] - two[i]) : most;
        }
        all += diff[k];
    }
    printf("  with every effect, the pump, sweeps and finishing effects:");
    for (k = 0; k < SFX_COUNT; k++) printf(" %d", diff[k]);
    printf(" differ, by %d at most\n", most);
    want(all == 0, "the same song, the same file, whatever was playing before");
    want(CMD(OP_GET, F_WALL_ON, 0, 0, 0) == 1, "(with a wall full of chance)");
    engine_free(e);
}

/* -------------------------------------------------------------- the wall */

typedef struct { int kind; float k[WALL_KNOBS]; struct { int from, out; float pull; } in[WALL_IN]; float d[WALL_DATA]; } hang_t;
#define NO {-1, 0, 0}
static void hang(engine_t *e, const hang_t *h, int n)
{
    int i, j;
    word((float)n);
    for (i = 0; i < n; i++) {
        word((float)(i + 1)); word((float)h[i].kind);
        for (j = 0; j < WALL_KNOBS; j++) word(h[i].k[j]);
        for (j = 0; j < WALL_DATA; j++) word(h[i].d[j]);
        for (j = 0; j < WALL_IN; j++) {
            word(h[i].in[j].pull != 0.0f ? (float)(h[i].in[j].from * 16 + h[i].in[j].out) : -1.0f);
            word(h[i].in[j].pull);
        }
        word(0);
    }
    put(e, PUT_WALL, 0);
}
/* the pitch of a tone, by counting how often it comes up through the middle */
static double tone_of(const float *x, int n)
{
    int i, ups = 0;
    double first = 0, last = 0;
    for (i = 1; i < n; i++)
        if (x[i - 1] <= 0 && x[i] > 0) {
            double at = i - 1 + x[i - 1] / (x[i - 1] - x[i]);
            if (!ups++) first = at;
            last = at;
        }
    return ups > 1 ? (ups - 1) * SRATE / (last - first) : 0;
}
static double jump(const float *x, int n) { double j = 0; int i; for (i = 1; i < n; i++) j = fmax(j, fabs(x[i] - x[i - 1])); return j; }

static void test_wall(void)
{
    engine_t *e = engine_new();
    int i, j, k;
    double f, a, b, c;
    quiet(e, 120);
    CMD(OP_SET, F_MASTER, 0.8, 0, 0);
    CMD(OP_WALL_ON, 1, 0, 0, 0);
    printf("The wall\n");
    {   /* keys play a wave through a filter; an envelope opens it */
        hang_t h[] = {
            {WM_OUT, {0.8f}, {{5, 0, 1}}},
            {WM_NOTES, {0, 0, 0}, {NO}},
            {WM_WAVE, {0.5f, 0.5f, 0.5f, 0}, {{1, 0, 1}}},
            {WM_ENVELOPE, {0, 0.5f, 0.8f, 0.1f}, {{1, 1, 1}}},
            {WM_FILTER, {0.5f, 0.1f, 0}, {{2, 1, 1}, {3, 0, 3}}},
            {WM_LEVEL, {0.8f}, {{4, 0, 1}, {3, 0, 1}}},
        };
        hang(e, h, 6);
        got = 0; run(e, 100);
        want(peak(left, got) < 1e-4, "a wall nobody plays is silent");
        for (i = 0; i < 4; i++) {
            static const int NOTE[4] = {45, 57, 69, 81};
            CMD(OP_WALL_NOTE, NOTE[i], 0.8, 0, 0);
            run(e, 40);
            got = 0; run(e, 200);
            f = tone_of(left, got);
            a = rms(left, got);
            printf("  note %d: %.2f Hz (%.1f cents off), loudness %.3f\n", NOTE[i], f, 1200 * log2(f / (440 * pow(2, (NOTE[i] - 69) / 12.0))), a);
            want(fabs(1200 * log2(f / (440 * pow(2, (NOTE[i] - 69) / 12.0)))) < 3, "a key gives its pitch");
            want(a > 0.05 && a < 0.5, "a wall is as loud as other sounds");
            CMD(OP_WALL_NOTE, NOTE[i], 0, 0, 0);
            run(e, 250);
            got = 0; run(e, 100);
            want(rms(left, got) < 0.003, "and is silent again when the key goes up");
        }
    }
    {   /* changing something while a steady tone sounds: no click, and the wave goes on */
        hang_t h[] = {
            {WM_OUT, {0.8f}, {{2, 0, 1}}},
            {WM_WAVE, {0.5f, 0.5f, 0.5f, 0}, {NO}},
            {WM_ECHO, {0.7f, 0.5f, 0.0f}, {{1, 0, 1}}},
            {WM_ROOM, {0.5f, 0.5f, 0.5f}, {NO}},
        };
        hang(e, h, 3);
        run(e, 200);
        got = 0; run(e, 50);
        a = jump(left, got);
        got = 0;
        for (i = 0; i < 20; i++) {
            hang(e, h, 3 + (i & 1));
            run(e, 7);
        }
        printf("  changed 20 times while a tone sounds: biggest step %.4f (the tone's own %.4f)\n", jump(left, got), a);
        want(jump(left, got) < 2.0 * a, "changing the wall does not click");
        got = 0; run(e, 40);
        want(peak(left, got) > 0.2, "and the tone is still there");
        CMD(OP_WALL_ON, 0, 0, 0, 0);
        got = 0; run(e, 20);
        want(jump(left, got) < 2.0 * a && peak(left + 10 * BLOCK, 10 * BLOCK) < 1e-6, "turned off it is silent, without a click");
        CMD(OP_WALL_ON, 1, 0, 0, 0);
    }
    {   /* the clock drives the steps, in time with the drums, in the key's scale */
        static const float UP[8] = {0, 2 / 14.0f, 4 / 14.0f, 5 / 14.0f, 7 / 14.0f, 9 / 14.0f, 11 / 14.0f, 1};
        static const int WANT[8] = {48, 52, 55, 57, 60, 64, 67, 72};
        hang_t h[] = {
            {WM_OUT, {0.8f}, {{3, 0, 1}}},
            {WM_CLOCK, {0}, {NO}},
            {WM_STEPS, {1, 0.5f}, {{1, 3, 1}, {1, 0, 1}}},
            {WM_LEVEL, {0.8f}, {{4, 0, 1}, {2, 1, 1}}},
            {WM_WAVE, {0.5f, 0.5f, 0.5f, 0}, {{2, 0, 1}}},
        };
        double sps = SRATE * 15.0 / 120.0;
        for (i = 0; i < 8; i++) { h[2].d[i] = UP[i]; h[2].d[8 + i] = 1; }
        h[2].d[8 + 6] = 0;              /* one of them rests */
        hang(e, h, 5);
        CMD(OP_LOOP, 1, 0, 2, 0);
        CMD(OP_SEEK, 0, 0, 0, 0);
        run(e, 30);
        got = 0; run(e, 30);
        want(peak(left, got) < 1e-4, "without PLAY the clock stands still");
        CMD(OP_PLAY, 0, 0, 0, 0);
        got = 0; run(e, (int)(sps * 32 / BLOCK));
        printf("  eight steps:");
        for (i = 0; i < 16; i++) {
            const float *x = left + (int)(i * sps) + 60;
            for (j = 0; j < 400 && fabs(x[j - 60]) < 1e-4; j++) ;
            f = tone_of(x, (int)(sps * 0.45));
            k = f > 0 ? (int)lround(69 + 12 * log2(f / 440)) : 0;
            if (i < 8) printf(" %d", k);
            want(i % 8 == 6 ? peak(x + 200, (int)(sps * 0.4)) < 0.02 : k == WANT[i % 8], "each step plays its note of the scale, on time");
            want(peak(left + (int)((i + 0.6) * sps), (int)(0.3 * sps)) < 0.02, "and ends with the clock's gate");
        }
        printf("\n");
        CMD(OP_STOP, 0, 0, 0, 0);
    }
    {   /* a drum of the pattern sets off an envelope; the wall listens to the drums and plays them through a filter */
        hang_t h[] = {
            {WM_OUT, {0.8f}, {{2, 0, 1}}},
            {WM_LISTEN, {0, 1}, {NO}},
            {WM_FILTER, {1, 0, 0}, {{1, 0, 1}}},
        };
        for (i = 0; i < 16; i += 4) hit(0, i, 1);
        put(e, PUT_DRUMS, 0);
        CMD(OP_WALL_ON, 0, 0, 0, 0);
        CMD(OP_SEEK, 0, 0, 0, 0); CMD(OP_PLAY, 0, 0, 0, 0);
        got = 0; run(e, 300); a = rms(left, got);
        CMD(OP_STOP, 0, 0, 0, 0); run(e, 300);
        hang(e, h, 3);
        CMD(OP_WALL_ON, 1, 0, 0, 0);
        CMD(OP_SEEK, 0, 0, 0, 0); CMD(OP_PLAY, 0, 0, 0, 0);
        got = 0; run(e, 300); b = rms(left, got);
        CMD(OP_STOP, 0, 0, 0, 0); run(e, 300);
        h[1].k[1] = 0;                  /* only through the wall */
        hang(e, h, 3);
        CMD(OP_SEEK, 0, 0, 0, 0); CMD(OP_PLAY, 0, 0, 0, 0);
        got = 0; run(e, 300); c = rms(left, got);
        printf("  drums alone %.3f, with the wall listening %.3f, only through the wall %.3f\n", a, b, c);
        want(b > 1.3 * a && c > 0.5 * a && c < 1.1 * a, "the wall hears the drums, and can take them over");
        CMD(OP_STOP, 0, 0, 0, 0); run(e, 300);
    }
    engine_free(e);
}

/* Each module by itself with something to do, then hundreds of walls put together by chance, circles included:
 * nothing may howl, freeze or turn into nonsense. */
/* on, off, all quiet, another wall, an export in between: in any order, and faster than a block of sound */
static void test_wall_rough(void)
{
    engine_t *e = engine_new();
    uint32_t rng = 99;
    int i, j, k, rounds = 20000;
    float pk = 0;
    static int16_t pcm[BLOCK * 2 * 4];
    static float look[WALL_MODULES * WALL_LIGHTS + 1024];
    quiet(e, 120);
    /* the one that used to end in a crash */
    CMD(OP_WALL_ON, 1, 0, 0, 0);
    CMD(OP_PANIC, 0, 0, 0, 0);
    CMD(OP_WALL_ON, 0, 0, 0, 0);
    run(e, 4);
    for (i = 0; i < rounds; i++) {
        int a = (int)(xr32(&rng) % 1000);
        switch (xr32(&rng) % 16) {
        case 0: case 1: CMD(OP_WALL_ON, 1, 0, 0, 0); break;
        case 2: case 3: CMD(OP_WALL_ON, 0, 0, 0, 0); break;
        case 4: CMD(OP_PANIC, 0, 0, 0, 0); break;
        case 5: case 6: {
            hang_t h[8];
            int n = (int)(xr32(&rng) % 9);
            memset(h, 0, sizeof h);
            for (j = 0; j < n; j++) {
                h[j].kind = (int)(xr32(&rng) % WM_KINDS);
                for (k = 0; k < WALL_KNOBS; k++) h[j].k[k] = (float)(xr32(&rng) % 1001) / 1000.0f;
                for (k = 0; k < WALL_IN; k++)
                    if (xr32(&rng) % 2) {
                        h[j].in[k].from = (int)(xr32(&rng) % 9) - 1;
                        h[j].in[k].out = (int)(xr32(&rng) % 16);
                        h[j].in[k].pull = (float)((int)(xr32(&rng) % 2001) - 1000) / 200.0f;
                    }
            }
            if (n > 1) {                /* mostly something that is heard */
                h[0].kind = WM_OUT; h[0].k[0] = 1;
                h[0].in[0].from = 1; h[0].in[0].out = (int)(xr32(&rng) % 3); h[0].in[0].pull = 1;
            }
            hang(e, h, n);
            break;
        }
        case 7: CMD(OP_HOUSE, 0, 0, 0, 0); break;
        case 8: CMD(a & 1 ? OP_PLAY : OP_STOP, 0, 0, 0, 0); break;
        case 9: CMD(OP_WALL_KNOB, a % 12, a % 7 - 1, a / 1000.0, 0); break;
        case 10: CMD(OP_WALL_PULL, a % 12, a % 9 - 1, a / 100.0 - 5, 0); break;
        case 11: CMD(OP_WALL_DATA, a % 12, a % 20 - 1, a / 1000.0, 0); break;
        case 12: CMD(OP_WALL_NOTE, a % 140 - 5, a % 3 ? 0.8 : 0, 0, 0); break;
        case 13:
            CMD(OP_EXPORT_BEGIN, 0, 0, 0, 0);
            if (a % 3) engine_export_pcm(e, pcm, a % 4);
            CMD(OP_EXPORT_END, 0, 0, 0, 0);
            break;
        case 14:
            engine_fetch(e, GET_WALL_LIGHTS, 0, 0, 0, 0, look);
            engine_fetch(e, GET_WALL_SCOPE, a % 12, 0, 0, 0, look);
            CMD(OP_WALL_VALUE, a % 12, a % 11 - 1, 0, 0);
            break;
        default: CMD(OP_SEEK, a * 500, 0, 0, 0);
        }
        if (xr32(&rng) % 3 == 0) {
            got = 0;
            run(e, 1 + (int)(xr32(&rng) % 3));
            for (j = 0; j < got; j++) { want(left[j] == left[j], "a number is a number"); pk = fmaxf(pk, fabsf(left[j])); }
        }
    }
    printf("  %d times on, off, quiet, rebuilt and exported in any order: peak %.2f\n", rounds, pk);
    want(pk <= 1.0f, "rough handling");
    engine_free(e);
}

static void test_wall_chance(void)
{
    static const char *NAME[WM_KINDS] = {"out", "notes", "clock", "hits", "steps", "rhythm", "divide", "wave", "noise", "drum", "sample", "listen",
        "filter", "level", "fold", "times", "string", "mouth", "envelope", "tide", "finger", "tilt", "dice", "scale", "chord", "slide", "plus", "above",
        "switch", "echo", "room", "wide", "grains", "mix", "scope", "code"};
    engine_t *e = engine_new();
    uint32_t rng = 4711;
    int i, j, k, bad = 0, quiet_ones = 0, rounds = 400;
    double worst = 0, t0, t, slowest = 0, sum = 0;
    quiet(e, 140);
    CMD(OP_SET, F_MASTER, 0.89442719, 0, 0);        /* (so that what comes out is what the wall gave) */
    CMD(OP_WALL_ON, 1, 0, 0, 0);
    band(e);
    CMD(OP_TEMPO, 140, 0, 0, 0);
    for (i = 0; i < 20000; i++) words[nw++] = 0.5f * sinf(i * 0.05f) * (1 - i / 20000.0f);
    put(e, PUT_SLOT_SAMPLE, 0);
    CMD(OP_PLAY, 0, 0, 0, 0);
    printf("  every module with a saw, a slow wave and the beat plugged in (loudest at any output):\n   ");
    for (k = 1; k < WM_KINDS; k++) {
        hang_t h[] = {
            {WM_OUT, {0.8f}, {{4, 0, 1}, {4, 1, 1}}},
            {WM_WAVE, {0.5f, 0.5f, 0.5f, 0.3f}, {NO}},
            {WM_TIDE, {0.6f, 0}, {NO}},
            {WM_CLOCK, {0}, {NO}},
            {WM_OUT, {0.5f, 0.6f, 0.4f, 0.7f}, {{1, 1, 1}, {2, 0, 0.5f}, {3, 3, 1}, {2, 0, 0.3f}, {1, 2, 0.5f}}},
        };
        float pk = 0;
        h[4].kind = k;
        if (k == WM_DRUM || k == WM_SAMPLE || k == WM_STEPS || k == WM_RHYTHM || k == WM_DIVIDE || k == WM_DICE || k == WM_SWITCH || k == WM_ENVELOPE) {
            h[4].in[0].from = 3; h[4].in[0].out = 3;
        }
        for (j = 0; j < 8; j++) { h[4].d[j] = j / 8.0f; h[4].d[8 + j] = 1; }
        if (k == WM_NOTES || k == WM_LISTEN || k == WM_SAMPLE) h[4].k[0] = 0;
        if (k == WM_SAMPLE) { h[4].k[1] = 0; h[4].in[2].pull = 0; }
        hang(e, h, 5);
        CMD(OP_WALL_NOTE, 60 + k % 12, 0.8, 0, 0);
        for (i = 0; i < 300; i++) {
            got = 0; run(e, 1);
            for (j = 0; j < WALL_OUT; j++) {
                float v = (float)CMD(OP_WALL_VALUE, 5, j, 0, 0);
                want(v == v, "a number is a number");
                pk = fmaxf(pk, fabsf(v));
            }
        }
        printf(" %s %.2f%s", NAME[k], pk, k % 9 == 8 ? "\n   " : "");
        want(pk > (k == WM_SCOPE || k == WM_CODE || k == WM_FINGER || k == WM_TILT ? -1 : 0.02) && pk < 6, NAME[k]);
    }
    for (i = 0; i < rounds; i++) {
        hang_t h[40];
        int n = 3 + (int)(xr32(&rng) % 30);
        float pk;
        memset(h, 0, sizeof h);
        for (j = 0; j < n; j++) {
            h[j].kind = j ? 1 + (int)(xr32(&rng) % (WM_KINDS - 2)) : WM_OUT;
            for (k = 0; k < WALL_KNOBS; k++) h[j].k[k] = (float)(xr32(&rng) % 1001) / 1000.0f;
            for (k = 0; k < WALL_DATA; k++) h[j].d[k] = (float)(xr32(&rng) % 1001) / 1000.0f;
            for (k = 0; k < WALL_IN; k++)
                if (xr32(&rng) % 3 || j == 0) {
                    h[j].in[k].from = (int)(xr32(&rng) % (uint32_t)n);
                    h[j].in[k].out = (int)(xr32(&rng) % 4);
                    h[j].in[k].pull = (float)((int)(xr32(&rng) % 2001) - 1000) / 200.0f;
                }
        }
        h[0].k[0] = 1;
        hang(e, h, n);
        CMD(OP_WALL_NOTE, 40 + i % 40, 0.8, 0, 0);
        got = 0;
        t0 = seconds_now();
        run(e, 350);
        t = (seconds_now() - t0) / (350.0 * BLOCK / SRATE);
        sum += t;
        slowest = fmax(slowest, t);
        CMD(OP_WALL_NOTE, 40 + i % 40, 0, 0, 0);
        pk = (float)peak(left, got);
        for (j = 0; j < got; j++) if (!(fabsf(left[j]) <= 1.0f)) { bad++; break; }
        worst = fmax(worst, pk);
        quiet_ones += pk < 1e-4;
    }
    printf("\n  %d walls by chance, 3 to 32 modules: %d bad, loudest %.2f, %d silent; they take %.1f%% of the time, the slowest %.1f%%\n", rounds, bad, worst, quiet_ones, 100 * sum / rounds, 100 * slowest);
    want(!bad && worst <= 1.0, "no wall howls");
    want(quiet_ones < rounds * 3 / 4, "most of them can be heard");
    engine_free(e);
}

/* ------------------------------------------------------------ patch cables */

static void plug(patch_t *p, int socket, int source, double amount) { p->cable[2 * socket] = (float)source; p->cable[2 * socket + 1] = (float)amount; }

/* how loud each 20 ms of the last run was */
static int loud(double *out, int max)
{
    int i, n = got / 882;
    if (n > max) n = max;
    for (i = 0; i < n; i++) out[i] = rms(left + i * 882, 882);
    return n;
}
/* the pitch of a clean tone, from the places where it crosses zero upwards */
static double hertz(const float *x, int n)
{
    int i, count = 0;
    double first = 0, last = 0;
    for (i = 1; i < n; i++)
        if (x[i - 1] < 0 && x[i] >= 0) {
            double at = i - x[i] / (double)(x[i] - x[i - 1]);
            if (!count++) first = at;
            last = at;
        }
    return count > 1 ? (count - 1) * SRATE / (last - first) : 0;
}
static void test_cables(void)
{
    static const char *NAME[E_COUNT] = {"saw mill", "glass", "string", "pipes", "sampler", "draw", "storm", "acid", "swarm", "choir", "chopper", "duo", "buzzer"};
    static const patch_t SINE = {E_PIPES, {1.0f, 0, 0, 0}, {0.0f, 0.3f, 1.0f, 0.1f}, {0.6f}, {0, 3, 1, 0.6f}, 0, {0}, 0, {0}};
    static float smp[SRATE], plain[SRATE];
    engine_t *e;
    patch_t p;
    double d[400], lo = 1e9, hi = 0, pitch[16], a, b, worst = 0;
    int i, j, k, n, bad = 0, steps = 0;

    /* a slow wave on the level: silence and twice as loud, in turn */
    e = engine_new(); quiet(e, 120);
    p = SINE; plug(&p, SOCK_LEVEL, SRC_WOBBLE, 1.0);
    patch(e, 0, &p); got = 0;
    CMD(OP_NOTE_ON, 69, 0.8, 0, 0); run(e, 700);
    n = loud(d, 400);
    for (i = 5; i < n; i++) { lo = fmin(lo, d[i]); hi = fmax(hi, d[i]); }
    printf("Cables: wobble on the level swings by %.0f dB", db(hi, lo));
    want(db(hi, lo) > 25, "a wave can open and close the level");
    /* the kick pushes it away */
    engine_free(e); e = engine_new(); quiet(e, 120);
    p = SINE; plug(&p, SOCK_LEVEL, SRC_KICK, -1.0);
    patch(e, 0, &p);
    CMD(OP_PART, PT_DRUMS, PF_MUTE, 1, 0);
    hit(0, 0, 1); put(e, PUT_DRUMS, 0);
    CMD(OP_NOTE_ON, 69, 0.8, 0, 0); CMD(OP_PLAY, 0, 0, 0, 0); run(e, 689); got = 0; run(e, 689);
    n = loud(d, 400);
    for (i = 1; i < n && d[i] < 0.7 * d[60]; i++) { }
    printf(", the kick ducks it by %.0f dB and has let go after %d ms", db(d[1], d[60]), 20 * i);
    want(d[1] < 0.35 * d[60] && d[30] > 0.85 * d[60], "the kick ducks a sound that is plugged into it");
    /* chance: every note another pitch, the same ones each time, and two at once go different ways */
    engine_free(e); e = engine_new(); quiet(e, 120);
    p = SINE; plug(&p, SOCK_PITCH, SRC_RANDOM, 0.5);
    patch(e, 0, &p);
    for (i = 0; i < 8; i++) {
        CMD(OP_NOTE_ON, 69, 0.8, 0, 0); got = 0; run(e, 60); pitch[i] = 12 * log2(hertz(left + 2000, got - 2000) / 220.0);
        CMD(OP_NOTE_OFF, 69, 0, 0, 0); run(e, 300);
        steps += i && fabs(pitch[i] - pitch[i - 1]) > 0.05;
    }
    for (i = 0, a = b = 0; i < 8; i++) { a = fmin(a, pitch[i]); b = fmax(b, pitch[i]); }
    printf("; chance at 50 percent: 8 notes between %.1f and %+.1f half steps", a, b);
    want(steps == 7 && a > -3.05 && b < 3.05 && b - a > 1.5, "chance gives every note a pitch of its own, up to three half steps away");
    /* stairs: a new height with every sixteenth, in time */
    engine_free(e); e = engine_new(); quiet(e, 120);
    p = SINE; plug(&p, SOCK_PITCH, SRC_STAIRS, 1.0);
    patch(e, 0, &p);
    CMD(OP_NOTE_ON, 69, 0.8, 0, 0); CMD(OP_PLAY, 0, 0, 0, 0); got = 0; run(e, 689);
    for (i = 0, steps = 0, worst = 0; i < 15; i++) {
        double one = hertz(left + (int)(5512.5 * i) + 500, 2200), two = hertz(left + (int)(5512.5 * i) + 2900, 2200), next = hertz(left + (int)(5512.5 * (i + 1)) + 500, 2200);
        worst = fmax(worst, fabs(12 * log2(one / two)));
        steps += fabs(12 * log2(two / next)) > 0.3;
    }
    printf("\n  stairs: %d of 15 sixteenths bring a new pitch, which then holds still to %.2f half steps", steps, worst);
    want(steps >= 12 && worst < 0.15, "stairs jump on every sixteenth and hold in between");
    /* the first moment: a tone that falls like a drum */
    engine_free(e); e = engine_new(); quiet(e, 120);
    p = SINE; plug(&p, SOCK_PITCH, SRC_SNAP, 1.0);
    patch(e, 0, &p);
    CMD(OP_NOTE_ON, 69, 0.8, 0, 0); got = 0; run(e, 400);
    a = hertz(left + 100, 800) / 220; b = hertz(left + 40000, 8000) / 220;
    printf("; snap on the pitch falls from %.2f to %.2f times", a, b);
    want(a > 1.75 && fabs(b - 1) < 0.01, "a snap falls back to the note");
    /* height, touch, volume and the tide: they open the filter of the right notes */
    for (k = 0; k < 2; k++) {
        static const int SRC[2] = {SRC_NOTE, SRC_TOUCH};
        for (j = 0; j < 2; j++) {
            engine_free(e); e = engine_new(); quiet(e, 120);
            p = PLAIN; p.k[2] = 0.45f; p.k[4] = 0; plug(&p, 2, SRC[k], 0.4);
            patch(e, 0, &p);
            CMD(OP_NOTE_ON, k ? 48 : j ? 72 : 36, k ? (j ? 1.0 : 0.2) : 0.8, 0, 0); got = 0; run(e, 300);
            pitch[2 * k + j] = bright(left + 8000, got - 8000) / (k ? 1 : j ? 8 : 1);
        }
    }
    printf("\n  brightness of a low and a high note %.3f %.3f (for its pitch), of a soft and a hard one %.3f %.3f\n", pitch[0], pitch[1], pitch[2], pitch[3]);
    want(pitch[3] > 1.6 * pitch[2], "a harder touch is brighter");
    /* a cable that pulls at nothing changes nothing, whatever makes the sound; and everything into everything stays sane */
    for (i = 0; i < SRATE; i++) smp[i] = 0.6f * (float)sin(i * 0.05) * (float)exp(-i / 20000.0);
    for (k = 0, worst = 0; k < E_COUNT; k++) {
        double top = 0;
        for (j = 0; j < 2; j++) {
            engine_free(e); e = engine_new(); quiet(e, 120);
            engine_put(e, PUT_SLOT_SAMPLE, 0, smp, SRATE);
            p = PLAIN; p.engine = k; p.mot[1] = 0.3f; p.mot[2] = 0.3f;
            if (j) for (i = 0; i < SOCKETS; i++) plug(&p, i, 1 + i % (SRC_COUNT - 1), 0.0);
            patch(e, 0, &p);
            CMD(OP_NOTE_ON, 57, 0.8, 0, 0); CMD(OP_NOTE_ON, 64, 0.8, 0, 0); got = 0; run(e, 300);
            if (!j) memcpy(plain, left, sizeof plain); else worst = fmax(worst, apart(plain, left, 300 * BLOCK));
        }
        for (j = 1; j < SRC_COUNT; j++)
            for (i = 0; i < SOCKETS; i++) {
                engine_free(e); e = engine_new(); quiet(e, 120);
                engine_put(e, PUT_SLOT_SAMPLE, 0, smp, SRATE);
                p = PLAIN; p.engine = k; plug(&p, i, j, (i + j) % 2 ? 1.0 : -1.0);
                patch(e, 0, &p);
                hit(0, 0, 1); put(e, PUT_DRUMS, 0); CMD(OP_PART, PT_DRUMS, PF_MUTE, 1, 0); CMD(OP_PLAY, 0, 0, 0, 0);
                CMD(OP_NOTE_ON, 45, 0.9, 0, 0); CMD(OP_NOTE_ON, 69, 0.4, 0, 0); got = 0; run(e, 120);
                CMD(OP_NOTE_OFF, 45, 0, 0, 0); CMD(OP_NOTE_OFF, 69, 0, 0, 0); run(e, 60);
                if (!sane(left, got)) { bad++; printf("   %s, source %d into socket %d\n", NAME[k], j, i); }
                top = fmax(top, peak(left, got));
            }
        if (top > 0.98) printf("   %s comes to %.2f\n", NAME[k], top);
    }
    printf("  nine sources into ten sockets of thirteen kinds of sound: %d gone wrong; pulling at nothing differs by %.6f\n", bad, worst);
    want(!bad && worst == 0, "cables never break a sound");
    engine_free(e);
}

/* what can be done to the tape afterwards */
static float *track(engine_t *e, int k, int n)
{
    static float all[TRACKS][CHUNK * 8];
    memset(all[k], 0, sizeof all[k]);
    engine_fetch(e, GET_TRACK, k, 8, 0, 0, all[k]);
    return all[k] + (n & 0);
}
static double pitch_in(const float *x, int n, double hz)     /* how much of this pitch is in there */
{
    double a = 0, b = 0, w = TAU * hz / SRATE; int i;
    for (i = 0; i < n; i++) { double h = 0.5 - 0.5 * cos(TAU * i / n); a += h * x[i] * cos(w * i); b += h * x[i] * sin(w * i); }
    return 4.0 * sqrt(a * a + b * b) / n;
}
static int trick(engine_t *e, int what, int k, int a, int b, int s) { return (int)CMD(OP_TRICK, what + 16 * k, a, b, s); }

static void test_tricks(void)
{
    enum { LEN = BLOCK * 1500, FROM = BLOCK * 400, ALL = CHUNK * 8 };
    static float in[ALL], was[ALL], noise[ALL], mix[SRATE * 8], *x;
    static uint32_t pads[1000];
    engine_t *e = engine_new();
    int i, k, n, to = FROM + LEN, undone = 1;
    double down, up, worst = 0;
    for (i = FROM; i < to; i++) in[i] = 0.5f * (float)sin(TAU * 1000.0 * i / SRATE);
    srand(3);
    for (i = 0; i < FROM + 2 * LEN + 999; i++) noise[i] = (rand() % 2001 - 1000) / 2000.0f;
    engine_put(e, PUT_TRACK, 1, in, ALL);
    want(!trick(e, TRICK_BACK, 0, FROM, to, 0), "an empty track has no tricks");
    /* half speed: an octave lower and as loud; double speed: an octave higher */
    want(trick(e, TRICK_HALF, 1, FROM, to, 0), "half speed works");
    x = track(e, 1, 0);
    down = pitch_in(x + FROM, LEN, 500.0);
    worst = fmax(pitch_in(x + FROM, LEN, 1000.0), pitch_in(x + FROM, LEN, 21550.0));
    for (i = 1, n = 0; i < LEN; i++) n += fabsf(x[FROM + i] - x[FROM + i - 1]) > 0.06f;
    CMD(OP_UNDO, 0, 0, 0, 0);
    undone &= apart(track(e, 1, 0), in, ALL) == 0;
    want(trick(e, TRICK_DOUBLE, 1, FROM, to, 0), "double speed works");
    x = track(e, 1, 0);
    up = pitch_in(x + FROM, LEN / 2, 2000.0);
    want(apart(x + FROM, x + FROM + LEN / 2, LEN / 2) == 0, "double speed plays it twice");
    worst = fmax(worst, pitch_in(x + FROM, LEN / 2, 1000.0));
    CMD(OP_UNDO, 0, 0, 0, 0);
    undone &= apart(track(e, 1, 0), in, ALL) == 0;
    want(fabs(down - 0.5) < 0.01 && fabs(up - 0.5) < 0.01 && worst < 0.001 && n == 0, "half and double speed change the octave and nothing else");
    /* what is too high for double speed goes, and doesn't come back as something else */
    for (i = FROM; i < to; i++) in[i] = 0.5f * (float)sin(TAU * 15000.0 * i / SRATE);
    engine_put(e, PUT_TRACK, 1, in, ALL);
    trick(e, TRICK_DOUBLE, 1, FROM, to, 0);
    x = track(e, 1, 0);
    printf("Tape tricks: half speed %.3f, double speed %.3f of 0.5, leftovers %.5f, 15 kHz at double speed %.4f\n", down, up, worst, rms(x + FROM, LEN));
    want(rms(x + FROM, LEN) < 0.02, "no false tones at double speed");
    /* backwards, turned, faded, copied: sample by sample, and nothing outside is touched */
    engine_put(e, PUT_TRACK, 1, noise, ALL);
    memcpy(was, track(e, 1, 0), sizeof was);
    trick(e, TRICK_BACK, 1, FROM, to, 0);
    x = track(e, 1, 0);
    for (i = 0, worst = 0; i < ALL; i++) worst = fmax(worst, fabs(x[i] - (i >= FROM && i < to ? was[FROM + to - 1 - i] : was[i])));
    want(worst == 0, "backwards is backwards");
    trick(e, TRICK_BACK, 1, FROM, to, 0);
    want(apart(track(e, 1, 0), was, ALL) == 0, "twice backwards is forwards");
    trick(e, TRICK_TURN, 1, FROM, to, 5512);
    x = track(e, 1, 0);
    want(x[FROM + 5512] == was[FROM] && x[FROM] == was[to - 5512] && x[to] == was[to], "later by a sixteenth");
    trick(e, TRICK_TURN, 1, FROM, to, -5512);
    want(apart(track(e, 1, 0), was, ALL) == 0, "and earlier again");
    trick(e, TRICK_FADE_OUT, 1, FROM, to, 0);
    x = track(e, 1, 0);
    want(x[FROM] == was[FROM] && x[to - 1] == 0 && fabs(x[FROM + LEN / 2] - 0.5 * was[FROM + LEN / 2]) < 0.001 && x[to] == was[to], "fade out");
    CMD(OP_UNDO, 0, 0, 0, 0);
    trick(e, TRICK_FADE_IN, 1, FROM, to, 0);
    x = track(e, 1, 0);
    want(x[FROM] == 0 && x[to - 1] == was[to - 1] && x[FROM - 1] == was[FROM - 1], "fade in");
    CMD(OP_UNDO, 0, 0, 0, 0);
    undone &= apart(track(e, 1, 0), was, ALL) == 0 && !trick(e, TRICK_AGAIN, 1, FROM, TAPE_MAX - 5, 0);
    /* the whole loop once more, all tracks and the pads that were recorded */
    for (i = 0; i < 1000; i++) pads[i] = (uint32_t)(i % 7 == 0);
    for (i = FROM; i < to; i++) in[i] = was[i] * 0.3f;
    engine_put(e, PUT_TRACK, 3, in, ALL);
    memcpy(e->fx_lane + FROM / BLOCK, pads, sizeof pads);
    e->fx_lane_used = 1;
    want(trick(e, TRICK_AGAIN, 0, FROM, to, 0), "once more works");
    x = track(e, 1, 0);
    want(apart(x + to, was + FROM, LEN) == 0 && apart(x, was, to) == 0 && x[to + LEN] == was[FROM] && x[to + LEN + BLOCK] == was[to + LEN + BLOCK], "once more is the same again");
    want(apart(track(e, 3, 0) + to, in + FROM, LEN) == 0 && !CMD(OP_TAPE_HAS, 0, 0, 0, 0), "on every track that has something");
    want(!memcmp(e->fx_lane + to / BLOCK, pads, sizeof pads), "and with the pads");
    CMD(OP_UNDO, 0, 0, 0, 0);
    undone &= apart(track(e, 1, 0), was, ALL) == 0 && apart(track(e, 3, 0), in, ALL) == 0 && e->fx_lane[to / BLOCK] == 0;
    memset(e->fx_lane, 0, TAPE_BLOCKS * sizeof *e->fx_lane);
    /* everything onto track 1: it has to sound the same */
    for (i = 0; i < ALL; i++) in[i] = i < 3 * SRATE ? 0.3f * (float)sin(i * 0.05) : 0.0f;
    engine_put(e, PUT_TRACK, 0, in, ALL);
    engine_put(e, PUT_TRACK, 2, in, ALL);
    CMD(OP_MIX, 0, 0.5, 0, 0);
    CMD(OP_MIX, 1, 0.3, 0, 0);
    CMD(OP_MIX, 2, 0.9, 0, 1);              /* muted: it stays where it is */
    CMD(OP_MIX, 3, 0.7, 0, 0);
    CMD(OP_LOOP, 0, 0, 1, 0);
    CMD(OP_SET, F_SPACE, 0, 0, 0);
    CMD(OP_SET, F_METRONOME, 0, 0, 0);
    for (k = 0; k < 2; k++) {
        CMD(OP_STOP, 0, 0, 0, 0);
        CMD(OP_SEEK, 0, 0, 0, 0);
        CMD(OP_PANIC, 0, 0, 0, 0);
        CMD(OP_PLAY, 0, 0, 0, 0);
        got = 0;
        run(e, 2000);
        if (!k) {
            memcpy(mix, left, sizeof mix);
            CMD(OP_STOP, 0, 0, 0, 0);
            want(trick(e, TRICK_BOUNCE, 0, 0, 0, 0), "bouncing works");
        }
    }
    worst = apart(mix, left, 2000 * BLOCK);
    printf("  everything onto one track: %.6f off the mix it was made from\n", worst);
    want(worst < 0.0002 && CMD(OP_TAPE_HAS, 2, 0, 0, 0) && !CMD(OP_TAPE_HAS, 1, 0, 0, 0) && !CMD(OP_TAPE_HAS, 3, 0, 0, 0), "one track sounds like all of them, the muted one stays");
    CMD(OP_UNDO, 0, 0, 0, 0);
    undone &= apart(track(e, 1, 0), was, ALL) == 0 && apart(track(e, 0, 0), in, ALL) == 0;
    want(undone && !CMD(OP_UNDO, 0, 0, 0, 0), "undo brings everything back, once");
    CMD(OP_RECORD, 0, 0, 0, 0);
    want(!trick(e, TRICK_BACK, 1, FROM, to, 0), "no tricks while the tape records");
    engine_free(e);
}

/* anything at all, thrown at the engine: it must never crash or shout */
static void test_storm(void)
{
    engine_t *e = engine_new();
    int i, j, q, bad = 0, crazy = 0;
    double pk = 0;
    srand(5);
    quiet(e, 130);
    for (q = 0; q < 6000; q++) {
        int what = rand() % 26;
        nw = 0;
        switch (what) {
        case 0: CMD(OP_NOTE_ON, rand() % 128, (rand() % 100) / 100.0, 0, 0); break;
        case 1: CMD(OP_NOTE_OFF, rand() % 128, 0, 0, 0); break;
        case 2: CMD(rand() % 40, rand() % 16, rand() % 16, rand() % 8, rand() % 2); break;
        case 3: CMD(OP_SET, rand() % 40, rand() % 4, 0, 0); break;
        case 4: CMD(OP_PLAY, 0, 0, 0, 0); break;
        case 5: if (!(rand() % 4)) CMD(OP_STOP, 0, 0, 0, 0); break;
        case 6: CMD(OP_TEMPO, 40 + rand() % 200, 0, 0, 0); break;
        case 7: CMD(OP_LOOP, rand() & 1, rand() % 6, 1 + rand() % 8, 0); break;
        case 8: CMD(OP_SEEK, rand() % 2000000, 0, 0, 0); break;
        case 9: CMD(OP_FX_HELD, rand() & 0xFFFFFF, 0, 0, 0); break;
        case 10: CMD(OP_SONG_ON, rand() & 1, 0, 0, 0); break;
        case 11: CMD(OP_PART, rand() % 9, rand() % 7, (rand() % 200) / 100.0 - 0.5, 0); break;
        case 12: case 13: case 14:
            for (i = 0; i < 40; i++) { word((float)(rand() % 64)); word(1); word((rand() % 100) / 100.0f); word((float)(rand() % 20)); word((float)(rand() % 4)); word((float)(rand() % 4)); word((float)(rand() % 11)); word(1); word((float)(rand() % 128)); word((float)(rand() % 16)); word((rand() % 100) / 100.0f); }
            put(e, PUT_LANE, rand() % 64);
            break;
        case 15: for (i = 0; i < 60; i++) hit(rand() % 8, rand() % 64, rand() % 3); put(e, PUT_DRUMS, rand() % 16); break;
        case 16: shape(e, rand() % 16, rand() % 6, rand() % 70); break;
        case 17: case 18: {
            patch_t p;
            p.engine = rand() % E_COUNT;
            p.mono = rand() % 3;
            for (i = 0; i < SOCKETS; i++) { p.cable[2 * i] = (float)(rand() % 3 ? 0 : rand() % (SRC_COUNT + 1)); p.cable[2 * i + 1] = (rand() % 220) / 100.0f - 1.1f; }
            for (i = 0; i < 8; i++) p.k[i] = (rand() % 101) / 100.0f;
            for (i = 0; i < 4; i++) { p.env[i] = (rand() % 101) / 100.0f; p.mot[i] = (rand() % 101) / 100.0f; p.fxp[i] = (rand() % 101) / 100.0f; }
            p.arp[0] = (float)(rand() % 7); p.arp[1] = (float)(rand() % 6); p.arp[2] = (float)(1 + rand() % 4); p.arp[3] = (rand() % 100) / 100.0f;
            p.fx = rand() % SFX_COUNT;
            patch(e, rand() % 5, &p);
            break;
        }
        case 19: drum(e, rand() % 8, rand() % DRUM_KINDS); break;
        case 20: { int bars = 1 + rand() % 20, sec = 0; for (i = 0; i < bars;) { int of = 1 + rand() % 4, pat = rand() % 16, end = rand() % 32, off = rand() % 256, sw = rand() % 3; for (j = 0; j < of; j++, i++) songbar(pat, sw, end, off, j, of, sec); sec++; } put(e, PUT_SONG, 0); break; }
        case 21: { static float s[4000]; for (i = 0; i < 4000; i++) s[i] = (rand() % 200) / 100.0f - 1; engine_put(e, rand() & 1 ? PUT_SLOT_SAMPLE : PUT_WAVE, rand() % 8, s, rand() % 4 ? rand() % 4000 : 0); break; }
        case 22: for (i = 0; i < 700; i++) word((float)(rand() % 256) - 40); put(e, 2 + rand() % 14, rand() % 80); break;
        case 24:
            for (j = 0; j < 1 + rand() % 10; j++) { word((float)(rand() % 30) - 1); for (i = 0; i < MOVE_POINTS; i++) word((rand() % 120) / 100.0f - 0.2f); }
            put(e, PUT_MOVES, rand() % 66);
            break;
        case 23: CMD(OP_PUMP, (rand() % 100) / 100.0, (rand() % 100) / 50.0, rand() & 1, 0); break;
        case 25:
            if (rand() % 3) { int at = BLOCK * (rand() % 3000); trick(e, rand() % TRICKS, rand() % 4, at, at + BLOCK * (rand() % 2000), rand() % 20000 - 9999); }
            else if (rand() & 1) CMD(OP_UNDO, 0, 0, 0, 0);
            else CMD(OP_RECORD, 0, 0, 0, 0);
            break;
        }
        if (e->offline) CMD(OP_EXPORT_END, 0, 0, 0, 0);
        got = 0;
        run(e, 1 + rand() % 12);
        if (!sane(left, got) || !sane(right, got)) { if (!bad++) printf("   first bad sound after %d things, the last was %d\n", q, what); }
        pk = fmax(pk, peak(left, got));
        crazy += e->noffs > 120;
    }
    printf("6000 random things: %d bad sounds, peak %.2f\n", bad, pk);
    want(bad == 0 && pk <= 1.0, "nothing can make it misbehave");
    engine_free(e);
}

int main(void)
{
    setvbuf(stdout, NULL, _IOLBF, 0);
    test_cables();
    test_tricks();
    test_fam();
    test_loudness();
    test_timing();
    test_conditions();
    test_rack();
    test_fx_tape();
    test_engines();
    test_duo();
    test_drums();
    test_sfx();
    test_rack2();
    test_tracks();
    test_slides();
    test_moves();
    test_buzz();
    test_arp();
    test_song();
    test_pump();
    test_parts();
    test_same();
    test_same_mix();
    test_wall();
    test_wall_chance();
    test_wall_rough();
    test_storm();
    printf("Rate converter\n");
    test_resample();
    test_speed();
    printf("%d problems\n", problems);
    return problems != 0;
}
