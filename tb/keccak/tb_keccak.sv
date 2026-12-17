// Kiem keccak (P2.5, spec Keccak) voi bo vectors/block/keccak/cases.vec
// (NIST CAVP SHA3-256/512, SHAKE128/256 + bai theo cach core dung; dap an hashlib).
// - Bai chan: ab_valid / sq_ready luon 1, kiem so chu ky tu init toi sq_valid dau tien
//   dung bang thoi gian spec muc 5 (hap thu 1/word, PERM PC = 12 chu ky (D52), PAD 1-2).
// - Bai le: ab_valid, sq_ready bat tat ngau nhien.
// - Vat nhieu block (SHAKE do dai ra lon), word cuoi 1-4 byte, block day o word cuoi.
// - init giua phien (ABSORB, SQUEEZE, PERM), clr giua PERM -> A = 0 (K4), IDLE.
// - Dem block vat (D41): bai chan, vat nhieu block phai lien mach khi rate >= PC (hoan vi nen an
//   sau thoi gian doc dem): so chu ky vat = so word + (so block - 1) * max(0, PC - rate).
// - Vat 64 bit (D42): bai le dat sq_two ngau nhien khi sq_two_ok, kiem ca sq_hi.
// - Nap seed (D44): moi bai SHAKE256/SHAKE128 dai 33 hoac 34 byte chay them mot lan bang init + seed
//   (32 byte dau qua seed_data, 1-2 byte cuoi qua seed_imm); bai chan kiem sq_valid o chu ky PC + 1.
// - Bai do dai 0 byte bi bo: giao dien chi nhan ab_nb 1..4 (core khong bam chuoi rong).
// Loi co y (tb/keccak/neg.txt): +neg_tb, +neg_k1, +neg_seed
module tb_keccak;
    localparam int PC = 12;   // so chu ky mot hoan vi (2 vong/chu ky, D52)
    import mk_pkg::*;

    logic       clk = 1'b0, rst_n = 1'b0, clr = 1'b0, init = 1'b0;
    logic [1:0] kmode = '0;
    beat_t      ab_data = '0;
    logic [2:0] ab_nb = 3'd4;
    logic       ab_last = 1'b0, ab_valid = 1'b0, ab_ready;
    beat_t      sq_data;
    logic       sq_valid, sq_ready = 1'b0;
    beat_t      sq_hi;
    logic       sq_two_ok, sq_two = 1'b0;
    int         n_two = 0, n_seed = 0;
    logic       seed = 1'b0;
    logic [255:0] seed_data = '0;
    logic [15:0] seed_imm = '0;
    logic [1:0] seed_nb = '0;

    mk_keccak dut (.*);

    always #5 clk = ~clk;

    int errors = 0, checks = 0, n_case = 0, n_skip = 0, n_timed = 0, n_multi = 0;
    bit neg_tb = 1'b0;

    task automatic fail(input string what);
        errors++;
        if (errors < 20) $display("SAI: %s", what);
    endtask

    function automatic int rate_w(input int km);
        return (km == 0) ? 18 : (km == 3) ? 42 : 34;
    endfunction

    // so chu ky tu init (chu ky 0) toi sq_valid dau tien khi ab_valid luon 1 (spec muc 5)
    function automatic int exp_first(input int km, input int nbytes);
        int nw, rw, pos, t, nb;
        nw = (nbytes + 3) / 4;
        rw = rate_w(km);
        nb = nbytes - 4 * (nw - 1);
        t = 1;                     // chu ky sau init: ABSORB
        pos = 0;
        for (int i = 0; i < nw - 1; i++) begin
            t += 1;
            if (pos + 1 == rw) begin t += PC; pos = 0; end else pos++;
        end
        t += 1;                    // word cuoi
        if (nb < 4)              t += 1;          // PAD: 0x80
        else if (pos + 1 == rw)  t += PC + 2;     // PERM, PAD suffix + 0x80
        else                     t += 2;
        t += PC;                   // PERM cuoi
        return t;                  // chu ky (tinh tu init = 0) co sq_valid = 1 dau tien
    endfunction

    beat_t inw [], outw [];

    // chay mot bai: tra ve so chu ky tu init toi sq_valid dau tien
    task automatic run_case(input int km, input int nin, input int nout, input bit gaps, input string nm,
                            input bit use_seed = 1'b0);
        int nw, nwo, t, t_first, t_last, k;
        beat_t tw8;
        bit first;
        nw = (nin + 3) / 4;
        nwo = (nout + 3) / 4;
        kmode = 2'(km);
        init = 1'b1;
        if (use_seed) begin
            seed = 1'b1;
            for (int i = 0; i < 8; i++) seed_data[32*i +: 32] = inw[i];
            seed_nb  = 2'(nin - 32);
            tw8      = inw[8];                     // qua bien tam (Icarus: khong cat bit phan tu mang dong)
            seed_imm = (nin == 33) ? {8'd0, tw8[7:0]} : tw8[15:0];
        end
        @(negedge clk);
        init = 1'b0; seed = 1'b0; seed_data = '0; seed_imm = '0; seed_nb = '0;
        t = 1; t_first = -1;
        // hap thu (bo qua khi nap seed)
        k = use_seed ? nw : 0;
        while (k < nw) begin
            ab_valid = gaps ? 1'($urandom % 3 != 0) : 1'b1;
            ab_data  = inw[k];
            ab_last  = (k == nw - 1);
            ab_nb    = ab_last ? 3'(nin - 4 * (nw - 1)) : 3'd4;
            #1;
            if (ab_valid && ab_ready) k++;
            @(negedge clk); t++;
        end
        ab_valid = 1'b0; ab_last = 1'b0; ab_nb = 3'd4; ab_data = '0;
        // vat
        k = 0; first = 1'b1;
        while (k < nwo) begin
            sq_ready = gaps ? 1'($urandom % 3 != 0) : 1'b1;
            sq_two   = gaps && (k + 1 < nwo) && 1'($urandom % 2);
            #1;
            if (sq_two && !sq_two_ok) sq_two = 1'b0;   // chi lay 2 word khi dem con >= 2
            if (sq_valid && first) begin t_first = t; first = 1'b0; end
            if (sq_valid && sq_ready) begin
                beat_t m, e;
                int vb;
                vb = (k == nwo - 1) ? nout - 4 * k : 4;
                m = (vb == 4) ? 32'hFFFF_FFFF : (32'h1 << (8 * vb)) - 1;
                e = outw[k] ^ (neg_tb && n_case == 3 && k == 0 ? 32'h1 : 32'h0);
                checks++;
                if ((sq_data & m) !== (e & m))
                    fail($sformatf("%s word %0d: %h, ky vong %h", nm, k, sq_data, e));
                t_last = t;
                k++;
                if (sq_two) begin
                    vb = (k == nwo - 1) ? nout - 4 * k : 4;
                    m = (vb == 4) ? 32'hFFFF_FFFF : (32'h1 << (8 * vb)) - 1;
                    checks++; n_two++;
                    if ((sq_hi & m) !== (outw[k] & m))
                        fail($sformatf("%s word %0d (sq_hi): %h, ky vong %h", nm, k, sq_hi, outw[k]));
                    k++;
                end
            end
            @(negedge clk); t++;
            if (t > 200000) begin fail($sformatf("%s: treo", nm)); break; end
        end
        sq_ready = 1'b0; sq_two = 1'b0;
        if (!gaps) begin
            checks++;
            n_timed++;
            if (t_first != (use_seed ? PC + 1 : exp_first(km, nin)))
                fail($sformatf("%s: sq_valid dau o chu ky %0d, ky vong %0d (seed %0d)", nm, t_first,
                               use_seed ? PC + 1 : exp_first(km, nin), use_seed));
            begin
                int nblk, gap, expv;
                nblk = (nwo + rate_w(km) - 1) / rate_w(km);
                gap  = (PC > rate_w(km)) ? PC - rate_w(km) : 0;
                expv = nwo + (nblk - 1) * gap;
                checks++;
                if (t_last - t_first + 1 != expv)
                    fail($sformatf("%s: vat %0d word mat %0d chu ky, ky vong %0d (D41)", nm, nwo, t_last - t_first + 1, expv));
            end
        end
        if (nwo > rate_w(km)) n_multi++;
        n_case++;
    endtask

    task automatic suite();
        int fd, r, km, nin, nout, ni, no, idx;
        byte ch;
        string line;
        reg [8*64-1:0] nm;
        beat_t tw;
        fd = $fopen("vectors/block/keccak/cases.vec", "r");
        if (fd == 0) $fatal(1, "khong mo duoc vectors/block/keccak/cases.vec");
        idx = 0;
        while (!$feof(fd)) begin
            r = $fscanf(fd, " %c", ch);
            if (r != 1) break;
            if (ch == "#") begin r = $fgets(line, fd); continue; end
            r = $fscanf(fd, " %d %d %d %d %d %s", km, nin, nout, ni, no, nm);
            inw = new[ni + 1]; outw = new[no + 1];
            // doc qua bien tam (Icarus khong $fscanf thang vao phan tu mang dong)
            for (int i = 0; i < ni; i++) begin r = $fscanf(fd, " %h", tw); inw[i] = tw; end
            for (int i = 0; i < no; i++) begin r = $fscanf(fd, " %h", tw); outw[i] = tw; end
            if (nin == 0) begin n_skip++; idx++; continue; end
            run_case(km, nin, nout, idx % 2 == 1, $sformatf("%0s", nm));
            if (km >= 2 && (nin == 33 || nin == 34) && rate_w(km) > 9) begin
                run_case(km, nin, nout, idx % 2 == 1, $sformatf("%0s (seed)", nm), 1'b1);
                n_seed++;
            end
            idx++;
        end
        $fclose(fd);
    endtask

    // ab_ready / sq_valid khong duoc ha khi chua truyen (K3) - theo doi them o TB
    initial begin
        neg_tb = $test$plusargs("neg_tb");
        repeat (3) @(negedge clk);
        checks++;
        if (ab_ready !== 1'b0 || sq_valid !== 1'b0 || dut.a_q !== '0 || dut.sqb_q !== '0) fail("trang thai reset");
        rst_n = 1'b1;
        @(negedge clk);

        if ($test$plusargs("neg_seed")) begin
            kmode = 2'd3; init = 1'b1; seed = 1'b1; seed_nb = 2'd1; seed_imm = 16'h0102;  // imm[15:8] khac 0
            @(negedge clk);
        end
        if ($test$plusargs("neg_k1")) begin
            kmode = 2'd1; init = 1'b1; @(negedge clk); init = 1'b0;
            ab_valid = 1'b1; ab_data = 32'h0000_ff12; ab_nb = 3'd1; ab_last = 1'b1;   // byte 1 khac 0
            @(negedge clk);
        end

        suite();

        // ---- init giua phien va clr giua PERM
        inw = new[40]; outw = new[40];
        for (int i = 0; i < 40; i++) inw[i] = $urandom;
        kmode = 2'd3; init = 1'b1; @(negedge clk); init = 1'b0;
        ab_valid = 1'b1; ab_nb = 3'd4; ab_last = 1'b0;
        for (int i = 0; i < 10; i++) begin ab_data = inw[i]; @(negedge clk); end   // dang ABSORB
        ab_valid = 1'b0;
        // init lai: phai cho ket qua nhu phien moi (dung bai SHA3-256 "abc")
        inw[0] = 32'h00636261;
        outw[0] = 32'ha75d983a; outw[1] = 32'hb225e24f; outw[2] = 32'h2d175c04; outw[3] = 32'hbd90d36b;
        outw[4] = 32'h6e085f85; outw[5] = 32'h5b529d3e; outw[6] = 32'h45e2bf46; outw[7] = 32'h32154311;
        run_case(1, 3, 32, 1'b0, "init-giua-absorb");
        // dang SQUEEZE (con du lieu) -> init -> phien moi
        run_case(1, 3, 32, 1'b0, "init-giua-squeeze");
        // clr giua PERM
        kmode = 2'd2; init = 1'b1; @(negedge clk); init = 1'b0;
        ab_valid = 1'b1; ab_data = 32'h1234_5678; ab_nb = 3'd4; ab_last = 1'b1;
        @(negedge clk);
        ab_valid = 1'b0; ab_last = 1'b0;
        repeat (10) @(negedge clk);
        clr = 1'b1; @(negedge clk); clr = 1'b0;
        checks++;
        if (dut.a_q !== '0 || dut.sqb_q !== '0 || dut.sqn_q !== '0 || dut.bg_q !== 1'b0
            || ab_ready !== 1'b0 || sq_valid !== 1'b0) fail("clr: A/dem != 0 hoac chua ve IDLE (K4)");
        run_case(1, 3, 32, 1'b1, "sau-clr");

        if (errors == 0)
            $display("TB PASS (%0d kiem, %0d bai, %0d kiem thoi gian, %0d bai vat nhieu block, %0d lan vat 64 bit, %0d bai nap seed, bo %0d bai 0 byte)",
                     checks, n_case, n_timed, n_multi, n_two, n_seed, n_skip);
        else $fatal(1, "%0d loi / %0d kiem", errors, checks);
        $finish;
    end
endmodule
