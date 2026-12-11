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

ROOT := $(CURDIR)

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

WSIM ?= $(HOME)/Desktop/EEproject/workspace/cvw/bin/wsim

PYTHON ?= python3
JOBS ?= 16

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