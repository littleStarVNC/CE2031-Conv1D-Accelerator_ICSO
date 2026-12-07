// tb_equiv_v1_v2.sv - cycle-by-cycle equivalence of the refactored engine (v2)
// against the frozen v1 engine that was demonstrated on the DE2 board.
// Both engines get identical stimulus and identical ROM contents; every output
// port is compared on every clock for 4 full windows (4 x 155,001 cycles).
`timescale 1ns/1ps
module tb_equiv_v1_v2;
    logic clk = 0, rst_n = 0, start = 0;
    always #10 clk = ~clk;

    // ---------- ROMs shared by content (separate instances per engine) ----------
    localparam IN_LEN = 1250;
    logic [1:0] slot = 0;

    // v1 side
    logic busy1, done1, we1; logic [15:0] ia1, wa1, ba1, ra1, oa1;
    logic signed [7:0] id1, wd1, sh1, od1; logic signed [31:0] bd1; logic [31:0] m01;
    // v2 side
    logic busy2, done2, we2; logic [15:0] ia2, wa2, ba2, ra2, oa2;
    logic signed [7:0] id2, wd2, sh2, od2; logic signed [31:0] bd2; logic [31:0] m02;

    sync_rom #(.WIDTH(8),.DEPTH(5000),.ADDR_WIDTH(13),.INIT_FILE("../mem/input/ecg_test.hex")) r_in1 (.clk(clk),.addr(slot*IN_LEN + ia1[12:0]),.q(id1));
    sync_rom #(.WIDTH(8),.DEPTH(56),.ADDR_WIDTH(6),.INIT_FILE("../mem/weights/conv1_weight.hex")) r_w1 (.clk(clk),.addr(wa1[5:0]),.q(wd1));
    sync_rom #(.WIDTH(32),.DEPTH(8),.ADDR_WIDTH(3),.INIT_FILE("../mem/bias/conv1_bias.hex")) r_b1 (.clk(clk),.addr(ba1[2:0]),.q(bd1));
    sync_rom #(.WIDTH(32),.DEPTH(8),.ADDR_WIDTH(3),.INIT_FILE("../mem/requant/conv1_m0.hex")) r_m1 (.clk(clk),.addr(ra1[2:0]),.q(m01));
    sync_rom #(.WIDTH(8),.DEPTH(8),.ADDR_WIDTH(3),.INIT_FILE("../mem/requant/conv1_shift.hex")) r_s1 (.clk(clk),.addr(ra1[2:0]),.q(sh1));
    sync_rom #(.WIDTH(8),.DEPTH(5000),.ADDR_WIDTH(13),.INIT_FILE("../mem/input/ecg_test.hex")) r_in2 (.clk(clk),.addr(slot*IN_LEN + ia2[12:0]),.q(id2));
    sync_rom #(.WIDTH(8),.DEPTH(56),.ADDR_WIDTH(6),.INIT_FILE("../mem/weights/conv1_weight.hex")) r_w2 (.clk(clk),.addr(wa2[5:0]),.q(wd2));
    sync_rom #(.WIDTH(32),.DEPTH(8),.ADDR_WIDTH(3),.INIT_FILE("../mem/bias/conv1_bias.hex")) r_b2 (.clk(clk),.addr(ba2[2:0]),.q(bd2));
    sync_rom #(.WIDTH(32),.DEPTH(8),.ADDR_WIDTH(3),.INIT_FILE("../mem/requant/conv1_m0.hex")) r_m2 (.clk(clk),.addr(ra2[2:0]),.q(m02));
    sync_rom #(.WIDTH(8),.DEPTH(8),.ADDR_WIDTH(3),.INIT_FILE("../mem/requant/conv1_shift.hex")) r_s2 (.clk(clk),.addr(ra2[2:0]),.q(sh2));

    v1_conv1d_engine #(.IN_CH(1),.OUT_CH(8),.KERNEL(7),.STRIDE(2),.PADDING(3),.IN_LEN(1250),.OUT_LEN(625),.ADDR_WIDTH(16),.APPLY_RELU(1)) ref_eng (
        .clk(clk),.rst_n(rst_n),.start(start),.busy(busy1),.done(done1),
        .in_addr(ia1),.in_data(id1),.w_addr(wa1),.w_data(wd1),.bias_addr(ba1),.bias_data(bd1),
        .requant_addr(ra1),.m0_data(m01),.shift_data(sh1),.out_addr(oa1),.out_data(od1),.out_we(we1));
    conv1d_engine #(.IN_CH(1),.OUT_CH(8),.KERNEL(7),.STRIDE(2),.PADDING(3),.IN_LEN(1250),.OUT_LEN(625),.ADDR_WIDTH(16),.APPLY_RELU(1)) dut_eng (
        .clk(clk),.rst_n(rst_n),.start(start),.busy(busy2),.done(done2),
        .in_addr(ia2),.in_data(id2),.w_addr(wa2),.w_data(wd2),.bias_addr(ba2),.bias_data(bd2),
        .requant_addr(ra2),.m0_data(m02),.shift_data(sh2),.out_addr(oa2),.out_data(od2),.out_we(we2));

    // ---------- comparison ----------
    longint cycles = 0, mismatches = 0, writes = 0, run_cycles = 0;
    integer fd;
    wire [15+16*5+8+8+2:0] v1_bus = {busy1,done1,we1,ia1,wa1,ba1,ra1,oa1,od1};
    wire [15+16*5+8+8+2:0] v2_bus = {busy2,done2,we2,ia2,wa2,ba2,ra2,oa2,od2};
    always @(posedge clk) if (rst_n) begin
        cycles <= cycles + 1;
        if (we2) writes <= writes + 1;
        if (v1_bus !== v2_bus) begin
            mismatches <= mismatches + 1;
            if (mismatches < 5) $display("MISMATCH t=%0t v1=%h v2=%h", $time, v1_bus, v2_bus);
        end
    end

    task automatic run_window(input [1:0] s);
        begin
            slot = s;
            @(posedge clk); start <= 1; @(posedge clk); start <= 0;
            run_cycles = cycles;
            wait (done2 === 1'b1); @(posedge clk);
            $fdisplay(fd, "slot %0d: v2 done after %0d cycles (v1 done=%0b at same time)", s, cycles - run_cycles, done1);
            repeat (3) @(posedge clk);
        end
    endtask

    initial begin
        fd = $fopen("../reports/equiv_v1_v2.log", "w");
        repeat (4) @(posedge clk); rst_n <= 1; repeat (2) @(posedge clk);
        for (int s = 0; s < 4; s++) run_window(s[1:0]);
        $fdisplay(fd, "compared cycles=%0d, output writes=%0d, mismatches=%0d", cycles, writes, mismatches);
        if (mismatches == 0 && writes == 20000)
            $fdisplay(fd, "PASS: v2 engine is cycle-for-cycle identical to v1 on all ports");
        else $fdisplay(fd, "FAIL");
        $fclose(fd);
        if (mismatches != 0 || writes != 20000) $fatal(1, "equivalence FAILED");
        $display("PASS equivalence: %0d cycles, %0d writes, 0 mismatches", cycles, writes);
        $finish;
    end
endmodule
