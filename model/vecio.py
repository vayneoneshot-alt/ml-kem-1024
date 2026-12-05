"""Dinh dang file vector (D21, D36): vectors/<bo>/cases.vec.

Dang van ban, doc duoc bang $fgets/$sscanf + $fscanf("%h") trong SystemVerilog:

    # dong chu thich (bat dau bang #)
    @ <f0> <f1> <f2> <nin> <nout> <ten>
    <nin tu hex>  <nout tu hex>         (cach nhau boi khoang trang/xuong dong, 8 tu/dong)

Y nghia f0..f2 va do rong tu theo bo (ghi o dau moi file):
  core (smoke, basic, edge, fault, random, regression): f0 = op, f1 = status, f2 = 0;
       tu = nhip 32 bit (byte 4i+j o bit [8j+7:8j]); nout = 0 khi loi.
  block/keccak : f0 = kmode (0 G, 1 H, 2 SHAKE256, 3 SHAKE128), f1 = so byte vao, f2 = so byte ra;
       vao/ra la tu 32 bit little-endian, tu cuoi dem 0.
  block/sampler: f0 = 0 sample_ntt (vao: tu XOF 32 bit, f1 = so tu duoc dung) hoac
       1 cbd2 (vao: 32 tu PRF); ra: 64 tu he so 48 bit {c3,c2,c1,c0}.
  block/ntt_alu: f0 = aop (0 NTT, 1 INTT, 2 BMS, 3 BMM, 4 ADD, 5 SUB), f1 = acc;
       vao: cac da thuc toan hang noi tiep (64 tu 48 bit moi da thuc), ra: 64 tu 48 bit.
  block/codec  : f0 = cop, f1 = chk, f2 = err ky vong; giai ma: vao nhip 32 bit, ra 64 tu
       48 bit; ma hoa: nguoc lai.
"""
import os
from dataclasses import dataclass, field

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
VEC = os.path.join(ROOT, "vectors")


@dataclass
class Vec:
    f: tuple                     # (f0, f1, f2)
    name: str
    inw: list                    # tu vao (so nguyen)
    outw: list                   # tu ra
    note: str = ""
    hexw: tuple = field(default=(8, 8))     # so chu so hex khi ghi (vao, ra)


def bytes_to_words(b):
    """Nhip 32 bit little-endian; tu cuoi dem 0."""
    b = bytes(b) + bytes(-len(b) % 4)
    return [int.from_bytes(b[i:i + 4], "little") for i in range(0, len(b), 4)]


def words_to_bytes(ws, nbytes=None):
    b = b"".join(w.to_bytes(4, "little") for w in ws)
    return b if nbytes is None else b[:nbytes]


def poly_to_words(p):
    """256 he so -> 64 tu 48 bit {c3, c2, c1, c0}."""
    return [p[4 * w] | p[4 * w + 1] << 12 | p[4 * w + 2] << 24 | p[4 * w + 3] << 36 for w in range(64)]


def words_to_poly(ws):
    return [(ws[i // 4] >> (12 * (i % 4))) & 0xFFF for i in range(256)]


def suite_path(suite):
    return os.path.join(VEC, *suite.split("/"), "cases.vec")


def write_suite(suite, header, vecs):
    path = suite_path(suite)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    names = set()
    with open(path, "w", newline="\n") as f:
        f.write(f"# bo {suite} -- sinh boi scripts/gen_vectors.py, KHONG SUA TAY\n")
        for line in header.strip().splitlines():
            f.write(f"# {line}\n")
        f.write(f"# so bai: {len(vecs)}\n")
        for v in vecs:
            assert " " not in v.name and v.name not in names, v.name
            names.add(v.name)
            if v.note:
                f.write(f"# {v.note}\n")
            f.write(f"@ {v.f[0]} {v.f[1]} {v.f[2]} {len(v.inw)} {len(v.outw)} {v.name}\n")
            for ws, hw in ((v.inw, v.hexw[0]), (v.outw, v.hexw[1])):
                for i in range(0, len(ws), 8):
                    f.write(" ".join(f"{x:0{hw}x}" for x in ws[i:i + 8]) + "\n")
    return path


def read_suite(suite):
    path = suite_path(suite)
    out = []
    with open(path) as f:
        toks, cur, need = [], None, 0
        for line in f:
            if line.startswith("#") or not line.strip():
                continue
            if line.startswith("@"):
                assert cur is None or need == 0
                p = line.split()
                f0, f1, f2, nin, nout = map(int, p[1:6])
                cur = Vec((f0, f1, f2), p[6], [], [])
                cur._n = (nin, nout)
                need = nin + nout
                out.append(cur)
                if need == 0:
                    cur = None
                continue
            for t in line.split():
                v = int(t, 16)
                if len(cur.inw) < cur._n[0]:
                    cur.inw.append(v)
                else:
                    cur.outw.append(v)
                need -= 1
            if need == 0:
                cur = None
    assert need == 0, f"{path}: thieu tu o bai cuoi"
    return out
