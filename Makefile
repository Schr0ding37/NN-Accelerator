# ============================================================
# NN Accelerator Project
# ============================================================

SHELL := /bin/bash

.DEFAULT_GOAL := help
.NOTPARALLEL:

# ------------------------------------------------------------
# Project configuration
# ------------------------------------------------------------

VARIANT ?= B0
VALID_VARIANTS := B0 B1 X1 X2

ifeq ($(filter $(VARIANT),$(VALID_VARIANTS)),)
$(error Invalid VARIANT '$(VARIANT)'. Choose B0, B1, X1, or X2)
endif

ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))

COMMON_DIR := $(ROOT)/common
VARIANT_DIR := $(ROOT)/variants/$(VARIANT)
MODEL_DIR := $(ROOT)/model

BUILD_DIR := $(ROOT)/build/$(VARIANT)
RESULT_DIR := $(ROOT)/results/$(VARIANT)

MODEL_HEADER := $(COMMON_DIR)/model_data.h

# ------------------------------------------------------------
# Toolchain
# ------------------------------------------------------------

RISCV_PREFIX ?= $(HOME)/riscv/bin/riscv64-unknown-elf-

CXX := $(RISCV_PREFIX)g++
OBJDUMP := $(RISCV_PREFIX)objdump
READELF := $(RISCV_PREFIX)readelf

SPIKE ?= $(HOME)/riscv/riscv-isa-sim/build/spike

WSIM ?= $(ROOT)/third_party/cvw/bin/wsim

PYTHON ?= python3
JOBS ?= 16

SPIKE_ANALYZER := $(ROOT)/scripts/compare_versions.py

# ------------------------------------------------------------
# TFLM
# ------------------------------------------------------------

TFLM_DIR := $(ROOT)/third_party/tflite-micro

TFLM_MAKEFILE := tensorflow/lite/micro/tools/make/Makefile

TFLM_DOWNLOADS := \
	$(TFLM_DIR)/tensorflow/lite/micro/tools/make/downloads

TFLM_FLATBUFFERS := $(TFLM_DOWNLOADS)/flatbuffers/include
TFLM_KISSFFT := $(TFLM_DOWNLOADS)/kissfft

TFLM_KERNEL := \
	$(TFLM_DIR)/tensorflow/lite/micro/kernels/internal/reference/integer_ops/conv.h

TFLM_GENDIR := gen/$(VARIANT)/
TFLM_LIB := $(TFLM_DIR)/$(TFLM_GENDIR)lib/libtensorflow-microlite.a

VARIANT_KERNEL := $(if $(filter B0,$(VARIANT)),,$(VARIANT_DIR)/conv.h)

# ------------------------------------------------------------
# Compiler flags
# ------------------------------------------------------------

COMMON_FLAGS := \
	-O2 \
	-std=c++17 \
	-mabi=lp64 \
	-mcmodel=medany \
	-funsigned-char \
	-fno-builtin-printf \
	-fno-delete-null-pointer-checks \
	-fomit-frame-pointer \
	-fno-exceptions \
	-fno-rtti \
	-fno-use-cxa-atexit \
	-fpermissive \
	-DTF_LITE_USE_GLOBAL_CMATH_FUNCTIONS \
	-DTF_LITE_USE_GLOBAL_MIN \
	-DTF_LITE_USE_GLOBAL_MAX \
	-I$(COMMON_DIR) \
	-I$(TFLM_DIR) \
	-I$(TFLM_FLATBUFFERS) \
	-I$(TFLM_KISSFFT)

SPIKE_FLAGS := \
	$(COMMON_FLAGS) \
	-march=rv64imc_zicsr \
	-DBUILD_SPIKE

WALLY_FLAGS := \
	$(COMMON_FLAGS) \
	-march=rv64imc

LDFLAGS := \
	-nostartfiles \
	-static \
	-Wl,-T,$(COMMON_DIR)/link.ld \
	-Wl,--gc-sections \
	-Wl,--build-id=none

# ------------------------------------------------------------
# Build output
# ------------------------------------------------------------

