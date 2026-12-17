# ML-KEM-1024 Core — Spec Bộ nhớ, Host interface và Microcode

| Mục | Nội dung |
| :--- | :--- |
| Phiên bản | v0.11 (bản nháp) |
| Ngày | 2026-12-17 |
| Module RTL | Phần A: `poly_mem`, `c_buf`, `clear_eng` · Phần B: `host_if` (byte mover), `regfile` · Phần C: `ctrl`, ROM microcode |
| Spec cha | `ML-KEM-1024_Spec_Top.md` v0.8 |
| Quyết định | D1, D3, D11, D12, D16, D17, D19, D22, D23, D24, D27, D29, D30, D34 |
| Mô hình tham chiếu | `model/program.py` (chương trình nguồn, bản đồ slot), `model/isa.py` (mã hóa 40 bit), `model/asm.py` (assembler), `model/core.py` (chạy lệnh). Chạy từ `rom.hex` đạt mọi bộ vector (spec tổng 10.3) |

Ba phần được viết chung vì chúng gắn chặt với nhau: microcode (C) điều khiển byte mover (B) và quyết định bản đồ bộ nhớ (A). Mục O1, O4, O5 của decisions được đề xuất ở đây và **đã duyệt** 2026-12-04.

---

# Phần A — Bộ nhớ

## A.1. `poly_mem`: tổ chức

| Thông số | Giá trị |
| :--- | :--- |
| Số slot | 16 (`slot[3:0]`); dùng 14, dư 2 (slot 13, 14) |
| Word | 48 bit = 4 hệ số 12 bit, `{c3, c2, c1, c0}` |
| Số bank | 2, mỗi bank là RAM hành vi 1R1W (D11, D12) |
| Độ sâu mỗi bank | 16 × 32 = 512 word (9 bit địa chỉ) |
| Tổng | 1024 word × 48 bit = 49 152 bit |
| Hàm bank | `bank = parity(slot) XOR parity(w)`, `parity` = XOR mọi bit |
| Địa chỉ trong bank | `baddr = {slot[3:0], w[5:1]}` |
| Trễ đọc | 1 chu kỳ (đọc đồng bộ) |
| Đọc và ghi cùng địa chỉ cùng chu kỳ | Đọc trả **giá trị cũ**. Lịch các khối không dựa vào trường hợp này (assertion cảnh báo) |
| Reset | Không reset (D19); xóa bằng `clear_eng` (A.5). Thanh ghi dữ liệu đọc thuộc RAM nên cũng không reset; khi xóa, mỗi bank đọc địa chỉ 0 nên thanh ghi này về 0 cùng lúc với mảng |

`baddr` là ánh xạ đơn ánh trong mỗi bank: hai word `w` và `w XOR 1` có cùng `w[5:1]` nhưng khác parity nên rơi vào hai bank khác nhau.

## A.2. `poly_mem`: cổng logic

Các khối không thấy bank; chúng dùng **2 cổng đọc logic** (`r0`, `r1`) và **2 cổng ghi logic** (`w0`, `w1`). Mỗi cổng: `{en, slot[3:0], w[5:0]}` + `data[47:0]`. `poly_mem` tính `bank` cho từng cổng và nối vào bank tương ứng; dữ liệu đọc trả về đúng cổng logic đã yêu cầu (cổng `rX_data` hợp lệ chu kỳ sau `rX_en`).

| Khối | Cổng dùng |
| :--- | :--- |
| `poly_alu` | `r0`, `r1`, `w0`, `w1` |
| `codec` | `r0` (mã hóa), `w0` (giải mã) |
| `sample_cbd2` | `w0` |
| `clear_eng` | Ghi trực tiếp cả 2 bank |

`ctrl` chọn khối sở hữu các cổng theo lệnh đang chạy (Phần C); tại mỗi thời điểm chỉ một khối sở hữu.

**Assertion M1:** hai cổng đọc (hoặc hai cổng ghi) hoạt động cùng chu kỳ phải ở hai bank khác nhau.

**RTL (P2.2):** `rtl/poly_mem/mk_poly_mem.sv`, bank là `rtl/common/mk_ram_1r1w.sv`.

| Cổng | Hướng | Ý nghĩa |
| :--- | :---: | :--- |
| `r0_en`, `r0_slot[3:0]`, `r0_w[5:0]` → `r0_data[47:0]` | in → out | Cổng đọc 0; dữ liệu ở chu kỳ sau |
| `r1_en`, `r1_slot`, `r1_w` → `r1_data` | in → out | Cổng đọc 1 |
| `w0_en`, `w0_slot`, `w0_w`, `w0_data` | in | Cổng ghi 0 |
| `w1_en`, `w1_slot`, `w1_w`, `w1_data` | in | Cổng ghi 1 |
| `clr_en`, `clr_addr[8:0]` | in | Từ `clear_eng`: ghi 0 vào `clr_addr` của cả hai bank |

Assertion trong RTL (bỏ khi tổng hợp, `SYNTHESIS`): M1 cho đọc và ghi; M2 (cổng logic hoạt động khi `clr_en = 1`); A1 (ghi hệ số ≥ q); cảnh báo khi đọc và ghi cùng địa chỉ cùng chu kỳ.

## A.3. Bản đồ slot (O4)

