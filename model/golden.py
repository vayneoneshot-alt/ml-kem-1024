"""Dap an chuan tu kyber-py, theo dung giao dien luong cua core (spec tong muc 3.5, 8).

expected(op, data_in) -> (status, data_out): cung kieu ket qua voi mo hinh va RTL.
"""
import sys

from kyber_path import SRC

sys.path.insert(0, SRC)
from kyber_py.ml_kem import ML_KEM_1024 as K  # noqa: E402

IN_BYTES = {0: 64, 1: 1600, 2: 4736}
OUT_BYTES = {0: 4736, 1: 1600, 2: 32}


def expected(op, data_in):
    if op >= 3:
        assert data_in == b""
        return 3, b""
    assert len(data_in) == IN_BYTES[op]
    if op == 0:
        ek, dk = K._keygen_internal(data_in[:32], data_in[32:])
        return 0, ek + dk
    if op == 1:
        ek, m = data_in[:1568], data_in[1568:]
        try:
            k, c = K._encaps_internal(ek, m)
        except ValueError:
            return 1, b""                      # modulus check (do dai luon dung)
        return 0, c + k
    dk, c = data_in[:3168], data_in[3168:]
    if K._H(dk[1536:3104]) != dk[3104:3136]:
        return 2, b""                          # hash check (do dai luon dung)
    k = decaps_fips(dk, c)
    if reduce_ek(dk[1536:3104]) == dk[1536:3104]:
        assert k == K._decaps_internal(dk, c), "decaps_fips khac kyber-py voi dk hop le"
    return 0, k


def reduce_ek(ek):
    """ByteEncode_12(ByteDecode_12(ek)): dua moi he so ve mod q, giu rho."""
    t = b"".join(K.R.decode(ek[384 * i:384 * (i + 1)], 12).encode(12) for i in range(4))
    return t + ek[1536:]


def decaps_fips(dk, c):
    """Alg. 18 dung theo FIPS 203, dung ham noi bo cua kyber-py.

    Khac kyber-py o mot diem: kyber-py goi _k_pke_encrypt co kiem modulus, nen bao loi khi
    ek trong dk co he so >= q (du hash check dat). FIPS 203 muc 7.3 chi kiem do dai va
    hash; K-PKE.Encrypt dung ByteDecode_12 (lay mod q). Voi dk hop le hai cach giong nhau.
    """
    dk_pke, ek_pke, h, z = dk[:1536], dk[1536:3104], dk[3104:3136], dk[3136:]
    m = K._k_pke_decrypt(dk_pke, c)
    kp, r = K._G(m + h)
    kbar = K._J(z + c)
    cp = K._k_pke_encrypt(reduce_ek(ek_pke), m, r)
    return kp if cp == c else kbar
