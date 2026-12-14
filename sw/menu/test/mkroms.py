#!/usr/bin/env python3
"""Synthetic test ROMs: header 'AB' + LD (nn),A patterns of one mapper type,
each 16K bank filled with its own bank number (to check the load order)."""
import os, sys, shutil
out = sys.argv[1]
os.makedirs(f"{out}/card1", exist_ok=True)
os.makedirs(f"{out}/card2", exist_ok=True)

def rom(size, addrs):
    d = bytearray()
    for b in range(size // 512):
        d += bytes([b & 0xFF]) * 2 + (b >> 8).to_bytes(1, 'little') + bytes([0xA5]) * 509
    d[0:4] = b'AB\x10\x40'
    p = 0x100
    for a in addrs:
        for _ in range(6):
            d[p:p + 3] = bytes([0x32, a & 0xFF, a >> 8]); p += 5
    return bytes(d)

files = {
    "card1/Zanac [ASCII8 test].rom": rom(128 * 1024, [0x6000, 0x6800, 0x7000, 0x7800]),
    "card1/aleste konami4.ROM": rom(256 * 1024, [0x6000, 0x8000, 0xA000]),
    "card1/Small 8K game.rom": rom(8 * 1024, []),
    "card1/Sixteen K.rom": rom(16 * 1024, []),
    "card1/notes.txt": b"not a rom",
    "card2/Side card game with a very long name ASCII16.rom": rom(64 * 1024, [0x6000, 0x7000, 0x77FF]),
    "decoy.rom": rom(8 * 1024, []),
}
for i in range(12):
    files[f"card1/filler game number {i:02d}.rom"] = rom(32 * 1024, [])
for n, d in files.items():
    open(f"{out}/{n}", "wb").write(d)
for f in sys.argv[2:]:
    shutil.copy(f, f"{out}/card1/")
