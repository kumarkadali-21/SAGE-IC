#!/usr/bin/env python3
"""
SAGE-IC bit-exact Python reference model.

Written from the specification (docs/interface_contract.md, docs/architecture.md),
not translated from the RTL, so that the two can disagree when one is wrong.

Covers:
  * colour rules A and B (exact integer arithmetic)
  * the beat-level frame protocol (SOF / EOL / EOF / abort / stray) and error codes
  * per-zone counts and the 8-bit score  floor(255 * D / 4096)
  * severity, the confirmation policy and the spray events
"""
from dataclasses import dataclass, field
from typing import List, Optional, Tuple

# ----------------------------------------------------------------- constants
W = H = 128
ZONE_PIXELS = (W // 2) * (H // 2)          # 4096

# Candidate A: yellow or brown
A_Y_R_MIN, A_Y_G_MIN, A_Y_B_MAX = 150, 120, 130
A_BR_R_MIN, A_BR_G_MAX = 70, 170
# Candidate B: red-dominant
B_TR, B_DELTA_RG = 120, 24

MEDIUM_THRESHOLD, HIGH_THRESHOLD = 100, 180
CONFIRM_FRAMES = 3
MEDIUM_CYCLES, HIGH_CYCLES = 5, 10

SEV_NORMAL, SEV_MEDIUM, SEV_HIGH = 0, 1, 2

ERR_NONE, ERR_ABORT, ERR_SOF_EARLY, ERR_EOL_BAD = 0, 1, 2, 3
ERR_EOF_EARLY, ERR_EOF_MISSING, ERR_STRAY = 4, 5, 6
ERR_NAMES = {0: "NONE", 1: "ABORT", 2: "SOF_EARLY", 3: "EOL_BAD",
             4: "EOF_EARLY", 5: "EOF_MISSING", 6: "STRAY"}

RULE_A, RULE_B = 0, 1        # value of the rule_sel pin


# ----------------------------------------------------------------- colour
def rule_a(r: int, g: int, b: int) -> bool:
    yellow = r >= A_Y_R_MIN and g >= A_Y_G_MIN and b <= A_Y_B_MAX
    brown = r >= A_BR_R_MIN and r > g and g > b and g <= A_BR_G_MAX
    return yellow or brown


def rule_b(r: int, g: int, b: int) -> bool:
    return r > B_TR and r > g + B_DELTA_RG          # Python ints never overflow


def damage_pixel(r: int, g: int, b: int, rule_sel: int) -> bool:
    return rule_b(r, g, b) if rule_sel else rule_a(r, g, b)


# ----------------------------------------------------------------- geometry / score
def zone_of(x: int, y: int) -> int:
    """Zone table: 0 = top-left, 1 = top-right, 2 = bottom-left, 3 = bottom-right."""
    return (2 if y >= H // 2 else 0) + (1 if x >= W // 2 else 0)


def score_of(count: int) -> int:
    assert 0 <= count <= ZONE_PIXELS
    return (255 * count) // ZONE_PIXELS


def severity_of(score: int) -> int:
    if score >= HIGH_THRESHOLD:
        return SEV_HIGH
    if score >= MEDIUM_THRESHOLD:
        return SEV_MEDIUM
    return SEV_NORMAL


def analyze_frame(pixels, rule_sel: int = RULE_B):
    """pixels: list of 16384 (r, g, b) in raster order -> (counts[4], scores[4])."""
    if len(pixels) != W * H:
        raise ValueError(f"expected {W * H} pixels, got {len(pixels)}")
    counts = [0, 0, 0, 0]
    for idx, (r, g, b) in enumerate(pixels):
        if damage_pixel(r, g, b, rule_sel):
            counts[zone_of(idx % W, idx // W)] += 1
    return counts, [score_of(c) for c in counts]


# ----------------------------------------------------------------- protocol
@dataclass
class Beat:
    """One clock cycle of pin activity."""
    valid: int = 0
    sof: int = 0
    eol: int = 0
    eof: int = 0
    abort: int = 0
    rgb: Tuple[int, int, int] = (0, 0, 0)
    rule_sel: int = RULE_B
    estop: int = 0
    ext_fault: int = 0
    fault_clear: int = 0

    def pack(self) -> int:
        r, g, b = self.rgb
        word = (r << 16) | (g << 8) | b
        word |= self.valid << 24 | self.sof << 25 | self.eol << 26 | self.eof << 27
        word |= self.abort << 28 | self.rule_sel << 29 | self.estop << 30
        word |= self.ext_fault << 31 | self.fault_clear << 32
        return word


@dataclass
class FrameResult:
    valid: bool
    err_code: int = ERR_NONE
    counts: List[int] = field(default_factory=lambda: [0, 0, 0, 0])
    scores: List[int] = field(default_factory=lambda: [0, 0, 0, 0])
    beat_index: int = 0          # beat on which the frame was decided


class ProtocolModel:
    """Beat-by-beat model of the frame protocol. Independent of the RTL FSM."""
    IDLE, ACTIVE, DISCARD = range(3)

    def __init__(self):
        self.state = self.IDLE
        self.x = self.y = 0
        self.counts = [0, 0, 0, 0]
        self.rule = RULE_B

    def _reject(self, code, idx):
        self.state = self.DISCARD
        return FrameResult(False, code, beat_index=idx)

    def step(self, bt: Beat, idx: int) -> List[FrameResult]:
        out: List[FrameResult] = []
        if bt.abort:
            if self.state == self.ACTIVE:
                out.append(FrameResult(False, ERR_ABORT, beat_index=idx))
            self.state = self.DISCARD
            return out
        if not bt.valid:
            return out
        if bt.sof:
            if self.state == self.ACTIVE:
                out.append(FrameResult(False, ERR_SOF_EARLY, beat_index=idx))
                self.state = self.DISCARD
            cx = cy = 0
        else:
            if self.state == self.DISCARD:
                return out
            if self.state == self.IDLE:
                out.append(self._reject(ERR_STRAY, idx))
                return out
            cx, cy = self.x, self.y
        exp_eol = cx == W - 1
        exp_eof = exp_eol and cy == H - 1
        if bt.eol != exp_eol or bt.eof != exp_eof:
            code = (ERR_EOF_EARLY if bt.eof and not exp_eof else
                    ERR_EOF_MISSING if exp_eof and not bt.eof else ERR_EOL_BAD)
            if not out:                       # SOF_EARLY already reported this cycle
                out.append(FrameResult(False, code, beat_index=idx))
            self.state = self.DISCARD
            return out
        # accepted pixel
        if bt.sof:
            self.counts = [0, 0, 0, 0]
            self.rule = bt.rule_sel
        if damage_pixel(*bt.rgb, self.rule):
            self.counts[zone_of(cx, cy)] += 1
        if exp_eof:
            self.state = self.IDLE
            self.x = self.y = 0
            out.append(FrameResult(True, ERR_NONE, list(self.counts),
                                   [score_of(c) for c in self.counts], idx))
        else:
            self.state = self.ACTIVE
            if cx == W - 1:
                self.x, self.y = 0, cy + 1
            else:
                self.x, self.y = cx + 1, cy
        return out


# ----------------------------------------------------------------- controller
class ControllerModel:
    """Policy A: any non-NORMAL severity for CONFIRM_FRAMES consecutive valid
    frames, spray with the latest severity. ONE_SHOT selects re-trigger mode."""

    def __init__(self, confirm=CONFIRM_FRAMES, one_shot=False):
        self.confirm = confirm
        self.one_shot = one_shot
        self.reset()

    def reset(self):
        self.streak = [0] * 4
        self.armed = [True] * 4

    def invalid_frame(self):
        self.streak = [0] * 4

    def valid_frame(self, scores) -> Tuple[int, int]:
        """Returns (event_mask, high_mask) generated by this frame."""
        evt = high = 0
        for z in range(4):
            sev = severity_of(scores[z])
            if sev == SEV_NORMAL:
                self.streak[z] = 0
                self.armed[z] = True
                continue
            self.streak[z] = min(self.streak[z] + 1, self.confirm)
            if self.streak[z] >= self.confirm and (self.armed[z] or not self.one_shot):
                evt |= 1 << z
                if sev == SEV_HIGH:
                    high |= 1 << z
                if self.one_shot:
                    self.armed[z] = False
        return evt, high


def pulse_cycles(high: bool) -> int:
    return HIGH_CYCLES if high else MEDIUM_CYCLES


# ----------------------------------------------------------------- self test
def _solid(rgb):
    return [rgb] * (W * H)


def self_test():
    assert analyze_frame(_solid((32, 64, 32)), RULE_B) == ([0] * 4, [0] * 4)
    assert analyze_frame(_solid((255, 32, 32)), RULE_B) == ([4096] * 4, [255] * 4)
    px = [(255, 32, 32) if (i % W) < 64 and (i // W) < 64 else (32, 64, 32)
          for i in range(W * H)]
    assert analyze_frame(px, RULE_B) == ([4096, 0, 0, 0], [255, 0, 0, 0])
    # zone table check (spec table, not the swapped equations)
    assert zone_of(64, 0) == 1 and zone_of(0, 64) == 2 and zone_of(127, 127) == 3
    # score boundaries used by the testbenches
    for d, s in [(1606, 99), (1607, 100), (1623, 101), (2891, 179),
                 (2892, 180), (2908, 181), (4096, 255), (0, 0)]:
        assert score_of(d) == s, (d, score_of(d), s)
    # rule B overflow corner: G + DELTA > 255 must not wrap
    assert not rule_b(255, 240, 0)
    print("PASS sage_model self-test")


if __name__ == "__main__":
    self_test()
