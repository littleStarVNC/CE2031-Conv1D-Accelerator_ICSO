//      // verilator_coverage annotation
        // conv1_accelerator.sv - Conv1 accelerator: APB3 slave + engine + on-chip
        // memories (5 ROMs, output RAM). Memory file paths are parameters so a
        // testbench can substitute other data sets.
        module conv1_accelerator #(
            parameter INPUT_HEX = "../mem/input/ecg_test.hex",
            parameter WEIGHT_HEX = "../mem/weights/conv1_weight.hex",
            parameter BIAS_HEX = "../mem/bias/conv1_bias.hex",
            parameter M0_HEX = "../mem/requant/conv1_m0.hex",
            parameter SHIFT_HEX = "../mem/requant/conv1_shift.hex"
        )(
 17028283     input  logic        clk,
 000003     input  logic        rst_n,
            // APB3 slave
 083062     input  logic        psel,
 179002     input  logic        penable,
 048016     input  logic        pwrite,
%000000     input  logic [7:0]  paddr,
 000002     input  logic [31:0] pwdata,
%000000     output logic [31:0] prdata,
 000001     output logic        pready,
 000006     output logic        pslverr,
            // debug trace of output writes (unused on the board, removed by synthesis)
 541934     output logic        trace_we,
 000107     output logic [12:0] trace_addr,
%000000     output logic signed [7:0] trace_data
        );
            localparam IN_LEN  = 1250;
            localparam OUT_LEN = 625;
            localparam OUT_CH  = 8;
        
            // ---- APB register file ----
 000108     logic start, busy, done;
 000027     logic [1:0] active_vector;
 000109     logic [2:0] obs_ch;
 000847     logic [9:0] obs_pos;
%000000     logic signed [7:0] obs_value;
 000005     logic obs_valid;
        
            conv1_apb_slave #(.OUT_CH(OUT_CH), .OUT_LEN(OUT_LEN)) u_apb (
                .pclk(clk), .presetn(rst_n),
                .psel(psel), .penable(penable), .pwrite(pwrite), .paddr(paddr), .pwdata(pwdata),
                .prdata(prdata), .pready(pready), .pslverr(pslverr),
                .start_o(start), .vector_o(active_vector), .busy_i(busy), .done_i(done),
                .obs_ch_o(obs_ch), .obs_pos_o(obs_pos),
                .obs_value_i(obs_value), .obs_valid_i(obs_valid)
            );
        
            // ---- engine and memories ----
 000541     logic [15:0] in_addr, w_addr, bias_addr, requant_addr, out_addr;
%000000     logic signed [7:0]  in_data, w_data, out_data;
%000000     logic signed [7:0]  shift_data;
 000107     logic signed [31:0] bias_data;
 000107     logic [31:0] m0_data;
 541934     logic out_we;
        
 000624     wire [12:0] input_rom_addr = active_vector * IN_LEN + in_addr[12:0];
        
            sync_rom #(.WIDTH(8),  .DEPTH(5000), .ADDR_WIDTH(13), .INIT_FILE(INPUT_HEX))  u_input_rom
                (.clk(clk), .addr(input_rom_addr), .q(in_data));
            sync_rom #(.WIDTH(8),  .DEPTH(56),   .ADDR_WIDTH(6),  .INIT_FILE(WEIGHT_HEX)) u_weight_rom
                (.clk(clk), .addr(w_addr[5:0]), .q(w_data));
            sync_rom #(.WIDTH(32), .DEPTH(8),    .ADDR_WIDTH(3),  .INIT_FILE(BIAS_HEX))   u_bias_rom
                (.clk(clk), .addr(bias_addr[2:0]), .q(bias_data));
            sync_rom #(.WIDTH(32), .DEPTH(8),    .ADDR_WIDTH(3),  .INIT_FILE(M0_HEX))     u_m0_rom
                (.clk(clk), .addr(requant_addr[2:0]), .q(m0_data));
            sync_rom #(.WIDTH(8),  .DEPTH(8),    .ADDR_WIDTH(3),  .INIT_FILE(SHIFT_HEX))  u_shift_rom
                (.clk(clk), .addr(requant_addr[2:0]), .q(shift_data));
        
            conv1d_engine #(
                .IN_CH(1), .OUT_CH(OUT_CH), .KERNEL(7), .STRIDE(2), .PADDING(3),
                .IN_LEN(IN_LEN), .OUT_LEN(OUT_LEN), .ADDR_WIDTH(16), .APPLY_RELU(1)
            ) u_engine (
                .clk(clk), .rst_n(rst_n), .start(start), .busy(busy), .done(done),
                .in_addr(in_addr), .in_data(in_data), .w_addr(w_addr), .w_data(w_data),
                .bias_addr(bias_addr), .bias_data(bias_data),
                .requant_addr(requant_addr), .m0_data(m0_data), .shift_data(shift_data),
                .out_addr(out_addr), .out_data(out_data), .out_we(out_we)
            );
        
            // ---- observation path (output RAM read) ----
 000003     wire pos_valid = (obs_pos < OUT_LEN);
 000107     wire [12:0] read_addr = pos_valid ? (obs_ch * OUT_LEN + obs_pos) : 13'd0;
            output_ram u_output_ram (
                .clk(clk), .we(out_we), .write_addr(out_addr[12:0]), .write_data(out_data),
                .read_addr(read_addr), .read_data(obs_value)
            );
 8514143     always_ff @(posedge clk or negedge rst_n) begin
 000009         if (!rst_n) obs_valid <= 1'b0;
 8514134         else        obs_valid <= pos_valid;
            end
        
            assign trace_we   = out_we;
            assign trace_addr = out_addr[12:0];
            assign trace_data = out_data;
        endmodule
        
