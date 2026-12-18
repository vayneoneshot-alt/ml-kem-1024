# Mỏ neo: công trình đối chiếu trên Nangate45

Số liệu cố định để làm mốc khi tối ưu core của mình. Công trình đối chiếu là `mlkem1024_unprotected_ba62b09` (bản "Gate 3 shrink": 3 lõi Keccak, 20 slot nhớ), được tổng hợp lại bằng **đúng flow của core mình**, nên so được trực tiếp.

| Mục | Giá trị |
| :--- | :--- |
| Ngày chạy | 2026-12-16 17:08 (chạy hai lần, kết quả giống hệt nhau) |
| Lệnh | `bash scripts/run_synpdkref.sh ../mlkem1024_unprotected_ba62b09/mlkem1024_unprotected_ba62b09 10` |
| Thư viện | `NangateOpenCellLibrary_typical.lib`, SHA-256 `8d540a4d4cf6d09d27c87ad067857a9c0c2eeb023ab7a56e058cd3113db4e9b1` |
| Công cụ | Yosys 0.46+135, OpenSTA 2.0.17 (sv2v: bản cài trong WSL) |
| Flow | `dfflibmap` + `abc -D 10000` (`set_driving_cell BUF_X1`, `set_load 10`), rồi làm phẳng giữ riêng `poly_slot`, rồi OpenSTA ở 10 ns |
| 1 GE | NAND2_X1 = 0,798 µm² |
| Mã nguồn đối chiếu | Không có git. `core_sv2v.v` sinh ra giống hệt `syn/core/core_sv2v.v` của họ (tệp 147 897 byte) |
| Số gốc | thư mục [`syn/anchor_ref/`](anchor_ref/): `summary.txt`, `area_blocks.txt`, `area_hier.txt`, `timing.txt` |

## 1. Số của công trình đối chiếu (mỏ neo)

| Chỉ số | Giá trị |
| :--- | ---: |
| Diện tích **logic, không tính RAM** | **466 134 µm² = 584,1 kGE** |
| Bộ nhớ flip-flop (`poly_slot` × 20) | 691 185 µm² = 866,1 kGE |
| Diện tích tổng | 1 157 319 µm² = 1 450,3 kGE |
| Flip-flop | 95 555 |
| Latch, vòng tổ hợp (`check`) | 0, 0 |
| Chu kỳ nhỏ nhất reg→reg (ước tính) | **1,659 ns** (602,8 MHz); slack +8,341 ns ở 10 ns |
| KeyGen / Encaps / Decaps (chu kỳ) | **5 876 / 6 584 / 8 988** |
| Thời gian KeyGen (chu kỳ × chu kỳ nhỏ nhất) | 9,75 µs |

Số chu kỳ lấy từ kết quả hồi quy của họ (`results/regression_2026-12-12/SUMMARY_core.txt`, bản Gate 3 shrink, 5 876 / 6 584 / 8 988 không ngắt quãng). Đã gồm đưa vào/ra 32 bit qua host interface và `scrub` 6 chu kỳ.

Logic theo khối (kGE, đã cộng cây con):

| Khối | µm² | kGE |
| :--- | ---: | ---: |
| Keccak (3 lõi: 114,5 dùng chung + 2 × 149,5 XOF) | 329 873 | 413,4 |
| `poly_alu` (4 butterfly, 2 cặp base-case) | 71 760 | 89,9 |
| `poly_cmp` + `poly_pack` + `poly_unpack` | 31 688 | 39,7 |
| Top + ROM microcode + logic cổng của `poly_mem` | 30 607 | 38,4 |
| `sample_ntt` + `sample_cbd2` | 2 208 | 2,8 |
| **Tổng logic** | **466 134** | **584,1** |

## 2. Core của mình so với mỏ neo (cùng flow)

Core của mình: commit `2bbdaeb`, tag `m7`. Keccak 1 vòng/chu kỳ, `BMS` 1 word/chu kỳ, lệnh `SEED`.

