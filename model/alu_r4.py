"""Mo hinh chu ky NTT / NTT^-1 radix-4 (gop 2 tang mot luot) cho poly_alu (buoc 2, ke hoach OPT4).

Dung lai Engine cua alu_cycle.py (kiem bank, cong, A1, A3, ket qua so voi alu.py).

Mot luot gop hai tang (NTT: len L roi L/2; INTT: len L roi 2L), D = buoc word cua tang lon,
e = D/2. Nhom bon word q0 = w, q1 = w+e, q2 = w+D, q3 = w+D+e (w chay nua thap cua nua thap
moi khoi). Bank = parity(slot) ^ parity(w) nen moi cap duoi day khac bank:
  NTT : doc (q0,q2) o c, (q1,q3) o c+1; tang 1 (len L) cap (q0,q2), (q1,q3) zeta z1;
        tang 2 (len L/2) cap (q0,q1) zeta z2, (q2,q3) zeta z3; ghi (q0,q1) roi (q2,q3).
  INTT: doc (q0,q1) o c, (q2,q3) o c+1; tang 1 (len L/2... nho) cap (q0,q1) z2, (q2,q3) z3;
        tang 2 cap (q0,q2), (q1,q3) z1; ghi (q0,q2) roi (q1,q3).
Phan cung: 4 bf_unit cho tang 1 (lan 0..3), 4 cho tang 2 (lan 4..7), moi chu ky 2 word vao,
2 word ra. Do tre (tinh theo chu ky RAM doc, nhu alu_cycle.py):
  du lieu ve c+1 -> tang 1 vao c+1, ra c+1+L -> (X thanh ghi giua hai tang) ->
  tang 2 cap dau vao c+2+L+X, ra c+2+2L+X -> ghi RAM o c+2+2L+X+WQ (cap sau +1).
Luot don (len 2 cua NTT, len 2 cua INTT) va SCALE dung lich radix-2 cu; SCALE co the 2 word/chu ky.
Khoang cho giua hai luot: nho nhat sao cho khong doc word chua ghi xong (tinh truc tiep).

    python model/alu_r4.py
"""
import random
import sys

import alu as F
from arith import ZETA, INV128, mmul, madd, msub, Q
from alu import ct, gs, ntt_len2_word, intt_len2_word
from alu_cycle import Engine, Job, CycleError, rand_poly, load, compare
from mem import PolyMem, bank, NWORD


