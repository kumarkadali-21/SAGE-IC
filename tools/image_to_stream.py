#!/usr/bin/env python3
"""
SAGE-IC software bridge: photo / webcam frame -> 128x128 RGB888 pixel stream.

What it produces (in --out):
  stim.hex, expect.hex  the image sent as --frames identical frames, in the exact
                        format of verification/gen_vectors.py, so the RTL can be run
                        on a real picture with the regression bench:
                            vvp build/tb_sage_ic_regress +VEC=<out>
  frame.rgb             raw RGB888 bytes, raster order (for an MCU/FPGA bridge)
  preview.png           input (left) and damage mask (right, flagged pixels in
                        magenta, zone grid drawn), 4x enlarged
  It also prints the Python model's counts, scores, severities and the spray
  decision you should see from the chip.

Usage:
  python3 tools/image_to_stream.py leaf.jpg --out build/img
  python3 tools/image_to_stream.py --camera 0 --out build/img     (needs opencv-python)
  python3 tools/image_to_stream.py --make-sample tools/sample_leaf.png

The colour rule is a heuristic, not a disease classifier.
"""
import argparse
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "verification"))
import sage_model as M  # noqa: E402

try:
    from PIL import Image, ImageDraw
except ImportError:  # pragma: no cover
    sys.exit("This tool needs Pillow:  pip install pillow")

SEV = {0: "NORMAL", 1: "MEDIUM", 2: "HIGH"}


def grab_camera(index):
    try:
        import cv2
    except ImportError:
        sys.exit("--camera needs OpenCV:  pip install opencv-python")
    cap = cv2.VideoCapture(index)
    for _ in range(5):              # let auto-exposure settle
        ok, frame = cap.read()
    cap.release()
    if not ok:
        sys.exit("could not read from camera")
    return Image.fromarray(cv2.cvtColor(frame, cv2.COLOR_BGR2RGB))


def to_pixels(img):
    img = img.convert("RGB").resize((M.W, M.H), Image.BILINEAR)
    raw = img.tobytes()                      # R,G,B,R,G,B,... raster order
    return img, [tuple(raw[i:i + 3]) for i in range(0, len(raw), 3)]


def make_sample(path, seed=1):
    """Synthetic test card: green leaf canopy with lesions of different colours.
    Zone 0 healthy, zone 1 brown/orange lesions, zone 2 yellowing, zone 3 heavy rust."""
    rng = random.Random(seed)
    img = Image.new("RGB", (M.W, M.H))
    px = img.load()
    for y in range(M.H):
        for x in range(M.W):
            g = 110 + rng.randrange(-25, 25)
            px[x, y] = (45 + rng.randrange(-15, 15), g, 35 + rng.randrange(-10, 10))
    d = ImageDraw.Draw(img)
    for _ in range(45):                                   # zone 1: brown/orange spots
        cx, cy, r = rng.randrange(66, 126), rng.randrange(2, 62), rng.randrange(3, 8)
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(170 + rng.randrange(30), 90, 40))
    for _ in range(40):                                   # zone 2: yellow chlorosis
        cx, cy, r = rng.randrange(2, 62), rng.randrange(66, 126), rng.randrange(4, 9)
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(215, 200, 70))
    d.rectangle([64, 64, 127, 127], fill=(185, 95, 35))  # zone 3: rust, mostly covered
    for _ in range(25):
        cx, cy, r = rng.randrange(66, 126), rng.randrange(66, 126), rng.randrange(3, 6)
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(50, 120, 40))
    img.save(path)
    print(f"sample written to {path}")


