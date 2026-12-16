// Kiem host_if / byte mover (P2.8, spec Ctrl/Mem/HostIF B) ghep regfile, c_buf that.
// Keccak va codec la mo hinh trong TB: ready/valid ngau nhien nhung giu quy tac on dinh
// (chi ha sau mot lan truyen); host: in_valid, out_ready ngau nhien (host duoc ha bat ky luc nao).
// Moi lenh MOVE so: moi dich nhan dung n nhip cua nguon, dung thu tu, va moi dich nhan
// CUNG chu ky (BP3); ab_nb = 4, ab_last chi o nhip cuoi khi klast; done mot lan, dung chu ky
// (cung chu ky nhip cuoi; +2 neu co CCMP); ngoai MOVE: in_ready = out_valid = 0 (H1, B.3).
// Bai: moi to hop MOVE o B.4, CDST -> HOST / CCMP, KOUT voi neq = 0 / 1, HCMP khop / lech,
// KIMM nb = 1, 2. Lap 40 vong voi nhip ngau nhien khac nhau.
// Loi co y (tb/host_if/neg.txt): +neg_tb, +neg_busy, +neg_n
module tb_host_if;
    import mk_pkg::*;

    logic        clk = 1'b0, rst_n = 1'b0, cb_clr = 1'b0, rf_clr = 1'b0;
    logic        mv_start = 1'b0, mv_klast = 1'b0, cdst = 1'b0, km_start = 1'b0;
    logic [2:0]  mv_src = '0, mv_reg = '0;
    logic [7:0]  mv_dst = '0;
    logic [6:0]  mv_n = '0;
    logic [15:0] km_imm = '0;
    logic [1:0]  km_nb = '0;
    logic        done, hcmp_ne;
    beat_t       in_data = '0, out_data;
    logic        in_valid = 1'b0, in_ready, out_valid, out_ready = 1'b0;
    beat_t       kc_ab_data, kc_sq_data = '0;
    logic [2:0]  kc_ab_nb;
    logic        kc_ab_last, kc_ab_valid, kc_ab_ready = 1'b0, kc_sq_valid = 1'b0, kc_sq_ready;
    beat_t       cd_ci_data, cd_co_data = '0;
    logic        cd_ci_valid, cd_ci_ready = 1'b0, cd_co_valid = 1'b0, cd_co_ready;
    logic        cb_wr_en, cb_cmp_en, neq;
    beat_t       cb_wr_data, cb_cmp_data;
    logic        rf_we;
    logic [5:0]  rf_waddr, rf_ra_addr, rf_rb_addr;
    beat_t       rf_wdata, rf_ra_data, rf_rb_data;

    mk_host_if dut (.*);
    mk_regfile u_rf (.clk, .rst_n, .clr(rf_clr), .we(rf_we), .waddr(rf_waddr), .wdata(rf_wdata),
                     .ra_addr(rf_ra_addr), .ra_data(rf_ra_data), .rb_addr(rf_rb_addr), .rb_data(rf_rb_data),
                     .s_reg(3'd0), .s_data());
    mk_c_buf u_cb (.clk, .rst_n, .clr(cb_clr), .wr_en(cb_wr_en), .wr_data(cb_wr_data),
                   .cmp_en(cb_cmp_en), .cmp_data(cb_cmp_data), .zero_en(1'b0), .zero_addr('0), .neq);

    always #5 clk = ~clk;

    int errors = 0, checks = 0, n_move = 0, n_beat = 0;
    bit neg_tb = 1'b0;

    task automatic fail(input string what);
        errors++;
        if (errors < 20) $display("SAI: %s", what);
    endtask

    // ------------------------------------------------------------ mo hinh
    beat_t rf_m [64];               // regfile mo hinh
    beat_t cbuf_m [392];
    int    wp_m = 0, cp_m = 0;
    bit    neq_m = 0;

    beat_t seq [];                  // nhip nguon cua lenh hien tai
    // nhip nhan duoc o tung dich: [0] HOST, [1] KECCAK, [2] CODEC; chu ky nhan
    // mang co dinh + bo dem (Icarus 13 chua ho tro mang cac hang doi)
    beat_t got [3][128];
    int    got_t [3][128];
    int    gn [3];
    int    last_flags;              // so nhip co ab_last
    int    n_hne;                   // so xung hcmp_ne

    // ready / valid ngau nhien giu quy tac on dinh: dang 1 ma chua truyen thi giu 1
    function automatic logic keep_or_rand(input logic cur, input logic fired, input int pct);
        if (cur && !fired) return 1'b1;
        return 1'(($urandom % 100) < pct);
    endfunction

    // ------------------------------------------------------------ chay mot MOVE
    task automatic run_move(input int src, input int dst, input int n, input int rg, input bit klast,
                            input bit vcdst, input string nm);
        int ks, t, t_last, t_done, n_done, pct, eff;
        bit fire_src, fk, fc, fh;
        beat_t e;
        pct = 30 + ($urandom % 71);
        eff = dst;
        if (dst[DST_CDST]) begin eff[DST_CDST] = 1'b0; eff[vcdst ? DST_CCMP : DST_HOST] = 1'b1; end
        // du lieu nguon
        seq = new[n];
        for (int k = 0; k < n; k++) begin
            case (src)
                int'(SRC_REG):  seq[k] = rf_m[8 * rg + k];
                int'(SRC_KOUT): seq[k] = neq_m ? rf_m[8 * int'(REG_KBAR) + k] : rf_m[8 * int'(REG_K) + k];
                default:        seq[k] = $urandom;
            endcase
        end
        for (int i = 0; i < 3; i++) gn[i] = 0;
        last_flags = 0; n_hne = 0;
        mv_src = 3'(src); mv_dst = 8'(dst); mv_n = 7'(n); mv_reg = 3'(rg); mv_klast = klast; cdst = vcdst;
        mv_start = 1'b1;
        @(negedge clk);
        mv_start = 1'b0;
        ks = 0; t = 0; t_last = -1; t_done = -1; n_done = 0;
        fire_src = 0; fk = 0; fc = 0; fh = 0;
        while (t_done < 0) begin
            // dau vao chu ky t
            in_valid    = (src == int'(SRC_HOST))   && ks < n && 1'(($urandom % 100) < pct);
            kc_sq_valid = (src == int'(SRC_KECCAK)) && ks < n && keep_or_rand(kc_sq_valid, fire_src, pct);
            cd_co_valid = (src == int'(SRC_CODEC))  && ks < n && keep_or_rand(cd_co_valid, fire_src, pct);
            in_data = (ks < n) ? seq[ks] : $urandom;
            kc_sq_data = (ks < n) ? seq[ks] : $urandom;
            cd_co_data = (ks < n) ? seq[ks] : $urandom;
            out_ready   = 1'(($urandom % 100) < pct);
            kc_ab_ready = keep_or_rand(kc_ab_ready, fk, pct);
            cd_ci_ready = keep_or_rand(cd_ci_ready, fc, pct);
            #1;
            fh = out_valid && out_ready;
            fk = kc_ab_valid && kc_ab_ready;
            fc = cd_ci_valid && cd_ci_ready;
            fire_src = (src == int'(SRC_HOST)) ? (in_valid && in_ready)
                     : (src == int'(SRC_KECCAK)) ? (kc_sq_valid && kc_sq_ready)
                     : (src == int'(SRC_CODEC)) ? (cd_co_valid && cd_co_ready)
                     : (dut.fire);
            if (fh) begin if (gn[0] < 128) begin got[0][gn[0]] = out_data; got_t[0][gn[0]] = t; end gn[0]++; end
            if (fk) begin
                if (gn[1] < 128) begin got[1][gn[1]] = kc_ab_data; got_t[1][gn[1]] = t; end gn[1]++;
                checks++;
                if (kc_ab_nb != 3'd4) fail($sformatf("%s: ab_nb = %0d", nm, kc_ab_nb));
                if (kc_ab_last) last_flags++;
                if (kc_ab_last != (klast && ks == n - 1)) fail($sformatf("%s: ab_last = %b o nhip %0d", nm, kc_ab_last, ks));
            end
            if (fc) begin if (gn[2] < 128) begin got[2][gn[2]] = cd_ci_data; got_t[2][gn[2]] = t; end gn[2]++; end
            if (hcmp_ne) n_hne++;
            if (fire_src || (src == int'(SRC_REG) || src == int'(SRC_KOUT)) && dut.fire) begin
                // mo hinh dich noi bo
                if (eff[DST_REG]) rf_m[8 * rg + ks] = seq[ks];
                if (eff[DST_CBUF_WR]) begin cbuf_m[wp_m] = seq[ks]; wp_m++; end
                if (eff[DST_CCMP]) begin if (cbuf_m[cp_m] != seq[ks]) neq_m = 1; cp_m++; end
                if (ks == n - 1) t_last = t;
                ks++;
            end
            checks++;
            if (out_valid && !eff[DST_HOST]) fail($sformatf("%s: out_valid khi khong co dich HOST", nm));
            if (in_ready && src != int'(SRC_HOST)) fail($sformatf("%s: in_ready khi nguon khong phai HOST", nm));
            if (done) begin n_done++; t_done = t; end
            @(negedge clk); t++;
            if (t > 20000) begin fail($sformatf("%s: treo o nhip %0d / %0d", nm, ks, n)); break; end
        end
        in_valid = 0; kc_sq_valid = 0; cd_co_valid = 0; out_ready = 0; kc_ab_ready = 0; cd_ci_ready = 0;
        fire_src = 0; fk = 0; fc = 0;
        @(negedge clk);
        // kiem
        checks += 4;
        if (ks != n) fail($sformatf("%s: %0d / %0d nhip", nm, ks, n));
        if (n_done != 1 || done) fail($sformatf("%s: %0d xung done", nm, n_done));
        if (t_done != t_last + (eff[DST_CCMP] ? 2 : 0))
            fail($sformatf("%s: done o t=%0d, nhip cuoi o t=%0d", nm, t_done, t_last));
        if (last_flags != ((klast && eff[DST_KECCAK]) ? 1 : 0)) fail($sformatf("%s: %0d nhip ab_last", nm, last_flags));
        for (int i = 0; i < 3; i++) begin
            int bit_i, exp_n;
            bit_i = (i == 0) ? DST_HOST : (i == 1) ? DST_KECCAK : DST_CODEC;
            exp_n = eff[bit_i] ? n : 0;
            checks++;
            if (gn[i] != exp_n) begin
                fail($sformatf("%s: dich %0d nhan %0d nhip, ky vong %0d", nm, bit_i, gn[i], exp_n));
                continue;
            end
            for (int k = 0; k < exp_n; k++) begin
                e = seq[k] ^ ((neg_tb && n_move == 9 && k == 2) ? 32'h100 : 32'h0);
                checks++;
                if (got[i][k] !== e) fail($sformatf("%s: dich %0d nhip %0d = %h, ky vong %h", nm, bit_i, k, got[i][k], e));
            end
        end
        // BP3: cac dich nhan cung chu ky
        for (int i = 0; i < 3; i++) for (int j = i + 1; j < 3; j++)
            if (gn[i] == n && gn[j] == n)
                for (int k = 0; k < n; k++) begin
                    checks++;
                    if (got_t[i][k] != got_t[j][k])
                        fail($sformatf("%s: nhip %0d: dich %0d nhan o t=%0d, dich %0d o t=%0d (BP3)", nm, k, i, got_t[i][k], j, got_t[j][k]));
                end
        // REG dich: so regfile
        if (eff[DST_REG])
            for (int k = 0; k < 8; k++) begin
                checks++;
                if (u_rf.r_q[8 * rg + k] !== rf_m[8 * rg + k]) fail($sformatf("%s: regfile[%0d][%0d]", nm, rg, k));
            end
        // HCMP
        if (eff[DST_HCMP]) begin
            int ne;
            ne = 0;
            for (int k = 0; k < 8; k++) if (seq[k] != rf_m[8 * int'(REG_H) + k]) ne++;
            checks++;
            if (n_hne != ne) fail($sformatf("%s: %0d xung hcmp_ne, ky vong %0d", nm, n_hne, ne));
        end else begin
            checks++;
            if (n_hne != 0) fail($sformatf("%s: hcmp_ne ngoai HCMP", nm));
        end
        checks++;
        if (neq !== neq_m) fail($sformatf("%s: neq = %b, mo hinh %b", nm, neq, neq_m));
        n_move++; n_beat += n;
    endtask

    task automatic run_kimm(input int nb, input string nm);
        logic [15:0] imm;
        int t;
        imm = (nb == 1) ? 16'($urandom % 256) : 16'($urandom);
        km_imm = imm; km_nb = 2'(nb); km_start = 1'b1;
        @(negedge clk);
        km_start = 1'b0;
        t = 0;
        forever begin
            kc_ab_ready = 1'(($urandom % 3) == 0);
            #1;
            checks++;
            if (!kc_ab_valid || kc_ab_data != {16'd0, imm} || kc_ab_nb != 3'(nb) || !kc_ab_last)
                fail($sformatf("%s: ab = %b %h nb %0d last %b", nm, kc_ab_valid, kc_ab_data, kc_ab_nb, kc_ab_last));
            checks++;
            if (done != kc_ab_ready) fail($sformatf("%s: done = %b khi ab_ready = %b", nm, done, kc_ab_ready));
            if (kc_ab_ready) break;
            @(negedge clk); t++;
        end
        @(negedge clk);
        kc_ab_ready = 1'b0;
        #1;
        checks++;
        if (kc_ab_valid || done) fail($sformatf("%s: chua ve ranh", nm));
        @(negedge clk);
    endtask

    // nguon phat du lieu cho truoc (HCMP khop, CCMP)
    beat_t fixed [$];
    bit    use_fixed = 0;

    // ------------------------------------------------------------ mot vong cac to hop B.4
    localparam int H = 1 << DST_HOST, R = 1 << DST_REG, K = 1 << DST_KECCAK, C = 1 << DST_CODEC;
    localparam int CW = 1 << DST_CBUF_WR, HC = 1 << DST_HCMP, CD = 1 << DST_CDST;

    task automatic round(input int r);
        bit mism;
        // xoa c_buf (nhu CLEAR) - con tro, neq
        cb_clr = 1'b1; @(negedge clk); cb_clr = 1'b0;
        wp_m = 0; cp_m = 0; neq_m = 0;
        // nap regfile tu host
        for (int g = 0; g < 8; g++) run_move(int'(SRC_HOST), R, 8, g, 0, 0, $sformatf("v%0d HOST->REG[%0d]", r, g));
        run_move(int'(SRC_HOST), K, 8, 0, 1, 0, $sformatf("v%0d HOST->KECCAK", r));
        run_move(int'(SRC_HOST), R | K, 8, 0, r[0], 0, $sformatf("v%0d HOST->REG+KECCAK", r));
        run_move(int'(SRC_HOST), C | K, 96, 0, 0, 0, $sformatf("v%0d HOST->CODEC+KECCAK", r));
        run_move(int'(SRC_HOST), C, 96, 0, 0, 0, $sformatf("v%0d HOST->CODEC", r));
        run_move(int'(SRC_HOST), CW | K | C, 88, 0, 0, 0, $sformatf("v%0d HOST->CBUF+KECCAK+CODEC (c1)", r));
        run_move(int'(SRC_HOST), CW | K | C, 40, 0, 1, 0, $sformatf("v%0d HOST->CBUF+KECCAK+CODEC (c2)", r));
        run_move(int'(SRC_REG), K, 8, int'(REG_SIGMA), 0, 0, $sformatf("v%0d REG->KECCAK", r));
        run_move(int'(SRC_REG), H, 8, int'(REG_Z), 0, 0, $sformatf("v%0d REG->HOST", r));
        run_move(int'(SRC_REG), H | K, 8, int'(REG_RHO), 0, 0, $sformatf("v%0d REG->HOST+KECCAK", r));
        run_move(int'(SRC_REG), C, 8, int'(REG_M), 0, 0, $sformatf("v%0d REG->CODEC", r));
        run_move(int'(SRC_KECCAK), R, 8, int'(REG_K), 0, 0, $sformatf("v%0d KECCAK->REG", r));
        run_move(int'(SRC_KECCAK), R, 8, int'(REG_KBAR), 0, 0, $sformatf("v%0d KECCAK->REG(Kbar)", r));
        // HCMP: lan lech ngau nhien, lan khop (nguon phat dung h)
        run_move(int'(SRC_KECCAK), HC, 8, 0, 0, 0, $sformatf("v%0d KECCAK->HCMP (lech)", r));
        fixed.delete();
        for (int k = 0; k < 8; k++) fixed.push_back(rf_m[8 * int'(REG_H) + k]);
        use_fixed = 1;
        run_move(int'(SRC_KECCAK), HC, 8, 0, 0, 0, $sformatf("v%0d KECCAK->HCMP (khop)", r));
        use_fixed = 0;
        run_move(int'(SRC_CODEC), H | K, 96, 0, 0, 0, $sformatf("v%0d CODEC->HOST+KECCAK", r));
        run_move(int'(SRC_CODEC), H, 96, 0, 0, 0, $sformatf("v%0d CODEC->HOST", r));
        run_move(int'(SRC_CODEC), CD, 88, 0, 0, 0, $sformatf("v%0d CODEC->CDST(HOST)", r));
        run_move(int'(SRC_CODEC), R, 8, int'(REG_M), 0, 0, $sformatf("v%0d CODEC->REG", r));
        // CCMP: c' = c (neq giu 0) hoac lech o vong le
        mism = r[0];
        cp_m = 0;
        // nguon codec phat c' = c (lech mot bit o vong le) qua hang doi fixed
        fixed.delete();
        for (int k = 0; k < 128; k++) fixed.push_back(cbuf_m[k]);
        if (mism) begin
            int pos;
            pos = int'($urandom % 128);
            fixed[pos] = fixed[pos] ^ 32'h0000_0400;
        end
        ccmp_pass();
        run_move(int'(SRC_KOUT), H, 8, 0, 0, 0, $sformatf("v%0d KOUT->HOST (neq=%0d)", r, neq_m));
        run_kimm(1, $sformatf("v%0d KIMM nb1", r));
        run_kimm(2, $sformatf("v%0d KIMM nb2", r));
    endtask

    // CODEC -> CDST (CCMP) voi du lieu cho truoc: chay hai MOVE 88 + 40 nhip
    task automatic ccmp_pass();
        use_fixed = 1;
        run_move(int'(SRC_CODEC), CD, 88, 0, 0, 1, "CODEC->CDST(CCMP) c1");
        run_move(int'(SRC_CODEC), CD, 40, 0, 0, 1, "CODEC->CDST(CCMP) c2");
        use_fixed = 0;
    endtask

    // ghi de du lieu nguon khi use_fixed (goi ngay sau mv_start trong run_move qua seq)
    always @(posedge mv_start) if (use_fixed) begin
        for (int k = 0; k < int'(mv_n); k++) seq[k] = fixed.pop_front();
    end

    initial begin
        neg_tb = $test$plusargs("neg_tb");
        repeat (3) @(negedge clk);
        checks++;
        if (in_ready || out_valid || kc_ab_valid || cd_ci_valid || done) fail("reset: cong ra khac 0");
        rst_n = 1'b1;
        @(negedge clk);

        if ($test$plusargs("neg_busy")) begin
            mv_src = 3'(SRC_HOST); mv_dst = 8'(1 << DST_KECCAK); mv_n = 7'd8; mv_start = 1'b1;
            @(negedge clk);
            km_nb = 2'd1; km_start = 1'b1; mv_start = 1'b0;
            @(negedge clk);
        end
        if ($test$plusargs("neg_n")) begin
            mv_src = 3'(SRC_REG); mv_dst = 8'(1 << DST_HOST); mv_n = 7'd9; mv_start = 1'b1;
            @(negedge clk);
        end

        for (int r = 0; r < 40; r++) round(r);

        // regfile: clr dua ve 0
        rf_clr = 1'b1; @(negedge clk); rf_clr = 1'b0;
        for (int i = 0; i < 64; i++) begin
            checks++;
            if (u_rf.r_q[i] !== '0) fail("regfile chua ve 0 sau clr");
        end

        if (errors == 0)
            $display("TB PASS (%0d kiem, %0d lenh MOVE + %0d KIMM, %0d nhip)", checks, n_move, 80, n_beat);
        else $fatal(1, "%0d loi / %0d kiem", errors, checks);
        $finish;
    end
endmodule
