"""Mo hinh NTT/ALU theo chu ky (D26, P1.6; spec NTT/ALU muc 4, spec Ctrl/Mem muc A.1-A.2).

Mo phong tung chu ky: cong doc r0/r1, cong ghi w0/w1, ham chon bank, RAM doc dong bo
tre 1 chu ky (doc va ghi cung dia chi cung chu ky -> doc gia tri cu), do tre pipeline.
Moi lenh duoc tach thanh cac "job" (mot cap word, mot word...): job doc o cac chu ky
cua no, tinh ket qua, ghi o chu ky da dinh. Bo may chay tung chu ky va kiem:

  A1  moi gia tri ghi trong [0, q-1]
  A2/M1  hai cong doc (ghi) cung chu ky khong trung bank; moi cong toi da 1 lan/chu ky
  A3  khong doc mot word ma job phat truoc con chua ghi xong (doc du lieu cu)
  A5  done = chu ky sau lan ghi cuoi
  A7  BMS: word chi bat dau o chu ky si_valid; pipeline khong bao gio dung

Ket qua duoc so voi alu.py (muc chuc nang). Do tre la tham so: L_MM (0..3; RTL chot 3, D45; truoc do 2, D38),
cac do tre khac suy ra theo gia dinh ghi o docstring tung ham; P2.4 dat cung hang so.

    python model/alu_cycle.py     # tu kiem + bang so chu ky
"""
import random
import sys

import alu as F
from arith import Q, ZETA, INV128, mmul, madd, msub
from mem import PolyMem, bank, NWORD
from alu import ct, gs, ntt_len2_word, intt_len2_word, ntt_pairs, intt_pairs, NTT_LENS, INTT_LENS
from alu import basemul_word


class CycleError(AssertionError):
    pass


class Job:
    __slots__ = ("reads", "writes", "fn", "vals", "idx", "out")

    def __init__(self, reads, writes, fn):
        self.reads = reads          # [(t, port, slot, w)]
        self.writes = writes        # [(t, port, slot, w)]
        self.fn = fn                # fn(list gia tri doc theo thu tu reads) -> list data cho writes
        self.vals = []


class Engine:
    """Chay danh sach job tren bo nho theo chu ky."""

    def __init__(self, mem, name, trace=None):
        self.mem, self.name = mem, name
        self.trace = trace          # None hoac list: ghi (t, 'R'/'W', cong, slot, w, du lieu)

    def run(self, jobs, t0=0):
        rd_at, wr_at = {}, {}
        for j, job in enumerate(jobs):
            job.idx = j
            assert job.reads and job.writes
            last_rd = max(r[0] for r in job.reads)
            for t, *_ in job.writes:
                if t <= last_rd:
                    raise CycleError(f"{self.name}: job {j} ghi o {t} truoc khi doc xong ({last_rd})")
            for r in job.reads:
                rd_at.setdefault(r[0], []).append((job, r))
            for k, wr in enumerate(job.writes):
                wr_at.setdefault(wr[0], []).append((job, k, wr))
        # ghi chua commit: (slot, w) -> list (t_ghi, job.idx)
        pend = {}
        for job in jobs:
            for t, _, s, w in job.writes:
                pend.setdefault((s, w), []).append((t, job.idx))
        tend = max(wr_at)
        for t in range(min(rd_at), tend + 1):
            # ---- doc (thay bo nho da commit toi het chu ky t-1)
            ports, banks = set(), {}
            for job, (_, port, s, w) in rd_at.get(t, []):
                if port in ports:
                    raise CycleError(f"{self.name} t={t}: cong {port} dung 2 lan")
                ports.add(port)
                b = bank(s, w)
                if b in banks:
                    raise CycleError(f"{self.name} t={t}: 2 cong doc cung bank {b} "
                                     f"({banks[b]} va {(s, w)}) [A2/M1]")
                banks[b] = (s, w)
                for tw, jw in pend.get((s, w), []):
                    if jw < job.idx and tw >= t:
                        raise CycleError(f"{self.name} t={t}: doc slot {s} word {w} truoc khi job {jw} "
                                         f"ghi xong o t={tw} [A3]")
                job.vals.append(self.mem.rd(s, w))
                if self.trace is not None:
                    self.trace.append((t, "R", port, s, w, None))
                if len(job.vals) == len(job.reads):
                    job.out = job.fn(job.vals)
                    assert len(job.out) == len(job.writes)
            # ---- ghi (commit cuoi chu ky t)
            ports, banks = set(), {}
            for job, k, (_, port, s, w) in wr_at.get(t, []):
                if port in ports:
                    raise CycleError(f"{self.name} t={t}: cong {port} dung 2 lan")
                ports.add(port)
                b = bank(s, w)
                if b in banks:
                    raise CycleError(f"{self.name} t={t}: 2 cong ghi cung bank {b} [A2/M1]")
                banks[b] = (s, w)
                data = job.out[k]
                if not all(0 <= x < Q for x in data):
                    raise CycleError(f"{self.name}: ghi gia tri ngoai [0,q-1] [A1]")
                self.mem.wr(s, w, data)
                if self.trace is not None:
                    self.trace.append((t, "W", port, s, w, list(data)))
        return tend + 1 - t0                     # so chu ky tu lenh doc dau toi done [A5]