| Chỉ số | Core mình | Đối chiếu | Mình / đối chiếu |
| :--- | ---: | ---: | ---: |
| Logic, không tính RAM (kGE) | 175,1 | 584,1 | **0,30** (nhỏ hơn 3,3×) |
| Bộ nhớ flip-flop (kGE) | 652,3 | 866,1 | 0,75 |
| Tổng (kGE) | 827,3 | 1 450,3 | 0,57 |
| Flip-flop | 68 890 | 95 555 | 0,72 |
| Chu kỳ nhỏ nhất reg→reg (ns) | 3,306 | 1,659 | **1,99** (chậm gấp đôi) |
| KeyGen (chu kỳ) | 8 107 | 5 876 | **1,38** |
| Encaps (chu kỳ) | 8 768 | 6 584 | **1,33** |
| Decaps (chu kỳ) | 11 964 | 8 988 | **1,33** |
| KeyGen, trừ 512 chu kỳ `CLEAR` | 7 595 | 5 876 | 1,29 |
| Encaps, trừ `CLEAR` | 8 256 | 6 584 | 1,25 |
| Decaps, trừ `CLEAR` | 11 452 | 8 988 | 1,27 |
| Thời gian KeyGen (µs) | 26,80 | 9,75 | **2,75** |
| Logic (kGE) × chu kỳ KeyGen (triệu) | 1,42 | 3,43 | 0,41 |
| Tổng (kGE) × chu kỳ KeyGen (triệu) | 6,71 | 8,52 | 0,79 |

Logic theo khối (kGE):

| Khối | Core mình | Đối chiếu |
| :--- | ---: | ---: |
| Keccak | 75,0 (1 lõi) | 413,4 (3 lõi) |
| `poly_alu` | 43,9 | 89,9 |
| Codec (pack, unpack, compare) | 13,4 | 39,7 |
| Top, regfile, ctrl, host_if, cổng của `poly_mem` và `c_buf` | 35,5 | 38,4 |
| Sampler (`sample_ntt` + `sample_cbd2`) | 7,1 | 2,8 |
| **Tổng logic** | **175,1** | **584,1** |
| Logic, bỏ Keccak | 100,1 | 170,7 |

## 3. Cách đọc để dùng làm mốc tối ưu

- **Hai khoảng cách chính của core mình** là xung nhịp (3,306 ns so với 1,659 ns) và số chu kỳ (nhiều hơn 25–38 %). Cộng lại thành 2,75× về thời gian. Về diện tích logic thì mình đã nhỏ hơn 3,3×, nên còn dư địa để đổi diện tích lấy tốc độ.
- **Sampler của mình lớn hơn** (7,1 so với 2,8 kGE), do FIFO byte 16 byte, hai nhóm tách 3 byte và FIFO hệ số 12. Đây là khối duy nhất mình lớn hơn.
- **Keccak chiếm 43 % logic của mình** (75,0 / 175,1). Một lõi đối chiếu (114,5–149,5 kGE) lớn gấp 1,5–2× lõi của mình, vì họ có thêm FIFO vào, bộ đệm prefetch và logic abort.
- **Đường dài nhất 3,306 ns** của mình chưa xác định được điểm đầu và cuối (netlist phẳng không còn tên). Của họ khoảng 1,62 ns dữ liệu, khoảng ba mươi tầng cổng, chủ yếu `AOI21` và `OAI21` nối tiếp (chi tiết trong `timing.txt`).
- Thử một thay đổi ở core mình thì chạy lại `scripts/run_synpdk.sh mlkem_top 10` và đặt cạnh các bảng trên. Đừng đổi flow hay thư viện giữa các lần so.

## 4. Giới hạn khi dùng mỏ neo này

