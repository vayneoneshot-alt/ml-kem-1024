# ML-KEM-1024 Core — Báo cáo tổng hợp và mốc hiệu năng (P5)

| Mục | Giá trị |
| :--- | :--- |
| Ngày | 2026-12-04; mục 2 làm lại 2026-12-05 với Nangate45 |
| RTL | Không đổi từ tag `m4` (commit RTL cuối: `ddef55e`, P3.1) |
| Công cụ | sv2v 0.0.13, Yosys 0.46, OpenSTA 2.0.17, Verilator 5.029, Icarus 13.0 (WSL Ubuntu 22.04) |
| Quyết định liên quan | D5 (nền tảng), D25 (không đặt mục tiêu tần số, ghi số chu kỳ làm mốc), D31 (sv2v + Yosys) |

Báo cáo này là **mốc so sánh** cho việc tối ưu sau (plan, mục "Tồn đọng tối ưu"). Số tổng hợp chính thức là số với thư viện cell Nangate45 ở mục 2: ước tính trước layout, không trễ dây, không cây clock.

---

## 1. P5.1 — Chạy lại vector trên bản sv2v

Lệnh: `scripts/run_block.sh mlkem_top --sv2v ...`. RTL được chuyển bằng sv2v thành Verilog-2005 (`build/mlkem_top/verilator_sv2v/rtl_sv2v.v`), testbench giữ nguyên, chạy trên Verilator.

| Bộ | Chế độ | Kết quả |
| :--- | :--- | :--- |
| `basic` (ACVP) | luồng liền, S5 (đảo 1 bit `c`, 3 lần mỗi Decaps), 7 lỗi cố ý | 90/90 bài khớp; 7/7 lỗi cố ý bị bắt |
| `fault` | luồng liền, S5 2 lần | 101/101 |
| `random` | luồng liền | 300/300 |
| `edge` (Wycheproof, ACVP kiểm `ek`/`dk`, CCTV) | luồng liền | 1 741/1 741 |
| `basic` | luồng ngắt quãng + reset giữa chừng | 60/60, 60 lần reset |

Mọi bài còn qua kiểm S4/S7 sau `done` (RAM, `regfile`, Keccak, `neq`, cờ bằng 0), nên tên tín hiệu bên trong bản sv2v vẫn khớp testbench.

---

## 2. P5.2 — Tổng hợp với FreePDK45 / Nangate45

Lệnh: `scripts/run_synpdk.sh mlkem_top 10`. Lần chạy: 2026-12-05, commit `0787335`.

| Mục | Giá trị |
| :--- | :--- |
| Thư viện | `NangateOpenCellLibrary_typical.lib` (typical, 1,1 V, 25 °C), không nằm trong repo |
| SHA-256 thư viện | `8d540a4d4cf6d09d27c87ad067857a9c0c2eeb023ab7a56e058cd3113db4e9b1` |
| Ràng buộc | Một clock, chu kỳ 10 ns, trễ vào/ra 0 |
| Đơn vị kGE | 1 GE = `NAND2_X1` = 0,798 µm² |

### 2.1. Tổng quát

| Chỉ số | Giá trị |
| :--- | ---: |
| Diện tích tổng | 619 249,9 µm² (776,0 kGE) |
| — RAM dựng bằng flip-flop (`poly_mem` 2 bank, `c_buf`) | 520 525,0 µm² (84 %) |
| — logic (phần còn lại) | 98 724,9 µm² (123,7 kGE) |
| Số cell, netlist làm phẳng | 443 510 |
| Flip-flop (bit) | 67 044 |
| — trong đó mảng RAM + thanh ghi dữ liệu đọc | 61 824 (= 2 × 512 × 48 + 392 × 32 + 128) |
| — còn lại (logic) | 5 220 (trong đó `regfile` 2 048) |
| Latch | 0 |
| `check` sau làm phẳng | 0 vấn đề (không có vòng tổ hợp) |
| Slack xấu nhất ở 10 ns | +6,783 ns |
| Chu kỳ nhỏ nhất ước tính | 3,217 ns (310,8 MHz) |

Nangate45 không có SRAM nên RAM thành flip-flop; trên chip thật ba RAM sẽ là macro (D11, D12), vì vậy diện tích tổng và số cell không đại diện cho chip, nên trích diện tích logic.

### 2.2. Diện tích theo khối (cả cây con, giữ phân cấp)

| Khối | µm² | kGE | % logic | Ghi chú |
| :--- | ---: | ---: | ---: | :--- |
| `keccak` | 38 843 | 48,7 | 39,3 | 1 vòng Keccak-f mỗi chu kỳ |
| `regfile` | 21 269 | 26,7 | 21,5 | 64 × 32 bit, có xóa đồng bộ |
| `poly_alu` | 21 215 | 26,6 | 21,5 | 4 `bf_unit` (mỗi cái 3 153, trong đó `mmul` 2 508) |
| `codec` | 10 624 | 13,3 | 10,8 | |
| `sample_ntt` | 2 412 | 3,0 | 2,4 | |
| `ctrl` | 1 377 | 1,7 | 1,4 | gồm ROM microcode |
| `host_if` | 876 | 1,1 | 0,9 | |
| `poly_mem`, không kể mảng RAM | 715 | 0,9 | 0,7 | 2 bank RAM: 414 632 |
| `c_buf`, không kể mảng RAM | 534 | 0,7 | 0,5 | RAM: 105 893 |
| `sample_cbd2` | 517 | 0,6 | 0,5 | |
| dây nối và mux ở top | 258 | 0,3 | 0,3 | |
| `clear_eng` | 85 | 0,1 | 0,1 | |
| **Tổng logic** | **98 725** | **123,7** | **100** | |

### 2.3. Bộ nhớ Yosys suy ra (trước khi ánh xạ)

| Khối | Bộ nhớ | Kích thước | Cổng | Ghi chú |
| :--- | :--- | :--- | :--- | :--- |
| `poly_mem` (×2 bank) | `mem` | 512 × 48 | 1R1W, đọc đồng bộ | D12 |
| `c_buf` | `mem` | 392 × 32 | 1R1W, đọc đồng bộ | D24 |
| `ctrl` | `rom` | 512 × 35 | ROM, đọc đồng bộ | Microcode, `$readmemh` |
| `poly_alu` | ROM zeta (×2) | 128 × 12 | ROM, 1 cổng đọc đồng bộ và 1 bất đồng bộ | Suy ra từ hàm `zeta_rom` |
| `keccak` | ROM hằng số vòng | 32 × 7 | ROM | Suy ra từ `keccak_rc` |
| `regfile` | `r_q` | 64 × 32 | 2 đọc tổ hợp, ghi có xóa | Có xóa đồng bộ nên thành flip-flop |

### 2.4. Đường tới hạn

**Làm phẳng (cả core): 3,186 ns dữ liệu + 0,031 ns setup = 3,217 ns**, từ thanh ghi chọn bank đọc của `poly_mem` (`r0_bank_q`), qua mux dữ liệu đọc, phép trừ `b − a` của butterfly GS trong `bf_unit`, bộ nhân 12 × 12 của `mmul` (tầng 0), tới thanh ghi `mmul.x1`. Đây là đường đọc RAM → ALU → bộ nhân trong cùng một chu kỳ.

