#!/usr/bin/env bash
# Gate-level sim of the VDP test ROMs (netlist build/openxc7/top.json)
cd "$(dirname "$0")/../.."
MSXROM=sim/vdptest/vdptest_g4_sim.rom bash sim/gls/run_gls.sh 10 build/vtg_g4 > build/vtg_g4.log 2>&1
MSXROM=sim/vdptest/vdptest_g7_sim.rom bash sim/gls/run_gls.sh 10 build/vtg_g7 > build/vtg_g7.log 2>&1
