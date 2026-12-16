"""Mo hinh theo chu ky cho chuoi sinh A^ + BaseMul (lenh BMS) va cac phuong an tang toc.

Mo phong tung chu ky, bam sat RTL hien tai (mk_ctrl, mk_host_if, mk_keccak, mk_sample_ntt,
phan BaseMul cua mk_poly_alu), cho chuoi lenh moi da thuc cua A^:

    KINIT(XOF); MOVE REG(rho) -> KECCAK, 8 nhip; KIMM(2 byte); BMS

Tham so (Cfg) cho phep thu cac phuong an:
  kr      so vong Keccak-f moi chu ky (1 = RTL; 2 -> hoan vi 12 chu ky)
  sqw     so word 32 bit vat moi chu ky toi sampler (1 = RTL; 2 = vat 64 bit)
  sqbuf   dem block vat: Keccak chep rate ra dem roi hoan vi ngay block sau (an hoan vi)
  g       so nhom 3 byte sampler tach moi chu ky (1 = RTL, 3 B/chu ky; 2 = 6 B/chu ky)
  bbcap   dung luong FIFO byte cua sampler (8 = RTL)
  cfcap   dung luong FIFO he so cua sampler (8 = RTL)
  cpw     so chu ky moi word cua BaseMul (2 = RTL; 1 = 8 lan bf_unit)
  pre     nap truoc: ctrl chay tiep KINIT/seed/KIMM cua da thuc sau ngay khi sampler du 256
          he so (khong can Keccak nua); BMS sau van cho ALU va sampler ranh
  lmm     do tre bo nhan mod q (2 = RTL m5..m7; 3 = RTL sau OPT2, D45); done BaseMul = word cuoi + 4 + 2*lmm
  fused   lenh gop SEED (D44, OPT3.6): nap rho||j||i va padding vao Keccak o chu ky EXEC,
          xong ngay nhu KINIT; hoan vi tu chu ky sau

Kiem: voi Cfg() mac dinh, tong chu ky WAIT cua BMS phai khop so do +prof cua RTL.

    python model/xof_cycle.py            # kiem voi RTL (bo smoke) + bang so sanh phuong an
    python model/xof_cycle.py basic      # them bo basic
"""
import hashlib
import sys
from dataclasses import dataclass, replace

import vecio

Q = 3329
RATE = 42                  # SHAKE128: 168 byte = 42 word 32 bit


@dataclass(frozen=True)
class Cfg:
    kr: int = 1
    sqw: int = 1
    sqbuf: bool = False
    g: int = 1
    bbcap: int = 8
    cfcap: int = 8
    cpw: int = 2
    pre: bool = False
    fused: bool = False
    lmm: int = 2        # L_MM cua bo nhan: 2 = RTL m5..m7 (D38); 3 = OPT2 (D45)

    @property
    def lbmw(self):
        return 4 + 2 * self.lmm   # do tre ghi word BaseMul (alu_cycle.py)

    @property
    def perm(self):
        assert 24 % self.kr == 0
        return 24 // self.kr


