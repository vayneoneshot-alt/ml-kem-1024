"""Sinh cac bo vector theo D36 (spec tong muc 10.3) tu vectors/upstream/ va kyber-py.

    python scripts/gen_vectors.py            # sinh moi bo, cap nhat bang trong vectors/MANIFEST.md
    python scripts/gen_vectors.py --check    # sinh lai trong bo nho, so SHA-256 voi MANIFEST

Moi bai cap core duoc doi chieu voi kyber-py (golden.py): neu nguon co dap an ma kyber-py
cho khac -> dung lai bao loi. Bai cap khoi lay dap an tu kyber-py / hashlib (doc lap voi
mo hinh), roi kiem them voi ham tuong ung trong model/. Ngau nhien dung seed co dinh.
Chay mo hinh tren cac bo: python model/check_model.py.
"""
import hashlib
import io
import json
import os
import random
import re
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "model"))

import golden  # noqa: E402  (them kyber-py vao sys.path)
import sources  # noqa: E402
import vecio  # noqa: E402
from vecio import Vec, bytes_to_words, poly_to_words, write_suite, suite_path  # noqa: E402
from arith import Q  # noqa: E402
import alu  # noqa: E402
import codec as mcodec  # noqa: E402
import sampler as msampler  # noqa: E402
from mem import PolyMem  # noqa: E402
from kyber_py.polynomials.polynomials import PolynomialRing  # noqa: E402

R = PolynomialRing()
SEED = 20261204
CORE_SUITES = ("smoke", "basic", "edge", "fault", "random", "kat1000", "regression")
BLOCK_SUITES = ("block/keccak", "block/sampler", "block/ntt_alu", "block/codec")
N_RANDOM = 100                       # moi op (spec tong 10.3: 100-1000 bai)
UP = os.path.join(ROOT, "vectors", "upstream")
MANIFEST = os.path.join(ROOT, "vectors", "MANIFEST.md")

CORE_HDR = """dinh dang: model/vecio.py. f0 = op (0 KeyGen, 1 Encaps, 2 Decaps, 3..7 khong hop le),
f1 = status ky vong, f2 = 0; vao: nhip 32 bit cua luong vao, ra: nhip 32 bit cua luong ra"""


class GenError(Exception):
    pass


# ===================================================================== core
def core_vec(c, check=True):
    """Case -> Vec; doi chieu kyber-py."""
    st, out = golden.expected(c.op, c.inp)
    if c.out is not None and (c.status, c.out) != (st, out):
        raise GenError(f"{c.name}: dap an nguon khac kyber-py (nguon status {c.status}, kyber-py {st})")
    if c.status != st:
        raise GenError(f"{c.name}: status nguon {c.status}, kyber-py {st}")
    return Vec((c.op, st, 0), c.name, bytes_to_words(c.inp), bytes_to_words(out), c.note)


def suite_basic():
    cs = (list(sources.acvp_keygen()) + list(sources.acvp_encapdecap("encapsulation"))
          + list(sources.acvp_encapdecap("decapsulation")))
    assert len(cs) == 60
    return [core_vec(c) for c in cs], []


def suite_kat1000():
    cs = list(sources.kat1000())
    assert len(cs) == 4000
    return [core_vec(c) for c in cs], []


def suite_edge():
    skipped = []
    cs = list(sources.wycheproof(skipped))
    cs += list(sources.acvp_encapdecap("decapsulationKeyCheck"))
    cs += list(sources.acvp_encapdecap("encapsulationKeyCheck"))
    cs += list(sources.cctv_strcmp()) + list(sources.cctv_unluckysample()) + list(sources.cctv_modulus())
    return [core_vec(c) for c in cs], skipped


def set_coef12(buf, idx, val):
    """Dat he so 12 bit thu idx trong chuoi ByteEncode_12."""
    j, odd = divmod(idx, 2)
    b = 3 * j
    if not odd:
        buf[b] = val & 0xFF
        buf[b + 1] = (buf[b + 1] & 0xF0) | (val >> 8)
    else:
        buf[b + 1] = (buf[b + 1] & 0x0F) | ((val & 0xF) << 4)
        buf[b + 2] = val >> 4


