"""Assembler microcode (D34; spec Ctrl/Mem/HostIF muc C.2, C.4).

    python model/asm.py            # sinh rtl/gen/mk_ucode_rom.hex, mk_ucode_entry.svh, mk_ucode.lst
    python model/asm.py --check    # chi kiem file sinh ra con khop nguon (khong ghi)

Kiem tinh tren moi duong chay (moi nhanh BRERR, ca CALL/RET):
  MC1  chi BRERR re nhanh co dieu kien; neq chi doc qua MOVE KOUT (cau truc ISA)
  MC2  moi duong ket thuc bang CLEAR roi END
  MC3  khong doc HOST sau BRERR; so nhip vao/ra dung spec tong muc 3.5
  MC4  rang buoc slot spec NTT/ALU muc 5
  MC5  vat Keccak: G <= 16 word, H <= 8 word; CBD 32 word o SHAKE256; BMS o XOF
  MC6  n cua MOVE co codec khop bang cop
Them: giao thuc Keccak (init -> hap thu -> word cuoi -> vat), CALL 1 muc, doc slot/thanh
ghi chua ghi tren duong do, moi lenh deu toi duoc, ROM <= 512.
"""
import os
import re
import sys

from codec import cop_beats, is_encode, COP
from isa import (Instr, encode, decode, disasm, with_target, ROM_DEPTH, WIDTH, SRC, DST,
                 REG, dst_names)
from mem import parity
from program import build, ENTRY_LABELS, SLOT_NAMES

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
GEN = os.path.join(ROOT, "rtl", "gen")
ROM_HEX = os.path.join(GEN, "mk_ucode_rom.hex")
ENTRY_SVH = os.path.join(GEN, "mk_ucode_entry.svh")
LISTING = os.path.join(GEN, "mk_ucode.lst")

# so nhip 32 bit vao/ra cua tung op (spec tong muc 3.5); loi: ra 0 nhip
IO_BEATS = {"KEYGEN": (16, 1184), "ENCAPS": (400, 400), "DECAPS": (1184, 8)}
SQUEEZE_MAX = {0: 16, 1: 8}            # kmode G, H (MC5)


class AsmError(Exception):
    pass


def err(pc, ins, msg):
    raise AsmError(f"[{pc:3d}] {disasm(ins)}: {msg}")


# ----------------------------------------------------------------- phan giai
def assemble():
    src, labels = build()
    if len(src) > ROM_DEPTH:
        raise AsmError(f"chuong trinh {len(src)} lenh > ROM {ROM_DEPTH}")
    prog = []
    for pc, ins in enumerate(src):
        if ins.op in ("BRERR", "CALL"):
            if ins.target not in labels:
                err(pc, ins, f"nhan {ins.target} khong co")
            ins = with_target(ins, labels[ins.target])
        prog.append(ins)
    entry = {op: labels[name] for op, name in enumerate(ENTRY_LABELS)}
    return prog, entry, labels


