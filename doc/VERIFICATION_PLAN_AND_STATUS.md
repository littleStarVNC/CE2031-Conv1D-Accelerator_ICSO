# Verification plan and status (v2)

| Requirement (guideline) | Where | Status |
|---|---|---|
| FSM, enum in shared package, 2-process style | rtl/pkg/conv1_pkg.sv, rtl/core/conv1d_engine.sv | done; equal to v1 cycle by cycle |
| Standard bus interface | rtl/bus/conv1_apb_slave.sv (APB3), apb_master_ctrl.sv | done; protocol assertions + regression |
| always_ff / always_comb, no latches | all rtl/*.sv | done; Yosys `check -assert` clean |
| Self-checking TB, golden model, $readmemh, log | tb/tb_conv1_regress.sv, golden/, reports/simulation.log | done |
| Constrained-random stimulus | scripts/gen_random_vectors.py (12 scenarios × 4 windows, seed fixed) | done |
| Concurrent SVA | tb/sva/conv1_sva.sv (53 assertions, 15 covers, `bind`) | done, 0 violations |
| Coverage | functional bins 41/41, Verilator line/branch/toggle (reports/coverage_summary.txt) | done |
| Mutation / bug-injection evidence | scripts/mutation_check.sh, reports/mutation_report.txt | 7/7 caught |
| Gate-level netlist | syn/yosys, tb/tb_gate_equiv.sv | done, 0 mismatches |
| SDC with clock and I/O delays | syn/sdc/conv1_de2.sdc | done; Quartus compile successful |
| WNS/TNS, Fmax, LE, registers for v2 | Quartus 13.0 SP1 | 52.72 MHz, setup +1.033 ns, hold +0.391 ns, TNS 0.000, 1,700 LE, 352 regs; PowerPlay vectorless estimate 169.42 mW |
| Board test | v1 and v2 | v2 bitstream programmed, results correct |

## Remaining optional item
PowerPlay power estimate (`quartus_pow`) was run on the final design: total thermal power 169.42 mW (vectorless, default 12.5% toggle rate in the .qsf, average toggle rate 8.585 Mtransitions/s; output pin loads assumed 0 pF; log in `reports/powerplay_v2.log`). This is an estimate, not a board measurement; a vector-based (VCD) run would be the next refinement.

## Consistency audit (2026-12-07)
Source, block diagrams, slides, IEEE report and Word report were cross-checked. Corrections: FSM figure redrawn for the v2 state encoding (`doc/fsm_v2.png`); output RAM holds one window (5,000 bytes), not four; comment fixes in `conv1_pkg.sv` (INFO register) and `output_ram.sv`; Word appendix and tool descriptions updated to the v2 repository and the Verilator flow.
