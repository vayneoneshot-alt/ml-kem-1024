"""So hoc mod q dung chung (spec NTT/ALU muc 3, spec Codec muc 4).

Hang so o day la nguon cho scripts/gen_consts.py (sinh file SystemVerilog).
"""

Q = 3329
BARRETT_M = 5039              # floor(2^24 / q)
BARRETT_S = 24
DIV_M, DIV_S = 2580335, 33    # floor(N / q) = (N * DIV_M) >> DIV_S, N <= 6817408 (Compress)
INV128 = 3303                 # 128^-1 mod q


def br7(x):
    """Dao 7 bit (BitRev7, FIPS 203 muc 4.3)."""
    return int(f"{x:07b}"[::-1], 2)


ZETA = [pow(17, br7(k), Q) for k in range(128)]


def barrett(x):
    assert 0 <= x <= (Q - 1) ** 2
    t = (x * BARRETT_M) >> BARRETT_S
    r = x - t * Q
    assert 0 <= r < 2 * Q
    return r - Q if r >= Q else r


def mmul(a, b):
    return barrett(a * b)


def madd(a, b):
    s = a + b
    return s - Q if s >= Q else s


def msub(a, b):
    d = a - b
    return d + Q if d < 0 else d
