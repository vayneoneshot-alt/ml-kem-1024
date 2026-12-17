# ML-KEM-1024 — Nhật ký lựa chọn thiết kế (bản nháp cho spec)

> **Mục đích:** ghi lại các lựa chọn thiết kế và lý do, làm nguyên liệu để viết spec RTL.  
> **Quy ước trạng thái:** `ĐÃ CHỌN` = đã quyết định · `CHƯA QUYẾT` = còn mở · `ĐỀ XUẤT` = có gợi ý nhưng chưa chốt.  
> **Cơ sở lý thuyết:** `ML-KEM-1024_01_KeyGen.md`, `ML-KEM-1024_02_Encaps.md`, `ML-KEM-1024_03_Decaps.md`, FIPS 203 (`01_NIST_FIPS203.pdf`).  
> **Cập nhật lần cuối:** 2026-12-05

---

## 1. Mục tiêu hiện tại

| Mục | Nội dung |
| :--- | :--- |
| Mục tiêu giai đoạn này | Thiết kế **một core ML-KEM-1024 hoạt động đúng chức năng** (KeyGen, Encaps, Decaps đúng FIPS 203) |
| Tiêu chí "đúng" | Đầu ra khớp bit-by-bit với golden model và vector NIST (ACVP), Wycheproof |
| Ngoài phạm vi (trước mắt) | Tối ưu tốc độ/diện tích, chống kênh kề (masking, shuffling), phát hiện lỗi, tích hợp SoC, ML-KEM-512/768 |
| Golden model | `golden_model/kyber-py` (đã pass ACVP và Wycheproof ML-KEM-1024) và `model/run_vector_1024.py` |

> Các mục "ngoài phạm vi" chỉ là hoãn lại, chưa loại bỏ (xem mục 6).

---

## 2. Tổng hợp nhanh các lựa chọn đã chốt

| # | Hạng mục | Lựa chọn |
| :---: | :--- | :--- |
| D1 | Giao diện host | Luồng valid/ready 32 bit |
| D2 | Mức tích hợp | Full hardware |
| D3 | Điều khiển | Microcoded sequencer |
| D4 | Phạm vi tham số | Chỉ ML-KEM-1024 |
| D5 | Nền tảng | Chỉ mô phỏng + tổng hợp logic (Yosys; số chính thức với Nangate45) |
| D6 | Keccak | Một lõi dùng chung cho G, H, J, PRF, XOF |
| D7 | Keccak tốc độ | 1 vòng/chu kỳ (24 chu kỳ/permutation); D43 thử 2 vòng/chu kỳ rồi bỏ |
| D8 | Butterfly | 4 butterfly unit (kiểm độc lập trước khi ghép, xem D26) |
| D9 | Rút gọn mod q | Barrett |
| D10 | Sinh Â | On-the-fly (SampleNTT đổ thẳng vào BaseMul) |
| D11 | Bộ nhớ đa thức | Mô hình RAM hành vi |
| D12 | Tổ chức bộ nhớ | 4 hệ số/word (48 bit), 2 bank, mỗi bank 1 cổng đọc + 1 cổng ghi, bank = XOR bit địa chỉ |
| D13 | ALU đa thức | Một datapath dùng chung cho NTT/INTT/BaseMul/cộng/trừ |
| D14 | Nguồn ngẫu nhiên | Host đưa `d`, `z`, `m` vào qua luồng |
| D15 | Kiểm tra đầu vào | Core luôn tự kiểm tra (`ek` modulus, `dk` hash) |
| D16 | Thứ tự luồng | Theo FIPS 203 |
| D17 | Xử lý lỗi đầu vào | Nhận hết luồng vào rồi báo lỗi |
| D18 | HDL | SystemVerilog tổng hợp được |
| D19 | Clock/reset | 1 clock, reset đồng bộ mức thấp (`rst_n`) |
| D20 | Mô phỏng | Verilator |
| D21 | Testbench | SystemVerilog đọc file vector do Python sinh |
| D22 | Xóa trạng thái | Xóa toàn bộ sau mỗi phép toán (kể cả khi lỗi) |
| D23 | Hằng thời gian | Bắt buộc cho dữ liệu bí mật |
| D24 | So sánh `c`/`c'` | Lưu `c` rồi so từng byte |
| D25 | Hiệu năng | Không đặt mục tiêu tần số; ghi lại số chu kỳ làm mốc |
| D26 | Kiểm chứng NTT/ALU | Kiểm khối NTT/ALU (4 butterfly) độc lập với mô hình Python trước khi ghép vào core |
| D27 | Mã `op`/`status` | `op` 3 bit (0/1/2 = KeyGen/Encaps/Decaps); `status` 3 bit (0 OK, 1 `ek` sai, 2 `dk` sai, 3 op sai, 4 dành riêng) |
| D28 | SampleNTT | Không giới hạn vòng lặp (theo khuyến nghị FIPS 203 Appendix B) |
| D29 | Giao thức điều khiển | `start` khi busy bị bỏ qua; `done` là xung 1 chu kỳ; `status` giữ đến `done` kế tiếp; luồng có ngắt quãng và backpressure |
| D30 | Abort/reset | Không có abort; chỉ dừng bằng `rst_n`; sau lỗi nhận op mới ngay; sau reset core tự xóa hai RAM rồi mới nhận op |
| D31 | Tổng hợp | sv2v + Yosys |
| D32 | Kiểm X | Thêm Icarus Verilog (4 trạng thái) cho tập vector nhỏ |
| D33 | Hình thức kiểm chứng | Lint Verilator, assertion SV, đo coverage, mutation test (đều bắt buộc) |
| D34 | Chuẩn bị dự án | Mô hình Python cho microcode + assembler; git repo cho dự án RTL |
| D35 | Tài liệu spec | Tiếng Việt (giữ thuật ngữ tiếng Anh); 1 spec tổng + spec riêng từng khối |
| D36 | Bộ vector | Một thư mục `vectors/`, chia bộ có tên (`smoke`, `basic`, `edge`, `fault`, `random`, `regression`, `block/*`), có manifest |
| D37 | `ek` trong `dk` có hệ số ≥ q | Theo FIPS 203: Decaps chỉ kiểm hash, lấy mod q, trả khóa với `status = 0` (không kiểm modulus như kyber-py) |
| D38 | Độ trễ bộ nhân `L_MM` | 2 tầng thanh ghi (sau `a·b` và sau `t`); chọn theo số liệu tổng hợp P2.3. **Thay bằng D45 (3 tầng)** |
| D45 | Độ trễ bộ nhân `L_MM` = 3 (OPT2) | Thêm thanh ghi đầu vào `(a, b)` của `mmul` để cắt đường tổng hợp dài nhất |

---

## 3. Chi tiết từng lựa chọn

### D1. Giao diện host: luồng valid/ready 32 bit — `ĐÃ CHỌN`

**Lựa chọn:** lõi giao tiếp qua luồng dữ liệu **32 bit, bắt tay valid/ready** (một luồng vào, một luồng ra), cộng vài tín hiệu điều khiển. Không dùng bus SoC ở giai đoạn này.

**Lý do:**
- Đơn giản, dễ viết testbench, đủ để kiểm chứng bằng vector.
- Mọi độ dài vào/ra của ML-KEM-1024 đều chia hết cho 4 byte, nên không cần xử lý byte lẻ.
- Giữ lõi tách khỏi bus: sau này bọc bridge AHB-Lite/AXI-Lite bên ngoài mà không sửa lõi.

**Phương án đã cân nhắc:** bus SoC ngay từ đầu (chỉ cần khi nhúng vào SoC; Adams Bridge dùng AHB-Lite vì nằm trong Caliptra), luồng 8 bit (quá nhiều nhịp), luồng 64 bit (đóng/mở gói phức tạp hơn).

**Quy ước luồng (`ĐỀ XUẤT`, cần xác nhận khi viết spec):**
- Byte `4k+j` của luồng nằm ở bit `[8j+7 : 8j]` của nhịp `k` (little-endian trong nhịp).
- Một nhịp được truyền khi `valid && ready` ở cạnh lên clock.
- Tín hiệu điều khiển tối thiểu: `start`, `op`, `busy`, `done`, `status`.

### D2. Mức tích hợp: Full hardware — `ĐÃ CHỌN`
Lõi tự chạy trọn KeyGen, Encaps, Decaps (kể cả phép băm, sampling, NTT, nén/đóng gói, kiểm tra đầu vào, FO). Không có CPU chạy phần mềm ML-KEM.

### D3. Điều khiển: Microcoded sequencer — `ĐÃ CHỌN`
ROM chương trình + sequencer đọc/giải mã lệnh, điều phối các khối chức năng.
- **Lý do:** chương trình viết và kiểm trên mô hình Python trước khi chạy RTL, tách kiểm thử thuật toán khỏi kiểm thử phần cứng; sửa luồng hoặc chèn bước kiểm tra chỉ cần đổi chương trình. Adams Bridge cũng dùng cách này.
- **Hệ quả:** cần định nghĩa tập lệnh (opcode, định dạng word, độ rộng ROM) — xem O1.

### D4. Phạm vi tham số: chỉ ML-KEM-1024 — `ĐÃ CHỌN`
Tham số cố định: $n=256$, $q=3329$, $k=4$, $\eta_1=\eta_2=2$, $d_u=11$, $d_v=5$. Chỉ cần sampler `CBD_2`, codec cho $d \in \{1, 5, 11, 12\}$.

### D5. Nền tảng: chỉ mô phỏng + tổng hợp logic — `ĐÃ CHỌN`
Chưa nhắm FPGA/ASIC cụ thể. Ban đầu số liệu tổng hợp là số cell/FF chung của Yosys. **Cập nhật 2026-12-05:** số chính thức là kết quả với thư viện FreePDK45 / Nangate45 (diện tích, tần số ước tính trước layout; chưa có công suất).
- **Hệ quả:** RTL viết trung lập công nghệ (không dùng primitive của FPGA hay macro ASIC).

### D6. Keccak: một lõi dùng chung — `ĐÃ CHỌN`
Một permutation Keccak-f[1600] + một sponge có rate và hậu tố (suffix) cấu hình được, dùng lần lượt cho:

| Hàm | Thuật toán | Rate | Suffix | Độ dài ra |
| :--- | :--- | :---: | :---: | :--- |
| G | SHA3-512 | 72 B | `0x06` | 64 B |
| H | SHA3-256 | 136 B | `0x06` | 32 B |
| J | SHAKE256 | 136 B | `0x1F` | 32 B |
| PRF₂ | SHAKE256 | 136 B | `0x1F` | 128 B |
| XOF | SHAKE128 | 168 B | `0x1F` | Không cố định (đến khi SampleNTT đủ 256 hệ số) |

- **Hệ quả:** các phép băm không chạy song song với nhau. Trong lúc sinh Â on-the-fly, Keccak bận cho XOF nên không thể hấp thụ trước seed kế tiếp.