Ứng viên rút ngắn đường (nếu sau này cần tần số cao hơn):

- Đường đọc RAM → bộ nhân trong `poly_alu`: thêm một tầng thanh ghi trước bộ nhân. Làm vậy sẽ đổi độ trễ của butterfly (`L`), phải cập nhật lịch NTT/ALU (D26) và mô hình `alu_cycle.py`.
- `codec`: Compress tổ hợp sau dữ liệu đọc RAM; đã có kế hoạch OPT1. Đường này chưa được đo riêng với Nangate45.

---

### 2.5. Tổng hợp lại ở mốc `m6` (sau OPT3.1–3.3)

Cùng lệnh, 2026-12-16. Mục 2.1–2.4 là mốc `m5`; bảng dưới so hai mốc.

| Chỉ số | `m5` | `m6` | Chênh |
| :--- | ---: | ---: | ---: |
| Diện tích logic (µm²) | 98 725 (123,7 kGE) | 113 945 (142,8 kGE) | +15 220 (+15,4 %) |
| — `keccak` | 38 843 | 52 026 | +13 183 |
| — `sample_ntt` | 2 412 | 4 606 | +2 194 |
| Diện tích tổng (µm²) | 619 250 | 634 391 | +2,4 % |
| Flip-flop | 67 044 | 68 475 | +1 431 |
| Chu kỳ nhỏ nhất ước tính | 3,217 ns (310,8 MHz) | 3,203 ns (312,2 MHz) | gần như không đổi; netlist phẳng không còn tên nên chưa xác nhận điểm đầu/cuối |
| `check`, latch | 0, 0 | 0, 0 | |

`keccak` tăng vì đệm vắt D41: 1 351 flip-flop cộng mux dịch 32 bit và mux nạp block (từ trạng thái hoặc từ kết quả vòng vừa tính). `sample_ntt` tăng vì FIFO 12 byte, 2 nhóm tách và FIFO hệ số 12 (D39, D40). Đổi lại KeyGen giảm 10 777 → 8 944 chu kỳ (−17 %); tích diện tích logic × chu kỳ KeyGen giảm khoảng 4 %.

Kiểm ở mốc: Icarus và sv2v (Verilator, Icarus) cho `sample_ntt`, `keccak`; core sau sv2v bộ `basic` có `+s5=3`; core trên Icarus bộ `basic` (`+stride=6`). Tất cả đạt.

### 2.6. Bản cuối sau OPT3 (Keccak 1 vòng), so với `m5` và `m6`

Cùng lệnh `scripts/run_synpdk.sh mlkem_top 10`, 2026-12-16 15:31, commit `e9c8629`. Cột "2 vòng" là lần tổng hợp trước đó, khi OPT3.5 (Keccak 2 vòng, D43) còn trong RTL; bản này đã bị bỏ.

| Chỉ số | `m5` | `m6` (sau OPT3.3) | 2 vòng (OPT3.1–3.6) | **Bản cuối** | Cuối so với `m5` |
| :--- | ---: | ---: | ---: | ---: | ---: |
| Diện tích logic (µm²) | 98 725 | 113 945 | 162 461 | **139 699** (175,1 kGE) | +40 974 (+41,5 %) |
| Diện tích tổng (µm²) | 619 250 | 634 391 | 682 381 | **660 198** (827,3 kGE) | +40 948 (+6,6 %) |
| Flip-flop | 67 044 | 68 475 | 68 897 | **68 890** | +1 846 |
| Số cell (netlist phẳng) | 443 510 | 460 218 | 485 380 | **480 927** | +37 417 |
| Chu kỳ nhỏ nhất ước tính | 3,217 ns | 3,203 ns | 3,173 ns | **3,306 ns** (302,5 MHz) | +0,089 ns (+2,8 %) |
| `check`, latch | 0, 0 | 0, 0 | 0, 0 | 0, 0 | |

Diện tích logic theo khối (µm²):

| Khối | `m5` | `m6` | 2 vòng | **Bản cuối** | Cuối − `m5` | Nguồn tăng |
| :--- | ---: | ---: | ---: | ---: | ---: | :--- |
| `keccak` | 38 843 | 52 026 | 82 714 | **59 859** | +21 016 | D41 đệm vắt (+13 183); D42 vắt 64 bit và D44 nạp seed (+7 832, chưa tách riêng được) |
| `poly_alu` (gồm 8 `bf_unit`) | 21 215 | — | 35 499 | **35 070** | +13 855 | D42: thêm 4 làn `bf_unit` cho `BMS` |
| `regfile` | 21 269 | — | 24 257 | **24 633** | +3 364 | D44: cổng đọc 256 bit |
| `sample_ntt` | 2 412 | 4 606 | 5 238 | **5 234** | +2 822 | D39, D40, D42 |
| `codec` | 10 624 | 10 752 | 10 563 | **10 706** | +82 | |
| `ctrl` | 1 377 | 1 387 | 1 279 | **1 283** | −94 | ROM hẹp lại còn 38 bit |
| Các khối còn lại (`host_if`, `poly_mem`, `c_buf`, `sample_cbd2`, top, `clear_eng`) | 2 985 | — | 2 911 | **2 914** | −71 | |

**Chi phí thật của Keccak 2 vòng (D43):** `keccak` 82 714 → 59 859 µm² khi bỏ, tức **22 856 µm²** (+38 %). Con số "khoảng 30 000" ghi trong D43 và trong thông điệp commit `e9c8629` là ước tính cao hơn thực tế khoảng 7 000; số đo này thay thế nó. Đường găng cũng không xấu đi nhờ 2 vòng (3,173 ns so với 3,306 ns). Bỏ 2 vòng vẫn đúng ở mức "diện tích logic": đổi lại KeyGen chậm hơn 444 chu kỳ (7 663 → 8 107, +5,8 %) và diện tích logic giảm 14 %.

**Hiệu quả diện tích × chu kỳ KeyGen** (bản cuối so với `m5`; nhỏ hơn 1 là tốt hơn):

| Cách tính | Tỉ số |
| :--- | ---: |
| Diện tích **logic** × chu kỳ KeyGen | 1,064 (xấu hơn 6,4 %) |
| Diện tích **tổng** (cả RAM flip-flop) × chu kỳ KeyGen | 0,802 (tốt hơn 19,8 %) |

Diện tích logic tăng nhanh hơn số chu kỳ giảm (+41,5 % so với −24,8 %). Tính cả RAM, vốn chiếm 79 % diện tích tổng và gần như không đổi, thì OPT3 có lợi. Trên chip thật RAM là macro SRAM nhỏ hơn nhiều, nên kết luận nằm ở giữa hai con số trên.

**Đường tới hạn:** 3,306 ns, dài hơn `m5` 0,089 ns. Netlist làm phẳng không còn tên nên chưa xác định được điểm đầu và cuối; chưa rõ do `poly_alu` có thêm 4 làn hay do chỗ khác. Đã định vị ở mục 2.7 và rút ngắn bằng OPT2 ở mục 2.8.

