// host_if / byte mover (spec Ctrl/Mem/HostIF B.2, B.3; Spec_Top 3.4, BP3).
// Lenh MOVE (tu ctrl): mot nguon -> mot tap dich, n nhip 32 bit; idx dem 0..n-1.
//   fire = src_valid && moi dich ready. Moi dich nhan nhip dung chu ky fire (BP3).
//   Dich CDST (bit 7) thay bang HOST (cdst = 0) hoac CCMP (cdst = 1).
//   Xong: done = 1 cung chu ky fire nhip cuoi; neu co CCMP thi 2 chu ky sau
//   (pipeline so sanh cua c_buf da cap nhat neq).
// Lenh KIMM: dua {16'b0, imm} vao Keccak, ab_nb = nb, ab_last = 1; done cung chu ky Keccak nhan.
// Nguon KOUT: neq ? K-bar[idx] : K[idx] (mux, H2: neq khong di dau khac).
// Dich HCMP: hcmp_ne = 1 (xung) khi nhip khac h[idx]; ctrl OR vao dkerr.
module mk_host_if
    import mk_pkg::*;
(
    input  logic        clk,
    input  logic        rst_n,
    // lenh tu ctrl
    input  logic        mv_start,
    input  logic [2:0]  mv_src,
    input  logic [7:0]  mv_dst,
    input  logic [6:0]  mv_n,
    input  logic [2:0]  mv_reg,
    input  logic        mv_klast,
    input  logic        cdst,           // thanh ghi cdst cua ctrl (CALL): 0 HOST, 1 CCMP
    input  logic        km_start,
    input  logic [15:0] km_imm,
    input  logic [1:0]  km_nb,
    output logic        done,
    output logic        hcmp_ne,
    // host
    input  beat_t       in_data,
    input  logic        in_valid,
    output logic        in_ready,
    output beat_t       out_data,
    output logic        out_valid,
    input  logic        out_ready,
    // keccak
    output beat_t       kc_ab_data,
    output logic [2:0]  kc_ab_nb,
    output logic        kc_ab_last,
    output logic        kc_ab_valid,
    input  logic        kc_ab_ready,
    input  beat_t       kc_sq_data,
    input  logic        kc_sq_valid,
    output logic        kc_sq_ready,
    // codec
    output beat_t       cd_ci_data,
    output logic        cd_ci_valid,
    input  logic        cd_ci_ready,
    input  beat_t       cd_co_data,
    input  logic        cd_co_valid,
    output logic        cd_co_ready,
    // c_buf
    output logic        cb_wr_en,
    output beat_t       cb_wr_data,
    output logic        cb_cmp_en,
    output beat_t       cb_cmp_data,
    input  logic        neq,
    // regfile
    output logic        rf_we,
    output logic [5:0]  rf_waddr,
    output beat_t       rf_wdata,
    output logic [5:0]  rf_ra_addr,
    input  beat_t       rf_ra_data,
    output logic [5:0]  rf_rb_addr,
    input  beat_t       rf_rb_data
);
    logic        mv_q, km_q;
    logic [2:0]  src_q;
    logic [6:0]  dst_q;            // da thay CDST
    logic [6:0]  n_q, idx_q;
    logic [2:0]  reg_q;
    logic        klast_q;
    logic [15:0] imm_q;
    logic [1:0]  nb_q;
    logic [1:0]  cw_q;             // dem cho pipeline CCMP sau nhip cuoi

    logic run;                     // con nhip can truyen
    assign run = mv_q && (idx_q != n_q);

    // ------------------------------------------------------------ nguon
    logic  src_v;
    beat_t src_d;
    always_comb begin
        src_v = 1'b0;
        src_d = '0;
        case (src_q)
            SRC_HOST:   begin src_v = in_valid;    src_d = in_data; end
            SRC_REG:    begin src_v = 1'b1;        src_d = rf_ra_data; end
            SRC_KOUT:   begin src_v = 1'b1;        src_d = neq ? rf_rb_data : rf_ra_data; end
            SRC_KECCAK: begin src_v = kc_sq_valid; src_d = kc_sq_data; end
            SRC_CODEC:  begin src_v = cd_co_valid; src_d = cd_co_data; end
            default: ;
        endcase
    end

    // dia chi doc regfile: A = REG[idx] / K[idx] (KOUT) / h[idx] (HCMP); B = K-bar[idx]
    always_comb begin
        if (src_q == SRC_KOUT)      rf_ra_addr = {REG_K, idx_q[2:0]};
        else if (dst_q[DST_HCMP])   rf_ra_addr = {REG_H, idx_q[2:0]};
        else                        rf_ra_addr = {reg_q, idx_q[2:0]};
        rf_rb_addr = {REG_KBAR, idx_q[2:0]};
    end

    // ------------------------------------------------------------ dich
    logic rdy_host, rdy_kc, rdy_cd;
    assign rdy_host = !dst_q[DST_HOST]   || out_ready;
    assign rdy_kc   = !dst_q[DST_KECCAK] || kc_ab_ready;
    assign rdy_cd   = !dst_q[DST_CODEC]  || cd_ci_ready;    // REG, CBUF_WR, HCMP, CCMP luon san sang

    logic fire;
    assign fire = run && src_v && rdy_host && rdy_kc && rdy_cd;

    // ready cho nguon: moi dich san sang
    assign in_ready    = run && (src_q == SRC_HOST)   && rdy_host && rdy_kc && rdy_cd;
    assign kc_sq_ready = run && (src_q == SRC_KECCAK) && rdy_host && rdy_kc && rdy_cd;
    assign cd_co_ready = run && (src_q == SRC_CODEC)  && rdy_host && rdy_kc && rdy_cd;

    // valid cho dich: nguon valid va cac dich KHAC san sang
    assign out_valid   = run && dst_q[DST_HOST] && src_v && rdy_kc && rdy_cd;
    assign out_data    = out_valid ? src_d : '0;
    assign cd_ci_valid = run && dst_q[DST_CODEC] && src_v && rdy_host && rdy_kc;
    assign cd_ci_data  = src_d;

    always_comb begin
        if (km_q) begin
            kc_ab_valid = 1'b1;
            kc_ab_data  = {16'd0, imm_q};
            kc_ab_nb    = {1'b0, nb_q};
            kc_ab_last  = 1'b1;
        end else begin
            kc_ab_valid = run && dst_q[DST_KECCAK] && src_v && rdy_host && rdy_cd;
            kc_ab_data  = src_d;
            kc_ab_nb    = 3'd4;
            kc_ab_last  = klast_q && (idx_q == n_q - 7'd1);
        end
    end

    assign rf_we       = fire && dst_q[DST_REG];
    assign rf_waddr    = {reg_q, idx_q[2:0]};
    assign rf_wdata    = src_d;
    assign cb_wr_en    = fire && dst_q[DST_CBUF_WR];
    assign cb_wr_data  = src_d;
    assign cb_cmp_en   = fire && dst_q[DST_CCMP];
    assign cb_cmp_data = src_d;
    assign hcmp_ne     = fire && dst_q[DST_HCMP] && (src_d != rf_ra_data);

    // ------------------------------------------------------------ xong
    logic last, km_fire;
    assign last    = fire && (idx_q == n_q - 7'd1);
    assign km_fire = km_q && kc_ab_ready;
    assign done    = km_fire || (last && !dst_q[DST_CCMP]) || (cw_q == 2'd1);

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            mv_q <= 1'b0; km_q <= 1'b0; src_q <= '0; dst_q <= '0; n_q <= '0; idx_q <= '0;
            reg_q <= '0; klast_q <= 1'b0; imm_q <= '0; nb_q <= '0; cw_q <= '0;
        end else if (mv_start) begin
            mv_q <= 1'b1; src_q <= mv_src; n_q <= mv_n; idx_q <= '0; reg_q <= mv_reg;
            klast_q <= mv_klast; cw_q <= '0;
            dst_q <= mv_dst[6:0]
                   | (mv_dst[DST_CDST] ? (cdst ? 7'(1 << DST_CCMP) : 7'(1 << DST_HOST)) : 7'd0);
        end else if (km_start) begin
            km_q <= 1'b1; imm_q <= km_imm; nb_q <= km_nb;
        end else begin
            if (km_fire) begin km_q <= 1'b0; imm_q <= '0; nb_q <= '0; end
            if (fire) idx_q <= idx_q + 1'b1;
            if (last && dst_q[DST_CCMP]) cw_q <= 2'd2;
            else if (cw_q != 2'd0) cw_q <= cw_q - 1'b1;
            if ((last && !dst_q[DST_CCMP]) || cw_q == 2'd1) begin
                mv_q <= 1'b0; src_q <= '0; dst_q <= '0; n_q <= '0; idx_q <= '0;
                reg_q <= '0; klast_q <= 1'b0;
            end
        end
    end

`ifndef SYNTHESIS
    // H1 (out_valid / out_data on dinh khi chua nhan), lenh moi khi dang ban, n hop le,
    // nguon/dich khop B.2 (REG, KOUT, HCMP: n = 8; khong vua HOST vua CDST->HOST)
    logic  ov_d, of_d;
    beat_t od_d;
    always @(posedge clk) begin
        if (!rst_n) begin
            ov_d <= 1'b0; of_d <= 1'b0; od_d <= '0;
        end else begin
            if ((mv_start || km_start) && (mv_q || km_q)) $fatal(1, "ASSERT host_if: lenh moi khi dang ban");
            if (mv_start && km_start) $fatal(1, "ASSERT host_if: MOVE va KIMM cung chu ky");
            if (mv_start && (mv_n == '0 || mv_src > 3'(SRC_CODEC) || mv_dst == '0))
                $fatal(1, "ASSERT host_if: MOVE sai (src %0d, dst %b, n %0d)", mv_src, mv_dst, mv_n);
            if (mv_start && (mv_src == 3'(SRC_REG) || mv_src == 3'(SRC_KOUT) || mv_dst[DST_REG]
                             || mv_dst[DST_HCMP]) && mv_n != 7'd8)
                $fatal(1, "ASSERT host_if: REG/KOUT/HCMP can n = 8 (n = %0d)", mv_n);
            if (km_start && (km_nb == 2'd0 || km_nb == 2'd3 || (km_nb == 2'd1 && km_imm[15:8] != '0)))
                $fatal(1, "ASSERT host_if: KIMM nb = %0d imm = %h", km_nb, km_imm);
            if (ov_d && !of_d && (!out_valid || out_data != od_d))
                $fatal(1, "ASSERT H1: out_valid/out_data doi khi host chua nhan");
            ov_d <= out_valid; of_d <= out_valid && out_ready; od_d <= out_data;
        end
    end
`endif
endmodule
