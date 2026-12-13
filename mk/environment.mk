# ============================================================
# Development Environment
# ============================================================

SYSTEM_PYTHON ?= python3

VENV_DIR := $(ROOT)/.venv
VENV_PYTHON := $(VENV_DIR)/bin/python
VENV_STAMP := $(VENV_DIR)/.requirements-installed

REQUIREMENTS_MODEL := $(ROOT)/requirements-model.txt

# Use the project virtual environment for all Python tasks.
PYTHON ?= $(VENV_PYTHON)

SPIKE_PATCH_MARKER := $(HOME)/riscv/versions/spike-custom-patch.version
SPIKE_INSTALLER := $(CVW_DIR)/bin/installation/spike-install.sh
SPIKE_CUSTOM_PATCH := $(CVW_DIR)/bin/installation/patches/spike-custom-extensions-and-mailbox.patch


# ============================================================
# Python Virtual Environment
# ============================================================

.PHONY: venv

venv: $(VENV_STAMP)
	@echo
	@echo "Python virtual environment is ready."
	@echo "Python: $(VENV_PYTHON)"


$(VENV_STAMP): $(REQUIREMENTS_MODEL)
	@echo
	@echo "============================================================"
	@echo "Setting up Python virtual environment"
	@echo "============================================================"

	@command -v "$(SYSTEM_PYTHON)" >/dev/null 2>&1 || \
		(echo "ERROR: Python executable not found: $(SYSTEM_PYTHON)"; exit 1)

	@"$(SYSTEM_PYTHON)" -c \
		'import sys; sys.exit(0 if (3, 9) <= sys.version_info[:2] <= (3, 12) else 1)' \
		|| (echo "ERROR: Python 3.9 through 3.12 is required."; exit 1)

	@if [ ! -x "$(VENV_PYTHON)" ]; then \
		"$(SYSTEM_PYTHON)" -m venv "$(VENV_DIR)" || { \
			echo "ERROR: Failed to create virtual environment."; \
			echo "Check that the Python venv package is installed."; \
			exit 1; \
		}; \
	fi

	@"$(VENV_PYTHON)" -m pip install --upgrade pip
	@"$(VENV_PYTHON)" -m pip install -r "$(REQUIREMENTS_MODEL)"
	@touch "$@"


# ============================================================
# Python Environment Check
# ============================================================

.PHONY: check-python

check-python:
	@echo
	@echo "Checking Python environment..."

	@test -x "$(VENV_PYTHON)" || { \
		echo "ERROR: Python virtual environment not found."; \
		echo "Run: make venv"; \
		exit 1; \
	}

	@"$(PYTHON)" -c 'import sys, numpy, flatbuffers, tensorflow; from tensorflow.lite.python import schema_py_generated; print("Python:", sys.version.split()[0]); print("NumPy:", numpy.__version__); print("TensorFlow:", tensorflow.__version__); print("FlatBuffers:", flatbuffers.__version__); print("TFLite schema: OK")'

	@echo "Python environment: OK"


# ============================================================
# Toolchain and Submodule Checks
# ============================================================

.PHONY: check-deps

check-deps:
	@echo
	@echo "============================================================"
	@echo "Checking system dependencies"
	@echo "============================================================"

	@set -eu; \
	check_command() { \
		if ! command -v "$$1" >/dev/null 2>&1; then \
			echo "ERROR: Missing command: $$1"; \
			exit 1; \
		fi; \
		echo "OK: $$1"; \
	}; \
	check_executable() { \
		if [ ! -x "$$1" ]; then \
			echo "ERROR: Missing executable: $$1"; \
			exit 1; \
		fi; \
		echo "OK: $$1"; \
	}; \
	check_command git; \
	check_command make; \
	check_executable "$(CXX)"; \
	check_executable "$(OBJDUMP)"; \
	check_executable "$(READELF)"; \
	check_executable "$(SPIKE)"; \
	check_command "$(VERILATOR)"; \
	check_executable "$(WSIM)"; \
	echo; \
	echo "Checking Git submodules..."; \
	git -C "$(CVW_DIR)" rev-parse --is-inside-work-tree >/dev/null; \
	test -f "$(CVW_DIR)/setup.sh"; \
	test -x "$(WSIM)"; \
	echo "OK: CORE-V Wally"; \
	git -C "$(TFLM_DIR)" rev-parse --is-inside-work-tree >/dev/null; \
	test -f "$(TFLM_DIR)/$(TFLM_MAKEFILE)"; \
	echo "OK: TensorFlow Lite Micro"; \
	echo; \
	echo "Checking custom Spike installation files..."; \
	test -f "$(SPIKE_INSTALLER)" || { \
		echo "ERROR: Spike installer not found: $(SPIKE_INSTALLER)"; \
		exit 1; \
	}; \
	test -f "$(SPIKE_CUSTOM_PATCH)" || { \
		echo "ERROR: Custom Spike patch not found: $(SPIKE_CUSTOM_PATCH)"; \
		exit 1; \
	}; \
	grep -q 'SPIKE_PATCH_VERSION' "$(SPIKE_INSTALLER)" || { \
		echo "ERROR: Spike installer does not declare SPIKE_PATCH_VERSION."; \
		exit 1; \
	}; \
	test -s "$(SPIKE_PATCH_MARKER)" || { \
		echo "ERROR: Custom Spike patch marker is missing or empty: $(SPIKE_PATCH_MARKER)"; \
		exit 1; \
	}; \
	echo "OK: Custom Spike installer and patch"; \
	echo "OK: Installed Spike patch marker: $$(cat "$(SPIKE_PATCH_MARKER)")"; \
	echo; \
	echo "System dependencies: OK"


# ============================================================
# Complete Environment Check
# ============================================================

.PHONY: check

check: check-deps check-python
	@echo
	@echo "============================================================"
	@echo "Environment check: PASS"
	@echo "============================================================"


# ============================================================
# Project Preparation
# ============================================================

.PHONY: prepare

prepare: check tflm-dependencies model
	@echo
	@echo "============================================================"
	@echo "Project preparation: PASS"
	@echo "============================================================"
	@echo "Generated model header: $(MODEL_HEADER)"