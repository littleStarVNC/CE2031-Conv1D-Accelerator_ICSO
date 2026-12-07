//      // verilator_coverage annotation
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
 17028283     input  logic clk,
 000003     input  logic rst_n,
 000110     input  logic start,
 000110     output logic busy,
 000108     output logic done,
        
 004336     output logic [ADDR_WIDTH-1:0]         in_addr,
 481771     input  logic signed [DATA_WIDTH-1:0]  in_data,
%000000     output logic [ADDR_WIDTH-1:0]         w_addr,
 811936     input  logic signed [DATA_WIDTH-1:0]  w_data,
%000000     output logic [ADDR_WIDTH-1:0]         bias_addr,
 000107     input  logic signed [ACC_WIDTH-1:0]   bias_data,
%000000     output logic [ADDR_WIDTH-1:0]         requant_addr,
 000107     input  logic [M0_WIDTH-1:0]           m0_data,
%000000     input  logic signed [SHIFT_WIDTH-1:0] shift_data,
 000541     output logic [ADDR_WIDTH-1:0]         out_addr,
%000000     output logic signed [DATA_WIDTH-1:0]  out_data,
 541934     output logic                          out_we
        );
            import conv1_pkg::*;
            // ------------------------------------------------------------------
            // Datapath units
            // ------------------------------------------------------------------
 541936     logic clear_pe, en_pe;
 482176     logic signed [DATA_WIDTH-1:0] x_pe, w_pe;
 000107     logic signed [ACC_WIDTH-1:0]  bias_pe;
 373350     logic signed [ACC_WIDTH-1:0]  acc_pe;
        
            mac_pe #(.X_WIDTH(DATA_WIDTH), .W_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH)) u_mac_pe (
                .clk(clk), .rst_n(rst_n), .clear(clear_pe), .en(en_pe),
                .x_i(x_pe), .w_i(w_pe), .bias_i(bias_pe), .acc_o(acc_pe)
            );
        
 541934     logic requant_valid_i;
 063038     logic signed [ACC_WIDTH-1:0]   requant_acc_i;
 000107     logic [M0_WIDTH-1:0]           requant_m0_i;
%000000     logic signed [SHIFT_WIDTH-1:0] requant_shift_i;
 541934     logic requant_valid_o;
%000000     logic signed [DATA_WIDTH-1:0]  requant_result_o;
        
            requant_unit #(.ACC_WIDTH(ACC_WIDTH), .M0_WIDTH(M0_WIDTH),
                           .SHIFT_WIDTH(SHIFT_WIDTH), .OUT_WIDTH(DATA_WIDTH)) u_requant (
                .clk(clk), .rst_n(rst_n), .valid_i(requant_valid_i), .acc_i(requant_acc_i),
                .m0_i(requant_m0_i), .shift_i(requant_shift_i),
                .valid_o(requant_valid_o), .result_o(requant_result_o)
            );
        
            // ------------------------------------------------------------------
            // Registers and next-value signals
            // ------------------------------------------------------------------
 541934     state_t state, state_n;
        
%000000     logic [$clog2(OUT_CH+1)-1:0]  oc_cnt,  oc_cnt_n;
 000866     logic [$clog2(OUT_LEN+1)-1:0] t_cnt,   t_cnt_n;
%000000     logic [$clog2(IN_CH+1)-1:0]   ic_cnt,  ic_cnt_n;
 541936     logic [$clog2(KERNEL+1)-1:0]  k_cnt,   k_cnt_n;
        
 000108     logic busy_n, done_n, clear_pe_n, en_pe_n, requant_valid_i_n, out_we_n;
 000541     logic [ADDR_WIDTH-1:0] in_addr_n, w_addr_n, bias_addr_n, requant_addr_n, out_addr_n;
 482176     logic signed [DATA_WIDTH-1:0]  out_data_n, x_pe_n, w_pe_n;
 063038     logic signed [ACC_WIDTH-1:0]   bias_pe_n, requant_acc_i_n;
 000107     logic [M0_WIDTH-1:0]           requant_m0_i_n;
