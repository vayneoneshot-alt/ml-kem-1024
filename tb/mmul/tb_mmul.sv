// Kiem mmul (P2.3, spec NTT/ALU 3.2): VET CAN moi cap a, b < q (11 082 241 cap),
// ba ban LAT = 0, 1, 2 chay song song, moi chu ky mot cap.
// Dap an tinh doc lap: (a*b) % q (khong dung Barrett).
// Mo hinh pipeline trong TB: dau ra ban LAT = k la dap an cua k chu ky truoc;
// clr / rst_n xoa thanh ghi nen cac chu ky do dap an la 0. clr chen ngau nhien.
// Loi co y (tb/mmul/neg.txt): +neg_tb (dap an lech), +neg_range (dau vao = q)
// +quick: b buoc 61 (cho Icarus, chi de kiem X; vet can chay tren Verilator)
module tb_mmul;
    import mk_pkg::*;

    localparam int QI = int'(Q);

    logic  clk = 1'b0, rst_n = 1'b0, clr = 1'b0;
    coef_t a = '0, b = '0;
    coef_t p0, p1, p2;

    mk_mmul #(.LAT(0)) u0 (.clk, .rst_n, .clr, .a, .b, .p(p0));
    mk_mmul #(.LAT(1)) u1 (.clk, .rst_n, .clr, .a, .b, .p(p1));
    mk_mmul #(.LAT(2)) u2 (.clk, .rst_n, .clr, .a, .b, .p(p2));

    always #5 clk = ~clk;

    int     e1 = 0;          // dau ra ky vong cua LAT = 1 o chu ky nay
    int     e2 [2] = '{0, 0}; // e2[1]: dau ra ky vong cua LAT = 2 o chu ky nay
    int     errors = 0, bias = 0, step = 1;
    longint checks = 0, n_clr = 0;

    task automatic chk(input coef_t got, input int exp, input int lat, input int va, input int vb);
        checks++;
        if (got !== coef_t'(exp)) begin
            errors++;
            if (errors < 20) $display("SAI: LAT=%0d a=%0d b=%0d: p=%0d, ky vong %0d", lat, va, vb, got, exp);
        end
    endtask

    // mot chu ky: dat dau vao, kiem 3 dau ra, cap nhat mo hinh pipeline theo canh len
    task automatic cyc(input int va, input int vb, input bit do_clr);
        int e0;
        a = coef_t'(va); b = coef_t'(vb); clr = do_clr;
        e0 = (va * vb) % QI + bias;
        #1;
        chk(p0, e0,    0, va, vb);
        chk(p1, e1,    1, va, vb);
        chk(p2, e2[1], 2, va, vb);
        @(negedge clk);
        if (do_clr) begin
            e1 = 0; e2[1] = 0; e2[0] = 0;
            n_clr++;
        end else begin
            e2[1] = e2[0]; e2[0] = e0 - bias; e1 = e0 - bias;
        end
        clr = 1'b0;
    endtask

    initial begin
        if ($test$plusargs("neg_tb")) bias = 1;
        if ($test$plusargs("quick")) step = 61;
        repeat (3) @(negedge clk);
        rst_n = 1'b1;

        if ($test$plusargs("neg_range")) cyc(QI, 1, 1'b0);

        for (int va = 0; va < QI; va++)
            for (int vb = va % step; vb < QI; vb += step)
                cyc(va, vb, ($urandom % 4096) == 0);
        // xa pipeline
        cyc(0, 0, 1'b0); cyc(0, 0, 1'b0);

        if (errors == 0) $display("TB PASS (%0d kiem, %0s %0d cap x 3 do tre, %0d lan clr)",
                                  checks, step == 1 ? "vet can" : "tap con", checks / 3, n_clr);
        else $fatal(1, "%0d loi / %0d kiem", errors, checks);
        $finish;
    end
endmodule
