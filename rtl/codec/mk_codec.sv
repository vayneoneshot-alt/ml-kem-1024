// codec (spec Codec): ByteEncode/ByteDecode d = 12, 11, 5, 1 kem Compress/Decompress,
// modulus check cua ek (DEC12, chk = 1). Moi lenh dung mot da thuc (64 word bo nho).
// Luong la chuoi bit LSB-first; mot bo dem dich phai BUF dung cho ca hai chieu (spec 3).
// BUF rong BUFW = 224 bit (OPT1 D46: 176; D54: 224); giai ma chi dung 80 bit thap (DECW), ma hoa dung het.
// Giai ma (cop[3] = 0): nhan nhip vao BUF; khi cnt >= 4d: lay 4 he so, bien doi, ghi word w qua W0.
//   ci_ready tinh ca phan lay ra cung chu ky (khong phu thuoc tin hieu ngoai).
//   done = 1 cung chu ky ghi word 63.
// Ma hoa (cop[3] = 1): doc word w qua R0 khi cnt + 4d * (1 + so word dang tren duong) <= 224;
//   du lieu ve sau 1 chu ky -> 4 lan Compress (to hop) -> thanh ghi y_q (OPT1 B)
//   -> chu ky sau day 4d bit vao BUF; co_valid = (cnt >= 32).
//   done = 1 cung chu ky truyen nhip cuoi.
// Thoi gian chi phu thuoc cop va nhip ben ngoai (D23, C5).
module mk_codec
    import mk_pkg::*;