# ------------------------------------------------------------------ cac khoi
class Keccak:
    """Pha IDLE/ABSORB/PAD/PERM/SQUEEZE nhu mk_keccak; chi mo hinh thoi gian + luong byte."""

    def __init__(self, cfg):
        self.cfg = cfg
        self.phase, self.pos, self.rnd, self.ret = "IDLE", 0, 0, "IDLE"
        self.seed = bytearray()
        self.stream, self.blk = b"", 0
        # dem block (sqbuf): so word con trong dem, block ke tiep da hoan vi xong chua
        self.buf_left, self.bg_rnd, self.bg_ready = 0, 0, False

    def init(self):
        self.phase, self.pos, self.rnd, self.seed, self.blk = "ABSORB", 0, 0, bytearray(), 0
        self.buf_left, self.bg_rnd, self.bg_ready = 0, 0, False

    def _start_stream(self):
        self.stream = hashlib.shake_128(bytes(self.seed)).digest(168 * 12)

    # so word dang san sang vat o chu ky nay
    def avail(self):
        if self.cfg.sqbuf:
            return min(self.cfg.sqw, self.buf_left) if self.phase == "SQUEEZE" else 0
        if self.phase != "SQUEEZE":
            return 0
        return min(self.cfg.sqw, RATE - self.pos)

    def words(self, k):
        """Byte cua k word ke tiep (thu tu luong)."""
        off = self.blk * 168 + (RATE - self.buf_left if self.cfg.sqbuf else self.pos) * 4
        return self.stream[off:off + 4 * k]

    def step(self, ab_word=None, ab_last=False, sq_take=0):
        c = self.cfg
        if self.phase == "ABSORB" and ab_word is not None:
            self.seed += ab_word
            if ab_last:
                self.phase = "PAD"               # nb < 4: suffix XOR cung chu ky, PAD 1 chu ky
            else:
                self.pos += 1
            return
        if self.phase == "PAD":
            self._start_stream()
            self.phase, self.pos, self.rnd, self.ret = "PERM", 0, 0, "SQUEEZE"
            return
        if self.phase == "PERM":
            if self.rnd == c.perm - 1:
                self.rnd, self.phase = 0, self.ret
                if c.sqbuf and self.ret == "SQUEEZE":
                    # block dau: nap dem, bat dau hoan vi block sau ngay
                    self.buf_left, self.bg_rnd, self.bg_ready = RATE, 0, False
            else:
                self.rnd += 1
            return
        if self.phase == "SQUEEZE":
            if c.sqbuf:
                if not self.bg_ready:
                    self.bg_rnd += 1
                    if self.bg_rnd == c.perm:
                        self.bg_ready = True
                self.buf_left -= sq_take
                if self.buf_left == 0 and self.bg_ready:
                    self.blk += 1
                    self.buf_left, self.bg_rnd, self.bg_ready = RATE, 0, False
                return
            self.pos += sq_take
            if self.pos == RATE:
                self.pos, self.phase, self.ret, self.blk = 0, "PERM", "SQUEEZE", self.blk + 1


class SampleNTT:
    """Nhu mk_sample_ntt, tong quat g nhom/chu ky, dung luong FIFO tuy chon."""

    def __init__(self, cfg):
        self.cfg = cfg
        self.act = False
        self.bb, self.cf, self.j, self.w = bytearray(), [], 0, 0

    def start(self):
        self.act, self.bb, self.cf, self.j, self.w = True, bytearray(), [], 0, 0

    def in_ready(self):
        c = self.cfg
        return self.act and self.j < 256 and len(self.bb) <= c.bbcap - 4 * c.sqw

    def so_valid(self):
        return self.act and len(self.cf) >= 4

    def step(self, in_bytes, so_fire):
        c = self.cfg
        if not self.act:
            return False
        done = so_fire and self.w == 63
        # tach (dung trang thai dau chu ky)
        acc = []
        if self.j < 256:
            k = 0
            while (k < c.g and len(self.bb) >= 3 * (k + 1)
                   and len(self.cf) + 2 * (k + 1) <= c.cfcap):
                k += 1
            jj = self.j
            for t in range(k):
                b0, b1, b2 = self.bb[3 * t:3 * t + 3]
                for d in (b0 | (b1 & 15) << 8, b1 >> 4 | b2 << 4):
                    if d < Q and jj < 256:
                        acc.append(d)
                        jj += 1
            del self.bb[:3 * k]
        if done:
            self.act = False
            return True
        if so_fire:
            del self.cf[:4]
            self.w += 1
        self.cf += acc
        self.j += len(acc)
        self.bb += in_bytes
        assert len(self.bb) <= c.bbcap and len(self.cf) <= c.cfcap
        return False


