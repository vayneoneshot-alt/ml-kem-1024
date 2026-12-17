# ML-KEM-1024 — Các hướng tối ưu phần cứng và công trình liên quan

Tài liệu lý thuyết, ghi lại câu hỏi "khi tối ưu lõi ML-KEM thì ưu tiên hướng nào, công trình khác đã làm gì". Số liệu của lõi này lấy từ `syn/report.md`. Số liệu công trình khác lấy từ bảng so sánh trong `../ML-KEM/22119035_ref/report_week2/thesis_gate2_2026-10-10/report_src/part_cmp.md` (giá trị do tác giả công bố). **Trước khi trích dẫn trong báo cáo, phải đối chiếu lại với bài gốc.**

---

## 1. Thứ tự ưu tiên chung

Không có "tối ưu" chung chung. Phải chọn trước **chỉ số** nào quan trọng, vì các chỉ số kéo nhau:

| Chỉ số | Đo bằng | Khi nào quan trọng |
| :--- | :--- | :--- |
| Độ trễ | Số chu kỳ mỗi phép × chu kỳ clock = µs | Máy chủ, bắt tay TLS nhiều kết nối |
| Tần số | Fmax (đường tới hạn) | Đi cùng độ trễ: ít chu kỳ mà clock chậm thì cũng không nhanh |
| Diện tích | kGE (ASIC), LUT/FF/DSP/BRAM (FPGA), bộ nhớ riêng | IoT, thẻ thông minh, lõi bảo mật trong SoC |
| Hiệu quả | Diện tích × thời gian (ATP) | So sánh công bằng giữa thiết kế nhỏ-chậm và lớn-nhanh |
| Năng lượng | µJ mỗi phép | Thiết bị chạy pin |
| An toàn vật lý | Masking, shuffling, chống lỗi tiêm (fault) | Thiết bị kẻ tấn công cầm được trong tay |

Thứ tự ưu tiên mà các công trình ML-KEM gần như đều theo:

1. **Đúng và an toàn là điều kiện cứng, không đem ra đổi.** Gồm: khớp FIPS 203 từng bit, thời gian không phụ thuộc bí mật, kiểm tra đầu vào, xóa trạng thái. Một tối ưu làm thời gian Decaps phụ thuộc kết quả so `c` với `c'` thì bị loại, dù nhanh hơn bao nhiêu.
2. **Tìm nút cổ chai bằng số đo rồi mới tối ưu.** Trong ML-KEM, nút cổ chai thường **không phải NTT** mà là **Keccak** (sinh Â, băm `ek`) và **truyền dữ liệu vào/ra**.
3. **Bộ nhớ trước, logic sau** (về diện tích): đa thức chiếm phần lớn diện tích.
4. **Chia sẻ tài nguyên**: một Keccak, một khối butterfly dùng cho NTT, INTT, BaseMul; nhiều công trình còn dùng chung với ML-DSA.
5. **An toàn kênh kề tính sau cùng nhưng phải chừa đường**: masking làm tăng diện tích và chu kỳ, nên kiến trúc nên dễ mask từ đầu.

---

## 2. Thời gian của lõi này đi đâu

Bảng 3.1 của `syn/report.md` (bộ `basic`, trung bình):

| Nhóm | KeyGen | Encaps | Decaps |
| :--- | ---: | ---: | ---: |
| `BMS` (sinh Â + BaseMul) | 41 % | 39 % | 30 % |
| `MOVE` có HOST (vào/ra + `codec`) | 24 % | 14 % | 18 % |
| `NTT` + `INTT` | 18 % | 22 % | 26 % |
| `CBD` | 7 % | 7 % | 5 % |
| `CLEAR` | 5 % | 4 % | 4 % |
| `ctrl` (`FETCH` + `EXEC`) | 2,4 % | 2,5 % | 2,3 % |

Diện tích (Nangate45): **RAM dựng bằng flip-flop chiếm 520 525 / 619 250 µm² (84 %)**. Trong phần logic, `keccak` chiếm 39,3 % (38 843 µm², 48,7 kGE).

Đường tới hạn: đọc bank `poly_mem` → mux → phép trừ của butterfly GS → bộ nhân 12 × 12, tất cả trong một chu kỳ (3,217 ns).

Rút ra:
- Lõi tốn chu kỳ nhất ở **Keccak vắt chậm** (BMS bị giới hạn bởi tốc độ vắt, không bởi ALU).
- Tốn diện tích nhất ở **RAM flip-flop**.
- Bộ điều khiển microcode gần như không tốn gì, nên không cần tối ưu.

---

## 3. Các hướng tối ưu và công trình đã làm

### 3.1. Keccak — nút cổ chai về thời gian

Sinh Â cần k² = 16 đa thức. Mỗi đa thức cần trung bình khoảng 473 byte từ SHAKE128, tức khoảng 3 lần hoán vị. Băm `H(ek)` 1568 byte cần thêm khoảng 12 lần hoán vị. Nếu Keccak chạy 1 vòng/chu kỳ thì mỗi hoán vị mất 24 chu kỳ, cộng thời gian hút và vắt.

