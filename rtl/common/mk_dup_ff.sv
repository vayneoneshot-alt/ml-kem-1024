// Flip-flop co enable, giu rieng mot cell sau tong hop (D50).
// Dung de nhan ban thanh ghi chon co fanout lon: Yosys (opt_merge) gop cac flip-flop giong het
// nhau trong cung module, nen moi ban sao nam trong mot instance keep_hierarchy rieng.
// Ly do: ABC trong flow nay dem fanout bang chuoi BUF_X1 noi tiep, khong dung cay
// (syn/report.md muc 2.12).
(* keep_hierarchy *)
module mk_dup_ff (
    input  logic clk,
    input  logic rst_n,
    input  logic en,
    input  logic d,
    output logic q
);
    always_ff @(posedge clk) begin
        if (!rst_n)  q <= 1'b0;
        else if (en) q <= d;
    end
endmodule
