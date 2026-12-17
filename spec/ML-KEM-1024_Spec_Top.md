# ML-KEM-1024 Core — Spec kiến trúc tổng thể

| Mục | Nội dung |
| :--- | :--- |
| Phiên bản | v0.11 (bản nháp) |
| Ngày | 2026-12-05 |
| Trạng thái | Nháp — chờ duyệt |
| Cơ sở | `ML-KEM-1024_Design_Decisions.md` (D1–D38), FIPS 203 (`01_NIST_FIPS203.pdf`) |
| Tài liệu con | 5 spec vi kiến trúc (mục 12); phiên bản ghi ở đầu mỗi file |

> **Quy ước:** "PHẢI" = yêu cầu bắt buộc; "NÊN" = khuyến nghị. Mã `Dxx` tham chiếu file decisions; `Alg. n` tham chiếu FIPS 203.  
> Phần đánh dấu **[TBD → spec khối X]** được xác định trong spec vi kiến trúc của khối đó.

---

## 1. Giới thiệu

### 1.1. Mục đích
Tài liệu mô tả kiến trúc tổng thể của một core phần cứng thực hiện **ML-KEM-1024** theo FIPS 203: chức năng, giao diện ngoài, sơ đồ khối, luồng hoạt động của từng phép toán, yêu cầu bảo mật và chiến lược kiểm chứng. Đây là tài liệu gốc cho các spec vi kiến trúc của từng khối.

### 1.2. Phạm vi
| Trong phạm vi | Ngoài phạm vi (giai đoạn này) |
| :--- | :--- |
| KeyGen, Encaps, Decaps của ML-KEM-1024, đúng bit-by-bit với FIPS 203 | ML-KEM-512, ML-KEM-768 (D4) |
| Kiểm tra đầu vào theo FIPS 203 Mục 7.2, 7.3 (D15) | Bộ sinh số ngẫu nhiên (RBG) bên trong core (D14) |
| Xóa trạng thái trung gian (D22), hằng thời gian cho dữ liệu bí mật (D23) | Chống kênh kề (masking, shuffling), phát hiện lỗi |
| Mô phỏng (Verilator, Icarus) và tổng hợp logic với Yosys, Nangate45 (D5) | Bus SoC (AHB-Lite/AXI-Lite), mục tiêu FPGA/ASIC cụ thể, mục tiêu tần số (D25) |

### 1.3. Thuật ngữ và ký hiệu
| Thuật ngữ | Nghĩa |
| :--- | :--- |
| Nhịp (beat) | Một lần truyền 32 bit trên luồng khi `valid && ready` ở cạnh lên clock |
| Slot | Vùng bộ nhớ chứa một đa thức (256 hệ số = 64 word 48 bit) |
| Word | 48 bit = 4 hệ số 12 bit |
| Op | Một phép toán: KeyGen, Encaps hoặc Decaps |
| `B^n` | Mảng `n` byte |
| `‖` | Nối mảng byte |
| Chu kỳ `T` | Chu kỳ clock mà ở cạnh lên cuối chu kỳ đó core nhận `start` |

### 1.4. Tham số ML-KEM-1024 (cố định, D4)
| Tham số | Giá trị | | Kích thước | Byte | Nhịp 32 bit |
| :--- | :---: | :--- | :--- | :---: | :---: |
| $n$ | 256 | | `ek` | 1568 | 392 |
| $q$ | 3329 | | `dk` | 3168 | 792 |
| $k$ | 4 | | `c` | 1568 | 392 |
| $\eta_1, \eta_2$ | 2, 2 | | `K` | 32 | 8 |
| $d_u, d_v$ | 11, 5 | | `d`, `z`, `m` | 32 mỗi trường | 8 mỗi trường |

Mọi ranh giới trường trong luồng (mục 3.5) đều là bội của 4 byte, nên mỗi nhịp chỉ thuộc về đúng một trường.

---

## 2. Tổng quan chức năng

Core là một accelerator **full hardware** (D2): tự thực hiện toàn bộ thuật toán, kể cả phép băm, sampling, NTT, nén/đóng gói, kiểm tra đầu vào và biến đổi FO. Host chỉ chọn phép toán, đẩy dữ liệu vào và nhận dữ liệu ra.

| Op | Hàm FIPS 203 tương ứng | Vào | Ra |
| :--- | :--- | :--- | :--- |
| KeyGen | `ML-KEM.KeyGen_internal(d, z)` (Alg. 16, 13) | `d ‖ z` | `ek ‖ dk` |
| Encaps | Kiểm tra `ek` (Mục 7.2) + `ML-KEM.Encaps_internal(ek, m)` (Alg. 17, 14) | `ek ‖ m` | `c ‖ K` |
| Decaps | Kiểm tra `dk` (Mục 7.3) + `ML-KEM.Decaps_internal(dk, c)` (Alg. 18, 15, 14) | `dk ‖ c` | `K` |

**Lưu ý tuân thủ (D14):** core thực hiện các hàm `*_internal`, nhận `d`, `z`, `m` từ host. Theo FIPS 203 (Mục 3.3, 6), các giao diện này chỉ dành cho kiểm thử; khi dùng thật, `d`, `z`, `m` **PHẢI** lấy từ RBG được phê duyệt bên ngoài core, và hệ thống bao quanh chịu trách nhiệm việc này.

Kiểm tra độ dài của FIPS 203 (`ek`, `dk`, `c`) được bảo đảm bởi giao thức luồng: core luôn đọc đúng số byte quy định cho mỗi op.

---

## 3. Giao diện ngoài

### 3.1. Danh sách cổng
| Cổng | Hướng | Độ rộng | Mô tả |
| :--- | :---: | :---: | :--- |
| `clk` | in | 1 | Clock duy nhất của core (D19) |
| `rst_n` | in | 1 | Reset đồng bộ, mức thấp (D19) |
| `start` | in | 1 | Yêu cầu bắt đầu op; chỉ được nhận khi `busy = 0` |
| `op` | in | 3 | Mã phép toán, chốt ở chu kỳ nhận `start` (D27) |
| `busy` | out | 1 | `1` khi đang thực hiện op |
| `done` | out | 1 | Xung 1 chu kỳ khi op kết thúc |
| `status` | out | 3 | Kết quả op; cập nhật ở chu kỳ `done`, giữ đến chu kỳ `done` của op sau (D27, D29) |
| `in_data` | in | 32 | Dữ liệu luồng vào |
| `in_valid` | in | 1 | Host có dữ liệu hợp lệ trên `in_data` |
| `in_ready` | out | 1 | Core sẵn sàng nhận nhịp |
| `out_data` | out | 32 | Dữ liệu luồng ra |
| `out_valid` | out | 1 | Core có dữ liệu hợp lệ trên `out_data` |
| `out_ready` | in | 1 | Host sẵn sàng nhận nhịp |

### 3.2. Mã `op` và `status` (D27)
| `op` | Phép toán | | `status` | Ý nghĩa |
| :---: | :--- | :--- | :---: | :--- |
| `3'd0` | KeyGen | | `3'd0` | OK |
| `3'd1` | Encaps | | `3'd1` | `ek` không hợp lệ (modulus check) |
| `3'd2` | Decaps | | `3'd2` | `dk` không hợp lệ (hash check) |
| `3'd3`–`3'd7` | Không hợp lệ | | `3'd3` | `op` không hợp lệ |
| | | | `3'd4`–`3'd7` | Dành riêng |