- **Slack reset không đồng bộ của họ là âm 38,9 ns** trong `summary.txt` và `timing.txt`. Đây là ký vật của flow: `rst_n` đi qua một `BUF_X1` tới khoảng 95 000 flip-flop, không có cây buffer. Đừng dùng số này. Số đúng là nhóm reg→reg (1,659 ns).
- **Chỉ là ước tính trước layout,** đồng hồ lý tưởng, không trễ dây, một góc typical 1,1 V 25 °C.
- **Yosys khác phiên bản:** họ dùng 0,33, ở đây 0,46. Họ tự đo bản này trên SKY130 được 1 666 kGE tổng (`SUMMARY_syn.txt`), cùng cỡ với 1 450 kGE ở đây.
- **Phạm vi khác nhau:** họ có thêm kiểm dư (`residue`), `scrub` bằng một xung `CLR`, bộ so sánh hệ số; mình có `clear_eng` (512 chu kỳ). Họ có 32 slot nhớ thiết kế, rút còn 20; mình có 16.
- **Bản Gate 2 của họ khác bản này.** `GATE2_REPORT.md` ghi 5 lõi Keccak, 32 slot, 2 498 kGE trên SKY130. Đó không phải thứ vừa được tổng hợp ở đây. Đừng trộn số của hai bản.

## 5. Cập nhật sau OPT2 (D45), cùng flow

Core mình sau OPT2 (cây làm việc trên `ab3c862`, `L_MM` = 3), tổng hợp bằng `scripts/run_synpdk.sh mlkem_top 10`, 2026-12-16 18:24. Số đối chiếu ở mục 1 không đổi.

| Chỉ số | Core mình `m7` | Core mình sau OPT2 | Đối chiếu | Sau OPT2 / đối chiếu |
| :--- | ---: | ---: | ---: | ---: |
| Logic, không tính RAM (kGE) | 175,1 | 177,5 | 584,1 | 0,30 |
| Chu kỳ nhỏ nhất reg→reg (ns) | 3,306 | 2,969 | 1,659 | 1,79 |
| KeyGen (chu kỳ) | 8 107 | 8 195 | 5 876 | 1,39 |
| Thời gian KeyGen (µs) | 26,80 | 24,33 | 9,75 | 2,50 |

Khoảng cách xung nhịp giảm từ 1,99× xuống 1,79×; khoảng cách chu kỳ hơi tăng. Chi tiết ở `syn/report.md` mục 2.8.

## 6. Cập nhật sau OPT1 (D46), cùng flow

Core mình sau OPT1 (cây làm việc trên `5fbc000`, `codec` `BUF` 176 bit và thanh ghi sau Compress), tổng hợp bằng `scripts/run_synpdk.sh mlkem_top 10`, 2026-12-17 13:13. Số đối chiếu ở mục 1 không đổi.

| Chỉ số | Core mình `m8` | Core mình sau OPT1 | Đối chiếu | Sau OPT1 / đối chiếu |
| :--- | ---: | ---: | ---: | ---: |
| Logic, không tính RAM (kGE) | 177,5 | 180,5 | 584,1 | 0,31 |
| Chu kỳ nhỏ nhất reg→reg (ns) | 2,969 | 2,611 | 1,659 | 1,57 |
| KeyGen (chu kỳ) | 8 195 | 7 082 | 5 876 | 1,21 |
| Thời gian KeyGen (µs) | 24,33 | 18,49 | 9,75 | 1,90 |

Khoảng cách thời gian KeyGen giảm từ 2,50× xuống 1,90×: xung nhịp 1,79× → 1,57×, chu kỳ 1,39× → 1,21×. Chi tiết ở `syn/report.md` mục 2.9.

## 7. Cập nhật sau OPT-RAM (D47), cùng flow

| Chỉ số | Core mình `m9` | Sau OPT-RAM | Đối chiếu | Sau OPT-RAM / đối chiếu |
| :--- | ---: | ---: | ---: | ---: |
| Logic, không tính RAM (kGE) | 180,5 | 177,0 | 584,1 | 0,30 |
| Chu kỳ nhỏ nhất reg→reg (ns) | 2,611 | 2,179 | 1,659 | 1,31 |
| KeyGen (chu kỳ) | 7 082 | 7 178 | 5 876 | 1,22 |
| Thời gian KeyGen (µs) | 18,49 | 15,64 | 9,75 | 1,60 |

