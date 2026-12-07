// mac_pe.sv - single multiply-accumulate processing element (resource shared
// by all 35,000 products of Conv1). clear loads the bias, en adds x*w.
`timescale 1ns/1ps

module mac_pe #(
    parameter X_WIDTH   = 8,
    parameter W_WIDTH   = 8,
    parameter ACC_WIDTH = 32
)(
    input  logic                        clk,
    input  logic                        rst_n,
    input  logic                        clear,   // acc <= bias_i
    input  logic                        en,      // acc <= acc + x_i*w_i
    input  logic signed [X_WIDTH-1:0]   x_i,
    input  logic signed [W_WIDTH-1:0]   w_i,
    input  logic signed [ACC_WIDTH-1:0] bias_i,
    output logic signed [ACC_WIDTH-1:0] acc_o
);
    // Product fits in X_WIDTH+W_WIDTH bits; sign-extend for accumulation.
    wire signed [X_WIDTH+W_WIDTH-1:0] product = x_i * w_i;
    wire signed [ACC_WIDTH-1:0] product_ext =
        {{(ACC_WIDTH-(X_WIDTH+W_WIDTH)){product[X_WIDTH+W_WIDTH-1]}}, product};

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)      acc_o <= 0;
        else if (clear)  acc_o <= bias_i;
        else if (en)     acc_o <= acc_o + product_ext;
        else             acc_o <= acc_o;
    end
endmodule
