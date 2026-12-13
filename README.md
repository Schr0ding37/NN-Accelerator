# Quantized Neural Network Acceleration on RV64IMC

This project evaluates software and custom-instruction acceleration for INT8 quantized neural-network inference on an RV64IMC processor.

The project uses TensorFlow Lite Micro (TFLM), Spike, and a modified CORE-V Wally processor. It includes multiple inference variants, custom RISC-V instructions, processor-level tests, and profiling infrastructure.

## 1. Environment Setup

This section describes how to set up the development environment on a fresh Ubuntu installation.

### 1.1 Clone the Repository

Clone the repository with all submodules:

```bash
git clone --recurse-submodules <repository-url>
cd NN-accelerator_final
```

If the repository was cloned without submodules:

```bash
git submodule update --init --recursive
```

The project uses the following submodules:

- `third_party/cvw`: CORE-V Wally processor.
- `third_party/tflite-micro`: TensorFlow Lite Micro.

### 1.2 Docker Environment (Optional)

The project provides a Dockerfile for creating an isolated Ubuntu 24.04 development environment.

Docker can be used instead of installing the development dependencies directly on the host system. The Docker image uses the pinned CV-Wally submodule and its toolchain installation scripts, including the project's custom Spike installation patch.

#### Supported Host Platforms

- Linux: Docker Engine
- Windows: Docker Desktop with the WSL 2 backend

On Windows, using a repository located in the WSL 2 Linux filesystem is recommended for better filesystem performance.

All project build and simulation commands are executed inside the Ubuntu 24.04 container, regardless of the host operating system.

#### Build the Docker Image

Make sure the repository has been cloned with all submodules initialized.

From the repository root, run:

```bash
docker build -f docker/Dockerfile -t nn-accelerator:ubuntu24.04 .
```

The Dockerfile performs the following operations:

1. Uses Ubuntu 24.04 as the base image.
2. Copies the pinned CV-Wally submodule into the image.
3. Runs `wally-tool-chain-install.sh --no-buildroot --clean`.
4. Installs the RISC-V GNU Toolchain, Spike, Verilator, and other CV-Wally tools.
5. Applies the project's custom Spike patch through the modified CV-Wally Spike installer.

The toolchain is installed under `/opt/riscv` inside the container.

**Disk space:** The CV-Wally installation requires approximately 55 GB of free space during installation. With `--clean`, the final installed toolchain consumes approximately 26 GB.

#### Start the Container

On Linux:

```bash
docker run --rm -it \
    -v "$PWD:/workspace" \
    -w /workspace \
    nn-accelerator:ubuntu24.04
```

On Windows PowerShell:

```powershell
docker run --rm -it `
    -v "${PWD}:/workspace" `
    -w /workspace `
    nn-accelerator:ubuntu24.04
```

#### Initialize the Project

Inside the container:

```bash
source ./third_party/cvw/setup.sh

make venv
make check
make prepare
```

The repository is mounted at `/workspace`, so source-code changes and generated project files remain accessible from the host.

The container provides the system development environment, while project-specific Python dependencies and generated files are managed inside the mounted repository.


### 1.3 Install System Dependencies

Use the official CV-Wally package installation script to install the Ubuntu packages required by its toolchain and development environment:

```bash
sudo ./third_party/cvw/bin/wally-package-install.sh
```

There is no need to manually install the individual build dependencies.

### 1.4 Install the RISC-V Toolchain and Simulation Tools

Install the RISC-V GNU Toolchain and simulation tools using the CV-Wally installation script:

```bash
./third_party/cvw/bin/wally-tool-chain-install.sh --no-buildroot --clean
```

This installs the toolchain and supporting tools used by the project, including:

| Tool | Purpose |
|---|---|
| RISC-V GNU Toolchain | Compile and link RV64IMC programs |
| Spike | Functional RISC-V instruction-set simulation |
| Verilator | RTL simulation |
| CV-Wally | Processor RTL and simulation infrastructure |

`--no-buildroot` skips the Buildroot Linux build, which is not required by this project.

`--clean` removes intermediate source and build files after installation.

The installation can require substantial disk space. Refer to the official [CORE-V Wally repository](https://github.com/openhwfoundation/cvw) for installation details.

### 1.5 Configure the Environment

Load the CV-Wally environment:

```bash
source ./third_party/cvw/setup.sh
```

The setup script configures the CV-Wally and RISC-V environment variables and updates `PATH`.

The project Makefile uses these default tool locations:

| Tool | Default location |
|---|---|
| RISC-V compiler | `~/riscv/bin/riscv64-unknown-elf-g++` |
| Spike | `~/riscv/riscv-isa-sim/build/spike` |
| Verilator | `PATH` |
| CV-Wally | `third_party/cvw` |
| Wally simulation wrapper | `third_party/cvw/bin/wsim` |

For Docker users, the toolchain is installed under `/opt/riscv`.
The Docker image sets `RISCV_PREFIX` and `SPIKE` to the corresponding
container paths, so no additional Makefile configuration is required.

If the tools are installed elsewhere, override the corresponding Makefile variables.

For example:

```bash
make check-deps \
    RISCV_PREFIX=/path/to/riscv/bin/riscv64-unknown-elf- \
    SPIKE=/path/to/spike
