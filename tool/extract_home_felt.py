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
    def smoothstep(t):
        t = max(0.0, min(1.0, t))
        return t * t * (3.0 - 2.0 * t)

    args.output.mkdir(parents=True, exist_ok=True)

    # Sample the wide, glyph-free wool region on the right half of the composer
    # (x=820..1049, y=898..977) and blend toroidally so tiles repeat without
    # mirror-symmetry seams.
    fx0, fy0 = 820, 898
    fw, fh = 192, 60
    bx, by = 28, 16

    def highpass(x, y):
        acc = 0.0
        for dy in (-6, -3, 0, 3, 6):
            for dx in (-6, -3, 0, 3, 6):
                acc += luma(x + dx, y + dy)
        return luma(x, y) - acc / 25.0

    raw_hp = [[highpass(fx0 + x, fy0 + y) for x in range(fw + bx)]
              for y in range(fh + by)]

    def tile_hp(x, y):
        x %= fw
        y %= fh
        def row_val(yy):
            v = raw_hp[yy][x]
            if x < bx:
                w = smoothstep(x / bx)
                v = raw_hp[yy][fw + x] * (1.0 - w) + v * w
            return v
        v = row_val(y)
        if y < by:
            w = smoothstep(y / by)
            v = row_val(fh + y) * (1.0 - w) + v * w
        return v

    # Double height with half-width offset on the second band to eliminate
    # visible vertical repetition cadence across tall surfaces.
    def face(x, y):
        yy = y % fh
        xx = (x + (fw // 2 if y >= fh else 0)) % fw
        if y < by:
            # Soft seam blend between upper/lower shifted bands
            w = smoothstep(y / by)
            d = tile_hp((x + fw // 2) % fw, fh - by + y) * (1.0 - w) + tile_hp(xx, yy) * w
        elif fh <= y < fh + by:
            w = smoothstep((y - fh) / by)
            d = tile_hp(x % fw, y - fh) * (1.0 - w) + tile_hp(xx, yy) * w
        else:
            d = tile_hp(xx, yy)
        if args.light:
            if d > 0:
                return (255, 252, 247, min(34, round(d * 3.4)))
            return (182, 162, 142, min(30, round(-d * 3.2)))
        if d > 0:
            return (196, 188, 180, min(42, round(d * 3.1)))
        return (8, 7, 7, min(50, round(-d * 3.8)))

    # Sample the glyph-free straight upper fringe above the right composer half
    # (x=815..1054, y=879 moving upward). Blend edges toroidally (no mirror).
    ex0 = 815
    ew = 216
    ebx = 24
    bg = [statistics.median(luma(ex0 + x, y) for y in range(842, 851))
          for x in range(ew + ebx)]

    def raw_edge(x, y):
        delta = luma(ex0 + x, 879 - y) - bg[x]
        return max(0.0, (-delta - 0.6) if args.light else (delta - 0.9))

    edge_grid = [[raw_edge(x, y) for x in range(ew + ebx)] for y in range(32)]

    def source(x, y):
        x %= ew
        v = edge_grid[y][x]
        if x < ebx:
            w = smoothstep(x / ebx)
            v = edge_grid[y][ew + x] * (1.0 - w) + v * w
        return v

    strand = [sum(source(x, y) for y in range(2, 18)) / 16.0 for x in range(ew)]

    def fringe(x, y, strength=1.0, light_rail=False):
        n = x % ew
        base_v = source(n, y)
        neighbor = (source(n - 1, y) + source(n + 1, y)) * 0.5
        groomed = base_v * 0.72 + neighbor * 0.28
        local = statistics.median(strand[(n + dx) % ew] for dx in range(-4, 5))
        taper = max(0.0, 1.0 - abs(y - 7.0) / 16.0)
        fiber = max(-2.0, min(3.2, strand[n] - local)) * taper
        fade = min(1.0, max(0.0, (29.0 - y) / 14.0))
        alpha = (groomed * 4.6 + fiber * 6.5) * fade * strength
        if args.light:
            if light_rail:
                return (222, 209, 194, max(0, min(68, round(alpha * 0.75))))
            return (206, 188, 170, max(0, min(132, round(alpha * 1.18))))
        return (126, 119, 113, max(0, min(198, round(alpha * 1.15))))

    prefix = "home_felt_light" if args.light else "home_felt"
    png(args.output / f"{prefix}_face.png", fw, fh * 2, face)
    png(args.output / f"{prefix}_edge.png", ew, 32, lambda x, y: fringe(x, y, 1.0))
    png(
        args.output / f"{prefix}_rail.png",
        ew,
        32,
        lambda x, y: fringe(x, y, 0.72 if args.light else 0.85, light_rail=args.light),
    )


if __name__ == "__main__":
    main()
