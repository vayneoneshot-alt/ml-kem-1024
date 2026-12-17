# ML-KEM-1024 Core — Spec khối Sampler

| Mục | Nội dung |
| :--- | :--- |
| Phiên bản | v0.4 |
| Ngày | 2026-12-17 |
| Module RTL | `sample_cbd2`, `sample_ntt` (hai module, chung một spec) |
| Spec cha | `ML-KEM-1024_Spec_Top.md` v0.6 (mục 4.3, 5) |
| Quyết định | D4 ($\eta_1 = \eta_2 = 2$), D10 (Â on-the-fly), D23, D28 (SampleNTT không giới hạn) |
| Chuẩn | FIPS 203 Alg. 7 (SampleNTT), Alg. 8 (SamplePolyCBD), Alg. 4 (BytesToBits) |

Hai module có chung giao tiếp đầu vào (luồng word 32 bit từ Keccak, mục 1) nhưng khác đích: `sample_cbd2` ghi `poly_mem`, `sample_ntt` cấp luồng hệ số cho `poly_alu`.

---

## 1. Quy ước chung

### 1.1. Luồng vào từ Keccak
| Cổng | Hướng | Độ rộng | Mô tả |
| :--- | :---: | :---: | :--- |
| `in_data` | in | 32 | Word vắt từ Keccak (`sq_data`), byte `t` ở `[8t+7:8t]` |
| `in_valid` | in | 1 | `sq_valid` |
| `in_ready` | out | 1 | Nối về `sq_ready` (qua mux của ctrl) |
| `in_hi`, `in_two_ok`, `in_two` | in, in, out | 32, 1, 1 | Chỉ `sample_ntt` (D42): word thứ hai của đệm vắt (`sq_hi`), đệm còn ≥ 2 word (`sq_two_ok`), lấy cả 2 word trong lần truyền này (`sq_two`) |

Quy tắc ổn định giống Keccak K3: `in_ready` chỉ hạ ngay sau một lần truyền, hoặc khi module không hoạt động.
Với `sample_ntt`, "không hoạt động" gồm cả lúc đã nhận đủ 256 hệ số (`jcnt = 256`) và đang xả `CF`: từ đó `in_ready = 0` tới hết lệnh. Keccak không cần `sq_ready` ổn định (chỉ bên phát phải giữ `valid`), nên việc này vô hại.

### 1.2. Lệnh
| Cổng | Hướng | Mô tả |
| :--- | :---: | :--- |
| `start` | in | Xung 1 chu kỳ từ `ctrl`, kèm tham số |
| `done` | out | Xung 1 chu kỳ khi xong toàn bộ đa thức |
| `clr` | in | Xung xóa: mọi thanh ghi nội bộ ← 0, về rảnh (S7) |

Khi rảnh: `in_ready = 0`, không ghi bộ nhớ, không xuất luồng.

### 1.3. Biểu diễn hệ số
Mọi hệ số ra nằm trong $[0, q-1]$. Word 48 bit `{c3, c2, c1, c0}` với `c_l` ở bit `[12l+11 : 12l]`, chứa hệ số `f[4w + l]` (D12).

---

## 2. `sample_cbd2` — SamplePolyCBD với η = 2 (Alg. 8)

### 2.1. Chức năng
Nhận đúng **32 word** (128 B = `PRF_2(s, N)`), sinh 256 hệ số, ghi vào 64 word của một slot.

Với $\eta = 2$, Alg. 8 trở thành: hệ số `i` dùng 4 bit liên tiếp `b[4i .. 4i+3]` của chuỗi bit (BytesToBits, bit thấp của mỗi byte trước):
$$f_i = (b_{4i} + b_{4i+1}) - (b_{4i+2} + b_{4i+3}) \in [-2, 2]$$

Vì byte `t` của word nằm ở `in_data[8t+7:8t]`, bit `p` của word số `iw` chính là bit `32·iw + p` của chuỗi. Do đó **word đầu vào `iw` sinh 8 hệ số `f[8iw .. 8iw+7]`**, hệ số thứ `t` dùng nibble `in_data[4t+3 : 4t]`:

```text
nib = in_data[4t+3:4t]
a   = nib[0] + nib[1]          // 0..2
b   = nib[2] + nib[3]          // 0..2
f   = a - b                    // -2..2
coef = (f < 0) ? q + f : f     // -1 → 3328, -2 → 3327
```

8 hệ số này là 2 word bộ nhớ: word `2iw` (hệ số `t = 0..3`) và word `2iw+1` (hệ số `t = 4..7`).

### 2.2. Giao diện riêng
| Cổng | Hướng | Độ rộng | Mô tả |
| :--- | :---: | :---: | :--- |
| `slot` | in | 4 | Slot đích, chốt khi `start` |
| `w0_en` | out | 1 | Ghi bộ nhớ qua cổng logic W0 (spec Ctrl/Mem/HostIF mục A.2) |
| `w0_slot`, `w0_w` | out | 4, 6 | Địa chỉ logic |
| `w0_data` | out | 48 | Word ghi |