### D7. Keccak 1 vòng/chu kỳ — `ĐÃ CHỌN` (giữ sau khi thử D43)
24 chu kỳ mỗi permutation. Đường tổ hợp ngắn nhất trong các phương án.

### D8. 4 butterfly unit — `ĐÃ CHỌN`
- **Hệ quả:** mỗi chu kỳ cần đọc 8 hệ số và ghi 8 hệ số; bộ nhớ D12 phải cấp đủ băng thông này. Mỗi tầng NTT xử lý 128 butterfly trong khoảng 32 chu kỳ (chưa tính pipeline).
- **Lưu ý:** đây là chỗ phức tạp nhất về lập lịch bộ nhớ, đặc biệt ở tầng `len = 2` (hai hệ số của một cặp nằm cùng word).
- **Cân nhắc đã làm (B1):** 4 butterfly + sinh Â on-the-fly là tổ hợp phức tạp hơn mức mục tiêu "đúng chức năng" cần. Đã chọn **giữ 4 butterfly** và giảm rủi ro bằng D26 (kiểm khối độc lập trước), thay vì hạ xuống 1–2 butterfly.

### D9. Rút gọn mod q bằng Barrett — `ĐÃ CHỌN`
Hệ số luôn ở dạng thường $[0, q-1]$, khớp trực tiếp với golden model (kyber-py lưu hệ số dạng thường). Bảng zeta dùng giá trị thường $\zeta^{\text{BitRev}_7(i)} \bmod q$.

### D10. Sinh Â on-the-fly — `ĐÃ CHỌN`
SampleNTT đổ hệ số thẳng vào khối BaseMul và cộng dồn; Â không được lưu.
- KeyGen: $\hat{\mathbf{t}}[i] = \sum_j \hat{A}[i][j] \circ \hat{\mathbf{s}}[j] + \hat{\mathbf{e}}[i]$.
- Encaps và tái mã hóa trong Decaps: $\hat{\mathbf{u}}[i] = \sum_j \hat{A}[j][i] \circ \hat{\mathbf{y}}[j]$ (chuyển vị chỉ là đổi thứ tự lặp; seed vẫn là `ρ ‖ j ‖ i` cho ô $\hat{A}[i][j]$).
- **Hệ quả:** cần giao thức giữa SampleNTT và ALU (ALU nhận cặp hệ số theo tốc độ sampler; SampleNTT có tốc độ không đều do rejection).

### D11. Bộ nhớ: mô hình RAM hành vi — `ĐÃ CHỌN`
Một module RAM đồng bộ viết bằng mảng; Yosys generic sẽ tổng hợp thành flip-flop. Sau này có thể thay bằng BRAM/SRAM macro mà không sửa phần còn lại.

### D12. Tổ chức bộ nhớ: 4 hệ số/word, 2 bank × (1R + 1W) — `ĐÃ CHỌN`
*(Đổi từ "2 cổng đọc + 2 cổng ghi trên một RAM" ngày 2026-12-02, lý do bên dưới.)*

- **Word:** 48 bit = 4 hệ số 12 bit. Word `w` của một đa thức chứa `f[4w], f[4w+1], f[4w+2], f[4w+3]` theo đúng chỉ số FIPS 203 (kể cả ở miền NTT). Một đa thức = 64 word.
- **Địa chỉ logic:** `{slot, w}` với `w` 6 bit (0..63).
- **Hai bank, mỗi bank là một RAM hành vi 1 cổng đọc + 1 cổng ghi** (D11). Mỗi chu kỳ đọc tối đa 2 word và ghi tối đa 2 word (mỗi bank 1 đọc + 1 ghi), đủ băng thông cho 4 butterfly.
- **Hàm chọn bank:** `bank = parity(slot) XOR parity(w)` (XOR của tất cả các bit địa chỉ). Địa chỉ trong bank = `{slot, w}` bỏ đi một bit (cách cụ thể chốt trong O4).

**Vì sao đổi:**
- RAM có 2 cổng ghi hầu như không có trên FPGA/ASIC thật, nên "RAM hành vi để sau thay macro" (D11) sẽ không thực hiện được với 2R+2W. RAM 1R1W thì có sẵn ở mọi nền tảng.
- Chia bank theo chẵn/lẻ chỉ số word **không dùng được**: ở các tầng NTT `len` = 128…8, hai word ghép cặp cách nhau 32, 16, 8, 4, 2 word (số chẵn) nên rơi cùng bank.

**Đã kiểm (script Python, vét cạn 32 slot):**
- **NTT/INTT không có xung đột bank ở mọi tầng.** Tầng `len ≥ 4`: cặp word $(X, X + \text{len}/4)$ chỉ khác nhau đúng một bit, nên khác bank. Tầng `len = 2`: mỗi chu kỳ đọc 2 word liền nhau $(2m, 2m+1)$, chỉ khác bit 0, nên khác bank. Ghi trả về đúng 2 địa chỉ đã đọc nên cũng khác bank.
- **Phép đọc 2 slot khác nhau cùng chỉ số word** (BaseMul, ADD/SUB, DOT): khác bank **khi và chỉ khi** hai slot có parity khác nhau. 480/992 cặp slot rơi cùng bank.

**Quy tắc kèm theo:**
1. **Cấp phát slot:** hai toán hạng đọc cùng lúc của ADD/SUB/DOT/BaseMul phải ở hai slot có parity khác nhau. Mô hình Python của microcode (D34) kiểm quy tắc này cho mọi chương trình.
2. Nếu không tránh được, khối ALU đọc tuần tự 2 chu kỳ cho mỗi word (chậm hơn nhưng vẫn đúng). Với BaseMul on-the-fly, tốc độ đã bị giới hạn bởi SampleNTT (tối đa khoảng 2 hệ số/chu kỳ) nên mất 2 chu kỳ đọc ít ảnh hưởng.
3. Testbench có assertion báo lỗi khi hai yêu cầu đọc (hoặc hai yêu cầu ghi) cùng chu kỳ rơi vào cùng một bank.
4. Hành vi đọc và ghi cùng địa chỉ trong cùng chu kỳ (đọc giá trị cũ hay mới) phải chốt trong spec (O4).

**Phương án đã cân nhắc và hoãn lại: NTT radix-4 gộp 2 tầng (kiểu Adams Bridge).**
- Adams Bridge dùng SRAM 1R1W, 4 hệ số/địa chỉ, và tổ chức 4 butterfly thành 2 tầng × 2 butterfly trên cùng 4 hệ số (merged-layer, Radix-4). Mỗi chu kỳ chỉ đọc 1 word và ghi 1 word, nên không cần chia bank theo XOR.
- **Không chọn ở giai đoạn này vì:** bố cục hệ số trong word phải khác thứ tự tự nhiên và đổi giữa các lượt; ML-KEM có 7 tầng (số lẻ) nên dư một tầng; chỉ quan sát được kết quả sau mỗi cặp tầng, khó so từng tầng với golden model (D21, D26).
- Là hướng tối ưu cho giai đoạn sau; khi đó chỉ cần đổi khối NTT và bố cục bộ nhớ.

### D13. ALU đa thức dùng chung — `ĐÃ CHỌN`
Một datapath cấu hình lại được:
- Butterfly Cooley–Tukey cho NTT, Gentleman–Sande cho INTT (nhân $128^{-1} = 3303$ ở cuối).
- Base-case multiply cho BaseMul (MultiplyNTTs), kèm cộng dồn.
- Cộng/trừ đa thức theo từng hệ số.
- Dùng chung bộ nhân và Barrett.

### D14. Nguồn ngẫu nhiên: host đưa vào — `ĐÃ CHỌN`
Core thực hiện đúng `ML-KEM.KeyGen_internal(d, z)` và `ML-KEM.Encaps_internal(ek, m)`.
- **Lý do:** tất định, kiểm trực tiếp bằng vector ACVP.
- **Lưu ý theo FIPS 203 (Mục 3.3, 6):** các hàm `*_internal` chỉ dành cho kiểm thử. Spec phải ghi rõ: khi đưa vào sản phẩm, `d`, `z`, `m` phải lấy từ RBG được phê duyệt bên ngoài core.

### D15. Kiểm tra đầu vào: core luôn tự kiểm tra — `ĐÃ CHỌN`
- **Encaps:** modulus check — mọi hệ số 12 bit trong `ek[0:1536]` phải $< q$. (Độ dài cố định theo luồng.)
- **Decaps:** hash check — $H(dk[1536:3104]) = dk[3104:3136]$. (Độ dài `dk` và `c` cố định theo luồng.)
- Sai thì không xuất kết quả, báo `status` lỗi (xem D17, D27).

### D16. Thứ tự luồng theo FIPS 203 — `ĐÃ CHỌN`

| Phép toán | Luồng vào | Luồng ra |
| :--- | :--- | :--- |
| KeyGen | `d ‖ z` (64 B = 16 nhịp) | `ek ‖ dk` (1568 + 3168 = 4736 B = 1184 nhịp) |
| Encaps | `ek ‖ m` (1568 + 32 = 1600 B = 400 nhịp) | `c ‖ K` (1568 + 32 = 1600 B = 400 nhịp) |
| Decaps | `dk ‖ c` (3168 + 1568 = 4736 B = 1184 nhịp) | `K` (32 B = 8 nhịp) |

Mỗi trường giữ đúng thứ tự byte như mảng trong FIPS 203.

### D17. Lỗi đầu vào: nhận hết rồi báo lỗi — `ĐÃ CHỌN`
Khi kiểm tra thất bại, core vẫn đọc đủ số byte vào đã định (bỏ đi), không xuất dữ liệu, rồi báo `done` + `status` lỗi. Host không phải xử lý luồng bị cắt ngang.
- Ví dụ: Encaps với `ek` sai vẫn đọc `m`; Decaps với `dk` sai hash vẫn đọc `c`.

### D18. HDL: SystemVerilog tổng hợp được — `ĐÃ CHỌN`
Dùng package, enum, struct, `always_ff` / `always_comb`.
- **Hệ quả:** Yosys không đọc đầy đủ SystemVerilog; cần **sv2v** chuyển sang Verilog trước, hoặc dùng plugin **yosys-slang**. Đã chọn sv2v (D31).

### D19. Clock/reset: 1 clock, `rst_n` đồng bộ mức thấp — `ĐÃ CHỌN`
- **Lưu ý:** bộ nhớ đa thức thường không reset (để tổng hợp thành RAM); việc xóa dữ liệu thực hiện qua cơ chế D22, không qua reset.
- **Phạm vi reset (chốt khi rà spec tổng v0.2):** `rst_n` reset **mọi flip-flop**, kể cả thanh ghi 32 byte (ρ, σ, z, h, m, K, r, K̄), trạng thái Keccak và các cờ. Chỉ hai RAM (bộ nhớ đa thức, buffer `c`) không reset.

