# CE2031 – Parameterized INT8 1D Convolution Accelerator (Conv1 of an ECG AF-detection CNN)

Vo Nguyen Cuong (23CE009) · Vu Hieu Nghia (23CE.B015) · class 23IC · instructor Dr. Duong Ngoc Phap  
Target: Altera DE2, Cyclone II EP2C35F672C6, Quartus II 13.0 SP1.

Conv1: Cin=1, Cout=8, K=7, stride 2, pad 3, Lin=1250 → Lout=625 (35,000 MACs); INT8 data/weights, INT32 bias/accumulator,
ReLU, requantization `y = clip((ReLU(acc)·M0 + 2^(s-1)) >> s, -127, 127)`.

## Two revisions – read this first

| | v1 (`fpga/v1_board_verified/`) | v2 (this tree: `rtl/`, `fpga/ce2031_conv1_v2.*`) |
|---|---|---|
| What | the design that was programmed on the DE2 (demo video and photos) | same function, APB3 register interface, two-process FSM with enum in a package, synchronised reset/inputs, registered outputs |
| Board tested | **yes** | **yes** (user programmed the v2 bitstream; displayed results correct) |
| Verified by | board, bit-exact 20,000 outputs (Icarus/cocotb) | simulation (cycle-exact equal to v1, gate netlist equal to RTL, APB regression, SVA, coverage, mutation test) and board |
| Quartus numbers | measured: 50.9 MHz, setup +0.352 ns, 1,610 LE, 219 regs | measured: **52.72 MHz, setup +1.033 ns, hold +0.391 ns, TNS 0, 1,700 LE, 352 regs**, 81,024 M4K bits, power 169.42 mW (PowerPlay vectorless estimate), 9 multipliers, 76 pins (power not measured) |

External behaviour of v2 (pins, switches, KEYs, LEDs, 7-segment) and latency (155,001 cycles per window) equal v1.

## Repository layout
```
rtl/pkg/conv1_pkg.sv      FSM state enum (state_t) + APB register map
rtl/core/                 mac_pe, requant_unit (2-stage), conv1d_engine (13-state, 2-process FSM)
rtl/mem/                  sync_rom (M4K), output_ram
rtl/bus/                  conv1_apb_slave (APB3 slave), apb_master_ctrl (board-side master)
rtl/top/                  conv1_accelerator (slave + engine + memories), de2_conv1_demo (board top)
tb/                       tb_conv1_regress (APB BFM, golden, random, coverage), tb_equiv_v1_v2, tb_gate_equiv,
                          tb_de2_demo, sva/ (bound concurrent assertions), ref_v1/ (frozen v1 engine)
syn/sdc/conv1_de2.sdc     clock 20 ns, 3 ns input/output delays, one justified false path (KEY0 async reset)
syn/scripts/              run_quartus.sh (compile + TimeQuest + PowerPlay), timing_report.tcl, collect_quartus_results.py
syn/yosys/                generic synthesis → gate netlist (syn/netlist/conv1d_engine_gates.v) + cell statistics
fpga/                     Quartus project (relative paths), de2_pins.qsf, v1_board_verified/ (.sof .pof reports)
mem/ golden/ scripts/     hex data, Python golden model, vector generators, mutation_check.sh
reports/                  simulation.log, equivalence logs, coverage, mutation report
```

## Run everything (needs Verilator ≥ 5.020, Yosys ≥ 0.33, Python 3)
```
make equiv      # v2 vs v1, 4 windows, every port every clock
make yosys gate # synthesis, gate netlist, gate vs RTL
make de2        # board wrapper test with SVA
make regress    # APB regression + 12 random scenarios + SVA + coverage  -> reports/simulation.log
make mutation   # 7 injected bugs must all be caught
```
Quartus (on the machine with Quartus II 13.0 SP1): `syn/scripts/run_quartus.sh` → `syn/reports/quartus_results.md`
(LEs, registers, Fmax, WNS/TNS for setup/hold/recovery/removal, power).
If Quartus 13 rejects `import conv1_pkg::*;` run with `REV=ce2031_conv1_v2_flat` (same design, package pasted in).

## Results (simulation, v2)
* v1 vs v2: 620,026 cycles compared, 0 mismatches; gate netlist (9,963 generic cells) vs RTL: 0 mismatches.
* APB regression: 55 runs, 4 real windows + 12 constrained-random scenarios, every write checked, APB read-back, 0 errors, 155,001 cycles per window.
* 53 concurrent assertions + 15 cover properties: 0 violations, 15/15 covers hit.
* Functional coverage 41/41 bins; code coverage line 97.7 %, branch 96.9 % (rest = unreachable `IN_CH>1` branch); toggle 66.5 %.
* Mutation test: 7/7 injected bugs detected.

## doc/ contents
`doc/ieee_report/` IEEE LaTeX source + PDF · `doc/slides/` defence slides · `doc/diagrams/` black/white block diagrams (draw.io + PNG) · `doc/word_report/` long report · `doc/fsm_v2.png` FSM figure · `doc/VERIFICATION_PLAN_AND_STATUS.md` verification status.
