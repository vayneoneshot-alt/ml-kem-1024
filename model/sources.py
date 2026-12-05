"""Doc file vector goc trong vectors/upstream/ thanh cac bai cap core (D36).

Moi bai: Case(name, op, inp, status, out). "out"/"status" lay tu nguon neu nguon co;
gen_vectors.py doi chieu moi bai voi kyber-py (golden.py) truoc khi ghi.
Bai khong ap dung duoc (sai do dai) tra ve trong danh sach skipped kem ly do.
"""
import gzip
import json
import os
from dataclasses import dataclass

import golden

HERE = os.path.dirname(os.path.abspath(__file__))
UP = os.path.join(os.path.dirname(HERE), "vectors", "upstream")

LEN = {"ek": 1568, "dk": 3168, "c": 1568, "seed": 64, "m": 32}
ZERO32 = bytes(32)
ZEROC = bytes(1568)


@dataclass
class Case:
    name: str
    op: int
    inp: bytes
    status: int = 0
    out: bytes = None          # None: chua co dap an tu nguon, lay tu kyber-py
    note: str = ""


def _json(rel):
    with open(os.path.join(UP, rel), encoding="utf-8") as f:
        return json.load(f)


def _kv(rel):
    """File CCTV dang 'ten = hex'."""
    d = {}
    with open(os.path.join(UP, rel), encoding="utf-8") as f:
        for line in f:
            if "=" in line:
                k, v = line.split("=", 1)
                d[k.strip()] = bytes.fromhex(v.strip())
    return d


def _acvp_groups(rel):
    for g in _json(rel)["testGroups"]:
        if g.get("parameterSet") == "ML-KEM-1024":
            yield g


H = bytes.fromhex


# ----------------------------------------------------------------- KAT 4000 bai
def kat1000():
    """Ban ghi 'T op nin ncons nout status ten' + nin byte hex + nout byte hex; ket bang 'Q'."""
    with gzip.open(os.path.join(UP, "kat1000/core_kat1000_vectors.txt.gz"), "rt") as f:
        tok = iter(f.read().split())
    while True:
        tag = next(tok)
        if tag == "Q":
            return
        assert tag == "T", tag
        op, nin, ncons, nout, st = (int(next(tok)) for _ in range(5))
        name = "-".join(next(tok).split("/"))
        assert op <= 2 and nin == ncons and st == 0 and nout > 0, name
        inp = bytes.fromhex("".join(next(tok) for _ in range(nin)))
        out = bytes.fromhex("".join(next(tok) for _ in range(nout)))
        assert (len(inp), len(out)) == (nin, nout), name
        yield Case(name, op, inp, st, out, "c bi sua (tu choi ngam)" if name.endswith("-ct_n") else "")


# ----------------------------------------------------------------- ACVP
def acvp_keygen():
    for g in _acvp_groups("acvp/ML-KEM-keyGen-FIPS203/internalProjection.json"):
        for t in g["tests"]:
            yield Case(f"acvp-kg-{t['tcId']}", 0, H(t["d"]) + H(t["z"]), 0, H(t["ek"]) + H(t["dk"]))


def acvp_encapdecap(function):
    for g in _acvp_groups("acvp/ML-KEM-encapDecap-FIPS203/internalProjection.json"):
        if g["function"] != function:
            continue
        for t in g["tests"]:
            tc = t["tcId"]
            if function == "encapsulation":
                yield Case(f"acvp-enc-{tc}", 1, H(t["ek"]) + H(t["m"]), 0, H(t["c"]) + H(t["k"]))
            elif function == "decapsulation":
                yield Case(f"acvp-dec-{tc}", 2, H(t["dk"]) + H(t["c"]), 0, H(t["k"]), t["reason"])
            elif function == "decapsulationKeyCheck":
                # Core khong co lenh kiem khoa rieng: chay Decaps voi c = 0.
                st = 0 if t["testPassed"] else 2
                yield Case(f"acvp-dkchk-{tc}", 2, H(t["dk"]) + ZEROC, st, None if st == 0 else b"",
                           t["reason"] + "; Decaps voi c = 0")
            elif function == "encapsulationKeyCheck":
                st = 0 if t["testPassed"] else 1
                yield Case(f"acvp-ekchk-{tc}", 1, H(t["ek"]) + ZERO32, st, None if st == 0 else b"",
                           t["reason"] + "; Encaps voi m = 0")


