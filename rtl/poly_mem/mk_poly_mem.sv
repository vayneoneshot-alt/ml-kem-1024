// poly_mem (spec Ctrl/Mem/HostIF A.1, A.2): 16 slot x 64 word x 48 bit, 2 bank 1R1W.
// Cac khoi dung 2 cong doc logic (r0, r1) va 2 cong ghi logic (w0, w1); poly_mem
// tinh bank cho tung cong. rX_data hop le o chu ky sau rX_en.
// clear_eng ghi 0 truc tiep ca hai bank, moi chu ky mot nhom 32 hang clr_addr (A.5, D55); trong luc do
// moi bank doc dia chi 0 de thanh ghi doc cua RAM cung ve 0 khi xoa xong (S7).
module mk_poly_mem
    import mk_pkg::*;
(
    input  logic   clk,
    input  logic   rst_n,
    // cong doc logic
    input  logic   r0_en,
    input  slot_t  r0_slot,
    input  widx_t  r0_w,
    output word_t  r0_data,
    input  logic   r1_en,
    input  slot_t  r1_slot,
    input  widx_t  r1_w,
    output word_t  r1_data,
    // cong ghi logic
    input  logic   w0_en,
    input  slot_t  w0_slot,
    input  widx_t  w0_w,
    input  word_t  w0_data,
    input  logic   w1_en,
    input  slot_t  w1_slot,
    input  widx_t  w1_w,
    input  word_t  w1_data,
    // ghi 0 tu clear_eng, ca 2 bank cung nhom 32 hang (D55)
    input  logic   clr_en,
    input  clrg_t  clr_addr
);
    logic   r0_bank, r1_bank, w0_bank, w1_bank;
    localparam int unsigned NDUP = 4;    // ban sao thanh ghi chon bank, moi ban lai 1 he so (D50)
    logic [NDUP-1:0] r0_bank_q, r1_bank_q;
    baddr_t r0_addr, r1_addr, w0_addr, w1_addr;
    word_t  rd0, rd1;

    always_comb begin
        r0_bank = mem_bank(r0_slot, r0_w);
        r1_bank = mem_bank(r1_slot, r1_w);
        w0_bank = mem_bank(w0_slot, w0_w);
        w1_bank = mem_bank(w1_slot, w1_w);
        r0_addr = mem_baddr(r0_slot, r0_w);
        r1_addr = mem_baddr(r1_slot, r1_w);
        w0_addr = mem_baddr(w0_slot, w0_w);
        w1_addr = mem_baddr(w1_slot, w1_w);
    end

    // Ghep cong logic vao bank. M1 bao dam moi bank nhieu nhat 1 cong doc, 1 cong ghi.
    for (genvar b = 0; b < 2; b++) begin : g_bank
        logic   we, re;
        baddr_t wa, ra;
        word_t  wd, rd;

        always_comb begin
            if (w0_en && w0_bank == 1'(b)) begin
                we = 1'b1;  wa = w0_addr;   wd = w0_data;
            end else if (w1_en && w1_bank == 1'(b)) begin
                we = 1'b1;  wa = w1_addr;   wd = w1_data;
            end else begin
                we = 1'b0;  wa = '0;        wd = '0;
            end

            // D47: dia chi doc chon khong qua r0_en (r0_en den muon tu codec); r1 chi do poly_alu
            // dung, ra tu thanh ghi. M1 bao dam r0, r1 khong cung bank khi ca hai bat.
            re = clr_en || (r0_en && r0_bank == 1'(b)) || (r1_en && r1_bank == 1'(b));
            if (clr_en)                         ra = '0;
            else if (r1_en && r1_bank == 1'(b)) ra = r1_addr;
            else                                ra = r0_addr;
        end

        mk_ram_1r1w #(.DW(WORD_W), .DEPTH(BANK_DEPTH)) u_ram (
            .clk  (clk),
            .we   (we),
            .waddr(wa),
            .wdata(wd),
            .zen  (clr_en),
            .zgrp (clr_addr),
            .re   (re),
            .raddr(ra),
            .rdata(rd)
        );

`ifndef SYNTHESIS
        // A.1: doc va ghi cung dia chi cung chu ky -> canh bao (doc tra gia tri cu)
        always @(posedge clk)
            if (rst_n && re && we && ra == wa && !clr_en)
                $warning("CANH BAO poly_mem: doc va ghi cung dia chi bank %0d baddr %0d (doc tra gia tri cu)",
                         b, ra);
`endif
    end

    assign rd0 = g_bank[0].rd;
    assign rd1 = g_bank[1].rd;

    // nho bank cua lan doc truoc de tra du lieu ve dung cong logic; NDUP ban sao giong nhau,
    // ban i chon he so i (12 bit) -> fanout moi ban khoang 1/NDUP (D50, duong tong hop)
    for (genvar i = 0; i < int'(NDUP); i++) begin : g_sel
        mk_dup_ff u_r0 (.clk(clk), .rst_n(rst_n), .en(r0_en), .d(r0_bank), .q(r0_bank_q[i]));
        mk_dup_ff u_r1 (.clk(clk), .rst_n(rst_n), .en(r1_en), .d(r1_bank), .q(r1_bank_q[i]));
        localparam int unsigned W = WORD_W / NDUP;
        assign r0_data[W*i +: W] = r0_bank_q[i] ? rd1[W*i +: W] : rd0[W*i +: W];
        assign r1_data[W*i +: W] = r1_bank_q[i] ? rd1[W*i +: W] : rd0[W*i +: W];
    end

`ifndef SYNTHESIS
    // M1, M2, A1 (he so < q)
    always @(posedge clk) begin
        if (rst_n) begin
            if (r0_bank_q != {NDUP{r0_bank_q[0]}} || r1_bank_q != {NDUP{r1_bank_q[0]}})
                $fatal(1, "ASSERT poly_mem: ban sao thanh ghi chon bank lech nhau");
            if (r0_en && r1_en && r0_bank == r1_bank)
                $fatal(1, "ASSERT M1: hai cong doc cung bank %0d (r0 s%0d w%0d, r1 s%0d w%0d)",
                       r0_bank, r0_slot, r0_w, r1_slot, r1_w);
            if (w0_en && w1_en && w0_bank == w1_bank)
                $fatal(1, "ASSERT M1: hai cong ghi cung bank %0d (w0 s%0d w%0d, w1 s%0d w%0d)",
                       w0_bank, w0_slot, w0_w, w1_slot, w1_w);
            if (clr_en && (r0_en || r1_en || w0_en || w1_en))
                $fatal(1, "ASSERT M2: cong logic hoat dong trong luc xoa");
            if (w0_en && !word_reduced(w0_data))
                $fatal(1, "ASSERT A1: w0 ghi he so >= q (s%0d w%0d %h)", w0_slot, w0_w, w0_data);
            if (w1_en && !word_reduced(w1_data))
                $fatal(1, "ASSERT A1: w1 ghi he so >= q (s%0d w%0d %h)", w1_slot, w1_w, w1_data);
        end
    end
`endif
endmodule
