// conv1d_engine.sv - parameterized INT8 1D convolution engine.
//
// One mac_pe is time-multiplexed over every (output channel, position, tap);
// the result goes through ReLU and requant_unit into the output memory.
//
// Structure (2-process FSM, enum state type from conv1_pkg):
//   process 1  always_comb : next-state + next-value logic (all defaults set,
//                            every case item and branch complete -> no latch)
//   process 2  always_ff   : registers (asynchronous active-low reset)
//
// Memory contract: input/weight/bias/M0/shift ROMs have one clock of
// registered read latency, hence the *_WAIT states.
//   input  : addr = ic*IN_LEN + pos
//   weight : addr = oc*IN_CH*KERNEL + ic*KERNEL + k
//   bias, M0, shift : addr = oc
//   output : addr = oc*OUT_LEN + t
`timescale 1ns/1ps

module conv1d_engine #(
    parameter IN_CH       = 1,
    parameter OUT_CH      = 8,
    parameter KERNEL      = 7,
    parameter STRIDE      = 2,
    parameter PADDING     = 3,
    parameter IN_LEN      = 1250,
    parameter OUT_LEN     = 625,   // passed in, not recomputed (single source of truth: golden model)
    parameter DATA_WIDTH  = 8,
    parameter ACC_WIDTH   = 32,
    parameter ADDR_WIDTH  = 16,
    parameter M0_WIDTH    = 32,
    parameter SHIFT_WIDTH = 8,
    parameter APPLY_RELU  = 1
)(
    input  logic clk,
    input  logic rst_n,
    input  logic start,
    output logic busy,
    output logic done,

    output logic [ADDR_WIDTH-1:0]         in_addr,
    input  logic signed [DATA_WIDTH-1:0]  in_data,
    output logic [ADDR_WIDTH-1:0]         w_addr,
    input  logic signed [DATA_WIDTH-1:0]  w_data,
    output logic [ADDR_WIDTH-1:0]         bias_addr,
    input  logic signed [ACC_WIDTH-1:0]   bias_data,
    output logic [ADDR_WIDTH-1:0]         requant_addr,
    input  logic [M0_WIDTH-1:0]           m0_data,
    input  logic signed [SHIFT_WIDTH-1:0] shift_data,
    output logic [ADDR_WIDTH-1:0]         out_addr,
    output logic signed [DATA_WIDTH-1:0]  out_data,
    output logic                          out_we
);
    // ---- package body inlined for Yosys ----

    // Engine FSM states (13). Binary order follows the execution order.
    typedef enum logic [3:0] {
        S_IDLE        = 4'd0,   // wait for start
        S_BIAS_WAIT   = 4'd1,   // bias ROM read latency
        S_INIT_OC     = 4'd2,   // load bias into the accumulator
        S_MAC_SET     = 4'd3,   // drive input/weight addresses for tap k
        S_MAC_WAIT    = 4'd4,   // input/weight ROM read latency
        S_MAC_DO      = 4'd5,   // feed x, w to the MAC (enable)
        S_REQ_SET     = 4'd6,   // drive M0/shift address
        S_REQ_MEM_WAIT= 4'd7,   // M0/shift ROM read latency
        S_REQ_DO      = 4'd8,   // feed ReLU(acc), M0, shift to requantizer
        S_REQ_WAIT    = 4'd9,   // wait for requantizer valid_o
        S_WRITE       = 4'd10,  // write INT8 result to output RAM
        S_NEXT        = 4'd11,  // advance position/channel counters
        S_DONE        = 4'd12   // raise done
    } state_t;

    // APB register map (byte addresses, word aligned)
    localparam logic [7:0] REG_CTRL     = 8'h00; // W: [0]=START (self-clearing), [2:1]=VECTOR; R: [2:1]
    localparam logic [7:0] REG_STATUS   = 8'h04; // R: [0]=BUSY, [1]=DONE (sticky, cleared by START)
    localparam logic [7:0] REG_OBS_ADDR = 8'h08; // RW: [2:0]=CHANNEL, [12:3]=POSITION
    localparam logic [7:0] REG_OBS_DATA = 8'h0C; // R: [7:0]=VALUE, [8]=VALID
    localparam logic [7:0] REG_INFO     = 8'h10; // R: {8'd OUT_CH, 16'd OUT_LEN} (constant)


    // ------------------------------------------------------------------
    // Datapath units
    // ------------------------------------------------------------------
    logic clear_pe, en_pe;
    logic signed [DATA_WIDTH-1:0] x_pe, w_pe;
    logic signed [ACC_WIDTH-1:0]  bias_pe;
    logic signed [ACC_WIDTH-1:0]  acc_pe;

    mac_pe #(.X_WIDTH(DATA_WIDTH), .W_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH)) u_mac_pe (
        .clk(clk), .rst_n(rst_n), .clear(clear_pe), .en(en_pe),
        .x_i(x_pe), .w_i(w_pe), .bias_i(bias_pe), .acc_o(acc_pe)
    );

    logic requant_valid_i;
    logic signed [ACC_WIDTH-1:0]   requant_acc_i;
    logic [M0_WIDTH-1:0]           requant_m0_i;
    logic signed [SHIFT_WIDTH-1:0] requant_shift_i;
    logic requant_valid_o;
    logic signed [DATA_WIDTH-1:0]  requant_result_o;

    requant_unit #(.ACC_WIDTH(ACC_WIDTH), .M0_WIDTH(M0_WIDTH),
                   .SHIFT_WIDTH(SHIFT_WIDTH), .OUT_WIDTH(DATA_WIDTH)) u_requant (
        .clk(clk), .rst_n(rst_n), .valid_i(requant_valid_i), .acc_i(requant_acc_i),
        .m0_i(requant_m0_i), .shift_i(requant_shift_i),
        .valid_o(requant_valid_o), .result_o(requant_result_o)
    );

    // ------------------------------------------------------------------
    // Registers and next-value signals
    // ------------------------------------------------------------------
    state_t state, state_n;

    logic [$clog2(OUT_CH+1)-1:0]  oc_cnt,  oc_cnt_n;
    logic [$clog2(OUT_LEN+1)-1:0] t_cnt,   t_cnt_n;
    logic [$clog2(IN_CH+1)-1:0]   ic_cnt,  ic_cnt_n;
    logic [$clog2(KERNEL+1)-1:0]  k_cnt,   k_cnt_n;

    logic busy_n, done_n, clear_pe_n, en_pe_n, requant_valid_i_n, out_we_n;
    logic [ADDR_WIDTH-1:0] in_addr_n, w_addr_n, bias_addr_n, requant_addr_n, out_addr_n;
    logic signed [DATA_WIDTH-1:0]  out_data_n, x_pe_n, w_pe_n;
    logic signed [ACC_WIDTH-1:0]   bias_pe_n, requant_acc_i_n;
    logic [M0_WIDTH-1:0]           requant_m0_i_n;
    logic signed [SHIFT_WIDTH-1:0] requant_shift_i_n;

    // Input coordinate before padding (signed) and zero-padding mux.
    wire signed [31:0] in_pos_signed =
        $signed({1'b0, t_cnt}) * STRIDE + $signed({1'b0, k_cnt}) - PADDING;
    wire in_pos_valid = (in_pos_signed >= 0) && (in_pos_signed < IN_LEN);
    wire signed [DATA_WIDTH-1:0] in_val_padded =
        in_pos_valid ? in_data : {DATA_WIDTH{1'b0}};

    // ------------------------------------------------------------------
    // Process 1: combinational next-state / next-value logic
    // ------------------------------------------------------------------
    always_comb begin
        // defaults: hold registers, drop one-cycle strobes
        state_n           = state;
        oc_cnt_n          = oc_cnt;
        t_cnt_n           = t_cnt;
        ic_cnt_n          = ic_cnt;
        k_cnt_n           = k_cnt;
        busy_n            = busy;
        done_n            = done;
        clear_pe_n        = 1'b0;
        en_pe_n           = 1'b0;
        requant_valid_i_n = 1'b0;
        out_we_n          = 1'b0;
        in_addr_n         = in_addr;
        w_addr_n          = w_addr;
        bias_addr_n       = bias_addr;
        requant_addr_n    = requant_addr;
        out_addr_n        = out_addr;
        out_data_n        = out_data;
        x_pe_n            = x_pe;
        w_pe_n            = w_pe;
        bias_pe_n         = bias_pe;
        requant_acc_i_n   = requant_acc_i;
        requant_m0_i_n    = requant_m0_i;
        requant_shift_i_n = requant_shift_i;

        case (state)
            S_IDLE: begin
                done_n = 1'b0;
                if (start) begin
                    busy_n      = 1'b1;
                    oc_cnt_n    = 0;
                    t_cnt_n     = 0;
                    bias_addr_n = 0;
                    state_n     = S_BIAS_WAIT;
                end
            end

            S_BIAS_WAIT: state_n = S_INIT_OC;

            S_INIT_OC: begin
                clear_pe_n = 1'b1;
                bias_pe_n  = bias_data;
                ic_cnt_n   = 0;
                k_cnt_n    = 0;
                state_n    = S_MAC_SET;
            end

            S_MAC_SET: begin
                if (in_pos_valid)
                    in_addr_n = ic_cnt * IN_LEN + in_pos_signed[ADDR_WIDTH-1:0];
                else
                    in_addr_n = 0;   // value unused: in_val_padded forces zero
                w_addr_n = oc_cnt * IN_CH * KERNEL + ic_cnt * KERNEL + k_cnt;
                state_n  = S_MAC_WAIT;
            end

            S_MAC_WAIT: state_n = S_MAC_DO;

            S_MAC_DO: begin
                x_pe_n  = in_val_padded;
                w_pe_n  = w_data;
                en_pe_n = 1'b1;
                if (k_cnt == KERNEL-1) begin
                    k_cnt_n = 0;
                    if (ic_cnt == IN_CH-1) begin
                        ic_cnt_n = 0;
                        state_n  = S_REQ_SET;
                    end else begin
                        ic_cnt_n = ic_cnt + 1'b1;
                        state_n  = S_MAC_SET;
                    end
                end else begin
                    k_cnt_n = k_cnt + 1'b1;
                    state_n = S_MAC_SET;
                end
            end

            S_REQ_SET: begin
                requant_addr_n = oc_cnt;
                state_n        = S_REQ_MEM_WAIT;
            end

            S_REQ_MEM_WAIT: state_n = S_REQ_DO;

            S_REQ_DO: begin
                // ReLU before requantization (matches the golden model)
                requant_acc_i_n   = (APPLY_RELU && acc_pe[ACC_WIDTH-1]) ? 0 : acc_pe;
                requant_m0_i_n    = m0_data;
                requant_shift_i_n = shift_data;
                requant_valid_i_n = 1'b1;
                state_n           = S_REQ_WAIT;
            end

            S_REQ_WAIT: begin
                if (requant_valid_o) state_n = S_WRITE;
            end

            S_WRITE: begin
                out_addr_n = oc_cnt * OUT_LEN + t_cnt;
                out_data_n = requant_result_o;
                out_we_n   = 1'b1;
                state_n    = S_NEXT;
            end

            S_NEXT: begin
                if (t_cnt == OUT_LEN-1) begin
                    t_cnt_n = 0;
                    if (oc_cnt == OUT_CH-1) begin
                        state_n = S_DONE;
                    end else begin
                        oc_cnt_n    = oc_cnt + 1'b1;
                        bias_addr_n = oc_cnt + 1'b1;
                        state_n     = S_BIAS_WAIT;
                    end
                end else begin
                    t_cnt_n     = t_cnt + 1'b1;
                    bias_addr_n = oc_cnt;
                    state_n     = S_BIAS_WAIT;
                end
            end

            S_DONE: begin
                busy_n  = 1'b0;
                done_n  = 1'b1;
                state_n = S_IDLE;
            end

            default: state_n = S_IDLE;
        endcase
    end

    // ------------------------------------------------------------------
    // Process 2: registers
    // ------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state           <= S_IDLE;
            busy            <= 1'b0;
            done            <= 1'b0;
            oc_cnt          <= 0;
            t_cnt           <= 0;
            ic_cnt          <= 0;
            k_cnt           <= 0;
            clear_pe        <= 1'b0;
            en_pe           <= 1'b0;
            requant_valid_i <= 1'b0;
            out_we          <= 1'b0;
            in_addr         <= 0;
            w_addr          <= 0;
            bias_addr       <= 0;
            requant_addr    <= 0;
            out_addr        <= 0;
            out_data        <= 0;
            x_pe            <= 0;
            w_pe            <= 0;
            bias_pe         <= 0;
            requant_acc_i   <= 0;
            requant_m0_i    <= 0;
            requant_shift_i <= 0;
        end else begin
            state           <= state_n;
            busy            <= busy_n;
            done            <= done_n;
            oc_cnt          <= oc_cnt_n;
            t_cnt           <= t_cnt_n;
            ic_cnt          <= ic_cnt_n;
            k_cnt           <= k_cnt_n;
            clear_pe        <= clear_pe_n;
            en_pe           <= en_pe_n;
            requant_valid_i <= requant_valid_i_n;
            out_we          <= out_we_n;
            in_addr         <= in_addr_n;
            w_addr          <= w_addr_n;
            bias_addr       <= bias_addr_n;
            requant_addr    <= requant_addr_n;
            out_addr        <= out_addr_n;
            out_data        <= out_data_n;
            x_pe            <= x_pe_n;
            w_pe            <= w_pe_n;
            bias_pe         <= bias_pe_n;
            requant_acc_i   <= requant_acc_i_n;
            requant_m0_i    <= requant_m0_i_n;
            requant_shift_i <= requant_shift_i_n;
        end
    end
endmodule