def suite_fault():
    rng = random.Random(SEED + 1)
    enc = list(sources.acvp_encapdecap("encapsulation"))
    H = hashlib.sha3_256
    cs = []
    # --- c bi sua (Decaps, status 0, ra K_bar = J(z || c'))
    for k, t in enumerate(enc[:2]):
        dk = bytes.fromhex(_acvp_field(t, "dk"))
        c = t.out[:1568]
        for pos in (0, 351, 352, 703, 1055, 1407, 1408, 1500, 1567):
            bad = bytearray(c)
            bad[pos] ^= 1 << rng.randrange(8)
            part = "c1" if pos < 1408 else "c2"
            cs.append(sources.Case(f"fault-c-k{k}-b{pos}", 2, dk + bytes(bad), 0, None,
                                   f"c sua 1 bit o byte {pos} ({part}); tu choi ngam"))
        cs.append(sources.Case(f"fault-c-k{k}-zero", 2, dk + bytes(1568), 0, None, "c toan 0"))
        cs.append(sources.Case(f"fault-c-k{k}-ff", 2, dk + b"\xff" * 1568, 0, None, "c toan 0xFF"))
    # --- ek co he so >= q (Encaps, status 1); bien q-1 hop le
    t = enc[2]
    ek0, m = t.inp[:1568], t.inp[1568:]
    for idx, val in ((0, Q), (1, 4095), (255, Q), (256, 4095), (511, Q + 1), (768, 4095), (1022, Q), (1023, Q)):
        ek = bytearray(ek0)
        set_coef12(ek, idx, val)
        cs.append(sources.Case(f"fault-ek-i{idx}-v{val}", 1, bytes(ek) + m, 1, b"",
                               f"ek: he so {idx} = {val} >= q"))
    for idx in (0, 1023):
        ek = bytearray(ek0)
        set_coef12(ek, idx, Q - 1)
        cs.append(sources.Case(f"fault-ek-i{idx}-qm1", 1, bytes(ek) + m, 0, None,
                               f"ek: he so {idx} = q-1 (bien, hop le)"))
    # --- dk sai hash (Decaps, status 2)
    t = enc[3]
    dk0, c0 = bytes.fromhex(_acvp_field(t, "dk")), t.out[:1568]
    for pos, what in ((3104, "h byte dau"), (3135, "h byte cuoi"), (1536, "ek trong dk, byte dau"),
                      (3071, "ek trong dk, byte cuoi cua t"), (3103, "rho trong dk, byte cuoi")):
        dk = bytearray(dk0)
        dk[pos] ^= 0x01
        cs.append(sources.Case(f"fault-dkhash-b{pos}", 2, bytes(dk) + c0, 2, b"", f"dk sai hash: {what}"))
    dk = bytearray(dk0)
    dk[3136] ^= 0x80
    cs.append(sources.Case("fault-dk-z", 2, bytes(dk) + c0, 0, None, "z bi sua: van hop le, c dung -> K"))
    # --- dk co he so >= q (Decaps khong kiem modulus, FIPS 203 muc 7.3): status 0, dap an kyber-py
    for idx, val in ((0, 4095), (1023, Q)):
        dk = bytearray(dk0)
        set_coef12(dk, idx, val)                       # s^ trong dk_PKE
        cs.append(sources.Case(f"fault-dks-i{idx}-v{val}", 2, bytes(dk) + c0, 0, None,
                               f"dk_PKE: he so {idx} = {val} >= q (ByteDecode_12 lay mod q)"))
    for idx, val in ((0, 4095), (1023, Q)):
        dk = bytearray(dk0)
        ekp = bytearray(dk[1536:3104])
        set_coef12(ekp, idx, val)
        dk[1536:3104] = ekp
        dk[3104:3136] = H(bytes(ekp)).digest()         # h tinh lai: hash check dat
        cs.append(sources.Case(f"fault-dkek-i{idx}-v{val}", 2, bytes(dk) + c0, 0, None,
                               f"ek trong dk: he so {idx} = {val} >= q, h tinh lai"))
    # --- op khong hop le
    for op in range(3, 8):
        cs.append(sources.Case(f"fault-op{op}", op, b"", 3, b"", "op khong hop le: khong doc/ghi luong"))
    return [core_vec(c) for c in cs], []


