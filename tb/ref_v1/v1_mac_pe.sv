// v1_mac_pe.sv — 1 Processing Element: MAC (multiply-accumulate) INT8 x INT8 ->
// INT32, dùng CHUNG (time-multiplexed) cho cả Conv1D và FC layer, đúng
// quyết định kiến trúc: throughput yêu cầu cực thấp (1 inference / 5 giây,
// 638K MAC/inference) nên KHÔNG cần dàn PE song song, 1 PE tuần tự dư sức
// đáp ứng real-time, đổi lại diện tích/công suất tối thiểu.
//
// Giao thức:
//   - clear=1 tại 1 cycle: nạp acc = bias_i (bắt đầu 1 phép tích luỹ mới -
//     ví dụ 1 output channel/timestep mới của Conv, hoặc 1 output feature
//     mới của FC).
//   - en=1 (và clear=0) tại 1 cycle: acc <= acc + x_i * w_i (1 MAC).
//   - Đọc acc_o bất kỳ lúc nào (combinational readout của thanh ghi hiện tại).
//
// KHÔNG tự áp ReLU/ requantize ở đây - đó là việc của FSM cấp trên gọi
// v1_requant_unit.sv riêng SAU KHI đã tích luỹ xong toàn bộ output channel/
// timestep đó (đúng thứ tự trong int8_conv1d_forward Python: accumulate hết
// -> +bias -> ReLU -> requantize).
//
// 2026-10 (CE2031): chuyen .v -> .sv (reg->logic, always->always_ff), them
// SVA. KHONG doi bat ky hanh vi/cong thuc nao so ban .v goc.

`timescale 1ns/1ps

module v1_mac_pe #(
    parameter X_WIDTH   = 8,   // INT8 input activation
    parameter W_WIDTH   = 8,   // INT8 weight
    parameter ACC_WIDTH = 32   // INT32 accumulator (khớp bias INT32 đã export)
)(
    input  logic                        clk,
    input  logic                        rst_n,
    input  logic                        clear,     // nạp acc = bias_i (bắt đầu tích luỹ mới)
    input  logic                        en,         // thực hiện 1 MAC (bỏ qua nếu clear=1 cùng cycle)
    input  logic signed [X_WIDTH-1:0]   x_i,
    input  logic signed [W_WIDTH-1:0]   w_i,
    input  logic signed [ACC_WIDTH-1:0] bias_i,
    output logic signed [ACC_WIDTH-1:0] acc_o
);

    // Tích x*w: X_WIDTH + W_WIDTH bit đủ chứa không tràn (8x8 -> tối đa 16 bit
    // giá trị, nhưng sign-extend về ACC_WIDTH để cộng dồn an toàn với acc
    // INT32 - Cin*K lớn nhất trong model này là 32*16=512 số hạng, mỗi số hạng
    // tối đa 127*127=16129 -> tổng tối đa ~8.26M, nằm gọn trong 32-bit signed).
    wire signed [X_WIDTH+W_WIDTH-1:0] product = x_i * w_i;
    wire signed [ACC_WIDTH-1:0] product_ext =
        {{(ACC_WIDTH-(X_WIDTH+W_WIDTH)){product[X_WIDTH+W_WIDTH-1]}}, product};

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            acc_o <= {ACC_WIDTH{1'b0}};
        end else if (clear) begin
            acc_o <= bias_i;
            // synthesis translate_off
            assert (!en)
                else $error("v1_mac_pe: clear va en cung duoc assert 1 cycle (vi pham giao dien)");
            // synthesis translate_on
        end else if (en) begin
            acc_o <= acc_o + product_ext;
        end
        // synthesis translate_off
        if (rst_n) begin
            assert (!$isunknown(acc_o))
                else $error("v1_mac_pe: acc_o la X/Z ngoai luc reset");
        end
        // synthesis translate_on
    end

endmodule