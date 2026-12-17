# ML-KEM-1024 Core — Spec khối NTT/ALU

| Mục | Nội dung |
| :--- | :--- |
| Phiên bản | v0.12 (bản nháp) |
| Ngày | 2026-12-17 |
| Module RTL | `poly_alu` (gồm 8 `bf_unit`: 4 làn dùng chung, 4 làn chỉ cho BMS; ROM zeta, bộ lập lịch) |
| Spec cha | `ML-KEM-1024_Spec_Top.md` v0.8 (mục 4.3, 4.4, 5) |
| Quyết định | D8 (4 butterfly), D9 (Barrett), D38, D45 (`L_MM = 3`), D53 (`L_MM = 4`, tổng Karatsuba chốt sẵn), D47 (cổng RAM có thanh ghi), D48 (radix-4), D49 (thanh ghi toán hạng BaseMul), D12 (2 bank XOR), D13 (ALU dùng chung), D23, D26 |
| Chuẩn | FIPS 203 Alg. 9 (NTT), 10 (NTT⁻¹), 11 (MultiplyNTTs), 12 (BaseCaseMultiply) |
| Mô hình tham chiếu | `model/alu.py` (chức năng), `model/alu_cycle.py` (theo chu kỳ, D26) — khớp nhau và khớp kyber-py; core chạy với mô hình theo chu kỳ đạt `smoke`, `basic`, `fault` |

Mục O6, O12 của decisions được đề xuất trong spec này và **đã duyệt** 2026-12-04.

---

## 1. Chức năng

| Lệnh | `aop` | Toán hạng | Kết quả |
| :--- | :---: | :--- | :--- |
| `NTT` | `3'd0` | `dst` | `dst ← NTT(dst)` tại chỗ (Alg. 9) |
| `INTT` | `3'd1` | `dst` | `dst ← NTT⁻¹(dst)` tại chỗ, đã nhân $128^{-1}$ (Alg. 10) |
| `BMS` | `3'd2` | `dst`, `g`, `acc` | `dst ← (acc ? dst : 0) + F ∘ ĝ`, `F` lấy từ luồng `sample_ntt` |
| `BMM` | `3'd3` | `dst`, `f`, `g`, `acc` | `dst ← (acc ? dst : 0) + f̂ ∘ ĝ`, cả hai từ bộ nhớ |
| `ADD` | `3'd4` | `dst`, `a`, `b` | `dst ← a + b` (theo từng hệ số, mod q) |
| `SUB` | `3'd5` | `dst`, `a`, `b` | `dst ← a − b` |

`∘` là MultiplyNTTs (Alg. 11). Mọi đầu vào và đầu ra nằm trong $[0, q-1]$.

---

## 2. Giao diện

| Cổng | Hướng | Độ rộng | Mô tả |
| :--- | :---: | :---: | :--- |
| `clk`, `rst_n`, `clr` | in | 1 | Như Spec_Top mục 9; `clr` xóa thanh ghi pipeline |
| `start` | in | 1 | Xung lệnh |
| `aop` | in | 3 | Mã lệnh (mục 1) |
| `s_dst`, `s_a`, `s_b` | in | 4 mỗi cổng | Slot: `dst`; `a` = `f` (BMM) hoặc `a` (ADD/SUB); `b` = `g` (BMS/BMM) hoặc `b` (ADD/SUB) |
| `acc` | in | 1 | Cộng dồn (BMS/BMM) |
| `done` | out | 1 | Xung khi lệnh xong (mọi ghi đã vào bộ nhớ) |
| `si_data`, `si_valid`, `si_ready` | in, in, out | 48, 1, 1 | Luồng từ `sample_ntt` (chỉ dùng trong BMS) |
| `r0_*`, `r1_*` | — | — | Hai cổng đọc logic của `poly_mem` (spec Ctrl/Mem/HostIF mục A.2), trễ 1 chu kỳ |
| `w0_*`, `w1_*` | — | — | Hai cổng ghi logic |

Mỗi cổng logic mang `{en, slot[3:0], w[5:0], data[47:0]}`. Hai cổng dùng cùng chu kỳ **PHẢI** trỏ tới hai bank khác nhau (`bank = parity(slot) XOR parity(w)`).

**RTL (P2.4):** `rtl/poly_alu/mk_poly_alu.sv`. Thời gian: `start` ở chu kỳ S chốt `aop`, slot, `acc`; chu kỳ tương đối t = 0 là S+1 (lần phát đọc sớm nhất). `done = 1` đúng một chu kỳ, ở t = số chu kỳ trong bảng mục 4 (chu kỳ sau lần ghi cuối). `start` khi đang bận và `aop` > 5 là lỗi (assertion). `si_ready = 1` chỉ ở chu kỳ bắt đầu một word của BMS và chỉ khi `si_valid = 1` (A7; từ D42 mỗi chu kỳ có `si_valid` là một word), nên `si_ready` phụ thuộc tổ hợp vào `si_valid`.

---

## 3. Số học

