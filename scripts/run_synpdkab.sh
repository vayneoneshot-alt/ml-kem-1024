#!/usr/bin/env bash
# Tong hop BASELINE ADAMS BRIDGE DA CAT TIA (ML-KEM_baseline/src_op) bang CHINH flow cua run_synpdkref.sh:
# cung thu vien Nangate45, cung lenh dfflibmap + abc -D <chu ky> -constr, cung STA. Bo nho (abr_1r1w_ram)
# thanh flip-flop, giu thanh module rieng de tach dien tich logic / bo nho.
#   run_synpdkab.sh [thu_muc_src_op] [chu_ky_ns]       (mac dinh: ../ML-KEM_baseline/src_op, 10)
#   QUICK=1 run_synpdkab.sh        chi tong hop giu phan cap
# Nguon: sim/filelist.f cua src_op (bo dong */tb/*) + fpga/mlkem_synth_top.sv (abr_top + abr_mem_top).
# Ket qua: build/abref/syn_pdk/ (summary.txt, area_hier.txt, area_blocks.txt, timing.txt, netlist.v).
source "$(dirname "$0")/env.sh"
need sv2v yosys sta python3
[ $# -le 2 ] || die "dung: run_synpdkab.sh [thu_muc_src_op] [chu_ky_ns]"
REF="${1:-${AB_DIR:-$ROOT/../ML-KEM_baseline/src_op}}"
period="${2:-10}"
TOP="mlkem_synth_top"
MEMRX="abr_1r1w_ram"
[ -f "$REF/sim/filelist.f" ] || die "khong thay $REF/sim/filelist.f"
REF="$(cd "$REF" && pwd)"
[[ "$period" =~ ^[0-9]+(\.[0-9]+)?$ ]] || die "chu ky phai la so (ns): $period"
LIB="${LIBERTY:-$HOME/pdk/freepdk45/NangateOpenCellLibrary_typical.lib}"
[ -f "$LIB" ] || die "khong co thu vien $LIB (dat bien LIBERTY)"

out="build/abref/syn_pdk"; rm -rf "$out"; mkdir -p "$out"

echo "[0/3] sv2v tu $REF ..."
inc=(); srcs=()
while read -r l; do l="${l%$'\r'}"; [ -z "$l" ] && continue
    case "$l" in -i*) inc+=("-I$REF/${l#-i }");; */tb/*) ;; //*) ;; *) srcs+=("$REF/$l");; esac
done < "$REF/sim/filelist.f"
srcs+=("$REF/fpga/mlkem_synth_top.sv")
sv2v -DSYNTHESIS "${inc[@]}" "${srcs[@]}" > "$out/core_sv2v.v" || die "sv2v that bai"
grep -q "^module $TOP" "$out/core_sv2v.v" || die "khong thay module $TOP trong ket qua sv2v"
grep -q "^module $MEMRX" "$out/core_sv2v.v" || die "khong thay module bo nho $MEMRX"
echo "      $(grep -c '^module ' "$out/core_sv2v.v") module; ma nguon: $(git -C "$REF" rev-parse --short HEAD 2>/dev/null || echo 'khong co git')"
printf 'set_driving_cell BUF_X1\nset_load 10.0\n' > "$out/abc.constr"
ps="$(awk -v p="$period" 'BEGIN{printf "%d", p*1000}')"
map="dfflibmap -liberty $LIB; abc -liberty $LIB -constr $out/abc.constr -D $ps"
nand2="$(awk '/^[ \t]*cell \(NAND2_X1\)/{f=1} f && /^[ \t]*area/{gsub(/[^0-9.]/,"",$NF); print $NF; exit}' "$LIB")"
[ -n "$nand2" ] || nand2=0.798

t=$SECONDS
echo "[1/3] giu phan cap (dien tich theo khoi) ... (vai chuc phut)"
yosys -q -l "$out/yosys_hier.log" -p "read_verilog -sv $out/core_sv2v.v; synth -top $TOP; tee -o $out/stat_pre.txt stat; $map; opt_clean; tee -o $out/area_hier.txt stat -liberty $LIB" \
    || die "Yosys (giu phan cap) that bai, xem $out/yosys_hier.log (het RAM? tang memory trong .wslconfig)"
echo "      xong sau $((SECONDS - t)) s"
if grep -qi 'dlatch' "$out/stat_pre.txt"; then die "co latch, xem $out/stat_pre.txt"; fi
python3 scripts/hier_area.py "$out/area_hier.txt" --ge "$nand2" --mem "$MEMRX" > "$out/area_blocks.txt" || die "hier_area.py that bai"

slack=""; probs="?"
if [ "${QUICK:-0}" != "1" ]; then
    t=$SECONDS
    echo "[2/3] lam phang (abr_1r1w_ram giu nguyen), check, netlist ... (lau nhat)"
    yosys -q -l "$out/yosys_flat.log" -p "read_liberty -lib $LIB; read_verilog -sv $out/core_sv2v.v; synth -top $TOP; setattr -mod -set keep_hierarchy 1 *$MEMRX*; flatten; tee -o $out/check.txt check; $map; setundef -zero; hilomap -hicell LOGIC1_X1 Z -locell LOGIC0_X1 Z; splitnets; insbuf -buf BUF_X1 A Z; opt_clean -purge; tee -o $out/area_flat.txt stat -liberty $LIB; write_verilog -noattr -noexpr -nohex -nodec $out/netlist.v" \
        || die "Yosys (lam phang) that bai, xem $out/yosys_flat.log"
    echo "      xong sau $((SECONDS - t)) s"
    if grep -qi 'found logic loop' "$out/check.txt"; then die "co vong to hop, xem $out/check.txt"; fi
    probs="$(grep -o 'Found and reported [0-9]* problems' "$out/check.txt" | grep -o '[0-9]*' | head -1)"

    t=$SECONDS
    echo "[3/3] OpenSTA, chu ky $period ns ..."
    cat > "$out/sta.tcl" <<EOF
read_liberty $LIB
read_verilog $out/netlist.v
link_design $TOP
create_clock -name clk -period $period [get_ports clk]
set_input_delay 0 -clock clk [all_inputs]
set_output_delay 0 -clock clk [all_outputs]
report_checks -path_delay max -digits 3
report_tns
EOF
    sta -no_splash -exit "$out/sta.tcl" > "$out/timing.txt" 2>&1 || { tail -20 "$out/timing.txt"; die "OpenSTA that bai"; }
    echo "      xong sau $((SECONDS - t)) s"
    # slack theo nhom duong: clk = thanh ghi -> thanh ghi (so dung de tinh tan so);
    # async_default = reset khong dong bo (loi cua ho dung reset async, fanout ~95k khong co cay buffer
    # trong flow nay nen am rat lon; la ky vat cua flow, khong phai nhuoc diem thiet ke)
    slack="$(awk '/^Path Group:/{g=$3} /slack \((MET|VIOLATED)\)/{if (g=="clk") {print $1; exit}}' "$out/timing.txt")"
    slack_rst="$(awk '/^Path Group:/{g=$3} /slack \((MET|VIOLATED)\)/{if (g=="**async_default**") {print $1; exit}}' "$out/timing.txt")"
    [ -n "$slack" ] || { tail -20 "$out/timing.txt"; die "khong doc duoc slack nhom clk, xem $out/timing.txt"; }
fi

# flip-flop va so cell lay tu tong cua cay phan cap (giu phan cap, truoc buoc lam phang)
read -r cells ffs latches < <(awk '
    /^=== design hierarchy ===/{h=1}
    h && /Number of cells:/{c=$NF}
    h && /^ +S?DFF[A-Z]*_X[0-9]+ +[0-9]+$/{f+=$NF}
    h && /^ +(DLH|DLL|TLAT)[A-Z]*_X[0-9]+ +[0-9]+$/{l+=$NF}
    END{print c+0, f+0, l+0}' "$out/area_hier.txt")

{
    echo "===== TONG HOP BASELINE ADAMS BRIDGE CAT TIA ($TOP) VOI THU VIEN $(basename "$LIB") ====="
    echo "Ngay: $(date '+%Y-%m-%d %H:%M')   ma nguon: $REF"
    echo "SHA-256 thu vien: $(sha256sum "$LIB" | cut -c1-64)"
    echo "Cong cu: $(yosys -V | cut -d' ' -f1-2), OpenSTA $(sta -version)"
    echo "Flow: giong run_synpdk.sh (dfflibmap + abc -D $ps ms, set_driving_cell BUF_X1, set_load 10)"
    echo
    cat "$out/area_blocks.txt"
    echo "(1 GE = NAND2_X1 = $nand2 um^2; bo nho = module $MEMRX; chi tiet: area_hier.txt)"
    echo
    printf 'Flip-flop (cay phan cap)       %12s\n' "$ffs"
    printf 'Latch                          %12s\n' "$latches"
    printf 'So cell (cay phan cap)         %12s\n' "$cells"
    if [ -n "$slack" ]; then
        printf "Van de do 'check' bao          %12s\n" "${probs:-?}"
        echo
        awk -v p="$period" -v s="$slack" 'BEGIN{
            d=p-s
            printf "Chu ky rang buoc (ns)          %12.3f\n", p
            printf "Slack xau nhat reg->reg (ns) %9.3f   %s\n", s, (s>=0 ? "DAT" : "KHONG DAT")
            printf "Chu ky nho nhat uoc tinh (ns)  %12.3f\n", d
            printf "Tan so uoc tinh (MHz)          %12.1f   (truoc layout)\n", 1000/d }'
        [ -n "${slack_rst:-}" ] && echo "Slack reset async (recovery, khong co cay buffer): $slack_rst ns  <- ky vat cua flow, bo qua khi tinh tan so"
        echo "Duong toi han: $out/timing.txt"
    else
        echo "(QUICK=1: chua lam phang, chua chay STA)"
    fi
} | tee "$out/summary.txt"
echo "Da ghi: $out/summary.txt"