- `status` **PHẢI** là `0` cho mọi Decaps có `dk` hợp lệ, **dù `c` được chấp nhận hay bị từ chối ngầm**. Không có tín hiệu nào khác để lộ kết quả so sánh `c`/`c'`.

### 3.3. Giao thức điều khiển (D29, D30)
1. Khi rảnh: `busy = 0`, `in_ready = 0`, `out_valid = 0`.
2. Host đặt `op` và kéo `start = 1`. Nếu `busy = 0` ở cạnh lên clock cuối chu kỳ `T`, core nhận lệnh và chốt `op`. `start` khi `busy = 1` **bị bỏ qua**.
3. Từ chu kỳ `T+1`, `busy = 1` cho đến hết chu kỳ `done`.
4. Core đọc **đúng** số nhịp vào quy định cho op (mục 3.5), ghi **đúng** số nhịp ra quy định (hoặc 0 nhịp nếu lỗi).
5. Khi op kết thúc (kể cả do lỗi), core xóa trạng thái trung gian (D22), rồi phát `done = 1` trong **đúng 1 chu kỳ**. `status` nhận giá trị mới ngay ở chu kỳ `done`. `busy` về `0` ở chu kỳ sau `done`.
6. `status` **giữ giá trị của op trước** suốt thời gian `busy = 1` của op sau, và chỉ đổi ở chu kỳ `done` của op sau. Host đọc `status` khi thấy `done = 1` hoặc bất kỳ lúc nào sau đó cho tới `done` kế tiếp.
7. Không có abort. Muốn dừng giữa chừng chỉ có `rst_n` (D30). Sau lỗi, core nhận `start` mới ngay, không cần reset. Sau `rst_n`, core tự xóa hai RAM và chỉ nhận `start` khi `busy` đã về `0` (mục 3.6).

**Op không hợp lệ:** core không đọc luồng vào, không ghi luồng ra, không chạy chương trình xóa (chưa nạp dữ liệu nào). Thời gian cố định: `busy = 1` từ chu kỳ `T+1`, `done = 1` và `status = 3` ở chu kỳ `T+2`, `busy = 0` từ chu kỳ `T+3`.

```text
chu kỳ       T     T+1    T+2   ...    D     D+1
start     __/‾‾‾‾‾\_____________________________
op        ==< op >==========================  (chốt ở cạnh lên cuối chu kỳ T)
busy      ________/‾‾‾‾‾‾‾‾‾‾ ... ‾‾‾‾‾‾‾‾‾\____
done      ______________________ ... /‾‾‾‾‾\____
status    ===( giá trị của op trước ) ==< mới >====>  (giữ đến done kế tiếp)
```

### 3.4. Giao thức luồng (D1, D29)
- Một nhịp được truyền khi `valid = 1` và `ready = 1` tại cạnh lên `clk`.
- **Luồng vào:** host có thể hạ `in_valid` bất kỳ lúc nào (ngắt quãng). Core **PHẢI** được phép hạ `in_ready` để tạm dừng nhận (bắt buộc, xem mục 6). Host **KHÔNG ĐƯỢC** giả định `in_ready` lên ở chu kỳ cố định nào.
- **Luồng ra:** khi `out_valid = 1` và `out_ready = 0`, core **PHẢI** giữ nguyên `out_data` cho tới khi nhịp được nhận. Core không được hạ `out_valid` trước khi nhịp được nhận.
- Ngoài khoảng thời gian một op đang cần dữ liệu vào, `in_ready = 0`; ngoài khoảng thời gian một op đang xuất, `out_valid = 0`.
- **Thứ tự byte trong nhịp:** byte thứ `4i + j` của luồng nằm ở `data[8j+7 : 8j]` của nhịp thứ `i` (little-endian trong nhịp).
- **Thứ tự byte trong trường:** đúng thứ tự phần tử của mảng byte trong FIPS 203 (`B[0]` đi trước). Các trường nối tiếp nhau theo thứ tự ở mục 3.5, không có đệm.

### 3.5. Định dạng luồng của từng op (D16)
| Op | Luồng vào | Byte | Nhịp | Luồng ra | Byte | Nhịp |
| :--- | :--- | :---: | :---: | :--- | :---: | :---: |
| KeyGen | `d ‖ z` | 64 | 16 | `ek ‖ dk` | 4736 | 1184 |
| Encaps | `ek ‖ m` | 1600 | 400 | `c ‖ K` | 1600 | 400 |
| Decaps | `dk ‖ c` | 4736 | 1184 | `K` | 32 | 8 |

**Bố cục chi tiết:**

| Trường | Khoảng byte trong trường | Nội dung |
| :--- | :--- | :--- |
| `ek` | `[0 : 1536]` | `ByteEncode_12(t̂)` (4 đa thức × 384 B) |
| | `[1536 : 1568]` | `ρ` |
| `dk` | `[0 : 1536]` | `dk_PKE = ByteEncode_12(ŝ)` |
| | `[1536 : 3104]` | `ek` |
| | `[3104 : 3136]` | `h = H(ek)` |
| | `[3136 : 3168]` | `z` |
| `c` | `[0 : 1408]` | `c1 = ByteEncode_11(Compress_11(u))` (4 đa thức × 352 B) |
| | `[1408 : 1568]` | `c2 = ByteEncode_5(Compress_5(v))` |

**Khi kiểm tra đầu vào thất bại (D17):** core vẫn đọc hết số nhịp vào quy định (phần dư bị bỏ), không xuất nhịp ra nào, rồi phát `done` với `status` lỗi.

| Trường hợp | Nhịp vào được đọc | Nhịp ra |
| :--- | :---: | :---: |
| Encaps, `ek` sai modulus | 400 (cả `m`) | 0 |
| Decaps, `dk` sai hash | 1184 (cả `c`) | 0 |

### 3.6. Trạng thái sau reset
Khi `rst_n = 0` ở cạnh lên clock, ở chu kỳ kế tiếp các cổng ra có giá trị:

| Cổng | Giá trị |
| :--- | :---: |
| `busy` | 1 |
| `done` | 0 |
| `status` | 0 |
| `in_ready` | 0 |
| `out_valid` | 0 |
| `out_data` | 0 |

**Tự xóa sau reset (S7, S8):** sau khi `rst_n` được thả, core tự chạy trình tự xóa của lệnh `CLEAR` (17 chu kỳ từ D55, trước là 513; spec Ctrl/Mem/HostIF mục A.5) trước khi nhận op đầu tiên. Gọi `R` là chu kỳ đầu tiên có `rst_n = 1`: `busy = 1` từ lúc reset đến hết chu kỳ `R+16`, `busy = 0` từ chu kỳ `R+17`. Trong thời gian này `start` bị bỏ qua, không có `done`, `status` giữ `0`, `in_ready = 0`, `out_valid = 0`. Nếu `rst_n` xuống lại giữa chừng, trình tự xóa chạy lại từ đầu.

Phạm vi các thanh ghi được reset: mục 9.

---

## 4. Kiến trúc khối

### 4.1. Sơ đồ khối
Số trong ngoặc vuông là mã đường dữ liệu, giải thích ở bảng 4.2. Đường điều khiển từ `ctrl` tới mọi khối và các cờ `ekerr`, `dkerr`, `done` trả về `ctrl` không vẽ.

**Cờ `neq` nằm trong `c_buf`, không nằm trong `ctrl`.** Nó chỉ nối tới mux `KOUT` của byte mover (chọn `K̄` hay `K'`); `ctrl` và microcode không đọc được `neq` (S4, S5; spec Ctrl/Mem/HostIF yêu cầu H2).