Chi tiết ở `syn/report.md` mục 2.10.

## 8. Cập nhật sau radix-4 (D48, D49), cùng flow

| Chỉ số | Core mình `m9` | Sau D47–D49 | Đối chiếu | Sau / đối chiếu |
| :--- | ---: | ---: | ---: | ---: |
| Logic, không tính RAM (kGE) | 180,5 | 181,4 | 584,1 | 0,31 |
| Chu kỳ nhỏ nhất reg→reg (ns) | 2,611 | 2,265 | 1,659 | 1,37 |
| KeyGen (chu kỳ) | 7 082 | 6 242 | 5 876 | 1,06 |
| Thời gian KeyGen (µs) | 18,49 | 14,14 | 9,75 | 1,45 |

Khoảng cách thời gian KeyGen còn 1,45×, gần như toàn bộ do xung nhịp; số chu kỳ chỉ còn hơn 6 %. Chi tiết ở `syn/report.md` mục 2.11.

## 9. Cập nhật sau bước A + B (D50), cùng flow

| Chỉ số | Core mình `m11` | Sau A + B | Đối chiếu | Sau / đối chiếu |
| :--- | ---: | ---: | ---: | ---: |
| Logic, không tính RAM (kGE) | 181,4 | 182,8 | 584,1 | 0,31 |
| Chu kỳ nhỏ nhất reg→reg (ns) | 2,265 | 2,027 | 1,659 | 1,22 |
| KeyGen (chu kỳ) | 6 242 | 6 242 | 5 876 | 1,06 |
| Thời gian KeyGen (µs) | 14,14 | 12,65 | 9,75 | 1,30 |

Chi tiết ở `syn/report.md` mục 2.12.

## 10. Cập nhật sau sampler 9 B (D51), cùng flow

| Chỉ số | Core mình `m12` | Sau sampler 9 B | Đối chiếu | Sau / đối chiếu |
| :--- | ---: | ---: | ---: | ---: |
| Logic, không tính RAM (kGE) | 182,8 | 185,1 | 584,1 | 0,32 |
| Chu kỳ nhỏ nhất reg→reg (ns) | 2,027 | 2,026 | 1,659 | 1,22 |
| KeyGen (chu kỳ) | 6 242 | 5 740 | 5 876 | **0,98** |
| Thời gian KeyGen (µs) | 12,65 | 11,63 | 9,75 | 1,19 |

Lần đầu số chu kỳ KeyGen thấp hơn công trình đối chiếu; khoảng cách thời gian còn lại nằm ở xung nhịp. Chi tiết ở `syn/report.md` mục 2.13.

## 11. Cập nhật sau Keccak 2 vòng và `L_MM` = 4 (D52, D53), cùng flow

| Chỉ số | Core mình `m13` | Sau D52 + D53 | Đối chiếu | Sau / đối chiếu |
| :--- | ---: | ---: | ---: | ---: |
| Logic, không tính RAM (kGE) | 185,1 | 215,6 | 584,1 | 0,37 |
| Chu kỳ nhỏ nhất reg→reg (ns) | 2,026 | 1,863 | 1,659 | 1,12 |
| KeyGen (chu kỳ) | 5 740 | 5 320 | 5 876 | 0,91 |
| Thời gian KeyGen (µs) | 11,63 | 9,91 | 9,75 | **1,02** |

Thời gian KeyGen gần bằng công trình đối chiếu (chậm hơn 1,6 %), với logic khoảng 37 % của họ. Chi tiết ở `syn/report.md` mục 2.14.

## 12. So sánh đầy đủ ở `m14` (cùng flow)

Core mình: commit `fe696db`, tag `m14`. Số đối chiếu ở mục 1 không đổi.

**Hiệu năng.** Thời gian = số chu kỳ × chu kỳ nhỏ nhất.

