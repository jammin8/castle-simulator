#include "stack.h"
#include <mach/thread_state.h>
#include <sys/resource.h>
#include <pthread.h>

#define STRIP(p) ((uintptr_t)(p) & 0x0000007fffffffffULL)

int stackOf(thread_t thread, uintptr_t *out, int limit) {
    if (thread_suspend(thread) != KERN_SUCCESS) return 0;
    arm_thread_state64_t state;
    mach_msg_type_number_t count = ARM_THREAD_STATE64_COUNT;
    int n = 0;
    if (thread_get_state(thread, ARM_THREAD_STATE64, (thread_state_t)&state, &count) == KERN_SUCCESS) {
        out[n++] = STRIP(arm_thread_state64_get_pc(state));
        if (n < limit) out[n++] = STRIP(arm_thread_state64_get_lr(state));
        uintptr_t fp = STRIP(arm_thread_state64_get_fp(state));
        while (n < limit && fp > 0x1000 && (fp & 7) == 0) {
            uintptr_t pair[2];
            vm_size_t got = 0;
            if (vm_read_overwrite(mach_task_self(), fp, sizeof pair, (vm_address_t)pair, &got) != KERN_SUCCESS || got != sizeof pair) break;
            uintptr_t next = STRIP(pair[0]), back = STRIP(pair[1]);
            if (back == 0) break;
            out[n++] = back;
            if (next <= fp) break;
            fp = next;
        }
    }
    thread_resume(thread);
    return n;
}

uint64_t footprintBytes(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return 0;
    return info.phys_footprint;
}

uint64_t footprintPeak(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return 0;
    return info.ledger_phys_footprint_peak;
}
