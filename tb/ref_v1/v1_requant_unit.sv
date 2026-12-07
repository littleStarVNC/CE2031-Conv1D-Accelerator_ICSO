// v1_requant_unit.sv — Fixed-point requantization: result = round(acc * M0 / 2^shift),
// clip về INT8 [-127,127].
//
// PHẢI khớp TUYỆT ĐỐI với apply_requant_multiplier() trong quant_utils.py.
//
// PIPELINE (2026-10-05, sửa timing): tách phép nhân acc*M0 (68x68-bit, là
// critical path đo được 47MHz < 50MHz target qua TimeQuest) ra 1 tầng
// thanh ghi riêng, KHONG doi bat ky cong thuc toan hoc nao - chi la retiming
// thuan tuy. valid_i -> valid_o gio tre 2 cycle thay vi 1 cycle. FSM trong
// v1_conv1d_engine.sv (S_REQ_WAIT) KHONG CAN SUA vi da la level-check, khong
// dem cung so cycle.
//
// 2026-10 (CE2031): chuyen .v -> .sv (reg->logic, always->always_ff), them
// SVA. KHONG doi bat ky hanh vi/cong thuc nao so ban .v pipeline da verify.

`timescale 1ns/1ps

module v1_requant_unit #(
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

    wire signed [WIDE_WIDTH-1:0] acc_ext = {{(WIDE_WIDTH-ACC_WIDTH){acc_i[ACC_WIDTH-1]}}, acc_i};
    wire signed [WIDE_WIDTH-1:0] m0_ext  = {{(WIDE_WIDTH-M0_WIDTH){1'b0}}, m0_i};

    // ---- To hop giai doan 1: chi phep nhan (phan nang nhat cua critical path) ----
    wire signed [WIDE_WIDTH-1:0] product_comb = acc_ext * m0_ext;

    // ---- Thanh ghi pipeline moi: cat critical path lam doi ----
    logic                          valid_stage1;
    logic signed [WIDE_WIDTH-1:0]  product_reg;
    logic signed [SHIFT_WIDTH-1:0] shift_reg;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_stage1 <= 1'b0;
            product_reg  <= {WIDE_WIDTH{1'b0}};
            shift_reg    <= {SHIFT_WIDTH{1'b0}};
        end else begin
            valid_stage1 <= valid_i;
            product_reg  <= product_comb;
            shift_reg    <= shift_i;
        end
    end

    // ---- To hop giai doan 2: round + shift + clip, doc tu product_reg DA
    // DANG KY o giai doan 1 - cong thuc GIU NGUYEN y het ban goc ----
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
            result_o <= {OUT_WIDTH{1'b0}};
        end else begin
            valid_o  <= valid_stage1;
            result_o <= result_clipped[OUT_WIDTH-1:0];

                       // synthesis translate_off
            assert ($signed(result_clipped[OUT_WIDTH-1:0]) >= -127 && $signed(result_clipped[OUT_WIDTH-1:0]) <= 127)
                else $error("v1_requant_unit: result ngoai khoang INT8 clip [-127,127], gia tri=%0d",
                            $signed(result_clipped[OUT_WIDTH-1:0]));
            // synthesis translate_on
        end
    end

    // synthesis translate_off
    // SVA (immediate, thay the "assert property ... |=> ##1 valid_o" vi
    // Icarus 12.0 khong ho tro concurrent assertion): tu dung 1 delay-line
    // 2-tang de kiem valid_o len dung 2 cycle sau valid_i.
    logic valid_i_d1, valid_i_d2;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_i_d1 <= 1'b0;
            valid_i_d2 <= 1'b0;
        end else begin
            valid_i_d1 <= valid_i;
            valid_i_d2 <= valid_i_d1;
            assert (valid_i_d2 == valid_o)
                else $error("v1_requant_unit: valid_o khong dung 2 cycle sau valid_i (mong doi=%0d, thuc te=%0d)",
                            valid_i_d2, valid_o);
        end
    end
    // synthesis translate_on

endmodule