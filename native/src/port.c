/* The few things that differ between operating systems: a lock and a clock. */
#include "sprocket.h"

#ifdef _WIN32

__declspec(dllimport) void __stdcall AcquireSRWLockExclusive(void **lock);
__declspec(dllimport) void __stdcall ReleaseSRWLockExclusive(void **lock);
__declspec(dllimport) int __stdcall QueryPerformanceCounter(int64_t *t);
__declspec(dllimport) int __stdcall QueryPerformanceFrequency(int64_t *f);

void lock_init(lock_t *l) { l->p = 0; }
void lock_free(lock_t *l) { (void)l; }
void lock_take(lock_t *l) { AcquireSRWLockExclusive(&l->p); }
void lock_give(lock_t *l) { ReleaseSRWLockExclusive(&l->p); }
double seconds_now(void)
{
    int64_t t, f;
    QueryPerformanceCounter(&t);
    QueryPerformanceFrequency(&f);
    return (double)t / (double)f;
}

#else

#include <time.h>
#ifdef __ANDROID__
#include <dlfcn.h>
#endif

/* While the app holds the lock, the system lets it run as urgently as the
 * sound thread that is waiting for it. */
static void urgent(pthread_mutexattr_t *at)
{
#ifdef __ANDROID__
    /* arrived in Android 9; looked up so older phones still start */
    int (*fn)(pthread_mutexattr_t *, int) = (int (*)(pthread_mutexattr_t *, int))dlsym(RTLD_DEFAULT, "pthread_mutexattr_setprotocol");
    if (fn)
        fn(at, 1); /* PTHREAD_PRIO_INHERIT */
#else
    pthread_mutexattr_setprotocol(at, PTHREAD_PRIO_INHERIT);
#endif
}

void lock_init(lock_t *l)
{
    pthread_mutexattr_t at;
    pthread_mutexattr_init(&at);
    urgent(&at);
    if (pthread_mutex_init(l, &at) != 0)
        pthread_mutex_init(l, NULL);
    pthread_mutexattr_destroy(&at);
}
void lock_free(lock_t *l) { pthread_mutex_destroy(l); }
void lock_take(lock_t *l) { pthread_mutex_lock(l); }
void lock_give(lock_t *l) { pthread_mutex_unlock(l); }
double seconds_now(void)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (double)t.tv_sec + (double)t.tv_nsec * 1e-9;
}

#endif