### D20. Mô phỏng: Verilator — `ĐÃ CHỌN`
- **Lưu ý:** Verilator là 2 trạng thái, không thấy X (giá trị chưa khởi tạo). Lỗi do thanh ghi chưa reset có thể bị che. Đã chọn thêm Icarus Verilog để kiểm X (D32).

### D21. Testbench SystemVerilog đọc file vector — `ĐÃ CHỌN`
- Python (kyber-py) sinh file hex: đầu vào, đầu ra kỳ vọng, và **giá trị trung gian** (ρ, σ, $\hat{\mathbf{s}}$, $\hat{\mathbf{t}}$, $\mathbf{u}$, $v$, $w$, ...) để so từng giai đoạn.
- Testbench SystemVerilog đọc file (`$readmemh` / `$fscanf`), đẩy vào luồng, so luồng ra.
- Nguồn vector: ACVP (KeyGen, Encaps, Decaps), Wycheproof, cộng vector tự sinh (ngẫu nhiên, ciphertext bị sửa để thử implicit rejection, `ek`/`dk` sai để thử D15).

### D22. Xóa toàn bộ trạng thái sau mỗi phép toán — `ĐÃ CHỌN`
Sau KeyGen/Encaps/Decaps (kể cả khi kết thúc do lỗi): xóa bộ nhớ đa thức, thanh ghi 32 byte (σ, m, r, K, K̄, z, h, ...), trạng thái Keccak, buffer `c`, và cờ so sánh.
- **Cơ sở:** FIPS 203 Mục 3.3 yêu cầu hủy dữ liệu trung gian khi không còn cần; cờ implicit-reject phải hủy trước khi Decaps kết thúc và không được xuất ra ngoài.
- Cơ chế cụ thể: O5 (mục 5).

### D23. Hằng thời gian cho dữ liệu bí mật — `ĐÃ CHỌN`
- Decaps luôn chạy đủ: giải mã, tái mã hóa, tính cả $K'$ và $\bar{K} = J(z \| c)$, so sánh, rồi **chọn bằng mux**. Số chu kỳ không phụ thuộc $c = c'$ hay không.
- Không rẽ nhánh microcode theo dữ liệu bí mật.
- **Được phép thay đổi thời gian:** SampleNTT (phụ thuộc ρ, công khai) và đường lỗi do kiểm tra đầu vào (phụ thuộc dữ liệu công khai/kiểm tra định dạng).

### D24. So sánh `c`/`c'`: lưu `c` rồi so từng byte — `ĐÃ CHỌN`
- Decaps lưu nguyên 1568 byte `c` khi nhận.
- Khi tái mã hóa, `c'` được đóng gói từng byte và so với `c` đã lưu; cờ khác nhau được cộng dồn (OR), không dừng sớm.
- $\bar{K} = J(z \| c)$ tính **trong lúc `c` đang vào**: lúc đó Keccak đã xong `H(ek)` và đang rảnh, nên hấp thụ `z` rồi từng nhịp của `c` (xem mục 4). Buffer `c` chỉ dùng để so với `c'`.
- **Hệ quả:** cần một buffer 1568 byte. 1568 byte không chia gọn thành word 48 bit (≈ 261,3 word), nên đề xuất RAM riêng **392 × 32 bit** khớp nhịp luồng (O4).
- **Hệ quả tốt:** vì so `c` bằng bản đã lưu, Decaps không cần giữ $\mathbf{u}'$ sau khi giải mã; NTT của $\mathbf{u}'$ làm tại chỗ được, tiết kiệm 4 slot.

### D25. Hiệu năng: không đặt mục tiêu — `ĐÃ CHỌN`
Ưu tiên đúng chức năng. Ghi lại số chu kỳ mỗi phép toán và tần số ước lượng (OpenSTA với Nangate45, trước layout) làm mốc so sánh cho giai đoạn tối ưu.

### D26. Kiểm chứng NTT/ALU độc lập trước khi ghép — `ĐÃ CHỌN`
Bù cho độ phức tạp của D8 + D10 + D12:
- Viết mô hình Python mô phỏng **đúng lịch đọc/ghi** của khối NTT/ALU 4 butterfly với 2 bank (thứ tự word, độ trễ pipeline, hàm chọn bank), và đối chiếu kết quả với `kyber-py` (NTT, NTT⁻¹, MultiplyNTTs).
- Khối RTL NTT/ALU có testbench riêng: NTT, INTT, BaseMul, ADD/SUB trên đa thức ngẫu nhiên và giá trị biên (0, q−1), so với mô hình Python, cộng assertion xung đột bank.
- Chỉ ghép vào core khi khối này qua hết kiểm tra.

### D27. Mã `op` và `status` — `ĐÃ CHỌN`
| `op` (3 bit) | Phép toán |
| :---: | :--- |
| `0` | KeyGen (`KeyGen_internal(d, z)`) |
| `1` | Encaps (`Encaps_internal(ek, m)`) |
| `2` | Decaps |
| `3`–`7` | Không hợp lệ → `status = 3` |

| `status` (3 bit) | Ý nghĩa |
| :---: | :--- |
| `0` | OK |
| `1` | `ek` không hợp lệ (modulus check, Encaps) |
| `2` | `dk` không hợp lệ (hash check, Decaps) |
| `3` | `op` không hợp lệ |
| `4` | Dành riêng (giới hạn SampleNTT — không dùng vì D28) |
| `5`–`7` | Dành riêng |

- **Ràng buộc:** `status` không phân biệt Decaps "chấp nhận" hay "từ chối ngầm" — cả hai đều là `0`.
- Với `op` không hợp lệ: không đọc luồng vào (không biết độ dài), báo `done` + `status = 3` ngay.

### D28. SampleNTT không giới hạn vòng lặp — `ĐÃ CHỌN`
Đúng khuyến nghị FIPS 203 Appendix B. Không có đường lỗi riêng cho SampleNTT.
- **Ghi chú cho spec:** về lý thuyết thời gian SampleNTT không bị chặn trên; xác suất vượt 280 vòng lặp là $2^{-261}$, coi như không xảy ra. Thời gian SampleNTT phụ thuộc ρ (công khai) nên không vi phạm D23.

### D29. Giao thức điều khiển và luồng — `ĐÃ CHỌN`
- **`start`:** chỉ được nhận khi core rảnh (`busy = 0`); `start` lúc `busy = 1` bị **bỏ qua**. `op` được chốt ở chu kỳ nhận `start`.
- **`busy`:** lên 1 từ chu kỳ sau khi nhận `start` đến khi phát `done`.
- **`done`:** **xung 1 chu kỳ** khi phép toán kết thúc (kể cả kết thúc do lỗi), sau khi đã xóa trạng thái (D22).
- **`status`:** cập nhật ở chu kỳ `done`, **giữ nguyên suốt op kế tiếp và chỉ đổi ở chu kỳ `done` của op đó** (làm rõ khi rà spec tổng v0.2; bản trước ghi "giữ đến `start` kế tiếp" nhưng không nói giá trị sau đó). Sau `rst_n`, `status = 0`.
- **Op không hợp lệ:** thời gian cố định, `done` ở chu kỳ thứ 2 sau chu kỳ nhận `start`.
- **Luồng vào:** host được phép hạ `in_valid` giữa chừng (ngắt quãng); core điều khiển `in_ready` và **bắt buộc** có backpressure (mục 4, ý 7).
- **Luồng ra:** core chịu `out_ready = 0` từ host (backpressure), giữ nguyên dữ liệu cho tới khi được nhận.

### D30. Không có abort; không cần reset sau lỗi — `ĐÃ CHỌN`
- Phép toán chỉ dừng giữa chừng bằng `rst_n`.
- Sau khi báo lỗi, core đã tự xóa trạng thái (D22) và nhận `start` mới ngay, không cần reset.
- **Sau `rst_n` (chốt 2026-12-04):** hai RAM không reset (D19) có thể còn dữ liệu bí mật, nên core tự chạy trình tự `CLEAR` (513 chu kỳ, từ D55 là 17; `busy = 1`) sau khi thả `rst_n`, trước khi nhận `start`. Lý do: FIPS 203 Mục 3.3 bắt buộc hủy dữ liệu trung gian; không đẩy trách nhiệm này cho hệ thống bao quanh.

### D31. Tổng hợp: sv2v + Yosys — `ĐÃ CHỌN`
- RTL SystemVerilog → sv2v → Verilog → Yosys. Bản generic dùng để kiểm nhanh latch và bộ nhớ suy ra; số báo cáo lấy từ ánh xạ Nangate45 (D5).
- **Kiểm tương đương:** chạy lại bộ vector trên file Verilog do sv2v sinh ra trước khi tin số liệu tổng hợp.

### D32. Kiểm X: thêm Icarus Verilog — `ĐÃ CHỌN`
- Verilator chạy hồi quy chính (khối lượng lớn); Icarus Verilog (4 trạng thái) chạy tập vector nhỏ cho mỗi op để bắt X.
- **Ghi chú:** Icarus hỗ trợ SystemVerilog hạn chế; nếu không đọc được RTL gốc thì chạy trên bản Verilog sinh bởi sv2v (D31).

### D33. Hình thức kiểm chứng bắt buộc — `ĐÃ CHỌN`
1. **Lint:** `verilator --lint-only -Wall` sạch, hoặc mỗi cảnh báo còn lại được giải thích.
2. **Assertion SystemVerilog:** giao thức valid/ready, xung đột bank (D12), hệ số luôn $< q$ trong bộ nhớ, quy tắc microcode.
3. **Coverage:** đo bằng `verilator --coverage` (line/toggle), báo cáo phần RTL chưa được vector chạm tới.
4. **Mutation test:** cố ý chèn lỗi vào RTL để chứng minh testbench bắt được.

### D34. Chuẩn bị dự án: mô hình Python microcode + git — `ĐÃ CHỌN`
- **Mô hình Python của tập lệnh + assembler:** chạy chương trình microcode trên mô hình (dùng các hàm đã kiểm với kyber-py) và phải pass vector trước khi chạy RTL; kiểm quy tắc parity slot (D12) cho mọi chương trình.
- **git:** khởi tạo git repo cho thư mục dự án RTL.

### D35. Tài liệu spec — `ĐÃ CHỌN`
- **Ngôn ngữ:** tiếng Việt; tên tín hiệu, module và thuật ngữ (butterfly, sponge, valid/ready...) giữ tiếng Anh.
- **Cấu trúc:** 1 spec kiến trúc tổng thể (giao diện, sơ đồ khối, luồng từng op, yêu cầu) + các spec vi kiến trúc riêng cho từng khối (Keccak, sampler, NTT/ALU, codec, bộ nhớ, microcode).

### D36. Tổ chức bộ vector kiểm thử — `ĐÃ CHỌN` (2026-12-04)
Mọi kiểm thử lấy vector từ `vectors/` theo tên bộ, nguồn và mã SHA-256 ghi trong `vectors/MANIFEST.md`, file không sửa tay. Chi tiết: spec tổng mục 10.3.
- **Lý do:** kết quả lặp lại được, biết mỗi lần chạy đã kiểm gì, không phụ thuộc file rải rác ngoài repo.

