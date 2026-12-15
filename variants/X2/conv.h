/* Copyright 2019 The TensorFlow Authors. All Rights Reserved.

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
==============================================================================*/
#ifndef TENSORFLOW_LITE_MICRO_KERNELS_INTERNAL_REFERENCE_INTEGER_OPS_CONV_H_
#define TENSORFLOW_LITE_MICRO_KERNELS_INTERNAL_REFERENCE_INTEGER_OPS_CONV_H_

#include <algorithm>

#include <stdint.h>

#include "tensorflow/lite/micro/kernels/internal/common.h"

namespace tflite {
namespace micro {
namespace reference_integer_ops {

// Xqmac8: 8 signed INT8 multiplications with 64-bit accumulation.
static inline uint64_t xqmac8(
    uint64_t acc,
    uint64_t packed_a,
    uint64_t packed_b) {

  uint64_t result;


  asm volatile (
      ".insn r4 0x0B, 0, 0, %0, %1, %2, %3"
      : "=&r"(result)
      : "r"(packed_a),
        "r"(packed_b),
        "r"(acc)
  );


  return result;

}

// Interpret the 64-bit Xqmac8 result as a signed two's-complement value.
static inline int64_t xqmac8_to_int64(uint64_t value) {
  if (value <= static_cast<uint64_t>(INT64_MAX)) {
    return static_cast<int64_t>(value);
  }

  return -1 - static_cast<int64_t>(UINT64_MAX - value);
}

// X1.3: Load 8 consecutive INT8 values using one 64-bit LD.
// Requires Zicclsm when ptr is not naturally 8-byte aligned.
static inline uint64_t xqmac8_load_u64(const int8_t* ptr) {
  uint64_t value;

  asm volatile (
      "ld %0, 0(%1)"
      : "=r"(value)
      : "r"(ptr)
      : "memory"
  );

  return value;
}

static inline int32_t xrequant(
    int32_t x,
    int32_t quantized_multiplier,
    int32_t shift) {


  int64_t result;


  asm volatile (
      ".insn r4 0x0B, 0, 1, %0, %1, %2, %3"
      : "=&r"(result)
      : "r"(static_cast<int64_t>(x)),
        "r"(static_cast<int64_t>(quantized_multiplier)),
        "r"(static_cast<int64_t>(shift))
  );


  return static_cast<int32_t>(result);
}




// Fixed-point per-channel-quantization convolution reference kernel.
inline void ConvPerChannel(
    const ConvParams& params, const int32_t* output_multiplier,
    const int32_t* output_shift, const RuntimeShape& input_shape,
    const int8_t* input_data, const RuntimeShape& filter_shape,
    const int8_t* filter_data, const RuntimeShape& bias_shape,
    const int32_t* bias_data, const RuntimeShape& output_shape,
    int8_t* output_data) {
  // Get parameters.
  const int32_t input_offset = params.input_offset;  // r = s(q - Z)
  const int stride_width = params.stride_width;
  const int stride_height = params.stride_height;
  const int dilation_width_factor = params.dilation_width_factor;
  const int dilation_height_factor = params.dilation_height_factor;
  const int pad_width = params.padding_values.width;
  const int pad_height = params.padding_values.height;
  const int32_t output_offset = params.output_offset;

  // Set min and max value of the output.
  const int32_t output_activation_min = params.quantized_activation_min;
  const int32_t output_activation_max = params.quantized_activation_max;

  // Consistency check.
  TFLITE_DCHECK_LE(output_activation_min, output_activation_max);
  TFLITE_DCHECK_EQ(input_shape.DimensionsCount(), 4);
  TFLITE_DCHECK_EQ(filter_shape.DimensionsCount(), 4);
  TFLITE_DCHECK_EQ(output_shape.DimensionsCount(), 4);
  const int batches = MatchingDim(input_shape, 0, output_shape, 0);
  const int input_depth = input_shape.Dims(3);
  const int output_depth = MatchingDim(filter_shape, 0, output_shape, 3);
  if (bias_data) {
    TFLITE_DCHECK_EQ(bias_shape.FlatSize(), output_depth);
  }

  // Check dimensions of the tensors.
  const int input_height = input_shape.Dims(1);
  const int input_width = input_shape.Dims(2);
  const int filter_height = filter_shape.Dims(1);
  const int filter_width = filter_shape.Dims(2);
  const int filter_input_depth = filter_shape.Dims(3);
  const int groups = input_depth / filter_input_depth;
  TFLITE_DCHECK_NE(groups, 0);
  TFLITE_DCHECK_EQ(input_depth % filter_input_depth, 0);
  const int filters_per_group = output_depth / groups;
  TFLITE_DCHECK_NE(filters_per_group, 0);
  const int output_height = output_shape.Dims(1);
  const int output_width = output_shape.Dims(2);
  for (int batch = 0; batch < batches; ++batch) {
    for (int out_y = 0; out_y < output_height; ++out_y) {
      const int in_y_origin = (out_y * stride_height) - pad_height;
      for (int out_x = 0; out_x < output_width; ++out_x) {
        const int in_x_origin = (out_x * stride_width) - pad_width;
        for (int out_channel = 0; out_channel < output_depth; ++out_channel) {
          auto group = out_channel / filters_per_group;
          int32_t acc = 0;
          for (int filter_y = 0; filter_y < filter_height; ++filter_y) {
            const int in_y = in_y_origin + dilation_height_factor * filter_y;
            for (int filter_x = 0; filter_x < filter_width; ++filter_x) {
              const int in_x = in_x_origin + dilation_width_factor * filter_x;

              // Zero padding by omitting the areas outside the image.
              const bool is_point_inside_image =
                  (in_x >= 0) && (in_x < input_width) && (in_y >= 0) &&
                  (in_y < input_height);

              if (!is_point_inside_image) {
                continue;
              }


              int in_channel = 0;

              // X1.3: process 8 INT8 channels using two 64-bit loads.
              for (; in_channel + 7 < filter_input_depth; in_channel += 8) {

                // Get the addresses of 8 consecutive input and weight bytes.
                const int8_t* input_ptr =
                    input_data + Offset(
                        input_shape, batch, in_y, in_x,
                        in_channel + group * filter_input_depth);

                const int8_t* weight_ptr =
                    filter_data + Offset(
                        filter_shape, out_channel, filter_y,
                        filter_x, in_channel);
                
                
                // X1.3: Verify 8-byte alignment before executing LD.
                // if ((reinterpret_cast<uintptr_t>(input_ptr) & 0x7) != 0 ||
                //     (reinterpret_cast<uintptr_t>(weight_ptr) & 0x7) != 0) {
                //   asm volatile("ebreak");
                // }


                // X1.3: Load 8 bytes directly using 64-bit LD.
                const uint64_t packed_input =
                    xqmac8_load_u64(input_ptr);

                const uint64_t packed_weight =
                    xqmac8_load_u64(weight_ptr);

                // Calculate the sum of 8 signed INT8 weights.
                // This is still required for input_offset correction.
                int32_t weight_sum = 0;

                #define XQMAC8_WEIGHT_SUM_LANE(LANE)                              \
                  do {                                                            \
                    uint32_t byte_val =                                           \
                        static_cast<uint32_t>(                                    \
                            (packed_weight >> (8 * (LANE))) & 0xFF);              \
                    int32_t filter_val =                                          \
                        (byte_val & 0x80) ?                                       \
                            static_cast<int32_t>(byte_val) - 256 :                \
                            static_cast<int32_t>(byte_val);                       \
                    weight_sum += filter_val;                                     \
                  } while (0)

                XQMAC8_WEIGHT_SUM_LANE(0);
                XQMAC8_WEIGHT_SUM_LANE(1);
                XQMAC8_WEIGHT_SUM_LANE(2);
                XQMAC8_WEIGHT_SUM_LANE(3);
                XQMAC8_WEIGHT_SUM_LANE(4);
                XQMAC8_WEIGHT_SUM_LANE(5);
                XQMAC8_WEIGHT_SUM_LANE(6);
                XQMAC8_WEIGHT_SUM_LANE(7);

                #undef XQMAC8_WEIGHT_SUM_LANE

                // Execute Xqmac8.
                const uint64_t xqmac_result = xqmac8(
                    static_cast<uint64_t>(static_cast<int64_t>(acc)),
                    packed_input,
                    packed_weight);

                // Convert the Xqmac8 result back to signed 64-bit.
                const int64_t raw_acc = xqmac8_to_int64(xqmac_result);

                // Restore the original input_offset contribution.
                // sum(weight[i] * (input[i] + input_offset))
                // = sum(weight[i] * input[i])
                //   + input_offset * sum(weight[i]).
                const int64_t corrected_acc =
                    raw_acc +
                    static_cast<int64_t>(input_offset) * weight_sum;

                // Preserve the original TFLM 32-bit accumulator.
                acc = static_cast<int32_t>(corrected_acc);
              }

              // Handle remaining 0~7 channels with the original scalar MAC.
              for (; in_channel < filter_input_depth; ++in_channel) {
                int32_t input_val =
                    input_data[Offset(input_shape, batch, in_y, in_x,
                                      in_channel + group * filter_input_depth)];

                int32_t filter_val =
                    filter_data[Offset(filter_shape, out_channel, filter_y,
                                      filter_x, in_channel)];

                acc += filter_val * (input_val + input_offset);
              }

            }
          }

          if (bias_data) {
            acc += bias_data[out_channel];
          }
          // acc = MultiplyByQuantizedMultiplier(
          //     acc, output_multiplier[out_channel], output_shift[out_channel]);
          
          acc = xrequant(
              acc, output_multiplier[out_channel], output_shift[out_channel]);

          acc += output_offset;
          acc = std::max(acc, output_activation_min);
          acc = std::min(acc, output_activation_max);
          output_data[Offset(output_shape, batch, out_y, out_x, out_channel)] =
              static_cast<int8_t>(acc);
        }
      }
    }
  }
}


// Fixed-point per-channel-quantization convolution reference kernel.
// 16-bit data and 8-bit filter
template <typename AccumScalar>
inline void ConvPerChannel(
    const ConvParams& params, const int32_t* output_multiplier,
    const int32_t* output_shift, const RuntimeShape& input_shape,
    const int16_t* input_data, const RuntimeShape& filter_shape,
    const int8_t* filter_data, const RuntimeShape& bias_shape,
    const AccumScalar* bias_data, const RuntimeShape& output_shape,
    int16_t* output_data) {
  // Get parameters.
  const int stride_width = params.stride_width;
  const int stride_height = params.stride_height;
  const int dilation_width_factor = params.dilation_width_factor;
  const int dilation_height_factor = params.dilation_height_factor;
  const int pad_width = params.padding_values.width;
  const int pad_height = params.padding_values.height;

  // Set min and max value of the output.
  const int32_t output_activation_min = params.quantized_activation_min;
  const int32_t output_activation_max = params.quantized_activation_max;

  // Consistency check.
  TFLITE_DCHECK_LE(output_activation_min, output_activation_max);
  TFLITE_DCHECK_EQ(input_shape.DimensionsCount(), 4);
  TFLITE_DCHECK_EQ(filter_shape.DimensionsCount(), 4);
  TFLITE_DCHECK_EQ(output_shape.DimensionsCount(), 4);
  const int batches = MatchingDim(input_shape, 0, output_shape, 0);
  const int input_depth = input_shape.Dims(3);
  const int output_depth = MatchingDim(filter_shape, 0, output_shape, 3);
  if (bias_data) {
    TFLITE_DCHECK_EQ(bias_shape.FlatSize(), output_depth);
  }

  // Check dimensions of the tensors.
  const int input_height = input_shape.Dims(1);
  const int input_width = input_shape.Dims(2);
  const int filter_height = filter_shape.Dims(1);
  const int filter_width = filter_shape.Dims(2);
  const int filter_input_depth = filter_shape.Dims(3);
  const int groups = input_depth / filter_input_depth;
  TFLITE_DCHECK_EQ(input_depth % filter_input_depth, 0);
  const int filters_per_group = output_depth / groups;
  const int output_height = output_shape.Dims(1);
  const int output_width = output_shape.Dims(2);
  for (int batch = 0; batch < batches; ++batch) {
    for (int out_y = 0; out_y < output_height; ++out_y) {
      const int in_y_origin = (out_y * stride_height) - pad_height;
      for (int out_x = 0; out_x < output_width; ++out_x) {
        const int in_x_origin = (out_x * stride_width) - pad_width;
        for (int out_channel = 0; out_channel < output_depth; ++out_channel) {
          auto group = out_channel / filters_per_group;
          AccumScalar acc = 0;
          for (int filter_y = 0; filter_y < filter_height; ++filter_y) {
            const int in_y = in_y_origin + dilation_height_factor * filter_y;
            for (int filter_x = 0; filter_x < filter_width; ++filter_x) {
              const int in_x = in_x_origin + dilation_width_factor * filter_x;

              // Zero padding by omitting the areas outside the image.
              const bool is_point_inside_image =
                  (in_x >= 0) && (in_x < input_width) && (in_y >= 0) &&
                  (in_y < input_height);

              if (!is_point_inside_image) {
                continue;
              }

              for (int in_channel = 0; in_channel < filter_input_depth;
                   ++in_channel) {
                int32_t input_val =
                    input_data[Offset(input_shape, batch, in_y, in_x,
                                      in_channel + group * filter_input_depth)];
                int32_t filter_val = filter_data[Offset(
                    filter_shape, out_channel, filter_y, filter_x, in_channel)];
                // Accumulate with 64 bits accumulator.
                // int64_t += int8_t * int16_t so the highest value we can
                // get from each accumulation is [-127, 127] * ([-32768,
                // 32767] -
                // [-32768, 32767]), which is [-8322945, 8322945].
                // log2(8322945) = 22.99.
                acc += filter_val * input_val;
              }
            }
          }
          if (bias_data) {
            acc += bias_data[out_channel];
          }
          int32_t scaled_acc = MultiplyByQuantizedMultiplier(
              acc, output_multiplier[out_channel], output_shift[out_channel]);
          scaled_acc = std::max(scaled_acc, output_activation_min);
          scaled_acc = std::min(scaled_acc, output_activation_max);
          output_data[Offset(output_shape, batch, out_y, out_x, out_channel)] =
              static_cast<int16_t>(scaled_acc);
        }
      }
    }
  }
}

}  // namespace reference_integer_ops
}  // namespace micro
}  // namespace tflite

#endif  // TENSORFLOW_LITE_MICRO_KERNELS_INTERNAL_REFERENCE_INTEGER_OPS_CONV_H_

/* make -f tensorflow/lite/micro/tools/make/Makefile TARGET=riscv64_generic TARGET_TOOLCHAIN_ROOT="$TOOLCHAIN_BIN/" SKIP_DOWNLOADS=1 tflm -j16 */