### 3.1. Cộng, trừ mod q
```text
madd(a, b) = (a + b >= q) ? a + b - q : a + b
msub(a, b) = (a >= b) ? a - b : a - b + q
```

### 3.2. Nhân mod q — Barrett (D9)
Với $x = a \cdot b$, $0 \le x \le (q-1)^2 < 2^{24}$:
```text
t = (x * 5039) >> 24          // 5039 = floor(2^24 / q), x*5039 < 2^37
r = x - t * q                 // 0 <= r < 2q   (đã kiểm vét cạn mọi x)
mmul(a, b) = (r >= q) ? r - q : r
```
Bốn bộ `mmul` (một cho mỗi làn). Độ trễ `L_MM` chu kỳ (0 đến 4 tầng thanh ghi) ghi trong package; bộ lập lịch tính theo hằng số này. **Hiện là `L_MM = 4` (D53, OPT4.6)**: NTT 145, NTT⁻¹ 177, BMM 142, BMS 78 (công thức mục 4.6). Trước đó `L_MM = 3` (D45, OPT2), số trước radix-4: `L_BF = 5`, NTT 252 chu kỳ, NTT⁻¹ 320, `L_BMW = 10`. Trước đó là `L_MM = 2` (D38): `L_BF = 4`, NTT 245, NTT⁻¹ 312, `L_BMW = 8`.

**Giải thích: độ trễ nhân `L_MM` là gì, vì sao phải chọn (hỏi đáp 2026-12-04).**
- `mmul` là một chuỗi tính nối tiếp: nhân `a·b` (12 × 12 bit), nhân `x·5039`, nhân `t·q`, trừ, so sánh rồi trừ q. Tín hiệu phải chạy hết chuỗi này trong một chu kỳ clock nếu không có thanh ghi ở giữa.
- `L_MM` là số tầng thanh ghi chèn vào chuỗi đó, cũng là số chu kỳ từ lúc đưa `a`, `b` vào tới lúc có kết quả:
  - `L_MM = 0`: không có thanh ghi; cả chuỗi (cộng thêm phần đọc RAM và cộng/trừ của butterfly) nằm trong một chu kỳ. Đường dài nhất rất dài nên tần số clock tối đa của cả chip thấp.
  - `L_MM = 1`: một thanh ghi, thường đặt sau `a·b`. Đường dài nhất còn khoảng một nửa.
  - `L_MM = 2`: hai thanh ghi (sau `a·b` và sau `t`). Chọn ở D38.
  - `L_MM = 3` (D45, OPT2): như 2, thêm một thanh ghi **đầu vào** `(a, b)` trước phép nhân 12 × 12. Đường "chọn toán hạng → `y` → nhân" (3,3 ns, chiếm 39 % + 22 % + 39 %) bị cắt giữa `y` và bộ nhân.
  - `L_MM = 4` (D53, OPT4.6): như 3, thêm một thanh ghi giữ phần dư `r = x − t·q` (13 bit) trước phép trừ có điều kiện. Đường "`t·q`, trừ, so sánh → `madd`/`msub` của butterfly → mux ghi" (khoảng 2,05 ns ở `m13`) bị cắt giữa phép trừ và so sánh.
- Đổi lại, mỗi tầng thanh ghi làm mỗi lệnh dài thêm vài chu kỳ (bảng 4.3–4.5: từ `L_MM` = 0 lên 2, NTT thêm 14 chu kỳ, NTT⁻¹ thêm 16, mỗi BMM thêm 4) và tốn thêm vài chục flip-flop mỗi làn. Thời gian thực của một op = số chu kỳ × chu kỳ clock. Số chu kỳ tăng ít, còn clock có thể nhanh lên nhiều, nên thường `L_MM` lớn hơn lại nhanh hơn.
- Phải chọn trước P2.4, vì `L_MM` là hằng số mà bộ lập lịch của `poly_alu`, công thức số chu kỳ, assertion thời gian và mô hình `alu_cycle.py` đều dùng. Chọn dựa trên số liệu tổng hợp của `mmul` (độ dài đường dài nhất, số cell) ở P2.3.

**RTL (P2.3):** `rtl/mmul/mk_mmul.sv`, tham số `LAT` (mặc định `L_MM` trong `mk_pkg`). `LAT = 1`: thanh ghi sau `x = a·b`. `LAT = 2`: thanh ghi sau `x` và sau `t` (giữ cả `x`). `LAT = 3` (D45): thêm thanh ghi `ai`, `bi` ở đầu vào rồi như `LAT = 2`. Pipeline luôn chạy, không có enable; `rst_n` và `clr` xóa mọi thanh ghi. Assertion: đầu vào ≥ q.

**Số liệu tổng hợp (P2.3, Yosys 0.46 `synth -flatten`, cổng logic chung, chưa có thư viện công nghệ).** "Độ sâu" là số tầng cổng trên đường dài nhất giữa hai thanh ghi hoặc giữa cổng vào/ra (`ltp -noff`). Đây là thước đo tương đối, không phải nano giây, chỉ dùng để so các giá trị `L_MM` khi chọn D38; số báo cáo của cả core là số Nangate45 ở `syn/report.md` mục 2.