| Kỹ thuật | Được / mất | Ai đã làm |
| :--- | :--- | :--- |
| **Nhiều vòng mỗi chu kỳ** (unroll 2 vòng) | Hoán vị còn 12 chu kỳ; logic tổ hợp gấp đôi, đường dài hơn | Adams Bridge (Caliptra): 1 lõi, 2 vòng/chu kỳ |
| **Vắt rộng hơn** (64 bit hoặc cả rate mỗi chu kỳ thay vì 32 bit) | Sampler phải ăn được nhiều byte hơn mỗi chu kỳ | Luận văn tham khảo (22119035): vắt cả rate, nhịp 2–4 byte |
| **Hút chồng với hoán vị** | Không phải chờ hút xong mới hoán vị | 22119035: hút 4 byte song song với hoán vị |
| **Nhiều lõi Keccak** (ví dụ 2 SHAKE128 song song cho Â) | Gần gấp đôi tốc độ sinh Â; tốn thêm khoảng 40 kGE mỗi lõi | 22119035: 5 sponge cố định, trong đó 2 SHAKE128 |
| **Chảy thẳng Â vào bộ nhân, không lưu** | Đỡ 16 slot RAM; đã làm ở lõi này | Lõi này, 22119035, Xing & Li |
| **Chồng Keccak với ALU**: Keccak sinh đa thức kế tiếp trong lúc ALU đang nhân đa thức hiện tại | Ẩn thời gian NTT/BaseMul sau thời gian Keccak | Hầu hết thiết kế tốc độ cao (DiKy, Adams Bridge) |
| **Băm `ek` ngay khi đang nhận** | Không mất thêm thời gian băm sau khi nhận xong | Lõi này |

**Lõi thấp nhất với Keccak 1 vòng:** Xing & Li (2021, Artix-7) dùng 1 lõi Keccak 1 vòng/chu kỳ, vào/ra 32 bit, đạt KeyGen/Encaps/Decaps = 9 380 / 11 321 / 13 908 chu kỳ cho Kyber-1024. Cùng lớp với lõi này (10 767 / 11 440 / 14 650).

### 3.2. NTT và số học modulo

| Kỹ thuật | Ý chính | Ai đã làm |
| :--- | :--- | :--- |
| **Thêm butterfly** (2 → 4 → 8) | Chu kỳ NTT chia tương ứng; cần bộ nhớ đủ cổng | Xing & Li: 2; lõi này, Adams Bridge, Nguyen et al.: 4 |
| **Radix-4 / gộp tầng** | Làm 2 tầng NTT mỗi lần đọc RAM; số lượt đọc-ghi RAM giảm một nửa | Adams Bridge: 4 butterfly, radix-4, gộp tầng |
| **Butterfly hợp nhất** (một khối làm CT cho NTT, GS cho INTT, và BaseMul) | Tiết kiệm bộ nhân | KaLi, DiKy (cả Dilithium) |
| **Rút gọn modulo rẻ** | q = 3329 = 2¹¹ + 2¹⁰ + 2⁸ + 1 nên Barrett/Montgomery làm được bằng dịch và cộng, không cần DSP | Xing & Li: Barrett dịch-cộng; Bisheh-Niasar et al.: K-RED |
| **Rút gọn lười** (lazy reduction) | Cho hệ số vượt q tạm thời, rút gọn một lần sau vài phép | Phổ biến trong phần mềm và phần cứng |
| **Karatsuba trong BaseMul** | (a₀ + a₁X)(b₀ + b₁X) cần 3 phép nhân thay vì 4 | Adams Bridge (khối `ntt_karatsuba_pairwm`) |
| **Gộp n⁻¹ vào hệ số zeta tầng cuối INTT** | Bỏ một lượt nhân riêng với 3303 | Phổ biến |
| **Chèn thanh ghi trước bộ nhân** (pipeline butterfly) | Tăng Fmax, đổi lại độ trễ butterfly dài hơn | Đây chính là OPT2 của lõi này |
| **Đóng gói 2 phép nhân 12 bit vào 1 DSP** (FPGA) | Giảm số DSP | Một số thiết kế FPGA |

### 3.3. Bộ nhớ — nút cổ chai về diện tích

| Kỹ thuật | Ý chính | Ai đã làm |
| :--- | :--- | :--- |
| **Dùng SRAM/BRAM thay flip-flop** | SRAM nhỏ hơn flip-flop nhiều lần cho cùng dung lượng | Mọi công trình trong bảng so sánh (Adams Bridge 58 KB SRAM, Nguyen et al. 7,37 kB SRAM, Xing & Li 3 BRAM36) |
| **Không lưu Â, không lưu `c`** | Giảm số slot | Lõi này không lưu Â; 22119035 không lưu cả `c` |
| **Đóng gói nhiều hệ số mỗi word, chia bank để không xung đột** | 1 lần đọc ra đủ cho mọi butterfly | Lõi này: 4 hệ số/word, bank = parity |
| **Lưu đa thức ở dạng nén** khi chưa dùng | Đổi chu kỳ nén/giải nén lấy dung lượng | Thiết kế diện tích nhỏ |

### 3.4. Vào/ra và điều khiển

- **Bus rộng hơn** (64 hoặc 128 bit) hoặc **chồng vào/ra với tính toán**: KeyGen xuất 4736 byte = 1184 nhịp 32 bit, và đã chiếm 24 % chu kỳ.
- **Codec không làm nghẽn**: ở lõi này, `ENC12` mất 193 chu kỳ cho 96 nhịp. Đây là việc của OPT1.
- **Điều khiển**: microcode (lõi này, Adams Bridge), FSM cứng (Xing & Li), hay bộ xử lý có tập lệnh (Jati et al., OpenTitan OTBN). Phần mềm trên OTBN mất khoảng 105k–123k chu kỳ, chậm hơn khoảng 10 lần nhưng dễ đổi.

