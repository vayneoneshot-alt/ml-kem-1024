// mk_pkg: tham so, ma lenh va ham dung chung cua core ML-KEM-1024.
// Nguon: spec tong muc 3.2, 4.4; spec Ctrl/Mem/HostIF muc A.1, B.1, B.2, C.2;
// spec Codec muc 1; spec NTT/ALU muc 1; spec Keccak muc 3.
// Hang so so hoc, ROM zeta, RC/rho Keccak va ENTRY microcode do script sinh (rtl/gen/).
// Moi khoi chi dung mot phan package: tat canh bao tham so chua dung trong package.
/* verilator lint_off UNUSEDPARAM */
package mk_pkg;

`include "mk_consts.svh"
`include "mk_ucode_entry.svh"

    // ------------------------------------------------------------ kich thuoc
    localparam int unsigned COEF_W     = 12;            // mot he so
    localparam int unsigned WORD_W     = 48;            // mot word poly_mem = 4 he so {c3,c2,c1,c0}
    localparam int unsigned N_SLOT     = 16;
    localparam int unsigned SLOT_W     = 4;
    localparam int unsigned N_WORD     = 64;            // word / da thuc
    localparam int unsigned WIDX_W     = 6;
    localparam int unsigned BANK_DEPTH = 512;           // word / bank
    localparam int unsigned BADDR_W    = 9;
    localparam int unsigned CBUF_DEPTH = 392;           // nhip 32 bit cua c
    localparam int unsigned CBUF_AW    = 9;
    localparam int unsigned BEAT_W     = 32;            // nhip luong
    localparam int unsigned INSTR_W    = 40;
    localparam int unsigned ROM_DEPTH  = 512;
    localparam int unsigned PC_W       = 9;
    localparam int unsigned CLEAR_ROWS = 32;            // hang xoa moi chu ky moi RAM (D55)
    localparam int unsigned CLEAR_LEN  = BANK_DEPTH / CLEAR_ROWS;   // 16 chu ky ghi 0 cua clear_eng (A.5, D55)
    localparam int unsigned CBUF_GRPS  = (CBUF_DEPTH + CLEAR_ROWS - 1) / CLEAR_ROWS;   // 13 nhom c_buf
    localparam int unsigned CLRG_W     = 4;             // do rong chi so nhom xoa (16 nhom)
    // do tre bo nhan mod q (spec NTT/ALU 3.2): 0..4 tang thanh ghi.
    // L_MM = 2 la gia tri chot o D38 (so lieu tong hop P2.3); OPT2 (D45) nang len 3 de cat duong tong hop
    // dai nhat (them thanh ghi dau vao cua mmul); OPT4.6 (D53) nang len 4 (thanh ghi phan du Barrett).
    localparam int unsigned L_MM       = 4;

    typedef logic [COEF_W-1:0]  coef_t;
    typedef logic [WORD_W-1:0]  word_t;
    typedef logic [SLOT_W-1:0]  slot_t;
    typedef logic [WIDX_W-1:0]  widx_t;
    typedef logic [BADDR_W-1:0] baddr_t;
    typedef logic [BEAT_W-1:0]  beat_t;
    typedef logic [CLRG_W-1:0]  clrg_t;      // chi so nhom xoa (D55)

    // ------------------------------------------------------------ op, status (spec tong 3.2)
    localparam logic [2:0] OP_KEYGEN = 3'd0;
    localparam logic [2:0] OP_ENCAPS = 3'd1;
    localparam logic [2:0] OP_DECAPS = 3'd2;

    localparam logic [2:0] ST_OK     = 3'd0;
    localparam logic [2:0] ST_EK_BAD = 3'd1;
    localparam logic [2:0] ST_DK_BAD = 3'd2;
    localparam logic [2:0] ST_OP_BAD = 3'd3;

    // ------------------------------------------------------------ microcode (spec Ctrl C.2)
    typedef enum logic [3:0] {
        OPC_NOP   = 4'd0,  OPC_KINIT = 4'd1,  OPC_KIMM  = 4'd2,  OPC_MOVE  = 4'd3,
        OPC_CBD   = 4'd4,  OPC_BMS   = 4'd5,  OPC_BMM   = 4'd6,  OPC_NTT   = 4'd7,
        OPC_INTT  = 4'd8,  OPC_ADD   = 4'd9,  OPC_SUB   = 4'd10, OPC_CLEAR = 4'd11,
        OPC_BRERR = 4'd12, OPC_CALL  = 4'd13, OPC_RET   = 4'd14, OPC_END   = 4'd15
    } opc_e;

    // nguon MOVE (B.2)
    typedef enum logic [2:0] {
        SRC_HOST = 3'd0, SRC_REG = 3'd1, SRC_KOUT = 3'd2, SRC_KECCAK = 3'd3, SRC_CODEC = 3'd4
    } src_e;

    // bit trong mat na dich MOVE (B.2)
    localparam int unsigned DST_HOST    = 0;
    localparam int unsigned DST_REG     = 1;
    localparam int unsigned DST_KECCAK  = 2;
    localparam int unsigned DST_CODEC   = 3;
    localparam int unsigned DST_CBUF_WR = 4;
    localparam int unsigned DST_HCMP    = 5;
    localparam int unsigned DST_CCMP    = 6;
    localparam int unsigned DST_CDST    = 7;

    // thanh ghi regfile (B.1)
    typedef enum logic [2:0] {
        REG_RHO = 3'd0, REG_SIGMA = 3'd1, REG_Z = 3'd2, REG_H = 3'd3,
        REG_M   = 3'd4, REG_K     = 3'd5, REG_R = 3'd6, REG_KBAR = 3'd7
    } reg_e;

    // che do Keccak (KINIT)
    typedef enum logic [1:0] {
        KM_G = 2'd0, KM_H = 2'd1, KM_SHAKE256 = 2'd2, KM_XOF = 2'd3
    } kmode_e;

    // lenh codec (spec Codec 1); cop[3] = 1: ma hoa (codec la nguon)
    typedef enum logic [3:0] {
        COP_DEC12 = 4'd0, COP_DD11 = 4'd1, COP_DD5 = 4'd2, COP_DD1 = 4'd3,
        COP_ENC12 = 4'd8, COP_CE11 = 4'd9, COP_CE5 = 4'd10, COP_CE1 = 4'd11
    } cop_e;

    // lenh poly_alu (spec NTT/ALU 1)
    typedef enum logic [2:0] {
        AOP_NTT = 3'd0, AOP_INTT = 3'd1, AOP_BMS = 3'd2, AOP_BMM = 3'd3,
        AOP_ADD = 3'd4, AOP_SUB  = 3'd5
    } aop_e;

    // vi tri truong trong lenh 40 bit (spec Ctrl C.2): [hi:lo]
    localparam int unsigned I_OPC_LO   = 36;  // [39:36]
    localparam int unsigned I_SRC_LO   = 33;  // [35:33]
    localparam int unsigned I_DST_LO   = 25;  // [32:25]
    localparam int unsigned I_N_LO     = 18;  // [24:18]
    localparam int unsigned I_REG_LO   = 15;  // [17:15]
    localparam int unsigned I_COP_LO   = 11;  // [14:11]
    localparam int unsigned I_MSLOT_LO = 7;   // [10:7]  slot cua MOVE
    localparam int unsigned I_KLAST    = 6;
    localparam int unsigned I_CHK      = 5;
    localparam int unsigned I_IMM_LO   = 0;   // [15:0]
    localparam int unsigned I_NB_LO    = 16;  // [17:16]
    localparam int unsigned I_KM_LO    = 18;  // [19:18] kmode cua KINIT
    localparam int unsigned I_KREG_LO  = 20;  // [22:20] thanh ghi seed cua KINIT (SEED, D44)
    localparam int unsigned I_KSEED    = 23;  // KINIT seed = 1: lenh gop SEED (imm, nb o I_IMM_LO, I_NB_LO)
    localparam int unsigned I_D_LO     = 8;   // [11:8]  dst / slot (NTT, INTT)
    localparam int unsigned I_A_LO     = 4;   // [7:4]   f / a
    localparam int unsigned I_B_LO     = 0;   // [3:0]   g / b / slot (CBD)
    localparam int unsigned I_ACC      = 12;
    localparam int unsigned I_TGT_LO   = 0;   // [8:0]
    localparam int unsigned I_CDST     = 9;

    // ------------------------------------------------------------ ham bo nho (spec Ctrl A.1)
    // bank = parity(slot) XOR parity(w); dia chi trong bank = {slot, w[5:1]}
    function automatic logic mem_bank(input slot_t slot, input widx_t w);
        return (^slot) ^ (^w);
    endfunction

    /* verilator lint_off UNUSEDSIGNAL */  // w[0] chi quyet dinh bank
    function automatic baddr_t mem_baddr(input slot_t slot, input widx_t w);
        return {slot, w[5:1]};
    endfunction
    /* verilator lint_on UNUSEDSIGNAL */

    // ------------------------------------------------------------ cong, tru mod q (spec NTT/ALU 3.1)
    // Dau vao trong [0, q-1]. Tru co dieu kien bang mux, khong re nhanh theo du lieu (D23).
    function automatic coef_t madd(input coef_t a, input coef_t b);
        logic [COEF_W:0] s;
        s = {1'b0, a} + {1'b0, b};
        return (s >= (COEF_W+1)'(Q)) ? coef_t'(s - (COEF_W+1)'(Q)) : coef_t'(s);
    endfunction

    function automatic coef_t msub(input coef_t a, input coef_t b);
        logic [COEF_W:0] d;
        d = {1'b0, a} - {1'b0, b};
        return d[COEF_W] ? coef_t'(d + (COEF_W+1)'(Q)) : coef_t'(d);
    endfunction

    // he so thu i (0..3) cua mot word
    function automatic coef_t word_coef(input word_t wd, input int unsigned i);
        return wd[COEF_W*i +: COEF_W];
    endfunction

    // moi he so cua word < q (yeu cau 4.4, assertion A1)
    function automatic logic word_reduced(input word_t wd);
        logic ok;
        ok = 1'b1;
        for (int unsigned i = 0; i < 4; i++)
            if (32'(wd[COEF_W*i +: COEF_W]) >= Q) ok = 1'b0;
        return ok;
    endfunction

endpackage
/* verilator lint_on UNUSEDPARAM */
