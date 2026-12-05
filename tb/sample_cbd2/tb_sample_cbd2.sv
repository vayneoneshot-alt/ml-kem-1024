// Kiem sample_cbd2 (P2.6, spec Sampler muc 2).
// - Bo vectors/block/sampler (f0 = 1: 32 word PRF -> 64 word he so, dap an kyber-py).
// - 300 bai ngau nhien, dap an tinh doc lap trong TB (CBD2 tu nibble).
// - Bai chan: in_valid luon 1, kiem thoi gian tung chu ky: ghi word k o S+2+k, done o S+65 (SM4).
// - Bai le: in_valid bat tat ngau nhien. Moi bai: slot ngau nhien, ghi dung 64 word theo thu tu (SM1).
// - clr giua lenh: moi thanh ghi ve 0 (SM5), roi chay bai moi.
// Loi co y (tb/sample_cbd2/neg.txt): +neg_tb, +neg_restart
module tb_sample_cbd2;
    import mk_pkg::*;

    localparam int QI = int'(Q);

    logic  clk = 1'b0, rst_n = 1'b0, clr = 1'b0, start = 1'b0;
    slot_t slot = '0;
    logic  done;
    beat_t in_data = '0;
    logic  in_valid = 1'b0, in_ready;
    logic  w0_en;
    slot_t w0_slot;
    widx_t w0_w;
    word_t w0_data;

    mk_sample_cbd2 dut (.*);

    always #5 clk = ~clk;

    int errors = 0, checks = 0, n_case = 0, n_timed = 0;
    bit neg_tb = 1'b0;

    task automatic fail(input string what);
        errors++;
        if (errors < 20) $display("SAI: %s", what);
    endtask

    // ------------------------------------------------------------ theo doi ghi, done
    int    cyc = 0, s_cyc = 0, n_wr = 0, done_cyc = -1, n_done = 0;
    int    wr_cyc [64];
    word_t wr_dat [64];
    int    wr_adr [64];
    slot_t wr_slot [64];
    always @(posedge clk) begin
        if (start) begin s_cyc <= cyc; n_wr <= 0; n_done <= 0; done_cyc <= -1; end
        else begin
            if (w0_en) begin
                if (n_wr < 64) begin
                    wr_cyc[n_wr] <= cyc; wr_dat[n_wr] <= w0_data; wr_adr[n_wr] <= int'(w0_w);
                    wr_slot[n_wr] <= w0_slot;
                end
                n_wr <= n_wr + 1;
            end
            if (done) begin done_cyc <= cyc; n_done <= n_done + 1; end
        end
        cyc <= cyc + 1;
    end

    beat_t inw [32];
    word_t outw [64];

    function automatic word_t ref_word(input beat_t v, input int h);
        word_t r;
        for (int l = 0; l < 4; l++) begin
            int t, f;
            t = 4 * h + l;
            f = int'(v[4*t]) + int'(v[4*t+1]) - int'(v[4*t+2]) - int'(v[4*t+3]);
            r[12*l +: 12] = coef_t'((f + QI) % QI);
        end
        return r;
    endfunction

    task automatic run_case(input bit gaps, input string nm);
        int k;
        slot_t sl;
        sl = slot_t'($urandom);
        slot = sl; start = 1'b1;
        @(negedge clk);
        start = 1'b0;
        k = 0;
        while (n_done == 0) begin
            in_valid = (k < 32) && (gaps ? 1'($urandom % 3 != 0) : 1'b1);
            in_data  = (k < 32) ? inw[k] : 32'hDEAD_BEEF;
            #1;
            if (in_valid && in_ready) k++;
            @(negedge clk);
            if (cyc - s_cyc > 2000) begin fail($sformatf("%s: treo", nm)); break; end
        end
        in_valid = 1'b0;
        repeat (2) @(negedge clk);
        checks += 3;
        if (n_wr != 64) fail($sformatf("%s: %0d lan ghi", nm, n_wr));
        if (n_done != 1) fail($sformatf("%s: %0d xung done", nm, n_done));
        if (k != 32) fail($sformatf("%s: nhan %0d word", nm, k));
        for (int w = 0; w < 64 && w < n_wr; w++) begin
            word_t e;
            e = outw[w] ^ ((neg_tb && n_case == 5 && w == 7) ? 48'h1 : 48'h0);
            checks++;
            if (wr_adr[w] != w || wr_slot[w] != sl || wr_dat[w] !== e)
                fail($sformatf("%s lan ghi %0d: slot %0d w %0d %h, ky vong slot %0d w %0d %h",
                               nm, w, wr_slot[w], wr_adr[w], wr_dat[w], sl, w, e));
        end
        if (!gaps) begin
            n_timed++;
            for (int w = 0; w < 64; w++) begin
                checks++;
                if (wr_cyc[w] != s_cyc + 2 + w)
                    fail($sformatf("%s: ghi word %0d o S+%0d, ky vong S+%0d", nm, w, wr_cyc[w] - s_cyc, 2 + w));
            end
            checks++;
            if (done_cyc != s_cyc + 65) fail($sformatf("%s: done o S+%0d, ky vong S+65", nm, done_cyc - s_cyc));
        end
        checks++;
        if (in_ready !== 1'b0 || w0_en !== 1'b0) fail($sformatf("%s: chua ve ranh", nm));
        n_case++;
    endtask

    int n_vec = 0;
    task automatic suite();
        int fd, r, f0, f1, f2, ni, no, idx;
        byte ch;
        string line;
        reg [8*64-1:0] nm;
        beat_t tmp;
        fd = $fopen("vectors/block/sampler/cases.vec", "r");
        if (fd == 0) $fatal(1, "khong mo duoc vectors/block/sampler/cases.vec");
        idx = 0;
        while (!$feof(fd)) begin
            r = $fscanf(fd, " %c", ch);
            if (r != 1) break;
            if (ch == "#") begin r = $fgets(line, fd); continue; end
            r = $fscanf(fd, " %d %d %d %d %d %s", f0, f1, f2, ni, no, nm);
            if (f0 == 1) begin
                for (int i = 0; i < ni; i++) r = $fscanf(fd, " %h", inw[i]);
                for (int i = 0; i < no; i++) r = $fscanf(fd, " %h", outw[i]);
                // doi chieu dap an kyber-py voi tham chieu trong TB
                for (int i = 0; i < 64; i++) begin
                    checks++;
                    if (ref_word(inw[i / 2], i % 2) !== outw[i]) fail($sformatf("tham chieu TB lech vector %0s", nm));
                end
                run_case(idx % 2 == 1, $sformatf("%0s", nm));
                n_vec++;
                idx++;
            end else begin
                for (int i = 0; i < ni + no; i++) r = $fscanf(fd, " %h", tmp);
            end
        end
        $fclose(fd);
    endtask

    task automatic rand_case(input int i);
        for (int k = 0; k < 32; k++) begin
            case (i % 4)
                0: inw[k] = $urandom;
                1: inw[k] = (i % 8 == 1) ? 32'h0 : 32'hFFFF_FFFF;
                2: inw[k] = $urandom & $urandom;      // nhieu bit 0
                default: inw[k] = $urandom | $urandom;
            endcase
        end
        for (int w = 0; w < 64; w++) outw[w] = ref_word(inw[w / 2], w % 2);
        run_case(i % 2 == 1, $sformatf("ngau-nhien-%0d", i));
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
        for (int i = 0; i < 300; i++) rand_case(i);

        // ---- clr giua lenh (SM5)
        for (int stop = 0; stop < 40; stop += 7) begin
            slot = 4'd3; start = 1'b1; @(negedge clk); start = 1'b0;
            in_valid = 1'b1;
            for (int k = 0; k < stop; k++) begin in_data = $urandom; @(negedge clk); end
            in_valid = 1'b0;
            clr = 1'b1; @(negedge clk); clr = 1'b0;
            checks++;
            if (dut.act_q || dut.hold_q != '0 || dut.hv_q || dut.half_q || dut.iw_q != '0 || dut.rcnt_q != '0
                || in_ready || w0_en)
                fail($sformatf("clr sau %0d chu ky: thanh ghi chua ve 0 (SM5)", stop));
            rand_case(stop);
        end

        if (errors == 0)
            $display("TB PASS (%0d kiem, %0d bai: %0d vector + ngau nhien + clr, %0d bai kiem thoi gian)",
                     checks, n_case, n_vec, n_timed);
        else $fatal(1, "%0d loi / %0d kiem", errors, checks);
        $finish;
    end
endmodule
