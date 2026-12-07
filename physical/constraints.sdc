# SAGE-IC timing constraints for LibreLane (OpenROAD / OpenSTA).
# Used for both PnR and signoff. Only ports that exist on sage_ic_top.
#
# Clock: 25 MHz (40 ns), single domain.
# Synchronous stream inputs are captured by a register right at the pins
# (pixel_interface stage 0), so their internal path is one flop.
# Asynchronous inputs (estop, external fault, fault clear, rule select) only
# feed 2-flop synchronisers; they also reach spray_out through the
# combinational safety gate, a 2-3 gate path that is still timed here as
# input -> output inside one period.
# I/O delays (20 % of the period) are placeholders until the camera bridge /
# board timing is known.

set period $::env(CLOCK_PERIOD)
create_clock [get_ports clk] -name clk -period $period
set clk_port [get_ports clk]

set io_delay [expr $period * 0.20]
set inputs_wo_clk [lsearch -inline -all -not -exact [all_inputs] $clk_port]

set_input_delay  $io_delay -clock [get_clocks clk] $inputs_wo_clk
set_output_delay $io_delay -clock [get_clocks clk] [all_outputs]

# Reset is asynchronous on assertion and released through reset_sync.
set_false_path -from [get_ports rst_n]

# Electrical environment (same sources as LibreLane's base.sdc)
set_driving_cell -lib_cell [lindex [split $::env(SYNTH_DRIVING_CELL) "/"] 0] \
                 -pin      [lindex [split $::env(SYNTH_DRIVING_CELL) "/"] 1] $inputs_wo_clk
set_load [expr $::env(OUTPUT_CAP_LOAD) / 1000.0] [all_outputs]
set_max_fanout $::env(MAX_FANOUT_CONSTRAINT) [current_design]
set_clock_uncertainty $::env(CLOCK_UNCERTAINTY_CONSTRAINT) [get_clocks clk]
set_clock_transition  $::env(CLOCK_TRANSITION_CONSTRAINT)  [get_clocks clk]
set_timing_derate -early [expr 1 - $::env(TIME_DERATING_CONSTRAINT) / 100.0]
set_timing_derate -late  [expr 1 + $::env(TIME_DERATING_CONSTRAINT) / 100.0]

if { [info exists ::env(OPENLANE_SDC_IDEAL_CLOCKS)] && $::env(OPENLANE_SDC_IDEAL_CLOCKS) } {
    unset_propagated_clock [all_clocks]
} else {
    set_propagated_clock [all_clocks]
}