def _acvp_field(case, key):
    # dk cua bai Encaps ACVP (nguon co dk di kem ek)
    for g in sources._acvp_groups("acvp/ML-KEM-encapDecap-FIPS203/internalProjection.json"):
        for t in g["tests"]:
            if f"acvp-enc-{t['tcId']}" == case.name:
                return t[key]
    raise KeyError(case.name)


def suite_random():
    rng = random.Random(SEED)
    rb = lambda n: bytes(rng.getrandbits(8) for _ in range(n))   # noqa: E731
    kg, en, de = [], [], []
    for i in range(N_RANDOM):
        dz = rb(64)
        kg.append(sources.Case(f"rnd-kg-{i}", 0, dz, 0, None))
        _, ekdk = golden.expected(0, dz)
        ek, dk = ekdk[:1568], ekdk[1568:]
        m = rb(32)
        en.append(sources.Case(f"rnd-enc-{i}", 1, ek + m, 0, None))
        _, ck = golden.expected(1, ek + m)
        c = ck[:1568] if i % 2 == 0 else rb(1568)
        de.append(sources.Case(f"rnd-dec-{i}", 2, dk + c, 0, None,
                               "c hop le" if i % 2 == 0 else "c ngau nhien (tu choi ngam)"))
    return [core_vec(c) for c in kg + en + de], []


def suite_regression():
    src = os.path.join(ROOT, "vectors", "regression", "cases.json")
    with open(src, encoding="utf-8") as f:
        items = json.load(f)["cases"]
    cs = [sources.Case(it["name"], it["op"], bytes.fromhex(it["inp"]), it.get("status", 0), None,
                       it["note"]) for it in items]
    vs = []
    for c in cs:
        v = core_vec(c)
        if v.f[1] != c.status:
            raise GenError(f"regression {c.name}: status ghi {c.status}, kyber-py {v.f[1]}")
        vs.append(v)
    return vs, []


def suite_smoke(basic, fault):
    """Bai dau tien cua moi loai: KeyGen, Encaps, Decaps dung (ACVP), Decaps c bi sua (fault)."""
    first = lambda vs, pre, note="": next(v for v in vs if v.name.startswith(pre) and note in v.note)  # noqa: E731
    return [first(basic, "acvp-kg-"), first(basic, "acvp-enc-"), first(basic, "acvp-dec-", "valid"),
            first(fault, "fault-c-")], []


