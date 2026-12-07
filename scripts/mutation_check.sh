#!/usr/bin/env bash
# mutation_check.sh - inject single bugs into a copy of the RTL and confirm the
# regression (golden compare + SVA + protocol checks) catches every one of them.
# usage: scripts/mutation_check.sh        (run from the project root; ~1.5 min per mutant)
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
W=${TMPDIR:-/tmp}/mut_work; rm -rf "$W"; mkdir -p "$W"
REPORT="$ROOT/reports/mutation_report.txt"; : > "$REPORT"
declare -a NAMES=(
 "M1 requant: rounding term removed"
 "M2 requant: positive clip 127 -> 126"
 "M3 engine: ReLU disabled"
 "M4 engine: zero padding off by one"
 "M5 apb: PSLVERR never asserted"
 "M6 apb: START accepted while busy"
 "M7 engine: ic/k tap counter terminal value wrong")
declare -a FILES=(core/requant_unit.sv core/requant_unit.sv core/conv1d_engine.sv core/conv1d_engine.sv bus/conv1_apb_slave.sv bus/conv1_apb_slave.sv core/conv1d_engine.sv)
declare -a SEDS=(
 's/product_reg + rounding/product_reg/'
 's/CLIP_MAX = 127/CLIP_MAX = 126/'
 's/(APPLY_RELU \&\& acc_pe\[ACC_WIDTH-1\])/(1'"'"'b0 \&\& acc_pe[ACC_WIDTH-1])/'
 's/(in_pos_signed >= 0)/(in_pos_signed >= -1)/'
 's/assign pslverr = access \&\& !addr_hit;/assign pslverr = 1'"'"'b0;/'
 's/ \&\& !busy_i \&\& !start_q/ \&\& !start_q/'
 's/k_cnt == KERNEL-1/k_cnt == KERNEL-2/')
killed=0; total=${#NAMES[@]}
for i in $(seq 0 $((total-1))); do
  D="$W/m$i"; mkdir -p "$D"; cp -r "$ROOT/rtl" "$D/rtl"
  sed -i "${SEDS[$i]}" "$D/rtl/${FILES[$i]}"
  if cmp -s "$D/rtl/${FILES[$i]}" "$ROOT/rtl/${FILES[$i]}"; then echo "${NAMES[$i]}: SED DID NOT APPLY" | tee -a "$REPORT"; continue; fi
  ( cd "$ROOT/tb" && verilator --cc --exe --build --timing --assert -CFLAGS -DVTOP_HEADER='\"Vtb_conv1_regress.h\"' -CFLAGS -DVTOP=Vtb_conv1_regress \
      -Wno-fatal -Wno-WIDTH -Wno-TIMESCALEMOD -Wno-INITIALDLY --public-flat-rw --top-module tb_conv1_regress --Mdir "$D/obj" \
      $D/rtl/pkg/conv1_pkg.sv $D/rtl/core/mac_pe.sv $D/rtl/core/requant_unit.sv $D/rtl/core/conv1d_engine.sv \
      $D/rtl/mem/sync_rom.sv $D/rtl/mem/output_ram.sv $D/rtl/bus/conv1_apb_slave.sv $D/rtl/top/conv1_accelerator.sv \
      $ROOT/tb/sva/conv1_sva.sv $ROOT/tb/tb_conv1_regress.sv $ROOT/tb/sim_main.cpp > "$D/build.log" 2>&1 )
  if [ ! -x "$D/obj/Vtb_conv1_regress" ]; then echo "${NAMES[$i]}: BUILD FAILED (see $D/build.log)" | tee -a "$REPORT"; continue; fi
  OUT=$( cd "$ROOT/tb" && timeout 900 "$D/obj/Vtb_conv1_regress" +quick 2>&1 )
  if echo "$OUT" | grep -q "SVA FAIL:"; then how="SVA assertion"; ok=1
  elif echo "$OUT" | grep -q "FAIL"; then how="self-checking testbench"; ok=1
  elif echo "$OUT" | grep -q "PASS tb_conv1_regress"; then how="NOT DETECTED"; ok=0
  else how="no verdict (run aborted)"; ok=0; fi
  [ $ok -eq 1 ] && killed=$((killed+1))
  echo "${NAMES[$i]}: $how" | tee -a "$REPORT"
done
echo "mutation score: $killed / $total detected" | tee -a "$REPORT"
rm -f "$ROOT/reports/quick.log"
[ "$killed" -eq "$total" ]
