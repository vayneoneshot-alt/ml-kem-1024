# ML-KEM-1024 Core — Spec khối Codec

| Mục | Nội dung |
| :--- | :--- |
| Phiên bản | v0.10 |
| Ngày | 2026-12-17 |
| Module RTL | `codec` |
| Spec cha | `ML-KEM-1024_Spec_Top.md` v0.6 (mục 4.3, 4.4, 5) |
| Quyết định | D15 (kiểm tra `ek`), D23, D24, D46 (OPT1) |
| Chuẩn | FIPS 203 Alg. 3, 4, 5, 6; Mục 4.2.1 (Compress, Decompress); Mục 7.2 (modulus check) |
| Mô hình tham chiếu | `model/codec.py` (`codec_decode`, `codec_encode`, `compress`, `decompress`); bộ `block/codec` (spec tổng 10.3) |

---

## 1. Chức năng

Mỗi lệnh xử lý **đúng một đa thức** (256 hệ số, 64 word bộ nhớ):

| `cop` | Lệnh | Chiều | $d$ | Nhịp 32 bit | Biến đổi mỗi hệ số |
| :---: | :--- | :--- | :---: | :---: | :--- |
| `4'd0` | `DEC12` | luồng → bộ nhớ | 12 | 96 | `ByteDecode_12`: `a mod q`; nếu `chk`, `a ≥ q` → lỗi |
| `4'd1` | `DD11` | luồng → bộ nhớ | 11 | 88 | `Decompress_11(ByteDecode_11)` |
| `4'd2` | `DD5` | luồng → bộ nhớ | 5 | 40 | `Decompress_5(ByteDecode_5)` |
| `4'd3` | `DD1` | luồng → bộ nhớ | 1 | 8 | `Decompress_1(ByteDecode_1)` (tạo `μ` từ `m`) |
| `4'd8` | `ENC12` | bộ nhớ → luồng | 12 | 96 | `ByteEncode_12` |
| `4'd9` | `CE11` | bộ nhớ → luồng | 11 | 88 | `ByteEncode_11(Compress_11)` |
| `4'd10` | `CE5` | bộ nhớ → luồng | 5 | 40 | `ByteEncode_5(Compress_5)` |
| `4'd11` | `CE1` | bộ nhớ → luồng | 1 | 8 | `ByteEncode_1(Compress_1)` (tạo `m'` từ `w`) |

`cop[3] = 1` là lệnh mã hóa (codec là **nguồn** luồng), `cop[3] = 0` là lệnh giải mã (codec là **đích** luồng). Nguồn/đích bên kia do byte mover chọn (host, `regfile`, Keccak, `c_buf`).

---

## 2. Giao diện

| Cổng | Hướng | Độ rộng | Mô tả |
| :--- | :---: | :---: | :--- |
| `clk`, `rst_n`, `clr` | in | 1 | `clr` xóa bộ đệm bit và bộ đếm (S7) |
| `start`, `cop`, `slot`, `chk` | in | 1, 4, 4, 1 | Lệnh, chốt khi `start` |
| `done` | out | 1 | Xung khi xong: giải mã — word 63 đã ghi; mã hóa — nhịp cuối đã truyền |
| `err` | out | 1 | Xung 1 chu kỳ khi ghi một word có ít nhất một giá trị 12 bit `≥ q` trong `DEC12` có `chk = 1` (một xung mỗi word, cùng chu kỳ ghi). `ctrl` OR vào cờ `ekerr` |
| `ci_data`, `ci_valid`, `ci_ready` | in, in, out | 32, 1, 1 | Luồng vào (lệnh giải mã) |
| `co_data`, `co_valid`, `co_ready` | out, out, in | 32, 1, 1 | Luồng ra (lệnh mã hóa) |
| `r0_*` | — | — | Cổng đọc logic `poly_mem` (mã hóa), trễ 1 chu kỳ |
| `w0_*` | — | — | Cổng ghi logic `poly_mem` (giải mã) |

`ci_ready` và `co_valid` tuân quy tắc ổn định: chỉ hạ ngay sau một lần truyền, hoặc khi lệnh kết thúc.

