// tb_wave.sv - waveform generator for the final (v2) design: APB START on window 0, then 4200 cycles.
// Output: reports/conv1_v2_wave.vcd (open with GTKWave; see doc/guides_vi/LENH_CHAY_MINH_CHUNG.md).
`timescale 1ns/1ps
module tb_wave;
    import conv1_pkg::*;
    logic clk = 0; always #10 clk = ~clk;
    logic rst_n = 0, psel = 0, penable = 0, pwrite = 0;
    logic [7:0] paddr = 0; logic [31:0] pwdata = 0;
    wire [31:0] prdata; wire pready, pslverr, trace_we; wire [12:0] trace_addr; wire signed [7:0] trace_data;
    conv1_accelerator dut(.clk(clk), .rst_n(rst_n), .psel(psel), .penable(penable), .pwrite(pwrite), .paddr(paddr),
        .pwdata(pwdata), .prdata(prdata), .pready(pready), .pslverr(pslverr),
        .trace_we(trace_we), .trace_addr(trace_addr), .trace_data(trace_data));
    initial begin
        $dumpfile("../reports/conv1_v2_wave.vcd");
        $dumpvars(0, tb_wave);
        repeat (4) @(posedge clk); rst_n = 1; repeat (3) @(posedge clk);
        @(posedge clk); psel = 1; pwrite = 1; paddr = 8'h00; pwdata = 32'h1;   // CTRL: START, window 0
        @(posedge clk); penable = 1;
        @(posedge clk); psel = 0; penable = 0; pwrite = 0;
        repeat (4200) @(posedge clk);
        $display("wave written: reports/conv1_v2_wave.vcd  (output t=102 is written around 64030 ns)");
        $finish;
    end
endmodule
