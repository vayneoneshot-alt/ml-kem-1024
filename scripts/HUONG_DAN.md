# Hướng dẫn chạy mô phỏng, xem waveform và tổng hợp

Mọi công cụ RTL (Verilator 5.029, Icarus 13, sv2v 0.0.13, Yosys 0.46, GTKWave 3.4.0) nằm trong WSL `Ubuntu-22.04`, ở `~/oss-cad-suite/bin`. Script tự thêm thư mục này vào `PATH` (`scripts/env.sh`), không cần sửa `~/.bashrc`.

Có hai cách gọi, kết quả như nhau:

- Từ PowerShell, ở thư mục gốc dự án: `.\scripts\run.ps1 <lệnh> <đối số>`. Lệnh là một trong `gen`, `model`, `lint`, `block`, `core`, `wave`, `syn`, `mut`, `cov`, `menu`; `run.ps1` chuyển sang `scripts/run_<lệnh>.sh` trong WSL.
- Từ shell WSL, ở thư mục gốc dự án (`cd /mnt/c/hoctap/PROJECT_2/my_project`): `bash scripts/run_<lệnh>.sh <đối số>`.

Các ví dụ dưới đây viết theo dạng PowerShell. Mọi kết quả nằm trong `build/<khối>/...`; thư mục `build/` có thể xóa bất cứ lúc nào.

## 0. Bắt đầu nhanh: từ lúc mở WSL tới khi chạy test

1. Mở Ubuntu: bấm phím Windows, gõ `Ubuntu`, chọn **Ubuntu 22.04**. Hoặc trong PowerShell gõ `wsl -d Ubuntu-22.04`.
2. Vào thư mục dự án:

```bash
cd /mnt/c/hoctap/PROJECT_2/my_project
```

3. Chạy menu:

```bash
bash scripts/run_menu.sh
```

4. Trả lời lần lượt (Enter = lấy giá trị trong ngoặc vuông):
   - Bộ test: 1 `smoke`, 2 `basic`, 3 `random`, 4 `fault`, 5 `edge`, 6 `kat1000`.
   - Cấu hình: 1 Verilator RTL gốc, 2 Verilator sv2v, 3 Icarus RTL gốc, 4 Icarus sv2v.
   - Chạy bài nào: 1 cả bộ, 2 N bài đầu, 3 một bài theo tên.
   - Waveform: 1 không, 2 dump và mở GTKWave, 3 dump không mở.

Menu in ra lệnh `run_block.sh` tương đương trước khi chạy, rồi tóm tắt đạt hay không. Dừng giữa chừng: Ctrl+C. Thoát WSL: `exit`.

Kết quả: log ở `build/logs/<bộ>_<cấu hình>_<phần>.log`, waveform ở `build/waves/<bộ>_<cấu hình>_<phần>.fst` (chạy lại đúng lựa chọn đó thì ghi đè). Mở lại một waveform:

```bash
~/oss-cad-suite/bin/gtkwave build/waves/smoke_verilator_max1.fst
```

Không cần cài hay đặt `PATH` gì thêm khi dùng các script. Thiếu file vector (`chua co vectors/...`) thì sinh lại từ PowerShell: `.\scripts\run.ps1 gen`. Từ PowerShell cũng gọi menu được: `.\scripts\run.ps1 menu`.

## 1. Các khối

Mỗi khối `<k>` có `rtl/<k>/files.f` (module top `mk_<k>`) và `tb/<k>/files.f` (testbench `tb_<k>`). Khối có testbench:

`bf_unit`, `c_buf`, `clear_eng`, `codec`, `ctrl`, `host_if`, `keccak`, `mmul`, `pkg`, `poly_alu`, `poly_mem`, `regfile`, `sample_cbd2`, `sample_ntt`, và `mlkem_top` (cả core).

## 2. Mô phỏng

```powershell
.\scripts\run.ps1 block keccak
```

Mặc định là Verilator (2 trạng thái, nhanh). Các tùy chọn:

| Tùy chọn | Ý nghĩa |
|---|---|
| `--icarus` | Icarus Verilog (4 trạng thái, thấy X/Z), chậm hơn Verilator nhiều |
| `--sv2v` | Chuyển RTL sang Verilog-2005 bằng sv2v rồi mô phỏng bản đó (kiểm bản sẽ đưa vào tổng hợp) |
| `--neg` | Sau khi đạt, chạy thêm các bài lỗi cố ý trong `tb/<k>/neg.txt`; mỗi bài phải bị testbench bắt |
| `--wave` | Dump waveform (mục 3) |
| `--cov` | Đo coverage line + toggle (chỉ Verilator, RTL gốc) |
| `+...` | Mọi đối số bắt đầu bằng `+` được chuyển nguyên cho testbench (plusarg) |

