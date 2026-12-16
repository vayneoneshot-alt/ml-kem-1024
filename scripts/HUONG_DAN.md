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

## 2b. Định vị đường dài nhất: synhier

Dùng khi cần biết đường 3,306 ns đi **từ thanh ghi nào tới thanh ghi nào, qua module nào** (ví dụ trước khi làm OPT2). Báo cáo của `synpdk` không trả lời được vì netlist làm phẳng mất tên.

```bash
bash scripts/run_synhier.sh mlkem_top 10 40
```

Từ PowerShell: `.\scripts\run.ps1 synhier mlkem_top 10 40`.

Ba đối số, bỏ được cả ba: khối (mặc định `mlkem_top`), chu kỳ ràng buộc ns (mặc định 10), số đường xấu nhất lấy ra (mặc định 40, mỗi điểm cuối một đường).

Script dùng cùng thư viện, cùng `dfflibmap` + `abc -D` và cùng OpenSTA như `synpdk`, khác ở chỗ:

- **Giữ phân cấp** (không `flatten`), nên đường đi mang tên module, ví dụ `g_lane[6].u_bf/u_mmul/...`.
- Chạy `autoname` nên cell flip-flop mang tên thanh ghi (`pc[0]_DFF_X1_Q_8`, `x1_DFF_X1_Q_1`).
- Không có bước suy ra bộ nhớ và không kiểm latch. Nhanh hơn `synpdk`.

Kết quả trong `build/<khối>/syn_hier/`:

| File | Nội dung |
|---|---|
| `summary.txt` | Chu kỳ nhỏ nhất ước tính, và các đường xấu nhất gom theo module và theo thanh ghi |
| `groups.txt` | Bảng gom đầy đủ: số đường theo cặp (điểm đầu → điểm cuối) |
| `paths.txt` | Từng đường: điểm đầu, điểm cuối, slack |
| `timing.txt` | Phần `##### WORST`: đường xấu nhất từng cell, có tên net và fanout |
| `netlist.v` | Netlist phân cấp |

Cách đọc:

- Xem `summary.txt` trước. Nếu hầu hết các đường cùng một cặp thanh ghi thì đó là điểm nghẽn; nếu rải ra nhiều cặp thì sửa một chỗ không đủ.
- Phần `##### WORST` trong `timing.txt` cho thấy đường qua những cell nào (ví dụ chuỗi `BUF`, `MUX2`, `XOR2`, `AOI`) để biết thời gian mất ở mux đọc RAM, phép trừ hay bộ nhân.
- **Đây là số định vị, không phải số chính thức.** Giữ phân cấp làm ABC tối ưu từng module riêng nên chu kỳ nhỏ nhất lệch vài phần trăm so với `synpdk`. Chỉ lấy chu kỳ từ `synpdk`. Sau khi sửa RTL, đo lại bằng `synpdk` rồi đặt cạnh các bảng trong `syn/anchor_ref.md`.
- Chạy cả `mlkem_top` có thể mất vài phút và nhiều RAM (xem mục "Tăng bộ nhớ cho WSL"). Thử trước bằng một khối nhỏ, ví dụ `poly_alu`, chạy khoảng 10 giây.
- Ví dụ đã chạy thử: `poly_alu` cho 3,322 ns, đường từ `pc` (thanh ghi pha của `poly_alu`) tới `x1` của `mmul` trong `bf_unit`. Đây là kiểm tra script chạy đúng, không phải kết luận cho cả core.

## 3. So sánh với công trình đối chiếu (cùng thư viện Nangate45)

Công trình đối chiếu (`mlkem1024_unprotected_ba62b09`) do tác giả khác làm trên SKY130 (130 nm). Để so diện tích cho công bằng, chạy RTL của họ qua **đúng flow của mục 2** (cùng thư viện Nangate45, cùng `dfflibmap` + `abc -D`, cùng OpenSTA).

```bash
bash scripts/run_synpdkref.sh
```

Từ PowerShell: `.\scripts\run.ps1 synpdkref`.

Tham số, bỏ được cả hai:

- **Thư mục mã nguồn** của công trình đối chiếu (thư mục chứa `rtl/` và `scripts/core_files.sh`). Mặc định:
  `../mlkem1024_unprotected_ba62b09/mlkem1024_unprotected_ba62b09` (tính từ thư mục dự án). Đổi bằng tham số 1 hoặc biến `REF_DIR=<đường dẫn>`.