SPIKE_DIR := $(BUILD_DIR)/spike
WALLY_DIR := $(BUILD_DIR)/wally

SPIKE_ELF := $(SPIKE_DIR)/resnet18_inference.elf
WALLY_ELF := $(WALLY_DIR)/resnet18_inference.elf

SPIKE_OBJS := \
	$(SPIKE_DIR)/start.o \
	$(SPIKE_DIR)/inference.o

WALLY_OBJS := \
	$(WALLY_DIR)/start.o \
	$(WALLY_DIR)/inference.o

# ------------------------------------------------------------
# Xqmac8 standalone test
# ------------------------------------------------------------

XQMAC8_TEST_DIR := $(ROOT)/build/tests/xqmac8

XQMAC8_SPIKE_DIR := $(XQMAC8_TEST_DIR)/spike
XQMAC8_WALLY_DIR := $(XQMAC8_TEST_DIR)/wally

XQMAC8_SPIKE_ELF := $(XQMAC8_SPIKE_DIR)/xqmac8_test.elf
XQMAC8_WALLY_ELF := $(XQMAC8_WALLY_DIR)/xqmac8_test.elf

XQMAC8_SPIKE_OBJS := \
	$(XQMAC8_SPIKE_DIR)/start.o \
	$(XQMAC8_SPIKE_DIR)/xqmac8_test.o

XQMAC8_WALLY_OBJS := \
	$(XQMAC8_WALLY_DIR)/start.o \
	$(XQMAC8_WALLY_DIR)/xqmac8_test.o

# ============================================================
# Default targets
# ============================================================

.PHONY: help
help:
	@echo "NN Accelerator Build System"
	@echo
	@echo "Build:"
	@echo "  make VARIANT=B0 spike"
	@echo "  make VARIANT=B0 wally"
	@echo "  make VARIANT=B0 all"
	@echo "  make all-spike"
	@echo "  make all-wally"
	@echo
	@echo "Run:"
	@echo "  make VARIANT=B0 run-spike"
	@echo "  make VARIANT=B0 run-wally"
	@echo
	@echo "Other:"
	@echo "  make model"
	@echo "  make clean"
	@echo "  make VARIANT=B0 summarize-spike"
	@echo "  make compare-spike A=B0 B=X1"
	@echo "  make regression-spike A=B0 B=X1"

.PHONY: all spike wally
all: spike wally

spike: $(SPIKE_ELF)
wally: $(WALLY_ELF)

# ============================================================
# Model conversion
# ============================================================

.PHONY: model

model: $(MODEL_HEADER)

$(MODEL_HEADER): \
	$(MODEL_DIR)/resnet18_int8_channelwise.tflite \
	scripts/convert_tflite_to_header.py

	@mkdir -p $(COMMON_DIR)

	$(PYTHON) scripts/convert_tflite_to_header.py \
		$(MODEL_DIR)/resnet18_int8_channelwise.tflite \
		-o $(MODEL_HEADER)

# ============================================================
# TFLM dependency download
# ============================================================

.PHONY: tflm-dependencies

tflm-dependencies:
	@if [ ! -f "$(TFLM_FLATBUFFERS)/flatbuffers/flatbuffers.h" ] || \
	    [ ! -d "$(TFLM_KISSFFT)" ]; then \
		echo "TFLM dependencies are missing. Downloading..."; \
		$(MAKE) -C $(TFLM_DIR) \
			-f $(TFLM_MAKEFILE) \
			TARGET=riscv64_generic \
			TARGET_TOOLCHAIN_ROOT="$(dir $(RISCV_PREFIX))" \
			third_party_downloads; \
	else \
		echo "TFLM dependencies already exist. Skipping downloads."; \
	fi

# ============================================================
# TFLM library
# ============================================================

