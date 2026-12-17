// poly_alu (spec NTT/ALU): NTT, NTT^-1, BMS, BMM, ADD, SUB tren poly_mem qua 4 cong logic.
// Lich bam dung model/alu_cycle.py (D26). Gioc: start o chu ky S; chu ky tuong doi t = 0
// la S+1 (lan phat doc som nhat). done = 1 o chu ky sau lan ghi cuoi.
// D47 (OPT-RAM): bon cong poly_mem (r0, r1, w0, w1) ra tu thanh ghi. Lenh doc quyet dinh o t
// toi RAM o t+1; ket qua ghi tinh o t toi RAM o t+1. Ben trong, moi mo ta "doc o t" duoi day
// la chu ky RAM doc (= phat + 1); toan bo pipeline sau phat doc tre them 1 chu ky (*_pre).
//   - Butterfly (CT/GS/SCALE): doc o t, du lieu ve t+1 vao 4 lan bf_unit, ghi o t+1+L_MM.
//     Giua hai tang NTT cho L_MM+1 chu ky (A3).
//   - BaseMul: word w bat dau o c0 (doc g qua r0, f qua r1 neu BMM), c0+1 doc dst (acc).
//     Cap p vao tang A o c0+1+p: lan 0, 1, 2 tinh P0, P1, P2 (CT voi a = 0 la phep nhan);
//     thanh ghi; lan 3 tinh c0 = P0 + P1*gamma (CT voi a = P0, b = P1, z = gamma);
//     thanh ghi; cong don. Ghi dst[w] o c0 + 4 + 2*L_MM.
//   - BMS (D42): moi chu ky mot word khi si_valid; doc g[w] qua r0 va dst[w] cu qua r1 cung
//     chu ky c0 (dst, g khac parity, A4). Ca hai cap vao tang A o c0+1: cap 0 o lan 0..3,
//     cap 1 o lan 4..7 (gamma doi dau). Ghi dst[w] o c0 + 3 + 2*L_MM.
//   - ADD/SUB: ghi o chu ky sau lan doc toan hang cuoi; cung parity thi doc tuan tu qua r0.
module mk_poly_alu
    import mk_pkg::*;
