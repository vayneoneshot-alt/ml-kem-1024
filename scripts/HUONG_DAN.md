# Hướng dẫn chạy mô phỏng và tổng hợp

## Chuẩn bị

1. Mở Ubuntu: bấm phím Windows, gõ `Ubuntu`, chọn **Ubuntu 22.04**. Hoặc trong PowerShell gõ `wsl -d Ubuntu-22.04`.
2. Vào thư mục dự án:

```bash
cd /mnt/c/hoctap/PROJECT_2/my_project
```

Không cần đặt `PATH`: script tự làm. Mọi kết quả nằm trong `build/`.

## 1. Mô phỏng: menu

```bash
bash scripts/run_menu.sh
```

Từ PowerShell (ở thư mục dự án): `.\scripts\run.ps1 menu`.

Trả lời lần lượt, gõ số rồi Enter; chỉ Enter là lấy giá trị trong ngoặc vuông.

| Câu hỏi | Lựa chọn |
|---|---|
| Bộ test | 1 `smoke` (4 bài), 2 `basic` (60), 3 `random` (300), 4 `fault` (47), 5 `edge` (1741), 6 `kat1000` (4000) |
| Cấu hình | 1 Verilator RTL gốc, 2 Verilator sv2v, 3 Icarus RTL gốc, 4 Icarus sv2v |
| Chạy bài nào | 1 cả bộ, 2 N bài đầu, 3 một bài theo tên |
| Waveform | 1 không, 2 dump và mở GTKWave, 3 dump không mở |

Cuối cùng menu in `DAT` hoặc `KHONG DAT`. Dừng giữa chừng: Ctrl+C.

| Kết quả | Vị trí |
|---|---|
| Log | `build/logs/<bộ>_<cấu hình>_<phần>.log` |
| Waveform | `build/waves/<bộ>_<cấu hình>_<phần>.fst` |

Chạy lại đúng lựa chọn cũ thì ghi đè. Khi dump hơn 20 bài, menu cảnh báo dung lượng và hỏi lại.

Mở lại một waveform (tên file theo lần chạy của bạn):

```bash
~/oss-cad-suite/bin/gtkwave build/waves/smoke_verilator_max1.fst
```

Tín hiệu nằm dưới `wave_top.tb`, ví dụ `wave_top.tb.dut.u_ctrl.st_q`.

Báo `chua co vectors/...` thì sinh vector từ PowerShell: `.\scripts\run.ps1 gen`.

## 2. Tổng hợp với Nangate45: synpdk

```bash
bash scripts/run_synpdk.sh mlkem_top 10
```

Từ PowerShell: `.\scripts\run.ps1 synpdk mlkem_top 10`.

Hai đối số, bỏ được cả hai:

- **Khối** (mặc định `mlkem_top`, tức cả lõi). Thử nhanh bằng khối nhỏ, ví dụ `clear_eng`.
- **Chu kỳ ràng buộc** tính bằng ns (mặc định 10).

Thư viện mặc định: `~/pdk/freepdk45/NangateOpenCellLibrary_typical.lib`; đổi bằng biến `LIBERTY=<đường dẫn>`. Thư viện có bản quyền, không chép vào dự án.

Bốn bước script chạy:

1. Suy ra bộ nhớ.
2. Tổng hợp giữ phân cấp: diện tích theo khối, dừng nếu có latch.
3. Tổng hợp làm phẳng: kiểm vòng tổ hợp, tạo netlist.
4. OpenSTA: slack và tần số ước tính.

Kết quả trong `build/<khối>/syn_pdk/`:

| File | Nội dung |
|---|---|
| `summary.txt` | **Bảng tóm tắt**: diện tích (µm², kGE), slack, tần số, số cell, flip-flop, latch, `check`, bộ nhớ |
| `area_hier.txt` | Diện tích theo module |
| `timing.txt` | Đường tới hạn |
| `netlist.v` | Netlist cell Nangate45 |
| `yosys_hier.log`, `yosys_flat.log` | Log đầy đủ |

Khi đọc số:

- RAM được dựng bằng flip-flop (thư viện không có SRAM), nên bảng tách riêng diện tích RAM và logic.
- Tần số là ước tính trước layout (không trễ dây, không cây clock), một góc typical 1,1 V, 25 °C.