| Khối | `L_MM` | Cell | Flip-flop | Độ sâu |
| :--- | :---: | ---: | ---: | ---: |
| `mmul` | 0 | 2230 | 0 | 76 |
| `mmul` | 1 | 2257 | 24 | 51 |
| `mmul` | 2 | 2260 | 49 | 31 |
| `bf_unit` (1 làn) | 0 | 2908 | 0 | 107 |
| `bf_unit` (1 làn) | 1 | 2929 | 37 | 71 |
| `bf_unit` (1 làn) | 2 | 3001 | 75 | 42 |

Số chu kỳ thêm mỗi op khi `L_MM` từ 0 lên 2 (NTT +14, NTT⁻¹ +16, mỗi BMM/BMS +4): KeyGen (8 NTT, 16 BMS) +176; Encaps (4 NTT, 5 NTT⁻¹, 16 BMS, 4 BMM) +216; Decaps (thêm 4 NTT, 4 BMM, 1 NTT⁻¹) +304. Từ 0 lên 1 bằng một nửa.

### 3.3. Butterfly (`bf_unit`, 4 làn; BMS dùng thêm 4 làn, D42)
| Chế độ | Đầu vào | Đầu ra |
| :--- | :--- | :--- |
| CT (NTT) | `a`, `b`, `ζ` | `t = mmul(ζ, b)`; `a' = madd(a, t)`; `b' = msub(a, t)` |
| GS (INTT) | `a`, `b`, `ζ` | `a' = madd(a, b)`; `b' = mmul(ζ, msub(b, a))` |
| SCALE | `b`, `ζ = 3303` | `b' = mmul(3303, b)` (GS với `a = 0`) |

$3303 = 128^{-1} \bmod q$.

**RTL (P2.3):** `rtl/bf_unit/mk_bf_unit.sv`, một làn, cổng `gs` (0 = CT, 1 = GS), `a`, `b`, `z` → `a_o`, `b_o`, trễ `L_MM` chu kỳ. Hai chế độ khác dùng lại CT/GS, không cần phần cứng riêng:
- SCALE = GS với `a = 0`, `z = 3303`: `b_o = mmul(3303, b)`.
- Nhân rời (BaseMul, mục 4.4) = CT với `a = 0`: `a_o = madd(0, t) = mmul(z, b)`.

Chỉ một giá trị 12 bit đi theo bộ nhân qua `L_MM` thanh ghi: `a` (CT) hoặc `madd(a, b)` (GS). `madd`, `msub` nằm trong `mk_pkg`.

### 3.4. ROM zeta
128 hằng 12 bit, `ZETA[k] = 17^{BitRev7(k)} mod q`. RTL sinh file `zeta.svh` bằng script Python và **PHẢI** khớp bảng dưới (đọc theo hàng, `k = 8·hàng + cột`):

```text
k=  0:    1 1729 2580 3289 2642  630 1897  848
k=  8: 1062 1919  193  797 2786 3260  569 1746
k= 16:  296 2447 1339 1476 3046   56 2240 1333
k= 24: 1426 2094  535 2882 2393 2879 1974  821
k= 32:  289  331 3253 1756 1197 2304 2277 2055
k= 40:  650 1977 2513  632 2865   33 1320 1915
k= 48: 2319 1435  807  452 1438 2868 1534 2402
k= 56: 2647 2617 1481  648 2474 3110 1227  910
k= 64:   17 2761  583 2649 1637  723 2288 1100
k= 72: 1409 2662 3281  233  756 2156 3015 3050
k= 80: 1703 1651 2789 1789 1847  952 1461 2687
k= 88:  939 2308 2437 2388  733 2337  268  641
k= 96: 1584 2298 2037 3220  375 2549 2090 1645
k=104: 1063  319 2773  757 2099  561 2466 2594
k=112: 2804 1092  403 1026 1143 2150 2775  886
k=120: 1722 1212 1874 1029 2110 2935  885 2154
```

**γ của BaseCaseMultiply không cần ROM riêng.** Với $\gamma_i = 17^{2\,\mathrm{BitRev7}(i)+1}$ (Alg. 11), đã kiểm:
$$\gamma_{2w} = \mathrm{ZETA}[64 + w], \qquad \gamma_{2w+1} = q - \mathrm{ZETA}[64 + w], \qquad w = 0..63$$

Hai cổng đọc ROM (NTT tầng `len = 2` cần 2 zeta/chu kỳ).

---

## 4. Lịch thực hiện

Ký hiệu: word `w` của slot `s` chứa `f[4w .. 4w+3]`. "Cặp word" là hai word đọc cùng chu kỳ qua `r0`, `r1` và ghi cùng chu kỳ qua `w0`, `w1`.

**Từ D48 (2026-12-17), RTL chạy NTT/NTT⁻¹ theo lịch radix-4 ở mục 4.6.** Mục 4.1, 4.2 vẫn mô tả đúng phép tính từng tầng (cặp, zeta); chỉ cách gộp tầng và thứ tự phát lệnh đổi.