| Phép | Chu kỳ mình | Chu kỳ đối chiếu | Mình / đối chiếu | Thời gian mình | Thời gian đối chiếu | Mình / đối chiếu |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| KeyGen | 5 320 | 5 876 | 0,91 | 9,91 µs | 9,75 µs | 1,02 |
| Encaps | 6 394 | 6 584 | 0,97 | 11,91 µs | 10,92 µs | 1,09 |
| Decaps | 8 943 | 8 988 | 0,99 | 16,66 µs | 14,91 µs | 1,12 |
| Chu kỳ nhỏ nhất | 1,863 ns | 1,659 ns | 1,12 | | | |

Số chu kỳ của mình gồm 512 chu kỳ `CLEAR` cuối mỗi phép (xóa RAM, `clear_eng`); họ chỉ `scrub` 6 chu kỳ. Bỏ `CLEAR`: 4 808 / 5 882 / 8 431 chu kỳ (0,82 / 0,89 / 0,94 lần của họ), thời gian 8,96 / 10,96 / 15,71 µs.

**Diện tích.**

| Chỉ số | Mình | Đối chiếu | Mình / đối chiếu |
| :--- | ---: | ---: | ---: |
| Logic, không tính RAM | 215,6 kGE | 584,1 kGE | 0,37 |
| Bộ nhớ flip-flop | 652,0 kGE | 866,1 kGE | 0,75 |
| Tổng | 867,6 kGE | 1 450,3 kGE | 0,60 |
| Flip-flop | 70 709 | 95 555 | 0,74 |
| Logic × thời gian KeyGen (kGE·µs) | 2 137 | 5 694 | 0,38 |
| Tổng × thời gian KeyGen (kGE·µs) | 8 599 | 14 138 | 0,61 |

**Logic theo khối (kGE).**

| Khối | Mình | Đối chiếu |
| :--- | ---: | ---: |
| Keccak | 103,1 (1 lõi, 2 vòng/chu kỳ) | 413,4 (3 lõi) |
| `poly_alu` | 56,3 (8 làn, radix-4) | 89,9 (4 butterfly) |
| Codec (pack, unpack, compare) | 11,5 | 39,7 |
| Sampler (`sample_ntt` + `sample_cbd2`) | 9,6 | 2,8 |
| Top, regfile, ctrl, host_if, cổng `poly_mem` và `c_buf` | 35,1 | 38,4 |
| **Tổng logic** | **215,6** | **584,1** |

**Cách đọc.** Mình ít chu kỳ hơn ở cả ba phép, nhưng xung nhịp chậm hơn 12 %, nên KeyGen gần bằng (chậm hơn 1,7 %) còn Encaps, Decaps chậm hơn 9–12 % (khoảng cách chu kỳ ở hai phép này nhỏ hơn KeyGen). Diện tích logic bằng khoảng 37 % của họ, chủ yếu vì một lõi Keccak thay cho ba; tích diện tích × thời gian tốt hơn 1,6 lần (tổng) đến 2,7 lần (logic). Còn hai điểm yếu: xung nhịp (đường xấu nhất ở `codec` → ghi RAM và cờ `is_bms` → làn), và 512 chu kỳ `CLEAR` cuối mỗi phép (8 % Encaps, 6 % Decaps; bỏ hẳn `CLEAR` thì KeyGen nhanh hơn họ 8 %, Encaps ngang, Decaps vẫn chậm hơn 5 %). Giới hạn của phép so (trước layout, khác phiên bản Yosys, khác phạm vi chức năng) như mục 4.

## 13. Cập nhật sau đợt xung nhịp D54, cùng flow

