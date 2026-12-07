//      // verilator_coverage annotation
        // requant_unit.sv - integer requantization, two-stage pipeline.
        //   y = clip((acc * M0 + 2^(s-1)) >> s, -127, 127)
        // Stage 1 registers the wide product (cuts the critical path),
        // stage 2 rounds, shifts and clips. valid_o follows valid_i by 2 cycles.
        `timescale 1ns/1ps
        
        module requant_unit #(
            parameter ACC_WIDTH   = 32,
            parameter M0_WIDTH    = 32,
            parameter SHIFT_WIDTH = 8,
            parameter OUT_WIDTH   = 8
        )(
 17028283     input  logic                          clk,
 000003     input  logic                          rst_n,
 541934     input  logic                          valid_i,
 063038     input  logic signed [ACC_WIDTH-1:0]   acc_i,
 000107     input  logic        [M0_WIDTH-1:0]    m0_i,
%000000     input  logic signed [SHIFT_WIDTH-1:0] shift_i,
 541934     output logic                          valid_o,
%000000     output logic signed [OUT_WIDTH-1:0]   result_o
        );
            localparam WIDE_WIDTH = ACC_WIDTH + M0_WIDTH + 4;
        
 063038     wire signed [WIDE_WIDTH-1:0] acc_ext =
                {{(WIDE_WIDTH-ACC_WIDTH){acc_i[ACC_WIDTH-1]}}, acc_i};
 000107     wire signed [WIDE_WIDTH-1:0] m0_ext  =
                {{(WIDE_WIDTH-M0_WIDTH){1'b0}}, m0_i};
        
            // ---- stage 1: multiply and register ----
 067699     wire signed [WIDE_WIDTH-1:0] product_comb = acc_ext * m0_ext;
        
 541934     logic                          valid_stage1;
 067699     logic signed [WIDE_WIDTH-1:0]  product_reg;
%000000     logic signed [SHIFT_WIDTH-1:0] shift_reg;
        
 8514143     always_ff @(posedge clk or negedge rst_n) begin
 000009         if (!rst_n) begin
 000009             valid_stage1 <= 1'b0;
 000009             product_reg  <= 0;
 000009             shift_reg    <= 0;
 8514134         end else begin
 8514134             valid_stage1 <= valid_i;
 8514134             product_reg  <= product_comb;
 8514134             shift_reg    <= shift_i;
                end
            end
        
            // ---- stage 2: round, shift, clip (reads registered values only) ----
 000003     wire shift_is_pos = (shift_reg > 0);
%000000     wire [SHIFT_WIDTH-1:0] shift_pos_mag = shift_reg[SHIFT_WIDTH-1:0];
 000003     wire [SHIFT_WIDTH-1:0] shift_neg_mag = (-shift_reg);
        
%000000     wire signed [WIDE_WIDTH-1:0] rounding =
                shift_is_pos ? ({{(WIDE_WIDTH-1){1'b0}}, 1'b1} <<< (shift_pos_mag - 1'b1))
                             : {WIDE_WIDTH{1'b0}};
        
 067699     wire signed [WIDE_WIDTH-1:0] product_rounded = product_reg + rounding;
        
 007506     wire signed [WIDE_WIDTH-1:0] result_wide =
                shift_is_pos ? (product_rounded >>> shift_pos_mag)
                             : (product_reg <<< shift_neg_mag);
        
            localparam signed [WIDE_WIDTH-1:0] CLIP_MAX = 127;
            localparam signed [WIDE_WIDTH-1:0] CLIP_MIN = -127;
        
%000000     wire signed [WIDE_WIDTH-1:0] result_clipped =
                (result_wide > CLIP_MAX) ? CLIP_MAX :
                (result_wide < CLIP_MIN) ? CLIP_MIN : result_wide;
        
 8514143     always_ff @(posedge clk or negedge rst_n) begin
 000009         if (!rst_n) begin
 000009             valid_o  <= 1'b0;
 000009             result_o <= 0;
 8514134         end else begin
 8514134             valid_o  <= valid_stage1;
 8514134             result_o <= result_clipped[OUT_WIDTH-1:0];
                end
            end
        endmodule
        