### D37. Decaps với `ek` trong `dk` có hệ số ≥ q — `ĐÃ CHỌN` (2026-12-04)
Trường hợp: phần `ek` bên trong `dk` có hệ số 12 bit ≥ q nhưng `h = H(ek)` vẫn khớp (KeyGen không bao giờ sinh ra; chỉ có khi `dk` bị sửa có chủ ý).
- **Chọn:** làm đúng FIPS 203 mục 7.3: chỉ kiểm độ dài và hash. `ByteDecode_12` lấy mod q, Decaps chạy hết và trả `K'` hoặc `K̄`, `status = 0`. Microcode giữ `chk = 0` cho cả 8 lệnh `DEC12` của Decaps.
- **Không chọn:** từ chối với `status = 2` như kyber-py (hàm mã hóa lại của kyber-py kiểm modulus). Đó là kiểm tra FIPS 203 không yêu cầu; mục tiêu dự án là đúng FIPS 203 từng bit.
- **Kiểm chứng:** hai bài `fault-dkek-*` (bộ `fault`), đáp án tính theo FIPS 203 bằng `model/golden.py` (`decaps_fips`); hàm này được kiểm bằng kyber-py trên mọi `dk` hợp lệ.

### D38. Độ trễ bộ nhân mod q `L_MM` = 2 — `ĐÃ CHỌN` (2026-12-04)
`L_MM` là số tầng thanh ghi trong `mmul` (spec NTT/ALU mục 3.2), cũng là độ trễ của `bf_unit`.
- **Chọn:** `L_MM = 2`, thanh ghi sau `x = a·b` và sau `t = (x·5039) >> 24`. Đặt trong `mk_pkg` (`L_MM`).
- **Lý do:** số liệu P2.3 (Yosys, cổng logic chung): độ sâu một làn `bf_unit` 107 / 71 / 42 tầng với `L_MM` = 0 / 1 / 2, tức đường dài nhất ngắn đi khoảng 2,5 lần so với 0. Cái giá: thêm 176 / 216 / 304 chu kỳ cho KeyGen / Encaps / Decaps so với `L_MM = 0` và 300 flip-flop cho 4 làn.
- **Không chọn:** `L_MM = 1` (thanh ghi sau `a·b` để lại hai phép nhân phía sau, chia không đều); `L_MM = 0` (cả chuỗi Barrett cộng đọc RAM trong một chu kỳ).
- **Hệ quả:** `L_BF = 4`; NTT 245, NTT⁻¹ 312 chu kỳ; `L_BMW = 8` (BMM 135 chu kỳ). Đo lại clock thực ở P5.

### D39. FIFO byte của `sample_ntt` 12 byte — `ĐÃ CHỌN` (2026-12-16, OPT3.1)
- **Chọn:** `BB` 12 byte (`BB_N` trong `mk_sample_ntt`), nhận 4 byte khi `bcnt ≤ 8`.
- **Lý do:** với 8 byte và `bcnt ≤ 4`, số byte trong FIFO đi theo vòng 4 → 5 → 2 → 6 → 3, nên cứ 5 chu kỳ có 1 chu kỳ chỉ còn 2 byte, không tách được: sampler chạy 2,4 byte/chu kỳ thay vì 3. Mô hình `model/xof_cycle.py` dự đoán và RTL đo đúng: `BMS` trung bình bộ `basic` 4 431,1 → 3 770,4 (KeyGen), bớt khoảng 661 chu kỳ mỗi phép. Giá: 32 flip-flop.
- **Hệ quả:** sampler có thể đọc thừa tối đa 2 word XOF (trước là 1); phần thừa bị bỏ, Keccak vẫn ở `SQUEEZE`, microcode `KINIT` cho phiên sau. Thời gian vẫn chỉ phụ thuộc ρ (công khai).

### D40. `sample_ntt` tách 2 nhóm 3 byte mỗi chu kỳ — `ĐÃ CHỌN` (2026-12-16, OPT3.2)
- **Chọn:** tách tối đa 2 nhóm (6 byte, 4 ứng viên) mỗi chu kỳ; FIFO hệ số `CF` 12. Số nhóm `ng` là số lớn nhất ≤ 2 sao cho đủ byte và `CF` còn chỗ cho 2·`ng` hệ số; ứng viên nhận theo thứ tự, dừng ở hệ số thứ 256.
- **Lý do:** sau D39, sampler 3 byte/chu kỳ là nút cổ chai của `BMS`. Với 2 nhóm, sampler nhanh hơn luồng vào 4 byte/chu kỳ của Keccak. Mô hình và RTL: `BMS` KeyGen 3 770,4 → 3 303,2, bớt thêm khoảng 467 chu kỳ mỗi phép.
- **Hệ quả:** thêm 2 bộ so sánh 12 bit và mạng dồn hệ số vào `CF` (0–4 hệ số mỗi chu kỳ). Nút cổ chai chuyển sang tốc độ vắt của Keccak (4 byte/chu kỳ, dừng 24 chu kỳ mỗi block).

### D41. Đệm block vắt trong `keccak` — `ĐÃ CHỌN` (2026-12-16, OPT3.3)
- **Chọn:** thanh ghi dịch `sqb` 1344 bit (rate lớn nhất, 42 word). Khi một block sẵn sàng, phần rate được chép vào `sqb` và Keccak hoán vị block sau ngay (hoán vị nền); `sq_data` là 32 bit thấp của `sqb`. Áp dụng cho mọi chế độ.
- **Lý do:** trước đây Keccak chỉ hoán vị khi đã vắt hết 42 word, nên mỗi block của XOF tốn thời gian vắt cộng 24 chu kỳ nối tiếp. Đệm giấu hoán vị sau thời gian đọc. Mô hình chọn phương án này trước Keccak 2 vòng vì lợi hơn khi làm riêng (738 so với 577 chu kỳ trên RTL gốc) và tốn ít logic hơn. Mô hình và RTL: `BMS` KeyGen 3 303,2 → 2 607,0.
- **Hệ quả:** thêm 1 351 flip-flop (đệm + đếm + cờ). Đệm chứa dữ liệu trung gian (kể cả đầu ra G, J, PRF) nên được xóa bởi `rst_n`, `clr`, `init` như `A` (K4); testbench core kiểm đệm bằng 0 sau mỗi phép (S7). Đầu ra đọc thẳng từ bit thấp của thanh ghi dịch nên bỏ được mux đọc word của trạng thái ở chiều vắt. Thời gian chỉ phụ thuộc độ dài và nhịp (D23).

### D42. BMS 1 word/chu kỳ: vắt 64 bit, sampler 8 byte vào, `poly_alu` 8 làn — `ĐÃ CHỌN` (2026-12-16, OPT3.4)
- **Chọn:** (1) Keccak có thêm cổng vắt 64 bit (`sq_hi`, `sq_two_ok`, `sq_two`), chỉ `sample_ntt` dùng; (2) `sample_ntt` nhận 8 byte một lần, FIFO byte 16; (3) `poly_alu` có thêm 4 làn `bf_unit` chỉ dùng cho BMS, làm cả hai cặp base-case của một word cùng lúc, nên BMS nhận 1 word/chu kỳ; BMM giữ 2 chu kỳ/word. (4) BMS đọc `g[w]` và `dst[w]` cùng chu kỳ qua hai cổng, nên `dst`, `g` phải khác parity (A4, MC4); KeyGen chuyển ê/t̂ sang slot 1, 2, 4, 7 (`TK`), các slot này KeyGen chưa dùng.
- **Lý do:** sau D41, mỗi đa thức của Â bị chặn ở 128 chu kỳ của BaseMul (2 chu kỳ/word) và 4 byte/chu kỳ của luồng vắt. Mô hình `xof_cycle.py` cho thấy phải nâng cả ba thì mới lợi: chỉ nâng ALU thì Keccak chặn, chỉ nâng Keccak thì ALU chặn.
- **Phương án bị loại:** giữ bản đồ slot cũ và đọc `dst[w]` trễ một chu kỳ, cùng lúc với `g[w+1]`. Cách này sai, vì `bank = parity(slot) XOR parity(w)` nên `w` và `w + 1` cùng parity khoảng một nửa số lần; `alu_cycle.py` bắt xung đột bank ngay. Phương án lịch đọc thay đổi theo từng word thì được nhưng phức tạp, không làm.
- **Kết quả:** mô hình và RTL cùng cho `BMS` KeyGen 2 607,0 → 2 103,3 chu kỳ (`done` của BMS ở `c0 + 8`, sớm hơn BMM 1 chu kỳ). KeyGen trung bình 8 944 → 8 443.
- **Hệ quả:** thêm 4 `bf_unit` (mỗi làn có một bộ nhân), các thanh ghi `P0..P2, c0, c1` của cặp 1, FIFO byte 16. Bản đồ slot KeyGen đổi (spec Ctrl/Mem A.3); Encaps/Decaps không đổi. Thời gian BMS vẫn chỉ phụ thuộc ρ (công khai, D23).

### D43. Keccak 2 vòng/chu kỳ — `ĐÃ BỎ` (2026-12-16, OPT3.5; làm, kiểm xong rồi quay lại D7)
- **Chọn:** mỗi chu kỳ tính hai vòng Keccak-f nối tiếp (`Rnd(Rnd(A, 2r), 2r + 1)`), hoán vị 12 chu kỳ; `rnd` đếm 0..11, hằng vòng lấy theo `2r` và `2r + 1`.
- **Lý do:** sau D42, sinh Â bị chặn bởi Keccak: đệm 42 word cạn sau 21 chu kỳ khi lấy 2 word/chu kỳ, phải chờ hoán vị nền 24 chu kỳ. Hai vòng/chu kỳ giấu hết thời gian hoán vị sau thời gian đọc đệm. Mô hình và RTL: `BMS` KeyGen 2 103,3 → 1 911,3. Hoán vị nhanh hơn còn rút ngắn CBD (PRF), G, H, J: KeyGen 8 443 → 7 999, đường lỗi `ek` 1 225 → 1 081.
- **Hệ quả:** logic vòng tăng gấp đôi (bản thứ hai của θ, ρ, π, χ, ι) và đường tổ hợp dài gấp đôi trong `keccak`; đường găng và diện tích đo lại ở mốc sau OPT3.6. D7 chọn 1 vòng vì "đường ngắn nhất"; theo đo ở `m6`, đường găng nằm ở `poly_alu` (khoảng 3,2 ns) nên còn chỗ cho Keccak dài hơn. Thời gian vẫn chỉ phụ thuộc độ dài và nhịp (D23).
- **Bỏ (2026-12-16, sau mốc tổng hợp):** RTL đúng và khớp mô hình, nhưng tổng hợp cho `keccak` tăng thêm **22 856 µm²** (82 714 so với 59 859; `syn/report.md` mục 2.6; ước tính ban đầu "khoảng 30 000" cao hơn thực tế) mà chỉ bớt 444 chu kỳ KeyGen (8 107 → 7 663 khi có `SEED`). Người duyệt chọn giữ 1 vòng/chu kỳ. Lịch sử: commit `0430a67` làm, commit sau đó bỏ.

