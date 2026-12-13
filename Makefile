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

SPIKE_RESULT_DIR := $(RESULT_DIR)/spike
WALLY_RESULT_DIR := $(RESULT_DIR)/wally

SPIKE_DEBUG_MAILBOX_FILE := $(SPIKE_RESULT_DIR)/debug_mailbox.txt
SPIKE_PROFILE_EVENTS_CSV := $(SPIKE_RESULT_DIR)/profile_events.csv
SPIKE_HISTOGRAM_FILE := $(SPIKE_RESULT_DIR)/spike_histogram.txt

WALLY_PROFILE_SUMMARY_CSV := $(WALLY_RESULT_DIR)/profile_summary.csv
WALLY_PROFILE_INVOCATIONS_CSV := $(WALLY_RESULT_DIR)/profile_invocations.csv
WALLY_DEBUG_MAILBOX_FILE := $(WALLY_RESULT_DIR)/debug_mailbox.txt

MODEL_HEADER := $(COMMON_DIR)/model_data.h

# ------------------------------------------------------------
# Toolchain
# ------------------------------------------------------------

RISCV_PREFIX ?= $(HOME)/riscv/bin/riscv64-unknown-elf-

CXX := $(RISCV_PREFIX)g++
OBJDUMP := $(RISCV_PREFIX)objdump
READELF := $(RISCV_PREFIX)readelf

SPIKE ?= $(HOME)/riscv/riscv-isa-sim/build/spike

CVW_DIR := $(ROOT)/third_party/cvw

WSIM ?= $(CVW_DIR)/bin/wsim

JOBS ?= 16

VERILATOR ?= verilator

SPIKE_ANALYZER := $(ROOT)/scripts/compare_versions.py

SPIKE_PROFILE_ANALYZER := $(ROOT)/scripts/profile_tflite.py

SPIKE_PROFILE_INVOCATIONS_CSV := $(SPIKE_RESULT_DIR)/profile_invocations.csv
SPIKE_PROFILE_SUMMARY_CSV := $(SPIKE_RESULT_DIR)/profile_summary.csv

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

# ------------------------------------------------------------
# Xqmac8 Processor Test
# ------------------------------------------------------------

XQMAC8_TEST_DIR := $(ROOT)/build/tests/processor/xqmac8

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
# Mailbox Profiling Processor Test
# ============================================================

MAILBOX_TEST_DIR := $(ROOT)/build/tests/processor/profiling

# ------------------------------------------------------------
# Spike
# ------------------------------------------------------------

MAILBOX_TEST_SPIKE_DIR := $(MAILBOX_TEST_DIR)/spike

MAILBOX_TEST_SPIKE_ELF := \
	$(MAILBOX_TEST_SPIKE_DIR)/mailbox_test.elf

MAILBOX_TEST_SPIKE_OBJS := \
	$(MAILBOX_TEST_SPIKE_DIR)/start.o \
	$(MAILBOX_TEST_SPIKE_DIR)/mailbox_test.o

MAILBOX_TEST_SPIKE_RESULT_DIR := $(ROOT)/results/profiling/spike

MAILBOX_TEST_SPIKE_PROFILE_CSV := \
	$(MAILBOX_TEST_SPIKE_RESULT_DIR)/profile_events.csv

MAILBOX_TEST_SPIKE_DEBUG_FILE := \
	$(MAILBOX_TEST_SPIKE_RESULT_DIR)/debug_mailbox.txt

MAILBOX_TEST_SPIKE_LOG := \
	$(MAILBOX_TEST_SPIKE_RESULT_DIR)/spike.log

# ------------------------------------------------------------
# Wally
# ------------------------------------------------------------

MAILBOX_TEST_WALLY_DIR := $(MAILBOX_TEST_DIR)/wally

MAILBOX_TEST_WALLY_ELF := \
	$(MAILBOX_TEST_WALLY_DIR)/mailbox_test.elf

MAILBOX_TEST_WALLY_OBJS := \
	$(MAILBOX_TEST_WALLY_DIR)/start.o \
	$(MAILBOX_TEST_WALLY_DIR)/mailbox_test.o

MAILBOX_TEST_WALLY_RESULT_DIR := $(ROOT)/results/profiling/wally