# ----------------------------------------------------------------- CCTV
def cctv_strcmp():
    d = _kv("cctv/strcmp/ML-KEM-1024.txt")
    yield Case("cctv-strcmp", 2, d["dk"] + d["c"], 0, d["K"], "strcmp: tu choi ngam")


def cctv_unluckysample():
    # Phan KeyGen theo ban nhap FIPS 203 (MANIFEST han che 1): chi dung Encaps/Decaps.
    d = _kv("cctv/unluckysample/ML-KEM-1024.txt")
    yield Case("cctv-unlucky-enc", 1, d["ek"] + d["m"], 0, d["c"] + d["K"], "XOF tu choi nhieu")
    yield Case("cctv-unlucky-dec", 2, d["dk"] + d["c"], 0, d["K"], "XOF tu choi nhieu")


def cctv_modulus(step=1):
    with gzip.open(os.path.join(UP, "cctv/modulus/ML-KEM-1024.txt.gz"), "rt") as f:
        eks = [H(x.strip()) for x in f if x.strip()]
    for i, ek in enumerate(eks):
        if i % step == 0:
            yield Case(f"cctv-modulus-{i}", 1, ek + ZERO32, 1, b"", "ek sai modulus; m = 0")


# ----------------------------------------------------------------- Wycheproof
def _wy(rel):
    for g in _json(rel)["testGroups"]:
        assert g["parameterSet"] == "ML-KEM-1024"
        for t in g["tests"]:
            yield g["source"]["name"], t


def _bad_len(t, keys):
    for k in keys:
        if k in t and len(t[k]) // 2 != LEN[k]:
            return f"{k} dai {len(t[k]) // 2} B (can {LEN[k]})"
    return None


def wycheproof(skipped):
    """skipped: list duoc them (ten, ly do)."""
    def tag(f, t):                                  # ten duy nhat: file + tcId
        return f"wy-{f}-{t['tcId']}"
    # mlkem_1024_test: seed (d||z) -> KeyGen; roi Decaps(dk, c) -> K
    for src, t in _wy("wycheproof/mlkem_1024_test.json"):
        name = tag("dec", t)
        why = _bad_len(t, ("seed", "c"))
        if why:
            skipped.append((name, why + "; giao thuc luong luon doc du nhip (spec tong 10.3)"))
            continue
        assert t["result"] == "valid"
        seed, note = H(t["seed"]), t.get("comment", "") or ",".join(t["flags"])
        st, ekdk = golden.expected(0, seed)
        assert st == 0 and ekdk[:1568] == H(t["ek"]), f"{name}: kyber-py ra ek khac Wycheproof"
        yield Case(name + "-kg", 0, seed, 0, ekdk, "KeyGen tu seed; ek khop Wycheproof, dk tu kyber-py")
        yield Case(name + "-dec", 2, ekdk[1568:] + H(t["c"]), 0, H(t["K"]), note + "; dk = KeyGen(seed)")
    for src, t in _wy("wycheproof/mlkem_1024_keygen_seed_test.json"):
        yield Case(tag("kg", t), 0, H(t["seed"]), 0, H(t["ek"]) + H(t["dk"]), t.get("comment", ""))
    for src, t in _wy("wycheproof/mlkem_1024_encaps_test.json"):
        name = tag("enc", t)
        why = _bad_len(t, ("ek", "m"))
        if why:
            skipped.append((name, why + "; giao thuc luong luon doc du nhip (spec tong 10.3)"))
            continue
        note = t.get("comment", "") or ",".join(t["flags"])
        if t["result"] == "valid":
            yield Case(name, 1, H(t["ek"]) + H(t["m"]), 0, H(t["c"]) + H(t["K"]), note)
        else:
            yield Case(name, 1, H(t["ek"]) + H(t["m"]), 1, b"", note)
    for src, t in _wy("wycheproof/mlkem_1024_semi_expanded_decaps_test.json"):
        name = tag("sxdec", t)
        why = _bad_len(t, ("dk", "c"))
        if why:
            skipped.append((name, why + "; giao thuc luong luon doc du nhip (spec tong 10.3)"))
            continue
        note = t.get("comment", "")
        if t["result"] == "valid":
            yield Case(name, 2, H(t["dk"]) + H(t["c"]), 0, H(t["K"]), note)
        else:
            yield Case(name, 2, H(t["dk"]) + H(t["c"]), 2, b"", note)
