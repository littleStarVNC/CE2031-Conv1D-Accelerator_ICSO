`timescale 1ns/1ps
// tb_de2_show.sv - prints the DE2 outputs (HEX7..HEX0, LEDG) of the final v2 wrapper for the three demo points.
module tb_de2_show;
    logic CLOCK_50 = 0; always #10 CLOCK_50 = ~CLOCK_50;
    logic [1:0] KEY = 2'b11; logic [14:0] SW = 0;
    wire [1:0] LEDG; wire [6:0] HEX0, HEX1, HEX2, HEX3, HEX4, HEX5, HEX6, HEX7;
    de2_conv1_demo dut(.CLOCK_50(CLOCK_50), .KEY(KEY), .SW(SW), .LEDG(LEDG),
        .HEX0(HEX0), .HEX1(HEX1), .HEX2(HEX2), .HEX3(HEX3), .HEX4(HEX4), .HEX5(HEX5), .HEX6(HEX6), .HEX7(HEX7));
    task automatic run_point(input integer slot, input integer ch, input integer pos);
        integer n;
        begin
            SW[1:0] = slot; SW[4:2] = ch; SW[14:5] = pos;
            repeat (20) @(posedge CLOCK_50);
            KEY[1] = 0; repeat (700000) @(posedge CLOCK_50); KEY[1] = 1;   // hold KEY1 longer than the debounce time
            n = 0; while (LEDG[1] !== 1'b1 && n < 400000) begin @(posedge CLOCK_50); n++; end
            repeat (40) @(posedge CLOCK_50);
            $display("POINT slot=%0d ch=%0d pos=%0d LEDG=%b HEX7..0=%b %b %b %b %b %b %b %b", slot, ch, pos, LEDG,
                     HEX7, HEX6, HEX5, HEX4, HEX3, HEX2, HEX1, HEX0);
            repeat (20) @(posedge CLOCK_50);
        end
    endtask
    initial begin
        repeat (10) @(posedge CLOCK_50);
        KEY[0] = 0; repeat (10) @(posedge CLOCK_50); KEY[0] = 1; repeat (10) @(posedge CLOCK_50);
        run_point(0, 2, 295);
        run_point(1, 2, 207);
        run_point(0, 2, 0);
        $finish;
    end
endmodule