| Slot | Parity | KeyGen | Encaps | Decaps |
| :---: | :---: | :--- | :--- | :--- |
| 0 | 0 | `S0` = ŝ[0] | `ACC` | `S0` = ŝ[0] → `ACC` (Encrypt) |
| 1 | 1 | `TK0` = ê[0] → t̂[0] | `Y0` = ŷ[0] | `U0` = û'[0] → `Y0` |
| 2 | 1 | `TK1` | `Y1` | `U1` → `Y1` |
| 3 | 0 | `S1` | — | `S1` |
| 4 | 1 | `TK2` | `Y2` | `U2` → `Y2` |
| 5 | 0 | `S2` | — | `S2` |
| 6 | 0 | `S3` | — | `S3` |
| 7 | 1 | `TK3` | `Y3` | `U3` → `Y3` |
| 8 | 1 | — | `E` (e1[i], e2, μ) | `V` = v' → w → `E` |
| 9 | 0 | — | `T0` = t̂[0] | `T0` = t̂[0] |
| 10 | 0 | — | `T1` | `T1` |
| 11 | 1 | — | — | `ACCD` (tích lũy Decrypt) |
| 12 | 0 | — | `T2` | `T2` |
| 13, 14 | 1 | dư | dư | dư |
| 15 | 0 | — | `T3` | `T3` |

Nhóm theo parity:

