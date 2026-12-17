// tb_mlkem_top: kiem ca core qua giao dien ngoai (Spec_Top 3, 10.3).
// Doc vectors/<bo>/cases.vec (model/vecio.py: "@ op status 0 nin nout ten" + nhip vao + nhip ra),
// day luong vao, so tung nhip ra, so status, so nhip vao/ra, done dung 1 chu ky.
// Plusarg:
//   +suite=<bo>   bo vector (mac dinh smoke)       +only=<ten>  chi chay bai co ten nay
//   +max=<n>      chay toi da n bai                 +rand        in_valid/out_ready ngau nhien
//   +seed=<n>     hat giong cho +rand               +maxfail=<n> dung sau n bai sai (mac dinh 5)
//   +rst_test     truoc moi bai: chay op roi keo rst_n o thoi diem ngau nhien (co khi ca luc dang tu
//                 xoa), kiem cong ra theo bang 3.6, CLEAR_LEN + 1 = 17 chu ky tu xoa (D55; truoc 513), start bi bo qua, hai RAM = 0;
//                 sau do chay lai bai day du (P3.6)
//   +s5=<n>       moi Decaps dk hop le: chay lai n lan voi 1 bit ngau nhien cua c bi dao; so chu ky
//                 phai bang dung lan dau, status = 0, 8 nhip ra khac K (S5, P4.2)
//   +stride=<n>   chi chay bai thu 0, n, 2n, ... cua bo (tap con cho Icarus)
//   +prof         chia so chu ky moi op theo loai lenh microcode dang cho (P5.3); in trung binh
// Sau moi done (chu ky D+1) kiem S4/S7: hai bank poly_mem, c_buf (ca thanh ghi doc), regfile, trang
// thai Keccak, neq, ekerr/dkerr, thanh ghi du lieu cua codec, sampler, poly_alu deu bang 0 (P4.3).
// Tu chu ky sau canh reset dau tien: cong ra va co khong duoc X/Z (P4.4, co y nghia tren Icarus).
// +rand: moi bai chon ngau nhien muc chan cua in_valid va out_ready (0, 10, 50, 90 %), them doan chan
// dai toi 300 chu ky (P3.5).
// Ngoai khoang op can du lieu, testbench van dua in_valid = 1 voi du lieu rac: core nhan
// them nhip nao la loi (Spec_Top 3.3 muc 4, 3.4).
module tb_mlkem_top;
    import mk_pkg::*;

    localparam int MAXW   = 1184;
    localparam int TMO    = 400000;    // chu ky toi da moi op

    logic clk = 1'b0, rst_n = 1'b0;
    logic start = 1'b0;
    logic [2:0] op = 3'd0;
    logic busy, done;
    logic [2:0] status;
    beat_t in_data = '0, out_data;
    logic in_valid = 1'b0, in_ready, out_valid, out_ready = 1'b0;

    mk_mlkem_top dut (
        .clk, .rst_n, .start, .op, .busy, .done, .status,
        .in_data, .in_valid, .in_ready, .out_data, .out_valid, .out_ready
    );

    always #5 clk = ~clk;

    // ------------------------------------------------------------ du lieu bai hien tai
    beat_t inw [MAXW];
    beat_t outw[MAXW];
    int    nin, nout;          // so nhip ky vong
    int    ip, oq;             // so nhip da vao / da ra
    bit    active;             // dang chay op (tu start toi done)
    bit    rnd;
    int    errs_case;          // so loi trong bai hien tai
    int    cyc;
    string cur;
    int    n_case, n_fail, n_pass;
    int    p_in, p_out;        // % chu ky chan (+rand)
    bit    nocmp = 1'b0;       // S5: khong so gia tri nhip ra, chi dem nhip khac
    int    n_diff;
    int    last_cyc;           // so chu ky cua bai vua chay
    bit    seen_rst = 1'b0;
    int    stall_in, stall_out;

    always @(posedge clk) cyc <= cyc + 1;

    task automatic err(input string what);
        if (errs_case < 10) $display("  LOI [%0s] chu ky %0d: %0s", cur, cyc, what);
        errs_case++;
        if (!active) n_fail++;     // loi giua hai bai
    endtask

    // ------------------------------------------------------------ luong vao
    always @(posedge clk) begin
        if (in_valid && in_ready) begin
            if (!active || ip >= nin) err($sformatf("core nhan nhip vao thua (ip=%0d, nin=%0d)", ip, nin));
            ip = ip + 1;
        end
        if (!rst_n) begin
            in_valid <= 1'b0;
        end else if (active && ip < nin) begin
            if (rnd && stall_in > 0) stall_in = stall_in - 1;
            else if (rnd && ($urandom % 400) == 0) stall_in = $urandom % 300;
            if (!rnd || (stall_in == 0 && 32'($urandom % 100) >= 32'(p_in))) begin
                in_valid <= 1'b1;
                in_data  <= inw[ip];
            end else begin
                in_valid <= 1'b0;
                in_data  <= 32'hBAD0_0000;
            end
        end else begin
            // du lieu rac: core khong duoc nhan
            in_valid <= 1'b1;
            in_data  <= 32'hDEAD_BEEF;
        end
    end

    // ------------------------------------------------------------ luong ra
    beat_t prev_od;
    bit    prev_stall;
    always @(posedge clk) begin
        if (rst_n) begin
            if (prev_stall && !out_valid) err("ha out_valid truoc khi nhip duoc nhan (3.4)");
            if (prev_stall && out_valid && out_data !== prev_od) err("doi out_data khi chua duoc nhan (3.4)");
        end
        if (rst_n && out_valid && out_ready) begin
            if (!active || oq >= nout) err($sformatf("nhip ra thua (oq=%0d, nout=%0d)", oq, nout));
            else if (nocmp) begin
                if (out_data !== outw[oq]) n_diff++;
            end else if (out_data !== outw[oq])
                err($sformatf("nhip ra %0d = %08h, ky vong %08h", oq, out_data, outw[oq]));
            oq = oq + 1;
        end
        prev_stall = rst_n && out_valid && !out_ready;
        prev_od    = out_data;
        if (rnd && stall_out > 0) stall_out = stall_out - 1;
        else if (rnd && ($urandom % 400) == 0) stall_out = $urandom % 300;
        out_ready <= !rnd || (stall_out == 0 && 32'($urandom % 100) >= 32'(p_out));
    end

    // P4.4: khong X/Z o cong ra va co tu sau canh reset dau tien
    always @(posedge clk) begin
        // XOR rut gon ra X khi co bit X/Z (Icarus 13 tinh $isunknown tren phep ghep sai)
        if (seen_rst && (^{busy, done, status, in_ready, out_valid, out_data,
                           dut.u_ctrl.ekerr_q, dut.u_ctrl.dkerr_q, dut.u_c_buf.neq_q}) === 1'bx)
            err($sformatf("X/Z o cong ra hoac co: busy=%b done=%b status=%b in_ready=%b out_valid=%b out_data=%h ekerr=%b dkerr=%b neq=%b",
                          busy, done, status, in_ready, out_valid, out_data,
                          dut.u_ctrl.ekerr_q, dut.u_ctrl.dkerr_q, dut.u_c_buf.neq_q));
        if (!rst_n) seen_rst <= 1'b1;
    end
    // loi co y chi co nghia tren Icarus (Verilator khong co X): ep X vao ekerr mot luc
    initial if ($test$plusargs("neg_x")) begin
        #20000;
        force dut.u_ctrl.ekerr_q = 1'bx;
        #100;
        release dut.u_ctrl.ekerr_q;
    end

    // giao thuc dieu khien (3.3): ranh thi in_ready = 0, out_valid = 0; status chi doi o chu ky done
    logic [2:0] st_prev = 3'd0;
    bit         rst_prev = 1'b0;
    always @(posedge clk) begin
        if (rst_n && rst_prev) begin
            if (!busy && in_ready)  err("in_ready = 1 khi busy = 0 (3.3)");
            if (!busy && out_valid) err("out_valid = 1 khi busy = 0 (3.3)");
            if (status !== st_prev && !done) err($sformatf("status doi %0d -> %0d ngoai chu ky done", st_prev, status));
            if (done && !busy) err("done khi busy = 0");
        end
        st_prev  = status;
        rst_prev = rst_n;
    end

    // done chi khi dang chay op
    always @(posedge clk) if (rst_n && done && !active) err("done ngoai op");

    function automatic int pick_p();
        case ($urandom % 4)
            0: return 0;
            1: return 10;
            2: return 50;
            default: return 90;
        endcase
    endfunction

    // ------------------------------------------------------------ reset giua chung (P3.6)
    // Cong ra o chu ky sau canh reset (bang 3.6)
    task automatic check_reset_ports();
        if (busy !== 1'b1)      err("sau reset busy != 1");
        if (done !== 1'b0)      err("sau reset done != 0");
        if (status !== 3'd0)    err("sau reset status != 0");
        if (in_ready !== 1'b0)  err("sau reset in_ready != 0");
        if (out_valid !== 1'b0) err("sau reset out_valid != 0");
        if (out_data !== '0)    err("sau reset out_data != 0");
    endtask

    // Hai RAM phai bang 0 (S8)
    task automatic check_rams();
        for (int i = 0; i < 512; i++) begin
            if (dut.u_poly_mem.g_bank[0].u_ram.mem[i] !== '0) begin err($sformatf("poly_mem bank 0 [%0d] != 0", i)); break; end
            if (dut.u_poly_mem.g_bank[1].u_ram.mem[i] !== '0) begin err($sformatf("poly_mem bank 1 [%0d] != 0", i)); break; end
        end
        for (int i = 0; i < 392; i++)
            if (dut.u_c_buf.u_ram.mem[i] !== '0) begin err($sformatf("c_buf [%0d] != 0", i)); break; end
    endtask

    // Goi o canh xuong, rst_n = 0. Giu reset `len` chu ky, kiem cong ra.
    task automatic hold_reset(input int len);
        rst_n = 1'b0;
        repeat (len) begin
            @(negedge clk);
            check_reset_ports();
        end
    endtask

    // Tha reset va doi tu xoa: busy = 1 tu R toi R+16, = 0 tu R+17 (D55). Co the reset lai giua chung
    // (re_at >= 0) va dua start (bi bo qua).
    task automatic release_and_clear(input int re_at, input bit pokes);
        int c, n_re;
        rst_n = 1'b1;
        // rst_n = 1 dat giua chu ky R (canh len cuoi R lay mau 1): canh xuong ke tiep la giua R+1
        c = 1; n_re = 0;
        while (1) begin
            @(negedge clk);       // giua chu ky R+c
            start = 1'b0;
            if (done) err("done trong luc tu xoa");
            if (!busy) break;
            if (c == re_at && n_re == 0) begin
                n_re = 1;
                hold_reset(1 + $urandom % 2);
                rst_n = 1'b1;
                c = 1;
                continue;
            end
            if (pokes && c < int'(CLEAR_LEN) && ($urandom % 4) == 0) begin
                start = 1'b1;          // core dang ban: phai bo qua
                op = 3'($urandom);
            end
            c++;
            if (c > 2000) begin err("tu xoa khong ket thuc"); break; end
        end
        start = 1'b0;
        if (c != ($test$plusargs("neg_clr") ? int'(CLEAR_LEN) : int'(CLEAR_LEN) + 1))
            err($sformatf("tu xoa %0d chu ky, ky vong %0d", c, $test$plusargs("neg_clr") ? int'(CLEAR_LEN) : int'(CLEAR_LEN) + 1));
        if (status !== 3'd0) err("status != 0 sau tu xoa");
        check_rams();
    endtask

    int n_rst;
    task automatic run_reset_case(input int f_op, input string nm);
        int kr, re_at;
        cur = {nm, " (reset)"};
        errs_case = 0;
        ip = 0; oq = 0;
        if (rnd) begin p_in = pick_p(); p_out = pick_p(); end
        while (busy) @(posedge clk);
        @(negedge clk);
        op = 3'(f_op);
        start = 1'b1;
        active = 1'b1;
        kr = $urandom % 16000;          // KeyGen ~5 300, Decaps ~8 900 chu ky (D52); phan du roi vao sau done
        if ($value$plusargs("rst_at=%d", re_at)) kr = re_at;
        @(negedge clk);
        start = 1'b0;
        repeat (kr) @(negedge clk);
        if ($test$plusargs("neg_ram")) check_rams();     // loi co y: giua op RAM khac 0
        if ($test$plusargs("neg_clean")) check_clean();  // loi co y: giua op regfile, Keccak khac 0
        hold_reset(1 + $urandom % 3);
        re_at = (($urandom % 3) == 0) ? 32'($urandom % (CLEAR_LEN + 1)) : -1;
        release_and_clear(re_at, 1'b1);
        active = 1'b0;
        n_rst++;
        if (errs_case == 0) $display("PASS %0s reset sau %0d chu ky%0s", cur, kr, re_at >= 0 ? $sformatf(", reset lai o chu ky %0d cua tu xoa", re_at) : "");
        else begin
            n_fail++;
            $display("FAIL %0s (%0d loi)", cur, errs_case);
        end
    endtask

    // ------------------------------------------------------------ S4/S7 sau done (P4.3)
    task automatic check_clean();
        check_rams();
        if (dut.u_poly_mem.g_bank[0].u_ram.rdata !== '0 || dut.u_poly_mem.g_bank[1].u_ram.rdata !== '0)
            err("S7: thanh ghi doc poly_mem != 0");
        if (dut.u_c_buf.u_ram.rdata !== '0) err("S7: thanh ghi doc c_buf != 0");
        if (dut.u_c_buf.neq_q !== 1'b0)    err("S4: neq != 0 sau done");
        if (dut.u_c_buf.cmp_d_q !== '0)    err("S7: c_buf.cmp_d_q != 0");
        for (int i = 0; i < 64; i++)
            if (dut.u_regfile.r_q[i] !== '0) begin err($sformatf("S7: regfile[%0d] != 0", i)); break; end
        if (dut.u_keccak.a_q !== '0)       err("S7: trang thai Keccak != 0");
        if (dut.u_keccak.sqb_q !== '0 || dut.u_keccak.sqn_q !== '0 || dut.u_keccak.bg_q !== 1'b0)
                                           err("S7: dem vat Keccak != 0");
        if (dut.u_ctrl.ekerr_q !== 1'b0 || dut.u_ctrl.dkerr_q !== 1'b0) err("S7: ekerr/dkerr != 0");
        if (dut.u_codec.buf_q !== '0)      err("S7: codec.buf_q != 0");
        if (dut.u_sntt.bb_q !== '0 || dut.u_sntt.cf_q !== '0) err("S7: sample_ntt BB/CF != 0");
        if (dut.u_cbd2.hold_q !== '0)      err("S7: sample_cbd2.hold_q != 0");
        if (dut.u_alu.h0_q !== '0 || dut.u_alu.aq !== '0 || dut.u_alu.fs_q !== '0) err("S7: thanh ghi du lieu poly_alu != 0");
        for (int i = 0; i < dut.u_alu.NDD; i++)
            if (dut.u_alu.dd[i] !== '0) begin err($sformatf("S7: poly_alu.dd[%0d] != 0", i)); break; end
    endtask

    // ------------------------------------------------------------ profile chu ky (P5.3)
    // nhom: 0..15 = WAIT cua lenh co opcode do (MOVE khong dung host o 3), 16 = WAIT cua MOVE co
    // HOST (nguon hoac dich, ke ca CDST), 17 = FETCH + EXEC, 18 = con lai (INV, DONE)
    bit  prof;
    int  cur_op;
    longint pcyc [3][19];
    longint pins [3][16];
    longint pcnt [3];
    always @(posedge clk) begin
        if (prof && rst_n && active && busy && cur_op <= 2) begin
            logic [INSTR_W-1:0] ir;
            int k;
            ir = dut.u_ctrl.ir_q;
            case (dut.u_ctrl.st_q)
                3'd5: begin
                    k = int'(ir[I_OPC_LO +: 4]);
                    if (k == int'(OPC_MOVE) && (ir[I_SRC_LO +: 3] == 3'(SRC_HOST) || ir[I_DST_LO + DST_HOST]
                                                || ir[I_DST_LO + DST_CDST])) k = 16;
                end
                3'd3, 3'd4: k = 17;
                default: k = 18;
            endcase
            pcyc[cur_op][k]++;
            if (dut.u_ctrl.st_q == 3'd4) pins[cur_op][int'(dut.u_ctrl.rom_q[I_OPC_LO +: 4])]++;
        end
    end

    task automatic print_prof();
        string nm [19];
        nm[0] = "NOP"; nm[1] = "KINIT"; nm[2] = "KIMM"; nm[3] = "MOVE noi bo"; nm[4] = "CBD"; nm[5] = "BMS";
        nm[6] = "BMM"; nm[7] = "NTT"; nm[8] = "INTT"; nm[9] = "ADD"; nm[10] = "SUB"; nm[11] = "CLEAR";
        nm[12] = "BRERR"; nm[13] = "CALL"; nm[14] = "RET"; nm[15] = "END"; nm[16] = "MOVE co HOST";
        nm[17] = "FETCH+EXEC"; nm[18] = "khac";
        for (int o = 0; o < 3; o++) begin
            longint tot;
            if (pcnt[o] == 0) continue;
            tot = 0;
            for (int k = 0; k < 19; k++) tot += pcyc[o][k];
            $display("PROF op %0d (%0d bai): trung binh %0d chu ky", o, pcnt[o], tot / pcnt[o]);
            for (int k = 0; k < 19; k++)
                if (pcyc[o][k] > 0)
                    $display("PROF   %-14s %7.1f chu ky  %5.1f%%  %0s", nm[k], real'(pcyc[o][k]) / pcnt[o],
                             100.0 * real'(pcyc[o][k]) / real'(tot),
                             (k < 16) ? $sformatf("(%0.1f lenh)", real'(pins[o][k]) / pcnt[o]) : "");
        end
    endtask

    // ------------------------------------------------------------ S5 (P4.2)
    int n_s5;
    task automatic run_s5(input int reps, input string nm);
        int base, w, b;
        beat_t keep;
        base = last_cyc + ($test$plusargs("neg_s5") ? 1 : 0);   // loi co y
        for (int r = 0; r < reps; r++) begin
            w = 792 + $urandom % 392;           // nhip cua c trong luong Decaps
            b = $urandom % 32;
            keep = inw[w];
            inw[w] = inw[w] ^ (32'd1 << b);
            nocmp = 1'b1;
            n_diff = 0;
            run_case(2, 0, $sformatf("%0s/c^nhip%0d.bit%0d", nm, w, b));
            nocmp = 1'b0;
            inw[w] = keep;
            n_s5++;
            if (last_cyc != base) begin
                $display("  LOI S5: %0s c sai %0d chu ky, c dung %0d", nm, last_cyc, base);
                n_fail++;
            end
            if (n_diff == 0) begin
                $display("  LOI S5: %0s c sai nhung K khong doi", nm);
                n_fail++;
            end
        end
    endtask

    // ------------------------------------------------------------ chay mot bai
    int cyc_op[8];      // tong chu ky moi op (de in)
    int cnt_op[8];

    task automatic run_case(input int f_op, input int f_st, input string nm);
        int t0, t_done, k;
        cur = nm;
        cur_op = f_op;
        errs_case = 0;
        ip = 0; oq = 0;
        if (rnd) begin
            p_in  = pick_p();
            p_out = pick_p();
        end
        // doi core ranh
        k = 0;
        while (busy) begin @(posedge clk); k++; if (k > TMO) begin err("busy khong ve 0"); return; end end
        @(negedge clk);
        op = 3'(f_op);
        start = 1'b1;
        active = 1'b1;
        t0 = cyc;          // chu ky T (co start)
        @(posedge clk);
        @(negedge clk);
        start = 1'b0;
        op = 3'($urandom);
        if (!busy) err("busy khong len o T+1");
        // lay mau o canh xuong (tin hieu on dinh giua chu ky)
        k = 0;
        while (!done) begin
            @(negedge clk);
            k++;
            if (k > TMO) begin err($sformatf("qua %0d chu ky chua done (ip=%0d oq=%0d)", TMO, ip, oq)); break; end
        end
        t_done = cyc;
        if (done && status !== 3'(f_st)) err($sformatf("status = %0d, ky vong %0d", status, f_st));
        if (busy !== 1'b1) err("busy = 0 o chu ky done");
        @(posedge clk);   // nhip cuoi co the fire o canh cuoi chu ky done
        #1;
        if (ip != nin)  err($sformatf("doc %0d nhip vao, ky vong %0d", ip, nin));
        if (oq != nout) err($sformatf("ghi %0d nhip ra, ky vong %0d", oq, nout));
        @(negedge clk);
        if (done) err("done dai hon 1 chu ky");
        if (busy) err("busy chua ve 0 sau done");
        if (f_op <= 2) check_clean();
        last_cyc = t_done - t0;
        active = 1'b0;
        n_case++;
        if (errs_case == 0) begin
            n_pass++;
            cyc_op[f_op] += t_done - t0;
            cnt_op[f_op]++;
            if (f_op <= 2) pcnt[f_op]++;
            $display("PASS %0s op=%0d status=%0d chu_ky=%0d", nm, f_op, f_st, t_done - t0);
        end else begin
            n_fail++;
            $display("FAIL %0s op=%0d (%0d loi)", nm, f_op, errs_case);
        end
    endtask

    // ------------------------------------------------------------ chuong trinh chinh
    initial begin
        int fd, r, f0, f1, f2, ni, no, mx, mf, seed, rcyc, s5n, strd, idx;
        bit rstt;
        byte ch;
        string line, suite, only, fn;
        reg [8*64-1:0] nm;
        logic [31:0] v;

        if (!$value$plusargs("suite=%s", suite)) suite = "smoke";
        if (!$value$plusargs("only=%s", only)) only = "";
        if (!$value$plusargs("max=%d", mx)) mx = 1 << 30;
        if (!$value$plusargs("maxfail=%d", mf)) mf = 5;
        if ($value$plusargs("seed=%d", seed)) void'($urandom(seed));
        rnd = $test$plusargs("rand");
        prof = $test$plusargs("prof");
        cur_op = 0;
        for (int o = 0; o < 3; o++) begin
            pcnt[o] = 0;
            for (int k = 0; k < 19; k++) pcyc[o][k] = 0;
            for (int k = 0; k < 16; k++) pins[o][k] = 0;
        end
        rstt = $test$plusargs("rst_test");
        if (!$value$plusargs("s5=%d", s5n)) s5n = 0;
        if (!$value$plusargs("stride=%d", strd)) strd = 1;
        // S5 chi so duoc khi luong lien: luong ngat quang lam so chu ky phu thuoc host (S6)
        if (s5n > 0 && rnd) $fatal(1, "+s5 khong dung cung +rand");
        idx = 0; n_s5 = 0;
        p_in = 0; p_out = 0; stall_in = 0; stall_out = 0; n_rst = 0;
        active = 1'b0; nin = 0; nout = 0; cyc = 0;
        n_case = 0; n_fail = 0; n_pass = 0;
        for (int i = 0; i < 8; i++) begin cyc_op[i] = 0; cnt_op[i] = 0; end
        cur = "reset";

        // reset va tu xoa (3.6): busy = 1 toi het R+16, ve 0 tu R+17 (D55)
        repeat (4) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        @(posedge clk);
        rcyc = cyc;
        while (busy) @(posedge clk);
        if (cyc - rcyc != int'(CLEAR_LEN) + 1) err($sformatf("tu xoa sau reset %0d chu ky, ky vong %0d", cyc - rcyc, int'(CLEAR_LEN) + 1));

        fn = {"vectors/", suite, "/cases.vec"};
        fd = $fopen(fn, "r");
        if (fd == 0) $fatal(1, "khong mo duoc %0s", fn);
        $display("== bo %0s%0s", suite, rnd ? " (luong ngat quang)" : "");
        while (!$feof(fd) && n_case < mx && n_fail < mf) begin
            r = $fscanf(fd, " %c", ch);
            if (r != 1) break;
            if (ch == "#") begin r = $fgets(line, fd); continue; end
            r = $fscanf(fd, " %d %d %d %d %d %s", f0, f1, f2, ni, no, nm);
            if (ni > MAXW || no > MAXW) $fatal(1, "bai %0s qua dai", nm);
            for (int i = 0; i < ni; i++) begin r = $fscanf(fd, " %h", v); inw[i] = v; end
            for (int i = 0; i < no; i++) begin r = $fscanf(fd, " %h", v); outw[i] = v; end
            if (only != "" && $sformatf("%0s", nm) != only) continue;
            idx++;
            if ((idx - 1) % strd != 0) continue;
            // loi co y (tb/mlkem_top/neg.txt): sua dap an, testbench phai bat
            if ($test$plusargs("neg_out") && no > 0) outw[no - 1] = outw[no - 1] ^ 32'h0000_0100;
            if ($test$plusargs("neg_st")) f1 = f1 ^ 1;
            if ($test$plusargs("neg_nin") && ni > 0) ni = ni - 1;
            nin = ni; nout = no;
            if (rstt) run_reset_case(f0, $sformatf("%0s", nm));
            run_case(f0, f1, $sformatf("%0s", nm));
            if (s5n > 0 && f0 == 2 && f1 == 0) run_s5(s5n, $sformatf("%0s", nm));
        end
        $fclose(fd);

        for (int i = 0; i < 3; i++)
            if (cnt_op[i] > 0) $display("op %0d: %0d bai dat, trung binh %0d chu ky", i, cnt_op[i], cyc_op[i] / cnt_op[i]);
        if (n_case == 0) $fatal(1, "khong chay bai nao");
        if (prof) print_prof();
        if (rstt) $display("%0d lan reset giua chung", n_rst);
        if (s5n > 0) $display("S5: %0d lan Decaps voi c bi dao bit (lech chu ky thi co dong LOI S5)", n_s5);
        if (n_fail == 0) $display("TB PASS (bo %0s, %0d bai)", suite, n_case);
        else $display("TB FAIL (bo %0s: %0d/%0d bai sai)", suite, n_fail, n_case);
        $finish;
    end
endmodule