class AluBMS:
    """Phan phat lenh BaseMul cua mk_poly_alu: 1 word / cpw chu ky, done = word cuoi + do tre."""

    def __init__(self, cfg):
        self.cfg = cfg
        self.fe, self.ph, self.j, self.busy, self.done_at = False, 0, 0, False, None

    def start(self):
        self.fe, self.ph, self.j, self.busy, self.done_at = True, 0, 0, True, None

    def si_ready(self, si_valid):
        return self.fe and self.ph == 0 and si_valid

    def step(self, t, si_valid):
        """Tra ve True neu chu ky t la chu ky done."""
        done = self.busy and self.done_at == t
        if done:
            self.busy = False
        if self.fe:
            if self.cfg.cpw == 2:
                if self.ph == 0:
                    if si_valid:
                        self.ph = 1
                else:
                    self.ph = 0
                    if self.j == 63:
                        self.fe, self.done_at = False, t + self.cfg.lbmw  # ph1 cuoi + L_BMW (BMM 131 + 2*L_MM)
                    else:
                        self.j += 1
            elif si_valid:
                if self.j == 63:
                    self.fe, self.done_at = False, t + self.cfg.lbmw      # D42: ghi o c0+L_BMW-1, done c0+L_BMW
                else:
                    self.j += 1
        return done


# ------------------------------------------------------------------ ctrl + chuoi lenh
def program(rho, order):
    """Danh sach lenh cho 16 da thuc; order: 'kg' (byte j, i) hoac 'enc' (byte i, j)."""
    prog = []
    for i in range(4):
        for j in range(4):
            seed2 = bytes([j, i]) if order == "kg" else bytes([i, j])
            prog += [("KINIT",), ("MOVEK", rho), ("KIMM", seed2), ("BMS",)]
    return prog


def run(prog, cfg, groups=None):
    """Chay chuoi lenh. Tra ve dict: tong, wait BMS tung lenh, so chu ky moi nhom.

    groups: tap chi so BMS ma truoc no duoc phep nap truoc (pre). None = moi BMS tru cai dau.
    """
    kc, sn, alu = Keccak(cfg), SampleNTT(cfg), AluBMS(cfg)
    if cfg.fused:   # gop KINIT + MOVE + KIMM thanh mot lenh SEED
        p2 = []
        for ins in prog:
            if ins[0] == "MOVEK":
                rho = ins[1]
            elif ins[0] == "KIMM":
                p2.append(("SEED", rho + ins[1]))
            elif ins[0] != "KINIT":
                p2.append(ins)
        prog = p2
    pc, st, t = 0, "FETCH", 0
    mv = None                   # host_if: [bytes con lai (list word)], km: byte
    km = None
    bms_exec, bms_wait = [], []
    bms_cnt = 0
    while True:
        ins = prog[pc] if pc < len(prog) else None
        if ins is None:
            if not alu.busy:
                break
            st = "END"                          # pre: het lenh, cho ALU xong
        # ---- to hop
        exec_start = None
        if st == "EXEC":
            exec_start = ins[0]
        # host_if -> keccak
        ab_word, ab_last, hif_done = None, False, False
        if mv is not None and kc.phase == "ABSORB":
            ab_word = mv.pop(0)
            if not mv:
                hif_done, mv = True, None
        elif km is not None and kc.phase == "ABSORB":
            ab_word, ab_last, hif_done, km = km, True, True, None
        # vat -> sampler (chi khi sampler dang chay; sq_sel = NTT)
        take = 0
        if sn.act and sn.in_ready():
            take = kc.avail()
        in_bytes = kc.words(take) if take else b""
        si_valid = sn.so_valid()
        so_fire = alu.si_ready(si_valid)
        # ---- dieu kien xong cua lenh dang cho
        alu_done_now = alu.busy and alu.done_at == t
        wait_ok = False
        if st == "WAIT":
            op = ins[0]
            if op in ("MOVEK", "KIMM"):
                wait_ok = hif_done
            elif op == "BMS":
                if cfg.pre:
                    wait_ok = (not sn.act) or sn.j >= 256      # Keccak khong con can
                else:
                    wait_ok = alu_done_now
        # ---- cap nhat trang thai
        kc_step_args = dict(ab_word=ab_word, ab_last=ab_last, sq_take=take)
        if exec_start == "KINIT":
            kc.init()
        elif exec_start == "SEED":
            # nap rho||j||i va padding trong 1 chu ky; chu ky sau bat dau hoan vi
            kc.init()
            kc.seed = bytearray(ins[1])
            kc._start_stream()
            kc.phase, kc.rnd, kc.ret = "PERM", 0, "SQUEEZE"
        else:
            kc.step(**kc_step_args)
        sn.step(in_bytes, so_fire)
        alu.step(t, si_valid)
        # ctrl
        if st == "FETCH":
            st = "EXEC"
        elif st == "HOLD":                      # pre: BMS cho ALU va sampler ranh
            if not alu.busy and not sn.act:
                st = "FETCH"
        elif st == "EXEC":
            op = ins[0]
            if op in ("KINIT", "SEED"):          # SEED (D44) xong ngay o EXEC nhu KINIT
                pc, st = pc + 1, "FETCH"
            else:
                st = "WAIT"
                if op == "MOVEK":
                    mv = [ins[1][4 * k:4 * k + 4] for k in range(8)]
                elif op == "KIMM":
                    km = ins[1]
                elif op == "BMS":
                    sn.start()
                    alu.start()
                    bms_exec.append(t)
                    bms_cnt += 1
        elif st == "WAIT":
            if wait_ok:
                if ins[0] == "BMS":
                    bms_wait.append(t - bms_exec[-1])
                pc += 1
                st = "FETCH"
                nxt = prog[pc] if pc < len(prog) else None
                if cfg.pre and nxt is not None and nxt[0] == "BMS" and (alu.busy or sn.act):
                    st = "HOLD"
        t += 1
        if t > 10 ** 6:
            raise RuntimeError("treo")
    # khi pre: chu ky cho cua lenh BMS cuoi tinh toi luc ALU xong
    return {"total": t, "bms_wait": bms_wait}


