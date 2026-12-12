
#include <cstddef>
#include <cstdint>

#include "tensorflow/lite/micro/micro_interpreter.h"
#include "tensorflow/lite/micro/schema/schema_generated.h"

#include "model_data.h"
#include "op_resolver.h"
#include "input_image.h"

#include "profiling.h"

extern "C" {
__attribute__((section(".profile_mailbox"), aligned(16), used))
volatile nn_profile::Mailbox __profile_mailbox = {
    nn_profile::kMagic,
    0,
    nn_profile::kCapacity,
    {}
};
}



// ============================================================
// Debug Mailbox
// ============================================================

#define DEBUG_MAGIC       0x44424731ULL

#define DEBUG_STATUS_INIT    0
#define DEBUG_STATUS_RUNNING 1
#define DEBUG_STATUS_PASS    2
#define DEBUG_STATUS_FAIL    3

#define DEBUG_STAGE_START            1
#define DEBUG_STAGE_MODEL_CHECK      2
#define DEBUG_STAGE_REGISTER_OPS     3
#define DEBUG_STAGE_ALLOCATE_TENSORS 4
#define DEBUG_STAGE_INPUT_CHECK      5
#define DEBUG_STAGE_INVOKE           6
#define DEBUG_STAGE_OUTPUT_CHECK     7
#define DEBUG_STAGE_COMPLETE         8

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

// ============================================================
// Memory-mapped debug data
// ============================================================

volatile uint64_t tohost
    __attribute__((section(".tohost"), aligned(8))) = 0;

volatile uint64_t fromhost
    __attribute__((section(".fromhost"), aligned(8))) = 0;

volatile DebugMailbox debug_mailbox
    __attribute__((section(".debug_mailbox"), aligned(16))) = {
        DEBUG_MAGIC,
        DEBUG_STATUS_INIT,
        DEBUG_STAGE_START,
        0,
        -1,
        0,
        {}
    };

// ============================================================
// Tensor arena
// ============================================================

namespace {

constexpr std::size_t kTensorArenaSize = 2 * 1024 * 1024;

alignas(16) std::uint8_t tensor_arena[kTensorArenaSize];

// ============================================================
// Error handling
// ============================================================

[[noreturn]]
void DebugFail(uint64_t stage, uint64_t error_code)
{
    debug_mailbox.stage = stage;
    debug_mailbox.error_code = error_code;
    debug_mailbox.status = DEBUG_STATUS_FAIL;

    asm volatile("fence rw, rw" ::: "memory");

    tohost = 3;

    while (1) {
        asm volatile("nop");
    }
}

}  // namespace

// ============================================================
// Main
// ============================================================

int main()
{
    debug_mailbox.status = DEBUG_STATUS_RUNNING;
    debug_mailbox.stage = DEBUG_STAGE_START;

    // --------------------------------------------------------
    // 1. Model check
    // --------------------------------------------------------

    debug_mailbox.stage = DEBUG_STAGE_MODEL_CHECK;

    const tflite::Model* model =
        tflite::GetModel(g_model_data);

    if (model == nullptr ||
        model->version() != TFLITE_SCHEMA_VERSION) {
        DebugFail(DEBUG_STAGE_MODEL_CHECK, 1);
    }

    // --------------------------------------------------------
    // 2. Register operators
    // --------------------------------------------------------

    debug_mailbox.stage = DEBUG_STAGE_REGISTER_OPS;

    ResNet18OpResolver resolver;

    if (RegisterResNet18Ops(resolver) != kTfLiteOk) {
        DebugFail(DEBUG_STAGE_REGISTER_OPS, 2);
    }

    // --------------------------------------------------------
    // 3. Create interpreter and allocate tensors
    // --------------------------------------------------------

    debug_mailbox.stage = DEBUG_STAGE_ALLOCATE_TENSORS;

    tflite::MicroInterpreter interpreter(
        model,
        resolver,
        tensor_arena,
        kTensorArenaSize
    );

    if (interpreter.AllocateTensors() != kTfLiteOk) {
        DebugFail(DEBUG_STAGE_ALLOCATE_TENSORS, 3);
    }

    // --------------------------------------------------------
    // 4. Check input tensor
    // --------------------------------------------------------

    debug_mailbox.stage = DEBUG_STAGE_INPUT_CHECK;

    TfLiteTensor* input = interpreter.input(0);
    TfLiteTensor* output = interpreter.output(0);

    if (input == nullptr ||
        output == nullptr ||
        input->type != kTfLiteInt8 ||
        input->data.int8 == nullptr ||
        input->bytes != g_resnet18_test_image_data_len) {
        DebugFail(DEBUG_STAGE_INPUT_CHECK, 4);
    }

    // --------------------------------------------------------
    // 5. Copy input image
    // --------------------------------------------------------

    __builtin_memcpy(
        input->data.int8,
        g_resnet18_test_image_data,
        input->bytes
    );

    // --------------------------------------------------------
    // 6. Run inference
    // --------------------------------------------------------

    debug_mailbox.stage = DEBUG_STAGE_INVOKE;

    if (interpreter.Invoke() != kTfLiteOk) {
        DebugFail(DEBUG_STAGE_INVOKE, 5);
    }

    // --------------------------------------------------------
    // 7. Check output tensor
    // --------------------------------------------------------

    debug_mailbox.stage = DEBUG_STAGE_OUTPUT_CHECK;

    if (output == nullptr ||
        output->type != kTfLiteInt8 ||
        output->data.int8 == nullptr ||
        output->bytes == 0 ||
        output->bytes > DEBUG_MAX_OUTPUTS) {
        DebugFail(DEBUG_STAGE_OUTPUT_CHECK, 6);
    }

    // --------------------------------------------------------
    // 8. Save output and calculate Top-1
    // --------------------------------------------------------

    const int8_t* output_data = output->data.int8;
    const std::size_t output_count = output->bytes;

    debug_mailbox.output_count = output_count;

    std::size_t best_index = 0;
    int8_t best_value = output_data[0];

    for (std::size_t i = 0; i < output_count; ++i) {
        const int8_t value = output_data[i];

        debug_mailbox.output[i] = value;

        if (value > best_value) {
            best_value = value;
            best_index = i;
        }
    }

    debug_mailbox.top1 = static_cast<int64_t>(best_index);

    // --------------------------------------------------------
    // 9. Report success
    // --------------------------------------------------------

    debug_mailbox.stage = DEBUG_STAGE_COMPLETE;

    asm volatile("fence rw, rw" ::: "memory");

    debug_mailbox.status = DEBUG_STATUS_PASS;

    asm volatile("fence rw, rw" ::: "memory");

    tohost = 1;


    while (1) {
        asm volatile("nop");
    }

    return 0;
}

/*

~/riscv/riscv-isa-sim/build/spike \
    --isa=rv64imc \
    --dump-debug-mailbox=results/debug_mailbox.txt \
    -g \
    build/spike/resnet18_inference.elf 2>&1 | \
    tee results/resnet18_inference_histogram.txt


*/
