# Constraints for alu_16bit, used for both implementation and signoff.
# CLOCK_PERIOD and the PDK-dependent values come from the LibreLane config.

create_clock [get_ports clk] -name clk -period $::env(CLOCK_PERIOD)
set_propagated_clock [get_clocks clk]
set_clock_uncertainty $::env(CLOCK_UNCERTAINTY_CONSTRAINT) [get_clocks clk]
set_clock_transition  $::env(CLOCK_TRANSITION_CONSTRAINT)  [get_clocks clk]

# On-chip variation
set_timing_derate -early [expr {1 - $::env(TIME_DERATING_CONSTRAINT) / 100.0}]
set_timing_derate -late  [expr {1 + $::env(TIME_DERATING_CONSTRAINT) / 100.0}]

# The surrounding logic gets IO_DELAY_CONSTRAINT percent of the cycle on each
# side. rst_n is included: it must be deasserted synchronously to clk, so its
# recovery and removal checks are real and are not declared false paths.
set io_delay [expr {$::env(CLOCK_PERIOD) * $::env(IO_DELAY_CONSTRAINT) / 100.0}]
set data_inputs [get_ports {rst_n op_a[*] op_b[*] opcode[*] valid_in}]
set_input_delay  $io_delay -clock [get_clocks clk] $data_inputs
set_output_delay $io_delay -clock [get_clocks clk] [all_outputs]

# Electrical environment
set drive [split $::env(SYNTH_DRIVING_CELL) "/"]
set_driving_cell -lib_cell [lindex $drive 0] -pin [lindex $drive 1] [all_inputs]
set_load [expr {$::env(OUTPUT_CAP_LOAD) / 1000.0}] [all_outputs]
set_max_fanout $::env(MAX_FANOUT_CONSTRAINT) [current_design]
if { [info exists ::env(MAX_TRANSITION_CONSTRAINT)] } {
    set_max_transition $::env(MAX_TRANSITION_CONSTRAINT) [current_design]
}
if { [info exists ::env(MAX_CAPACITANCE_CONSTRAINT)] } {
    set_max_capacitance $::env(MAX_CAPACITANCE_CONSTRAINT) [current_design]
}
