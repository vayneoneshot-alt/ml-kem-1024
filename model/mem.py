"""poly_mem: 16 slot x 64 word x 4 he so (spec Ctrl/Mem/HostIF muc A.1)."""
from arith import Q

NSLOT = 16
NWORD = 64


def parity(x):
    return bin(x).count("1") & 1


def bank(slot, w):
    return parity(slot) ^ parity(w)


def baddr(slot, w):
    return (slot << 5) | (w >> 1)


class PolyMem:
    NSLOT = NSLOT

    def __init__(self):
        self.clear()

    def clear(self):
        self.m = [[0] * 256 for _ in range(NSLOT)]

    def rd(self, slot, w):
        return self.m[slot][4 * w:4 * w + 4]

    def wr(self, slot, w, c):
        assert len(c) == 4 and all(0 <= x < Q for x in c), "he so ngoai [0,q-1]"
        self.m[slot][4 * w:4 * w + 4] = list(c)

    def snapshot(self, slot):
        return list(self.m[slot])
