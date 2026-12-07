// separate file: bound only in the DE2 wrapper simulation (needs de2_conv1_demo in the design)
bind de2_conv1_demo de2_top_sva u_sva (
    .clk(CLOCK_50), .rst_n(rst_n), .start_pulse(start_pulse), .busy(busy), .done(done), .LEDG(LEDG));