Mỗi lần chạy: lint khối (Verilator `-Wall`), build, chạy. Đạt khi mã thoát bằng 0 và log có dòng `TB PASS`; script in `BLOCK PASS: <k> (<trình mô phỏng>)`. Log: `build/<k>/<sim>[_sv2v]/build.log` và `run.log`.

### Testbench cả core

`core` là cách gọi gọn của `block mlkem_top`. Testbench đọc `vectors/<bộ>/cases.vec`; các bộ: `smoke`, `basic`, `random`, `fault`, `edge`, `kat1000` (4 000 bài).

| Plusarg | Ý nghĩa |
|---|---|
| `+suite=<bộ>` | Bộ vector (mặc định `smoke`) |
| `+only=<tên>` | Chỉ chạy bài có tên này |
| `+max=<n>` | Chạy tối đa n bài |
| `+stride=<n>` | Chỉ chạy bài thứ 0, n, 2n, ... (tập con cho Icarus) |
| `+rand`, `+seed=<n>` | `in_valid` / `out_ready` ngẫu nhiên (luồng ngắt quãng) |
| `+rst_test` | Trước mỗi bài: kéo reset giữa chừng, kiểm tự xóa |
| `+s5=<n>` | Kiểm số chu kỳ Decaps không đổi khi `c` bị sửa (không dùng cùng `+rand`) |
| `+prof` | In số chu kỳ trung bình mỗi op, chia theo loại lệnh microcode |
| `+maxfail=<n>` | Dừng sau n bài sai (mặc định 5) |

Ví dụ:

```powershell
.\scripts\run.ps1 core +suite=basic
.\scripts\run.ps1 core +suite=random +rand +seed=7
.\scripts\run.ps1 core --icarus +suite=fault +stride=5
.\scripts\run.ps1 core --sv2v +suite=basic +s5=2
.\scripts\run.ps1 core +suite=basic +prof
```

Thời gian tham khảo (Verilator, sau khi build): một op khoảng 11 000–15 000 chu kỳ (`syn/report.md` mục 3). Icarus chậm hơn nhiều, nên dùng `+max` hoặc `+stride`.

## 3. Waveform và GTKWave

### Dump và mở trong một lệnh

```powershell
.\scripts\run.ps1 wave clear_eng
.\scripts\run.ps1 wave mlkem_top +max=1
.\scripts\run.ps1 wave mlkem_top --icarus +only=<tên bài> +wave_from=5000 +wave_to=8000
```

`wave` mô phỏng với `--wave` rồi mở GTKWave (cửa sổ hiện qua WSLg). Lệnh chờ đến khi đóng GTKWave. Testbench báo sai thì GTKWave vẫn mở, để gỡ lỗi; mã thoát vẫn báo sai.

Tùy chọn của `wave`: `--icarus`, `--sv2v`, plusarg như mục 2, và `--no-run` (không mô phỏng lại, chỉ mở file wave đã có của trình mô phỏng tương ứng).

### Chỉ dump, không mở

```powershell
.\scripts\run.ps1 block mlkem_top --wave +max=1
```

File ra: `build/<k>/<sim>[_sv2v]_wave/wave.fst` (định dạng FST, nhỏ hơn VCD nhiều). Mở bằng bất kỳ GTKWave nào: `gtkwave build/<k>/verilator_wave/wave.fst`. Cần VCD thì đổi bằng `fst2vcd wave.fst > wave.vcd` (có sẵn trong oss-cad-suite).

### Cửa sổ dump

Đơn vị là chu kỳ clock testbench (clock chu kỳ 10 đơn vị thời gian, tính từ đầu mô phỏng, kể cả thời gian reset):

| Plusarg | Ý nghĩa |
|---|---|
| `+wave_from=<n>` | Bắt đầu dump ở chu kỳ n (mặc định 0) |
| `+wave_to=<n>` | Ngừng dump ở chu kỳ n. **Chỉ có tác dụng trên Icarus**: Verilator 5.029 bỏ qua `$dumpoff`, nên vẫn dump tới cuối |
| `+wave_stop` | Dừng hẳn mô phỏng ở chu kỳ `wave_to` (cả hai trình mô phỏng). Khi đó script in `WAVE STOP ...` và **không** báo đạt hay sai, vì testbench chưa chạy hết |

Ví dụ chỉ xem 2 000 chu kỳ đầu của KeyGen đầu tiên trên Verilator: `+max=1 +wave_to=2000 +wave_stop`.

### Tìm tín hiệu trong GTKWave

