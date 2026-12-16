// sample_ntt (spec Sampler muc 3): SampleNTT (FIPS 203 Alg. 7), khong gioi han so vong (D28).
// Luong XOF 32 bit -> FIFO byte BB (BB_N = 12 byte) -> tach 3 byte/chu ky -> 2 ung vien d1, d2 < q
// -> FIFO he so CF (8 he so) -> gom 4 he so thanh word 48 bit cho poly_alu (so_*).
// Byte / he so cu nhat o bit thap. done = 1 cung chu ky truyen word 63; khi do xoa BB, CF,
// bo dem (bo byte thua), ve ranh. Thoi gian phu thuoc rho (cong khai, Spec_Top S6).
module mk_sample_ntt
    import mk_pkg::*;
(
    input  logic   clk,
    input  logic   rst_n,
    input  logic   clr,
    input  logic   start,
    output logic   done,
    // luong vao tu Keccak
    input  beat_t  in_data,
    input  logic   in_valid,
    output logic   in_ready,
    // luong he so toi poly_alu
    output word_t  so_data,
    output logic   so_valid,
    input  logic   so_ready
);
    localparam int BB_N = 12;    // dung luong FIFO byte; nhan 4 byte khi bcnt <= BB_N - 4 (D39)

    logic        act_q;
    logic [8*BB_N-1:0] bb_q;     // FIFO byte
    logic [3:0]  bcnt_q;         // 0..BB_N
    logic [95:0] cf_q;           // FIFO he so
    logic [3:0]  cfcnt_q;        // 0..8
    logic [8:0]  jcnt_q;         // he so da nhan, 0..256
    logic [5:0]  wcnt_q;         // word da xuat, 0..63

    // ------------------------------------------------------------ tach
    logic [11:0] d1, d2;
    logic        ext, acc1, acc2, full_j;
    assign full_j = jcnt_q[8];                                   // jcnt = 256
    assign d1   = {bb_q[11:8], bb_q[7:0]};                       // C0 + 256*(C1 mod 16)
    assign d2   = {bb_q[23:16], bb_q[15:12]};                    // C1/16 + 16*C2
    assign ext  = act_q && !full_j && (bcnt_q >= 4'd3) && (cfcnt_q <= 4'd6);
    assign acc1 = ext && (d1 < 12'(Q));
    assign acc2 = ext && (d2 < 12'(Q)) && (acc1 ? (jcnt_q != 9'd255) : 1'b1);

    // ------------------------------------------------------------ bat tay
    logic in_fire, so_fire;
    assign in_ready = act_q && !full_j && (bcnt_q <= 4'(BB_N - 4));
    assign in_fire  = in_valid && in_ready;
    assign so_valid = act_q && (cfcnt_q >= 4'd4);
    assign so_data  = cf_q[47:0];
    assign so_fire  = so_valid && so_ready;
    assign done     = so_fire && (wcnt_q == 6'd63);

    // ------------------------------------------------------------ trang thai ke tiep
    logic [8*BB_N-1:0] bb_n;
    logic [3:0]  bcnt_n;
    logic [95:0] cf_n;
    logic [3:0]  cfcnt_n;
    always_comb begin
        // BB: lay 3 byte cu nhat, roi them 4 byte moi sau phan con lai
        bb_n   = ext ? (bb_q >> 24) : bb_q;
        bcnt_n = ext ? bcnt_q - 4'd3 : bcnt_q;
        if (in_fire) begin
            bb_n   = bb_n | ((8*BB_N)'(in_data) << (8 * bcnt_n));
            bcnt_n = bcnt_n + 4'd4;
        end
        // CF: lay 4 he so cu nhat neu truyen, roi day 0..2 he so moi
        cf_n    = so_fire ? (cf_q >> 48) : cf_q;
        cfcnt_n = so_fire ? cfcnt_q - 4'd4 : cfcnt_q;
        if (acc1) begin
            cf_n[12 * cfcnt_n[2:0] +: 12] = d1;
            cfcnt_n = cfcnt_n + 4'd1;
        end
        if (acc2) begin
            cf_n[12 * cfcnt_n[2:0] +: 12] = d2;
            cfcnt_n = cfcnt_n + 4'd1;
        end
    end

    always_ff @(posedge clk) begin
        if (!rst_n || clr) begin
            act_q <= 1'b0; bb_q <= '0; bcnt_q <= '0; cf_q <= '0; cfcnt_q <= '0;
            jcnt_q <= '0; wcnt_q <= '0;
        end else if (start) begin
            act_q <= 1'b1; bb_q <= '0; bcnt_q <= '0; cf_q <= '0; cfcnt_q <= '0;
            jcnt_q <= '0; wcnt_q <= '0;
        end else if (act_q) begin
            if (done) begin
                act_q <= 1'b0; bb_q <= '0; bcnt_q <= '0; cf_q <= '0; cfcnt_q <= '0;
                jcnt_q <= '0; wcnt_q <= '0;
            end else begin
                bb_q <= bb_n; bcnt_q <= bcnt_n; cf_q <= cf_n; cfcnt_q <= cfcnt_n;
                jcnt_q <= jcnt_q + 9'(acc1) + 9'(acc2);
                if (so_fire) wcnt_q <= wcnt_q + 1'b1;
            end
        end
    end

`ifndef SYNTHESIS
    // SM2 (jcnt <= 256, 64 word), SM3 (he so < q), SM6 (in_ready on dinh; ha khi jcnt dat 256
    // la het nhan vao cho toi done - duoc phep), tran FIFO, start khi dang chay
    logic in_ready_d, in_fire_d;
    always @(posedge clk) begin
        if (!rst_n || clr) begin
            in_ready_d <= 1'b0; in_fire_d <= 1'b0;
        end else begin
            if (start && act_q) $fatal(1, "ASSERT sample_ntt: start khi dang chay");
            if (act_q && (bcnt_q > 4'(BB_N) || cfcnt_q > 4'd8 || jcnt_q > 9'd256))
                $fatal(1, "ASSERT SM2: tran bcnt=%0d cfcnt=%0d jcnt=%0d", bcnt_q, cfcnt_q, jcnt_q);
            if (so_valid && (cf_q[11:0] >= 12'(Q) || cf_q[23:12] >= 12'(Q)
                             || cf_q[35:24] >= 12'(Q) || cf_q[47:36] >= 12'(Q)))
                $fatal(1, "ASSERT SM3: he so >= q (%h)", so_data);
            if (done && jcnt_q != 9'd256)
                $fatal(1, "ASSERT SM2: done khi jcnt = %0d", jcnt_q);
            if (in_ready_d && !in_ready && !in_fire_d && act_q && !full_j)
                $fatal(1, "ASSERT SM6: in_ready ha khi chua truyen");
            in_ready_d <= in_ready && !start; in_fire_d <= in_fire;
        end
    end
`endif
endmodule
