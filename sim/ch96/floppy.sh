#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
iverilog -g2012 -s tb_floppy -o "$work/floppy" sim/ch96/tb_floppy.sv \
    rtl/se30_flp_loader.v rtl/ch96/se30_memory.sv
vvp "$work/floppy"
