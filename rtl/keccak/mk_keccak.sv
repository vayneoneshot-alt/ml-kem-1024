// keccak (spec Keccak, D6, D7): mot loi sponge Keccak-f[1600], 2 vong / chu ky (D52): hoan vi 12 chu ky
// (D43 thu 2 vong / chu ky roi bo khi chu ky con 3,3 ns; D52 lam lai sau OPT4).
// Trang thai A phang 1600 bit: lane L = x + 5y o A[64L +: 64]; word 32 bit wi o A[32wi +: 32].
// Pha: IDLE, ABSORB, PAD, PERM, SQUEEZE (spec 4.4). Sau PERM quay ve pha perm_ret.
// Suffix va pad10*1 do khoi nay tu them (spec 4.1):
//   - word cuoi nb < 4: XOR suffix vao byte nb cung chu ky; PAD 1 chu ky (0x80 vao word R-1)
//   - word cuoi nb = 4, block chua day: PAD 2 chu ky (suffix vao word pos+1, roi 0x80)
//   - word cuoi nb = 4, block vua day: PERM truoc, roi PAD 2 chu ky (suffix vao word 0)
// Vat qua dem block (D41): khi hoan vi xong, phan rate (toi da 42 word) chep vao thanh ghi dich sqb;
// sq_data = 32 bit thap cua sqb. Keccak hoan vi block sau ngay (nen, bg) trong luc khoi nhan doc dem;
// dem rong va hoan vi nen xong thi nap block moi cung chu ky.
// Vat 64 bit (D42): sq_hi = word thu hai cua dem, sq_two_ok = dem con >= 2 word; khoi nhan dat
// sq_two cung lan truyen de lay ca hai word (sample_ntt), host_if va sample_cbd2 lay 1 word.
// Nap seed (D44): init cung seed = 1 nap thang trang thai = seed_data (32 B) || seed_imm (nb byte)
// || suffix, 0x80 o word R-1 (thong diep 32 + nb byte, 1 block), roi PERM ngay chu ky sau.
// Thoi gian chi phu thuoc do dai va nhip valid/ready, khong phu thuoc du lieu (D23, K5).
module mk_keccak
    import mk_pkg::*;
