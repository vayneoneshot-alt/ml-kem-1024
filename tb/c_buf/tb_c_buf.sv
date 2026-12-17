// Kiem c_buf (P2.2, spec Ctrl/Mem/HostIF A.4, A.5; H2 kiem o P3).
// Mo hinh: mang c_ref, con tro wp/cp, ong so sanh 2 tang. Moi chu ky kiem neq bang !==:
// lan fire so sanh o chu ky k (chot o canh k+1) lam neq doi o chu ky k+2.
// Bai:
//   1. ghi rac, clr + ghi 0 (13 nhom 32 hang nhu clear_eng, D55), so 392 nhip 0 -> neq = 0 (M3 phan c_buf)
//   2. ghi c ngau nhien co khoang trong, so c' bang nhau co khoang trong -> neq = 0
//   3. sai 1 bit o nhip 0, 1, 195, 390, 391 va 20 vi tri ngau nhien -> neq len dung chu ky, giu den het
//   4. nhieu nhip sai; clr xoa neq va con tro; rst_n xoa neq va con tro
// Loi co y (tb/c_buf/neg.txt): +neg_wr_ovf, +neg_cmp_ovf, +neg_m2, +neg_tb
module tb_c_buf;
    import mk_pkg::*;

    logic               clk = 1'b0, rst_n = 1'b0;
    logic               clr = 1'b0;
    logic               wr_en = 1'b0, cmp_en = 1'b0, zero_en = 1'b0;
    beat_t              wr_data = '0, cmp_data = '0;
    clrg_t              zero_addr = '0;
    logic               neq;

    mk_c_buf dut (.*);

    always #5 clk = ~clk;

    beat_t c_ref [CBUF_DEPTH];
    beat_t c_new [CBUF_DEPTH];
    int    wp = 0, cp = 0;
    bit    exp_neq = 1'b0, pipe = 1'b0;
    int    errors = 0, checks = 0, n_cmp = 0;
    bit    tb_bias = 1'b0;

    task automatic fail(input string what);
        errors++;
        if (errors < 20) $display("SAI: %s", what);
    endtask

    // Mot chu ky voi dau vao hien tai; cap nhat mo hinh; kiem neq o canh xuong ke tiep
    task automatic step();
        bit mism;
        mism = 1'b0;
        if (clr) begin
            wp = 0; cp = 0; exp_neq = 0; pipe = 0;
        end else begin
            if (zero_en) for (int r = 0; r < int'(CLEAR_ROWS); r++)
                if (int'(zero_addr) * int'(CLEAR_ROWS) + r < int'(CBUF_DEPTH))
                    c_ref[int'(zero_addr) * int'(CLEAR_ROWS) + r] = '0;
            if (wr_en) begin c_ref[wp] = wr_data; wp++; end
            if (cmp_en) begin mism = (cmp_data != c_ref[cp]); cp++; n_cmp++; end
        end
        @(negedge clk);
        if (!clr) exp_neq = exp_neq | pipe;
        pipe = clr ? 1'b0 : mism;
        checks++;
        if (neq !== (exp_neq ^ tb_bias)) fail($sformatf("neq = %b, ky vong %b (cp=%0d)", neq, exp_neq, cp));
    endtask

    task automatic idle();
        clr = 0; wr_en = 0; cmp_en = 0; zero_en = 0;
    endtask

    task automatic gap(input int pct);
        idle();
        while (int'($urandom % 100) < pct) step();
    endtask

    // xoa nhu lenh CLEAR: xung clr roi ghi 0 vao nhom 0..12 (32 hang moi nhom, D55)
    task automatic clear_all();
        idle(); clr = 1; step();
        idle();
        for (int a = 0; a < int'(CBUF_GRPS); a++) begin
            zero_en = 1; zero_addr = clrg_t'(a);
            step();
        end
        idle(); step(); step();
    endtask

    task automatic write_c(input int pct);
        for (int i = 0; i < CBUF_DEPTH; i++) begin
            gap(pct);
            wr_en = 1; wr_data = c_new[i];
            step();
        end
        idle();
    endtask

    task automatic cmp_c(input int pct);
        for (int i = 0; i < CBUF_DEPTH; i++) begin
            gap(pct);
            cmp_en = 1; cmp_data = c_new[i];
            step();
        end
        idle(); step(); step();
    endtask

    task automatic rand_c();
        for (int i = 0; i < CBUF_DEPTH; i++) c_new[i] = $urandom;
    endtask

    task automatic pulse_clr();
        idle(); clr = 1; step(); idle();
    endtask

    // ghi c, so voi c sai 1 bit o vi tri pos; neq phai len dung 2 chu ky sau nhip sai
    task automatic one_mismatch(input int pos);
        pulse_clr();
        rand_c();
        write_c(30);
        c_new[pos] = c_new[pos] ^ (32'h1 << ($urandom % 32));
        cmp_c(30);
        checks++;
        if (neq !== 1'b1) fail($sformatf("khong bat duoc sai o nhip %0d", pos));
    endtask

    initial begin
        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);

        // ---- 1. rac -> xoa -> so voi 0
        pulse_clr();
        rand_c(); write_c(0);
        clear_all();
        for (int i = 0; i < CBUF_DEPTH; i++) c_new[i] = '0;
        cmp_c(0);
        checks++;
        if (neq !== 1'b0) fail("c_buf chua ve 0 sau xoa");

        // ---- loi co y
        if ($test$plusargs("neg_wr_ovf")) begin
            pulse_clr(); rand_c(); write_c(0);
            wr_en = 1; step();
        end
        if ($test$plusargs("neg_cmp_ovf")) begin
            pulse_clr(); rand_c(); write_c(0); cmp_c(0);
            cmp_en = 1; step();
        end
        if ($test$plusargs("neg_m2")) begin
            zero_en = 1; zero_addr = '0; wr_en = 1; step();
        end
        if ($test$plusargs("neg_tb")) tb_bias = 1'b1;

        // ---- 2. bang nhau, co khoang trong
        for (int r = 0; r < 5; r++) begin
            pulse_clr(); rand_c();
            write_c(40); cmp_c(40);
            checks++;
            if (neq !== 1'b0) fail("c = c' nhung neq = 1");
        end

        // ---- 3. sai mot nhip
        one_mismatch(0);
        one_mismatch(1);
        one_mismatch(195);
        one_mismatch(CBUF_DEPTH - 2);
        one_mismatch(CBUF_DEPTH - 1);
        for (int r = 0; r < 20; r++) one_mismatch(int'($urandom % CBUF_DEPTH));

        // ---- 4. nhieu nhip sai; clr; rst_n
        pulse_clr(); rand_c(); write_c(10);
        for (int i = 0; i < CBUF_DEPTH; i += 37) c_new[i] = ~c_new[i];
        cmp_c(10);
        pulse_clr();
        checks++;
        if (neq !== 1'b0) fail("clr khong xoa neq");
        rand_c(); write_c(0);
        c_new[100] = ~c_new[100];
        cmp_c(0);
        idle(); rst_n = 1'b0;
        @(negedge clk);
        checks++;
        if (neq !== 1'b0) fail("rst_n khong xoa neq");
        rst_n = 1'b1; wp = 0; cp = 0; exp_neq = 0; pipe = 0;
        rand_c(); write_c(20); cmp_c(20);   // con tro bat dau lai tu 0 sau rst_n
        checks++;
        if (neq !== 1'b0) fail("con tro khong ve 0 sau rst_n");

        if (errors == 0) $display("TB PASS (%0d kiem, %0d nhip so sanh)", checks, n_cmp);
        else $fatal(1, "%0d loi / %0d kiem", errors, checks);
        $finish;
    end
endmodule
