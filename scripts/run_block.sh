#!/usr/bin/env bash
# Lint + mo phong mot khoi: run_block.sh <khoi> [--icarus] [--sv2v] [--neg] [+plusarg ...]
#   mac dinh: Verilator; --icarus: Icarus (4 trang thai); --sv2v: mo phong ban RTL sau sv2v;
#   --neg: them cac bai loi co y (tb/<khoi>/neg.txt), moi bai phai bi bat
#   --cov: Verilator do line + toggle coverage, ghi build/<khoi>/verilator_cov/<ten>.dat
#          (ten = cov hoac doi so --covname=<ten>); bao cao: scripts/cov_report.py
#   --wave: dump waveform FST ra build/<khoi>/<sim>[_sv2v]_wave/wave.fst (mo bang scripts/run_wave.sh)
#          cua so dump theo chu ky clock: +wave_from=<n> +wave_to=<n> (mac dinh: ca lan chay);
#          Verilator bo qua $dumpoff nen +wave_to chi co tac dung tren Icarus, tru khi them
#          +wave_stop (dung mo phong o chu ky wave_to, ca hai trinh mo phong);
#          testbench duoc boc trong module wave_top (tin hieu nam duoi wave_top.tb); khong chay --neg
source "$(dirname "$0")/env.sh"
[ $# -ge 1 ] || die "dung: run_block.sh <khoi> [--icarus] [--sv2v]"
b="$1"; shift
sim=verilator; use_sv2v=0; neg=0; cov=0; covname=cov; wave=0; plus=(); warn=(); covf=(); wavef=()
for a in "$@"; do
    case "$a" in
        --icarus) sim=icarus ;;
        --sv2v)   use_sv2v=1 ;;
        --neg)    neg=1 ;;
        --cov)    cov=1 ;;
        --wave)   wave=1 ;;
        --covname=*) covname="${a#--covname=}" ;;
        +*)       plus+=("$a") ;;
        *)        die "doi so la: $a" ;;
    esac
done
check_block "$b"
[ -f "tb/$b/files.f" ] || die "khong co tb/$b/files.f"

"$ROOT/scripts/run_lint.sh" "$b"

out="build/$b/$sim"; [ $use_sv2v -eq 0 ] || out="${out}_sv2v"
if [ $wave -eq 1 ]; then
    [ $cov -eq 0 ] || die "--wave va --cov khong dung cung nhau"
    [ $neg -eq 0 ] || die "--wave khong chay --neg"
    out="${out}_wave"
fi
if [ $cov -eq 1 ]; then
    [ $sim = verilator ] && [ $use_sv2v -eq 0 ] || die "--cov chi dung voi Verilator, RTL goc"
    out="build/$b/verilator_cov"
    covf=(--coverage-line --coverage-toggle)
fi
# ban --cov giu lai thu muc (nhieu lan chay cung ban build, moi lan mot file .dat)
if [ $cov -eq 1 ] && [ -x "$out/obj/sim" ] && [ "${COV_REUSE:-0}" = 1 ]; then reuse=1; else reuse=0; rm -rf "$out"; fi
mkdir -p "$out"
rtl=(-f "rtl/$b/files.f")
if [ $use_sv2v -eq 1 ]; then
    need sv2v
    mapfile -t src < <(sv2v_args "rtl/$b/files.f")
    sv2v "${src[@]}" > "$out/rtl_sv2v.v"
    # sv2v bo package khoi ket qua; testbench van import mk_pkg nen nap them ban goc
    rtl=("$out/rtl_sv2v.v" -f rtl/pkg/files.f)
    # Ma goc da lint -Wall; canh bao kieu viet tren ma do sv2v sinh khong lam hong build
    warn=(-Wno-fatal)
fi

