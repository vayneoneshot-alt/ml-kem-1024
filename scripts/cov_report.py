"""Bao cao coverage Verilator theo module (P4.5, O13).

Dung: python3 scripts/cov_report.py <file.dat ...> [--waive scripts/cov_waive.txt] [--detail]

- Gop moi file .dat (testbench khoi + testbench core) va moi instance: mot diem (file, dong, cot,
  loai, ten) tinh la dat neu dat o bat ky instance/lan chay nao.
- Chi tinh file trong rtl/; bo cac dong nam trong `ifndef SYNTHESIS ... `endif (assertion, khong
  tong hop).
- Line (v_line, v_branch, v_expr...): dat khi dem >= 1. Toggle (v_toggle): dat khi dem >= 2
  (da len va da xuong).
- File waiver: moi dong "module|loai|mau|ly do" (loai: line hoac toggle; mau: chuoi con cua ten
  tin hieu (toggle) hoac "file:dong" (line)). Diem khop waiver khong tinh vao phan thieu, nhung
  van in ra cung ly do.
"""
import argparse
import os
import re
import sys
from collections import defaultdict

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def synth_off_lines(path, cache={}):
    if path in cache:
        return cache[path]
    out = set()
    try:
        lines = open(os.path.join(ROOT, path), encoding="utf-8").read().split("\n")
    except OSError:
        cache[path] = out
        return out
    stack = []          # moi muc: True neu la `ifndef SYNTHESIS
    for i, l in enumerate(lines, 1):
        t = l.strip()
        if t.startswith("`ifndef") or t.startswith("`ifdef"):
            stack.append(t.startswith("`ifndef") and "SYNTHESIS" in t)
        elif t.startswith("`endif"):
            if stack:
                stack.pop()
            if any(stack):
                out.add(i)
            continue
        if any(stack):
            out.add(i)
    cache[path] = out
    return out


def parse(files):
    pts = {}            # key -> [count, module, type, file, line, name]
    for fn in files:
        for raw in open(fn, encoding="latin-1"):
            if not raw.startswith("C '"):
                continue
            q = raw.rindex("'")
            body, cnt = raw[3:q], int(raw[q + 1:].strip())
            d = {}
            for kv in body.split("\x01"):
                if "\x02" in kv:
                    k, v = kv.split("\x02", 1)
                    d[k] = v
            f = d.get("f", "")
            if not f.startswith("rtl/"):
                continue
            ln = int(d.get("l", "0"))
            if ln in synth_off_lines(f):
                continue
            page = d.get("page", "")
            typ, _, mod = page.partition("/")
            key = (f, ln, d.get("n", ""), typ, d.get("o", ""))
            if key in pts:
                pts[key][0] = max(pts[key][0], cnt)
            else:
                pts[key] = [cnt, mod, typ, f, ln, d.get("o", "")]
    return pts


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dat", nargs="+")
    ap.add_argument("--waive", default=None)
    ap.add_argument("--detail", action="store_true")
    a = ap.parse_args()
    waivers = []
    if a.waive and os.path.exists(a.waive):
        for l in open(a.waive, encoding="utf-8"):
            l = l.strip()
            if not l or l.startswith("#"):
                continue
            m, t, pat, why = l.split("|", 3)
            waivers.append((m.strip(), t.strip(), pat.strip(), why.strip()))

    pts = parse(a.dat)
    st = defaultdict(lambda: {"line": [0, 0, 0], "toggle": [0, 0, 0]})   # dat, tong, mien tru
    miss = defaultdict(list)
    used = set()
    for (cnt, mod, typ, f, ln, name) in pts.values():
        kind = "toggle" if typ == "v_toggle" else "line"
        ok = cnt >= (2 if kind == "toggle" else 1)
        s = st[mod][kind]
        s[1] += 1
        if ok:
            s[0] += 1
            continue
        why = None
        for i, (wm, wt, pat, w) in enumerate(waivers):
            if wm == mod and wt == kind and (pat in name if kind == "toggle" else pat == f"{f}:{ln}"):
                why = w
                used.add(i)
                break
        if why is not None:
            s[2] += 1
        miss[mod].append((kind, f, ln, name, cnt, why))

    bad = 0
    print(f"{'module':<16} {'line':>16} {'toggle':>22}   (dat/tong, % ; mien tru co ly do)")
    for mod in sorted(st):
        L, T = st[mod]["line"], st[mod]["toggle"]
        lp = 100.0 * L[0] / L[1] if L[1] else 100.0
        tp = 100.0 * T[0] / T[1] if T[1] else 100.0
        lpw = 100.0 * (L[0] + L[2]) / L[1] if L[1] else 100.0
        flag = ""
        if lpw < 100.0:
            flag += " LINE<100"
        if tp < 90.0:
            flag += " TOGGLE<90"
        if flag:
            bad += 1
        print(f"{mod:<16} {L[0]:>5}/{L[1]:<5} {lp:5.1f}% {T[0]:>6}/{T[1]:<6} {tp:5.1f}%  mt line {L[2]}, toggle {T[2]}{flag}")
    if a.detail:
        for mod in sorted(miss):
            print(f"\n== {mod}: diem chua dat")
            agg = defaultdict(list)
            for kind, f, ln, name, cnt, why in sorted(miss[mod], key=lambda x: (x[0], x[2], x[3])):
                if kind == "toggle":
                    base = re.sub(r"\[\d+\]$", "", name)
                    agg[(f, ln, base, why)].append(name)
                else:
                    print(f"  line   {f}:{ln} {name} (dem {cnt})" + (f"  [mien tru: {why}]" if why else ""))
            for (f, ln, base, why), names in sorted(agg.items(), key=lambda x: x[0][1]):
                print(f"  toggle {f}:{ln} {base} ({len(names)} bit)" + (f"  [mien tru: {why}]" if why else ""))
    unused = [waivers[i] for i in range(len(waivers)) if i not in used]
    for w in unused:
        print(f"CANH BAO: waiver khong dung: {'|'.join(w)}")
    print("COV PASS" if bad == 0 else f"COV FAIL ({bad} module chua dat O13)")
    return 0 if bad == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
