```markdown
# Quantized Neural Network Acceleration on RV64IMC

## Overview

This project investigates software and hardware acceleration of INT8 quantized neural network inference on the RISC-V RV64IMC architecture.

The target hardware platform is [CV-Wally](https://github.com/openhwgroup/cvw). [Spike](https://github.com/riscv-software-src/riscv-isa-sim) is used for ISA-level functional simulation and dynamic instruction profiling, while CV-Wally with Verilator is used for RTL-level execution and cycle-level performance evaluation.

The workload is an INT8 quantized ResNet-18 model running on TensorFlow Lite for Microcontrollers (TFLM).

The project evaluates software optimization and custom ISA extensions through multiple implementation variants.

## Experimental Variants

| Variant | Description |
|---|---|
| B0 | Baseline implementation using the original scalar convolution kernel |
| B1 | Software-optimized implementation using 4-way loop unrolling |
| X1 | B1 with the custom `Xqmac8` instruction |
| X2 | X1 with the additional `Xrequant` instruction |

The variants are designed to evaluate the effects of software optimization and custom ISA extensions separately.

## Repository Structure

```text
NN-accelerator_final/
├── common/
│   ├── inference.cc       # Shared inference implementation
│   ├── input_image.h      # Input image data
│   ├── link.ld            # Bare-metal linker script
│   ├── op_resolver.h      # TFLM operator registration
│   └── start.S            # Bare-metal startup code
├── variants/
│   ├── B0/                # Baseline configuration
│   ├── B1/                # Software optimization
│   ├── X1/                # Xqmac8 implementation
│   └── X2/                # Xqmac8 + Xrequant implementation
├── model/
│   ├── resnet18_int8_channelwise.tflite
│   ├── dog.jpg
│   └── imagenet_classes.txt
├── scripts/
│   ├── compare_versions.py
│   └── convert_tflite_to_header.py
├── tests/
│   └── xqmac8/
│       └── xqmac8_test.cc
├── results/
│   ├── B0/
│   ├── B1/
│   ├── X1/
│   └── X2/
├── build/                 # Generated build artifacts
├── third_party/
│   ├── cvw/               # CV-Wally submodule
│   └── tflite-micro/      # TFLM submodule
├── DESIGN.md
├── EXPERIMENTS.md
└── Makefile
```

Generated files under `build/` and experimental outputs under `results/` are organized by variant.

## External Dependencies

The project uses the following external repositories:

- **CV-Wally**: RISC-V processor RTL, custom instruction implementation, and hardware verification.
- **TensorFlow Lite for Microcontrollers (TFLM)**: Neural network inference framework and convolution kernel implementation.
- **Spike**: RISC-V ISA simulator with support for custom instruction extensions.

External repositories are maintained as Git submodules where applicable.

## Evaluation Methodology

The project uses two levels of evaluation.

### 1. ISA-level Evaluation with Spike

Spike is used to evaluate instruction-level behavior and functional correctness.

Metrics include:

- Inference functional correctness.
- Dynamic instruction count.
- Instruction distribution and instruction mix.
- Custom instruction utilization.
- Output tensor comparison between variants.

The simulator produces execution histograms and debug mailbox output. The analysis script uses the histogram and disassembly to map executed PCs to instructions.

### 2. RTL-level Evaluation with CV-Wally

CV-Wally with Verilator is used to evaluate the actual processor RTL implementation.

Metrics include:

- Inference functional correctness.
- Retired instruction count.
- Cycle count.
- CPI.
- Hardware synthesis area and other PPA metrics, where available.

Dynamic instruction count from Spike and cycle count from RTL simulation are different metrics and must be reported separately.

## Build and Execution

The Makefile provides commands for building, running, and analyzing each variant.

The default variant is `B0`. Use `VARIANT` to select another implementation.

## Environment

The following tools are required:

- RISC-V GNU Toolchain
- Spike RISC-V ISA Simulator
- CV-Wally with Verilator

The Makefile provides configurable paths for these tools:

| Variable | Description |
|---|---|
| `RISCV_PREFIX` | RISC-V GNU toolchain prefix |
| `SPIKE` | Spike executable |
| `WSIM` | CV-Wally simulation wrapper |

By default, `WSIM` is resolved relative to the repository root, while the toolchain and Spike paths use their respective default installation locations.

You can override these variables when invoking `make` if necessary.

Make sure the RISC-V toolchain, Spike, and CV-Wally are properly installed before building or running simulations.

### 1. Build

Build the Spike executable:

```bash
make VARIANT=B0 spike
```

Other variants:

```bash
make VARIANT=B1 spike
make VARIANT=X1 spike
make VARIANT=X2 spike
```

Build the CV-Wally executable:

```bash
make VARIANT=B0 wally
```

The build artifacts are generated under:

```text
build/<VARIANT>/spike/
build/<VARIANT>/wally/
```

### 2. Run Spike Simulation

Run a variant on Spike:

```bash
make VARIANT=B0 run-spike
```

For example, run X1:

```bash
make VARIANT=X1 run-spike
```

The simulation generates:

| File | Description |
|---|---|
| `results/<VARIANT>/spike_histogram.txt` | Spike execution output and instruction histogram |
| `results/<VARIANT>/debug_mailbox.txt` | Inference status and output tensor |

The debug mailbox contains inference status information, including:

- Mailbox magic value.
- Inference status and execution stage.
- Error code.
- Top-1 output index.
- Output tensor element count.
- Quantized output values.

A successful inference should report:

- Status: `PASS`
- Stage: `COMPLETE`
- Error code: `0`
- Output count: `1000`

### 3. Analyze a Single Variant

After a Spike simulation has completed, generate a summary:

```bash
make VARIANT=B0 summarize-spike
```

For another variant:

```bash
make VARIANT=X1 summarize-spike
```

The analysis script reads the existing histogram, disassembly, and debug mailbox files.

It reports:

- Dynamic instruction count.
- Number of unique executed PCs.
- Percentage of execution PCs mapped to disassembled instructions.
- Inference output validation.
- Output tensor information.

The summary is saved to:

```text
results/<VARIANT>/spike_summary.txt
```

**Important:** `summarize-spike` only analyzes existing simulation results. It does not execute Spike again.

### 4. Compare Two Variants

Compare the existing results of two variants:

```bash
make compare-spike A=B0 B=B1
```

For example, compare B0 and X1:

```bash
make compare-spike A=B0 B=X1
```

The comparison script reads the existing result files of both variants and reports:

- Dynamic instruction counts.
- Dynamic instruction count change.
- Number of different output tensor elements.
- Whether the output tensors are identical.

The comparison report is saved to:

```text
results/<A>_vs_<B>_comparison.txt
```

For example:

```text
results/B0_vs_X1_comparison.txt
```

**Important:** `compare-spike` does not rebuild the executables or rerun Spike. It only analyzes existing simulation artifacts.

Both variants must already have the required files:

```text
results/<VARIANT>/spike_histogram.txt
results/<VARIANT>/debug_mailbox.txt
build/<VARIANT>/spike/resnet18_inference.objdump
```

If any required file is missing or outdated, build or run the corresponding variant first.

### 5. Run Both Variants and Compare

When a fresh execution is required, use:

```bash
make regression-spike A=B0 B=X1
```

This target is intended for running the selected variants and comparing their results.

Use `compare-spike` instead when the required simulation artifacts already exist and do not need to be regenerated.

### 6. Run CV-Wally Simulation

Run a variant on CV-Wally with Verilator:

```bash
make VARIANT=B0 run-wally
```

For example:

```bash
make VARIANT=X1 run-wally
```

The simulation output is saved to:

```text
results/<VARIANT>/wally_simulation.txt
```

The Wally simulation is used for RTL-level functional and performance evaluation.

### 7. Run All Variants

Build all variants for Spike:

```bash
make all-spike
```

Build all variants for CV-Wally:

```bash
make all-wally
```

These commands build the variants. They should not be confused with running all simulations and collecting all performance results.

### 8. Xqmac8 Standalone Regression Test

A standalone Spike test is provided for validating the `Xqmac8` instruction independently of neural network inference.

Build the test:

```bash
make xqmac8-test
```

Run the test:

```bash
make run-xqmac8-test
```

A successful test reports:

```text
========================================
XQMAC8 TEST: PASS
========================================
```

The test covers signed 8-bit multiplication lanes, accumulator behavior, overflow, source independence, register aliases, and deterministic random test cases.

This is an ISA-level regression test and does not replace CV-Wally RTL verification.

## Result Management

Experimental results are organized by variant:

```text
results/
├── B0/
│   ├── spike_histogram.txt
│   ├── debug_mailbox.txt
│   ├── spike_summary.txt
│   └── wally_simulation.txt
├── B1/
├── X1/
└── X2/
```

Comparison reports are stored in the `results/` directory:

```text
results/B0_vs_B1_comparison.txt
results/B0_vs_X1_comparison.txt
```

The `build/` directory contains generated executables, object files, disassembly, and other build artifacts.

For reproducible experiments, retain the simulation outputs and the corresponding executable/disassembly files used to generate each report.

## Project Status

The project currently includes:

- Shared bare-metal inference source for the experimental variants.
- Makefile-based build system.
- Spike build and execution flow.
- Debug mailbox for inference status and output tensor collection.
- Automated Spike result summarization.
- Automated comparison of inference outputs and dynamic instruction counts.
- Standalone Xqmac8 Spike regression test.
- CV-Wally build and Verilator execution flow.

Further work includes completing and validating the B0, B1, X1, and X2 implementations on both Spike and CV-Wally, collecting cycle-level performance data, and evaluating hardware synthesis PPA.

## License

See the license terms of this repository and its external dependencies.
```