/* The phone's fast sound path (AAudio), opened directly.
 *
 * Godot plays sound on Android through an older system with long buffers,
 * which is fine for a game and too slow for playing keys. This asks Android
 * for its low-latency path instead: the phone calls us a few hundred times a
 * second for the next sliver of sound. The library is looked up while running,
 * so on a phone without it the app simply uses Godot's own sound. */
#include "sprocket.h"

#ifndef __ANDROID__

int android_audio_open(engine_t *e) { (void)e; return 0; }
void android_audio_close(void) {}
void android_audio_poll(engine_t *e) { (void)e; }
double android_audio_info(int what) { (void)what; return 0.0; }

#else

#include <dlfcn.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

/* ------------------------------------------------------------------- AAudio */

typedef struct Builder Builder;
typedef struct Stream Stream;
typedef int32_t (*data_cb)(Stream *, void *, void *, int32_t);
typedef void (*error_cb)(Stream *, void *, int32_t);

static struct {
    void *lib;
    int32_t (*createBuilder)(Builder **);
    void (*setDirection)(Builder *, int32_t);
    void (*setSharing)(Builder *, int32_t);
    void (*setPerformance)(Builder *, int32_t);
    void (*setFormat)(Builder *, int32_t);
    void (*setChannels)(Builder *, int32_t);
    void (*setUsage)(Builder *, int32_t);
    void (*setContent)(Builder *, int32_t);
    void (*setData)(Builder *, data_cb, void *);
    void (*setError)(Builder *, error_cb, void *);
    int32_t (*open)(Builder *, Stream **);
    int32_t (*deleteBuilder)(Builder *);
    int32_t (*start)(Stream *);
    int32_t (*stop)(Stream *);
    int32_t (*close)(Stream *);
    int32_t (*burst)(Stream *);
    int32_t (*rate)(Stream *);
    int32_t (*setBuffer)(Stream *, int32_t);
    int32_t (*getBuffer)(Stream *);
    int32_t (*capacity)(Stream *);
    int32_t (*xruns)(Stream *);
    int32_t (*sharing)(Stream *);
    int32_t (*performance)(Stream *);
    int64_t (*written)(Stream *);
    int32_t (*timestamp)(Stream *, clockid_t, int64_t *, int64_t *);
} aa;

static Stream *stream;
static atomic_int broken, running;
static int seen_xruns, bursts, want_open, tries;
static double latency_ms, retry_at;

static int32_t on_data(Stream *s, void *user, void *audio, int32_t frames)
{
    float *out = audio;
    (void)s;
    if (!atomic_load(&running)) {
        memset(out, 0, (size_t)frames * 2 * sizeof(float));
        return 0;
    }
    while (frames > 0) {                /* (always far below the limit; here for safety) */
        int n = frames < 2048 ? frames : 2048;
        resample_pull(user, out, n);
        out += 2 * n;
        frames -= n;
    }
    return 0;                           /* keep going */
}

/* headphones in or out: the phone drops the stream and we open a new one */
static void on_error(Stream *s, void *user, int32_t error)
{
    (void)s;
    (void)user;
    (void)error;
    atomic_store(&broken, 1);
}

static int load(void)
{
    if (aa.lib)
        return 1;
    aa.lib = dlopen("libaaudio.so", RTLD_NOW);
    if (!aa.lib)
        return 0;
#define GET(field, name) *(void **)&aa.field = dlsym(aa.lib, name)
    GET(createBuilder, "AAudio_createStreamBuilder");
    GET(setDirection, "AAudioStreamBuilder_setDirection");
    GET(setSharing, "AAudioStreamBuilder_setSharingMode");
    GET(setPerformance, "AAudioStreamBuilder_setPerformanceMode");
    GET(setFormat, "AAudioStreamBuilder_setFormat");
    GET(setChannels, "AAudioStreamBuilder_setChannelCount");
    GET(setUsage, "AAudioStreamBuilder_setUsage");
    GET(setContent, "AAudioStreamBuilder_setContentType");
    GET(setData, "AAudioStreamBuilder_setDataCallback");
    GET(setError, "AAudioStreamBuilder_setErrorCallback");
    GET(open, "AAudioStreamBuilder_openStream");
    GET(deleteBuilder, "AAudioStreamBuilder_delete");
    GET(start, "AAudioStream_requestStart");
    GET(stop, "AAudioStream_requestStop");
    GET(close, "AAudioStream_close");
    GET(burst, "AAudioStream_getFramesPerBurst");
    GET(rate, "AAudioStream_getSampleRate");
    GET(setBuffer, "AAudioStream_setBufferSizeInFrames");
    GET(getBuffer, "AAudioStream_getBufferSizeInFrames");
    GET(capacity, "AAudioStream_getBufferCapacityInFrames");
    GET(xruns, "AAudioStream_getXRunCount");
    GET(sharing, "AAudioStream_getSharingMode");
    GET(performance, "AAudioStream_getPerformanceMode");
    GET(written, "AAudioStream_getFramesWritten");
    GET(timestamp, "AAudioStream_getTimestamp");
#undef GET
    if (!aa.createBuilder || !aa.open || !aa.start || !aa.close || !aa.setData || !aa.setBuffer) {
        dlclose(aa.lib);
        memset(&aa, 0, sizeof aa);
        return 0;
    }
    return 1;
}