$(TFLM_LIB): $(VARIANT_KERNEL) | tflm-dependencies

	@echo
	@echo "============================================================"
	@echo "Building TFLM library: $(VARIANT)"
	@echo "============================================================"

	@set -eu; \
	kernel="$(TFLM_KERNEL)"; \
	backup=$$(mktemp); \
	cp "$$kernel" "$$backup"; \
	restore() { \
		cp "$$backup" "$$kernel"; \
		rm -f "$$backup"; \
	}; \
	trap restore EXIT; \
	\
	if [ "$(VARIANT)" = "B0" ]; then \
		echo "Using original TFLM Conv2D kernel"; \
		git -C "$(TFLM_DIR)" show \
			HEAD:tensorflow/lite/micro/kernels/internal/reference/integer_ops/conv.h \
			> "$$kernel"; \
	else \
		echo "Using $(VARIANT) Conv2D kernel"; \
		cp "$(VARIANT_KERNEL)" "$$kernel"; \
	fi; \
	\
	echo "Building TFLM library..."; \
	rm -rf "$(TFLM_DIR)/$(TFLM_GENDIR)"; \
	$(MAKE) -C "$(TFLM_DIR)" \
		-f "$(TFLM_MAKEFILE)" \
		TARGET=riscv64_generic \
		TARGET_TOOLCHAIN_ROOT="$(dir $(RISCV_PREFIX))" \
		SKIP_DOWNLOADS=1 \
		GENDIR="$(TFLM_GENDIR)" \
		tflm -j$(JOBS); \
	\
	test -f "$(TFLM_LIB)"; \
	echo "TFLM library generated: $(TFLM_LIB)"

.PHONY: tflm
tflm: $(TFLM_LIB)

# ============================================================
# Spike compilation
# ============================================================

$(SPIKE_DIR)/start.o: common/start.S
	@mkdir -p $(SPIKE_DIR)
	$(CXX) $(SPIKE_FLAGS) -c -x assembler-with-cpp $< -o $@

$(SPIKE_DIR)/inference.o: common/inference.cc $(MODEL_HEADER) | tflm-dependencies
	@mkdir -p $(SPIKE_DIR)
	$(CXX) $(SPIKE_FLAGS) -c $< -o $@

$(SPIKE_ELF): $(SPIKE_OBJS) $(TFLM_LIB) common/link.ld
	$(CXX) $(SPIKE_FLAGS) \
		$(SPIKE_OBJS) \
		$(TFLM_LIB) \
		$(LDFLAGS) \
		-o $@

	$(OBJDUMP) -d -S $@ > $(SPIKE_DIR)/resnet18_inference.objdump
	$(READELF) -a $@ > $(SPIKE_DIR)/resnet18_inference.readelf

# ============================================================
# Xqmac8 standalone test compilation
# ============================================================

.PHONY: xqmac8-test

xqmac8-test: $(XQMAC8_SPIKE_ELF)


$(XQMAC8_SPIKE_DIR)/start.o: common/start.S
	@mkdir -p $(XQMAC8_SPIKE_DIR)
	$(CXX) $(SPIKE_FLAGS) -c -x assembler-with-cpp $< -o $@


$(XQMAC8_SPIKE_DIR)/xqmac8_test.o: tests/xqmac8/xqmac8_test.cc
	@mkdir -p $(XQMAC8_SPIKE_DIR)
	$(CXX) $(SPIKE_FLAGS) -c $< -o $@


$(XQMAC8_SPIKE_ELF): $(XQMAC8_SPIKE_OBJS) common/link.ld
	$(CXX) $(SPIKE_FLAGS) \
		$(XQMAC8_SPIKE_OBJS) \
		$(LDFLAGS) \
		-o $@

	$(OBJDUMP) -d -S $@ > $(XQMAC8_SPIKE_DIR)/xqmac8_test.objdump
	$(READELF) -a $@ > $(XQMAC8_SPIKE_DIR)/xqmac8_test.readelf

# ============================================================
# Xqmac8 Wally test compilation
# ============================================================

.PHONY: xqmac8-wally-test

xqmac8-wally-test: $(XQMAC8_WALLY_ELF)

$(XQMAC8_WALLY_DIR)/start.o: common/start.S
	@mkdir -p $(XQMAC8_WALLY_DIR)
	$(CXX) $(WALLY_FLAGS) -c -x assembler-with-cpp $< -o $@

