// conv1_apb_slave.sv - AMBA APB3 slave register file of the Conv1 accelerator.
// Zero wait states (pready = 1). Register map: see conv1_pkg.
module conv1_apb_slave #(
    parameter OUT_CH  = 8,
    parameter OUT_LEN = 625
)(
    input  logic        pclk,
    input  logic        presetn,
    // APB3 slave port
    input  logic        psel,
    input  logic        penable,
    input  logic        pwrite,
    input  logic [7:0]  paddr,
    input  logic [31:0] pwdata,
    output logic [31:0] prdata,
    output logic        pready,
    output logic        pslverr,
    // engine control / status
    output logic        start_o,      // one-cycle pulse to the engine
    output logic [1:0]  vector_o,     // selected ECG window (latched on START)
    input  logic        busy_i,
    input  logic        done_i,       // one-cycle pulse from the engine
    // output-memory observation
    output logic [2:0]  obs_ch_o,
    output logic [9:0]  obs_pos_o,
    input  logic signed [7:0] obs_value_i,
    input  logic        obs_valid_i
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


    localparam [7:0]  INFO_CH  = OUT_CH;
    localparam [15:0] INFO_LEN = OUT_LEN;

    assign pready = 1'b1;

    wire access      = psel && penable;           // APB access phase
    wire write_en    = access && pwrite;
    wire read_en     = access && !pwrite;

    wire addr_hit_ctrl   = (paddr == REG_CTRL);
    wire addr_hit_status = (paddr == REG_STATUS);
    wire addr_hit_obsadr = (paddr == REG_OBS_ADDR);
    wire addr_hit_obsdat = (paddr == REG_OBS_DATA);
    wire addr_hit_info   = (paddr == REG_INFO);
    wire addr_hit = addr_hit_ctrl | addr_hit_status | addr_hit_obsadr |
                    addr_hit_obsdat | addr_hit_info;

    assign pslverr = access && !addr_hit;

    logic done_sticky;
    logic start_q;

    // START is accepted only when the engine is idle and no start is pending.
    wire start_accept = write_en && addr_hit_ctrl && pwdata[0] && !busy_i && !start_q;

    always_ff @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            start_q     <= 1'b0;
            vector_o    <= 2'd0;
            done_sticky <= 1'b0;
            obs_ch_o    <= 3'd0;
            obs_pos_o   <= 10'd0;
        end else begin
            start_q <= start_accept;
            if (start_accept) begin
                vector_o    <= pwdata[2:1];
                done_sticky <= 1'b0;
            end else if (done_i) begin
                done_sticky <= 1'b1;
            end
            if (write_en && addr_hit_obsadr) begin
                obs_ch_o  <= pwdata[2:0];
                obs_pos_o <= pwdata[12:3];
            end
        end
    end

    assign start_o = start_q;

    // read mux (combinational, valid during the access phase)
    always_comb begin
        prdata = 32'd0;
        if (psel && !pwrite) begin
            case (paddr)
                REG_CTRL:     prdata = {29'd0, vector_o, 1'b0};
                REG_STATUS:   prdata = {30'd0, done_sticky, busy_i};
                REG_OBS_ADDR: prdata = {19'd0, obs_pos_o, obs_ch_o};
                REG_OBS_DATA: prdata = {23'd0, obs_valid_i, obs_value_i};
                REG_INFO:     prdata = {INFO_CH, INFO_LEN, 8'd0};
                default:      prdata = 32'd0;
            endcase
        end
    end

    wire unused_read_en = read_en;
endmodule