class CycleAlu:
    """Thay the alu.py trong core.Core; dem chu ky tung lenh.

    L_MM: do tre bo nhan mod q (0..3 tang thanh ghi).
    Gia dinh lich (can khop RTL P2.4):
      - Doc phat o t (lenh phat doc); RAM doc o t + RQ (RQ = 1: cong doc co thanh ghi, D47),
        du lieu ve o t + RQ + 1. Moi thoi diem duoi day tinh theo chu ky RAM doc.
      - Ghi: WQ = 1 (cong ghi co thanh ghi, D47) them 1 chu ky vao moi do tre doc -> ghi.
      - Butterfly (CT/GS/SCALE): ghi o t + 1 + L_MM  -> L_BF = L_MM + 2 (spec muc 4.3).
      - Tang sau phat doc dau tien o (doc cuoi tang truoc) + L_BF.
      - BaseMul: word bat dau o c0 (doc g, f), c0+1 doc dst (acc); cap p vao tang A o
        c0+1+p, tang A (P0,P1,P2) L_MM, thanh ghi, tang B (P3) L_MM, thanh ghi, cong/acc;
        ghi dst[w] o c0 + L_BMW, L_BMW = 4 + 2*L_MM.
      - BMS (D42, 8 lan): moi chu ky mot word (khi si_valid); hai cap cung vao tang A o c0+1;
        doc g qua r0 va dst cu (acc) qua r1 cung o c0 (dst, g PHAI khac parity, A4);
        ghi o c0 + L_BMW - 1.
      - ADD/SUB: ghi o (chu ky doc toan hang sau cung) + 1.
    """

    def __init__(self, L_MM=3, si_valid=None, RQ=1, WQ=1, r4=True, BQ=1):
        self.L_MM = L_MM
        self.r4 = r4                               # NTT/NTT^-1 radix-4 (D48, model/alu_r4.py)
        self.RQ, self.WQ = RQ, WQ                  # thanh ghi cong doc / cong ghi cua poly_alu (D47)
        self.L_BF = L_MM + 2 + WQ                  # doc RAM -> ghi RAM cua butterfly, +1 cho lan cho
        self.L_BMW = 4 + 2 * L_MM + WQ + BQ      # BQ = 1: thanh ghi toan hang BaseMul (D49)
        self.si_valid = si_valid or (lambda t: True)   # mau si_valid cho BMS
        self.log = []                                    # (lenh, so chu ky)
        self.trace = None                                # dat list de ghi vet (P2.4)

    # ---------------------------------------------------------------- NTT
    def _stage_jobs(self, s, t, pairs, mode):
        jobs = []
        for w, w2, z in pairs:
            def fn(v, z=z):
                r = [(ct if mode == "CT" else gs)(a, b, z) for a, b in zip(v[0], v[1])]
                return [[x[0] for x in r], [x[1] for x in r]]
            tw = t + self.L_BF - 1
            jobs.append(Job([(t, "r0", s, w), (t, "r1", s, w2)],
                            [(tw, "w0", s, w), (tw, "w1", s, w2)], fn))
            t += 1
        return jobs, t

    def _len2_jobs(self, s, t, inv):
        jobs = []
        for w0 in range(0, NWORD, 2):
            f = intt_len2_word if inv else ntt_len2_word
            tw = t + self.L_BF - 1
            jobs.append(Job([(t, "r0", s, w0), (t, "r1", s, w0 + 1)],
                            [(tw, "w0", s, w0), (tw, "w1", s, w0 + 1)],
                            lambda v, w0=w0, f=f: [f(v[0], w0), f(v[1], w0 + 1)]))
            t += 1
        return jobs, t

    def _r4(self):
        from alu_r4 import R4Alu
        a = R4Alu(L_MM=self.L_MM, RQ=self.RQ, WQ=self.WQ, X=1, scale2=True, rtl_gaps=True)
        a.log = self.log
        return a

    def alu_ntt(self, mem, s):
        if self.r4:
            a = self._r4()
            a.trace = self.trace
            a.alu_ntt(mem, s)
            self.log[-1] = self.log[-1][:2]
            return
        jobs, t = [], self.RQ
        for ln in NTT_LENS:
            j, t = self._stage_jobs(s, t, ntt_pairs(ln), "CT")
            jobs += j
            t += self.L_BF - 1                    # cho tang truoc ghi xong
        j, t = self._len2_jobs(s, t, inv=False)
        jobs += j
        self.log.append(("NTT", Engine(mem, trace=self.trace, name=f"NTT {s}").run(jobs)))

    def alu_intt(self, mem, s):
        if self.r4:
            a = self._r4()
            a.trace = self.trace
            a.alu_intt(mem, s)
            self.log[-1] = self.log[-1][:2]
            return
        jobs, t = self._len2_jobs(s, self.RQ, inv=True)
        t += self.L_BF - 1
        for ln in INTT_LENS:
            j, t = self._stage_jobs(s, t, intt_pairs(ln), "GS")
            jobs += j
            t += self.L_BF - 1
        for w in range(NWORD):                    # SCALE: 1 word/chu ky qua r0, w0
            tw = t + self.L_BF - 1
            jobs.append(Job([(t, "r0", s, w)], [(tw, "w0", s, w)],
                            lambda v: [[mmul(INV128, x) for x in v[0]]]))
            t += 1
        self.log.append(("INTT", Engine(mem, trace=self.trace, name=f"INTT {s}").run(jobs)))

    # ---------------------------------------------------------------- BaseMul
    def _bm_jobs(self, dst, g, acc, f_slot, f_words, starts):
        jobs = []
        for w, c0 in enumerate(starts):
            reads = [(c0, "r0", g, w)]
            if f_slot is not None:
                reads.append((c0, "r1", f_slot, w))
            if acc:
                reads.append((c0 + 1, "r0", dst, w))

            def fn(v, w=w):
                gw = v[0]
                fw = v[1] if f_slot is not None else f_words[w]
                h = basemul_word(fw, gw, w)
                if acc:
                    h = [madd(x, y) for x, y in zip(v[-1], h)]
                return [h]
            jobs.append(Job(reads, [(c0 + self.L_BMW, "w0", dst, w)], fn))
        return jobs

    def alu_bmm(self, mem, dst, f, g, acc):
        if bank(f, 0) == bank(g, 0):
            raise CycleError("BMM: f, g cung parity [A4]")
        starts = [self.RQ + 2 * w for w in range(NWORD)]
        n = Engine(mem, trace=self.trace, name=f"BMM {dst}").run(self._bm_jobs(dst, g, acc, f, None, starts))
        self.log.append(("BMM", n))

    def _bms_jobs(self, dst, g, acc, f_words, starts, check=True):
        if check and bank(dst, 0) == bank(g, 0):
            raise CycleError("BMS: dst, g cung parity [A4]")
        lag = 0
        jobs = []
        for w, c0 in enumerate(starts):
            reads = [(c0, "r0", g, w)]
            if acc:
                reads.append((c0 + lag, "r1", dst, w))

            def fn(v, w=w):
                h = basemul_word(f_words[w], v[0], w)
                if acc:
                    h = [madd(x, y) for x, y in zip(v[-1], h)]
                return [h]
            jobs.append(Job(reads, [(c0 + self.L_BMW - 1, "w0", dst, w)], fn))
        return jobs

    def alu_bms(self, mem, dst, f_words, g, acc):
        # Word w bat dau o chu ky dau tien >= (bat dau word truoc + 1) co si_valid = 1 (A7, D42).
        starts, t = [], 0
        for w in range(NWORD):
            guard = 0
            while not self.si_valid(t):
                t += 1
                guard += 1
                assert guard < 10000
            starts.append(t + self.RQ)
            t += 1
        n = Engine(mem, trace=self.trace, name=f"BMS {dst}").run(self._bms_jobs(dst, g, acc, f_words, starts))
        self.log.append(("BMS", n))

    # ---------------------------------------------------------------- ADD/SUB
    def alu_addsub(self, mem, d, a, b, sub):
        op = msub if sub else madd
        jobs, t = [], self.RQ
        same = bank(a, 0) == bank(b, 0)
        for w in range(NWORD):
            if same:                              # cung parity: doc tuan tu qua r0
                reads = [(t, "r0", a, w), (t + 1, "r0", b, w)]
                t += 2
            else:
                reads = [(t, "r0", a, w), (t, "r1", b, w)]
                t += 1
            jobs.append(Job(reads, [(reads[-1][0] + 1 + self.WQ, "w0", d, w)],
                            lambda v: [[op(x, y) for x, y in zip(v[0], v[1])]]))
        name = ("SUB" if sub else "ADD") + ("/cung" if same else "")
        self.log.append((name, Engine(mem, trace=self.trace, name=f"{name} {d}").run(jobs)))