```text
                       ┌───────────────────────────────────────────────────────────────────────┐
  start, op ─────────► │ ctrl: microcode sequencer + ROM (D3)                                  │ ──► busy, done, status
                       │ ra lệnh và chờ done của từng khối; giữ cờ ekerr, dkerr                │
                       └───────────────────────────────────────────────────────────────────────┘

  in_data/valid/ready  ┌───────────────────────────────────────────────────────────────────────┐
  ───────────────────► │ host_if + byte mover, luồng 32 bit (D1)                               │
  ◄─────────────────── │ nhận/xuất nhịp, chuyển byte tới khối đích                             │
  out_data/valid/ready └─────┬────────────────┬────────────────┬───────────────────┬───────────┘
                             │[1]             │[2]             │[3]                │[4]
                       ┌─────▼──────┐ [5] ┌───▼────────┐ [11] ┌▼───────────┐ [12] ┌▼───────────┐
                       │ keccak     │◄───►│ regfile    │◄────►│ codec      │─────►│ c_buf      │
                       │ (D6, D7)   │     │ 8 × 32 B   │      │ (D15)      │      │ 392 × 32   │
                       └──┬──────┬──┘     └────────────┘      └─────┬──────┘      │ + so c/c'  │
                     [6a] │      │ [6b]                             │             │ + cờ neq   │
                   ┌──────▼─┐ ┌──▼─────────┐                        │             └────────────┘
                   │ cbd2   │ │ sample_ntt │                        │
                   └───┬────┘ └──┬─────────┘                        │
                       │         │ [8]                              │
                       │     ┌───▼────────┐                         │
                       │     │ poly_alu   │                         │
                       │     └───┬────────┘                         │
                       │[7]      │[9]                               │[10]
                   ┌───▼─────────▼──────────────────────────────────▼───┐
                   │ poly_mem: 2 bank × RAM 1R1W, word 48 bit (D12)     │
                   └────────────────────────────────────────────────────┘
```

### 4.2. Đường dữ liệu
| Mã | Từ ↔ Đến | Dữ liệu | Dùng ở |
| :---: | :--- | :--- | :--- |
| [1] | `host_if` ↔ `keccak` | Byte vào được hấp thụ: `d` (G), `ek`/`ρ` (H), `z`, `c` (J). Byte `ek` ra được hấp thụ vào H | KeyGen 1, 6; Encaps 1–2; Decaps 2–3, 5–6 |
| [2] | `host_if` ↔ `regfile` | Vào: `z`, `ρ`, `h`, `m`. Ra: `ρ`, `h`, `z`, `K` | Cả 3 op |
| [3] | `host_if` ↔ `codec` | Vào: phần đa thức của `ek`, `dk`, `c` để giải mã. Ra: byte `ek`, `dk_PKE`, `c` sau đóng gói | Cả 3 op |
| [4] | `host_if` → `c_buf` | Ghi `c` theo nhịp | Decaps 6 |
| [5] | `keccak` ↔ `regfile` | Đọc seed để hấp thụ (`σ`, `r`, `ρ`, `m`, `h`); ghi kết quả (`ρ`, `σ`, `h`, `K`, `r`, `K̄`); so `H(ek)` với `h` | Cả 3 op |
| [6a] | `keccak` → `sample_cbd2` | Luồng PRF | KeyGen 3, E1 |
| [6b] | `keccak` → `sample_ntt` | Luồng XOF | KeyGen 5, E3 |
| [7] | `sample_cbd2` → `poly_mem` | Hệ số nhiễu | KeyGen 3, E1 |
| [8] | `sample_ntt` → `poly_alu` | Hệ số `Â` on-the-fly (D10) | KeyGen 5, E3 |
| [9] | `poly_alu` ↔ `poly_mem` | Đọc/ghi word cho NTT, NTT⁻¹, BaseMul, ADD, SUB | Mọi bước tính |
| [10] | `codec` ↔ `poly_mem` | Ghi hệ số sau giải mã/giải nén; đọc hệ số để nén/đóng gói | Cả 3 op |
| [11] | `codec` ↔ `regfile` | Đọc `m` để tạo `μ` (E4); ghi `m'` (Decaps 9) | Encaps, Decaps |
| [12] | `codec` → `c_buf` | Byte `c'` để so với `c` đã lưu; cờ `neq` giữ trong `c_buf`, chỉ đi tới mux `KOUT` | Decaps 11 |

**Đường logic và đường vật lý:** bảng trên là đường **logic**. Khi hiện thực:
- [1], [2], [3], [4] và cả [5], [11], [12] đều đi qua **byte mover** trong `host_if`, do lệnh microcode `MOVE` cấu hình (một nguồn → một tập đích). Không có dây nối thẳng keccak↔regfile, codec↔regfile, codec→c_buf ngoài byte mover.
- [6a], [6b] (luồng vắt Keccak → sampler) và [8] (sampler → ALU) đi qua mux do `ctrl` chọn theo lệnh `CBD`/`BMS`.
- [7], [9], [10] dùng các cổng logic `r0`, `r1`, `w0`, `w1` của `poly_mem`, `ctrl` chọn khối sở hữu.

Chi tiết: spec Ctrl/Mem/HostIF mục A.2, B.2, C.3.

**RTL (P3.1):** `rtl/mlkem_top/mk_mlkem_top.sv`. Top chỉ có dây nối và hai mux:

- **Cổng `poly_mem`** theo `pm_sel` của `ctrl`: 0 `poly_alu` (`r0`, `r1`, `w0`, `w1`), 1 `codec` (`r0`, `w0`), 2 `sample_cbd2` (`w0`). `enable` của khối không sở hữu bị chặn. Dữ liệu đọc `r0_data`, `r1_data` nối chung cho mọi khối. `clear_eng` ghi thẳng `clr_en`/`clr_addr`.
- **Luồng vắt Keccak** theo `sq_sel`: 0 `host_if`, 1 `sample_cbd2`, 2 `sample_ntt`. `sq_data` nối chung, `sq_valid` chỉ tới khối được chọn, `sq_ready` lấy từ khối được chọn. Luồng hấp thụ chỉ có `host_if` dùng. `sample_ntt.so_*` nối thẳng `poly_alu.si_*`; `sample_ntt.done` không dùng (`BMS` xong theo `poly_alu.done`).
- `clr` của `ctrl` tới `keccak`, `sample_cbd2`, `sample_ntt`, `codec`, `poly_alu`, `regfile`, `c_buf`.
- **Assertion T1:** khối không sở hữu mà vẫn bật cổng `poly_mem` là lỗi (lịch của `ctrl` phải bao trùm mọi truy cập); `pm_sel`, `sq_sel` không được bằng 3.

