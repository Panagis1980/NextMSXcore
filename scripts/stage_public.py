#!/usr/bin/env python3
"""
Copy the publishable part of this project into a clean folder (for the public
GitHub repository): our sources, scripts, simulation, the cartridge menu, and
only those third-party files the build uses (with their licence files).
Never copies ROM images other than the free ones we build, nor build output.

usage: stage_public.py DEST [--v1]
  --v1: the source state of release v1.0 (no cartridge menu: IPL skipped,
        cartridge ROM loaded by core.cfg, original MSX1FPGA ESCCI mapper)
"""
import os
import re
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
dest = sys.argv[1]
v1 = "--v1" in sys.argv


def cp(rel, to=None):
    s = os.path.join(ROOT, rel)
    d = os.path.join(dest, to or rel)
    os.makedirs(os.path.dirname(d), exist_ok=True)
    shutil.copyfile(s, d)


def tree(rel, skip=()):
    for base, dirs, files in os.walk(os.path.join(ROOT, rel)):
        dirs[:] = [x for x in dirs if x not in ("__pycache__", "obj", "work") and x not in skip]
        for f in files:
            p = os.path.relpath(os.path.join(base, f), ROOT)
            if f.endswith((".pyc", ".bak", ".rel", ".ihx", ".lst", ".sym", ".map", ".lk", ".noi", ".asm", ".bin")) \
                    and not p.startswith("ext"):
                continue
            cp(p)


def edit(rel, old, new):
    p = os.path.join(dest, rel)
    s = open(p, encoding="latin-1", newline="").read()
    if old not in s:
        sys.exit(f"{rel}: text not found: {old[:60]!r}")
    open(p, "w", encoding="latin-1", newline="").write(s.replace(old, new))


# --- our files
for f in ("build.bat", "constraints/zxnext_issue5.xdc",
          "sd/machines/msx2/core.cfg", "sd/machines/msx2/core.nxi"):
    cp(f)
tree("art")
tree("rtl")
tree("scripts")
tree("sim")
if not v1:
    for f in ("sw/menu/crt0.s", "sw/menu/mmc.s", "sw/menu/util.s", "sw/menu/main.c", "sw/menu/font.h",
              "sw/menu/build.sh", "sw/menu/test/menutest.py", "sw/menu/test/mkimg.sh",
              "sw/menu/test/mkroms.py", "sw/menu/test/runall.sh"):
        cp(f)

# --- third-party files used by the build (paths as in scripts/sources*.txt)
srcs = []
for lst in ("scripts/sources.txt", "scripts/sources_fpga.txt", "scripts/sources_verilog.txt"):
    for line in open(os.path.join(ROOT, lst)):
        line = line.strip()
        if line and not line.startswith("#") and line.startswith("ext/"):
            srcs.append(line)
srcs.append("ext/msx1fpga/src/peripheral/escci/escci.vhd")      # original of rtl/escci.vhd
for s in srcs:
    cp(s)
for lic in ("ext/msx1fpga/LICENSE", "ext/msx1fpga/README.md", "ext/fblabs/README.md", "ext/zxnext/README.md"):
    if os.path.exists(os.path.join(ROOT, lic)):
        cp(lic)
cp("ext/msx1fpga/LICENSE", "LICENSE")

# drop the old generator of the MSX1FPGA loader IPL in the current version
if not v1:
    os.remove(os.path.join(dest, "scripts/make_ipl.py"))
else:
    os.remove(os.path.join(dest, "scripts/bin2ipl.py"))
    os.remove(os.path.join(dest, "scripts/stage_public.py"))
    shutil.copyfile(os.path.join(ROOT, "build/ipl_rom_msx1fpga.vhd.bak"), os.path.join(dest, "rtl/gen/ipl_rom.vhd"))
    os.remove(os.path.join(dest, "rtl/escci.vhd"))
    edit("scripts/sources.txt", "rtl/escci.vhd", "ext/msx1fpga/src/peripheral/escci/escci.vhd")
    edit("rtl/msx2.vhd",
         "\t\t\t-- Next port: only a write to port A8h (slot select) ends the IPL, so the\n"
         "\t\t\t-- game menu can scan the keyboard through port AAh first\n"
         "\t\t\tif req_io_s = '1' and pio_cs_n_s = '0' and wr_n_s = '0' and cpu_addr_s(1 downto 0) = \"00\" then",
         "\t\t\tif req_io_s = '1' and pio_cs_n_s = '0' and wr_n_s = '0' then")
    edit("rtl/msx2_board.vhd",
         "\t-- Next port: the RESET button is a power-on reset, so the IPL game menu runs again\n"
         "\tpor_s\t\t<= '1'\twhen pll_locked_i = '0' or soft_por_s = '1' or btn_q(0) = '1'\telse '0';",
         "\tpor_s\t\t<= '1'\twhen pll_locked_i = '0' or soft_por_s = '1'\telse '0';")
    edit("rtl/zxnext_issue5_top.vhd",
         "\t-- from machines/msx2/core.cfg before starting the core. The IPL ROM is the\n"
         "\t-- cartridge menu (sw/menu): it lists the .ROM files of both SD cards, loads the\n"
         "\t-- chosen one into the cartridge slot (pages 32-63), sets its mapper and boots.\n",
         "\t-- from machines/msx2/core.cfg before starting the core, so the MSX1FPGA SD loader\n"
         "\t-- (FAT16 only) is not needed: the CPU starts the BIOS directly.\n")
    edit("rtl/zxnext_issue5_top.vhd", "skip_ipl_g\t\t\t=> false", "skip_ipl_g\t\t\t=> true")
print("staged", "v1.0" if v1 else "current", "->", dest)
