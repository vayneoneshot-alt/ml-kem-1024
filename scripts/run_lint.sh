#!/usr/bin/env bash
# Lint RTL: run_lint.sh [khoi ...]   (khong co doi so = moi khoi)
source "$(dirname "$0")/env.sh"
need verilator
blocks=("$@")
[ ${#blocks[@]} -gt 0 ] || mapfile -t blocks < <(all_blocks)
[ ${#blocks[@]} -gt 0 ] || die "chua co khoi RTL nao"
for b in "${blocks[@]}"; do
    check_block "$b"
    echo "== lint $b"
    mapfile -t fs < <(sed -e 's/\r$//' -e '/^\s*+/d' -e '/^\s*$/d' -e '/^\s*\/\//d' "rtl/$b/files.f")
    if grep -qE "^\s*module\s+mk_${b}\b" "${fs[@]}"; then
        verilator --lint-only -Wall --quiet --top-module "mk_$b" -f "rtl/$b/files.f"
    else
        # Khoi chi co package (pkg): tham so/ham chua dung la binh thuong khi lint rieng
        verilator --lint-only -Wall --quiet -Wno-UNUSEDPARAM -Wno-UNUSEDSIGNAL -f "rtl/$b/files.f"
    fi
done
echo "LINT PASS"
