"""Sinh vet truy cap bo nho tung chu ky cho testbench poly_alu (P2.4, D26).

Chay model/alu_cycle.py voi L_MM doc tu rtl/pkg/mk_pkg.sv, ghi ra
vectors/block/ntt_alu/trace.vec. Testbench so tung chu ky: moi lan doc/ghi (cong, slot,
word, du lieu ghi), thoi diem done (= so chu ky cua mo hinh) va noi dung dst cuoi.
Mo hinh da kiem lich nay khong trung bank (A2), khong doc du lieu cu (A3), BMS dung A7.

Dinh dang (so thap phan, word 48 bit hex):
    # chu thich
    N <so bai>
    C <aop> <dst> <a> <b> <acc> <so chu ky> <so slot nap> <so su kien> <do dai mau si_valid> <ten>
    <slot> <64 word>                      (lap lai <so slot nap> lan)
    <64 word F>                           (chi BMS)
    <mau si_valid: day 0/1>               (chi BMS)
    <t> <0 doc|1 ghi> <cong 0|1> <slot> <w> <du lieu hex>   (moi su kien)
    <64 word dst cuoi>

    python scripts/gen_alu_trace.py
"""
import os
import random
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, os.path.join(ROOT, "model"))

from arith import Q                                        # noqa: E402
from mem import PolyMem, bank                              # noqa: E402
from alu_cycle import CycleAlu                             # noqa: E402
from vecio import poly_to_words                            # noqa: E402

OUT = os.path.join(ROOT, "vectors", "block", "ntt_alu", "trace.vec")
AOP = {"NTT": 0, "INTT": 1, "BMS": 2, "BMM": 3, "ADD": 4, "SUB": 5}


def read_l_mm():
    s = open(os.path.join(ROOT, "rtl", "pkg", "mk_pkg.sv"), encoding="utf-8").read()
    m = re.search(r"localparam\s+int\s+unsigned\s+L_MM\s*=\s*(\d+)\s*;", s)
    if not m:
        raise SystemExit("khong tim thay L_MM trong mk_pkg.sv")
    return int(m.group(1))


