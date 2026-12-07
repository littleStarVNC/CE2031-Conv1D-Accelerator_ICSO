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
    input  logic                          clk,
    input  logic                          rst_n,
    input  logic                          valid_i,
    input  logic signed [ACC_WIDTH-1:0]   acc_i,
    input  logic        [M0_WIDTH-1:0]    m0_i,
    input  logic signed [SHIFT_WIDTH-1:0] shift_i,
    output logic                          valid_o,
    output logic signed [OUT_WIDTH-1:0]   result_o
);
    localparam WIDE_WIDTH = ACC_WIDTH + M0_WIDTH + 4;

    wire signed [WIDE_WIDTH-1:0] acc_ext =
        {{(WIDE_WIDTH-ACC_WIDTH){acc_i[ACC_WIDTH-1]}}, acc_i};
    wire signed [WIDE_WIDTH-1:0] m0_ext  =
        {{(WIDE_WIDTH-M0_WIDTH){1'b0}}, m0_i};

    // ---- stage 1: multiply and register ----
    wire signed [WIDE_WIDTH-1:0] product_comb = acc_ext * m0_ext;

    logic                          valid_stage1;
    logic signed [WIDE_WIDTH-1:0]  product_reg;
    logic signed [SHIFT_WIDTH-1:0] shift_reg;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_stage1 <= 1'b0;
            product_reg  <= 0;
            shift_reg    <= 0;
        end else begin
            valid_stage1 <= valid_i;
            product_reg  <= product_comb;
            shift_reg    <= shift_i;
        end
    end

    // ---- stage 2: round, shift, clip (reads registered values only) ----
    wire shift_is_pos = (shift_reg > 0);
    wire [SHIFT_WIDTH-1:0] shift_pos_mag = shift_reg[SHIFT_WIDTH-1:0];
    wire [SHIFT_WIDTH-1:0] shift_neg_mag = (-shift_reg);

    wire signed [WIDE_WIDTH-1:0] rounding =
        shift_is_pos ? ({{(WIDE_WIDTH-1){1'b0}}, 1'b1} <<< (shift_pos_mag - 1'b1))
                     : {WIDE_WIDTH{1'b0}};

    wire signed [WIDE_WIDTH-1:0] product_rounded = product_reg + rounding;

    wire signed [WIDE_WIDTH-1:0] result_wide =
        shift_is_pos ? (product_rounded >>> shift_pos_mag)
                     : (product_reg <<< shift_neg_mag);

    localparam signed [WIDE_WIDTH-1:0] CLIP_MAX = 127;
    localparam signed [WIDE_WIDTH-1:0] CLIP_MIN = -127;

    wire signed [WIDE_WIDTH-1:0] result_clipped =
        (result_wide > CLIP_MAX) ? CLIP_MAX :
        (result_wide < CLIP_MIN) ? CLIP_MIN : result_wide;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_o  <= 1'b0;
            result_o <= 0;
        end else begin
            valid_o  <= valid_stage1;
            result_o <= result_clipped[OUT_WIDTH-1:0];
        end
    end
endmodule
