#!/usr/bin/env python3
"""
Generate a cycle-by-cycle stimulus for the SAGE-IC top level plus the exact
expected results from the Python reference model (sage_model.py).

Outputs (in --out):
  stim.hex      word 0 = number of beats, then one 33-bit beat per word:
                [23:0] RGB, 24 valid, 25 SOF, 26 EOL, 27 EOF, 28 abort,
                29 rule_sel, 30 emergency_stop, 31 external_fault, 32 fault_clear
  expect.hex    word 0 = number of frame results, then 12 words per result:
                valid, err_code, score0..3, count0..3, event_mask, high_mask
  scenario.txt  human-readable list of what each frame is supposed to test

Usage:  python3 gen_vectors.py --out build/vec [--seed N] [--quick]
"""
import argparse
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sage_model as M  # noqa: E402

HDR = __doc__


class Scenario:
    def __init__(self, seed):
        self.rng = random.Random(seed)
        self.beats = []
        self.notes = []
        self.rule = M.RULE_B
        self.fault_pins = dict(estop=0, ext_fault=0, fault_clear=0)
        self._build_pools()

    # ---------------------------------------------------------- colour pools
    def _build_pools(self):
        """Colours each rule flags / does not flag, incl. exact-boundary colours."""
        rng = self.rng
        self.hit = {M.RULE_A: [], M.RULE_B: []}
        self.miss = {M.RULE_A: [], M.RULE_B: []}
        # boundary colours (one LSB either side of every threshold)
        bnd = []
        for dr in (-1, 0, 1):
            for dg in (-1, 0, 1):
                for db in (-1, 0, 1):
                    bnd.append((M.A_Y_R_MIN + dr, M.A_Y_G_MIN + dg, M.A_Y_B_MAX + db))
                    bnd.append((M.A_BR_R_MIN + dr, M.A_BR_R_MIN - 1 + dg, 20 + db))
                    bnd.append((160 + dr, M.A_BR_G_MAX + dg, 100 + db))
                    bnd.append((M.B_TR + dr, M.B_TR - M.B_DELTA_RG + dg, 30 + db))
                    bnd.append((200 + dr, 200 - M.B_DELTA_RG + dg, db + 1))
        bnd += [(255, 255 - M.B_DELTA_RG + 1, 0), (255, 231, 0), (255, 230, 0),
                (0, 0, 0), (255, 255, 255), (255, 0, 0), (0, 255, 0), (0, 0, 255)]
        cols = [tuple(max(0, min(255, c)) for c in t) for t in bnd]
        cols += [(rng.randrange(256), rng.randrange(256), rng.randrange(256))
                 for _ in range(6000)]
        for c in cols:
            for rule in (M.RULE_A, M.RULE_B):
                (self.hit if M.damage_pixel(*c, rule) else self.miss)[rule].append(c)

    # ---------------------------------------------------------- beat helpers
    def _beat(self, **kw):
        b = M.Beat(rule_sel=self.rule, **self.fault_pins)
        for k, v in kw.items():
            setattr(b, k, v)
        self.beats.append(b)

    def idle(self, n):
        for _ in range(n):
            self._beat()

    def set_rule(self, rule):
        self.rule = rule
        self.idle(4)       # >= 3 beats before the next SOF (rule_sel synchroniser)

    def frame_pixels(self, damage_counts, rule):
        """Return 16384 RGB tuples with exactly damage_counts[z] flagged pixels per zone."""
        px = [None] * (M.W * M.H)
        for z in range(4):
            x0, y0 = (z & 1) * 64, (z >> 1) * 64
            idxs = [(y0 + yy) * M.W + (x0 + xx) for yy in range(64) for xx in range(64)]
            dmg = set(self.rng.sample(idxs, damage_counts[z]))
            for i in idxs:
                pool = self.hit[rule] if i in dmg else self.miss[rule]
                px[i] = self.rng.choice(pool)
        return px

    def frame(self, damage_counts, note, stall_prob=0.0, cut=None, gap=8, rule_flip_at=None):
        """Emit one frame. cut = (kind, position) creates a defective frame.
        rule_flip_at = pixel index at which the rule_sel PIN changes mid-frame
        (the hardware must keep using the rule latched at SOF until the next frame)."""
        px = self.frame_pixels(damage_counts, self.rule)
        n = M.W * M.H
        self.notes.append(note)
        for i in range(n):
            x, y = i % M.W, i // M.W
            sof, eol, eof = int(i == 0), int(x == M.W - 1), int(i == n - 1)
            if cut is not None:
                kind, pos = cut
                if i == pos:
                    if kind == "abort":
                        self._beat(abort=1)
                        break
                    if kind == "truncate":         # stop here; caller sends next SOF
                        break
                    if kind == "eol_missing":
                        eol = 0
                    if kind == "eol_early":
                        eol = 1
                    if kind == "eof_early":
                        eol, eof = 1, 1
                    if kind == "eof_missing":
                        eof = 0
            if rule_flip_at is not None and i == rule_flip_at:
                self.rule ^= 1
            while stall_prob and self.rng.random() < stall_prob:
                self._beat()                     # pixel_valid = 0 stall
            self._beat(valid=1, sof=sof, eol=eol, eof=eof, rgb=px[i])
        if cut is not None and cut[0] == "eof_missing":
            # source thinks the frame is longer: send one more (stray) row
            for x in range(M.W):
                self._beat(valid=1, eol=int(x == M.W - 1), eof=int(x == M.W - 1),
                           rgb=self.rng.choice(self.miss[self.rule]))
        self.idle(gap)

    def stray(self, n, note):
        self.notes.append(note)
        for _ in range(n):
            self._beat(valid=1, rgb=self.rng.choice(self.hit[self.rule]))
        self.idle(8)

    def fault_pulse(self, pin, note, clear_while_active=False):
        """Assert a fault pin, release, then clear. Kept well away from frame ends."""
        self.notes.append(note)
        self.idle(30)
        self.fault_pins[pin] = 1
        self.idle(12)
        if clear_while_active:                       # must be ignored
            self.fault_pins["fault_clear"] = 1
            self.idle(6)
            self.fault_pins["fault_clear"] = 0
            self.idle(6)
        self.fault_pins[pin] = 0
        self.idle(12)
        self.fault_pins["fault_clear"] = 1
        self.idle(6)
        self.fault_pins["fault_clear"] = 0
        self.idle(30)