### 4.3. Danh sách khối
| Khối | Chức năng | Quyết định liên quan | Spec khối |
| :--- | :--- | :--- | :--- |
| `ctrl` | Sequencer đọc ROM microcode, phát lệnh cho các khối, chờ `done`, giữ cờ lỗi `ekerr`, `dkerr` (**không** giữ và không đọc `neq`), phát `done`/`status` | D3, D23, D27, D29 | Ctrl/Mem/HostIF, Phần C |
| `host_if` / byte mover | Nhận/xuất nhịp 32 bit; chuyển word giữa host, `regfile`, `keccak`, `codec`, `c_buf` (mọi đường logic [1]–[5], [11], [12]); mux `KOUT` | D1, D16, D17, D29 | Ctrl/Mem/HostIF, Phần B |
| `regfile` | 8 thanh ghi 32 byte: ρ, σ, z, h, m, K, r, K̄ | — | Ctrl/Mem/HostIF, Phần B |
| `keccak` | Keccak-f[1600] 1 vòng/chu kỳ + sponge cấu hình rate/suffix cho G, H, J, PRF, XOF | D6, D7 | Keccak |
| `sample_ntt` | Alg. 7: rejection sampling từ luồng XOF, xuất hệ số cho ALU | D10, D28 | Sampler |
| `sample_cbd2` | Alg. 8 với $\eta = 2$: 128 B → 256 hệ số, ghi vào `poly_mem` | D4 | Sampler |
| `poly_alu` | NTT, NTT⁻¹, BaseMul (có cộng dồn, nhận luồng từ `sample_ntt`), ADD, SUB; 4 butterfly; Barrett; ROM zeta | D8, D9, D13, D26 | NTT/ALU |
| `codec` | `ByteEncode`/`ByteDecode` với $d \in \{1, 5, 11, 12\}$, `Compress`/`Decompress`, modulus check `ek` | D15 | Codec |
| `poly_mem` | 2 bank RAM hành vi 1R1W, word 48 bit, bank = XOR bit địa chỉ | D11, D12 | Ctrl/Mem/HostIF, Phần A |
| `c_buf` | RAM 392 × 32 bit lưu `c` trong Decaps; bộ so sánh từng byte với `c'`, giữ cờ `neq` (chỉ nối tới mux `KOUT`) | D24 | Ctrl/Mem/HostIF, Phần A |

### 4.4. Lưu trữ dữ liệu
**`poly_mem` (D12):**
- Địa chỉ logic `{slot, w}`, `w` 6 bit. Word `w` của một đa thức chứa `f[4w], f[4w+1], f[4w+2], f[4w+3]` theo chỉ số FIPS 203 (cả miền thường lẫn miền NTT).
- Mọi hệ số lưu trong `poly_mem` **PHẢI** nằm trong $[0, q-1]$. Hai nguồn ghi cần lưu ý:
  - **`ByteDecode_12` (codec):** codec luôn ghi `a mod q` vào `poly_mem`, với `a` là giá trị 12 bit thô. Vì $0 \le a < 4096 < 2q$, phép rút gọn chỉ là trừ `q` một lần khi $a \ge q$. Đây đúng là định nghĩa Alg. 6 với $d = 12$. Modulus check của `ek` (Encaps) so trên **giá trị thô** `a`: đặt `ekerr` khi $a \ge q$. Quy tắc này dùng chung cho `t̂` (Encaps), `ŝ` và `t̂` (Decaps).
  - **`sample_cbd2`:** hệ số trong khoảng $[-2, 2]$; giá trị âm lưu dưới dạng $q - 1$ và $q - 2$.
- `bank = parity(slot) XOR parity(w)`. Hai toán hạng đọc cùng chu kỳ của ADD/SUB/BaseMul **PHẢI** ở slot khác parity; nếu không, ALU đọc tuần tự.
- Số slot và bản đồ slot cho từng op: 16 slot, dùng 14 — spec Ctrl/Mem/HostIF mục A.3.

**`regfile`:**
| Thanh ghi | Nội dung | Op dùng |
| :--- | :--- | :--- |
| `ρ` | Seed ma trận | Cả 3 |
| `σ` | Seed nhiễu KeyGen | KeyGen |
| `z` | Giá trị implicit rejection | KeyGen (xuất), Decaps |
| `h` | `H(ek)` | Cả 3 |
| `m` | Thông điệp (`m` hoặc `m'`) | Encaps, Decaps |
| `K` | Khóa chung (`K` hoặc `K'`) | Encaps, Decaps |
| `r` | Seed nhiễu Encrypt (`r` hoặc `r'`) | Encaps, Decaps |
| `K̄` | `J(z ‖ c)` | Decaps |

**`c_buf`:** 392 word 32 bit, ghi theo đúng nhịp `c` nhận từ host.

### 4.5. Giao tiếp nội bộ với Keccak
Spec tổng chỉ quy định **Keccak tính gì** (mục 5.5). Các chi tiết sau do **spec Keccak** chốt:
- Khối nào chèn các byte phụ vào đầu vào hàm băm: hằng `0x04` (= k) của G trong KeyGen, chỉ số `j ‖ i` của XOF, `N` của PRF.
- Khối nào thêm padding `pad10*1` và suffix miền (`0x06` cho SHA3, `0x1F` cho SHAKE).
- Độ rộng hấp thụ và squeeze mỗi chu kỳ, cách báo "sẵn sàng nhận" / "có dữ liệu ra" cho `host_if`, `regfile`, `sample_cbd2`, `sample_ntt`.
- Cách đọc `H(ek)` từ trạng thái Keccak để so với `h` (Decaps bước 4).

**Đã chốt trong spec Keccak v0.1 mục 1:** byte phụ do microcode đưa vào bằng lệnh `KIMM`; padding và suffix do Keccak tự thêm; giao tiếp 32 bit valid/ready, word cuối có thể 1–4 byte; `H(ek)` được vắt ra 8 word và so ở đích `HCMP` của byte mover.

---

## 5. Luồng hoạt động từng op

Các bước dưới đây mô tả **thứ tự logic** và cách dùng Keccak. Lịch chu kỳ chính xác và chương trình microcode: spec Ctrl/Mem/HostIF Phần C. Ký hiệu `slot(x)` là slot chứa đa thức `x`.

### 5.1. KeyGen (`op = 0`) — Alg. 16, 13
| Bước | Hành động | Keccak |
| :---: | :--- | :--- |
| 1 | Nhận `d` (8 nhịp), hấp thụ vào G; thêm byte hằng `0x04` (= k). Nhận `z` (8 nhịp) vào `regfile.z` | G = SHA3-512 |
| 2 | Squeeze 64 B: `ρ` ← byte 0..31, `σ` ← byte 32..63 | G |
| 3 | Với `N = 0..7`: `PRF_2(σ, N)` → 128 B → `sample_cbd2` → `s[0..3]` (`N`=0..3), `e[0..3]` (`N`=4..7) | 8 × SHAKE256 |
| 4 | NTT 8 đa thức: `ŝ[0..3]`, `ê[0..3]` | — |
| 5 | Với mỗi `i`, `j` ∈ 0..3: XOF(`ρ ‖ j ‖ i`) → `sample_ntt` → ALU cộng dồn `Â[i][j] ∘ ŝ[j]` vào slot của `ê[i]`. Kết quả: `t̂[i] = Σ_j Â[i][j] ∘ ŝ[j] + ê[i]` | 16 × SHAKE128 |
| 6 | Xuất `ek`: `ByteEncode_12(t̂[0..3]) ‖ ρ` (392 nhịp), **đồng thời** hấp thụ cùng byte vào H | H = SHA3-256 |
| 7 | `h` ← `H(ek)` (32 B) | H |
| 8 | Xuất `dk`: `ByteEncode_12(ŝ[0..3])` → `ek` lần nữa (đóng gói lại từ `t̂`, `ρ`) → `h` → `z` (792 nhịp) | — |
| 9 | Xóa trạng thái, `done`, `status = 0` | — |

