# Quantized Neural Network Acceleration on RV64IMC

## Overview

This project investigates software and hardware acceleration of INT8 quantized neural network inference on the RISC-V RV64IMC architecture.

The target platform is CV-Wally. Spike is used for ISA-level functional simulation and dynamic instruction profiling, while CV-Wally with Verilator is used for RTL-level execution and cycle-level performance evaluation.

The workload is an INT8 quantized ResNet-18 model running on TensorFlow Lite for Microcontrollers (TFLM).

## Experimental Variants

| Variant | Description |
|---|---|
| B0 | Baseline implementation using the original scalar convolution kernel |
| B1 | Software-optimized implementation using 4-way loop unrolling |
| X1 | B1 with the custom Xqmac8 instruction |
| X2 | X1 with the additional Xrequant instruction |

The purpose of these variants is to evaluate the effects of software optimization and custom ISA extensions separately.

## Repository Structure

```text
NN-accelerator/
├── common/          # Shared inference source and bare-metal startup files
├── variants/        # Configuration and documentation for B0/B1/X1/X2
├── model/           # TFLite model and input data
├── scripts/         # Build, execution, and result analysis scripts
├── results/         # Experimental results organized by variant
├── docs/            # Technical documentation
└── third_party/     # External repositories managed as Git submodules
```

## External Dependencies

The project uses the following external repositories:

- **CV-Wally**: RISC-V processor RTL, custom instruction implementation, and hardware verification.
- **TensorFlow Lite for Microcontrollers**: Neural network inference framework and modified convolution kernels.

These dependencies will be maintained as Git submodules.

## Evaluation Methodology

Two levels of evaluation are performed:

1. **ISA-level evaluation with Spike**
   - Functional correctness.
   - Dynamic instruction count.
   - Instruction distribution and custom instruction utilization.

2. **RTL-level evaluation with CV-Wally**
   - Functional correctness.
   - Retired instruction count.
   - Cycle count and CPI.
   - Hardware synthesis area and other PPA metrics, where available.

Dynamic instruction count and RTL cycle count are different metrics and will be reported separately.

## Build and Execution

Build and execution procedures will be documented after the build system and external dependencies are integrated.

## Project Status

The repository is currently being organized. Experimental results and implementation details will be added as the B0, B1, X1, and X2 variants are finalized.