### 4.1. NTT (Alg. 9)
Bảy tầng `len = 128, 64, 32, 16, 8, 4, 2`. Ở tầng `len`, khối `b` (`b = 0 .. 128/len − 1`) dùng
$$k = 128/\text{len} + b, \qquad \zeta = \mathrm{ZETA}[k]$$

**Tầng `len ≥ 4`** (khoảng cách word `d = len/4` = 32, 16, 8, 4, 2, 1):
- Mỗi chu kỳ: một cặp `(w, w + d)` với `w` thuộc nửa đầu khối (`bit log2(d)` của `w` bằng 0). Làn `l` làm CT trên `(A[l], B[l])`, cả 4 làn cùng `ζ` của khối.
- `w` và `w + d` chỉ khác một bit nên khác parity → **luôn khác bank**.
- 32 cặp/tầng → 32 chu kỳ phát lệnh.

**Tầng `len = 2`:**
- Mỗi chu kỳ: hai word `(w, w+1)`, `w` chẵn (khác bank). Trong mỗi word, làn tạo 2 butterfly `(c0, c2)` và `(c1, c3)`; word `w` dùng `ζ = ZETA[64 + w]`.
- 4 butterfly/chu kỳ, 32 chu kỳ.
- Đầu ra word: `{c0 + t0, c1 + t1, c0 − t0, c1 − t1}` với `t0 = ζ·c2`, `t1 = ζ·c3`.

### 4.2. NTT⁻¹ (Alg. 10)
Tầng `len = 2, 4, 8, ..., 128`, chế độ GS. Ở tầng `len`, khối `b` dùng
$$k = 256/\text{len} - 1 - b$$
- **`len = 2`:** hai word `(w, w+1)`/chu kỳ, word `w` dùng `ZETA[127 − w]`; đầu ra `{a0', a1', b0', b1'}` với `(a0', b0') = GS(c0, c2)`, `(a1', b1') = GS(c1, c3)`.
- **`len ≥ 4`:** cặp `(w, w + len/4)` như NTT, chế độ GS.
- **SCALE:** sau tầng 128, mỗi chu kỳ đọc 1 word (`r0`), 4 làn SCALE, ghi lại (`w0`). 64 chu kỳ.

### 4.3. Phụ thuộc giữa các tầng
Tính toán tại chỗ; tầng sau đọc word mà tầng trước ghi. Bộ lập lịch **PHẢI** chờ mọi ghi của tầng trước hoàn tất (độ trễ pipeline `L_BF = 1 (đọc RAM) + L_MM + 1 (ghi)`) trước khi phát đọc đầu tiên của tầng sau. Trong một tầng, mỗi word được đọc và ghi đúng một lần nên không có xung đột.

**Từ D47 (OPT-RAM, 2026-12-17):** bốn cổng `poly_mem` của `poly_alu` ra từ thanh ghi. Lệnh đọc quyết định ở t tới RAM ở t + 1; kết quả ghi tính ở t tới RAM ở t + 1. Vì vậy `L_BF = L_MM + 3`, khoảng chờ giữa hai tầng là `L_MM + 2`, và mọi lệnh dài thêm 1 chu kỳ đầu (đọc) cộng 1 chu kỳ cuối (ghi). Với `L_MM` = 3: NTT 260, NTT⁻¹ 329, BMM 139, BMS 75, ADD/SUB 67 (khác parity) và 131 (cùng parity). Công thức trong testbench: NTT 239 + 7·`L_MM`, NTT⁻¹ 305 + 8·`L_MM`, BMM 133 + 2·`L_MM`. Lý do: cắt hai đường dài nhất qua RAM bằng flip-flop (phát địa chỉ đọc, kết quả `mmul` → ghi), xem `syn/report.md` mục 2.10.

Bảng dưới là trước D47 (số chu kỳ đo bằng `model/alu_cycle.py`, từ lệnh đọc đầu tiên tới `done`, `L_BF = L_MM + 2`):

| Lệnh | Công thức | `L_MM` = 0 | 1 | 2 | 3 |
| :--- | :--- | :---: | :---: | :---: | :---: |
| NTT | 224 + 7 × (`L_BF` − 1) | 231 | 238 | 245 | 252 |
| NTT⁻¹ | 288 + 8 × (`L_BF` − 1) | 296 | 304 | 312 | 320 |

**Quan sát (P1.6):** vì mỗi tầng phát đọc từ word thấp lên cao, word ghi muộn nhất của tầng trước luôn được tầng sau đọc muộn; bỏ hẳn khoảng chờ giữa các tầng vẫn đúng khi `L_BF` nhỏ (đã thử `L_MM` = 0..2, tiết kiệm khoảng 12 chu kỳ mỗi NTT). Spec **giữ** khoảng chờ cho đơn giản và để assertion A3 dễ kiểm; đây là một hướng tối ưu cho sau (D25).

### 4.6. Lịch radix-4 (D48, OPT4.3)

