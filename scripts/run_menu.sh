#!/usr/bin/env bash
# Menu chay test ca core: chon bo test, cau hinh, gioi han so bai, dump waveform.
#   WSL:        bash scripts/run_menu.sh
#   PowerShell: .\scripts\run.ps1 menu
# Chi goi lai scripts/run_block.sh; lenh tuong duong duoc in ra truoc khi chay.
# Ket qua: build/logs/<ten>.log; waveform: build/waves/<ten>.fst (khong bi lan chay sau xoa,
# tru khi chay lai dung cung lua chon).
source "$(dirname "$0")/env.sh"

SUITES=(smoke basic random fault edge kat1000)
DESC=("kiem nhanh" "ACVP cua NIST" "ngau nhien" "dau vao sai / bi sua" "Wycheproof, CCTV, kiem khoa" "1000 bo KeyGen/Encaps/Decaps")
CFG_NAME=("Verilator, RTL goc" "Verilator, ban sv2v" "Icarus, RTL goc" "Icarus, ban sv2v")
CFG_ARGS=("" "--sv2v" "--icarus" "--icarus --sv2v")
CFG_TAG=(verilator verilator_sv2v icarus icarus_sv2v)

# ask <cau hoi> <mac dinh> -> ket qua trong REPLY_VAL; het stdin thi thoat
ask() {
    local a=""
    read -r -p "$1 [$2]: " a || { echo; die "khong co dau vao"; }
    a="${a%$'\r'}"
    REPLY_VAL="${a:-$2}"
}

# pick <so lua chon> <mac dinh> -> REPLY_VAL trong 1..n
pick() {
    while true; do
        ask "Nhap so" "$2"
        if [[ "$REPLY_VAL" =~ ^[1-9]$ ]] && [ "$REPLY_VAL" -le "$1" ]; then return; fi
        echo "  Chi nhap so tu 1 den $1."
    done
}

count_cases() { grep -c '^@' "vectors/$1/cases.vec" 2>/dev/null || true; }

echo "=============== CHON BO TEST ==============="
for i in "${!SUITES[@]}"; do
    n="$(count_cases "${SUITES[$i]}")"
    printf '  %d) %-8s %5s bai  - %s\n' $((i + 1)) "${SUITES[$i]}" "${n:-thieu}" "${DESC[$i]}"
done
pick ${#SUITES[@]} 1
suite="${SUITES[$((REPLY_VAL - 1))]}"
vec="vectors/$suite/cases.vec"
[ -s "$vec" ] || die "chua co $vec -- tren PowerShell chay: .\\scripts\\run.ps1 gen"
total="$(count_cases "$suite")"

echo
echo "=============== CHON CAU HINH ==============="
for i in "${!CFG_NAME[@]}"; do printf '  %d) %s\n' $((i + 1)) "${CFG_NAME[$i]}"; done
pick ${#CFG_NAME[@]} 1
ci=$((REPLY_VAL - 1))

echo
echo "=============== CHAY BAI NAO ==============="
echo "  1) Ca bo ($total bai)"
echo "  2) N bai dau tien"
echo "  3) Mot bai theo ten"
pick 3 1
plus=("+suite=$suite"); part=all; nrun=$total
case "$REPLY_VAL" in
    2)  while true; do
            ask "So bai N" 3
            [[ "$REPLY_VAL" =~ ^[1-9][0-9]{0,5}$ ]] && break
            echo "  N la so nguyen duong."
        done
        plus+=("+max=$REPLY_VAL"); part="max$REPLY_VAL"
        nrun=$((REPLY_VAL < total ? REPLY_VAL : total)) ;;
    3)  first="$(awk '$1=="@"{print $NF; exit}' "$vec" | tr -d '\r')"
        echo "  Vai ten bai trong bo: $(awk '$1=="@"{print $NF; if (++k==4) exit}' "$vec" | tr -d '\r' | tr '\n' ' ')"
        while true; do
            ask "Ten bai" "$first"
            name="$REPLY_VAL"
            awk -v n="$name" '$1=="@"{sub(/\r$/,""); if ($NF==n) {f=1; exit}} END{exit !f}' "$vec" && break
            echo "  Khong co bai '$name' trong $vec. Tim ten: grep '^@' $vec | grep <chuoi>"
        done
        plus+=("+only=$name"); part="$name"; nrun=1 ;;
esac

echo
echo "=============== WAVEFORM ==============="
echo "  1) Khong dump"
echo "  2) Dump va mo GTKWave"
echo "  3) Dump, khong mo"
pick 3 1
wave=$((REPLY_VAL != 1)); view=$((REPLY_VAL == 2))
# moi bai khoang 3 MB FST (do voi 3 bai ~10 MB); canh bao khi dump nhieu
if [ $wave -eq 1 ] && [ "$nrun" -gt 20 ]; then
    echo "  CANH BAO: dump $nrun bai, file waveform uoc chung $((nrun * 3)) MB (uoc luong)."
    ask "Van chay? (c/k)" k
    [ "$REPLY_VAL" = c ] || die "da huy; chon lai va gioi han so bai"
fi

args=(mlkem_top)
# shellcheck disable=SC2206
args+=(${CFG_ARGS[$ci]})
[ $wave -eq 0 ] || args+=(--wave)
args+=("${plus[@]}")
tag="${suite}_${CFG_TAG[$ci]}_${part}"
mkdir -p build/logs build/waves
log="build/logs/$tag.log"

echo
echo "Lenh tuong duong (PowerShell): .\\scripts\\run.ps1 block ${args[*]}"
echo "Lenh tuong duong (WSL):        bash scripts/run_block.sh ${args[*]}"
echo
src="build/mlkem_top/${CFG_TAG[$ci]}_wave/wave.fst"
[ $wave -eq 0 ] || rm -f "$src"
start=$SECONDS
rc=0
"$ROOT/scripts/run_block.sh" "${args[@]}" 2>&1 | tee "$log" || rc=$?

echo
echo "=============== KET QUA ==============="
echo "Bo $suite, ${CFG_NAME[$ci]}, $part: $([ $rc -eq 0 ] && echo DAT || echo "KHONG DAT (ma $rc)")"
echo "Thoi gian (ca build): $((SECONDS - start)) s"
echo "Log: $log"
if [ $wave -eq 1 ]; then
    if [ -s "$src" ]; then
        dst="build/waves/$tag.fst"
        cp "$src" "$dst"
        echo "Waveform: $dst ($(du -h "$dst" | cut -f1))"
        if [ $view -eq 1 ]; then
            if command -v gtkwave >/dev/null && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
                sav=(); [ -f tb/mlkem_top/wave.gtkw ] && sav=(tb/mlkem_top/wave.gtkw)
                echo "Mo GTKWave; dong cua so de ket thuc."
                gtkwave "$dst" "${sav[@]}" > build/mlkem_top/gtkwave.log 2>&1 || true
            else
                echo "Khong mo duoc GTKWave (thieu man hinh WSLg); mo file tren bang tay."
            fi
        fi
    else
        echo "Khong co file waveform (build that bai?)"
    fi
fi
exit $rc
