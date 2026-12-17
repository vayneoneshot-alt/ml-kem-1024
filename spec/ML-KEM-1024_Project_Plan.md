# ML-KEM-1024 Core — Kế hoạch dự án

| Mục | Nội dung |
| :--- | :--- |
| Phiên bản | v0.28 (bản nháp) |
| Ngày | 2026-12-17 |
| Cơ sở | `spec/ML-KEM-1024_Spec_Top.md` v0.8 và 5 spec khối; `spec/ML-KEM-1024_Design_Decisions.md` (D1–D55) |
| Mục tiêu | Một core ML-KEM-1024 full hardware, **đúng chức năng bit-by-bit** với FIPS 203, qua mô phỏng (Verilator, Icarus) và tổng hợp (Yosys; số chính thức với Nangate45) (D5, D25) |

---

## 1. Hiện trạng

| Hạng mục | Trạng thái |
| :--- | :--- |
| Lý thuyết KeyGen, Encaps, Decaps | Xong (`spec/ML-KEM-1024_01..03_*.md`) |
| Golden model | Xong: `kyber-py` (ngoài repo tại `../golden_model/kyber-py`; pass ACVP + Wycheproof ML-KEM-1024), bọc theo giao diện core ở `model/golden.py`; `model/run_vector_1024.py` |
| Decisions | D1–D38, O1, O4, O5, O6, O9, O12, O13, O14 đã chốt (2026-12-04) |
| Spec tổng | v0.8 |
| Spec khối | Keccak v0.2, Sampler v0.2, NTT/ALU v0.5, Codec v0.4, Ctrl/Mem/HostIF v0.6 |
| Mô hình vi kiến trúc | **Xong (P1)**: `model/*.py` theo khối; assembler sinh `rtl/gen/mk_ucode_rom.hex`; core chạy từ `rom.hex` đạt mọi bộ vector; NTT/ALU theo chu kỳ (`alu_cycle.py`) xác nhận lịch; vết từng lệnh (`trace.py`) |
| Vector | **Xong (P1.4)**: 6 bộ core + 4 bộ khối theo D36, sinh bằng `scripts/gen_vectors.py`, SHA-256 ở `vectors/MANIFEST.md` |
| Hằng số RTL | **Xong (P1.3)**: `rtl/gen/mk_consts.svh` (ZETA, Barrett, Compress, RC, rho) |
| Công cụ EDA | Đã có trong WSL Ubuntu 22.04 (xem P0.1): Verilator 5.029, Icarus 13.0, Yosys 0.46, GTKWave 3.4.0, sv2v 0.0.13. Chạy thử module nhỏ đạt |
| Quản lý mã nguồn | Repo git tại `my_project/`, tag `m0`, `m1`, `m2`, `m3`, `m4` |
| RTL, testbench | P2 xong (P2.1–P2.9): `mk_pkg`, `poly_mem`, `c_buf`, `clear_eng`, `mmul`, `bf_unit`, `poly_alu`, `keccak`, `sample_cbd2`, `sample_ntt`, `codec`, `regfile`, `host_if`, `ctrl` (khối mẫu `example` đã xóa). P3 xong (P3.1–P3.6): top `mk_mlkem_top`, testbench `tb_mlkem_top` chạy mọi bộ vector core, luồng ngắt quãng, reset giữa chừng |
| Mốc M2 (2026-12-04) | **Đạt.** Khối P2.2–P2.4 chạy đủ cấu hình: Verilator + lỗi cố ý; Icarus + lỗi cố ý (`mmul`, `bf_unit` dùng `+quick`: tập con 181 693 cặp, 100 000 chu kỳ ngẫu nhiên; vét cạn chỉ trên Verilator); bản sv2v trên Verilator + lỗi cố ý; Yosys generic không latch. Số cell (cả cây): `poly_mem` 101 159 (RAM thành flip-flop vì Yosys generic không có macro RAM), `c_buf` 26 146, `clear_eng` 42, `mmul` 2 249, `bf_unit` 2 914, `poly_alu` 17 812; đường dài nhất trong từng module ≤ 40 (`bf_unit`). Sửa để chạy Icarus 13: `poly_alu` lưu hai hàng đợi điều khiển dạng vector thay vì mảng struct (logic không đổi), testbench không `$fscanf`/`+=` thẳng vào phần tử mảng động |
| Mốc M3 (2026-12-04) | **Đạt.** Mọi khối lint sạch. Khối P2.5–P2.9 (`keccak`, `sample_cbd2`, `sample_ntt`, `codec`, `regfile`, `host_if`, `ctrl`) đạt Verilator, Icarus và bản sv2v, đều kèm lỗi cố ý; Yosys generic không latch. Số cell (cả cây) / đường dài nhất: `keccak` 40 018 / 20, `sample_cbd2` 264 / 9, `sample_ntt` 2 836 / 27, `codec` 11 600 / 60, `regfile` 6 300 / 6, `host_if` 735 / 15, `ctrl` 1 257 / 14. `codec` có đường dài nhất toàn thiết kế (Compress tổ hợp sau dữ liệu đọc RAM); để sau, xem OPT1. Testbench sửa để Icarus 13 dịch được (không `inside`, không mảng hàng đợi, không đối số mảng/`output` cho function); RTL không đổi |
| Mốc M4 (2026-12-04) | **Đạt.** Cả core (`mlkem_top`) lint sạch. Verilator: mọi bộ vector core 100% (`smoke`, `basic`, `fault`, `random`, `edge`), cả luồng liền, luồng ngắt quãng và reset giữa chừng. Icarus: `smoke` + reset giữa chừng (số chu kỳ giống Verilator). Bản sv2v trên Verilator: `basic` 60/60. Lỗi cố ý trong testbench 5/5 bị bắt (Verilator, sv2v). Yosys generic: 207 764 cell (cả cây; 206 258 khi làm phẳng), phần lớn là RAM thành flip-flop; không latch; làm phẳng thì `check` không thấy vòng tổ hợp, đường dài nhất 65 (đính chính ở P5.2: đường này đi từ chọn bank đọc `poly_mem` qua butterfly tới bộ nhân `mmul` trong `poly_alu`, không phải qua `codec`). `ltp` trên top không làm phẳng báo 509 là do coi cả khối con là một nút, không phải đường thật. Số chu kỳ khi luồng liền: KeyGen ≈ 10 770, Encaps ≈ 11 440, Decaps ≈ 14 650; Decaps cùng khóa có cùng số chu kỳ dù `c` đúng hay sai |
| Số tổng hợp chính thức (2026-12-05) | Nangate45 typical, trước layout: logic 98 725 µm² (123,7 kGE), 67 044 flip-flop, không latch, đường tới hạn 3,217 ns (≈ 310,8 MHz); xem `syn/report.md` mục 2. Các số cell và độ sâu Yosys generic ở những mốc trên là kết quả kiểm lúc đó, không dùng làm số báo cáo |

---

## 2. Cần chốt trước khi viết RTL (cổng G0)

| # | Việc | Ai quyết | Ảnh hưởng nếu để muộn |
| :---: | :--- | :--- | :--- |
| G0.1 | Ba lựa chọn: microcode trải phẳng; thứ tự PRF trong Encrypt; `SUB` 2 chu kỳ/word (tự `CLEAR` sau reset chốt riêng) | **Đã duyệt** 2026-12-04 | — |
| G0.2 | O1, O4, O5, O6, O12 | **Đã duyệt** 2026-12-04 | — |
| G0.3 | O9: thư mục và quy ước đặt tên | **Đã duyệt** 2026-12-04 | — |
| G0.4 | O13: ngưỡng coverage và mutant | **Đã duyệt** 2026-12-04 | — |
| G0.5 | O14: ghi nguồn tham khảo | **Đã duyệt** 2026-12-04 | — |
| G0.6 | Công cụ EDA | **Xong**: đã cài sẵn, không phải tải thêm (P0.1) | — |

