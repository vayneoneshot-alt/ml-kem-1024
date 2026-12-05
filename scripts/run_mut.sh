#!/usr/bin/env bash
# Mutation test (P4.6): run_mut.sh [id ...]   (danh sach: scripts/mutants.txt)
source "$(dirname "$0")/env.sh"
need verilator
set +e
python3 "$ROOT/scripts/mutate.py" "$@"