- Testbench được bọc trong module `wave_top` do script sinh ra; mọi tín hiệu nằm dưới `wave_top.tb` (ví dụ core: `wave_top.tb.dut.u_ctrl.st_q`).
- Nội dung các mảng RAM/ROM lớn (`poly_mem`, `c_buf`, ROM microcode) **không** có trong waveform (Verilator chỉ trace mảng tới 32 phần tử, Icarus không dump mảng). Xem dữ liệu RAM qua các cổng đọc/ghi của `u_ram`.
- Lưu bộ tín hiệu đã chọn: trong GTKWave chọn File > Write Save File As, lưu vào `tb/<k>/wave.gtkw`. Lần sau `wave <k>` tự nạp file này.

### Kích thước và thời gian (đo trên máy này)

| Lần chạy | File FST | Thời gian |
|---|---|---|
| `clear_eng` Verilator, cả testbench | khoảng 0,8 MB | vài giây |
| `mlkem_top` Verilator `+max=3` (KeyGen, Encaps, Decaps) | khoảng 10 MB | khoảng 12 giây |
| `mlkem_top` Icarus `+max=1 +wave_to=3000` | khoảng 0,5 MB | khoảng 3 giây |

Dump cả bộ lớn (ví dụ `+suite=edge`) cho file hàng GB; nên giới hạn bằng `+only`, `+max` và cửa sổ dump.

## 4. Tổng hợp (Yosys)

```powershell
.\scripts\run.ps1 syn mlkem_top
.\scripts\run.ps1 syn mlkem_top --flat
.\scripts\run.ps1 syn mlkem_top --mem
.\scripts\run.ps1 syn poly_alu --flat --netlist
```

Mọi chế độ: sv2v `-DSYNTHESIS` (bỏ phần assertion `ifndef SYNTHESIS`) rồi Yosys generic (không thư viện cell, không ra tần số). Khối nào có `rtl/<k>/files.f` đều tổng hợp được.

| Chế độ | Thư mục kết quả | Nội dung |
|---|---|---|
| mặc định | `build/<k>/syn/` | `synth` giữ phân cấp: `stat.txt` (số cell, flip-flop theo module), `ltp.txt` (đường logic dài nhất **trong từng module**). Báo lỗi nếu có latch |
| `--flat` | `build/<k>/syn_flat/` | `synth -flatten`: `stat.txt`, `check.txt` (báo lỗi nếu có vòng tổ hợp), `ltp.txt` (đường dài nhất của cả thiết kế, xuyên qua module, là thước đo thay cho tần số) |
| `--mem` | `build/<k>/syn_mem/` | Chỉ suy ra bộ nhớ, không ánh xạ: `mem.txt` liệt kê mỗi bộ nhớ (module/tên, số từ × độ rộng, số cổng đọc/ghi). Một module dùng hai lần (ví dụ hai bank `poly_mem` cùng tham số) chỉ hiện một dòng |
| `--netlist` | thêm vào thư mục trên | `netlist.v`: netlist cell generic của Yosys. Với `mlkem_top` file lớn và chạy lâu |

`yosys.log` trong mỗi thư mục là log đầy đủ. `mlkem_top` có thể mất vài phút mỗi chế độ. Số liệu đã đo và cách đọc ở `syn/report.md`.

## 5. Lệnh khác

| Lệnh | Ý nghĩa |
|---|---|
| `.\scripts\run.ps1 lint [khối ...]` | Lint Verilator `-Wall` (không đối số: mọi khối) |
| `.\scripts\run.ps1 gen` | Sinh lại hằng số, ROM microcode, bộ vector, vết (Python trên Windows) |
| `.\scripts\run.ps1 model smoke basic` | Chạy mô hình Python trên các bộ vector |
| `.\scripts\run.ps1 mut [id ...]` | Mutation test (`scripts/mutants.txt`), chạy lâu |
| `.\scripts\run.ps1 cov` / `cov --report` | Coverage cả dự án, chạy rất lâu; `--report` chỉ in lại báo cáo |

## 6. Lỗi thường gặp

- `thieu cong cu ...`: chưa có oss-cad-suite ở `~/oss-cad-suite` trong WSL (hoặc đặt biến `OSS_CAD`).
- `khong co man hinh (WSLg)`: WSL không có WSLg; mở file `.fst` bằng GTKWave cài trên Windows.
- `--wave va --cov khong dung cung nhau`, `--wave khong chay --neg`: bỏ một trong hai tùy chọn.
- Verilator báo lỗi độ rộng khi sửa testbench: Verilator coi cảnh báo độ rộng (`WIDTH...`) là lỗi build; sửa cho khớp độ rộng.
