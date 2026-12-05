# Nap boi cac script run_*.sh (chay trong WSL Ubuntu).
# Quy uoc: khoi <ten> gom rtl/<ten>/files.f (nguon RTL, top mk_<ten>)
#          va tb/<ten>/files.f (nguon testbench, top tb_<ten>).
# Duong dan trong files.f tinh tu goc du an; ho tro dong "+incdir+<thu muc>".
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
# ~/.bashrc khong duoc doc trong shell khong tuong tac, nen tu them PATH o day.
OSS_CAD="${OSS_CAD:-$HOME/oss-cad-suite}"
export PATH="$OSS_CAD/bin:/usr/local/bin:$PATH"

die() { echo "LOI: $*" >&2; exit 1; }

need() { for t in "$@"; do command -v "$t" >/dev/null || die "thieu cong cu $t"; done; }

check_block() { [ -f "rtl/$1/files.f" ] || die "khong co rtl/$1/files.f"; }

all_blocks() { for f in rtl/*/files.f; do [ -f "$f" ] && basename "$(dirname "$f")"; done; }

# Doi files.f thanh doi so cho sv2v
sv2v_args() { sed -e 's/\r$//' -e '/^\s*$/d' -e '/^\s*\/\//d' -e 's/^+incdir+/-I/' "$1"; }
