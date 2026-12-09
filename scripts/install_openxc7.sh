#!/usr/bin/env bash
# Build the open-source Xilinx 7-series toolchain (openXC7) in ~/openxc7:
#   nextpnr-xilinx (place & route) + chip database for the XC7A35T-CSG324
#   prjxray (fasm2frames, xc7frames2bit) + its Python environment
# Needs: build-essential cmake git python3-dev python3-venv libboost-* libeigen3-dev
set -euo pipefail
T="$HOME/openxc7"
mkdir -p "$T"
cd "$T"
J=$(nproc)

if [ ! -d nextpnr-xilinx ]; then
    git clone --recursive https://github.com/openXC7/nextpnr-xilinx.git
fi
if [ ! -x nextpnr-xilinx/build/nextpnr-xilinx ]; then
    cmake -S nextpnr-xilinx -B nextpnr-xilinx/build -DARCH=xilinx -DBUILD_GUI=OFF -DBUILD_PYTHON=OFF -DCMAKE_BUILD_TYPE=Release
    cmake --build nextpnr-xilinx/build -j"$J"
fi

if [ ! -d prjxray ]; then
    git clone --recursive https://github.com/openXC7/prjxray.git
fi
if [ ! -x prjxray/build/tools/xc7frames2bit ]; then
    cmake -S prjxray -B prjxray/build -DCMAKE_BUILD_TYPE=Release
    cmake --build prjxray/build -j"$J"
fi

if [ ! -d venv ]; then
    python3 -m venv venv
    venv/bin/pip install -q --upgrade pip
    venv/bin/pip install -q -r prjxray/requirements.txt || true
    venv/bin/pip install -q -e prjxray
    venv/bin/pip install -q fasm || venv/bin/pip install -q -e prjxray/third_party/fasm
fi

DB="$T/nextpnr-xilinx/xilinx/external/prjxray-db"
if [ ! -f "$T/xc7a35t.bin" ]; then
    python3 nextpnr-xilinx/xilinx/python/bbaexport.py --device xc7a35tcsg324-1 \
        --xray "$DB/artix7" --metadata "$T/nextpnr-xilinx/xilinx/external/nextpnr-xilinx-meta/artix7" \
        --bba "$T/xc7a35t.bba"
    nextpnr-xilinx/build/bbasm --l "$T/xc7a35t.bba" "$T/xc7a35t.bin"
    rm -f "$T/xc7a35t.bba"
fi
echo "openXC7 ready in $T"