# ----------------------------------------------------------------- kiem tung lenh
def check_instr(pc, ins):
    o = ins.op
    try:
        w = encode(ins)
    except AssertionError as e:
        err(pc, ins, str(e))
    if decode(w) != ins:
        err(pc, ins, "decode(encode) khong ra lenh ban dau")
    if o == "KINIT" and not ins.seed and (ins.imm or ins.nb or ins.reg):
        err(pc, ins, "KINIT khong SEED nhung imm/nb/reg khac 0")
    if o == "KIMM" or (o == "KINIT" and ins.seed):
        if ins.nb not in (1, 2):
            err(pc, ins, "nb phai la 1 hoac 2")
        if ins.nb == 1 and ins.imm >> 8:
            err(pc, ins, "nb = 1 nhung imm[15:8] khac 0 (spec Keccak K1)")
    if o == "BMM":                                                     # MC4
        if parity(ins.a) == parity(ins.b):
            err(pc, ins, "MC4: f, g cung parity (trung bank)")
        if ins.d in (ins.a, ins.b):
            err(pc, ins, "MC4: dst trung f hoac g")
    if o == "BMS" and ins.d == ins.b:
        err(pc, ins, "MC4: dst = g")
    if o == "BMS" and parity(ins.d) == parity(ins.b):                 # MC4, D42
        err(pc, ins, "MC4: BMS dst, g cung parity (trung bank, can doc cung chu ky)")
    if o == "MOVE":
        dn = dst_names(ins.dst)
        if not dn:
            err(pc, ins, "MOVE khong co dich")
        if ins.n < 1:
            err(pc, ins, "n = 0")
        src = ins.src
        if src not in SRC.values():
            err(pc, ins, "ma src khong hop le")
        codec_src, codec_dst = src == SRC["CODEC"], "CODEC" in dn
        if codec_src and codec_dst:
            err(pc, ins, "codec vua la nguon vua la dich")
        if codec_src or codec_dst:                                     # MC6
            if codec_src != is_encode(ins.cop):
                err(pc, ins, "chieu cop khong khop vai tro codec")
            if ins.n != cop_beats(ins.cop):
                err(pc, ins, f"MC6: n = {ins.n}, cop can {cop_beats(ins.cop)}")
        elif ins.cop or ins.slot:
            err(pc, ins, "cop/slot dat nhung khong dung codec")
        if ins.chk and not (codec_dst and ins.cop == COP["DEC12"]):
            err(pc, ins, "chk chi dung voi DEC12")
        if ins.klast and "KECCAK" not in dn:
            err(pc, ins, "klast nhung khong hap thu Keccak")
        uses_reg = src in (SRC["REG"],) or "REG" in dn
        if src in (SRC["REG"], SRC["KOUT"]) or set(dn) & {"REG", "HCMP"}:
            if ins.n != 8:
                err(pc, ins, "REG/KOUT/HCMP can n = 8")
        if not uses_reg and ins.reg:
            err(pc, ins, "reg dat nhung khong dung REG")
        if src == SRC["HOST"] and "HOST" in dn:
            err(pc, ins, "HOST -> HOST")