### 3.5. Linh hoạt và dùng chung

- Hỗ trợ cả 512/768/1024 (Xing & Li, KaLi, DiKy, Nguyen et al.). Khi k nhỏ thì bộ nhớ thừa.
- Dùng chung datapath với **ML-DSA**: KaLi, DiKy, Adams Bridge. Khối NTT, Keccak và bộ nhớ đem dùng lại, nên diện tích cho cả hai thuật toán nhỏ hơn tổng hai lõi riêng.

### 3.6. An toàn vật lý — cái giá của bảo vệ

| Kỹ thuật | Chi phí | Ai đã làm |
| :--- | :--- | :--- |
| **Masking bậc 1 + shuffling** | Adams Bridge: Decaps 11 054 → 12 117 chu kỳ (tăng khoảng 10 %), cộng diện tích. Phần đắt nhất là mask Keccak và phép chuyển đổi giữa dạng mask số học và dạng mask Boolean khi nén | Adams Bridge (kiểm bằng TVLA, 1 triệu trace) |
| **Masking bậc cao** | Đắt hơn nhiều, tăng theo bậc | HOPE-MLKEM (Camacho-Ruiz et al.) |
| **Trễ ngẫu nhiên, xáo địa chỉ, nhân đôi FSM, hash con trỏ lệnh** | Rẻ hơn masking, bảo vệ yếu hơn | Jati et al. |
| **Bảo vệ điểm quyết định FO** (cờ `c ≠ c'`) | Một glitch clock vào cờ này là đủ làm Decaps chấp nhận bản mã bất kỳ | Jaiswal et al. chỉ ra lỗ hổng; Ranney et al. nghiên cứu rò rỉ của phép so sánh |

---

## 4. Đặt lõi này cạnh các công trình (ML-KEM-1024 / Kyber-1024)

| Thiết kế | Nền tảng | KeyGen | Encaps | Decaps | Ghi chú |
| :--- | :--- | ---: | ---: | ---: | :--- |
| **Lõi này** | Nangate45, trước layout, khoảng 310 MHz | 10 767 | 11 440 | 14 650 | Tính cả vào/ra 32 bit và `CLEAR`; RAM flip-flop |
| Xing & Li (2021) | Artix-7, 161 MHz | 9 380 | 11 321 | 13 908 | 2 butterfly, 1 Keccak |
| KaLi (2023) | ZCU102 / ASIC 65 nm | 9 089 | 11 351 | 13 905 | Có cả Dilithium |
| Adams Bridge (2026) | ASIC 5 nm, 600 MHz | 6 603 | 7 930 | 11 054 | Keccak 2 vòng, radix-4; có cả ML-DSA |
| DiKy (2025) | ZCU102, 375 MHz | 5 195 | 5 831 | 7 644 | Có cả Dilithium |
| 22119035 (2026) | SKY130, trước layout | 7 815 | 8 506 | 10 883 | 5 sponge, vắt cả rate |
| Jati et al. | Artix-7 | khoảng 43,8k | khoảng 48,8k | khoảng 57,2k | Bộ xử lý tập lệnh, có chống lỗi |
| OTBN (2026) | ASAP7 | khoảng 105k | khoảng 111k | khoảng 123k | Phần mềm trên đồng xử lý |

**Lưu ý khi so sánh:**
- Nền tảng khác nhau, từ 5 nm tới FPGA.
- Phần lớn bài không nói số chu kỳ có tính truyền dữ liệu hay không. Lõi này có tính.
- Chỉ nên so trực tiếp số chu kỳ. Diện tích chỉ so theo bậc độ lớn.

Các thiết kế nhanh hơn lõi này đều nhanh nhờ **băng thông Keccak lớn hơn** (2 vòng/chu kỳ, vắt rộng, nhiều sponge) và **chồng Keccak với ALU**, không phải nhờ NTT nhanh hơn.

---

## 5. Áp dụng cho lõi này: nên làm gì trước

Xếp theo tỷ lệ lợi ích trên công sức, dựa trên số đo ở mục 2:

