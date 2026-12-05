#!/usr/bin/env bash
# Coverage Verilator toan bo (P4.5): moi testbench khoi + nhieu lan chay testbench core, roi bao cao.
#   run_cov.sh            chay lai het
#   run_cov.sh --report   chi in bao cao tu cac file .dat da co
source "$(dirname "$0")/env.sh"
if [ "${1:-}" != "--report" ]; then
    for b in $(all_blocks); do
        [ -f "tb/$b/files.f" ] || continue
        "$ROOT/scripts/run_block.sh" "$b" --cov > "build/cov_$b.log" 2>&1 || { tail -5 "build/cov_$b.log"; die "cov: $b that bai"; }
        echo "cov: $b xong"
    done
    t=mlkem_top
    for spec in "fault:+suite=fault +s5=2" "brand:+suite=basic +rand +rst_test +seed=41" "edge:+suite=edge +stride=7" \
                "rnd:+suite=random +stride=5 +rand +seed=42"; do
        n="${spec%%:*}"; args="${spec#*:}"
        # shellcheck disable=SC2086
        COV_REUSE=1 "$ROOT/scripts/run_block.sh" $t --cov --covname="$n" $args > "build/cov_${t}_$n.log" 2>&1 \
            || { tail -5 "build/cov_${t}_$n.log"; die "cov: $t $n that bai"; }
        echo "cov: $t $n xong"
    done
fi
mapfile -t dats < <(ls build/*/verilator_cov/*.dat | grep -v neg_tmp)
python3 "$ROOT/scripts/cov_report.py" --waive "$ROOT/scripts/cov_waive.txt" --detail "${dats[@]}"