```

### 1.6 Set Up the Python Environment

The project uses Python for TFLite model conversion and profiling result analysis. All required Python packages are listed in `requirements-model.txt` and installed in the project virtual environment.

Create the project virtual environment and install the required Python packages:

```bash
make venv
```

This creates `.venv/` in the project root and installs the packages specified in `requirements-model.txt`.

The Makefile uses the project virtual environment (`.venv`) by default. Run `make venv` before invoking Python-dependent targets. Manual activation is optional.

To activate it manually:

```bash
source .venv/bin/activate
```

To deactivate it:

```bash
deactivate
```

### 1.7 Check the Environment

Check that the required tools, submodules, and Python dependencies are available:

```bash
make check
```

This checks:

- RISC-V compiler and binary utilities.
- Spike.
- Verilator.
- CV-Wally `wsim`.
- Git submodule availability.
- Python virtual environment and model conversion dependencies.

Resolve any reported missing dependencies before proceeding.

### 1.8 Prepare Project Dependencies

Download the external dependencies required by TensorFlow Lite Micro and generate the embedded model header:

```bash
make prepare
```

This target performs the following steps:

1. Checks the development environment.
2. Downloads TFLM dependencies if they are missing.
3. Converts the TFLite model into a C++ header.
4. Generates `common/model_data.h`.

After preparation completes, the project is ready for compilation.

---

## 2. Model Preparation

The project uses the following quantized model:

```text
model/resnet18_int8_channelwise.tflite
```

The model is converted into a C++ header and embedded in the inference executable.

The conversion script is:

```text
scripts/convert_tflite_to_header.py
```

The generated header is:

```text
common/model_data.h
```

The conversion script repacks the TFLite FlatBuffer to ensure that serialized tensor-buffer payloads are 8-byte aligned. The generated C++ model array is separately aligned to 16 bytes.

Normally, users do not need to invoke the conversion script directly. Running:

```bash
make prepare
```

automatically performs the model conversion.

To convert the model manually:

```bash
.venv/bin/python scripts/convert_tflite_to_header.py \
    model/resnet18_int8_channelwise.tflite \
    -o common/model_data.h
```

---

## 3. Build the Inference Programs

The project provides four inference variants:

| Variant | Description |
|---|---|
| B0 | Baseline TFLM implementation |
| B1 | Software-optimized implementation |
| X1 | Implementation using the Xqmac8 custom instruction |
| X2 | Xqmac8 implementation with the additional Xrequant instruction |

Each variant has separate build directories for Spike and CV-Wally.

### 3.1 Build One Variant

Build both Spike and Wally ELFs:

```bash
make VARIANT=B0 all
```

Build only the Spike ELF:

```bash
make VARIANT=B0 spike
```

Build only the Wally ELF:

```bash
make VARIANT=B0 wally
```

Replace `B0` with `B1`, `X1`, or `X2` to build another variant.

### 3.2 Build All Variants

Build all Spike ELFs:

```bash
make all-spike
```

Build all Wally ELFs:

```bash
make all-wally
```

### 3.3 Build Outputs

Generated files are placed under:

```text
build/
├── B0/
│   ├── spike/
│   └── wally/
├── B1/
│   ├── spike/
│   └── wally/
├── X1/
│   ├── spike/
│   └── wally/
└── X2/
    ├── spike/
    └── wally/
