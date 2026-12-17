# Lõi phần cứng ML-KEM-1024 (FIPS 203)

Lõi SystemVerilog thực hiện trọn vẹn ba phép của ML-KEM-1024: KeyGen, Encaps và Decaps, gồm cả băm, lấy mẫu, NTT, nén và đóng gói, kiểm tra đầu vào và biến đổi FO. Không cần CPU chạy phần mềm ML-KEM.

> **Đây là dự án học tập.** Lõi mới được kiểm bằng mô phỏng và tổng hợp logic (chưa layout), chưa chạy trên FPGA hay ASIC, chưa được đánh giá an toàn độc lập. Không dùng cho sản phẩm.

## Đặc điểm

- Một lõi Keccak dùng chung (2 vòng mỗi chu kỳ, D52) cho SHA3-256, SHA3-512, SHAKE128, SHAKE256.
- NTT radix-2 với 4 butterfly, rút gọn Barrett; bộ nhớ đa thức 2 bank, mỗi bank 1 cổng đọc và 1 cổng ghi.
- Ma trận Â sinh ngay khi cần, không lưu.
- Điều khiển bằng microcode (ROM 40 bit, 16 opcode), assembler và mô hình tham chiếu viết bằng Python.
- Giao diện host là hai luồng valid/ready 32 bit.
- Xóa trạng thái trung gian sau mỗi phép; thời gian không phụ thuộc kết quả so sánh bản mã ở Decaps.
- **Không** có biện pháp chống tấn công kênh kề kiểu masking.

## Giao diện

Module đỉnh: [`mk_mlkem_top`](rtl/mlkem_top/mk_mlkem_top.sv). Một clock, reset đồng bộ mức thấp.

| Cổng | Hướng | Rộng | Ý nghĩa |
| :--- | :---: | ---: | :--- |
| `clk`, `rst_n` | vào | 1 | Clock và reset |
| `start`, `op` | vào | 1, 3 | Bắt đầu phép: 0 KeyGen, 1 Encaps, 2 Decaps |
| `busy`, `done`, `status` | ra | 1, 1, 3 | `status`: 0 đạt, 1 `ek` không hợp lệ, 2 `dk` không hợp lệ, 3 `op` không hợp lệ |
| `in_data`, `in_valid`, `in_ready` | vào, vào, ra | 32, 1, 1 | Luồng vào |
| `out_data`, `out_valid`, `out_ready` | ra, ra, vào | 32, 1, 1 | Luồng ra |

| Phép | Luồng vào | Luồng ra |
| :--- | :--- | :--- |
| KeyGen | `d ‖ z` (64 byte) | `ek ‖ dk` (4736 byte) |
| Encaps | `ek ‖ m` (1600 byte) | `c ‖ K` (1600 byte) |
| Decaps | `dk ‖ c` (4736 byte) | `K` (32 byte) |

`d`, `z`, `m` do host cấp (tương ứng các hàm `*_internal` của FIPS 203); dùng thật thì phải lấy từ bộ sinh số ngẫu nhiên được phê duyệt. Giao thức đầy đủ: [spec tổng](spec/ML-KEM-1024_Spec_Top.md), mục 3.

## Số liệu

Số chu kỳ khi luồng không ngắt quãng (đo trên Verilator, chi tiết ở [`syn/report.md`](syn/report.md)):

| Phép | Chu kỳ |
| :--- | :--- |
| KeyGen | 8 070 – 8 146 |
| Encaps | 8 731 – 8 807 |
| Decaps | 11 928 – 12 004 |

Tổng hợp cả lõi với thư viện cell FreePDK45 / Nangate45 (góc typical 1,1 V, 25 °C), Yosys và OpenSTA:

| Chỉ số | Giá trị |
| :--- | ---: |
| Diện tích logic, không tính RAM | 139 699 µm² (175,1 kGE) |
| Diện tích RAM dựng bằng flip-flop (thư viện không có SRAM) | 520 499 µm² |
| Diện tích tổng | 660 198 µm² (827,3 kGE) |
| Flip-flop | 68 890 (trong đó 61 824 là mảng RAM) |
| Latch, vòng tổ hợp | 0, 0 |
| Đường dài nhất | 3,306 ns, ước tính 302,5 MHz |

Đây là ước tính **trước layout** (không có trễ dây và cây clock), một góc duy nhất; chưa đo công suất. Chi tiết theo khối: [`syn/report.md`](syn/report.md).

## Cấu trúc thư mục

