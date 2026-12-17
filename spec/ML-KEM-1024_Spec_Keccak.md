# ML-KEM-1024 Core — Spec khối Keccak

| Mục | Nội dung |
| :--- | :--- |
| Phiên bản | v0.9 |
| Ngày | 2026-12-17 |
| Module RTL | `keccak` |
| Spec cha | `ML-KEM-1024_Spec_Top.md` v0.6 (mục 4.3, 4.5, 5.5) |
| Quyết định | D6 (một lõi dùng chung), D7 (1 vòng/chu kỳ, thay bởi D52: 2 vòng/chu kỳ; D43 thử lần đầu rồi bỏ), D23, D41, D42, D44 |
| Chuẩn | FIPS 202 (Keccak-p[1600,24], SHA3, SHAKE), FIPS 203 Mục 4.1 |

---

## 1. Chức năng

Một lõi sponge Keccak-f[1600] duy nhất phục vụ mọi hàm băm của ML-KEM-1024:

| Hàm FIPS 203 | Hàm FIPS 202 | `kmode` | Rate | Rate (word 32 bit) | Suffix | Độ dài ra |
| :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| G | SHA3-512 | `2'd0` | 72 B | 18 | `0x06` | 64 B (16 word) |
| H | SHA3-256 | `2'd1` | 136 B | 34 | `0x06` | 32 B (8 word) |
| J, PRF | SHAKE256 | `2'd2` | 136 B | 34 | `0x1F` | J: 32 B; PRF: 128 B |
| XOF | SHAKE128 | `2'd3` | 168 B | 42 | `0x1F` | Không giới hạn (luồng) |

**Phân chia trách nhiệm (trả lời Spec_Top mục 4.5):**

| Việc | Ai làm |
| :--- | :--- |
| Byte phụ của đầu vào: `0x04` (G trong KeyGen), `j ‖ i` (XOF), `N` (PRF) | Microcode, lệnh `KIMM` (spec Ctrl/Mem/HostIF): đưa vào như một word cuối có 1–2 byte |
| Suffix miền và padding `pad10*1` | **Keccak** (khối này), tự động khi nhận word cuối |
| Độ dài đầu ra | Khối tiêu thụ tự đếm; Keccak chỉ xuất luồng word |
| So `H(ek)` với `h` (Decaps) | Keccak squeeze 8 word ra; đích `HCMP` của byte mover so với `regfile.h` |

Mọi đầu vào ML-KEM-1024 đều có độ dài $4a + b$ byte với $b \in \{0, 1, 2\}$, nên giao tiếp 32 bit chỉ cần cho phép word **cuối** ngắn hơn 4 byte.

---

## 2. Giao diện

| Cổng | Hướng | Độ rộng | Mô tả |
| :--- | :---: | :---: | :--- |
| `clk`, `rst_n` | in | 1 | Theo Spec_Top mục 9 |
| `clr` | in | 1 | Xung xóa đồng bộ: trạng thái 1600 bit ← 0, về `IDLE` |
| `init` | in | 1 | Xung khởi tạo: trạng thái ← 0, chốt `kmode`, `pos ← 0`, vào `ABSORB` |
| `kmode` | in | 2 | Chế độ (bảng mục 1), đọc khi `init = 1` |
| `ab_data` | in | 32 | Word hấp thụ, little-endian: byte `t` ở `ab_data[8t+7:8t]` |
| `ab_nb` | in | 3 | Số byte hợp lệ của word, `1..4`; chỉ được `< 4` khi `ab_last = 1`. Byte không hợp lệ phải bằng 0 |
| `ab_last` | in | 1 | Word cuối của thông điệp |
| `ab_valid` | in | 1 | Có word hấp thụ |
| `ab_ready` | out | 1 | Keccak nhận word |
| `sq_data` | out | 32 | Word đầu ra, cùng quy ước byte |
| `sq_valid` | out | 1 | Có word đầu ra |
| `sq_ready` | in | 1 | Khối tiêu thụ nhận word |
| `sq_hi` | out | 32 | Word thứ hai của đệm vắt, `sqb[63:32]` (D42); 0 khi `sq_two_ok = 0` |
| `sq_two_ok` | out | 1 | Đệm còn ≥ 2 word |
| `seed` | in | 1 | Cùng `init`: nạp thẳng seed thay vì hấp thụ (D44, lệnh `SEED`) |
| `seed_data` | in | 256 | 32 byte đầu của thông điệp (word 0 ở bit thấp), từ cổng S của `regfile` |
| `seed_imm`, `seed_nb` | in | 16, 2 | 1–2 byte cuối của thông điệp (byte đầu ở `[7:0]`), `nb` ∈ {1, 2} (K7) |
| `sq_two` | in | 1 | Khối tiêu thụ lấy 2 word trong lần truyền này (chỉ `sample_ntt` dùng; chỉ hợp lệ khi `sq_two_ok`, K6) |