### 2.1. Giải thích từng mục G0 và đề xuất (lưu lại làm cơ sở của việc duyệt)

**Vì sao có cổng G0:** các mục này nằm dưới mọi file RTL và testbench. Đổi trước khi viết mã chỉ là sửa tài liệu; đổi sau là sửa RTL, mô hình và chạy lại kiểm chứng.

#### G0.1 — Ba lựa chọn tự quyết trong spec khối
Cần duyệt vì đây là chỗ spec tự chọn, D1–D35 không quy định.

| Lựa chọn | Phương án khác | Được / mất | Đề xuất |
| :--- | :--- | :--- | :--- |
| Microcode trải phẳng (ROM không có lệnh lặp, 219/512 lệnh) | Thêm lệnh lặp và thanh ghi chỉ số | Sequencer đơn giản, dễ kiểm, thời gian dễ phân tích; tốn ROM hơn, còn dư 195 lệnh | Giữ trải phẳng |
| Encrypt sinh `e1[i]`, `e2` ngay trước khi dùng (khác thứ tự dòng của Alg. 14) | Sinh hết `y, e1, e2` trước | Tiết kiệm 4 slot; kết quả giống từng bit vì mỗi `PRF(r, N)` độc lập | Giữ |
| `SUB V, V, ACCD` chạy 2 chu kỳ/word vì hai slot cùng parity | Đổi bản đồ slot hoặc tăng số slot | Mất 64 chu kỳ, một lần mỗi Decaps; cả 8 slot parity 0 đang bận | Chấp nhận |

#### G0.2 — Duyệt O1, O4, O5, O6, O12
Cần duyệt vì trạng thái hiện là "đề xuất": `uarch_model.py` đã chạy đúng ACVP nhưng chưa mô phỏng theo chu kỳ, và đây là nền của RTL `ctrl`, bộ nhớ, ALU.

| Mục | Câu hỏi | Đề xuất |
| :---: | :--- | :--- |
| O1 | Tập lệnh microcode | 16 opcode, lệnh 40 bit, ROM 512 × 40, `CALL`/`RET` 1 mức |
| O4 | Bản đồ bộ nhớ | 16 slot (dùng 14), `baddr = {slot, w[5:1]}`, đọc trễ 1 chu kỳ, `c_buf` 392 × 32, `regfile` 64 × 32 |
| O5 | Xóa trạng thái | Lệnh `CLEAR` 17 chu kỳ (D55; trước 513); tự xóa sau reset (phần này đã chốt) |
| O6 | Lịch NTT | 1 cặp word/chu kỳ, tầng `len = 2` dùng 2 zeta, chờ hết pipeline giữa các tầng |
| O12 | Datapath | ROM zeta 128 phần tử, Barrett (5039, 24), BaseMul Karatsuba, Compress nhân hằng 2580335 |

Đề xuất duyệt cả 5. O6 được kiểm lại theo chu kỳ ở P1.6; nếu lịch sai thì mở lại O6.

#### G0.3 — O9: thư mục và quy ước đặt tên
Cần duyệt vì đổi tên sau khi có RTL phải sửa hàng loạt file, script và testbench.

- Thư mục: `rtl/`, `tb/`, `model/`, `scripts/`, `vectors/`, `syn/`, `spec/`.
- Module tiền tố `mk_`; tín hiệu `snake_case`; tham số `UPPER_CASE`; thanh ghi hậu tố `_q`; tín hiệu mức thấp hậu tố `_n`.
- Mọi flip-flop trong `always_ff` có reset `rst_n`; **ngoại lệ** là mảng RAM của `poly_mem` và `c_buf` (D19); cấm latch.
- Repo git đặt tại `my_project/`. `golden_model/` hiện nằm **ngoài** thư mục này: đề xuất chép `uarch_model.py`, `run_vector_1024.py` vào `model/`; `kyber-py` giữ ngoài repo và ghi lại phiên bản đang dùng.

#### G0.4 — O13: ngưỡng coverage và mutant
Cần duyệt vì đây là định nghĩa "kiểm đủ"; không chốt trước thì dễ hạ ngưỡng theo kết quả đạt được. D33 bắt buộc đo nhưng chưa cho con số.

- Line coverage: 100%, dòng không chạm được phải ghi lý do.
- Toggle coverage: ≥ 90% mỗi module, phần còn lại ghi lý do (bit hằng, bit địa chỉ không dùng).
- Mutation: ≥ 40 mutant, ít nhất 5 cho mỗi khối `ctrl`, `host_if`, `poly_alu`, `keccak`, `codec`, sampler; giết 100%, trừ mutant được chứng minh tương đương.

Các con số là đề xuất theo mức đồ án, không phải yêu cầu của FIPS 203. Chỉ cần chốt trước P4.

#### G0.5 — O14: ghi nguồn tham khảo
Cần duyệt vì liên quan giấy phép và liêm chính học thuật của báo cáo.

- File `REFERENCES.md`: tên, đường dẫn, giấy phép, phần đã tham khảo (FIPS 202, FIPS 203, `kyber-py` giấy phép MIT, Adams Bridge).
- Mỗi file mã có chép hoặc chuyển thể ý tưởng cụ thể: ghi một dòng nguồn ở đầu file.
- Không chép mã từ nguồn chưa rõ giấy phép. Giấy phép của Adams Bridge cần kiểm tra trước khi dùng.

Chỉ cần chốt trước P6, nhưng nên ghi nguồn ngay từ đầu.

#### G0.6 — Cho phép cài công cụ EDA
Cần cho phép vì phải tải và chạy phần mềm bên ngoài trên máy bạn; chưa có công cụ thì không làm được từ P2.

- Nơi cài: WSL `Ubuntu-22.04` (đã có sẵn).
- Verilator, Icarus, Yosys, GTKWave: OSS CAD Suite (YosysHQ, bản phát hành trên GitHub), giải nén vào thư mục người dùng. Gói `apt` của 22.04 quá cũ (Verilator 4.x).
- sv2v: bản phát hành chính thức (GitHub `zachjs/sv2v`).
- Trước mỗi lần tải sẽ báo tên file, nguồn, dung lượng để bạn đồng ý.

---

## 3. Các giai đoạn

Ký hiệu khối lượng: **S** (nhỏ), **M** (vừa), **L** (lớn) — ước lượng tương đối, chưa gắn lịch.

### P0 — Môi trường và quy ước

