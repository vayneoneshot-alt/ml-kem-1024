"""Tap lenh microcode 40 bit (spec Ctrl/Mem/HostIF muc C.2, B.1, B.2).

Mot lenh duoc bieu dien bang Instr (moi truong so nguyen, truong khong dung = 0).
encode() / decode() la nghich dao cua nhau tren moi lenh hop le; core.py chay
danh sach Instr, nen chay tu nguon hay tu rom.hex di qua cung mot duong.
"""
from dataclasses import dataclass, fields, replace

from codec import COP_NAME
from keccak import KMODE_NAME

WIDTH = 40
ROM_DEPTH = 512
PC_BITS = 9

OPC = {"NOP": 0, "KINIT": 1, "KIMM": 2, "MOVE": 3, "CBD": 4, "BMS": 5, "BMM": 6, "NTT": 7,
       "INTT": 8, "ADD": 9, "SUB": 10, "CLEAR": 11, "BRERR": 12, "CALL": 13, "RET": 14, "END": 15}
OPC_NAME = {v: k for k, v in OPC.items()}

SRC = {"HOST": 0, "REG": 1, "KOUT": 2, "KECCAK": 3, "CODEC": 4}
SRC_NAME = {v: k for k, v in SRC.items()}
DST = {"HOST": 0, "REG": 1, "KECCAK": 2, "CODEC": 3, "CBUF_WR": 4, "HCMP": 5, "CCMP": 6, "CDST": 7}
DST_NAME = {v: k for k, v in DST.items()}
REG = {"rho": 0, "sigma": 1, "z": 2, "h": 3, "m": 4, "K": 5, "r": 6, "Kbar": 7}
REG_NAME = {v: k for k, v in REG.items()}
CDST = {"HOST": 0, "CCMP": 1}

# (ten truong, bit thap, so bit) cho tung opcode
LAYOUT = {
    "NOP": [], "CLEAR": [], "RET": [], "END": [],
    # KINIT seed=1 (lenh gop SEED, D44): init + nap REG(reg) 32 B + imm (nb byte, word cuoi) mot lan
    "KINIT": [("imm", 0, 16), ("nb", 16, 2), ("kmode", 18, 2), ("reg", 20, 3), ("seed", 23, 1)],
    "KIMM": [("imm", 0, 16), ("nb", 16, 2)],
    "MOVE": [("src", 33, 3), ("dst", 25, 8), ("n", 18, 7), ("reg", 15, 3), ("cop", 11, 4),
             ("slot", 7, 4), ("klast", 6, 1), ("chk", 5, 1)],
    "CBD": [("b", 0, 4)],
    "BMS": [("d", 8, 4), ("b", 0, 4), ("acc", 12, 1)],
    "BMM": [("d", 8, 4), ("a", 4, 4), ("b", 0, 4), ("acc", 12, 1)],
    "NTT": [("d", 8, 4)],
    "INTT": [("d", 8, 4)],
    "ADD": [("d", 8, 4), ("a", 4, 4), ("b", 0, 4)],
    "SUB": [("d", 8, 4), ("a", 4, 4), ("b", 0, 4)],
    "BRERR": [("target", 0, 9)],
    "CALL": [("target", 0, 9), ("cdst", 9, 1)],
}


@dataclass(frozen=True)
class Instr:
    op: str
    kmode: int = 0
    imm: int = 0
    nb: int = 0
    src: int = 0
    dst: int = 0
    n: int = 0
    reg: int = 0
    cop: int = 0
    slot: int = 0
    klast: int = 0
    chk: int = 0
    d: int = 0
    a: int = 0
    b: int = 0
    acc: int = 0
    target: object = 0        # nhan (str) truoc khi assembler phan giai, so sau do
    cdst: int = 0
    seed: int = 0


def check_fields(ins):
    """Moi truong khong thuoc LAYOUT phai bang 0; moi truong phai vua so bit."""
    used = {f for f, _, _ in LAYOUT[ins.op]}
    for f in fields(Instr):
        if f.name == "op":
            continue
        v = getattr(ins, f.name)
        if f.name not in used:
            assert v == 0, f"{ins.op}: truong {f.name} = {v} khong dung, phai bang 0"
    for name, _, nbit in LAYOUT[ins.op]:
        v = getattr(ins, name)
        assert isinstance(v, int) and 0 <= v < (1 << nbit), f"{ins.op}: {name} = {v} vuot {nbit} bit"


def encode(ins):
    check_fields(ins)
    word = OPC[ins.op] << 36
    for name, lo, _ in LAYOUT[ins.op]:
        word |= getattr(ins, name) << lo
    return word


def decode(word):
    assert 0 <= word < (1 << WIDTH)
    op = OPC_NAME[word >> 36]
    kw, mask = {}, 0xF << 36
    for name, lo, nbit in LAYOUT[op]:
        kw[name] = (word >> lo) & ((1 << nbit) - 1)
        mask |= ((1 << nbit) - 1) << lo
    assert word & ~mask == 0, f"{op}: bit ngoai truong khac 0 ({word:010x})"
    return Instr(op, **kw)


def dst_names(mask):
    return [DST_NAME[i] for i in range(8) if mask >> i & 1]


def disasm(ins):
    """Chuoi de doc cho trace va listing."""
    o = ins.op
    if o == "KINIT":
        if ins.seed:
            return f"KINIT {KMODE_NAME[ins.kmode]}, SEED({REG_NAME[ins.reg]}, 0x{ins.imm:04x}, {ins.nb})"
        return f"KINIT {KMODE_NAME[ins.kmode]}"
    if o == "KIMM":
        return f"KIMM 0x{ins.imm:04x}, {ins.nb}"
    if o == "MOVE":
        s = SRC_NAME[ins.src]
        if s == "REG":
            s += f"({REG_NAME[ins.reg]})"
        if s == "CODEC":
            s += f"({COP_NAME[ins.cop]}, {ins.slot})"
        ds = []
        for dn in dst_names(ins.dst):
            if dn == "REG":
                dn += f"({REG_NAME[ins.reg]})"
            if dn == "CODEC":
                dn += f"({COP_NAME[ins.cop]}, {ins.slot}, chk={ins.chk})"
            ds.append(dn)
        return f"MOVE {s} -> {' + '.join(ds)}, n={ins.n}" + (", klast" if ins.klast else "")
    if o == "CBD":
        return f"CBD {ins.b}"
    if o == "BMS":
        return f"BMS dst={ins.d}, g={ins.b}, acc={ins.acc}"
    if o == "BMM":
        return f"BMM dst={ins.d}, f={ins.a}, g={ins.b}, acc={ins.acc}"
    if o in ("NTT", "INTT"):
        return f"{o} {ins.d}"
    if o in ("ADD", "SUB"):
        return f"{o} {ins.d}, {ins.a}, {ins.b}"
    if o == "BRERR":
        return f"BRERR {ins.target}"
    if o == "CALL":
        return f"CALL {ins.target}, cdst={'CCMP' if ins.cdst else 'HOST'}"
    return o


def with_target(ins, addr):
    return replace(ins, target=addr)