### D44. Lệnh gộp `SEED` — `ĐÃ CHỌN` (2026-12-16, OPT3.6)
- **Chọn:** `KINIT` có thêm cờ `seed` và các trường `reg`, `imm`, `nb`. Khi `seed = 1`, cùng xung `init` Keccak nạp thẳng trạng thái sau khi hấp thụ và pad `REG(reg) ‖ imm[0..nb−1]` (32 + nb byte, gọn trong 1 block), rồi hoán vị ngay chu kỳ sau. `regfile` có thêm cổng đọc rộng 256 bit. Mọi phiên PRF (CBD) và XOF (BMS) dùng lệnh này.
- **Lý do:** mỗi phiên PRF/XOF trước đây tốn 3 lệnh (`KINIT`, `MOVE REG → KECCAK` 8 nhịp, `KIMM`), khoảng 2 + 10 + 4 chu kỳ trước khi Keccak bắt đầu hoán vị. Cả lõi có 24 phiên như vậy ở KeyGen, 25 ở Encaps/Decaps. Mô hình cho chuỗi sinh Â bớt 224 chu kỳ mỗi phép; tính cả PRF, RTL bớt 336 (KeyGen 7 999 → 7 663).
- **Vì sao không thêm opcode:** 16 mã của trường `opc` 4 bit đã dùng hết. `SEED` về nghĩa là một dạng khởi tạo Keccak nên đặt vào `KINIT` là tự nhiên; `kmode` chuyển từ `[1:0]` sang `[19:18]` để `imm`, `nb` giữ cùng vị trí với `KIMM` (ctrl dùng chung mạch giải mã).
- **Đã cân nhắc và bỏ: nạp trước (prefetch) seed của đa thức sau khi BMS đang chạy.** Mô hình cho lợi khoảng 135 chu kỳ, ít hơn `SEED`, mà cần ctrl chạy chồng lệnh.
- **Hệ quả:** thêm mux 8:1 rộng 256 bit ở `regfile` và mạch tạo trạng thái seed ở `keccak` (hằng theo `kmode`, `nb`). Chương trình 317 → 219 lệnh. Assembler coi `SEED` là init + hấp thụ xong (MC5 giữ nguyên). Thời gian không phụ thuộc dữ liệu (D23).

### D45. Độ trễ bộ nhân `L_MM` = 3 (OPT2) — `ĐÃ CHỌN` (2026-12-16, thay D38)
- **Chọn:** `L_MM = 3`: `mmul` có thêm thanh ghi ở đầu vào `(a, b)` (`LAT = 3`), sau đó như `LAT = 2`. `L_BF = 5`, `L_BMW = 10`. Mọi thứ khác của `poly_alu` tính theo `L` nên không đổi.
- **Lý do:** tổng hợp giữ phân cấp (`scripts/run_synhier.sh`, `syn/report.md` mục 2.7) cho thấy đường dài nhất 3,52 ns (bản giữ phân cấp) gồm ba đoạn gần bằng nhau: chọn toán hạng và cộng Karatsuba 1,37 ns, nối `y` 0,77 ns, nhân 12 × 12 1,35 ns. Một thanh ghi giữa `y` và bộ nhân chia đường thành hai đoạn khoảng 2,2 và 1,4 ns.
- **Không chọn:** nhân bản thanh ghi chọn `pc0.p` (20 bản): Yosys gộp lại (`opt_merge`) trừ khi dùng module `keep_hierarchy`; và cả khi giữ được thì chu kỳ không tốt hơn (+0,054 ns, diện tích +2,6 %). Đặt thanh ghi trước `y` (ở đầu vào `bf_unit`, 36 flip-flop mỗi làn thay vì 24): tính từ độ dài ba đoạn thì cũng cho khoảng 2,2 ns nhưng tốn nhiều flip-flop hơn; chưa thử trên RTL.
- **Hệ quả:** NTT 245 → 252, NTT⁻¹ 312 → 320, BMM 135 → 137, BMS 71 → 73 chu kỳ. KeyGen 8 107 → 8 195 (+1,1 %), Encaps 8 768 → 8 876, Decaps 11 964 → 12 116 (số trung bình 2 148 bài). Chu kỳ nhỏ nhất (làm phẳng, Nangate45) 3,306 → 2,969 ns; logic 175,1 → 177,5 kGE. `mmul` chạy LAT 0..3 trong `tb_mmul`, `tb_bf_unit`.
- **Còn lại sau D45:** đường dài nhất chuyển sang `codec` (`r0_bank_q` → `buf_q`), rồi đọc RAM và ghi RAM sau `mmul`.

### D46. `codec`: `BUF` 176 bit và thanh ghi sau Compress (OPT1) — `ĐÃ CHỌN` (2026-12-17)
- **Chọn:** ở chiều mã hóa, kết quả Compress và ghép 4d bit được chốt vào thanh ghi `y_q` (cờ `v_q`), chu kỳ sau mới đẩy vào `BUF`. `BUF` rộng 176 bit; điều kiện đọc word mới là `cnt + 4d·(1 + pend + v) ≤ 176`. Chiều giải mã chỉ dùng 80 bit thấp với điều kiện cũ, hành vi không đổi.
- **Lý do:** trước OPT1, `ENC12`/`CE11` mất 193/201 chu kỳ cho 96/88 nhịp (BUF 80 bit chỉ cho 1 word trên đường), và đường dài nhất của cả core sau D45 là `r0_bank_q` → Compress → `buf_q`. Thanh ghi cắt đường này; nhưng có nó thì độ trễ từ đọc tới đẩy là 2 chu kỳ, cần 2 word trên đường để ra 32 bit/chu kỳ. Mô hình chu kỳ (spec Codec 5.4) cho `ENC12`/`CE11`: 128 bit → 130/131, 160 → 99/106, 176 → 99/91; rộng hơn không nhanh thêm.
- **Không chọn:** 128 bit như phân tích ban đầu (chưa đủ khi có tầng thanh ghi). Bỏ tầng thanh ghi, chỉ nâng `BUF` (98/90 chu kỳ với 144 bit): nhanh tương đương nhưng giữ nguyên đường dài nhất. Cho điều kiện đọc tính cả nhịp sắp ra (`co_ready`): giảm được độ rộng nhưng có thể tràn khi đích dừng.
- **Hệ quả:** `ENC12` 193 → 99, `CE11` 201 → 91, `CE5` 81 → 67, `CE1` 66 → 67 chu kỳ. KeyGen 8 195 → 7 082 (−13,6 %), Encaps 8 876 → 8 422 (−5,1 %), Decaps 12 116 → 11 663 (−3,7 %), trung bình 2 148 bài. Chu kỳ nhỏ nhất (làm phẳng, Nangate45) 2,969 → 2,611 ns; logic 177,5 → 180,5 kGE; flip-flop +146. Thời gian vẫn chỉ phụ thuộc `cop` và nhịp ngoài (D23, C5).

### D47. Cổng RAM của `poly_alu` có thanh ghi (OPT-RAM) — `ĐÃ CHỌN` (2026-12-17)
- **Chọn:** bốn cổng `poly_mem` của `poly_alu` (`r0`, `r1`, `w0`, `w1`) ra từ thanh ghi; toàn bộ pipeline sau phát đọc trễ thêm 1 chu kỳ (`bp_pre`, `pc_pre`, `fs1_q`, `capa_pre`, `aw_pre`), `done` trễ theo lần ghi RAM. Khoảng chờ giữa hai tầng NTT `L_MM + 2`. Kèm ba sửa nhỏ không đổi số chu kỳ: `si_ready` lấy từ cờ `bms_go_q` chốt sẵn; `poly_mem` chọn địa chỉ đọc không qua `r0_en`; Compress của `codec` dùng một phép nhân hằng 12 × 22 bit.
- **Lý do:** sau OPT1, hai họ đường dài nhất đều qua RAM bằng flip-flop: `op_q` → địa chỉ đọc → mux 512 từ (2,654 ns, giữ phân cấp) và `mmul` → ghi RAM (2,534 ns). Chỉ thêm thanh ghi ở cổng thì đường dài nhất chuyển sang các cổng khác (`si_ready` → `sample_ntt`, Compress, `cop_q` của codec → địa chỉ đọc, khoảng 2,45–2,5 ns), nên làm cùng ba sửa nhỏ.
- **Không chọn:** thanh ghi trong `poly_mem` (đổi độ trễ đọc của mọi khối: codec, host_if, sampler); phát lệnh sớm một chu kỳ để giữ số chu kỳ (phức tạp vì BMS phụ thuộc `si_valid` cùng chu kỳ).
- **Hệ quả:** NTT 252 → 260, NTT⁻¹ 320 → 329, BMM 137 → 139, BMS 73 → 75, ADD/SUB 65 → 67. KeyGen 7 082 → 7 178 (+1,4 %), Encaps 8 422 → 8 551, Decaps 11 663 → 11 843. Chu kỳ nhỏ nhất (làm phẳng, Nangate45) 2,611 → 2,179 ns; logic 180,5 → 177,0 kGE; thời gian KeyGen 18,49 → 15,64 µs. Đường còn lại (giữ phân cấp, 2,283 ns): `cop_q` của codec → ghi RAM và → `keccak`, `mmul` → `w0_data`, chọn toán hạng BaseMul → `mmul`.

### D48. NTT/NTT⁻¹ radix-4 (OPT4.3) — `ĐÃ CHỌN` (2026-12-17)
- **Chọn:** gộp hai tầng mỗi lượt đọc/ghi RAM. NTT: R4 (128, 64), (32, 16), (8, 4), rồi len 2. NTT⁻¹: len 2, R4 (4, 8), (16, 32), (64, 128), rồi SCALE 2 word/chu kỳ. Làn `bf_unit` 0..3 làm tầng 1, 4..7 làm tầng 2; kết quả tầng 1 qua thanh ghi trước khi vào tầng 2; ROM zeta thêm cổng thứ ba. Lịch chi tiết ở spec NTT/ALU mục 4.6.
- **Lý do:** NTT/NTT⁻¹ chiếm 29–34 % số chu kỳ. Băng thông RAM (2 word đọc + 2 ghi mỗi chu kỳ) là giới hạn, không phải số butterfly: radix-2 chỉ dùng 4 trong 8 làn. Gộp hai tầng dùng đủ 8 làn với cùng băng thông, mỗi lượt vẫn 32 chu kỳ. Bản đồ bank D12 vẫn dùng được vì các cặp đọc/ghi trong nhóm bốn word đều khác nhau đúng một bit.
- **Mô hình trước khi làm:** `model/alu_r4.py` (Engine của `alu_cycle.py`) so 3 cách gộp × có/không thanh ghi giữa hai tầng × SCALE 1/2 word. Chọn cách tốt nhất (141/173 chu kỳ). Ước lượng ban đầu "giảm một nửa" hóa ra đúng (−46 %, −47 %); ước lượng thô giữa chừng "−33 %" là sai vì đã giả định khoảng chờ giữa lượt lớn.
- **Không chọn:** bỏ thanh ghi giữa hai tầng (nhanh hơn 2 chu kỳ, thêm đường tổ hợp bộ nhân → bộ nhân); gộp len 2 với len 4 (cùng số lượt).
- **Hệ quả:** NTT 260 → 141, NTT⁻¹ 329 → 173. KeyGen 7 178 → 6 226, Encaps 8 551 → 7 295, Decaps 11 843 → 9 955. Đường dài nhất (làm phẳng) 2,179 → 2,279 ns vì thêm mux ở đầu vào làn làm dài đường chọn toán hạng BaseMul; D49 xử lý tiếp. Logic 177,0 → 180,2 kGE.