| Thư mục | Nội dung |
| :--- | :--- |
| `rtl/` | RTL, mỗi khối một thư mục có `files.f`; `rtl/gen/` là hằng số và ROM microcode sinh tự động |
| `tb/` | Testbench từng khối và cả lõi |
| `model/` | Mô hình Python, assembler microcode |
| `vectors/` | Vector gốc và [danh mục nguồn](vectors/MANIFEST.md) |
| `scripts/` | Script mô phỏng, waveform, tổng hợp |
| `spec/` | Tài liệu thuật toán, quyết định thiết kế, spec từng khối, kế hoạch |
| `syn/` | Báo cáo tổng hợp |

## Cài đặt

Dự án được phát triển trên Windows với WSL:

- **Windows:** Python 3, dùng để sinh vector và chạy mô hình.
- **WSL (Ubuntu 22.04):** [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build) giải nén ở `~/oss-cad-suite` (hoặc đặt biến `OSS_CAD`). Bản đã dùng: Verilator 5.029, Icarus 13, Yosys 0.46, sv2v 0.0.13, GTKWave 3.4. [sv2v](https://github.com/zachjs/sv2v) cài riêng, đặt trong `/usr/local/bin` hoặc `PATH`.
- **kyber-py** (đáp án tham chiếu, không nằm trong repo): lấy commit ghi trong [`REFERENCES.md`](REFERENCES.md), đặt ở `../golden_model/kyber-py` hoặc trỏ bằng biến môi trường `KYBER_PY`.
- **Tổng hợp với thư viện cell (`synpdk`):** cần thêm OpenSTA và file `NangateOpenCellLibrary_typical.lib`. Thư viện có bản quyền nên không nằm trong repo; mặc định đặt ở `~/pdk/freepdk45/` hoặc trỏ bằng biến `LIBERTY`.

File vector `cases.vec` không nằm trong git. Sau khi clone, sinh chúng một lần từ PowerShell, ở thư mục gốc dự án:

```powershell
.\scripts\run.ps1 gen
```

`run.ps1` gọi bản phân phối WSL tên `Ubuntu-22.04`; nếu tên khác thì sửa trong script, hoặc chạy thẳng `bash scripts/run_<lệnh>.sh` trong WSL.

## Chạy

Menu chọn bộ test, cấu hình và waveform:

```powershell
.\scripts\run.ps1 menu
```

Các lệnh trực tiếp:

```powershell
.\scripts\run.ps1 core +suite=basic
```

```powershell
.\scripts\run.ps1 block keccak
```

```powershell
.\scripts\run.ps1 wave mlkem_top +max=1
```

```powershell
.\scripts\run.ps1 syn mlkem_top
```

Hướng dẫn chạy menu và tổng hợp với thư viện cell: [`scripts/HUONG_DAN.md`](scripts/HUONG_DAN.md). Tùy chọn khác ghi ở đầu mỗi script trong `scripts/`.

## Kiểm chứng

| Bộ | Số bài | Nội dung |
| :--- | ---: | :--- |
| `smoke` | 4 | Kiểm nhanh |
| `basic` | 60 | Vector ACVP của NIST |
| `random` | 300 | Ngẫu nhiên, seed cố định |
| `fault` | 47 | Đầu vào sai hoặc bị sửa |
| `edge` | 1 741 | Wycheproof, CCTV, ACVP kiểm khóa |
| `kat1000` | 4 000 | 1000 KeyGen, 1000 Encaps, 2000 Decaps; nguồn gốc file chưa xác định, đáp án đã đối chiếu kyber-py |

- Cả sáu bộ đạt trên Verilator với RTL gốc. `basic`, `fault`, `random`, `edge` cũng đạt trên bản chuyển bằng sv2v.
- Icarus (4 trạng thái) mới chạy trên tập con, để kiểm giá trị X.
- Testbench còn kiểm luồng ngắt quãng ngẫu nhiên, reset giữa chừng, trạng thái đã xóa sau mỗi phép và số chu kỳ Decaps không đổi.
- Mutation test: 47 trên 48 mutant bị phát hiện, mutant còn lại tương đương với bản gốc.
- Chưa đo coverage đầy đủ, chưa mô phỏng netlist sau tổng hợp, chưa chứng minh hình thức.

## Nguồn tham khảo và giấy phép

Nguồn chuẩn, vector và công cụ tham khảo ghi ở [`REFERENCES.md`](REFERENCES.md) và [`vectors/MANIFEST.md`](vectors/MANIFEST.md); mỗi bộ vector theo giấy phép của nguồn đó.

Repo **chưa có giấy phép** cho mã nguồn, nên quyền sử dụng lại chưa được cấp.
