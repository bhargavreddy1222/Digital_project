# Full flow + checks for the PYNQ-Z2 UART/Hamming/ALU project.
# Run from the Vivado Tcl console:   source {C:/Users/bharg/Documents/verilog/Digital_project/build_and_check.tcl}
set root C:/Users/bharg/Documents/verilog/Digital_project
set rpt  $root/reports
file mkdir $rpt
set log [open $rpt/build_summary.txt w]
proc note {msg} { global log; puts $log $msg; flush $log; puts "### $msg" }

note "started [clock format [clock seconds]]"
if {[catch {current_project}]} { open_project $root/Digital_project.xpr }

# --- sources: RTL top, simulation top = system testbench
set_property top top_uart_hamming_alu [get_filesets sources_1]
update_compile_order -fileset sources_1
set_property top tb_top_uart_hamming_alu [get_filesets sim_1]
set_property top_lib xil_defaultlib [get_filesets sim_1]
update_compile_order -fileset sim_1
note "synth top: [get_property top [get_filesets sources_1]]   sim top: [get_property top [get_filesets sim_1]]"

# --- synth -> impl -> bitstream
reset_run synth_1
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
note "synth_1: [get_property STATUS [get_runs synth_1]]"
note "impl_1 : [get_property STATUS [get_runs impl_1]]"
set bit [glob -nocomplain $root/Digital_project.runs/impl_1/*.bit]
note "bitstream: $bit"

if {[catch {
    open_run impl_1
    report_drc              -file $rpt/drc.rpt
    report_methodology      -file $rpt/methodology.rpt
    report_timing_summary   -file $rpt/timing_summary.rpt -report_unconstrained
    check_timing -verbose   -file $rpt/check_timing.rpt
    report_utilization      -file $rpt/utilization.rpt
    report_io               -file $rpt/io.rpt
    note "WNS: [get_property SLACK [get_timing_paths -max_paths 1 -setup]]   WHS: [get_property SLACK [get_timing_paths -max_paths 1 -hold]]"
    close_design
} err]} { note "REPORT STEP FAILED: $err" }

# --- behavioural simulation of the whole system (self-checking testbench)
if {[catch {
    set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets sim_1]
    launch_simulation -simset sim_1 -mode behavioral
    close_sim -force
} err]} { note "SIM STEP FAILED: $err" }
note "finished [clock format [clock seconds]]"
close $log