# ----------------------------------------------------------------- kiem theo duong
def walk(prog, entry_pc, name):
    """Liet ke moi duong tu entry (BRERR: ca hai nhanh). Tra ve so duong, tap pc da tham."""
    visited, npath = set(), 0
    W = {"slots": set(), "regs": set()}

    def rd_slot(pc, ins, s, st):
        if s not in st["slots"]:
            err(pc, ins, f"doc slot {s} ({SLOT_NAMES.get(s, '?')}) chua ghi tren duong nay")

    def rd_reg(pc, ins, r, st):
        if r not in st["regs"]:
            err(pc, ins, f"doc thanh ghi {r} chua ghi tren duong nay")

    def go(pc, st):
        nonlocal npath
        for _ in range(2000):
            if not 0 <= pc < len(prog):
                raise AsmError(f"{name}: pc {pc} ra ngoai chuong trinh")
            ins = prog[pc]
            visited.add(pc)
            o = ins.op
            nxt = pc + 1
            kc = st["kc"]

            def absorb(last):
                if kc["mode"] is None:
                    err(pc, ins, "hap thu truoc KINIT")
                if kc["final"]:
                    err(pc, ins, "hap thu sau word cuoi")
                kc["absorbed"] = True
                if last:
                    kc["final"] = True

            def squeeze(nw):
                if not kc["final"]:
                    err(pc, ins, "vat Keccak truoc word cuoi")
                kc["sq"] += nw
                lim = SQUEEZE_MAX.get(kc["mode"])
                if lim is not None and kc["sq"] > lim:
                    err(pc, ins, f"MC5: vat {kc['sq']} word > {lim}")

            if o == "KINIT":
                if kc["absorbed"] and not kc["final"]:
                    err(pc, ins, "KINIT khi phien truoc hap thu do dang")
                st["kc"] = {"mode": ins.kmode, "final": False, "absorbed": False, "sq": 0}
                if ins.seed:                                           # SEED: hap thu xong luon
                    rd_reg(pc, ins, ins.reg, st)
                    st["kc"].update(final=True, absorbed=True)
            elif o == "KIMM":
                absorb(True)
            elif o == "MOVE":
                dn = dst_names(ins.dst)
                if "CDST" in dn and st["ret"] is None:
                    err(pc, ins, "CDST ngoai chuong trinh con")
                if ins.src == SRC["HOST"]:
                    if st["brerr"]:
                        err(pc, ins, "MC3: doc HOST sau BRERR")
                    st["in"] += ins.n
                if "HOST" in dn or ("CDST" in dn and st["cdst"] == 0):
                    st["out"] += ins.n
                if ins.src == SRC["KECCAK"]:
                    squeeze(ins.n)
                if ins.src == SRC["REG"]:
                    rd_reg(pc, ins, ins.reg, st)
                if ins.src == SRC["KOUT"]:
                    rd_reg(pc, ins, REG["K"], st)
                    rd_reg(pc, ins, REG["Kbar"], st)
                if ins.src == SRC["CODEC"]:
                    rd_slot(pc, ins, ins.slot, st)
                if "HCMP" in dn:
                    rd_reg(pc, ins, REG["h"], st)
                if "KECCAK" in dn:
                    absorb(bool(ins.klast))
                if "REG" in dn:
                    st["regs"].add(ins.reg)
                if "CODEC" in dn:
                    st["slots"].add(ins.slot)
            elif o == "CBD":
                if kc["mode"] != 2:
                    err(pc, ins, "MC5: CBD can SHAKE256 (PRF)")
                squeeze(32)
                st["slots"].add(ins.b)
            elif o == "BMS":
                if kc["mode"] != 3:
                    err(pc, ins, "MC5: BMS can XOF")
                squeeze(0)
                rd_slot(pc, ins, ins.b, st)
                if ins.acc:
                    rd_slot(pc, ins, ins.d, st)
                st["slots"].add(ins.d)
            elif o == "BMM":
                rd_slot(pc, ins, ins.a, st)
                rd_slot(pc, ins, ins.b, st)
                if ins.acc:
                    rd_slot(pc, ins, ins.d, st)
                st["slots"].add(ins.d)
            elif o in ("NTT", "INTT"):
                rd_slot(pc, ins, ins.d, st)
            elif o in ("ADD", "SUB"):
                rd_slot(pc, ins, ins.a, st)
                rd_slot(pc, ins, ins.b, st)
                st["slots"].add(ins.d)
            elif o == "CLEAR":
                st["slots"], st["regs"] = set(), set()
                st["kc"] = {"mode": 1, "final": False, "absorbed": False, "sq": 0}
                st["cleared_at"] = pc
            elif o == "BRERR":
                st["brerr"] = True
                # nhanh loi: tach mot ban sao trang thai
                go(ins.target, clone(st, err_path=True))
            elif o == "CALL":
                if st["ret"] is not None:
                    err(pc, ins, "CALL long nhau (ngan xep 1 muc)")
                st["ret"], st["cdst"] = nxt, ins.cdst
                nxt = ins.target
            elif o == "RET":
                if st["ret"] is None:
                    err(pc, ins, "RET khong co CALL")
                nxt, st["ret"] = st["ret"], None
            elif o == "END":
                if st.get("cleared_at") != pc - 1:
                    err(pc, ins, "MC2: END khong dung ngay sau CLEAR")
                if st["ret"] is not None:
                    err(pc, ins, "END trong chuong trinh con")
                exp_in, exp_out = IO_BEATS[name]
                if st["err_path"]:
                    exp_out = 0
                if st["in"] != exp_in or st["out"] != exp_out:
                    err(pc, ins, f"so nhip vao/ra {st['in']}/{st['out']}, spec {exp_in}/{exp_out}")
                npath += 1
                return
            elif o == "NOP":
                pass
            pc = nxt
        raise AsmError(f"{name}: duong qua dai")

    def clone(st, err_path=False):
        c = dict(st)
        c["slots"], c["regs"], c["kc"] = set(st["slots"]), set(st["regs"]), dict(st["kc"])
        c["err_path"] = st["err_path"] or err_path
        return c

    st0 = {"kc": {"mode": 1, "final": False, "absorbed": False, "sq": 0}, "ret": None, "cdst": 0,
           "brerr": False, "in": 0, "out": 0, "err_path": False, **W}
    go(entry_pc, clone(st0))
    return npath, visited