### 5.2. Encaps (`op = 1`) — Mục 7.2, Alg. 17, 14
| Bước | Hành động | Keccak |
| :---: | :--- | :--- |
| 1 | Nhận `ek[0:1536]` (384 nhịp): `codec` giải `ByteDecode_12` → `t̂[0..3]` (ghi giá trị rút gọn mod $q$, mục 4.4) + **modulus check** trên giá trị 12 bit thô (sai thì đặt `ekerr`); **đồng thời** hấp thụ cùng byte vào H | H |
| 2 | Nhận `ρ` (8 nhịp) vào `regfile.ρ`, đồng thời hấp thụ vào H. Kết thúc H (padding + permutation cuối), ghi `h` ← `H(ek)` | H |
| 3 | Nhận `m` (8 nhịp) vào `regfile.m`. **Không cần chờ H:** `m` chỉ ghi vào `regfile`, không đi vào Keccak, nên bước 3 chạy song song với permutation cuối của bước 2 | — |
| 4 | Nếu `ekerr`: xóa trạng thái, `done`, `status = 1` (không xuất gì) | — |
| 5 | Sau khi H xong: `(K, r)` ← `G(m ‖ h)` | G |
| 6 | **K-PKE.Encrypt** (mục 5.4) với `t̂`, `ρ`, `m`, `r` → đa thức `u[0..3]`, `v` | PRF, XOF |
| 7 | Xuất `c1 = ByteEncode_11(Compress_11(u[0..3]))` (352 nhịp), `c2 = ByteEncode_5(Compress_5(v))` (40 nhịp) | — |
| 8 | Xuất `K` (8 nhịp) | — |
| 9 | Xóa trạng thái, `done`, `status = 0` | — |

### 5.3. Decaps (`op = 2`) — Mục 7.3, Alg. 18, 15
| Bước | Hành động | Keccak |
| :---: | :--- | :--- |
| 1 | Nhận `dk[0:1536]` (384 nhịp): `ByteDecode_12` → `ŝ[0..3]` (giá trị rút gọn mod $q$, mục 4.4; không kiểm modulus) | — |
| 2 | Nhận `dk[1536:3072]` (384 nhịp): `ByteDecode_12` → `t̂[0..3]` (rút gọn mod $q$, không kiểm modulus), **đồng thời** hấp thụ vào H | H |
| 3 | Nhận `dk[3072:3104]` = `ρ` (8 nhịp) vào `regfile.ρ`, đồng thời hấp thụ vào H. Bắt đầu kết thúc H (padding + permutation cuối) | H |
| 4 | Nhận `dk[3104:3136]` = `h` (8 nhịp) vào `regfile.h`, song song với permutation cuối của H. **Sau khi H xong:** so 32 byte `H(ek)` đọc từ trạng thái Keccak với `regfile.h`; khác thì đặt `dkerr`. Phép so **PHẢI** xong trước khi Keccak được khởi tạo lại cho J ở bước 5 | H |
| 5 | Sau khi phép so ở bước 4 xong (trước đó core giữ `in_ready = 0`): nhận `dk[3136:3168]` = `z` (8 nhịp) vào `regfile.z`, đồng thời hấp thụ vào J | J = SHAKE256 |
| 6 | Nhận `c` (392 nhịp). Mỗi nhịp **đồng thời**: ghi vào `c_buf`; hấp thụ vào J; giải nén → `u'[0..3]` (`Decompress_11`), `v'` (`Decompress_5`) | J |
| 7 | `K̄` ← `J(z ‖ c)` (32 B) | J |
| 8 | Nếu `dkerr`: xóa trạng thái, `done`, `status = 2` (không xuất gì) | — |
| 9 | **K-PKE.Decrypt:** `NTT(u'[0..3])` tại chỗ; `w = v' − NTT⁻¹(Σ_j ŝ[j] ∘ û'[j])`; `m'` ← `ByteEncode_1(Compress_1(w))` vào `regfile.m` | — |
| 10 | `(K', r')` ← `G(m' ‖ h)` | G |
| 11 | **K-PKE.Encrypt** (mục 5.4) với `t̂`, `ρ`, `m'`, `r'` → `u`, `v`; đóng gói thành `c'` **nhưng không xuất**: mỗi byte so với byte tương ứng trong `c_buf`, cờ `neq` ← `neq OR (khác nhau)` | PRF, XOF |
| 12 | Xuất `K = neq ? K̄ : K'` (8 nhịp), chọn bằng mux | — |
| 13 | Xóa trạng thái (kể cả `neq`), `done`, `status = 0` | — |

### 5.4. K-PKE.Encrypt dùng chung (Alg. 14)
Cùng một đoạn microcode cho Encaps (bước 6) và Decaps (bước 11); chỉ khác đích của `c` (ra host hoặc so với `c_buf`).

| Bước | Hành động | Keccak |
| :---: | :--- | :--- |
| E1 | Với `N = 0..8`: `PRF_2(r, N)` → `sample_cbd2` → `y[0..3]` (`N`=0..3), `e1[0..3]` (`N`=4..7), `e2` (`N`=8) | 9 × SHAKE256 |
| E2 | NTT 4 đa thức `y` → `ŷ[0..3]` | — |
| E3 | Với mỗi `i` ∈ 0..3: cộng dồn `Σ_j Â[j][i] ∘ ŷ[j]`, trong đó ô `Â[j][i]` sinh từ XOF(`ρ ‖ i ‖ j`) qua `sample_ntt` (on-the-fly); rồi `u[i] = NTT⁻¹(·) + e1[i]` | 16 × SHAKE128 |
| E4 | `μ` ← `Decompress_1(ByteDecode_1(m))` | — |
| E5 | `v = NTT⁻¹(Σ_j t̂[j] ∘ ŷ[j]) + e2 + μ` | — |
| E6 | Đóng gói `c` = `ByteEncode_11(Compress_11(u)) ‖ ByteEncode_5(Compress_5(v))` | — |

> Ghi chú: ô `Â[a][b]` luôn sinh từ seed `ρ ‖ b ‖ a` (Alg. 13, 14). Ở E3, ô cần là `Â[j][i]` nên seed là `ρ ‖ i ‖ j`. Không đảo chỉ số khi sinh; chuyển vị chỉ là thứ tự lặp.
>
> Bảng trên là thứ tự logic. Chương trình microcode thực tế (spec Ctrl/Mem/HostIF mục C.5.5) sinh `e1[i]` ngay trước khi dùng và `e2` sau `v` tích lũy để tiết kiệm slot; kết quả giống hệt vì mỗi `PRF(r, N)` độc lập.

### 5.5. Tổng hợp số lần dùng Keccak
| Op | G | H | J | PRF | XOF |
| :--- | :---: | :---: | :---: | :---: | :---: |
| KeyGen | 1 | 1 (1568 B) | 0 | 8 | 16 |
| Encaps | 1 | 1 (1568 B) | 0 | 9 | 16 |
| Decaps | 1 | 1 (1568 B) | 1 (1600 B) | 9 | 16 |

Một lõi Keccak dùng chung nên các phép băm chạy tuần tự (D6). Số permutation của XOF phụ thuộc rejection sampling (trung bình khoảng 3 block 168 B mỗi ô).

---

## 6. Yêu cầu về luồng dữ liệu và backpressure

- **BP1:** Core **PHẢI** có thể hạ `in_ready` để chờ khối bên trong. Các điểm chờ đã biết:
  - Decaps bước 5: chờ permutation cuối của H và phép so hash xong rồi mới nhận `z` (vì `z` phải vào J, mà Keccak đang bận với H).
  - Codec hoặc Keccak không theo kịp tốc độ 1 nhịp/chu kỳ (ví dụ Keccak đang chạy permutation giữa hai block khi hấp thụ `ek` hoặc `c`).
