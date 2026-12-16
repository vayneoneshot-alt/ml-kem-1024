#!/usr/bin/env bash
# Dinh vi duong tong hop dai nhat: tong hop GIU PHAN CAP roi OpenSTA.
#   run_synhier.sh [khoi] [chu_ky_ns] [so_duong]     (mac dinh: mlkem_top 10 40)
#   PowerShell: .\scripts\run.ps1 synhier [khoi] [chu_ky_ns] [so_duong]
# Chi de BIET duong dai nhat di qua module nao, tu thanh ghi nao toi thanh ghi nao.
# KHONG thay run_synpdk.sh: so chinh thuc (dien tich, chu ky nho nhat) van lay tu ban lam phang,
# vi giu phan cap lam ABC toi uu tung module rieng nen so lech vai phan tram.
# Cung thu vien, cung 'dfflibmap' + 'abc -D' nhu run_synpdk.sh. Khong bo nho suy ra, khong check latch.
# Khac ban lam phang: khong 'flatten', chay 'autoname' de cell flip-flop mang ten thanh ghi,
# khong 'opt_clean -purge' de giu ten day dan (netlist lon hon, khong anh huong ket qua).
# Ket qua: build/<khoi>/syn_hier/
#   summary.txt     chu ky nho nhat uoc tinh, duong dai nhat (co ten cell va net), nhom theo module
#   paths.txt       <so_duong> duong xau nhat (moi diem cuoi mot duong): diem dau, diem cuoi, slack
#   groups.txt      dem so duong theo cap module va theo cap thanh ghi (diem dau -> diem cuoi)
#   timing.txt      ket qua OpenSTA day du
source "$(dirname "$0")/env.sh"
need sv2v yosys sta
[ $# -le 3 ] || die "dung: run_synhier.sh [khoi] [chu_ky_ns] [so_duong]"
b="${1:-mlkem_top}"; period="${2:-10}"; npaths="${3:-40}"
check_block "$b"
[[ "$period" =~ ^[0-9]+(\.[0-9]+)?$ ]] || die "chu ky phai la so (ns): $period"
[[ "$npaths" =~ ^[0-9]+$ ]] && [ "$npaths" -ge 1 ] || die "so duong phai la so nguyen >= 1: $npaths"
LIB="${LIBERTY:-$HOME/pdk/freepdk45/NangateOpenCellLibrary_typical.lib}"
[ -f "$LIB" ] || die "khong co thu vien $LIB (dat bien LIBERTY)"

out="build/$b/syn_hier"; rm -rf "$out"; mkdir -p "$out"

mapfile -t src < <(sv2v_args "rtl/$b/files.f")
sv2v -DSYNTHESIS "${src[@]}" > "$out/$b.v"
printf 'set_driving_cell BUF_X1\nset_load 10.0\n' > "$out/abc.constr"
ps="$(awk -v p="$period" 'BEGIN{printf "%d", p*1000}')"
map="dfflibmap -liberty $LIB; abc -liberty $LIB -constr $out/abc.constr -D $ps"

t=$SECONDS
echo "[1/2] tong hop giu phan cap ..."
yosys -q -l "$out/yosys.log" -p "read_liberty -lib $LIB; read_verilog $out/$b.v; synth -top mk_$b; $map; setundef -zero; hilomap -hicell LOGIC1_X1 Z -locell LOGIC0_X1 Z; insbuf -buf BUF_X1 A Z; opt_clean; autoname; tee -o $out/area.txt stat -liberty $LIB; write_verilog -noattr -noexpr -nohex -nodec $out/netlist.v" \
    || die "Yosys that bai, xem $out/yosys.log"
echo "      xong sau $((SECONDS - t)) s"

t=$SECONDS
echo "[2/2] OpenSTA, chu ky $period ns, $npaths duong ..."
cat > "$out/sta.tcl" <<TCL
read_liberty $LIB
read_verilog $out/netlist.v
link_design mk_$b
create_clock -name clk -period $period [get_ports clk]
set_input_delay 0 -clock clk [all_inputs]
set_output_delay 0 -clock clk [all_outputs]
puts "##### WORST"
report_checks -path_delay max -digits 3 -fields {fanout net}
puts "##### PATHS"
report_checks -path_delay max -digits 3 -format summary -group_count $npaths -unique_paths_to_endpoint
TCL
sta -no_splash -exit "$out/sta.tcl" > "$out/timing.txt" 2>&1 || { tail -20 "$out/timing.txt"; die "OpenSTA that bai"; }
echo "      xong sau $((SECONDS - t)) s"

awk '/^##### PATHS/{f=1; next} f' "$out/timing.txt" > "$out/paths.txt"
slack="$(awk '/slack \((MET|VIOLATED)\)/{print $1; exit}' "$out/timing.txt")"
[ -n "$slack" ] || { tail -20 "$out/timing.txt"; die "khong doc duoc slack, xem $out/timing.txt"; }

# Dong paths.txt co dang:  <cell>/<chan> (<loai>)   <cell>/<chan> (<loai>)   <slack>
# Ten flip-flop do 'autoname' dat: <ten thanh ghi>_DFF_X1_Q[_n]; tien to "a/b/" la duong phan cap.
# "Module" = duong phan cap cua cell (bo chi so [..]); cell o muc cao nhat = "(top)".
awk '
    function cell(s) { sub(/\/[^\/]*$/, "", s); return s }
    function modof(c,   t) { t=c; if (!sub(/\/[^\/]*$/, "", t)) return "(top)"; gsub(/\[[0-9]+\]/, "", t); return t }
    function regof(c) { sub(/_DFF[A-Z]*_X[0-9]+_Q(_[0-9]+)?$/, "", c); gsub(/\[[0-9]+\]/, "", c); return c }
    NF>=5 && $NF ~ /^-?[0-9.]+$/ && $1 ~ /\// {
        s=cell($1); e=cell($3)
        m[modof(s) "  ->  " modof(e)]++
        r[regof(s) "  ->  " regof(e)]++
    }
    END {
        print "Theo module (so duong, module diem dau -> module diem cuoi):"
        for (k in m) printf "%5d  %s\n", m[k], k | "sort -rn"
        close("sort -rn")
        print ""
        print "Theo thanh ghi (so duong, thanh ghi diem dau -> thanh ghi diem cuoi):"
        for (k in r) printf "%5d  %s\n", r[k], k | "sort -rn"
    }' "$out/paths.txt" > "$out/groups.txt"