| ID | Việc | Sản phẩm | Tiêu chí xong | KL |
| :--- | :--- | :--- | :--- | :---: |
| P0.1 | **Xong (2026-12-04).** WSL Ubuntu 22.04: OSS CAD Suite tại `~/oss-cad-suite` (Verilator 5.029, Icarus 13.0, Yosys 0.46, GTKWave 3.4.0), sv2v 0.0.13 tại `/usr/local/bin`. `PATH` chỉ được thêm trong `~/.bashrc`, shell không tương tác không đọc, nên script ở P0.4 **phải** tự thêm `~/oss-cad-suite/bin` | Công cụ chạy được | Đã đạt: mô phỏng module nhỏ bằng Verilator và Icarus, lint, sv2v → Yosys | M |
| P0.2 | **Xong (2026-12-04).** `git init` tại `my_project/`; `.gitignore` (bỏ `build/`, file mô phỏng, log, `.venv`, `backup_latex/`); `.gitattributes` giữ LF cho file chạy trong WSL | Repo | Commit đầu chứa spec, model, plan | S |
| P0.3 | **Xong (2026-12-04).** Cây thư mục theo O9; `model/` chứa `uarch_model.py`, `run_vector_1024.py`, `kyber_path.py`; `REFERENCES.md` (O14) | Cây thư mục | Đã đạt: `uarch_model.py` khớp 25/25 mỗi op từ vị trí mới | S |
| P0.4 | **Xong (2026-12-04).** `scripts/run_lint.sh`, `run_block.sh`, `run_core.sh`, `run_syn.sh` (chạy trong WSL), `run.ps1` để gọi từ PowerShell. Quy ước: khối `<tên>` = `rtl/<tên>/files.f` (top `mk_<tên>`) + `tb/<tên>/files.f` (top `tb_<tên>`); testbench đạt khi thoát mã 0 và in `TB PASS`. Khối mẫu `example` đã xóa sau P2.1. Thêm `--neg` (P2.2): chạy các bài lỗi cố ý trong `tb/<khối>/neg.txt`, mỗi bài phải bị bắt | `scripts/` | Đã đạt: Verilator, Icarus, bản sv2v, Yosys; lỗi cố ý (kỳ vọng sai, latch) bị báo thất bại. `run_core` chờ P3 | S |

### P1 — Mô hình và công cụ phần mềm

| ID | Việc | Sản phẩm | Tiêu chí xong | KL |
| :--- | :--- | :--- | :--- | :---: |
| P1.1 | **Xong (2026-12-04).** Tách `uarch_model.py` thành `model/`: `arith`, `mem`, `alu`, `keccak`, `sampler`, `codec` (khối), `isa`, `program`, `core` (tập lệnh, chương trình, chạy lệnh), `golden`, `sources`, `vecio`, `check_model` (đáp án, đọc nguồn, định dạng, chạy bộ) | `model/*.py` | Đã đạt: ACVP 25/25, 25/25, 10/10 và kiểm `ek`/`dk` 10/10, 10/10 | S |
| P1.2 | **Xong (2026-12-04).** **Assembler** (D34): `rtl/gen/mk_ucode_rom.hex` (512 × 40), `mk_ucode_entry.svh` (ENTRY 0, 130, 148), `mk_ucode.lst`; kiểm tĩnh MC1–MC6 trên mọi đường chạy và các kiểm thêm (spec Ctrl C.4) | `model/asm.py` | Đã đạt: chạy từ `rom.hex` giống chạy từ nguồn; 10 lỗi cố ý đều bị bắt; Icarus/Verilator đọc được ROM | M |
| P1.3 | **Xong (2026-12-04).** Sinh `rtl/gen/mk_consts.svh`: `zeta_rom()` 128 giá trị, Barrett, Compress, `keccak_rc()`, `keccak_rho()` | `scripts/gen_consts.py` | Đã đạt: khớp bảng spec; Barrett và Compress vét cạn; biên dịch với Icarus, Verilator, sv2v | S |
| P1.4 | **Xong (2026-12-04).** **Bộ vector theo D36**: nguồn gốc đã tải (duyệt 2026-12-04); sinh `smoke` 4, `basic` 60, `edge` 1741, `fault` 47, `random` 300, `regression` 0, `block/keccak` 3602, `block/sampler` 76, `block/ntt_alu` 104, `block/codec` 131 | `scripts/gen_vectors.py`, `vectors/` | Đã đạt: mọi bài core đối chiếu kyber-py (2 bài tính theo FIPS 203, xem manifest); mô hình đạt mọi bộ; bỏ 64 bài Wycheproof sai độ dài, có danh sách | M |
| P1.5 | **Xong (2026-12-04).** **Vết từng lệnh microcode**: sau mỗi lệnh ghi slot, thanh ghi, cờ thay đổi và số nhịp vào/ra | `model/trace.py` → `vectors/trace/<bài>.trace` | Đã đạt: vết cho 4 bài `smoke`, định dạng đọc được bằng `$fgets`/`$sscanf` | S |
| P1.6 | **Xong (2026-12-04).** **Mô hình theo chu kỳ của NTT/ALU** (D26) với `L_MM` = 0, 1, 2 | `model/alu_cycle.py` | Đã đạt: khớp mô hình chức năng mọi lệnh, mọi slot; không xung đột bank, không đọc dữ liệu cũ, A7; core chạy với mô hình này đạt `smoke`, `basic`, `fault`; số chu kỳ ghi ở spec NTT/ALU 4.3–4.5. Lịch O6 giữ nguyên | M |

### P2 — RTL và testbench từng khối

Mỗi khối theo cùng quy trình: **RTL → lint sạch → testbench khối so với mô hình → assertion của spec khối → commit**. Thứ tự dưới đây theo phụ thuộc và rủi ro (D26: NTT/ALU trước khi ghép).