### 2.3. Vi kiến trúc
- Thanh ghi giữ `hold` 32 bit + cờ `hv`, bộ đếm `iw` (0..31), cờ `half`.
- Chu kỳ nhận word: `hold ← in_data`, `hv ← 1`.
- Hai chu kỳ kế tiếp: ghi word `2iw` (nibble 0..3 của `hold`), rồi word `2iw+1` (nibble 4..7). Ở chu kỳ ghi word thứ hai, `in_ready = 1` để nhận word tiếp theo (đường ống, 2 chu kỳ/word đầu vào).
- Sau khi ghi word 63: phát `done`, về rảnh.

| Đại lượng | Giá trị |
| :--- | :--- |
| Số chu kỳ (Keccak không chặn) | 64 + 1 |
| Thông lượng | 1 word vào / 2 chu kỳ, 1 word bộ nhớ / chu kỳ |
| Phụ thuộc dữ liệu | **Không** — thời gian cố định (D23); bắt buộc vì `s`, `e`, `y`, `e1`, `e2` là bí mật |

**RTL (P2.6):** `rtl/sample_cbd2/mk_sample_cbd2.sv`. `start` ở chu kỳ S (chốt `slot`); `in_ready = 1` từ S+1. Khi Keccak không chặn: nhận word 0 ở S+1, ghi word bộ nhớ k ở S+2+k, `done = 1` **cùng chu kỳ** ghi word 63 (S+65), chu kỳ sau đã rảnh. `in_ready = 1` khi chưa có word giữ hoặc đang ghi nửa sau, nên không bao giờ hạ khi chưa truyền. `start` khi đang chạy là lỗi (assertion).

### 2.4. Dùng trong ML-KEM-1024
| Op | Lần gọi | Seed | `N` | Đích |
| :--- | :---: | :--- | :--- | :--- |
| KeyGen | 8 | σ | 0..3 → `s`, 4..7 → `e` | Slot S0..S3, T0..T3 |
| Encrypt (Encaps, Decaps) | 9 | r | 0..3 → `y`, 4..7 → `e1`, 8 → `e2` | Slot Y0..Y3, E |

---

## 3. `sample_ntt` — SampleNTT (Alg. 7)

### 3.1. Chức năng
Nhận luồng XOF (đã hấp thụ `ρ ‖ a ‖ b`), lọc theo Alg. 7, xuất đúng **64 word** (256 hệ số) theo thứ tự `j = 0..255` cho `poly_alu`. Sau 256 hệ số, bỏ phần còn lại của luồng.

Mỗi nhóm 3 byte `C0, C1, C2` của luồng cho hai ứng viên:
$$d_1 = C_0 + 256\cdot(C_1 \bmod 16), \qquad d_2 = \lfloor C_1 / 16 \rfloor + 16\cdot C_2$$
- Nhận `d1` nếu $d_1 < q$.
- Nhận `d2` nếu $d_2 < q$ **và** số hệ số đã nhận (tính cả `d1` vừa nhận) $< 256$.

### 3.2. Giao diện riêng (luồng ra tới `poly_alu`)
| Cổng | Hướng | Độ rộng | Mô tả |
| :--- | :---: | :---: | :--- |
| `so_data` | out | 48 | Word hệ số `{c3, c2, c1, c0}` = `Â[..][..]`, word `w` theo thứ tự 0..63 |
| `so_valid` | out | 1 | Có word |
| `so_ready` | in | 1 | `poly_alu` nhận word |

`poly_alu` tự đếm chỉ số word; `sample_ntt` không xuất địa chỉ.

### 3.3. Vi kiến trúc
```text
 in_data (4/8 B) ──► byte buffer BB (20 byte, FIFO) ──► tách 3 × 3 byte ──► 6 ứng viên ──► so < q
                                                                    │
                       so_data (48 bit) ◄── gom 4 ◄── FIFO hệ số CF (12 × 12 bit) ◄┘
```

| Thành phần | Mô tả |
| :--- | :--- |
| `BB` | FIFO byte độ sâu 20 (D39 12 byte, D42 16 byte, D51 20 byte), bộ đếm `bcnt` (0..20). Byte cũ nhất ra trước |
| Tách | Mỗi chu kỳ tách `ng` nhóm 3 byte cũ nhất (D40, D51): `ng` là số lớn nhất ≤ 3 thỏa `bcnt ≥ 3·ng` và `cfcnt + 2·ng ≤ 16`. Mỗi nhóm cho 2 ứng viên; tối đa 6 ứng viên được so `< q` và đẩy vào `CF` theo đúng thứ tự, dừng ở hệ số thứ 256 |
| `CF` | FIFO hệ số độ sâu 16 (D40 12, D51 16), bộ đếm `cfcnt` (0..16), nhận tối đa 6 hệ số/chu kỳ |
| Gom | Khi `cfcnt ≥ 4`: `so_valid = 1`, `so_data` = 4 hệ số cũ nhất (cũ nhất ở `c0`); truyền xong thì lấy 4 hệ số ra |
| `jcnt` | Số hệ số đã nhận (0..256). Khi đạt 256, ngừng tách |
| `wcnt` | Số word đã xuất (0..64) |

