// conv1_pkg.sv - shared types and register map for the Conv1 accelerator.
// Compile this file before every module that imports it.
package conv1_pkg;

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
    localparam logic [7:0] REG_INFO     = 8'h10; // R: {OUT_CH[7:0], OUT_LEN[15:0], 8'd0} = 0x08027100 (constant)

endpackage
