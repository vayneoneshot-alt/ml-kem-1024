"""Chay 1 vector ACVP ML-KEM-1024 qua kyber-py va in cac gia tri trung gian.

Chay tu thu muc bat ky (can kyber-py, xem kyber_path.py):
    python model/run_vector_1024.py [chi_so_test]
Khong sua ma nguon kyber-py; cac gia tri trung gian duoc tinh lai doc lap bang hashlib.
"""
import hashlib
import json
import os
import sys

from kyber_path import ASSETS, SRC

sys.path.insert(0, SRC)
from kyber_py.ml_kem import ML_KEM_1024  # noqa: E402

ROOT = ASSETS
IDX = 2  # nhom ML-KEM-1024 (0=512, 1=768, 2=1024)
TEST = int(sys.argv[1]) if len(sys.argv) > 1 else 0


def load(path):
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        return json.load(f)


def hx(b, n=16):
    return b[:n].hex() + ("..." if len(b) > n else "")


# ---------- KeyGen ----------
kg = load("ML-KEM-keyGen-FIPS203/internalProjection.json")["testGroups"][IDX]["tests"][TEST]
d, z = bytes.fromhex(kg["d"]), bytes.fromhex(kg["z"])
ek, dk = ML_KEM_1024._keygen_internal(d, z)

g = hashlib.sha3_512(d + bytes([4])).digest()  # G(d || k), k = 4
rho, sigma = g[:32], g[32:]
h_ek = hashlib.sha3_256(ek).digest()

print("== KeyGen ==")
print("d      :", d.hex())
print("z      :", z.hex())
print("rho    :", rho.hex())
print("sigma  :", sigma.hex())
print("len ek/dk:", len(ek), len(dk), "(ky vong 1568 / 3168)")
print("ek khop vector :", ek == bytes.fromhex(kg["ek"]))
print("dk khop vector :", dk == bytes.fromhex(kg["dk"]))
print("rho = ek[1536:1568] :", ek[1536:1568] == rho)
print("dk = dk_PKE||ek||H(ek)||z :",
      dk[1536:3104] == ek and dk[3104:3136] == h_ek and dk[3136:3168] == z)

# ---------- Encaps / Decaps ----------
ed = load("ML-KEM-encapDecap-FIPS203/internalProjection.json")["testGroups"][IDX]["tests"][TEST]
ek2, dk2 = bytes.fromhex(ed["ek"]), bytes.fromhex(ed["dk"])
m = bytes.fromhex(ed["m"])
K, c = ML_KEM_1024._encaps_internal(ek2, m)

kr = hashlib.sha3_512(m + hashlib.sha3_256(ek2).digest()).digest()  # G(m || H(ek))

print("\n== Encaps ==")
print("m        :", m.hex())
print("K (tinh lai G) :", kr[:32].hex())
print("r (tinh lai G) :", kr[32:].hex())
print("len c    :", len(c), "(ky vong 1568; c1=1408, c2=160)")
print("K khop vector  :", K == bytes.fromhex(ed["k"]), "| K khop G(m||H(ek))[0:32]:", K == kr[:32])
print("c khop vector  :", c == bytes.fromhex(ed["c"]))

print("\n== Decaps ==")
K2 = ML_KEM_1024.decaps(dk2, c)
print("Decaps(c hop le) == K :", K2 == K)

bad = bytearray(c)
bad[0] ^= 1
Kbar = ML_KEM_1024.decaps(dk2, bytes(bad))
z2 = dk2[3136:3168]
Kbar_expect = hashlib.shake_256(z2 + bytes(bad)).digest(32)  # J(z || c)
print("Decaps(c bi sua) != K :", Kbar != K)
print("Decaps(c bi sua) == J(z||c) (implicit rejection):", Kbar == Kbar_expect)
