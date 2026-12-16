"""Core: chay chuong trinh microcode tren mo hinh cac khoi (muc chuc nang).

Dau vao la danh sach Instr da phan giai dia chi (tu asm.assemble() hoac tu
asm.load_rom()). Khong mo phong chu ky; dung thu tu thao tac va dinh dang du lieu.
"""
import alu as alu_func
from codec import codec_decode, codec_encode, cop_beats, is_encode
from isa import SRC_NAME, DST, REG_NAME
from keccak import Keccak
from mem import PolyMem, parity
from sampler import cbd2_from_words, sample_ntt_stream

NREG = 8
CBUF_WORDS = 392


class Core:
    def __init__(self, prog, entry, alu=alu_func):
        """prog: list Instr (target la so); entry: dict op -> dia chi.

        alu: doi tuong co alu_ntt, alu_intt, alu_bms, alu_bmm, alu_addsub (module alu.py, hoac
        alu_cycle.CycleAlu() de chay NTT/ALU theo chu ky).
        """
        self.prog, self.entry, self.alu = prog, entry, alu
        self.mem, self.kc = PolyMem(), Keccak()
        self.reg = [bytes(32)] * NREG
        self.cbuf = []
        self.ekerr = self.dkerr = self.neq = False
        self.cdst = 0

    # ------------------------------------------------------------ chay mot op
    def run(self, op, data_in, trace=None, max_steps=100000):
        """op: 0 KeyGen, 1 Encaps, 2 Decaps. Tra ve (status, bytes ra).

        trace(step, pc, ins, core) duoc goi sau moi lenh (P1.5).
        """
        assert len(data_in) % 4 == 0
        self.inp = [data_in[i:i + 4] for i in range(0, len(data_in), 4)]
        self.out = []
        self.cbuf, self.cmp_ptr = [], 0
        pc, ret = self.entry[op], None
        for step in range(max_steps):
            ins = self.prog[pc]
            cur, pc = pc, pc + 1
            o = ins.op
            if o == "NOP":
                pass
            elif o == "KINIT":
                self.kc.init(ins.kmode)
                if ins.seed:                              # lenh gop SEED (D44)
                    self.kc.absorb(self.reg[ins.reg], False)
                    self.kc.absorb(ins.imm.to_bytes(2, "little")[:ins.nb], True)
            elif o == "KIMM":
                self.kc.absorb(ins.imm.to_bytes(2, "little")[:ins.nb], True)
            elif o == "MOVE":
                self.move(ins)
            elif o == "CBD":
                words = [self.kc.squeeze_word() for _ in range(32)]
                for w, c in enumerate(cbd2_from_words(words)):
                    self.mem.wr(ins.b, w, c)
            elif o == "BMS":
                assert ins.d != ins.b, "BMS: dst = g"
                self.alu.alu_bms(self.mem, ins.d, sample_ntt_stream(self.kc.squeeze_word), ins.b, ins.acc)
            elif o == "BMM":
                assert parity(ins.a) != parity(ins.b), "BMM: f, g phai khac parity"
                assert ins.d not in (ins.a, ins.b)
                self.alu.alu_bmm(self.mem, ins.d, ins.a, ins.b, ins.acc)
            elif o == "NTT":
                self.alu.alu_ntt(self.mem, ins.d)
            elif o == "INTT":
                self.alu.alu_intt(self.mem, ins.d)
            elif o in ("ADD", "SUB"):
                self.alu.alu_addsub(self.mem, ins.d, ins.a, ins.b, sub=(o == "SUB"))
            elif o == "BRERR":
                if self.ekerr or self.dkerr:
                    pc = ins.target
            elif o == "CALL":
                assert ret is None, "CALL long nhau"
                self.cdst, ret, pc = ins.cdst, pc, ins.target
            elif o == "RET":
                assert ret is not None
                pc, ret = ret, None
            elif o == "CLEAR":
                self.clear()
            elif o == "END":
                st = 1 if self.ekerr else 2 if self.dkerr else 0
                self.ekerr = self.dkerr = False
                self.cdst = 0
                assert not self.inp, "con nhip vao chua doc"
                if trace:
                    trace(step, cur, ins, self)
                return st, b"".join(self.out)
            else:
                raise ValueError(o)
            if trace:
                trace(step, cur, ins, self)
        raise RuntimeError("qua so buoc")

    def clear(self):
        self.mem.clear()
        self.reg = [bytes(32)] * NREG
        self.cbuf, self.cmp_ptr, self.neq = [], 0, False
        self.kc.init(1)

    # ------------------------------------------------------------ byte mover
    def move(self, ins):
        n, mask = ins.n, ins.dst
        if mask >> DST["CDST"] & 1:                       # CDST -> HOST hoac CCMP
            mask &= ~(1 << DST["CDST"])
            mask |= 1 << (DST["CCMP"] if self.cdst else DST["HOST"])
        src = SRC_NAME[ins.src]
        if src == "HOST":
            assert len(self.inp) >= n, "thieu nhip vao"
            beats = [self.inp.pop(0) for _ in range(n)]
        elif src == "REG":
            assert n == 8
            r = self.reg[ins.reg]
            beats = [r[4 * i:4 * i + 4] for i in range(n)]
        elif src == "KOUT":
            assert n == 8
            r = self.reg[7] if self.neq else self.reg[5]        # mux, khong re nhanh trong RTL
            beats = [r[4 * i:4 * i + 4] for i in range(n)]
        elif src == "KECCAK":
            beats = [self.kc.squeeze_word() for _ in range(n)]
        elif src == "CODEC":
            assert is_encode(ins.cop) and cop_beats(ins.cop) == n
            beats = codec_encode(self.mem, ins.cop, ins.slot)
        else:
            raise ValueError(src)
        assert len(beats) == n
        data = b"".join(beats)
        for bit in range(7):
            if not mask >> bit & 1:
                continue
            if bit == DST["HOST"]:
                self.out += beats
            elif bit == DST["REG"]:
                assert n == 8
                self.reg[ins.reg] = data
            elif bit == DST["KECCAK"]:
                self.kc.absorb(data, bool(ins.klast))
            elif bit == DST["CODEC"]:
                assert not is_encode(ins.cop) and cop_beats(ins.cop) == n
                if codec_decode(self.mem, ins.cop, ins.slot, beats, ins.chk):
                    self.ekerr = True
            elif bit == DST["CBUF_WR"]:
                self.cbuf += beats
                assert len(self.cbuf) <= CBUF_WORDS
            elif bit == DST["HCMP"]:
                if data != self.reg[3]:
                    self.dkerr = True
            elif bit == DST["CCMP"]:
                for b in beats:                           # so du moi nhip, khong dung som
                    if b != self.cbuf[self.cmp_ptr]:
                        self.neq = True
                    self.cmp_ptr += 1

    def reg_by_name(self, name):
        return self.reg[{v: k for k, v in REG_NAME.items()}[name]]
