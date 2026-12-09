#!/usr/bin/env bash
# RTL sim of the VDP test ROMs (needs build/sim/tb_msx2 from scripts/sim.sh)
cd "$(dirname "$0")/../.."
R=$PWD
export LD_LIBRARY_PATH="$HOME/.ghdl-llvm-lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
for m in ${@:-g4 g7}; do
  mkdir -p build/vt_$m
  (cd build/sim && ./tb_msx2 -grom_file_g=$R/sim/vdptest/vdptest_${m}_sim.rom -gframes_g=12 \
      -gout_dir_g=$R/build/vt_$m --ieee-asserts=disable > $R/build/vt_$m.log 2>&1) &
done
wait
