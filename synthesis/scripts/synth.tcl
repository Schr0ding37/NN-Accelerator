# ============================================================
# Standalone CV-Wally synthesis flow
# Synopsys Design Compiler R-2020.09-SP5
# SAED32 RVT TT 1.05V 25C
# ============================================================

set t1 [clock seconds]

# ------------------------------------------------------------
# Environment
# ------------------------------------------------------------

set TOP "wallypipelinedcorewrapper"
set LIB_NAME "saed32rvt_tt1p05v25c"

set WORK_DIR $::env(WORK_DIR)
set RESULT_DIR $::env(RESULT_DIR)

set SAED32_DB $::env(SAED32_DB)
set CLOCK_PERIOD_NS $::env(CLOCK_PERIOD_NS)

set VARIANT $::env(SYNTH_VARIANT)
set CVW_COMMIT $::env(CVW_COMMIT)

set MAXCORES $::env(MAXCORES)

file mkdir $RESULT_DIR
file mkdir "$WORK_DIR/WORK"

# ------------------------------------------------------------
# Library setup
# ------------------------------------------------------------

set_app_var target_library [list $SAED32_DB]

set_app_var synthetic_library [list dw_foundation.sldb]

set_app_var link_library [list \
    * \
    $SAED32_DB \
    dw_foundation.sldb \
]

set_app_var search_path [list \
    "$WORK_DIR/hdl" \
    [file dirname $SAED32_DB] \
]

set_host_options -max_cores $MAXCORES

# Do not use read_db on the target library.
# target_library and link_library are sufficient.

set_operating_conditions \
    -library $LIB_NAME \
    tt1p05v25c

# ------------------------------------------------------------
# Wire-load model
# ------------------------------------------------------------

set_wire_load_mode enclosed

set_wire_load_model \
    -name ForQA \
    -library $LIB_NAME

# ------------------------------------------------------------
# RTL source list
# ------------------------------------------------------------

set source_list_file "$WORK_DIR/source_list.txt"

if {![file exists $source_list_file]} {
    error "Source list not found: $source_list_file"
}

set fp [open $source_list_file r]

set my_verilog_files {}

while {[gets $fp source_file] >= 0} {

    if {$source_file eq ""} {
        continue
    }

    if {![file exists $source_file]} {
        error "RTL source not found: $source_file"
    }

    lappend my_verilog_files $source_file
}

close $fp

if {[llength $my_verilog_files] == 0} {
    error "No SystemVerilog source files found"
}

puts "RTL source count: [llength $my_verilog_files]"

# ------------------------------------------------------------
# Analyze / elaborate / link
# ------------------------------------------------------------

define_design_lib WORK -path "$WORK_DIR/WORK"

analyze \
    -format sverilog \
    -lib WORK \
    $my_verilog_files

elaborate $TOP -lib WORK

current_design $TOP

link

# ------------------------------------------------------------
# Timing constraints
# ------------------------------------------------------------

reset_design

set clk_port [get_ports clk]

if {[sizeof_collection $clk_port] != 1} {
    error "Clock port clk not found"
}

set my_clk clk

create_clock \
    -name $my_clk \
    -period $CLOCK_PERIOD_NS \
    $clk_port

set_clock_uncertainty 0.0 [get_clocks $my_clk]

# Reset is excluded from timing analysis, matching CV-Wally flow.
set reset_port [get_ports -quiet reset]

if {[sizeof_collection $reset_port] > 0} {
    set_false_path -from $reset_port
}

# Input and output timing assumptions are identical for B0 and X1.
set all_in_ex_clk \
    [remove_from_collection [all_inputs] $clk_port]

set_input_delay \
    0.0 \
    -max \
    -clock $my_clk \
    $all_in_ex_clk

set_output_delay \
    0.0 \
    -max \
    -clock $my_clk \
    [all_outputs]

# Preserve the original CV-Wally flow's fanout constraint.
set_max_fanout 6 $all_in_ex_clk

set_fix_multiple_port_nets -all -buffer_constants

set_critical_range 0.05 [current_design]

# ------------------------------------------------------------
# Synthesis
# ------------------------------------------------------------

# Keep the core below the generated wrapper.
set dut_cell [get_cells -quiet dut]

if {[sizeof_collection $dut_cell] > 0} {
    set_ungroup $dut_cell false
}

compile_ultra -no_seq_output_inversion

# ------------------------------------------------------------
# Output settings
# ------------------------------------------------------------

set verilogout_no_tri true
set verilogout_equation false
set verilogout_show_unconnected_pins true