| # | Việc | Nhắm vào | Lợi ích ước lượng | Cái giá |
| :---: | :--- | :--- | :--- | :--- |
| 1 | SRAM macro thay RAM flip-flop | Diện tích | Phần lớn trong 84 % diện tích (Nangate45 không có SRAM, cần PDK có bộ sinh SRAM, ví dụ SKY130 + OpenRAM) | Đổi bộ đọc RAM sang có độ trễ 1 chu kỳ; phải kiểm lại lịch đọc |
| 2 | Tăng tốc chuỗi sinh Â: FIFO byte, sampler 6 B, đệm block vắt, vắt 64 bit, ALU 1 chu kỳ/word, Keccak 2 vòng, lệnh gộp `SEED` | Chu kỳ `BMS` (30–41 %) | Đã mô phỏng (mục 6): tới khoảng 2 700 chu kỳ mỗi phép (19–25 %). **Đã làm:** OPT3 (D39–D42, D44) và sampler 9 B/chu kỳ (D51, thêm −500 chu kỳ mỗi phép) | Xem mục 6.4; giới hạn còn lại là Keccak 1 vòng (khoảng 7 byte/chu kỳ) |
| 3 | OPT1: tăng tốc `codec` `ENC12` (**xong**, D46) | `MOVE` có HOST (14–24 %) | Ước lượng khoảng 850 chu kỳ ở KeyGen, khoảng 440 ở Encaps và Decaps. **Đo được:** KeyGen −1 113, Encaps −454, Decaps −453; đường dài nhất 2,969 → 2,611 ns | Thay đổi nhỏ, chỉ trong `codec`; logic +3,0 kGE |
| 4 | OPT2: thanh ghi trước bộ nhân | Fmax | Đường tới hạn ngắn hơn | Sửa lịch NTT/ALU, `alu_cycle.py` |
| 5 | Radix-4 / gộp tầng NTT (**xong**, D48) | `NTT` + `INTT` (18–26 %) | Số chu kỳ NTT giảm khoảng một nửa. **Đo được:** NTT 260 → 141, NTT⁻¹ 329 → 173 | Viết lại lịch NTT trong `poly_alu`; bản đồ bank D12 giữ nguyên |
| 6 | Masking | An toàn kênh kề | — | Ngoài phạm vi hiện tại; tăng cả chu kỳ lẫn diện tích |

Trừ mục 2 (đã có mô hình chu kỳ, mục 6), các con số "lợi ích ước lượng" là ước tính từ bảng phân bổ chu kỳ, chưa đo. Phải đo lại sau mỗi thay đổi.

---

## 6. Mô hình chu kỳ cho chuỗi sinh Â (2026-12-16)

### 6.1. Mô hình

`model/xof_cycle.py` mô phỏng từng chu kỳ chuỗi lệnh của mỗi đa thức Â:

```
KINIT(XOF) → MOVE ρ từ regfile vào Keccak (8 nhịp) → KIMM (2 byte j, i) → BMS
```

- Bám sát RTL: `mk_ctrl` (FETCH, EXEC, WAIT), `mk_host_if`, `mk_keccak` (ABSORB, PAD, PERM, SQUEEZE), `mk_sample_ntt` (FIFO byte, FIFO hệ số), phần BaseMul của `mk_poly_alu` (2 chu kỳ/word, `done` = word cuối + 8).
- Luồng byte là SHAKE128(ρ ‖ j ‖ i) thật, ρ lấy từ từng vector (KeyGen: G(d ‖ 4); Encaps: trong `ek`; Decaps: trong `dk`), nên số lần từ chối mẫu đúng như RTL.
- Có tham số để thử các phương án (mục 6.3).

**Kiểm với RTL** (Verilator, `+prof`, tổng chu kỳ WAIT của 16 lệnh `BMS`):

| Bộ | KeyGen | Encaps | Decaps |
| :--- | ---: | ---: | ---: |
| `smoke` (tổng) | 4 409 = 4 409 | 4 380 = 4 380 | 8 791 = 8 791 |
| `basic`, 60 bài (trung bình) | 4 431,1 = 4 431,1 | 4 429,6 = 4 429,6 | 4 442,7 = 4 442,7 |

Mô hình khớp đúng từng chu kỳ.

```
python model/xof_cycle.py           # kiểm với smoke + bảng phương án
python model/xof_cycle.py basic     # thêm bộ basic
```

### 6.2. Thời gian hiện tại đi đâu

Mỗi đa thức tốn trung bình 294 chu kỳ: 17 chu kỳ cho `KINIT`, nạp seed, `KIMM`, nạp lệnh; 1 chu kỳ PAD; còn lại là `BMS`.

- **Sampler chỉ chạy 2,4 byte/chu kỳ, không phải 3.** FIFO byte có 8 byte và chỉ nhận thêm 4 byte khi còn ≤ 4 byte. Số byte trong FIFO đi theo vòng 4 → 5 → 2 → 6 → 3 → 4. Ở bước còn 2 byte, sampler không tách được, nên cứ 5 chu kỳ mất 1.
- **Keccak không hoán vị khi còn word chưa vắt.** Mỗi block 168 byte tốn 168 / 2,4 = 70 chu kỳ vắt + 24 chu kỳ hoán vị. Hai việc nối tiếp nhau, không chồng lên nhau.
- 24 chu kỳ hoán vị đầu tiên (sau `KIMM`) sampler phải chờ.

### 6.3. Từng phương án (bộ `basic`, trung bình mỗi phép, chỉ tính chuỗi sinh Â)

