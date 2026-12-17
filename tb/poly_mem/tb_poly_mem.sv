// Kiem poly_mem (P2.2, spec Ctrl/Mem/HostIF A.1, A.2, A.5; M1, M2, M3 phan poly_mem; A1).
// Mo hinh tham chieu ref_m[slot][w]. Moi chu ky: dat dau vao o canh xuong, tinh ky vong
// doc (gia tri TRUOC khi ghi cung chu ky), cap nhat ref theo ghi, kiem rX_data o canh
// xuong ke tiep (tre doc 1 chu ky). So sanh bang !== nen X (Icarus) cung bi bat.
// Bai:
//   1. xoa qua cong clr (16 chu ky, moi chu ky mot nhom 32 hang = mot slot, D55) -> doc ca 1024 word = 0;
//      thanh ghi doc = 0
//   2. ghi het 1024 word bang w0/w1 (cap w, w^1), doc cheo bang r0/r1
//   3. 30000 chu ky ngau nhien (cong bat/tat ngau nhien, M1 dung, he so ngau nhien + bien)
//   4. doc va ghi cung dia chi cung chu ky: doc tra gia tri cu (A.1)
//   5. rst_n khong xoa RAM (D19)
//   6. xoa lai sau du lieu ngau nhien -> 1024 word = 0, thanh ghi doc = 0
// Loi co y (tb/poly_mem/neg.txt): +neg_m1_rd, +neg_m1_wr, +neg_a1, +neg_m2, +neg_tb
module tb_poly_mem;
    import mk_pkg::*;

    localparam int QI = int'(Q);

    logic   clk = 1'b0, rst_n = 1'b0;
    logic   r0_en = 1'b0, r1_en = 1'b0, w0_en = 1'b0, w1_en = 1'b0, clr_en = 1'b0;
    slot_t  r0_slot = '0, r1_slot = '0, w0_slot = '0, w1_slot = '0;
    widx_t  r0_w = '0, r1_w = '0, w0_w = '0, w1_w = '0;
    word_t  w0_data = '0, w1_data = '0;
    clrg_t  clr_addr = '0;
    word_t  r0_data, r1_data;

    mk_poly_mem dut (.*);

    always #5 clk = ~clk;

    word_t ref_m [N_SLOT][N_WORD];
    logic  e0_v = 1'b0, e1_v = 1'b0;
    word_t e0 = '0, e1 = '0;
    int    errors = 0, checks = 0, n_rd = 0, n_wr = 0;
    bit    tb_bias = 1'b0;

    task automatic fail(input string what);
        errors++;
        if (errors < 20) $display("SAI: %s", what);
    endtask

    function automatic coef_t rand_coef();
        int r;
        r = int'($urandom % 16);
        if (r == 0) return '0;
        if (r == 1) return coef_t'(QI - 1);
        return coef_t'($urandom % QI);
    endfunction

    function automatic word_t rand_word();
        return {rand_coef(), rand_coef(), rand_coef(), rand_coef()};
    endfunction

    // Mot chu ky: dung dau vao hien tai, cap nhat mo hinh, kiem dau ra o canh xuong ke tiep
    task automatic step();
        logic   n0_v, n1_v;
        word_t  n0, n1;
        slot_t  cs;
        n0_v = r0_en; n0 = r0_en ? ref_m[r0_slot][r0_w] : '0;
        n1_v = r1_en; n1 = r1_en ? ref_m[r1_slot][r1_w] : '0;
        if (tb_bias && n0_v) n0 = n0 ^ 48'h1;
        if (clr_en) begin
            // nhom g = baddr 32g..32g+31 = {slot g, w[5:1]} o ca hai bank: ca slot g (D55)
            cs = slot_t'(clr_addr);
            for (int w = 0; w < N_WORD; w++) ref_m[cs][w] = '0;
        end
        if (w0_en) begin ref_m[w0_slot][w0_w] = w0_data; n_wr++; end
        if (w1_en) begin ref_m[w1_slot][w1_w] = w1_data; n_wr++; end
        @(negedge clk);
        if (n0_v) begin
            checks++; n_rd++;
            if (r0_data !== n0) fail($sformatf("r0 doc %h, ky vong %h", r0_data, n0));
        end
        if (n1_v) begin
            checks++; n_rd++;
            if (r1_data !== n1) fail($sformatf("r1 doc %h, ky vong %h", r1_data, n1));
        end
    endtask

    task automatic idle();
        r0_en = 0; r1_en = 0; w0_en = 0; w1_en = 0; clr_en = 0;
    endtask

    // Xoa qua cong clr nhu clear_eng: nhom 0..CLEAR_LEN-1, ca 2 bank (D55)
    task automatic clear_all();
        idle();
        for (int a = 0; a < int'(CLEAR_LEN); a++) begin
            clr_en = 1; clr_addr = clrg_t'(a);
            step();
        end
        idle();
        // thanh ghi doc cua ca hai bank phai ve 0 (S7), chua co lan doc nao sau xoa
        checks += 2;
        if (r0_data !== '0 || r1_data !== '0) fail($sformatf("thanh ghi doc sau xoa %h %h", r0_data, r1_data));
    endtask

    // Doc het 1024 word: r0 doc (s, w), r1 doc (s, w^1) - luon khac bank
    task automatic read_all();
        idle();
        for (int s = 0; s < N_SLOT; s++)
            for (int w = 0; w < N_WORD; w += 2) begin
                r0_en = 1; r0_slot = slot_t'(s); r0_w = widx_t'(w + (s % 2));
                r1_en = 1; r1_slot = slot_t'(s); r1_w = widx_t'(w + 1 - (s % 2));
                step();
            end
        idle();
    endtask

    function automatic bit is_zero_all();
        for (int s = 0; s < N_SLOT; s++)
            for (int w = 0; w < N_WORD; w++)
                if (ref_m[s][w] != '0) return 1'b0;
        return 1'b1;
    endfunction

    // Mot chu ky ngau nhien, giu M1 va tranh doc/ghi cung dia chi
    task automatic rand_cycle();
        idle();
        r0_en = ($urandom % 4) != 0;
        r0_slot = slot_t'($urandom); r0_w = widx_t'($urandom);
        r1_en = ($urandom % 4) != 0;
        r1_slot = slot_t'($urandom); r1_w = widx_t'($urandom);
        if (r0_en && r1_en && mem_bank(r1_slot, r1_w) == mem_bank(r0_slot, r0_w)) r1_w[0] = ~r1_w[0];
        w0_en = ($urandom % 3) != 0;
        w0_slot = slot_t'($urandom); w0_w = widx_t'($urandom); w0_data = rand_word();
        w1_en = ($urandom % 3) != 0;
        w1_slot = slot_t'($urandom); w1_w = widx_t'($urandom); w1_data = rand_word();
        if (w0_en && w1_en && mem_bank(w1_slot, w1_w) == mem_bank(w0_slot, w0_w)) w1_w[0] = ~w1_w[0];
        // doc trung dia chi dang ghi: tat cong doc (truong hop nay kiem rieng o bai 4)
        if (r0_en && ((w0_en && {r0_slot, r0_w} == {w0_slot, w0_w}) || (w1_en && {r0_slot, r0_w} == {w1_slot, w1_w}))) r0_en = 0;
        if (r1_en && ((w0_en && {r1_slot, r1_w} == {w0_slot, w0_w}) || (w1_en && {r1_slot, r1_w} == {w1_slot, w1_w}))) r1_en = 0;
        step();
    endtask

    initial begin
        word_t old_v, new_v;

        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);

        // ---- 1. xoa, doc lai toan bo
        clear_all();
        if (!is_zero_all()) fail("mo hinh chua ve 0 sau xoa");
        read_all();

        // ---- loi co y (moi bai dung o assertion hoac o kiem cua TB)
        if ($test$plusargs("neg_m1_rd")) begin
            r0_en = 1; r0_slot = 4'd3; r0_w = 6'd10;
            r1_en = 1; r1_slot = 4'd3; r1_w = 6'd12;   // cung parity -> cung bank
            step();
        end
        if ($test$plusargs("neg_m1_wr")) begin
            w0_en = 1; w0_slot = 4'd1; w0_w = 6'd0; w0_data = '0;
            w1_en = 1; w1_slot = 4'd2; w1_w = 6'd0; w1_data = '0;  // parity 1 va 1
            step();
        end
        if ($test$plusargs("neg_a1")) begin
            w0_en = 1; w0_slot = 4'd0; w0_w = 6'd5; w0_data = {12'd0, 12'd0, coef_t'(QI), 12'd0};
            step();
        end
        if ($test$plusargs("neg_m2")) begin
            clr_en = 1; clr_addr = '0; r0_en = 1;
            step();
        end
        if ($test$plusargs("neg_tb")) tb_bias = 1'b1;

        // ---- 2. ghi het 1024 word bang cap (w, w^1), doc cheo
        idle();
        for (int s = 0; s < N_SLOT; s++)
            for (int w = 0; w < N_WORD; w += 2) begin
                w0_en = 1; w0_slot = slot_t'(s); w0_w = widx_t'(w);     w0_data = rand_word();
                w1_en = 1; w1_slot = slot_t'(s); w1_w = widx_t'(w + 1); w1_data = rand_word();
                step();
            end
        idle();
        read_all();

        // ---- 3. ngau nhien
        for (int i = 0; i < 30000; i++) rand_cycle();
        idle(); step();
        read_all();

        // ---- 4. doc va ghi cung dia chi cung chu ky -> gia tri cu (co mot canh bao)
        old_v = ref_m[6][17];
        new_v = rand_word();
        if (new_v == old_v) new_v = new_v ^ 48'h1;
        idle();
        r0_en = 1; r0_slot = 4'd6; r0_w = 6'd17;
        w0_en = 1; w0_slot = 4'd6; w0_w = 6'd17; w0_data = new_v;
        step();
        checks++;
        if (r0_data !== old_v) fail("doc/ghi cung dia chi khong tra gia tri cu");
        idle();
        r1_en = 1; r1_slot = 4'd6; r1_w = 6'd17;
        step();

        // ---- 5. rst_n khong xoa RAM (D19)
        idle();
        rst_n = 1'b0;
        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);
        read_all();

        // ---- 6. xoa lai sau du lieu ngau nhien
        clear_all();
        read_all();

        if (errors == 0)
            $display("TB PASS (%0d kiem, %0d lan doc, %0d lan ghi)", checks, n_rd, n_wr);
        else
            $fatal(1, "%0d loi / %0d kiem", errors, checks);
        $finish;
    end
endmodule