# ------------------------------------------------------------
# Reports
# ------------------------------------------------------------

redirect "$RESULT_DIR/check_design.rpt" {
    check_design
}

redirect "$RESULT_DIR/check_timing.rpt" {
    check_timing
}

redirect "$RESULT_DIR/area.rpt" {
    report_area -hierarchy -nosplit -physical -designware
}

redirect "$RESULT_DIR/qor.rpt" {
    report_qor
}

redirect "$RESULT_DIR/timing.rpt" {
    report_timing \
        -capacitance \
        -transition_time \
        -nets \
        -nworst 1
}

redirect "$RESULT_DIR/constraint.rpt" {
    report_constraint -all_violators
}

# ------------------------------------------------------------
# Worst slack
# ------------------------------------------------------------

set worst_slack "NA"

set worst_path [get_timing_paths \
    -delay_type max \
    -max_paths 1]

if {[sizeof_collection $worst_path] > 0} {
    set worst_slack [get_attribute $worst_path slack]
}

# ------------------------------------------------------------
# Fmax calculation
#
# Check all launch/capture edge combinations.
# Required period:
#   Full-cycle path: period - slack
#   Half-cycle path: period - slack / 0.5
# ------------------------------------------------------------

set required_period 0.0

set fmax_file "$RESULT_DIR/fmax.rpt"

set fp [open $fmax_file w]

puts $fp "Launch Capture Slack(ns) RequiredPeriod(ns)"

foreach {launch capture cycles} {
    rise rise 1
    fall fall 1
    rise fall 0.5
    fall rise 0.5
} {

    set launch_clock [get_clocks $my_clk]
    set capture_clock [get_clocks $my_clk]

    set path [get_timing_paths \
        -${launch}_from $launch_clock \
        -${capture}_to $capture_clock \
        -max_paths 1]

    if {[sizeof_collection $path] == 0} {
        continue
    }

    set slack [get_attribute $path slack]

    if {![string is double -strict $slack]} {
        continue
    }

    set req [expr {
        $CLOCK_PERIOD_NS - $slack / $cycles
    }]

    if {$req > $required_period} {
        set required_period $req
    }

    puts $fp "$launch $capture $slack $req"

    redirect "$RESULT_DIR/timing_${launch}_${capture}.rpt" {
        report_timing \
            -${launch}_from $launch_clock \
            -${capture}_to $capture_clock \
            -capacitance \
            -transition_time \
            -nets \
            -nworst 1
    }
}

set fmax "NA"

if {$required_period > 0.0} {

    set fmax [expr {
        1000.0 / $required_period
    }]

    puts $fp "Fmax_MHz $fmax"
}

close $fp

# ------------------------------------------------------------
# Write mapped design
# ------------------------------------------------------------

write_file \
    -format verilog \
    -hierarchy \
    -output "$RESULT_DIR/mapped.v"

write_sdc "$RESULT_DIR/constraints.sdc"

write_file \
    -format ddc \
    -hierarchy \
    -output "$RESULT_DIR/design.ddc"

write_sdf "$RESULT_DIR/design.sdf"

# ------------------------------------------------------------
# Summary CSV
# ------------------------------------------------------------

# Extract Total cell area from report_area output.
set area_report_file "$RESULT_DIR/area.rpt"
set design_area ""

set fp [open $area_report_file r]
while {[gets $fp line] >= 0} {
    if {[regexp {Total cell area:\s+([0-9.]+)} $line -> value]} {
        set design_area $value
        break
    }
}
close $fp

if {$design_area eq ""} {
    error "Failed to extract Total cell area from $area_report_file"
}



set summary_file "$RESULT_DIR/summary.csv"

set fp [open $summary_file w]

puts $fp "variant,commit,clock_period_ns,area,worst_slack_ns,minimum_period_ns,fmax_mhz"

puts $fp "$VARIANT,$CVW_COMMIT,$CLOCK_PERIOD_NS,$design_area,$worst_slack,$required_period,$fmax"

close $fp

# ------------------------------------------------------------
# Finish
# ------------------------------------------------------------

set t2 [clock seconds]
set elapsed [expr {$t2 - $t1}]

puts ""
puts "============================================================"
puts "Synthesis completed: $VARIANT"
puts "Area: $design_area"
puts "Worst slack: $worst_slack"
puts "Minimum period: $required_period ns"
puts "Fmax: $fmax MHz"
puts "Elapsed: $elapsed seconds"
puts "Results: $RESULT_DIR"
puts "============================================================"

exit