### D49. Thanh ghi toán hạng BaseMul, cờ giải mã lệnh chốt sẵn — `ĐÃ CHỌN` (2026-12-17)
- **Chọn:** toán hạng tầng A của BaseMul (hệ số đã chọn theo cặp `p`) được chốt một chu kỳ trước khi vào làn; các cờ `is_ntt`, `is_bm`... chốt lúc `start` thay cho giải mã `op_q` (bỏ `op_q`). `L_BMW` + 1 (`alu_cycle.py` tham số `BQ`).
- **Lý do:** sau D48, đường dài nhất là `pc[0].p` (fanout lớn, chuỗi đệm khoảng 0,9 ns) → chọn hệ số → cộng Karatsuba → `mmul.bi`, 2,360 ns (giữ phân cấp). Nhân bản thanh ghi đã thử ở OPT2 và không có tác dụng trong flow này.
- **Hệ quả:** BMM 139 → 140, BMS 75 → 76; KeyGen 6 226 → 6 242. Giữ phân cấp 2,360 → 2,175 ns; làm phẳng 2,279 → 2,265 ns. Đường xấu nhất bản làm phẳng: `poly_mem.r0_bank_q` (fanout, chuỗi đệm khoảng 0,6 ns) → Compress của codec → `y_q`. Các họ còn lại trải đều 2,0–2,2 ns (codec → `keccak`, `mmul` → ghi, Compress).

### D50. Nhân bản thanh ghi chọn bank, `ci_ready` chốt sẵn (OPT4.4, bước A + B) — `ĐÃ CHỌN` (2026-12-17)
- **Chọn:** (A) `poly_mem` giữ 4 bản sao thanh ghi chọn bank cho mỗi cổng đọc (`r0`, `r1`), mỗi bản lái mux của một hệ số (12 bit). Mỗi bản sao là một instance `mk_dup_ff` có `keep_hierarchy` để Yosys không gộp lại. (B) `ci_ready` của codec tính trước một chu kỳ từ trạng thái kế tiếp (`act`, `cop`, `cnt`, `bc`) rồi chốt; assertion so mỗi chu kỳ với công thức cũ.
- **Lý do:** (A) đường xấu nhất bản làm phẳng ở `m11` là `r0_bank_q` → Compress của codec: thanh ghi này lái khoảng 108 tải qua chuỗi khoảng 10 `BUF_X1` nối tiếp (ABC trong flow này đệm fanout bằng chuỗi, không dựng cây), tốn khoảng 0,7 ns. Cho codec một thanh ghi chọn riêng không đủ vì nó vẫn lái 48 bit. (B) họ lớn nhất bản giữ phân cấp là chuỗi bắt tay `cop_q` → cộng/so sánh `cnt` trong `ci_ready` (khoảng 0,9 ns) → `host_if` → `keccak.sqb_q`.
- **Không chọn:** nhân bản bằng `(* keep *)` trong cùng module (Yosys vẫn gộp, đã thấy ở OPT2); đổi flow để dựng cây đệm (mất khả năng so cùng flow với công trình đối chiếu).
- **Hệ quả:** chức năng và số chu kỳ không đổi (KeyGen 6 242, Encaps 7 315, Decaps 9 979). Chu kỳ nhỏ nhất (làm phẳng) 2,265 → 2,027 ns; giữ phân cấp 2,175 → 2,076 ns; logic 181,4 → 182,8 kGE; flip-flop +7. Thời gian KeyGen 14,14 → 12,65 µs. `scripts/run_synpdk.sh` sửa cách đếm flip-flop khi netlist có module con (trước đó đếm trùng). Đường xấu nhất còn lại ở cả hai flow: `mmul.t2` → `w0_data` (đuôi Barrett → `madd`/`msub` → mux ghi).

### D51. `sample_ntt` tách 9 byte mỗi chu kỳ (OPT4.5) — `ĐÃ CHỌN` (2026-12-17)
- **Chọn:** `sample_ntt` tách tối đa 3 nhóm 3 byte mỗi chu kỳ (`NG` 2 → 3, 6 ứng viên); FIFO byte `BB_N` 16 → 20 (vẫn nhận khi `bcnt ≤ BB_N − 8`, tức ≤ 12); FIFO hệ số `CF_N` 12 → 16 (`cfcnt` 5 bit). Cổng vắt giữ 64 bit; Keccak, `ctrl`, microcode và các cổng không đổi.
- **Lý do:** sau D48–D50, chuỗi sinh Â (lệnh `BMS`) chiếm 22–35 % số chu kỳ mỗi phép. Mô hình `model/xof_cycle.py` cho thấy nút cổ chai là phần tách của sampler (6 byte/chu kỳ, FIFO byte dồn đầy khiến Keccak phải chờ), không phải số lõi Keccak. Lưới cấu hình trên bộ `basic` (chuỗi `BMS` mỗi KeyGen, mô hình): `m12` 2 183; tách 9 B với BB 20, CF 16: 1 683 (−500); thêm vắt 96 bit: 1 681 (−504, gần như không lợi thêm); BB 24: −501; CF 12: −490. Sau thay đổi, Keccak 1 vòng (trung bình khoảng 7 byte/chu kỳ) thành giới hạn, khoảng 105 chu kỳ mỗi đa thức.
- **Không chọn:** vắt 96 bit (chỉ bớt thêm 4 chu kỳ mỗi phép, phải sửa `keccak`); Keccak 2 vòng (−731 nhưng khoảng +29 kGE, xem D43); nạp trước seed (−665 nhưng `ctrl` phải chạy chồng lệnh).
- **Ước lượng ban đầu sai:** con số −820 đưa ra trước đó dùng nhầm FIFO byte 12 B (không phải 16 B của RTL) làm mốc. Người dùng đã được báo và vẫn duyệt bản 9 B.
- **Hệ quả:** KeyGen 6 242 → 5 740, Encaps 7 315 → 6 814, Decaps 9 979 → 9 478 (−8,0 / −6,9 / −5,0 %). `BMS` mỗi KeyGen 2 167,3 → 1 667,5 trên RTL (−499,8, đúng bằng mức giảm của mô hình; mô hình vẫn lệch cố định 16 chu kỳ như ở `m12`). Kiểm khối: một đa thức 95..462 → 65..269 chu kỳ khi nguồn và đích không chặn; sampler đọc thừa tối đa 4 word (trước 3), phần thừa vẫn bị bỏ. Tổng hợp: lần đầu chu kỳ nhỏ nhất (làm phẳng) 2,027 → 2,172 ns vì vòng chèn hệ số vào `CF` viết tuần tự (vị trí ứng viên sau phụ thuộc ứng viên trước, 6 tầng) thành đường xấu nhất `act_q` → `cf_q`; viết lại song song (đếm số ứng viên nhận đứng trước mỗi ứng viên, dồn về đầu rồi ghép một lần sau phần còn lại của `CF`, phần trên `cfcnt` luôn bằng 0, có assertion) thì về 2,026 ns. Giữ phân cấp 2,076 → 2,089 ns (dao động của ABC; đường xấu nhất vẫn `cop_q` của codec → ghi RAM), `sample_ntt` không còn trong 3 000 đường xấu nhất. Logic 182,8 → 185,1 kGE (`sample_ntt` 5 234 → 7 055 µm²), flip-flop +81. Thời gian KeyGen 12,65 → 11,63 µs (−8,1 %).

### D52. Keccak 2 vòng mỗi chu kỳ, làm lại (OPT4.6) — `ĐÃ CHỌN` (2026-12-17)
- **Chọn:** `keccak` tính 2 vòng Keccak-f mỗi chu kỳ (hai lần `kround` nối nhau), hoán vị 12 chu kỳ. Giống hệt RTL của D43; giao diện và chức năng không đổi.
- **Lý do:** D43 bị bỏ khi chu kỳ còn 3,3 ns và sampler còn chậm. Sau OPT4, đo trên `m13`: một vòng (kèm mux nạp) chỉ 0,939 ns, nên hai vòng vẫn dưới chu kỳ khoảng 2 ns; sampler 9 B (D51) đã đủ nhanh để dùng thêm luồng XOF. Mô hình `xof_cycle.py` dự đoán chuỗi `BMS` −231 chu kỳ mỗi phép.
- **Hệ quả:** KeyGen 5 740 → 5 256, Encaps 6 814 → 6 318, Decaps 9 478 → 8 839 (khoảng gấp đôi mức dự đoán vì các lần băm H, G, J cũng nhanh lên; riêng `BMS` mỗi KeyGen 1 667,5 → 1 436,5, đúng −231). Đường lỗi `ek` 1 225 → 1 081, `dk` 2 353 → 2 065. `keccak` 59 979 → 82 943 µm² (+28,8 kGE). Tổng hợp riêng (làm phẳng): 2,026 → 2,141 ns; khi gộp với D53 thì Keccak không có đường nào ≥ 1,8 ns. Testbench lõi: bài lỗi cố ý `+neg_ram`, `+neg_clean` dời điểm reset 5000 → 3000 vì KeyGen ngắn lại (chu kỳ 5000 đã rơi vào pha tự xóa RAM).