### 2.7. Định vị đường tới hạn bằng tổng hợp giữ phân cấp (`m7`)

`scripts/run_synhier.sh mlkem_top 10 40`, 2026-12-16 17:32, commit `ab3c862`. Cùng thư viện và `abc -D 10000` như `synpdk`, nhưng giữ phân cấp và đặt tên cell bằng `autoname`. Chu kỳ nhỏ nhất ở bản này là **3,522 ns** (bản làm phẳng chính thức: 3,306 ns); chỉ dùng để định vị, không thay số chính thức.

**Kết quả.** Cả 40 đường xấu nhất (slack 6,478 đến 6,94 ns, tức 3,06 đến 3,52 ns) cùng một họ: `u_alu/pc[0]` hoặc `u_alu/op_q` → các bit `x1` của `u_alu/g_lane[n].u_bf/u_mmul`. Đường xấu nhất (lane 2) gồm ba đoạn:

| Đoạn | Từ → tới (ns) | Độ dài (ns) | Nội dung |
| :--- | :--- | ---: | :--- |
| Chọn toán hạng | 0 → 1,37 | 1,37 | Khoảng 0,8 ns là chuỗi 9 `BUF_X1` mắc nối tiếp (fanout 10, trông như cây đệm cho tín hiệu chọn), rồi `MUX2`, rồi chuỗi `AOI21`/`OAI21` xen kẽ khớp với `madd` của Karatsuba (`lb[2] = madd(b0, b1)`, `mk_poly_alu.sv` dòng 276) |
| `bf_unit` (nối `y`) | 1,37 → 2,14 | 0,77 | Chuỗi `AOI21`/`OAI21` xen kẽ, dạng cộng/trừ modulo |
| `mmul` (nhân 12 × 12 và rút gọn) | 2,14 → 3,49 | 1,35 | Tới `x1` (cộng 0,03 ns setup ra 3,52) |

Ba đoạn gần bằng nhau (39 %, 22 %, 39 % của 3,49 ns). Đường này không bắt đầu từ cổng đọc RAM như ghi ở mục 2.4 (`m5`) mà từ thanh ghi điều khiển `pc[0]` của `poly_alu`; RAM chỉ vào qua mux `fw`/`gw`. Họ đường này là nhánh BaseMul (Karatsuba) của `BMS`/`BMM`.

**Họ đường kế tiếp (chạy lại với 3 000 đường, 17:46).** Chu kỳ nhỏ nhất ước tính theo từng họ (bản giữ phân cấp):

| Họ (điểm đầu → điểm cuối) | Số đường | Chu kỳ lớn nhất (ns) | Ghi chú |
| :--- | ---: | ---: | :--- |
| `u_alu/pc`, `op_q` → `mmul.x1` | 110 | 3,522 | Họ đã phân tích ở trên |
| `u_alu/op_q` → `u_poly_mem/.../rdata` | 96 | 2,856 | Logic phát địa chỉ/hazard của `poly_alu` (~1,3 ns, qua `ph_q`, `si_valid`, `r0_w`), mux địa chỉ đọc `poly_mem` (~0,5 ns), rồi cây mux đọc của RAM flip-flop (~1,0 ns) |
| `u_poly_mem/r0_bank_q` → `u_codec/buf_q` | 75 | 2,819 | Qua `r0_data`, rồi chuỗi tổ hợp trong `codec` (~2,2 ns, Compress/đóng gói) |
| `u_alu/op_q` → `u_poly_mem/.../mem` (ghi RAM) | 2 719 | 2,537 | Chiếm gần hết 3 000 đường; còn kéo dài dưới 2,525 ns |

Nghĩa là: dù OPT2 đưa họ `mmul` xuống dưới 2,2 ns, bản giữ phân cấp vẫn kẹt ở khoảng **2,86 ns** do đường phát địa chỉ → đọc RAM, rồi 2,82 ns ở `codec` (OPT1 nhắm vào họ này, nhưng chưa đo riêng trước đây). Tức OPT2 một mình thu được tối đa khoảng 3,52 → 2,86 ns (khoảng 19 %, và khoảng 2,7 ns theo hệ số của bản làm phẳng); muốn xuống gần 2,2 ns phải xử lý cả ba họ. Đây là số bản giữ phân cấp, chưa kiểm bằng bản làm phẳng.

**Thử nhân bản `pc0.p` (2026-12-16, đã bỏ).** `pc[0][7]` (bit `p`) là điểm đầu của họ `mmul` và lái khoảng 240 tải (mux `fw`, `gw`, chọn `a0..b1`, cho phép chốt `gq`/`fq`); nó qua chuỗi 9 `BUF_X1` nối tiếp (~0,8 ns). Thử thay bằng 20 bản sao, mỗi bản lái 12 tải, đo bằng `synhier poly_alu` (kết quả trong `poly_alu` đại diện cho họ này vì đường nằm gọn trong `poly_alu`):

| Cách | Chu kỳ nhỏ nhất (ns) | Diện tích (µm²) |
| :--- | ---: | ---: |
| Gốc | 3,322 | 38 388 |
| 20 flip-flop cùng `always_ff`, có `(* keep *)` | 3,617 | không đo |
| 20 `mk_dup_ff` (`keep_hierarchy`) | 3,376 | 39 375 (+2,6 %) |

Hai điều rút ra:
- Yosys gộp hết bản sao về một flip-flop (`opt_merge`) ngay cả khi có `(* keep *)` trên khai báo hoặc trên khối `always`; chỉ module `keep_hierarchy` mới giữ được bản sao, và khi đó chuỗi `BUF` biến mất.
- Dù vậy chu kỳ **không tốt hơn** (+0,054 ns): ABC bỏ chuỗi đệm nhưng dựng phép cộng `madd` của Karatsuba dài hơn (khoảng 0,8 ns thay vì 0,5 ns). Diện tích tăng nhiều hơn 20 flip-flop (khoảng +1 000 µm², trong đó 20 flip-flop chỉ cỡ 100 µm²). Đổi `abc -D` (10, 2,5, 1,8 ns) cho cùng một netlist ở cả hai bản, nên ABC trong flow này không chạy theo ràng buộc thời gian và mỗi thay đổi nhỏ về cấu trúc có thể đẩy đường găng đi chỗ khác.

Kết luận: nhân bản không mang lại lợi ích ở flow này; đã hoàn lại RTL (không commit). Muốn rút ngắn đường phải cắt bằng thanh ghi (OPT2), không phải giảm fanout.

### 2.8. Sau OPT2 (`L_MM` = 3, D45)

Cùng lệnh `scripts/run_synpdk.sh mlkem_top 10`, 2026-12-16 18:24, cây làm việc sau OPT2 (chưa commit; trên `ab3c862`). Bản `m7` là cột so.

