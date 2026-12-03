#!/usr/bin/env python3
"""Derive glyph-free fabric samples from the approved 1536x1024 home concept.

Only two small reviewed material patches are used. The result is a tile and an
alpha strip, not a screenshot, a screenshot background, or baked control UI.
Requires local ffmpeg and Python's standard library.
"""
import argparse
import pathlib
import statistics
import struct
import subprocess
import zlib


def png(path, width, height, sample):
    def chunk(kind, payload):
        return (struct.pack(">I", len(payload)) + kind + payload
                + struct.pack(">I", zlib.crc32(kind + payload)))
    raw = b"".join(b"\x00" + bytes(c for x in range(width) for c in sample(x, y))
                   for y in range(height))
    header = struct.pack(">2I5B", width, height, 8, 6, 0, 0, 0)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
                     + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=pathlib.Path)
    parser.add_argument("output", type=pathlib.Path)
    parser.add_argument("--light", action="store_true", help="sample the initial light design")
    args = parser.parse_args()
    dims = subprocess.check_output([
        "ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
        "stream=width,height", "-of", "csv=p=0", str(args.reference),
    ]).decode().strip()
    if dims != "1536,1024":
        raise SystemExit("Use the approved 1536×1024 dark homepage reference")
    raw = subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", str(args.reference), "-frames:v", "1",
        "-f", "rawvideo", "-pix_fmt", "rgb24", "-",
    ])
    def luma(x, y):
        i = 3 * (1536 * y + x)
        return (raw[i] * 3 + raw[i+1] * 6 + raw[i+2]) / 10
    def mirror(i, extent):
        return min(i, 2 * extent - 1 - i)

    args.output.mkdir(parents=True, exist_ok=True)

    def face(x, y):
        x, y = 582 + mirror(x, 77), 903 + mirror(y, 79)
        local = sum(luma(x + dx, y + dy) for dx in (-6, -3, 0, 3, 6)
                    for dy in (-6, -3, 0, 3, 6)) / 25
        delta = luma(x, y) - local
        if args.light:
            pigment = (255, 250, 244) if delta > 0 else (143, 119, 99)
            return (*pigment, min(17, round(abs(delta) * 2.3)))
        base = 180 if delta > 0 else 5
        return (base, base, base, min(21, round(abs(delta) * (1.72 if delta > 0 else 2.6))))

    # The outside is sampled above a straight section, away from the text,
    # symbols and rounded corner. At v=0, the material meets its actual face.
    bg = [statistics.median(luma(x, y) for y in range(845, 854))
          for x in range(498, 654)]
    def source(x, y):
        x = mirror(x % 312, 156)
        delta = luma(498 + x, 879 - y) - bg[x]
        return max(0, -delta - 1.0 if args.light else delta - 1.5)

    # Comb across the sampled edge, then rebuild fine, parallel taper from
    # the reference's column signal. Averaging along each fiber suppresses
    # isolated bright clumps and intersecting strokes without drawing an outline.
    strand = [sum(source(x, y) for y in range(5, 22)) / 17 for x in range(312)]

    def fringe(x, y, strength=1):
        lean = int(y * .12)
        n = (x - lean) % 312
        groomed = (source(n - 1, y) + 2 * source(n, y) + source(n + 1, y)) / 4
        local = statistics.median(strand[(n + dx) % 312] for dx in range(-5, 6))
        taper = max(0, 1 - abs(y - 10) / 14)
        fiber = max(-1.6, min(2, strand[n] - local)) * taper
        fade = min(1, max(0, (28 - y) / 12))
        alpha = (groomed * 3.86 + fiber * 5.4) * fade * strength
        if args.light:
            return (177, 147, 119, max(0, min(75, round(alpha * .73))))
        return (100, 94, 92, max(0, min(158, round(alpha))))

    prefix = "home_felt_light" if args.light else "home_felt"
    png(args.output / f"{prefix}_face.png", 154, 158, face)
    png(args.output / f"{prefix}_edge.png", 312, 32, fringe)
    png(args.output / f"{prefix}_rail.png", 312, 32, lambda x, y: fringe(x, y, .84 if args.light else .65))


if __name__ == "__main__":
    main()
