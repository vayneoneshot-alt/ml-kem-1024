// ctrl (spec Ctrl/Mem/HostIF Phan C): sequencer microcode + ROM 512 x 40 bit.
// Trang thai: RCLR (sau reset: chay trinh tu xoa A.5 mot lan), IDLE, INV, FETCH, EXEC, WAIT, DONE.
//   IDLE: start o chu ky T chot op; op <= 2 -> pc = ENTRY[op], FETCH o T+1; op >= 3 -> INV (T+1),
//         DONE (T+2, status = 3), IDLE (T+3).
//   FETCH: ROM doc dong bo tai pc. EXEC: giai ma, phat xung start toi khoi, chot lenh vao ir.
//   WAIT: cho dieu kien xong (C.3), roi pc + 1, FETCH.
//   KINIT (ca dang SEED, D44), NOP, BRERR, CALL, RET xong ngay o EXEC; END: chot status, xoa ekerr/dkerr/cdst -> DONE.
// ctrl chi xuat tin hieu chon (pm_sel, sq_sel); cac mux poly_mem va luong vat Keccak nam o top.
// neq KHONG vao ctrl (H2, MC1).
module mk_ctrl
    import mk_pkg::*;
(
    input  logic        clk,
    input  logic        rst_n,
    // giao dien dieu khien ngoai (Spec_Top 3.1)
    input  logic        start,
    input  logic [2:0]  op,
    output logic        busy,
    output logic        done,
    output logic [2:0]  status,
    // xoa (A.5): clr toi moi khoi + start clear_eng
    output logic        clr,
    output logic        ce_start,
    input  logic        ce_done,
    // keccak
    output logic        kc_init,
    output logic [1:0]  kc_kmode,
    output logic        kc_seed,         // KINIT dang SEED: keccak nap REG(kc_sreg) + km_imm/km_nb (D44)
    output logic [2:0]  kc_sreg,
    // host_if / byte mover
    output logic        mv_start,
    output logic [2:0]  mv_src,
    output logic [7:0]  mv_dst,
    output logic [6:0]  mv_n,
    output logic [2:0]  mv_reg,
    output logic        mv_klast,
    output logic        cdst,
    output logic        km_start,
    output logic [15:0] km_imm,
    output logic [1:0]  km_nb,
    input  logic        hif_done,
    input  logic        hcmp_ne,
    // codec
    output logic        cd_start,
    output logic [3:0]  cd_cop,
    output slot_t       cd_slot,
    output logic        cd_chk,
    input  logic        cd_done,
    input  logic        cd_err,
    // sample_cbd2, sample_ntt
    output logic        cbd_start,
    output slot_t       cbd_slot,
    input  logic        cbd_done,
    output logic        sn_start,
    // poly_alu
    output logic        alu_start,
    output logic [2:0]  alu_aop,
    output slot_t       alu_dst,
    output slot_t       alu_a,
    output slot_t       alu_b,
    output logic        alu_acc,
    input  logic        alu_done,
    // chon chu so huu
    output logic [1:0]  pm_sel,          // cong poly_mem: 0 poly_alu, 1 codec, 2 sample_cbd2
    output logic [1:0]  sq_sel           // luong vat Keccak: 0 host_if, 1 sample_cbd2, 2 sample_ntt
);
    localparam logic [1:0] PM_ALU = 2'd0, PM_CODEC = 2'd1, PM_CBD = 2'd2;
    localparam logic [1:0] SQ_HIF = 2'd0, SQ_CBD = 2'd1, SQ_NTT = 2'd2;

    typedef enum logic [2:0] {
        S_RCLR = 3'd0, S_IDLE = 3'd1, S_INV = 3'd2, S_FETCH = 3'd3,
        S_EXEC = 3'd4, S_WAIT = 3'd5, S_DONE = 3'd6
    } state_e;

    // ------------------------------------------------------------ ROM
    logic [INSTR_W-1:0] rom [ROM_DEPTH];
    initial $readmemh("rtl/gen/mk_ucode_rom.hex", rom);

    state_e             st_q;
    logic [PC_W-1:0]    pc_q, ret_q;
    logic [INSTR_W-1:0] rom_q, ir_q;
    logic               rclr_iss_q;     // RCLR: da phat trinh tu xoa
    logic               ekerr_q, dkerr_q, cdst_q, in_call_q;
    logic [2:0]         status_q;
    logic               w_hif_q, w_cd_q; // WAIT: da thay done cua host_if / codec

    always_ff @(posedge clk) rom_q <= rom[pc_q];

    // ------------------------------------------------------------ giai ma (lenh dang EXEC: rom_q)
    logic [3:0]  opc;
    logic        mv_cd;              // MOVE co dung codec
    assign opc   = rom_q[I_OPC_LO +: 4];
    assign mv_cd = (rom_q[I_SRC_LO +: 3] == 3'(SRC_CODEC)) || rom_q[I_DST_LO + DST_CODEC];

    logic exec;
    assign exec = (st_q == S_EXEC);

    assign kc_init   = exec && opc == 4'(OPC_KINIT);
    assign kc_kmode  = rom_q[I_KM_LO +: 2];
    assign kc_seed   = kc_init && rom_q[I_KSEED];
    assign kc_sreg   = rom_q[I_KREG_LO +: 3];
    assign km_start  = exec && opc == 4'(OPC_KIMM);
    assign km_imm    = rom_q[I_IMM_LO +: 16];
    assign km_nb     = rom_q[I_NB_LO +: 2];
    assign mv_start  = exec && opc == 4'(OPC_MOVE);
    assign mv_src    = rom_q[I_SRC_LO +: 3];
    assign mv_dst    = rom_q[I_DST_LO +: 8];
    assign mv_n      = rom_q[I_N_LO +: 7];
    assign mv_reg    = rom_q[I_REG_LO +: 3];
    assign mv_klast  = rom_q[I_KLAST];
    assign cdst      = cdst_q;
    assign cd_start  = mv_start && mv_cd;
    assign cd_cop    = rom_q[I_COP_LO +: 4];
    assign cd_slot   = rom_q[I_MSLOT_LO +: 4];
    assign cd_chk    = rom_q[I_CHK];
    assign cbd_start = exec && opc == 4'(OPC_CBD);
    assign cbd_slot  = rom_q[I_B_LO +: 4];
    assign sn_start  = exec && opc == 4'(OPC_BMS);

    always_comb begin
        alu_start = exec;
        alu_aop   = 3'(AOP_NTT);
        case (opc)
            4'(OPC_BMS):  alu_aop = 3'(AOP_BMS);
            4'(OPC_BMM):  alu_aop = 3'(AOP_BMM);
            4'(OPC_NTT):  alu_aop = 3'(AOP_NTT);
            4'(OPC_INTT): alu_aop = 3'(AOP_INTT);
            4'(OPC_ADD):  alu_aop = 3'(AOP_ADD);
            4'(OPC_SUB):  alu_aop = 3'(AOP_SUB);
            default:      alu_start = 1'b0;
        endcase
    end
    assign alu_dst = rom_q[I_D_LO +: 4];
    assign alu_a   = rom_q[I_A_LO +: 4];
    assign alu_b   = rom_q[I_B_LO +: 4];
    assign alu_acc = rom_q[I_ACC];

    // xoa: lenh CLEAR hoac trinh tu sau reset
    logic rclr_go;
    assign rclr_go  = (st_q == S_RCLR) && !rclr_iss_q;
    assign ce_start = (exec && opc == 4'(OPC_CLEAR)) || rclr_go;
    assign clr      = ce_start;

    // ------------------------------------------------------------ chon chu so huu (theo lenh dang cho)
    logic [3:0] iopc;
    assign iopc = ir_q[I_OPC_LO +: 4];
    always_comb begin
        pm_sel = PM_ALU;
        sq_sel = SQ_HIF;
        if (st_q == S_WAIT) begin
            if (iopc == 4'(OPC_MOVE)) pm_sel = PM_CODEC;
            if (iopc == 4'(OPC_CBD)) begin pm_sel = PM_CBD; sq_sel = SQ_CBD; end
            if (iopc == 4'(OPC_BMS)) sq_sel = SQ_NTT;
        end
    end

    // ------------------------------------------------------------ dieu kien xong cua lenh dang cho
    logic iw_cd, wait_ok;
    assign iw_cd = (ir_q[I_SRC_LO +: 3] == 3'(SRC_CODEC)) || ir_q[I_DST_LO + DST_CODEC];
    always_comb begin
        case (iopc)
            4'(OPC_KIMM):  wait_ok = hif_done;
            4'(OPC_MOVE):  wait_ok = (hif_done || w_hif_q) && (!iw_cd || cd_done || w_cd_q);
            4'(OPC_CBD):   wait_ok = cbd_done;
            4'(OPC_CLEAR): wait_ok = ce_done;
            default:       wait_ok = alu_done;       // BMS, BMM, NTT, INTT, ADD, SUB
        endcase
    end

    // ------------------------------------------------------------ may trang thai
    assign busy   = (st_q != S_IDLE);
    assign done   = (st_q == S_DONE);
    assign status = status_q;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            st_q <= S_RCLR; rclr_iss_q <= 1'b0; pc_q <= '0; ret_q <= '0; ir_q <= '0;
            ekerr_q <= 1'b0; dkerr_q <= 1'b0; cdst_q <= 1'b0; in_call_q <= 1'b0;
            status_q <= '0; w_hif_q <= 1'b0; w_cd_q <= 1'b0;
        end else begin
            if (cd_err)  ekerr_q <= 1'b1;
            if (hcmp_ne) dkerr_q <= 1'b1;
            case (st_q)
                S_RCLR: begin
                    if (!rclr_iss_q) rclr_iss_q <= 1'b1;
                    else if (ce_done) begin st_q <= S_IDLE; rclr_iss_q <= 1'b0; end
                end
                S_IDLE: if (start) begin
                    if (op <= 3'd2) begin
                        st_q <= S_FETCH;
                        pc_q <= (op == 3'd0) ? ENTRY_KEYGEN : (op == 3'd1) ? ENTRY_ENCAPS : ENTRY_DECAPS;
                    end else st_q <= S_INV;
                end
                S_INV:   begin st_q <= S_DONE; status_q <= ST_OP_BAD; end
                S_FETCH: st_q <= S_EXEC;
                S_EXEC: begin
                    ir_q <= rom_q; w_hif_q <= 1'b0; w_cd_q <= 1'b0;
                    case (opc)
                        4'(OPC_NOP), 4'(OPC_KINIT): begin pc_q <= pc_q + 1'b1; st_q <= S_FETCH; end
                        4'(OPC_BRERR): begin
                            pc_q <= (ekerr_q || dkerr_q) ? rom_q[8:0] : pc_q + 1'b1;
                            st_q <= S_FETCH;
                        end
                        4'(OPC_CALL): begin
                            ret_q <= pc_q + 1'b1; cdst_q <= rom_q[9]; in_call_q <= 1'b1;
                            pc_q <= rom_q[8:0]; st_q <= S_FETCH;
                        end
                        4'(OPC_RET): begin pc_q <= ret_q; in_call_q <= 1'b0; st_q <= S_FETCH; end
                        4'(OPC_END): begin
                            status_q <= ekerr_q ? ST_EK_BAD : (dkerr_q ? ST_DK_BAD : ST_OK);
                            ekerr_q <= 1'b0; dkerr_q <= 1'b0; cdst_q <= 1'b0; in_call_q <= 1'b0;
                            st_q <= S_DONE;
                        end
                        default: st_q <= S_WAIT;
                    endcase
                end
                S_WAIT: begin
                    if (hif_done) w_hif_q <= 1'b1;
                    if (cd_done)  w_cd_q  <= 1'b1;
                    if (wait_ok) begin pc_q <= pc_q + 1'b1; st_q <= S_FETCH; end
                end
                S_DONE:  st_q <= S_IDLE;
                default: st_q <= S_IDLE;
            endcase
        end
    end

`ifndef SYNTHESIS
    // U1 (pc trong ROM, CALL 1 muc), U2 (status chi doi o chu ky done, tru rst_n)
    logic [2:0] status_d;
    logic       rst_d;
    always @(posedge clk) begin
        if (rst_n && st_q == S_EXEC) begin
            if (32'(pc_q) >= UCODE_LEN) $fatal(1, "ASSERT U1: pc = %0d ngoai chuong trinh", pc_q);
            if (opc == 4'(OPC_CALL) && in_call_q) $fatal(1, "ASSERT U1: CALL long nhau");
            if (opc == 4'(OPC_RET) && !in_call_q) $fatal(1, "ASSERT U1: RET ngoai chuong trinh con");
        end
        if (rst_n && rst_d && status != status_d && !done)
            $fatal(1, "ASSERT U2: status doi ngoai chu ky done");
        if (rst_n && st_q != S_WAIT && st_q != S_RCLR && (hif_done || alu_done || cbd_done || ce_done))
            $fatal(1, "ASSERT ctrl: done cua khoi khi khong cho");
        status_d <= status; rst_d <= rst_n;
    end
`endif
endmodule