| Chỉ số | `m7` | **Sau OPT2** | Thay đổi |
| :--- | ---: | ---: | ---: |
| Chu kỳ nhỏ nhất ước tính | 3,306 ns (302,5 MHz) | **2,969 ns (336,8 MHz)** | −10,2 % |
| Diện tích logic | 139 699 µm² (175,1 kGE) | **141 665 µm² (177,5 kGE)** | +1,4 % |
| Diện tích tổng | 660 198 µm² (827,3 kGE) | **662 204 µm² (829,8 kGE)** | +0,3 % |
| Flip-flop | 68 890 | **69 333** | +443 |
| Số cell (netlist phẳng) | 480 927 | **484 204** | +0,7 % |
| `check`, latch | 0, 0 | 0, 0 | |
| KeyGen (trung bình, chu kỳ) | 8 107 | **8 195** | +1,1 % |
| Thời gian KeyGen (chu kỳ × chu kỳ nhỏ nhất) | 26,80 µs | **24,33 µs** | −9,2 % |

Mức tăng flip-flop gồm 8 làn × 24 bit (thanh ghi đầu vào `ai`, `bi`) = 192, và phần còn lại do độ trễ `L` tăng thêm một tầng cho các hàng đợi (`dq` trong `bf_unit`, `c1d`, `dd`, `bp`, `pc`).

**Họ đường dài nhất sau OPT2** (`synhier`, 3 000 đường, bản giữ phân cấp, chu kỳ nhỏ nhất 2,771 ns; trước OPT2 là 3,522 ns):

| Họ | Chu kỳ lớn nhất (ns) |
| :--- | ---: |
| `u_poly_mem/r0_bank_q` → `u_codec/buf_q` | 2,771 |
| `u_alu/same_q` → `u_poly_mem/.../rdata` (phát địa chỉ đọc RAM) | 2,701 |
| `u_alu/.../u_mmul/x2` → `u_poly_mem/.../mem` (sau bộ nhân, ghi RAM) | 2,581 |

Họ `mmul.x1` (đường cũ 3,52 ns) không còn trong 3 000 đường xấu nhất (dưới 2,56 ns). Nên đường dài nhất giờ là `codec`: `r0_bank_q` → mux dữ liệu đọc → chuỗi tổ hợp trong `codec` tới `buf_q`. Đó là việc của OPT1. Kế đó là đường đọc RAM (không đổi từ trước, 2,86 → 2,70 ở hai lần chạy khác nhau).

Bản giữ phân cấp (2,771 ns) đi nhanh hơn bản làm phẳng (2,969 ns), ngược với trước OPT2 (3,522 và 3,306). Điều này cho thấy dao động của ABC giữa hai flow cỡ 0,2 ns; chỉ lấy số làm phẳng làm số chính thức.

**Kiểm chức năng:** lint sạch; `mmul` (11 082 241 cặp × 4 độ trễ), `bf_unit` (LAT 0..3), `poly_alu` khớp vết `alu_cycle.py` từng chu kỳ (L = 3) và kyber-py, 5 bài lỗi cố ý bị bắt; core qua 2 148 bài (`basic`, `random`, `fault`, `edge`) trên Verilator RTL gốc. Chưa chạy Icarus và bản sv2v.

### 2.9. Sau OPT1 (`codec`, D46)

Cùng lệnh `scripts/run_synpdk.sh mlkem_top 10`, 2026-12-17 13:13, cây làm việc sau OPT1 (chưa commit; trên `5fbc000`). Bản `m8` (OPT2) là cột so.

| Chỉ số | `m8` | **Sau OPT1** | Thay đổi |
| :--- | ---: | ---: | ---: |
| Chu kỳ nhỏ nhất ước tính | 2,969 ns (336,8 MHz) | **2,611 ns (383,0 MHz)** | −12,1 % |
| Diện tích logic | 141 665 µm² (177,5 kGE) | **144 058 µm² (180,5 kGE)** | +1,7 % |
| Diện tích tổng | 662 204 µm² (829,8 kGE) | **664 713 µm² (833,0 kGE)** | +0,4 % |
| Flip-flop | 69 333 | **69 479** | +146 |
| Số cell (netlist phẳng) | 484 204 | **477 873** | −1,3 % |
| `check`, latch | 0, 0 | 0, 0 | |
| KeyGen (trung bình, chu kỳ) | 8 195 | **7 082** | −13,6 % |
| Thời gian KeyGen (chu kỳ × chu kỳ nhỏ nhất) | 24,33 µs | **18,49 µs** | −24,0 % |

146 flip-flop thêm gồm 96 bit `BUF` (80 → 176), 48 bit `y_q`, 1 bit `v_q` và 1 bit `cnt`. Module `codec` sau OPT1 là 12 436 µm² (15,6 kGE, `area_hier.txt`). Số cell cả core giảm dù logic tăng: ABC dựng lại phần khác của netlist phẳng, đúng như dao động đã thấy ở mục 2.7.

**Họ đường dài nhất sau OPT1** (`synhier`, 3 000 đường, bản giữ phân cấp, chu kỳ nhỏ nhất 2,654 ns; sau OPT2 là 2,771 ns):

| Họ | Chu kỳ lớn nhất (ns) | Số đường trong 3 000 |
| :--- | ---: | ---: |
| `u_alu/op_q` → `u_poly_mem/.../rdata` (phát địa chỉ đọc RAM) | 2,654 | 96 |
| `u_alu/.../u_mmul/t2` → `u_poly_mem/.../mem` (sau bộ nhân, ghi RAM) | 2,534 | 2 904 |

Họ `codec` (`r0_bank_q` → `buf_q`, 2,771 ns trước OPT1) không còn trong 3 000 đường xấu nhất (dưới 2,52 ns). Hai họ còn lại đều đi qua RAM bằng flip-flop của `poly_mem`: đường đọc (chọn địa chỉ → mux đọc 512 từ) và đường ghi (kết quả `mmul` → mux ghi). Đây là việc tiếp theo nếu còn tối ưu xung nhịp; với SRAM macro thật (mục 5 của `04_Toi_Uu`) hai đường này sẽ khác hẳn.

**Kiểm chức năng:** lint sạch; `codec` khối (44 148 kiểm, 539 bài, 3 bài lỗi cố ý bị bắt), số chu kỳ bằng nhau cho mọi dữ liệu cùng `cop` (C5); core qua 2 148 bài (`basic`, `random`, `fault`, `edge`), `basic +rand +rst_test`, `random +rand`, `fault +s5=2` và `kat1000` (4 000 bài) trên Verilator RTL gốc. Chưa chạy Icarus và bản sv2v.

### 2.10. Sau OPT-RAM (cổng RAM của `poly_alu` có thanh ghi, D47)

Cùng lệnh `scripts/run_synpdk.sh mlkem_top 10`, 2026-12-17, cây làm việc trên `7962d70` (`m9`).

| Chỉ số | `m9` (OPT1) | **Sau OPT-RAM** | Thay đổi |
| :--- | ---: | ---: | ---: |
| Chu kỳ nhỏ nhất ước tính | 2,611 ns (383,0 MHz) | **2,179 ns (458,9 MHz)** | −16,5 % |
| Diện tích logic | 144 058 µm² (180,5 kGE) | **141 244 µm² (177,0 kGE)** | −2,0 % |
| Diện tích tổng | 664 713 µm² (833,0 kGE) | **661 676 µm² (829,2 kGE)** | −0,5 % |
| Flip-flop | 69 479 | **69 713** | +234 |
| Số cell (netlist phẳng) | 477 873 | **479 615** | +0,4 % |
| KeyGen (trung bình, chu kỳ) | 7 082 | **7 178** | +1,4 % |
| Thời gian KeyGen | 18,49 µs | **15,64 µs** | −15,4 % |

