# ML-KEM-1024 Core — Báo cáo tổng hợp và mốc hiệu năng (P5)

| Mục | Giá trị |
| :--- | :--- |
| Ngày | 2026-12-04 |
| RTL | Không đổi từ tag `m4` (commit RTL cuối: `ddef55e`, P3.1) |
| Công cụ | sv2v 0.0.13, Yosys 0.46 (`synth` generic), Verilator 5.029, Icarus 13.0 (WSL Ubuntu 22.04) |
| Quyết định liên quan | D25 (không đặt mục tiêu tần số, ghi số chu kỳ làm mốc), D31 (sv2v + Yosys) |

Báo cáo này là **mốc so sánh** cho việc tối ưu sau (plan, mục "Tồn đọng tối ưu"). Không có thư viện cell hay ràng buộc thời gian: số cell là cell generic của Yosys, độ dài đường là số cell nối tiếp (`ltp`), không phải ns.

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

## 2. P5.2 — Yosys generic

Lệnh: `scripts/run_syn.sh mlkem_top` (sv2v `-DSYNTHESIS` → `synth -top mk_mlkem_top`, giữ phân cấp). Thêm hai lần chạy để đo: làm phẳng (`synth -flatten`, `check`, `ltp -noff`) và đếm bộ nhớ suy ra (`proc; opt -fast; memory -nomap`).

### 2.1. Tổng quát

| Chỉ số | Giá trị |
| :--- | ---: |
| Số cell, giữ phân cấp | 207 764 |
| Số cell, làm phẳng | 206 258 |
| Số cell không tính mảng RAM (`poly_mem` 2 bank, `c_buf`) | ≈ 81 300 |
| Flip-flop (bit) | 67 092 |
| — trong đó mảng RAM + thanh ghi dữ liệu đọc | 61 824 (= 2 × 512 × 48 + 392 × 32 + 128) |
| — còn lại (logic) | 5 268 (trong đó `regfile` 2 048, trạng thái Keccak 1 600) |
| Latch | 0 |
| `check` sau làm phẳng | 0 vấn đề (không có vòng tổ hợp) |
| Đường dài nhất, làm phẳng | **65** |

Yosys generic không có macro RAM nên mọi bộ nhớ thành flip-flop; trên FPGA/ASIC, ba RAM sẽ là BRAM/macro và số cell giảm mạnh (D11, D12).

### 2.2. Số cell theo khối (cả cây con, trong ngữ cảnh top)

| Khối | Cell | Ghi chú |
| :--- | ---: | :--- |
| `poly_mem` | 101 159 | 2 bank RAM 512 × 48 thành flip-flop (2 × 50 249) |
| `keccak` | 40 018 | 1 vòng Keccak-f mỗi chu kỳ |
| `c_buf` | 26 146 | RAM 392 × 32 thành flip-flop (25 937) |
| `poly_alu` | 17 854 | 4 `bf_unit` (mỗi cái 2 916, trong đó `mmul` 2 260) |
| `codec` | 10 887 | |
| `regfile` | 6 300 | 64 × 32 bit, có xóa đồng bộ |
| `sample_ntt` | 2 836 | |
| `ctrl` | 1 257 | gồm ROM microcode 512 × 35 |
| `host_if` | 735 | |
| dây nối và mux ở top | 266 | |
| `sample_cbd2` | 264 | |
| `clear_eng` | 42 | |
| **Tổng** | **207 764** | |

Số của từng khối khi tổng hợp riêng (mốc M2, M3) có thể lệch chút ít so với bảng này vì được sinh từ một lần chạy sv2v khác.

### 2.3. Bộ nhớ Yosys suy ra (trước khi ánh xạ)

| Khối | Bộ nhớ | Kích thước | Cổng | Ghi chú |
| :--- | :--- | :--- | :--- | :--- |
| `poly_mem` (×2 bank) | `mem` | 512 × 48 | 1R1W, đọc đồng bộ | D12 |
| `c_buf` | `mem` | 392 × 32 | 1R1W, đọc đồng bộ | D24 |
| `ctrl` | `rom` | 512 × 35 | ROM, đọc đồng bộ | Microcode, `$readmemh` |
| `poly_alu` | ROM zeta (×2) | 128 × 12 | ROM, 1 cổng đọc đồng bộ và 1 bất đồng bộ | Suy ra từ hàm `zeta_rom` |
| `keccak` | ROM hằng số vòng | 32 × 7 | ROM | Suy ra từ `keccak_rc` |
| `regfile` | `r_q` | 64 × 32 | 2 đọc tổ hợp, ghi có xóa | Có xóa đồng bộ nên thành flip-flop |

