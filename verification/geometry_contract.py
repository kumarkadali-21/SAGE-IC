#!/usr/bin/env python3
"""Validate SAGE-IC's supported raster geometry contract.

The RTL supports even dimensions and four equal quadrants. The score datapath
uses a binary shift for floor(255*D/zone_pixels), so each quadrant's pixel
count must be a power of two. This validator is a preflight, not an RTL model.
"""
import argparse


def validate_geometry(width: int, height: int) -> tuple[bool, str]:
    if width < 2 or height < 2:
        return False, "width and height must each be at least 2"
    if width % 2 or height % 2:
        return False, "width and height must be even for four equal zones"
    zone_pixels = (width // 2) * (height // 2)
    if zone_pixels & (zone_pixels - 1):
        return False, "pixels per quadrant must be a power of two (score uses shift division)"
    return True, f"supported: {width}x{height}; {zone_pixels} pixels/quadrant; score shift={zone_pixels.bit_length()-1}"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--width", type=int, required=True)
    parser.add_argument("--height", type=int, required=True)
    args = parser.parse_args()
    ok, message = validate_geometry(args.width, args.height)
    print(("PASS " if ok else "ERROR ") + message)
    return 0 if ok else 2

if __name__ == "__main__":
    raise SystemExit(main())
