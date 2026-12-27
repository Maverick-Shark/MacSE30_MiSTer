#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=${1:-$(mktemp -d)}
mkdir -p "$work"
work=$(cd "$work" && pwd)
if [ "$#" = 0 ]; then trap 'rm -rf -- "$work"' EXIT; fi
# Use the exact kernel configuration of rtl/tg68k/tg68k.v.
ghdl synth --std=08 -fsynopsys --latches --out=verilog \
    -gADDR_SUM3=0 -gDATA_WIDTH=32 -gSR_Read=2 -gVBR_Stackframe=2 -gextAddr_Mode=2 \
    -gMUL_Mode=2 -gDIV_Mode=2 -gBitField=2 -gBarrelShifter=2 -gMUL_Hardware=1 \
    rtl/tg68k/{TG68K_Pack,TG68K_ALU,TG68K_PMMU_030,TG68KdotC_Kernel}.vhd \
    -e TG68KdotC_Kernel > "$work/kernel.v"
sed '/TG68KdotC_Kernel #(/,/^  ) kernel (/c\  TG68KdotC_Kernel kernel (' \
    rtl/tg68k/tg68k.v > "$work/tg68k.v"
# PS2DIV=0. Bring the disabled PS/2 block's declarations into scope.
sed '/wire        io_strobe=/i\
reg kbd_we, kbd_rd, mouse_we, mouse_rd;\
reg [7:0] kbd_data, mouse_data;\
wire [8:0] kbd_data_host, mouse_data_host;' template/sys/hps_io.sv > "$work/hps_io.sv"
printf '`define BUILD_DATE "000000"\n' > "$work/build_id.v"
mapfile -t rtl < <(awk '$3=="VERILOG_FILE" {print $4}' files.qip)
verilator --cc --exe --build -j 2 --output-split 30000 --output-split-cfuncs 10000 \
    -O2 --top-module boot --Mdir "$work/obj" -Wno-fatal -Wno-BLKANDNBLK \
    -Wno-PROCASSWIRE -Wno-PINMISSING -Wno-WIDTH -Wno-TIMESCALEMOD \
    -I"$work" -I"$PWD" -Irtl -Irtl/fpu -Irtl/fpu/ucode -Irtl/tg68k \
    -DMISTER_CHAMELEON96 \
    sim/ch96/boot.sv rtl/ch96/se30_memory.sv rtl/tg68k/se30_{cache030,pace030}.v \
    "$work"/hps_io.sv "$work"/{tg68k,kernel}.v "${rtl[@]}" MacSE30.sv template/sys/{math,video_freak}.sv \
    "$PWD/sim/ch96/boot.cpp"
"$work/obj/Vboot"