# ===================================================================== block/keccak
def suite_keccak():
    zips = {"sha-3bytetestvectors.zip": None, "shakebytetestvectors.zip": None}
    files = []
    for zn in zips:
        with zipfile.ZipFile(os.path.join(UP, "nist-cavp", zn)) as z:
            for name in sorted(z.namelist()):
                if name.endswith(".rsp") and "Monte" not in name:
                    files.append((os.path.basename(name), z.read(name).decode()))
    modes = {"SHA3_512": (0, "sha3_512"), "SHA3_256": (1, "sha3_256"),
             "SHAKE256": (2, "shake_256"), "SHAKE128": (3, "shake_128")}
    vs, skipped, n = [], [], 0
    for fname, txt in files:
        key = next((k for k in modes if fname.startswith(k)), None)
        if key is None:
            skipped.append((fname, "ham khong dung trong ML-KEM (SHA3-224/384)"))
            continue
        kmode, hname = modes[key]
        hdr_out = re.search(r"\[Outputlen = (\d+)\]", txt)
        for rec in re.split(r"\n\s*\n", txt):
            kv = dict(re.findall(r"^(\w+) = (\w*)\s*$", rec, re.M))
            if "Msg" not in kv:
                continue
            nbits = int(kv["Len"]) if "Len" in kv else len(kv["Msg"]) * 4
            if nbits % 8:
                skipped.append((fname, f"Len {nbits} bit khong chia het 8"))
                continue
            msg = bytes.fromhex(kv["Msg"])[:nbits // 8]
            exp = bytes.fromhex(kv.get("MD") or kv["Output"])
            if kmode >= 2:
                obits = int(kv.get("Outputlen") or hdr_out.group(1))
                exp = exp[:obits // 8]
                got = getattr(hashlib, hname)(msg).digest(len(exp))
            else:
                got = getattr(hashlib, hname)(msg).digest()
            if got != exp:
                raise GenError(f"{fname}: hashlib khac CAVP")
            vs.append(Vec((kmode, len(msg), len(exp)), f"cavp-{fname[:-4]}-{n}", bytes_to_words(msg),
                          bytes_to_words(exp)))
            n += 1
    # dang dung trong core: G(d||4), H(ek), J(z||c), PRF(s||N), XOF(rho||j||i)
    rng = random.Random(SEED + 2)
    for kmode, hname, ln, olen in ((0, "sha3_512", 33, 64), (0, "sha3_512", 64, 64), (1, "sha3_256", 1568, 32),
                                   (2, "shake_256", 1600, 32), (2, "shake_256", 33, 128),
                                   (3, "shake_128", 34, 840), (3, "shake_128", 168, 336),
                                   (3, "shake_128", 167, 8), (1, "sha3_256", 136, 32), (1, "sha3_256", 135, 32)):
        msg = bytes(rng.getrandbits(8) for _ in range(ln))
        h = getattr(hashlib, hname)(msg)
        exp = h.digest(olen) if kmode >= 2 else h.digest()
        vs.append(Vec((kmode, ln, len(exp)), f"core-k{kmode}-{ln}-{olen}", bytes_to_words(msg), bytes_to_words(exp),
                      "dang dung trong core / bien block"))
    return vs, skipped


HDR_KECCAK = """f0 = kmode (0 SHA3-512 = G, 1 SHA3-256 = H, 2 SHAKE256 = J/PRF, 3 SHAKE128 = XOF),
f1 = so byte vao, f2 = so byte ra; vao/ra: tu 32 bit little-endian, tu cuoi dem 0.
Nguon: NIST CAVP SHA3/SHAKE byte (bo Monte Carlo) + vai bai theo cach core dung"""


# ===================================================================== block/sampler
def _cctv_intermediate():
    d = {}
    with open(os.path.join(UP, "cctv", "intermediate", "ML-KEM-1024.txt"), encoding="utf-8") as f:
        for line in f:
            parts = [x.strip() for x in line.split(" = ")]
            if len(parts) < 2 or parts[0] in d:          # giu lan xuat hien dau (vd. r)
                continue
            lst = next((x for x in parts[1:] if x.startswith("{")), None)
            d[parts[0]] = [int(x) for x in lst.strip("{}").split(",")] if lst else bytes.fromhex(parts[-1])
    return d


def suite_sampler():
    vs = []
    cc = _cctv_intermediate()
    rhos = [("cctv", cc["ρ"])]
    for c in list(sources.acvp_keygen())[:4]:
        rhos.append((c.name, c.out[1536:1568]))
    wy = [c for c in sources.wycheproof([]) if c.op == 1 and "rejection" in c.note][:4]
    rhos += [(c.name, c.inp[1536:1568]) for c in wy]
    for tag, rho in rhos:
        for (i, j) in ((0, 0), (0, 1), (3, 2), (3, 3)):
            seed = rho + bytes([j, i])
            stream = hashlib.shake_128(seed).digest(1344)
            pos = [0]

            def nxt():
                w = stream[pos[0]:pos[0] + 4]
                pos[0] += 4
                return w
            got = msampler.sample_ntt_stream(nxt)
            used = pos[0] // 4
            ref = R.ntt_sample(stream).coeffs
            flat = [x for w in got for x in w]
            if flat != ref:
                raise GenError(f"sample_ntt {tag} khac kyber-py")
            if tag == "cctv" and (i, j) == (0, 0) and ref != cc["A[0, 0]"]:
                raise GenError("sample_ntt khac CCTV A[0,0]")
            vs.append(Vec((0, used, 0), f"ntt-{tag}-{i}{j}", bytes_to_words(stream[:4 * (used + 8)]),
                          poly_to_words(ref), f"SampleNTT(rho || {j} || {i}), dung {used} tu", (8, 12)))
    sigmas = [("cctv", cc["σ"])] + [(f"acvp{k}", hashlib.sha3_512(c.inp[:32] + b"\x04").digest()[32:])
                                    for k, c in enumerate(list(sources.acvp_keygen())[:3])]
    for tag, sigma in sigmas:
        for N in range(9):
            prf = hashlib.shake_256(sigma + bytes([N])).digest(128)
            ref = R.cbd(prf, 2).coeffs
            got = [x for w in msampler.cbd2_from_words([prf[i:i + 4] for i in range(0, 128, 4)]) for x in w]
            if got != ref:
                raise GenError(f"cbd2 {tag} khac kyber-py")
            if tag == "cctv" and N == 0 and ref != cc["s[0]"]:
                raise GenError("cbd2 khac CCTV s[0]")
            vs.append(Vec((1, 32, 0), f"cbd-{tag}-{N}", bytes_to_words(prf), poly_to_words(ref),
                          f"CBD2(PRF(sigma, {N}))", (8, 12)))
    for tag, b in (("zero", bytes(128)), ("ff", b"\xff" * 128), ("aa", b"\xaa" * 128), ("33", b"\x33" * 128)):
        ref = R.cbd(b, 2).coeffs
        vs.append(Vec((1, 32, 0), f"cbd-{tag}", bytes_to_words(b), poly_to_words(ref), "bien", (8, 12)))
    return vs, []


HDR_SAMPLER = """f0 = 0 sample_ntt: vao la tu XOF 32 bit (co du 8 tu), f1 = so tu sampler phai doc;
f0 = 1 cbd2: vao 32 tu PRF. Ra: 64 tu he so 48 bit {c3,c2,c1,c0}. Dap an: kyber-py"""


# ===================================================================== block/ntt_alu
def suite_ntt_alu():
    rng = random.Random(SEED + 3)
    cc = _cctv_intermediate()
    polys = [("zero", [0] * 256), ("qm1", [Q - 1] * 256), ("one", [1] + [0] * 255),
             ("alt", [0 if i % 2 else Q - 1 for i in range(256)]), ("cctv-s0", cc["s[0]"])]
    polys += [(f"r{i}", [rng.randrange(Q) for _ in range(256)]) for i in range(8)]
    vs = []

    def kntt(p):
        return R(list(p)).to_ntt().coeffs

    def kintt(p):
        return R(list(p), is_ntt=True).from_ntt().coeffs

    def kmul(f, g):
        return R(list(f), is_ntt=True)._ntt_coefficient_multiplication(list(f), list(g))

    def mfun(fn, *ps):
        m = PolyMem()
        for s, p in zip((0, 1, 2), ps):
            m.m[s] = list(p)
        fn(m)
        return m.m

    P = poly_to_words
    for tag, p in polys:
        ref = kntt(p)
        if mfun(lambda m: alu.alu_ntt(m, 0), p)[0] != ref:
            raise GenError(f"NTT {tag}: mo hinh khac kyber-py")
        if tag == "cctv-s0" and ref != cc["NTT(s[0])"]:
            raise GenError("NTT khac CCTV NTT(s[0])")
        vs.append(Vec((0, 0, 0), f"ntt-{tag}", P(p), P(ref), "", (12, 12)))
        ref = kintt(p)
        if mfun(lambda m: alu.alu_intt(m, 0), p)[0] != ref:
            raise GenError(f"INTT {tag}: mo hinh khac kyber-py")
        vs.append(Vec((1, 0, 0), f"intt-{tag}", P(p), P(ref), "", (12, 12)))
    pairs = [(polys[i][1], polys[(i * 3 + 1) % len(polys)][1], polys[(i * 5 + 2) % len(polys)][1], i)
             for i in range(len(polys))]
    for f, g, d, i in pairs:
        for acc in (0, 1):
            ref = kmul(f, g)
            if acc:
                ref = [(x + y) % Q for x, y in zip(ref, d)]
            for aop, nm in ((2, "bms"), (3, "bmm")):
                # mo hinh: dst = slot 2 (d), f = slot 0, g = slot 1
                if aop == 3:
                    got = mfun(lambda m: alu.alu_bmm(m, 2, 0, 1, acc), f, g, d)[2]
                else:
                    got = mfun(lambda m: alu.alu_bms(m, 2, [f[4 * w:4 * w + 4] for w in range(64)], 1, acc),
                               f, g, d)[2]
                if got != ref:
                    raise GenError(f"{nm} {i}: mo hinh khac kyber-py")
                ins = P(f) + P(g) + (P(d) if acc else [])
                vs.append(Vec((aop, acc, 0), f"{nm}-{i}-acc{acc}", ins, P(ref),
                              "vao: F (luong voi BMS), g" + (", dst cu" if acc else ""), (12, 12)))
        for aop, nm, op in ((4, "add", lambda x, y: (x + y) % Q), (5, "sub", lambda x, y: (x - y) % Q)):
            ref = [op(x, y) for x, y in zip(f, g)]
            vs.append(Vec((aop, 0, 0), f"{nm}-{i}", P(f) + P(g), P(ref), "vao: a, b", (12, 12)))
    return vs, []


HDR_NTT_ALU = """f0 = aop (0 NTT, 1 INTT, 2 BMS, 3 BMM, 4 ADD, 5 SUB), f1 = acc; tu 48 bit {c3,c2,c1,c0}.
vao: NTT/INTT 1 da thuc; BMS/BMM: F, g (va dst cu neu acc); ADD/SUB: a, b. Dap an: kyber-py"""


# ===================================================================== block/codec
def suite_codec():
    rng = random.Random(SEED + 4)
    cc = _cctv_intermediate()
    vs = []
    P = poly_to_words
    for cop_name, d in (("DEC12", 12), ("DD11", 11), ("DD5", 5), ("DD1", 1)):
        cop = mcodec.COP[cop_name]
        raws = []
        if d == 12:
            allv = list(range(4096))
            raws += [(f"all{k}", allv[256 * k:256 * k + 256]) for k in range(16)]   # vet can 4096
        else:
            allv = list(range(1 << d)) * (256 // (1 << d) if d < 8 else 1)
            if d == 11:
                raws += [(f"all{k}", list(range(256 * k, 256 * k + 256))) for k in range(8)]  # vet can 2^11
            else:
                raws.append(("all", allv[:256]))
        raws += [(f"r{k}", [rng.randrange(1 << d) for _ in range(256)]) for k in range(3)]
        for tag, raw in raws:
            b = 0
            for i, x in enumerate(raw):
                b |= x << (d * i)
            data = b.to_bytes(32 * d, "little")
            for chk in ((0, 1) if d == 12 else (0,)):
                err = int(chk and any(x >= Q for x in raw))
                if d == 12:
                    ref = R.decode(data, 12).coeffs
                else:
                    ref = R.decode(data, d).decompress(d).coeffs
                m = PolyMem()
                e = mcodec.codec_decode(m, cop, 0, [data[i:i + 4] for i in range(0, len(data), 4)], chk)
                if m.m[0] != ref or int(e) != err:
                    raise GenError(f"{cop_name} {tag}: mo hinh khac kyber-py")
                vs.append(Vec((cop, chk, err), f"{cop_name.lower()}-{tag}-chk{chk}", bytes_to_words(data), P(ref),
                              "", (8, 12)))
    for cop_name, d in (("ENC12", 12), ("CE11", 11), ("CE5", 5), ("CE1", 1)):
        cop = mcodec.COP[cop_name]
        polys = [(f"all{k}", [min(256 * k + i, Q - 1) for i in range(256)]) for k in range(14)]   # vet can x < q
        polys += [(f"r{k}", [rng.randrange(Q) for _ in range(256)]) for k in range(3)]
        polys += [("bien", [(0, 1, 832, 833, 1664, 1665, 2496, 2497, Q - 1)[i % 9] for i in range(256)])]
        if d == 11:
            polys.append(("cctv-u0", cc["u[0]"]))
        if d == 5:
            polys.append(("cctv-v", cc["v"]))
        for tag, p in polys:
            k = R(list(p))
            ref = k.encode(12) if d == 12 else R(list(p)).compress(d).encode(d)
            if tag == "cctv-u0" and R.decode(ref, 11).coeffs != cc["compress(u[0])"]:
                raise GenError("CE11 khac CCTV compress(u[0])")
            if tag == "cctv-v" and R.decode(ref, 5).coeffs != cc["compress(v)"]:
                raise GenError("CE5 khac CCTV compress(v)")
            m = PolyMem()
            m.m[0] = list(p)
            if b"".join(mcodec.codec_encode(m, cop, 0)) != ref:
                raise GenError(f"{cop_name} {tag}: mo hinh khac kyber-py")
            vs.append(Vec((cop, 0, 0), f"{cop_name.lower()}-{tag}", P(p), bytes_to_words(ref), "", (12, 8)))
    return vs, []


HDR_CODEC = """f0 = cop (0 DEC12, 1 DD11, 2 DD5, 3 DD1, 8 ENC12, 9 CE11, 10 CE5, 11 CE1), f1 = chk,
f2 = err ky vong (DEC12, chk = 1, co gia tri >= q). Giai ma: vao nhip 32 bit, ra 64 tu 48 bit;
ma hoa: vao 64 tu 48 bit, ra nhip 32 bit. Vet can: 4096 gia tri 12 bit, 2^11 gia tri DD11, moi x < q
cho Compress. Dap an: kyber-py; doi chieu CCTV compress(u[0]), compress(v)"""


# ===================================================================== chung
def generate():
    basic, _ = suite_basic()
    fault, _ = suite_fault()
    smoke, _ = suite_smoke(basic, fault)
    plan = [
        ("smoke", "4 bai: 1 KeyGen, 1 Encaps, 1 Decaps dung, 1 Decaps c bi sua", smoke, []),
        ("basic", "ACVP ML-KEM-1024: KeyGen 25, Encaps 25, Decaps 10", basic, []),
        ("edge", "Wycheproof (bo bai sai do dai), ACVP kiem ek/dk, CCTV", *suite_edge()),
        ("fault", "dau vao sai tu sinh (seed co dinh), dap an kyber-py", fault, []),
        ("random", f"{N_RANDOM} bai moi op, seed {SEED}, dap an kyber-py", *suite_random()),
        ("kat1000", "1000 KeyGen, 1000 Encaps, 2000 Decaps (nua so c bi sua)", *suite_kat1000()),
        ("regression", "moi loi tung gap mot bai (nguon: vectors/regression/cases.json)", *suite_regression()),
    ]
    out = [(s, d + "\n" + CORE_HDR, v, sk) for s, d, v, sk in plan]
    for s, hdr, fn in (("block/keccak", HDR_KECCAK, suite_keccak), ("block/sampler", HDR_SAMPLER, suite_sampler),
                       ("block/ntt_alu", HDR_NTT_ALU, suite_ntt_alu), ("block/codec", HDR_CODEC, suite_codec)):
        v, sk = fn()
        out.append((s, hdr, v, sk))
    return out


def sha256(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def manifest_table(rows):
    L = ["<!-- BANG BO VECTOR: sinh boi scripts/gen_vectors.py -->",
         "| Bo | File | So bai | Bo qua | SHA-256 |", "| :--- | :--- | ---: | ---: | :--- |"]
    for s, n, nsk, h in rows:
        L.append(f"| `{s}` | `{s}/cases.vec` | {n} | {nsk} | `{h}` |")
    L.append("<!-- HET BANG BO VECTOR -->")
    return "\n".join(L)


def main(argv):
    check = "--check" in argv
    gen = generate()
    rows = []
    tmpdir = None
    if check:
        import tempfile
        tmpdir = tempfile.mkdtemp()
        vecio.VEC = tmpdir
    for s, hdr, vs, sk in gen:
        path = write_suite(s, hdr, vs)
        skp = os.path.join(os.path.dirname(path), "skipped.txt")
        with open(skp, "w", newline="\n") as f:
            f.write(f"# bai bi bo qua cua bo {s} (sinh boi scripts/gen_vectors.py)\n")
            for name, why in sk:
                f.write(f"{name}\t{why}\n")
        rows.append((s, len(vs), len(sk), sha256(path)))
        print(f"{s:16s} {len(vs):5d} bai, bo qua {len(sk):3d}, {os.path.getsize(path) / 1e6:6.2f} MB")
    table = manifest_table(rows)
    with open(MANIFEST, encoding="utf-8") as f:
        man = f.read()
    m = re.search(r"<!-- BANG BO VECTOR.*?HET BANG BO VECTOR -->", man, re.S)
    if check:
        if not m or m.group(0) != table:
            print("KHAC MANIFEST: sinh lai cho ket qua khac bang da ghi")
            return 1
        print("Sinh lai khop SHA-256 trong MANIFEST")
        return 0
    man = man.replace(m.group(0), table) if m else man.rstrip() + "\n\n## Bo vector da sinh (P1.4)\n" + table + "\n"
    with open(MANIFEST, "w", encoding="utf-8", newline="\n") as f:
        f.write(man)
    print("cap nhat vectors/MANIFEST.md")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