---

## 3. Định dạng chuỗi bit

`ByteEncode_d` (Alg. 5) đặt bit `j` của hệ số `i` ở bit `i·d + j` của chuỗi; BitsToBytes (Alg. 3) xếp bit thấp của mỗi byte trước. Kết hợp với quy ước byte trong nhịp (byte `t` ở `data[8t+7:8t]`), **luồng là một chuỗi bit LSB-first**: bit `p` của nhịp số `n` là bit `32n + p` của chuỗi. Do đó cả hai chiều chỉ cần một **bộ đệm dịch phải LSB-first**:

```text
Giải mã:  push(nhịp)  : BUF |= ci_data << cnt;  cnt += 32
          pop(d)      : a = BUF[d-1:0];  BUF >>= d;  cnt -= d
Mã hóa:   push(y, d)  : BUF |= y << cnt;  cnt += d
          pop(32)     : co_data = BUF[31:0];  BUF >>= 32;  cnt -= 32
```

| Thành phần | Kích thước |
| :--- | :--- |
| `BUF` | 224 bit (OPT1 D46: 176; D54: 224). Giải mã chỉ dùng 80 bit thấp (đủ cho `4d − 1 + 32 ≤ 79`); mã hóa dùng cả 224 bit để luôn có tới 3 word trên đường (mục 5.4) |
| `cnt` | 7 bit |
| Đơn vị hệ số | 4 làn (một word bộ nhớ = 4 hệ số mỗi bước) |

---

## 4. Các phép biến đổi

### 4.1. `ByteDecode_12` và modulus check
Với `a` là giá trị 12 bit thô ($0 \le a < 4096 < 2q$):
```text
coef = (a >= q) ? a - q : a                 // = a mod q, đúng Alg. 6 với d = 12
err  = chk && (a >= q)                      // Mục 7.2: ek hợp lệ ⇔ mọi a < q
```
Giá trị ghi vào bộ nhớ **luôn** là `a mod q`, kể cả khi `err` (Spec_Top mục 4.4). `chk = 1` chỉ dùng cho `t̂` của Encaps; Decaps dùng `chk = 0`.

### 4.2. Compress (Mục 4.2.1)
$\mathrm{Compress}_d(x) = \lceil (2^d/q)\cdot x \rfloor \bmod 2^d$. Vì $q$ lẻ, phép làm tròn bằng:
$$\mathrm{Compress}_d(x) = \left\lfloor \frac{x \cdot 2^d + 1664}{q} \right\rfloor \bmod 2^d$$
Phép chia cho $q$ thay bằng nhân hằng (đã kiểm vét cạn với mọi $N \le (q-1)\cdot 2^{11} + 1664 = 6\,817\,408$):
```text
N = (x << d) + 1664                         // N < 2^23
t = (N * 2580335) >> 33                     // = floor(N / q), 2580335 = ceil(2^33 / q)
y = t[d-1:0]                                // mod 2^d
```
Một bộ nhân 23 × 22 bit mỗi làn, 4 làn. Đã kiểm công thức đúng với mọi $x \in [0, q-1]$ cho $d \in \{1, 5, 11\}$.

### 4.3. Decompress
$\mathrm{Decompress}_d(y) = \lceil (q/2^d)\cdot y \rfloor$, chính xác bằng:
```text
x = (y * 3329 + (1 << (d-1))) >> d          // kết quả trong [0, q-1]
```
Đã kiểm vét cạn mọi $y < 2^d$ cho $d \in \{1, 5, 11\}$. Với $d = 1$: `0 → 0`, `1 → 1665`.

### 4.4. `ENC12`
Hệ số đã nằm trong $[0, q-1]$, đẩy thẳng 12 bit vào `BUF`.

---

## 5. Vi kiến trúc và thời gian

### 5.1. Lệnh giải mã (`DEC12`, `DD11`, `DD5`, `DD1`)
- Nhận nhịp khi `cnt + 32 ≤ 80` (`ci_ready = 1`).
- Mỗi chu kỳ, nếu `cnt ≥ 4d`: pop 4 hệ số, biến đổi (mục 4), ghi word `w` qua `w0`, `w ← w + 1`.
- Kết thúc khi đã ghi word 63 và đã nhận đủ số nhịp; `cnt` phải về 0.

