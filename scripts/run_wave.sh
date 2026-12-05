#!/usr/bin/env bash
# Mo phong co dump waveform roi mo GTKWave (qua WSLg):
#   run_wave.sh <khoi> [--icarus] [--sv2v] [--no-run] [+plusarg ...]
#   mac dinh: goi run_block.sh <khoi> --wave ... (Verilator) roi mo
#             build/<khoi>/<sim>[_sv2v]_wave/wave.fst bang gtkwave
#   --no-run: khong mo phong lai, chi mo file wave da co
#   cua so dump: +wave_from=<chu ky> +wave_to=<chu ky> [+wave_stop] (xem run_block.sh)
#   Neu co tb/<khoi>/wave.gtkw (bo tin hieu da luu bang File > Write Save File As)
#   thi GTKWave nap kem file do.
#   Lenh dung cho den khi dong cua so GTKWave.
source "$(dirname "$0")/env.sh"
[ $# -ge 1 ] || die "dung: run_wave.sh <khoi> [--icarus] [--sv2v] [--no-run] [+plusarg ...]"
b="$1"; shift
check_block "$b"
sim=verilator; sfx=""; run=1; pass=()
for a in "$@"; do
    case "$a" in
        --icarus) sim=icarus; pass+=("$a") ;;
        --sv2v)   sfx=_sv2v; pass+=("$a") ;;
        --no-run) run=0 ;;
        +*)       pass+=("$a") ;;
        *)        die "doi so la: $a" ;;
    esac
done
need gtkwave
f="build/$b/${sim}${sfx}_wave/wave.fst"
rc=0
if [ $run -eq 1 ]; then
    # chay ca khi test that bai: waveform la de go loi
    "$ROOT/scripts/run_block.sh" "$b" --wave "${pass[@]}" || rc=$?
fi
[ -s "$f" ] || die "khong co $f (chay lai khong kem --no-run)"
[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] || die "khong co man hinh (WSLg); mo $f bang GTKWave tren may khac"
sav=(); [ -f "tb/$b/wave.gtkw" ] && sav=("tb/$b/wave.gtkw")
echo "== gtkwave $f ${sav[*]}"
gtkwave "$f" "${sav[@]}" > "build/$b/gtkwave.log" 2>&1 || true
exit $rc
