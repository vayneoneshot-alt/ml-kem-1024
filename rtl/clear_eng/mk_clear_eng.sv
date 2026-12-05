// clear_eng (spec Ctrl/Mem/HostIF A.5): ghi 0 vao poly_mem va c_buf.
// start o chu ky T (cung chu ky ctrl phat xung clr). Chu ky T+1+a (a = 0..511):
// ghi 0 vao baddr a cua CA HAI bank poly_mem; voi a < 392 ghi 0 vao c_buf[a].
// done = 1 o chu ky T+512 (lan ghi cuoi); ctrl roi CLEAR o T+513 (513 chu ky).
module mk_clear_eng
    import mk_pkg::*;
(
    input  logic               clk,
    input  logic               rst_n,
    input  logic               start,
    output logic               busy,
    output logic               done,
    output logic               pm_zero_en,
    output baddr_t             pm_zero_addr,
    output logic               cb_zero_en,
    output logic [CBUF_AW-1:0] cb_zero_addr
);
    localparam baddr_t LAST = baddr_t'(CLEAR_LEN - 1);

    logic   busy_q;
    baddr_t addr_q;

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
    assign cb_zero_en   = busy_q && (32'(addr_q) < CBUF_DEPTH);
    assign cb_zero_addr = CBUF_AW'(addr_q);

`ifndef SYNTHESIS
    always @(posedge clk)
        if (rst_n && start && busy_q) $fatal(1, "ASSERT clear_eng: start khi dang xoa");
`endif
endmodule
