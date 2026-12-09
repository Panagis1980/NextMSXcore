#!/usr/bin/env python3
"""
Build the 64K MSXROMS.ROM loaded by the IPL into RAM pages 0-3:

    0000-7FFF  MAIN ROM       (slot 0,   0000-7FFF)   32K
    8000-BFFF  EXT ROM        (slot 3-0, 4000-7FFF)   16K  e.g. MSX-MUSIC (FM-PAC BIOS), optional
    C000-FFFF  SUB-ROM        (slot 3-0, 0000-3FFF)   16K  MSX2 sub-ROM ("CD" header)

examples:
    make_msxroms.py --cbios "C:/Program Files/openMSX/share/machines" -o MSXROMS.ROM
    make_msxroms.py --main nms8245_basic-bios2.rom --sub nms8245_msx2sub.rom -o MSXROMS.ROM
    make_msxroms.py --main bios.rom --sub sub.rom --ext fmpac.rom -o MSXROMS.ROM
"""
import argparse
import os
import sys


def load(path, size, name):
    data = open(path, "rb").read()
    if len(data) < size:
        sys.exit(f"{name}: {path} is {len(data)} bytes, need {size}")
    if len(data) > size:
        print(f"note: {name}: using the first {size} of {len(data)} bytes of {path}")
    return data[:size]


ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument("--cbios", metavar="DIR", help="folder with C-BIOS ROMs (cbios_main_msx2*.rom, cbios_sub.rom, cbios_music.rom)")
ap.add_argument("--region", default="", choices=["", "eu", "jp", "br"], help="C-BIOS main ROM variant (default: international)")
ap.add_argument("--main", help="32K MSX2 main ROM (BIOS + BASIC)")
ap.add_argument("--sub", help="16K MSX2 sub-ROM")
ap.add_argument("--ext", help="16K extension ROM for slot 3-0 page 1 (MSX-MUSIC...), optional")
ap.add_argument("-o", "--output", required=True)
a = ap.parse_args()

if a.cbios:
    suffix = f"_{a.region}" if a.region else ""
    a.main = a.main or os.path.join(a.cbios, f"cbios_main_msx2{suffix}.rom")
    a.sub = a.sub or os.path.join(a.cbios, "cbios_sub.rom")
    a.ext = a.ext or os.path.join(a.cbios, "cbios_music.rom")

if not a.main or not a.sub:
    ap.error("need --main and --sub (or --cbios)")

main = load(a.main, 32768, "main")
sub = load(a.sub, 16384, "sub")
ext = load(a.ext, 16384, "ext") if a.ext else b"\xff" * 16384

if sub[:2] != b"CD":
    print(f"warning: sub-ROM does not start with 'CD' (found {sub[:2]!r}) - the BIOS will not find it")
if a.ext and ext[:2] != b"AB":
    print(f"warning: ext ROM does not start with 'AB' (found {ext[:2]!r})")

out = main + ext + sub
assert len(out) == 65536
open(a.output, "wb").write(out)
print(f"wrote {a.output}: main={a.main}, ext={a.ext or '(empty)'}, sub={a.sub}")