# --wave: module boc testbench, dump moi tin hieu duoi tb_<khoi> vao FST
top="tb_$b"
if [ $wave -eq 1 ]; then
    top=wave_top
    wavef=("$out/wave_top.sv")
    {
        echo "// Sinh boi scripts/run_block.sh --wave. Clock testbench: chu ky 10 don vi thoi gian."
        echo "module wave_top;"
        echo "    tb_$b tb ();"
        echo "    longint wf, wt;"
        echo "    initial begin"
        echo "        if (!\$value\$plusargs(\"wave_from=%d\", wf)) wf = 0;"
        echo "        if (!\$value\$plusargs(\"wave_to=%d\", wt)) wt = -1;"
        echo "        // bat dau dump o chu ky wf (Verilator 5.029 bo qua \$dumpoff/\$dumpon nen tre \$dumpvars)"
        echo "        if (wf > 0) #(wf * 10);"
        echo "        \$dumpfile(\"$out/wave.fst\");"
        echo "        \$dumpvars(0, tb);"
        echo "        // dung dump o chu ky wt: Icarus dung \$dumpoff; Verilator dung bang \$finish (xem duoi)"
        echo "        if (wt > wf) begin"
        echo "            #((wt - wf) * 10);"
        echo "            \$dumpoff;"
        echo "            if (\$test\$plusargs(\"wave_stop\")) begin"
        echo "                \$display(\"WAVE STOP o chu ky %0d (+wave_stop): testbench chua chay het\", wt);"
        echo "                \$finish;"
        echo "            end"
        echo "        end"
        echo "    end"
        echo "endmodule"
    } > "$out/wave_top.sv"
fi

echo "== build $b ($sim)"
if [ $sim = verilator ] && [ $reuse -eq 1 ]; then
    cmd=("$out/obj/sim")
elif [ $sim = verilator ]; then
    need verilator
    trf=(); [ $wave -eq 0 ] || trf=(--trace-fst --trace-structs)
    verilator --binary "${covf[@]}" "${trf[@]}" --assert --timing --quiet -j 0 "${warn[@]}" --top-module "$top" \
        -Mdir "$out/obj" -o sim "${rtl[@]}" -f "tb/$b/files.f" "${wavef[@]}" > "$out/build.log" 2>&1 \
        || { cat "$out/build.log"; die "bien dich that bai"; }
    cmd=("$out/obj/sim")
else
    need iverilog vvp
    iverilog -g2012 -s "$top" -o "$out/sim.vvp" "${rtl[@]}" -f "tb/$b/files.f" "${wavef[@]}" > "$out/build.log" 2>&1 \
        || { cat "$out/build.log"; die "bien dich that bai"; }
    cmd=(vvp -N "$out/sim.vvp")
    [ $wave -eq 0 ] || cmd+=(-fst)
fi

echo "== run $b"
rc=0
[ $cov -eq 0 ] || plus+=("+verilator+coverage+file+$out/$covname.dat")
"${cmd[@]}" "${plus[@]}" > "$out/run.log" 2>&1 || rc=$?
cat "$out/run.log"
if [ $wave -eq 1 ] && [ $rc -eq 0 ] && grep -q '^WAVE STOP' "$out/run.log"; then
    echo "WAVE: $out/wave.fst (dung som theo +wave_stop, KHONG phai ket qua kiem)"
    exit 0
fi
# Dat chi khi ma thoat 0 VA testbench in dong "TB PASS"
{ [ $rc -eq 0 ] && grep -q '^TB PASS' "$out/run.log"; } || die "TEST FAIL: $b ($sim, ma thoat $rc)"
echo "BLOCK PASS: $b ($sim)"
[ $wave -eq 0 ] || echo "WAVE: $out/wave.fst"

# --neg: chay cac bai loi co y trong tb/<khoi>/neg.txt, moi dong "+plusarg ...|chuoi mong doi".
# Moi bai phai THAT BAI (khong co TB PASS hoac ma thoat khac 0) va log phai chua chuoi mong doi.
if [ $neg -eq 1 ]; then
    [ -f "tb/$b/neg.txt" ] || die "khong co tb/$b/neg.txt"
    nn=0
    while IFS='|' read -r pa pat; do
        rc=0
        # shellcheck disable=SC2086
        cf=(); [ $cov -eq 0 ] || cf=("+verilator+coverage+file+$out/neg_tmp.dat")
        "${cmd[@]}" $pa "${cf[@]}" > "$out/neg.log" 2>&1 || rc=$?
        if [ $rc -eq 0 ] && grep -q '^TB PASS' "$out/neg.log"; then
            die "NEG FAIL: $pa khong bi bat"
        fi
        grep -qF -- "$pat" "$out/neg.log" || { tail -5 "$out/neg.log"; die "NEG FAIL: $pa thieu '$pat'"; }
        echo "NEG PASS: $pa -> $pat"
        nn=$((nn + 1))
    done < <(sed -e 's/\r$//' -e '/^\s*#/d' -e '/^\s*$/d' "tb/$b/neg.txt")
    echo "NEG PASS: $b ($sim, $nn bai)"
fi