**Điều kiện nhận word vào:** `in_ready = active && (jcnt < 256) && (bcnt ≤ 12)`, tức `bcnt ≤ BB_N − 8` (bản đầu dùng 8 byte và `bcnt ≤ 4`, làm sampler đói 1 trong 5 chu kỳ; D39). Khi nhận, nếu `in_two_ok = 1` thì lấy 8 byte (`in_two = 1`, D42), ngược lại 4 byte. Một chu kỳ có thể vừa nhận vừa tách.

**Kết thúc:** khi `wcnt = 64`, phát `done`, xóa `BB` và `CF` (bỏ byte thừa), về rảnh. Keccak vẫn ở `SQUEEZE`; microcode `init` Keccak cho phiên kế tiếp.

| Đại lượng | Giá trị |
| :--- | :--- |
| Thông lượng tách | 9 byte/chu kỳ → tối đa 6 hệ số/chu kỳ (D51; trước đó 6 byte, D40); đầu vào tới 8 byte/chu kỳ (D42). Vì Keccak 1 vòng chỉ cấp trung bình khoảng 7 byte/chu kỳ, phần tách dư sức; tách rộng giúp FIFO byte không bị dồn và Keccak ít phải chờ |
| Số byte cần trung bình | ≈ 472,5 B (≈ 118 word XOF) |
| Giới hạn số vòng | **Không** (D28, FIPS 203 Appendix B). Xác suất cần > 280 lần lặp là $2^{-261}$ |
| Phụ thuộc dữ liệu | Có, nhưng chỉ phụ thuộc `ρ` (công khai) — được phép (Spec_Top S6) |

Từ OPT3.4, tốc độ trung bình bị chặn bởi Keccak: khi vắt 8 byte/chu kỳ, đệm 42 word cạn sau 21 chu kỳ; với hoán vị 24 chu kỳ phải chờ 3 chu kỳ mỗi block (D41, D42). `poly_alu` nhận 1 word/chu kỳ nên không còn chặn.

**RTL (P2.6):** `rtl/sample_ntt/mk_sample_ntt.sv`. `BB` là thanh ghi 160 bit, `CF` 192 bit (D51), phần tử cũ nhất ở bit thấp; mỗi chu kỳ bỏ phần đã lấy ra (dịch phải) rồi ghép phần mới vào sau phần còn lại. `done = 1` **cùng chu kỳ** truyền word 63, rồi xóa `BB`, `CF` và các bộ đếm. Kiểm khối: sampler đọc thừa tối đa **4 word** so với số word Alg. 7 cần (D51; trước đó 3, vì FIFO byte to hơn; phần thừa bị bỏ, Keccak vẫn ở `SQUEEZE`); khi nguồn và đích không chặn, một đa thức mất 65..269 chu kỳ (bản đầu 187..905; D39: 150..769; D40: 112..547; D42: 95..462) tùy tỉ lệ từ chối (luồng ngẫu nhiên đều cho mức thấp, luồng lệch nhiều byte lớn cho mức cao).

---

## 4. Yêu cầu và assertion

| Mã | Yêu cầu |
| :--- | :--- |
| SM1 | `sample_cbd2` nhận đúng 32 word và ghi đúng 64 word mỗi lệnh |
| SM2 | `sample_ntt` xuất đúng 64 word mỗi lệnh; `jcnt ≤ 256` |
| SM3 | Mọi hệ số xuất ra nằm trong $[0, q-1]$ |
| SM4 | `sample_cbd2` có số chu kỳ cố định khi luồng vào không bị chặn |
| SM5 | `clr` xóa `hold`, `BB`, `CF` và các bộ đếm |
| SM6 | `in_ready` tuân quy tắc ổn định (mục 1.1) |

---

## 5. Nhật ký thay đổi
| Phiên bản | Ngày | Nội dung |
| :--- | :--- | :--- |
| v0.1 | 2026-12-03 | Bản nháp đầu |
| v0.2 | 2026-12-04 | P2.6: RTL hai module; mục 2.3, 3.3 thêm thời gian `start`/`done` của RTL; mục 1.1 nói rõ `in_ready` của `sample_ntt` hạ khi đã đủ 256 hệ số. Giao diện và hành vi không đổi |
| v0.3 | 2026-12-16 | OPT3: `sample_ntt` FIFO byte 12 (D39), tách 2 nhóm/chu kỳ và CF 12 (D40), đầu vào 64 bit và FIFO byte 16 (D42; thêm cổng `in_hi`, `in_two_ok`, `in_two`). `sample_cbd2` không đổi |
| v0.4 | 2026-12-17 | OPT4.5, D51: `sample_ntt` tách 3 nhóm/chu kỳ (9 byte, 6 ứng viên), FIFO byte 20, CF 16. Cổng không đổi |
