"""Mutation test (P4.6, O13). Chay trong WSL qua scripts/run_mut.sh (can verilator trong PATH).

Moi mutant (scripts/mutants.txt): chep file RTL da sua vao build/mut/src/, dich testbench core voi
file do, chay lan luot cac tang; mutant bi giet o tang dau tien that bai (ma thoat khac 0 hoac
khong co dong "TB PASS"). Tang cuoi la testbench cua chinh khoi bi sua (neu co).
Dung: python3 scripts/mutate.py [id ...]
"""
import os
import re
import shutil
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(ROOT)
OUT = "build/mut"

STAGES = [
    ("smoke", ["+suite=smoke", "+s5=1"]),
    ("fault", ["+suite=fault", "+s5=1"]),
    ("basic-rand-rst", ["+suite=basic", "+rand", "+rst_test", "+seed=51"]),
    ("random", ["+suite=random", "+stride=3"]),
]


def load():
    ms = []
    for l in open("scripts/mutants.txt", encoding="utf-8"):
        l = l.rstrip("\n")
        if not l.strip() or l.startswith("#"):
            continue
        p = [x.strip() for x in l.split(" ## ")]
        assert len(p) == 5, l
        mid, f, old, new, desc = p
        ms.append((mid, f, old.replace("\\n", "\n"), new.replace("\\n", "\n"), desc))
    return ms


def flist(listfile, f, mf):
    """Doc files.f, thay duong dan file goc bang ban mutant."""
    out = []
    for l in open(listfile, encoding="utf-8"):
        l = l.strip()
        if not l:
            continue
        out.append(mf if l == f else l)
    return out


def build(top, files, tbf, mdir):
    args = ["verilator", "--binary", "--assert", "--timing", "--quiet", "-j", "0", "-Wno-fatal",
            "--top-module", top, "-Mdir", mdir, "-o", "sim"]
    for x in files:
        if x.startswith("+incdir+"):
            args.append(x)
        else:
            args.append(x)
    args += ["-f", tbf]
    r = subprocess.run(args, capture_output=True, text=True)
    return r.returncode == 0, r.stdout + r.stderr


def run(sim, plus, timeout=900):
    try:
        r = subprocess.run([sim] + plus, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return False, "het thoi gian"
    ok = r.returncode == 0 and re.search(r"^TB PASS", r.stdout, re.M) is not None
    txt = r.stdout + r.stderr
    why = ""
    for l in txt.split("\n"):
        if "LOI" in l or "ASSERT" in l or "FATAL" in l or "FAIL" in l or "Error" in l:
            why = l.strip()
            break
    return ok, why


def main():
    ms = load()
    want = set(sys.argv[1:])
    if want:
        ms = [m for m in ms if m[0] in want]
    os.makedirs(OUT, exist_ok=True)
    res = []
    for mid, f, old, new, desc in ms:
        t0 = time.time()
        src = open(f, encoding="utf-8").read()
        n = src.count(old)
        if n != 1:
            res.append((mid, f, desc, "LOI MUTANT", f"doan goc xuat hien {n} lan"))
            print(f"{mid}: LOI MUTANT ({n} lan)", flush=True)
            continue
        mf = os.path.join(OUT, "src", f)
        os.makedirs(os.path.dirname(mf), exist_ok=True)
        open(mf, "w", encoding="utf-8").write(src.replace(old, new))
        blk = f.split("/")[1]
        verdict, where = "SONG", ""
        ok, log = build("tb_mlkem_top", flist("rtl/mlkem_top/files.f", f, mf), "tb/mlkem_top/files.f",
                        f"{OUT}/obj_top")
        if not ok:
            res.append((mid, f, desc, "LOI DICH", log.strip().split("\n")[0]))
            print(f"{mid}: LOI DICH", flush=True)
            continue
        for name, plus in STAGES:
            ok, why = run(f"{OUT}/obj_top/sim", plus + ["+maxfail=1"])
            if not ok:
                verdict, where = "GIET", f"{name}: {why}"
                break
        if verdict == "SONG" and os.path.exists(f"tb/{blk}/files.f"):
            ok, log = build(f"tb_{blk}", flist(f"rtl/{blk}/files.f", f, mf), f"tb/{blk}/files.f",
                            f"{OUT}/obj_blk")
            if ok:
                ok, why = run(f"{OUT}/obj_blk/sim", [])
                if not ok:
                    verdict, where = "GIET", f"tb_{blk}: {why}"
            else:
                verdict, where = "LOI DICH", "tb khoi"
        if verdict == "SONG" and desc.startswith("[tuong duong]"):
            verdict = "TUONG DUONG"
        res.append((mid, f, desc, verdict, where))
        print(f"{mid}: {verdict} ({time.time() - t0:.0f}s) {where}", flush=True)

    print("\n| id | file | mutant | ket qua | bi bat o |")
    print("| :--- | :--- | :--- | :--- | :--- |")
    for mid, f, desc, v, w in res:
        print(f"| {mid} | `{f}` | {desc} | {v} | {w.replace('|', '/')} |")
    nk = sum(1 for r in res if r[3] == "GIET")
    ne = sum(1 for r in res if r[3] == "TUONG DUONG")
    print(f"\nMUT: {nk}/{len(res)} mutant bi giet, {ne} tuong duong (da chung minh)")
    return 0 if nk + ne == len(res) else 1


if __name__ == "__main__":
    sys.exit(main())
