#!/usr/bin/env bash
# Test ca core (top mk_mlkem_top, testbench tb_mlkem_top). Co RTL tu giai doan P3.
source "$(dirname "$0")/env.sh"
[ -f rtl/mlkem_top/files.f ] || die "chua co rtl/mlkem_top/files.f (core duoc ghep o P3)"
exec "$ROOT/scripts/run_block.sh" mlkem_top "$@"