Hai luồng `ab_*` và `sq_*` dùng giao thức valid/ready như Spec_Top mục 3.4. **Quy tắc ổn định:** `ab_ready` và `sq_valid` chỉ được hạ ngay sau một lần truyền (hoặc khi `init`/`clr`), không bao giờ tự hạ khi chưa có truyền. Byte mover dựa vào quy tắc này để giữ `out_valid` ổn định (Spec_Top BP3).

---

## 3. Trạng thái và ánh xạ byte

- Trạng thái `A[x][y]`, $x, y \in 0..4$, mỗi lane 64 bit. Lane số `L = x + 5y`.
- Byte thứ `i` của chuỗi trạng thái (FIPS 202, `S[8i .. 8i+7]`) nằm ở lane `L = i / 8`, bit `8·(i mod 8)` trở lên (little-endian trong lane).
- Word 32 bit số `wi` (byte `4wi .. 4wi+3`) nằm ở lane `L = wi / 2`; `wi` chẵn → `lane[31:0]`, `wi` lẻ → `lane[63:32]`.
- Thanh ghi:

| Thanh ghi | Độ rộng | Ý nghĩa |
| :--- | :---: | :--- |
| `A` | 1600 | Trạng thái |
| `kmode_q` | 2 | Chế độ đã chốt |
| `pos` | 6 | Chỉ số word trong block hiện tại, `0 .. R−1` (`R` = rate tính bằng word) |
| `rnd` | 5 | Chu kỳ trong hoán vị `0 .. 11`; chu kỳ `rnd` tính vòng `2·rnd` và `2·rnd + 1` (D43) |
| `phase` | 3 | `IDLE`, `ABSORB`, `PAD`, `PERM`, `SQUEEZE` |
| `sqb` | 1344 | Đệm block vắt (D41): phần rate của block hiện tại, word cũ nhất ở bit thấp |
| `sqn` | 6 | Số word còn trong đệm |
| `bg` | 1 | Đang hoán vị nền trong pha `SQUEEZE` (dùng chung `rnd`) |
| `pad_*` | — | Vị trí suffix còn chờ XOR và cờ "cần permutation trước khi pad" |

`rst_n = 0` và `clr = 1` đều đưa mọi thanh ghi về 0 và `phase ← IDLE` (Spec_Top mục 9, S7).

---

## 4. Hành vi

### 4.1. Hấp thụ
- `ab_ready = 1` khi và chỉ khi `phase = ABSORB`.
- Khi nhận word (không phải word cuối, `ab_nb = 4`): `A[word pos] ^= ab_data`; `pos ← pos + 1`. Nếu `pos + 1 = R`: `pos ← 0`, chuyển `PERM`, sau 12 chu kỳ quay lại `ABSORB`.
- Khi nhận word cuối (`ab_last = 1`), gọi `nb = ab_nb`:
  1. XOR dữ liệu vào word `pos`. Nếu `nb < 4`, **cùng chu kỳ** XOR suffix vào byte `nb` của word đó.
  2. Nếu `nb = 4`: suffix thuộc word `pos + 1`. Nếu `pos + 1 = R` (block vừa đầy), chạy `PERM` trước rồi suffix vào word 0 của block mới.
  3. Pha `PAD`: XOR suffix (nếu chưa XOR ở bước 1), rồi XOR `0x80` vào byte 3 của word `R − 1`. Mỗi XOR một chu kỳ. Nếu suffix và `0x80` rơi vào cùng byte, kết quả là `suffix ^ 0x80` (tự nhiên do XOR).
  4. `PERM` 12 chu kỳ, rồi `pos ← 0`, `phase ← SQUEEZE`.

> Ghi chú: với các đầu vào của ML-KEM-1024 (mục 6) không có trường hợp block đầy đúng ở word cuối, nhưng RTL **PHẢI** xử lý đúng trường hợp này để khối dùng chung được cho mọi độ dài.

