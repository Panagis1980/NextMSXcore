#!/usr/bin/env bash
# GHDL simulation of the MSX2 board level (run in WSL / Linux).
#   scripts/sim.sh [frames] [MSXROMS.ROM]
# Uses ghdl-llvm if installed (about 2x faster), else the default ghdl.
# Default ROM: sd/machines/msx2/MSXROMS.ROM (C-BIOS).
# Output: build/sim/frames/frame_NNN.ppm (convert: py scripts/ppm2png.py build/sim/frames)
#         build/sim/msx2_trace.txt (I/O writes + PC every 1 ms)
# About 1 minute of computer time per MSX frame; C-BIOS shows its logo after ~1-2 s.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FRAMES="${1:-150}"
ROM="$(realpath "${2:-$ROOT/sd/machines/msx2/MSXROMS.ROM}")"
W="$ROOT/build/sim"
mkdir -p "$W/frames"

if command -v ghdl-llvm >/dev/null; then
    G=ghdl-llvm
    # Ubuntu 24.04's ghdl-llvm asks for libLLVM-18.so.18.1, installed as libLLVM.so.18.1
    if [ -e /usr/lib/x86_64-linux-gnu/libLLVM.so.18.1 ] && ! ldconfig -p | grep -q 'libLLVM-18.so.18.1'; then
        mkdir -p "$HOME/.ghdl-llvm-lib"
        ln -sf /usr/lib/x86_64-linux-gnu/libLLVM.so.18.1 "$HOME/.ghdl-llvm-lib/libLLVM-18.so.18.1"
        export LD_LIBRARY_PATH="$HOME/.ghdl-llvm-lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    fi
    OPT=(-O2)
else
    G=ghdl
    OPT=()
fi

F=(--std=93c -fsynopsys -fexplicit -frelaxed --workdir="$W" -Wno-hide -Wno-shared -Wno-binding)

cd "$ROOT"
rm -f "$W"/*.cf
"$G" -i "${F[@]}" $(grep -v '^#' scripts/sources.txt | tr -d '\r') sim/tb_msx2.vhd
"$G" -m "${F[@]}" "${OPT[@]}" -o "$W/tb_msx2" tb_msx2 | grep -v '^analyze\|^elaborate' || true

cd "$W"
if [ "$G" = ghdl ]; then RUN=("$G" -r "${F[@]}" tb_msx2); else RUN=("$W/tb_msx2"); fi
time "${RUN[@]}" -grom_file_g="$ROM" -gframes_g="$FRAMES" -gout_dir_g="$W/frames" \
    --ieee-asserts=disable 2>&1 | grep -v "report failed\|simulation failed\|in process" || true
ls "$W/frames" | tail -3
