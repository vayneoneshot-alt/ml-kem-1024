"""Chuong trinh microcode nguon va ban do slot (spec Ctrl/Mem/HostIF muc A.3, C.5).

Day la nguon chinh xac cua chuong trinh. asm.py trai phang (vong lap Python da trai
san o day), phan giai nhan, kiem MC1-MC6 va sinh rom.hex.
"""
from codec import COP
from isa import Instr, SRC, DST, REG, CDST
from keccak import KMODE

# ----------------------------------------------------------------- ban do slot
S = [0, 3, 5, 6]          # s^ (parity 0)
T = [9, 10, 12, 15]       # t^ cua Encaps/Decaps (parity 0)
U = [1, 2, 4, 7]          # u'^ (Decaps), y^ (Encrypt), e^ -> t^ (KeyGen) (parity 1)
TK = U                    # KeyGen: BMS(t^[i], s^[j]) can dst, g khac parity (D42, MC4)
Y = U
V = 8                     # v' -> w (Decaps), E (Encrypt) (parity 1)
E = 8
ACC = 0                   # tich luy Encrypt (slot s^[0] da het dung) (parity 0)
ACCD = 11                 # tich luy Decrypt (parity 1)

SLOT_NAMES = {0: "S0/ACC", 1: "U0/Y0/TK0", 2: "U1/Y1/TK1", 3: "S1", 4: "U2/Y2/TK2", 5: "S2", 6: "S3",
              7: "U3/Y3/TK3", 8: "V/E", 9: "T0", 10: "T1", 11: "ACCD", 12: "T2", 15: "T3"}


# ----------------------------------------------------------------- ham tao lenh
def KINIT(mode):
    return Instr("KINIT", kmode=KMODE[mode])


def KIMM(imm, nb):
    return Instr("KIMM", imm=imm, nb=nb)


def MOVE(src, dsts, n, reg=None, cop=None, slot=0, klast=False, chk=False):
    mask = 0
    for d in dsts:
        mask |= 1 << DST[d]
    return Instr("MOVE", src=SRC[src], dst=mask, n=n, reg=REG[reg] if reg else 0,
                 cop=COP[cop] if cop else 0, slot=slot, klast=int(klast), chk=int(chk))


def CBD(slot):
    return Instr("CBD", b=slot)


def BMS(dst, g, acc):
    return Instr("BMS", d=dst, b=g, acc=int(acc))


def BMM(dst, f, g, acc):
    return Instr("BMM", d=dst, a=f, b=g, acc=int(acc))


def NTT(s):
    return Instr("NTT", d=s)


def INTT(s):
    return Instr("INTT", d=s)


def ADD(d, a, b):
    return Instr("ADD", d=d, a=a, b=b)


def SUB(d, a, b):
    return Instr("SUB", d=d, a=a, b=b)


def BRERR(label):
    return Instr("BRERR", target=label)


def CALL(label, cdst):
    return Instr("CALL", target=label, cdst=CDST[cdst])


CLEAR, RET, END = Instr("CLEAR"), Instr("RET"), Instr("END")


