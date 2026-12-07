// apb_master_ctrl.sv - minimal APB3 master used by the DE2 wrapper.
// It cycles forever through: write OBS_ADDR, read OBS_DATA, read STATUS and,
// when a start request is pending, write CTRL. Each transfer takes 2 clocks
// (setup + access). The board-visible behaviour is unchanged; the extra
// latency is a few clock cycles (well below 1 us).
module apb_master_ctrl (
    input  logic        clk,
    input  logic        rst_n,
    // user side
    input  logic        start_req,       // one-cycle pulse (debounced KEY1)
    input  logic [1:0]  vector_sel,
    input  logic [2:0]  obs_ch,
    input  logic [9:0]  obs_pos,
    output logic        busy_o,          // polled STATUS.BUSY
    output logic        done_o,          // polled STATUS.DONE
    output logic signed [7:0] obs_value_o,
    output logic        obs_valid_o,
    // APB master port
    output logic        psel,
    output logic        penable,
    output logic        pwrite,
    output logic [7:0]  paddr,
    output logic [31:0] pwdata,
    input  logic [31:0] prdata,
    input  logic        pready,
    input  logic        pslverr
);
    import conv1_pkg::*;
    typedef enum logic [2:0] {
        M_WR_OBS_S, M_WR_OBS_A,
        M_RD_OBS_S, M_RD_OBS_A,
        M_RD_ST_S,  M_RD_ST_A,
        M_WR_CTRL_S, M_WR_CTRL_A
    } mstate_t;

    mstate_t st, st_n;
    logic pending, pending_n;
    logic busy_n, done_n, obs_valid_n;
    logic signed [7:0] obs_value_n;
    logic [1:0] vec_q, vec_q_n;
    logic [12:0] obs_q, obs_q_n;     // snapshot of the observe selection (stable during a transfer)

    // ---- process 1: next state / outputs ----
    always_comb begin
        st_n        = st;
        pending_n   = pending | start_req;
        busy_n      = busy_o;
        done_n      = done_o;
        obs_value_n = obs_value_o;
        obs_valid_n = obs_valid_o;
        vec_q_n     = vec_q;
        obs_q_n     = obs_q;
        psel    = 1'b1;
        penable = 1'b0;
        pwrite  = 1'b0;
        paddr   = REG_OBS_ADDR;
        pwdata  = 32'd0;
        case (st)
            M_WR_OBS_S: begin
                pwrite = 1'b1; paddr = REG_OBS_ADDR;
                pwdata = {19'd0, obs_q};
                st_n = M_WR_OBS_A;
            end
            M_WR_OBS_A: begin
                pwrite = 1'b1; paddr = REG_OBS_ADDR; penable = 1'b1;
                pwdata = {19'd0, obs_q};
                if (pready) st_n = M_RD_OBS_S;
            end
            M_RD_OBS_S: begin
                paddr = REG_OBS_DATA;
                st_n = M_RD_OBS_A;
            end
            M_RD_OBS_A: begin
                paddr = REG_OBS_DATA; penable = 1'b1;
                if (pready) begin
                    obs_value_n = prdata[7:0];
                    obs_valid_n = prdata[8];
                    st_n = M_RD_ST_S;
                end
            end
            M_RD_ST_S: begin
                paddr = REG_STATUS;
                st_n = M_RD_ST_A;
            end
            M_RD_ST_A: begin
                paddr = REG_STATUS; penable = 1'b1;
                if (pready) begin
                    busy_n = prdata[0];
                    done_n = prdata[1];
                    st_n   = pending ? M_WR_CTRL_S : M_WR_OBS_S;
                    if (pending) vec_q_n = vector_sel;
                    else         obs_q_n = {obs_pos, obs_ch};
                end
            end
            M_WR_CTRL_S: begin
                pwrite = 1'b1; paddr = REG_CTRL;
                pwdata = {29'd0, vec_q, 1'b1};
                st_n = M_WR_CTRL_A;
            end
            M_WR_CTRL_A: begin
                pwrite = 1'b1; paddr = REG_CTRL; penable = 1'b1;
                pwdata = {29'd0, vec_q, 1'b1};
                if (pready) begin
                    pending_n = start_req;      // request consumed
                    obs_q_n   = {obs_pos, obs_ch};
                    st_n = M_WR_OBS_S;
                end
            end
            default: begin
                psel = 1'b0;
                st_n = M_WR_OBS_S;
            end
        endcase
    end

    // ---- process 2: registers ----
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st          <= M_WR_OBS_S;
            pending     <= 1'b0;
            busy_o      <= 1'b0;
            done_o      <= 1'b0;
            obs_value_o <= 8'sd0;
            obs_valid_o <= 1'b0;
            vec_q       <= 2'd0;
            obs_q       <= 13'd0;
        end else begin
            st          <= st_n;
            pending     <= pending_n;
            busy_o      <= busy_n;
            done_o      <= done_n;
            obs_value_o <= obs_value_n;
            obs_valid_o <= obs_valid_n;
            vec_q       <= vec_q_n;
            obs_q       <= obs_q_n;
        end
    end

    wire unused_slverr = pslverr;
endmodule