# ===================================================================== tu kiem
def rand_poly(rng, edge=False):
    if edge:
        return [rng.choice((0, 1, Q - 1, Q - 2, Q // 2)) for _ in range(256)]
    return [rng.randrange(Q) for _ in range(256)]


def load(mem, slot, p):
    mem.m[slot] = list(p)


def compare(name, mf, mc):
    if mf.m != mc.m:
        raise CycleError(f"{name}: ket qua theo chu ky khac muc chuc nang")


def selftest(L_MM, rng, ntrial=6):
    """So CycleAlu voi alu.py tren da thuc ngau nhien va bien, moi lenh, nhieu cap slot."""
    counts = {}
    for trial in range(ntrial):
        edge = trial % 3 == 2
        mf, mc = PolyMem(), PolyMem()
        for s in range(16):
            p = rand_poly(rng, edge)
            load(mf, s, p)
            load(mc, s, p)
        pat = [True] if trial == 0 else [rng.random() < 0.35 for _ in range(4096)]
        ca = CycleAlu(L_MM, si_valid=(lambda t, pat=pat: pat[t % len(pat)]))
        cases = []
        for s in range(16):
            cases.append(("NTT", s))
            cases.append(("INTT", s))
        for (dst, f, g) in [(11, 0, 1), (0, 9, 1), (8, 3, 4), (2, 15, 7)]:
            for acc in (0, 1):
                cases.append(("BMM", dst, f, g, acc))
        for (dst, g) in [(11, 0), (0, 1), (8, 3), (2, 15)]:           # BMS: dst, g khac parity
            for acc in (0, 1):
                cases.append(("BMS", dst, g, acc))
        for (d, a, b) in [(0, 0, 8), (8, 8, 11), (3, 1, 2), (5, 6, 9), (12, 12, 12)]:
            cases.append(("ADD", d, a, b))
            cases.append(("SUB", d, a, b))
        for c in cases:
            if c[0] == "NTT":
                F.alu_ntt(mf, c[1]); ca.alu_ntt(mc, c[1])
            elif c[0] == "INTT":
                F.alu_intt(mf, c[1]); ca.alu_intt(mc, c[1])
            elif c[0] == "BMM":
                F.alu_bmm(mf, *c[1:]); ca.alu_bmm(mc, *c[1:])
            elif c[0] == "BMS":
                fw = [[rng.randrange(Q) for _ in range(4)] for _ in range(64)]
                F.alu_bms(mf, c[1], fw, c[2], c[3]); ca.alu_bms(mc, c[1], fw, c[2], c[3])
            else:
                F.alu_addsub(mf, *c[1:], sub=c[0] == "SUB"); ca.alu_addsub(mc, *c[1:], sub=c[0] == "SUB")
            compare(f"L_MM={L_MM} {c}", mf, mc)
        for name, n in ca.log:
            if trial == 0 or name != "BMS":
                counts.setdefault(name, set()).add(n)
    return counts


def inject_checks():
    """Lich sai co y phai bi bat."""
    caught = []
    rng = random.Random(1)

    class NoWait(CycleAlu):                      # khong cho giua cac tang NTT
        def alu_ntt(self, mem, s):
            jobs, t = [], 0
            for ln in NTT_LENS:
                j, t = self._stage_jobs(s, t, ntt_pairs(ln), "CT")
                jobs += j
            self.log.append(("NTT", Engine(mem, "NTT-nowait").run(jobs)))

    class SameBank(CycleAlu):                    # SCALE doc 2 word cung bank / chu ky
        def alu_addsub(self, mem, d, a, b, sub):
            jobs = [Job([(w, "r0", a, w), (w, "r1", b, w)], [(w + 1, "w0", d, w)],
                        lambda v: [[madd(x, y) for x, y in zip(v[0], v[1])]]) for w in range(64)]
            Engine(mem, "ADD-cungbank").run(jobs)

    class SameParity(CycleAlu):                  # BMS dst, g cung parity: doc cung bank
        def alu_bms(self, mem, dst, fw, g, acc):
            Engine(mem, "BMS-cungparity").run(self._bms_jobs(dst, g, acc, fw, list(range(64)), check=False))

    for cls, L, call in [(NoWait, 16, lambda a, m: a.alu_ntt(m, 0)),
                         (SameBank, 1, lambda a, m: a.alu_addsub(m, 2, 1, 7, False)),
                         (SameParity, 2, lambda a, m: a.alu_bms(m, 0, [[1, 2, 3, 4]] * 64, 3, 1))]:
        m = PolyMem()
        for s in range(16):
            load(m, s, rand_poly(rng))
        try:
            call(cls(L), m)
            caught.append((f"{cls.__name__} (L_MM={L})", None))
        except CycleError as e:
            caught.append((f"{cls.__name__} (L_MM={L})", str(e)[:90]))
    return caught


def main(argv):
    rng = random.Random(2026)
    print("Tu kiem CycleAlu so voi alu.py (NTT, INTT moi slot; BMM, BMS acc 0/1; ADD, SUB khac/cung parity)")
    table = {}
    for L in (0, 1, 2, 3):
        table[L] = selftest(L, rng)
        print(f"  L_MM = {L}: khop")
    print("\nSo chu ky moi lenh (tu doc dau toi done; BMS khi si_valid luon = 1):")
    names = ["NTT", "INTT", "BMM", "BMS", "ADD", "SUB", "SUB/cung"]
    print("  " + "L_MM".ljust(6) + "".join(n.rjust(10) for n in names))
    for L in (0, 1, 2, 3):
        row = []
        for n in names:
            v = table[L].get(n, set())
            row.append("/".join(map(str, sorted(v))) if v else "-")
        print("  " + str(L).ljust(6) + "".join(x.rjust(10) for x in row))
    print("\nLich sai co y (phai bi bat):")
    bad = 0
    for name, msg in inject_checks():
        print(f"  {name}: {msg or 'KHONG BAT'}")
        bad += msg is None
    # Quan sat: lich phat doc tu word thap len cao, nen bo cho giua cac tang van dung
    # khi L_BF nho (word ghi cuoi cua tang truoc duoc tang sau doc muon). Spec giu cho.
    for L in (0, 1, 2, 3):
        m1, m2 = PolyMem(), PolyMem()
        p = rand_poly(rng)
        load(m1, 0, p)
        load(m2, 0, p)
        F.alu_ntt(m1, 0)
        jobs, t = [], 0
        a = CycleAlu(L)
        for ln in NTT_LENS:
            j, t = a._stage_jobs(0, t, ntt_pairs(ln), "CT")
            jobs += j
        j, t = a._len2_jobs(0, t, inv=False)
        n = Engine(m2, "NTT-khongcho").run(jobs + j)
        print(f"  (quan sat) NTT khong cho giua tang, L_MM={L}: "
              f"{'dung' if m1.m == m2.m else 'SAI'}, {n} chu ky")
    if "--core" in argv:
        bad += run_core(int(argv[argv.index("--core") + 1]))
    return 1 if bad else 0


RTL_L_MM = 3     # gia tri RTL (mk_pkg::L_MM), D45


def run_core(ncase):
    """Chay core (microcode that) voi CycleAlu tren ACVP; si_valid ngau nhien cho BMS."""
    from asm import assemble
    from core import Core
    import sources
    prog, entry, _ = assemble()
    rng = random.Random(7)
    pat = [rng.random() < 0.6 for _ in range(1000)]
    cases = (list(sources.acvp_keygen())[:ncase] + list(sources.acvp_encapdecap("encapsulation"))[:ncase]
             + list(sources.acvp_encapdecap("decapsulation"))[:ncase])
    bad = 0
    print(f"\nCore voi CycleAlu (L_MM = {RTL_L_MM}, D45), {len(cases)} bai ACVP:")
    for rnd in (False, True):
        ok, tot = 0, {}
        for c in cases:
            ca = CycleAlu(RTL_L_MM, si_valid=(lambda t: pat[t % len(pat)]) if rnd else None)
            ok += Core(prog, entry, alu=ca).run(c.op, c.inp) == (c.status, c.out)
            s = tot.setdefault(c.op, [0, 0])
            s[0] += sum(n for _, n in ca.log)
            s[1] += 1
        avg = ", ".join(f"op{op} {v[0] // v[1]}" for op, v in sorted(tot.items()))
        print(f"  si_valid {'ngau nhien 60%' if rnd else 'luon 1'}: {ok}/{len(cases)} khop; "
              f"tong chu ky ALU trung binh: {avg}")
        bad += ok != len(cases)
    return bad


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
