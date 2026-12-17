#!/usr/bin/env bash
# Tong hop voi thu vien cell chuan (FreePDK45 / Nangate45) va phan tich thoi gian bang OpenSTA.
#   run_synpdk.sh [khoi] [chu_ky_ns]      (mac dinh: mlkem_top 10)
#   PowerShell: .\scripts\run.ps1 synpdk [khoi] [chu_ky_ns]
# Thu vien KHONG nam trong repo (ban quyen Nangate); mac dinh
# ~/pdk/freepdk45/NangateOpenCellLibrary_typical.lib, doi bang bien LIBERTY=<duong dan>.
# Bon buoc: (1) suy ra bo nho (truoc anh xa, khong phu thuoc thu vien);
# (2) giu phan cap -> dien tich theo module, bat latch; (3) lam phang -> check vong to hop,
# netlist cell, so cell / flip-flop; (4) OpenSTA tren netlist do.
# Ket qua: build/<khoi>/syn_pdk/, tom tat summary.txt.
# Gioi han: truoc layout (khong tre day, khong cay clock), mot goc typical 1.1 V 25 C;
# RAM van la flip-flop (Nangate khong co SRAM).
source "$(dirname "$0")/env.sh"
need sv2v yosys sta
[ $# -le 2 ] || die "dung: run_synpdk.sh [khoi] [chu_ky_ns]"
b="${1:-mlkem_top}"; period="${2:-10}"
check_block "$b"
[[ "$period" =~ ^[0-9]+(\.[0-9]+)?$ ]] || die "chu ky phai la so (ns): $period"
LIB="${LIBERTY:-$HOME/pdk/freepdk45/NangateOpenCellLibrary_typical.lib}"
[ -f "$LIB" ] || die "khong co thu vien $LIB (dat bien LIBERTY)"

out="build/$b/syn_pdk"; rm -rf "$out"; mkdir -p "$out"

mapfile -t src < <(sv2v_args "rtl/$b/files.f")
sv2v -DSYNTHESIS "${src[@]}" > "$out/$b.v"
printf 'set_driving_cell BUF_X1\nset_load 10.0\n' > "$out/abc.constr"
ps="$(awk -v p="$period" 'BEGIN{printf "%d", p*1000}')"
map="dfflibmap -liberty $LIB; abc -liberty $LIB -constr $out/abc.constr -D $ps"

t=$SECONDS
echo "[1/4] suy ra bo nho ..."
"$ROOT/scripts/run_syn.sh" "$b" --mem > "$out/mem.log" 2>&1 || { tail -20 "$out/mem.log"; die "suy ra bo nho that bai"; }
cp "build/$b/syn_mem/mem.txt" "$out/mem.txt"
echo "      xong sau $((SECONDS - t)) s"

t=$SECONDS
echo "[2/4] giu phan cap (dien tich theo module) ..."
yosys -q -l "$out/yosys_hier.log" -p "read_verilog $out/$b.v; synth -top mk_$b; tee -o $out/stat_pre.txt stat; $map; opt_clean; tee -o $out/area_hier.txt stat -liberty $LIB" \
    || die "Yosys (giu phan cap) that bai, xem $out/yosys_hier.log"
echo "      xong sau $((SECONDS - t)) s"
if grep -qi 'dlatch' "$out/stat_pre.txt"; then die "co latch trong $b, xem $out/stat_pre.txt"; fi

t=$SECONDS
echo "[3/4] lam phang (check, netlist) ..."
yosys -q -l "$out/yosys_flat.log" -p "read_liberty -lib $LIB; read_verilog $out/$b.v; synth -flatten -top mk_$b; tee -o $out/check.txt check; $map; setundef -zero; hilomap -hicell LOGIC1_X1 Z -locell LOGIC0_X1 Z; splitnets; insbuf -buf BUF_X1 A Z; opt_clean -purge; tee -o $out/area_flat.txt stat -liberty $LIB; write_verilog -noattr -noexpr -nohex -nodec $out/netlist.v" \
    || die "Yosys (lam phang) that bai, xem $out/yosys_flat.log"
echo "      xong sau $((SECONDS - t)) s"
if grep -qi 'found logic loop' "$out/check.txt"; then die "co vong to hop, xem $out/check.txt"; fi
probs="$(grep -o 'Found and reported [0-9]* problems' "$out/check.txt" | grep -o '[0-9]*' | head -1)"
if grep -qE '^\s+\$' "$out/area_flat.txt"; then die "con cell chua anh xa vao thu vien, xem $out/area_flat.txt"; fi

t=$SECONDS
echo "[4/4] OpenSTA, chu ky $period ns ..."
cat > "$out/sta.tcl" <<EOF
read_liberty $LIB
read_verilog $out/netlist.v
link_design mk_$b
create_clock -name clk -period $period [get_ports clk]
set_input_delay 0 -clock clk [all_inputs]
set_output_delay 0 -clock clk [all_outputs]
report_checks -path_delay max -digits 3
report_tns
EOF
sta -no_splash -exit "$out/sta.tcl" > "$out/timing.txt" 2>&1 || { tail -20 "$out/timing.txt"; die "OpenSTA that bai"; }
echo "      xong sau $((SECONDS - t)) s"
slack="$(awk '/slack \((MET|VIOLATED)\)/{print $1; exit}' "$out/timing.txt")"
[ -n "$slack" ] || { tail -20 "$out/timing.txt"; die "khong doc duoc slack, xem $out/timing.txt"; }

# dien tich: tong (module top) va phan RAM (module mk_ram_1r1w x so lan dung)
total="$(awk '/Chip area for (top )?module/{a=$NF} END{print a}' "$out/area_hier.txt")"
ram="$(awk '
    /^=== design hierarchy ===/{h=1; next}
    /^=== /{m=$2; h=0}
    /Chip area for module/{ if (m ~ /mk_ram_1r1w/) area[m]=$NF }
    h && NF==2 && $1 ~ /mk_ram_1r1w/ { cnt[$1]+=$2 }
    END{ for (k in area) { n=(k in cnt)?cnt[k]:1; s+=area[k]*n } printf "%.1f", s }' "$out/area_hier.txt")"
nand2="$(awk '/^[ \t]*cell \(NAND2_X1\)/{f=1} f && /^[ \t]*area/{gsub(/[^0-9.]/,"",$NF); print $NF; exit}' "$LIB")"
[ -n "$nand2" ] || nand2=0.798

# so cell trong netlist phang
# (co module giu rieng, vi du mk_dup_ff keep_hierarchy: stat in tung module roi tong "design
#  hierarchy"; khi do chi dem phan tong de khong cong trung)
read -r cells ffs latches < <(awk '
    /^=== design hierarchy ===/{h=1}
    /Number of cells:/{c=$NF}
    /^ +S?DFF[A-Z]*_X[0-9]+ +[0-9]+$/{f+=$NF; if (h) fh+=$NF}
    /^ +(DLH|DLL|TLAT)[A-Z]*_X[0-9]+ +[0-9]+$/{l+=$NF; if (h) lh+=$NF}
    END{ if (h) print c+0, fh+0, lh+0; else print c+0, f+0, l+0 }' "$out/area_flat.txt")

{
    echo "===== TONG HOP $b VOI THU VIEN $(basename "$LIB") ====="
    echo "Ngay: $(date '+%Y-%m-%d %H:%M')   commit: $(git rev-parse --short HEAD 2>/dev/null || echo '?')"
    echo "SHA-256 thu vien: $(sha256sum "$LIB" | cut -c1-64)"
    echo "Cong cu: $(yosys -V | cut -d' ' -f1-2), OpenSTA $(sta -version)"
    echo
    awk -v t="$total" -v r="$ram" -v g="$nand2" 'BEGIN{
        printf "Dien tich tong (um^2)          %12.1f   = %.1f kGE\n", t, t/g/1000
        printf "  trong do RAM bang flip-flop  %12.1f\n", r
        printf "  phan con lai (logic)         %12.1f   = %.1f kGE\n", t-r, (t-r)/g/1000
        printf "(1 GE = NAND2_X1 = %s um^2; so theo module: area_hier.txt)\n", g }'
    echo
    awk -v p="$period" -v s="$slack" 'BEGIN{
        d=p-s
        printf "Chu ky rang buoc (ns)          %12.3f\n", p
        printf "Slack xau nhat (ns)            %12.3f   %s\n", s, (s>=0 ? "DAT" : "KHONG DAT")
        printf "Chu ky nho nhat uoc tinh (ns)  %12.3f\n", d
        printf "Tan so uoc tinh (MHz)          %12.1f   (truoc layout)\n", 1000/d }'
    echo
    printf 'So cell (netlist phang)        %12s\n' "$cells"
    printf 'Flip-flop                      %12s\n' "$ffs"
    printf 'Latch                          %12s\n' "$latches"
    printf "Van de do 'check' bao          %12s\n" "${probs:-?}"
    echo
    echo "Bo nho suy ra (module/ten, so tu x do rong):"
    sed 's/^\$paramod\$[0-9a-f]*\\/(tham so) /' "$out/mem.txt"
    echo
    echo "Duong toi han: $out/timing.txt"
} | tee "$out/summary.txt"
echo "Da ghi: $out/summary.txt"