| Phương án | Mỗi đa thức | Bớt/phép |
| :--- | ---: | ---: |
| RTL hiện tại | 294,0 | 0 |
| FIFO byte 12 B (chỉ đổi dung lượng) | 252,7 | 661 |
| Keccak 2 vòng/chu kỳ | 258,0 | 577 |
| Vắt 64 bit (FIFO byte 12 B, sampler giữ 3 B) | 272,6 | 342 |
| Sampler 6 B/chu kỳ (FIFO 12 B) | 223,6 | 1 127 |
| Đệm block vắt (rate 1 344 bit chép ra đệm, hoán vị block sau ngay) | 247,9 | 738 |
| Nạp trước seed (`ctrl` chạy tiếp khi sampler đủ 256 hệ số) | 285,6 | 135 |
| Nạp trước, FIFO hệ số 32 | 285,6 | 135 |
| Lệnh gộp `SEED` (ρ ‖ j ‖ i và padding vào Keccak trong 1 chu kỳ) | 280,0 | 224 |
| 2 vòng + sampler 6 B | 187,5 | 1 704 |
| 2 vòng + 64 bit + sampler 6 B | 180,8 | 1 811 |
| 2 vòng + 64 bit + sampler 6 B + ALU 1 chu kỳ/word | 159,5 | 2 153 |
| 2 vòng + sampler 6 B + ALU 1 chu kỳ/word (vắt 32 bit) | 181,7 | 1 798 |
| 3 vòng + 64 bit + sampler 6 B + ALU 1 | 147,5 | 2 345 |
| Đệm block vắt + 64 bit + sampler 6 B + ALU 1 (Keccak 1 vòng) | 149,4 | 2 313 |
| Đệm block vắt + 2 vòng + 64 bit + sampler 6 B + ALU 1 | 137,4 | 2 505 |
| Như trên + lệnh gộp `SEED` | **123,4** | **2 729** |

**Rút ra:**
1. **Sửa FIFO byte lên 12 byte là việc rẻ nhất:** thêm khoảng 32 flip-flop, bớt 661 chu kỳ mỗi phép.
2. **Sampler 6 byte/chu kỳ là việc lợi nhất nếu chỉ chọn một** (1 127).
3. **Vắt 64 bit chỉ có ích khi ALU đã nhanh:** thêm 107 chu kỳ khi ALU còn 2 chu kỳ/word, nhưng thêm 355 khi ALU 1 chu kỳ/word.
4. **Đệm block vắt hơn Keccak 2 vòng** khi làm một mình (738 so với 577) và khi đi kèm các phương án khác (2 313 so với 2 153). Nhiều khả năng nó tốn ít diện tích hơn (1 344 flip-flop so với thêm một bản logic vòng). Làm cả hai thì tốt nhất.
5. **Nạp trước seed lợi ít (135):** sampler đủ 256 hệ số chỉ khoảng 10 chu kỳ trước khi ALU xong. FIFO hệ số sâu hơn cũng không giúp, vì ALU luôn nhanh hơn sampler nên FIFO không đầy. **Lệnh gộp `SEED` thay thế tốt hơn** (224).

### 6.4. Lộ trình đề xuất (cộng dồn)

| Bước | Việc | Mỗi đa thức | Bớt/phép | Giá ước đoán |
| :---: | :--- | ---: | ---: | :--- |
| 0 | RTL hiện tại | 294 | 0 | — |
| 1 | FIFO byte 12 B | 253 | 661 | Khoảng 32 flip-flop |
| 2 | Sampler 6 B/chu kỳ | 224 | 1 127 | Khoảng 3–5 nghìn µm² |
| 3 | Đệm block vắt | 180 | 1 825 | 1 344 flip-flop, khoảng 7–9 nghìn µm² |
| 4 | Vắt 64 bit + ALU 1 chu kỳ/word (8 làn `bf_unit`) | 149 | 2 313 | Khoảng 12,6 nghìn µm² cho 4 `bf_unit`; viết lại lịch BaseMul |
| 5 | Keccak 2 vòng/chu kỳ | 137 | 2 505 | Khoảng 10–25 nghìn µm² |
| 6 | Lệnh gộp `SEED` | 123 | 2 729 | Đường đọc 256 bit từ `regfile`; sửa ISA, assembler, microcode |

Làm đủ 6 bước (ước tính, chỉ phần sinh Â):

| Phép | Hiện tại | Sau | Giảm |
| :--- | ---: | ---: | ---: |
| KeyGen | 10 767 | ≈ 8 040 | 25 % |
| Encaps | 11 440 | ≈ 8 710 | 24 % |
| Decaps | 14 650 | ≈ 11 920 | 19 % |

Keccak 2 vòng còn lợi thêm ở CBD (12 chu kỳ mỗi lệnh, khoảng 100 mỗi phép) và băm `ek`; mô hình chưa tính phần này.

### 6.5. Giới hạn của mô hình

- Chỉ mô phỏng chuỗi sinh Â (30–41 % số chu kỳ). Không tính diện tích, Fmax; giá trong bảng là ước đoán, phải tổng hợp mới biết.
- ALU 1 chu kỳ/word: giả định `done` = word cuối + 9 như độ trễ hiện tại. Chưa mô hình bộ nhớ. Ở KeyGen, `T[i]` và `S[j]` cùng parity nên đọc `g[w]` và `dst[w]` cùng chu kỳ sẽ đụng bank; dự kiến giải bằng cách đọc `g` sớm một word (`g[w+1]` và `dst[w]` khác bank). Ở Encrypt, `ACC` và `Y[j]` khác parity nên không vướng.
  - *Sửa sau khi làm (OPT3.4, D42):* cách đọc `g` sớm một word **sai**, vì bank = parity(slot) XOR parity(w), nên `w` và `w + 1` cùng parity khoảng một nửa số lần; `alu_cycle.py` bắt xung đột. Đã giải bằng cách đổi slot ê/t̂ của KeyGen sang parity 1. RTL ghi ở `c0 + 7`, `done` = word cuối + 8 (không phải + 9), nên số thật thấp hơn dự đoán ở đây 16 chu kỳ mỗi op.
