//      // verilator_coverage annotation
        // conv1_apb_slave.sv - AMBA APB3 slave register file of the Conv1 accelerator.
        // Zero wait states (pready = 1). Register map: see conv1_pkg.
        module conv1_apb_slave #(
            parameter OUT_CH  = 8,
            parameter OUT_LEN = 625
        )(
 17028283     input  logic        pclk,
 000003     input  logic        presetn,
            // APB3 slave port
 083062     input  logic        psel,
 179002     input  logic        penable,
 048016     input  logic        pwrite,
%000000     input  logic [7:0]  paddr,
 000002     input  logic [31:0] pwdata,
%000000     output logic [31:0] prdata,
 000001     output logic        pready,
 000006     output logic        pslverr,
            // engine control / status
 000110     output logic        start_o,      // one-cycle pulse to the engine
 000027     output logic [1:0]  vector_o,     // selected ECG window (latched on START)
 000110     input  logic        busy_i,
 000108     input  logic        done_i,       // one-cycle pulse from the engine
            // output-memory observation
 000109     output logic [2:0]  obs_ch_o,
 000847     output logic [9:0]  obs_pos_o,
%000000     input  logic signed [7:0] obs_value_i,
 000005     input  logic        obs_valid_i
        );
            import conv1_pkg::*;
            localparam [7:0]  INFO_CH  = OUT_CH;
            localparam [15:0] INFO_LEN = OUT_LEN;
        
            assign pready = 1'b1;
        
 179002     wire access      = psel && penable;           // APB access phase
 048018     wire write_en    = access && pwrite;
 130984     wire read_en     = access && !pwrite;
        
 000118     wire addr_hit_ctrl   = (paddr == REG_CTRL);
 000120     wire addr_hit_status = (paddr == REG_STATUS);
 047898     wire addr_hit_obsadr = (paddr == REG_OBS_ADDR);
 047893     wire addr_hit_obsdat = (paddr == REG_OBS_DATA);
 000004     wire addr_hit_info   = (paddr == REG_INFO);
 000003     wire addr_hit = addr_hit_ctrl | addr_hit_status | addr_hit_obsadr |
                            addr_hit_obsdat | addr_hit_info;
        
            assign pslverr = access && !addr_hit;
        
 000107     logic done_sticky;
 000110     logic start_q;
        
            // START is accepted only when the engine is idle and no start is pending.
 000110     wire start_accept = write_en && addr_hit_ctrl && pwdata[0] && !busy_i && !start_q;
        
 8514143     always_ff @(posedge pclk or negedge presetn) begin
 000009         if (!presetn) begin
 000009             start_q     <= 1'b0;
 000009             vector_o    <= 2'd0;
 000009             done_sticky <= 1'b0;
 000009             obs_ch_o    <= 3'd0;
 000009             obs_pos_o   <= 10'd0;
 8514134         end else begin
 8514134             start_q <= start_accept;
 000055             if (start_accept) begin
 000055                 vector_o    <= pwdata[2:1];
 000055                 done_sticky <= 1'b0;
 000054             end else if (done_i) begin
 000054                 done_sticky <= 1'b1;
                    end
 023948             if (write_en && addr_hit_obsadr) begin
 023948                 obs_ch_o  <= pwdata[2:0];
 023948                 obs_pos_o <= pwdata[12:3];
                    end
                end
            end
        
            assign start_o = start_q;
        
            // read mux (combinational, valid during the access phase)
 000001     always_comb begin
 000001         prdata = 32'd0;
 1506316         if (psel && !pwrite) begin
 1506316             case (paddr)
 000069                 REG_CTRL:     prdata = {29'd0, vector_o, 1'b0};
 955328                 REG_STATUS:   prdata = {30'd0, done_sticky, busy_i};
 000046                 REG_OBS_ADDR: prdata = {19'd0, obs_pos_o, obs_ch_o};
 550781                 REG_OBS_DATA: prdata = {23'd0, obs_valid_i, obs_value_i};
 000046                 REG_INFO:     prdata = {INFO_CH, INFO_LEN, 8'd0};
 000046                 default:      prdata = 32'd0;
                    endcase
                end
            end
        
 130984     wire unused_read_en = read_en;
        endmodule
        