| ID | Khối (spec) | Kiểm khối | Tiêu chí xong | KL |
| :--- | :--- | :--- | :--- | :---: |
| P2.1 | **Xong (2026-12-04).** `rtl/pkg/mk_pkg.sv`: tham số, kiểu, `enum` opcode/src/reg/kmode/cop/aop, vị trí trường lệnh, hàm `mem_bank()`/`mem_baddr()`/`word_reduced()`; include `mk_consts.svh`, `mk_ucode_entry.svh` | Lint; `tb/pkg`: tính lại độc lập bank/baddr, ZETA/gamma, Barrett, Compress, RC/rho, mã enum, ROM | Đã đạt: lint sạch; 209 331 kiểm pass trên Verilator, Icarus và bản sv2v | S |
| P2.2 | **Xong (2026-12-04).** `poly_mem`, `c_buf`, `clear_eng` (Ctrl/Mem/HostIF A), RAM chung `rtl/common/mk_ram_1r1w.sv` | Đọc/ghi qua 4 cổng logic so với mô hình (30 000 chu kỳ ngẫu nhiên); đọc trễ 1; đọc/ghi cùng địa chỉ trả giá trị cũ; `rst_n` không xóa RAM; `c_buf` so sánh và thời điểm `neq`; `CLEAR` đủ 1024 + 392 word, thời gian 513 chu kỳ, reset giữa chừng ở 17 thời điểm | Đã đạt trên Verilator và Icarus; 12 bài lỗi cố ý đều bị bắt (M1, M2, A1, tràn con trỏ, xóa thiếu). sv2v và Yosys đạt ở mốc M2 | S |
| P2.3 | **Xong (2026-12-04).** `mmul` (Barrett), `bf_unit` (NTT/ALU 3), tham số `L_MM` = 0..2 | **Vét cạn** `mmul` với mọi a, b < q (11 082 241 cặp) cho cả 3 độ trễ; CT/GS biên (686 tổ hợp) + 2 triệu chu kỳ ngẫu nhiên, SCALE mọi b, nhân rời; `clr` chèn ngẫu nhiên | Đã đạt trên Verilator (33,2 triệu + 12,7 triệu kiểm); lỗi cố ý bị bắt; lint với `L_MM` = 0, 1, 2; số liệu tổng hợp ở spec NTT/ALU 3.2; chốt `L_MM = 2` (D38) | S |
| P2.4 | **Xong (2026-12-04).** `poly_alu` (NTT/ALU 4) | NTT, NTT⁻¹ trên 16 slot, BMM, BMS (5 kiểu luồng có khoảng trống), ADD, SUB khác/cùng parity, tại chỗ; đa thức ngẫu nhiên và biên. So **từng chu kỳ** mọi lần đọc/ghi với vết của `alu_cycle.py` (`scripts/gen_alu_trace.py`, 72 bài, 38 464 sự kiện) và kết quả với kyber-py (104 bài); `clr` giữa lệnh | Đã đạt trên Verilator; số chu kỳ khớp (NTT 245, NTT⁻¹ 312, BMM 135, ADD/SUB 65/129); A1, A2 (assertion `poly_mem`), A3, A5, A7 (qua vết), A4, A7 (assertion); 4/4 lỗi cố ý bị bắt. **Cổng D26 đạt** | L |
| P2.5 | **Xong (2026-12-04).** `keccak` (Keccak) | So với `hashlib` cho 4 chế độ; độ dài 0..3 block, word cuối 1–4 byte, trường hợp block đầy ở word cuối; vắt nhiều block; `ab_valid`/`sq_ready` ngẫu nhiên | Đã đạt trên Verilator: `vectors/block/keccak` (CAVP + bài theo cách core dùng) 3598 bài + 3 bài `init` giữa phiên / `clr` giữa `PERM` (K4), 73 718 kiểm; 1801 bài nhịp đều kiểm thời gian từng chu kỳ (Keccak mục 5); 573 bài vắt nhiều block. Bỏ 4 bài 0 byte: giao diện chỉ nhận `ab_nb` 1..4. K1, K3 bằng assertion; K2 do cấu trúc (`ready`/`valid` = pha); K5 không có nhánh theo dữ liệu. 2/2 lỗi cố ý bị bắt | M |
| P2.6 | **Xong (2026-12-04).** `sample_cbd2`, `sample_ntt` (Sampler) | So với Alg. 7, 8 của kyber-py với seed ngẫu nhiên; `so_ready` ngẫu nhiên | Đã đạt trên Verilator. `sample_cbd2`: 40 vector + 306 bài ngẫu nhiên (dữ liệu biên 0/FF), slot ngẫu nhiên, 173 bài kiểm thời gian từng chu kỳ (SM4: ghi word k ở S+2+k, `done` ở S+65), `clr` giữa lệnh. `sample_ntt`: 36 vector + 409 luồng ngẫu nhiên (tỉ lệ từ chối cao), `in_valid`/`so_ready` ngẫu nhiên và chặn lâu, đọc thừa ≤ 1 word, xóa BB/CF sau `done`, `clr` giữa lệnh. SM1–SM3, SM6 bằng assertion; SM5 kiểm trực tiếp. 4/4 lỗi cố ý bị bắt | M |
| P2.7 | **Xong (2026-12-04).** `codec` (Codec) | Vét cạn Compress/Decompress mọi $x < q$, $d \in \{1,5,11\}$; vét cạn 4096 giá trị `DEC12` + cờ `err`; round-trip 8 lệnh; luồng ngắt quãng | Đã đạt trên Verilator: 131 vector (vét cạn theo D36) + 400 bài ngẫu nhiên (đáp án tính độc lập trong TB bằng công thức làm tròn khác spec) + 8 bài `clr` giữa lệnh; `ci_valid`/`co_ready` ngẫu nhiên; số xung `err` đúng từng word; số chu kỳ bằng nhau với mọi dữ liệu cùng `cop` (C5). C1–C4 bằng assertion, C6 kiểm trực tiếp. 3/3 lỗi cố ý bị bắt. Ghi nhận: `ENC12`/`CE11` mất 193/201 chu kỳ do `BUF` 80 bit (Codec 5.4) | M |
| P2.8 | **Xong (2026-12-04).** `regfile`, `host_if` / byte mover (Ctrl/Mem/HostIF B) | Mọi tổ hợp `MOVE` ở B.4; fire khi mọi đích sẵn sàng; giữ `out_data` khi `out_ready = 0`; `KOUT`, `HCMP`, `CCMP` | Đã đạt trên Verilator. `host_if` ghép `regfile`, `c_buf` thật; Keccak, codec là mô hình giữ quy tắc ổn định: 40 vòng × 29 lệnh `MOVE` (mọi tổ hợp B.4, `CDST` → HOST/CCMP, `KOUT` với `neq` = 0/1, `HCMP` khớp/lệch) + 80 `KIMM`, 35 520 nhịp; mọi đích nhận đúng thứ tự và cùng chu kỳ (BP3); `done` đúng chu kỳ. H1 bằng assertion; H2 do cấu trúc (`neq` chỉ vào mux `KOUT`). Hai lỗi cài thử vào RTL (đảo mux `KOUT`, bỏ `out_ready` khỏi `valid` của Keccak) đều bị bắt. `regfile`: 50 000 chu kỳ ngẫu nhiên, `clr`, `rst_n`. 4/4 lỗi cố ý bị bắt | M |
| P2.9 | **Xong (2026-12-04).** `ctrl` + ROM (Ctrl/Mem/HostIF C) | Chạy `rom.hex` với các khối giả (stub) trả `done` theo độ trễ ngẫu nhiên; `INV` → `done` ở `T+2`; `BRERR`, `CALL`/`RET`; `status` | Đã đạt trên Verilator: chạy `rom.hex` thật, `clear_eng` thật, các khối khác là stub trả `done` sau 1–14 chu kỳ ngẫu nhiên. Bộ mô phỏng lệnh trong TB so **từng lệnh phát ra** (loại, mọi trường, chu kỳ phát chính xác), `pm_sel`/`sq_sel`; 72 op (KeyGen, Encaps ek đúng/sai, Decaps dk đúng/sai, op 3..7), 5 544 lệnh; `start` khi bận bị bỏ qua; reset giữa op → `RCLR` (`busy = 0` từ R+513, không `done`). U1, U2 bằng assertion. Hai lỗi cài thử vào RTL (`BRERR` không rẽ, `CALL` không lưu `cdst`) đều bị bắt. 2/2 lỗi cố ý bị bắt | M |

### P3 — Tích hợp core