$(XQMAC8_WALLY_DIR)/xqmac8_test.o: tests/xqmac8/xqmac8_test.cc
	@mkdir -p $(XQMAC8_WALLY_DIR)
	$(CXX) $(WALLY_FLAGS) -c $< -o $@

$(XQMAC8_WALLY_ELF): $(XQMAC8_WALLY_OBJS) common/link.ld
	$(CXX) $(WALLY_FLAGS) \
		$(XQMAC8_WALLY_OBJS) \
		$(LDFLAGS) \
		-o $@

	$(OBJDUMP) -d -S $@ > $(XQMAC8_WALLY_DIR)/xqmac8_test.objdump
	$(READELF) -a $@ > $(XQMAC8_WALLY_DIR)/xqmac8_test.readelf

# ============================================================
# Wally compilation
# ============================================================

$(WALLY_DIR)/start.o: common/start.S
	@mkdir -p $(WALLY_DIR)
	$(CXX) $(WALLY_FLAGS) -c -x assembler-with-cpp $< -o $@

$(WALLY_DIR)/inference.o: common/inference.cc $(MODEL_HEADER) | tflm-dependencies
	@mkdir -p $(WALLY_DIR)
	$(CXX) $(WALLY_FLAGS) -c $< -o $@

$(WALLY_ELF): $(WALLY_OBJS) $(TFLM_LIB) common/link.ld
	$(CXX) $(WALLY_FLAGS) \
		$(WALLY_OBJS) \
		$(TFLM_LIB) \
		$(LDFLAGS) \
		-o $@

	$(OBJDUMP) -d -S $@ > $(WALLY_DIR)/resnet18_inference.objdump
	$(READELF) -a $@ > $(WALLY_DIR)/resnet18_inference.readelf

# ============================================================
# Spike execution
# ============================================================

.PHONY: run-spike

run-spike: $(SPIKE_ELF)
	@mkdir -p $(RESULT_DIR)

	set -o pipefail; \
	$(SPIKE) \
		--isa=rv64imc \
		--dump-debug-mailbox=$(RESULT_DIR)/debug_mailbox.txt \
		-g \
		$(SPIKE_ELF) 2>&1 | \
		tee $(RESULT_DIR)/spike_histogram.txt

# ============================================================
# Spike analysis and inference regression
# ============================================================

.PHONY: summarize-spike compare-spike regression-spike

# ------------------------------------------------------------
# Single-version summary
# ------------------------------------------------------------

summarize-spike:
	@test -f "$(RESULT_DIR)/spike_histogram.txt" || \
		(echo "Missing Spike histogram: $(RESULT_DIR)/spike_histogram.txt"; exit 1)

	@test -f "$(RESULT_DIR)/debug_mailbox.txt" || \
		(echo "Missing debug mailbox: $(RESULT_DIR)/debug_mailbox.txt"; exit 1)

	@test -f "$(SPIKE_DIR)/resnet18_inference.objdump" || \
		(echo "Missing disassembly: $(SPIKE_DIR)/resnet18_inference.objdump"; exit 1)

	$(PYTHON) $(SPIKE_ANALYZER) summary \
		--name $(VARIANT) \
		--hist $(RESULT_DIR)/spike_histogram.txt \
		--dis $(SPIKE_DIR)/resnet18_inference.objdump \
		--mailbox $(RESULT_DIR)/debug_mailbox.txt \
		--summary $(RESULT_DIR)/spike_summary.txt


# ------------------------------------------------------------
# Compare two existing Spike results
# ------------------------------------------------------------