class R4Alu:
    def __init__(self, L_MM=3, RQ=1, WQ=1, X=0, scale2=True, plan=None, order="nat", rtl_gaps=False):
        self.L, self.RQ, self.WQ, self.X = L_MM, RQ, WQ, X
        self.rtl_gaps = rtl_gaps     # kiem khoang cho nho nhat = cong thuc RTL (D48)
        self.trace = None
        self.scale2 = scale2
        self.order = order
        # plan: danh sach luot cua NTT, moi luot la tuple len (1 hoac 2 tang)
        self.plan = plan or [(128, 64), (32, 16), (8, 4), (2,)]
        self.log = []

    # ------------------------------------------------------------ do tre
    def w_r2(self):              # radix-2: doc RAM c -> ghi RAM
        return 1 + self.L + self.WQ

    def w_r4(self):              # radix-4: doc RAM c (cap dau) -> ghi RAM cap dau
        return 2 + 2 * self.L + self.X + self.WQ

    # ------------------------------------------------------------ tao job cho mot luot
    def _quads(self, Lbig, inv):
        """(q0, q1, q2, q3, z1, z2, z3); NTT: Lbig la len lon; INTT: Lbig la len lon (tang 2)."""
        D = Lbig // 4
        e = D // 2
        out = []
        for b in range(128 // Lbig):
            if inv:
                z1 = ZETA[256 // Lbig - 1 - b]
                z2 = ZETA[512 // Lbig - 1 - 2 * b]
                z3 = ZETA[512 // Lbig - 2 - 2 * b]
            else:
                z1 = ZETA[128 // Lbig + b]
                z2 = ZETA[256 // Lbig + 2 * b]
                z3 = ZETA[256 // Lbig + 2 * b + 1]
            for w in range(b * 2 * D, b * 2 * D + e):
                out.append((w, w + e, w + D, w + D + e, z1, z2, z3))
        return out

    def _r4_jobs(self, s, t, Lbig, inv):
        jobs = []
        quads = self._quads(Lbig, inv)
        if self.order == "rev":
            quads = quads[::-1]
        W = self.w_r4()
        for q0, q1, q2, q3, z1, z2, z3 in quads:
            if not inv:
                reads = [(t, "r0", s, q0), (t, "r1", s, q2), (t + 1, "r0", s, q1), (t + 1, "r1", s, q3)]
                writes = [(t + W, "w0", s, q0), (t + W, "w1", s, q1),
                          (t + W + 1, "w0", s, q2), (t + W + 1, "w1", s, q3)]

                def fn(v, z1=z1, z2=z2, z3=z3):
                    A, C, B, Dd = v                     # q0, q2, q1, q3
                    r1 = [ct(a, c, z1) for a, c in zip(A, C)]   # (q0', q2')
                    r2 = [ct(b, d, z1) for b, d in zip(B, Dd)]  # (q1', q3')
                    s0 = [ct(x[0], y[0], z2) for x, y in zip(r1, r2)]   # (q0'', q1'')
                    s1 = [ct(x[1], y[1], z3) for x, y in zip(r1, r2)]   # (q2'', q3'')
                    return [[u[0] for u in s0], [u[1] for u in s0], [u[0] for u in s1], [u[1] for u in s1]]
            else:
                reads = [(t, "r0", s, q0), (t, "r1", s, q1), (t + 1, "r0", s, q2), (t + 1, "r1", s, q3)]
                writes = [(t + W, "w0", s, q0), (t + W, "w1", s, q2),
                          (t + W + 1, "w0", s, q1), (t + W + 1, "w1", s, q3)]

                def fn(v, z1=z1, z2=z2, z3=z3):
                    A, B, C, Dd = v                     # q0, q1, q2, q3
                    r1 = [gs(a, b, z2) for a, b in zip(A, B)]   # (q0', q1')
                    r2 = [gs(c, d, z3) for c, d in zip(C, Dd)]  # (q2', q3')
                    s0 = [gs(x[0], y[0], z1) for x, y in zip(r1, r2)]   # (q0'', q2'')
                    s1 = [gs(x[1], y[1], z1) for x, y in zip(r1, r2)]   # (q1'', q3'')
                    return [[u[0] for u in s0], [u[1] for u in s0], [u[0] for u in s1], [u[1] for u in s1]]
            jobs.append(Job(reads, writes, fn))
            t += 2
        return jobs, t

    def _r2_jobs(self, s, t, ln, inv):
        jobs = []
        W = self.w_r2()
        pairs = (F.intt_pairs if inv else F.ntt_pairs)(ln)
        for w, w2, z in pairs:
            def fn(v, z=z):
                r = [(gs if inv else ct)(a, b, z) for a, b in zip(v[0], v[1])]
                return [[x[0] for x in r], [x[1] for x in r]]
            jobs.append(Job([(t, "r0", s, w), (t, "r1", s, w2)],
                            [(t + W, "w0", s, w), (t + W, "w1", s, w2)], fn))
            t += 1
        return jobs, t

    def _len2_jobs(self, s, t, inv):
        jobs = []
        W = self.w_r2()
        f = intt_len2_word if inv else ntt_len2_word
        for w0 in range(0, NWORD, 2):
            jobs.append(Job([(t, "r0", s, w0), (t, "r1", s, w0 + 1)],
                            [(t + W, "w0", s, w0), (t + W, "w1", s, w0 + 1)],
                            lambda v, w0=w0, f=f: [f(v[0], w0), f(v[1], w0 + 1)]))
            t += 1
        return jobs, t

    def _scale_jobs(self, s, t):
        jobs = []
        W = self.w_r2()
        if self.scale2:
            for w0 in range(0, NWORD, 2):
                jobs.append(Job([(t, "r0", s, w0), (t, "r1", s, w0 + 1)],
                                [(t + W, "w0", s, w0), (t + W, "w1", s, w0 + 1)],
                                lambda v: [[mmul(INV128, x) for x in v[0]], [mmul(INV128, x) for x in v[1]]]))
                t += 1
        else:
            for w in range(NWORD):
                jobs.append(Job([(t, "r0", s, w)], [(t + W, "w0", s, w)],
                                lambda v: [[mmul(INV128, x) for x in v[0]]]))
                t += 1
        return jobs, t

    # ------------------------------------------------------------ ghep cac luot, cho toi thieu
    @staticmethod
    def _shift(jobs, dt):
        for j in jobs:
            j.reads = [(t + dt, *r) for t, *r in j.reads]
            j.writes = [(t + dt, *r) for t, *r in j.writes]

    def _chain(self, makers):
        """makers: list ham(t) -> (jobs, t_end). Moi luot bat dau som nhat co the (A3)."""
        all_jobs, last_wr, t = [], {}, self.RQ
        gaps = []
        for mk in makers:
            jobs, _ = mk(0)
            # thoi diem bat dau T nho nhat: moi lan doc (T + dt) > lan ghi cuoi cua word do
            need = 0
            for j in jobs:
                for dt, _, s, w in j.reads:
                    if (s, w) in last_wr:
                        need = max(need, last_wr[(s, w)] + 1 - dt)
            # cong ghi: lan ghi som nhat cua luot nay sau lan ghi cuoi cua luot truoc
            if last_wr:
                wmin = min(r[0] for j in jobs for r in j.writes)
                need = max(need, max(last_wr.values()) + 1 - wmin)
            T = max(t, need)
            gaps.append(T - t)
            self._shift(jobs, T)
            for j in jobs:
                for tw, _, s, w in j.writes:
                    last_wr[(s, w)] = max(last_wr.get((s, w), -1), tw)
            t = max(r[0] for j in jobs for r in j.reads) + 1
            all_jobs += jobs
        return all_jobs, gaps

    def _makers(self, s, inv):
        mk = []
        plan = self.plan if not inv else [tuple(reversed(p)) for p in reversed(self.plan)]
        for p in plan:
            if p == (2,):
                mk.append(lambda t, s=s: self._len2_jobs(s, t, inv))
            elif len(p) == 1:
                mk.append(lambda t, s=s, ln=p[0]: self._r2_jobs(s, t, ln, inv))
            else:
                big = max(p)
                if min(p) == 2:
                    raise ValueError("gop len 2 chua mo hinh")
                mk.append(lambda t, s=s, big=big: self._r4_jobs(s, t, big, inv))
        if inv:
            mk.append(lambda t, s=s: self._scale_jobs(s, t))
        return mk

    def rtl_gap_list(self, inv):
        """Cho truoc moi luot theo RTL (plan A, X = 1): R4 -> R4 0, rieng 128 <-> 32 max(0, 2L - 4);
        R4 -> LEN2/SCALE L + 2; luot dau 0."""
        g44 = max(0, 2 * self.L - 4)
        if not inv:
            return [0, g44, 0, self.L + 2]
        return [0, 0, 0, g44, self.L + 2]

    def _check_gaps(self, gaps, inv):
        if self.rtl_gaps and gaps != self.rtl_gap_list(inv):
            raise CycleError(f"cho nho nhat {gaps} khac cong thuc RTL {self.rtl_gap_list(inv)}")

    def alu_ntt(self, mem, s):
        jobs, gaps = self._chain(self._makers(s, False))
        self._check_gaps(gaps, False)
        n = Engine(mem, trace=self.trace, name=f"NTT4 {s}").run(jobs)
        self.log.append(("NTT", n, gaps))
        return n

    def alu_intt(self, mem, s):
        jobs, gaps = self._chain(self._makers(s, True))
        self._check_gaps(gaps, True)
        n = Engine(mem, trace=self.trace, name=f"INTT4 {s}").run(jobs)
        self.log.append(("INTT", n, gaps))
        return n


def check(alu, rng, ntrial=4):
    for trial in range(ntrial):
        mf, mc = PolyMem(), PolyMem()
        for s in range(16):
            p = rand_poly(rng, trial % 2 == 1)
            load(mf, s, p)
            load(mc, s, p)
        for s in range(16):
            F.alu_ntt(mf, s); alu.alu_ntt(mc, s)
            compare(f"NTT {s}", mf, mc)
            F.alu_intt(mf, s); alu.alu_intt(mc, s)
            compare(f"INTT {s}", mf, mc)


def main(argv):
    rng = random.Random(4)
    plans = {
        "A: (128,64)(32,16)(8,4) len2": [(128, 64), (32, 16), (8, 4), (2,)],
        "B: 128 (64,32)(16,8)(4) len2": [(128,), (64, 32), (16, 8), (4,), (2,)],
        "C: (128,64)(32,16) 8 4 len2": [(128, 64), (32, 16), (8,), (4,), (2,)],
    }
    print("Radix-4 (L_MM = 3, RQ = WQ = 1). So voi alu.py tren 16 slot x 4 lan, NTT va INTT.")
    print("RTL hien tai (radix-2, D47): NTT 260, INTT 329 chu ky.\n")
    print(f"  {'ke hoach':34} {'X':>2} {'scale':>6} {'order':>6} {'NTT':>5} {'INTT':>5}  cho NTT / INTT")
    for name, plan in plans.items():
        for X in (0, 1):
            for sc in (True, False):
                for order in ("nat",):
                    a = R4Alu(X=X, scale2=sc, plan=plan, order=order)
                    check(a, rng, 1)
                    m = PolyMem()
                    for s in range(16):
                        load(m, s, rand_poly(rng))
                    a.log.clear()
                    a.alu_ntt(m, 0); a.alu_intt(m, 1)
                    (_, nn, gn), (_, ni, gi) = a.log
                    print(f"  {name:34} {X:>2} {('2w' if sc else '1w'):>6} {order:>6} {nn:>5} {ni:>5}  {gn} / {gi}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
