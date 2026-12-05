"""Ghi vet tung lenh microcode (P1.5): sau moi lenh, ghi slot/thanh ghi/co vua doi.

    python model/trace.py                 # vet cho moi bai cua bo smoke -> vectors/trace/<ten>.trace
    python model/trace.py basic acvp-kg-1 # vet cho mot bai cua bo khac

Dinh dang (doc bang $fgets + $sscanf trong testbench; phan sau ';' la chu thich):
    I <buoc> <pc> <nhip_vao_da_doc> <nhip_ra_da_ghi>  ; <lenh>
    M <slot> <64 tu 48 bit {c3,c2,c1,c0}>              slot co noi dung doi sau lenh
    R <reg> <8 tu 32 bit>                               thanh ghi doi (0 rho .. 7 Kbar)
    F <ekerr> <dkerr> <neq>                             mot trong ba co doi
    E <status> <tong_nhip_ra>                           ket thuc (END)
Testbench P3 so tung lenh: lenh dau tien co M/R/F khac la noi RTL sai lan dau.
"""
import os
import sys

from asm import load_rom
from core import Core
from isa import disasm
from vecio import read_suite, words_to_bytes, poly_to_words, VEC


class Tracer:
    def __init__(self, f, ninp):
        self.f, self.ninp = f, ninp
        self.mem, self.reg, self.flags = None, None, None

    def snap(self, core):
        return ([list(s) for s in core.mem.m], list(core.reg), (core.ekerr, core.dkerr, core.neq))

    def start(self, core):
        self.mem, self.reg, self.flags = self.snap(core)

    def __call__(self, step, pc, ins, core):
        mem, reg, flags = self.snap(core)
        nin = self.ninp - len(core.inp)
        self.f.write(f"I {step} {pc} {nin} {len(core.out)}  ; {disasm(ins)}\n")
        for s in range(16):
            if mem[s] != self.mem[s]:
                self.f.write(f"M {s} " + " ".join(f"{w:012x}" for w in poly_to_words(mem[s])) + "\n")
        for r in range(8):
            if reg[r] != self.reg[r]:
                ws = [int.from_bytes(reg[r][4 * i:4 * i + 4], "little") for i in range(8)]
                self.f.write(f"R {r} " + " ".join(f"{w:08x}" for w in ws) + "\n")
        if flags != self.flags:
            self.f.write("F " + " ".join(str(int(x)) for x in flags) + "\n")
        self.mem, self.reg, self.flags = mem, reg, flags


def trace_case(prog, entry, v, path):
    op = v.f[0]
    inp = words_to_bytes(v.inw)
    core = Core(prog, entry)
    with open(path, "w", newline="\n") as f:
        f.write(f"# vet {v.name} op={op} -- sinh boi model/trace.py, KHONG SUA TAY\n")
        f.write("# dinh dang: xem model/trace.py. Trang thai dau: moi slot, thanh ghi, co = 0\n")
        tr = Tracer(f, len(inp) // 4)
        tr.start(core)
        st, out = core.run(op, inp, trace=tr)
        f.write(f"E {st} {len(out) // 4}\n")
    assert (st, out) == (v.f[1], words_to_bytes(v.outw)), f"{v.name}: ket qua khac vector"
    return path


def main(argv):
    suite = argv[0] if argv else "smoke"
    pick = set(argv[1:])
    prog, entry = load_rom()
    outdir = os.path.join(VEC, "trace")
    os.makedirs(outdir, exist_ok=True)
    n = 0
    for v in read_suite(suite):
        if v.f[0] >= 3 or (pick and v.name not in pick):
            continue
        p = trace_case(prog, entry, v, os.path.join(outdir, f"{v.name}.trace"))
        with open(p) as f:
            lines = f.read().splitlines()
        ni = sum(1 for x in lines if x.startswith("I "))
        print(f"{os.path.relpath(p, os.path.dirname(VEC))}: {ni} lenh, {os.path.getsize(p) / 1e3:.0f} kB")
        n += 1
    return 0 if n else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