# ------------------------------------------------------------------ rho tu vector
def rho_of(v):
    op = v.f[0]
    b = vecio.words_to_bytes(v.inw)
    if op == 0:
        return hashlib.sha3_512(b[:32] + b"\x04").digest()[:32], "kg"
    if op == 1:
        return b[1536:1568], "enc"
    return b[3072:3104], "enc"


def suite_bms(suite, cfg):
    """Tong WAIT cua BMS theo op (0, 1, 2) tren mot bo vector, so bai moi op."""
    tot, cnt, totals = {}, {}, {}
    for v in vecio.read_suite(suite):
        if v.f[1] != 0 or v.f[0] > 2:
            continue
        rho, order = rho_of(v)
        r = run(program(rho, order), cfg)
        op = v.f[0]
        tot[op] = tot.get(op, 0) + sum(r["bms_wait"])
        totals[op] = totals.get(op, 0) + r["total"]
        cnt[op] = cnt.get(op, 0) + 1
    return tot, totals, cnt


# so do RTL (+prof, tong WAIT cua BMS moi op, cong moi bai trong bo)
RTL = {"smoke": {0: 4409, 1: 4380, 2: 8791}}
# +prof chi in trung binh 1 chu so thap phan: so trung binh moi bai
RTL_AVG = {"basic": {0: 4431.1, 1: 4429.6, 2: 4442.7}}

