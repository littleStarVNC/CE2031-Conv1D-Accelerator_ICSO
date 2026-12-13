#!/usr/bin/env bash
# run_quartus.sh - full Quartus II 13.0 SP1 flow for the v2 design, then timing and power reports.
# usage (from anywhere):  syn/scripts/run_quartus.sh
# Needs quartus_sh / quartus_sta / quartus_pow on PATH (e.g. ~/altera/13.0sp1/quartus/bin).
set -e
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
cd "$ROOT/fpga"
PROJ=ce2031_conv1_v2
REV=${REV:-ce2031_conv1_v2}     # set REV=ce2031_conv1_v2_flat to use the fallback revision
mkdir -p "$ROOT/syn/reports"
echo "== 1/4 compile (analysis, fit, assemble, sta) =="
quartus_sh --flow compile $PROJ -c $REV
echo "== 2/4 TimeQuest: setup/hold/recovery/removal + Fmax =="
quartus_sta $PROJ -c $REV --do_report_timing
quartus_sta -t "$ROOT/syn/scripts/timing_report.tcl" $PROJ $REV
echo "== 3/4 PowerPlay (vectorless, default toggle rates) =="
quartus_pow $PROJ -c $REV
echo "== 4/4 collect =="
python3 "$ROOT/syn/scripts/collect_quartus_results.py" "$ROOT/fpga/output_files" "$ROOT/syn/reports/quartus_results.md"
cat "$ROOT/syn/reports/quartus_results.md"