compare-spike:
	@test -n "$(A)" || \
		(echo "Usage: make compare-spike A=B0 B=X1"; exit 1)

	@test -n "$(B)" || \
		(echo "Usage: make compare-spike A=B0 B=X1"; exit 1)

	@test -d "$(ROOT)/results/$(A)" || \
		(echo "Missing results directory for $(A)"; exit 1)

	@test -d "$(ROOT)/results/$(B)" || \
		(echo "Missing results directory for $(B)"; exit 1)

	$(PYTHON) $(SPIKE_ANALYZER) compare \
		--a-name $(A) \
		--a-hist $(ROOT)/results/$(A)/spike_histogram.txt \
		--a-dis $(ROOT)/build/$(A)/spike/resnet18_inference.objdump \
		--a-mailbox $(ROOT)/results/$(A)/debug_mailbox.txt \
		--b-name $(B) \
		--b-hist $(ROOT)/results/$(B)/spike_histogram.txt \
		--b-dis $(ROOT)/build/$(B)/spike/resnet18_inference.objdump \
		--b-mailbox $(ROOT)/results/$(B)/debug_mailbox.txt \
		--comparison $(ROOT)/results/$(A)_vs_$(B)_comparison.txt


# ------------------------------------------------------------
# Run two versions and compare their inference outputs
# ------------------------------------------------------------

regression-spike:
	@test -n "$(A)" || \
		(echo "Usage: make regression-spike A=B0 B=X1"; exit 1)

	@test -n "$(B)" || \
		(echo "Usage: make regression-spike A=B0 B=X1"; exit 1)

	@set -e; \
	echo; \
	echo "============================================================"; \
	echo "SPIKE INFERENCE REGRESSION"; \
	echo "Baseline : $(A)"; \
	echo "Candidate: $(B)"; \
	echo "============================================================"; \
	echo; \
	echo "========== Running $(A) =========="; \
	$(MAKE) VARIANT=$(A) run-spike; \
	echo; \
	echo "========== Running $(B) =========="; \
	$(MAKE) VARIANT=$(B) run-spike; \
	echo; \
	echo "========== Comparing $(A) vs $(B) =========="; \
	$(MAKE) compare-spike A=$(A) B=$(B); \
	echo; \
	echo "============================================================"; \
	echo "SPIKE INFERENCE REGRESSION: PASS"; \
	echo "============================================================"


# ============================================================
# Xqmac8 standalone test execution
# ============================================================

.PHONY: run-xqmac8-test

run-xqmac8-test: $(XQMAC8_SPIKE_ELF)
	@set -e; \
	echo "Running Xqmac8 regression test..."; \
	$(SPIKE) --isa=rv64imc $(XQMAC8_SPIKE_ELF); \
	echo "========================================"; \
	echo "XQMAC8 TEST: PASS"; \
	echo "========================================"
	
# ============================================================
# Xqmac8 Wally test execution
# ============================================================

.PHONY: run-xqmac8-wally-test

run-xqmac8-wally-test: $(XQMAC8_WALLY_ELF)
	$(WSIM) --sim verilator rv64imc --elf $(XQMAC8_WALLY_ELF)


# ============================================================
# Wally execution
# ============================================================

.PHONY: run-wally

run-wally: $(WALLY_ELF)
	@mkdir -p $(RESULT_DIR)

	set -o pipefail; \
	$(WSIM) --sim verilator rv64imc --elf $(WALLY_ELF) 2>&1 | \
		tee $(RESULT_DIR)/wally_simulation.txt

# ============================================================
# Build all variants
# ============================================================

.PHONY: all-spike all-wally

all-spike:
	@set -e; \
	for v in $(VALID_VARIANTS); do \
		echo; \
		echo "========== Building Spike: $$v =========="; \
		$(MAKE) VARIANT=$$v spike; \
	done

all-wally:
	@set -e; \
	for v in $(VALID_VARIANTS); do \
		echo; \
		echo "========== Building Wally: $$v =========="; \
		$(MAKE) VARIANT=$$v wally; \
	done

# ============================================================
# Clean
# ============================================================

.PHONY: clean

clean:
	rm -rf $(ROOT)/build
	rm -rf $(TFLM_DIR)/gen/B0
	rm -rf $(TFLM_DIR)/gen/B1
	rm -rf $(TFLM_DIR)/gen/X1
	rm -rf $(TFLM_DIR)/gen/X2
	rm -f $(MODEL_HEADER)

	@echo "Build artifacts removed."
	@echo "Downloaded TFLM dependencies were preserved."