# conv1_de2.sdc - timing constraints for the DE2 (Cyclone II EP2C35F672C6) build of the
# Conv1D accelerator.  Used by Quartus TimeQuest (quartus_sta).
#
# Clock: on-board 50 MHz oscillator, period 20 ns.
create_clock -name CLOCK_50 -period 20.000 [get_ports {CLOCK_50}]
derive_clock_uncertainty

# ---- I/O timing -------------------------------------------------------------
# Inputs (slide switches, KEY1): modelled as launched by a 50 MHz clock domain outside
# the FPGA with 3 ns of external (board / switch) delay at the maximum and 0.5 ns at
# the minimum; they enter two-flop synchronisers inside the design.
set_input_delay  -clock CLOCK_50 -max 3.0 [get_ports {SW[*] KEY[1]}]
set_input_delay  -clock CLOCK_50 -min 0.5 [get_ports {SW[*] KEY[1]}]

# Outputs (LEDG, 7-segment HEX): all driven directly from registers; 3 ns of
# external delay at the maximum, 0 ns at the minimum.
set_output_delay -clock CLOCK_50 -max 3.0 [get_ports {LEDG[*] HEX0[*] HEX1[*] HEX2[*] HEX3[*] HEX4[*] HEX5[*] HEX6[*] HEX7[*]}]
set_output_delay -clock CLOCK_50 -min 0.0 [get_ports {LEDG[*] HEX0[*] HEX1[*] HEX2[*] HEX3[*] HEX4[*] HEX5[*] HEX6[*] HEX7[*]}]

# ---- Justified exception (the only one) ------------------------------------------
# KEY[0] is the asynchronous push-button reset.  It only asserts the reset
# synchroniser asynchronously (recovery/removal on the internal synchronised reset
# rst_n ARE analysed); the pin itself has no timing relation to CLOCK_50.
set_false_path -from [get_ports {KEY[0]}]