Diện tích logic giảm dù thêm 234 flip-flop: Compress của `codec` viết lại thành một phép nhân hằng 12 × 22 bit (trước là 23 × 22 bit sau mux theo `d`).

Diễn biến: lần chạy đầu chỉ có thanh ghi ở cổng `poly_alu` cho 2,631 ns (làm phẳng), 2,505 ns (giữ phân cấp), vì đường dài nhất chuyển sang ba họ khác cùng khoảng 2,45–2,5 ns: `op_q` → `si_ready` → `sample_ntt` (chuỗi đệm fanout của giải mã `op_q`), dữ liệu RAM → Compress → `y_q` của codec, và `cop_q` của codec → địa chỉ đọc RAM (qua `r0_en` trong mux chọn địa chỉ). Sửa cả ba (D47) mới ra số trên.

**Họ đường dài nhất sau OPT-RAM** (`synhier`, 3 000 đường, giữ phân cấp, 2,283 ns): `cop_q` của codec → ghi RAM (1 455 đường) và → `keccak.sqb_q` (1 292), `mmul.x2` → `w0_data`/`w1_data` và các thanh ghi BaseMul, chọn toán hạng BaseMul (`pc`, `op_q`) → `mmul.bi`.

**Kiểm chức năng:** lint sạch; `poly_alu` khớp vết `alu_cycle.py` từng chu kỳ (`RQ` = `WQ` = 1, 72 bài) và kyber-py, 5 bài lỗi cố ý; `codec`, `poly_mem` khối kèm lỗi cố ý; core `--neg` (7 bài) và `basic`, `basic +rand +rst_test`, `edge`, `fault`, `fault +s5=2`, `random`, `random +rand`, `kat1000`. Chưa chạy Icarus và bản sv2v.

### 2.11. Sau radix-4 (D48) và thanh ghi toán hạng BaseMul (D49)

Cùng lệnh `scripts/run_synpdk.sh mlkem_top 10`, 2026-12-17.

| Chỉ số | `m9` (OPT1) | `m10` (OPT-RAM, D47) | Radix-4 (D48) | **Radix-4 + D49** |
| :--- | ---: | ---: | ---: | ---: |
| Chu kỳ nhỏ nhất, làm phẳng | 2,611 ns | 2,179 ns | 2,279 ns | **2,265 ns (441,5 MHz)** |
| Chu kỳ nhỏ nhất, giữ phân cấp | 2,654 ns | 2,283 ns | 2,360 ns | **2,175 ns** |
| Diện tích logic | 180,5 kGE | 177,0 kGE | 180,2 kGE | **181,4 kGE** (144 772 µm²) |
| Diện tích tổng | 833,0 kGE | 829,2 kGE | 832,3 kGE | **833,8 kGE** |
| Flip-flop | 69 479 | 69 713 | 70 034 | **70 189** |
| KeyGen (chu kỳ) | 7 082 | 7 178 | 6 226 | **6 242** |
| Encaps (chu kỳ) | 8 422 | 8 551 | 7 295 | **7 315** |
| Decaps (chu kỳ) | 11 663 | 11 843 | 9 955 | **9 979** |
| Thời gian KeyGen | 18,49 µs | 15,64 µs | 14,19 µs | **14,14 µs** |

So với `m9`: xung nhịp −13,3 %, KeyGen −11,9 % chu kỳ, thời gian KeyGen −23,5 %. Bản `m10` có xung nhịp tốt hơn bản cuối 0,086 ns; radix-4 thêm mux ở đầu vào làn `bf_unit` và D49 chỉ lấy lại một phần ở bản làm phẳng (bản giữ phân cấp thì tốt hơn `m10`). Dao động giữa hai flow của ABC cỡ 0,1–0,2 ns (mục 2.7).

**Đường xấu nhất bản làm phẳng** (tên lấy từ `netlist.v`): `u_poly_mem.r0_bank_q` → mux dữ liệu đọc (khoảng 0,6 ns chuỗi `BUF_X1` do fanout) → Compress của codec → `u_codec.y_q`, 2,226 ns dữ liệu. **Họ đường bản giữ phân cấp** (2,175 ns): `cop_q` của codec → `keccak.sqb_q` (1 344 đường), `mmul.t2` → `w0_data`/`w1_data` (2,03–2,08 ns), `r0_bank_q` → `codec.y_q` (2,04 ns). Không còn họ nào nổi trội; muốn xuống dưới khoảng 2,1 ns phải xử lý nhiều họ cùng lúc.

**Kiểm chức năng:** lint sạch; `poly_alu` khớp vết `alu_cycle.py` (lịch radix-4, `BQ` = 1) từng chu kỳ và kyber-py, 5 bài lỗi cố ý; core `--neg` và `basic`, `basic +rand +rst_test`, `edge`, `fault`, `fault +s5=2`, `random`, `random +rand`, `kat1000` (4 000 bài). Chưa chạy Icarus và bản sv2v.

### 2.12. Sau bước A + B (D50)

Cùng lệnh `scripts/run_synpdk.sh mlkem_top 10`, 2026-12-17.

| Chỉ số | `m11` | **Sau A + B** | Thay đổi |
| :--- | ---: | ---: | ---: |
| Chu kỳ nhỏ nhất, làm phẳng | 2,265 ns (441,5 MHz) | **2,027 ns (493,3 MHz)** | −10,5 % |
| Chu kỳ nhỏ nhất, giữ phân cấp | 2,175 ns | **2,076 ns** | −4,6 % |
| Diện tích logic | 144 772 µm² (181,4 kGE) | **145 903 µm² (182,8 kGE)** | +0,8 % |
| Diện tích tổng | 833,8 kGE | **835,2 kGE** | +0,2 % |
| Flip-flop | 70 189 | **70 196** | +7 |
| KeyGen, Encaps, Decaps (chu kỳ) | 6 242, 7 315, 9 979 | **không đổi** | |
| Thời gian KeyGen | 14,14 µs | **12,65 µs** | −10,5 % |

**Bước A:** `poly_mem.r0_bank_q` lái khoảng 108 tải qua chuỗi khoảng 10 `BUF_X1` nối tiếp (đếm trên `netlist.v` của `m11`). 4 bản sao (`mk_dup_ff`, `keep_hierarchy`), mỗi bản lái một hệ số. **Bước B:** `ci_ready` của codec chốt sẵn từ trạng thái kế tiếp.

`summary.txt` lần chạy này ghi 140 385 flip-flop vì script cộng cả phần từng module lẫn phần tổng `design hierarchy` khi netlist có module con; đã sửa script, số đúng là 70 196.