(
    input  logic        clk,
    input  logic        rst_n,
    input  logic        clr,
    input  logic        start,
    input  logic [3:0]  cop,
    input  slot_t       slot,
    input  logic        chk,
    output logic        done,
    output logic        err,
    // luong vao (giai ma)
    input  beat_t       ci_data,
    input  logic        ci_valid,
    output logic        ci_ready,
    // luong ra (ma hoa)
    output beat_t       co_data,
    output logic        co_valid,
    input  logic        co_ready,
    // poly_mem: doc R0 (ma hoa, tre 1), ghi W0 (giai ma)
    output logic        r0_en,
    output slot_t       r0_slot,
    output widx_t       r0_w,
    input  word_t       r0_data,
    output logic        w0_en,
    output slot_t       w0_slot,
    output widx_t       w0_w,
    output word_t       w0_data
);
    localparam int BUFW = 224;   // dung luong BUF (ma hoa); 176 (D46) -> 224 (D54: them tang rq)
    localparam int DECW = 80;    // phan BUF giai ma dung

    logic        act_q;
    logic [3:0]  cop_q;
    slot_t       slot_q;
    logic        chk_q;
    logic [BUFW-1:0] buf_q;
    logic [7:0]  cnt_q;          // so bit trong BUF, 0..224 (giai ma: 0..80)
    logic [6:0]  wc_q;           // giai ma: word da ghi; ma hoa: word da phat lenh doc (0..64)
    logic [6:0]  bc_q;           // nhip da truyen (0..96)
    logic        pend_q;         // ma hoa: co word dang doc (du lieu ve chu ky nay)
    logic        v_q;            // ma hoa: y_q hop le (day vao BUF chu ky nay)
    logic        pend2_q;        // ma hoa: word o rq (D54)
    word_t       rq;             // ma hoa ENC12: du lieu doc da chot (D54); 0 khi khong dung
    logic [4*34-1:0] mq;         // ma hoa Compress: tich x * 2580335 cua 4 he so da chot (D54); 0 khi khong dung
    logic [47:0] y_q;            // ma hoa: 4d bit da Compress va ghep

    logic       enc;
    logic [6:0] d4;              // 4d
    logic [6:0] nbeat;
    assign enc = cop_q[3];
    always_comb begin
        case (cop_q[1:0])
            2'd0:    begin d4 = 7'd48; nbeat = 7'd96; end
            2'd1:    begin d4 = 7'd44; nbeat = 7'd88; end
            2'd2:    begin d4 = 7'd20; nbeat = 7'd40; end
            default: begin d4 = 7'd4;  nbeat = 7'd8;  end
        endcase
    end

    // ------------------------------------------------------------ bien doi mot he so
    // Decompress_d(y) = (y * 3329 + 2^(d-1)) >> d   (spec 4.3)
    function automatic coef_t decomp(input logic [10:0] y, input logic [1:0] sel);
        logic [22:0] p;
        p = 23'(y) * 23'd3329;
        case (sel)
            2'd1:    return coef_t'((p + 23'd1024) >> 11);
            2'd2:    return coef_t'((p + 23'd16) >> 5);
            default: return coef_t'((p + 23'd1) >> 1);
        endcase
    endfunction

    // Compress_d(x) = ((x << d) + 1664) * 2580335 >> 33, mod 2^d   (spec 4.2)
    // Tinh bang ((x * 2580335) << d) + 1664 * 2580335 (bang nhau tung bit): mot phep nhan
    // hang 12 x 22 bit chung cho moi d, khong qua mux truoc phep nhan (D47, duong tong hop).
    // D54: tach hai tang. Tang 1 (chu ky du lieu RAM ve): m = x * 2580335, chot vao mq.
    // Tang 2: dich, cong hang, chon bit -> y_q. So tang pipeline ma hoa khong doi so voi rq.
    function automatic logic [33:0] mulc(input coef_t x);
        return 34'(x) * 34'd2580335;
    endfunction
    function automatic logic [10:0] compm(input logic [33:0] m, input logic [1:0] sel);
        /* verilator lint_off UNUSEDSIGNAL */
        logic [44:0] t;          // chi dung t[43:33]
        /* verilator lint_on UNUSEDSIGNAL */
        case (sel)
            2'd1:    t = (45'(m) << 11) + 45'd4293677440;
            2'd2:    t = (45'(m) << 5)  + 45'd4293677440;
            default: t = (45'(m) << 1)  + 45'd4293677440;
        endcase
        case (sel)
            2'd1:    return t[43:33];
            2'd2:    return 11'(t[37:33]);
            default: return 11'(t[33]);
        endcase
    endfunction

    // ------------------------------------------------------------ giai ma
    logic        pop_d, ci_fire;
    logic [47:0] raw;            // 4 gia tri d bit tho, lan l o [12l +: 12]
    logic [3:0]  big;            // gia tri 12 bit >= q
    word_t       dec_w;
    always_comb begin
        for (int l = 0; l < 4; l++) begin
            case (cop_q[1:0])
                2'd0:    raw[12*l +: 12] = buf_q[12*l +: 12];
                2'd1:    raw[12*l +: 12] = 12'(buf_q[11*l +: 11]);
                2'd2:    raw[12*l +: 12] = 12'(buf_q[5*l +: 5]);
                default: raw[12*l +: 12] = 12'(buf_q[l]);
            endcase
            big[l] = raw[12*l +: 12] >= 12'(Q);
            if (cop_q[1:0] == 2'd0)
                dec_w[12*l +: 12] = big[l] ? raw[12*l +: 12] - 12'(Q) : raw[12*l +: 12];
            else
                dec_w[12*l +: 12] = decomp(raw[12*l +: 11], cop_q[1:0]);
        end
    end

    // ci_ready chi phu thuoc thanh ghi (act, cop, cnt, bc) nen tinh truoc 1 chu ky tu trang thai
    // ke tiep va chot lai (D50): bo phep cong/so sanh cnt khoi chuoi bat tay codec -> host_if -> keccak
    /* verilator lint_off UNUSEDSIGNAL */   // c[2] khong dung (cop hop le co c[2] = 0)
    function automatic logic rdy_f(input logic act, input logic [3:0] c, input logic [7:0] cn,
                                   input logic [6:0] bc);
        logic [6:0] dd, nb;
        case (c[1:0])
            2'd0:    begin dd = 7'd48; nb = 7'd96; end
            2'd1:    begin dd = 7'd44; nb = 7'd88; end
            2'd2:    begin dd = 7'd20; nb = 7'd40; end
            default: begin dd = 7'd4;  nb = 7'd8;  end
        endcase
        return act && !c[3] && (bc != nb)
               && (9'(cn) + 9'd32 <= 9'(DECW) + ((cn >= 8'(dd)) ? 9'(dd) : 9'd0));
    endfunction
    /* verilator lint_on UNUSEDSIGNAL */

    logic ci_rdy_q, pop_q;
    // pop_d chi phu thuoc thanh ghi (act, cop, cnt) nen cung chot san tu trang thai ke tiep (D53):
    // bo giai ma d4 + so sanh cnt khoi duong cop_q -> w0_en -> giai ma ghi cua poly_mem
    assign pop_d    = pop_q;
    assign ci_ready = ci_rdy_q;
    assign ci_fire  = ci_valid && ci_ready;
    // cong ghi ra tu thanh ghi (D54): bo giai ma + Decompress khoi duong toi giai ma ghi cua poly_mem.
    // Ghi, err va done cua lenh giai ma cung tre 1 chu ky; du lieu ve 0 khi khong ghi.
    logic  err_i, w0_en_q, err_q, ddone_q;
    slot_t w0_slot_q;
    widx_t w0_w_q;
    word_t w0_data_q;
    assign err_i    = pop_d && chk_q && (cop_q[1:0] == 2'd0) && (big != 4'd0);
    assign w0_en    = w0_en_q;
    assign w0_slot  = w0_slot_q;
    assign w0_w     = w0_w_q;
    assign w0_data  = w0_data_q;
    assign err      = err_q;

    // ------------------------------------------------------------ ma hoa
    logic        issue, co_fire;
    logic [47:0] enc_y;          // 4d bit da ghep, he so 4w o bit thap
    always_comb begin
        logic [10:0] y [4];
        for (int l = 0; l < 4; l++) y[l] = compm(mq[34*l +: 34], cop_q[1:0]);
        case (cop_q[1:0])
            2'd0:    enc_y = rq;
            2'd1:    enc_y = {4'd0, y[3], y[2], y[1], y[0]};
            2'd2:    enc_y = {28'd0, y[3][4:0], y[2][4:0], y[1][4:0], y[0][4:0]};
            default: enc_y = {44'd0, y[3][0], y[2][0], y[1][0], y[0][0]};
        endcase
    end

    // cho cho moi word dang tren duong (pend_q: dang doc, pend2_q: o rq, v_q: o y_q), khong tinh nhip se ra
    assign issue    = act_q && enc && (wc_q != 7'd64)
                      && (10'(cnt_q) + 10'(d4) * (10'd1 + 10'(pend_q) + 10'(pend2_q) + 10'(v_q)) <= 10'(BUFW));
    assign r0_en    = issue;
    assign r0_slot  = slot_q;
    assign r0_w     = wc_q[5:0];
    assign co_valid = act_q && enc && (cnt_q >= 8'd32);
    assign co_data  = buf_q[31:0];
    assign co_fire  = co_valid && co_ready;

    logic done_i;                // done noi bo (codec ve ranh); lenh giai ma bao done tre 1 cung lan ghi cuoi
    assign done_i = enc ? (co_fire && bc_q == nbeat - 7'd1) : (pop_d && wc_q == 7'd63);
    assign done   = enc ? done_i : ddone_q;

    // ------------------------------------------------------------ BUF
    logic [BUFW-1:0] buf_n;
    logic [7:0]      cnt_n;
    always_comb begin
        logic [DECW-1:0] bd;
        buf_n = buf_q;
        cnt_n = cnt_q;
        bd    = buf_q[DECW-1:0];
        if (!enc) begin
            if (pop_d) begin bd = bd >> d4; cnt_n = cnt_n - 8'(d4); end
            if (ci_fire) begin bd = bd | (DECW'(ci_data) << cnt_n); cnt_n = cnt_n + 8'd32; end
            buf_n = BUFW'(bd);
        end else begin
            if (co_fire) begin buf_n = buf_n >> 32; cnt_n = cnt_n - 8'd32; end
            if (v_q) begin buf_n = buf_n | (BUFW'(y_q) << cnt_n); cnt_n = cnt_n + 8'(d4); end
        end
    end

    always_ff @(posedge clk) begin
        if (!rst_n || clr) begin
            act_q <= 1'b0; cop_q <= '0; slot_q <= '0; chk_q <= 1'b0;
            buf_q <= '0; cnt_q <= '0; wc_q <= '0; bc_q <= '0; pend_q <= 1'b0; v_q <= 1'b0; y_q <= '0;
            pend2_q <= 1'b0; rq <= '0; mq <= '0;
        end else if (start) begin
            act_q <= 1'b1; cop_q <= cop; slot_q <= slot; chk_q <= chk;
            buf_q <= '0; cnt_q <= '0; wc_q <= '0; bc_q <= '0; pend_q <= 1'b0; v_q <= 1'b0; y_q <= '0;
            pend2_q <= 1'b0; rq <= '0; mq <= '0;
        end else if (act_q) begin
            if (done_i) begin
                act_q <= 1'b0; buf_q <= '0; cnt_q <= '0; wc_q <= '0; bc_q <= '0; pend_q <= 1'b0;
                v_q <= 1'b0; y_q <= '0; pend2_q <= 1'b0; rq <= '0; mq <= '0;
            end else begin
                buf_q <= buf_n; cnt_q <= cnt_n;
                pend_q <= issue;
                pend2_q <= pend_q;
                rq <= (pend_q && cop_q[1:0] == 2'd0) ? r0_data : '0;
                for (int l = 0; l < 4; l++)
                    mq[34*l +: 34] <= (pend_q && cop_q[1:0] != 2'd0) ? mulc(r0_data[12*l +: 12]) : '0;
                v_q <= pend2_q;
                if (pend2_q) y_q <= enc_y;
                if (pop_d || issue) wc_q <= wc_q + 1'b1;
                if (ci_fire || co_fire) bc_q <= bc_q + 1'b1;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (!rst_n || clr)  ci_rdy_q <= 1'b0;
        else if (start)     ci_rdy_q <= rdy_f(1'b1, cop, 8'd0, 7'd0);
        else if (act_q)     ci_rdy_q <= done_i ? 1'b0 : rdy_f(1'b1, cop_q, cnt_n, bc_q + 7'(ci_fire | co_fire));
        else                ci_rdy_q <= 1'b0;
    end

    always_ff @(posedge clk) begin
        if (!rst_n || clr || start) pop_q <= 1'b0;                        // start: cnt = 0 < 4d
        else if (act_q)             pop_q <= !done_i && !enc && (cnt_n >= 8'(d4));
        else                        pop_q <= 1'b0;
    end

    always_ff @(posedge clk) begin
        if (!rst_n || clr || start) begin
            w0_en_q <= 1'b0; w0_slot_q <= '0; w0_w_q <= '0; w0_data_q <= '0; err_q <= 1'b0; ddone_q <= 1'b0;
        end else begin
            w0_en_q   <= pop_d;
            w0_slot_q <= slot_q;
            w0_w_q    <= wc_q[5:0];
            w0_data_q <= pop_d ? dec_w : '0;
            err_q     <= err_i;
            ddone_q   <= !enc && pop_d && (wc_q == 7'd63);
        end
    end

`ifndef SYNTHESIS
    // C1 (so nhip, so word), C2 (cnt = 0 khi xong), C3 (he so ghi < q), C4 (err), tran BUF,
    // he so doc vao < q, quy tac on dinh ci_ready / co_valid, start khi dang chay, cop hop le
    logic ci_ready_d, co_valid_d, fire_d;
    always @(posedge clk) begin
        if (!rst_n || clr) begin
            ci_ready_d <= 1'b0; co_valid_d <= 1'b0; fire_d <= 1'b0;
        end else begin
            if (start && act_q) $fatal(1, "ASSERT codec: start khi dang chay");
            if (ci_rdy_q != rdy_f(act_q, cop_q, cnt_q, bc_q))
                $fatal(1, "ASSERT codec: ci_ready chot san lech cong thuc (D50)");
            if (pop_q != (act_q && !enc && (cnt_q >= 8'(d4))))
                $fatal(1, "ASSERT codec: pop_d chot san lech cong thuc (D53)");
            if (start && cop[2]) $fatal(1, "ASSERT codec: cop = %0d khong hop le", cop);
            if (act_q && cnt_q > (enc ? 8'(BUFW) : 8'(DECW))) $fatal(1, "ASSERT codec: tran BUF (cnt = %0d)", cnt_q);
            if (done_i && (pend_q || pend2_q || v_q)) $fatal(1, "ASSERT codec: xong khi con word tren duong");
            if (done_i && cnt_n != '0) $fatal(1, "ASSERT C2: cnt = %0d khi xong", cnt_n);
            if (done_i && (bc_q + 7'(ci_fire | co_fire) != nbeat || wc_q != (enc ? 7'd64 : 7'd63)))
                $fatal(1, "ASSERT C1: xong voi %0d nhip, %0d word", bc_q + 7'(ci_fire | co_fire), wc_q);
            if (w0_en) for (int l = 0; l < 4; l++)
                if (w0_data[12*l +: 12] >= 12'(Q)) $fatal(1, "ASSERT C3: he so ghi %0d >= q", w0_data[12*l +: 12]);
            if (pend_q && act_q && cop_q[1:0] != 2'd0) for (int l = 0; l < 4; l++)
                if (r0_data[12*l +: 12] >= 12'(Q)) $fatal(1, "ASSERT codec: he so doc %0d >= q", r0_data[12*l +: 12]);
            if (err && (cop_q != 4'd0 || !chk_q)) $fatal(1, "ASSERT C4: err ngoai DEC12/chk");
            if (ci_ready_d && !ci_ready && !fire_d && act_q) $fatal(1, "ASSERT codec: ci_ready ha khi chua truyen");
            if (co_valid_d && !co_valid && !fire_d && act_q) $fatal(1, "ASSERT codec: co_valid ha khi chua truyen");
            ci_ready_d <= ci_ready && !start; co_valid_d <= co_valid && !start; fire_d <= ci_fire | co_fire;
        end
    end
`endif
endmodule
