// de2_conv1_demo.sv - DE2 wrapper. Same pins and board behaviour as v1.
//   KEY0 reset, KEY1 start (debounced), SW[1:0] window, SW[4:2] channel,
//   SW[14:5] output position, LEDG0 busy, LEDG1 done, HEX1:HEX0 value.
// v2: reset and inputs are synchronised, an APB master drives the accelerator,
// and every output is registered (clean I/O timing).
module de2_conv1_demo(
    input  logic        CLOCK_50,
    input  logic [1:0]  KEY,        // active low
    input  logic [14:0] SW,
    output logic [1:0]  LEDG,
    output logic [6:0]  HEX0, HEX1, HEX2, HEX3,
    output logic [6:0]  HEX4, HEX5, HEX6, HEX7
);
    // ---- reset: asynchronous assert, synchronous release ----
    logic [1:0] rst_sync;
    always_ff @(posedge CLOCK_50 or negedge KEY[0]) begin
        if (!KEY[0]) rst_sync <= 2'b00;
        else         rst_sync <= {rst_sync[0], 1'b1};
    end
    wire rst_n = rst_sync[1];

    // ---- input synchronisers (switches) ----
    logic [14:0] sw_s1, sw_s2;
    always_ff @(posedge CLOCK_50 or negedge rst_n) begin
        if (!rst_n) begin sw_s1 <= 0; sw_s2 <= 0; end
        else begin sw_s1 <= SW; sw_s2 <= sw_s1; end
    end

    // ---- KEY1 debounce: must stay low 2^19 clocks (~10.5 ms) ----
    logic [1:0]  key1_sync;
    logic [19:0] key1_low_count;
    logic        key1_armed;
    logic        start_pulse;
    logic        busy, done;

    always_ff @(posedge CLOCK_50 or negedge rst_n) begin
        if (!rst_n) begin
            key1_sync      <= 2'b11;
            key1_low_count <= 0;
            key1_armed     <= 1'b1;
            start_pulse    <= 1'b0;
        end else begin
            key1_sync   <= {key1_sync[0], KEY[1]};
            start_pulse <= 1'b0;
            if (key1_sync[1]) begin
                key1_low_count <= 0;
                key1_armed     <= 1'b1;
            end else if (!key1_low_count[19]) begin
                key1_low_count <= key1_low_count + 1'b1;
            end else if (key1_armed && !busy) begin
                start_pulse <= 1'b1;
                key1_armed  <= 1'b0;
            end
        end
    end

    // ---- APB master + accelerator ----
    logic        psel, penable, pwrite, pready, pslverr;
    logic [7:0]  paddr;
    logic [31:0] pwdata, prdata;
    logic signed [7:0] selected_value;
    logic        selected_valid;

    apb_master_ctrl u_master (
        .clk(CLOCK_50), .rst_n(rst_n),
        .start_req(start_pulse), .vector_sel(sw_s2[1:0]),
        .obs_ch(sw_s2[4:2]), .obs_pos(sw_s2[14:5]),
        .busy_o(busy), .done_o(done),
        .obs_value_o(selected_value), .obs_valid_o(selected_valid),
        .psel(psel), .penable(penable), .pwrite(pwrite), .paddr(paddr), .pwdata(pwdata),
        .prdata(prdata), .pready(pready), .pslverr(pslverr)
    );

    conv1_accelerator u_accelerator (
        .clk(CLOCK_50), .rst_n(rst_n),
        .psel(psel), .penable(penable), .pwrite(pwrite), .paddr(paddr), .pwdata(pwdata),
        .prdata(prdata), .pready(pready), .pslverr(pslverr),
        .trace_we(), .trace_addr(), .trace_data()
    );

    // ---- display ----
    function automatic logic [6:0] hex7(input logic [3:0] digit);
        case (digit)
            4'h0: hex7 = 7'b1000000;
            4'h1: hex7 = 7'b1111001;
            4'h2: hex7 = 7'b0100100;
            4'h3: hex7 = 7'b0110000;
            4'h4: hex7 = 7'b0011001;
            4'h5: hex7 = 7'b0010010;
            4'h6: hex7 = 7'b0000010;
            4'h7: hex7 = 7'b1111000;
            4'h8: hex7 = 7'b0000000;
            4'h9: hex7 = 7'b0010000;
            4'hA: hex7 = 7'b0001000;
            4'hB: hex7 = 7'b0000011;
            4'hC: hex7 = 7'b1000110;
            4'hD: hex7 = 7'b0100001;
            4'hE: hex7 = 7'b0000110;
            4'hF: hex7 = 7'b0001110;
            default: hex7 = 7'b1111111;
        endcase
    endfunction

    wire show_value = done && selected_valid;

    always_ff @(posedge CLOCK_50 or negedge rst_n) begin
        if (!rst_n) begin
            LEDG <= 2'b00;
            {HEX0, HEX1, HEX2, HEX3, HEX4, HEX5, HEX6, HEX7} <= {8{7'b1111111}};
        end else begin
            LEDG[0] <= busy;
            LEDG[1] <= done;
            // HEX1:HEX0 = signed INT8 (two's complement) in hex
            HEX0 <= show_value ? hex7(selected_value[3:0]) : 7'b1111111;
            HEX1 <= show_value ? hex7(selected_value[7:4]) : 7'b1111111;
            // HEX4:HEX2 = position, HEX5 = channel, HEX6 = window, HEX7 = minus sign
            HEX2 <= hex7(sw_s2[8:5]);
            HEX3 <= hex7(sw_s2[12:9]);
            HEX4 <= hex7({2'b00, sw_s2[14:13]});
            HEX5 <= hex7({1'b0, sw_s2[4:2]});
            HEX6 <= hex7({2'b00, sw_s2[1:0]});
            HEX7 <= (show_value && selected_value[7]) ? 7'b0111111 : 7'b1111111;
        end
    end
endmodule