| Lệnh | Hệ số/nhịp | Thông lượng | Số chu kỳ (luồng không chặn) |
| :--- | :---: | :--- | :--- |
| `DEC12` | 2,67 | 3 nhịp → 2 word | ≈ 96 |
| `DD11` | 2,9 | 11 nhịp → 8 word | ≈ 88 |
| `DD5` | 6,4 | bị chặn bởi 1 word ghi/chu kỳ | ≈ 64 + độ trễ |
| `DD1` | 32 | 1 nhịp → 8 word | ≈ 64 + độ trễ |

### 5.2. Lệnh mã hóa (`ENC12`, `CE11`, `CE5`, `CE1`)
- Đọc word `w` qua `r0` khi `cnt + 4d` (tính cả word đang đọc dở) `≤ 80`.
- Dữ liệu về (trễ 1 chu kỳ): 4 làn Compress (trừ `ENC12`), push `4d` bit.
- `co_valid = 1` khi `cnt ≥ 32`; truyền xong thì pop 32 bit.
- Kết thúc khi đã truyền đủ số nhịp của bảng mục 1; `cnt` phải về 0.

### 5.3. Đích của luồng ra
| Ngữ cảnh | Đích (byte mover) |
| :--- | :--- |
| KeyGen: `ek` | Host + Keccak (H) |
| KeyGen: `dk` | Host |
| Encaps: `c` | Host (`CDST = HOST`) |
| Decaps: `c'` | Bộ so `CCMP` với `c_buf` (`CDST = CCMP`) |
| Decaps: `m'` (`CE1`) | `regfile.m` |

### 5.4. RTL (P2.7)
`rtl/codec/mk_codec.sv`. `start` ở chu kỳ S chốt `cop`, `slot`, `chk`. `done = 1` **cùng chu kỳ** ghi word 63 (giải mã) hoặc truyền nhịp cuối (mã hóa); chu kỳ sau đã rảnh, `BUF` và bộ đếm về 0.

- Giải mã: `ci_ready` tính cả phần lấy ra cùng chu kỳ, `cnt + 32 ≤ 80 + (lấy ? 4d : 0)`. Điều kiện này chỉ dùng thanh ghi nội bộ, không phụ thuộc tín hiệu ngoài, và vẫn giữ quy tắc ổn định. Điều kiện lấy ra (`pop = act && giải mã && cnt ≥ 4d`) cũng chỉ dùng thanh ghi nên từ D53 được tính trước một chu kỳ từ trạng thái kế tiếp rồi chốt (`pop_q`), bỏ phép giải mã `d` và so sánh `cnt` khỏi đường `cop_q` → `w0_en` → giải mã ghi của `poly_mem`; assertion so mỗi chu kỳ với công thức.
- Mã hóa (từ OPT1): đọc `poly_mem` qua `r0` (trễ 1), Compress tổ hợp trên dữ liệu đọc về rồi chốt vào thanh ghi `y_q` (cờ `v_q`), chu kỳ sau mới đẩy vào `BUF`. Đọc word mới khi `cnt + 4d·(1 + pend + v) ≤ 176`, với `pend` là word đang đọc và `v` là word đang nằm ở `y_q`. Điều kiện không tính nhịp sắp ra (phụ thuộc `co_ready` bên ngoài), nên luôn an toàn khi đích dừng.

Số chu kỳ từ `start` tới `done` khi nguồn/đích không chặn (đo ở kiểm khối, bằng nhau với mọi dữ liệu):

| | `DEC12` | `DD11` | `DD5` | `DD1` | `ENC12` | `CE11` | `CE5` | `CE1` |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| Trước OPT1 (`BUF` 80, Compress tổ hợp) | 97 | 89 | 65 | 65 | 193 | 201 | 81 | 66 |
| Sau OPT1 (`BUF` 176, thanh ghi sau Compress) | 97 | 89 | 65 | 65 | 99 | 91 | 67 | 67 |
| **Sau D54 (cổng ghi có thanh ghi, Compress hai tầng, `BUF` 224)** | **98** | **90** | **66** | **66** | **100** | **92** | **68** | **68** |