def build(seed, quick):
    s = Scenario(seed)
    rng = s.rng
    s.idle(6)
    s.stray(3, "STRAY pixels before any SOF (camera already streaming at reset)")

    # Score boundaries (rule B): 99/100, 179/180 then 101/181/0/255
    s.frame([1606, 1607, 2891, 2892], "score boundaries 99,100,179,180")
    s.frame([1623, 2908, 0, 4096], "score boundaries 101,181,0,255")
    s.frame([1623, 2908, 0, 4096], "zone0 MED, zone1 HIGH -> 3rd frame fires", gap=0)
    s.frame([1607, 4096, 0, 0], "back-to-back (gap 0); z0 MED, z1 HIGH confirm", gap=0)
    s.frame([2892, 4096, 1606, 0], "sustained: z0 now HIGH, z1 HIGH; z2 just below")
    s.frame([0, 4096, 1607, 1607], "z0 NORMAL resets; z1 sustained")
    # protocol errors -- each must reset every streak
    s.frame([4096] * 4, "ABORT mid-frame", cut=("abort", 5000))
    s.frame([4096] * 4, "TRUNCATED then new SOF (SOF_EARLY)", cut=("truncate", 9000), gap=0)
    s.frame([4096] * 4, "first good frame after truncation (resync)")
    s.frame([4096] * 4, "streak 2")
    s.frame([4096] * 4, "EOL missing on row 3", cut=("eol_missing", 3 * 128 + 127))
    s.frame([4096] * 4, "EOL early on row 10", cut=("eol_early", 10 * 128 + 50))
    s.frame([4096] * 4, "EOF early (too few pixels)", cut=("eof_early", 60 * 128 + 127))
    s.frame([4096] * 4, "EOF missing + extra row (too many pixels)", cut=("eof_missing", 128 * 128 - 1))
    s.frame([3000, 3000, 3000, 3000], "streak 1 after errors")
    s.stray(2, "STRAY pixels after a good frame")
    s.frame([3000, 3000, 3000, 3000], "streak restarts at 1")
    s.frame([3000, 3000, 3000, 3000], "streak 2", stall_prob=0.05)
    s.frame([3000, 1700, 3000, 100], "streak 3 -> fire (with stalls)", stall_prob=0.02)
    # faults
    s.fault_pulse("estop", "E-STOP pulse + clear between frames (resets streaks)")
    s.frame([3000, 3000, 0, 0], "after e-stop: streak 1")
    s.frame([3000, 3000, 0, 0], "streak 2")
    s.fault_pulse("ext_fault", "EXTERNAL FAULT + clear-while-active (ignored) + clear",
                  clear_while_active=True)
    s.frame([3000, 3000, 0, 0], "after ext fault: streak 1")
    s.frame([3000, 3000, 0, 0], "streak 2")
    s.frame([3000, 3000, 0, 0], "streak 3 -> fire")
    # rule A
    s.set_rule(M.RULE_A)
    for k in range(3):
        s.frame([1700, 0, 2900, 4096], f"RULE A frame {k + 1}")
    s.frame([1700, 0, 2900, 4096], "rule_sel pin flips A->B mid-frame: frame stays rule A",
            rule_flip_at=7000)
    s.idle(4)
    s.frame([1700, 0, 2900, 4096], "first frame after flip uses rule B")
    s.frame([0, 0, 0, 0], "rule B, clean")
    if not quick:
        for k in range(10):
            d = [rng.choice([0, rng.randrange(4097), 1606, 1607, 2891, 2892, 4096])
                 for _ in range(4)]
            if rng.random() < 0.3:
                s.set_rule(rng.choice([M.RULE_A, M.RULE_B]))
            s.frame(d, f"random frame {k}", stall_prob=rng.choice([0, 0, 0.01, 0.1]),
                    gap=rng.choice([0, 1, 3, 20]))
    s.idle(40)
    return s


