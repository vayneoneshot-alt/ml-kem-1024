"""poly_alu, muc chuc nang (spec NTT/ALU muc 1, 4).

Chay dung thu tu cap word cua lich, nhung "tuc thi" (khong co chu ky).
Mo hinh theo chu ky nam o alu_cycle.py va phai cho cung ket qua.
"""
from arith import ZETA, INV128, mmul, madd, msub
from mem import bank


def ct(a, b, z):
    t = mmul(z, b)
    return madd(a, t), msub(a, t)


def gs(a, b, z):
    return madd(a, b), mmul(z, msub(b, a))


def ntt_len2_word(c, w):
    z = ZETA[64 + w]
    t0, t1 = mmul(z, c[2]), mmul(z, c[3])
    return [madd(c[0], t0), madd(c[1], t1), msub(c[0], t0), msub(c[1], t1)]


def intt_len2_word(c, w):
    z = ZETA[127 - w]
    a0, b0 = gs(c[0], c[2], z)
    a1, b1 = gs(c[1], c[3], z)
    return [a0, a1, b0, b1]


def ntt_pairs(ln):
    """Cac cap (w, w+d, zeta) cua tang len >= 4 (NTT), theo thu tu phat."""
    d = ln // 4
    for b in range(128 // ln):
        z = ZETA[128 // ln + b]
        for w in range(b * 2 * d, b * 2 * d + d):
            yield w, w + d, z


def intt_pairs(ln):
    d = ln // 4
    for b in range(128 // ln):
        z = ZETA[256 // ln - 1 - b]
        for w in range(b * 2 * d, b * 2 * d + d):
            yield w, w + d, z


NTT_LENS = (128, 64, 32, 16, 8, 4)
INTT_LENS = (4, 8, 16, 32, 64, 128)


def alu_ntt(mem, s):
    for ln in NTT_LENS:
        for w, w2, z in ntt_pairs(ln):
            assert bank(s, w) != bank(s, w2)
            A, B = mem.rd(s, w), mem.rd(s, w2)
            r = [ct(a, x, z) for a, x in zip(A, B)]
            mem.wr(s, w, [x[0] for x in r])
            mem.wr(s, w2, [x[1] for x in r])
    for w0 in range(0, 64, 2):
        assert bank(s, w0) != bank(s, w0 + 1)
        for w in (w0, w0 + 1):
            mem.wr(s, w, ntt_len2_word(mem.rd(s, w), w))


def alu_intt(mem, s):
    for w0 in range(0, 64, 2):
        for w in (w0, w0 + 1):
            mem.wr(s, w, intt_len2_word(mem.rd(s, w), w))
    for ln in INTT_LENS:
        for w, w2, z in intt_pairs(ln):
            A, B = mem.rd(s, w), mem.rd(s, w2)
            r = [gs(a, x, z) for a, x in zip(A, B)]
            mem.wr(s, w, [x[0] for x in r])
            mem.wr(s, w2, [x[1] for x in r])
    for w in range(64):  # SCALE: GS voi a = 0, zeta = 128^-1
        mem.wr(s, w, [mmul(INV128, x) for x in mem.rd(s, w)])


def gamma(w, p):
    """gamma_{2w+p} = ZETA[64+w] (p=0) hoac q - ZETA[64+w] (p=1)."""
    return ZETA[64 + w] if p == 0 else msub(0, ZETA[64 + w])


def basemul_pair(a0, a1, b0, b1, gam):
    p0, p1 = mmul(a0, b0), mmul(a1, b1)
    p2 = mmul(madd(a0, a1), madd(b0, b1))      # Karatsuba
    p3 = mmul(p1, gam)
    return madd(p0, p3), msub(msub(p2, p0), p1)


def basemul_word(fw, gw, w):
    out = []
    for p in range(2):
        out += basemul_pair(fw[2 * p], fw[2 * p + 1], gw[2 * p], gw[2 * p + 1], gamma(w, p))
    return out


def alu_bm(mem, dst, f_words, g, acc):
    for w in range(64):
        h = basemul_word(f_words[w], mem.rd(g, w), w)
        if acc:
            h = [madd(x, y) for x, y in zip(mem.rd(dst, w), h)]
        mem.wr(dst, w, h)


def alu_bms(mem, dst, f_words, g, acc):
    """BMS: F tu luong sample_ntt (64 word)."""
    alu_bm(mem, dst, f_words, g, acc)


def alu_bmm(mem, dst, f, g, acc):
    alu_bm(mem, dst, [mem.rd(f, w) for w in range(64)], g, acc)


def alu_addsub(mem, d, a, b, sub):
    op = msub if sub else madd
    for w in range(64):
        mem.wr(d, w, [op(x, y) for x, y in zip(mem.rd(a, w), mem.rd(b, w))])
