# RV64IMC Accelerator Synthesis

Standalone Synopsys Design Compiler flow for B0 and X1.

## Design versions

| Variant | CV-Wally commit |
|---|---|
| B0 | 17fdb7ec8c6076863bd8e3bc00e0adc6367b05cf |
| X1 | 11ae59362e49c0a750ed877b058d32cf9eb356c0 |

CV-Wally base submodule commit:

9097906f21acd265aff5abb32035b9b6d98996ea

Top-level design:

- wallypipelinedcore
- Generated wrapper: wallypipelinedcorewrapper

## Technology library

- Technology: SAED32
- Library: RVT
- Process corner: TT
- Voltage: 1.05 V
- Temperature: 25 C
- Library file: saed32rvt_tt1p05v25c.db

The SAED32 educational library is used for academic synthesis
comparison, not fabrication sign-off.

## Timing constraints

Initial experimental clock period: 10 ns (100 MHz).

This is an experimental synthesis target, not a project-mandated
frequency.

B0 and X1 use identical constraints:

- Clock uncertainty: 0 ns
- Input delay: 0 ns
- Output delay: 0 ns
- Reset: false path
- Wire-load mode: enclosed
- Wire-load model: ForQA
- No explicit input driving cell
- No explicit output load

The resulting timing is pre-layout synthesis timing, not post-route
timing or sign-off timing.

## Workstation setup

Clone the repository with submodules:

    git clone --recurse-submodules https://github.com/Schr0ding37/NN-Accelerator.git

Enter the repository:

    cd NN-Accelerator

Copy the workstation configuration:

    cp synthesis/local.env.example synthesis/local.env

Edit synthesis/local.env if workstation paths differ.

## Run

From the repository root:

    tcsh synthesis/scripts/run.csh

The runner automatically:

1. Creates or validates B0/X1 worktrees.
2. Prepares the RTL.
3. Runs Design Compiler for B0.
4. Runs Design Compiler for X1.
5. Generates the comparison report.

## Results

    synthesis/results/B0/
    synthesis/results/X1/
    synthesis/results/comparison/

Important outputs per variant:

- area.rpt
- qor.rpt
- timing.rpt
- fmax.rpt
- constraint.rpt
- check_design.rpt
- mapped.v
- constraints.sdc
- summary.csv

Comparison outputs:

- summary.csv
- summary.md