- Lệnh gộp `SEED` và đệm block vắt là thay đổi chưa có trong spec Keccak và spec Ctrl.
- Nạp trước mô phỏng ở mức `ctrl` (scoreboard theo tài nguyên), chưa xét các lệnh khác chen giữa (CBD trong Encrypt).

---

### 6.6. Kết quả khi làm trên RTL (OPT3, 2026-12-16)

Đã làm đủ 6 bước của lộ trình 6.4. Ở mỗi bước, tổng WAIT của `BMS` đo bằng `+prof` trên RTL khớp đúng dự đoán của mô hình (sau khi chỉnh hai giả định ghi ở dưới).

| Bước | `BMS` KeyGen (mô hình = RTL) | KeyGen trung bình | Quyết định |
| :--- | ---: | ---: | :--- |
| `m5` | 4 431,1 | 10 777 | |
| 1. FIFO byte 12 B | 3 770,4 | 10 115 | D39 |
| 2. Sampler 6 B/chu kỳ | 3 303,2 | 9 645 | D40 |
| 3. Đệm block vắt | 2 607,0 | 8 944 | D41 |
| 4. Vắt 64 bit + BMS 1 word/chu kỳ | 2 103,3 | 8 443 | D42 |
| 5. Keccak 2 vòng/chu kỳ | 1 911,3 | 7 999 | D43 (đã bỏ) |
| 6. Lệnh gộp `SEED` | 1 895,3 | 7 663 | D44 |
| Bản cuối: bỏ bước 5 (Keccak 1 vòng) | 2 087,3 | 8 107 | D7, D44 |

Bản cuối so với `m5`: KeyGen −24,8 %, Encaps −23,4 %, Decaps −18,3 % (khi còn Keccak 2 vòng: −28,9 %, −27,4 %, −22,4 %; bỏ vì diện tích, D43). Phần bớt thực tế lớn hơn cột "bớt" ở 6.4 vì Keccak 2 vòng và `SEED` còn rút ngắn CBD (PRF), G, H, J, vốn nằm ngoài chuỗi sinh Â của mô hình.

Hai chỗ mô hình phải chỉnh khi làm:
- Bước 4: cách đọc lệch một word để tránh trùng bank (6.5) sai; đã đổi slot ê/t̂ của KeyGen sang parity 1 (D42). BMS ghi sớm hơn 1 chu kỳ so với giả định (`done` = word cuối + 8).
- Bước 6: `SEED` xong ngay ở `EXEC` như `KINIT` (mô hình ban đầu cho chờ 1 chu kỳ như `KIMM`).

### 6.7. Đợt xung nhịp cuối sau `m13`: bước C và D (phân tích 2026-12-17, chưa làm)

**Bức tường đường dài.** Liệt kê mọi đường trễ ≥ 1,8 ns trên netlist giữ phân cấp của `m13` (OpenSTA, `-endpoint_count 1`), gộp theo cặp thanh ghi đầu/cuối, tính cả thời gian setup:

| Họ đường | Trễ |
| :--- | ---: |
| `codec cop_q` → ghi RAM (`poly_mem`) | 2,089 ns |
| `mmul.x2` → `w0_data` / `w1_data` (đuôi Barrett → `madd`/`msub` → mux ghi) | 2,054 / 2,011 ns |
| `mmul.x2` → thanh ghi radix-4 (`p*_q`, `c0_q`, `d1b_w`) | 1,96–1,99 ns |
| `b3q` → `g_d.dq` của làn (toán hạng BaseMul) | 1,979 ns |
| bản sao chọn bank `poly_mem` → `codec y_q` | 1,901 ns |
| `b3q` → `mmul.bi`, `is_bms` → `dq` | 1,84–1,87 ns |

`sample_ntt` và `keccak` không có đường nào ≥ 1,8 ns. Các họ dồn sát nhau trong khoảng 1,9–2,1 ns, nên cắt một họ chỉ lợi tới họ kế tiếp.

**Bước C** (`L_MM` 3 → 4, thêm một tầng thanh ghi trong `mmul` để cắt đuôi Barrett khỏi butterfly). Mô hình `alu_cycle.py`: NTT 141 → 145, NTT⁻¹ 173 → 177, BMM 140 → 142, BMS 76 → 78. Ước mỗi phép: KeyGen +64, Encaps +76, Decaps +104 chu kỳ (khoảng +1,1 %). Chỉ làm C thì vẫn kẹt ở `cop_q` của codec (2,09 ns), gần như không lợi. Phải làm kèm nhân bản `cop_q` (cách D50, không tốn chu kỳ) thì xuống khoảng 1,98 ns (họ `b3q` → `dq`); thời gian KeyGen 11,63 → khoảng 11,5 µs (−1 %). Cắt thêm `b3q` → `dq` thì xuống khoảng 1,90 ns (bức tường kế là `codec y_q`), thời gian KeyGen khoảng 11,0 µs (−5 %). Số trên đo ở bản giữ phân cấp; bản làm phẳng dao động ±0,1 ns do ABC.

**Bước D** (đo vòng Keccak). Đường `keccak.a_q` → `a_q` (một vòng kèm mux nạp) là 0,939 ns dữ liệu. Hai vòng mỗi chu kỳ ước khoảng 1,6–1,8 ns, dưới chu kỳ hiện tại; D43 bị bỏ khi chu kỳ còn 3,3 ns. Theo mô hình `xof_cycle.py`, Keccak 2 vòng cộng sampler 9 B cho −731 chu kỳ mỗi phép so với `m12`, tức thêm khoảng −231 so với `m13` (KeyGen khoảng 5 510, −4 %). Giá: khoảng +28,6 kGE (số đo D43, +15 % logic), và đường hai vòng nằm sát bức tường 1,9 ns nên có rủi ro xung nhịp.