| Chỉ số | Core mình `m14` | Sau D54 | Đối chiếu | Sau / đối chiếu |
| :--- | ---: | ---: | ---: | ---: |
| Logic, không tính RAM (kGE) | 215,6 | 217,5 | 584,1 | 0,37 |
| Chu kỳ nhỏ nhất reg→reg (ns) | 1,863 | 1,787 | 1,659 | 1,08 |
| KeyGen / Encaps / Decaps (chu kỳ) | 5 320 / 6 394 / 8 943 | 5 332 / 6 404 / 8 961 | 5 876 / 6 584 / 8 988 | 0,91 / 0,97 / 1,00 |
| Thời gian KeyGen (µs) | 9,91 | 9,53 | 9,75 | **0,98** |
| Thời gian Encaps (µs) | 11,91 | 11,44 | 10,92 | 1,05 |
| Thời gian Decaps (µs) | 16,66 | 16,01 | 14,91 | 1,07 |

KeyGen lần đầu nhanh hơn công trình đối chiếu (2,3 %). Chi tiết ở `syn/report.md` mục 2.15.

## 14. Mỏ neo thứ hai: Adams Bridge cắt tỉa (`ML-KEM_baseline/src_op`), cùng flow

`src_op` là Adams Bridge Rev 3.0-rc1 đã bóc tách chỉ còn ML-KEM-1024 (không ML-DSA, không SCA; datapath NTT 12 bit; tới Phase 5.1, commit `796dab5`). Tổng hợp bằng `scripts/run_synpdkab.sh` (cùng thư viện, cùng `dfflibmap` + `abc -D 10000`, cùng STA ở 10 ns). Top `mlkem_synth_top` (lõi `abr_top` + `abr_mem_top`). Bộ nhớ `abr_1r1w_ram` thành flip-flop, giữ module riêng; phần còn lại làm phẳng. Số gốc: `build/abref/syn_pdk/` (không commit).

| Chỉ số | Core mình `m15` | Đối chiếu `ba62b09` | Adams Bridge cắt tỉa |
| :--- | ---: | ---: | ---: |
| Chu kỳ nhỏ nhất reg→reg | 1,787 ns | 1,659 ns | 4,264 ns |
| Fmax (trước layout) | 559,6 MHz | 602,8 MHz | 234,5 MHz |
| KeyGen / Encaps / Decaps (chu kỳ) | 5 332 / 6 404 / 8 961 | 5 876 / 6 584 / 8 988 | 6 556 / 7 815 / 10 862 |
| Cách đếm chu kỳ | gồm truyền host 32 bit và `CLEAR` 512 | gồm truyền host 32 bit và `scrub` 6 | chỉ tính toán (`busy_o`); nạp/đọc qua AHB và zeroize nằm ngoài |
| Thời gian KeyGen / Encaps / Decaps | 9,53 / 11,44 / 16,01 µs | 9,75 / 10,92 / 14,91 µs | 27,95 / 33,32 / 46,32 µs |
| Logic, không tính RAM | 217,5 kGE | 584,1 kGE | 258,2 kGE |
| Bộ nhớ flip-flop | 652,5 kGE | 866,1 kGE | 2 340,0 kGE |
| Tổng | 870,0 kGE | 1 450,3 kGE | 2 598,2 kGE |
| Flip-flop | 71 047 | 95 555 | 232 219 |
| Logic × thời gian KeyGen | 2 072 kGE·µs | 5 694 kGE·µs | 7 218 kGE·µs |
| Tổng × thời gian KeyGen | 8 290 kGE·µs | 14 138 kGE·µs | 72 632 kGE·µs |

Để so phần tính toán với Adams Bridge: core mình bỏ truyền host và `CLEAR` còn khoảng 3 439 / 4 907 / 6 502 chu kỳ (6,15 / 8,77 / 11,62 µs). Con số này hơi thấp hơn thực tế vì phép băm H(`ek`), J chạy chồng lên lúc truyền.

**Đường xấu nhất của Adams Bridge cắt tỉa:** `ntt_top.hybrid_bf2x2.mlkem_pawm_inst1` (`add_inst_v.sub_n` → `m2_red_reg`, 4,232 ns dữ liệu): nhân Karatsuba và rút gọn trong một tầng. Slack reset async −3,6 ns là ký vật của flow như ở mục 4.

