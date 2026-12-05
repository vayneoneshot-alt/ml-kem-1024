"""Keccak, muc chuc nang (spec Keccak): hap thu theo word, vat theo word 32 bit.

Dung hashlib lam loi; giao dien giong khoi RTL (init theo kmode, absorb co last,
squeeze tung word). kmode: 0 G (SHA3-512), 1 H (SHA3-256), 2 SHAKE256 (J, PRF),
3 XOF (SHAKE128).
"""
import hashlib

KMODE = {"G": 0, "H": 1, "J": 2, "PRF": 2, "XOF": 3}
KMODE_NAME = {0: "G", 1: "H", 2: "SHAKE256", 3: "XOF"}
_HASH = {0: ("sha3_512", 64), 1: ("sha3_256", 32), 2: ("shake_256", None), 3: ("shake_128", None)}


class Keccak:
    def __init__(self):
        self.init(1)

    def init(self, kmode):
        if isinstance(kmode, str):
            kmode = KMODE[kmode]
        self.kmode, self.buf, self.final, self.out, self.pos = kmode, bytearray(), False, b"", 0
        self.squeezed = 0           # so word da vat (cho kiem MC5 luc chay)

    def absorb(self, data, last):
        assert not self.final, "hap thu sau word cuoi"
        self.buf += data
        if last:
            self.final = True
            name, n = _HASH[self.kmode]
            self._h = getattr(hashlib, name)(bytes(self.buf))
            self.out = self._h.digest() if n else self._h.digest(1024)

    def squeeze_word(self):
        assert self.final, "vat truoc khi hap thu xong"
        if self.pos + 4 > len(self.out) and _HASH[self.kmode][1] is None:
            self.out = self._h.digest(2 * len(self.out))
        w = self.out[self.pos:self.pos + 4]
        assert len(w) == 4, "squeeze vuot qua do dai dau ra"
        self.pos += 4
        self.squeezed += 1
        return w