MAILBOX_TEST_WALLY_PROFILE_SUMMARY := \
	$(MAILBOX_TEST_WALLY_RESULT_DIR)/profile_summary.csv

MAILBOX_TEST_WALLY_PROFILE_INVOCATIONS := \
	$(MAILBOX_TEST_WALLY_RESULT_DIR)/profile_invocations.csv

MAILBOX_TEST_WALLY_DEBUG_MAILBOX := \
	$(MAILBOX_TEST_WALLY_RESULT_DIR)/debug_mailbox.txt

# ============================================================
# Default targets
# ============================================================

.PHONY: help
help:
	@echo "NN Accelerator Build System"
	@echo
	@echo "Build Inference:"
	@echo "  make VARIANT=B0 spike"
	@echo "  make VARIANT=B0 wally"
	@echo "  make VARIANT=B0 all"
	@echo "  make all-spike"
	@echo "  make all-wally"
	@echo
	@echo "Run Inference:"
	@echo "  make VARIANT=B0 run-spike"
	@echo "  make VARIANT=B0 run-wally"
	@echo
	@echo "Xqmac8 Processor Regression:"
	@echo "  make xqmac8-test-spike"
	@echo "  make xqmac8-test-wally"
	@echo "  make run-xqmac8-test-spike"
	@echo "  make run-xqmac8-test-wally"
	@echo "  Source: tests/processor/xqmac8/xqmac8_test.cc"
	@echo
	@echo "Profiling Tests:"
	@echo "  make mailbox-test-spike"
	@echo "  make run-mailbox-test-spike"
	@echo "  make mailbox-test-wally"
	@echo "  make run-mailbox-test-wally"
	@echo
	@echo "RTL Unit Tests:"
	@echo "  make rtl-test-xqmac8"
	@echo "  make rtl-test-regfile"
	@echo "  make rtl-test-controller"
	@echo "  make rtl-test-datapath"
	@echo "  make rtl-test"
	@echo
	@echo "Analysis:"
	@echo "  make VARIANT=B0 summarize-spike"
	@echo "  make compare-spike A=B0 B=X1"
	@echo "  make regression-spike A=B0 B=X1"
	@echo
	@echo "Environment:"
	@echo "  make venv"
	@echo "  make check-deps"
	@echo "  make check"
	@echo "  make prepare"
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

model: check-python $(MODEL_HEADER)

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

.PHONY: xqmac8-test-spike

xqmac8-test-spike: $(XQMAC8_SPIKE_ELF)


$(XQMAC8_SPIKE_DIR)/start.o: common/start.S
	@mkdir -p $(XQMAC8_SPIKE_DIR)
	$(CXX) $(SPIKE_FLAGS) -c -x assembler-with-cpp $< -o $@


$(XQMAC8_SPIKE_DIR)/xqmac8_test.o: tests/processor/xqmac8/xqmac8_test.cc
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
# RTL Unit Tests
# ============================================================

RTL_TEST_DIR := $(ROOT)/build/tests/rtl

VERILATOR_FLAGS := \
	--binary \
	--timing

# ------------------------------------------------------------
# Xqmac8 RTL Unit Test
# ------------------------------------------------------------

XQMAC8_RTL_DIR := $(RTL_TEST_DIR)/xqmac8

XQMAC8_RTL_TB := tests/rtl/xqmac8/xqmac8_tb.sv
XQMAC8_RTL_SRC := third_party/cvw/src/ieu/xqmac8.sv

XQMAC8_RTL_BIN := $(XQMAC8_RTL_DIR)/Vxqmac8_tb

.PHONY: rtl-test-xqmac8

rtl-test-xqmac8: $(XQMAC8_RTL_BIN)
	$(XQMAC8_RTL_BIN)

$(XQMAC8_RTL_BIN): $(XQMAC8_RTL_SRC) $(XQMAC8_RTL_TB)
	@mkdir -p $(XQMAC8_RTL_DIR)
	$(VERILATOR) $(VERILATOR_FLAGS) \
		--top-module xqmac8_tb \
		--Mdir $(XQMAC8_RTL_DIR) \
		$(XQMAC8_RTL_SRC) \
		$(XQMAC8_RTL_TB)

# ------------------------------------------------------------
# Register File RTL Unit Test
# ------------------------------------------------------------

REGFILE_RTL_DIR := $(RTL_TEST_DIR)/regfile