### 2.4. Đường logic dài nhất

**Làm phẳng (cả core): 65 cell**, từ thanh ghi chọn bank đọc của `poly_mem` (`r0_bank_q`), qua mux dữ liệu đọc `r0_data`, phép trừ `b − a` của butterfly GS trong `bf_unit`, bộ nhân 12 × 12 của `mmul` (tầng 0), tới thanh ghi `mmul.x1`. Đây là đường đọc RAM → ALU → bộ nhân trong cùng một chu kỳ.

**Giữ phân cấp (trong từng module, không kể khối con):**

| Module | `ltp` |
| :--- | ---: |
| `codec` | 60 |
| `bf_unit` | 40 |
| `poly_alu` | 32 |
| `mmul` | 31 |
| `sample_ntt` | 27 |
| `keccak` | 20 |
| `host_if` | 15 |
| `ctrl` | 13 |
| `poly_mem` | 10 |
| RAM 1R1W, `c_buf`, `sample_cbd2` | 9 |
| `clear_eng`, `regfile` | 6 |

`ltp` trên top khi giữ phân cấp báo 509 vì coi cả khối con là một nút tổ hợp; con số đó không phải đường thật.

Ứng viên rút ngắn đường (nếu sau này cần tần số cao hơn):

- Đường đọc RAM → bộ nhân trong `poly_alu` (65 khi làm phẳng): thêm một tầng thanh ghi trước bộ nhân. Làm vậy sẽ đổi độ trễ của butterfly (`L`), phải cập nhật lịch NTT/ALU (D26) và mô hình `alu_cycle.py`.
- `codec` (60 trong module): Compress tổ hợp sau dữ liệu đọc RAM; đã có kế hoạch OPT1.

---

## 3. P5.3 — Số chu kỳ mỗi op (mốc D25)

Đo trên Verilator, RTL gốc, luồng liền (`in_valid = 1` khi có dữ liệu, `out_ready = 1`). Số chu kỳ tính từ chu kỳ `T` có `start` tới chu kỳ `done` (`done − T`). Dữ liệu: bộ `basic`, `random`, `fault`, `edge` (2 735 bài).

| Op | Trường hợp | Số bài | Nhỏ nhất | Lớn nhất | Trung bình |
| :--- | :--- | ---: | ---: | ---: | ---: |
| KeyGen | | 387 | 10 702 | 10 875 | 10 777 |
| Encaps | `ek` hợp lệ | 266 | 11 377 | 11 554 | 11 453 |
| Encaps | `ek` sai modulus (`status = 1`) | 1 169 | 1 225 | 1 225 | 1 225 |
| Decaps | `dk` hợp lệ (`c` đúng hoặc sai) | 309 | 14 574 | 14 751 | 14 649 |
| Decaps | `dk` sai hash (`status = 2`) | 12 | 2 353 | 2 353 | 2 353 |
| `op` 3..7 | `status = 3` | 5 | 2 | 2 | 2 |

Số chu kỳ chỉ dao động theo `SampleNTT` (từ chối mẫu, phụ thuộc ρ công khai, S6). Với cùng một khóa, Decaps có cùng số chu kỳ dù `c` đúng hay sai (S5, P4.2). Luồng ngắt quãng làm số chu kỳ tăng theo host (S6).

### 3.1. Chia theo loại lệnh microcode (bộ `basic`, trung bình mỗi bài)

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
- `MOVE` có HOST: KeyGen xuất 1 184 nhịp mà mất 2 613 chu kỳ, phần dư chủ yếu do `codec` mã hóa `d = 12` chậm (`ENC12` 193 chu kỳ cho 96 nhịp). OPT1 nhắm đúng chỗ này.
- `FETCH` + `EXEC` của `ctrl` chỉ khoảng 2,5 %; chồng lệnh microcode không đáng làm trước.

---

## 4. Cách tái tạo

```text
scripts/run_block.sh mlkem_top --sv2v +suite=basic +s5=3      # P5.1
scripts/run_syn.sh mlkem_top                                  # P5.2: build/mlkem_top/syn/stat.txt, ltp.txt
build/mlkem_top/verilator/obj/sim +suite=basic +prof          # P5.3: bảng 3.1
```

Phân tích làm phẳng và bộ nhớ suy ra chạy Yosys trên `build/mlkem_top/syn/mlkem_top.v` bằng `synth -flatten -top mk_mlkem_top; check; ltp -noff; stat` và `hierarchy -top mk_mlkem_top; proc; opt -fast; memory -nomap; stat`.
