//      // verilator_coverage annotation
        // output_ram.sv - feature-map buffer: 4 windows x 8 channels x 625 outputs,
        // synchronous write and synchronous read (read-during-write not used).
        module output_ram #(
            parameter DEPTH = 5000,
            parameter ADDR_WIDTH = 13
        )(
 17028283     input  logic                         clk,
 541934     input  logic                         we,
 000107     input  logic [ADDR_WIDTH-1:0]        write_addr,
%000000     input  logic signed [7:0]            write_data,
 000107     input  logic [ADDR_WIDTH-1:0]        read_addr,
%000000     output logic signed [7:0]            read_data
        );
            (* ramstyle = "M4K" *) logic [7:0] mem [0:DEPTH-1];
 8514142     always_ff @(posedge clk) begin
 270967         if (we) mem[write_addr] <= write_data;
 8514142         read_data <= mem[read_addr];
            end
        endmodule
        