**Đường xấu nhất** (cả hai flow): `u_alu.g_lane[1].u_bf.u_mmul.t2` → `u_alu.w0_data` (1,988 ns dữ liệu, làm phẳng): đuôi Barrett (`t·q`, trừ, so sánh) → `madd`/`msub` của butterfly → mux ghi. Kế đó (giữ phân cấp): `mmul.t2` → `w1_data`, `c0b_q` (2,01–2,03 ns), rồi `cop_q` của codec → ghi RAM (1,95 ns). Họ codec → `keccak` (2,175 ns ở `m11`) và `r0_bank_q` → Compress không còn đứng đầu.

**Kiểm chức năng:** lint sạch; `poly_mem`, `poly_alu`, `clear_eng`, `codec` khối kèm lỗi cố ý (số chu kỳ codec không đổi); core `--neg` và 8 bộ (kể cả `kat1000`), số chu kỳ từng bài giống `m11`. Chưa chạy Icarus và bản sv2v.

### 2.13. Sau sampler 9 B (D51)

Cùng lệnh `scripts/run_synpdk.sh mlkem_top 10`, 2026-12-17.

| Chỉ số | `m12` | **Sau sampler 9 B** | Thay đổi |
| :--- | ---: | ---: | ---: |
| Chu kỳ nhỏ nhất, làm phẳng | 2,027 ns | **2,026 ns (493,6 MHz)** | 0 |
| Chu kỳ nhỏ nhất, giữ phân cấp | 2,076 ns | **2,089 ns** | +0,6 % (dao động ABC) |
| Diện tích logic | 145 903 µm² (182,8 kGE) | **147 745 µm² (185,1 kGE)** | +1,3 % |
| Diện tích tổng | 835,2 kGE | **837,5 kGE** | +0,3 % |
| Flip-flop | 70 196 | **70 277** | +81 |
| `sample_ntt` (giữ phân cấp) | 5 234 µm² | **7 055 µm²** | +35 % |
| KeyGen, Encaps, Decaps (chu kỳ) | 6 242, 7 315, 9 979 | **5 740, 6 814, 9 478** | −8,0 / −6,9 / −5,0 % |
| Thời gian KeyGen | 12,65 µs | **11,63 µs** | −8,1 % |

**Lần tổng hợp đầu** cho 2,172 ns (giữ phân cấp 2,135 ns), logic 186,6 kGE: đường xấu nhất bản làm phẳng là `u_sntt.act_q` → `u_sntt.cf_q` (2,133 ns dữ liệu) qua vòng chèn hệ số tuần tự 6 tầng; bản giữ phân cấp thêm họ 192 đường `cfcnt_q` → `cf_q`. Viết lại phần chèn song song (D51) thì `sample_ntt` ra khỏi danh sách 3 000 đường xấu nhất.

**Đường xấu nhất:** làm phẳng `u_alu.g_lane[0].u_bf.u_mmul.x2` → `u_alu.w0_data` (1,988 ns dữ liệu); giữ phân cấp `u_codec/cop_q` → ghi RAM (2,050 ns; 1,95 ns ở `m12`, logic không đổi).

**Kiểm chức năng:** lint sạch; `sample_ntt` khối kèm lỗi cố ý (một đa thức 65..269 chu kỳ, đọc thừa tối đa 4 word); core `--neg` và 8 bộ (kể cả `kat1000`). `BMS` mỗi KeyGen 2 167,3 → 1 667,5, giảm đúng bằng mô hình. Chưa chạy Icarus và bản sv2v.

### 2.14. Sau Keccak 2 vòng (D52) và bước C mở rộng (D53)

Cùng lệnh `scripts/run_synpdk.sh mlkem_top 10`, 2026-12-17.

| Chỉ số | `m13` | Chỉ D52 (làm phẳng) | **D52 + D53** | Thay đổi so với `m13` |
| :--- | ---: | ---: | ---: | ---: |
| Chu kỳ nhỏ nhất, làm phẳng | 2,026 ns | 2,141 ns | **1,863 ns (536,8 MHz)** | −8,0 % |
| Chu kỳ nhỏ nhất, giữ phân cấp | 2,089 ns | — | **1,957 ns** | −6,3 % |
| Diện tích logic | 185,1 kGE | 213,4 kGE | **215,6 kGE (172 019 µm²)** | +16,5 % |
| Diện tích tổng | 837,5 kGE | 865,7 kGE | **867,6 kGE** | +3,6 % |
| Flip-flop | 70 277 | 70 284 | **70 709** | +432 |
| `keccak` (giữ phân cấp) | 59 979 µm² | 82 943 µm² | **82 281 µm²** | +37 % |
| KeyGen, Encaps, Decaps (chu kỳ) | 5 740, 6 814, 9 478 | 5 256, 6 318, 8 839 | **5 320, 6 394, 8 943** | −7,3 / −6,2 / −5,6 % |
| Thời gian KeyGen | 11,63 µs | — | **9,91 µs** | −14,8 % |
| Thời gian Encaps, Decaps | 13,81, 19,20 µs | — | **11,91, 16,66 µs** | −13,7 / −13,2 % |

Cột "chỉ D52" là bản làm phẳng chạy trước khi thêm D53 (bản giữ phân cấp của lần đó bị dừng vì đọc phải mã đã sửa thêm). Khi gộp, Keccak và `sample_ntt` không có đường nào ≥ 1,8 ns.

**Đường xấu nhất:** làm phẳng `u_codec.cop_q[1]` → `u_poly_mem` (dữ liệu ghi, qua mux Decompress của codec; 1,832 ns dữ liệu). Giữ phân cấp `u_alu/is_bms` (cờ lệnh, fanout lớn qua chuỗi đệm) → mux đầu vào làn → `g_d.dq` (1,918 ns), kế đó `is_bms` → `mmul.bi`, rồi `poly_mem` → `codec y_q`.

**Kiểm chức năng:** lint sạch; `keccak`, `mmul`, `bf_unit` (thêm bản `LAT` = 4), `poly_alu` (vết sinh lại với `L_MM` = 4), `codec` khối kèm lỗi cố ý; core `--neg` (điểm reset của `+neg_ram`, `+neg_clean` dời 5000 → 3000) và 8 bộ (kể cả `kat1000`). Chưa chạy Icarus và bản sv2v.

### 2.15. Sau đợt xung nhịp D54

Cùng lệnh `scripts/run_synpdk.sh mlkem_top 10`, 2026-12-17.

| Chỉ số | `m14` | Lần đầu (thanh ghi trước Compress) | **D54** | Thay đổi so với `m14` |
| :--- | ---: | ---: | ---: | ---: |
| Chu kỳ nhỏ nhất, làm phẳng | 1,863 ns | 2,191 ns | **1,787 ns (559,6 MHz)** | −4,1 % |
| Chu kỳ nhỏ nhất, giữ phân cấp | 1,957 ns | 2,159 ns | **1,760 ns** | −10,1 % |
| Diện tích logic | 215,6 kGE | 216,4 kGE | **217,5 kGE (173 595 µm²)** | +0,9 % |
| Diện tích tổng | 867,6 kGE | 868,6 kGE | **870,0 kGE** | +0,3 % |
| Flip-flop | 70 709 | 70 919 | **71 047** | +338 |
| KeyGen, Encaps, Decaps (chu kỳ) | 5 320, 6 394, 8 943 | 5 332, 6 404, 8 961 | **5 332, 6 404, 8 961** | +12 / +10 / +18 |
| Thời gian KeyGen | 9,91 µs | — | **9,53 µs** | −3,9 % |

