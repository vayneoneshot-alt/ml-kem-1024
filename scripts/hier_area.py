#!/usr/bin/env python3
"""Doc ket qua `stat -liberty` cua Yosys (giu phan cap) va in dien tich theo khoi.

    python3 scripts/hier_area.py <area_hier.txt> [--ge 0.798] [--mem REGEX] [--top-level N]

- Dien tich moi khoi la dien tich bao gom ca cay con (Yosys chi in dien tich rieng cua tung
  module; script nay cong them cac module con theo so lan the hien).
- --mem: regex ten module la bo nho (vi du 'poly_slot' hoac 'mk_ram_1r1w'). Dien tich bo
  nho = tong dien tich cac the hien khop regex; phan con lai la logic.
- --ge: dien tich 1 GE (NAND2_X1) bang um^2, mac dinh 0.798 (Nangate45).
Dung chung cho cong trinh nay va cong trinh doi chieu, de hai ben tinh cung mot cach.
"""
import argparse
import re
import sys


def parse(path):
    own, tree, top_total = {}, [], None
    section = None
    for raw in open(path, encoding="utf-8", errors="replace"):
        line = raw.rstrip("\n")
        m = re.match(r"^=== (.*) ===\s*$", line)
        if m:
            section = m.group(1)
            continue
        m = re.search(r"Chip area for (top )?module '\\?(.*)': ([0-9.]+)\s*$", line)   # ten co the chua dau nhay
        if m:
            if m.group(1):
                top_total = float(m.group(3))
            else:
                own[m.group(2)] = float(m.group(3))
            continue
        if section == "design hierarchy":
            if "Number of wires" in line:
                section = "done"
                continue
            m = re.match(r"^(\s+)(\S+)\s+(\d+)\s*$", line)
            if m:
                tree.append((len(m.group(1)), m.group(2).lstrip("\\"), int(m.group(3))))
    own = {k.lstrip("\\"): v for k, v in own.items()}
    return own, tree, top_total


def build(tree):
    """Tra ve (ten_top, con) voi con[ten_cha_theo_vi_tri] = [(chi_so, ten, so_lan)]."""
    nodes = [{"name": n, "cnt": c, "depth": d, "kids": []} for d, n, c in tree]
    stack = []
    for nd in nodes:
        while stack and stack[-1]["depth"] >= nd["depth"]:
            stack.pop()
        if stack:
            stack[-1]["kids"].append(nd)
        stack.append(nd)
    return nodes[0]


def incl(node, own):
    return own.get(node["name"], 0.0) + sum(k["cnt"] * incl(k, own) for k in node["kids"])


def mem_area(node, own, rx, mult=1):
    tot = 0.0
    for k in node["kids"]:
        m = mult * k["cnt"]
        if rx.search(k["name"]):
            tot += m * incl(k, own)
        else:
            tot += mem_area(k, own, rx, m)
    return tot


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("file")
    ap.add_argument("--ge", type=float, default=0.798)
    ap.add_argument("--mem", default=None)
    a = ap.parse_args()
    own, tree, total = parse(a.file)
    if not tree:
        sys.exit("khong thay muc 'design hierarchy' trong " + a.file)
    top = build(tree)
    calc = incl(top, own)
    if total is None:
        total = calc
    if abs(calc - total) > 0.002 * total:
        print(f"CANH BAO: tong tu cay ({calc:.0f}) lech tong Yosys ({total:.0f})", file=sys.stderr)
    rx = re.compile(a.mem) if a.mem else None
    mem = mem_area(top, own, rx) if rx else 0.0
    logic = total - mem

    print(f"{'Khoi (gom cay con)':44s} {'so lan':>6s} {'um^2':>12s} {'kGE':>9s} {'% tong':>7s}")
    rows = [(k["name"], k["cnt"], incl(k, own)) for k in top["kids"]]
    rows.append((top["name"] + " (phan rieng cua top)", 1, own.get(top["name"], 0.0)))
    for n, c, ar in sorted(rows, key=lambda r: -r[1] * r[2]):
        ar_all = c * ar
        if len(n) > 44:
            n = n[:20] + "..." + n[-21:]
        print(f"{n:44s} {c:6d} {ar_all:12.0f} {ar_all / a.ge / 1000:9.1f} {100 * ar_all / total:6.1f}%")
    print()
    print(f"Tong                          {total:14.1f} um^2 = {total / a.ge / 1000:9.1f} kGE")
    if rx:
        print(f"  bo nho ({a.mem})".ljust(30) + f"{mem:14.1f} um^2 = {mem / a.ge / 1000:9.1f} kGE")
        print(f"  logic (tru bo nho)".ljust(30) + f"{logic:14.1f} um^2 = {logic / a.ge / 1000:9.1f} kGE")


if __name__ == "__main__":
    main()
