# System Design

## 1. Project Architecture

This project evaluates INT8 quantized neural network acceleration on a RISC-V RV64IMC processor.

The system consists of four major components:

1. Application and inference software.
2. TensorFlow Lite for Microcontrollers (TFLM).
3. RISC-V processor implementation (CV-Wally).
4. ISA-level simulator (Spike).

The ResNet-18 inference application is shared across experimental variants. Differences between variants are isolated in the TFLM kernels, custom instruction usage, and build configuration.

## 2. Experimental Variants

### B0: Baseline

- Original scalar convolution implementation.
- No custom instructions.
- RV64IMC.

### B1: Software Optimization

- Four-way loop unrolling in the convolution kernel.
- No custom instructions.
- RV64IMC.

### X1: Multiply-Accumulate Extension

- Based on B1.
- Uses the Xqmac8 custom instruction.
- Xqmac8 performs eight signed INT8 multiplications and accumulates their sum.

### X2: Requantization Extension

- Based on X1.
- Adds the Xrequant custom instruction for quantized requantization.
- The exact instruction semantics are defined by the ISA implementation and its corresponding tests.

## 3. Software Architecture

The main application is maintained in `common/`.

It contains:

- `inference.cc`: shared inference flow.
- `input_image.h`: input image data.
- `model_data.h`: generated model data header.
- `op_resolver.h`: TFLM operator registration.
- `start.S`: bare-metal startup code.
- `link.ld`: linker script.

The `variants/` directory stores variant-specific build configuration and documentation.

The TFLM source is maintained independently and integrated as a Git submodule under `third_party/tflite-micro/`.

## 4. Hardware Architecture

CV-Wally is maintained as an independent Git repository and integrated as a submodule under `third_party/cvw/`.

The processor implementation is responsible for:

- Custom instruction decoding.
- Execution datapath.
- Register writeback.
- Pipeline hazard handling and forwarding.
- Regression tests.
- Cycle-level performance measurement.

The custom instructions must be verified at both the ISA and RTL levels.

## 5. Simulation and Evaluation

### Spike

Spike is used for:

- Functional verification of custom instructions.
- Bare-metal inference execution.
- Dynamic instruction profiling.
- Custom instruction utilization analysis.

The custom Spike modifications are maintained as a patch in the CV-Wally repository's installation scripts.

The installed Spike executable and build directory are development artifacts, not project submodules.

### CV-Wally

CV-Wally with Verilator is used for:

- RTL functional verification.
- Bare-metal inference execution.
- Retired instruction count.
- Cycle count and CPI.
- Hardware performance evaluation.

Spike dynamic instruction counts and CV-Wally retired instruction counts must be identified separately in reports.

## 6. Repository Responsibilities

The project is divided into three independent Git repositories.

| Repository | Responsibility |
|---|---|
| NN-accelerator | Inference application, experimental variants, model, scripts, and results |
| TFLM fork | Modified convolution kernels and RISC-V-specific software support |
| CV-Wally fork | Processor RTL, custom instruction implementation, verification, and Spike integration patch |

The main repository references specific commits of the two dependencies through Git submodules. This ensures that each experiment can be reproduced with the same software and hardware revisions.