%000000     logic signed [SHIFT_WIDTH-1:0] requant_shift_i_n;
        
            // Input coordinate before padding (signed) and zero-padding mux.
 002605     wire signed [31:0] in_pos_signed =
                $signed({1'b0, t_cnt}) * STRIDE + $signed({1'b0, k_cnt}) - PADDING;
 003470     wire in_pos_valid = (in_pos_signed >= 0) && (in_pos_signed < IN_LEN);
 482800     wire signed [DATA_WIDTH-1:0] in_val_padded =
                in_pos_valid ? in_data : {DATA_WIDTH{1'b0}};
        
            // ------------------------------------------------------------------
            // Process 1: combinational next-state / next-value logic
            // ------------------------------------------------------------------
 000001     always_comb begin
                // defaults: hold registers, drop one-cycle strobes
 000001         state_n           = state;
 000001         oc_cnt_n          = oc_cnt;
 000001         t_cnt_n           = t_cnt;
 000001         ic_cnt_n          = ic_cnt;
 000001         k_cnt_n           = k_cnt;
 000001         busy_n            = busy;
 000001         done_n            = done;
 000001         clear_pe_n        = 1'b0;
 000001         en_pe_n           = 1'b0;
 000001         requant_valid_i_n = 1'b0;
 000001         out_we_n          = 1'b0;
 000001         in_addr_n         = in_addr;
 000001         w_addr_n          = w_addr;
 000001         bias_addr_n       = bias_addr;
 000001         requant_addr_n    = requant_addr;
 000001         out_addr_n        = out_addr;
 000001         out_data_n        = out_data;
 000001         x_pe_n            = x_pe;
 000001         w_pe_n            = w_pe;
 000001         bias_pe_n         = bias_pe;
 000001         requant_acc_i_n   = requant_acc_i;
 000001         requant_m0_i_n    = requant_m0_i;
 000001         requant_shift_i_n = requant_shift_i;
        
 000001         case (state)
 504366             S_IDLE: begin
 504366                 done_n = 1'b0;
 000220                 if (start) begin
 000220                     busy_n      = 1'b1;
 000220                     oc_cnt_n    = 0;
 000220                     t_cnt_n     = 0;
 000220                     bias_addr_n = 0;
 000220                     state_n     = S_BIAS_WAIT;
                        end
                    end
        
 1085223             S_BIAS_WAIT: state_n = S_INIT_OC;
        
 1085222             S_INIT_OC: begin
 1085222                 clear_pe_n = 1'b1;
 1085222                 bias_pe_n  = bias_data;
 1085222                 ic_cnt_n   = 0;
 1085222                 k_cnt_n    = 0;
 1085222                 state_n    = S_MAC_SET;
                    end
        
 7596501             S_MAC_SET: begin
 010409                 if (in_pos_valid)
 7586092                     in_addr_n = ic_cnt * IN_LEN + in_pos_signed[ADDR_WIDTH-1:0];
                        else
 010409                     in_addr_n = 0;   // value unused: in_val_padded forces zero
 7596501                 w_addr_n = oc_cnt * IN_CH * KERNEL + ic_cnt * KERNEL + k_cnt;
 7596501                 state_n  = S_MAC_WAIT;
                    end
        
 7596449             S_MAC_WAIT: state_n = S_MAC_DO;
        
 7596501             S_MAC_DO: begin
 7596501                 x_pe_n  = in_val_padded;
 7596501                 w_pe_n  = w_data;
 7596501                 en_pe_n = 1'b1;
 1085222                 if (k_cnt == KERNEL-1) begin
 1085222                     k_cnt_n = 0;
%000000                     if (ic_cnt == IN_CH-1) begin
 1085222                         ic_cnt_n = 0;
 1085222                         state_n  = S_REQ_SET;
%000000                     end else begin
%000000                         ic_cnt_n = ic_cnt + 1'b1;
%000000                         state_n  = S_MAC_SET;
                            end
 6511279                 end else begin
 6511279                     k_cnt_n = k_cnt + 1'b1;
 6511279                     state_n = S_MAC_SET;
                        end
                    end
        
 1085223             S_REQ_SET: begin
 1085223                 requant_addr_n = oc_cnt;
 1085223                 state_n        = S_REQ_MEM_WAIT;
                    end
        
 1085220             S_REQ_MEM_WAIT: state_n = S_REQ_DO;
        
 1085217             S_REQ_DO: begin
                        // ReLU before requantization (matches the golden model)
 1085217                 requant_acc_i_n   = (APPLY_RELU && acc_pe[ACC_WIDTH-1]) ? 0 : acc_pe;
 1085217                 requant_m0_i_n    = m0_data;
 1085217                 requant_shift_i_n = shift_data;
 1085217                 requant_valid_i_n = 1'b1;
 1085217                 state_n           = S_REQ_WAIT;
                    end
        
 3255596             S_REQ_WAIT: begin
 1085164                 if (requant_valid_o) state_n = S_WRITE;
                    end
        
 1085165             S_WRITE: begin
 1085165                 out_addr_n = oc_cnt * OUT_LEN + t_cnt;
 1085165                 out_data_n = requant_result_o;
 1085165                 out_we_n   = 1'b1;
 1085165                 state_n    = S_NEXT;
                    end
        
 1085166             S_NEXT: begin
 001732                 if (t_cnt == OUT_LEN-1) begin
 001732                     t_cnt_n = 0;
 000216                     if (oc_cnt == OUT_CH-1) begin
 000216                         state_n = S_DONE;
 001516                     end else begin
 001516                         oc_cnt_n    = oc_cnt + 1'b1;
 001516                         bias_addr_n = oc_cnt + 1'b1;
 001516                         state_n     = S_BIAS_WAIT;
                            end
 1083434                 end else begin
 1083434                     t_cnt_n     = t_cnt + 1'b1;
 1083434                     bias_addr_n = oc_cnt;
 1083434                     state_n     = S_BIAS_WAIT;
                        end
                    end
        
 000216             S_DONE: begin
 000216                 busy_n  = 1'b0;
 000216                 done_n  = 1'b1;
 000216                 state_n = S_IDLE;
                    end
        
%000000             default: state_n = S_IDLE;
                endcase
            end
        
            // ------------------------------------------------------------------
            // Process 2: registers
            // ------------------------------------------------------------------
 8514143     always_ff @(posedge clk or negedge rst_n) begin
 000009         if (!rst_n) begin
 000009             state           <= S_IDLE;
 000009             busy            <= 1'b0;
 000009             done            <= 1'b0;
 000009             oc_cnt          <= 0;
 000009             t_cnt           <= 0;
 000009             ic_cnt          <= 0;
 000009             k_cnt           <= 0;
 000009             clear_pe        <= 1'b0;
 000009             en_pe           <= 1'b0;
 000009             requant_valid_i <= 1'b0;
 000009             out_we          <= 1'b0;
 000009             in_addr         <= 0;
 000009             w_addr          <= 0;
 000009             bias_addr       <= 0;
 000009             requant_addr    <= 0;
 000009             out_addr        <= 0;
 000009             out_data        <= 0;
 000009             x_pe            <= 0;
 000009             w_pe            <= 0;
 000009             bias_pe         <= 0;
 000009             requant_acc_i   <= 0;
 000009             requant_m0_i    <= 0;
 000009             requant_shift_i <= 0;
 8514134         end else begin
 8514134             state           <= state_n;
 8514134             busy            <= busy_n;
 8514134             done            <= done_n;
 8514134             oc_cnt          <= oc_cnt_n;
 8514134             t_cnt           <= t_cnt_n;
 8514134             ic_cnt          <= ic_cnt_n;
 8514134             k_cnt           <= k_cnt_n;
 8514134             clear_pe        <= clear_pe_n;
 8514134             en_pe           <= en_pe_n;
 8514134             requant_valid_i <= requant_valid_i_n;
 8514134             out_we          <= out_we_n;
 8514134             in_addr         <= in_addr_n;
 8514134             w_addr          <= w_addr_n;
 8514134             bias_addr       <= bias_addr_n;
 8514134             requant_addr    <= requant_addr_n;
 8514134             out_addr        <= out_addr_n;
 8514134             out_data        <= out_data_n;
 8514134             x_pe            <= x_pe_n;
 8514134             w_pe            <= w_pe_n;
 8514134             bias_pe         <= bias_pe_n;
 8514134             requant_acc_i   <= requant_acc_i_n;
 8514134             requant_m0_i    <= requant_m0_i_n;
 8514134             requant_shift_i <= requant_shift_i_n;
                end
            end
        endmodule
        
