"""Sinh bo vectors/xref: dung DU LIEU VAO cua cong trinh doi chieu (mlkem1024_unprotected_ba62b09,
vectors/core/core_vectors.txt) cho cac bai ho in LATENCY (bai dau moi op), de do so chu ky cua core
minh tren CUNG dau vao (so chu ky phu thuoc rho qua SampleNTT). Dap an ra cung lay tu file cua ho.
    python scripts/gen_xref.py [duong_dan_core_vectors.txt]
"""
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "model"))
from vecio import Vec, bytes_to_words, write_suite

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
    ROOT, "..", "mlkem1024_unprotected_ba62b09", "mlkem1024_unprotected_ba62b09", "vectors", "core", "core_vectors.txt")
TAGS = ["acvp_keyGen-FIPS203/keyGen/tc51",
        "acvp_encapDecap-FIPS203/encapsulation/tc51",
        "acvp_encapDecap-FIPS203/decapsulation/tc96"]

toks = open(SRC).read().split()
vecs = []
for tag in TAGS:
    i = toks.index(tag)
    op, nin, ncons, nout, est = (int(x) for x in toks[i - 5:i])
    inb = bytes(int(x, 16) for x in toks[i + 1:i + 1 + nin])
    outb = bytes(int(x, 16) for x in toks[i + 1 + nin:i + 1 + nin + nout])
    name = "ref-" + tag.split("/")[-2][:6] + "-" + tag.split("/")[-1]
    vecs.append(Vec((op, est, 0), name, bytes_to_words(inb), bytes_to_words(outb), note=tag))
write_suite("xref", "Du lieu vao/ra cua cong trinh doi chieu (bai ho dung de in LATENCY)\n"
            "f0 = op, f1 = status, f2 = 0; tu = nhip 32 bit", vecs)
print("da ghi vectors/xref/cases.vec:", [v.name for v in vecs])