- **BP2:** Core **PHẢI** dừng mọi xử lý phụ thuộc luồng ra khi `out_ready = 0` mà không mất dữ liệu.
- **BP3:** Khi một nhịp đi tới nhiều đích cùng lúc, nhịp chỉ được truyền khi **mọi** đích đều sẵn sàng:
  - **Luồng vào:** ví dụ `ek` vào codec và H (Encaps); `c` vào `c_buf`, J và codec (Decaps). Core chỉ đặt `in_ready = 1` khi mọi đích sẵn sàng.
  - **Luồng ra:** ví dụ `ek` trong KeyGen bước 6 vừa ra host vừa vào H. Một nhịp chỉ được coi là đã xuất khi `out_valid && out_ready`, và core chỉ đặt `out_valid = 1` khi Keccak sẵn sàng hấp thụ đúng nhịp đó; nhịp được hấp thụ vào H **cùng chu kỳ** host nhận nó, không sớm hơn, không muộn hơn.
- **BP4:** Hành vi đúng của core **KHÔNG ĐƯỢC** phụ thuộc vào thời điểm host đưa `in_valid` hay `out_ready`.

---

## 7. Yêu cầu bảo mật

| Mã | Yêu cầu | Cơ sở |
| :--- | :--- | :--- |
| S1 | Đầu ra bit-exact với FIPS 203 cho mọi đầu vào hợp lệ | FIPS 203 |
| S2 | Encaps **PHẢI** kiểm modulus của `ek`; Decaps **PHẢI** kiểm hash của `dk`; sai thì không xuất dữ liệu (D15, D17) | Mục 7.2, 7.3 |
| S3 | Implicit rejection: khi `c ≠ c'`, trả về `K̄ = J(z ‖ c)`, `status = 0`, không báo lỗi | Alg. 18 |
| S4 | Cờ `neq` (so sánh `c`/`c'`) không được xuất ra ngoài dưới bất kỳ dạng nào (kể cả `status`, thời gian, số nhịp); **PHẢI** bị xóa trước `done` | Alg. 18, Mục 3.3 |
| S5 | Hằng thời gian: số chu kỳ của Decaps (khi `dk` hợp lệ) **KHÔNG ĐƯỢC** phụ thuộc vào `c = c'` hay không; so sánh `c`/`c'` không dừng sớm; microcode không rẽ nhánh theo dữ liệu bí mật (D23) | D23 |
| S6 | Ngoại lệ thời gian được phép: SampleNTT (phụ thuộc `ρ`, công khai); đường lỗi kiểm tra đầu vào (kết quả kiểm tra không phải bí mật); phụ thuộc vào `in_valid`/`out_ready` của host | D23, D28 |
| S7 | Sau mỗi op (kể cả lỗi), **PHẢI** xóa: toàn bộ `poly_mem`, `c_buf`, `regfile`, trạng thái Keccak, thanh ghi của sampler, codec và `poly_alu` (pipeline chứa hệ số bí mật), các cờ (D22). Cơ chế xóa: lệnh `CLEAR`, 17 chu kỳ (D55) (spec Ctrl/Mem/HostIF mục A.5) | Mục 3.3 |
| S8 | `rst_n` xóa mọi flip-flop (mục 9). Hai RAM `poly_mem` và `c_buf` không reset, nên sau khi thả `rst_n` core **PHẢI** tự xóa cả hai trước khi nhận `start` (mục 3.6), kể cả khi `rst_n` đã cắt ngang một op. **Giới hạn còn lại:** trong lúc `rst_n` còn giữ ở mức `0` (hoặc không có clock), RAM chưa được xóa; hai RAM này không có đường đọc ra cổng ngoài khi core đang reset hoặc đang xóa | Mục 3.3, D30 |
| S9 | Core thực hiện hàm `*_internal`; `d`, `z`, `m` phải đến từ RBG được phê duyệt khi dùng thật | Mục 3.3, D14 |
| S10 | SampleNTT không giới hạn số vòng lặp | Appendix B, D28 |

---

## 8. Xử lý lỗi

| Điều kiện | Phát hiện ở | Hành vi | `status` |
| :--- | :--- | :--- | :---: |
| `op` không hợp lệ | Lúc nhận `start` | Không đọc/ghi luồng; không chạy xóa; `done` ở chu kỳ `T+2` (mục 3.3) | 3 |
| `ek` sai modulus (Encaps) | Trong lúc nhận `ek` | Đọc hết `m`; không xuất; xóa; `done` | 1 |
| `dk` sai hash (Decaps) | Sau khi H xong (bước 4) | Đọc hết `z` và `c`; không xuất; xóa; `done` | 2 |
| `c ≠ c'` (Decaps) | Sau tái mã hóa | **Không phải lỗi**: xuất `K̄`; `done` | 0 |
| `ek` trong `dk` có hệ số ≥ q, hash khớp (Decaps) | Không kiểm | **Không phải lỗi** (FIPS 203 mục 7.3, D37): hệ số lấy mod q, chạy hết, xuất `K'` hoặc `K̄` | 0 |
| `dk_PKE` có hệ số ≥ q (Decaps) | Không kiểm | **Không phải lỗi**: `ByteDecode_12` lấy mod q | 0 |

---

## 9. Quy ước thiết kế RTL

| Mục | Quy ước | Quyết định |
| :--- | :--- | :--- |
| Ngôn ngữ | SystemVerilog tổng hợp được (`package`, `enum`, `struct`, `always_ff`, `always_comb`) | D18 |
| Clock, reset | 1 clock `clk`; `rst_n` đồng bộ mức thấp | D19 |
| Phạm vi reset | `rst_n` reset **mọi flip-flop**: thanh ghi điều khiển và trạng thái của `ctrl`, `host_if`; `regfile`; trạng thái Keccak (1600 bit) và bộ đếm sponge; thanh ghi của sampler, codec, `poly_alu`; các cờ `ekerr`, `dkerr`, `neq`; các cổng ra (mục 3.6). Chỉ hai RAM `poly_mem` và `c_buf` không reset | D19, D30 |
| Bộ nhớ | RAM hành vi 1R1W, không reset; xóa bằng cơ chế S7 (sau mỗi op và sau reset, S8) | D11, D12 |
| Tổng hợp | sv2v → Yosys; số báo cáo với Nangate45 | D5, D31 |
| Đặt tên, thư mục, cấm latch | Module tiền tố `mk_`, tín hiệu `snake_case`, tham số `UPPER_CASE`, thanh ghi `_q`; thư mục `rtl/ tb/ model/ scripts/ vectors/ syn/ spec/`; mọi flip-flop có reset (trừ mảng RAM); cấm latch | O9 |

---

## 10. Chiến lược kiểm chứng

### 10.1. Mô hình tham chiếu
- **Golden model:** `kyber-py` (đã pass ACVP và Wycheproof ML-KEM-1024), `model/run_vector_1024.py`.
- **Mô hình microcode Python** (D34): `model/` — chương trình nguồn `program.py`, assembler `asm.py` (sinh `rtl/gen/mk_ucode_rom.hex`, kiểm MC1–MC6), core `core.py` chạy từ `rom.hex`. **PHẢI** pass toàn bộ vector trước khi chạy RTL (`python model/check_model.py`).
- **Mô hình lịch NTT/ALU** (D26): `model/alu_cycle.py` mô phỏng đúng thứ tự đọc/ghi, độ trễ, hàm chọn bank.
- **Đáp án:** `model/golden.py` bọc kyber-py theo giao diện luồng của core. Một chỗ tính theo FIPS 203 thay vì kyber-py: Decaps khi `ek` trong `dk` có hệ số ≥ q mà `h` khớp (kyber-py báo lỗi; FIPS 203 không kiểm, `ByteDecode_12` lấy mod q). Chi tiết: `vectors/MANIFEST.md`.
- **Vết từng lệnh:** `model/trace.py` ghi slot, thanh ghi, cờ thay đổi sau mỗi lệnh microcode để so RTL từng bước (P3).

