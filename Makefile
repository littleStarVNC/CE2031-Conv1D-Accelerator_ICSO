# Makefile - one-command verification of the CE2031 Conv1D accelerator (v2).
# Needs Verilator >= 5.020 (SV assertions, --timing), Yosys >= 0.33, Python 3.
#   make regress   APB regression (real ECG + 12 random scenarios) with SVA + coverage -> reports/simulation.log
#   make equiv     v2 engine vs frozen v1 engine (board-verified), cycle by cycle
#   make de2       DE2 wrapper test (switches, KEY1 debounce, LEDs, 7-segment decode)
#   make gate      gate-level (Yosys netlist) vs RTL
#   make yosys     generic synthesis + gate netlist + cell statistics
#   make mutation  inject 7 bugs, check that the benches catch all of them
#   make wave      dump reports/conv1_v2_wave.vcd (open with GTKWave, slide 10)
#   make demo      print the HEX/LED outputs of the 3 demo points (slide 12)
#   make all       everything above
VFLAGS = -Wno-fatal -Wno-WIDTH -Wno-TIMESCALEMOD -Wno-INITIALDLY --public-flat-rw
PKG    = rtl/pkg/conv1_pkg.sv
CORE   = $(PKG) rtl/core/mac_pe.sv rtl/core/requant_unit.sv rtl/core/conv1d_engine.sv rtl/mem/sync_rom.sv
ACC    = $(CORE) rtl/mem/output_ram.sv rtl/bus/conv1_apb_slave.sv rtl/top/conv1_accelerator.sv
DE2    = $(ACC) rtl/bus/apb_master_ctrl.sv rtl/top/de2_conv1_demo.sv
REF    = ref_v1/v1_mac_pe.sv ref_v1/v1_requant_unit.sv ref_v1/v1_conv1d_engine.sv
.PHONY: all regress equiv de2 gate yosys mutation clean-sim wave demo
all: equiv gate de2 regress yosys mutation

regress:
	cd tb && verilator --cc --exe --build --timing --assert --coverage -CFLAGS -DVTOP_HEADER='\"Vtb_conv1_regress.h\"' -CFLAGS -DVTOP=Vtb_conv1_regress $(VFLAGS) --top-module tb_conv1_regress --Mdir obj_rg $(addprefix ../,$(ACC)) sva/conv1_sva.sv tb_conv1_regress.sv sim_main.cpp
	cd tb && COV_FILE=../reports/regress_cov.dat ./obj_rg/Vtb_conv1_regress | tee ../reports/regress_stdout.log
	cd tb && verilator_coverage --annotate ../reports/annotated_cov --annotate-min 1 ../reports/regress_cov.dat | tee ../reports/coverage_summary.txt

equiv:
	cd tb && verilator --binary --timing --assert $(VFLAGS) --top-module tb_equiv_v1_v2 --Mdir obj_eq $(addprefix ../,$(CORE)) $(REF) tb_equiv_v1_v2.sv
	cd tb && ./obj_eq/Vtb_equiv_v1_v2

de2:
	cd tb && verilator --cc --exe --build --timing --assert --coverage -CFLAGS -DVTOP_HEADER='\"Vtb_de2_demo.h\"' -CFLAGS -DVTOP=Vtb_de2_demo $(VFLAGS) --top-module tb_de2_demo --Mdir obj_de2 $(addprefix ../,$(DE2)) sva/conv1_sva.sv sva/de2_sva_bind.sv tb_de2_demo.sv sim_main.cpp
	cd tb && COV_FILE=../reports/de2_cov.dat ./obj_de2/Vtb_de2_demo

yosys:
	cd syn && python3 yosys/make_yosys_src.py && yosys -q -s yosys/synth_conv1.ys -l reports/yosys_synth.log && cat reports/yosys_stat.txt

gate: yosys
	cd tb && verilator --binary --timing --assert $(VFLAGS) -Wno-UNOPTFLAT -Wno-CASEINCOMPLETE -Wno-LATCH --top-module tb_gate_equiv --Mdir obj_ge $(addprefix ../,$(CORE)) ../syn/netlist/conv1d_engine_gates.v tb_gate_equiv.sv
	cd tb && ./obj_ge/Vtb_gate_equiv

mutation:
	scripts/mutation_check.sh

wave:
	cd tb && verilator --binary --timing --trace $(VFLAGS) --top-module tb_wave --Mdir obj_wave $(addprefix ../,$(ACC)) tb_wave.sv
	cd tb && ./obj_wave/Vtb_wave
	@ls -l reports/conv1_v2_wave.vcd 2>/dev/null || ls -l ../reports/conv1_v2_wave.vcd

demo:
	cd tb && verilator --binary --timing $(VFLAGS) --top-module tb_de2_show --Mdir obj_show $(addprefix ../,$(DE2)) tb_de2_show.sv
	cd tb && ./obj_show/Vtb_de2_show | tee ../reports/de2_demo_points.txt
