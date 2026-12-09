@echo off
rem Build the MSX2 core for the ZX Spectrum Next Issue 5 with Vivado.
rem Vivado (free "ML Standard" edition, supports the XC7A35T) must be in PATH,
rem e.g. run from "Vivado HLS/Vivado Command Prompt" or call settings64.bat first.
cd /d "%~dp0"
if not exist build mkdir build
rem rtl\gen\ipl_rom.vhd is the cartridge menu, built from sw\menu with SDCC (sw/menu/build.sh)
vivado -mode batch -notrace -source scripts\build.tcl -log build\vivado.log -journal build\vivado.jou