| ID | Việc | Tiêu chí xong | KL |
| :--- | :--- | :--- | :---: |
| P3.1 | **Xong (2026-12-04).** `mk_mlkem_top` nối các khối theo spec tổng mục 4; testbench SV đọc file vector (D21), đẩy luồng, so luồng ra | Lint sạch. Top chỉ có dây nối và hai mux chọn chủ sở hữu (`pm_sel`, `sq_sel`), cổng của khối không sở hữu bị chặn; assertion T1 báo nếu khối không sở hữu vẫn dùng `poly_mem`. Testbench: chọn bộ bằng `+suite=`, so từng nhịp ra, `status`, số nhịp vào/ra, `done` đúng 1 chu kỳ, `busy`, 513 chu kỳ tự xóa sau reset, giữ `out_data` khi bị chặn; ngoài lúc cần dữ liệu vẫn đưa `in_valid = 1` với dữ liệu rác (core nhận là lỗi). 3/3 lỗi cố ý bị bắt | M |
| P3.2 | **Xong (2026-12-04).** Smoke: KeyGen vector 0; khi sai, so từng lệnh với `trace_*.hex` (P1.5) | KeyGen `acvp-kg-51` khớp ngay lần chạy đầu (10 745 chu kỳ), không cần so vết. Bộ `smoke` 4/4 | M |
| P3.3 | **Xong (2026-12-04).** Toàn bộ ACVP: KeyGen, Encaps, Decaps | Bộ `basic` 60/60 khớp (KeyGen 25, Encaps 25, Decaps 10), Verilator. Trung bình KeyGen 10 767, Encaps 11 440, Decaps 14 650 chu kỳ khi luồng không ngắt quãng. Chạy thêm (chưa tính là xong P3.4, P3.5, P4.1): `fault` 47/47, `random` 300/300, `edge` 1 741/1 741, `basic` với luồng ngắt quãng 60/60; Decaps cùng khóa có cùng số chu kỳ dù `c` bị sửa ở đâu | M |
| P3.4 | **Xong (2026-12-04).** Implicit rejection, `ek` sai modulus, `dk` sai hash, `dk` có hệ số ≥ q, `op` 3..7 | Bộ `fault` 47/47, cả luồng liền và ngắt quãng: `c` sửa ở `c1`/`c2` → `status = 0`, xuất `K̄`; `ek` có hệ số ≥ q → `status = 1`, đọc 400 nhịp, 0 nhịp ra (1 225 chu kỳ); `dk` sai hash → `status = 2`, đọc 1 184 nhịp, 0 nhịp ra (2 353 chu kỳ); `dk` có hệ số ≥ q, `h` khớp → `status = 0` (D37); `op` 3..7 → `status = 3`, `done` ở T+2, không đọc/ghi. Testbench còn kiểm: rảnh thì `in_ready = 0`, `out_valid = 0`; `status` chỉ đổi ở chu kỳ `done`; core không nhận nhịp vào thừa (host luôn đưa dữ liệu rác ngoài lúc op cần) | S |
| P3.5 | **Xong (2026-12-04).** Luồng ngắt quãng: mọi vector chạy lại với `in_valid`/`out_ready` ngẫu nhiên | Mọi bộ (`smoke`, `basic` 2 seed, `random`, `edge`, `fault`) 100% khớp với `+rand`: mỗi bài chọn mức chặn 0/10/50/90% cho `in_valid` và `out_ready` riêng, thêm đoạn chặn dài tới 300 chu kỳ. Không assertion nào báo (H1 trong `host_if`, giữ `out_data` khi bị chặn trong testbench) | S |
| P3.6 | **Xong (2026-12-04).** Reset giữa chừng ở nhiều thời điểm (kể cả lúc đang tự xóa) rồi chạy op mới | Chế độ `+rst_test`: trước mỗi bài, chạy op rồi kéo `rst_n` 1–3 chu kỳ ở thời điểm ngẫu nhiên (0–16 000 chu kỳ, có khi op đã xong); khoảng 1/3 số lần reset lại ở chu kỳ ngẫu nhiên của lúc tự xóa; trong lúc tự xóa đưa `start` (bị bỏ qua). Kiểm cổng ra theo bảng 3.6 ở mọi chu kỳ đang reset, `busy = 0` đúng ở R+513, không `done`, `status = 0`, hai bank `poly_mem` và `c_buf` bằng 0; sau đó chạy lại bài đầy đủ và khớp. 407 lần reset (`basic`, `random` và `fault` ngắt quãng), đều đạt | S |

### P4 — Kiểm chứng hoàn thiện (D32, D33)

| ID | Việc | Tiêu chí xong | KL |
| :--- | :--- | :--- | :---: |
| P4.1 | **Xong (2026-12-04).** Wycheproof ML-KEM-1024 (đã lọc) | Bộ `edge` 1 741/1 741 khớp (Verilator), trong đó Wycheproof 678 bài (KeyGen 100, Encaps 249, Decaps 324, Decaps không hợp lệ 5); 64 bài bị lọc vì trường sai độ dài (giao thức luồng luôn đọc đủ nhịp, spec tổng 10.3), danh sách ở `vectors/edge/skipped.txt`. Cùng bộ: ACVP kiểm `ek`/`dk` 20 bài, CCTV 1 043 bài. Đạt cả khi luồng ngắt quãng | S |
| P4.2 | **Xong (2026-12-04).** **S5:** Decaps với `c` đúng và `c` bị sửa (nhiều vị trí) có cùng số chu kỳ khi luồng không ngắt quãng | Chế độ `+s5=<n>`: sau mỗi Decaps `dk` hợp lệ, chạy lại n lần với 1 bit ngẫu nhiên của `c` bị đảo; số chu kỳ phải bằng tuyệt đối lần `c` đúng, `status = 0`, 8 nhịp ra khác `K`. 835 lần (`basic` 200, `random` 500, `fault` 135) đều bằng nhau. Bộ `fault`: mọi `c` sửa ở `c1`/`c2` cùng khóa cùng số chu kỳ. Testbench từ chối `+s5` cùng `+rand` (luồng ngắt quãng làm số chu kỳ phụ thuộc host, ngoại lệ S6) | S |
| P4.3 | **Xong (2026-12-04).** Kiểm S4/S7: sau `done`, đọc lén nội dung RAM, `regfile`, Keccak, `neq` trong testbench | Sau mỗi `done` của op 0..2 (kể cả op lỗi), testbench đọc lén: hai bank `poly_mem` và `c_buf` (cả thanh ghi dữ liệu đọc), `regfile`, trạng thái Keccak, `neq`, `ekerr`/`dkerr`, thanh ghi dữ liệu của `codec`, `sample_ntt`, `sample_cbd2`, `poly_alu`: tất cả bằng 0 ở mọi bài của mọi bộ (`smoke`, `basic`, `random`, `fault`, `edge`, cả luồng ngắt quãng và reset giữa chừng). Mutant bỏ xóa `regfile`, Keccak, `ekerr`, word cuối `c_buf` đều bị bắt (P4.6) | S |
| P4.4 | **Xong (2026-12-04).** Icarus Verilog (4 trạng thái) tập nhỏ mỗi op, kể cả ngay sau reset | Testbench kiểm mỗi chu kỳ, từ sau cạnh reset đầu tiên: cổng ra, `ekerr`, `dkerr`, `neq` không X/Z. Icarus: `smoke` + reset giữa chừng + S5 (KeyGen, Encaps, Decaps đúng và `c` sai) và `fault` lấy 1/5 (Encaps `ek` sai và đúng, Decaps `c` sai, `dk` sai hash, `dk` có hệ số ≥ q, `op` không hợp lệ): đạt, số chu kỳ giống Verilator. Ép X vào `ekerr` thì bị bắt. Icarus 13 tính `$isunknown` trên phép ghép sai (`$isunknown({1'b0, 4'h3})` = 1) nên testbench dùng XOR rút gọn `=== 1'bx` | S |
| P4.5 | **Không chạy (người dùng quyết định 2026-12-04).** Coverage Verilator (line/toggle) | Chưa có số liệu; ngưỡng O13 chưa được kiểm. Công cụ đã có, chạy lại được khi cần: `run_block.sh --cov` (dựng bản đo line + toggle, mỗi lần chạy một file `.dat`), `scripts/run_cov.sh` (mọi testbench khối + bốn lần chạy testbench core), `scripts/cov_report.py` (gộp mọi instance và lần chạy, bỏ phần `ifndef SYNTHESIS`, line đạt khi đếm ≥ 1, toggle đạt khi đếm ≥ 2, miễn trừ có lý do ở `scripts/cov_waive.txt`). Lần chạy đầu bị dừng sau 14/16 testbench khối | M |
| P4.6 | **Xong (2026-12-04).** Mutation test | `scripts/run_mut.sh` với 48 mutant trong `scripts/mutants.txt`: `ctrl` 7, `host_if` 6, `poly_alu` 7 + `bf_unit` 1 + `mmul` 2, `keccak` 7, `codec` 6, sampler 6 (`sample_cbd2` 3, `sample_ntt` 3), `regfile` 1, `c_buf` 2, `clear_eng` 1, top 2. Mỗi mutant chạy lần lượt: `smoke` + S5, `fault` + S5, `basic` ngắt quãng + reset giữa chừng, 1/3 `random`, rồi testbench của chính khối. **47 bị giết, 1 tương đương** (`m1`: Barrett dùng `r > q` thay `r ≥ q`; `r = q` buộc `q` chia hết `a·b`, tức `a = 0` hoặc `b = 0` vì `q` nguyên tố và `a, b < q`, khi đó `r = 0`). 5 mutant chỉ testbench khối bắt được (`h5` CCMP xong sớm, `a3`, `a7`, `o1`, `s3` thời gian) | M |