| Nhóm | Slot | Parity |
| :--- | :--- | :---: |
| `S` (ŝ) | 0, 3, 5, 6 | 0 |
| `T` (t̂ của Encaps/Decaps) | 9, 10, 12, 15 | 0 |
| `U`/`Y`/`TK` (û', ŷ; ê/t̂ của KeyGen) | 1, 2, 4, 7 | 1 |
| `E`/`V` | 8 | 1 |
| `ACC` | 0 | 0 |
| `ACCD` | 11 | 1 |

**Kiểm ràng buộc (spec NTT/ALU mục 5):**
- KeyGen `BMS TK_i, S_j`: parity 1 ≠ 0 ✓ (D42: `BMS` đọc `g` và `dst` cũ cùng chu kỳ nên phải khác parity; trước OPT3.4 KeyGen dùng `T`, cùng parity với `S`).
- Encrypt `BMS ACC, Y_j`: 0 ≠ 1 ✓.
- Decrypt `BMM ACCD, S_j, U_j`: parity 0 ≠ 1 ✓.
- Encrypt `BMM ACC, T_j, Y_j`: 0 ≠ 1 ✓.
- `ADD ACC, ACC, E`: 0 ≠ 1 → 1 word/chu kỳ.
- `SUB V, V, ACCD`: cùng parity 1 → 2 chu kỳ/word (128 chu kỳ). Chấp nhận, vì không còn slot parity 0 trống lúc đó.
- Encrypt dùng lại slot đã chết trong Decaps: `ACC` = slot 0 (ŝ[0] hết dùng sau Decrypt), `Y` = slot `U` (û' hết dùng), `E` = slot 8 (w đã thành m').

## A.4. `c_buf` và bộ so sánh

| Thông số | Giá trị |
| :--- | :--- |
| RAM | 392 × 32 bit, 1R1W hành vi, không reset |
| Ghi | Đích `CBUF_WR` của byte mover; con trỏ `wp` tăng sau mỗi nhịp, bắt đầu 0 mỗi op |
| So sánh | Đích `CCMP`: nhịp thứ `cp` của `c'` so với `c_buf[cp]`; `neq ← neq OR (nhịp ≠ c_buf[cp])` |
| Pipeline so sánh | Chu kỳ 1: chốt nhịp, đọc `c_buf[cp]`; chu kỳ 2: so sánh, cập nhật `neq`. `CCMP` luôn sẵn sàng (`ready = 1`) |
| Cờ `neq` | Flip-flop trong `c_buf`, chỉ nối tới mux `KOUT` (B.3); xóa bởi `clr` |

So sánh nguyên word 32 bit tương đương so từng byte. Không dừng sớm (S5): mọi 392 nhịp đều được so.

**RTL (P2.2):** `rtl/c_buf/mk_c_buf.sv`. Cổng: `clr`; `wr_en`, `wr_data[31:0]` (CBUF_WR); `cmp_en`, `cmp_data[31:0]` (CCMP); `zero_en`, `zero_addr[8:0]` (từ `clear_eng`); ra `neq`. `rst_n` và `clr` xóa `wp`, `cp`, thanh ghi pipeline và `neq`. Assertion: ghi hoặc so quá 392 nhịp; ghi/so trong lúc xóa (M2).

## A.5. Cơ chế xóa (O5, S7)

Lệnh microcode `CLEAR`:
1. Chu kỳ đầu: xung `clr` tới `keccak`, `sample_cbd2`, `sample_ntt`, `codec`, `poly_alu`, `regfile`, cờ `neq`, con trỏ `c_buf`.
2. `clear_eng` ghi 0 vào **cả hai bank song song**, mỗi chu kỳ một **nhóm 32 hàng** (D55; nhóm g = `baddr` 32g..32g+31 = toàn bộ slot g ở cả hai bank): **16 chu kỳ**. Trước D55: một hàng mỗi chu kỳ, 512 chu kỳ.
3. Cùng lúc, ghi 0 vào `c_buf` theo nhóm 32 hàng (13 nhóm, nhóm cuối 8 hàng): 13 chu kỳ.
4. `CLEAR` xong khi cả hai đã xong (16 chu kỳ + 1 = 17).

**Thời gian chi tiết (RTL P2.2, `rtl/clear_eng/mk_clear_eng.sv`):** `ctrl` đặt `start` cùng chu kỳ với xung `clr` (chu kỳ T). Ở chu kỳ T+1+g (g = 0..15): `pm_zero_en = 1`, `pm_zero_addr = g` (chỉ số nhóm 4 bit); với g < 13: `cb_zero_en = 1`, `cb_zero_addr = g`. `busy = 1` từ T+1 đến T+16; `done = 1` chỉ ở T+16; chu kỳ T+17 đã rảnh. RAM (`mk_ram_1r1w`) có cổng xóa nhóm `zen`/`zgrp`: mỗi hàng thêm điều kiện cho phép, dữ liệu ghi dùng chung (`zen ? 0 : wdata`). Trong lúc ghi 0, `poly_mem` và `c_buf` đọc địa chỉ 0 (đã xóa ở T+1), nên thanh ghi dữ liệu đọc của cả ba RAM cũng bằng 0 khi xong. `start` khi đang xóa là lỗi (assertion).

`CLEAR` luôn xóa toàn bộ 16 slot, kể cả slot không dùng, để thời gian cố định và đơn giản. `ekerr`, `dkerr` được xóa ở lệnh `END` (sau khi chốt `status`).

**Sau `rst_n` (đã chốt, Spec_Top mục 3.6, S8):** `ctrl` reset vào trạng thái `RCLR`. Ở chu kỳ đầu tiên có `rst_n = 1`, `ctrl` chạy đúng trình tự bước 1–4 ở trên (không đọc ROM, không tốn lệnh microcode), rồi về `IDLE`. `busy = 1` suốt thời gian đó; không phát `done`; `status` giữ `0`.

---

# Phần B — Host interface

## B.1. `regfile`

| Thông số | Giá trị |
| :--- | :--- |
| Nội dung | 8 thanh ghi × 32 B: mã `reg` 0 ρ, 1 σ, 2 z, 3 h, 4 m, 5 K, 6 r, 7 K̄ |
| Tổ chức | Flip-flop, 64 word × 32 bit, địa chỉ `{reg[2:0], idx[2:0]}`; word `idx` chứa byte `4·idx .. 4·idx+3` (cùng quy ước little-endian) |
| Cổng ghi | 1 (đích `REG` của byte mover) |
| Cổng đọc | Tổ hợp: nguồn `REG`; nguồn `KOUT` (đọc đồng thời K và K̄); `HCMP` (đọc `h`); cổng rộng S đọc cả một thanh ghi 256 bit cho lệnh `SEED` (D44) |
| Reset/xóa | `rst_n` và `clr` đưa về 0 |

**RTL (P2.8):** `rtl/regfile/mk_regfile.sv`. Cổng: `clr`; ghi `we`, `waddr[5:0]`, `wdata`; đọc tổ hợp `ra_addr` → `ra_data`, `rb_addr` → `rb_data`, `s_reg[2:0]` → `s_data[255:0]` (word 0 ở bit thấp, D44). Byte mover dùng cổng A cho nguồn `REG`, cho `K[idx]` (nguồn `KOUT`) và `h[idx]` (đích `HCMP`); cổng B luôn đọc `K̄[idx]`.

## B.2. Byte mover: nguồn và đích

Lệnh `MOVE` (Phần C) nối **một nguồn** với **một tập đích**. Mỗi nhịp 32 bit truyền khi nguồn `valid` và **mọi** đích `ready` (Spec_Top BP3):
$$\text{fire} = \text{src\_valid} \wedge \bigwedge_{d \in \text{dst}} \text{ready}_d$$

| Mã `src` | Nguồn | `valid` | Dữ liệu |
| :---: | :--- | :--- | :--- |
| 0 | `HOST` | `in_valid` | `in_data` |
| 1 | `REG` | 1 | `regfile[reg][idx]` |
| 2 | `KOUT` | 1 | `neq ? K̄[idx] : K[idx]` (mux, không rẽ nhánh) |
| 3 | `KECCAK` | `sq_valid` | `sq_data` |
| 4 | `CODEC` | `co_valid` | `co_data` (lệnh mã hóa `cop`) |

| Bit `dst` | Đích | `ready` | Hành động khi fire |
| :---: | :--- | :--- | :--- |
| 0 | `HOST` | `out_ready` | `out_valid = src_valid ∧ (các đích khác ready)`, `out_data = dữ liệu` |
| 1 | `REG` | 1 | `regfile[reg][idx] ← dữ liệu` |
| 2 | `KECCAK` | `ab_ready` | Hấp thụ; `ab_nb = 4`; `ab_last = klast ∧ (idx = n−1)` |
| 3 | `CODEC` | `ci_ready` | Lệnh giải mã `cop` |
| 4 | `CBUF_WR` | 1 | `c_buf[wp] ← dữ liệu`, `wp++` |
| 5 | `HCMP` | 1 | `dkerr ← dkerr ∨ (dữ liệu ≠ regfile.h[idx])` |
| 6 | `CCMP` | 1 | So với `c_buf[cp]` (A.4) |
| 7 | `CDST` | — | Thay bằng `HOST` hoặc `CCMP` theo thanh ghi `cdst` (lệnh `CALL`) |

`idx` đếm nhịp `0 .. n−1` của lệnh `MOVE` hiện tại; `REG` dùng `idx` làm chỉ số word (khi `n = 8`).

**Quy tắc ổn định:** mọi `ready` của đích nội bộ (Keccak, codec) chỉ hạ ngay sau một lần fire. Vì vậy khi `out_valid` đã lên thì giữ cho tới khi host nhận (Spec_Top mục 3.4).

## B.3. Cổng ra host
| Cổng | Giá trị |
| :--- | :--- |
| `in_ready` | `MOVE` đang chạy ∧ `src = HOST` ∧ `idx < n` ∧ mọi đích `ready` |
| `out_valid` | `MOVE` đang chạy ∧ `HOST ∈ dst` ∧ `idx < n` ∧ `src_valid` ∧ mọi đích khác `ready` |
| `out_data` | Dữ liệu nguồn khi `out_valid = 1`; 0 khi `out_valid = 0` |

Ngoài lệnh `MOVE` liên quan host: `in_ready = 0`, `out_valid = 0` (Spec_Top mục 3.4, 3.6).

**RTL (P2.8):** `rtl/host_if/mk_host_if.sv`.

| Nhóm cổng | Cổng |
| :--- | :--- |
| Lệnh từ `ctrl` | `mv_start` (xung) với `mv_src[2:0]`, `mv_dst[7:0]`, `mv_n[6:0]`, `mv_reg[2:0]`, `mv_klast`; `cdst` (thanh ghi của `ctrl`, đọc khi `mv_start`); `km_start` (xung) với `km_imm[15:0]`, `km_nb[1:0]`; ra `done` (xung), `hcmp_ne` (xung, `ctrl` OR vào `dkerr`) |
| Host | `in_*`, `out_*` (Spec_Top 3.1) |
| Keccak | `kc_ab_data/nb/last/valid`, `kc_ab_ready`; `kc_sq_data/valid`, `kc_sq_ready` (chỉ khi nguồn `KECCAK`; mux với sampler ở `ctrl`) |
| Codec | `cd_ci_data/valid`, `cd_ci_ready`; `cd_co_data/valid`, `cd_co_ready` |
| `c_buf` | `cb_wr_en/data` (`CBUF_WR`), `cb_cmp_en/data` (`CCMP`), vào `neq` (chỉ tới mux `KOUT`, H2) |
| `regfile` | `rf_we/waddr/wdata`, `rf_ra_addr` → `rf_ra_data`, `rf_rb_addr` → `rf_rb_data` |

- `fire = (idx < n) ∧ src_valid ∧ ready của mọi đích`. `ready` trả cho nguồn (`in_ready`, `kc_sq_ready`, `cd_co_ready`) bằng "mọi đích sẵn sàng"; `valid` đưa tới mỗi đích (`out_valid`, `kc_ab_valid`, `cd_ci_valid`) bằng `src_valid ∧` các đích **khác** sẵn sàng. Vì vậy mọi đích nhận cùng một chu kỳ (BP3), và không có vòng tổ hợp (không khối nào có `ready` phụ thuộc `valid` của chính nó).
- `CDST` (bit 7) được thay bằng `HOST` hoặc `CCMP` theo `cdst` ngay khi `mv_start`.
- `done = 1` **cùng chu kỳ** fire nhịp cuối; nếu đích có `CCMP` thì 2 chu kỳ sau, khi `c_buf` đã cập nhật `neq` ("pipeline `CCMP` trống", C.3). `ctrl` còn chờ `codec.done` nếu `MOVE` dùng codec.
- `KIMM`: `kc_ab_valid = 1`, `kc_ab_data = {16'b0, imm}`, `kc_ab_nb = nb`, `kc_ab_last = 1`; `done` cùng chu kỳ Keccak nhận.
- Assertion: lệnh mới khi đang bận; `MOVE` có `n = 0`, `src` sai hoặc `dst = 0`; `REG`/`KOUT`/`HCMP` với `n ≠ 8`; `KIMM` sai `nb`/`imm`; H1 (`out_valid`, `out_data` đổi khi host chưa nhận).

## B.4. Các tổ hợp `MOVE` được dùng

| Tổ hợp | Op | `n` |
| :--- | :--- | :---: |
| `HOST → KECCAK` | KeyGen (`d`) | 8 |
| `HOST → REG` | `z`, `m`, `h` | 8 |
| `HOST → REG + KECCAK` | `ρ` (Encaps, Decaps), `z` (Decaps) | 8 |
| `HOST → CODEC + KECCAK` | `t̂` (Encaps, Decaps) | 96 |
| `HOST → CODEC` | `ŝ` (Decaps) | 96 |
| `HOST → CBUF_WR + KECCAK + CODEC` | `c1`, `c2` (Decaps) | 88, 40 |
| `REG → KECCAK` | Seed, `m`, `h` | 8 |
| `REG → HOST`, `REG → HOST + KECCAK` | `ρ`, `h`, `z`, `K` | 8 |
| `REG → CODEC` | `m` → μ (`DD1`) | 8 |
| `KECCAK → REG` | ρ, σ, h, K, r, K̄ | 8 |
| `KECCAK → HCMP` | Kiểm hash (Decaps) | 8 |
| `CODEC → HOST + KECCAK` | `ek` (KeyGen) | 96 |
| `CODEC → HOST` | `dk_PKE`, `ek` (KeyGen) | 96 |
| `CODEC → CDST` | `c1`, `c2` (Encrypt) | 88, 40 |
| `CODEC → REG` | `m'` (`CE1`) | 8 |
| `KOUT → HOST` | `K` (Decaps) | 8 |

---

# Phần C — `ctrl` và microcode (O1)

## C.1. Máy trạng thái `ctrl`

```text
            start, op ≤ 2                         lệnh xong
 IDLE ─────────────────► FETCH ──► EXEC ──► WAIT ──────────► FETCH ...
  ▲  │ start, op ≥ 3                                 END
  │  └──► INV (T+1) ──► DONE (T+2) ◄──────────────────┘
  └──────────────────────┘
```

| Trạng thái | Hành vi |
| :--- | :--- |
| `IDLE` | `busy = 0`. Khi `start` ở chu kỳ `T`: chốt `op`; `op ≤ 2` → `pc ← ENTRY[op]`, `FETCH`; `op ≥ 3` → `INV` |
| `RCLR` | Trạng thái reset. `busy = 1`; khi `rst_n = 1` chạy trình tự xóa A.5 một lần (17 chu kỳ; trước D55: 513) rồi về `IDLE`. `start` bị bỏ qua |
| `INV` | Chu kỳ `T+1`, `busy = 1`, không làm gì |
| `FETCH` | Đọc ROM tại `pc` (đọc đồng bộ, 1 chu kỳ) |
| `EXEC` | Giải mã lệnh, phát xung `start` tới khối liên quan, cấu hình mux |
| `WAIT` | Chờ điều kiện xong của lệnh (C.3), rồi `pc ← pc + 1` (hoặc đích nhảy) |
| `DONE` | `done = 1` một chu kỳ, `status` cập nhật; chu kỳ sau về `IDLE` |

`busy = 1` ở mọi trạng thái trừ `IDLE`. `rst_n = 0` đưa `ctrl` về `RCLR` từ mọi trạng thái (không vẽ trong sơ đồ).

**RTL (P2.9):** `rtl/ctrl/mk_ctrl.sv`. ROM nạp bằng `$readmemh("rtl/gen/mk_ucode_rom.hex")`, đọc đồng bộ.

- **Thời gian:** `start` ở chu kỳ T → `FETCH` ở T+1 → `EXEC` (phát lệnh) ở T+2. Mỗi lệnh tốn `FETCH` + `EXEC` = 2 chu kỳ, cộng thời gian `WAIT`. Khối báo xong ở chu kỳ D thì lệnh sau phát ở D+2. `KINIT` (cả dạng `SEED`), `NOP`, `BRERR`, `CALL`, `RET` xong ngay ở `EXEC`. `END` ở `EXEC` chu kỳ x thì `done` ở x+1.
- **`RCLR`:** ở chu kỳ R (đầu tiên có `rst_n = 1`), phát `clr` và `start` cho `clear_eng`; `clear_eng.done` ở R+16; `IDLE` (`busy = 0`) từ R+17 (D55).
- **Lệnh tới khối:** xung `start` (`kc_init` kèm `kc_seed`, `kc_sreg` khi là `SEED`, `km_start`, `mv_start`, `cd_start`, `cbd_start`, `sn_start`, `alu_start`, `ce_start` + `clr`) kèm trường lấy thẳng từ lệnh (C.2). `cd_start` đi cùng `mv_start` khi `MOVE` có nguồn hoặc đích `CODEC`. `MOVE` xong khi đã thấy cả `host_if.done` và `codec.done` (nếu dùng), hai xung có thể đến ở chu kỳ khác nhau.
- **Chọn chủ sở hữu:** `ctrl` chỉ xuất `pm_sel` (cổng `poly_mem`: 0 `poly_alu`, 1 `codec` khi đang chờ `MOVE`, 2 `sample_cbd2` khi đang chờ `CBD`) và `sq_sel` (luồng vắt Keccak: 0 `host_if`, 1 `sample_cbd2`, 2 `sample_ntt` khi đang chờ `BMS`). Các mux nằm ở top (P3.1).
- **Cờ:** `ekerr ← 1` khi `codec.err`, `dkerr ← 1` khi `host_if.hcmp_ne`. `neq` không vào `ctrl` (H2).
- **Assertion:** U1 (`pc` ngoài chương trình, `CALL` lồng nhau, `RET` ngoài chương trình con), U2 (`status` đổi ngoài chu kỳ `done`), khối báo xong khi `ctrl` không chờ.

## C.2. Định dạng lệnh

ROM **512 × 40 bit**, `pc` 9 bit. Chương trình hiện có **219 lệnh** (317 trước lệnh gộp `SEED`, D44). `ENTRY[0..2]` (địa chỉ bắt đầu KeyGen, Encaps, Decaps) là hằng do assembler sinh.

Assembler (`python model/asm.py`) sinh vào `rtl/gen/`: `mk_ucode_rom.hex` (512 dòng, mỗi dòng 10 chữ số hex, đọc bằng `$readmemh`; ô không dùng = 0 = `NOP`), `mk_ucode_entry.svh` (`UCODE_LEN`, `ENTRY_KEYGEN = 0`, `ENTRY_ENCAPS = 82`, `ENTRY_DECAPS = 100`) và `mk_ucode.lst` (địa chỉ, mã, lệnh). `python model/asm.py --check` báo nếu file sinh ra cũ hơn nguồn.

`opc = instr[39:36]`. Các trường theo từng lệnh (bit không dùng = 0):

| `opc` | Lệnh | Trường |
| :---: | :--- | :--- |
| 0 | `NOP` | — |
| 1 | `KINIT` | `[19:18]` kmode (0 G, 1 H, 2 SHAKE256 = J/PRF, 3 XOF); `[23]` seed; khi seed = 1 (lệnh gộp `SEED`, D44): `[22:20]` reg, `[15:0]` imm, `[17:16]` nb (1 hoặc 2); khi seed = 0 các trường này bằng 0 |
| 2 | `KIMM` | `[15:0]` imm (byte đầu ở `[7:0]`), `[17:16]` nb (1 hoặc 2) |
| 3 | `MOVE` | `[35:33]` src, `[32:25]` dst (mask), `[24:18]` n, `[17:15]` reg, `[14:11]` cop, `[10:7]` slot, `[6]` klast, `[5]` chk |
| 4 | `CBD` | `[3:0]` slot |
| 5 | `BMS` | `[11:8]` dst, `[3:0]` g, `[12]` acc |
| 6 | `BMM` | `[11:8]` dst, `[7:4]` f, `[3:0]` g, `[12]` acc |
| 7 | `NTT` | `[11:8]` slot |
| 8 | `INTT` | `[11:8]` slot |
| 9 | `ADD` | `[11:8]` dst, `[7:4]` a, `[3:0]` b |
| 10 | `SUB` | `[11:8]` dst, `[7:4]` a, `[3:0]` b |
| 11 | `CLEAR` | — |
| 12 | `BRERR` | `[8:0]` đích |
| 13 | `CALL` | `[8:0]` đích, `[9]` cdst (0 `HOST`, 1 `CCMP`) |
| 14 | `RET` | — |
| 15 | `END` | — |

## C.3. Ngữ nghĩa và điều kiện xong

| Lệnh | Hành động | Xong khi |
| :--- | :--- | :--- |
| `KINIT` | Xung `init` + `kmode` tới Keccak. Dạng `SEED` (seed = 1, D44): cùng xung đó, Keccak nạp thẳng `REG(reg)` (32 B, qua cổng S của `regfile`) ‖ `imm` (nb byte) ‖ suffix ‖ pad, rồi hoán vị ngay chu kỳ sau; tương đương `KINIT` + `MOVE REG(reg) → KECCAK, n=8` + `KIMM imm, nb` | Ngay (1 chu kỳ) |
| `KIMM` | Đưa word `{16'b0, imm}` vào Keccak với `ab_nb = nb`, `ab_last = 1`. Các byte không dùng **PHẢI** bằng 0 (spec Keccak K1): byte mover mở rộng `imm` bằng 0 lên 32 bit, và khi `nb = 1` assembler bảo đảm `imm[15:8] = 0` | Word được nhận (`ab_ready`) |
| `MOVE` | Cấu hình byte mover (B.2); nếu có codec, phát `start` codec với `cop`, `slot`, `chk` | Đủ `n` nhịp fire **và** codec `done` (nếu dùng) **và** pipeline `CCMP` trống |
| `CBD` | Nối `sq_*` Keccak → `sample_cbd2`; `start` với `slot` | `sample_cbd2.done` |
| `BMS` | Nối Keccak → `sample_ntt` → `poly_alu`; `start` cả hai | `poly_alu.done` |
| `BMM`, `NTT`, `INTT`, `ADD`, `SUB` | `start` `poly_alu` | `poly_alu.done` |
| `CLEAR` | A.5 | `clear_eng` xong |
| `BRERR` | Nếu `ekerr ∨ dkerr`: `pc ← đích` | Ngay |
| `CALL` | `ret ← pc + 1`, `cdst ← bit`, `pc ← đích` (ngăn xếp 1 mức) | Ngay |
| `RET` | `pc ← ret` | Ngay |
| `END` | `status ← ekerr ? 1 : (dkerr ? 2 : 0)`; xóa `ekerr`, `dkerr`, `cdst`; sang `DONE` | — |

Cờ:

| Cờ | Đặt bởi | Xóa bởi | Ai được đọc |
| :--- | :--- | :--- | :--- |
| `ekerr` | `codec.err` | `END`, `rst_n` | `BRERR`, `END` |
| `dkerr` | `HCMP` | `END`, `rst_n` | `BRERR`, `END` |
| `neq` | `CCMP` | `CLEAR`, `rst_n` | **Chỉ** mux `KOUT` |

## C.4. Quy tắc viết microcode (bảo mật)

| Mã | Quy tắc |
| :--- | :--- |
| MC1 | Chỉ `BRERR` rẽ nhánh có điều kiện, và chỉ theo `ekerr`/`dkerr` (công khai). Không có lệnh nào đọc `neq` ngoài `MOVE KOUT` |
| MC2 | Mọi đường kết thúc (kể cả lỗi) đi qua `CLEAR` rồi `END` |
| MC3 | `BRERR` chỉ đặt **sau** khi đã đọc hết luồng vào của op (D17) |
| MC4 | Ràng buộc slot của spec NTT/ALU mục 5 |
| MC5 | Vắt Keccak ở G ≤ 16 word, ở H ≤ 8 word |
| MC6 | Số nhịp `n` của `MOVE` có codec khớp bảng `cop` (spec Codec mục 1) |

Assembler (D34) kiểm MC1–MC6 tĩnh, trên **mọi đường chạy** (cả hai nhánh của mỗi `BRERR`, đi qua `CALL`/`RET`):

| Kiểm | Cách làm |
| :--- | :--- |
| MC1 | Theo cấu trúc tập lệnh: chỉ `BRERR` đổi `pc` theo cờ; `neq` chỉ đọc qua nguồn `KOUT` |
| MC2 | Lệnh trước `END` phải là `CLEAR` |
| MC3 | Không `MOVE` nguồn `HOST` sau `BRERR`; tổng nhịp vào/ra mỗi đường đúng spec tổng 3.5 (đường lỗi: 0 nhịp ra) |
| MC4 | `BMM`: `f`, `g` khác parity, `dst ∉ {f, g}`; `BMS`: `dst`, `g` khác parity (D42) |
| MC5 | Đếm word vắt từ mỗi phiên Keccak: G ≤ 16, H ≤ 8; `CBD` chỉ ở SHAKE256, `BMS` chỉ ở XOF |
| MC6 | `MOVE` có codec: `n` bằng số nhịp của `cop`, chiều `cop` khớp vai trò nguồn/đích |
| Thêm | Giao thức Keccak (`KINIT` → hấp thụ → word cuối → vắt; không bỏ dở phiên); `KIMM` `nb = 1` thì `imm[15:8] = 0`; `klast` chỉ khi có đích `KECCAK`; `chk` chỉ với `DEC12`; `REG`/`KOUT`/`HCMP` có `n = 8`; `CDST` chỉ trong chương trình con; `CALL` 1 mức; không đọc slot hoặc thanh ghi chưa ghi trên đường đó; mọi lệnh đều tới được; `decode(encode(x)) = x` |

Mười lỗi cố ý (đổi parity, bỏ `CLEAR`, đặt `BRERR` sớm, vắt quá, sai `n`, `dst = g`, bỏ `klast`, đọc slot trống, `imm` sai, `CBD` sai chế độ) đều bị bắt.

## C.5. Chương trình

Viết dạng giả mã có vòng lặp; assembler **trải phẳng** mọi vòng lặp (ROM không có lệnh lặp). Nguồn chính xác: `model/program.py`; bản trải phẳng: `rtl/gen/mk_ucode.lst`.

`KINIT mode, SEED(reg, imm, nb)` là **một lệnh** (`KINIT` có seed = 1, D44), tương đương `KINIT mode` + `MOVE REG(reg) → KECCAK, n=8` + `KIMM imm, nb` (trước OPT3.6 đúng là ba lệnh đó).

### C.5.1. KeyGen (82 lệnh)
```text
KEYGEN: KINIT G
        MOVE HOST → KECCAK, n=8                          ; d
        KIMM 0x04, 1                                     ; k = 4, word cuối
        MOVE HOST → REG(z), n=8
        MOVE KECCAK → REG(ρ), n=8
        MOVE KECCAK → REG(σ), n=8
        for N in 0..7:  KINIT PRF, SEED(σ, N, 1); CBD (N<4 ? S[N] : TK[N-4])
        for s in S0..S3, TK0..TK3:  NTT s
        for i in 0..3, j in 0..3:
                KINIT XOF, SEED(ρ, j | i<<8, 2)          ; ρ ‖ j ‖ i → Â[i][j]
                BMS dst=TK[i], g=S[j], acc=1             ; t̂[i] = ê[i] + Σ Â[i][j]∘ŝ[j]
        KINIT H
        for i in 0..3:  MOVE CODEC(ENC12, TK[i]) → HOST + KECCAK, n=96
        MOVE REG(ρ) → HOST + KECCAK, n=8, klast          ; hết ek
        MOVE KECCAK → REG(h), n=8
        for i in 0..3:  MOVE CODEC(ENC12, S[i]) → HOST, n=96   ; dk_PKE
        for i in 0..3:  MOVE CODEC(ENC12, TK[i]) → HOST, n=96  ; ek trong dk
        MOVE REG(ρ) → HOST, n=8
        MOVE REG(h) → HOST, n=8
        MOVE REG(z) → HOST, n=8
        CLEAR
        END
```

### C.5.2. Encaps (18 lệnh)
```text
ENCAPS: KINIT H
        for i in 0..3:  MOVE HOST → CODEC(DEC12, T[i], chk=1) + KECCAK, n=96
        MOVE HOST → REG(ρ) + KECCAK, n=8, klast
        MOVE HOST → REG(m), n=8
        MOVE KECCAK → REG(h), n=8
        BRERR ERR                                        ; ek sai modulus
        KINIT G
        MOVE REG(m) → KECCAK, n=8
        MOVE REG(h) → KECCAK, n=8, klast
        MOVE KECCAK → REG(K), n=8
        MOVE KECCAK → REG(r), n=8
        CALL ENC, cdst=HOST
        MOVE REG(K) → HOST, n=8
        CLEAR
        END
```

### C.5.3. Decaps (41 lệnh)
```text
DECAPS: for i in 0..3:  MOVE HOST → CODEC(DEC12, S[i], chk=0), n=96
        KINIT H
        for i in 0..3:  MOVE HOST → CODEC(DEC12, T[i], chk=0) + KECCAK, n=96
        MOVE HOST → REG(ρ) + KECCAK, n=8, klast
        MOVE HOST → REG(h), n=8
        MOVE KECCAK → HCMP, n=8                          ; dkerr nếu H(ek) ≠ h
        KINIT J
        MOVE HOST → REG(z) + KECCAK, n=8                 ; chờ HCMP xong mới nhận z
        for i in 0..3:  MOVE HOST → CBUF_WR + KECCAK + CODEC(DD11, U[i]), n=88
        MOVE HOST → CBUF_WR + KECCAK + CODEC(DD5, V), n=40, klast
        MOVE KECCAK → REG(K̄), n=8                       ; K̄ = J(z ‖ c)
        BRERR ERR                                        ; dk sai hash
        for i in 0..3:  NTT U[i]
        BMM ACCD, S0, U0, acc=0
        for j in 1..3:  BMM ACCD, S[j], U[j], acc=1
        INTT ACCD
        SUB V, V, ACCD                                   ; w = v' − NTT⁻¹(ŝᵀ∘û')
        MOVE CODEC(CE1, V) → REG(m), n=8                 ; m'
        KINIT G
        MOVE REG(m) → KECCAK, n=8
        MOVE REG(h) → KECCAK, n=8, klast
        MOVE KECCAK → REG(K), n=8                        ; K'
        MOVE KECCAK → REG(r), n=8                        ; r'
        CALL ENC, cdst=CCMP                              ; c' so với c_buf
        MOVE KOUT → HOST, n=8                            ; neq ? K̄ : K'
        CLEAR
        END
```

### C.5.4. Đường lỗi (2 lệnh)
```text
ERR:    CLEAR
        END                                              ; status = 1 hoặc 2
```

### C.5.5. K-PKE.Encrypt dùng chung (76 lệnh)
```text
ENC:    for N in 0..3:  KINIT PRF, SEED(r, N, 1); CBD Y[N]
        for j in 0..3:  NTT Y[j]
        for i in 0..3:
                KINIT PRF, SEED(r, 4+i, 1); CBD E                 ; e1[i]
                for j in 0..3:
                        KINIT XOF, SEED(ρ, i | j<<8, 2)            ; ρ ‖ i ‖ j → Â[j][i]
                        BMS dst=ACC, g=Y[j], acc=(j>0)
                INTT ACC
                ADD ACC, ACC, E                                    ; u[i]
                MOVE CODEC(CE11, ACC) → CDST, n=88                 ; c1 phần i
        BMM ACC, T0, Y0, acc=0
        for j in 1..3:  BMM ACC, T[j], Y[j], acc=1
        INTT ACC
        KINIT PRF, SEED(r, 8, 1); CBD E                            ; e2
        ADD ACC, ACC, E
        MOVE REG(m) → CODEC(DD1, E), n=8                           ; μ
        ADD ACC, ACC, E                                            ; v
        MOVE CODEC(CE5, ACC) → CDST, n=40                          ; c2
        RET
```

> Thứ tự gọi PRF khác Alg. 14 (sinh `e1[i]` ngay trước khi dùng thay vì sinh hết `y, e1, e2` trước) nhưng kết quả **giống hệt**, vì mỗi `PRF(r, N)` là một phiên băm độc lập chỉ phụ thuộc `(r, N)`. Cách này tiết kiệm 4 slot.

## C.6. Hằng thời gian của Decaps (S5)
Khi `dk` hợp lệ, đường Decaps sau `BRERR` không có rẽ nhánh. Các lệnh có thời gian thay đổi:
- `BMS`: chỉ phụ thuộc ρ (công khai).
- `MOVE` có `HOST`: chỉ phụ thuộc nhịp của host.

`CCMP` luôn sẵn sàng, `KOUT` là mux. Do đó số chu kỳ không phụ thuộc `c = c'` (kiểm ở Spec_Top mục 10.4 mục 6).

---

## D. Yêu cầu và assertion

| Mã | Yêu cầu |
| :--- | :--- |
| M1 | Không trùng bank giữa hai cổng đọc (ghi) cùng chu kỳ |
| M2 | Mỗi thời điểm chỉ một khối sở hữu cổng bộ nhớ |
| M3 | `CLEAR` (lệnh microcode hoặc trình tự sau reset) ghi 0 đủ 1024 word `poly_mem` và 392 word `c_buf` |
| H1 | `in_ready`, `out_valid` theo đúng B.3; `out_data` giữ ổn định khi `out_valid ∧ ¬out_ready` |
| H2 | `neq` không nối tới cổng nào ngoài mux `KOUT` |
| U1 | `pc` không vượt ROM; ngăn xếp `CALL` không lồng quá 1 mức |
| U2 | `status` chỉ đổi ở chu kỳ `done`; ngoại lệ duy nhất: `rst_n` đặt `status = 0` (Spec_Top mục 3.6) |

---

## E. Nhật ký thay đổi
| Phiên bản | Ngày | Nội dung |
| :--- | :--- | :--- |
| v0.1 | 2026-12-03 | Bản nháp đầu; chương trình và bản đồ slot đã kiểm bằng `uarch_model.py` |
| v0.2 | 2026-12-03 | `KIMM`: ghi rõ mở rộng `imm` bằng 0 lên 32 bit (khớp spec Keccak K1); U2 thêm ngoại lệ reset |
| v0.3 | 2026-12-04 | Thêm trạng thái `RCLR`: tự xóa sau reset (A.5, C.1, M3). Chương trình microcode không đổi |
| v0.4 | 2026-12-04 | P1: mô hình tách thành `model/*.py`; assembler sinh `rtl/gen/mk_ucode_rom.hex`, `mk_ucode_entry.svh` (C.2); liệt kê các kiểm tĩnh (C.4). Chương trình và mã hóa lệnh không đổi |
| v0.5 | 2026-12-04 | P2.2: cổng RTL của `poly_mem`, `c_buf`, `clear_eng` (A.2, A.4, A.5); thời gian chi tiết của `CLEAR`; thanh ghi đọc RAM về 0 khi xóa |
| v0.6 | 2026-12-04 | P2.8: cổng RTL và thời gian của `regfile` (B.1), `host_if` (B.3): `done` của `MOVE` (+2 chu kỳ khi có `CCMP`), `KIMM`, cách nối `valid`/`ready` để mọi đích nhận cùng chu kỳ. P2.9: RTL `ctrl` (C.1): thời gian từng trạng thái, `RCLR`, tín hiệu chọn `pm_sel`/`sq_sel` (mux ở top) |
| v0.7 | 2026-12-16 | OPT3.4, D42: KeyGen đặt ê/t̂ vào slot 1, 2, 4, 7 (`TK`, parity 1) để `BMS TK_i, S_j` có `dst`, `g` khác parity; MC4 thêm ràng buộc parity cho `BMS`. Encaps/Decaps không đổi |
| v0.8 | 2026-12-16 | OPT3.6, D44: lệnh gộp `SEED` = `KINIT` có seed = 1 (C.2: kmode chuyển sang `[19:18]`; C.3), cổng đọc rộng S của `regfile` (B.1), `ctrl` thêm `kc_seed`, `kc_sreg`. Chương trình 317 → 219 lệnh; mọi phiên PRF và XOF dùng `SEED` |
| v0.9 | 2026-12-17 | D47: trong `poly_mem`, địa chỉ đọc mỗi bank chọn không qua `r0_en` (`r1` nếu `r1` bật và trúng bank, còn lại `r0`); `r0_en` chỉ còn vào cho phép đọc. Chức năng không đổi (M1 bảo đảm hai cổng không cùng bank) |
| v0.10 | 2026-12-17 | D50: thanh ghi chọn bank của mỗi cổng đọc `poly_mem` có 4 bản sao (`mk_dup_ff`, `keep_hierarchy`), mỗi bản chọn một hệ số; assertion kiểm các bản sao bằng nhau. Chức năng không đổi |
| v0.11 | 2026-12-17 | D55: `CLEAR` xóa 32 hàng mỗi chu kỳ (cổng `zen`/`zgrp` của `mk_ram_1r1w`): 513 → 17 chu kỳ, kể cả tự xóa sau reset |
