// bf_unit (spec NTT/ALU 3.3, A6): mot lan butterfly, do tre LAT = L_MM chu ky.
//   gs = 0, CT (NTT):   t = mmul(z, b);           a_o = madd(a, t);  b_o = msub(a, t)
//   gs = 1, GS (INTT):  a_o = madd(a, b);          b_o = mmul(z, msub(b, a))
// Hai che do khac khong can phan cung rieng:
//   SCALE = GS voi a = 0, z = 3303:  b_o = mmul(3303, b)
//   nhan rieng (BaseMul, P2.4) = CT voi a = 0:  a_o = mmul(z, b)
// Chi tre mot gia tri 12 bit theo bo nhan: a (CT) hoac madd(a, b) (GS).
module mk_bf_unit
    import mk_pkg::*;
#(
    parameter int unsigned LAT = L_MM
) (
    input  logic  clk,
    input  logic  rst_n,
    input  logic  clr,
    input  logic  gs,
    input  coef_t a,
    input  coef_t b,
    input  coef_t z,
    output coef_t a_o,
    output coef_t b_o
);
    coef_t            y, t;
    logic [COEF_W:0]  v_in, v_out;   // {gs, a hoac madd(a, b)}
    logic             gs_d;
    coef_t            v_d;

    assign y    = gs ? msub(b, a) : b;
    assign v_in = {gs, gs ? madd(a, b) : a};

    mk_mmul #(.LAT(LAT)) u_mmul (
        .clk  (clk),
        .rst_n(rst_n),
        .clr  (clr),
        .a    (z),
        .b    (y),
        .p    (t)
    );

    if (LAT == 0) begin : g_d0
        assign v_out = v_in;
    end else begin : g_d
        logic [COEF_W:0] dq [LAT];
        always_ff @(posedge clk) begin
            if (!rst_n || clr) begin
                for (int i = 0; i < int'(LAT); i++) dq[i] <= '0;
            end else begin
                dq[0] <= v_in;
                for (int i = 1; i < int'(LAT); i++) dq[i] <= dq[i-1];
            end
        end
        assign v_out = dq[LAT-1];
    end

    assign gs_d = v_out[COEF_W];
    assign v_d  = v_out[COEF_W-1:0];
    assign a_o  = gs_d ? v_d : madd(v_d, t);
    assign b_o  = gs_d ? t   : msub(v_d, t);
endmodule