```

Each build directory contains the corresponding ELF and generated disassembly/symbol information.

---

## 4. Run Inference

### 4.1 Spike

Run a variant using Spike:

```bash
make VARIANT=B0 run-spike
```

The run generates result files under:

```text
results/B0/
```

Relevant outputs include:

- `spike_histogram.txt`
- `debug_mailbox.txt`
- `profile_events.csv` (when profiling events are available)

### 4.2 CV-Wally with Verilator

Run a variant on the CV-Wally RTL using Verilator:

```bash
make VARIANT=B0 run-wally
```

The simulation outputs are stored under:

```text
results/B0/
```

Relevant outputs include:

- `wally_simulation.txt`
- `profile_summary.csv`
- `profile_invocations.csv`
- Debug mailbox output

Repeat the commands with the desired variant.

**Important:** Building a Wally ELF does not establish that the corresponding inference has passed end-to-end RTL validation. In particular, Xqmac8 end-to-end inference correctness on Verilator remains work in progress.

---

## 5. Analyze and Compare Results

### 5.1 Summarize a Spike Run

After running Spike:

```bash
make VARIANT=B0 summarize-spike
```

This analyzes the existing Spike histogram, debug mailbox, and disassembly information.

The summary is written to:

```text
results/B0/spike/
├── spike_summary.txt
├── profile_invocations.csv
└── profile_summary.csv
```

### 5.2 Compare Two Existing Spike Results

Compare two variants without rerunning them:

```bash
make compare-spike A=B0 B=X1
```

The comparison output is written to:

```text
results/B0_vs_X1_comparison.txt
```

### 5.3 Run a Spike Regression Comparison

Run both variants and compare their results:

```bash
make regression-spike A=B0 B=X1
```

The analysis script is:

```text
scripts/compare_versions.py
```

---

## 6. Processor and RTL Tests

The project includes standalone tests for the custom instruction and processor components. These tests are separate from full neural-network inference.

### 6.1 Xqmac8 Processor Test

Build the Spike test:

```bash
make xqmac8-test-spike
```

Run it:

```bash
make run-xqmac8-test-spike
```

Build the CV-Wally test:

```bash
make xqmac8-test-wally
```

Run it:

```bash
make run-xqmac8-test-wally
```

The test source is:

```text
tests/processor/xqmac8/xqmac8_test.cc
```

### 6.2 Profiling Mailbox Test

Build:

```bash
make mailbox-test
```

Run:

```bash
make run-mailbox-test
```

### 6.3 RTL Unit Tests

Run an individual RTL test:

```bash
make rtl-test-xqmac8
make rtl-test-regfile
make rtl-test-controller
make rtl-test-datapath
```

Run all RTL unit tests:

```bash
make rtl-test
```

---

## 7. Repository Structure

```text
.
├── common/                 # Shared inference source and runtime support
├── docker/
│   └── Dockerfile
├── .dockerignore
├── docs/                   # ISA and implementation documentation
├── mk/                     # Makefile environment configuration
├── model/                  # Quantized model and input data
├── scripts/                # Model conversion and result analysis scripts
├── tests/
│   ├── integration/
│   ├── processor/
│   │   ├── profiling/
│   │   └── xqmac8/
│   └── rtl/
├── third_party/
│   ├── cvw/                 # CORE-V Wally submodule
│   └── tflite-micro/       # TensorFlow Lite Micro submodule
├── variants/
│   ├── B0/
│   ├── B1/
│   ├── X1/
│   └── X2/
├── build/                  # Generated build artifacts
├── results/                # Simulation and analysis results
├── requirements-model.txt  # Python model conversion dependencies
├── DESIGN.md
├── EXPERIMENTS.md
├── PROJECT_DESCRIPTION.md
└── Makefile
```

---

## 8. Project Status

The project currently includes:

- Independent B0/B1/X1/X2 inference build configurations for Spike and CV-Wally.
- Automated installation of custom Spike extensions and debug mailbox support through the modified CV-Wally toolchain installation script.
- CV-Wally RTL modifications for Xqmac8.
- Standalone Xqmac8 processor tests for Spike and CV-Wally.
- RTL unit tests for Xqmac8 and related processor components.
- Spike profiling and result-analysis infrastructure.
- CV-Wally profiling infrastructure.

The following validation remains important:

- Complete end-to-end Xqmac8 inference execution and correctness validation on CV-Wally with Verilator.
- Complete and record the remaining variant-specific RTL inference measurements.
- Consolidate final performance and correctness comparisons.

Passing a standalone Xqmac8 test does not by itself demonstrate correct end-to-end neural-network inference.

---

## 9. Cleanup

Remove generated project build files and generated model header:

```bash
make clean
```

This does not remove the Git submodules or the TFLM downloaded dependency cache.