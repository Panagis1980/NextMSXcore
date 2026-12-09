"""Convert simulation frames (PPM) to PNG.  py scripts/ppm2png.py build/sim/frames"""
import sys
from pathlib import Path
from PIL import Image

d = Path(sys.argv[1] if len(sys.argv) > 1 else "build/sim/frames")
for p in sorted(d.glob("frame_*.ppm")):
    png = p.with_suffix(".png")
    if not png.exists() or png.stat().st_mtime < p.stat().st_mtime:
        try:
            Image.open(p).save(png)
            print(png)
        except Exception as e:  # frame still being written
            print(p, e)
