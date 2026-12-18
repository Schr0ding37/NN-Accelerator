#!/bin/tcsh -f

# ============================================================
# B0 / X1 synthesis runner
# Run from repository root.
# ============================================================

set REPO_ROOT = "$cwd"
set SYNTH_ROOT = "$REPO_ROOT/synthesis"

# ------------------------------------------------------------
# Load workstation configuration
# ------------------------------------------------------------

if (! -f "$SYNTH_ROOT/local.env") then
    echo "ERROR: synthesis/local.env not found."
    echo "Copy local.env.example to local.env and configure it."
    exit 1
endif

source "$SYNTH_ROOT/local.env"

if (! $?DC_SHELL) then
    echo "ERROR: DC_SHELL is not configured."
    exit 1
endif

if (! $?SAED32_DB) then
    echo "ERROR: SAED32_DB is not configured."
    exit 1
endif

if (! $?CLOCK_PERIOD_NS) then
    echo "ERROR: CLOCK_PERIOD_NS is not configured."
    exit 1
endif

if (! $?MAXCORES) then
    echo "ERROR: MAXCORES is not configured."
    exit 1
endif

if (! -x "$DC_SHELL") then
    echo "ERROR: Design Compiler executable not found."
    exit 1
endif

if (! -f "$SAED32_DB") then
    echo "ERROR: SAED32 library not found."
    exit 1
endif

# ------------------------------------------------------------
# Automatically create / validate worktrees
# ------------------------------------------------------------

echo ""
echo "===== Setting up CV-Wally worktrees ====="

bash "$SYNTH_ROOT/scripts/setup_worktrees.sh"

if ($status != 0) then
    echo "ERROR: Worktree setup failed."
    exit 1
endif

set WORKSPACE_ROOT = "$REPO_ROOT:h"
set WORKTREE_ROOT = "$WORKSPACE_ROOT/NN-accelerator-cvw-worktrees"

# ------------------------------------------------------------
# Run B0 and X1
# ------------------------------------------------------------

foreach variant (B0 X1)

    echo ""
    echo "============================================================"
    echo "Starting synthesis: $variant"
    echo "============================================================"

    date

    if ("$variant" == "B0") then
        set CVW_ROOT = "$WORKTREE_ROOT/B0"
        set CVW_COMMIT = "17fdb7ec8c6076863bd8e3bc00e0adc6367b05cf"
    else
        set CVW_ROOT = "$WORKTREE_ROOT/X1"
        set CVW_COMMIT = "11ae59362e49c0a750ed877b058d32cf9eb356c0"
    endif

    set WORK_DIR = "$SYNTH_ROOT/work/$variant"
    set RESULT_DIR = "$SYNTH_ROOT/results/$variant"

    mkdir -p "$RESULT_DIR"

    # --------------------------------------------------------
    # Prepare RTL
    # --------------------------------------------------------

    python3 "$SYNTH_ROOT/scripts/prepare.py" \
        "$variant" \
        "$CVW_ROOT" \
        "$WORK_DIR"

    if ($status != 0) then
        echo "ERROR: RTL preparation failed for $variant."
        exit 1
    endif

    # --------------------------------------------------------
    # DC environment
    # --------------------------------------------------------

    setenv WALLY "$CVW_ROOT"
    setenv CVW_COMMIT "$CVW_COMMIT"

    setenv WORK_DIR "$WORK_DIR"
    setenv RESULT_DIR "$RESULT_DIR"

    setenv SYNTH_VARIANT "$variant"

    # --------------------------------------------------------
    # Run DC
    # --------------------------------------------------------

    echo "Running Design Compiler..."

    cd "$WORK_DIR"

    "$DC_SHELL" -64bit \
        -f "$SYNTH_ROOT/scripts/synth.tcl" \
        >&! "$RESULT_DIR/dc.log"

    set dc_status = $status

    cd "$REPO_ROOT"

    echo "Finish DC_Shell Execution!"
    date

    if ($dc_status != 0) then
        echo "ERROR: DC failed for $variant."
        echo "Check: synthesis/results/$variant/dc.log"
        exit 1
    endif

    if (! -f "$RESULT_DIR/summary.csv") then
        echo "ERROR: Missing synthesis summary for $variant."
        exit 1
    endif

    echo "Completed synthesis: $variant"

    date

end

# ------------------------------------------------------------
# Compare results
# ------------------------------------------------------------

echo ""
echo "===== Comparing B0 and X1 ====="

python3 "$SYNTH_ROOT/scripts/compare.py"

if ($status != 0) then
    echo "ERROR: Comparison failed."
    exit 1
endif

echo ""
echo "============================================================"
echo "B0 / X1 synthesis completed successfully."
echo "============================================================"