CFGS = [
    ("RTL hien tai", Cfg()),
    ("Keccak 2 vong", Cfg(kr=2)),
    ("FIFO byte 12 B (chi doi dung luong)", Cfg(bbcap=12)),
    ("vat 64 bit (sampler giu nguyen)", Cfg(sqw=2, bbcap=12)),
    ("vat 64 bit, FIFO byte 16 B", Cfg(sqw=2, bbcap=16)),
    ("Keccak 2 vong + FIFO byte 12 B", Cfg(kr=2, bbcap=12)),
    ("2 vong + sampler 6 B + ALU 1 (vat 32)", Cfg(kr=2, g=2, bbcap=12, cfcap=12, cpw=1)),
    ("Keccak 3 vong + 64 + 6 B + ALU 1", Cfg(kr=3, sqw=2, g=2, bbcap=16, cfcap=12, cpw=1)),
    ("sqbuf + 64 + 6 B + ALU 1 (1 vong)", Cfg(sqbuf=True, sqw=2, g=2, bbcap=16, cfcap=12, cpw=1)),
    ("sampler 6 B (Keccak giu nguyen)", Cfg(g=2, bbcap=12, cfcap=12)),
    ("2 vong + sampler 6 B", Cfg(kr=2, g=2, bbcap=12, cfcap=12)),
    ("vat 64 bit + sampler 6 B", Cfg(sqw=2, g=2, bbcap=16, cfcap=12)),
    ("2 vong + 64 bit + sampler 6 B", Cfg(kr=2, sqw=2, g=2, bbcap=16, cfcap=12)),
    ("  + ALU 1 chu ky/word", Cfg(kr=2, sqw=2, g=2, bbcap=16, cfcap=12, cpw=1)),
    ("  + nap truoc", Cfg(kr=2, sqw=2, g=2, bbcap=16, cfcap=12, cpw=1, pre=True)),
    ("  + nap truoc, CF 32", Cfg(kr=2, sqw=2, g=2, bbcap=16, cfcap=32, cpw=1, pre=True)),
    ("nap truoc tren RTL hien tai", Cfg(pre=True)),
    ("nap truoc tren RTL, CF 32", Cfg(pre=True, cfcap=32)),
    ("lenh gop SEED tren RTL", Cfg(fused=True)),
    ("tat ca + lenh gop SEED", Cfg(kr=2, sqw=2, g=2, bbcap=16, cfcap=12, cpw=1, fused=True)),
    ("dem block vat (sqbuf) tren RTL", Cfg(sqbuf=True)),
]


def main():
    suites = ["smoke"] + sys.argv[1:]
    # 1. kiem mo hinh RTL
    ok = True
    for s in suites:
        tot, _, cnt = suite_bms(s, Cfg())
        ref = RTL.get(s)
        for op in sorted(tot):
            tag = ""
            if ref is not None:
                good = ref[op] == tot[op]
                ok &= good
                tag = f"RTL {ref[op]}  {'KHOP' if good else 'LECH'}"
            elif s in RTL_AVG:
                a = RTL_AVG[s][op]
                good = f"{tot[op] / cnt[op]:.1f}" == f"{a:.1f}"
                ok &= good
                tag = f"trung binh {tot[op] / cnt[op]:.2f}, RTL {a}  {'KHOP' if good else 'LECH'}"
            print(f"[{s}] op {op}: {cnt[op]} bai, tong WAIT BMS mo hinh = {tot[op]}  {tag}")
    if not ok:
        print("MO HINH LECH RTL")
        sys.exit(1)
    # 2. so sanh phuong an (tren bo cuoi cung trong danh sach)
    s = suites[-1]
    base_tot, base_all, cnt = suite_bms(s, Cfg())
    print(f"\nPhuong an, bo {s}: chu ky ca chuoi 16 da thuc (KINIT..BMS) trung binh moi phep")
    print(f"{'phuong an':38s} {'KeyGen':>8s} {'Encaps':>8s} {'Decaps':>8s} {'moi BMS':>8s} {'bot/phep':>9s}")
    for name, cfg in CFGS:
        _, allc, _ = suite_bms(s, cfg)
        avg = {op: allc[op] / cnt[op] for op in allc}
        per = sum(allc.values()) / sum(cnt.values()) / 16
        save = sum(base_all[op] - allc[op] for op in allc) / sum(cnt.values())
        print(f"{name:38s} {avg.get(0, 0):8.0f} {avg.get(1, 0):8.0f} {avg.get(2, 0):8.0f} {per:8.1f} {save:9.0f}")


if __name__ == "__main__":
    main()
