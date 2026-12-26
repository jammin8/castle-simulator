#include <stddef.h>
#include <stdint.h>
#include <mach/mach.h>
int stackOf(thread_t thread, uintptr_t *out, int limit);
uint64_t footprintBytes(void);
uint64_t footprintPeak(void);
