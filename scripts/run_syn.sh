#!/usr/bin/env bash
# sv2v -> Yosys generic (D31). That bai neu suy ra latch.
#   run_syn.sh <khoi> [--flat] [--mem] [--netlist]
#   mac dinh: synth giu phan cap -> build/<khoi>/syn/{stat.txt,ltp.txt,yosys.log}
#             (ltp tinh trong tung module, khong xuyen qua cong module con)
#   --flat:    synth -flatten -> build/<khoi>/syn_flat/: stat, check (vong to hop),
#              ltp cua ca thiet ke (duong logic dai nhat thuc su, xem syn/report.md muc 2.4)
#   --mem:     chi suy ra bo nho, khong anh xa -> build/<khoi>/syn_mem/mem.txt
#              (moi $mem_v2: kich thuoc, so cong doc/ghi)
#   --netlist: ghi them netlist cong <out>/netlist.v (lon voi mlkem_top)
source "$(dirname "$0")/env.sh"
need sv2v yosys
[ $# -ge 1 ] || die "dung: run_syn.sh <khoi> [--flat] [--mem] [--netlist]"
b="$1"; shift; check_block "$b"
mode=hier; netlist=0
for a in "$@"; do
    case "$a" in
        --flat)    mode=flat ;;
        --mem)     mode=mem ;;
        --netlist) netlist=1 ;;
        *)         die "doi so la: $a" ;;
    esac
done
case $mode in
    hier) out="build/$b/syn" ;;
    flat) out="build/$b/syn_flat" ;;
    mem)  out="build/$b/syn_mem" ;;
esac
rm -rf "$out"; mkdir -p "$out"
mapfile -t src < <(sv2v_args "rtl/$b/files.f")
# SYNTHESIS: bo cac khoi assertion `ifndef SYNTHESIS
sv2v -DSYNTHESIS "${src[@]}" > "$out/$b.v"
wr=""; [ $netlist -eq 0 ] || wr="; write_verilog -noattr $out/netlist.v"
echo "== yosys $b ($mode), log: $out/yosys.log"
case $mode in
    hier)
        yosys -q -l "$out/yosys.log" -p "read_verilog $out/$b.v; synth -top mk_$b; tee -o $out/stat.txt stat; tee -o $out/ltp.txt ltp -noff$wr"
        cat "$out/stat.txt"; grep -i 'Longest topological path' "$out/ltp.txt" || true ;;
    flat)
        yosys -q -l "$out/yosys.log" -p "read_verilog $out/$b.v; synth -flatten -top mk_$b; tee -o $out/check.txt check; tee -o $out/stat.txt stat; tee -o $out/ltp.txt ltp -noff$wr"
        cat "$out/stat.txt"; cat "$out/ltp.txt" | grep -v '^\s*$' | tail -n 80
        if grep -q -i 'found logic loop' "$out/check.txt"; then die "co vong to hop trong $b"; fi ;;
    mem)
        yosys -q -l "$out/yosys.log" -p "read_verilog $out/$b.v; hierarchy -top mk_$b; proc; opt -fast; memory -nomap; tee -q -o $out/mem_list.txt select -list t:\$mem_v2; tee -q -o $out/mem_dump.txt dump t:\$mem_v2; tee -q -o $out/stat.txt stat$wr"
        # tom tat moi bo nho (bo tham so INIT dai); dump khong in ten module nen ghep
        # theo thu tu voi danh sach "module/cell" cua select -list (cung thu tu duyet)
        grep '/' "$out/mem_list.txt" > "$out/mem_names.txt" || true
        awk 'NR==FNR {nm[++k]=$0; next}
             /^ *cell .mem_v2 /{w=s=r=wp=""; i++}
             /^ *parameter .WIDTH /{w=$3} /^ *parameter .SIZE /{s=$3}
             /^ *parameter .RD_PORTS /{r=$3} /^ *parameter .WR_PORTS /{wp=$3}
             /^  end$/ && i>c {c=i; printf "%-50s %6s x %3s bit, %s cong doc, %s cong ghi\n", nm[i], s, w, r, wp}' \
            "$out/mem_names.txt" "$out/mem_dump.txt" > "$out/mem.txt"
        [ "$(wc -l < "$out/mem.txt")" -eq "$(wc -l < "$out/mem_names.txt")" ] || die "khong ghep duoc danh sach bo nho"
        echo "bo nho suy ra (module/ten)                         so tu x do rong"
        cat "$out/mem.txt" ;;
esac
if [ $mode != mem ] && grep -q -i 'dlatch' "$out/stat.txt"; then die "co latch trong $b"; fi
[ $netlist -eq 0 ] || echo "NETLIST: $out/netlist.v"
echo "SYN PASS: $b ($mode)"