**D54 (OPT4.7, đường tổng hợp):** (1) giải mã: `w0_en`, `w0_slot`, `w0_w`, `w0_data`, `err` ra từ thanh ghi (dữ liệu về 0 khi không ghi), `done` của lệnh giải mã trễ theo 1 chu kỳ, vẫn trùng lần ghi word 63; codec nội bộ đã rảnh từ chu kỳ trước. (2) mã hóa: Compress tách hai tầng. Chu kỳ dữ liệu đọc về: tích `m = x·2580335` (34 bit, 4 làn) chốt vào `mq` (`ENC12` chốt thẳng vào `rq`); chu kỳ sau: dịch, cộng hằng, chọn bit → `y_q`; chu kỳ sau nữa đẩy vào `BUF`. Có tới 3 word trên đường, điều kiện đọc là `cnt + 4d·(1 + pend + pend2 + v) ≤ 224`. Mỗi lệnh dài thêm 1 chu kỳ. Lý do: các đường `cop_q` → Decompress → ghi RAM (1,94 ns) và đọc RAM → Compress → `y_q` (1,93 ns) ở `m14`; riêng Compress từ thanh ghi đã dài 2,16 ns nên phải tách trong Compress.

Sau OPT1 chiều mã hóa đạt gần mức nhịp ra (96, 88, 40, 8 nhịp, cộng độ trễ đọc và tầng thanh ghi). `CE1` chậm thêm 1 chu kỳ vì tầng thanh ghi. Chiều giải mã không đổi.

**Nhận xét về `ENC12`, `CE11` trước OPT1:** với `BUF` 80 bit và đọc trễ 1, khi còn một word đang đọc thì `cnt + 2·4d > 80` với 4d = 48 hoặc 44. Vì vậy chỉ đọc được một word mỗi 2 chu kỳ (24 hoặc 22 bit/chu kỳ), chậm gần gấp đôi tốc độ nhịp ra (32 bit/chu kỳ).

#### OPT1: nâng `BUF` và chèn tầng thanh ghi sau Compress (đã áp dụng, D46)

**Trạng thái:** đã làm (2026-12-17). Phân tích ban đầu (giữ để tham khảo) dự kiến `BUF` 128 bit. Mô hình chu kỳ cho thấy khi có cả tầng thanh ghi (phương án B), 128 bit chưa đủ, nên chốt 176 bit (xem bảng chọn độ rộng ở cuối mục này).

**Vì sao mã hóa chậm.** Mỗi lần đọc một word bộ nhớ, codec đẩy 4d bit vào `BUF` (48 bit với `ENC12`, 44 bit với `CE11`). Dữ liệu đọc về sau 1 chu kỳ. Codec chỉ được phát lệnh đọc khi chắc chắn còn chỗ cho cả word đang trên đường về lẫn word mới: `cnt + 4d·(1 + số word đang đọc) ≤ dung lượng BUF`. Với 80 bit, `cnt + 2·48 = cnt + 96 > 80` dù `cnt = 0`. Vì vậy không bao giờ có hai word cùng trên đường, mỗi 2 chu kỳ chỉ đọc được 1 word (24 bit/chu kỳ), trong khi đầu ra lấy 32 bit/chu kỳ.

