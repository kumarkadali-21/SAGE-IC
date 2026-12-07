#!/usr/bin/env python3
"""
Directed + random vectors for colour_segmenter, with expected results from
sage_model.py. Every threshold is hit at T-1, T and T+1 with the other terms of
the same rule held true, so the threshold under test decides the outcome.

seg.hex: word 0 = N, then N words of {rule_sel[25], expected[24], rgb[23:0]}
"""
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sage_model as M  # noqa: E402


def clamp(v):
    return max(0, min(255, v))


def vectors(seed=7):
    rng = random.Random(seed)
    v = []
    d3 = (-1, 0, 1)
    # ---------------- rule A, yellow branch ----------------
    for d in d3:   # R threshold, G and B satisfied
        v.append((M.A_Y_R_MIN + d, 200, 50))
    for d in d3:   # G threshold
        v.append((200, M.A_Y_G_MIN + d, 50))
    for d in d3:   # B threshold
        v.append((200, 200, M.A_Y_B_MAX + d))
    # ---------------- rule A, brown branch ----------------
    for d in d3:   # R minimum (R > G > B kept true, G <= 170)
        v.append((M.A_BR_R_MIN + d, 40, 10))
    for d in d3:   # R > G strictness
        v.append((100, 100 + d, 10))
    for d in d3:   # G > B strictness
        v.append((140, 60, 60 + d))
    for d in d3:   # G <= 170 (yellow branch disabled by B > 130)
        v.append((200, M.A_BR_G_MAX + d, 131))
    # ---------------- rule B ----------------
    for d in d3:   # TR threshold (G far below)
        v.append((M.B_TR + d, 0, 0))
    for d in d3:   # DELTA_RG strictness
        v.append((200, 200 - M.B_DELTA_RG + d, 0))
    for g in range(256 - M.B_DELTA_RG - 2, 256):   # overflow region of G + DELTA
        v.append((255, g, 0))
    # ---------------- single-channel sweeps and extremes ----------------
    for base in [(0, 0, 0), (255, 255, 255), (200, 100, 50), (160, 130, 120)]:
        for ch in range(3):
            for val in range(256):
                c = list(base)
                c[ch] = val
                v.append(tuple(c))
    # ---------------- random ----------------
    v += [(rng.randrange(256), rng.randrange(256), rng.randrange(256)) for _ in range(20000)]
    out = []
    for c in v:
        c = tuple(clamp(x) for x in c)
        for rule in (M.RULE_A, M.RULE_B):
            out.append((rule, int(M.damage_pixel(*c, rule)), c))
    return out


def main():
    od = sys.argv[1] if len(sys.argv) > 1 else "build/vec"
    os.makedirs(od, exist_ok=True)
    vs = vectors()
    with open(os.path.join(od, "seg.hex"), "w") as f:
        f.write(f"{len(vs):07x}\n")
        for rule, exp, (r, g, b) in vs:
            f.write(f"{(rule << 25) | (exp << 24) | (r << 16) | (g << 8) | b:07x}\n")
    print(f"gen_seg_vectors: {len(vs)} vectors -> {od}/seg.hex")


if __name__ == "__main__":
    main()