### D53. `L_MM` = 4, `pop` của codec chốt sẵn, tổng Karatsuba chốt sẵn (OPT4.6, bước C mở rộng) — `ĐÃ CHỌN` (2026-12-17)
- **Chọn:** (1) `mmul` thêm thanh ghi phần dư `r` (13 bit) trước phép trừ có điều kiện, `L_MM` 3 → 4; lịch `poly_alu` vốn tham số theo `L_MM` nên chỉ sinh lại vết. (2) codec chốt sẵn điều kiện lấy ra `pop = act && giải mã && cnt ≥ 4d` từ trạng thái kế tiếp (như `ci_ready` ở D50), có assertion. (3) `poly_alu` chốt bốn tổng Karatsuba cùng lúc với toán hạng BaseMul ở `pc0`.
- **Lý do:** liệt kê mọi đường ≥ 1,8 ns của `m13` (`spec/ML-KEM-1024_04_Toi_Uu.md` mục 6.7) cho thấy các họ dồn sát nhau trong 1,9–2,1 ns: `cop_q` → ghi RAM 2,09, `mmul` → `w0_data` 2,05, `b3q` → làn 1,98. Cắt riêng một họ gần như không lợi, nên cắt cả ba; (2) và (3) không tốn chu kỳ.
- **Không chọn:** thêm thanh ghi trên cổng ghi của codec (tốn chu kỳ, trong khi chốt sẵn `pop` đủ); trễ riêng `a`, `b` trong `bf_unit` để bỏ `madd` khỏi đầu vào (+384 flip-flop).
- **Hệ quả:** NTT 141 → 145, NTT⁻¹ 173 → 177, BMM 140 → 142, BMS 76 → 78; KeyGen 5 256 → 5 320, Encaps 6 318 → 6 394, Decaps 8 839 → 8 943 (đúng ước lượng +64 / +76 / +104). Gộp với D52: chu kỳ nhỏ nhất (làm phẳng) 2,026 → **1,863 ns**, giữ phân cấp 2,089 → 1,957 ns; logic 185,1 → 215,6 kGE; flip-flop +432. Thời gian KeyGen 11,63 → **9,91 µs** (−14,8 %). Đường xấu nhất còn lại: làm phẳng `codec cop_q` → dữ liệu ghi RAM (1,832 ns dữ liệu, qua mux Decompress); giữ phân cấp `is_bms` (fanout lớn) → mux đầu vào làn → `dq` (1,918 ns).

### D54. Đợt xung nhịp sau `m14`: cờ làn, cổng ghi codec, Compress hai tầng, cờ đệm vắt (OPT4.7) — `ĐÃ CHỌN` (2026-12-17)
- **Chọn:** (1) `poly_alu`: mỗi làn một bản chép cờ `is_bm`, `is_bms`, `is_intt` (24 `mk_dup_ff`). (2) codec giải mã: cổng ghi (`w0_*`, `err`) ra từ thanh ghi, `done` giải mã trễ 1. (3) codec mã hóa: Compress tách hai tầng (tích `x·2580335` chốt vào `mq`, rồi dịch/cộng/chọn bit), `BUF` 176 → 224 bit. (4) `keccak`: cờ đệm vắt chốt sẵn từ trạng thái kế tiếp. (2)–(4) có assertion so với công thức cũ; các thanh ghi mới về 0 khi không dùng.
- **Lý do:** bốn họ đường dài nhất ở `m14` (`04_Toi_Uu.md` mục 6.8): `is_bms` → làn 1,96 ns, `cop_q` → ghi RAM 1,94, RAM → Compress → `y_q` 1,93, `sqn_q` → `sqb_q` 1,85.
- **Hai trục trặc khi làm:** chỉ thêm thanh ghi trước Compress thì đường `rq` → Compress → `y_q` dài 2,16 ns (bản làm phẳng 2,191 ns), vì riêng Compress đã quá dài; phải tách trong Compress. Thêm một tầng mà giữ `BUF` 176 bit thì mã hóa thiếu chỗ cho 3 word trên đường, KeyGen +196 chu kỳ; `BUF` 224 bit đưa về +12.
- **Hệ quả:** mỗi lệnh giải mã và mã hóa dài thêm 1 chu kỳ: KeyGen 5 320 → 5 332, Encaps 6 394 → 6 404, Decaps 8 943 → 8 961. Chu kỳ nhỏ nhất (làm phẳng) 1,863 → 1,787 ns (−4,1 %, ít hơn ước lượng −9 đến −11 %), giữ phân cấp 1,957 → 1,760 ns (−10 %). Logic 215,6 → 217,5 kGE, flip-flop +338. Thời gian KeyGen 9,91 → 9,53 µs. Đường xấu nhất bản làm phẳng: bản sao chọn bank `poly_mem` → mux đọc → nhân hằng của Compress → `mq` (1,756 ns dữ liệu); giữ phân cấp: `sample_ntt` `cfcnt_q` → `cf_q` (1,76), `ctrl ir_q` → RAM (1,71).

### D55. `CLEAR` xóa 32 hàng mỗi chu kỳ (OPT4.8) — `ĐÃ CHỌN` (2026-12-17)
- **Chọn:** `mk_ram_1r1w` thêm cổng xóa nhóm `zen`/`zgrp` (tham số `ZR` = 32 hàng/nhóm): khi `zen = 1`, mọi hàng của nhóm `zgrp` được ghi 0 trong một chu kỳ, cổng ghi thường bị bỏ qua. Dữ liệu ghi dùng chung `zen ? 0 : wdata`, mỗi hàng chỉ thêm điều kiện cho phép; mảng khai báo packed. `clear_eng` đếm 16 nhóm (`CLEAR_LEN` = `BANK_DEPTH / CLEAR_ROWS`), mỗi nhóm của `poly_mem` là trọn một slot ở cả hai bank; `c_buf` 13 nhóm. Xóa vẫn nằm trong mọi op, trước `done`, và chạy tự động sau reset.
- **Lý do:** `CLEAR` 513 chu kỳ chiếm 6–10 % mỗi phép. Người dùng chọn 32 hàng/chu kỳ giữa ba phương án (8 hàng, 32 hàng, xóa toàn bộ một chu kỳ như công trình đối chiếu).
- **Hệ quả:** `CLEAR` và tự xóa sau reset 513 → 17 chu kỳ; KeyGen 5 332 → 4 836, Encaps 6 404 → 5 908, Decaps 8 961 → 8 465 (−496 mỗi phép); đường lỗi `ek` 1 085 → 589, `dk` 2 076 → 1 580. Bộ nhớ 652,5 → 652,9 kGE (gần như không tốn), logic 217,5 → 219,5 kGE. Chu kỳ nhỏ nhất (làm phẳng) 1,787 → 1,691 ns (đường ghi RAM bỏ được mux chọn địa chỉ/dữ liệu xóa; phần còn lại là dao động của ABC), giữ phân cấp 1,760 → 1,752 ns. Thời gian KeyGen 9,53 → 8,18 µs. Testbench `clear_eng`, `poly_mem`, `c_buf`, `ctrl`, `mlkem_top` đổi số chu kỳ xóa theo `CLEAR_LEN`.
- **Đính chính ước lượng:** lúc so phương án, mình ước xóa toàn bộ một chu kỳ tốn khoảng +60 kGE (1 GE/bit). Cách làm ở đây cho thấy chặn dữ liệu có thể dùng chung, nên chi phí chính là điều kiện cho phép mỗi hàng và fanout của tín hiệu xóa; ước lượng đó quá cao.

---

## 4. Hệ quả và ràng buộc rút ra từ các lựa chọn

Phần này tôi suy ra từ việc kết hợp các lựa chọn trên; cần xem lại khi viết spec.

1. **Lập lịch Keccak trong Encaps:** `ek` vào (1568 B) cần đồng thời (a) giải nén $\hat{\mathbf{t}}$ + modulus check, (b) hấp thụ vào H để tính `H(ek)`. Với một lõi Keccak, H dùng Keccak trong suốt lúc `ek` vào — khả thi vì lúc đó không có phép băm nào khác. Sau đó `m` vào, tính $G(m \| H(ek))$.
2. **Lập lịch Keccak trong Decaps:** `dk` vào: $\hat{\mathbf{s}}$ (1536 B) → `ek` (1568 B, hấp thụ vào H để hash check, đồng thời giải nén $\hat{\mathbf{t}}$, lấy ρ) → `h` → `z`. Khi `z` và `c` vào, Keccak đã rảnh: hấp thụ `z` rồi từng nhịp `c` để tính $\bar{K} = J(z \| c)$ ngay trong lúc nhận; đồng thời `c` được lưu vào buffer (D24) và giải nén thành $\mathbf{u}'$, $v'$. *(Bản trước ghi "$\bar{K}$ tính sau từ `c` đã lưu" — đã sửa.)*
3. **Dữ liệu phải giữ trong Decaps:** $\hat{\mathbf{s}}$ (4 đa thức), $\hat{\mathbf{t}}$ (4 đa thức, cho tái mã hóa), ρ, `h`, `z`, $\bar{K}$, `c` (1568 B, buffer riêng), $\mathbf{u}'$ (NTT tại chỗ được), $v'$, cộng vùng tạm cho tái mã hóa ($\hat{\mathbf{y}}$, $\mathbf{e}_1$, $e_2$, $\mathbf{u}$, $v$). Số slot bộ nhớ cần tính chính xác (O4), có tính quy tắc parity của D12.
4. **Hằng thời gian và lỗi đầu vào:** đường lỗi (D17) khác thời gian với đường bình thường. Điều này chấp nhận được vì kết quả kiểm tra không phải bí mật, nhưng spec cần ghi rõ.
5. **Microcode phải tái dùng K-PKE.Encrypt** cho cả Encaps và Decaps (tái mã hóa), chỉ khác đích đến của `c` (ra host vs so với buffer).
6. **Hằng thời gian và tranh chấp bank (D12, D23):** số chu kỳ mỗi phép ALU phụ thuộc vào slot được cấp phát (cố định theo chương trình microcode), không phụ thuộc dữ liệu, nên không vi phạm D23.
7. **Core phải điều khiển được `ready` của luồng vào (D29):** với một lõi Keccak, core phải tạm dừng nhận dữ liệu ở vài chỗ, ví dụ chờ permutation cuối của `H(ek)` và phép so hash xong trước khi hấp thụ `z` (Decaps). Vì vậy luồng vào bắt buộc có backpressure từ phía core. *(Sửa khi rà spec tổng v0.2: Encaps **không** cần chờ trước khi nhận `m`, vì `m` chỉ ghi vào thanh ghi; chỉ phép $G(m \| H(ek))$ phải đợi H xong, việc này nằm bên trong core.)*

---

## 5. Thiết kế chi tiết — `ĐÃ CHỌN` (duyệt 2026-12-04)

> O2, O3, O7, O8, O10, O11 đã đóng từ trước: O2 → D27, O3 → D28, O7 → D31, O8 → D32, O10 → D34, O11 → D29 + D30.

### O1. Tập lệnh microcode — `ĐÃ CHỌN`
16 opcode, lệnh 40 bit, ROM 512 × 40, chương trình 219 lệnh (317 trước D44) **trải phẳng** (không có lệnh lặp), `CALL`/`RET` 1 mức cho Encrypt dùng chung. Chi tiết: spec Ctrl/Mem/HostIF Phần C.
- Encrypt sinh `e1[i]`, `e2` ngay trước khi dùng (khác thứ tự dòng của Alg. 14, kết quả giống từng bit).

