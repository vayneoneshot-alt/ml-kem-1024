// Kiem bf_unit (P2.3, spec NTT/ALU 3.3): nam ban LAT = 0..4 chay song song.
// Dap an tinh doc lap bang % trong TB:
//   CT: t = z*b % q; a_o = (a + t) % q; b_o = (a - t) mod q
//   GS: a_o = (a + b) % q; b_o = z * ((b - a) mod q) % q
// Bai:
//   1. bien: a, b, z thuoc {0, 1, 2, 1664, 1665, 3327, 3328}, ca CT va GS (686 to hop)
//   2. 2 000 000 chu ky ngau nhien, che do ngau nhien, clr chen ngau nhien
//   3. SCALE (GS, a = 0, z = 3303): b_o = b / 128 mod q, moi b < q
//   4. nhan rieng (CT, a = 0): a_o = z*b mod q
// Loi co y (tb/bf_unit/neg.txt): +neg_tb
// +quick: so chu ky ngau nhien / 20 (cho Icarus)
module tb_bf_unit;
    import mk_pkg::*;

    localparam int QI = int'(Q);

    logic  clk = 1'b0, rst_n = 1'b0, clr = 1'b0, gs = 1'b0;
    coef_t a = '0, b = '0, z = '0;
    coef_t ao [5], bo [5];

    mk_bf_unit #(.LAT(0)) u0 (.clk, .rst_n, .clr, .gs, .a, .b, .z, .a_o(ao[0]), .b_o(bo[0]));
    mk_bf_unit #(.LAT(1)) u1 (.clk, .rst_n, .clr, .gs, .a, .b, .z, .a_o(ao[1]), .b_o(bo[1]));
    mk_bf_unit #(.LAT(2)) u2 (.clk, .rst_n, .clr, .gs, .a, .b, .z, .a_o(ao[2]), .b_o(bo[2]));
    mk_bf_unit #(.LAT(3)) u3 (.clk, .rst_n, .clr, .gs, .a, .b, .z, .a_o(ao[3]), .b_o(bo[3]));
    mk_bf_unit #(.LAT(4)) u4 (.clk, .rst_n, .clr, .gs, .a, .b, .z, .a_o(ao[4]), .b_o(bo[4]));

    always #5 clk = ~clk;

    // hist[k] = {a_o, b_o} ky vong cua k chu ky truoc (0 sau clr / reset)
    int     ha [5] = '{0, 0, 0, 0, 0};
    int     hb [5] = '{0, 0, 0, 0, 0};
    int     errors = 0, bias = 0, nr = 2000000, nm = 100000;
    longint checks = 0, n_clr = 0;
    int     edges [7] = '{0, 1, 2, 1664, 1665, 3327, 3328};

    task automatic chk(input int lat, input int ea, input int eb, input string ctx);
        checks += 2;
        if (ao[lat] !== coef_t'(ea) || bo[lat] !== coef_t'(eb)) begin
            errors++;
            if (errors < 20)
                $display("SAI: LAT=%0d %s: a_o=%0d b_o=%0d, ky vong %0d %0d",
                         lat, ctx, ao[lat], bo[lat], ea, eb);
        end
    endtask

    task automatic cyc(input bit vgs, input int va, input int vb, input int vz, input bit do_clr);
        int t, ea, eb;
        string ctx;
        gs = vgs; a = coef_t'(va); b = coef_t'(vb); z = coef_t'(vz); clr = do_clr;
        if (!vgs) begin
            t  = (vz * vb) % QI;
            ea = (va + t) % QI;
            eb = (va - t + QI) % QI;
        end else begin
            ea = (va + vb) % QI;
            eb = (vz * ((vb - va + QI) % QI)) % QI;
        end
        ea = ea ^ bias;
        #1;
        ctx = $sformatf("%s a=%0d b=%0d z=%0d", vgs ? "GS" : "CT", va, vb, vz);
        chk(0, ea, eb, ctx);
        chk(1, ha[1], hb[1], ctx);
        chk(2, ha[2], hb[2], ctx);
        chk(3, ha[3], hb[3], ctx);
        chk(4, ha[4], hb[4], ctx);
        @(negedge clk);
        if (do_clr) begin
            ha = '{0, 0, 0, 0, 0}; hb = '{0, 0, 0, 0, 0};
            n_clr++;
        end else begin
            ha[4] = ha[3]; hb[4] = hb[3];
            ha[3] = ha[2]; hb[3] = hb[2];
            ha[2] = ha[1]; hb[2] = hb[1];
            ha[1] = ea;    hb[1] = eb;
        end
        clr = 1'b0;
    endtask

    initial begin
        if ($test$plusargs("neg_tb")) bias = 1;
        if ($test$plusargs("quick")) begin nr = 100000; nm = 5000; end
        repeat (3) @(negedge clk);
        rst_n = 1'b1;

        // ---- 1. bien
        for (int m = 0; m < 2; m++)
            foreach (edges[i]) foreach (edges[j]) foreach (edges[k])
                cyc(m[0], edges[i], edges[j], edges[k], 1'b0);
        // ---- 2. ngau nhien
        for (int i = 0; i < nr; i++)
            cyc(1'($urandom), int'($urandom % QI), int'($urandom % QI), int'($urandom % QI),
                ($urandom % 2048) == 0);
        // ---- 3. SCALE
        for (int vb = 0; vb < QI; vb++) begin
            cyc(1'b1, 0, vb, int'(INV128), 1'b0);
            checks++;
            if ((int'(bo[0]) * 128) % QI != vb) begin
                errors++;
                if (errors < 20) $display("SAI: SCALE b=%0d", vb);
            end
        end
        // ---- 4. nhan rieng
        for (int i = 0; i < nm; i++) begin
            int vz, vb;
            vz = int'($urandom % QI); vb = int'($urandom % QI);
            cyc(1'b0, 0, vb, vz, 1'b0);
            checks++;
            if (int'(ao[0]) != (vz * vb) % QI) begin
                errors++;
                if (errors < 20) $display("SAI: nhan rieng z=%0d b=%0d", vz, vb);
            end
        end
        cyc(1'b0, 0, 0, 0, 1'b0); cyc(1'b0, 0, 0, 0, 1'b0); cyc(1'b0, 0, 0, 0, 1'b0);

        if (errors == 0) $display("TB PASS (%0d kiem, %0d lan clr)", checks, n_clr);
        else $fatal(1, "%0d loi / %0d kiem", errors, checks);
        $finish;
    end
endmodule
