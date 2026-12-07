// v1_conv1d_engine.v — Điều khiển 1 v1_mac_pe (time-multiplexed) chạy tuần tự qua
// toàn bộ 1 lớp Conv1D: với mỗi (output_channel, time_step), tích luỹ qua
// (input_channel, kernel_position), rồi requantize qua v1_requant_unit, ghi
// kết quả ra output memory.
//
// Memory contract in CE2031: input, weight, bias, M0 and shift ROMs have
// one clock of registered read latency. S_BIAS_WAIT, S_MAC_WAIT and
// S_REQ_MEM_WAIT allow the data to settle before capture. Output RAM has
// synchronous write and synchronous observation read.

// Input activation memory: addr = ic*IN_LEN + pos       (pos trong [0,IN_LEN-1])
// Weight memory:           addr = oc*IN_CH*KERNEL + ic*KERNEL + k
// Bias memory:              addr = oc
// Requant M0/shift memory:  addr = oc
// Output memory:            addr = oc*OUT_LEN + t

`timescale 1ns/1ps

module v1_conv1d_engine #(
    parameter IN_CH      = 1,
    parameter OUT_CH     = 8,
    parameter KERNEL     = 7,
    parameter STRIDE     = 2,
    parameter PADDING    = 3,
    parameter IN_LEN     = 1250,
    parameter OUT_LEN    = 625,   // PHẢI khớp conv1d_output_length() Python - truyền vào,
                                   // KHÔNG tự tính lại ở RTL để tránh 2 nơi tính công thức
                                   // 'same' rồi lệch nhau (bài học từ vụ AF-1)
    parameter DATA_WIDTH  = 8,
    parameter ACC_WIDTH   = 32,
    parameter ADDR_WIDTH  = 16,
    parameter M0_WIDTH    = 32,
    parameter SHIFT_WIDTH = 8,
    parameter APPLY_RELU  = 1   // 1: áp ReLU trước requantize (đúng mọi Conv
                                  // layer trong AF_CNN1D thật) - tham số hoá
                                  // để tái dùng module cho thiết kế khác sau
                                  // này nếu cần tắt ReLU.
)(
    input  wire clk,
    input  wire rst_n,
    input  wire start,
    output reg  busy,
    output reg  done,

    output reg  [ADDR_WIDTH-1:0]         in_addr,
    input  wire signed [DATA_WIDTH-1:0]  in_data,

    output reg  [ADDR_WIDTH-1:0]         w_addr,
    input  wire signed [DATA_WIDTH-1:0]  w_data,

    output reg  [ADDR_WIDTH-1:0]         bias_addr,
    input  wire signed [ACC_WIDTH-1:0]   bias_data,

    output reg  [ADDR_WIDTH-1:0]         requant_addr,
    input  wire [M0_WIDTH-1:0]           m0_data,
    input  wire signed [SHIFT_WIDTH-1:0] shift_data,

    output reg  [ADDR_WIDTH-1:0]         out_addr,
    output reg  signed [DATA_WIDTH-1:0]  out_data,
    output reg                           out_we
);

    // ---- v1_mac_pe instance ----
    reg clear_pe, en_pe;
    reg signed [DATA_WIDTH-1:0] x_pe, w_pe;
    reg signed [ACC_WIDTH-1:0] bias_pe;
    wire signed [ACC_WIDTH-1:0] acc_pe;

    v1_mac_pe #(
        .X_WIDTH(DATA_WIDTH), .W_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH)
    ) u_mac_pe (
        .clk(clk), .rst_n(rst_n),
        .clear(clear_pe), .en(en_pe),
        .x_i(x_pe), .w_i(w_pe), .bias_i(bias_pe),
        .acc_o(acc_pe)
    );

    // ---- v1_requant_unit instance ----
    reg requant_valid_i;
    reg signed [ACC_WIDTH-1:0] requant_acc_i;
    reg [M0_WIDTH-1:0] requant_m0_i;
    reg signed [SHIFT_WIDTH-1:0] requant_shift_i;
    wire requant_valid_o;
    wire signed [DATA_WIDTH-1:0] requant_result_o;

    v1_requant_unit #(
        .ACC_WIDTH(ACC_WIDTH), .M0_WIDTH(M0_WIDTH),
        .SHIFT_WIDTH(SHIFT_WIDTH), .OUT_WIDTH(DATA_WIDTH)
    ) u_requant (
        .clk(clk), .rst_n(rst_n),
        .valid_i(requant_valid_i), .acc_i(requant_acc_i),
        .m0_i(requant_m0_i), .shift_i(requant_shift_i),
        .valid_o(requant_valid_o), .result_o(requant_result_o)
    );

    // ---- FSM ----
    localparam S_IDLE     = 4'd0;
    localparam S_INIT_OC  = 4'd1;  // bias_addr da hop le (dat tu state truoc), doc bias_data, phat clear
    localparam S_MAC_SET  = 4'd2;  // dat dia chi in/weight cho (ic,k) hien tai
    localparam S_MAC_DO   = 4'd3;  // feed x_pe/w_pe vao v1_mac_pe, en=1
    localparam S_REQ_SET  = 4'd4;  // dat requant_addr=oc
    localparam S_REQ_DO   = 4'd5;  // doc m0/shift (da hop le), feed acc_pe vao v1_requant_unit
    localparam S_REQ_WAIT = 4'd6;  // cho valid_o cua v1_requant_unit (dang ky output, tre 1 cycle)
    localparam S_WRITE    = 4'd7;
    localparam S_NEXT     = 4'd8;
    localparam S_DONE     = 4'd9;
    localparam S_BIAS_WAIT = 4'd10;
    localparam S_MAC_WAIT  = 4'd11;
    localparam S_REQ_MEM_WAIT = 4'd12;

    reg [3:0] state;
    reg [$clog2(OUT_CH+1)-1:0]  oc_cnt;
    reg [$clog2(OUT_LEN+1)-1:0] t_cnt;
    reg [$clog2(IN_CH+1)-1:0]   ic_cnt;
    reg [$clog2(KERNEL+1)-1:0]  k_cnt;

    // Toa do input truoc padding - so hoc co dau, du rong de khong tran khi
    // t_cnt*STRIDE + k_cnt < PADDING (am).
    wire signed [31:0] in_pos_signed =
        $signed({1'b0, t_cnt}) * STRIDE + $signed({1'b0, k_cnt}) - PADDING;
    wire in_pos_valid = (in_pos_signed >= 0) && (in_pos_signed < IN_LEN);
    wire signed [DATA_WIDTH-1:0] in_val_padded =
        in_pos_valid ? in_data : {DATA_WIDTH{1'b0}};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            busy <= 1'b0;
            done <= 1'b0;
            oc_cnt <= 0; t_cnt <= 0; ic_cnt <= 0; k_cnt <= 0;
            clear_pe <= 1'b0; en_pe <= 1'b0;
            requant_valid_i <= 1'b0;
            out_we <= 1'b0;
            in_addr <= 0; w_addr <= 0; bias_addr <= 0; requant_addr <= 0; out_addr <= 0;
            out_data <= 0;
            x_pe <= 0; w_pe <= 0; bias_pe <= 0;
            requant_acc_i <= 0; requant_m0_i <= 0; requant_shift_i <= 0;
        end else begin
            out_we <= 1'b0;
            requant_valid_i <= 1'b0;
            en_pe <= 1'b0;
            clear_pe <= 1'b0;

            case (state)
                S_IDLE: begin
                    done <= 1'b0;
                    if (start) begin
                        busy <= 1'b1;
                        oc_cnt <= 0; t_cnt <= 0;
                        bias_addr <= 0;      // oc_cnt vua reset ve 0
                        state <= S_BIAS_WAIT;
                    end
                end

                S_BIAS_WAIT: begin
                    state <= S_INIT_OC; // registered bias ROM updates this edge
                end

                S_INIT_OC: begin
                    // bias_addr da duoc dat tu state truoc (S_IDLE/S_NEXT) nen
                    // bias_data tu ROM dong bo da hop le sau S_BIAS_WAIT.
                    clear_pe <= 1'b1;
                    bias_pe  <= bias_data;
                    ic_cnt <= 0; k_cnt <= 0;
                    state <= S_MAC_SET;
                end

                S_MAC_SET: begin
                    if (in_pos_valid)
                        in_addr <= ic_cnt * IN_LEN + in_pos_signed[ADDR_WIDTH-1:0];
                    else
                        in_addr <= {ADDR_WIDTH{1'b0}}; // gia tri nay khong quan trong,
                                                        // in_val_padded da ep 0 roi
                    w_addr <= oc_cnt * IN_CH * KERNEL + ic_cnt * KERNEL + k_cnt;
                    state <= S_MAC_WAIT;
                end

                S_MAC_WAIT: begin
                    state <= S_MAC_DO; // registered input/weight ROMs update this edge
                end

                S_MAC_DO: begin
                    // in_addr/w_addr da hop le tu S_MAC_SET (dat o cycle truoc,
                    // ROM dong bo) qua S_MAC_WAIT; du lieu da hop le.
                    x_pe <= in_val_padded;
                    w_pe <= w_data;
                    en_pe <= 1'b1;

                    if (k_cnt == KERNEL-1) begin
                        k_cnt <= 0;
                        if (ic_cnt == IN_CH-1) begin
                            ic_cnt <= 0;
                            state <= S_REQ_SET;
                        end else begin
                            ic_cnt <= ic_cnt + 1'b1;
                            state <= S_MAC_SET;
                        end
                    end else begin
                        k_cnt <= k_cnt + 1'b1;
                        state <= S_MAC_SET;
                    end
                end

                S_REQ_SET: begin
                    requant_addr <= oc_cnt;
                    state <= S_REQ_MEM_WAIT;
                end

                S_REQ_MEM_WAIT: begin
                    state <= S_REQ_DO; // registered M0/shift ROMs update this edge
                end

                S_REQ_DO: begin
                    // requant_addr da hop le tu S_REQ_SET, m0_data/shift_data
                    // tu ROM dong bo da san sang sau S_REQ_MEM_WAIT. acc_pe la gia tri
                    // MAC cuoi cung (da on dinh tu cycle truoc, khong doi vi
                    // en_pe=0 trong cac state nay).
                    //
                    // BUG DA SUA (phat hien qua simulation, khong phai doan):
                    // thieu ReLU truoc khi requantize - golden model Python
                    // (int8_conv1d_forward) ap ReLU (clamp am ve 0) TRUOC KHI
                    // goi apply_requant_multiplier, ban dau RTL nay bo sot,
                    // gay sai o moi vi tri accumulator am.
                    requant_acc_i   <= (APPLY_RELU && acc_pe[ACC_WIDTH-1]) ? {ACC_WIDTH{1'b0}} : acc_pe;
                    requant_m0_i    <= m0_data;
                    requant_shift_i <= shift_data;
                    requant_valid_i <= 1'b1;
                    state <= S_REQ_WAIT;
                end

                S_REQ_WAIT: begin
                    // v1_requant_unit co 1 cycle do tre dang ky (xem v1_requant_unit.v):
                    // valid_i=1 tai cycle nay -> valid_o=1 o cycle SAU. Cho dung
                    // 1 cycle roi doc ket qua, KHONG doan so cycle.
                    if (requant_valid_o) begin
                        state <= S_WRITE;
                    end
                end

                S_WRITE: begin
                    out_addr <= oc_cnt * OUT_LEN + t_cnt;
                    out_data <= requant_result_o;
                    out_we <= 1'b1;
                    state <= S_NEXT;
                end

                S_NEXT: begin
                    if (t_cnt == OUT_LEN-1) begin
                        t_cnt <= 0;
                        if (oc_cnt == OUT_CH-1) begin
                            state <= S_DONE;
                        end else begin
                            oc_cnt <= oc_cnt + 1'b1;
                            bias_addr <= oc_cnt + 1'b1;
                            state <= S_BIAS_WAIT;
                        end
                    end else begin
                        t_cnt <= t_cnt + 1'b1;
                        bias_addr <= oc_cnt; // cung oc, chi doi t
                        state <= S_BIAS_WAIT;
                    end
                end

                S_DONE: begin
                    busy <= 1'b0;
                    done <= 1'b1;
                    state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

        // synthesis translate_off
    // SVA (immediate - Icarus 12.0 khong ho tro "assert property")
    always_ff @(posedge clk) begin
        if (rst_n) begin
            assert (!(busy && done))
                else $error("v1_conv1d_engine: busy va done cung true 1 cycle");
            assert (oc_cnt < OUT_CH)
                else $error("v1_conv1d_engine: oc_cnt=%0d vuot OUT_CH=%0d", oc_cnt, OUT_CH);
            assert (t_cnt < OUT_LEN)
                else $error("v1_conv1d_engine: t_cnt=%0d vuot OUT_LEN=%0d", t_cnt, OUT_LEN);
            assert (ic_cnt < IN_CH)
                else $error("v1_conv1d_engine: ic_cnt=%0d vuot IN_CH=%0d", ic_cnt, IN_CH);
            assert (k_cnt < KERNEL)
                else $error("v1_conv1d_engine: k_cnt=%0d vuot KERNEL=%0d", k_cnt, KERNEL);
        end
    end

    // "busy len dung cycle sau start" la quan he 2-cycle, can 1 thanh ghi
    // delay rieng de kiem (khong lam duoc bang immediate assertion 1-cycle)
    logic was_idle_and_start;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            was_idle_and_start <= 1'b0;
        end else begin
            was_idle_and_start <= (state == S_IDLE) && start;
            if (was_idle_and_start) begin
                assert (busy)
                    else $error("v1_conv1d_engine: busy khong len ngay sau start");
            end
        end
    end
    // synthesis translate_on

endmodule