### O4. Bản đồ bộ nhớ — `ĐÃ CHỌN`
16 slot (dùng 14), `baddr = {slot, w[5:1]}`, đọc trễ 1 chu kỳ, đọc-ghi cùng địa chỉ trả giá trị cũ, `c_buf` 392 × 32 (1R1W), `regfile` flip-flop 64 × 32. Chi tiết: spec Ctrl/Mem/HostIF A.1–A.4, B.1.
- `SUB V, V, ACCD` chạy 2 chu kỳ/word (hai slot cùng parity): chấp nhận.

### O5. Cơ chế xóa trạng thái — `ĐÃ CHỌN`
Lệnh `CLEAR`: ghi 0 song song cả hai bank (512 chu kỳ) và `c_buf` (392 chu kỳ), xung `clr` cho mọi flip-flop trạng thái dữ liệu. Sau reset core tự chạy trình tự này (D30). Chi tiết: spec Ctrl/Mem/HostIF A.5.

### O6. Lập lịch NTT với 4 butterfly — `ĐÃ CHỌN`
Tầng `len ≥ 4` một cặp word/chu kỳ, tầng `len = 2` hai word/chu kỳ với 2 zeta, chờ hết pipeline giữa các tầng; NTT⁻¹ thêm pha SCALE 64 chu kỳ. Chi tiết: spec NTT/ALU mục 4. Mở lại nếu mô hình theo chu kỳ (plan P1.6) cho thấy lịch sai.

### O9. Thư mục và quy ước đặt tên — `ĐÃ CHỌN`
- Thư mục: `rtl/`, `tb/`, `model/`, `scripts/`, `vectors/`, `syn/`, `spec/`.
- Module tiền tố `mk_`; tín hiệu `snake_case`; tham số `UPPER_CASE`; thanh ghi hậu tố `_q`; tín hiệu mức thấp hậu tố `_n`.
- Mọi flip-flop trong `always_ff` có reset `rst_n`; ngoại lệ là mảng RAM của `poly_mem` và `c_buf` (D19). Cấm latch.
- Repo git đặt tại `my_project/`. Chép `uarch_model.py`, `run_vector_1024.py` từ `golden_model/` (đang nằm ngoài) vào `model/`; `kyber-py` giữ ngoài repo, ghi lại phiên bản dùng.

### O12. Chi tiết datapath — `ĐÃ CHỌN`
ROM zeta 128 phần tử, γ lấy từ ROM zeta; Barrett `m = 5039, k = 24` rút gọn đầy đủ sau mỗi phép nhân; BaseMul Karatsuba; Compress chia bằng `(N · 2580335) >> 33`. Mọi hệ số lưu trong bộ nhớ nằm trong $[0, q-1]$. Chi tiết: spec NTT/ALU mục 3, spec Codec mục 4.

### O13. Tiêu chí kiểm chứng đủ — `ĐÃ CHỌN`
- Line coverage 100%; dòng không chạm được phải ghi lý do.
- Toggle coverage ≥ 90% mỗi module; phần còn lại ghi lý do.
- Mutation: ≥ 40 mutant, ít nhất 5 cho mỗi khối `ctrl`, `host_if`, `poly_alu`, `keccak`, `codec`, sampler; giết 100%, trừ mutant được chứng minh tương đương.
- Thứ tự kiểm khối và bộ vector: plan P1.4, P2; spec tổng mục 10.

### O14. Ghi nguồn tham khảo — `ĐÃ CHỌN`
- File `REFERENCES.md`: tên, đường dẫn, giấy phép, phần đã tham khảo (FIPS 202, FIPS 203, `kyber-py` giấy phép MIT, Adams Bridge).
- File mã có chuyển thể từ nguồn cụ thể: ghi một dòng nguồn ở đầu file.
- Không chép mã từ nguồn chưa rõ giấy phép; kiểm giấy phép Adams Bridge trước khi dùng.

---

## 6. Việc để lại cho sau (không làm bây giờ, nhưng không được chặn đường)

| Hạng mục | Cần giữ chỗ gì trong thiết kế |
| :--- | :--- |
| Phát hiện lỗi cho NTT | Datapath NTT tách thành khối rõ ràng, dễ chèn kiểm tra |
| Chống kênh kề (masking, shuffling) | Cân nhắc khi chọn kiến trúc bộ nhớ và datapath |
| Bus SoC (AHB-Lite/AXI-Lite) | Giữ ranh giới giao diện rõ (D1) để bọc bridge ngoài lõi |
| Tối ưu tốc độ (pipeline, nhiều Keccak, overlap Keccak/NTT) | Tránh quyết định làm khó tối ưu sau này |
| NTT radix-4 gộp 2 tầng (kiểu Adams Bridge) | Giữ khối NTT và bố cục bộ nhớ tách biệt để thay được (xem D12) |
| Chuyển sang FPGA/ASIC | D12 đã dùng RAM 1R1W nên thay macro/BRAM được; cần xem lại độ trễ đọc của macro thật và O5 (cách xóa) |
| RBG thật | Thêm cổng RBG hoặc chế độ khác khi ra sản phẩm (D14) |

---

## 7. Yêu cầu bắt buộc rút ra từ FIPS 203 (phải có trong spec)

- Kiểm tra `ek` (độ dài, modulus) trước Encaps; kiểm tra `c` (độ dài) và `dk` (độ dài, hash) trước Decaps.
- Cờ so sánh $c \ne c'$ là dữ liệu bí mật: không xuất ra ngoài dưới bất kỳ dạng nào, phải hủy trước khi kết thúc.
- Implicit rejection: khi $c \ne c'$ trả về $\bar{K} = J(z \| c)$, không báo lỗi.
- Hủy dữ liệu trung gian khi không còn cần (Mục 3.3).
- Nếu giới hạn SampleNTT: ≥ 280 vòng, vượt thì hủy và trả giá trị cố định (Appendix B).
- Hàm `*_internal` (D14) chỉ dùng cho kiểm thử; sản phẩm thật dùng RBG được phê duyệt.
- Đầu ra bit-exact với chuẩn cho mọi đầu vào.

---

## 8. Nhật ký thay đổi

| Ngày | Nội dung |
| :--- | :--- |
| 2026-12-02 | Tạo bản nháp. Ghi D1 (luồng valid/ready 32 bit) và mục tiêu "core đúng chức năng" |
| 2026-12-02 | Chốt D2–D25 qua 6 đợt hỏi đáp. Thêm mục 4 (hệ quả), cập nhật O1–O9 còn mở, thêm yêu cầu SampleNTT Appendix B |
| 2026-12-02 | Rà xung đột. Đổi D12 sang 2 bank × 1R1W, bank = XOR bit địa chỉ (đã kiểm vét cạn không xung đột trong NTT/INTT), thêm quy tắc parity slot. Giữ 4 butterfly, thêm D26 (kiểm NTT/ALU độc lập). Sửa lỗi: $\bar{K} = J(z\|c)$ tính trong lúc `c` vào, không phải sau. Cập nhật O4, O5, O6; thêm O10–O14 |
| 2026-12-02 | Xác nhận giữ D12 (radix-2, 4 làn, 2 bank). Ghi phương án radix-4 gộp tầng của Adams Bridge là hướng tối ưu hoãn lại |
| 2026-12-02 | Chốt nhóm chính sách: D27 (op/status), D28 (SampleNTT không giới hạn), D29 (giao thức điều khiển), D30 (không abort), D31 (sv2v + Yosys), D32 (Icarus kiểm X), D33 (lint, assertion, coverage, mutation), D34 (mô hình Python microcode + git), D35 (cấu trúc và ngôn ngữ spec). Đóng O2, O3, O7, O8, O10, O11 |
| 2026-12-02 | Rà spec tổng v0.2: D19 thêm phạm vi reset (mọi flip-flop trừ hai RAM); D29 làm rõ `status` giữ đến `done` kế tiếp, `status = 0` sau reset, op không hợp lệ `done` ở chu kỳ thứ 2; mục 4.7 sửa: Encaps không cần chờ H trước khi nhận `m` |
| 2026-12-03 | Viết 5 spec khối v0.1. Đề xuất cho O1, O4, O5, O6, O12 (ghi ở mục 5), đã kiểm bằng `uarch_model.py` trên toàn bộ vector ACVP |
| 2026-12-04 | D30: chốt tự xóa hai RAM sau reset (thay giới hạn S8 cũ) |
| 2026-12-04 | Duyệt O1, O4, O5, O6, O9, O12, O13, O14 (mục 5). Sửa lỗi tài liệu: bảng tóm tắt D29, tham chiếu mục 4.7, trạng thái golden model, ngày cập nhật |
| 2026-12-04 | Thêm D36 (tổ chức bộ vector) |
| 2026-12-04 | Thêm D37 (Decaps với `ek` trong `dk` có hệ số ≥ q: theo FIPS 203) |
| 2026-12-04 | Thêm D38 (`L_MM = 2`) |
| 2026-12-16 | Thêm D39 (FIFO byte `sample_ntt` 12 byte, OPT3.1) |
| 2026-12-16 | Thêm D40 (`sample_ntt` tách 2 nhóm/chu kỳ, OPT3.2) |
| 2026-12-16 | Thêm D41 (đệm block vắt trong `keccak`, OPT3.3) |
| 2026-12-16 | Thêm D42 (BMS 1 word/chu kỳ, vắt 64 bit, KeyGen đổi slot ê/t̂, OPT3.4) |
| 2026-12-16 | Thêm D43 (Keccak 2 vòng/chu kỳ, OPT3.5), thay D7 |
| 2026-12-16 | Bỏ D43, quay lại D7 (diện tích) |
| 2026-12-16 | Thêm D44 (lệnh gộp `SEED`, OPT3.6) |
| 2026-12-16 | Thêm D45 (`L_MM` = 3, OPT2), thay D38 |
| 2026-12-17 | Thêm D46 (`codec` `BUF` 176 bit, thanh ghi sau Compress, OPT1) |
| 2026-12-17 | Thêm D47 (cổng RAM của `poly_alu` có thanh ghi, OPT-RAM) |
| 2026-12-17 | Thêm D48 (NTT/NTT⁻¹ radix-4, OPT4.3), D49 (thanh ghi toán hạng BaseMul) |
| 2026-12-17 | Thêm D50 (nhân bản thanh ghi chọn bank của `poly_mem`, `ci_ready` của codec chốt sẵn; OPT4.4) |
| 2026-12-17 | Thêm D51 (`sample_ntt` tách 9 byte/chu kỳ, FIFO byte 20, CF 16; OPT4.5) |
| 2026-12-17 | Thêm D52 (Keccak 2 vòng/chu kỳ, làm lại), D53 (`L_MM` = 4, `pop` codec và tổng Karatsuba chốt sẵn); OPT4.6 |
| 2026-12-17 | Thêm D54 (đợt xung nhịp sau `m14`: cờ làn, cổng ghi codec, Compress hai tầng, cờ đệm vắt; OPT4.7) |
| 2026-12-17 | Thêm D55 (`CLEAR` xóa 32 hàng mỗi chu kỳ, 513 → 17; OPT4.8) |
