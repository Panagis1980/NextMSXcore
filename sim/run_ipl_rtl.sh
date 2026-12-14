#!/bin/bash
# RTL sim with the IPL (cartridge menu) enabled: compile like scripts/sim.sh, run 4 frames
set -e
cd /mnt/c/Projects/MSXCore
ROOT=$PWD; W=$ROOT/build/sim_ipl; mkdir -p $W/frames
G=ghdl-llvm
export LD_LIBRARY_PATH="$HOME/.ghdl-llvm-lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
F=(--std=93c -fsynopsys -fexplicit -frelaxed --workdir="$W" -Wno-hide -Wno-shared -Wno-binding)
rm -f $W/*.cf
$G -i "${F[@]}" $(grep -v '^#' scripts/sources.txt | tr -d '\r') sim/tb_msx2.vhd
$G -m "${F[@]}" -O2 -o "$W/tb_msx2" tb_msx2 | grep -v '^analyze\|^elaborate' || true
cd $W
time ./tb_msx2 -grom_file_g=$ROOT/sd/machines/msx2/MSXROMS.ROM -gframes_g=${1:-4} -gout_dir_g=$W/frames -gipl_g=true \
    --ieee-asserts=disable 2>&1 | grep -v "report failed\|simulation failed\|in process" | tail -5
head -60 msx2_trace.txt