REGFILE_RTL_TB := tests/rtl/regfile/regfile_tb.sv
REGFILE_RTL_SRC := third_party/cvw/src/ieu/regfile.sv
REGFILE_CLOCKGATE_SRC := third_party/cvw/src/generic/clockgate.sv

REGFILE_RTL_BIN := $(REGFILE_RTL_DIR)/Vregfile_tb

.PHONY: rtl-test-regfile

rtl-test-regfile: $(REGFILE_RTL_BIN)
	$(REGFILE_RTL_BIN)

$(REGFILE_RTL_BIN): \
	$(REGFILE_RTL_SRC) \
	$(REGFILE_CLOCKGATE_SRC) \
	$(REGFILE_RTL_TB)

	@mkdir -p $(REGFILE_RTL_DIR)

	$(VERILATOR) $(VERILATOR_FLAGS) \
		--top-module regfile_tb \
		--Mdir $(REGFILE_RTL_DIR) \
		$(REGFILE_CLOCKGATE_SRC) \
		$(REGFILE_RTL_SRC) \
		$(REGFILE_RTL_TB)

# ------------------------------------------------------------
# Controller RTL Unit Test
# ------------------------------------------------------------

CONTROLLER_RTL_DIR := $(RTL_TEST_DIR)/controller

CVW_PACKAGE_SRC := third_party/cvw/src/cvw.sv
CONTROLLER_RTL_SRC := third_party/cvw/src/ieu/controller.sv
CONTROLLER_RTL_DEPS := \
	third_party/cvw/src/generic/flop/flopenrc.sv \
	third_party/cvw/src/generic/mux.sv

CONTROLLER_RTL_TB := tests/rtl/controller/controller_tb.sv

CONTROLLER_RTL_BIN := $(CONTROLLER_RTL_DIR)/Vcontroller_tb

.PHONY: rtl-test-controller

rtl-test-controller: $(CONTROLLER_RTL_BIN)
	$(CONTROLLER_RTL_BIN)

$(CONTROLLER_RTL_BIN): \
	$(CVW_PACKAGE_SRC) \
	$(CONTROLLER_RTL_SRC) \
	$(CONTROLLER_RTL_DEPS) \
	$(CONTROLLER_RTL_TB)
	@mkdir -p $(CONTROLLER_RTL_DIR)
	$(VERILATOR) $(VERILATOR_FLAGS) \
		-Wno-PINMISSING \
		-Wno-DECLFILENAME \
		-Ithird_party/cvw/config/rv64imc \
		-Ithird_party/cvw/config/shared \
		--top-module controller_tb \
		--Mdir $(CONTROLLER_RTL_DIR) \
		$(CVW_PACKAGE_SRC) \
		$(CONTROLLER_RTL_DEPS) \
		$(CONTROLLER_RTL_SRC) \
		$(CONTROLLER_RTL_TB)

# ------------------------------------------------------------
# Datapath RTL Unit Test
# ------------------------------------------------------------

DATAPATH_RTL_DIR := $(RTL_TEST_DIR)/datapath

DATAPATH_RTL_TB := tests/rtl/datapath/datapath_tb.sv

