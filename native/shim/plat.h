/* A stand-in for the FM-1's own platform header (include/plat.h in David Amo's
 * repositories). His sound code asks it for only two things: a memory region
 * for big buffers, and a second processor core to hand the reverb to. Here the
 * buffers are ordinary memory and the reverb is worked out on the spot. */
#pragma once
#include <stdint.h>

#define PLAT_POOL

static inline int plat_cpu2_run(void (*fn)(uint32_t), uint32_t arg)
{
    (void)fn;
    (void)arg;
    return 0; /* "no second core took it": the caller does the work itself */
}
static inline int plat_cpu2_wait(void) { return 0; }
