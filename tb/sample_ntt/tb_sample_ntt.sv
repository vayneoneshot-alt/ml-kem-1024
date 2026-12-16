// Kiem sample_ntt (P2.6, spec Sampler muc 3).
// - Bo vectors/block/sampler (f0 = 0: luong XOF -> 64 word, dap an kyber-py; CCTV, ACVP,
//   Wycheproof "nhieu lan tu choi").
// - 400 luong ngau nhien, dap an tinh doc lap trong TB (Alg. 7): byte deu, byte lech len cao
//   (ti le tu choi lon), luong toan 0xFF xen ke.
// - Vao 64 bit (D42): in_two_ok = 1 khi con >= 2 word (bai le: tat ngau nhien de thu nhanh 1 word).
// - Nhip: bai chan in_valid = so_ready = 1; bai le bat tat ngau nhien; mot so bai so_ready
//   tat lau (CF, BB day). Kiem: 64 word dung thu tu, done cung chu ky truyen word 63,
//   khong doc qua so word da cap, ve ranh va xoa BB/CF sau done.
// - clr giua lenh (SM5).
// Loi co y (tb/sample_ntt/neg.txt): +neg_tb, +neg_restart
module tb_sample_ntt;
    import mk_pkg::*;

    localparam int QI = int'(Q);
    localparam int MAXW = 2048;

    logic  clk = 1'b0, rst_n = 1'b0, clr = 1'b0, start = 1'b0;
    logic  done;
    beat_t in_data = '0;
    logic  in_valid = 1'b0, in_ready;
    beat_t in_hi = '0;
    logic  in_two_ok = 1'b0, in_two;
    word_t so_data;
    logic  so_valid, so_ready = 1'b0;

    mk_sample_ntt dut (.*);

    always #5 clk = ~clk;

    int errors = 0, checks = 0, n_case = 0, n_vec = 0, extra_max = 0, cyc_max = 0, cyc_min = 1 << 30;
    bit neg_tb = 1'b0;

    task automatic fail(input string what);
        errors++;
        if (errors < 20) $display("SAI: %s", what);
    endtask

    beat_t inw [MAXW];
    word_t outw [64];
    int    n_in, n_used;

    // tham chieu Alg. 7; tra so word vao can doc (-1 neu khong du)
    function automatic int ref_sample(input int nwords);
        int j, p, nb;
        byte unsigned c0, c1, c2;
        int d1, d2;
        coef_t cf [256];
        j = 0; p = 0; nb = 4 * nwords;
        while (j < 256) begin
            if (p + 3 > nb) return -1;
            c0 = inw[p / 4][8*(p % 4) +: 8];
            c1 = inw[(p + 1) / 4][8*((p + 1) % 4) +: 8];
            c2 = inw[(p + 2) / 4][8*((p + 2) % 4) +: 8];
            p += 3;
            d1 = int'(c0) + 256 * (int'(c1) % 16);
            d2 = int'(c1) / 16 + 16 * int'(c2);
            if (d1 < QI) begin cf[j] = coef_t'(d1); j++; end
            if (d2 < QI && j < 256) begin cf[j] = coef_t'(d2); j++; end
        end
        for (int w = 0; w < 64; w++) outw[w] = {cf[4*w+3], cf[4*w+2], cf[4*w+1], cf[4*w]};
        return (p + 3) / 4;
    endfunction

    // mode: 0 deu, 1 ngau nhien, 2 so_ready tat lau
    task automatic run_case(input int mode, input string nm);
        int k, wo, t, t_done;
        bit stall;
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;
        k = 0; wo = 0; t = 0; t_done = -1;
        while (t_done < 0) begin
            in_valid = (k < n_in) && (mode == 1 ? 1'($urandom % 4 != 0) : 1'b1);
            in_data  = (k < n_in) ? inw[k] : 32'hDEAD_BEEF;
            in_two_ok = in_valid && (k + 1 < n_in) && (mode == 1 ? 1'($urandom % 3 != 0) : 1'b1);
            in_hi    = in_two_ok ? inw[k + 1] : 32'hDEAD_BEEF;
            stall    = (mode == 2) && (t % 64 < 40);
            so_ready = mode == 1 ? 1'($urandom % 3 != 0) : !stall;
            #1;
            if (in_two && !in_two_ok) fail($sformatf("%s: in_two khi in_two_ok = 0", nm));
            if (in_valid && in_ready) k += in_two ? 2 : 1;
            if (so_valid && so_ready) begin
                word_t e;
                e = outw[wo] ^ ((neg_tb && n_case == 7 && wo == 9) ? 48'h1 : 48'h0);
                checks++;
                if (so_data !== e) fail($sformatf("%s word %0d: %h, ky vong %h", nm, wo, so_data, e));
                checks++;
                if (done !== (wo == 63)) fail($sformatf("%s: done = %b o word %0d", nm, done, wo));
                if (wo == 63) t_done = t;
                wo++;
            end else begin
                checks++;
                if (done !== 1'b0) fail($sformatf("%s: done khi khong truyen", nm));
            end
            @(negedge clk); t++;
            if (t > 20000) begin fail($sformatf("%s: treo (nhan %0d / %0d word vao, ra %0d)", nm, k, n_in, wo)); break; end
        end
        in_valid = 1'b0; in_two_ok = 1'b0; so_ready = 1'b0;
        checks += 3;
        if (k < n_used) fail($sformatf("%s: chi doc %0d word, can %0d", nm, k, n_used));
        if (k - n_used > extra_max) extra_max = k - n_used;
        if (in_ready !== 1'b0 || so_valid !== 1'b0)
            fail($sformatf("%s: chua ve ranh", nm));
        if (dut.bcnt_q != '0 || dut.cfcnt_q != '0 || dut.bb_q != '0 || dut.cf_q != '0 || dut.jcnt_q != '0)
            fail($sformatf("%s: BB/CF chua xoa sau done", nm));
        if (mode == 0) begin
            if (t_done > cyc_max) cyc_max = t_done;
            if (t_done < cyc_min) cyc_min = t_done;
        end
        n_case++;
    endtask

    task automatic suite();
        int fd, r, f0, f1, f2, ni, no, idx, nu;
        byte ch;
        string line;
        reg [8*64-1:0] nm;
        beat_t tmp;
        word_t ow [64];
        fd = $fopen("vectors/block/sampler/cases.vec", "r");
        if (fd == 0) $fatal(1, "khong mo duoc vectors/block/sampler/cases.vec");
        idx = 0;
        while (!$feof(fd)) begin
            r = $fscanf(fd, " %c", ch);
            if (r != 1) break;
            if (ch == "#") begin r = $fgets(line, fd); continue; end
            r = $fscanf(fd, " %d %d %d %d %d %s", f0, f1, f2, ni, no, nm);
            if (f0 == 0) begin
                for (int i = 0; i < ni; i++) r = $fscanf(fd, " %h", inw[i]);
                for (int i = 0; i < no; i++) r = $fscanf(fd, " %h", ow[i]);
                n_in = ni;
                nu = ref_sample(ni);
                checks += 1 + 64;
                if (nu != f1) fail($sformatf("tham chieu TB: %0s can %0d word, vector ghi %0d", nm, nu, f1));
                for (int w = 0; w < 64; w++) if (ow[w] !== outw[w]) fail($sformatf("tham chieu TB lech vector %0s", nm));
                n_used = f1;
                run_case(idx % 3, $sformatf("%0s", nm));
                n_vec++;
                idx++;
            end else begin
                for (int i = 0; i < ni + no; i++) r = $fscanf(fd, " %h", tmp);
            end
        end
        $fclose(fd);
    endtask

    task automatic rand_case(input int i);
        for (int k = 0; k < MAXW; k++) begin
            case (i % 5)
                0, 1: inw[k] = $urandom;
                2: inw[k] = $urandom | 32'hF0F0_F0F0;                 // d >= q thuong xuyen
                3: inw[k] = $urandom | 32'hE0E0_E0E0;
                default: inw[k] = (($urandom % 4) == 0) ? $urandom : 32'hFFFF_FFFF;
            endcase
        end
        n_in = MAXW;
        n_used = ref_sample(MAXW);
        if (n_used < 0) $fatal(1, "luong ngau nhien khong du");
        n_in = n_used + int'($urandom % 9);                          // cap them 0..8 word
        run_case(i % 3, $sformatf("ngau-nhien-%0d", i));
    endtask

    initial begin
        neg_tb = $test$plusargs("neg_tb");
        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);

        if ($test$plusargs("neg_restart")) begin
            start = 1'b1; @(negedge clk); start = 1'b0; @(negedge clk);
            start = 1'b1; @(negedge clk); start = 1'b0;
        end

        suite();
        for (int i = 0; i < 400; i++) rand_case(i);

        // ---- clr giua lenh (SM5)
        for (int stop = 1; stop < 200; stop += 23) begin
            start = 1'b1; @(negedge clk); start = 1'b0;
            in_valid = 1'b1; in_two_ok = 1'b1; so_ready = 1'b1;
            for (int k = 0; k < stop; k++) begin in_data = $urandom; in_hi = $urandom; @(negedge clk); end
            in_valid = 1'b0; in_two_ok = 1'b0; so_ready = 1'b0;
            clr = 1'b1; @(negedge clk); clr = 1'b0;
            checks++;
            if (dut.act_q || dut.bb_q != '0 || dut.bcnt_q != '0 || dut.cf_q != '0 || dut.cfcnt_q != '0
                || dut.jcnt_q != '0 || dut.wcnt_q != '0 || in_ready || so_valid)
                fail($sformatf("clr sau %0d chu ky: thanh ghi chua ve 0 (SM5)", stop));
            rand_case(stop);
        end

        if (errors == 0)
            $display("TB PASS (%0d kiem, %0d bai: %0d vector + ngau nhien + clr; doc thua toi da %0d word; nhip deu %0d..%0d chu ky)",
                     checks, n_case, n_vec, extra_max, cyc_min, cyc_max);
        else $fatal(1, "%0d loi / %0d kiem", errors, checks);
        $finish;
    end
endmodule
