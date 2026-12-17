// c_buf (spec Ctrl/Mem/HostIF A.4): RAM 392 x 32 bit luu c (Decaps) va bo so sanh voi c'.
// - Ghi (dich CBUF_WR): c_buf[wp] <- wr_data, wp++.
// - So sanh (dich CCMP, luon san sang): chu ky 1 chot nhip va doc c_buf[cp], cp++;
//   chu ky 2 so sanh, neq <- neq | (nhip != c_buf[cp]). Khong dung som (S5).
// - neq chi noi toi mux KOUT (H2). clr (lenh CLEAR) xoa con tro, pipeline va neq.
// - zero_en/zero_addr: clear_eng ghi 0 nhom 32 hang zero_addr (A.5, D55); dong thoi doc dia chi 0 de thanh
//   ghi doc ve 0.
module mk_c_buf
    import mk_pkg::*;
(
    input  logic               clk,
    input  logic               rst_n,
    input  logic               clr,
    // ghi c
    input  logic               wr_en,
    input  beat_t              wr_data,
    // so sanh c'
    input  logic               cmp_en,
    input  beat_t              cmp_data,
    // ghi 0 tu clear_eng
    input  logic               zero_en,
    input  clrg_t              zero_addr,
    output logic               neq
);
    logic [CBUF_AW-1:0] wp_q, cp_q;
    logic               cmp_v_q;
    beat_t              cmp_d_q;
    logic               neq_q;

    logic               we, re;
    logic [CBUF_AW-1:0] wa, ra;
    beat_t              wd, rd;

    always_comb begin
        we = wr_en;
        wa = wp_q;
        wd = wr_data;
        re = zero_en | cmp_en;
        ra = zero_en ? '0 : cp_q;
    end

    mk_ram_1r1w #(.DW(BEAT_W), .DEPTH(CBUF_DEPTH)) u_ram (
        .clk  (clk),
        .we   (we),
        .waddr(wa),
        .wdata(wd),
        .zen  (zero_en),
        .zgrp (zero_addr),
        .re   (re),
        .raddr(ra),
        .rdata(rd)
    );

    always_ff @(posedge clk) begin
        if (!rst_n || clr) begin
            wp_q    <= '0;
            cp_q    <= '0;
            cmp_v_q <= 1'b0;
            cmp_d_q <= '0;
            neq_q   <= 1'b0;
        end else begin
            if (wr_en) wp_q <= wp_q + 1'b1;
            cmp_v_q <= cmp_en;
            if (cmp_en) begin
                cmp_d_q <= cmp_data;
                cp_q    <= cp_q + 1'b1;
            end
            if (cmp_v_q) neq_q <= neq_q | (cmp_d_q != rd);
        end
    end

    assign neq = neq_q;

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (rst_n && !clr) begin
            if (wr_en && 32'(wp_q) >= CBUF_DEPTH) $fatal(1, "ASSERT c_buf: ghi qua %0d nhip", CBUF_DEPTH);
            if (cmp_en && 32'(cp_q) >= CBUF_DEPTH) $fatal(1, "ASSERT c_buf: so sanh qua %0d nhip", CBUF_DEPTH);
            if (zero_en && (wr_en || cmp_en)) $fatal(1, "ASSERT M2: c_buf ghi/so sanh trong luc xoa");
        end
        if (rst_n && clr && (wr_en || cmp_en)) $fatal(1, "ASSERT c_buf: ghi/so sanh cung chu ky clr");
    end
`endif
endmodule