**Kết quả khi làm cả hai (D52, D53, OPT4.6):** chu kỳ nhỏ nhất 2,026 → 1,863 ns (tốt hơn ước lượng 1,90 vì chốt sẵn `pop` của codec cắt sâu hơn nhân bản `cop_q`), Keccak không có đường ≥ 1,8 ns. Số chu kỳ KeyGen 5 740 → 5 320 (Keccak 2 vòng bớt gấp đôi mức mô hình vì các lần băm cũng nhanh lên; `L_MM` = 4 tốn đúng +64). Thời gian KeyGen 11,63 → 9,91 µs (−14,8 %), logic +30,5 kGE. Chi tiết: D52, D53, `syn/report.md` mục 2.14.

### 6.8. Rà lại sau `m14`: còn gì để tối ưu xung nhịp và số chu kỳ (2026-12-17, chưa làm)

**Số chu kỳ đi vào đâu** (bộ `basic`, `+prof`, trung bình mỗi phép):

| Hạng mục | KeyGen | Encaps | Decaps |
| :--- | ---: | ---: | ---: |
| Đưa vào/ra host (`MOVE` có HOST) | 1 368 | 975 | 1 929 |
| `BMS` (sinh Â + BaseMul) | 1 469 | 1 469 | 1 470 |
| NTT / NTT⁻¹ | 1 168 | 584 + 890 | 1 168 + 1 068 |
| CBD | 600 | 675 | 675 |
| BMM, ADD, SUB | — | 572 + 408 | 1 144 + 408 + 132 |
| `CLEAR` | 512 | 512 | 512 |
| FETCH + EXEC của microcode | 164 | 188 | 234 |
| Tổng | 5 319 | 6 393 | 8 942 |

Mức sàn đưa vào/ra 32 bit: KeyGen 1 200 nhịp (`d`, `z` vào; `ek` 1 568 B và `dk` 3 168 B ra), Encaps khoảng 800, Decaps khoảng 1 192. Phần dư chủ yếu do Keccak hạ `ab_ready` 12 chu kỳ sau mỗi block khi hấp thụ luồng host (H(`ek`), J(`z‖c`)). Riêng Decaps còn khoảng 740 chu kỳ trên mức sàn, cần đo kỹ hơn trước khi kết luận.

**Họ đường dài ở `m14`** (giữ phân cấp, tính cả setup, `-endpoint_count 1`):

| Họ đường | Trễ | Cách cắt | Giá chu kỳ |
| :--- | ---: | :--- | :--- |
| `is_bms` (cờ lệnh, fanout) → mux làn → `dq` / `mmul.bi` | 1,957 / 1,949 ns | Nhân bản cờ chế độ bằng `mk_dup_ff` (như D50) | 0 |
| `codec cop_q` → dữ liệu ghi RAM (mux Decompress) | 1,941 ns | Chốt giải mã `cop` thành one-hot lúc `start`, hoặc thanh ghi dữ liệu ghi | 0 hoặc +1 mỗi lệnh giải mã |
| `poly_mem` (bản sao chọn bank) → Compress → `codec y_q` | 1,930 ns | Thanh ghi `r0_data` trước Compress | +1 mỗi lệnh mã hóa |
| `keccak sqn_q` → `sqb_q` (đệm block vắt) | 1,847 ns | Tách điều kiện nạp đệm, chốt sẵn | 0 |
| `sample_ntt cfcnt_q` → `cf_q` | 1,731 ns | — | — |
| `ctrl ir_q` → RAM | 1,704–1,713 ns | — | — |
| `alu same_q` → `w0_data`; `host_if src_q` → `keccak a_q` | 1,64 ns | — | — |
| Bộ nhân 12 × 12 trong `mmul` (`bi` → `x1`); `r3` → `w0_data` | 1,59 / 1,58 ns | Sàn của cấu trúc hiện tại | — |

Cắt bốn họ đầu, chu kỳ nhỏ nhất (giữ phân cấp) xuống khoảng 1,73 ns. Sàn tiếp theo khoảng 1,6 ns là bộ nhân 12 × 12 và đuôi butterfly → ghi. Bản làm phẳng thường thấp hơn bản giữ phân cấp khoảng 0,1 ns, nên ước khoảng 1,65–1,70 ns (−9 đến −11 %).