### P5 — Tổng hợp (D31)

| ID | Việc | Tiêu chí xong | KL |
| :--- | :--- | :--- | :---: |
| P5.1 | **Xong (2026-12-04).** sv2v → Verilog; chạy lại bộ vector ACVP trên bản sv2v | Bản sv2v trên Verilator: `basic` 90/90 (kèm S5) và 7/7 lỗi cố ý, `fault` 101/101, `random` 300/300, `edge` 1 741/1 741, `basic` ngắt quãng + reset giữa chừng 60/60; kiểm S4/S7 sau `done` đều đạt | S |
| P5.2 | **Xong (2026-12-04), làm lại với Nangate45 (2026-12-05).** Tổng hợp: diện tích, flip-flop, bộ nhớ suy ra, đường tới hạn | `syn/report.md` mục 2: diện tích tổng 619 250 µm², logic không kể RAM 98 725 µm² (123,7 kGE), 67 044 flip-flop (61 824 là RAM), không latch, không vòng tổ hợp; đường tới hạn 3,217 ns ở `poly_alu` (đọc RAM → butterfly → bộ nhân) | S |
| P5.3 | **Xong (2026-12-04).** Ghi số chu kỳ mỗi op (KeyGen, Encaps, Decaps) từ mô phỏng làm mốc cho tối ưu sau (D25) | `syn/report.md` mục 3 (2 148 bài, luồng liền): KeyGen 10 702–10 875 (trung bình 10 777), Encaps 11 377–11 554 (trung bình 11 453), Decaps 14 574–14 751 (trung bình 14 649); đường lỗi 1 225 (`ek`), 2 353 (`dk`), 2 (`op`). Chia theo lệnh (`+prof`): `BMS` 30–41 %, `MOVE` có host 14–24 %, `NTT`/`INTT` 18–26 % | S |

### Tồn đọng tối ưu (làm sau, theo D25)

Ưu tiên hiện tại là **đúng chức năng**. Các việc dưới đây chỉ tăng tốc hoặc rút ngắn đường logic, không đổi chức năng, giao diện hay hằng thời gian. Chỉ làm sau khi có mốc so sánh ở P5.2, P5.3 (số cell, đường dài nhất, số chu kỳ mỗi op). Làm xong phải chạy lại kiểm khối và toàn bộ vector core.

| ID | Việc | Lý do | Ảnh hưởng | Tham chiếu |
| :--- | :--- | :--- | :--- | :--- |
| OPT1 (**xong**, D46, 2026-12-17: `BUF` 176 bit, thanh ghi `y_q`; `ENC12`/`CE11` 99/91 chu kỳ, KeyGen 8 195 → 7 082, đường dài nhất 2,969 → 2,611 ns) | `codec`: nâng `BUF` 80 → 128 bit (có thể tới 160, chốt bằng đo; mô hình chốt 176) **và** chèn một tầng thanh ghi sau Compress ở chiều mã hóa. Hai việc làm cùng nhau | `ENC12`/`CE11` mất 193/201 chu kỳ, chậm gần gấp đôi tốc độ nhịp ra. Compress tổ hợp sau dữ liệu đọc RAM là đường dài trong `codec`; đường tới hạn của cả core lại ở `poly_alu` (P5.2), nên OPT1 một mình không nâng tần số tối đa | Chỉ trong `codec`; giao diện, microcode, các khối khác không đổi. Ước tính `ENC12`/`CE11` còn khoảng 100/90 chu kỳ, độ sâu ≤ 40, thêm vài nghìn cell. Nếu chỉ chèn tầng thanh ghi mà giữ 80 bit thì chậm hơn hiện nay | Codec 5.4 (phân tích) |
| OPT2 (**xong**, D45, 2026-12-16: `L_MM` = 3) | `mmul`: thêm một tầng thanh ghi ở đầu vào của bộ nhân (đã làm; ban đầu đề xuất đặt giữa dữ liệu đọc RAM và bộ nhân, đo lại ở mục 2.7 cho thấy đường dài nhất đi từ `pc`/`op_q` qua chọn toán hạng và `y`) | Đường tới hạn của cả core (3,217 ns với Nangate45) là đọc bank `poly_mem` → mux `r0_data` → trừ `b − a` của GS → nhân 12 × 12 → `mmul.x1` | Đổi độ trễ butterfly `L`: phải sửa lịch NTT/ALU (D26), `alu_cycle.py`, công thức chu kỳ và assertion thời gian; số chu kỳ mỗi op tăng nhẹ | `syn/report.md` mục 2.4 |

### OPT4 — Xung nhịp và số chu kỳ NTT (2026-12-17)

Người dùng duyệt làm tuần tự ba bước; rủi ro thì dừng báo, vấn đề nhỏ thì tự sửa và chạy.

| ID | Việc | Trạng thái |
| :--- | :--- | :--- |
| OPT4.1 | Cắt đường qua RAM: cổng `poly_mem` của `poly_alu` có thanh ghi, kèm ba sửa đường nhỏ (D47) | **Xong (2026-12-17).** 2,611 → 2,179 ns; KeyGen 7 082 → 7 178 chu kỳ; thời gian KeyGen 18,49 → 15,64 µs |
| OPT4.2 | Mô hình chu kỳ NTT radix-4 (gộp 2 tầng/lượt, 8 `bf_unit`) | **Xong (2026-12-17).** `model/alu_r4.py`: so 3 cách gộp; chọn (128, 64)(32, 16)(8, 4) + len 2, thanh ghi giữa hai tầng, SCALE 2 word: NTT 141, NTT⁻¹ 173 |
| OPT4.3 | RTL radix-4 (D48), kèm thanh ghi toán hạng BaseMul (D49) | **Xong (2026-12-17).** NTT 260 → 141, NTT⁻¹ 329 → 173; KeyGen 7 178 → 6 242; 2,179 → 2,265 ns (radix-4 làm dài đường chọn toán hạng, D49 lấy lại một phần); thời gian KeyGen 15,64 → 14,14 µs |
| OPT4.4 | Xung nhịp bước A + B (D50): nhân bản thanh ghi chọn bank của `poly_mem`; `ci_ready` của codec chốt sẵn | **Xong (2026-12-17).** 2,265 → 2,027 ns, số chu kỳ không đổi; thời gian KeyGen 14,14 → 12,65 µs |
| OPT4.5 | Sampler tách 9 byte/chu kỳ (D51): `sample_ntt` 3 nhóm, FIFO byte 20, CF 16; Keccak và vắt 64 bit giữ nguyên | **Xong (2026-12-17).** KeyGen 6 242 → 5 740, Encaps 7 315 → 6 814, Decaps 9 979 → 9 478 (đúng mô hình); 2,026 ns (không đổi); logic +2,3 kGE; thời gian KeyGen 12,65 → 11,63 µs. Ước lượng −820 lúc đề xuất là sai mốc, số đúng −500 đã báo trước khi làm |
| OPT4.6 | Keccak 2 vòng/chu kỳ (D52) và bước C mở rộng (D53): `L_MM` = 4, `pop` của codec và tổng Karatsuba chốt sẵn | **Xong (2026-12-17).** KeyGen 5 740 → 5 320, Encaps 6 814 → 6 394, Decaps 9 478 → 8 943; 2,026 → 1,863 ns; logic 185,1 → 215,6 kGE; thời gian KeyGen 11,63 → 9,91 µs (−14,8 %) |
| OPT4.7 | Đợt xung nhịp sau `m14` (D54): cờ làn, cổng ghi codec, Compress hai tầng, cờ đệm vắt | **Xong (2026-12-17).** 1,863 → 1,787 ns (ước −9 đến −11 %, đạt −4,1 %); KeyGen 5 320 → 5 332; thời gian KeyGen 9,91 → 9,53 µs |
| OPT4.8 | `CLEAR` xóa 32 hàng mỗi chu kỳ (D55) | **Xong (2026-12-17).** `CLEAR` 513 → 17; KeyGen 5 332 → 4 836, Encaps 6 404 → 5 908, Decaps 8 961 → 8 465; 1,691 ns; bộ nhớ gần như không đổi; thời gian KeyGen 9,53 → 8,18 µs |