**Phương án A — `BUF` 128 bit.**
- Đúng chức năng: không đổi. Chuỗi bit vẫn LSB-first và vẫn dùng một bộ đệm cho hai chiều; chỉ đổi hằng 80 thành 128, còn `cnt` tăng từ 7 lên 8 bit.
- Giao diện, các khối khác, microcode, mô hình: không đổi. `ctrl` chờ `done` nên không phụ thuộc số chu kỳ của codec.
- Hằng thời gian (C5): vẫn giữ, vì điều kiện đọc chỉ phụ thuộc `cnt` và số word đang đọc, không phụ thuộc giá trị hệ số.
- Chi phí: thêm 48 flip-flop. Bộ dịch và mux ghép vào `BUF` rộng thêm khoảng 60%. Ước tính thêm vài nghìn cell (codec hiện 11 600), cần đo lại bằng Yosys.
- Lợi ích ước tính: `ENC12`, `CE11` giảm từ 193/201 xuống gần mức nhịp ra (khoảng 100/90 chu kỳ). Con số chính xác phải đo. Khi đích là host chậm hoặc Keccak (`ek` vào H, Keccak dừng 24 chu kỳ sau mỗi 34 word), phần lợi nhỏ hơn vì đích đã là nút cổ chai. Lợi rõ nhất ở Decaps (đích `CCMP` luôn sẵn sàng).

**Phương án B — chèn một tầng thanh ghi sau Compress.**
- Mục đích: cắt đường dài nhất trong module `codec` (độ sâu 60 khi giữ phân cấp: dữ liệu đọc RAM → nhân hằng 23 × 22 bit của Compress → dịch ghép vào `BUF`), đưa xuống khoảng mức của các khối khác (≤ 40).
- **Đính chính (P5.2):** khi tổng hợp cả core, đường tới hạn (3,217 ns với Nangate45) nằm ở `poly_alu` (đọc RAM → butterfly → bộ nhân), không ở `codec`. Vì vậy OPT1 rút ngắn đường của `codec` nhưng một mình không nâng tần số tối đa; xem `syn/report.md` mục 2.4 và đề xuất OPT2 trong plan. Độ sâu 60 và 40 ở trên là thước đo tương đối bằng Yosys generic lúc phân tích, không phải số báo cáo.
- Đúng chức năng và hằng thời gian: không đổi, vì độ trễ thêm là cố định.
- Tác dụng phụ: từ lúc đọc tới lúc đẩy vào `BUF` mất 2 chu kỳ thay vì 1, nên có thể có tới 2 word đang trên đường. Nếu giữ `BUF` 80 bit thì còn chậm hơn hiện nay (khoảng 1 word mỗi 3 chu kỳ, `ENC12` gần 290 chu kỳ). Vì vậy **B chỉ nên làm cùng A**: với `BUF` 128 bit, một word đang trên đường và một word mới vẫn đủ chỗ khi `cnt ≤ 32`. Cần đo xem 128 bit có đạt gần tốc độ nhịp ra không, hay phải lên khoảng 160 bit.
- Chi phí: 44 flip-flop cho 4 hệ số đã nén, cộng 1 bit hợp lệ.
- Chiều giải mã không cần tầng này: Decompress chỉ là nhân 11 × 12 bit với hằng 3329, nông hơn nhiều.

**Rủi ro kiểm chứng:** thấp. Testbench codec đã so mọi giá trị với kyber-py và với đáp án độc lập, kiểm số chu kỳ bằng nhau cho mọi dữ liệu cùng `cop`, nhưng không cố định con số tuyệt đối. Sau khi sửa chỉ cần chạy lại, đo số chu kỳ và Yosys, rồi cập nhật bảng số chu kỳ ở trên.

**Chọn độ rộng `BUF` (mô hình chu kỳ, khớp RTL ở 80 bit và 176 bit).** Số chu kỳ `ENC12` / `CE11`, đích không chặn:

| `BUF` (bit) | Không có tầng thanh ghi | Có tầng thanh ghi (B) |
| ---: | :---: | :---: |
| 80 | 193 / 201 | 257 / 265 |
| 128 | 98 / 106 | 130 / 131 |
| 160 | 98 / 90 | 99 / 106 |
| **176** | 98 / 90 | **99 / 91** |

Lý do: có tầng thanh ghi thì từ lúc đọc tới lúc đẩy vào `BUF` mất 2 chu kỳ. Để ra 32 bit mỗi chu kỳ, codec phải đọc 2 word trong 3 chu kỳ, tức thường có 2 word trên đường. Điều kiện đọc phải chừa chỗ cho cả hai, cộng phần đang chờ ra. Với `ENC12` cần khoảng `cnt` tới 32 cộng 3 × 48 = 176 bit. Rộng hơn 176 không nhanh thêm.

