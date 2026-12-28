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
static struct { int kind, what; uint64_t when; float vel; } ev[4096];
static int nev;
static void spy(int kind, int what, uint64_t when, float vel)
{
    if (nev < 4096) { ev[nev].kind = kind; ev[nev].what = what; ev[nev].when = when; ev[nev++].vel = vel; }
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
    engine_spy = spy;
    CMD(OP_PLAY, 0, 0, 0, 0);
    run(e, 345 * 4);
    engine_spy = NULL;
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
        if (b < 8) q[b][ev[i].kind == 4 ? 2 : ev[i].what == 0 ? 0 : 1] += ev[i].kind == 4 || ev[i].what != 12;
    }
    for (k = 0; k < 2; k++) {
        for (i = 0; i < 8; i++) printf(" %d", q[i][k]);
        printf(k ? "   voice of 5 steps, hits per bar" : "   first of 4");
    }
    for (i = 0; i < 8; i++) printf(" %d", q[i][2]);
    nev = 0;
    run(e, 344 * 64);
    for (i = 0; i < nev; i++) coin += ev[i].kind == 3 && ev[i].what == 12;
    engine_spy = NULL;
    printf("   coin: %d of 64\n", coin);
    want(!q[0][0] && q[1][0] && !q[2][0] && q[3][0], "2:2 condition");
    want(q[0][1] && !q[1][1] && !q[2][1] && !q[3][1] && q[4][1], "1:4 condition");
    want(coin > 18 && coin < 46, "the coin is fair");
    engine_free(e);
}

static void band(engine_t *e)               /* something to put through the effects */
{
    float rows[DRUMS * STEPS] = {0}, notes[STEPS * (3 + MAX_CHORD)] = {0};
    int i;
    for (i = 0; i < 16; i++) { rows[i] = i % 4 == 0 ? 2 : 0; rows[16 + i] = i % 8 == 4; rows[32 + i] = i % 2 == 0; }
    for (i = 0; i < 16; i += 4) { float *s = notes + i * 15; s[0] = 3; s[1] = 0.7f; s[2] = 3; s[3] = 48 + i / 2; s[4] = 55; s[5] = 60; }
    engine_put(e, PUT_DRUM_ROWS, 0, rows, DRUMS * STEPS);
    engine_put(e, PUT_NOTES, 0, notes, STEPS * (3 + MAX_CHORD));
    CMD(OP_SET, F_METRONOME, 0, 0, 0);
    CMD(OP_SET, F_SPACE, 0, 0, 0);
    CMD(OP_TEMPO, 100, 0, 0, 0);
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
    engine_t *e = engine_new();
    float rows[DRUMS * STEPS];
    int i, b, blocks = 827 * 8;
    double t, worst = 0, sum = 0;
    float k[8] = {0.8f, 0.6f, 0.5f, 0.7f, 0.8f, 0.5f, 0.3f, 0.6f};
    band(e);
    for (i = 0; i < DRUMS * STEPS; i++) rows[i] = 2;
    engine_put(e, PUT_DRUM_ROWS, 0, rows, DRUMS * STEPS);
    engine_put(e, PUT_SOUND, 0, k, 8);
    CMD(OP_SYNTH_FX, 1, 0, 0, 0);
    CMD(OP_SET, F_SPACE, 0.4, 0, 0);
    sound(e, 0, VOICES16[15], 6, 110);
    clear_steps();
    for (i = 0; i < 16; i++) { kstep(i)[0] = 1; vstep(i)[0] = 1; vstep(i)[1] = 48; }
    engine_put(e, PUT_FAM_STEPS, 0, steps, 2 + 2 * STEPS * 16);
    for (i = 0; i < 12; i++) CMD(OP_NOTE_ON, 40 + i * 3, 0.8, 0, 0);
    CMD(OP_FX_HELD, 0xFFF, 0, 0, 0);
    CMD(OP_FX_FINAL, 0x1F, 0, 0, 0);
    CMD(OP_PLAY, 0, 0, 0, 0);
    for (b = 0; b < blocks; b++) {
        t = seconds_now();
        engine_render_block(e);
        t = seconds_now() - t;
        sum += t;
        worst = fmax(worst, t);
    }
    printf("Speed with everything on at once (12 held notes, all drums, FAM, 17 effects): %.1f%% of one core, slowest block %.0f%%\n",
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

int main(void)
{
    test_fam();
    test_loudness();
    test_timing();
    test_conditions();
    test_rack();
    test_fx_tape();
    printf("Rate converter\n");
    test_resample();
    test_speed();
    printf("%d problems\n", problems);
    return problems != 0;
}