Ý tưởng: gộp hai tầng liền nhau vào một lượt đọc/ghi RAM. Băng thông RAM vẫn là 2 word đọc và 2 word ghi mỗi chu kỳ, nhưng mỗi hệ số được đọc một lần cho hai tầng. 8 làn `bf_unit` chia đôi: làn 0..3 làm tầng 1, làn 4..7 làm tầng 2.

**Các lượt (mỗi lượt 32 chu kỳ phát lệnh):**

| | Lượt 0 | Lượt 1 | Lượt 2 | Lượt 3 | Lượt 4 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| NTT | R4 (128, 64) | R4 (32, 16) | R4 (8, 4) | len 2 | — |
| NTT⁻¹ | len 2 | R4 (4, 8) | R4 (16, 32) | R4 (64, 128) | SCALE 2 word/chu kỳ |

**Nhóm bốn word của lượt R4.** Gọi `D` là khoảng cách word của tầng lớn (`len/4`), `e = D/2`. Nhóm thứ `qi` (0..15) gồm `q0 = w`, `q1 = w + e`, `q2 = w + D`, `q3 = w + D + e`, với `w` thuộc nửa thấp của nửa thấp mỗi khối. Hai word bất kỳ khác nhau đúng một bit thì khác parity, nên khác bank (D12 giữ nguyên).

- NTT: chu kỳ 1 đọc `(q0, q2)`, chu kỳ 2 đọc `(q1, q3)`. Tầng 1 (len lớn) làm CT trên `(q0, q2)` và `(q1, q3)` cùng zeta `z1 = ZETA[128/len + b]`. Tầng 2 làm CT trên `(q0', q1')` với `z2 = ZETA[256/len + 2b]` (lô A) và `(q2', q3')` với `z3 = z2 + 1 chỉ số` (lô B). Ghi `(q0, q1)` rồi `(q2, q3)`.
- NTT⁻¹: chu kỳ 1 đọc `(q0, q1)`, chu kỳ 2 đọc `(q2, q3)`. Tầng 1 (len nhỏ) làm GS với `z2 = ZETA[512/len − 1 − 2b]` và `z3 = ZETA[512/len − 2 − 2b]` (len là tầng lớn). Tầng 2 làm GS trên `(q0', q2')` (lô A) và `(q1', q3')` (lô B) với `z1 = ZETA[256/len − 1 − b]`. Ghi `(q0, q2)` rồi `(q1, q3)`.

Cả hai chiều dùng chung dây nối: kết quả tầng 1 được chốt 1, 2, 3 chu kỳ (`d1a`, `d2a`, `d2b`, `d3b`). Lô A lấy `(d2a, d1a)`, lô B lấy `(d3b, d2b)`. Toán hạng tầng 2 luôn từ thanh ghi, không có đường tổ hợp từ bộ nhân tầng 1 sang tầng 2. Zeta tầng 2 đọc từ cổng ROM thứ ba (`bp[L+2].k2`).

**Độ trễ (tính theo chu kỳ RAM đọc `c` của nửa đầu):** dữ liệu về `c + 1`, tầng 1 ra `c + 1 + L`, lô A vào tầng 2 ở `c + 3 + L`, ra `c + 3 + 2L`, ghi RAM ở `c + 4 + 2L` (lô B sau 1 chu kỳ). Lượt len 2 và SCALE giữ lịch radix-2 (ghi ở `c + 2 + L`). SCALE dùng cả 8 làn: `r0` vào làn 0..3, `r1` vào làn 4..7.

**Khoảng chờ giữa hai lượt** (nhỏ nhất, `model/alu_r4.py` tính rồi kiểm bằng công thức RTL với `L_MM` = 0..3): R4 → R4 là 0, riêng chỗ chuyển giữa lượt có tầng 128 và lượt có tầng 32 là `max(0, 2·L_MM − 4)`; R4 → len 2 hoặc SCALE là `L_MM + 2` (để cổng ghi của lượt sau không trùng lượt trước). Với `L_MM` = 3: NTT chờ 0, 2, 0, 5; NTT⁻¹ chờ 0, 0, 2, 5.

**Số chu kỳ** (từ lệnh đọc đầu tới `done`): NTT 133 + 2·`L_MM` + `G44`, NTT⁻¹ 165 + 2·`L_MM` + `G44`, với `G44 = max(0, 2·L_MM − 4)`. Với `L_MM` = 3: **NTT 141, NTT⁻¹ 173** (trước D48: 260, 329). Với `L_MM` = 4 (D53): **NTT 145, NTT⁻¹ 177**; BMM 134 + 2·`L_MM` = 142, BMS 78. Cũng từ D53: bốn tổng Karatsuba (`a0 + a1`, `b0 + b1`, `a2 + a3`, `b2 + b3`) được chốt cùng lúc với toán hạng ở `pc0`, nên đường toán hạng → làn chỉ còn một phép cộng mod q (số chu kỳ không đổi).

**Kiểm chứng:** `model/alu_r4.py` so với `alu.py` trên 16 slot (dữ liệu ngẫu nhiên và biên), Engine kiểm không trùng bank, không trùng cổng, không đọc dữ liệu cũ (A3). `CycleAlu` dùng lịch này làm chuẩn; vết `trace.vec` sinh lại, testbench `poly_alu` khớp từng chu kỳ.