**Giới hạn:** bộ nhớ Adams Bridge vẫn rộng 96 bit/địa chỉ (4 hệ số × 24 bit theo ML-DSA, bước 4.4 thu về 48 bit chưa làm), gồm `mem_inst0` 2 × 640, `mem_inst1` 64, `mem_inst2` 576 word và bộ nhớ `sk` 2 × 584; thiết kế gốc dự kiến dùng SRAM, nên diện tích bộ nhớ flip-flop ở đây phóng đại so với ý đồ của họ. Logic có bus AHB-Lite và register file; Keccak nằm trong `abr_sampler_top` (137,8 kGE gồm cả sampler).

## 15. Cập nhật sau `CLEAR` 17 chu kỳ (D55), cùng flow

| Chỉ số | Core mình `m16` | Đối chiếu `ba62b09` | Adams Bridge cắt tỉa |
| :--- | ---: | ---: | ---: |
| Logic, không tính RAM | 219,5 kGE | 584,1 kGE | 258,2 kGE |
| Bộ nhớ flip-flop | 652,9 kGE | 866,1 kGE | 2 340,0 kGE |
| Fmax (trước layout) | 591,4 MHz | 602,8 MHz | 234,5 MHz |
| KeyGen / Encaps / Decaps (chu kỳ) | 4 836 / 5 908 / 8 465 | 5 876 / 6 584 / 8 988 | 6 556 / 7 815 / 10 862 |
| Thời gian KeyGen / Encaps / Decaps | 8,18 / 9,99 / 14,31 µs | 9,75 / 10,92 / 14,91 µs | 27,95 / 33,32 / 46,32 µs |

Cách đếm chu kỳ như mục 14: mình và đối chiếu gồm truyền host 32 bit và xóa (mình 17, họ 6 chu kỳ); Adams Bridge chỉ tính toán. Sau D55 core mình nhanh hơn đối chiếu ở cả ba phép (0,84 / 0,91 / 0,96 lần thời gian).

## 16. Kiểm chứng bảng so sánh ba công trình (2026-12-18)

- **Fmax cùng phương pháp.** `scripts/run_synpdk.sh` làm phẳng cả RAM, còn `run_synpdkref.sh` và `run_synpdkab.sh` giữ module bộ nhớ riêng. Tổng hợp `m16` theo cách giữ `mk_ram_1r1w` riêng (`scripts/run_synpdk_keepram.sh`): **1,758 ns (568,8 MHz)**, so với 1,691 ns khi làm phẳng toàn bộ; đường xấu nhất `u_host_if.idx_q` → `u_keccak.a_q` (1,726 ns dữ liệu). Khi so giữa các công trình phải dùng 568,8 MHz; thời gian `m16` thành 8,50 / 10,39 / 14,88 µs (0,87 / 0,95 / 1,00 lần đối chiếu).
- **Chu kỳ đối chiếu** là số của một bài mỗi phép (ACVP KeyGen tc51, Encaps tc51, Decaps tc96, `results/regression_2026-12-12/SUMMARY_core.txt`), cách đếm giống của mình (`start` → `done`, host không chặn). Chạy đúng ba bài đó trên core mình (`scripts/gen_xref.py`, bộ `vectors/xref`): đầu ra khớp đáp án của họ, **4 834 / 5 909 / 8 462** chu kỳ.
- **Chu kỳ Adams Bridge** chạy lại bằng XSim (Vivado 2025.1) trên `src_op` commit `796dab5`, 20 bản ghi: **6 556 / 7 815 / 10 862**, không đổi giữa các bài; chỉ tính chu kỳ `busy_o` = 1 (log `src_op/sim_out/recheck_smoke.log`).
- **Diện tích** ba bên cùng cách (`scripts/hier_area.py`): bản giữ phân cấp, module bộ nhớ nhân số instance.
- **Sai số:** cùng RTL, đổi cách giữ phân cấp đã lệch 4 % chu kỳ nhỏ nhất; chênh lệch dưới khoảng 5 % coi là ngang nhau (Decaps của mình và đối chiếu chênh 0,2 %).