# ----------------------------------------------------------------- chuong trinh
def build():
    """Tra ve (danh sach Instr co nhan dang chuoi, dict nhan -> dia chi)."""
    prog, labels = [], {}

    def label(name):
        labels[name] = len(prog)

    def emit(*ins):
        prog.extend(ins)

    def seed(reg, imm, nb):                  # SEED(reg, imm, nb)
        emit(MOVE("REG", ["KECCAK"], 8, reg), KIMM(imm, nb))

    # ---- KeyGen (C.5.1)
    label("KEYGEN")
    emit(KINIT("G"),
         MOVE("HOST", ["KECCAK"], 8),                          # d
         KIMM(0x04, 1),                                         # k = 4
         MOVE("HOST", ["REG"], 8, "z"),
         MOVE("KECCAK", ["REG"], 8, "rho"),
         MOVE("KECCAK", ["REG"], 8, "sigma"))
    for N in range(8):
        emit(KINIT("PRF"))
        seed("sigma", N, 1)
        emit(CBD(S[N] if N < 4 else TK[N - 4]))
    for s in S + TK:
        emit(NTT(s))
    for i in range(4):
        for j in range(4):
            emit(KINIT("XOF"))
            seed("rho", j | (i << 8), 2)                       # rho || j || i -> A^[i][j]
            emit(BMS(TK[i], S[j], 1))
    emit(KINIT("H"))
    for i in range(4):
        emit(MOVE("CODEC", ["HOST", "KECCAK"], 96, cop="ENC12", slot=TK[i]))
    emit(MOVE("REG", ["HOST", "KECCAK"], 8, "rho", klast=True),
         MOVE("KECCAK", ["REG"], 8, "h"))
    for i in range(4):
        emit(MOVE("CODEC", ["HOST"], 96, cop="ENC12", slot=S[i]))
    for i in range(4):
        emit(MOVE("CODEC", ["HOST"], 96, cop="ENC12", slot=TK[i]))
    for r in ("rho", "h", "z"):
        emit(MOVE("REG", ["HOST"], 8, r))
    emit(CLEAR, END)

    # ---- Encaps (C.5.2)
    label("ENCAPS")
    emit(KINIT("H"))
    for i in range(4):
        emit(MOVE("HOST", ["CODEC", "KECCAK"], 96, cop="DEC12", slot=T[i], chk=True))
    emit(MOVE("HOST", ["REG", "KECCAK"], 8, "rho", klast=True),
         MOVE("HOST", ["REG"], 8, "m"),
         MOVE("KECCAK", ["REG"], 8, "h"),
         BRERR("ERR"),
         KINIT("G"),
         MOVE("REG", ["KECCAK"], 8, "m"),
         MOVE("REG", ["KECCAK"], 8, "h", klast=True),
         MOVE("KECCAK", ["REG"], 8, "K"),
         MOVE("KECCAK", ["REG"], 8, "r"),
         CALL("ENC", "HOST"),
         MOVE("REG", ["HOST"], 8, "K"),
         CLEAR, END)

    # ---- Decaps (C.5.3)
    label("DECAPS")
    for i in range(4):
        emit(MOVE("HOST", ["CODEC"], 96, cop="DEC12", slot=S[i]))
    emit(KINIT("H"))
    for i in range(4):
        emit(MOVE("HOST", ["CODEC", "KECCAK"], 96, cop="DEC12", slot=T[i]))
    emit(MOVE("HOST", ["REG", "KECCAK"], 8, "rho", klast=True),
         MOVE("HOST", ["REG"], 8, "h"),
         MOVE("KECCAK", ["HCMP"], 8),
         KINIT("J"),
         MOVE("HOST", ["REG", "KECCAK"], 8, "z"))
    for i in range(4):
        emit(MOVE("HOST", ["CBUF_WR", "KECCAK", "CODEC"], 88, cop="DD11", slot=U[i]))
    emit(MOVE("HOST", ["CBUF_WR", "KECCAK", "CODEC"], 40, cop="DD5", slot=V, klast=True),
         MOVE("KECCAK", ["REG"], 8, "Kbar"),
         BRERR("ERR"))
    for i in range(4):
        emit(NTT(U[i]))
    for j in range(4):
        emit(BMM(ACCD, S[j], U[j], j > 0))
    emit(INTT(ACCD),
         SUB(V, V, ACCD),
         MOVE("CODEC", ["REG"], 8, "m", cop="CE1", slot=V),
         KINIT("G"),
         MOVE("REG", ["KECCAK"], 8, "m"),
         MOVE("REG", ["KECCAK"], 8, "h", klast=True),
         MOVE("KECCAK", ["REG"], 8, "K"),
         MOVE("KECCAK", ["REG"], 8, "r"),
         CALL("ENC", "CCMP"),
         MOVE("KOUT", ["HOST"], 8),
         CLEAR, END)

    # ---- duong loi (C.5.4)
    label("ERR")
    emit(CLEAR, END)

    # ---- K-PKE.Encrypt dung chung (C.5.5)
    label("ENC")
    for N in range(4):
        emit(KINIT("PRF"))
        seed("r", N, 1)
        emit(CBD(Y[N]))
    for j in range(4):
        emit(NTT(Y[j]))
    for i in range(4):
        emit(KINIT("PRF"))
        seed("r", 4 + i, 1)
        emit(CBD(E))                                           # e1[i]
        for j in range(4):
            emit(KINIT("XOF"))
            seed("rho", i | (j << 8), 2)                       # rho || i || j -> A^[j][i]
            emit(BMS(ACC, Y[j], j > 0))
        emit(INTT(ACC),
             ADD(ACC, ACC, E),                                  # u[i]
             MOVE("CODEC", ["CDST"], 88, cop="CE11", slot=ACC))
    for j in range(4):
        emit(BMM(ACC, T[j], Y[j], j > 0))
    emit(INTT(ACC),
         KINIT("PRF"))
    seed("r", 8, 1)
    emit(CBD(E),                                               # e2
         ADD(ACC, ACC, E),
         MOVE("REG", ["CODEC"], 8, "m", cop="DD1", slot=E),     # mu
         ADD(ACC, ACC, E),                                      # v
         MOVE("CODEC", ["CDST"], 40, cop="CE5", slot=ACC),
         RET)
    return prog, labels


ENTRY_LABELS = ("KEYGEN", "ENCAPS", "DECAPS")    # ENTRY[op], op = 0, 1, 2
