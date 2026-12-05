// sample_cbd2 (spec Sampler muc 2): SamplePolyCBD voi eta = 2 (FIPS 203 Alg. 8).
// Nhan dung 32 word PRF (128 B), ghi 64 word he so vao slot qua cong logic W0.
// Word vao iw cho 8 he so: he so t dung nibble in_data[4t+3:4t];
// word bo nho 2iw (nibble 0..3), 2iw+1 (nibble 4..7).
// Thoi gian (Keccak khong chan): start o chu ky S; nhan word 0 o S+1;
// ghi word k o S+2+k; done = 1 cung chu ky ghi word 63 (S+65). Khong phu thuoc du lieu (D23).
module mk_sample_cbd2
    import mk_pkg::*;
(
    input  logic   clk,
    input  logic   rst_n,
    input  logic   clr,
    input  logic   start,
    input  slot_t  slot,
    output logic   done,
    // luong vao tu Keccak
    input  beat_t  in_data,
    input  logic   in_valid,
    output logic   in_ready,
    // ghi poly_mem (cong W0)
    output logic   w0_en,
    output slot_t  w0_slot,
    output widx_t  w0_w,
    output word_t  w0_data
);
    logic        act_q;          // dang chay lenh
    slot_t       slot_q;
    logic [31:0] hold_q;         // word vao dang ghi
    logic        hv_q;           // hold_q hop le
    logic        half_q;         // 0: ghi nibble 0..3, 1: nibble 4..7
    logic [4:0]  iw_q;           // chi so word cua hold_q
    logic [5:0]  rcnt_q;         // so word da nhan (0..32)

    // he so CBD tu mot nibble: (n0 + n1) - (n2 + n3) mod q
    function automatic coef_t cbd(input logic [3:0] n);
        logic [1:0] a, b;
        a = 2'(n[0]) + 2'(n[1]);
        b = 2'(n[2]) + 2'(n[3]);
        if (a >= b) return coef_t'(2'(a - b));
        else        return coef_t'(Q) - coef_t'(2'(b - a));
    endfunction

    logic [15:0] nib16;
    logic        in_fire, wr, last;

    assign in_ready = act_q && (rcnt_q != 6'd32) && (!hv_q || half_q);
    assign in_fire  = in_valid && in_ready;
    assign wr       = act_q && hv_q;
    assign last     = wr && half_q && (iw_q == 5'd31);
    assign done     = last;
    assign nib16    = half_q ? hold_q[31:16] : hold_q[15:0];

    assign w0_en    = wr;
    assign w0_slot  = slot_q;
    assign w0_w     = {iw_q, half_q};
    assign w0_data  = {cbd(nib16[15:12]), cbd(nib16[11:8]), cbd(nib16[7:4]), cbd(nib16[3:0])};

    always_ff @(posedge clk) begin
        if (!rst_n || clr) begin
            act_q <= 1'b0; slot_q <= '0; hold_q <= '0; hv_q <= 1'b0; half_q <= 1'b0;
            iw_q <= '0; rcnt_q <= '0;
        end else if (start) begin
            act_q <= 1'b1; slot_q <= slot; hold_q <= '0; hv_q <= 1'b0; half_q <= 1'b0;
            iw_q <= '0; rcnt_q <= '0;
        end else if (act_q) begin
            if (last) begin
                act_q <= 1'b0; hold_q <= '0; hv_q <= 1'b0; half_q <= 1'b0; iw_q <= '0; rcnt_q <= '0;
            end else begin
                if (wr) half_q <= ~half_q;
                if (wr && half_q) hv_q <= 1'b0;
                if (in_fire) begin
                    hold_q <= in_data; hv_q <= 1'b1; half_q <= 1'b0;
                    iw_q <= rcnt_q[4:0]; rcnt_q <= rcnt_q + 1'b1;
                end
            end
        end
    end

`ifndef SYNTHESIS
    // SM1 (dem word vao/ra), SM6 (in_ready on dinh), start khi dang chay
    int n_wr;
    logic in_ready_d, in_fire_d;
    always @(posedge clk) begin
        if (!rst_n || clr) begin
            n_wr <= 0; in_ready_d <= 1'b0; in_fire_d <= 1'b0;
        end else begin
            if (start && act_q) $fatal(1, "ASSERT sample_cbd2: start khi dang chay");
            if (start) n_wr <= 0;
            else if (wr) n_wr <= n_wr + 1;
            if (last && n_wr != 63) $fatal(1, "ASSERT SM1: done sau %0d word ghi", n_wr + 1);
            if (in_ready_d && !in_ready && !in_fire_d && act_q)
                $fatal(1, "ASSERT SM6: in_ready ha khi chua truyen");
            in_ready_d <= in_ready && !start; in_fire_d <= in_fire;
        end
    end
`endif
endmodule
