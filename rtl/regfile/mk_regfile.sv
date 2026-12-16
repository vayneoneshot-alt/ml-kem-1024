// regfile (spec Ctrl/Mem/HostIF B.1): 8 thanh ghi x 32 B = 64 word x 32 bit flip-flop.
// Dia chi {reg[2:0], idx[2:0]}; word idx chua byte 4idx..4idx+3 (little-endian).
// 1 cong ghi (dich REG cua byte mover), 2 cong doc to hop:
//   A: nguon REG / K (KOUT) / h (HCMP);  B: K-bar (KOUT).
// Cong doc rong S (D44): ca thanh ghi s_reg 256 bit, word 0 o bit thap (seed cua lenh SEED).
// rst_n va clr dua ve 0.
module mk_regfile
    import mk_pkg::*;
(
    input  logic        clk,
    input  logic        rst_n,
    input  logic        clr,
    input  logic        we,
    input  logic [5:0]  waddr,
    input  beat_t       wdata,
    input  logic [5:0]  ra_addr,
    output beat_t       ra_data,
    input  logic [5:0]  rb_addr,
    output beat_t       rb_data,
    input  logic [2:0]  s_reg,
    output logic [255:0] s_data
);
    beat_t r_q [64];

    always_ff @(posedge clk) begin
        if (!rst_n || clr) begin
            for (int i = 0; i < 64; i++) r_q[i] <= '0;
        end else if (we) begin
            r_q[waddr] <= wdata;
        end
    end

    assign ra_data = r_q[ra_addr];
    assign rb_data = r_q[rb_addr];
    always_comb
        for (int i = 0; i < 8; i++) s_data[32*i +: 32] = r_q[{s_reg, 3'(i)}];
endmodule
