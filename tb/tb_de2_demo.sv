// tb_de2_demo.sv - self-checking test of the DE2 wrapper (v2): reset, debounce,
// start, busy/done LEDs, HEX display decoding for all windows, blank for
// out-of-range positions, no restart while KEY1 is held, reset during a run.
`timescale 1ns/1ps
module tb_de2_demo;
    logic CLOCK_50 = 0;
    always #10 CLOCK_50 = ~CLOCK_50;
    logic [1:0]  KEY = 2'b11;
    logic [14:0] SW  = 0;
    wire  [1:0]  LEDG;
    wire  [6:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5, HEX6, HEX7;
    logic [7:0] expected [0:19999];
    integer fd, errors = 0, checks = 0, run_count = 0;

    de2_conv1_demo dut(.CLOCK_50(CLOCK_50), .KEY(KEY), .SW(SW), .LEDG(LEDG),
        .HEX0(HEX0), .HEX1(HEX1), .HEX2(HEX2), .HEX3(HEX3),
        .HEX4(HEX4), .HEX5(HEX5), .HEX6(HEX6), .HEX7(HEX7));

    // count rising edges of busy = number of runs started
    logic busy_q = 0;
    always @(posedge CLOCK_50) begin busy_q <= LEDG[0]; if (LEDG[0] && !busy_q) run_count <= run_count + 1; end

    function automatic [4:0] dec(input [6:0] h);   // 5'h1F = blank / unknown
        case (h)
            7'b1000000: dec = 0;  7'b1111001: dec = 1;  7'b0100100: dec = 2;  7'b0110000: dec = 3;
            7'b0011001: dec = 4;  7'b0010010: dec = 5;  7'b0000010: dec = 6;  7'b1111000: dec = 7;
            7'b0000000: dec = 8;  7'b0010000: dec = 9;  7'b0001000: dec = 10; 7'b0000011: dec = 11;
            7'b1000110: dec = 12; 7'b0100001: dec = 13; 7'b0000110: dec = 14; 7'b0001110: dec = 15;
            default:    dec = 5'h1F;
        endcase
    endfunction

    task automatic check(input bit cond, input string msg);
        begin
            checks++;
            if (!cond) begin errors++; $fdisplay(fd, "FAIL: %s (t=%0t)", msg, $time); end
        end
    endtask

    task automatic press_key1(input integer cycles);
        begin KEY[1] = 0; repeat (cycles) @(posedge CLOCK_50); KEY[1] = 1; repeat (4) @(posedge CLOCK_50); end
    endtask

    task automatic wait_done;
        integer n;
        begin
            n = 0;
            while (LEDG[1] !== 1'b1 && n < 600000) begin @(posedge CLOCK_50); n++; end
            if (n >= 600000) begin errors++; $fdisplay(fd, "FAIL: timeout waiting for done"); end
            repeat (30) @(posedge CLOCK_50);
        end
    endtask

    // read one point and compare against the golden file
    task automatic read_point(input integer slot, input integer ch, input integer pos);
        integer addr; logic [4:0] hi, lo, d4, d3, d2;
        begin
            SW[1:0] = slot; SW[4:2] = ch; SW[14:5] = pos;
            repeat (40) @(posedge CLOCK_50); #1;
            hi = dec(HEX1); lo = dec(HEX0);
            check(HEX7 === 7'b1111111, "HEX7 (minus) must stay off: ReLU outputs are non-negative");
            if (pos < 625) begin
                addr = slot*5000 + ch*625 + pos;
                check({hi[3:0], lo[3:0]} === expected[addr] && hi != 5'h1F && lo != 5'h1F,
                      $sformatf("slot=%0d ch=%0d pos=%0d got=%0h%0h exp=%02h", slot, ch, pos, hi, lo, expected[addr]));
            end else begin
                check(hi == 5'h1F && lo == 5'h1F, $sformatf("pos=%0d must blank the value display", pos));
            end
            check(dec(HEX5) == ch, "HEX5 shows channel");
            check(dec(HEX6) == slot, "HEX6 shows window");
            d4 = dec(HEX4); d3 = dec(HEX3); d2 = dec(HEX2);
            check({d4[1:0], d3[3:0], d2[3:0]} === pos[9:0], "HEX4:HEX2 show position");
        end
    endtask

    integer ch, k, s;
    integer positions [0:10];
    initial begin
        fd = $fopen("../reports/de2_wrapper.log", "w");
        $readmemh("../golden/expected_conv1.hex", expected);
        positions[0]=0; positions[1]=1; positions[2]=2; positions[3]=311; positions[4]=312; positions[5]=622;
        positions[6]=623; positions[7]=624; positions[8]=625; positions[9]=700; positions[10]=1023;

        // ---- reset ----
        KEY[0] = 0; repeat (6) @(posedge CLOCK_50); KEY[0] = 1; repeat (10) @(posedge CLOCK_50);
        check(LEDG === 2'b00, "LEDs off after reset");
        check(dec(HEX0) == 5'h1F && dec(HEX1) == 5'h1F, "value display blank before first run");

        // ---- contact bounce (1 ms low) must not start a run ----
        press_key1(50000);
        repeat (2000) @(posedge CLOCK_50);
        check(run_count == 0 && LEDG === 2'b00, "short press (bounce) must be ignored");

        // ---- window 2: full run, then read every channel at 11 positions ----
        SW[1:0] = 2;
        press_key1((1<<19) + 100);
        wait (LEDG[0] === 1'b1);
        check(LEDG[1] === 1'b0, "done must be off while busy");
        wait_done();
        check(LEDG[0] === 1'b0 && LEDG[1] === 1'b1, "busy off and done on at completion");
        check(run_count == 1, "exactly one run started");
        for (ch = 0; ch < 8; ch++) for (k = 0; k < 11; k++) read_point(2, ch, positions[k]);

        // ---- KEY1 held low 25 ms: only one additional run ----
        SW[1:0] = 0;
        KEY[1] = 0; repeat (1250000) @(posedge CLOCK_50); KEY[1] = 1; repeat (4) @(posedge CLOCK_50);
        wait_done();
        check(run_count == 2, "holding KEY1 must start only one run");
        for (ch = 0; ch < 8; ch += 3) for (k = 0; k < 11; k += 2) read_point(0, ch, positions[k]);

        // ---- remaining windows ----
        for (s = 1; s <= 3; s += 2) begin
            SW[1:0] = s;
            press_key1((1<<19) + 100);
            wait_done();
            for (ch = 0; ch < 8; ch += 2) for (k = 0; k < 11; k += 3) read_point(s, ch, positions[k]);
        end
        check(run_count == 4, "four runs in total");

        // ---- reset during a run ----
        SW[1:0] = 1;
        press_key1((1<<19) + 100);
        wait (LEDG[0] === 1'b1);
        repeat (1000) @(posedge CLOCK_50);
        KEY[0] = 0; repeat (4) @(posedge CLOCK_50); KEY[0] = 1; repeat (10) @(posedge CLOCK_50);
        check(LEDG === 2'b00, "reset during a run clears busy and done");
        press_key1((1<<19) + 100);
        wait_done();
        read_point(1, 5, 300);

        $fdisplay(fd, "checks=%0d errors=%0d runs=%0d", checks, errors, run_count);
        if (errors == 0) $fdisplay(fd, "PASS DE2 wrapper v2");
        $fclose(fd);
        if (errors != 0) $fatal(1, "DE2 wrapper test FAILED (%0d errors)", errors);
        $display("PASS DE2 wrapper v2: %0d checks, %0d runs, 0 errors", checks, run_count);
        $finish;
    end
    initial begin #400000000; $fatal(1, "global timeout"); end
endmodule