def run_model(s):
    """Feed the beats through the protocol + controller models."""
    proto = M.ProtocolModel()
    ctrl = M.ControllerModel()
    results = []
    fault_prev = 0
    fault_latched = 0
    clr_prev = 0
    change_beats = []
    for i, bt in enumerate(s.beats):
        f_now = bt.estop | bt.ext_fault
        if f_now and not fault_latched:
            fault_latched = 1
            ctrl.reset()
        if fault_latched and not f_now and bt.fault_clear and not clr_prev:
            fault_latched = 0
        if f_now != fault_prev:
            change_beats.append(i)
        fault_prev, clr_prev = f_now, bt.fault_clear
        for r in proto.step(bt, i):
            if fault_latched:
                raise SystemExit("scenario error: frame result during a fault")
            if r.valid:
                r.evt, r.high = ctrl.valid_frame(r.scores)
            else:
                ctrl.invalid_frame()
                r.evt, r.high = 0, 0
            results.append(r)
    # keep fault edges well away from frame decisions (synchroniser latency)
    for r in results:
        for c in change_beats:
            assert abs(r.beat_index - c) > 10, "fault edge too close to a frame end"
    return results


def main():
    ap = argparse.ArgumentParser(description=HDR, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", required=True)
    ap.add_argument("--seed", type=int, default=2026)
    ap.add_argument("--quick", action="store_true")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    s = build(a.seed, a.quick)
    res = run_model(s)
    with open(os.path.join(a.out, "stim.hex"), "w") as f:
        f.write(f"{len(s.beats):09x}\n")
        for b in s.beats:
            f.write(f"{b.pack():09x}\n")
    with open(os.path.join(a.out, "expect.hex"), "w") as f:
        f.write(f"{len(res):x}\n")
        for r in res:
            words = [int(r.valid), r.err_code] + r.scores + r.counts + [r.evt, r.high]
            f.write(" ".join(f"{w:x}" for w in words) + "\n")
    with open(os.path.join(a.out, "scenario.txt"), "w") as f:
        for n in s.notes:
            f.write(n + "\n")
        f.write("\nExpected frame results:\n")
        for k, r in enumerate(res):
            if r.valid:
                f.write(f"{k:3d} VALID  scores={r.scores} counts={r.counts} "
                        f"events={r.evt:04b} high={r.high:04b}\n")
            else:
                f.write(f"{k:3d} REJECT {M.ERR_NAMES[r.err_code]}\n")
    nv = sum(r.valid for r in res)
    ne = sum(bin(r.evt).count("1") for r in res)
    print(f"gen_vectors: {len(s.beats)} beats, {len(res)} frame results "
          f"({nv} valid, {len(res) - nv} rejected), {ne} spray events -> {a.out}")


if __name__ == "__main__":
    main()
