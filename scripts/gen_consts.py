"""Sinh hang so cho RTL (P1.3) va doi chieu voi bang trong spec.

    python scripts/gen_consts.py           # ghi rtl/gen/mk_consts.svh
    python scripts/gen_consts.py --check   # chi kiem (file con khop, bang spec khop)

Tinh doc lap:
  - ZETA[k] = 17^BitRev7(k) mod q; so voi bang spec NTT/ALU muc 3.4.
  - gamma_{2w} = ZETA[64+w], gamma_{2w+1} = q - ZETA[64+w] (kiem lai theo dinh nghia Alg. 11).
  - Barrett (5039, 24): vet can moi x <= (q-1)^2; Compress (2580335, 33): vet can moi x < q, d.
  - RC Keccak tu LFSR (FIPS 202 Alg. 5), do quay rho tu Alg. 2; so voi bang spec Keccak.
File sinh ra la mot khoi `include` (ham + localparam), dat trong mk_pkg o P2.1.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "model"))
from arith import Q, ZETA, BARRETT_M, BARRETT_S, DIV_M, DIV_S, INV128, br7  # noqa: E402

OUT = os.path.join(ROOT, "rtl", "gen", "mk_consts.svh")
SPEC = os.path.join(ROOT, "spec")


def spec_text(name):
    with open(os.path.join(SPEC, name), encoding="utf-8") as f:
        return f.read()


# ----------------------------------------------------------------- tinh
def keccak_rc():
    def rc_bit(t):
        if t % 255 == 0:
            return 1
        r = [1, 0, 0, 0, 0, 0, 0, 0]
        for _ in range(t % 255):
            r = [0] + r
            r[0] ^= r[8]
            r[4] ^= r[8]
            r[5] ^= r[8]
            r[6] ^= r[8]
            r = r[:8]
        return r[0]
    out = []
    for ir in range(24):
        v = 0
        for j in range(7):
            v |= rc_bit(j + 7 * ir) << ((1 << j) - 1)
        out.append(v)
    return out


def keccak_rho():
    r = [[0] * 5 for _ in range(5)]          # r[x][y]
    x, y = 1, 0
    for t in range(24):
        r[x][y] = ((t + 1) * (t + 2) // 2) % 64
        x, y = y, (2 * x + 3 * y) % 5
    return r


def verify():
    """Kiem hang so va doi chieu bang spec. Tra ve danh sach loi."""
    errs = []
    # gamma (Alg. 11): gamma_i = 17^(2*BitRev7(i)+1)
    for w in range(64):
        g0, g1 = pow(17, 2 * br7(2 * w) + 1, Q), pow(17, 2 * br7(2 * w + 1) + 1, Q)
        if g0 != ZETA[64 + w] or g1 != Q - ZETA[64 + w]:
            errs.append(f"gamma w={w} khong khop ZETA")
    if (128 * INV128) % Q != 1:
        errs.append("INV128")
    if BARRETT_M != (1 << BARRETT_S) // Q:
        errs.append("BARRETT_M")
    # Barrett vet can
    for x in range((Q - 1) ** 2 + 1):
        r = x - ((x * BARRETT_M) >> BARRETT_S) * Q
        if not 0 <= r < 2 * Q:
            errs.append(f"Barrett x={x}")
            break
    # Compress vet can (d = 1, 5, 11): (x*2^d + q/2) // q mod 2^d
    for d in (1, 5, 11):
        for x in range(Q):
            n = (x << d) + 1664
            if ((n * DIV_M) >> DIV_S) != n // Q:
                errs.append(f"Compress d={d} x={x}")
                break
    # bang ZETA trong spec NTT/ALU 3.4
    txt = spec_text("ML-KEM-1024_Spec_NTT_ALU.md")
    rows = re.findall(r"^k=\s*(\d+):((?:\s+\d+){8})\s*$", txt, re.M)
    spec_z = {}
    for k0, vals in rows:
        for i, v in enumerate(vals.split()):
            spec_z[int(k0) + i] = int(v)
    if spec_z != dict(enumerate(ZETA)):
        errs.append("bang ZETA trong spec NTT/ALU khac gia tri tinh")
    for c in ("5039", "2^24", "3303"):
        if c not in txt:
            errs.append(f"spec NTT/ALU khong ghi {c}")
    if "2580335" not in spec_text("ML-KEM-1024_Spec_Codec.md"):
        errs.append("spec Codec khong ghi 2580335")
    # Keccak RC, rho trong spec Keccak
    txt = spec_text("ML-KEM-1024_Spec_Keccak.md")
    spec_rc = {int(a): int(b, 16) for a, b in re.findall(r"\|\s*(\d+)\s*\|\s*`64'h([0-9A-Fa-f]{16})`", txt)}
    if spec_rc != dict(enumerate(keccak_rc())):
        errs.append("bang RC trong spec Keccak khac gia tri tinh")
    rho = keccak_rho()
    spec_rho = re.findall(r"^\|\s*y=(\d)\s*\|((?:\s*\d+\s*\|){5})\s*$", txt, re.M)
    if len(spec_rho) != 5:
        errs.append("khong doc duoc bang rho trong spec Keccak")
    for y, vals in spec_rho:
        if [int(v) for v in vals.split("|") if v.strip()] != [rho[x][int(y)] for x in range(5)]:
            errs.append(f"bang rho spec Keccak hang y={y} khac")
    return errs


# ----------------------------------------------------------------- sinh
def render():
    rho = keccak_rho()
    L = ["// Tu sinh boi scripts/gen_consts.py -- KHONG SUA TAY.",
         "// Nguon: model/arith.py; da doi chieu spec NTT/ALU 3.4, Codec, Keccak 4.",
         "// `include ben trong package mk_pkg.",
         "",
         f"localparam int unsigned Q          = {Q};",
         f"localparam int unsigned BARRETT_M  = {BARRETT_M};   // floor(2^{BARRETT_S} / q)",
         f"localparam int unsigned BARRETT_S  = {BARRETT_S};",
         f"localparam int unsigned DIV_M      = {DIV_M};  // floor(N/q) = (N*DIV_M) >> DIV_S, N <= 6817408",
         f"localparam int unsigned DIV_S      = {DIV_S};",
         f"localparam int unsigned INV128     = {INV128};   // 128^-1 mod q",
         "",
         "// ZETA[k] = 17^BitRev7(k) mod q. gamma_{2w} = ZETA[64+w], gamma_{2w+1} = q - ZETA[64+w].",
         "function automatic logic [11:0] zeta_rom(input logic [6:0] k);",
         "  case (k)"]
    for k, z in enumerate(ZETA):
        L.append(f"    7'd{k}: zeta_rom = 12'd{z};")
    L += ["    default: zeta_rom = 12'd0;", "  endcase", "endfunction", "",
          "// Hang vong Keccak-f[1600] (FIPS 202 Alg. 5).",
          "function automatic logic [63:0] keccak_rc(input logic [4:0] rnd);",
          "  case (rnd)"]
    for i, v in enumerate(keccak_rc()):
        L.append(f"    5'd{i}: keccak_rc = 64'h{v:016X};")
    L += ["    default: keccak_rc = 64'h0;", "  endcase", "endfunction", "",
          "// Do quay rho r[x][y] (FIPS 202 Alg. 2), lane A[x][y].",
          "function automatic int unsigned keccak_rho(input int unsigned x, input int unsigned y);",
          "  case (5 * y + x)"]
    for y in range(5):
        for x in range(5):
            L.append(f"    {5 * y + x}: keccak_rho = {rho[x][y]};")
    L += ["    default: keccak_rho = 0;", "  endcase", "endfunction", ""]
    return "\n".join(L)


def main(argv):
    errs = verify()
    for e in errs:
        print("LOI:", e)
    if errs:
        return 1
    print("Hang so dung; bang ZETA, RC, rho khop spec; Barrett va Compress vet can dat")
    txt = render()
    if "--check" in argv:
        try:
            with open(OUT, newline="") as f:
                same = f.read() == txt
        except FileNotFoundError:
            same = False
        print("File sinh ra khop" if same else "FILE CU: chay lai scripts/gen_consts.py")
        return 0 if same else 1
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", newline="\n") as f:
        f.write(txt)
    print("ghi", os.path.relpath(OUT, ROOT))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
