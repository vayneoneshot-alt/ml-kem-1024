// RAM hanh vi 1R1W, doc dong bo tre 1 chu ky (D11, D12).
// - Doc va ghi cung dia chi cung chu ky: doc tra gia tri CU.
// - Khong reset (D19): ca mang lan thanh ghi doc rdata la mot phan cua RAM.
//   Muon dua rdata ve 0 thi doc mot dia chi da xoa (xem mk_poly_mem, mk_c_buf).
module mk_ram_1r1w #(
    parameter int unsigned DW    = 48,
    parameter int unsigned DEPTH = 512,
    parameter int unsigned AW    = $clog2(DEPTH)
) (
    input  logic          clk,
    input  logic          we,
    input  logic [AW-1:0] waddr,
    input  logic [DW-1:0] wdata,
    input  logic          re,
    input  logic [AW-1:0] raddr,
    output logic [DW-1:0] rdata
);
    logic [DW-1:0] mem [DEPTH];

    always_ff @(posedge clk) begin
        if (we) mem[waddr] <= wdata;
        if (re) rdata <= mem[raddr];
    end

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (we && 32'(waddr) >= DEPTH) $fatal(1, "ASSERT RAM: ghi ngoai dia chi %0d", waddr);
        if (re && 32'(raddr) >= DEPTH) $fatal(1, "ASSERT RAM: doc ngoai dia chi %0d", raddr);
    end
`endif
endmodule
