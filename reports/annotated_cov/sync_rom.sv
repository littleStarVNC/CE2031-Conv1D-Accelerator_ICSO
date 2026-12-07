//      // verilator_coverage annotation
        // sync_rom.sv - single-port synchronous ROM (one clock of read latency),
        // initialised from a hex file; maps to M4K blocks on Cyclone II.
        module sync_rom #(
            parameter WIDTH = 8,
            parameter DEPTH = 8,
            parameter ADDR_WIDTH = 3,
            parameter INIT_FILE = ""
        )(
 17028283     input  logic                  clk,
 000107     input  logic [ADDR_WIDTH-1:0] addr,
 000107     output logic [WIDTH-1:0]      q
        );
%000000     (* ramstyle = "M4K" *) logic [WIDTH-1:0] mem [0:DEPTH-1];
 000001     initial $readmemh(INIT_FILE, mem);
 8514142     always_ff @(posedge clk) q <= mem[addr];
        endmodule
        