- **Chu kỳ ràng buộc** (ns), mặc định 10, giống mục 2.

Biến môi trường:

| Biến | Ý nghĩa | Mặc định |
|---|---|---|
| `QUICK=1` | Chỉ tổng hợp giữ phân cấp, lấy diện tích theo khối; bỏ làm phẳng và STA (nhanh hơn nhiều) | tắt |
| `LIBERTY` | Đường dẫn thư viện, như mục 2 | `~/pdk/freepdk45/NangateOpenCellLibrary_typical.lib` |
| `REF_TOP` | Module top của họ | `mlkem_core` |
| `REF_MEM` | Module bộ nhớ flip-flop của họ (tính vào "RAM") | `poly_slot` |

Ví dụ chỉ lấy diện tích: `QUICK=1 bash scripts/run_synpdkref.sh`.

Các bước script chạy:

0. `sv2v` các file RTL của họ (danh sách file lấy từ `scripts/core_files.sh` của họ), ra `core_sv2v.v`.
1. Tổng hợp giữ phân cấp, ra diện tích theo khối (`area_blocks.txt`).
2. Tổng hợp làm phẳng, giữ riêng `poly_slot` như họ làm (nếu làm phẳng cả bộ nhớ thì rất nặng); kiểm vòng tổ hợp, ra netlist.
3. OpenSTA: slack và tần số ước tính.

Kết quả trong `build/ref/syn_pdk/`:

| File | Nội dung |
|---|---|
| `summary.txt` | Bảng tóm tắt: diện tích theo khối, tổng, bộ nhớ, logic (µm² và kGE), flip-flop, slack, tần số |
| `area_blocks.txt` | Diện tích từng khối con của top, đã cộng cả cây con |
| `area_hier.txt` | Đầu ra gốc của Yosys `stat` |
| `timing.txt`, `netlist.v` | Đường tới hạn và netlist (không có khi `QUICK=1`) |
| `yosys_hier.log`, `yosys_flat.log` | Log đầy đủ |

**Lưu ý khi chạy:**

- Tốn bộ nhớ và thời gian hơn mục 2 vì lõi của họ có khoảng 145 000 flip-flop. Nếu Yosys báo hết bộ nhớ, xem "Tăng bộ nhớ cho WSL" bên dưới. Máy hiện cấp cho WSL khoảng 3 GB.
- Chạy trong Ubuntu (WSL), cần `sv2v`, `yosys`, `sta`, `python3` như mục 2.
- Ngày giờ và thư viện được ghi trong `summary.txt` để truy vết.

### Lệnh đầy đủ: làm phẳng + STA ở 10 ns, diện tích tách bộ nhớ

Chạy trong Ubuntu (đã `cd /mnt/c/hoctap/PROJECT_2/my_project`). Tham số 1 là thư mục mã nguồn của họ, tham số 2 là chu kỳ ràng buộc 10 ns:

```bash
bash scripts/run_synpdkref.sh ../mlkem1024_unprotected_ba62b09/mlkem1024_unprotected_ba62b09 10
```

Từ PowerShell (dùng dấu `/` trong đường dẫn):

```powershell
.\scripts\run.ps1 synpdkref ../mlkem1024_unprotected_ba62b09/mlkem1024_unprotected_ba62b09 10
```

Lệnh này chạy cả ba bước: giữ phân cấp (diện tích theo khối), làm phẳng với `poly_slot` giữ riêng (kiểm vòng tổ hợp, netlist), rồi OpenSTA ở 10 ns. Không đặt `QUICK=1`.

"Không tính bộ nhớ": bộ nhớ flip-flop (module `poly_slot`, 32 bản) được tính riêng. Bảng trong `summary.txt` có ba dòng cuối:

```
Tong                  ... um^2 = ... kGE
  bo nho (poly_slot)  ... um^2 = ... kGE
  logic (tru bo nho)  ... um^2 = ... kGE     <- dòng dùng để so
```

Đọc kết quả:

```bash
cat build/ref/syn_pdk/summary.txt          # tóm tắt: diện tích, slack, tần số
cat build/ref/syn_pdk/area_blocks.txt      # diện tích từng khối
```