### 10.2. Các tầng kiểm chứng
| Tầng | Nội dung | Tiêu chí xong |
| :--- | :--- | :--- |
| Khối | Keccak (G, H, J, PRF, XOF), `sample_ntt`, `sample_cbd2`, `poly_alu` (D26), `codec` (vét cạn 3329 đầu vào cho mỗi $d$ của `Compress`/`Decompress`; vét cạn 4096 giá trị 12 bit cho `ByteDecode_12` và modulus check), `poly_mem` | Yêu cầu và assertion trong từng spec khối |
| Core | Toàn bộ op qua giao diện ngoài | Mục 10.3 |
| Tổng hợp | Chạy lại vector trên Verilog do sv2v sinh (D31) | Khớp 100% |

### 10.3. Bộ vector cấp core (D36)
Mọi kiểm thử **PHẢI** lấy vector từ `vectors/` và gọi theo tên bộ; không trỏ vào file rải rác bên ngoài.

| Bộ | Nội dung | Nguồn | Mục đích | Chạy khi |
| :--- | :--- | :--- | :--- | :--- |
| `smoke` | 1 KeyGen, 1 Encaps, 1 Decaps đúng, 1 Decaps có `c` bị sửa (4 bài) | Trích từ `basic`, `fault` | Phát hiện hỏng nặng | Sau mỗi lần sửa |
| `basic` | ACVP ML-KEM-1024: KeyGen 25, Encaps 25, Decaps 10 | NIST ACVP-Server | S1 | Trước mỗi commit |
| `edge` | Wycheproof (lọc bài sai độ dài); ACVP kiểm `ek`, `dk`; CCTV `strcmp`, `unluckysample`, `modulus` | Wycheproof, NIST, C2SP CCTV | S1–S3 | Trước mỗi mốc |
| `fault` | Đầu vào sai tự sinh: `c` bị sửa ở nhiều vị trí của `c1`, `c2`; `ek` có hệ số ≥ q; `dk` sai hash; `dk` có hệ số ≥ q với `h` tính lại; `op` = 3..7 | Script, đáp án từ kyber-py | S2, S3, S5, mục 4.4, mục 8 | Trước mỗi mốc |
| `random` | `d`, `z`, `m` ngẫu nhiên với **seed cố định**, 100–1000 bài | Script, đáp án từ kyber-py | S1 | Trước mỗi mốc |
| `regression` | Mỗi lỗi từng gặp thêm một bài, kèm ghi chú | Tích lũy | Lỗi cũ không quay lại | Trước mỗi commit |

**Bộ cấp khối** (`block/keccak`, `block/sampler`, `block/ntt_alu`, `block/codec`): Keccak dùng vector SHA3/SHAKE của NIST CAVP; ba khối còn lại sinh từ mô hình Python, đối chiếu thêm giá trị trung gian CCTV.

**Chế độ chạy** (dùng lại các bộ trên, không phải bộ vector riêng):

| Chế độ | Cách làm | Mục đích |
| :--- | :--- | :--- |
| Luồng ngắt quãng | `in_valid`/`out_ready` ngẫu nhiên | BP1–BP4 |
| Reset giữa chừng | Kéo `rst_n` ở nhiều thời điểm (kể cả lúc đang tự xóa); kiểm `busy` theo mục 3.6, `start` sớm bị bỏ qua, hai RAM bằng 0 khi `busy` về `0`; rồi chạy op mới | Mục 3.6, 9, S8 |
| Icarus 4 trạng thái | Chạy `smoke` | D32 |
| Hằng thời gian | Đếm chu kỳ Decaps với `c` đúng và sai | S5 |

**Vị trí và định dạng:** mỗi bộ là `vectors/<bộ>/cases.vec` (định dạng văn bản, đọc được bằng `$fgets`/`$fscanf`, mô tả ở `model/vecio.py`), sinh bằng `python scripts/gen_vectors.py` từ `vectors/upstream/` và kyber-py với seed cố định; bộ `random` có 100 bài mỗi op. File sinh ra không đưa vào git, SHA-256 ghi ở manifest để kiểm sinh lại (`--check`). Lệnh gộp: `.\scripts\run.ps1 gen` (sinh hằng số, ROM, vector, vết), `.\scripts\run.ps1 model <bộ...>` (chạy mô hình).

**Quy tắc quản lý:**
- `vectors/MANIFEST.md` ghi cho từng file: nguồn, phiên bản (commit), số bài, SHA-256.
- Không sửa tay file vector; muốn đổi thì sinh lại bằng script và cập nhật manifest.
- Vector lấy từ nguồn gốc, không chép từ dự án chưa rõ giấy phép.
- CCTV `intermediate`, `unluckysample` sinh khóa theo bản nháp FIPS 203 (`G(d)`): chỉ dùng phần Encaps/Decaps, không dùng phần KeyGen (`vectors/MANIFEST.md`).
- `PQCkemKAT_*.rsp` là vector Kyber vòng 3, **không** dùng cho ML-KEM.
- "Lỗi" trong `fault` là đầu vào sai. Chèn lỗi vào bên trong mạch không thuộc giai đoạn này.

> **Ghi chú:** các vector Wycheproof có `ek`, `dk` hoặc `c` sai độ dài **không áp dụng được**: giao thức luồng luôn đọc đúng số nhịp quy định, nên host không thể đưa vào một trường dài hoặc ngắn hơn. Kiểm tra độ dài thuộc trách nhiệm của hệ thống bao quanh (mục 2). Testbench **PHẢI** lọc và ghi lại danh sách các vector bị bỏ qua cùng lý do.

### 10.4. Hình thức bắt buộc (D33)
1. Lint `verilator --lint-only -Wall`.
2. Assertion: giao thức valid/ready (mục 3.4), xung đột bank, hệ số $< q$ trong `poly_mem`, `done` đúng 1 chu kỳ, `status` chỉ đổi ở chu kỳ `done` (ngoại lệ: `rst_n` đặt `status = 0`, mục 3.6).
3. Coverage Verilator: line 100%, toggle ≥ 90% mỗi module, phần thiếu ghi lý do (O13).
4. Mutation test: ≥ 40 mutant, ≥ 5 cho mỗi khối chính, giết 100% trừ mutant tương đương (O13).
5. Icarus Verilog (4 trạng thái) chạy tập nhỏ mỗi op để kiểm X (D32), kể cả ngay sau reset.
6. Kiểm S5: Decaps với `c` đúng và `c` bị sửa **PHẢI** có cùng số chu kỳ (khi luồng không ngắt quãng).

---

## 11. Truy vết yêu cầu FIPS 203

