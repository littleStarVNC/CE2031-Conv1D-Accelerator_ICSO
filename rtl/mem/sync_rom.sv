// sync_rom.sv - single-port synchronous ROM (one clock of read latency),
// initialised from a hex file; maps to M4K blocks on Cyclone II.
module sync_rom #(
    parameter WIDTH = 8,
    parameter DEPTH = 8,
    parameter ADDR_WIDTH = 3,
    parameter INIT_FILE = ""
)(
    input  logic                  clk,
    input  logic [ADDR_WIDTH-1:0] addr,
    output logic [WIDTH-1:0]      q
);
    (* ramstyle = "M4K" *) logic [WIDTH-1:0] mem [0:DEPTH-1];
    initial $readmemh(INIT_FILE, mem);
    always_ff @(posedge clk) q <= mem[addr];
endmodule
