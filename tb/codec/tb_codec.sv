// Kiem codec (P2.7, spec Codec).
// - Bo vectors/block/codec (131 bai, dap an kyber-py): vet can 4096 gia tri DEC12 (chk 0/1),
//   2^11 gia tri DD11, moi gia tri DD5/DD1, moi x < q cho ENC12/CE11/CE5/CE1.
// - 50 bai ngau nhien moi cop, dap an tinh doc lap trong TB bang cong thuc lam tron khac spec:
//   Compress_d(x) = ((x << (d+1)) + q) / 2q mod 2^d,  Decompress_d(y) = (2qy + 2^d) / 2^(d+1).
// - Bo nho mo hinh trong TB (doc tre 1). Bai chan: luong khong chan, kiem so chu ky tu start toi done
//   bang nhau voi moi bai cung cop (C5, spec 5.4). Bai le: ci_valid / co_ready ngau nhien.
// - Moi bai: 64 word dung thu tu, slot ngau nhien, so xung err = so word co gia tri >= q (DEC12, chk),
//   done mot lan, dung luc; ve ranh. clr giua lenh (C6).
// Loi co y (tb/codec/neg.txt): +neg_tb, +neg_restart, +neg_cop
module tb_codec;
    import mk_pkg::*;

    localparam int QI = int'(Q);

    logic       clk = 1'b0, rst_n = 1'b0, clr = 1'b0, start = 1'b0, chk = 1'b0;
    logic [3:0] cop = '0;
    slot_t      slot = '0;
    logic       done, err;
    beat_t      ci_data = '0;
    logic       ci_valid = 1'b0, ci_ready;
    beat_t      co_data;
    logic       co_valid, co_ready = 1'b0;
    logic       r0_en;
    slot_t      r0_slot;
    widx_t      r0_w;
    word_t      r0_data = '0;
    logic       w0_en;
    slot_t      w0_slot;
    widx_t      w0_w;
    word_t      w0_data;

    mk_codec dut (.*);

    always #5 clk = ~clk;

    int errors = 0, checks = 0, n_case = 0, n_vec = 0;
    bit neg_tb = 1'b0;
    int t_ref [16];
    initial foreach (t_ref[i]) t_ref[i] = -1;

    task automatic fail(input string what);
        errors++;
        if (errors < 20) $display("SAI: %s", what);
    endtask

    // ------------------------------------------------------------ bo nho mo hinh, theo doi
    word_t mem [16][64];
    int    cyc = 0, s_cyc = 0, n_wr = 0, n_rd = 0, n_err = 0, n_done = 0, done_cyc = -1, bad_ord = 0;
    word_t wr_dat [64];
    always @(posedge clk) begin
        if (r0_en) r0_data <= mem[r0_slot][r0_w];
        if (start) begin
            s_cyc <= cyc; n_wr <= 0; n_rd <= 0; n_err <= 0; n_done <= 0; done_cyc <= -1; bad_ord <= 0;
        end else begin
            if (w0_en) begin
                if (int'(w0_w) != n_wr || w0_slot != slot) bad_ord <= bad_ord + 1;
                if (n_wr < 64) wr_dat[n_wr] <= w0_data;
                n_wr <= n_wr + 1;
            end
            if (r0_en) begin
                if (int'(r0_w) != n_rd || r0_slot != slot) bad_ord <= bad_ord + 1;
                n_rd <= n_rd + 1;
            end
            if (err) n_err <= n_err + 1;
            if (done) begin n_done <= n_done + 1; done_cyc <= cyc; end
        end
        cyc <= cyc + 1;
    end

    // ------------------------------------------------------------ tham chieu doc lap
    function automatic int dbits(input int c);
        case (c % 4)
            0: return 12;
            1: return 11;
            2: return 5;
            default: return 1;
        endcase
    endfunction

    beat_t inw [96], outw [96];     // nhip hoac word 48 bit (chung mang, rong 48 bit khi can)
    word_t inp [64], outp [64];
    int    nbeat, exp_err;

    // ma hoa: outw[] tu inp[]
    task automatic ref_enc(input int c);
        logic [3071:0] bits;
        int d;
        d = dbits(c);
        bits = '0;
        for (int i = 0; i < 256; i++) begin
            int x, y;
            x = int'(inp[i / 4][12*(i % 4) +: 12]);
            y = (d == 12) ? x : (((x << (d + 1)) + QI) / (2 * QI)) % (1 << d);
            for (int j = 0; j < d; j++) bits[i * d + j] = 1'(y >> j);
        end
        nbeat = 8 * d;
        for (int n = 0; n < nbeat; n++) outw[n] = bits[32*n +: 32];
    endtask

    // giai ma: outp[] tu inw[]; exp_err = so word co gia tri >= q (DEC12)
    task automatic ref_dec(input int c);
        logic [3071:0] bits;
        int d;
        d = dbits(c);
        nbeat = 8 * d;
        bits = '0;
        for (int n = 0; n < nbeat; n++) bits[32*n +: 32] = inw[n];
        exp_err = 0;
        for (int w = 0; w < 64; w++) begin
            bit bigw;
            bigw = 0;
            for (int l = 0; l < 4; l++) begin
                int i, y, x;
                i = 4 * w + l; y = 0;
                for (int j = 0; j < d; j++) y = y | (int'(bits[i * d + j]) << j);
                if (d == 12) begin x = y % QI; if (y >= QI) bigw = 1; end
                else x = (2 * QI * y + (1 << d)) / (1 << (d + 1));
                outp[w][12*l +: 12] = coef_t'(x);
            end
            if (bigw) exp_err++;
        end
    endtask

    // ------------------------------------------------------------ chay mot bai
    task automatic run_case(input int c, input bit vchk, input bit gaps, input string nm);
        int k, t;
        slot_t sl;
        bit enc;
        enc = c >= 8;
        sl = slot_t'($urandom);
        if (enc) for (int w = 0; w < 64; w++) mem[sl][w] = inp[w];
        cop = 4'(c); chk = vchk; slot = sl; start = 1'b1;
        @(negedge clk);
        start = 1'b0;
        k = 0; t = 0;
        while (n_done == 0) begin
            if (!enc) begin
                ci_valid = (k < nbeat) && (gaps ? 1'($urandom % 3 != 0) : 1'b1);
                ci_data  = (k < nbeat) ? inw[k] : 32'hDEAD_BEEF;
                #1;
                if (ci_valid && ci_ready) k++;
            end else begin
                co_ready = gaps ? 1'($urandom % 3 != 0) : 1'b1;
                #1;
                if (co_valid && co_ready) begin
                    beat_t e;
                    e = outw[k] ^ ((neg_tb && n_case == 11 && k == 3) ? 32'h10 : 32'h0);
                    checks++;
                    if (k >= nbeat || co_data !== e)
                        fail($sformatf("%s nhip %0d: %h, ky vong %h", nm, k, co_data, e));
                    k++;
                end
            end
            @(negedge clk); t++;
            if (t > 3000) begin fail($sformatf("%s: treo", nm)); break; end
        end
        ci_valid = 1'b0; co_ready = 1'b0;
        @(negedge clk);
        checks += 4;
        if (n_done != 1) fail($sformatf("%s: %0d xung done", nm, n_done));
        if (k != nbeat) fail($sformatf("%s: %0d nhip, ky vong %0d", nm, k, nbeat));
        if (bad_ord != 0) fail($sformatf("%s: %0d lan doc/ghi sai dia chi", nm, bad_ord));
        if (enc ? (n_rd != 64 || n_wr != 0) : (n_wr != 64 || n_rd != 0))
            fail($sformatf("%s: %0d lan doc, %0d lan ghi", nm, n_rd, n_wr));
        if (!enc) begin
            for (int w = 0; w < 64; w++) begin
                word_t e;
                e = outp[w] ^ ((neg_tb && n_case == 11 && w == 3) ? 48'h1 : 48'h0);
                checks++;
                if (wr_dat[w] !== e) fail($sformatf("%s word %0d: %h, ky vong %h", nm, w, wr_dat[w], e));
            end
            checks++;
            if (n_err != ((c == 0 && vchk) ? exp_err : 0))
                fail($sformatf("%s: %0d xung err, ky vong %0d", nm, n_err, (c == 0 && vchk) ? exp_err : 0));
        end
        checks++;
        if (ci_ready || co_valid || r0_en || w0_en || dut.cnt_q != '0 || dut.buf_q != '0)
            fail($sformatf("%s: chua ve ranh", nm));
        if (!gaps) begin
            checks++;
            if (t_ref[c] < 0) t_ref[c] = done_cyc - s_cyc;
            else if (done_cyc - s_cyc != t_ref[c])
                fail($sformatf("%s: %0d chu ky, bai truoc cung cop %0d (C5)", nm, done_cyc - s_cyc, t_ref[c]));
        end
        n_case++;
    endtask

    task automatic suite();
        int fd, r, f0, f1, f2, ni, no, idx;
        byte ch;
        string line;
        reg [8*64-1:0] nm;
        logic [47:0] v;
        fd = $fopen("vectors/block/codec/cases.vec", "r");
        if (fd == 0) $fatal(1, "khong mo duoc vectors/block/codec/cases.vec");
        idx = 0;
        while (!$feof(fd)) begin
            r = $fscanf(fd, " %c", ch);
            if (r != 1) break;
            if (ch == "#") begin r = $fgets(line, fd); continue; end
            r = $fscanf(fd, " %d %d %d %d %d %s", f0, f1, f2, ni, no, nm);
            if (f0 >= 8) begin
                for (int i = 0; i < ni; i++) begin r = $fscanf(fd, " %h", v); inp[i] = v; end
                ref_enc(f0);
                for (int i = 0; i < no; i++) begin
                    r = $fscanf(fd, " %h", v);
                    checks++;
                    if (beat_t'(v) !== outw[i]) fail($sformatf("tham chieu TB lech vector %0s nhip %0d", nm, i));
                end
            end else begin
                for (int i = 0; i < ni; i++) begin r = $fscanf(fd, " %h", v); inw[i] = beat_t'(v); end
                ref_dec(f0);
                checks++;
                if ((f0 == 0 && f1 == 1 && exp_err > 0) != (f2 != 0)) fail($sformatf("tham chieu TB: err lech vector %0s", nm));
                for (int i = 0; i < no; i++) begin
                    r = $fscanf(fd, " %h", v);
                    checks++;
                    if (v !== outp[i]) fail($sformatf("tham chieu TB lech vector %0s word %0d", nm, i));
                end
            end
            run_case(f0, f1 != 0, idx % 2 == 1, $sformatf("%0s", nm));
            n_vec++;
            idx++;
        end
        $fclose(fd);
    endtask

    task automatic rand_case(input int c, input int i);
        if (c >= 8) begin
            for (int w = 0; w < 64; w++)
                for (int l = 0; l < 4; l++)
                    inp[w][12*l +: 12] = coef_t'((i % 5 == 4) ? QI - 1 - ($urandom % 3) : $urandom % QI);
            ref_enc(c);
        end else begin
            for (int n = 0; n < 96; n++) inw[n] = (c == 0 && i % 4 == 3) ? ($urandom | 32'hC00C_00C0) : $urandom;
            ref_dec(c);
        end
        run_case(c, (c == 0) && (i % 2 == 0), i % 3 == 1, $sformatf("ngau-nhien-cop%0d-%0d", c, i));
    endtask

    int cops [8] = '{0, 1, 2, 3, 8, 9, 10, 11};

    initial begin
        neg_tb = $test$plusargs("neg_tb");
        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);

        if ($test$plusargs("neg_restart")) begin
            cop = 4'd8; start = 1'b1; @(negedge clk); start = 1'b0; @(negedge clk);
            start = 1'b1; @(negedge clk); start = 1'b0;
        end
        if ($test$plusargs("neg_cop")) begin
            cop = 4'd4; start = 1'b1; @(negedge clk); start = 1'b0;
        end

        suite();
        foreach (cops[j]) for (int i = 0; i < 50; i++) rand_case(cops[j], i);

        // ---- clr giua lenh (C6), ca hai chieu
        foreach (cops[j]) begin
            cop = 4'(cops[j]); slot = 4'd5; start = 1'b1; @(negedge clk); start = 1'b0;
            ci_valid = 1'b1; co_ready = 1'b0; ci_data = $urandom;
            repeat (5 + j) @(negedge clk);
            ci_valid = 1'b0;
            clr = 1'b1; @(negedge clk); clr = 1'b0;
            checks++;
            if (dut.act_q || dut.buf_q != '0 || dut.cnt_q != '0 || dut.wc_q != '0 || dut.bc_q != '0
                || dut.pend_q || ci_ready || co_valid)
                fail($sformatf("clr giua cop %0d: thanh ghi chua ve 0 (C6)", cops[j]));
            rand_case(cops[j], 100 + j);
        end

        if (errors == 0) begin
            $display("TB PASS (%0d kiem, %0d bai: %0d vector + ngau nhien + clr)", checks, n_case, n_vec);
            $display("  chu ky start -> done khi luong khong chan: DEC12 %0d, DD11 %0d, DD5 %0d, DD1 %0d, ENC12 %0d, CE11 %0d, CE5 %0d, CE1 %0d",
                     t_ref[0], t_ref[1], t_ref[2], t_ref[3], t_ref[8], t_ref[9], t_ref[10], t_ref[11]);
        end else $fatal(1, "%0d loi / %0d kiem", errors, checks);
        $finish;
    end
endmodule