### OPT3 — Tối ưu chuỗi sinh Â (2026-12-16)

Cơ sở: mô hình chu kỳ `model/xof_cycle.py` (khớp RTL `m5` từng chu kỳ trên `smoke`, `basic`) và lộ trình ở `spec/ML-KEM-1024_04_Toi_Uu.md` mục 6.4. Làm tuần tự; sau mỗi bước: so mô hình với RTL, Verilator (khối `--neg`, core `--neg`, 6 bộ, `+rand`, `+s5`, `+rst_test`), cập nhật spec, decisions, `syn/report.md` mục 3.2, README; commit. Mốc tổng hợp (Icarus, sv2v, Nangate45) sau OPT3.3 và OPT3.6.

| ID | Việc | Trạng thái |
| :--- | :--- | :--- |
| OPT3.1 | FIFO byte `sample_ntt` 12 byte (D39) | **Xong (2026-12-16).** `BMS` KeyGen 4 431,1 → 3 770,4 (đúng mô hình); KeyGen trung bình 10 777 → 10 115 |
| OPT3.2 | `sample_ntt` tách 6 byte/chu kỳ (D40) | **Xong (2026-12-16).** `BMS` KeyGen 3 770,4 → 3 303,2 (đúng mô hình); KeyGen trung bình 9 645 |
| OPT3.3 | Đệm block vắt trong `keccak` (D41) | **Xong (2026-12-16).** `BMS` KeyGen 3 303,2 → 2 607,0 (đúng mô hình); KeyGen trung bình 8 944 |
| OPT3.4 | Vắt 64 bit tới `sample_ntt` + BaseMul `BMS` 1 chu kỳ/word (8 làn) (D42) | **Xong (2026-12-16).** `BMS` KeyGen 2 607,0 → 2 103,3 (đúng mô hình); KeyGen trung bình 8 443. KeyGen đổi slot ê/t̂ sang parity 1 (đã duyệt) |
| OPT3.5 | Keccak 2 vòng/chu kỳ (D43) | **Đã làm rồi bỏ (2026-12-16)**, quay lại 1 vòng vì diện tích; số dưới đây là lúc còn 2 vòng. `BMS` KeyGen 2 103,3 → 1 911,3 (đúng mô hình); KeyGen trung bình 7 999; đường lỗi `ek` 1 081, `dk` 2 065 |
| OPT3.6 | Lệnh gộp `SEED` (D44) | **Xong (2026-12-16).** `BMS` KeyGen 1 911,3 → 1 895,3 (đúng mô hình); chuỗi sinh Â bớt 224 chu kỳ/phép, cả PRF: KeyGen trung bình 7 999 → 7 663; chương trình 317 → 219 lệnh. Sau khi bỏ OPT3.5 (Keccak 1 vòng): `BMS` KeyGen 2 087,3; KeyGen trung bình 8 107; tổng hợp: logic 139 699 µm² (+41,5 % so với `m5`), 3,306 ns (`syn/report.md` mục 2.6) |

### P6 — Đóng gói và báo cáo

| ID | Việc | Tiêu chí xong |
| :--- | :--- | :--- |
| P6.1 | Cập nhật spec với số liệu thực đo (độ trễ, số chu kỳ), đưa spec lên v1.0, decisions chuyển hết sang `ĐÃ CHỌN` | Spec khớp RTL |
| P6.2 | Ghi nguồn tham khảo (O14) | Có trong spec, mã và báo cáo |
| P6.3 | Báo cáo đồ án: kiến trúc, vi kiến trúc, kiểm chứng, kết quả tổng hợp, giới hạn đã biết (S8 phần còn lại, không chống kênh kề) | Bản nháp báo cáo |
| P6.4 | Chuẩn bị giai đoạn sau: điểm chèn phát hiện lỗi cho NTT (`bf_unit` tách riêng, A6), danh sách hướng tối ưu (decisions mục 6) | Mục "hướng phát triển" |

---

## 4. Phụ thuộc giữa các bước

```text
G0 (duyệt) ──► P0 (công cụ, git, quy ước) ──► P1.1–P1.3 ──┬──► P2.1 ──► P2.2 ──► P2.3 ──► P2.4 (cổng D26)
                                                          │                         ▲
                                                          └──► P1.6 ────────────────┘
                                         P2.1 ──► P2.5, P2.6, P2.7, P2.8 (song song được)
                                         P1.2 ──► P2.9
              P2.4 + P2.5..P2.9 + P1.4 + P1.5 ──► P3 ──► P4 ──► P5 ──► P6
```

- P2.5–P2.8 không phụ thuộc nhau, làm theo thứ tự nào cũng được sau P2.1.
- P3 chỉ bắt đầu khi **mọi** khối đã qua kiểm khối và P2.4 đã qua cổng D26.

---

## 5. Mốc

| Mốc | Nội dung | Điều kiện đạt |
| :--- | :--- | :--- |
| M0 | Sẵn sàng viết RTL | G0 xong, P0 xong |
| M1 | Phần mềm hỗ trợ đầy đủ | P1 xong: assembler, vector, trace, mô hình ALU theo chu kỳ |
| M2 | NTT/ALU đã kiểm (D26) | P2.2–P2.4 pass |
| M3 | Mọi khối đã kiểm | P2 xong |
| M4 | Core đúng chức năng | P3 xong: 100% ACVP cả 3 op, đường lỗi, luồng ngắt quãng. **Đạt 2026-12-04, tag `m4`** |
| M5 | Kiểm chứng hoàn thiện + tổng hợp | P4, P5 xong. P4 xong trừ P4.5 (coverage) không chạy theo quyết định người dùng 2026-12-04. **P5 xong 2026-12-04, tag `m5`** |
| M6 | Đóng gói | P6 xong |

Mỗi mốc kết thúc bằng một commit có tag (`m0` … `m6`) và cập nhật mục "Hiện trạng" của plan này.

---

## 6. Rủi ro

| Rủi ro | Mức | Cách giảm |
| :--- | :---: | :--- |
| Lịch NTT/ALU (4 làn, 2 bank, pipeline) sai thời điểm, mô hình chức năng không bắt được | Cao | P1.6 mô hình theo chu kỳ trước RTL; assertion bank và hazard; cổng D26 |
| Handshake nhiều đích (byte mover) bị kẹt hoặc mất nhịp | Cao | Quy tắc ổn định `ready` trong mọi spec khối; test luồng ngắt quãng ngẫu nhiên ở cả mức khối và core |
| Gỡ lỗi core khó vì sai lệch xuất hiện sâu trong chương trình | Trung bình | Trace theo từng lệnh microcode (P1.5), so tự động |
| Công cụ trên Windows/WSL không ổn định, phiên bản cũ | Trung bình | P0.1 dùng bản mới; chạy toàn bộ luồng trong WSL |
| Verilator 2 trạng thái che lỗi chưa reset | Trung bình | P4.4 Icarus kiểm X |
| Thời gian mô phỏng dài (1600 nhịp + hàng chục nghìn chu kỳ mỗi vector) | Thấp | Verilator đủ nhanh; Icarus chỉ chạy tập nhỏ |
| Spec và RTL lệch nhau dần | Trung bình | Mỗi thay đổi thiết kế sửa spec trước, ghi changelog; P6.1 rà lại |