{
    echo "===== DUONG DAI NHAT $b (giu phan cap, $(basename "$LIB")) ====="
    echo "Ngay: $(date '+%Y-%m-%d %H:%M')   commit: $(git rev-parse --short HEAD 2>/dev/null || echo '?')"
    echo "Day la so DINH VI, khong phai so chinh thuc (so chinh thuc: run_synpdk.sh)."
    echo
    awk -v p="$period" -v s="$slack" 'BEGIN{ d=p-s
        printf "Chu ky rang buoc (ns)          %8.3f\n", p
        printf "Slack xau nhat (ns)            %8.3f\n", s
        printf "Chu ky nho nhat uoc tinh (ns)  %8.3f   (ban giu phan cap)\n", d }'
    awk -v g=0.798 '/Chip area for (top )?module/{a=$NF} END{printf "Dien tich (um^2)                %8.0f   = %.1f kGE (gom ca RAM flip-flop)\n", a, a/g/1000}' "$out/area.txt"
    echo
    echo "Cac duong xau nhat, nhom theo module va thanh ghi (day du: $out/groups.txt):"
    head -30 "$out/groups.txt"
    echo
    echo "Duong xau nhat (cell va net): xem phan ##### WORST trong $out/timing.txt"
    echo "Danh sach $npaths duong: $out/paths.txt"
} | tee "$out/summary.txt"
echo "Da ghi: $out/summary.txt"