(
    input  logic        clk,
    input  logic        rst_n,
    input  logic        clr,
    input  logic        init,
    input  logic [1:0]  kmode,
    input  logic        seed,
    input  logic [255:0] seed_data,
    input  logic [15:0] seed_imm,
    input  logic [1:0]  seed_nb,
    // hap thu
    input  beat_t       ab_data,
    input  logic [2:0]  ab_nb,
    input  logic        ab_last,
    input  logic        ab_valid,
    output logic        ab_ready,
    // vat
    output beat_t       sq_data,
    output logic        sq_valid,
    input  logic        sq_ready,
    output beat_t       sq_hi,
    output logic        sq_two_ok,
    input  logic        sq_two
);
    typedef enum logic [2:0] {
        PH_IDLE = 3'd0, PH_ABSORB = 3'd1, PH_PAD = 3'd2, PH_PERM = 3'd3, PH_SQUEEZE = 3'd4
    } phase_e;

    logic [1599:0] a_q;
    localparam logic [4:0] RL = 5'd11;   // chu ky cuoi cua hoan vi (12 chu ky x 2 vong, D52)
    logic [1:0]    kmode_q;
    logic [5:0]    pos_q;
    logic [4:0]    rnd_q;           // chu ky trong hoan vi, 0 .. RL (vong 2*rnd_q, 2*rnd_q + 1)
    phase_e        phase_q, ret_q;
    logic          pad_pend_q;      // suffix con cho XOR o pha PAD
    logic [5:0]    pad_w_q;         // word nhan suffix
    logic [1343:0] sqb_q;           // dem block vat (D41), word cu nhat o bit thap
    logic [5:0]    sqn_q;           // so word con trong dem
    logic          bg_q;            // dang hoan vi nen (pha SQUEEZE)

    // ------------------------------------------------------------ hang theo che do
    logic [5:0] rate_c;             // rate tinh bang word 32 bit
    logic [7:0] suffix_c;
    always_comb begin
        case (kmode_q)
            KM_G:     rate_c = 6'd18;
            KM_H:     rate_c = 6'd34;
            KM_SHAKE256: rate_c = 6'd34;
            default:  rate_c = 6'd42;
        endcase
        suffix_c = kmode_q[1] ? 8'h1F : 8'h06;
    end

    // ------------------------------------------------------------ trang thai nap seed (D44)
    logic [5:0]    rate_i;          // rate cua kmode dang init
    logic [7:0]    suffix_i;
    logic [1599:0] a_seed;
    always_comb begin
        case (kmode)
            KM_G:        rate_i = 6'd18;
            KM_H:        rate_i = 6'd34;
            KM_SHAKE256: rate_i = 6'd34;
            default:     rate_i = 6'd42;
        endcase
        suffix_i = kmode[1] ? 8'h1F : 8'h06;
        a_seed = '0;
        a_seed[255:0]   = seed_data;
        a_seed[287:256] = (seed_nb == 2'd1) ? {16'd0, 8'(suffix_i), seed_imm[7:0]}
                                            : {8'd0, 8'(suffix_i), seed_imm};
        a_seed[32*(rate_i - 1'b1) +: 32] = 32'h8000_0000;
    end

    // ------------------------------------------------------------ mot vong Keccak-f (spec 4.3)
    function automatic logic [63:0] rotl(input logic [63:0] v, input int unsigned r);
        return (r == 0) ? v : ((v << r) | (v >> (64 - r)));
    endfunction

    function automatic logic [1599:0] kround(input logic [1599:0] s, input logic [4:0] rnd);
        logic [63:0] c [5];
        logic [63:0] d [5];
        logic [63:0] b [5][5];
        logic [1599:0] o;
        for (int x = 0; x < 5; x++)
            c[x] = s[64*(x+0)  +: 64] ^ s[64*(x+5)  +: 64] ^ s[64*(x+10) +: 64]
                 ^ s[64*(x+15) +: 64] ^ s[64*(x+20) +: 64];
        for (int x = 0; x < 5; x++)
            d[x] = c[(x + 4) % 5] ^ rotl(c[(x + 1) % 5], 1);
        // theta + rho + pi: B[y][2x+3y] = ROT(A[x][y] ^ D[x], r[x][y])
        for (int x = 0; x < 5; x++)
            for (int y = 0; y < 5; y++)
                b[y][(2 * x + 3 * y) % 5] = rotl(s[64*(x + 5*y) +: 64] ^ d[x], keccak_rho(x, y));
        // chi: A[x][y] = B[x][y] ^ (~B[x+1][y] & B[x+2][y]); b dang chi so [x][y]
        for (int x = 0; x < 5; x++)
            for (int y = 0; y < 5; y++)
                o[64*(x + 5*y) +: 64] = b[x][y] ^ (~b[(x + 1) % 5][y] & b[(x + 2) % 5][y]);
        // iota
        o[63:0] = o[63:0] ^ keccak_rc(rnd);
        return o;
    endfunction

    // ------------------------------------------------------------ duong du lieu
    logic        ab_fire, sq_fire;
    logic [31:0] ab_x;              // gia tri XOR vao word pos khi hap thu
    logic [31:0] cur_w;
    logic [1599:0] a_rnd;

    assign ab_ready = (phase_q == PH_ABSORB);
    // co cua dem vat chot san tu trang thai ke tiep (D54): bo so sanh sqn_q khoi duong
    // sqn_q -> sq_valid/sq_two_ok -> khoi nhan -> sq_fire -> chon nap sqb_q (1 344 bit)
    logic sqv_q, two_q, z0_q, z1_q, z2_q;
    assign sq_valid = sqv_q;
    assign ab_fire  = ab_valid && ab_ready;
    assign sq_fire  = sq_valid && sq_ready;
    assign cur_w    = a_q[32*pos_q +: 32];
    assign sq_data  = sq_valid ? sqb_q[31:0] : '0;
    assign sq_two_ok = two_q;
    assign sq_hi    = sq_two_ok ? sqb_q[63:32] : '0;
    logic  sq_fire2;
    assign sq_fire2 = sq_fire && sq_two;
    assign a_rnd    = kround(kround(a_q, {rnd_q[3:0], 1'b0}), {rnd_q[3:0], 1'b1});   // D52

    logic bg_fin, sq_empty_n;
    assign bg_fin     = bg_q && (rnd_q == RL);                       // hoan vi nen xong chu ky nay
    assign sq_empty_n = z0_q || (z1_q && sq_fire) || (z2_q && sq_fire2);  // dem rong sau chu ky nay

    // sqn va pha SQUEEZE cua chu ky sau (cung cac nhanh voi khoi tuan tu duoi)
    logic [5:0] sqn_nx;
    logic       sqph_nx;
    always_comb begin
        sqn_nx  = sqn_q;
        sqph_nx = (phase_q == PH_SQUEEZE);
        if (!rst_n || clr || init) begin
            sqn_nx = '0; sqph_nx = 1'b0;
        end else if (phase_q == PH_PERM) begin
            if (rnd_q == RL) begin
                sqph_nx = (ret_q == PH_SQUEEZE);
                if (ret_q == PH_SQUEEZE) sqn_nx = rate_c;
            end
        end else if (phase_q == PH_SQUEEZE) begin
            sqn_nx = sqn_q - 6'(sq_fire) - 6'(sq_fire2);
            if (sq_empty_n && (!bg_q || bg_fin)) sqn_nx = rate_c;
        end
    end
    always_ff @(posedge clk) begin
        sqv_q <= sqph_nx && (sqn_nx != '0);
        two_q <= sqph_nx && (sqn_nx >= 6'd2);
        z0_q  <= (sqn_nx == 6'd0);
        z1_q  <= (sqn_nx == 6'd1);
        z2_q  <= (sqn_nx == 6'd2);
    end

    always_comb begin
        ab_x = ab_data;
        // word cuoi ngan: suffix vao byte nb cung chu ky (mux theo nb, khong theo du lieu)
        if (ab_last && ab_nb < 3'd4) ab_x = ab_data ^ (32'(suffix_c) << (8 * ab_nb[1:0]));
    end

    always_ff @(posedge clk) begin
        if (!rst_n || clr) begin
            a_q <= '0; kmode_q <= '0; pos_q <= '0; rnd_q <= '0;
            phase_q <= PH_IDLE; ret_q <= PH_IDLE; pad_pend_q <= 1'b0; pad_w_q <= '0;
            sqb_q <= '0; sqn_q <= '0; bg_q <= 1'b0;
        end else if (init) begin
            a_q <= seed ? a_seed : '0; kmode_q <= kmode; pos_q <= '0; rnd_q <= '0;
            if (seed) begin phase_q <= PH_PERM;   ret_q <= PH_SQUEEZE; end   // nap seed: hoan vi ngay
            else      begin phase_q <= PH_ABSORB; ret_q <= PH_IDLE;    end
            pad_pend_q <= 1'b0; pad_w_q <= '0;
            sqb_q <= '0; sqn_q <= '0; bg_q <= 1'b0;
        end else begin
            case (phase_q)
                PH_ABSORB: if (ab_fire) begin
                    a_q[32*pos_q +: 32] <= cur_w ^ ab_x;
                    if (!ab_last) begin
                        if (pos_q + 1'b1 == rate_c) begin
                            pos_q <= '0; phase_q <= PH_PERM; ret_q <= PH_ABSORB;
                        end else pos_q <= pos_q + 1'b1;
                    end else if (ab_nb < 3'd4) begin
                        phase_q <= PH_PAD;                         // suffix da XOR
                    end else if (pos_q + 1'b1 == rate_c) begin
                        pad_pend_q <= 1'b1; pad_w_q <= '0;         // block day: PERM roi PAD
                        pos_q <= '0; phase_q <= PH_PERM; ret_q <= PH_PAD;
                    end else begin
                        pad_pend_q <= 1'b1; pad_w_q <= pos_q + 1'b1;
                        phase_q <= PH_PAD;
                    end
                end
                PH_PAD: begin
                    if (pad_pend_q) begin
                        a_q[32*pad_w_q +: 32] <= a_q[32*pad_w_q +: 32] ^ 32'(suffix_c);
                        pad_pend_q <= 1'b0;
                    end else begin
                        a_q[32*(rate_c - 1'b1) +: 32] <= a_q[32*(rate_c - 1'b1) +: 32] ^ 32'h8000_0000;
                        pos_q <= '0; phase_q <= PH_PERM; ret_q <= PH_SQUEEZE;
                    end
                end
                PH_PERM: begin
                    a_q <= a_rnd;
                    if (rnd_q == RL) begin
                        rnd_q <= '0; phase_q <= ret_q;
                        if (ret_q == PH_SQUEEZE) begin
                            // block dau: nap dem, hoan vi nen block sau ngay
                            sqb_q <= a_rnd[1343:0]; sqn_q <= rate_c; bg_q <= 1'b1;
                        end
                    end else rnd_q <= rnd_q + 1'b1;
                end
                PH_SQUEEZE: begin
                    if (bg_q) begin
                        a_q <= a_rnd;
                        if (bg_fin) begin rnd_q <= '0; bg_q <= 1'b0; end
                        else rnd_q <= rnd_q + 1'b1;
                    end
                    if (sq_fire2) begin
                        sqb_q <= sqb_q >> 64; sqn_q <= sqn_q - 6'd2;
                    end else if (sq_fire) begin
                        sqb_q <= sqb_q >> 32; sqn_q <= sqn_q - 1'b1;
                    end
                    if (sq_empty_n && (!bg_q || bg_fin)) begin
                        // dem rong va trang thai san sang: nap block moi, hoan vi nen tiep
                        sqb_q <= bg_q ? a_rnd[1343:0] : a_q[1343:0];
                        sqn_q <= rate_c; bg_q <= 1'b1; rnd_q <= '0;
                    end
                end
                default: ;
            endcase
        end
    end

`ifndef SYNTHESIS
    // K1 (word hop le), K3 (quy tac on dinh)
    logic ab_ready_d, sq_valid_d, ab_fire_d, sq_fire_d, ctl_d;
    always @(posedge clk) begin
        if (!rst_n) begin
            ab_ready_d <= 1'b0; sq_valid_d <= 1'b0; ab_fire_d <= 1'b0; sq_fire_d <= 1'b0; ctl_d <= 1'b1;
        end else begin
            if (ab_fire) begin
                if (ab_nb == 3'd0 || ab_nb > 3'd4)
                    $fatal(1, "ASSERT K1: ab_nb = %0d", ab_nb);
                if (ab_nb < 3'd4 && !ab_last)
                    $fatal(1, "ASSERT K1: ab_nb = %0d nhung khong phai word cuoi", ab_nb);
                if (ab_nb < 3'd4 && (ab_data >> (8 * ab_nb)) != '0)
                    $fatal(1, "ASSERT K1: byte khong hop le khac 0 (%h, nb=%0d)", ab_data, ab_nb);
            end
            if (init && seed && (seed_nb == 2'd0 || seed_nb == 2'd3 || (seed_nb == 2'd1 && seed_imm[15:8] != '0)))
                $fatal(1, "ASSERT K7: seed nb = %0d, imm = %h", seed_nb, seed_imm);
            if (sqv_q != ((phase_q == PH_SQUEEZE) && (sqn_q != '0)) || two_q != ((phase_q == PH_SQUEEZE) && (sqn_q >= 6'd2))
                || z0_q != (sqn_q == '0) || z1_q != (sqn_q == 6'd1) || z2_q != (sqn_q == 6'd2))
                $fatal(1, "ASSERT keccak: co dem vat chot san lech (D54)");
            if (sq_fire2 && !sq_two_ok)
                $fatal(1, "ASSERT K6: sq_two khi dem con < 2 word");
            if (ab_ready_d && !ab_ready && !ab_fire_d && !ctl_d)
                $fatal(1, "ASSERT K3: ab_ready ha khi chua truyen");
            if (sq_valid_d && !sq_valid && !sq_fire_d && !ctl_d)
                $fatal(1, "ASSERT K3: sq_valid ha khi chua truyen");
            ab_ready_d <= ab_ready; sq_valid_d <= sq_valid;
            ab_fire_d <= ab_fire;   sq_fire_d <= sq_fire;
            ctl_d <= init | clr;
        end
    end
`endif
endmodule