Chi phí của `BUF` rộng hơn chỉ nằm ở chiều mã hóa: chiều giải mã chỉ thao tác trên 80 bit thấp, nên bộ dịch của nó không đổi.

### 5.5. Hằng thời gian
Số chu kỳ của mỗi lệnh chỉ phụ thuộc `cop` và nhịp của nguồn/đích bên ngoài, không phụ thuộc giá trị hệ số. Đặc biệt `CE11`/`CE5` trong Decaps (dữ liệu `c'` bí mật) có thời gian cố định khi đích là `CCMP` (luôn sẵn sàng).

---

## 6. Yêu cầu và assertion

| Mã | Yêu cầu |
| :--- | :--- |
| C1 | Mỗi lệnh nhận/xuất đúng số nhịp trong bảng mục 1 và ghi/đọc đúng 64 word |
| C2 | Sau mỗi lệnh `cnt = 0` |
| C3 | Hệ số ghi vào bộ nhớ nằm trong $[0, q-1]$ |
| C4 | `err` chỉ có thể lên khi `cop = DEC12` và `chk = 1` |
| C5 | Không nhánh phụ thuộc dữ liệu; Compress/Decompress là tổ hợp hoặc pipeline cố định |
| C6 | `clr` xóa `BUF`, `cnt`, bộ đếm word |

---

## 7. Nhật ký thay đổi
| Phiên bản | Ngày | Nội dung |
| :--- | :--- | :--- |
| v0.1 | 2026-12-03 | Bản nháp đầu |
| v0.2 | 2026-12-04 | P2.7: RTL `codec`. Mục 5.4 (mới): thời gian `start`/`done` của RTL, `ci_ready` tính phần lấy ra cùng chu kỳ, số chu kỳ đo được, nhận xét thông lượng `ENC12`/`CE11`. Mục 2: `err` một xung mỗi word. Giao diện không đổi |
| v0.3 | 2026-12-04 | Mục 5.4: phân tích nâng `BUF` 128 bit và chèn tầng thanh ghi sau Compress; để sau (plan OPT1). RTL không đổi |
| v0.4 | 2026-12-04 | Mục 5.4: đính chính, đường dài nhất cả core (làm phẳng) ở `poly_alu`, không ở `codec` (P5.2) |
| v0.5 | 2026-12-05 | Mục 5.4: đường tới hạn cả core ghi theo số Nangate45 |
| v0.6 | 2026-12-17 | OPT1 (D46): `BUF` 176 bit (giải mã vẫn dùng 80 bit), thanh ghi `y_q` sau Compress. `ENC12` 193 → 99, `CE11` 201 → 91, `CE5` 81 → 67, `CE1` 66 → 67 chu kỳ. Mục 3, 5.4 cập nhật |
| v0.7 | 2026-12-17 | D47: Compress tính bằng `((x · 2580335) << d) + 1664 · 2580335` (bằng nhau từng bit với công thức mục 4.2, kiểm vét cạn `x` < q), một phép nhân hằng 12 × 22 bit chung cho mọi `d`. Số chu kỳ không đổi |
| v0.8 | 2026-12-17 | D50: `ci_ready` tính trước một chu kỳ từ trạng thái kế tiếp và chốt lại (vẫn chỉ phụ thuộc thanh ghi nội bộ, giá trị từng chu kỳ không đổi; assertion so với công thức mục 5.4). Số chu kỳ không đổi |
| v0.9 | 2026-12-17 | D53: điều kiện lấy ra của giải mã (`pop`) chốt sẵn như `ci_ready` (D50). Giá trị từng chu kỳ và số chu kỳ không đổi |
| v0.10 | 2026-12-17 | D54: cổng ghi giải mã có thanh ghi (`done` giải mã trễ 1, trùng lần ghi cuối); Compress hai tầng (`mq`), `BUF` 224 bit. Mỗi lệnh dài thêm 1 chu kỳ |