---

## 7. Quy trình làm việc

1. Thay đổi thiết kế → sửa spec (và decisions nếu cần) → sửa mô hình → sửa RTL. Không sửa RTL trước spec.
2. Mỗi khối là một nhánh hoặc một chuỗi commit riêng; commit khi khối pass kiểm khối.
3. Mọi test chạy được bằng một lệnh script (P0.4) để chạy lại toàn bộ sau mỗi thay đổi.
4. Sau mỗi mốc: cập nhật mục 1 (Hiện trạng) và changelog dưới đây.

---

## 8. Nhật ký thay đổi
| Phiên bản | Ngày | Nội dung |
| :--- | :--- | :--- |
| v0.1 | 2026-12-03 | Bản nháp đầu, dựa trên spec tổng v0.4 và 5 spec khối |
| v0.2 | 2026-12-04 | Chốt tự `CLEAR` sau reset (G0.1, P3.6, P6.3); thêm mục 2.1 giải thích G0.1–G0.6 và đề xuất cho O9, O13, O14 |
| v0.3 | 2026-12-04 | Duyệt G0.1–G0.5; G0.6/P0.1 xong (công cụ đã cài sẵn); sửa lỗi tài liệu sau rà soát FIPS 203 |
| v0.4 | 2026-12-04 | P0.2–P0.4 xong, đạt mốc M0; đường dẫn model chuyển sang `model/` |
| v0.5 | 2026-12-04 | P1.4 theo D36: bộ vector có tên và manifest |
| v0.6 | 2026-12-04 | P1 xong (P1.1–P1.6), đạt mốc M1 (tag `m1`); chốt D37; lệnh `.\scripts\run.ps1 gen` và `model` |
| v0.7 | 2026-12-04 | P2.1, P2.2 xong; xóa khối mẫu `example`; `run_block.sh --neg` |
| v0.8 | 2026-12-04 | P2.3 xong; chốt `L_MM = 2` (D38) |
| v0.9 | 2026-12-04 | P2.4 xong, cổng D26 đạt |
| v0.10 | 2026-12-04 | Đạt mốc M2 (tag `m2`): Icarus, sv2v, Yosys cho P2.2–P2.4; P2.5, P2.6 xong |
| v0.11 | 2026-12-04 | P2.7–P2.9 xong; P2 xong, đạt mốc M3 (tag `m3`) |
| v0.12 | 2026-12-04 | Thêm mục "Tồn đọng tối ưu" (làm sau P5, theo D25): OPT1 cho `codec` |
| v0.13 | 2026-12-04 | P3.1–P3.3 xong: top, testbench core, 100% ACVP |
| v0.14 | 2026-12-04 | P3.4–P3.6 xong; P3 xong, đạt mốc M4 (tag `m4`) |
| v0.15 | 2026-12-04 | P4.1–P4.4, P4.6 xong; P4.5 không chạy theo quyết định người dùng |
| v0.16 | 2026-12-04 | P5 xong (`syn/report.md`), đạt mốc M5 (tag `m5`, trừ P4.5); đính chính đường dài nhất (ở `poly_alu`, không ở `codec`); thêm đề xuất OPT2 |
| v0.17 | 2026-12-05 | Số tổng hợp chính thức chuyển sang FreePDK45 / Nangate45 (`scripts/run_synpdk.sh`), thay số Yosys generic |
| v0.18 | 2026-12-16 | Thêm OPT3 (tối ưu chuỗi sinh Â, 6 bước); OPT3.1 xong. Sửa số bài ở P5.3 (2 148, không phải 2 735) |
| v0.19 | 2026-12-16 | OPT3 xong (tag `m6` sau OPT3.3, `m7` bản cuối): OPT3.1–3.4 và 3.6 làm, OPT3.5 (Keccak 2 vòng/chu kỳ, D43) làm rồi **bỏ** vì tốn 22 856 µm² ở `keccak` mà chỉ bớt 444 chu kỳ KeyGen. KeyGen 10 777 → 8 107, Encaps 11 453 → 8 768, Decaps 14 649 → 11 964 (−24,8 / −23,4 / −18,3 %); logic 98 725 → 139 699 µm² (+41,5 %), đường dài nhất 3,217 → 3,306 ns. KeyGen đổi slot ê/t̂ sang parity 1 (D42); chương trình 317 → 219 lệnh (D44). Thêm mỏ neo so với công trình đối chiếu trên Nangate45 (`syn/anchor_ref.md`, `scripts/run_synpdkref.sh`, `scripts/hier_area.py`): họ nhanh hơn 2,75× về thời gian KeyGen, logic lớn hơn 3,3× |
| v0.20 | 2026-12-16 | OPT2 xong (D45): `L_MM` 2 → 3, thêm thanh ghi đầu vào `mmul`. Chu kỳ nhỏ nhất 3,306 → 2,969 ns, KeyGen 8 107 → 8 195 chu kỳ (số liệu ở `syn/report.md` mục 2.8). Thử nhân bản `pc0.p` không có lợi, đã bỏ |
| v0.21 | 2026-12-17 | OPT1 xong (D46): `codec` `BUF` 80 → 176 bit (giải mã vẫn 80), thanh ghi sau Compress. KeyGen 8 195 → 7 082, Encaps 8 876 → 8 422, Decaps 12 116 → 11 663 chu kỳ; đường dài nhất 2,969 → 2,611 ns; logic 177,5 → 180,5 kGE (`syn/report.md` mục 2.9) |
| v0.22 | 2026-12-17 | Thêm OPT4 (xung nhịp và NTT radix-4). OPT4.1 xong (D47): cổng RAM của `poly_alu` có thanh ghi; 2,611 → 2,179 ns, KeyGen 7 178 chu kỳ |
| v0.23 | 2026-12-17 | OPT4.2, OPT4.3 xong (D48, D49): NTT radix-4, thanh ghi toán hạng BaseMul. KeyGen 6 242, Encaps 7 315, Decaps 9 979 chu kỳ; 2,265 ns; thời gian KeyGen 14,14 µs (`syn/report.md` mục 2.11) |
| v0.24 | 2026-12-17 | OPT4.4 xong (D50, bước A + B): 2,027 ns, số chu kỳ không đổi, thời gian KeyGen 12,65 µs (`syn/report.md` mục 2.12) |
| v0.25 | 2026-12-17 | OPT4.5 xong (D51, sampler 9 B): KeyGen 5 740, Encaps 6 814, Decaps 9 478 chu kỳ; 2,026 ns; thời gian KeyGen 11,63 µs (`syn/report.md` mục 2.13) |
| v0.26 | 2026-12-17 | OPT4.6 xong (D52, D53): KeyGen 5 320, Encaps 6 394, Decaps 8 943 chu kỳ; 1,863 ns; thời gian KeyGen 9,91 µs (`syn/report.md` mục 2.14) |
| v0.27 | 2026-12-17 | OPT4.7 xong (D54): 1,787 ns; KeyGen 5 332, Encaps 6 404, Decaps 8 961 chu kỳ; thời gian KeyGen 9,53 µs (`syn/report.md` mục 2.15) |
| v0.28 | 2026-12-17 | OPT4.8 xong (D55): `CLEAR` 17 chu kỳ; KeyGen 4 836, Encaps 5 908, Decaps 8 465; 1,691 ns; thời gian KeyGen 8,18 µs (`syn/report.md` mục 2.16) |