| FIPS 203 | Nội dung | Mục trong spec |
| :--- | :--- | :--- |
| Alg. 16, 13 | KeyGen_internal, K-PKE.KeyGen | 5.1 |
| Alg. 17, 14 | Encaps_internal, K-PKE.Encrypt | 5.2, 5.4 |
| Alg. 18, 15 | Decaps_internal, K-PKE.Decrypt | 5.3 |
| Alg. 19, 20, 21 | Hàm ngoài `KeyGen`, `Encaps`, `Decaps`: sinh ngẫu nhiên do hệ thống bao quanh; kiểm tra đầu vào do core (Mục 7.2, 7.3) và giao thức luồng | 2, 7 (S9) |
| Alg. 7 | SampleNTT | 4.3, 5.1 bước 5, 5.4 E3 |
| Alg. 8 | SamplePolyCBD | 4.3, 4.4, 5.1 bước 3, 5.4 E1 |
| Alg. 9, 10, 11, 12 | NTT, NTT⁻¹, MultiplyNTTs, BaseCaseMultiply | 4.3 (`poly_alu`) |
| Alg. 3, 4 | BitsToBytes, BytesToBits (dùng trong SamplePolyCBD, ByteEncode, ByteDecode) | 4.3 (`codec`, `sample_cbd2`) |
| Alg. 5, 6; Mục 4.2.1 | ByteEncode, ByteDecode, Compress, Decompress | 4.3 (`codec`), 4.4, 5.x |
| Mục 4.1 | G, H, J, PRF, XOF | 4.3 (`keccak`), 4.5, 5.5 |
| Mục 7.2 | Kiểm tra `ek` | 3.5, 4.4, 5.2 bước 1, 8 |
| Mục 7.3 | Kiểm tra `dk`, `c` | 3.5, 5.3 bước 4, 8, 10.3 (ghi chú độ dài) |
| Mục 3.3 | Hủy dữ liệu trung gian; hàm `*_internal` chỉ dùng kiểm thử | 7 (S4, S7, S8, S9) |
| Appendix B | Giới hạn SampleNTT | 7 (S10) |
| Mục 8, Table 2 | Bộ tham số ML-KEM-1024 | 1.4 |

---

## 12. Spec vi kiến trúc

| Spec khối | File | Module RTL | Nội dung chính | Mục decisions |
| :--- | :--- | :--- | :--- | :--- |
| Keccak | `ML-KEM-1024_Spec_Keccak.md` | `keccak` | Permutation 1 vòng/chu kỳ, sponge 4 chế độ, padding/suffix tự động, giao tiếp 32 bit, trả lời các câu hỏi mục 4.5 | — |
| Sampler | `ML-KEM-1024_Spec_Sampler.md` | `sample_cbd2`, `sample_ntt` | CBD η = 2 (2 chu kỳ/word vào), rejection sampling 3 byte/chu kỳ, luồng word 48 bit tới ALU | — |
| NTT/ALU | `ML-KEM-1024_Spec_NTT_ALU.md` | `poly_alu` (`bf_unit` ×4, ROM zeta) | Lịch 4 làn trên 2 bank, Barrett, BaseMul Karatsuba 2 chu kỳ/word, γ lấy từ ROM zeta | O6, O12 |
| Codec | `ML-KEM-1024_Spec_Codec.md` | `codec` | 8 lệnh mã hóa/giải mã, bộ đệm bit LSB-first, Compress bằng nhân hằng, modulus check | O12 |
| Bộ nhớ + Host interface + Microcode | `ML-KEM-1024_Spec_Ctrl_Mem_HostIF.md` | `poly_mem`, `c_buf`, `clear_eng`, `host_if`, `regfile`, `ctrl` | Bank và cổng logic, bản đồ slot, `c_buf` + so sánh, cơ chế xóa, byte mover, tập lệnh 16 opcode, chương trình 219 lệnh | O1, O4, O5 |

- Ba phần Bộ nhớ, Host interface, Microcode được viết chung một spec theo yêu cầu (chúng phụ thuộc chặt vào nhau).
- **Không viết spec Kiểm chứng riêng.** Chiến lược kiểm chứng ở mục 10; các assertion nằm trong từng spec khối.
- **Mô hình tham chiếu vi kiến trúc:** các file trong `model/` (mục 10.1) chạy đúng tập lệnh, bản đồ slot, lịch NTT, Barrett, Karatsuba, Compress của các spec khối; đạt mọi bộ vector ở mục 10.3.

---

## 13. Nhật ký thay đổi

| Phiên bản | Ngày | Nội dung |
| :--- | :--- | :--- |
| v0.1 | 2026-12-02 | Bản nháp đầu, dựa trên D1–D35 |
| v0.2 | 2026-12-02 | Rà soát: vẽ lại sơ đồ khối, thêm bảng đường dữ liệu (4.2); quy tắc `ByteDecode_12` ghi giá trị mod q, modulus check trên giá trị thô, biểu diễn hệ số âm của CBD (4.4); Encaps không chờ H trước khi nhận `m` (5.2, BP1); Decaps làm rõ thời điểm so hash (5.3 bước 4–5); BP3 thêm luồng ra; `status` giữ đến `done` kế tiếp (3.3); trạng thái sau reset (3.6) và phạm vi reset mọi flip-flop (9, S8); op không hợp lệ: `done` ở `T+2`; thêm mục 4.5 (giao tiếp Keccak → spec Keccak); `regfile` → spec Host interface, `c_buf` → spec Bộ nhớ; bỏ vector Wycheproof sai độ dài, thêm vector `dk` có hệ số ≥ q và reset giữa chừng (10.3); thêm Alg. 3, 4 vào truy vết |
| v0.3 | 2026-12-03 | Viết 5 spec khối v0.1 (mục 12, thêm cột file và module RTL; gộp Bộ nhớ + Host interface + Microcode; bỏ spec Kiểm chứng riêng). Mục 4.5 ghi các điểm đã chốt trong spec Keccak; 4.4 trỏ tới bản đồ slot; S7 trỏ tới lệnh `CLEAR`; ghi chú thứ tự PRF thực tế ở 5.4. Thêm `uarch_model.py` làm mô hình tham chiếu vi kiến trúc |
| v0.4 | 2026-12-03 | Rà soát với spec khối: cờ `neq` chuyển từ `ctrl` sang `c_buf`, chỉ nối mux `KOUT` (sơ đồ ASCII 4.1, bảng 4.2, 4.3); ghi chú đường logic và đường vật lý (4.2); S7 thêm `poly_alu`; cột "Spec khối" ở 4.3 dùng tên spec hiện tại; assertion `status` thêm ngoại lệ reset (10.4) |
| v0.5 | 2026-12-04 | Tự xóa hai RAM sau reset (3.3, 3.6, S8, 9, 10.3): `busy = 1` trong 513 chu kỳ sau khi thả `rst_n`. Bỏ mục [TBD] của S8 |
| v0.6 | 2026-12-04 | Ghi các quy ước đã duyệt (O9, O13) vào mục 9, 10.4; bổ sung truy vết Alg. 19–21, Table 2; bỏ các [TBD] đã có lời giải |
| v0.7 | 2026-12-04 | Mục 10.3: tổ chức vector thành các bộ có tên, chế độ chạy và quy tắc quản lý (D36) |
| v0.8 | 2026-12-04 | P1 xong: mô hình tách thành `model/*.py`, assembler, mô hình NTT/ALU theo chu kỳ, vết từng lệnh (10.1, 12); vị trí, định dạng và cách sinh các bộ vector (10.3); ghi chỗ đáp án tính theo FIPS 203 thay vì kyber-py; mục 8 thêm hai trường hợp hệ số ≥ q trong `dk` (D37) |
| v0.9 | 2026-12-04 | Mục 4.2: RTL top (P3.1), mux chủ sở hữu, assertion T1 |
| v0.10 | 2026-12-05 | Số tổng hợp chính thức lấy từ FreePDK45 / Nangate45 (D5) |
| v0.11 | 2026-12-17 | D55: `CLEAR` và tự xóa sau reset 513 → 17 chu kỳ (xóa 32 hàng mỗi chu kỳ) |