def check_program(prog, entry):
    for pc, ins in enumerate(prog):
        check_instr(pc, ins)
    seen, paths = set(), {}
    for op, name in enumerate(ENTRY_LABELS):
        npath, vis = walk(prog, entry[op], name)
        paths[name] = npath
        seen |= vis
    dead = sorted(set(range(len(prog))) - seen)
    if dead:
        raise AsmError(f"lenh khong toi duoc: {dead}")
    # MC1: theo cau truc ISA chi BRERR re nhanh co dieu kien (theo ekerr/dkerr);
    # neq chi toi mux KOUT. Kiem lai: khong co opcode nao khac doi pc theo du lieu.
    assert {i.op for i in prog} <= {"KINIT", "KIMM", "MOVE", "CBD", "BMS", "BMM", "NTT", "INTT",
                                    "ADD", "SUB", "CLEAR", "BRERR", "CALL", "RET", "END"}
    return paths


# ----------------------------------------------------------------- file
def rom_words(prog):
    return [encode(i) for i in prog] + [0] * (ROM_DEPTH - len(prog))


def render(prog, entry, labels):
    nhex = WIDTH // 4
    rom = "".join(f"{w:0{nhex}x}\n" for w in rom_words(prog))
    sv = ["// Tu sinh boi model/asm.py -- KHONG SUA TAY. Nguon: model/program.py",
          f"localparam int unsigned UCODE_LEN = {len(prog)};"]
    for op, name in enumerate(ENTRY_LABELS):
        sv.append(f"localparam logic [8:0] ENTRY_{name} = 9'd{entry[op]};")
    sv.append("")
    inv = {}
    for k, v in labels.items():
        inv.setdefault(v, []).append(k)
    lst = ["; Tu sinh boi model/asm.py -- KHONG SUA TAY",
           "; dia_chi  ma_40bit    lenh"]
    for pc, ins in enumerate(prog):
        for lb in inv.get(pc, []):
            lst.append(f"{lb}:")
        lst.append(f"  {pc:3d}    {encode(ins):010x}  {disasm(ins)}")
    return rom, "\n".join(sv), "\n".join(lst) + "\n"


def load_rom(rom_path=ROM_HEX, entry_path=ENTRY_SVH):
    """Doc rom.hex + ENTRY, giai ma tung lenh 40 bit -> (prog, entry)."""
    with open(rom_path) as f:
        words = [int(x, 16) for x in f.read().split()]
    assert len(words) == ROM_DEPTH
    with open(entry_path) as f:
        txt = f.read()
    n = int(re.search(r"UCODE_LEN = (\d+);", txt).group(1))
    entry = {op: int(re.search(rf"ENTRY_{name} = 9'd(\d+);", txt).group(1))
             for op, name in enumerate(ENTRY_LABELS)}
    assert all(w == 0 for w in words[n:]), "vung ROM sau chuong trinh khac 0"
    return [decode(w) for w in words[:n]], entry


def main(argv):
    prog, entry, labels = assemble()
    paths = check_program(prog, entry)
    files = dict(zip((ROM_HEX, ENTRY_SVH, LISTING), render(prog, entry, labels)))
    ends = sorted(labels.items(), key=lambda kv: kv[1]) + [("", len(prog))]
    sizes = ", ".join(f"{a} {ends[i + 1][1] - b}" for i, (a, b) in enumerate(ends[:-1]))
    print(f"{len(prog)} lenh ({sizes}); duong da kiem: {paths}")
    if "--check" in argv:
        stale = []
        for p, txt in files.items():
            try:
                with open(p, newline="") as f:
                    same = f.read() == txt
            except FileNotFoundError:
                same = False
            if not same:
                stale.append(os.path.relpath(p, ROOT))
        if stale:
            print("FILE CU, chay lai python model/asm.py:", stale)
            return 1
        print("File sinh ra khop nguon")
        return 0
    os.makedirs(GEN, exist_ok=True)
    for p, txt in files.items():
        with open(p, "w", newline="\n") as f:
            f.write(txt)
        print("ghi", os.path.relpath(p, ROOT))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