**Các phương án đã so** (mô hình, `L_MM` = 3): gộp (128, 64)(32, 16)(8, 4) rồi len 2 là tốt nhất (141/173). Gộp 128 riêng, (64, 32)(16, 8), 4 riêng: 171/203. Gộp (128, 64)(32, 16), 8 và 4 riêng: 173/205. SCALE 1 word/chu kỳ: NTT⁻¹ thêm 32 chu kỳ. Không có thanh ghi giữa hai tầng (X = 0): nhanh hơn 2 chu kỳ nhưng có đường tổ hợp từ bộ nhân tầng 1 sang tầng 2.

### 4.4. BaseMul: BMS, BMM (Alg. 11, 12)
Mỗi word `w` gồm 2 cặp base-case: `p = 0` (hệ số `4w, 4w+1`, $\gamma = \gamma_{2w}$) và `p = 1` (hệ số `4w+2, 4w+3`, $\gamma = \gamma_{2w+1}$). Mỗi cặp dùng Karatsuba, **4 phép nhân**:

```text
P0 = mmul(a0, b0)
P1 = mmul(a1, b1)
P2 = mmul(madd(a0, a1), madd(b0, b1))
P3 = mmul(P1, γ)                       // tầng sau, cần P1
c0 = madd(P0, P3)                      // = a0·b0 + a1·b1·γ
c1 = msub(msub(P2, P0), P1)            // = a0·b1 + a1·b0
h  = acc ? madd(dst_old, c) : c
```

**Pipeline 1 cặp/chu kỳ, 2 chu kỳ/word:** tầng A dùng 3 bộ `mmul` cho `P0, P1, P2` của cặp hiện tại; tầng B dùng bộ `mmul` thứ tư cho `P3` của cặp trước. Đủ đúng 4 bộ nhân.

**RTL (P2.4)** dùng 4 làn `bf_unit` cho BaseMul như sau (cặp `p` vào tầng A ở chu kỳ `e = c0 + 1 + p`):
- Làn 0, 1, 2 ở chế độ CT với `a = 0` (tức phép nhân rời): `P0 = a0·b0`, `P1 = a1·b1`, `P2 = (a0 + a1)·(b0 + b1)`. Cặp 0 lấy `f`, `g` thẳng từ RAM; cặp 1 lấy bản đã chốt ở chu kỳ trước (vì RAM đọc `dst` ở c0+1 làm đổi thanh ghi đọc của bank đó).
- Kết quả chốt vào thanh ghi ở `e + L_MM`. Làn 3 ở chế độ CT với `a = P0`, `b = P1`, `z = γ` cho thẳng `c0 = P0 + P1·γ` ở `e + 2·L_MM + 1`; cùng lúc `c1 = P2 − P0 − P1` đi qua `L_MM + 1` thanh ghi.
- Chốt `c0`, `c1` thêm một lần, nên có ở `e + 2·L_MM + 2`. Cặp 0 được giữ một chu kỳ; ở `c0 + 4 + 2·L_MM` ghi cả word, cộng `dst` cũ nếu `acc = 1` (word `dst` cũ đi qua hàng đợi `2·L_MM + 2` thanh ghi).
- Với `L_MM = 2`: `L_BMW = 8`, BMM 135 chu kỳ; với `L_MM = 3`: `L_BMW = 10`, BMM 137. Khớp mô hình.

**BMS 1 word/chu kỳ (D42, OPT3.4).** BMS thêm 4 làn `bf_unit` (làn 4–7) để làm cả hai cặp cùng lúc:
- Word `w` bắt đầu ở `c0` (chu kỳ có `si_valid`): `r0` đọc `g[w]`, `r1` đọc `dst[w]` cũ (khi `acc = 1`). Vì đọc cùng chu kỳ nên `dst` và `g` **PHẢI** khác parity (A4).
- Ở `c0 + 1`: cặp 0 vào làn 0–2, cặp 1 vào làn 4–6 (tầng A). Tầng B: làn 3 với `γ = γ_{2w}`, làn 7 với `γ_{2w+1} = −γ_{2w}`. Cặp 1 có bộ thanh ghi `P0, P1, P2, c0`, hàng `c1` riêng.
- Ghi `dst[w]` ở `c0 + 3 + 2·L_MM` (= `c0 + 7` khi `L_MM = 2`, `c0 + 9` khi `L_MM = 3`), sớm hơn BMM 1 chu kỳ vì cả hai cặp vào tầng A cùng lúc. Word `dst` cũ dùng chung hàng đợi `2·L_MM + 2` thanh ghi (lấy từ `r1` thay vì `r0`).
- Không có xung đột bank giữa các word liền nhau: mọi lần đọc của word `w` là `{slot, w}` của `g` và `dst`, hai slot khác parity nên khác bank; lần ghi ở cổng `w0`, không chung cổng với đọc.
- Đã thử phương án giữ bản đồ slot cũ và đọc `dst[w]` trễ một chu kỳ (cùng lúc `g[w+1]`): không được, vì `bank = parity(slot) XOR parity(w)` nên `w` và `w + 1` cùng parity khoảng một nửa số lần (ví dụ 1 và 2), `alu_cycle.py` bắt xung đột ngay. Vì vậy KeyGen đổi slot `ê/t̂` sang parity 1 (spec Ctrl/Mem A.3).
- BMM giữ 2 chu kỳ/word (cần 3 lần đọc `f`, `g`, `dst` mỗi word, chỉ có 2 cổng).

