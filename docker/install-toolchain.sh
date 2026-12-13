#!/bin/bash
set -e

# --------------------------------------------------
# CV-Wally environment
# --------------------------------------------------
WALLY="${WALLY:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../third_party/cvw" && pwd)}"
export WALLY

source "$WALLY/bin/wally-environment-check.sh" "$@"

# --------------------------------------------------
# System prerequisites
# --------------------------------------------------
# Install prerequisite packages when running as root.
# Otherwise, check whether the packages are installed.
if [ "$ROOT" = true ]; then
    source "$WALLY/bin/wally-package-install.sh"
else
    source "$WALLY/bin/wally-package-install.sh" --check
fi

# --------------------------------------------------
# RISC-V GNU Toolchain
# --------------------------------------------------
source "$WALLY/bin/installation/riscv-gnu-toolchain-install.sh"

# --------------------------------------------------
# Spike
# --------------------------------------------------
# Uses CV-Wally's pinned Spike version and custom patch.
source "$WALLY/bin/installation/spike-install.sh"

# --------------------------------------------------
# Verilator
# --------------------------------------------------
source "$WALLY/bin/installation/verilator-install.sh"

# --------------------------------------------------
# Site setup scripts
# --------------------------------------------------
section_header "Downloading Site Setup Script"
STATUS="site-setup_scripts"

cd "$RISCV"

if [ ! -e "$RISCV/site-setup.sh" ]; then
    wget -nv --retry-connrefused $retry_on_host_error \
        https://raw.githubusercontent.com/openhwfoundation/cvw/main/site-setup.sh

    wget -nv --retry-connrefused $retry_on_host_error \
        https://raw.githubusercontent.com/openhwfoundation/cvw/main/site-setup.csh

    echo -e "${SUCCESS_COLOR}Site setup scripts successfully downloaded!${ENDC}"
else
    echo -e "${OK_COLOR}Site setup script already exists. Skipping download.${ENDC}"
fi

echo -e "${SUCCESS_COLOR}${BOLD}"
echo "PROJECT TOOLCHAIN INSTALLATION SUCCESSFUL"
echo "Installed: RISC-V GNU Toolchain, Spike, Verilator"
echo -e "${ENDC}"