static int open_stream(engine_t *e)
{
    Builder *b = NULL;
    int32_t burst;
    if (!load() || aa.createBuilder(&b) != 0)
        return 0;
    aa.setDirection(b, 0);              /* output */
    aa.setSharing(b, 0);                /* exclusive if the phone allows it, else it falls back by itself */
    aa.setPerformance(b, 12);           /* low latency */
    aa.setFormat(b, 2);                 /* 32-bit float */
    aa.setChannels(b, 2);
    if (aa.setUsage)
        aa.setUsage(b, 1);              /* media */
    if (aa.setContent)
        aa.setContent(b, 2);            /* music */
    aa.setData(b, on_data, e);
    aa.setError(b, on_error, e);
    if (aa.open(b, &stream) != 0) {
        stream = NULL;
        aa.deleteBuilder(b);
        return 0;
    }
    aa.deleteBuilder(b);
    burst = aa.burst(stream);
    if (burst < 16)
        burst = 192;
    if (bursts < 2)
        bursts = 2;
    aa.setBuffer(stream, burst * bursts);
    seen_xruns = 0;
    resample_setup(aa.rate(stream));
    atomic_store(&broken, 0);
    atomic_store(&running, 1);
    if (aa.start(stream) != 0) {
        atomic_store(&running, 0);
        aa.close(stream);
        stream = NULL;
        return 0;
    }
    latency_ms = 1000.0 * burst * bursts / aa.rate(stream) + 5.0;
    return 1;
}

static void close_stream(void)
{
    if (!stream)
        return;
    atomic_store(&running, 0);
    if (aa.stop)
        aa.stop(stream);
    aa.close(stream);
    stream = NULL;
}

int android_audio_open(engine_t *e)
{
    want_open = 1;
    tries = 0;
    if (stream && !atomic_load(&broken))
        return 1;
    close_stream();
    return open_stream(e);
}

void android_audio_close(void)
{
    want_open = 0;
    close_stream();
}

/* From the main thread, every frame: reopen after a change of headphones, give
 * the phone a little more to hold if it ran dry, measure the delay. */
void android_audio_poll(engine_t *e)
{
    int64_t frame, at;
    int x;
    double now = seconds_now();
    if (!want_open)
        return;
    if (!stream || atomic_load(&broken)) {
        if (now < retry_at)
            return;
        retry_at = now + (tries < 5 ? 0.2 : 2.0);
        tries++;
        close_stream();
        if (open_stream(e))
            tries = 0;
        return;
    }
    x = aa.xruns ? aa.xruns(stream) : 0;
    if (x > seen_xruns) {
        seen_xruns = x;
        if (bursts < 8 && aa.burst(stream) * (bursts + 1) <= aa.capacity(stream)) {
            bursts++;
            aa.setBuffer(stream, aa.burst(stream) * bursts);
        }
    }
    if (aa.timestamp && aa.timestamp(stream, CLOCK_MONOTONIC, &frame, &at) == 0) {
        double rate = aa.rate(stream), shown = (double)frame + (now - (double)at * 1e-9) * rate;
        double ms = ((double)aa.written(stream) - shown) / rate * 1000.0;
        if (ms > 0.0 && ms < 500.0)
            latency_ms += (ms - latency_ms) * 0.05;
    }
}

/* 0 running, 1 delay in ms, 2 sample rate, 3 burst, 4 bursts held, 5 dropouts, 6 exclusive, 7 low latency granted */
double android_audio_info(int what)
{
    if (!stream)
        return 0.0;
    switch (what) {
    case 0: return !atomic_load(&broken);
    case 1: return latency_ms;
    case 2: return aa.rate(stream);
    case 3: return aa.burst(stream);
    case 4: return bursts;
    case 5: return seen_xruns;
    case 6: return aa.sharing && aa.sharing(stream) == 0;
    case 7: return aa.performance && aa.performance(stream) == 12;
    default: return 0.0;
    }
}

#endif