**Lịch đọc bộ nhớ của word `w` trong BMM** (2 chu kỳ):

| Chu kỳ | `r0` | `r1` |
| :--- | :--- | :--- |
| `2w` | `g[w]` | `f[w]` (chỉ BMM) |
| `2w + 1` | `dst[w]` (chỉ khi `acc = 1`) | — |

- Ghi `dst[w]` qua `w0` khi cả hai cặp xong.
- **BMM:** `f` và `g` đọc cùng chu kỳ nên **PHẢI** khác parity slot (khác bank). `dst ≠ f`, `dst ≠ g`.
- **BMS:** `F[w]` lấy từ `si_data`. `dst`, `g` khác parity (D42). Quy tắc nhận luồng (**không có stall giữa chừng**):
  - Word `w` chỉ được **bắt đầu** (phát đọc `g[w]` ở chu kỳ bắt đầu của nó) khi `si_valid = 1`. Ở chính chu kỳ đó `si_ready = 1`, word `F[w]` được nhận và chốt vào thanh ghi `F_q` cùng lúc với lệnh đọc `g[w]`.
  - Đã bắt đầu thì word `w` chạy hết và phần pipeline phía sau **không bao giờ dừng**; dữ liệu đọc RAM (trễ 1 chu kỳ) luôn được dùng đúng chu kỳ nó về.
  - Nếu `si_valid = 0` khi tới lượt word kế tiếp, bộ lập lịch chèn chu kỳ trống (không phát đọc, không nhận luồng) và chờ. Các word đang trong pipeline vẫn chạy tiếp.
  - `si_ready = 0` ở mọi chu kỳ khác.

  Lý do: RAM đọc đồng bộ trả dữ liệu đúng 1 chu kỳ sau lệnh đọc; nếu dừng pipeline sau khi đã phát đọc thì dữ liệu đọc sẽ mất.
- Đọc `dst[w]` rồi ghi `dst[w]` muộn hơn; word `w` không được đọc lại trong cùng lệnh nên không có hazard.

| Lệnh | Số chu kỳ |
| :--- | :--- |
| BMM | 127 + `L_BMW`, `L_BMW = 4 + 2·L_MM` (ghi `dst[w]` ở chu kỳ `2w + L_BMW`); RTL P2.4 khớp, `L_MM = 2`: 135, `L_MM = 3`: 137 |
| BMS | ≥ 64 + 3 + 2·`L_MM` (71 khi `L_MM = 2`, 73 khi `L_MM = 3`, luồng luôn có word), thực tế phụ thuộc tốc độ `sample_ntt`/Keccak (chỉ phụ thuộc ρ). Trước D42: ≥ 128 + 7 |

### 4.5. ADD, SUB
- Mỗi word: đọc `a[w]` (`r0`) và `b[w]` (`r1`), 4 làn `madd`/`msub`, ghi `dst[w]` (`w0`).
- Nếu `parity(a) ≠ parity(b)`: 1 word/chu kỳ, 64 chu kỳ. Nếu cùng parity: đọc tuần tự, 2 chu kỳ/word, 128 chu kỳ.
- Cho phép `dst = a` hoặc `dst = b` (tại chỗ).
- Số chu kỳ chỉ phụ thuộc slot (cố định trong chương trình), không phụ thuộc dữ liệu: 65 (khác parity), 129 (cùng parity, mô hình ghi ở chu kỳ sau lần đọc cuối).

---

## 5. Ràng buộc slot cho microcode

| Lệnh | Ràng buộc | Kiểm ở |
| :--- | :--- | :--- |
| BMM | `parity(f) ≠ parity(g)`; `dst ∉ {f, g}` | Assembler + assertion |
| BMS | `parity(dst) ≠ parity(g)` (suy ra `dst ≠ g`) (D42) | Assembler + assertion |
| ADD/SUB | Không bắt buộc; khác parity thì nhanh gấp đôi | — |
| Mọi lệnh | Hai cổng cùng chu kỳ không trùng bank | Assertion ở `poly_mem` |

Bản đồ slot cụ thể: spec Ctrl/Mem/HostIF mục A.3.

---

## 6. Hằng thời gian (D23)
- NTT, NTT⁻¹, BMM, ADD, SUB: số chu kỳ cố định, chỉ phụ thuộc lệnh và slot.
- BMS: phụ thuộc thời điểm luồng `sample_ntt` có word, tức là phụ thuộc ρ (công khai).
- `mmul`, `madd`, `msub` không có nhánh phụ thuộc dữ liệu: phép trừ có điều kiện được hiện thực bằng mux, cùng độ trễ.

