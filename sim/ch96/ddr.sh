#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
iverilog -g2012 -s tb_ddr -o "$work/ddr" sim/ch96/tb_ddr.sv rtl/ch96/se30_memory.sv
vvp "$work/ddr"
