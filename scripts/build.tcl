# MSX2 for the ZX Spectrum Next - Issue 5 (XC7A35T) - Vivado non-project build
#
#   vivado -mode batch -source scripts/build.tcl
#
# Output: build/msx2_next_issue5.bit (+ .bin), reports in build/

set root [file normalize [file join [file dirname [info script]] ..]]
cd $root
set part xc7a35tcsg324-2
set out  build
file mkdir $out

proc read_list {f} {
    set fh [open $f r]
    set files {}
    foreach line [split [read $fh] "\n"] {
        set line [string trim $line]
        if {$line eq "" || [string index $line 0] eq "#"} continue
        lappend files $line
    }
    close $fh
    return $files
}

# regenerate the IPL ROM (MSX2NEXT folder) if needed
if {![file exists rtl/gen/ipl_rom.vhd]} {
    puts "rtl/gen/ipl_rom.vhd missing - run: py scripts/make_ipl.py ext/msx1fpga/src/rom/ipl_rom.vhd rtl/gen/ipl_rom.vhd"
    exit 1
}

foreach f [read_list scripts/sources.txt]      { read_vhdl $f }
foreach f [read_list scripts/sources_fpga.txt] { read_vhdl $f }
foreach f [read_list scripts/sources_verilog.txt] { read_verilog $f }
read_xdc constraints/zxnext_issue5.xdc

synth_design -top zxnext_issue5_top -part $part -flatten_hierarchy rebuilt
write_checkpoint -force $out/post_synth.dcp
report_utilization -file $out/utilization_synth.rpt

opt_design
place_design
phys_opt_design
route_design
write_checkpoint -force $out/post_route.dcp

report_utilization     -file $out/utilization.rpt
report_utilization     -hierarchical -file $out/utilization_hier.rpt
report_timing_summary  -max_paths 20 -file $out/timing.rpt
report_clock_utilization -file $out/clocks.rpt
report_drc             -file $out/drc.rpt

set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
puts "Worst setup slack: $wns ns"
if {$wns < 0} {
    puts "WARNING: timing not met - see $out/timing.rpt"
}

write_bitstream -force -bin_file $out/msx2_next_issue5.bit
puts "Done: $out/msx2_next_issue5.bit"

# Issue 5 boards load extra cores from core3.bit
file copy -force $out/msx2_next_issue5.bit [file join [file dirname [info script]] .. sd machines msx2 core3.bit]
puts "Copied to sd/machines/msx2/core3.bit"
