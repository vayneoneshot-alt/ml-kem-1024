// RAM hanh vi 1R1W, doc dong bo tre 1 chu ky (D11, D12).
// - Doc va ghi cung dia chi cung chu ky: doc tra gia tri CU.
// - Khong reset (D19): ca mang lan thanh ghi doc rdata la mot phan cua RAM.
//   Muon dua rdata ve 0 thi doc mot dia chi da xoa (xem mk_poly_mem, mk_c_buf).
// - Xoa theo nhom (D55): zen = 1 ghi 0 vao ZR hang lien tiep cua nhom zgrp (hang ZR*zgrp ..
//   ZR*zgrp + ZR - 1) trong mot chu ky; khi zen = 1 cong ghi thuong (we) bi bo qua.
//   Du lieu ghi dung chung cho moi hang (zen ? 0 : wdata), moi hang chi them dieu kien cho phep.
//   Mang khai bao packed de Yosys tong hop thanh flip-flop truc tiep (moi hang mot enable).
module mk_ram_1r1w #(
    parameter int unsigned DW    = 48,
    parameter int unsigned DEPTH = 512,
    parameter int unsigned AW    = $clog2(DEPTH),
    parameter int unsigned ZR    = 32,                                   // hang / nhom xoa
    parameter int unsigned NZG   = (DEPTH + ZR - 1) / ZR,                // so nhom
    parameter int unsigned ZW    = (NZG > 1) ? $clog2(NZG) : 1
) (
    input  logic          clk,
    input  logic          we,
    input  logic [AW-1:0] waddr,
    input  logic [DW-1:0] wdata,
    input  logic          zen,
    input  logic [ZW-1:0] zgrp,
    input  logic          re,
    input  logic [AW-1:0] raddr,
    output logic [DW-1:0] rdata
);
    logic [DEPTH-1:0][DW-1:0] mem;
    logic [DW-1:0]            wd;
    assign wd = zen ? '0 : wdata;

    always_ff @(posedge clk) begin
        for (int i = 0; i < int'(DEPTH); i++)
            if (zen ? (ZW'(i / int'(ZR)) == zgrp) : (we && waddr == AW'(i))) mem[i] <= wd;
        if (re) rdata <= mem[raddr];
    end

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (we && 32'(waddr) >= DEPTH) $fatal(1, "ASSERT RAM: ghi ngoai dia chi %0d", waddr);
        if (re && 32'(raddr) >= DEPTH) $fatal(1, "ASSERT RAM: doc ngoai dia chi %0d", raddr);
        if (zen && 32'(zgrp) >= NZG) $fatal(1, "ASSERT RAM: xoa ngoai nhom %0d", zgrp);
    end
`endif
endmodule
