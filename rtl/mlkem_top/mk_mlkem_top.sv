// mk_mlkem_top: loi ML-KEM-1024 (Spec_Top muc 3, 4).
// Chi noi day giua cac khoi; logic duy nhat o day la cac mux chu so huu do ctrl chon:
//   - cong poly_mem theo pm_sel (0 poly_alu, 1 codec, 2 sample_cbd2), Spec Ctrl/Mem/HostIF A.2;
//   - luong vat Keccak theo sq_sel (0 host_if, 1 sample_cbd2, 2 sample_ntt), Spec_Top 4.2 [6a], [6b].
// Cong cua khoi khong so huu bi chan (en = 0, valid = 0); assertion bao neu khoi do van dung cong.
module mk_mlkem_top
    import mk_pkg::*;
(
    input  logic        clk,
    input  logic        rst_n,
    input  logic        start,
    input  logic [2:0]  op,
    output logic        busy,
    output logic        done,
    output logic [2:0]  status,
    input  beat_t       in_data,
    input  logic        in_valid,
    output logic        in_ready,
    output beat_t       out_data,
    output logic        out_valid,
    input  logic        out_ready
);
    localparam logic [1:0] SEL_ALU = 2'd0, SEL_CODEC = 2'd1, SEL_CBD = 2'd2;
    localparam logic [1:0] SQ_HIF = 2'd0, SQ_CBD = 2'd1, SQ_NTT = 2'd2;

    // ------------------------------------------------------------ tin hieu ctrl
    logic        clr, ce_start, ce_done;
    logic        kc_init;
    logic [1:0]  kc_kmode;
    logic        kc_seed;
    logic [2:0]  kc_sreg;
    logic [255:0] rf_s_data;
    logic        mv_start, mv_klast, cdst, km_start;
    logic [2:0]  mv_src, mv_reg;
    logic [7:0]  mv_dst;
    logic [6:0]  mv_n;
    logic [15:0] km_imm;
    logic [1:0]  km_nb;
    logic        hif_done, hcmp_ne;
    logic        cd_start, cd_chk, cd_done, cd_err;
    logic [3:0]  cd_cop;
    slot_t       cd_slot;
    logic        cbd_start, cbd_done, sn_start;
    slot_t       cbd_slot;
    logic        alu_start, alu_acc, alu_done;
    logic [2:0]  alu_aop;
    slot_t       alu_dst, alu_a, alu_b;
    logic [1:0]  pm_sel, sq_sel;

    mk_ctrl u_ctrl (
        .clk, .rst_n, .start, .op, .busy, .done, .status,
        .clr, .ce_start, .ce_done,
        .kc_init, .kc_kmode, .kc_seed, .kc_sreg,
        .mv_start, .mv_src, .mv_dst, .mv_n, .mv_reg, .mv_klast, .cdst,
        .km_start, .km_imm, .km_nb, .hif_done, .hcmp_ne,
        .cd_start, .cd_cop, .cd_slot, .cd_chk, .cd_done, .cd_err,
        .cbd_start, .cbd_slot, .cbd_done, .sn_start,
        .alu_start, .alu_aop, .alu_dst, .alu_a, .alu_b, .alu_acc, .alu_done,
        .pm_sel, .sq_sel
    );

    // ------------------------------------------------------------ xoa
    logic               pm_zero_en, cb_zero_en;
    clrg_t              pm_zero_addr;
    clrg_t              cb_zero_addr;
    logic               ce_busy;

    mk_clear_eng u_clear (
        .clk, .rst_n, .start(ce_start), .busy(ce_busy), .done(ce_done),
        .pm_zero_en, .pm_zero_addr, .cb_zero_en, .cb_zero_addr
    );

    // ------------------------------------------------------------ keccak
    beat_t      kc_ab_data, kc_sq_data, kc_sq_hi;
    logic [2:0] kc_ab_nb;
    logic       kc_ab_last, kc_ab_valid, kc_ab_ready;
    logic       kc_sq_valid, kc_sq_ready, kc_sq_two_ok, sn_in_two;

    mk_keccak u_keccak (
        .clk, .rst_n, .clr, .init(kc_init), .kmode(kc_kmode),
        .seed(kc_seed), .seed_data(rf_s_data), .seed_imm(km_imm), .seed_nb(km_nb),
        .ab_data(kc_ab_data), .ab_nb(kc_ab_nb), .ab_last(kc_ab_last),
        .ab_valid(kc_ab_valid), .ab_ready(kc_ab_ready),
        .sq_data(kc_sq_data), .sq_valid(kc_sq_valid), .sq_ready(kc_sq_ready),
        .sq_hi(kc_sq_hi), .sq_two_ok(kc_sq_two_ok), .sq_two(sn_in_two && sq_sel == SQ_NTT)
    );

    // mux luong vat: data chung, valid chi toi khoi duoc chon, ready lay tu khoi duoc chon
    logic hif_sq_ready, cbd_in_ready, sn_in_ready;
    always_comb begin
        unique case (sq_sel)
            SQ_CBD:  kc_sq_ready = cbd_in_ready;
            SQ_NTT:  kc_sq_ready = sn_in_ready;
            default: kc_sq_ready = hif_sq_ready;
        endcase
    end

    // ------------------------------------------------------------ regfile
    logic       rf_we;
    logic [5:0] rf_waddr, rf_ra_addr, rf_rb_addr;
    beat_t      rf_wdata, rf_ra_data, rf_rb_data;

    mk_regfile u_regfile (
        .clk, .rst_n, .clr, .we(rf_we), .waddr(rf_waddr), .wdata(rf_wdata),
        .ra_addr(rf_ra_addr), .ra_data(rf_ra_data), .rb_addr(rf_rb_addr), .rb_data(rf_rb_data),
        .s_reg(kc_sreg), .s_data(rf_s_data)
    );

    // ------------------------------------------------------------ c_buf
    logic  cb_wr_en, cb_cmp_en, neq;
    beat_t cb_wr_data, cb_cmp_data;

    mk_c_buf u_c_buf (
        .clk, .rst_n, .clr, .wr_en(cb_wr_en), .wr_data(cb_wr_data),
        .cmp_en(cb_cmp_en), .cmp_data(cb_cmp_data),
        .zero_en(cb_zero_en), .zero_addr(cb_zero_addr), .neq
    );

    // ------------------------------------------------------------ host_if
    beat_t cd_ci_data, cd_co_data;
    logic  cd_ci_valid, cd_ci_ready, cd_co_valid, cd_co_ready;

    mk_host_if u_host_if (
        .clk, .rst_n,
        .mv_start, .mv_src, .mv_dst, .mv_n, .mv_reg, .mv_klast, .cdst,
        .km_start, .km_imm, .km_nb, .done(hif_done), .hcmp_ne,
        .in_data, .in_valid, .in_ready, .out_data, .out_valid, .out_ready,
        .kc_ab_data, .kc_ab_nb, .kc_ab_last, .kc_ab_valid, .kc_ab_ready,
        .kc_sq_data, .kc_sq_valid(kc_sq_valid && sq_sel == SQ_HIF), .kc_sq_ready(hif_sq_ready),
        .cd_ci_data, .cd_ci_valid, .cd_ci_ready, .cd_co_data, .cd_co_valid, .cd_co_ready,
        .cb_wr_en, .cb_wr_data, .cb_cmp_en, .cb_cmp_data, .neq,
        .rf_we, .rf_waddr, .rf_wdata, .rf_ra_addr, .rf_ra_data, .rf_rb_addr, .rf_rb_data
    );

    // ------------------------------------------------------------ poly_mem va cac khoi dung no
    word_t pm_r0_data, pm_r1_data;

    // poly_alu
    logic  a_r0_en, a_r1_en, a_w0_en, a_w1_en;
    slot_t a_r0_slot, a_r1_slot, a_w0_slot, a_w1_slot;
    widx_t a_r0_w, a_r1_w, a_w0_w, a_w1_w;
    word_t a_w0_data, a_w1_data;
    // codec
    logic  c_r0_en, c_w0_en;
    slot_t c_r0_slot, c_w0_slot;
    widx_t c_r0_w, c_w0_w;
    word_t c_w0_data;
    // sample_cbd2
    logic  b_w0_en;
    slot_t b_w0_slot;
    widx_t b_w0_w;
    word_t b_w0_data;
    // sample_ntt -> poly_alu
    word_t sn_so_data;
    logic  sn_so_valid, sn_so_ready, sn_done;

    mk_codec u_codec (
        .clk, .rst_n, .clr, .start(cd_start), .cop(cd_cop), .slot(cd_slot), .chk(cd_chk),
        .done(cd_done), .err(cd_err),
        .ci_data(cd_ci_data), .ci_valid(cd_ci_valid), .ci_ready(cd_ci_ready),
        .co_data(cd_co_data), .co_valid(cd_co_valid), .co_ready(cd_co_ready),
        .r0_en(c_r0_en), .r0_slot(c_r0_slot), .r0_w(c_r0_w), .r0_data(pm_r0_data),
        .w0_en(c_w0_en), .w0_slot(c_w0_slot), .w0_w(c_w0_w), .w0_data(c_w0_data)
    );

    mk_sample_cbd2 u_cbd2 (
        .clk, .rst_n, .clr, .start(cbd_start), .slot(cbd_slot), .done(cbd_done),
        .in_data(kc_sq_data), .in_valid(kc_sq_valid && sq_sel == SQ_CBD), .in_ready(cbd_in_ready),
        .w0_en(b_w0_en), .w0_slot(b_w0_slot), .w0_w(b_w0_w), .w0_data(b_w0_data)
    );

    mk_sample_ntt u_sntt (
        .clk, .rst_n, .clr, .start(sn_start), .done(sn_done),
        .in_data(kc_sq_data), .in_valid(kc_sq_valid && sq_sel == SQ_NTT), .in_ready(sn_in_ready),
        .in_hi(kc_sq_hi), .in_two_ok(kc_sq_two_ok && sq_sel == SQ_NTT), .in_two(sn_in_two),
        .so_data(sn_so_data), .so_valid(sn_so_valid), .so_ready(sn_so_ready)
    );

    mk_poly_alu u_alu (
        .clk, .rst_n, .clr, .start(alu_start), .aop(alu_aop),
        .s_dst(alu_dst), .s_a(alu_a), .s_b(alu_b), .acc(alu_acc), .done(alu_done),
        .si_data(sn_so_data), .si_valid(sn_so_valid), .si_ready(sn_so_ready),
        .r0_en(a_r0_en), .r0_slot(a_r0_slot), .r0_w(a_r0_w), .r0_data(pm_r0_data),
        .r1_en(a_r1_en), .r1_slot(a_r1_slot), .r1_w(a_r1_w), .r1_data(pm_r1_data),
        .w0_en(a_w0_en), .w0_slot(a_w0_slot), .w0_w(a_w0_w), .w0_data(a_w0_data),
        .w1_en(a_w1_en), .w1_slot(a_w1_slot), .w1_w(a_w1_w), .w1_data(a_w1_data)
    );

    // mux cong poly_mem
    logic  p_r0_en, p_r1_en, p_w0_en, p_w1_en;
    slot_t p_r0_slot, p_r1_slot, p_w0_slot, p_w1_slot;
    widx_t p_r0_w, p_r1_w, p_w0_w, p_w1_w;
    word_t p_w0_data, p_w1_data;

    always_comb begin
        // mac dinh: poly_alu
        p_r0_en = a_r0_en && pm_sel == SEL_ALU;  p_r0_slot = a_r0_slot;  p_r0_w = a_r0_w;
        p_w0_en = a_w0_en && pm_sel == SEL_ALU;  p_w0_slot = a_w0_slot;  p_w0_w = a_w0_w;
        p_w0_data = a_w0_data;
        unique case (pm_sel)
            SEL_CODEC: begin
                p_r0_en = c_r0_en;  p_r0_slot = c_r0_slot;  p_r0_w = c_r0_w;
                p_w0_en = c_w0_en;  p_w0_slot = c_w0_slot;  p_w0_w = c_w0_w;  p_w0_data = c_w0_data;
            end
            SEL_CBD: begin
                p_w0_en = b_w0_en;  p_w0_slot = b_w0_slot;  p_w0_w = b_w0_w;  p_w0_data = b_w0_data;
            end
            default: ;
        endcase
    end
    assign p_r1_en   = a_r1_en && pm_sel == SEL_ALU;
    assign p_r1_slot = a_r1_slot;
    assign p_r1_w    = a_r1_w;
    assign p_w1_en   = a_w1_en && pm_sel == SEL_ALU;
    assign p_w1_slot = a_w1_slot;
    assign p_w1_w    = a_w1_w;
    assign p_w1_data = a_w1_data;

    mk_poly_mem u_poly_mem (
        .clk, .rst_n,
        .r0_en(p_r0_en), .r0_slot(p_r0_slot), .r0_w(p_r0_w), .r0_data(pm_r0_data),
        .r1_en(p_r1_en), .r1_slot(p_r1_slot), .r1_w(p_r1_w), .r1_data(pm_r1_data),
        .w0_en(p_w0_en), .w0_slot(p_w0_slot), .w0_w(p_w0_w), .w0_data(p_w0_data),
        .w1_en(p_w1_en), .w1_slot(p_w1_slot), .w1_w(p_w1_w), .w1_data(p_w1_data),
        .clr_en(pm_zero_en), .clr_addr(pm_zero_addr)
    );

`ifndef SYNTHESIS
    // T1: khoi khong so huu khong duoc dung cong poly_mem (lich ctrl phai bao trum moi truy cap)
    always @(posedge clk) if (rst_n) begin
        if (pm_sel != SEL_ALU && (a_r0_en || a_r1_en || a_w0_en || a_w1_en))
            $fatal(1, "ASSERT T1: poly_alu dung poly_mem khi pm_sel=%0d", pm_sel);
        if (pm_sel != SEL_CODEC && (c_r0_en || c_w0_en))
            $fatal(1, "ASSERT T1: codec dung poly_mem khi pm_sel=%0d", pm_sel);
        if (pm_sel != SEL_CBD && b_w0_en)
            $fatal(1, "ASSERT T1: sample_cbd2 ghi poly_mem khi pm_sel=%0d", pm_sel);
        if (sq_sel == 2'd3)
            $fatal(1, "ASSERT T2: sq_sel = 3");
        if (pm_sel == 2'd3)
            $fatal(1, "ASSERT T1: pm_sel = 3");
    end
`endif

    // tin hieu khong dung
    logic unused;
    assign unused = ^{ce_busy, sn_done};   // BMS xong theo poly_alu.done
endmodule