def build_stream(pixels, frames, rule):
    beats = []
    for _ in range(frames):
        for i, rgb in enumerate(pixels):
            x = i % M.W
            beats.append(M.Beat(valid=1, sof=int(i == 0), eol=int(x == M.W - 1),
                                eof=int(i == len(pixels) - 1), rgb=rgb, rule_sel=rule))
        beats += [M.Beat(rule_sel=rule) for _ in range(20)]
    return beats


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("image", nargs="?")
    ap.add_argument("--camera", type=int)
    ap.add_argument("--rule", choices=["A", "B"], default="B",
                    help="A = yellow/brown, B = red-dominant (default)")
    ap.add_argument("--frames", type=int, default=3, help="identical frames to send (3 = one confirmation)")
    ap.add_argument("--out", default="build/img")
    ap.add_argument("--make-sample", metavar="PNG")
    a = ap.parse_args()

    if a.make_sample:
        make_sample(a.make_sample)
        return
    if a.camera is not None:
        src = grab_camera(a.camera)
    elif a.image:
        src = Image.open(a.image)
    else:
        ap.error("give an image file, --camera N or --make-sample PNG")

    rule = M.RULE_A if a.rule == "A" else M.RULE_B
    small, pixels = to_pixels(src)
    counts, scores = M.analyze_frame(pixels, rule)
    os.makedirs(a.out, exist_ok=True)

    # ---- stream files for the RTL bench ----
    beats = [M.Beat(rule_sel=rule) for _ in range(6)] + build_stream(pixels, a.frames, rule)
    proto, ctrl, res = M.ProtocolModel(), M.ControllerModel(), []
    for i, bt in enumerate(beats):
        for r in proto.step(bt, i):
            r.evt, r.high = ctrl.valid_frame(r.scores)
            res.append(r)
    with open(os.path.join(a.out, "stim.hex"), "w") as f:
        f.write(f"{len(beats):09x}\n")
        f.writelines(f"{b.pack():09x}\n" for b in beats)
    with open(os.path.join(a.out, "expect.hex"), "w") as f:
        f.write(f"{len(res):x}\n")
        for r in res:
            words = [1, 0] + r.scores + r.counts + [r.evt, r.high]
            f.write(" ".join(f"{w:x}" for w in words) + "\n")
    with open(os.path.join(a.out, "frame.rgb"), "wb") as f:
        f.write(bytes(c for p in pixels for c in p))

    # ---- preview ----
    mask = Image.new("RGB", (M.W, M.H))
    mp = mask.load()
    for i, (r, g, b) in enumerate(pixels):
        hit = M.damage_pixel(r, g, b, rule)
        mp[i % M.W, i // M.W] = (255, 0, 255) if hit else (r // 3, g // 3, b // 3)
    prev = Image.new("RGB", (2 * M.W + 4, M.H), (255, 255, 255))
    prev.paste(small, (0, 0))
    prev.paste(mask, (M.W + 4, 0))
    prev = prev.resize((prev.width * 4, prev.height * 4), Image.NEAREST)
    d = ImageDraw.Draw(prev)
    for ox in (0, (M.W + 4) * 4):
        d.line([ox + 256, 0, ox + 256, 511], fill=(255, 255, 255), width=2)
        d.line([ox, 256, ox + 511, 256], fill=(255, 255, 255), width=2)
    prev.save(os.path.join(a.out, "preview.png"))

    # ---- report ----
    print(f"rule {a.rule}  ({'red-dominant' if rule else 'yellow/brown'})")
    print("zone  position       count  score  severity")
    names = ["top-left", "top-right", "bottom-left", "bottom-right"]
    for z in range(4):
        print(f"  {z}   {names[z]:12s} {counts[z]:5d}   {scores[z]:3d}   {SEV[M.severity_of(scores[z])]}")
    last = res[-1]
    sprays = [f"zone {z} {'HIGH (10 clk)' if last.high >> z & 1 else 'MEDIUM (5 clk)'}"
              for z in range(4) if last.evt >> z & 1]
    print(f"after {a.frames} identical frame(s) the chip sprays: {', '.join(sprays) or 'nothing'}")
    print(f"files written to {a.out}/  (run: vvp build/tb_sage_ic_regress +VEC={a.out})")


if __name__ == "__main__":
    main()
