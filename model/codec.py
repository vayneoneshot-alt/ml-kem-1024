"""codec (spec Codec): ByteEncode/ByteDecode + Compress/Decompress, luong LSB-first."""
from arith import Q, DIV_M, DIV_S

# ma cop (spec Codec muc 1)
COP = {"DEC12": 0, "DD11": 1, "DD5": 2, "DD1": 3, "ENC12": 8, "CE11": 9, "CE5": 10, "CE1": 11}
COP_NAME = {v: k for k, v in COP.items()}
COP_D = {0: 12, 1: 11, 2: 5, 3: 1, 8: 12, 9: 11, 10: 5, 11: 1}
BEATS = {12: 96, 11: 88, 5: 40, 1: 8}


def cop_beats(cop):
    return BEATS[COP_D[cop]]


def is_encode(cop):
    return bool(cop & 8)


def compress(x, d):
    n = (x << d) + 1664
    return ((n * DIV_M) >> DIV_S) & ((1 << d) - 1)


def decompress(y, d):
    return (y * Q + (1 << (d - 1))) >> d


class BitBuf:
    def __init__(self):
        self.v, self.n = 0, 0

    def push(self, val, bits):
        self.v |= val << self.n
        self.n += bits

    def pop(self, bits):
        assert self.n >= bits
        r = self.v & ((1 << bits) - 1)
        self.v >>= bits
        self.n -= bits
        return r


def codec_decode(mem, cop, slot, beats, chk):
    """Tra ve True neu gap gia tri 12 bit >= q khi chk = 1."""
    assert not is_encode(cop)
    d, bb, err = COP_D[cop], BitBuf(), False
    assert len(beats) == BEATS[d]
    for b in beats:
        bb.push(int.from_bytes(b, "little"), 32)
    for w in range(64):
        out = []
        for _ in range(4):
            a = bb.pop(d)
            if d == 12:
                if chk and a >= Q:
                    err = True
                out.append(a - Q if a >= Q else a)
            else:
                out.append(decompress(a, d))
        mem.wr(slot, w, out)
    assert bb.n == 0
    return err


def codec_encode(mem, cop, slot):
    assert is_encode(cop)
    d, bb, beats = COP_D[cop], BitBuf(), []
    for w in range(64):
        for x in mem.rd(slot, w):
            bb.push(x if d == 12 else compress(x, d), d)
        while bb.n >= 32:
            beats.append(bb.pop(32).to_bytes(4, "little"))
    assert bb.n == 0 and len(beats) == BEATS[d]
    return beats
