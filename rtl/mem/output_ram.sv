// output_ram.sv - feature-map buffer: ONE window = 8 channels x 625 outputs (rewritten at every start),
// synchronous write and synchronous read (read-during-write not used).
module output_ram #(
    parameter DEPTH = 5000,
    parameter ADDR_WIDTH = 13
)(
    input  logic                         clk,
    input  logic                         we,
    input  logic [ADDR_WIDTH-1:0]        write_addr,
    input  logic signed [7:0]            write_data,
    input  logic [ADDR_WIDTH-1:0]        read_addr,
    output logic signed [7:0]            read_data
);
    (* ramstyle = "M4K" *) logic [7:0] mem [0:DEPTH-1];
    always_ff @(posedge clk) begin
        if (we) mem[write_addr] <= write_data;
        read_data <= mem[read_addr];
    end
endmodule
