"""Chay mo hinh tren cac bo vector (D36). Day la "RTL bang Python": cung file vector ma
testbench SystemVerilog se doc.

    python model/check_model.py                 # moi bo cap core + block
    python model/check_model.py smoke basic     # chon bo
    python model/check_model.py --src           # chay chuong trinh tu nguon thay vi rom.hex
    python model/check_model.py --cycle         # NTT/ALU theo chu ky (si_valid ngau nhien)

Core chay tu rtl/gen/mk_ucode_rom.hex (giai ma tung lenh 40 bit). op 3..7: mo hinh tra
status 3 khong doc/ghi luong (hanh vi cua may trang thai ctrl, spec Ctrl C.1).
"""
import random
import sys
import time

import alu
import codec as mcodec
import sampler as msampler
from asm import assemble, load_rom
from core import Core
from mem import PolyMem
from vecio import read_suite, words_to_bytes, words_to_poly, poly_to_words

CORE = ("smoke", "basic", "edge", "fault", "random", "kat1000", "regression")
BLOCK = ("block/keccak", "block/sampler", "block/ntt_alu", "block/codec")
OUT_BYTES = {0: 4736, 1: 1600, 2: 32}


def run_core_suite(suite, prog, entry, cycle):
    bad = []
    for v in read_suite(suite):
        op, st = v.f[0], v.f[1]
        inp = words_to_bytes(v.inw)
        if op >= 3:
            got = (3, b"")
        else:
            a = alu
            if cycle:
                from alu_cycle import CycleAlu
                rng = random.Random(hash(v.name) & 0xFFFF)
                pat = [rng.random() < 0.5 for _ in range(512)]
                a = CycleAlu(1, si_valid=lambda t, pat=pat: pat[t % 512])
            got = Core(prog, entry, alu=a).run(op, inp)
        if got != (st, words_to_bytes(v.outw)):
            bad.append(v.name)
    return bad


def run_keccak(v):
    """keccak.py dung hashlib lam loi: bo nay o muc mo hinh chi kiem cach dong goi word;
    gia tri that su duoc kiem khi chay RTL (P2.5)."""
    from keccak import Keccak
    kmode, nin, nout = v.f
    k = Keccak()
    k.init(kmode)
    k.absorb(words_to_bytes(v.inw, nin), True)
    out = b"".join(k.squeeze_word() for _ in range((nout + 3) // 4))[:nout]
    return out == words_to_bytes(v.outw, nout)


def run_sampler(v):
    kind, used, _ = v.f
    if kind == 0:
        pos = [0]

        def nxt():
            w = v.inw[pos[0]].to_bytes(4, "little")
            pos[0] += 1
            return w
        got = msampler.sample_ntt_stream(nxt)
        return pos[0] == used and poly_to_words([x for w in got for x in w]) == v.outw
    got = msampler.cbd2_from_words([w.to_bytes(4, "little") for w in v.inw])
    return poly_to_words([x for w in got for x in w]) == v.outw


def run_ntt_alu(v):
    aop, acc, _ = v.f
    ps = [words_to_poly(v.inw[64 * i:64 * i + 64]) for i in range(len(v.inw) // 64)]
    m = PolyMem()
    for s, p in zip((0, 1, 2), ps):
        m.m[s] = list(p)
    if aop == 0:
        alu.alu_ntt(m, 0)
        r = m.m[0]
    elif aop == 1:
        alu.alu_intt(m, 0)
        r = m.m[0]
    elif aop == 2:
        alu.alu_bms(m, 2, [ps[0][4 * w:4 * w + 4] for w in range(64)], 1, acc)
        r = m.m[2]
    elif aop == 3:
        alu.alu_bmm(m, 2, 0, 1, acc)
        r = m.m[2]
    else:
        alu.alu_addsub(m, 2, 0, 1, sub=aop == 5)
        r = m.m[2]
    return poly_to_words(r) == v.outw


def run_codec(v):
    cop, chk, err = v.f
    m = PolyMem()
    if mcodec.is_encode(cop):
        m.m[0] = words_to_poly(v.inw)
        beats = mcodec.codec_encode(m, cop, 0)
        return [int.from_bytes(b, "little") for b in beats] == v.outw
    e = mcodec.codec_decode(m, cop, 0, [w.to_bytes(4, "little") for w in v.inw], chk)
    return int(e) == err and poly_to_words(m.m[0]) == v.outw


BLOCK_FN = {"block/keccak": run_keccak, "block/sampler": run_sampler,
            "block/ntt_alu": run_ntt_alu, "block/codec": run_codec}


def main(argv):
    flags = {a for a in argv if a.startswith("--")}
    suites = [a for a in argv if not a.startswith("--")] or list(CORE + BLOCK)
    if "--src" in flags:
        prog, entry, _ = assemble()
        where = "nguon"
    else:
        prog, entry = load_rom()
        where = "rom.hex"
    print(f"Mo hinh: chuong trinh tu {where}; NTT/ALU {'theo chu ky' if '--cycle' in flags else 'chuc nang'}")
    nbad = 0
    for s in suites:
        t0 = time.time()
        if s in BLOCK_FN:
            vs = read_suite(s)
            bad = [v.name for v in vs if not BLOCK_FN[s](v)]
            n = len(vs)
        else:
            n = len(read_suite(s))
            bad = run_core_suite(s, prog, entry, "--cycle" in flags)
        nbad += len(bad)
        print(f"  {s:16s} {n - len(bad):5d}/{n:<5d} {'DAT' if not bad else 'LOI'}  ({time.time() - t0:.1f} s)")
        for b in bad[:10]:
            print("     sai:", b)
    print("TAT CA DAT" if nbad == 0 else f"{nbad} bai sai")
    return 1 if nbad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
