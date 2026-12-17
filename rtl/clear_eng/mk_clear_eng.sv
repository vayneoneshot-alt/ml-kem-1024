// clear_eng (spec Ctrl/Mem/HostIF A.5): ghi 0 vao poly_mem va c_buf.
// start o chu ky T (cung chu ky ctrl phat xung clr). Chu ky T+1+g (g = 0..CLEAR_LEN-1 = 0..15):
// ghi 0 vao nhom g (32 hang, D55) cua CA HAI bank poly_mem; voi g < 13 ghi 0 vao nhom g cua c_buf.
// done = 1 o chu ky T+16 (lan ghi cuoi); ctrl roi CLEAR o T+17 (17 chu ky; truoc D55: 513).
module mk_clear_eng
    import mk_pkg::*;
(
    input  logic               clk,
    input  logic               rst_n,
    input  logic               start,
    output logic               busy,
    output logic               done,
    output logic               pm_zero_en,
    output clrg_t              pm_zero_addr,
    output logic               cb_zero_en,
    output clrg_t              cb_zero_addr
);
    localparam clrg_t LAST = clrg_t'(CLEAR_LEN - 1);

    logic   busy_q;
    clrg_t  addr_q;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            busy_q <= 1'b0;
            addr_q <= '0;
        end else if (start) begin
            busy_q <= 1'b1;
            addr_q <= '0;
        end else if (busy_q) begin
            busy_q <= (addr_q != LAST);
            addr_q <= addr_q + 1'b1;
        end
    end

    assign busy         = busy_q;
    assign done         = busy_q && (addr_q == LAST);
    assign pm_zero_en   = busy_q;
    assign pm_zero_addr = addr_q;
    assign cb_zero_en   = busy_q && (32'(addr_q) < CBUF_GRPS);
    assign cb_zero_addr = addr_q;

`ifndef SYNTHESIS
    initial if (CLEAR_LEN * CLEAR_ROWS != BANK_DEPTH || CBUF_GRPS > CLEAR_LEN || CLEAR_LEN > (1 << CLRG_W))
        $fatal(1, "clear_eng: tham so xoa nhom khong khop (D55)");
    always @(posedge clk)
        if (rst_n && start && busy_q) $fatal(1, "ASSERT clear_eng: start khi dang xoa");
`endif
endmodule
