// Kiem mk_pkg (P2.1): tinh lai doc lap trong SystemVerilog va so voi package.
//   - mem_bank / mem_baddr: so voi dinh nghia parity; {bank, baddr} la song anh tren 1024 word
//   - zeta_rom(k) = 17^BitRev7(k) mod q; gamma = ZETA[64+w] / q - ZETA[64+w] (Alg. 11)
//   - keccak_rc tu LFSR (FIPS 202 Alg. 5), keccak_rho tu Alg. 2
//   - Barrett, Compress tren mau ngau nhien (vet can o P2.3 / P2.7)
//   - ma enum dung so cua spec; ROM microcode doc duoc, ENTRY tro dung lenh dau
// Bien cuc bo khai bao dau khoi initial, gan trong vong lap (Icarus chua ho tro
// 'automatic' trong initial; khai bao co gia tri dau trong vong lap chi chay mot lan).
module tb_pkg;
    import mk_pkg::*;

    int errors = 0;
    int checks = 0;

    localparam longint QL = longint'(Q);

    task automatic check(input bit ok, input string what);
        checks++;
        if (!ok) begin
            errors++;
            if (errors < 20) $display("SAI: %s", what);
        end
    endtask

    function automatic int powmod(input int b, input int e);
        longint r, x;
        r = 1;
        x = longint'(b);
        for (int i = 0; i < e; i++) r = (r * x) % QL;
        return int'(r);
    endfunction

    function automatic int br7(input int k);
        int r;
        r = 0;
        for (int i = 0; i < 7; i++) if (k[i]) r |= 1 << (6 - i);
        return r;
    endfunction

    // RC[ir] tu LFSR rc(t) cua FIPS 202 Alg. 5
    function automatic logic [63:0] rc_ref(input int ir);
        logic [63:0] rc;
        logic [7:0]  r;
        logic        r8;
        int          t;
        rc = '0;
        for (int j = 0; j < 7; j++) begin
            t = (j + 7 * ir) % 255;
            r = 8'h01;
            for (int i = 0; i < t; i++) begin
                r8 = r[7];
                r = {r[6:0], 1'b0};
                r[0] ^= r8; r[4] ^= r8; r[5] ^= r8; r[6] ^= r8;
            end
            rc[(1 << j) - 1] = r[0];
        end
        return rc;
    endfunction

    logic [INSTR_W-1:0] rom [ROM_DEPTH];
    bit seen [2][BANK_DEPTH];

    initial begin
        int     pc, x, y, nx;
        logic   b;
        baddr_t a;
        longint la, lb, lx, lr, n;

        // ---- bank / baddr
        for (int i = 0; i < 2; i++) for (int j = 0; j < BANK_DEPTH; j++) seen[i][j] = 0;
        for (int s = 0; s < N_SLOT; s++) begin
            for (int w = 0; w < N_WORD; w++) begin
                pc = $countones(s) + $countones(w);
                b  = mem_bank(slot_t'(s), widx_t'(w));
                a  = mem_baddr(slot_t'(s), widx_t'(w));
                check(b == pc[0], $sformatf("bank s=%0d w=%0d", s, w));
                check(!seen[b][a], $sformatf("baddr trung s=%0d w=%0d", s, w));
                seen[b][a] = 1;
                // cap (w, w^1) luon khac bank (NTT tang len=2, A.1)
                check(mem_bank(slot_t'(s), widx_t'(w)) != mem_bank(slot_t'(s), widx_t'(w ^ 1)), "w^1 cung bank");
            end
        end
        // ---- ZETA, gamma, hang so
        for (int k = 0; k < 128; k++)
            check(int'(zeta_rom(7'(k))) == powmod(17, br7(k)), $sformatf("zeta %0d", k));
        for (int w = 0; w < 64; w++) begin
            check(powmod(17, 2 * br7(2 * w) + 1) == int'(zeta_rom(7'(64 + w))), $sformatf("gamma 2w %0d", w));
            check(powmod(17, 2 * br7(2 * w + 1) + 1) == int'(Q) - int'(zeta_rom(7'(64 + w))), $sformatf("gamma 2w+1 %0d", w));
        end
        check((longint'(128) * longint'(INV128)) % QL == 1, "INV128");
        check(longint'(BARRETT_M) == (longint'(1) << BARRETT_S) / QL, "BARRETT_M");
        for (int i = 0; i < 200000; i++) begin
            la = longint'($urandom) % QL;
            lb = longint'($urandom) % QL;
            lx = la * lb;
            lr = lx - ((lx * longint'(BARRETT_M)) >> BARRETT_S) * QL;
            check(lr >= 0 && lr < 2 * QL && lr % QL == lx % QL, "Barrett");
        end
        for (int d = 1; d <= 11; d++) begin
            for (int xi = 0; xi < int'(Q); xi += 7) begin
                n = (longint'(xi) << d) + 1664;
                check(((n * longint'(DIV_M)) >> DIV_S) == n / QL, "Compress");
            end
        end
        // ---- Keccak RC (LFSR) va rho
        for (int ir = 0; ir < 24; ir++)
            check(keccak_rc(5'(ir)) == rc_ref(ir), $sformatf("RC %0d", ir));
        check(keccak_rho(0, 0) == 0, "rho[0][0]");
        x = 1; y = 0;
        for (int t = 0; t < 24; t++) begin
            check(int'(keccak_rho(x, y)) == ((t + 1) * (t + 2) / 2) % 64, $sformatf("rho t=%0d", t));
            nx = y; y = (2 * x + 3 * y) % 5; x = nx;
        end
        // ---- ma enum theo spec
        check(OPC_MOVE == 4'd3 && OPC_CLEAR == 4'd11 && OPC_END == 4'd15, "opc");
        check(SRC_CODEC == 3'd4 && REG_KBAR == 3'd7 && KM_XOF == 2'd3, "src/reg/kmode");
        check(COP_DEC12 == 4'd0 && COP_ENC12 == 4'd8 && COP_CE1 == 4'd11 && AOP_SUB == 3'd5, "cop/aop");
        check(ST_OP_BAD == 3'd3 && DST_CDST == 7, "status/dst");
        // ---- ROM microcode
        $readmemh("rtl/gen/mk_ucode_rom.hex", rom);
        check(UCODE_LEN == 219, "UCODE_LEN");                    // 317 truoc lenh gop SEED (D44)
        check(rom[ENTRY_KEYGEN] == 40'h1000000000, "KEYGEN: KINIT G");
        check(rom[ENTRY_ENCAPS] == 40'h1000040000, "ENCAPS: KINIT H");   // kmode o [19:18] (D44)
        check(rom[ENTRY_DECAPS][39:36] == OPC_MOVE, "DECAPS: MOVE");
        check(rom[UCODE_LEN - 1][39:36] == OPC_RET, "lenh cuoi RET");
        for (int i = 0; i < ROM_DEPTH; i++) begin
            check(!$isunknown(rom[i]), $sformatf("ROM[%0d] X", i));
            if (i >= UCODE_LEN) check(rom[i] == '0, $sformatf("ROM[%0d] != 0", i));
        end
        if (errors == 0) $display("TB PASS (%0d kiem)", checks);
        else $fatal(1, "%0d loi / %0d kiem", errors, checks);
        $finish;
    end
endmodule