### Tăng bộ nhớ cho WSL

Mặc định WSL2 chỉ được dùng khoảng một nửa RAM Windows. Máy này có 7,7 GB RAM nên WSL chỉ có khoảng 3 GB, không đủ cho lõi của họ.

1. Trong PowerShell, tạo (hoặc mở) file cấu hình:

   ```powershell
   notepad $env:USERPROFILE\.wslconfig
   ```

2. Ghi vào file (gợi ý cho máy 7,7 GB RAM):

   ```ini
   [wsl2]
   memory=5GB
   swap=8GB
   ```

3. Lưu file, rồi tắt WSL để áp dụng:

   ```powershell
   wsl --shutdown
   ```

4. Mở lại Ubuntu và kiểm tra:

   ```bash
   free -m
   ```

   Cột `total` của dòng `Mem:` phải ra khoảng 4 700–4 900 MB (nhân Linux giữ lại một phần nên nhỏ hơn 5 GB cấp; `free -g` làm tròn xuống nên chỉ hiện 4). Dòng `Swap:` phải ra khoảng 8 192 MB: nếu có số này là WSL đã đọc `.wslconfig`. Sau đó chạy lại `run_synpdkref.sh`.

Ảnh hưởng khi tăng:

- `memory` chỉ là **trần**, không phải chiếm trước. WSL dùng đến đâu lấy đến đó; không chạy gì thì Windows vẫn dùng được gần hết RAM. Tuy nhiên Linux giữ bộ đệm file, nên RAM do WSL chiếm có thể không trả về Windows ngay.
- Đặt quá cao thì Windows thiếu RAM và máy chậm hoặc treo khi Yosys dùng hết trần. Với 7,7 GB, không nên vượt khoảng 5–6 GB; để lại ít nhất 2 GB cho Windows.
- `swap` là bộ nhớ ảo trên đĩa (file `swap.vhdx`, chiếm tới 8 GB ổ cứng khi cần). Nó giúp tiến trình không bị hệ điều hành giết khi vượt RAM, nhưng chậm hơn RAM rất nhiều. Nếu Yosys phải dùng swap nhiều thì tổng hợp sẽ rất lâu.
- `wsl --shutdown` **tắt mọi tiến trình đang chạy trong WSL**. Đừng chạy khi còn một lần tổng hợp hay mô phỏng đang dở.
- Cấu hình áp dụng cho mọi bản Linux trong WSL2 của máy, không riêng Ubuntu-22.04.
- Chưa biết lõi của họ cần chính xác bao nhiêu RAM. Nếu 5 GB vẫn hết, có thể thử 6 GB, hoặc chạy `QUICK=1` (chỉ giữ phân cấp, nhẹ hơn nhiều) để lấy diện tích trước.

### Đặt hai bên cạnh nhau

Cả hai công trình đều in bảng theo cùng một cách bằng `scripts/hier_area.py` (cộng diện tích cây con, tách bộ nhớ khỏi logic):

```bash
# của bạn
python3 scripts/hier_area.py build/mlkem_top/syn_pdk/area_hier.txt --mem mk_ram_1r1w
# của họ
python3 scripts/hier_area.py build/ref/syn_pdk/area_hier.txt --mem poly_slot
```

So dòng **"logic (trừ bộ nhớ)"**: đó là phần diện tích không tính mảng nhớ flip-flop. Hai bên khác nhau về kiến trúc: họ có 5 lõi Keccak (bạn 1) và 32 slot nhớ (bạn 16), nên khi so nên đối chiếu từng khối chứ không chỉ tổng. Chu kỳ so riêng trong báo cáo của họ (`GATE2_REPORT.md` §6): KeyGen 5 876, Encaps 6 584, Decaps 8 988; số của bạn trừ 512 chu kỳ `CLEAR` là 7 595, 8 256, 11 452.

**Giới hạn của phép so:** vẫn khác phiên bản Yosys (họ 0,33, bạn 0,46) và họ có thêm phần kiểm tra dư, `scrub`, bộ so sánh hệ số mà bạn không có. Số này vẫn tốt hơn so kGE thô giữa hai công nghệ, nhưng chưa phải so sánh tuyệt đối.