**Lần đầu** đặt thanh ghi `rq` trước Compress: đường `rq` → Compress → `y_q` dài 2,16 ns, xung nhịp tệ đi. Tách Compress hai tầng (nhân hằng → `mq`, rồi dịch/cộng/chọn bit) thì hết.

**Đường xấu nhất:** làm phẳng `u_poly_mem.g_sel[3].u_r0` (bản sao chọn bank) → mux đọc → nhân hằng của Compress → `u_codec.mq` (1,756 ns dữ liệu). Giữ phân cấp: `u_sntt/cfcnt_q` → `cf_q` 1,760, `u_ctrl/ir_q` → ghi/đọc RAM 1,71, RAM → `codec mq` 1,65, rồi đuôi `mmul` → `w0_data`, bộ nhân 12 × 12 và `ctrl ir_q` → `keccak sqb_q` (1,58–1,60).

**Kiểm chức năng:** lint sạch; `poly_alu`, `codec`, `keccak`, `clear_eng`, `poly_mem` khối kèm lỗi cố ý (codec mỗi lệnh +1 chu kỳ); core `--neg` và 8 bộ (kể cả `kat1000`). Chưa chạy Icarus và bản sv2v.

### 2.16. Sau `CLEAR` 32 hàng mỗi chu kỳ (D55)

Cùng lệnh `scripts/run_synpdk.sh mlkem_top 10`, 2026-12-17.

| Chỉ số | `m15` | **D55** | Thay đổi |
| :--- | ---: | ---: | ---: |
| Chu kỳ nhỏ nhất, làm phẳng | 1,787 ns | **1,691 ns (591,4 MHz)** | −5,4 % |
| Chu kỳ nhỏ nhất, giữ phân cấp | 1,760 ns | **1,752 ns** | −0,5 % |
| Diện tích logic | 217,5 kGE | **219,5 kGE (175 190 µm²)** | +0,9 % |
| Diện tích bộ nhớ | 652,5 kGE | **652,9 kGE** | +0,1 % |
| Diện tích tổng | 870,0 kGE | **872,4 kGE** | +0,3 % |
| Flip-flop | 71 047 | **71 042** | −5 |
| KeyGen, Encaps, Decaps (chu kỳ) | 5 332, 6 404, 8 961 | **4 836, 5 908, 8 465** | −9,3 / −7,7 / −5,5 % |
| Thời gian KeyGen / Encaps / Decaps | 9,53 / 11,44 / 16,01 µs | **8,18 / 9,99 / 14,31 µs** | −14,2 / −12,7 / −10,6 % |

Bank `poly_mem` 207 356 → 207 599 µm², `c_buf` 105 940 → 105 794 µm²: cổng xóa nhóm gần như không tốn vì dữ liệu ghi 0 dùng chung, mỗi hàng chỉ thêm điều kiện cho phép.

**Đường xấu nhất:** làm phẳng `u_sntt.bcnt_q` → `u_sntt.cf_q` (1,652 ns dữ liệu). Giữ phân cấp: `ctrl ir_q`/`st_q` → RAM, `sample_ntt cfcnt_q` → `cf_q`, RAM → `codec mq`.

**Kiểm chức năng:** lint sạch; `clear_eng`, `poly_mem`, `c_buf`, `ctrl` khối kèm lỗi cố ý (số chu kỳ xóa theo `CLEAR_LEN`); core `--neg` và 8 bộ (kể cả `kat1000`). Chưa chạy Icarus và bản sv2v.

## 3. P5.3 — Số chu kỳ mỗi op (mốc D25)

Đo trên Verilator, RTL gốc, luồng liền (`in_valid = 1` khi có dữ liệu, `out_ready = 1`). Số chu kỳ tính từ chu kỳ `T` có `start` tới chu kỳ `done` (`done − T`). Dữ liệu: bộ `basic`, `random`, `fault`, `edge` (2 148 bài; bản trước ghi nhầm 2 735).

| Op | Trường hợp | Số bài | Nhỏ nhất | Lớn nhất | Trung bình |
| :--- | :--- | ---: | ---: | ---: | ---: |
| KeyGen | | 387 | 10 702 | 10 875 | 10 777 |
| Encaps | `ek` hợp lệ | 266 | 11 377 | 11 554 | 11 453 |
| Encaps | `ek` sai modulus (`status = 1`) | 1 169 | 1 225 | 1 225 | 1 225 |
| Decaps | `dk` hợp lệ (`c` đúng hoặc sai) | 309 | 14 574 | 14 751 | 14 649 |
| Decaps | `dk` sai hash (`status = 2`) | 12 | 2 353 | 2 353 | 2 353 |
| `op` 3..7 | `status = 3` | 5 | 2 | 2 | 2 |

Số chu kỳ chỉ dao động theo `SampleNTT` (từ chối mẫu, phụ thuộc ρ công khai, S6). Với cùng một khóa, Decaps có cùng số chu kỳ dù `c` đúng hay sai (S5, P4.2). Luồng ngắt quãng làm số chu kỳ tăng theo host (S6).

Bảng trên là RTL ở mốc `m5`. Các bước tối ưu chuỗi sinh Â (OPT3, plan) đo lại ở mục 3.2.

### 3.2. Theo từng bước OPT3 (tối ưu chuỗi sinh Â)

Cùng cách đo, 2 148 bài. "Mô hình" là dự đoán của `model/xof_cycle.py` cho trung bình WAIT của `BMS` trên bộ `basic` (KeyGen), so với `+prof` của RTL.