**Vì sao `CLEAR` của mình 512 chu kỳ còn công trình đối chiếu chỉ 6.** Hai bên cùng giữ khoảng 61 000 bit trong flip-flop (mình: `poly_mem` 2 × 512 × 48 + `c_buf` 392 × 32; họ: 20 slot × 64 × 48). Khác ở cách xóa:
- Mình: `clear_eng` ghi 0 qua cổng ghi bình thường, mỗi bank một địa chỉ mỗi chu kỳ, nên 1 024 word cần 512 chu kỳ. Ô nhớ không có đường xóa riêng.
- Họ (`rtl/mem/poly_mem.sv`, module `poly_slot`): mỗi word có nhánh `if (clr_q) mem[i] <= '0` ưu tiên hơn ghi, nên mọi word về 0 trong một chu kỳ ("flash clear"). Tín hiệu `clr` được chốt riêng trong từng slot để chia fanout. Sáu chu kỳ còn lại là chốt yêu cầu và trình tự điều khiển.
- Cái giá của flash clear: mỗi bit nhớ thêm một cổng chặn ở đầu vào D (ước khoảng 1 GE/bit, tức khoảng +60 kGE cho bộ nhớ của mình) và một tín hiệu có fanout khoảng 61 000 phải nhân bản theo nhóm. Bộ nhớ của họ 866 kGE so với 652 kGE của mình cho cùng số bit; phần chênh còn do họ có 2 cổng đọc + 2 cổng ghi trên mỗi slot.
- Phương án giữa: xóa nhiều hàng mỗi chu kỳ (8 hàng: 64 chu kỳ; 32 hàng: 16 chu kỳ), chỉ thêm giải mã ghi theo nhóm, tốn vài kGE. Cả hai cách đều phải sửa thời gian tự xóa sau reset (S7, S8: 513 chu kỳ) trong spec và testbench.

**Các hướng giảm số chu kỳ:**

| Hướng | Ước lợi (KeyGen / Encaps / Decaps) | Giá, rủi ro |
| :--- | :--- | :--- |
| `CLEAR` nhiều hàng mỗi chu kỳ (ví dụ 8 hàng mỗi bank: 512 → 64) | −448 mỗi phép | Thêm giải mã ghi theo nhóm hàng (vài kGE). Đổi thời gian tự xóa sau reset (S7, S8: 513 chu kỳ) trong spec và testbench. Rủi ro thấp |
| Nạp lệnh microcode trước (FETCH chồng lên WAIT của lệnh trước) | khoảng −80 / −90 / −115 | Sửa `ctrl`, mọi bảng thời gian lệnh. Rủi ro thấp đến vừa |
| Keccak hấp thụ có đệm block (nhận word trong lúc hoán vị) | khoảng −130 / −130 / −260 | Đệm 1 088 bit (khoảng +6 kGE). Rủi ro vừa (quy tắc ổn định `ab_ready`) |
| Gộp ADD/SUB vào lệnh trước (INTT + ADD, BMM có cộng dồn) | Encaps, Decaps khoảng −200 đến −400 | Thêm lệnh microcode, sửa lịch `poly_alu`. Rủi ro vừa |
| `ctrl` chạy chồng lệnh (CBD/Keccak song song với ALU) | khoảng −500 đến −900 | Phải phân xử cổng `poly_mem`, theo dõi phụ thuộc. Thay đổi lớn, rủi ro cao |
| Nạp trước seed cho `BMS` (sàn ALU 78 chu kỳ/đa thức, hiện khoảng 92) | tối đa khoảng −220 | Cần `ctrl` chạy chồng; gộp với hướng trên |
| Host 64 bit | khoảng −600 KeyGen | Đổi D1 (giao diện), không còn so ngang với đối chiếu |
| Tăng số làn hoặc 4 bank | NTT và BMM giảm tới một nửa | Đổi D12, sửa lớn `poly_mem`/`poly_alu` |

**Kết quả đợt xung nhịp (D54, OPT4.7):** 1,863 → 1,787 ns (bản làm phẳng, −4,1 %; giữ phân cấp −10 %), ít hơn ước lượng vì bản làm phẳng đổi đường xấu nhất sang nửa nhân hằng của Compress ngay sau đọc RAM (1,756 ns). Mỗi lệnh codec +1 chu kỳ (KeyGen +12). Họ kế tiếp: `sample_ntt` `cfcnt_q` → `cf_q`, `ctrl ir_q` → RAM (khoảng 1,71–1,76 ns).

**Gợi ý thứ tự:** (1) đợt xung nhịp 4 họ đầu, gần như không tốn chu kỳ; (2) `CLEAR` nhanh; (3) nạp lệnh trước và đệm hấp thụ Keccak. Ba bước này ước KeyGen khoảng 5 320 → 4 650 chu kỳ, chu kỳ khoảng 1,7 ns, thời gian KeyGen khoảng 7,9 µs (khoảng 0,81 lần đối chiếu). Các hướng cần `ctrl` chạy chồng lệnh để sau cùng, vì đổi kiến trúc điều khiển.

## 7. Nguồn

Danh sách đầy đủ, số trích dẫn [13]–[22], xem `../ML-KEM/22119035_ref/report_week2/thesis_gate2_2026-10-10/report_src/refs.md`. Các tên chính:
- Xing, Li — Compact Kyber trên FPGA, TCHES 2021.
- Aikata et al. — KaLi (Kyber + Dilithium), 2023.
- Jati et al. — bộ xử lý tập lệnh Kyber có chống lỗi.
- Bisheh-Niasar et al. — Adams Bridge (Caliptra, CHIPS Alliance); mã nguồn có trong `../ML-KEM/adam_bridge/`.
- Niederhagen, Pham — ML-KEM trên OpenTitan OTBN.
- Nguyen et al. — chip 180 nm, 2025.
- Dobias et al. — DiKy, 2025.
- Camacho-Ruiz et al. — HOPE-MLKEM.
- Ranney et al.; Jaiswal et al. — rò rỉ và tiêm lỗi ở phép so sánh FO.