---

## 7. Yêu cầu và assertion

| Mã | Yêu cầu |
| :--- | :--- |
| A1 | Mọi giá trị ghi vào bộ nhớ nằm trong $[0, q-1]$ |
| A2 | Hai cổng đọc (ghi) cùng chu kỳ không trùng bank |
| A3 | Không phát đọc tầng sau trước khi ghi cuối của tầng trước hoàn tất |
| A4 | Ràng buộc slot mục 5 |
| A5 | `done` chỉ phát khi mọi ghi đã hoàn tất |
| A6 | Datapath butterfly tách thành module riêng (`bf_unit`) để sau này chèn được logic phát hiện lỗi (decisions mục 6) |
| A7 | BMS: lệnh đọc `g[w]` chỉ phát ở chu kỳ có `si_valid ∧ si_ready`; không có chu kỳ nào pipeline phía sau bị giữ lại |

---

## 8. Nhật ký thay đổi
| Phiên bản | Ngày | Nội dung |
| :--- | :--- | :--- |
| v0.1 | 2026-12-03 | Bản nháp đầu; lịch đã kiểm bằng `uarch_model.py` trên 25 vector ACVP mỗi op |
| v0.2 | 2026-12-03 | BMS: bỏ "stall toàn bộ pipeline"; word chỉ bắt đầu khi luồng có word, đã bắt đầu thì chạy hết (tránh mất dữ liệu đọc RAM trễ 1 chu kỳ); thêm assertion A7 |
| v0.3 | 2026-12-04 | P1.6: mô hình theo chu kỳ `model/alu_cycle.py` xác nhận lịch (không xung đột bank, không đọc dữ liệu cũ, A7) với `L_MM` = 0..2; thay số chu kỳ ước lượng bằng số đo (4.3, 4.4, 4.5). Lịch không đổi |
| v0.4 | 2026-12-04 | P2.3: RTL `mmul`, `bf_unit` (3.2, 3.3); giải thích `L_MM`; số liệu tổng hợp với `L_MM` = 0, 1, 2; chốt `L_MM = 2` (D38) |
| v0.5 | 2026-12-04 | P2.4: RTL `poly_alu` (mục 2: thời gian `start`/`done`; mục 4.4: ánh xạ BaseMul lên 4 làn). Kiểm: khớp từng chu kỳ vết của `alu_cycle.py` (72 bài) và kyber-py (104 bài). Lịch không đổi |
| v0.6 | 2026-12-05 | Mục 3.2: ghi rõ bảng số generic chỉ dùng để chọn `L_MM` |
| v0.7 | 2026-12-16 | OPT3.4, D42: BMS 1 word/chu kỳ với 8 làn `bf_unit` (4.4); đọc `g`, `dst` cùng chu kỳ nên ràng buộc slot mới `parity(dst) ≠ parity(g)` (mục 5, A4); BMS ghi ở `c0 + 3 + 2·L_MM`. `alu_cycle.py` và vết `trace.vec` cập nhật; testbench khớp từng chu kỳ. BMM, NTT, ADD/SUB không đổi |
| v0.8 | 2026-12-16 | OPT2, D45: `L_MM = 3` (thêm thanh ghi đầu vào `mmul`); bảng số chu kỳ thêm cột `L_MM` = 3 (NTT 252, NTT⁻¹ 320, BMM 137, BMS 73); testbench `poly_alu` tính số chu kỳ theo `L_MM` |
| v0.9 | 2026-12-17 | D47: cổng đọc/ghi `poly_mem` của `poly_alu` có thanh ghi (4.3); NTT 260, NTT⁻¹ 329, BMM 139, BMS 75, ADD/SUB 67/131. `alu_cycle.py` thêm tham số `RQ`, `WQ`; vết `trace.vec` sinh lại. `si_ready` lấy từ cờ `bms_go_q` chốt sẵn (mục 2, chức năng không đổi) |
| v0.10 | 2026-12-17 | D48: NTT/NTT⁻¹ radix-4 (mục 4.6, mới), SCALE 2 word/chu kỳ, cổng ROM zeta thứ ba; NTT 141, NTT⁻¹ 173. D49: thanh ghi toán hạng BaseMul (BMM 140, BMS 76), cờ giải mã lệnh chốt lúc `start`. Mô hình `model/alu_r4.py` |
| v0.11 | 2026-12-17 | D53: `L_MM` = 4 (thanh ghi phần dư Barrett trong `mmul`): NTT 145, NTT⁻¹ 177, BMM 142, BMS 78; tổng Karatsuba của BaseMul chốt sẵn. Testbench `mmul`, `bf_unit` thêm bản `LAT` = 4 |
| v0.12 | 2026-12-17 | D54: mỗi làn có bản chép riêng của cờ `is_bm`, `is_bms`, `is_intt` (`mk_dup_ff`), mux đầu vào làn tách thành ứng viên BaseMul và butterfly rồi chọn theo cờ của làn. Số chu kỳ không đổi |
