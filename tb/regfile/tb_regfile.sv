// Kiem regfile (P2.8, spec Ctrl/Mem/HostIF B.1): 64 word x 32 bit, 1 ghi, 2 doc to hop.
// 50 000 chu ky ghi/doc ngau nhien so voi mo hinh (ca cong doc rong S, D44); rst_n va clr dua moi word ve 0.
// (Duong dung thuc te - REG, KOUT, HCMP - kiem o tb_host_if.)
// Loi co y (tb/regfile/neg.txt): +neg_tb
module tb_regfile;
    import mk_pkg::*;

    logic       clk = 1'b0, rst_n = 1'b0, clr = 1'b0, we = 1'b0;
    logic [5:0] waddr = '0, ra_addr = '0, rb_addr = '0;
    beat_t      wdata = '0, ra_data, rb_data;
    logic [2:0] s_reg = '0;
    logic [255:0] s_data;

    mk_regfile dut (.*);

    always #5 clk = ~clk;

    int    errors = 0, checks = 0, n_clr = 0;
    beat_t m [64];

    task automatic fail(input string what);
        errors++;
        if (errors < 20) $display("SAI: %s", what);
    endtask

    initial begin
        foreach (m[i]) m[i] = '0;
        // ghi trong reset khong co tac dung
        we = 1'b1; waddr = 6'd5; wdata = 32'h1234_5678;
        repeat (3) @(negedge clk);
        we = 1'b0;
        rst_n = 1'b1;
        for (int c = 0; c < 50000; c++) begin
            we = 1'($urandom); waddr = 6'($urandom); wdata = $urandom;
            ra_addr = 6'($urandom); rb_addr = 6'($urandom); s_reg = 3'($urandom);
            clr = ($urandom % 1000) == 0;
            #1;
            checks += 2;
            if (ra_data !== (m[ra_addr] ^ ($test$plusargs("neg_tb") && c == 77 ? 32'h1 : 32'h0)))
                fail($sformatf("doc A [%0d] = %h, ky vong %h", ra_addr, ra_data, m[ra_addr]));
            if (rb_data !== m[rb_addr]) fail($sformatf("doc B [%0d] = %h, ky vong %h", rb_addr, rb_data, m[rb_addr]));
            for (int i = 0; i < 8; i++) begin
                checks++;
                if (s_data[32*i +: 32] !== m[{s_reg, 3'(i)}])
                    fail($sformatf("doc S reg %0d word %0d = %h, ky vong %h", s_reg, i, s_data[32*i +: 32], m[{s_reg, 3'(i)}]));
            end
            @(negedge clk);
            if (clr) begin foreach (m[i]) m[i] = '0; n_clr++; end
            else if (we) m[waddr] = wdata;
        end
        clr = 1'b0; we = 1'b0;
        rst_n = 1'b0; @(negedge clk); rst_n = 1'b1;
        for (int i = 0; i < 64; i++) begin
            ra_addr = 6'(i); #1;
            checks++;
            if (ra_data !== '0) fail($sformatf("sau rst_n word %0d = %h", i, ra_data));
        end
        if (errors == 0) $display("TB PASS (%0d kiem, %0d lan clr)", checks, n_clr);
        else $fatal(1, "%0d loi / %0d kiem", errors, checks);
        $finish;
    end
endmodule