### 4.1b. Nạp seed (D44)
Khi `init = 1` và `seed = 1`: `A ← 0`, rồi word 0..7 = `seed_data`, word 8 = `seed_imm` (nb byte) với suffix của chế độ ở byte `nb`, word `R − 1` = `0x80000000`; `phase ← PERM`, `ret ← SQUEEZE`. Đây đúng là trạng thái sau khi hấp thụ và pad thông điệp 32 + nb byte (nằm gọn trong 1 block vì `R > 9` ở mọi chế độ dùng seed). `sq_valid` lên ở chu kỳ 13 tính từ chu kỳ `init` (12 chu kỳ hoán vị), so với 8 + 1 + 1 + 12 + 1 = 23 khi hấp thụ từng word và còn phải cộng thời gian của ba lệnh microcode.

### 4.2. Vắt (squeeze)
Vắt qua đệm block (D41):
- Ở chu kỳ cuối của `PERM` trước `SQUEEZE`: `sqb ← A'[0 .. 32R−1]` (A' là trạng thái sau chu kỳ đó), `sqn ← R`, `bg ← 1` (hoán vị nền block sau bắt đầu ngay chu kỳ kế tiếp).
- `sq_valid = 1` khi và chỉ khi `phase = SQUEEZE` và `sqn ≠ 0`; `sq_data = sqb[31:0]`. Khi truyền: `sqb ← sqb >> 32`, `sqn ← sqn − 1`; nếu cùng lúc `sq_two = 1` thì `sqb ← sqb >> 64`, `sqn ← sqn − 2` (D42).
- Khi `bg = 1`: mỗi chu kỳ hai vòng trên `A`; sau chu kỳ `rnd = 11`, `bg ← 0`.
- Nếu sau chu kỳ này đệm rỗng và trạng thái sẵn sàng (`bg = 0`, hoặc hoán vị nền xong đúng chu kỳ này): nạp block mới `sqb ← A[0 .. 32R−1]` (lấy kết quả vòng vừa tính nếu vừa xong), `sqn ← R`, `bg ← 1`.
- Hệ quả: khi khối nhận lấy mỗi chu kỳ một word, vắt liền mạch nếu `R ≥ 12` (mọi chế độ của ML-KEM, từ D43; với D41 một vòng/chu kỳ thì G chờ 6 chu kỳ mỗi block). Khi lấy 2 word/chu kỳ (D42), đệm XOF cạn sau 21 chu kỳ, hoán vị nền 12 chu kỳ đã xong. Bản đầu (v0.2) dừng 24 chu kỳ sau mỗi block.
- Keccak không biết độ dài đầu ra. Khối tiêu thụ dừng bằng cách hạ `sq_ready`; microcode kết thúc phiên bằng `init` (phiên mới) hoặc `clr`.
- Với G và H, microcode **KHÔNG ĐƯỢC** vắt quá 16 word (G) hoặc 8 word (H). Assertion ở byte mover.

### 4.3. Permutation Keccak-f[1600]
Mỗi chu kỳ trong `PERM` tính hai vòng tổ hợp nối tiếp `Rnd(Rnd(A, 2·rnd), 2·rnd + 1)` và ghi lại `A` (D43); sau chu kỳ `rnd = 11` (vòng 23) thoát `PERM`. Với `x, y` lấy mod 5, phép quay `ROT` sang trái trong lane 64 bit:

| Bước | Công thức |
| :--- | :--- |
| θ | `C[x] = A[x][0] ^ A[x][1] ^ A[x][2] ^ A[x][3] ^ A[x][4]`; `D[x] = C[x−1] ^ ROT(C[x+1], 1)`; `A[x][y] ^= D[x]` |
| ρ, π | `B[y][2x+3y] = ROT(A[x][y], r[x][y])` |
| χ | `A[x][y] = B[x][y] ^ (~B[x+1][y] & B[x+2][y])` |
| ι | `A[0][0] ^= RC[rnd]` |

**Độ quay `r[x][y]`:**

| | x=0 | x=1 | x=2 | x=3 | x=4 |
| :---: | :---: | :---: | :---: | :---: | :---: |
| y=0 | 0 | 1 | 62 | 28 | 27 |
| y=1 | 36 | 44 | 6 | 55 | 20 |
| y=2 | 3 | 10 | 43 | 25 | 39 |
| y=3 | 41 | 45 | 15 | 21 | 8 |
| y=4 | 18 | 2 | 61 | 56 | 14 |

**Hằng vòng `RC[0..23]`:**

| rnd | RC | rnd | RC |
| :---: | :--- | :---: | :--- |
| 0 | `64'h0000000000000001` | 12 | `64'h000000008000808B` |
| 1 | `64'h0000000000008082` | 13 | `64'h800000000000008B` |
| 2 | `64'h800000000000808A` | 14 | `64'h8000000000008089` |
| 3 | `64'h8000000080008000` | 15 | `64'h8000000000008003` |
| 4 | `64'h000000000000808B` | 16 | `64'h8000000000008002` |
| 5 | `64'h0000000080000001` | 17 | `64'h8000000000000080` |
| 6 | `64'h8000000080008081` | 18 | `64'h000000000000800A` |
| 7 | `64'h8000000000008009` | 19 | `64'h800000008000000A` |
| 8 | `64'h000000000000008A` | 20 | `64'h8000000080008081` |
| 9 | `64'h0000000000000088` | 21 | `64'h8000000000008080` |
| 10 | `64'h0000000080008009` | 22 | `64'h0000000080000001` |
| 11 | `64'h000000008000000A` | 23 | `64'h8000000080008008` |

### 4.4. Sơ đồ trạng thái
```text
          init                 word cuối
 IDLE ──────────► ABSORB ───────────────► PAD ──► PERM ──► SQUEEZE
  ▲                │  ▲  block đầy                 (12)      │  ▲
  │ clr/rst_n      ▼  │                                      ▼  │ hết block
  └──────────── PERM (12) ◄── (cùng khối PERM)    hoán vị nền (bg, 12)
```
Trong `SQUEEZE`, hoán vị block sau chạy nền song song với việc vắt từ đệm (D41).
`init` ở bất kỳ pha nào đưa về `ABSORB` với trạng thái 0.

---

## 5. Thời gian

| Thao tác | Số chu kỳ |
| :--- | :--- |
| Hấp thụ 1 word | 1 (khi `ab_valid`) |
| Pha `PAD` | 1–2 |
| Permutation | 12 (2 vòng/chu kỳ, D43; trước đó 24) |
| Vắt 1 word | 1 (khi `sq_ready`); giữa hai block: 0 nếu `R ≥ 12` và khối nhận không chặn (D41, D43) |

Thời gian Keccak chỉ phụ thuộc độ dài thông điệp và nhịp của nguồn/đích, **không phụ thuộc giá trị dữ liệu** (D23).

**Thời gian của RTL (P2.5)**, khi nguồn luôn có word (`ab_valid = 1`): gọi chu kỳ có `init = 1` là chu kỳ 0, thông điệp n word, word cuối nb byte. Chu kỳ 1 là `ABSORB`; mỗi word mất 1 chu kỳ, cộng 12 sau mỗi word làm đầy block (trừ word cuối). Sau word cuối:

| Word cuối | Thêm trước `PERM` cuối |
| :--- | :--- |
| nb < 4 (suffix XOR cùng chu kỳ) | `PAD` 1 chu kỳ (chỉ `0x80`) |
| nb = 4, block chưa đầy | `PAD` 2 chu kỳ (suffix, rồi `0x80`) |
| nb = 4, block vừa đầy | `PERM` 12, rồi `PAD` 2 chu kỳ |

Sau đó `PERM` 12 chu kỳ, rồi `sq_valid = 1`. Ví dụ H(ek): 392 word, 11 block đầy, word cuối nb = 4 ở pos 17: `sq_valid` lên ở chu kỳ 392 + 11·12 + 2 + 12 + 1 = 539 (một vòng/chu kỳ: 683). Testbench kiểm công thức này trên mọi bài có nhịp đều.

---

## 6. Các phiên băm trong ML-KEM-1024

| Phiên | Đầu vào (byte) | Word hấp thụ | Permutation khi hấp thụ + cuối | Word vắt |
| :--- | :--- | :---: | :---: | :---: |
| G(d ‖ 0x04) — KeyGen | 32 + 1 | 8 + `KIMM` 1 B | 0 + 1 | 16 |
| G(m ‖ h) — Encaps, Decaps | 64 | 16 (`last` ở word 16) | 0 + 1 | 16 |
| H(ek) | 1568 | 392 | 11 + 1 | 8 |
| J(z ‖ c) | 1600 | 400 | 11 + 1 | 8 |
| PRF(σ/r, N) | 32 + 1 | 8 + `KIMM` 1 B | 0 + 1 | 32 (128 B, trong 1 block) |
| XOF(ρ, a, b) | 32 + 2 | 8 + `KIMM` 2 B | 0 + 1 | ~118 trung bình (≈ 2,8 block), không giới hạn |

Trong lúc hấp thụ `ek`/`c` từ host, sau mỗi 34 word Keccak hạ `ab_ready` 12 chu kỳ, kéo theo `in_ready = 0` (Spec_Top BP1).

---

## 7. Yêu cầu và assertion

| Mã | Yêu cầu |
| :--- | :--- |
| K1 | `ab_nb < 4` chỉ khi `ab_last = 1`; các byte không hợp lệ của `ab_data` bằng 0 |
| K2 | Không có truyền `ab_*` khi `phase ≠ ABSORB`; không có truyền `sq_*` khi `phase ≠ SQUEEZE` |
| K3 | `ab_ready`, `sq_valid` chỉ hạ ngay sau một lần truyền hoặc khi `init`/`clr` (quy tắc ổn định) |
| K4 | Sau `clr` hoặc `rst_n`, `A = 0`, `sqb = 0`, `sqn = 0`, `bg = 0` (cũng sau `init`) |
| K5 | Không có nhánh phụ thuộc giá trị `A` hoặc `ab_data` |
| K6 | `sq_two = 1` khi truyền thì `sqn ≥ 2` (D42) |
| K7 | Nạp seed: `seed_nb` ∈ {1, 2}; `seed_nb = 1` thì `seed_imm[15:8] = 0` (D44) |

---

## 8. Nhật ký thay đổi
| Phiên bản | Ngày | Nội dung |
| :--- | :--- | :--- |
| v0.1 | 2026-12-03 | Bản nháp đầu |
| v0.2 | 2026-12-04 | P2.5: RTL `rtl/keccak/mk_keccak.sv` (trạng thái 1600 bit phẳng, một vòng tổ hợp/chu kỳ). Mục 5: thời gian chính xác của RTL. Kiểm: CAVP SHA3-256/512, SHAKE128/256 + bài theo cách core dùng (3598 bài; bỏ 4 bài 0 byte vì giao diện chỉ nhận `ab_nb` 1..4, ML-KEM không băm chuỗi rỗng), nhịp đều và ngẫu nhiên, `init` giữa phiên, `clr` giữa `PERM`. Giao diện và hành vi không đổi |
| v0.3 | 2026-12-16 | OPT3.3, D41: đệm block vắt `sqb` 1344 bit, hoán vị nền trong `SQUEEZE`. Giao diện và chức năng không đổi; testbench thêm kiểm vắt nhiều block liền mạch khi nhịp đều và kiểm đệm bằng 0 sau reset/`clr` |
| v0.4 | 2026-12-16 | OPT3.4, D42: cổng vắt 64 bit `sq_hi`, `sq_two_ok`, `sq_two` cho `sample_ntt`; assertion K6. Luồng 32 bit cũ không đổi |
| v0.5 | 2026-12-16 | OPT3.5, D43: 2 vòng Keccak-f mỗi chu kỳ, hoán vị 12 chu kỳ; mọi bảng thời gian (mục 4, 5, 6) đổi 24 → 12. Giao diện và chức năng không đổi |
| v0.6 | 2026-12-16 | OPT3.6, D44: nạp seed một chu kỳ (cổng `seed`, `seed_data`, `seed_imm`, `seed_nb`, mục 4.1b), assertion K7; testbench chạy thêm mỗi bài SHAKE 33/34 byte bằng nạp seed |
| v0.7 | 2026-12-16 | Bỏ D43: quay lại 1 vòng/chu kỳ (hoán vị 24 chu kỳ) vì 2 vòng tốn khoảng 30 000 µm² mà chỉ bớt khoảng 450 chu kỳ KeyGen. Mọi bảng thời gian về lại như v0.4; nạp seed (v0.6) giữ nguyên |
| v0.8 | 2026-12-17 | OPT4.6, D52: làm lại 2 vòng Keccak-f mỗi chu kỳ (hoán vị 12 chu kỳ) sau khi chu kỳ xuống khoảng 2 ns (một vòng chỉ 0,94 ns) và sampler 9 B (D51) đủ nhanh để dùng thêm luồng XOF. Mọi bảng thời gian như v0.6. Giao diện và chức năng không đổi |
| v0.9 | 2026-12-17 | D54: cờ của đệm vắt (`sq_valid`, `sq_two_ok`, đệm còn 0/1/2 word) tính trước từ trạng thái kế tiếp rồi chốt, assertion so với công thức. Giá trị từng chu kỳ, thời gian và giao diện không đổi |