| Bước | KeyGen | Encaps (`ek` hợp lệ) | Decaps (`dk` hợp lệ) | `BMS` KeyGen: mô hình / RTL |
| :--- | :--- | :--- | :--- | :--- |
| `m5` | 10 702–10 875 (10 777) | 11 377–11 554 (11 453) | 14 574–14 751 (14 649) | 4 431,1 / 4 431,1 |
| OPT3.1: FIFO byte 12 B (D39) | 10 055–10 197 (10 115) | 10 730–10 879 (10 791) | 13 927–14 075 (13 987) | 3 770,4 / 3 770,4 |
| OPT3.2: sampler 6 B/chu kỳ (D40) | 9 621–9 700 (9 645) | 10 297–10 395 (10 320) | 13 494–13 592 (13 517) | 3 303,2 / 3 303,2 |
| OPT3.3: đệm block vắt (D41) | 8 934–8 969 (8 944) | 9 609–9 644 (9 620) | 12 806–12 841 (12 816) | 2 607,0 / 2 607,0 |
| OPT3.4: vắt 64 bit + BMS 1 word/chu kỳ (D42) | 8 406–8 482 (8 443) | 9 081–9 157 (9 118) | 12 278–12 354 (12 314) | 2 103,3 / 2 103,3 |
| OPT3.5: Keccak 2 vòng/chu kỳ (D43, **đã bỏ**) | 7 962–8 038 (7 999) | 8 625–8 701 (8 662) | 11 678–11 754 (11 714) | 1 911,3 / 1 911,3 |
| OPT3.6: lệnh gộp `SEED` (D44), còn Keccak 2 vòng | 7 626–7 702 (7 663) | 8 275–8 351 (8 312) | 11 328–11 404 (11 364) | 1 895,3 / 1 895,3 |
| **Bản cuối: OPT3.1–3.4 + 3.6, Keccak 1 vòng** | **8 070–8 146 (8 107)** | **8 731–8 807 (8 768)** | **11 928–12 004 (11 964)** | 2 087,3 / 2 087,3 |
| **OPT2: `L_MM` = 3 (D45)** | **8 158–8 234 (8 195)** | **8 839–8 915 (8 876)** | **12 080–12 156 (12 116)** | — (chưa đo lại) |
| **OPT1: `codec` `BUF` 176 + thanh ghi sau Compress (D46)** | **7 045–7 121 (7 082)** | **8 385–8 461 (8 422)** | **11 627–11 703 (11 663)** | — (BMS không đổi) |
| **OPT-RAM: cổng RAM `poly_alu` có thanh ghi (D47)** | **7 141–7 217 (7 178)** | **8 514–8 590 (8 551)** | **11 807–11 883 (11 843)** | — |
| **Radix-4 (D48)** | **6 189–6 265 (6 226)** | **7 258–7 334 (7 295)** | **9 919–9 995 (9 955)** | — |
| **Radix-4 + thanh ghi toán hạng BaseMul (D49)** | **6 205–6 281 (6 242)** | **7 278–7 354 (7 315)** | **9 943–10 019 (9 979)** | — |
| **Sampler 9 B/chu kỳ (D51)** | **5 724–5 765 (5 740)** | **6 797–6 838 (6 814)** | **9 462–9 503 (9 478)** | 1 683,5 / 1 667,5 |
| **Keccak 2 vòng (D52)** | **5 249–5 271 (5 256)** | **6 310–6 332 (6 318)** | **8 831–8 853 (8 839)** | — / 1 436,5 |
| **+ `L_MM` = 4 (D53)** | **5 313–5 335 (5 320)** | **6 386–6 408 (6 394)** | **8 935–8 957 (8 943)** | — / 1 468,5 |
| **Đợt xung nhịp D54 (codec +1 mỗi lệnh)** | **5 325–5 347 (5 332)** | **6 396–6 418 (6 404)** | **8 953–8 975 (8 961)** | — / 1 468,5 |
| **`CLEAR` 17 chu kỳ (D55)** | **4 829–4 851 (4 836)** | **5 900–5 922 (5 908)** | **8 457–8 479 (8 465)** | — / 1 468,5 |

Đường lỗi: 1 225 (`ek`), 2 353 (`dk`), 2 (`op`) tới OPT3.4; lúc có OPT3.5 (H băm nhanh hơn) 1 081 (`ek`), 2 065 (`dk`); bản cuối (Keccak 1 vòng) về lại 1 225, 2 353, 2.

Tổng OPT3, bản cuối so với `m5`: KeyGen 10 777 → 8 107 (−24,8 %), Encaps 11 453 → 8 768 (−23,4 %), Decaps 14 649 → 11 964 (−18,3 %). Khi còn Keccak 2 vòng: −28,9 %, −27,4 %, −22,4 %. Mỗi bước, số `BMS` đo trên RTL khớp đúng dự đoán của mô hình.

### 3.3. Chia theo loại lệnh microcode ở mốc `m5` (bộ `basic`, trung bình mỗi bài)

Đo bằng `+prof` trong `tb_mlkem_top`: mỗi chu kỳ `busy` được gán cho lệnh `ctrl` đang chờ, hoặc cho `FETCH`/`EXEC`. "MOVE có HOST" là `MOVE` có nguồn hoặc đích là host (nhận/xuất dữ liệu, kể cả mã hóa/giải mã qua `codec`).

| Nhóm | KeyGen | Encaps | Decaps |
| :--- | ---: | ---: | ---: |
| `BMS` (lấy mẫu `Â` + BaseMul, 16 lệnh) | 4 431 (41,2 %) | 4 430 (38,7 %) | 4 443 (30,3 %) |
| `MOVE` có HOST | 2 613 (24,3 %) | 1 561 (13,6 %) | 2 647 (18,1 %) |
| `NTT` | 1 968 (18,3 %) | 984 (8,6 %) | 1 968 (13,4 %) |
| `INTT` | — | 1 565 (13,7 %) | 1 878 (12,8 %) |
| `BMM` | — | 544 (4,8 %) | 1 088 (7,4 %) |
| `CBD` | 704 (6,5 %) | 792 (6,9 %) | 792 (5,4 %) |
| `CLEAR` | 512 (4,8 %) | 512 (4,5 %) | 512 (3,5 %) |
| `ADD`, `SUB` | — | 396 (3,5 %) | 526 (3,6 %) |
| `MOVE` nội bộ | 253 (2,3 %) | 343 (3,0 %) | 437 (3,0 %) |
| `FETCH` + `EXEC` | 260 (2,4 %) | 288 (2,5 %) | 334 (2,3 %) |
| `KIMM` và chu kỳ `DONE` | 26 | 26 | 26 |
| **Tổng** | **10 767** | **11 440** | **14 650** |

Nhận xét cho việc tối ưu sau:

- `BMS` chiếm 30–41 %: mỗi lệnh ≈ 277 chu kỳ, giới hạn bởi tốc độ vắt Keccak (1 word/chu kỳ, thêm 24 chu kỳ hoán vị mỗi 42 word) chứ không bởi ALU. Muốn nhanh hơn phải tăng băng thông Keccak (vắt 64 bit/chu kỳ, hoặc hoán vị nhiều vòng/chu kỳ).
- `MOVE` có HOST: KeyGen xuất 1 184 nhịp mà mất 2 613 chu kỳ, phần dư chủ yếu do `codec` mã hóa `d = 12` chậm (`ENC12` 193 chu kỳ cho 96 nhịp). OPT1 nhắm đúng chỗ này. Sau OPT1 (D46, bộ `basic`, `+prof`), `MOVE` có HOST còn 1 500 (KeyGen), 1 107 (Encaps), 2 193 (Decaps) chu kỳ.
- `FETCH` + `EXEC` của `ctrl` chỉ khoảng 2,5 %; chồng lệnh microcode không đáng làm trước.

---

## 4. Cách tái tạo

```text
scripts/run_block.sh mlkem_top --sv2v +suite=basic +s5=3      # P5.1
scripts/run_synpdk.sh mlkem_top 10                            # P5.2: build/mlkem_top/syn_pdk/summary.txt
build/mlkem_top/verilator/obj/sim +suite=basic +prof          # P5.3: bảng 3.1
```

Diện tích theo khối: `build/mlkem_top/syn_pdk/area_hier.txt`; đường tới hạn: `timing.txt` cùng thư mục.
