// Kiem poly_alu (P2.4, cong D26) ghep voi poly_mem that.
// Bo 1 - vet (vectors/block/ntt_alu/trace.vec, sinh tu model/alu_cycle.py voi L_MM cua mk_pkg):
//   so TUNG CHU KY moi lan doc/ghi (cong, slot, word, du lieu ghi) voi mo hinh; done dung o
//   chu ky = so chu ky mo hinh; dst cuoi khop. BMS: si_valid theo mau trong file.
//   Mo hinh da kiem lich nay: khong trung bank (A2), khong doc du lieu cu (A3), A7.
// Bo 2 - kyber-py (vectors/block/ntt_alu/cases.vec): ket qua khop kyber-py; slot doi qua
//   nhieu to hop parity; BMS voi si_valid ngau nhien 50%; so chu ky NTT/INTT/BMM/ADD/SUB
//   bang cong thuc spec theo L_MM (NTT 133 + 2*L + G44, INTT 165 + 2*L + G44 voi G44 = max(0, 2L - 4) (radix-4, D48), BMM 134 + 2*L (D49), ADD/SUB 67/131; L = 3: 141, 173, 140).
// Loi co y (tb/poly_alu/neg.txt): +neg_data, +neg_time, +neg_a4, +neg_bmspar, +neg_busy
module tb_poly_alu;
    import mk_pkg::*;

    logic clk = 1'b0, rst_n = 1'b0, clr = 1'b0;

    // ---- poly_alu
    logic       start = 1'b0, acc = 1'b0, done;
    logic [2:0] aop = '0;
    slot_t      s_dst = '0, s_a = '0, s_b = '0;
    word_t      si_data = '0;
    logic       si_valid = 1'b0, si_ready;
    logic       a_r0_en, a_r1_en, a_w0_en, a_w1_en;
    slot_t      a_r0_slot, a_r1_slot, a_w0_slot, a_w1_slot;
    widx_t      a_r0_w, a_r1_w, a_w0_w, a_w1_w;
    word_t      a_w0_data, a_w1_data;

    // ---- cong cua TB (nap / doc slot)
    logic       tbm = 1'b1;
    logic       t_r0_en = 1'b0, t_r1_en = 1'b0, t_w0_en = 1'b0, t_w1_en = 1'b0;
    slot_t      t_r0_slot = '0, t_r1_slot = '0, t_w0_slot = '0, t_w1_slot = '0;
    widx_t      t_r0_w = '0, t_r1_w = '0, t_w0_w = '0, t_w1_w = '0;
    word_t      t_w0_data = '0, t_w1_data = '0;
    word_t      r0_data, r1_data;

    mk_poly_alu u_alu (
        .clk, .rst_n, .clr, .start, .aop, .s_dst, .s_a, .s_b, .acc, .done,
        .si_data, .si_valid, .si_ready,
        .r0_en(a_r0_en), .r0_slot(a_r0_slot), .r0_w(a_r0_w), .r0_data(r0_data),
        .r1_en(a_r1_en), .r1_slot(a_r1_slot), .r1_w(a_r1_w), .r1_data(r1_data),
        .w0_en(a_w0_en), .w0_slot(a_w0_slot), .w0_w(a_w0_w), .w0_data(a_w0_data),
        .w1_en(a_w1_en), .w1_slot(a_w1_slot), .w1_w(a_w1_w), .w1_data(a_w1_data)
    );

    mk_poly_mem u_pm (
        .clk, .rst_n,
        .r0_en  (tbm ? t_r0_en   : a_r0_en),   .r0_slot(tbm ? t_r0_slot : a_r0_slot),
        .r0_w   (tbm ? t_r0_w    : a_r0_w),    .r0_data(r0_data),
        .r1_en  (tbm ? t_r1_en   : a_r1_en),   .r1_slot(tbm ? t_r1_slot : a_r1_slot),
        .r1_w   (tbm ? t_r1_w    : a_r1_w),    .r1_data(r1_data),
        .w0_en  (tbm ? t_w0_en   : a_w0_en),   .w0_slot(tbm ? t_w0_slot : a_w0_slot),
        .w0_w   (tbm ? t_w0_w    : a_w0_w),    .w0_data(tbm ? t_w0_data : a_w0_data),
        .w1_en  (tbm ? t_w1_en   : a_w1_en),   .w1_slot(tbm ? t_w1_slot : a_w1_slot),
        .w1_w   (tbm ? t_w1_w    : a_w1_w),    .w1_data(tbm ? t_w1_data : a_w1_data),
        .clr_en (1'b0), .clr_addr('0)
    );

    always #5 clk = ~clk;

    int errors = 0, checks = 0, n_ev = 0, n_cyc = 0, n_case = 0;
    bit neg_data = 1'b0, neg_time = 1'b0;

    task automatic fail(input string what);
        errors++;
        if (errors < 25) $display("SAI: %s", what);
    endtask

    // ------------------------------------------------------------ nap / doc slot
    word_t buf_w [64];

    task automatic load_slot(input int s);
        tbm = 1'b1;
        for (int w = 0; w < 64; w += 2) begin
            t_w0_en = 1; t_w0_slot = slot_t'(s); t_w0_w = widx_t'(w);     t_w0_data = buf_w[w];
            t_w1_en = 1; t_w1_slot = slot_t'(s); t_w1_w = widx_t'(w + 1); t_w1_data = buf_w[w + 1];
            @(negedge clk);
        end
        t_w0_en = 0; t_w1_en = 0;
    endtask

    task automatic read_slot(input int s);
        tbm = 1'b1;
        for (int w = 0; w <= 64; w += 2) begin
            if (w < 64) begin
                t_r0_en = 1; t_r0_slot = slot_t'(s); t_r0_w = widx_t'(w);
                t_r1_en = 1; t_r1_slot = slot_t'(s); t_r1_w = widx_t'(w + 1);
            end else begin
                t_r0_en = 0; t_r1_en = 0;
            end
            @(negedge clk);
            if (w < 64) begin
                buf_w[w] = r0_data;
                buf_w[w + 1] = r1_data;
            end
        end
    endtask

    // ------------------------------------------------------------ chay mot lenh
    // su kien ky vong (bo vet); n_exp = 0: khong so vet
    int    ev_t [], ev_k [], ev_p [], ev_s [], ev_w [];
    word_t ev_d [];
    int    n_exp;
    word_t fwords [64];
    int    pat [];
    bit    pat_rand;
    string cname;

    task automatic run_op(input int op, input int d, input int a, input int b, input int ac,
                          input int exp_cnt);
        int t, ptr, k_si, n_rdy;
        bit got_done;
        // ky vong tung chu ky: [0] doc r0, [1] doc r1, [2] ghi w0, [3] ghi w1
        bit    ev_v [4];
        int    ev_ss [4], ev_ww [4];
        word_t ev_dd [4];
        bit    act_v [4];
        int    act_s [4], act_w [4];
        word_t act_d [4];

        tbm = 1'b0;
        aop = 3'(op); s_dst = slot_t'(d); s_a = slot_t'(a); s_b = slot_t'(b); acc = ac[0];
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;
        t = 0; ptr = 0; k_si = 0; n_rdy = 0; got_done = 1'b0;
        while (!got_done) begin
            // dau vao cua chu ky t
            if (op == int'(AOP_BMS)) begin
                si_valid = pat_rand ? 1'($urandom % 2) : (t < pat.size() ? 1'(pat[t] & 1) : 1'b1);
                si_data  = (k_si < 64) ? fwords[k_si] : '0;
                if (k_si >= 64) si_valid = 1'b0;
            end else begin
                si_valid = 1'b0;
            end
            #1;
            n_cyc++;
            act_v[0] = a_r0_en; act_s[0] = int'(a_r0_slot); act_w[0] = int'(a_r0_w); act_d[0] = '0;
            act_v[1] = a_r1_en; act_s[1] = int'(a_r1_slot); act_w[1] = int'(a_r1_w); act_d[1] = '0;
            act_v[2] = a_w0_en; act_s[2] = int'(a_w0_slot); act_w[2] = int'(a_w0_w); act_d[2] = a_w0_data;
            act_v[3] = a_w1_en; act_s[3] = int'(a_w1_slot); act_w[3] = int'(a_w1_w); act_d[3] = a_w1_data;
            if (n_exp > 0) begin
                for (int i = 0; i < 4; i++) ev_v[i] = 1'b0;
                while (ptr < n_exp && ev_t[ptr] == t) begin
                    int k;
                    k = ev_k[ptr] * 2 + ev_p[ptr];
                    ev_v[k] = 1'b1; ev_ss[k] = ev_s[ptr]; ev_ww[k] = ev_w[ptr]; ev_dd[k] = ev_d[ptr];
                    ptr++;
                end
                for (int i = 0; i < 4; i++) begin
                    checks++;
                    if (act_v[i] !== ev_v[i])
                        fail($sformatf("%s t=%0d cong %0d: en=%b, ky vong %b", cname, t, i, act_v[i], ev_v[i]));
                    else if (ev_v[i] && (act_s[i] != ev_ss[i] || act_w[i] != ev_ww[i] || (i >= 2 && act_d[i] !== ev_dd[i])))
                        fail($sformatf("%s t=%0d cong %0d: s%0d w%0d %h, ky vong s%0d w%0d %h", cname, t, i,
                                       act_s[i], act_w[i], act_d[i], ev_ss[i], ev_ww[i], ev_dd[i]));
                    if (ev_v[i]) n_ev++;
                end
            end
            if (si_ready) begin
                if (op != int'(AOP_BMS)) fail($sformatf("%s: si_ready ngoai BMS", cname));
                k_si++; n_rdy++;
            end
            if (done === 1'b1) begin
                got_done = 1'b1;
                checks++;
                if (exp_cnt >= 0 && t != exp_cnt)
                    fail($sformatf("%s: done o t=%0d, ky vong %0d", cname, t, exp_cnt));
                if (act_v[0] || act_v[1] || act_v[2] || act_v[3])
                    fail($sformatf("%s: con truy cap bo nho o chu ky done", cname));
            end
            if (t > 20000) begin
                fail($sformatf("%s: khong co done", cname));
                got_done = 1'b1;
            end
            @(negedge clk);
            t++;
        end
        si_valid = 1'b0;
        if (n_exp > 0 && ptr != n_exp) fail($sformatf("%s: con %0d su kien chua xay ra", cname, n_exp - ptr));
        if (op == int'(AOP_BMS) && n_rdy != 64) fail($sformatf("%s: BMS nhan %0d word", cname, n_rdy));
        @(negedge clk);
        n_case++;
    endtask

    // ------------------------------------------------------------ bo 1: vet
    task automatic suite_trace();
        int fd, ncase, op, d, a, b, ac, cnt, nload, ntr, npat, s, r;
        string line;
        reg [8*64-1:0] nm;
        word_t fin [64];
        int    vt, vk, vp, vs, vw;
        word_t vd;
        fd = $fopen("vectors/block/ntt_alu/trace.vec", "r");
        if (fd == 0) $fatal(1, "khong mo duoc vectors/block/ntt_alu/trace.vec (chay scripts/gen_alu_trace.py)");
        ncase = 0;
        while (ncase == 0) begin
            r = $fgets(line, fd);
            if (r == 0) $fatal(1, "trace.vec rong");
            if (line.substr(0, 0) == "N") r = $sscanf(line, "N %d", ncase);
        end
        for (int c = 0; c < ncase; c++) begin
            r = $fscanf(fd, " C %d %d %d %d %d %d %d %d %d %s", op, d, a, b, ac, cnt, nload, ntr, npat, nm);
            if (r != 10) $fatal(1, "trace.vec hong o bai %0d", c);
            cname = $sformatf("%0s", nm);
            for (int i = 0; i < nload; i++) begin
                r = $fscanf(fd, " %d", s);
                for (int w = 0; w < 64; w++) r = $fscanf(fd, " %h", buf_w[w]);
                load_slot(s);
            end
            if (op == int'(AOP_BMS)) begin
                for (int w = 0; w < 64; w++) r = $fscanf(fd, " %h", fwords[w]);
                pat = new[npat];
                for (int i = 0; i < npat; i++) begin r = $fscanf(fd, " %d", vt); pat[i] = vt; end
            end
            n_exp = ntr;
            ev_t = new[ntr]; ev_k = new[ntr]; ev_p = new[ntr]; ev_s = new[ntr]; ev_w = new[ntr]; ev_d = new[ntr];
            // doc qua bien tam (Icarus khong $fscanf thang vao phan tu mang dong)
            for (int i = 0; i < ntr; i++) begin
                r = $fscanf(fd, " %d %d %d %d %d %h", vt, vk, vp, vs, vw, vd);
                ev_t[i] = vt; ev_k[i] = vk; ev_p[i] = vp; ev_s[i] = vs; ev_w[i] = vw; ev_d[i] = vd;
            end
            for (int w = 0; w < 64; w++) r = $fscanf(fd, " %h", fin[w]);
            // loi co y: lech du lieu mot lan ghi / lech thoi diem mot su kien
            if (neg_data && c == 5) for (int i = 0; i < ntr; i++) if (ev_k[i] == 1) begin ev_d[i] = ev_d[i] ^ 48'h1; break; end
            if (neg_time && c == 7) ev_t[ntr - 1] = ev_t[ntr - 1] + 1;
            pat_rand = 1'b0;
            run_op(op, d, a, b, ac, cnt);
            read_slot(d);
            for (int w = 0; w < 64; w++) begin
                checks++;
                if (buf_w[w] !== fin[w]) begin
                    fail($sformatf("%s: dst w%0d = %h, ky vong %h", cname, w, buf_w[w], fin[w]));
                    break;
                end
            end
        end
        $fclose(fd);
        n_exp = 0;
        $display("  bo vet: %0d bai, %0d su kien so tung chu ky", ncase, n_ev);
    endtask

    // ------------------------------------------------------------ bo 2: kyber-py
    task automatic suite_kyber();
        int fd, r, op, ac, f2, nin, nout, idx, d, a, b, cnt;
        byte ch;
        string line;
        reg [8*64-1:0] nm;
        word_t inw [192];
        word_t outw [64];
        int bm [4][3] = '{'{11, 0, 1}, '{0, 9, 1}, '{8, 3, 4}, '{2, 15, 7}};
        int as [4][3] = '{'{0, 0, 8}, '{8, 8, 11}, '{3, 1, 2}, '{5, 6, 9}};
        fd = $fopen("vectors/block/ntt_alu/cases.vec", "r");
        if (fd == 0) $fatal(1, "khong mo duoc vectors/block/ntt_alu/cases.vec");
        idx = 0;
        n_exp = 0;
        while (!$feof(fd)) begin
            r = $fscanf(fd, " %c", ch);
            if (r != 1) break;
            if (ch == "#") begin
                r = $fgets(line, fd);
                continue;
            end
            r = $fscanf(fd, " %d %d %d %d %d %s", op, ac, f2, nin, nout, nm);
            cname = $sformatf("kyber %0s", nm);
            for (int i = 0; i < nin; i++) r = $fscanf(fd, " %h", inw[i]);
            for (int i = 0; i < nout; i++) r = $fscanf(fd, " %h", outw[i]);
            cnt = -1;
            case (op)
                0, 1: begin
                    d = idx % 16; a = 0; b = 0;
                    for (int w = 0; w < 64; w++) buf_w[w] = inw[w];
                    load_slot(d);
                    cnt = ((op == 0) ? 133 : 165) + 2 * int'(L_MM) + ((2 * int'(L_MM) > 4) ? 2 * int'(L_MM) - 4 : 0);
                end
                2: begin  // BMS: F tu luong, g trong slot
                    b = idx % 16; d = (idx + 5) % 16; a = 0;
                    if ((^d[3:0]) == (^b[3:0])) d = d ^ 1;            // dst, g khac parity (A4, D42)
                    for (int w = 0; w < 64; w++) fwords[w] = inw[w];
                    for (int w = 0; w < 64; w++) buf_w[w] = inw[64 + w];
                    load_slot(b);
                    if (ac != 0) begin
                        for (int w = 0; w < 64; w++) buf_w[w] = inw[128 + w];
                        load_slot(d);
                    end
                end
                3: begin
                    d = bm[idx % 4][0]; a = bm[idx % 4][1]; b = bm[idx % 4][2];
                    for (int w = 0; w < 64; w++) buf_w[w] = inw[w];
                    load_slot(a);
                    for (int w = 0; w < 64; w++) buf_w[w] = inw[64 + w];
                    load_slot(b);
                    if (ac != 0) begin
                        for (int w = 0; w < 64; w++) buf_w[w] = inw[128 + w];
                        load_slot(d);
                    end
                    cnt = 134 + 2 * int'(L_MM);
                end
                default: begin
                    d = as[idx % 4][0]; a = as[idx % 4][1]; b = as[idx % 4][2];
                    for (int w = 0; w < 64; w++) buf_w[w] = inw[w];
                    load_slot(a);
                    for (int w = 0; w < 64; w++) buf_w[w] = inw[64 + w];
                    load_slot(b);
                    cnt = ((^a[3:0]) == (^b[3:0])) ? 131 : 67;
                end
            endcase
            pat_rand = 1'b1;
            run_op(op, d, a, b, ac, cnt);
            read_slot(d);
            for (int w = 0; w < 64; w++) begin
                checks++;
                if (buf_w[w] !== outw[w]) begin
                    fail($sformatf("%s: dst w%0d = %h, ky vong %h", cname, w, buf_w[w], outw[w]));
                    break;
                end
            end
            idx++;
        end
        $fclose(fd);
        $display("  bo kyber-py: %0d bai", idx);
    endtask

    initial begin
        neg_data = $test$plusargs("neg_data");
        neg_time = $test$plusargs("neg_time");
        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);

        if ($test$plusargs("neg_a4")) begin
            tbm = 1'b0;
            aop = AOP_BMM; s_dst = 4'd11; s_a = 4'd0; s_b = 4'd3; start = 1'b1;   // f, g cung parity
            @(negedge clk);
        end
        if ($test$plusargs("neg_bmspar")) begin
            tbm = 1'b0;
            aop = AOP_BMS; s_dst = 4'd9; s_a = 4'd0; s_b = 4'd0; start = 1'b1;    // dst, g cung parity
            @(negedge clk);
        end
        if ($test$plusargs("neg_busy")) begin
            tbm = 1'b0;
            aop = AOP_NTT; s_dst = 4'd0; start = 1'b1;
            @(negedge clk); @(negedge clk);
        end

        suite_trace();
        suite_kyber();

        // ---- clr giua lenh: dung ngay, khong con truy cap, khong done; lenh sau chay dung
        for (int k = 0; k < 4; k++) begin
            int cut;
            cut = 10 + 70 * k;
            for (int w = 0; w < 64; w++) buf_w[w] = '0;
            load_slot(5);
            tbm = 1'b0;
            aop = (k % 2 == 1) ? AOP_INTT : AOP_BMS; s_dst = 4'd5; s_a = 4'd0; s_b = 4'd8; acc = 1'b1;
            start = 1'b1; si_valid = 1'b1;
            @(negedge clk);
            start = 1'b0;
            repeat (cut) @(negedge clk);
            clr = 1'b1;
            @(negedge clk);
            clr = 1'b0; si_valid = 1'b0;
            for (int i = 0; i < 40; i++) begin
                #1;
                checks++;
                if (a_r0_en || a_r1_en || a_w0_en || a_w1_en || done || si_ready)
                    fail($sformatf("clr o t=%0d: poly_alu chua dung", cut));
                @(negedge clk);
            end
            cname = $sformatf("sau clr %0d", k);
            n_exp = 0; pat_rand = 1'b0; pat = new[0];
            run_op(int'(AOP_NTT), 5, 0, 0, 0, 133 + 2 * int'(L_MM) + ((2 * int'(L_MM) > 4) ? 2 * int'(L_MM) - 4 : 0));
            read_slot(5);
            for (int w = 0; w < 64; w++) begin
                checks++;
                if (buf_w[w] !== '0) begin
                    fail($sformatf("sau clr: NTT(0) w%0d = %h", w, buf_w[w]));
                    break;
                end
            end
        end

        if (errors == 0)
            $display("TB PASS (%0d kiem, %0d lenh, %0d chu ky lenh)", checks, n_case, n_cyc);
        else
            $fatal(1, "%0d loi / %0d kiem", errors, checks);
        $finish;
    end
endmodule
