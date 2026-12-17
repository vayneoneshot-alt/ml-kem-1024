// mmul (spec NTT/ALU 3.2, D9): p = a*b mod q bang Barrett, a, b trong [0, q-1].
//   x = a*b            (24 bit)
//   t = (x*5039) >> 24 (12 bit, t <= 3326)
//   r = x - t*q        (0 <= r < 2q)
//   p = r >= q ? r - q : r     (mux, khong re nhanh, D23)
// LAT = so tang thanh ghi = do tre (chu ky):
//   0: to hop hoan toan
//   1: thanh ghi sau x
//   2: thanh ghi sau x va sau t
//   3: nhu 2, them thanh ghi DAU VAO (a, b) truoc phep nhan 12 x 12 (OPT2, D45): cat duong
//      "chon toan hang -> y -> nhan" cua bf_unit (syn/report.md muc 2.7)
//   4: nhu 3, them thanh ghi phan du r truoc phep tru co dieu kien (OPT4.6, D53): cat duong
//      "t*q, tru, so sanh -> madd/msub -> mux ghi" cua poly_alu
// Pipeline luon chay (khong co enable); rst_n va clr xoa moi thanh ghi.
module mk_mmul
    import mk_pkg::*;
#(
    parameter int unsigned LAT = L_MM
) (
    input  logic  clk,
    input  logic  rst_n,
    input  logic  clr,
    input  coef_t a,
    input  coef_t b,
    output coef_t p
);
    localparam int unsigned XW = 2 * COEF_W;            // 24

    localparam int unsigned LIN = (LAT >= 3) ? 1 : 0;  // co thanh ghi dau vao
    localparam int unsigned LC  = LAT - LIN;           // so tang trong loi (0..3)

    coef_t             ai, bi;                          // dau vao sau thanh ghi (neu co)
    logic [XW-1:0]     x0, x1, x2;
    logic [COEF_W-1:0] t1, t2;
    logic [XW+12:0]    xm;                              // x * 5039 < 2^37
    logic [XW-1:0]     tq;
    logic [COEF_W:0]   r, r3;

    // ---- thanh ghi dau vao (chi LAT = 3)
    if (LIN == 1) begin : g_in
        always_ff @(posedge clk) begin
            if (!rst_n || clr) begin
                ai <= '0;
                bi <= '0;
            end else begin
                ai <= a;
                bi <= b;
            end
        end
    end else begin : g_nin
        assign ai = a;
        assign bi = b;
    end

    // ---- tang 0: nhan
    assign x0 = XW'(ai) * XW'(bi);

    if (LC >= 1) begin : g_r1
        always_ff @(posedge clk) begin
            if (!rst_n || clr) x1 <= '0;
            else               x1 <= x0;
        end
    end else begin : g_n1
        assign x1 = x0;
    end

    // ---- tang 1: thuong xap xi
    assign xm = (XW+13)'(x1) * (XW+13)'(BARRETT_M);
    assign t1 = COEF_W'(xm >> BARRETT_S);

    if (LC >= 2) begin : g_r2
        always_ff @(posedge clk) begin
            if (!rst_n || clr) begin
                x2 <= '0;
                t2 <= '0;
            end else begin
                x2 <= x1;
                t2 <= t1;
            end
        end
    end else begin : g_n2
        assign x2 = x1;
        assign t2 = t1;
    end

    // ---- tang 2: phan du va tru co dieu kien
    assign tq = XW'(t2) * XW'(Q);
    assign r  = (COEF_W+1)'(x2 - tq);

    if (LC >= 3) begin : g_r3
        always_ff @(posedge clk) begin
            if (!rst_n || clr) r3 <= '0;
            else               r3 <= r;
        end
    end else begin : g_n3
        assign r3 = r;
    end

    assign p  = (r3 >= (COEF_W+1)'(Q)) ? coef_t'(r3 - (COEF_W+1)'(Q)) : coef_t'(r3);

`ifndef SYNTHESIS
    initial if (LAT > 4) $fatal(1, "mk_mmul: LAT = %0d, chi ho tro 0..4", LAT);
    always @(posedge clk)
        if (rst_n && !clr && (32'(a) >= Q || 32'(b) >= Q))
            $fatal(1, "ASSERT mmul: dau vao >= q (a=%0d b=%0d)", a, b);
`endif
endmodule
