"""sample_cbd2 va sample_ntt (spec Sampler), muc chuc nang."""
from arith import Q


def cbd2_from_words(words):
    """32 word (128 B) tu PRF -> 64 word he so (Alg. 8, eta = 2)."""
    assert len(words) == 32
    coef = []
    for wd in words:
        v = int.from_bytes(wd, "little")
        for t in range(8):
            nib = (v >> (4 * t)) & 0xF
            f = (nib & 1) + ((nib >> 1) & 1) - ((nib >> 2) & 1) - ((nib >> 3) & 1)
            coef.append(f % Q)
    return [coef[4 * w:4 * w + 4] for w in range(64)]


def sample_ntt_stream(next_word):
    """Alg. 7: doc word 32 bit tu XOF, tra 64 word he so. next_word() tra 4 byte."""
    buf, coef = bytearray(), []
    while len(coef) < 256:
        while len(buf) < 3:
            buf += next_word()
        c0, c1, c2 = buf[0], buf[1], buf[2]
        del buf[:3]
        d1 = c0 + 256 * (c1 & 0xF)
        d2 = (c1 >> 4) + 16 * c2
        if d1 < Q:
            coef.append(d1)
        if d2 < Q and len(coef) < 256:
            coef.append(d2)
    return [coef[4 * w:4 * w + 4] for w in range(64)]
