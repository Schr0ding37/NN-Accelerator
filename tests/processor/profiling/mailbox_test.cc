#include <stddef.h>
#include <stdint.h>

#include "profiling.h"

// ============================================================
// Debug Mailbox
// ============================================================

#define DEBUG_MAGIC       0x44424731ULL

#define DEBUG_STATUS_INIT    0
#define DEBUG_STATUS_RUNNING 1
#define DEBUG_STATUS_PASS    2
#define DEBUG_STATUS_FAIL    3

#define DEBUG_STAGE_START     1
#define DEBUG_STAGE_COMPLETE  8

#define DEBUG_MAX_OUTPUTS 1000

struct DebugMailbox {
    volatile uint64_t magic;
    volatile uint64_t status;
    volatile uint64_t stage;
    volatile uint64_t error_code;

    volatile int64_t top1;
    volatile int64_t output_count;

    volatile int8_t output[DEBUG_MAX_OUTPUTS];
};

static_assert(sizeof(DebugMailbox) == 1048,
              "Unexpected DebugMailbox layout");

// ============================================================
// Mailboxes
// ============================================================

// C linkage is required because testbench finds symbols by name.
extern "C" {

__attribute__((section(".profile_mailbox"), aligned(16), used))
volatile nn_profile::Mailbox __profile_mailbox = {
    nn_profile::kMagic,
    0,
    nn_profile::kCapacity,
    {}
};

__attribute__((section(".debug_mailbox"), aligned(16), used))
volatile DebugMailbox debug_mailbox = {
    DEBUG_MAGIC,
    DEBUG_STATUS_INIT,
    DEBUG_STAGE_START,
    0,
    -1,
    0,
    {}
};

volatile uint64_t tohost
    __attribute__((section(".tohost"), aligned(8))) = 0;

volatile uint64_t fromhost
    __attribute__((section(".fromhost"), aligned(8))) = 0;

}

// ============================================================
// Profiling workload
// ============================================================

static void RunOperator(
    uint32_t operator_id,
    int32_t builtin_code,
    uint64_t iterations)
{
    nn_profile::EmitEvent(
        &__profile_mailbox,
        nn_profile::kBegin,
        0,
        operator_id,
        builtin_code
    );

    volatile uint64_t accumulator = 0;

    for (uint64_t i = 0; i < iterations; ++i) {
        accumulator += i * 3 + operator_id;
    }

    // Prevent the workload from being optimized away.
    asm volatile("" : : "r"(accumulator) : "memory");

    nn_profile::EmitEvent(
        &__profile_mailbox,
        nn_profile::kEnd,
        0,
        operator_id,
        builtin_code
    );
}

// ============================================================
// Debug Mailbox test
// ============================================================

static void TestDebugMailbox()
{
    debug_mailbox.magic = DEBUG_MAGIC;

    debug_mailbox.status = DEBUG_STATUS_RUNNING;
    debug_mailbox.stage = DEBUG_STAGE_START;
    debug_mailbox.error_code = 0;

    debug_mailbox.top1 = 3;
    debug_mailbox.output_count = 8;

    // Test byte-sized stores (SB).
    debug_mailbox.output[0] = 0x11;
    debug_mailbox.output[1] = 0x22;
    debug_mailbox.output[2] = 0x33;
    debug_mailbox.output[3] = 0x44;
    debug_mailbox.output[4] = 0x55;
    debug_mailbox.output[5] = 0x66;
    debug_mailbox.output[6] = 0x77;
    debug_mailbox.output[7] = 0x7F;

    debug_mailbox.stage = DEBUG_STAGE_COMPLETE;
    debug_mailbox.status = DEBUG_STATUS_PASS;
}

// ============================================================
// Main
// ============================================================

int main()
{
    // Profiling mailbox test:
    // builtin 3: two invocations
    // builtin 4: one invocation

    RunOperator(0, 3, 100);
    RunOperator(1, 3, 200);
    RunOperator(2, 4, 150);

    // Debug mailbox test.
    TestDebugMailbox();

    asm volatile("fence iorw, iorw" ::: "memory");

    // Signal test completion to CV-Wally testbench.
    tohost = 1;

    while (1) {
        asm volatile("nop");
    }

    return 0;
}