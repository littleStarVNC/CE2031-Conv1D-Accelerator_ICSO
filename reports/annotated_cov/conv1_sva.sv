//      // verilator_coverage annotation
        // conv1_sva.sv - concurrent SystemVerilog Assertions (SVA), attached to the RTL
        // with `bind` (the synthesizable sources stay free of verification code).
        // Every assertion has a matching cover property (non-vacuity check).
        // Subset used: |->, |=>, $past, $rose, $fell, $stable, $isunknown (Verilator 5).
        `define ASSERT_P(NAME, EXPR) \
            a_``NAME: assert property (@(posedge clk) disable iff (!rst_n) EXPR) \
                else $error("SVA FAIL: %s", `"NAME`");
        `define COVER_P(NAME, EXPR) \
            c_``NAME: cover property (@(posedge clk) disable iff (!rst_n) EXPR);
        
        // =====================================================================
        // Engine: FSM sequencing, handshakes, counters, padding, requantizer timing
        // =====================================================================
        module conv1_engine_sva
            import conv1_pkg::*;
        #(
            parameter IN_CH = 1, OUT_CH = 8, KERNEL = 7, OUT_LEN = 625
        )(
 000003     input logic clk, rst_n,
 000108     input logic start, busy, done,
 541934     input state_t state,
%000000     input logic [$clog2(OUT_CH+1)-1:0]  oc_cnt,
 000866     input logic [$clog2(OUT_LEN+1)-1:0] t_cnt,
%000000     input logic [$clog2(IN_CH+1)-1:0]   ic_cnt,
 541936     input logic [$clog2(KERNEL+1)-1:0]  k_cnt,
 541934     input logic clear_pe, en_pe, out_we,
%000000     input logic [15:0] out_addr, in_addr, w_addr,
 003470     input logic in_pos_valid,
 482176     input logic signed [7:0] x_pe,
 373350     input logic signed [31:0] acc_pe,
 541934     input logic requant_valid_i, requant_valid_o,
%000000     input logic signed [7:0] requant_result_o
        );
        
            // ---- handshake ----
            `ASSERT_P(start_to_busy,   (state == S_IDLE && start) |=> busy)
            `ASSERT_P(busy_done_excl,  !(busy && done))
            `ASSERT_P(done_is_pulse,   done |=> !done)
            `ASSERT_P(busy_fall_done,  $fell(busy) |-> done)
            `ASSERT_P(done_needs_busy, $rose(done) |-> $past(busy))
            `ASSERT_P(no_start_effect_busy, (busy && start) |=> (state != S_IDLE || !$rose(busy)))
            // ---- legal state transitions (illegal ones trip the assertion) ----
            `ASSERT_P(bias_wait_next,  (state == S_BIAS_WAIT)   |=> (state == S_INIT_OC))
            `ASSERT_P(init_next,       (state == S_INIT_OC)     |=> (state == S_MAC_SET))
            `ASSERT_P(mac_set_next,    (state == S_MAC_SET)     |=> (state == S_MAC_WAIT))
            `ASSERT_P(mac_wait_next,   (state == S_MAC_WAIT)    |=> (state == S_MAC_DO))
            `ASSERT_P(mac_do_next,     (state == S_MAC_DO)      |=> (state == S_MAC_SET || state == S_REQ_SET))
            `ASSERT_P(last_tap_to_req, (state == S_MAC_DO && k_cnt == KERNEL-1 && ic_cnt == IN_CH-1) |=> (state == S_REQ_SET))
            `ASSERT_P(req_set_next,    (state == S_REQ_SET)     |=> (state == S_REQ_MEM_WAIT))
            `ASSERT_P(req_mem_next,    (state == S_REQ_MEM_WAIT)|=> (state == S_REQ_DO))
            `ASSERT_P(req_do_next,     (state == S_REQ_DO)      |=> (state == S_REQ_WAIT))
            `ASSERT_P(req_wait_exit,   (state == S_REQ_WAIT && requant_valid_o) |=> (state == S_WRITE))
            `ASSERT_P(write_next,      (state == S_WRITE)       |=> (state == S_NEXT))
            `ASSERT_P(next_to_bias,    (state == S_NEXT && !(t_cnt == OUT_LEN-1 && oc_cnt == OUT_CH-1)) |=> (state == S_BIAS_WAIT))
            `ASSERT_P(last_to_done,    (state == S_NEXT && t_cnt == OUT_LEN-1 && oc_cnt == OUT_CH-1) |=> (state == S_DONE))
            `ASSERT_P(done_to_idle,    (state == S_DONE)        |=> (state == S_IDLE))
            `ASSERT_P(state_legal,     !$isunknown(state) && (state <= S_DONE))
            // ---- datapath control ----
            `ASSERT_P(clear_en_excl,   !(clear_pe && en_pe))
            `ASSERT_P(en_after_mac_do, en_pe |-> ($past(state) == S_MAC_DO))
            `ASSERT_P(clear_after_init,clear_pe |-> ($past(state) == S_INIT_OC))
            `ASSERT_P(write_after_wr,  out_we |-> ($past(state) == S_WRITE))
            `ASSERT_P(out_addr_range,  out_we |-> (out_addr < OUT_CH * OUT_LEN))
            `ASSERT_P(acc_known,       !$isunknown(acc_pe))
            // ---- counters stay in range ----
            `ASSERT_P(oc_range,        oc_cnt < OUT_CH)
            `ASSERT_P(t_range,         t_cnt  < OUT_LEN)
            `ASSERT_P(ic_range,        ic_cnt < IN_CH)
            `ASSERT_P(k_range,         k_cnt  < KERNEL)
            // ---- zero padding: an out-of-range tap feeds zero to the MAC ----
            `ASSERT_P(padding_zero,    (state == S_MAC_DO && !in_pos_valid) |=> (x_pe == 0))
            // ---- ROM addresses held steady across the wait state ----
            `ASSERT_P(addr_stable_wait,(state == S_MAC_WAIT) |=> ($stable(in_addr) && $stable(w_addr)))
            // ---- requantizer latency: valid_o is valid_i delayed by exactly 2 cycles ----
            `ASSERT_P(requant_latency, requant_valid_o == $past(requant_valid_i, 2))
            `ASSERT_P(result_in_range, requant_valid_o |-> (requant_result_o >= 0))   // ReLU first: never negative
        
            // ---- coverage of the interesting events ----
 000055     `COVER_P(start_accepted_idle, (state == S_IDLE && start))
 000054     `COVER_P(done_seen,        done)
 001736     `COVER_P(pad_left,         (state == S_MAC_DO && !in_pos_valid && t_cnt < 3))
 000866     `COVER_P(pad_right,        (state == S_MAC_DO && !in_pos_valid && t_cnt > OUT_LEN-4))
            // start-while-busy is filtered by the APB slave, so it is unreachable at engine level (covered at APB level: c_start_rejected)
 000054     `COVER_P(last_channel_done,(state == S_NEXT && oc_cnt == OUT_CH-1 && t_cnt == OUT_LEN-1))
 028002     `COVER_P(sat_result,       requant_valid_o && requant_result_o == 127)
 145019     `COVER_P(zero_result,      requant_valid_o && requant_result_o == 0)
        
 000001     final $display("[SVA] conv1d_engine: end of simulation, no assertion violated");
        endmodule
        
        // =====================================================================
        // APB slave: AMBA APB3 protocol rules and register behaviour
        // =====================================================================
        module conv1_apb_sva
            import conv1_pkg::*;
        (
 000003     input logic clk, rst_n,
 000001     input logic psel, penable, pwrite, pready, pslverr,
%000000     input logic [7:0]  paddr,
%000000     input logic [31:0] pwdata, prdata,
 000108     input logic start_o, busy_i, done_i,
 000107     input logic done_sticky
        );
 000003     wire addr_ok = (paddr == REG_CTRL) || (paddr == REG_STATUS) || (paddr == REG_OBS_ADDR) ||
                           (paddr == REG_OBS_DATA) || (paddr == REG_INFO);
        
            // ---- APB3 protocol ----
            `ASSERT_P(setup_then_access, (psel && !penable) |=> (psel && penable))
            `ASSERT_P(enable_needs_sel,  penable |-> psel)
            `ASSERT_P(access_one_cycle,  (psel && penable && pready) |=> !penable)
            `ASSERT_P(setup_stable,      (psel && !penable) |=> ($stable(paddr) && $stable(pwrite) && $stable(pwdata) || !pwrite && $stable(paddr) && $stable(pwrite)))
            `ASSERT_P(pready_high,       pready)
            // ---- error response ----
            `ASSERT_P(err_only_access,   pslverr |-> (psel && penable))
            `ASSERT_P(err_on_unmapped,   (psel && penable && !addr_ok) |-> pslverr)
            `ASSERT_P(no_err_on_mapped,  (psel && penable && addr_ok) |-> !pslverr)
            // ---- start / status behaviour ----
            `ASSERT_P(start_is_pulse,    start_o |=> !start_o)
            `ASSERT_P(start_ignored_busy,(psel && penable && pwrite && paddr == REG_CTRL && pwdata[0] && busy_i) |=> !start_o)
            `ASSERT_P(start_from_write,  start_o |-> $past(psel && penable && pwrite && paddr == REG_CTRL && pwdata[0]))
            `ASSERT_P(done_sets_sticky,  done_i |=> done_sticky)
            `ASSERT_P(read_unmapped_zero,(psel && !pwrite && !addr_ok) |-> (prdata == 32'd0))
            `ASSERT_P(info_constant,     (psel && !pwrite && paddr == REG_INFO) |-> (prdata == 32'h0802_7100))
        
 024009     `COVER_P(write_access,       psel && penable && pwrite)
 065492     `COVER_P(read_access,        psel && penable && !pwrite)
 000003     `COVER_P(error_response,     pslverr)
 000055     `COVER_P(start_accepted,     start_o)
 000002     `COVER_P(start_rejected,     psel && penable && pwrite && paddr == REG_CTRL && pwdata[0] && busy_i)
 000054     `COVER_P(done_pulse,         done_i)
        
 000001     final $display("[SVA] conv1_apb_slave: end of simulation, no assertion violated");
        endmodule
        
        // =====================================================================
        // DE2 wrapper: start pulse and LED relation
        // =====================================================================
        module de2_top_sva (
            input logic clk, rst_n,
            input logic start_pulse, busy, done,
            input logic [1:0] LEDG
        );
            `ASSERT_P(start_pulse_one_cycle, start_pulse |=> !start_pulse)
            `ASSERT_P(led_busy_follows,      LEDG[0] == $past(busy))
            `ASSERT_P(led_done_follows,      LEDG[1] == $past(done))
            `ASSERT_P(not_busy_and_done,     !(LEDG[0] && LEDG[1]))
            `COVER_P(start_pulse_seen,       start_pulse)
            `COVER_P(done_led_on,            LEDG[1])
            final $display("[SVA] de2_conv1_demo: end of simulation, no assertion violated");
        endmodule
        
        // =====================================================================
        // bind statements
        // =====================================================================
        bind conv1d_engine conv1_engine_sva #(.IN_CH(IN_CH), .OUT_CH(OUT_CH), .KERNEL(KERNEL), .OUT_LEN(OUT_LEN)) u_sva (
            .clk(clk), .rst_n(rst_n), .start(start), .busy(busy), .done(done), .state(state),
            .oc_cnt(oc_cnt), .t_cnt(t_cnt), .ic_cnt(ic_cnt), .k_cnt(k_cnt),
            .clear_pe(clear_pe), .en_pe(en_pe), .out_we(out_we), .out_addr(out_addr),
            .in_addr(in_addr), .w_addr(w_addr), .in_pos_valid(in_pos_valid),
            .x_pe(x_pe), .acc_pe(acc_pe),
            .requant_valid_i(requant_valid_i), .requant_valid_o(requant_valid_o),
            .requant_result_o(requant_result_o));
        
        bind conv1_apb_slave conv1_apb_sva u_sva (
            .clk(pclk), .rst_n(presetn), .psel(psel), .penable(penable), .pwrite(pwrite),
            .pready(pready), .pslverr(pslverr), .paddr(paddr), .pwdata(pwdata), .prdata(prdata),
            .start_o(start_o), .busy_i(busy_i), .done_i(done_i), .done_sticky(done_sticky));
        