(
    input  logic        clk,
    input  logic        rst_n,
    input  logic        clr,
    input  logic        start,
    input  logic [2:0]  aop,
    input  slot_t       s_dst,
    input  slot_t       s_a,
    input  slot_t       s_b,
    input  logic        acc,
    output logic        done,
    // luong tu sample_ntt (BMS)
    input  word_t       si_data,
    input  logic        si_valid,
    output logic        si_ready,
    // cong poly_mem
    output logic        r0_en,
    output slot_t       r0_slot,
    output widx_t       r0_w,
    input  word_t       r0_data,
    output logic        r1_en,
    output slot_t       r1_slot,
    output widx_t       r1_w,
    input  word_t       r1_data,
    output logic        w0_en,
    output slot_t       w0_slot,
    output widx_t       w0_w,
    output word_t       w0_data,
    output logic        w1_en,
    output slot_t       w1_slot,
    output widx_t       w1_w,
    output word_t       w1_data
);
    localparam int unsigned L   = L_MM;
    localparam int unsigned G44 = (2 * L > 4) ? 2 * L - 4 : 0;   // cho R4 128 <-> 32 (D48)
    localparam int unsigned NBP = L + 4;          // bp[0..L+3]: tang 2 radix-4 can toi bp[L+3]
    localparam int unsigned NBM = 2 * L + 4;      // so tang dieu khien cap BaseMul (0 .. 2L+3; D49 +1)
    localparam int unsigned NDD = 2 * L + 3;      // do dai hang doi word dst cu

    localparam logic [1:0] K_R4 = 2'd0, K_LEN2 = 2'd1, K_SCALE = 2'd2;

    // ------------------------------------------------------------ thanh ghi lenh
    logic       busy_q, fe_q;
    logic       bms_go_q;      // = fe_q && is_bms, chot san cho si_ready (D47, duong tong hop)
    slot_t      dst_q, a_q, b_q;
    logic       acc_q, same_q;
    logic [2:0] st_q;
    widx_t      j_q;
    logic [2:0] gap_q;
    logic       ph_q;

    // co giai ma lenh chot san luc start (D49: thay giai ma op_q, bo tang giai ma khoi duong toan hang)
    logic is_ntt, is_intt, is_bf, is_bms, is_bmm, is_bm, is_as, is_sub;
    always_ff @(posedge clk) begin
        if (!rst_n || clr) begin
            {is_ntt, is_intt, is_bf, is_bms, is_bmm, is_bm, is_as, is_sub} <= '0;
        end else if (start) begin
            is_ntt  <= aop == AOP_NTT;
            is_intt <= aop == AOP_INTT;
            is_bf   <= (aop == AOP_NTT) | (aop == AOP_INTT);
            is_bms  <= aop == AOP_BMS;
            is_bmm  <= aop == AOP_BMM;
            is_bm   <= (aop == AOP_BMS) | (aop == AOP_BMM);
            is_as   <= (aop == AOP_ADD) | (aop == AOP_SUB);
            is_sub  <= aop == AOP_SUB;
        end
    end

    // Ban chep cua is_bm, is_bms, is_intt cho tung lan (D54): moi co lai mux dau vao 3 x 12 bit
    // va duong gs cua 8 lan; ABC dem fanout bang chuoi BUF_X1 nen chia ra 8 ban, moi ban mot lan.
    // Moi ban la mot mk_dup_ff (keep_hierarchy) de Yosys khong gop lai.
    logic [7:0] lbm, lbms, lgs;
    for (genvar l = 0; l < 8; l++) begin : g_flag
        mk_dup_ff u_bm  (.clk(clk), .rst_n(rst_n), .en(start || clr),
                         .d(!clr && ((aop == AOP_BMS) || (aop == AOP_BMM))), .q(lbm[l]));
        mk_dup_ff u_bms (.clk(clk), .rst_n(rst_n), .en(start || clr),
                         .d(!clr && (aop == AOP_BMS)), .q(lbms[l]));
        mk_dup_ff u_gs  (.clk(clk), .rst_n(rst_n), .en(start || clr),
                         .d(!clr && (aop == AOP_INTT)), .q(lgs[l]));   // GS ca NTT^-1, SCALE = GS a = 0
    end

    // ------------------------------------------------------------ phat lenh NTT / NTT^-1 (radix-4, D48)
    // Moi luot 32 chu ky (j = 0..31):
    //   NTT : st 0, 1, 2 = R4 gop (128, 64), (32, 16), (8, 4); st 3 = LEN2
    //   INTT: st 0 = LEN2; st 1, 2, 3 = R4 gop (4, 8), (16, 32), (64, 128); st 4 = SCALE 2 word
    // R4: nhom qi = j >> 1, nua h = j[0]; e = 2^le word; w = quad goc; b = khoi lon.
    //   NTT  h0 doc (w, w+2e), h1 doc (w+e, w+3e); INTT h0 (w, w+e), h1 (w+2e, w+3e).
    //   k1: zeta tang 1 cua nua nay; k2: zeta tang 2 cua lo (A voi h0, B voi h1).
    logic [1:0] kind_c;
    logic [2:0] le_c;
    logic [2:0] last_st;
    widx_t      w_c, w2_c, wq_c;
    logic [3:0] qi_c;
    logic [6:0] k1_c, k2_c, bs_c, bb_c;
    logic       iss_bf;
    logic [2:0] gnext_c;         // so chu ky cho truoc luot st_q + 1

    always_comb begin
        kind_c  = K_R4;
        le_c    = 3'd0;
        last_st = is_ntt ? 3'd3 : 3'd4;
        if (is_ntt) begin
            if (st_q == 3'd3) kind_c = K_LEN2;
            else              le_c   = 3'd4 - {st_q[1:0], 1'b0};          // 4, 2, 0
        end else begin
            if (st_q == 3'd0)      kind_c = K_LEN2;
            else if (st_q == 3'd4) kind_c = K_SCALE;
            else                   le_c   = {st_q[1:0] - 2'd1, 1'b0};     // 0, 2, 4
        end
        // cho giua hai luot (khop model/alu_r4.py): R4 -> R4: 0, rieng 128 <-> 32: max(0, 2L - 4);
        // R4 -> LEN2 / SCALE: L + 2
        if (is_ntt) gnext_c = (st_q == 3'd2) ? 3'(L + 2) : (st_q == 3'd0) ? 3'(G44) : 3'd0;
        else        gnext_c = (st_q == 3'd3) ? 3'(L + 2) : (st_q == 3'd2) ? 3'(G44) : 3'd0;

        qi_c = j_q[4:1];
        wq_c = widx_t'((((32'(qi_c) >> le_c) << (le_c + 2)) | (32'(qi_c) & ((32'd1 << le_c) - 1))));
        bb_c = 7'(32'(qi_c) >> le_c);                       // khoi lon b
        bs_c = 7'(32'd1 << (3'd4 - le_c));                  // 128 / Lbig
        w_c  = '0; w2_c = '0; k1_c = '0; k2_c = '0;
        case (kind_c)
            K_R4: begin
                if (is_ntt) begin
                    w_c  = wq_c + (j_q[0] ? widx_t'(32'd1 << le_c) : '0);
                    w2_c = w_c + widx_t'(32'd2 << le_c);
                    k1_c = bs_c + bb_c;                                   // z1
                    k2_c = 7'(2 * 32'(bs_c) + 2 * 32'(bb_c) + 32'(j_q[0]));  // z2 (A) / z3 (B)
                end else begin
                    w_c  = wq_c + (j_q[0] ? widx_t'(32'd2 << le_c) : '0);
                    w2_c = w_c + widx_t'(32'd1 << le_c);
                    k1_c = 7'(4 * 32'(bs_c) - 1 - 2 * 32'(bb_c) - 32'(j_q[0])); // z2 / z3
                    k2_c = 7'(2 * 32'(bs_c) - 1 - 32'(bb_c));                     // z1
                end
            end
            K_LEN2: begin
                w_c  = {j_q[4:0], 1'b0};
                w2_c = {j_q[4:0], 1'b1};
                k1_c = is_ntt ? 7'(64 + 32'(w_c))  : 7'(127 - 32'(w_c));
                k2_c = is_ntt ? 7'(64 + 32'(w2_c)) : 7'(127 - 32'(w2_c));
            end
            default: begin  // SCALE: 2 word / chu ky
                w_c  = {j_q[4:0], 1'b0};
                w2_c = {j_q[4:0], 1'b1};
            end
        endcase
        iss_bf = fe_q && is_bf && (gap_q == '0);
    end

    // ------------------------------------------------------------ phat lenh BaseMul, ADD/SUB
    logic iss_bs, iss_bm0, iss_bm1, iss_as0, iss_as1;
    always_comb begin
        iss_bs   = bms_go_q && si_valid;                     // BMS: 1 word / chu ky
        iss_bm0  = fe_q && is_bmm && !ph_q;
        iss_bm1  = fe_q && is_bmm && ph_q;
        iss_as0  = fe_q && is_as && (!same_q || !ph_q);   // doc a (va b neu khac parity)
        iss_as1  = fe_q && is_as && (!same_q || ph_q);    // doc toan hang cuoi
        si_ready = iss_bs;
    end

    // ------------------------------------------------------------ cong doc (quyet dinh; ra RAM qua thanh ghi)
    logic  ir0_en, ir1_en;
    slot_t ir0_slot, ir1_slot;
    widx_t ir0_w, ir1_w;
    always_comb begin
        ir0_en = 1'b0; ir0_slot = '0; ir0_w = '0;
        ir1_en = 1'b0; ir1_slot = '0; ir1_w = '0;
        if (iss_bf) begin
            ir0_en = 1'b1; ir0_slot = dst_q; ir0_w = w_c;
            ir1_en = 1'b1; ir1_slot = dst_q; ir1_w = w2_c;
        end else if (iss_bs) begin
            ir0_en = 1'b1;  ir0_slot = b_q;   ir0_w = j_q;         // g[w]
            ir1_en = acc_q; ir1_slot = dst_q; ir1_w = j_q;         // dst[w] cu (khac bank)
        end else if (iss_bm0) begin
            ir0_en = 1'b1; ir0_slot = b_q; ir0_w = j_q;           // g[w]
            ir1_en = is_bmm; ir1_slot = a_q; ir1_w = j_q;          // f[w]
        end else if (iss_bm1) begin
            ir0_en = acc_q; ir0_slot = dst_q; ir0_w = j_q;         // dst[w] cu
        end else if (fe_q && is_as) begin
            if (!same_q) begin
                ir0_en = 1'b1; ir0_slot = a_q; ir0_w = j_q;
                ir1_en = 1'b1; ir1_slot = b_q; ir1_w = j_q;
            end else begin
                ir0_en = 1'b1; ir0_slot = ph_q ? b_q : a_q; ir0_w = j_q;
            end
        end
    end

    // ------------------------------------------------------------ may trang thai phat lenh
    always_ff @(posedge clk) begin
        if (!rst_n || clr) begin
            busy_q <= 1'b0; fe_q <= 1'b0; bms_go_q <= 1'b0;
            dst_q <= '0; a_q <= '0; b_q <= '0; acc_q <= 1'b0; same_q <= 1'b0;
            st_q <= '0; j_q <= '0; gap_q <= '0; ph_q <= 1'b0;
        end else if (start) begin
            busy_q <= 1'b1; fe_q <= 1'b1; bms_go_q <= aop == AOP_BMS;
            dst_q <= s_dst; a_q <= s_a; b_q <= s_b; acc_q <= acc;
            same_q <= (^s_a) == (^s_b);
            st_q <= '0; j_q <= '0; gap_q <= '0; ph_q <= 1'b0;
        end else begin
            if (done) busy_q <= 1'b0;
            if (fe_q) begin
                if (is_bf) begin
                    if (gap_q != '0) gap_q <= gap_q - 1'b1;
                    else if (j_q == 6'd31) begin
                        j_q <= '0;
                        if (st_q == last_st) fe_q <= 1'b0;
                        else begin
                            st_q  <= st_q + 1'b1;
                            gap_q <= gnext_c;
                        end
                    end else j_q <= j_q + 1'b1;
                end else if (is_bms) begin
                    if (si_valid) begin
                        if (j_q == 6'd63) begin fe_q <= 1'b0; bms_go_q <= 1'b0; end
                        else              j_q <= j_q + 1'b1;
                    end
                end else if (is_bmm || (is_as && same_q)) begin
                    if (!ph_q) begin
                        ph_q <= 1'b1;
                    end else begin
                        ph_q <= 1'b0;
                        if (j_q == 6'd63) fe_q <= 1'b0;
                        else              j_q <= j_q + 1'b1;
                    end
                end else begin  // ADD/SUB khac parity
                    if (j_q == 6'd63) fe_q <= 1'b0;
                    else              j_q <= j_q + 1'b1;
                end
            end
        end
    end

    // ------------------------------------------------------------ ROM zeta (3 cong)
    typedef struct packed {
        logic       v;
        logic [1:0] kind;
        logic       h;           // R4: nua 1 (h1)
        widx_t      w;
        widx_t      w2;
        logic [6:0] k1;
        logic [6:0] k2;
        logic       last;
    } bp_t;

    typedef struct packed {
        logic  v;
        logic  p;
        widx_t w;
        logic  last;
    } bm_t;

    localparam int unsigned BP_W = 31, BM_W = 9;   // $bits(bp_t), $bits(bm_t)
    logic [BP_W-1:0] bp [NBP];   // bp[i]: RAM doc o (bay gio - 1 - i); kieu bp_t
    logic [BM_W-1:0] pc [NBM];   // pc[i]: cap vao tang A o (bay gio - i); kieu bm_t
    logic [BP_W-1:0] bp_pre;     // D47: thong tin lan phat doc, cho 1 chu ky toi luc RAM doc
    logic [BM_W-1:0] pc_pre;
    // ban sao cac phan tu dung truong (Icarus 13 chua ho tro mang unpacked cua struct)
    /* verilator lint_off UNUSEDSIGNAL */
    bp_t   bp0, bpL, e1, e2, e3;
    bm_t   pc0, pcA, pcM, pcE;
    /* verilator lint_on UNUSEDSIGNAL */
    assign bp0 = bp[0];
    assign bpL = bp[L];
    assign e1  = bp[L+1];
    assign e2  = bp[L+2];
    assign e3  = bp[L+3];
    assign pc0 = pc[0];          // du lieu RAM cua cap ve
    assign pcA = pc[1];          // cap vao tang A (sau thanh ghi toan hang, D49)
    assign pcM = pc[L+2];
    assign pcE = pc[NBM-1];
    logic  [6:0] za_idx, zb_idx;
    coef_t za, zb, zc, gam, gamb;

    // R4 tang 2 (lan 4..7): lo A khi nua 1 o bp[L+1] (toan hang q.' da chot 1 va 2 chu ky),
    // lo B chu ky sau (nua 1 o bp[L+2]); zeta luon lay tu bp[L+2].k2 (A: nua 0, B: nua 1)
    logic r4a, r4b;
    assign r4a = e1.v && e1.kind == K_R4 && e1.h;
    assign r4b = e2.v && e2.kind == K_R4 && e2.h;

    always_comb begin
        za_idx = is_bm ? {1'b1, pcM.w} : bp0.k1;
        zb_idx = bp0.k2;
        za     = zeta_rom(za_idx);
        zb     = zeta_rom(zb_idx);
        zc     = zeta_rom(e2.k2);
        gam    = pcM.p ? msub('0, za) : za;      // gamma_{2w+p} (spec 3.4)
        gamb   = msub('0, za);                   // BMS: gamma cua cap 1
    end

    // ------------------------------------------------------------ 4 lan butterfly
    coef_t la [8], lb [8], lz [8], lao [8], lbo [8];
    coef_t ma [8], mb [8], mz [8], na [8], nb [8], nz [8];   // ung vien BaseMul / butterfly

    // R4: dau ra tang 1 (lan 0..3) tre 1, 2, 3 chu ky
    coef_t d1a [4], d1b_w [4], d2a [4], d2b [4], d3b [4];
    // BaseMul: toan hang cap hien tai (tang A)
    word_t fw, gw, gq, fq, fs_q, fs1_q;
    coef_t a0, a1, b0, b1, a2, a3, b2, b3;
    coef_t a0q, a1q, b0q, b1q, a2q, a3q, b2q, b3q;   // toan hang tang A da chot (0 neu khong co cap)
    coef_t sa0q, sb0q, sa1q, sb1q;                   // tong Karatsuba da chot (D53): a0+a1, b0+b1, a2+a3, b2+b3
    // ket qua tang A da chot: P0, P1, P2 (cap 1 cua BMS: p*b_q)
    coef_t p0_q, p1_q, p2_q, p0b_q, p1b_q, p2b_q;

    always_comb begin
        // word f, g cua cap vao tang A (pc[0]): cap 0 lay du lieu RAM vua ve, cap 1 lay ban da chot
        fw = is_bms ? fs_q : (pc0.p ? fq : r1_data);
        gw = pc0.p ? gq : r0_data;
        a0 = word_coef(fw, 32'({pc0.p, 1'b0}));
        a1 = word_coef(fw, 32'({pc0.p, 1'b1}));
        b0 = word_coef(gw, 32'({pc0.p, 1'b0}));
        b1 = word_coef(gw, 32'({pc0.p, 1'b1}));
        a2 = word_coef(fw, 2); a3 = word_coef(fw, 3);
        b2 = word_coef(gw, 2); b3 = word_coef(gw, 3);

        // BaseMul (D49, D53) va butterfly tinh rieng, chon theo co chep cua tung lan (D54)
        for (int l = 0; l < 8; l++) begin
            ma[l] = '0; mb[l] = '0; mz[l] = '0;
            na[l] = '0; nb[l] = '0; nz[l] = '0;
        end
        mz[0] = a0q;  mb[0] = b0q;                             // P0 = a0*b0
        mz[1] = a1q;  mb[1] = b1q;                             // P1 = a1*b1
        mz[2] = sa0q; mb[2] = sb0q;                            // P2 (Karatsuba, tong chot san D53)
        ma[3] = p0_q; mb[3] = p1_q; mz[3] = gam;               // c0 = P0 + P1*gamma
        mz[4] = a2q;  mb[4] = b2q;                             // BMS cap 1 (he so 2, 3)
        mz[5] = a3q;  mb[5] = b3q;
        mz[6] = sa1q; mb[6] = sb1q;
        ma[7] = p0b_q; mb[7] = p1b_q; mz[7] = gamb;
        if (bp0.v) begin
            case (bp0.kind)
                K_R4: for (int l = 0; l < 4; l++) begin
                    na[l] = word_coef(r0_data, l); nb[l] = word_coef(r1_data, l); nz[l] = za;
                end
                K_LEN2: begin
                    na[0] = word_coef(r0_data, 0); nb[0] = word_coef(r0_data, 2); nz[0] = za;
                    na[1] = word_coef(r0_data, 1); nb[1] = word_coef(r0_data, 3); nz[1] = za;
                    na[2] = word_coef(r1_data, 0); nb[2] = word_coef(r1_data, 2); nz[2] = zb;
                    na[3] = word_coef(r1_data, 1); nb[3] = word_coef(r1_data, 3); nz[3] = zb;
                end
                default: begin  // SCALE = GS voi a = 0, z = 128^-1; 2 word: r0 -> lan 0..3, r1 -> 4..7
                    for (int l = 0; l < 4; l++) begin
                        nb[l] = word_coef(r0_data, l); nz[l] = coef_t'(INV128);
                        nb[4 + l] = word_coef(r1_data, l); nz[4 + l] = coef_t'(INV128);
                    end
                end
            endcase
        end
        // R4 tang 2 (khong trung SCALE: cho L + 2 chu ky truoc SCALE)
        if (r4a) for (int l = 0; l < 4; l++) begin
            na[4 + l] = d2a[l]; nb[4 + l] = d1a[l]; nz[4 + l] = zc;
        end else if (r4b) for (int l = 0; l < 4; l++) begin
            na[4 + l] = d3b[l]; nb[4 + l] = d2b[l]; nz[4 + l] = zc;
        end
        for (int l = 0; l < 8; l++) begin
            // lan 4..7 chi dung BaseMul khi BMS (BMM: cap 1 khong vao lan nay)
            if (lbm[l] && (l < 4 || lbms[l])) begin la[l] = ma[l]; lb[l] = mb[l]; lz[l] = mz[l]; end
            else if (lbm[l])                 begin la[l] = '0;    lb[l] = '0;    lz[l] = '0;    end
            else                             begin la[l] = na[l]; lb[l] = nb[l]; lz[l] = nz[l]; end
        end
    end

    for (genvar l = 0; l < 8; l++) begin : g_lane
        mk_bf_unit #(.LAT(L)) u_bf (
            .clk(clk), .rst_n(rst_n), .clr(clr), .gs(lgs[l]),
            .a(la[l]), .b(lb[l]), .z(lz[l]), .a_o(lao[l]), .b_o(lbo[l])
        );
    end

    // ------------------------------------------------------------ pipeline dieu khien va du lieu
    coef_t c1pre, c1preb;
    coef_t c1d [L+1], c1db [L+1];
    coef_t c0_q, c0b_q;
    word_t dd [NDD];
    word_t aq;
    logic [2*COEF_W-1:0] h0_q;          // {c1, c0} cua cap 0
    logic  capa_q, capa_pre;
    struct packed { logic v; widx_t w; logic last; } aw_q, aw_pre;
    // R4: dia chi ghi cua lo tang 2, tre L chu ky toi luc ket qua ra
    typedef struct packed { logic v; widx_t wa; widx_t wb; } qw_t;
    localparam int unsigned NQ = (L > 0) ? L : 1;
    qw_t qc [NQ];
    qw_t qc_in, qcw;
    always_comb begin
        qc_in = '0;
        if (r4a)      qc_in = '{v: 1'b1, wa: e2.w,  wb: e1.w};
        else if (r4b) qc_in = '{v: 1'b1, wa: e3.w2, wb: e2.w2};
    end
    assign qcw = qc[NQ-1];

    assign c1pre  = msub(msub(p2_q, p0_q), p1_q);     // a0*b1 + a1*b0
    assign c1preb = msub(msub(p2b_q, p0b_q), p1b_q);

    always_ff @(posedge clk) begin
        if (!rst_n || clr) begin
            for (int i = 0; i < int'(NBP); i++) bp[i] <= '0;
            for (int i = 0; i < int'(NBM); i++) pc[i] <= '0;
            for (int i = 0; i < int'(NQ); i++) qc[i] <= '0;
            for (int l = 0; l < 4; l++) begin
                d1a[l] <= '0; d1b_w[l] <= '0; d2a[l] <= '0; d2b[l] <= '0; d3b[l] <= '0;
            end
            bp_pre <= '0; pc_pre <= '0; fs1_q <= '0; capa_pre <= 1'b0; aw_pre <= '0;
            r0_en <= 1'b0; r0_slot <= '0; r0_w <= '0;
            r1_en <= 1'b0; r1_slot <= '0; r1_w <= '0;
            for (int i = 0; i <= int'(L); i++) begin c1d[i] <= '0; c1db[i] <= '0; end
            for (int i = 0; i < int'(NDD); i++) dd[i] <= '0;
            gq <= '0; fq <= '0; fs_q <= '0;
            {a0q, a1q, b0q, b1q, a2q, a3q, b2q, b3q} <= '0;
            {sa0q, sb0q, sa1q, sb1q} <= '0;
            p0_q <= '0; p1_q <= '0; p2_q <= '0; c0_q <= '0;
            p0b_q <= '0; p1b_q <= '0; p2b_q <= '0; c0b_q <= '0;
            h0_q <= '0; aq <= '0; capa_q <= 1'b0; aw_q <= '0;
        end else begin
            // cong doc (D47)
            r0_en <= ir0_en; r0_slot <= ir0_slot; r0_w <= ir0_w;
            r1_en <= ir1_en; r1_slot <= ir1_slot; r1_w <= ir1_w;

            // butterfly: thong tin lan phat doc (bp_pre), toi bp[0] khi RAM doc xong
            bp_pre <= iss_bf ? bp_t'({1'b1, kind_c, j_q[0], w_c, w2_c, k1_c, k2_c,
                                     (j_q == 6'd31) && (st_q == last_st)}) : '0;
            bp[0] <= bp_pre;
            for (int i = 1; i < int'(NBP); i++) bp[i] <= bp[i-1];
            // R4: dau ra tang 1, dia chi ghi tang 2
            for (int l = 0; l < 4; l++) begin
                d1a[l] <= lao[l]; d2a[l] <= d1a[l];
                d1b_w[l] <= lbo[l]; d2b[l] <= d1b_w[l]; d3b[l] <= d2b[l];
            end
            qc[0] <= qc_in;
            for (int i = 1; i < int'(NQ); i++) qc[i] <= qc[i-1];

            // BaseMul: cap 0 vao tang A o chu ky sau doc g/f, cap 1 o chu ky sau doc dst
            pc_pre <= iss_bs  ? bm_t'({1'b1, 1'b0, j_q, j_q == 6'd63})
                    : iss_bm0 ? bm_t'({1'b1, 1'b0, j_q, 1'b0})
                    : iss_bm1 ? bm_t'({1'b1, 1'b1, j_q, j_q == 6'd63}) : '0;
            pc[0] <= pc_pre;
            for (int i = 1; i < int'(NBM); i++) pc[i] <= pc[i-1];
            if (si_ready) fs1_q <= si_data;
            fs_q <= fs1_q;
            if (pc0.v && !pc0.p) begin
                gq <= r0_data;
                fq <= r1_data;
            end
            // toan hang tang A (D49): chon theo cap o pc0, vao lan o pcA
            if (pc0.v) {a0q, a1q, b0q, b1q, a2q, a3q, b2q, b3q} <= {a0, a1, b0, b1, a2, a3, b2, b3};
            else       {a0q, a1q, b0q, b1q, a2q, a3q, b2q, b3q} <= '0;
            // tong Karatsuba chot cung luc (D53): bo mot phep cong mod q khoi duong toan hang -> lan
            if (pc0.v) {sa0q, sb0q, sa1q, sb1q} <= {madd(a0, a1), madd(b0, b1), madd(a2, a3), madd(b2, b3)};
            else       {sa0q, sb0q, sa1q, sb1q} <= '0;
            p0_q <= lao[0]; p1_q <= lao[1]; p2_q <= lao[2];
            p0b_q <= lao[4]; p1b_q <= lao[5]; p2b_q <= lao[6];
            c1d[0] <= c1pre; c1db[0] <= c1preb;
            for (int i = 1; i <= int'(L); i++) begin c1d[i] <= c1d[i-1]; c1db[i] <= c1db[i-1]; end
            c0_q <= lao[3]; c0b_q <= lao[7];
            dd[0] <= is_bms ? r1_data : r0_data;     // dst cu: BMS qua r1 o c0, BMM qua r0 o c0+1
            for (int i = 1; i < int'(NDD); i++) dd[i] <= dd[i-1];
            if (pcE.v && !pcE.p) h0_q <= {c1d[L], c0_q};

            // ADD/SUB
            capa_pre <= iss_as0 && same_q;
            capa_q <= capa_pre;
            if (capa_q) aq <= r0_data;
            aw_pre <= iss_as1 ? {1'b1, j_q, j_q == 6'd63} : '0;
            aw_q <= aw_pre;
        end
    end

    // ------------------------------------------------------------ cong ghi
    word_t bm_h, bm_b, dold, as_x, as_y, as_h;
    logic  wr_last;

    // Ket qua BaseMul va ADD/SUB tinh o khoi rieng, khoi ghi chi chon (Icarus: tranh khoi
    // always_comb doc lai bien no ghi, tung lam mo phong Icarus treo o vong lap khong tre)
    assign dold = dd[NDD-1];
    assign bm_b = is_bms ? {c1db[L], c0b_q, c1d[L], c0_q} : {c1d[L], c0_q, h0_q};
    assign as_x = same_q ? aq : r0_data;
    assign as_y = same_q ? r0_data : r1_data;
    for (genvar i = 0; i < 4; i++) begin : g_wr
        assign bm_h[COEF_W*i +: COEF_W] = acc_q ? madd(word_coef(dold, i), word_coef(bm_b, i))
                                                : word_coef(bm_b, i);
        assign as_h[COEF_W*i +: COEF_W] = is_sub ? msub(word_coef(as_x, i), word_coef(as_y, i))
                                                 : madd(word_coef(as_x, i), word_coef(as_y, i));
    end

    logic  iw0_en, iw1_en;
    slot_t iw0_slot, iw1_slot;
    widx_t iw0_w, iw1_w;
    word_t iw0_data, iw1_data;
    always_comb begin
        iw0_en = 1'b0; iw0_slot = dst_q; iw0_w = '0; iw0_data = '0;
        iw1_en = 1'b0; iw1_slot = dst_q; iw1_w = '0; iw1_data = '0;
        wr_last = 1'b0;
        if (bpL.v && bpL.kind != K_R4) begin
            iw0_en = 1'b1; iw0_w = bpL.w;
            iw1_en = 1'b1; iw1_w = bpL.w2;
            wr_last = bpL.last;
            if (bpL.kind == K_LEN2) begin
                iw0_data = {lbo[1], lbo[0], lao[1], lao[0]};
                iw1_data = {lbo[3], lbo[2], lao[3], lao[2]};
            end else begin                       // SCALE
                iw0_data = {lbo[3], lbo[2], lbo[1], lbo[0]};
                iw1_data = {lbo[7], lbo[6], lbo[5], lbo[4]};
            end
        end else if (qcw.v) begin                // R4 tang 2
            iw0_en = 1'b1; iw0_w = qcw.wa; iw0_data = {lao[7], lao[6], lao[5], lao[4]};
            iw1_en = 1'b1; iw1_w = qcw.wb; iw1_data = {lbo[7], lbo[6], lbo[5], lbo[4]};
        end else if (pcE.v && (pcE.p || is_bms)) begin
            iw0_en = 1'b1; iw0_w = pcE.w; iw0_data = bm_h;
            wr_last = pcE.last;
        end else if (aw_q.v) begin
            iw0_en = 1'b1; iw0_w = aw_q.w; iw0_data = as_h;
            wr_last = aw_q.last;
        end
    end

    // cong ghi (D47): ra RAM o chu ky sau; done o chu ky sau lan ghi RAM cuoi
    logic done_q, done_pre;
    always_ff @(posedge clk) begin
        if (!rst_n || clr) begin
            done_q <= 1'b0; done_pre <= 1'b0;
            w0_en <= 1'b0; w0_slot <= '0; w0_w <= '0; w0_data <= '0;
            w1_en <= 1'b0; w1_slot <= '0; w1_w <= '0; w1_data <= '0;
        end else begin
            done_pre <= iw0_en && wr_last;
            done_q   <= done_pre;
            w0_en <= iw0_en; w0_slot <= iw0_slot; w0_w <= iw0_w; w0_data <= iw0_data;
            w1_en <= iw1_en; w1_slot <= iw1_slot; w1_w <= iw1_w; w1_data <= iw1_data;
        end
    end
    assign done = done_q;

`ifndef SYNTHESIS
    initial if (L == 0) $fatal(1, "poly_alu radix-4 (D48) can L_MM >= 1");
    initial if (BP_W != $bits(bp_t) || BM_W != $bits(bm_t))
        $fatal(1, "ASSERT poly_alu: BP_W/BM_W lech struct (%0d/%0d)", $bits(bp_t), $bits(bm_t));

    // A4 (rang buoc slot), A7 (BMS), lenh hop le, start khi ban
    always @(posedge clk) begin
        if (rst_n && !clr && start) begin
            if (busy_q) $fatal(1, "ASSERT poly_alu: start khi dang ban");
            if (aop > AOP_SUB) $fatal(1, "ASSERT poly_alu: aop = %0d khong hop le", aop);
            if (aop == AOP_BMM && ((^s_a) == (^s_b) || s_dst == s_a || s_dst == s_b))
                $fatal(1, "ASSERT A4: BMM dst=%0d f=%0d g=%0d", s_dst, s_a, s_b);
            if (aop == AOP_BMS && s_dst == s_b)
                $fatal(1, "ASSERT A4: BMS dst = g = %0d", s_b);
            if (aop == AOP_BMS && (^s_dst) == (^s_b))
                $fatal(1, "ASSERT A4: BMS dst=%0d, g=%0d cung parity (D42)", s_dst, s_b);
        end
        if (rst_n && si_ready && !si_valid) $fatal(1, "ASSERT A7: si_ready khi si_valid = 0");
        if (rst_n && !clr && bpL.v && bpL.kind != K_R4 && qcw.v)
            $fatal(1, "ASSERT poly_alu: ghi R4 tang 2 trung ghi LEN2/SCALE");
        if (rst_n && !clr && (r4a || r4b) && bp0.v && bp0.kind == K_SCALE)
            $fatal(1, "ASSERT poly_alu: R4 tang 2 trung SCALE o lan 4..7");
        if (rst_n && !clr && bms_go_q != (fe_q && is_bms)) $fatal(1, "ASSERT poly_alu: bms_go_q lech");
        if (rst_n && (lbm != {8{is_bm}} || lbms != {8{is_bms}} || lgs != {8{is_intt}}))
            $fatal(1, "ASSERT poly_alu: co chep lech (D54)");
    end
`endif
endmodule
