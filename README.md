# MSX2 core for the ZX Spectrum Next (KS3 / Issue 5)

An MSX2 computer (V9958 video, 128K VRAM, 1 MB memory mapper, PSG, SCC, MSX-MUSIC,
RTC, Nextor SD interface) running on the ZX Spectrum Next **Issue 5** board
(KS3, Xilinx XC7A35T, 4 MB SRAM), with HDMI and VGA output.

| King's Valley on the Next | The core in the Next's core menu | C-BIOS start-up screen |
|---|---|---|
| ![King's Valley running on the core](docs/images/msx_kings_valley.jpg) | ![Next core menu with the MSX2 core](docs/images/next_core_menu_msx2.jpg) | ![C-BIOS start-up](docs/images/msx_cbios_boot.jpg) |

---

> ## Disclaimer: all credit goes to the original authors
>
> **I claim no rights to any part of this core.** All the real work (the Z80, the
> V9958, the sound chips, the MSX glue logic, the SD interface, the HDMI encoder,
> the BIOS and the disk OS) was done by the people listed below. I only connected
> their pieces together for the ZX Spectrum Next and adapted them so they build
> and run on it. Every file keeps its original copyright header and licence.
> If you are one of the authors and want something changed or removed, please
> open an issue.

## Credits

| Part | Authors | Source | Licence |
|---|---|---|---|
| MSX1FPGA: MSX glue logic, memory mapper, PPI, switched I/O, ESCCI (SCC/MegaRAM), MSX-SD interface, Nextor SD driver, IPL loader | **Fabio Belavenuto** | <https://github.com/fbelavenuto/msx1fpga> | GPL v3 |
| T80 Z80 CPU | **Daniel Wallner**, with updates by MikeJ, Sorgelig and others | via MSX1FPGA / fblabs-fpga-cores | BSD-style (see headers) |
| V9958 VDP (ESE-VDP) | **Kunihiko Ohnaka**, **Takayuki Hara**, ESE Artists' factory | ESE / OCM project, as packaged in <https://github.com/fbelavenuto/fblabs-fpga-cores> | ESE licence: redistribution allowed, **no commercial use** |
| SCC wave generator, RP-5C01 RTC | **Kazuhiro Tsujikawa** (ESE Artists' factory) | MSX1FPGA, OCM-PLD (<https://github.com/gnogni/ocm-pld-dev>) | ESE licence |
| VM2413 (YM2413 / MSX-MUSIC) | **Mitsutaka Okazaki** | via MSX1FPGA | see headers |
| HDMI encoder / serializer, Next pin-out | **ZX Spectrum Next FPGA team** (Alvin Albrecht, Fabio Belavenuto and others), Davor Jadrijevic | <https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA> | GPL v3 |
| C-BIOS (free MSX BIOS in the release zip) | **C-BIOS team**: BouKiCHi, Reikan, Maarten ter Huurne, Albert Beevendorp, Patrick van Arkel, Manuel Bilderbeek, Joost Yervante Damad, Jussi Pitkänen, Eric Boon | <https://cbios.sourceforge.net/> | 2-clause BSD |
| Nextor (disk OS in the release zip) | **Néstor Soriano (Konamiman)**; MSX-DOS © The MSX Licensing Corporation | <https://github.com/Konamiman/Nextor> | Nextor licence (free, **no selling**) |
| Open-source FPGA toolchain | GHDL, Yosys, ghdl-yosys-plugin, nextpnr-xilinx, Project X-Ray (openXC7) | <https://github.com/openXC7> | various open-source |
| Core menu picture (`core.nxi`) | photo of a Sony HitBit HB-75P by **Eike Sauer** | [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:MSX-Hit_Bit_HB-75P.jpg) | CC BY-SA 3.0 |

## Status

Running on a real ZX Spectrum Next KS3 (Issue 5) over HDMI:

* C-BIOS and real MSX2 BIOS + MSX-BASIC boot.
* Graphics modes including the bitmap screens (SCREEN 5 to 8), sprites.
* MSX2 cartridge games up to 128K and more (e.g. King's Valley 2) with PSG and SCC sound.
* Next keyboard and joystick.

Not tested yet: Nextor from the SD card (Nextor only reads FAT12/FAT16 partitions,
the Next's card is usually FAT32), PS/2 keyboard, VGA output.

## Installing (release zip)

1. Download `NextMSXcore-vX.Y.zip` from the [Releases](../../releases) page.
2. Copy its `machines/msx2/` folder to `machines/msx2/` on the Next's SD card.
   The folder name must stay `msx2` (8 characters at most).
3. On the Next, hold **C** during a hard reset to open the core menu, choose a free
   slot and **install** "MSX2 (V9958)". After copying a newer `core3.bit`, choose
   **Update** on the same slot (the Next runs the copy in its flash, not the file).
4. Start the core from the same menu (or with `.CORE` from NextBASIC).

With only the zip copied, the core starts **C-BIOS** and shows *"No cartridge
found"*. That is the expected result: the core works, but C-BIOS has nothing to
run yet. Add a game (below) or your own MSX2 BIOS for MSX-BASIC.

Files:

```
machines/msx2/core3.bit      the core (Issue 5 boards load extra cores from core3.bit)
machines/msx2/core.cfg       tells the Next firmware which ROMs to load into SRAM
machines/msx2/core.nxi       picture for the core menu
machines/msx2/MSXROMS.ROM    64K: MAIN 32K + MSX-MUSIC 16K + SUB-ROM 16K (C-BIOS 0.29)
machines/msx2/NEXTOR.ROM     Nextor 2.1.2 with the MSX1FPGA SD driver
machines/msx2/CBIOS_README.txt, NEXTOR_LICENSE.md   licences of the two ROMs
```

### BIOS: C-BIOS or your own MSX2 BIOS

Only free, legally distributable ROMs are included (in the zip and in
`sd/machines/msx2/`):

* `MSXROMS.ROM`: **C-BIOS 0.29** (main + sub-ROM + music), 2-clause BSD.
* `NEXTOR.ROM`: **Nextor 2.1.2** kernel with the MSX1FPGA SD driver, Nextor licence.

C-BIOS starts cartridge games but has **no MSX-BASIC and no disk support**.
To get MSX-BASIC you need the ROMs of a real MSX2, which are copyrighted, so use
your own copies:

| File you need | Size | Example (Philips NMS 8245 names) |
|---|---|---|
| MSX2 main ROM (BIOS + MSX-BASIC) | 32K | `nms8245_basic-bios2.rom` |
| MSX2 sub-ROM | 16K | `nms8245_msx2sub.rom` |
| MSX-MUSIC / FM-PAC BIOS (optional) | 16K | FM-PAC ROM (its first 16K are used) |

Any MSX2 machine's main + sub-ROM pair works. Combine them into a new
`MSXROMS.ROM` and replace the C-BIOS one on the SD card:

```
python3 scripts/make_msxroms.py --main <msx2 main 32K> --sub <msx2 sub 16K> [--ext <MSX-MUSIC 16K>] -o MSXROMS.ROM
```

Game ROMs are not included either; use your own cartridge dumps.

### Loading a cartridge game (v1.0)

Put the game's `.ROM` file in `machines/msx2/` and add a line to `core.cfg`,
after the `NEXTOR.ROM` line:

```
resource=GAME.ROM,32
```

The file named there must exist, or the Next refuses to start the core.

The firmware loads it into the cartridge memory (slot 2, SRAM page 32, up to 512K)
before the core starts. Plain ROMs (8K to 32K) and Konami SCC mapper games work.
Use 8.3 file names. Remove the line again to start without a cartridge.

## Keyboard

| Next key | MSX |
|---|---|
| letters, digits, ENTER, SPACE | same |
| CAPS SHIFT | SHIFT |
| SYMBOL SHIFT + key | the red symbol printed on the key (international MSX layout) |
| cursor keys | cursor keys |
| DELETE / BREAK / EDIT | BS / STOP / ESC |
| GRAPH / CAPS LOCK | GRAPH / CAPS |
| TRUE VIDEO / INV VIDEO | CTRL / CODE |
| EXTEND + 1..5 / 6..0 | F1..F5 / F6..F10 |
| EXTEND + T, S, H, I, D | TAB, SELECT, HOME, INS, DEL |
| EXTEND + C, G, K | CTRL, GRAPH, CODE |

CTRL+STOP = TRUE VIDEO + BREAK. Joysticks: the Next's two joystick ports are MSX joystick ports 1 and 2.

Buttons: **RESET** = MSX reset, **NMI** = turbo (7 MHz) on/off, **DRIVE** = back to the Next.
PS/2 keyboard: F11 turbo, Scroll Lock scanlines, Ctrl+Alt+Del reset,
Ctrl+Alt+F12 cold reset, Ctrl+Alt+Backspace back to the Next.

## How it is put together

| Part | How |
|---|---|
| Base | MSX1FPGA (Z80, PSG, PPI, mapper, ESCCI, OPLL, SD interface) |
| VDP | ESE V9958 instead of the TMS9918 of MSX1FPGA (`rtl/msx2.vhd`) |
| VDP changes | `rtl/v9958/`: palette starts with the MSX2 default palette; top border drawn in the border colour |
| VRAM 128K | FPGA block RAM, 64K x 16, gated to the VDP access slot (`rtl/vram_bram.vhd`, `rtl/vdp_ram.vhd`) |
| Video out | VDP 31 kHz output stretched 5:4 into 720x480p for HDMI and VGA (`rtl/video_out.vhd`) |
| ROMs | loaded into the 4 MB SRAM by the Next firmware from `core.cfg` |
| Keyboard | Next membrane keyboard mapped to the MSX matrix (`rtl/next_keyboard.vhd`) + PS/2 |
| Clocks | MMCM: 21.5 MHz MSX clock, 26.875 MHz pixel clock (`rtl/clock_mmcm.v`) |

Slot map:

| Slot | Content |
|---|---|
| 0 | MAIN ROM |
| 1 | empty |
| 2 | ESCCI cartridge memory (512K, SCC / ASCII8 / ASCII16 mapper) |
| 3-0 | SUB-ROM + MSX-MUSIC |
| 3-1 | RAM mapper 1 MB |
| 3-2 | Nextor (SD card) |
| 3-3 | IPL |

## Building from source

Tested flow: the open-source **openXC7** toolchain in WSL / Linux.

```
scripts/install_openxc7.sh      # once: builds GHDL/Yosys/nextpnr-xilinx/prjxray in ~/openxc7
scripts/build_openxc7.sh        # -> sd/machines/msx2/core3.bit
```

`build.bat` / `scripts/build.tcl` are for Vivado (not tested on hardware).
Only the third-party files the build needs are included under `ext/`, with their
original headers; the full projects are linked in the credits above.

Simulation: `scripts/sim.sh` (GHDL, RTL) and `sim/gls/run_gls.sh` (Verilator,
gate-level simulation of the synthesized netlist).

Notes for openXC7 on the Next: the PLLE2 does not work on the hardware, so the
clocks come from an MMCME2; transparent latches and some distributed-RAM mappings
had to be rewritten as plain registers / block RAM.

## Known limitations

* Always 60 Hz (keeps HDMI at 720x480p).
* RTC not battery backed.
* Slot 1 is empty (the Next's expansion bus is not an MSX cartridge slot).
* Nextor needs a FAT12/FAT16 partition.

## Licences

This repository mixes code under several licences; each file's header says which
one applies. MSX1FPGA and ZX Spectrum Next parts: GPL v3 (see `LICENSE`). ESE/OCM
parts (V9958, SCC, RTC): ESE licence, redistribution allowed, no commercial use.
T80: BSD-style. The release zip also contains C-BIOS (2-clause BSD, see
`CBIOS_README.txt` in the zip) and Nextor (Nextor licence, see `NEXTOR_LICENSE.md`
in the zip). No commercial use of this core is allowed.
