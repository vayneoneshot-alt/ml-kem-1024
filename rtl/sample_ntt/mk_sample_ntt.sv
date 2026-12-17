// sample_ntt (spec Sampler muc 3): SampleNTT (FIPS 203 Alg. 7), khong gioi han so vong (D28).
// Luong XOF 32/64 bit (D42: lay 2 word khi in_two_ok) -> FIFO byte BB (BB_N = 20 byte, D51)
// -> tach NG = 3 nhom 3 byte/chu ky (D40, D51)
// -> 6 ung vien < q -> FIFO he so CF (CF_N = 16, D51) -> gom 4 he so thanh word 48 bit cho poly_alu.
// Byte / he so cu nhat o bit thap. Ung vien nhan theo dung thu tu, dung o he so thu 256.
// done = 1 cung chu ky truyen word 63; khi do xoa BB, CF, bo dem (bo byte thua), ve ranh.
// Thoi gian phu thuoc rho (cong khai, Spec_Top S6).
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
    input  beat_t  in_hi,        // word thu hai (hop le khi in_two_ok)
    input  logic   in_two_ok,
    output logic   in_two,       // lay ca 2 word trong lan truyen nay
    // luong he so toi poly_alu
    output word_t  so_data,
    output logic   so_valid,
    input  logic   so_ready
);
    localparam int BB_N = 20;    // dung luong FIFO byte; nhan khi bcnt <= BB_N - 8 (D39, D42, D51)
    localparam int NG   = 3;     // so nhom 3 byte tach moi chu ky (D40, D51)
    localparam int CF_N = 16;    // dung luong FIFO he so (D40, D51)

    logic        act_q;
    logic [8*BB_N-1:0]  bb_q;    // FIFO byte
    logic [4:0]  bcnt_q;         // 0..BB_N
    logic [12*CF_N-1:0] cf_q;    // FIFO he so
    logic [4:0]  cfcnt_q;        // 0..CF_N
    logic [8:0]  jcnt_q;         // he so da nhan, 0..256
    logic [5:0]  wcnt_q;         // word da xuat, 0..63

    // ------------------------------------------------------------ tach
    // nhom g dung byte 3g..3g+2: d(2g) = C0 + 256*(C1 mod 16), d(2g+1) = C1/16 + 16*C2
    logic [11:0] cand [2*NG];
    logic [2*NG-1:0] okq;        // ung vien < q
    logic [2*NG-1:0] acc;
    logic [2:0]  pre [2*NG];     // so ung vien nhan dung truoc i (D51: tinh song song, khong chuoi)
    logic [1:0]  ng;             // so nhom tach chu ky nay, 0..NG
    logic [2:0]  nacc;           // so he so nhan, 0..2*NG
    logic [8:0]  room;           // 256 - jcnt
    logic [12*2*NG-1:0] comp;    // he so nhan, don ve dau theo thu tu; phan du = 0
    logic        full_j;
    assign full_j = jcnt_q[8];                                   // jcnt = 256
    assign room   = 9'd256 - jcnt_q;

    always_comb begin
        for (int g = 0; g < NG; g++) begin
            cand[2*g]   = {bb_q[24*g + 11 -: 4], bb_q[24*g + 7 -: 8]};
            cand[2*g+1] = {bb_q[24*g + 23 -: 8], bb_q[24*g + 15 -: 4]};
        end
        ng = '0;
        for (int k = 1; k <= NG; k++)
            if (act_q && !full_j && (bcnt_q >= 5'(3 * k))
                && ({1'b0, cfcnt_q} + 6'(2 * k) <= 6'(CF_N)))
                ng = 2'(k);
        for (int i = 0; i < 2 * NG; i++)
            okq[i] = (i < 2 * int'(ng)) && (cand[i] < 12'(Q));
        // pre[i] = so okq truoc i; nhan neu pre[i] < room (dung o he so 256)
        for (int i = 0; i < 2 * NG; i++) begin
            pre[i] = '0;
            for (int j = 0; j < i; j++) pre[i] = pre[i] + 3'(okq[j]);
            acc[i] = okq[i] && ({6'd0, pre[i]} < room);
        end
        nacc = '0;
        for (int i = 0; i < 2 * NG; i++) nacc = nacc + 3'(acc[i]);
        // don: vi tri j lay ung vien i co acc[i] va pre[i] == j
        comp = '0;
        for (int j = 0; j < 2 * NG; j++)
            for (int i = j; i < 2 * NG; i++)
                if (acc[i] && pre[i] == 3'(j)) comp[12*j +: 12] = cand[i];
    end

    // ------------------------------------------------------------ bat tay
    logic in_fire, so_fire;
    assign in_ready = act_q && !full_j && (bcnt_q <= 5'(BB_N - 8));
    assign in_fire  = in_valid && in_ready;
    assign in_two   = in_ready && in_two_ok;
    assign so_valid = act_q && (cfcnt_q >= 5'd4);
    assign so_data  = cf_q[47:0];
    assign so_fire  = so_valid && so_ready;
    assign done     = so_fire && (wcnt_q == 6'd63);

    // ------------------------------------------------------------ trang thai ke tiep
    logic [8*BB_N-1:0]  bb_n;
    logic [4:0]  bcnt_n;
    logic [12*CF_N-1:0] cf_n;
    logic [4:0]  cfcnt_n;
    always_comb begin
        // BB: lay 3*ng byte cu nhat, roi them 4 byte moi sau phan con lai
        bb_n   = bb_q >> (24 * ng);
        bcnt_n = bcnt_q - 5'(3 * ng);
        if (in_fire) begin
            bb_n   = bb_n | ((8*BB_N)'({in_two ? in_hi : 32'd0, in_data}) << (8 * bcnt_n));
            bcnt_n = bcnt_n + (in_two ? 5'd8 : 5'd4);
        end
        // CF: lay 4 he so cu nhat neu truyen, roi ghep cac he so nhan (da don) sau phan con lai.
        // Phan tren cfcnt cua CF luon = 0 nen ghep bang OR; tinh san ca hai vi tri, chon theo so_fire.
        cf_n    = so_fire ? ((cf_q >> 48) | ((12*CF_N)'(comp) << (12 * (cfcnt_q - 5'd4))))
                          : (cf_q | ((12*CF_N)'(comp) << (12 * cfcnt_q)));
        cfcnt_n = (so_fire ? cfcnt_q - 5'd4 : cfcnt_q) + 5'(nacc);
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
                jcnt_q <= jcnt_q + 9'(nacc);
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
            if (act_q && (bcnt_q > 5'(BB_N) || cfcnt_q > 5'(CF_N) || jcnt_q > 9'd256))
                $fatal(1, "ASSERT SM2: tran bcnt=%0d cfcnt=%0d jcnt=%0d", bcnt_q, cfcnt_q, jcnt_q);
            if (so_valid && (cf_q[11:0] >= 12'(Q) || cf_q[23:12] >= 12'(Q)
                             || cf_q[35:24] >= 12'(Q) || cf_q[47:36] >= 12'(Q)))
                $fatal(1, "ASSERT SM3: he so >= q (%h)", so_data);
            if (act_q && ((cf_q >> (12 * cfcnt_q)) != '0))
                $fatal(1, "ASSERT sample_ntt: CF khac 0 phia tren cfcnt = %0d", cfcnt_q);
            if (done && jcnt_q != 9'd256)
                $fatal(1, "ASSERT SM2: done khi jcnt = %0d", jcnt_q);
            if (in_ready_d && !in_ready && !in_fire_d && act_q && !full_j)
                $fatal(1, "ASSERT SM6: in_ready ha khi chua truyen");
            in_ready_d <= in_ready && !start; in_fire_d <= in_fire;
        end
    end
`endif
endmodule
