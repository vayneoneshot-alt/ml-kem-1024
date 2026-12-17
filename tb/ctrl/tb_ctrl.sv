// Kiem ctrl (P2.9, spec Ctrl/Mem/HostIF Phan C) chay rtl/gen/mk_ucode_rom.hex that.
// Cac khoi la stub tra done sau do tre ngau nhien (clear_eng la khoi that).
// TB co bo mo phong lenh (ISS) rieng doc rom.hex: theo pc, BRERR (theo co loi TB tu gay),
// CALL/RET, END. Moi lenh ctrl phat ra duoc so voi ISS:
//   - dung loai lenh va moi truong (src, dst, n, reg, klast, cop, slot, chk, imm, nb, kmode, aop, slot ALU, acc);
//   - dung chu ky: lenh phat o (chu ky xong lenh truoc) + 2 + 2 x (so lenh tuc thoi o giua);
//   - pm_sel / sq_sel dung trong luc cho; MOVE co codec cho ca hai done.
// Op: KeyGen, Encaps (ek dung / ek sai: codec.err), Decaps (dk dung / dk sai: hcmp_ne),
//   op 3..7 (INV: done o T+2, status 3), start khi ban (bi bo qua), reset giua op (RCLR:
//   busy = 0 tu R+CLEAR_LEN+1 = R+17 (D55), khong done). status chi doi o chu ky done (U2).
// Loi co y (tb/ctrl/neg.txt): +neg_tb, +neg_late (stub tra done khi ctrl khong cho)
module tb_ctrl;
    import mk_pkg::*;

    logic        clk = 1'b0, rst_n = 1'b0, start = 1'b0;
    logic [2:0]  op = '0;
    logic        busy, done;
    logic [2:0]  status;
    logic        clr, ce_start, ce_done;
    logic        kc_init;
    logic [1:0]  kc_kmode;
    logic        kc_seed;
    logic [2:0]  kc_sreg;
    logic        mv_start, mv_klast, cdst, km_start;
    logic [2:0]  mv_src, mv_reg;
    logic [7:0]  mv_dst;
    logic [6:0]  mv_n;
    logic [15:0] km_imm;
    logic [1:0]  km_nb;
    logic        hif_done = 1'b0, hcmp_ne = 1'b0;
    logic        cd_start, cd_chk, cd_done = 1'b0, cd_err = 1'b0;
    logic [3:0]  cd_cop;
    slot_t       cd_slot, cbd_slot, alu_dst, alu_a, alu_b;
    logic        cbd_start, cbd_done = 1'b0, sn_start;
    logic        alu_start, alu_acc, alu_done = 1'b0;
    logic [2:0]  alu_aop;
    logic [1:0]  pm_sel, sq_sel;

    mk_ctrl dut (.*);
    logic       ce_busy, pm_zero_en, cb_zero_en;
    clrg_t      pm_zero_addr;
    clrg_t      cb_zero_addr;
    mk_clear_eng u_ce (.clk, .rst_n, .start(ce_start), .busy(ce_busy), .done(ce_done),
                       .pm_zero_en, .pm_zero_addr, .cb_zero_en, .cb_zero_addr);

    always #5 clk = ~clk;

    int errors = 0, checks = 0, n_cmd = 0, n_op = 0;
    bit neg_tb = 1'b0;

    task automatic fail(input string what);
        errors++;
        if (errors < 20) $display("SAI: %s", what);
    endtask

    // ------------------------------------------------------------ ISS
    logic [39:0] rom [512];
    initial $readmemh("rtl/gen/mk_ucode_rom.hex", rom);
    int  pc, ret_pc;
    bit  ek, dk, cd_q;

    // lenh co lenh "phat" tiep theo; k = so lenh tuc thoi bo qua (NOP, BRERR, CALL, RET)
    // k tra qua bien iss_k (Icarus khong ho tro cong output cua function)
    int iss_k;
    function automatic logic [39:0] iss_next();
        logic [39:0] ins;
        int k;
        k = 0;
        forever begin
            ins = rom[pc];
            case (ins[39:36])
                4'(OPC_NOP):   begin pc++; k++; end
                4'(OPC_BRERR): begin pc = (ek || dk) ? int'(ins[8:0]) : pc + 1; k++; end
                4'(OPC_CALL):  begin ret_pc = pc + 1; cd_q = ins[9]; pc = int'(ins[8:0]); k++; end
                4'(OPC_RET):   begin pc = ret_pc; k++; end
                default:       begin iss_k = k; return ins; end
            endcase
        end
    endfunction

    // ------------------------------------------------------------ stub
    int  d_hif = -1, d_cd = -1, d_cbd = -1, d_alu = -1, e_cd = -1, e_hc = -1;
    int  cyc = 0;
    bit  sc_ek_bad = 0, sc_dk_bad = 0;

    function automatic int rdelay();
        return 1 + int'($urandom % 14);
    endfunction

    // ------------------------------------------------------------ chay mot op hop le
    task automatic run_op(input int vop, input string nm);
        int t_rdy, k, t_iss, pend;          // pend: so done con cho cua lenh hien tai
        int t_cd_done, t_hif_done;
        logic [39:0] ins;
        bit mv_codec, fin;
        pc = (vop == 0) ? int'(ENTRY_KEYGEN) : (vop == 1) ? int'(ENTRY_ENCAPS) : int'(ENTRY_DECAPS);
        ek = 0; dk = 0; cd_q = 0;
        op = 3'(vop); start = 1'b1;
        @(negedge clk); cyc++;
        start = 1'b0; op = 3'($urandom);
        t_rdy = cyc - 1;                    // IDLE nhan start o T = cyc - 1; FETCH T+1; EXEC T+2
        ins = iss_next(); k = iss_k;
        t_iss = t_rdy + 2 + 2 * k;
        fin = 0;
        pend = 0;
        while (!fin) begin
            // stub: phat done / loi theo lich
            hif_done = (d_hif == cyc); cd_done = (d_cd == cyc); cbd_done = (d_cbd == cyc); alu_done = (d_alu == cyc);
            cd_err = (e_cd == cyc); hcmp_ne = (e_hc == cyc);
            if ($test$plusargs("neg_late") && n_cmd == 40 && pend == 0) alu_done = 1'b1;
            start = ($urandom % 97) == 0;                 // start khi ban: phai bi bo qua
            #1;
            if (cd_err) ek = 1;
            if (hcmp_ne) dk = 1;
            // lenh phat
            if (kc_init || km_start || mv_start || cd_start || cbd_start || sn_start || alu_start || ce_start) begin
                logic [3:0] o;
                o = ins[39:36];
                checks += 2;
                if (cyc != t_iss) fail($sformatf("%s pc=%0d: lenh phat o chu ky %0d, ky vong %0d", nm, pc, cyc, t_iss));
                if (kc_init != (o == 4'(OPC_KINIT)) || km_start != (o == 4'(OPC_KIMM)) || mv_start != (o == 4'(OPC_MOVE))
                    || cbd_start != (o == 4'(OPC_CBD)) || sn_start != (o == 4'(OPC_BMS)) || ce_start != (o == 4'(OPC_CLEAR))
                    || clr != (o == 4'(OPC_CLEAR))
                    || alu_start != (o >= 4'(OPC_BMS) && o <= 4'(OPC_SUB)))
                    fail($sformatf("%s pc=%0d: lenh phat sai loai (opc ky vong %0d)", nm, pc, o));
                mv_codec = (o == 4'(OPC_MOVE)) && (ins[35:33] == 3'(SRC_CODEC) || ins[25 + DST_CODEC]);
                checks++;
                case (o)
                    4'(OPC_KINIT): if (kc_kmode != ins[19:18] || kc_seed != ins[23]
                                       || (ins[23] && (kc_sreg != ins[22:20] || km_imm != ins[15:0] || km_nb != ins[17:16])))
                                       fail($sformatf("%s pc=%0d: KINIT/SEED", nm, pc));
                    4'(OPC_KIMM):  if (km_imm != ins[15:0] || km_nb != ins[17:16]) fail($sformatf("%s pc=%0d: KIMM", nm, pc));
                    4'(OPC_MOVE):  if (mv_src != ins[35:33] || mv_dst != ins[32:25] || mv_n != ins[24:18] || mv_reg != ins[17:15]
                                       || mv_klast != ins[6] || cdst != cd_q || cd_start != mv_codec
                                       || (mv_codec && (cd_cop != ins[14:11] || cd_slot != ins[10:7] || cd_chk != ins[5])))
                                       fail($sformatf("%s pc=%0d: truong MOVE", nm, pc));
                    4'(OPC_CBD):   if (cbd_slot != ins[3:0]) fail($sformatf("%s pc=%0d: slot CBD", nm, pc));
                    4'(OPC_CLEAR): ;
                    default: begin
                        logic [2:0] ea;
                        ea = (o == 4'(OPC_BMS)) ? 3'(AOP_BMS) : (o == 4'(OPC_BMM)) ? 3'(AOP_BMM) : (o == 4'(OPC_NTT)) ? 3'(AOP_NTT)
                           : (o == 4'(OPC_INTT)) ? 3'(AOP_INTT) : (o == 4'(OPC_ADD)) ? 3'(AOP_ADD) : 3'(AOP_SUB);
                        if (alu_aop != ea || alu_dst != ins[11:8] || alu_a != ins[7:4] || alu_b != ins[3:0] || alu_acc != ins[12])
                            fail($sformatf("%s pc=%0d: truong ALU", nm, pc));
                    end
                endcase
                // lich done cua stub
                pend = 0; t_cd_done = -1; t_hif_done = -1;
                if (o == 4'(OPC_KIMM) || o == 4'(OPC_MOVE)) begin d_hif = cyc + rdelay(); t_hif_done = d_hif; pend++; end
                if (mv_codec) begin d_cd = cyc + rdelay(); t_cd_done = d_cd; pend++; end
                if (o == 4'(OPC_CBD)) begin d_cbd = cyc + rdelay(); pend++; end
                if (alu_start) begin d_alu = cyc + rdelay(); pend++; end
                // loi: ek sai -> codec.err trong DEC12 chk; dk sai -> hcmp_ne trong HCMP
                if (sc_ek_bad && mv_codec && ins[14:11] == 4'(COP_DEC12) && ins[5]) e_cd = cyc + 1;
                if (sc_dk_bad && o == 4'(OPC_MOVE) && ins[25 + DST_HCMP]) e_hc = d_hif;
                n_cmd++;
                pc++;
                if (o == 4'(OPC_KINIT)) begin
                    t_rdy = cyc;
                    ins = iss_next(); k = iss_k;
                    t_iss = t_rdy + 2 + 2 * k;
                end else if (o == 4'(OPC_CLEAR)) begin
                    pend = 1;                          // cho clear_eng that
                end
            end
            // chon chu so huu trong luc cho (chu ky sau khi phat)
            if (pend > 0 && cyc > t_iss) begin
                logic [3:0] o;
                logic [1:0] ep, es;
                o = ins[39:36];
                ep = (o == 4'(OPC_MOVE)) ? 2'd1 : (o == 4'(OPC_CBD)) ? 2'd2 : 2'd0;
                es = (o == 4'(OPC_CBD)) ? 2'd1 : (o == 4'(OPC_BMS)) ? 2'd2 : 2'd0;
                checks++;
                if (pm_sel != ep || sq_sel != es) fail($sformatf("%s pc=%0d: pm_sel %0d sq_sel %0d", nm, pc - 1, pm_sel, sq_sel));
            end
            // lenh dang cho xong?
            if (pend > 0 && cyc > t_iss) begin
                logic [3:0] o;
                bit ok;
                o = ins[39:36];
                if (o == 4'(OPC_CLEAR)) ok = ce_done;
                else if (o == 4'(OPC_MOVE)) ok = (cyc >= t_hif_done) && (t_cd_done < 0 || cyc >= t_cd_done)
                                                 && (cyc == t_hif_done || cyc == t_cd_done);
                else ok = hif_done || cbd_done || alu_done;
                if (ok) begin
                    pend = 0;
                    t_rdy = cyc;
                    ins = iss_next(); k = iss_k;
                    t_iss = t_rdy + 2 + 2 * k;
                    if (ins[39:36] == 4'(OPC_END)) t_iss = t_iss + 1;      // DONE o chu ky sau EXEC cua END
                end
            end
            // done cua op
            checks++;
            if (done) begin
                bit [2:0] es;
                es = ek ? ST_EK_BAD : (dk ? ST_DK_BAD : ST_OK);
                es = es ^ ((neg_tb && n_op == 3) ? 3'd4 : 3'd0);
                if (ins[39:36] != 4'(OPC_END)) fail($sformatf("%s: done khi ISS o pc=%0d chua toi END", nm, pc));
                if (cyc != t_iss) fail($sformatf("%s: done o chu ky %0d, ky vong %0d", nm, cyc, t_iss));
                if (status != es) fail($sformatf("%s: status %0d, ky vong %0d", nm, status, es));
                if (!busy) fail($sformatf("%s: busy = 0 o chu ky done", nm));
                fin = 1;
            end else if (!busy) fail($sformatf("%s: busy = 0 giua op", nm));
            @(negedge clk); cyc++;
            if (cyc > 2000000) begin fail($sformatf("%s: treo o pc=%0d", nm, pc)); break; end
        end
        start = 1'b0; hif_done = 0; cd_done = 0; cbd_done = 0; alu_done = 0; cd_err = 0; hcmp_ne = 0;
        d_hif = -1; d_cd = -1; d_cbd = -1; d_alu = -1; e_cd = -1; e_hc = -1;
        #1;
        checks++;
        if (busy || done) fail($sformatf("%s: chu ky sau done chua ranh", nm));
        n_op++;
    endtask

    // op khong hop le: done o T+2, status 3
    task automatic run_inv(input int vop);
        int t;
        op = 3'(vop); start = 1'b1;
        @(negedge clk); cyc++; start = 1'b0;     // chu ky T+1
        for (t = 1; t <= 3; t++) begin
            #1;
            checks += 2;
            if (busy != (t <= 2)) fail($sformatf("INV op %0d: busy = %b o T+%0d", vop, busy, t));
            if (done != (t == 2) || (t == 2 && status != ST_OP_BAD)) fail($sformatf("INV op %0d: done %b status %0d o T+%0d", vop, done, status, t));
            if (kc_init || km_start || mv_start || cbd_start || alu_start || ce_start) fail("INV: co lenh phat");
            @(negedge clk); cyc++;
        end
        n_op++;
    endtask

    // reset: kiem RCLR (busy toi R+CLEAR_LEN, ranh tu R+CLEAR_LEN+1, khong done)
    task automatic do_reset(input int len);
        int t;
        rst_n = 1'b0;
        repeat (len) begin @(negedge clk); cyc++; end
        #1;
        checks++;
        if (!busy || done || status != 3'd0) fail("trong reset: busy/done/status sai");
        rst_n = 1'b1;                           // chu ky R
        for (t = 0; t <= int'(CLEAR_LEN) + 2; t++) begin
            #1;
            checks++;
            if (busy != (t <= int'(CLEAR_LEN)) || done) fail($sformatf("RCLR: busy %b done %b o R+%0d", busy, done, t));
            if ((t == 0) != ce_start || (t == 0) != clr) fail($sformatf("RCLR: ce_start/clr o R+%0d", t));
            if (t > 3 && t < 500 && $urandom % 50 == 0) start = 1'b1; else start = 1'b0;   // phai bi bo qua
            @(negedge clk); cyc++;
        end
        start = 1'b0;
    endtask

    initial begin
        neg_tb = $test$plusargs("neg_tb");
        do_reset(3);
        for (int r = 0; r < 12; r++) begin
            sc_ek_bad = 0; sc_dk_bad = 0;
            run_op(0, $sformatf("KeyGen-%0d", r));
            run_op(1, $sformatf("Encaps-%0d", r));
            sc_ek_bad = 1;
            run_op(1, $sformatf("Encaps-ek-sai-%0d", r));
            sc_ek_bad = 0;
            run_op(2, $sformatf("Decaps-%0d", r));
            sc_dk_bad = 1;
            run_op(2, $sformatf("Decaps-dk-sai-%0d", r));
            sc_dk_bad = 0;
            run_inv(3 + r % 5);
            if (r % 4 == 3) begin
                // reset giua op: bat dau Decaps, chay mot luc roi reset
                op = 3'd2; start = 1'b1; @(negedge clk); cyc++; start = 1'b0;
                repeat (50 + $urandom % 400) begin
                    hif_done = 1'b0; @(negedge clk); cyc++;
                end
                do_reset(1 + r % 3);
            end
        end
        if (errors == 0)
            $display("TB PASS (%0d kiem, %0d op, %0d lenh phat)", checks, n_op, n_cmd);
        else $fatal(1, "%0d loi / %0d kiem", errors, checks);
        $finish;
    end
endmodule