DATAPATH_RTL_DEPS := \
	third_party/cvw/src/generic/clockgate.sv \
	third_party/cvw/src/generic/flop/flopenrc.sv \
	third_party/cvw/src/generic/mux.sv \
	third_party/cvw/src/ieu/xqmac8.sv \
	third_party/cvw/src/ieu/regfile.sv \
	third_party/cvw/src/ieu/extend.sv \
	third_party/cvw/src/ieu/comparator.sv \
	third_party/cvw/src/ieu/shifter.sv \
	$(wildcard third_party/cvw/src/ieu/bmu/*.sv) \
	third_party/cvw/src/ieu/alu.sv \
	third_party/cvw/src/ieu/datapath.sv

DATAPATH_RTL_BIN := $(DATAPATH_RTL_DIR)/Vdatapath_tb

.PHONY: rtl-test-datapath

rtl-test-datapath: $(DATAPATH_RTL_BIN)
	$(DATAPATH_RTL_BIN)

$(DATAPATH_RTL_BIN): \
	$(CVW_PACKAGE_SRC) \
	$(DATAPATH_RTL_DEPS) \
	$(DATAPATH_RTL_TB)
	@mkdir -p $(DATAPATH_RTL_DIR)
	$(VERILATOR) $(VERILATOR_FLAGS) \
		--public-flat-rw \
		-Wno-PINMISSING \
		-Wno-DECLFILENAME \
		-Ithird_party/cvw/config/rv64imc \
		-Ithird_party/cvw/config/shared \
		--top-module datapath_tb \
		--Mdir $(DATAPATH_RTL_DIR) \
		$(CVW_PACKAGE_SRC) \
		$(DATAPATH_RTL_DEPS) \
		$(DATAPATH_RTL_TB)

# ------------------------------------------------------------
# All RTL Unit Tests
# ------------------------------------------------------------

.PHONY: rtl-test

rtl-test: rtl-test-xqmac8 rtl-test-regfile rtl-test-controller rtl-test-datapath

# ============================================================
# Xqmac8 Wally test compilation
# ============================================================

.PHONY: xqmac8-test-wally

xqmac8-test-wally: $(XQMAC8_WALLY_ELF)

$(XQMAC8_WALLY_DIR)/start.o: common/start.S
	@mkdir -p $(XQMAC8_WALLY_DIR)
	$(CXX) $(WALLY_FLAGS) -c -x assembler-with-cpp $< -o $@

$(XQMAC8_WALLY_DIR)/xqmac8_test.o: tests/processor/xqmac8/xqmac8_test.cc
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
# Mailbox profiling test compilation
# ============================================================

# ------------------------------------------------------------
# Spike mailbox profiling test
# ------------------------------------------------------------

.PHONY: mailbox-test-spike

mailbox-test-spike: $(MAILBOX_TEST_SPIKE_ELF)

$(MAILBOX_TEST_SPIKE_DIR)/start.o: common/start.S
	@mkdir -p $(MAILBOX_TEST_SPIKE_DIR)
	$(CXX) $(SPIKE_FLAGS) -c -x assembler-with-cpp $< -o $@

$(MAILBOX_TEST_SPIKE_DIR)/mailbox_test.o: \
	tests/processor/profiling/mailbox_test.cc \
	common/profiling.h

	@mkdir -p $(MAILBOX_TEST_SPIKE_DIR)
	$(CXX) $(SPIKE_FLAGS) -c $< -o $@

$(MAILBOX_TEST_SPIKE_ELF): \
	$(MAILBOX_TEST_SPIKE_OBJS) \
	common/link.ld

	$(CXX) $(SPIKE_FLAGS) \
		$(MAILBOX_TEST_SPIKE_OBJS) \
		$(LDFLAGS) \
		-o $@

	$(OBJDUMP) -d -S $@ > $(MAILBOX_TEST_SPIKE_DIR)/mailbox_test.objdump
	$(READELF) -a $@ > $(MAILBOX_TEST_SPIKE_DIR)/mailbox_test.readelf

# ------------------------------------------------------------
# Wally mailbox profiling test
# ------------------------------------------------------------

.PHONY: mailbox-test-wally mailbox-test

mailbox-test-wally: $(MAILBOX_TEST_WALLY_ELF)

$(MAILBOX_TEST_WALLY_DIR)/start.o: common/start.S
	@mkdir -p $(MAILBOX_TEST_WALLY_DIR)
	$(CXX) $(WALLY_FLAGS) -c -x assembler-with-cpp $< -o $@

$(MAILBOX_TEST_WALLY_DIR)/mailbox_test.o: \
	tests/processor/profiling/mailbox_test.cc \
	common/profiling.h

	@mkdir -p $(MAILBOX_TEST_WALLY_DIR)
	$(CXX) $(WALLY_FLAGS) -c $< -o $@

$(MAILBOX_TEST_WALLY_ELF): \
	$(MAILBOX_TEST_WALLY_OBJS) \
	common/link.ld

	$(CXX) $(WALLY_FLAGS) \
		$(MAILBOX_TEST_WALLY_OBJS) \
		$(LDFLAGS) \
		-o $@

	$(OBJDUMP) -d -S $@ > $(MAILBOX_TEST_WALLY_DIR)/mailbox_test.objdump
	$(READELF) -a $@ > $(MAILBOX_TEST_WALLY_DIR)/mailbox_test.readelf

# ============================================================
# Spike execution
# ============================================================

.PHONY: run-spike

run-spike: $(SPIKE_ELF)
	@mkdir -p $(SPIKE_RESULT_DIR)

	set -o pipefail; \
	$(SPIKE) \
		--isa=rv64imc \
		--dump-debug-mailbox=$(SPIKE_DEBUG_MAILBOX_FILE) \
		--dump-profile-mailbox=$(SPIKE_PROFILE_EVENTS_CSV) \
		-g \
		$(SPIKE_ELF) 2>&1 | \
		tee $(SPIKE_HISTOGRAM_FILE)

# ============================================================
# Spike analysis and inference regression
# ============================================================

.PHONY: summarize-spike compare-spike regression-spike

# ------------------------------------------------------------
# Single-version summary
# ------------------------------------------------------------

summarize-spike:
	@test -f "$(SPIKE_HISTOGRAM_FILE)" || \
		(echo "Missing Spike histogram: $(SPIKE_HISTOGRAM_FILE)"; exit 1)

	@test -f "$(SPIKE_DEBUG_MAILBOX_FILE)" || \
		(echo "Missing debug mailbox: $(SPIKE_DEBUG_MAILBOX_FILE)"; exit 1)

	@test -f "$(SPIKE_DIR)/resnet18_inference.objdump" || \
		(echo "Missing disassembly: $(SPIKE_DIR)/resnet18_inference.objdump"; exit 1)

	@test -f "$(SPIKE_PROFILE_EVENTS_CSV)" || \
		(echo "Missing Spike profile events: $(SPIKE_PROFILE_EVENTS_CSV)"; exit 1)

	@echo
	@echo "========== Spike Instruction Summary =========="

	$(PYTHON) $(SPIKE_ANALYZER) summary \
		--name $(VARIANT) \
		--hist $(SPIKE_HISTOGRAM_FILE) \
		--dis $(SPIKE_DIR)/resnet18_inference.objdump \
		--mailbox $(SPIKE_DEBUG_MAILBOX_FILE) \
		--summary $(SPIKE_RESULT_DIR)/spike_summary.txt

	@echo
	@echo "========== Spike Operator Profiling Summary =========="

	$(PYTHON) $(SPIKE_PROFILE_ANALYZER) summarize-spike \
		--profile $(SPIKE_PROFILE_EVENTS_CSV) \
		--model $(MODEL_DIR)/resnet18_int8_channelwise.tflite \
		--invocations $(SPIKE_PROFILE_INVOCATIONS_CSV) \
		--summary $(SPIKE_PROFILE_SUMMARY_CSV)

	@echo
	@echo "Spike analysis completed: $(VARIANT)"


# ------------------------------------------------------------
# Compare two existing Spike results
# ------------------------------------------------------------

compare-spike:
	@test -n "$(A)" || \
		(echo "Usage: make compare-spike A=B0 B=X1"; exit 1)

	@test -n "$(B)" || \
		(echo "Usage: make compare-spike A=B0 B=X1"; exit 1)

	@test -d "$(ROOT)/results/$(A)/spike" || \
		(echo "Missing Spike results for $(A)"; exit 1)

	@test -d "$(ROOT)/results/$(B)/spike" || \
		(echo "Missing Spike results for $(B)"; exit 1)

	$(PYTHON) $(SPIKE_ANALYZER) compare \
		--a-name $(A) \
		--a-hist $(ROOT)/results/$(A)/spike/spike_histogram.txt \
		--a-dis $(ROOT)/build/$(A)/spike/resnet18_inference.objdump \
		--a-mailbox $(ROOT)/results/$(A)/spike/debug_mailbox.txt \
		--b-name $(B) \
		--b-hist $(ROOT)/results/$(B)/spike/spike_histogram.txt \
		--b-dis $(ROOT)/build/$(B)/spike/resnet18_inference.objdump \
		--b-mailbox $(ROOT)/results/$(B)/spike/debug_mailbox.txt \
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
# Xqmac8 Processor Test Execution
# ============================================================

.PHONY: run-xqmac8-test-spike run-xqmac8-test-wally

# ------------------------------------------------------------
# Spike
# ------------------------------------------------------------

run-xqmac8-test-spike: $(XQMAC8_SPIKE_ELF)
	@set -euo pipefail; \
	echo; \
	echo "============================================================"; \
	echo "XQMAC8 SPIKE PROCESSOR TEST"; \
	echo "Spike : $(SPIKE)"; \
	echo "ELF   : $(abspath $(XQMAC8_SPIKE_ELF))"; \
	echo "============================================================"; \
	echo; \
	$(SPIKE) --isa=rv64imc "$(XQMAC8_SPIKE_ELF)"; \
	echo; \
	echo "============================================================"; \
	echo "XQMAC8 SPIKE TEST: PASS"; \
	echo "============================================================"

# ------------------------------------------------------------
# CV-Wally
# ------------------------------------------------------------

run-xqmac8-test-wally: $(XQMAC8_WALLY_ELF)
	@set -euo pipefail; \
	echo; \
	echo "============================================================"; \
	echo "XQMAC8 CV-WALLY PROCESSOR TEST"; \
	echo "CV-Wally root : $(CVW_DIR)"; \
	echo "wsim          : $(abspath $(WSIM))"; \
	echo "ELF           : $(abspath $(XQMAC8_WALLY_ELF))"; \
	echo "============================================================"; \
	echo; \
	WALLY="$(CVW_DIR)" "$(WSIM)" \
		--sim verilator rv64imc \
		--elf "$(XQMAC8_WALLY_ELF)"; \
	echo; \
	echo "============================================================"; \
	echo "XQMAC8 WALLY TEST: PASS"; \
	echo "============================================================"

# ============================================================
# Wally execution
# ============================================================

.PHONY: run-wally

run-wally: $(WALLY_ELF)
	@mkdir -p $(WALLY_RESULT_DIR)

	set -o pipefail; \
	$(WSIM) --sim verilator rv64imc \
		--elf $(WALLY_ELF) \
		--args "+PROFILE_SUMMARY=$(WALLY_PROFILE_SUMMARY_CSV) +PROFILE_INVOCATIONS=$(WALLY_PROFILE_INVOCATIONS_CSV) +DEBUG_MAILBOX=$(WALLY_DEBUG_MAILBOX_FILE)" \
		2>&1 | tee $(WALLY_RESULT_DIR)/wally_simulation.txt

# ============================================================
# Mailbox profiling test execution
# ============================================================

# ------------------------------------------------------------
# Spike
# ------------------------------------------------------------

.PHONY: run-mailbox-test-spike

run-mailbox-test-spike: mailbox-test-spike
	@mkdir -p $(MAILBOX_TEST_SPIKE_RESULT_DIR)

	@echo
	@echo "============================================================"
	@echo "SPIKE MAILBOX PROFILING TEST"
	@echo "Spike : $(SPIKE)"
	@echo "ELF   : $(MAILBOX_TEST_SPIKE_ELF)"
	@echo "============================================================"

	set -o pipefail; \
	$(SPIKE) \
		--isa=rv64imc_zicsr \
		--dump-debug-mailbox=$(MAILBOX_TEST_SPIKE_DEBUG_FILE) \
		--dump-profile-mailbox=$(MAILBOX_TEST_SPIKE_PROFILE_CSV) \
		-g \
		$(MAILBOX_TEST_SPIKE_ELF) \
		2>&1 | tee $(MAILBOX_TEST_SPIKE_LOG)

# ------------------------------------------------------------
# Wally
# ------------------------------------------------------------

.PHONY: run-mailbox-test-wally run-mailbox-test

run-mailbox-test-wally: mailbox-test-wally
	@mkdir -p $(MAILBOX_TEST_WALLY_RESULT_DIR)

	set -o pipefail; \
	$(WSIM) --sim verilator rv64imc \
		--elf $(MAILBOX_TEST_WALLY_ELF) \
		--args "+PROFILE_SUMMARY=$(MAILBOX_TEST_WALLY_PROFILE_SUMMARY) +PROFILE_INVOCATIONS=$(MAILBOX_TEST_WALLY_PROFILE_INVOCATIONS) +DEBUG_MAILBOX=$(MAILBOX_TEST_WALLY_DEBUG_MAILBOX)" \
		2>&1 | tee $(MAILBOX_TEST_WALLY_RESULT_DIR)/simulation.txt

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

# ============================================================
# Development Environment
# ============================================================

include $(ROOT)/mk/environment.mk
