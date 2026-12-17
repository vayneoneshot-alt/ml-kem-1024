// Kiem clear_eng ghep voi poly_mem va c_buf (P2.2, spec Ctrl/Mem/HostIF A.5, M3; Spec_Top 3.6).
// TB dong vai ctrl: start + clr cung chu ky T. Bo giam sat moi chu ky kiem:
//   busy = 1 va pm_zero_en = 1 dung chu ky T+1..T+16, pm_zero_addr = k-1 (nhom 32 hang, D55);
//   cb_zero_en = 1 dung chu ky T+1..T+13, cb_zero_addr = k-1; done = 1 chi o T+16.
//   => CLEAR chiem 17 chu ky (T..T+16), T+17 ranh (truoc D55: 513).
// Bai:
//   1. sau reset: lap day 1024 word poly_mem va 392 nhip c_buf bang gia tri khac 0, dat neq = 1,
//      chay CLEAR -> doc lai 1024 word = 0, thanh ghi doc = 0, so c_buf voi 392 nhip 0 -> neq = 0
//   2. reset giua chung: CLEAR bi cat o chu ky k (1, 2, 12, 13, 14, 15, 16 va 10 k ngau nhien);
//      ngay sau reset busy = 0, khong con ghi 0; chay lai CLEAR -> ca hai RAM = 0
//   3. hai CLEAR lien tiep (start ngay o T+17)
// Loi co y (tb/clear_eng/neg.txt): +neg_skip_pm, +neg_skip_cb, +neg_restart
module tb_clear_eng;
    import mk_pkg::*;

    localparam int QI = int'(Q);
    localparam int NL = int'(CLEAR_LEN);   // 16 chu ky ghi 0 (D55)
    localparam int NC = int'(CBUF_GRPS);   // 13 nhom c_buf

    logic clk = 1'b0, rst_n = 1'b0;

    // clear_eng
    logic               start = 1'b0;
    logic               busy, done;
    logic               pm_zero_en, cb_zero_en;
    clrg_t              pm_zero_addr;
    clrg_t              cb_zero_addr;

    // poly_mem, cong logic do TB lai
    logic   r0_en = 1'b0, r1_en = 1'b0, w0_en = 1'b0, w1_en = 1'b0;
    slot_t  r0_slot = '0, r1_slot = '0, w0_slot = '0, w1_slot = '0;
    widx_t  r0_w = '0, r1_w = '0, w0_w = '0, w1_w = '0;
    word_t  w0_data = '0, w1_data = '0;
    word_t  r0_data, r1_data;

    // c_buf
    logic   clr = 1'b0, wr_en = 1'b0, cmp_en = 1'b0;
    beat_t  wr_data = '0, cmp_data = '0;
    logic   neq;

    mk_clear_eng u_clr (
        .clk, .rst_n, .start, .busy, .done,
        .pm_zero_en, .pm_zero_addr, .cb_zero_en, .cb_zero_addr
    );

    mk_poly_mem u_pm (
        .clk, .rst_n,
        .r0_en, .r0_slot, .r0_w, .r0_data,
        .r1_en, .r1_slot, .r1_w, .r1_data,
        .w0_en, .w0_slot, .w0_w, .w0_data,
        .w1_en, .w1_slot, .w1_w, .w1_data,
        .clr_en(pm_zero_en), .clr_addr(pm_zero_addr)
    );

    mk_c_buf u_cb (
        .clk, .rst_n, .clr,
        .wr_en, .wr_data, .cmp_en, .cmp_data,
        .zero_en(cb_zero_en), .zero_addr(cb_zero_addr),
        .neq
    );

    always #5 clk = ~clk;

    int errors = 0, checks = 0, n_clear = 0;
    int per = 0;          // so canh len da qua
    int t_start = -1;     // chu ky T cua CLEAR dang giam sat (-1: khong giam sat)
    int k;
    int n_done = 0;
    bit skip_pm = 1'b0, skip_cb = 1'b0;

    task automatic fail(input string what);
        errors++;
        if (errors < 20) $display("SAI: %s", what);
    endtask

    always @(posedge clk) per++;

    // ---- giam sat thoi gian (giua chu ky, sau khi thanh ghi da on dinh)
    always @(negedge clk) begin
        if (!rst_n) begin
            t_start = -1;
        end else if (t_start >= 0) begin
            k = per - t_start;
            checks++;
            if (busy !== (k >= 1 && k <= NL)) fail($sformatf("busy = %b o T+%0d", busy, k));
            if (done !== (k == NL)) fail($sformatf("done = %b o T+%0d", done, k));
            if (!skip_pm) begin
                if (pm_zero_en !== (k >= 1 && k <= NL)) fail($sformatf("pm_zero_en = %b o T+%0d", pm_zero_en, k));
                if (k >= 1 && k <= NL && int'(pm_zero_addr) != k - 1)
                    fail($sformatf("pm_zero_addr = %0d o T+%0d", pm_zero_addr, k));
            end
            if (!skip_cb) begin
                if (cb_zero_en !== (k >= 1 && k <= NC)) fail($sformatf("cb_zero_en = %b o T+%0d", cb_zero_en, k));
                if (k >= 1 && k <= NC && int'(cb_zero_addr) != k - 1)
                    fail($sformatf("cb_zero_addr = %0d o T+%0d", cb_zero_addr, k));
            end
            if (done === 1'b1) n_done++;
            if (k >= NL + 1) t_start = -1;
        end
    end

    task automatic idle();
        start = 0; clr = 0;
        r0_en = 0; r1_en = 0; w0_en = 0; w1_en = 0;
        wr_en = 0; cmp_en = 0;
    endtask

    function automatic word_t nz_word();
        return {coef_t'(1 + $urandom % (QI - 1)), coef_t'(1 + $urandom % (QI - 1)),
                coef_t'(1 + $urandom % (QI - 1)), coef_t'(1 + $urandom % (QI - 1))};
    endfunction

    // lap day hai RAM bang gia tri khac 0 va dat neq = 1
    task automatic fill();
        idle();
        for (int s = 0; s < N_SLOT; s++)
            for (int w = 0; w < N_WORD; w += 2) begin
                w0_en = 1; w0_slot = slot_t'(s); w0_w = widx_t'(w);     w0_data = nz_word();
                w1_en = 1; w1_slot = slot_t'(s); w1_w = widx_t'(w + 1); w1_data = nz_word();
                @(negedge clk);
            end
        idle();
        clr = 1; @(negedge clk); idle();
        for (int i = 0; i < CBUF_DEPTH; i++) begin
            wr_en = 1; wr_data = 32'($urandom) | 32'h1;
            @(negedge clk);
        end
        idle();
        cmp_en = 1; cmp_data = '0; @(negedge clk);      // c_buf[0] != 0 -> neq = 1
        idle(); @(negedge clk); @(negedge clk);
        checks++;
        if (neq !== 1'b1) fail("khong dat duoc neq = 1 truoc khi xoa");
    endtask

    // TB dong vai ctrl: start + clr o chu ky T, cho den T+NL+1
    task automatic run_clear();
        idle();
        start = 1; clr = 1; t_start = per;
        @(negedge clk);
        idle();
        while (t_start >= 0) @(negedge clk);
        n_clear++;
    endtask

    // ca hai RAM phai bang 0
    task automatic check_zero();
        idle();
        checks++;
        if (r0_data !== '0 || r1_data !== '0) fail($sformatf("thanh ghi doc poly_mem sau xoa %h %h", r0_data, r1_data));
        for (int s = 0; s < N_SLOT; s++)
            for (int w = 0; w < N_WORD; w += 2) begin
                r0_en = 1; r0_slot = slot_t'(s); r0_w = widx_t'(w);
                r1_en = 1; r1_slot = slot_t'(s); r1_w = widx_t'(w + 1);
                @(negedge clk);
                checks += 2;
                if (r0_data !== '0) fail($sformatf("poly_mem s%0d w%0d = %h", s, w, r0_data));
                if (r1_data !== '0) fail($sformatf("poly_mem s%0d w%0d = %h", s, w + 1, r1_data));
            end
        idle();
        checks++;
        if (neq !== 1'b0) fail("neq chua xoa");
        for (int i = 0; i < CBUF_DEPTH; i++) begin
            cmp_en = 1; cmp_data = '0;
            @(negedge clk);
        end
        idle(); @(negedge clk); @(negedge clk);
        checks++;
        if (neq !== 1'b0) fail("c_buf con nhip khac 0 sau xoa");
        clr = 1; @(negedge clk); idle();
    endtask

    // dat lai rst_n o chu ky T+kk cua mot CLEAR
    task automatic reset_mid(input int kk);
        fill();
        idle();
        start = 1; clr = 1; t_start = per;
        @(negedge clk);
        idle();
        while (per - t_start < kk) @(negedge clk);
        rst_n = 1'b0;
        @(negedge clk);
        checks++;
        if (busy !== 1'b0 || pm_zero_en !== 1'b0 || cb_zero_en !== 1'b0 || done !== 1'b0)
            fail($sformatf("reset o T+%0d: clear_eng chua dung", kk));
        @(negedge clk);
        rst_n = 1'b1;
        // Spec_Top 3.6: chu ky R dau tien co rst_n = 1 -> chay lai trinh tu xoa
        run_clear();
        check_zero();
    endtask

    initial begin
        int ks [7];
        ks = '{1, 2, NC - 1, NC, NC + 1, NL - 1, NL};

        repeat (3) @(negedge clk);
        checks++;
        if (busy !== 1'b0 || pm_zero_en !== 1'b0 || cb_zero_en !== 1'b0) fail("trang thai reset");
        rst_n = 1'b1;
        run_clear();                 // xoa sau reset (RCLR)

        if ($test$plusargs("neg_restart")) begin
            start = 1; @(negedge clk); idle();
            start = 1; @(negedge clk); idle();
        end

        // ---- 1. day -> xoa -> 0
        fill();
        if ($test$plusargs("neg_skip_pm")) begin
            skip_pm = 1'b1;
            fork
                begin
                    wait (u_clr.pm_zero_addr == clrg_t'(9) && u_clr.busy);
                    force pm_zero_en = 1'b0;
                    @(posedge clk); @(negedge clk);   // bo dung mot lan ghi
                    release pm_zero_en;
                end
            join_none
        end
        if ($test$plusargs("neg_skip_cb")) begin
            skip_cb = 1'b1;
            fork
                begin
                    wait (u_clr.cb_zero_addr == clrg_t'(6) && u_clr.busy);
                    force cb_zero_en = 1'b0;
                    @(posedge clk); @(negedge clk);   // bo dung mot lan ghi
                    release cb_zero_en;
                end
            join_none
        end
        run_clear();
        check_zero();

        // ---- 2. reset giua chung
        foreach (ks[i]) reset_mid(ks[i]);
        for (int r = 0; r < 10; r++) reset_mid(1 + int'($urandom % NL));

        // ---- 3. hai CLEAR lien tiep
        fill();
        run_clear();
        run_clear();
        check_zero();

        checks++;
        if (n_done != n_clear) fail($sformatf("so xung done %0d != so CLEAR %0d", n_done, n_clear));

        if (errors == 0) $display("TB PASS (%0d kiem, %0d lan CLEAR)", checks, n_clear);
        else $fatal(1, "%0d loi / %0d kiem", errors, checks);
        $finish;
    end
endmodule