def poly(rng, kind):
    if kind == "rand":
        return [rng.randrange(Q) for _ in range(256)]
    if kind == "edge":
        return [rng.choice((0, 1, Q - 1, Q - 2, Q // 2)) for _ in range(256)]
    if kind == "zero":
        return [0] * 256
    return [Q - 1] * 256


def cases(rng):
    """(ten, aop, dst, a, b, acc, kieu da thuc, mau si_valid)"""
    cs = []
    kinds = ["rand", "edge", "rand", "qm1", "rand", "zero"]
    for s in range(16):
        k = kinds[s % len(kinds)]
        cs.append((f"ntt-s{s}-{k}", "NTT", s, 0, 0, 0, k, None))
        cs.append((f"intt-s{s}-{k}", "INTT", s, 0, 0, 0, k, None))
    bm = [(11, 0, 1), (0, 9, 1), (8, 3, 4), (2, 15, 7), (11, 5, 2), (13, 6, 8)]
    for i, (d, f, g) in enumerate(bm):
        for acc in (0, 1):
            k = "edge" if i == 3 else "rand"
            cs.append((f"bmm-d{d}f{f}g{g}-acc{acc}", "BMM", d, f, g, acc, k, None))
    pats = [("full", None), ("r35", 0.35), ("r80", 0.80), ("burst", "burst"), ("r10", 0.10)]
    for i, (d, g) in enumerate([(0, 1), (11, 9), (3, 13), (8, 8 ^ 1), (15, 4)]):   # khac parity (A4, D42)
        for acc in (0, 1):
            pn, pv = pats[(i + acc) % len(pats)]
            cs.append((f"bms-d{d}g{g}-acc{acc}-{pn}", "BMS", d, 0, g, acc, "rand", pv))
    asl = [(0, 0, 8), (8, 8, 11), (3, 1, 2), (5, 6, 9), (12, 12, 12), (7, 4, 4), (1, 2, 1), (14, 3, 10)]
    for d, a, b in asl:
        for op in ("ADD", "SUB"):
            cs.append((f"{op.lower()}-d{d}a{a}b{b}", op, d, a, b, 0, "rand", None))
    cs.append(("add-qm1", "ADD", 6, 6, 9, 0, "qm1", None))
    cs.append(("sub-zero", "SUB", 10, 0, 10, 0, "zero", None))
    return cs


def make_pattern(rng, pv, n=6000):
    if pv is None:
        return [1] * n
    if pv == "burst":
        out = []
        while len(out) < n:
            out += [1] * rng.randrange(1, 12) + [0] * rng.randrange(1, 20)
        return out[:n]
    return [1 if rng.random() < pv else 0 for _ in range(n)]


def main():
    L = read_l_mm()
    rng = random.Random(20261204)
    lines = [f"# vet poly_alu -- sinh boi scripts/gen_alu_trace.py, L_MM = {L}, KHONG SUA TAY",
             "# dinh dang: xem dau scripts/gen_alu_trace.py"]
    cs = cases(rng)
    lines.append(f"N {len(cs)}")
    totals = {}
    for name, op, d, a, b, acc, kind, pv in cs:
        m = PolyMem()
        for s in range(16):
            m.m[s] = poly(rng, kind if s in (d, a, b) else "rand")
        load = sorted({d} | ({a, b} if op in ("BMM", "ADD", "SUB") else set()) | ({b} if op == "BMS" else set()))
        init = {s: poly_to_words(m.m[s]) for s in load}
        pat = make_pattern(rng, pv) if op == "BMS" else None
        ca = CycleAlu(L, si_valid=(lambda t, p=pat: bool(p[t])) if pat else None)
        ca.trace = []
        fw = None
        if op == "NTT":
            ca.alu_ntt(m, d)
        elif op == "INTT":
            ca.alu_intt(m, d)
        elif op == "BMM":
            ca.alu_bmm(m, d, a, b, acc)
        elif op == "BMS":
            fw = [[rng.randrange(Q) for _ in range(4)] for _ in range(64)]
            ca.alu_bms(m, d, fw, b, acc)
        else:
            ca.alu_addsub(m, d, a, b, op == "SUB")
        n = ca.log[-1][1]
        totals.setdefault(ca.log[-1][0], set()).add(n)
        tr = ca.trace
        npat = n if pat else 0
        lines.append(f"C {AOP[op]} {d} {a} {b} {acc} {n} {len(load)} {len(tr)} {npat} {name}")
        for s in load:
            lines.append(str(s))
            ws = init[s]
            for i in range(0, 64, 8):
                lines.append(" ".join(f"{x:012x}" for x in ws[i:i + 8]))
        if fw is not None:
            ws = [c[0] | c[1] << 12 | c[2] << 24 | c[3] << 36 for c in fw]
            for i in range(0, 64, 8):
                lines.append(" ".join(f"{x:012x}" for x in ws[i:i + 8]))
            for i in range(0, npat, 64):
                lines.append(" ".join(str(x) for x in pat[i:min(i + 64, npat)]))
        for t, k, port, s, w, data in tr:
            dv = 0 if data is None else data[0] | data[1] << 12 | data[2] << 24 | data[3] << 36
            lines.append(f"{t} {0 if k == 'R' else 1} {port[1]} {s} {w} {dv:012x}")
        ws = poly_to_words(m.m[d])
        for i in range(0, 64, 8):
            lines.append(" ".join(f"{x:012x}" for x in ws[i:i + 8]))
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print(f"{OUT}: {len(cs)} bai, L_MM = {L}")
    for k in sorted(totals):
        print(f"  {k}: {sorted(totals[k])} chu ky")


if __name__ == "__main__":
    main()
