#!/usr/bin/env python3
"""Fails when a picture differs from the approved one.

Usage: compare.py <approved folder> <new folder> [--differences <folder>]

A pixel counts as different when a colour channel is off by more than 24 of 255, which hides the small differences in
edge smoothing between computers. A picture fails when more than 0.5% of its pixels differ, or its size changed.
Standard library only, so it runs anywhere.
"""
import argparse
import multiprocessing
import pathlib
import struct
import sys
import zlib

CHANNEL_LIMIT = 24
SHARE_LIMIT = 0.005


def read_png(path):
    """Width, height and RGB rows of an 8-bit RGB or RGBA picture without interlacing."""
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"{path} is not a PNG")
    at, packed, header = 8, b"", None
    while at < len(data):
        length, kind = struct.unpack(">I4s", data[at:at + 8])
        body = data[at + 8:at + 8 + length]
        if kind == b"IHDR":
            header = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT":
            packed += body
        at += 12 + length
    width, height, depth, colour, _, _, interlace = header
    if depth != 8 or colour not in (2, 6) or interlace:
        raise ValueError(f"{path}: only plain 8-bit RGB and RGBA pictures are supported")
    size = 3 if colour == 2 else 4
    stride = width * size
    raw = zlib.decompress(packed)
    rows, previous = [], bytearray(stride)
    for y in range(height):
        kind = raw[y * (stride + 1)]
        row = bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        if kind == 1:
            for i in range(size, stride):
                row[i] = (row[i] + row[i - size]) & 255
        elif kind == 2:
            row = bytearray([(a + b) & 255 for a, b in zip(row, previous)])
        elif kind == 3:
            for i in range(stride):
                left = row[i - size] if i >= size else 0
                row[i] = (row[i] + (left + previous[i]) // 2) & 255
        elif kind == 4:
            for i in range(stride):
                left = row[i - size] if i >= size else 0
                corner = previous[i - size] if i >= size else 0
                up = previous[i]
                guess = left + up - corner
                a, b, c = abs(guess - left), abs(guess - up), abs(guess - corner)
                row[i] = (row[i] + (left if a <= b and a <= c else up if b <= c else corner)) & 255
        previous = row
        if size == 4:
            row = bytearray(v for i, v in enumerate(row) if i % 4 != 3)
        rows.append(bytes(row))
    return width, height, rows


def write_png(path, width, height, rows):
    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    pixels = zlib.compress(b"".join(b"\0" + row for row in rows))
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", pixels) + chunk(b"IEND", b""))


def difference(old, new, marked=None):
    """Why the pictures differ, or None."""
    if old.read_bytes() == new.read_bytes():
        return None
    width, height, before = read_png(old)
    new_width, new_height, after = read_png(new)
    if (width, height) != (new_width, new_height):
        return f"was {width}×{height}, now {new_width}×{new_height}"
    changed, out = 0, []
    for a, b in zip(before, after):
        row = bytearray(b) if marked else None
        if a != b:
            for x in range(0, len(a), 3):
                if (abs(a[x] - b[x]) > CHANNEL_LIMIT or abs(a[x + 1] - b[x + 1]) > CHANNEL_LIMIT
                        or abs(a[x + 2] - b[x + 2]) > CHANNEL_LIMIT):
                    changed += 1
                    if marked:
                        row[x:x + 3] = b"\xff\x00\x00"
        if marked:
            out.append(bytes(row))
    share = changed / (width * height)
    if share <= SHARE_LIMIT:
        return None
    if marked:
        marked.mkdir(parents=True, exist_ok=True)
        write_png(marked / new.name, width, height, out)
    return f"{share:.1%} of the pixels changed"


def main(arguments):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("approved", type=pathlib.Path)
    parser.add_argument("new", type=pathlib.Path)
    parser.add_argument("--differences", type=pathlib.Path, help="save the new pictures here with changes in red")
    options = parser.parse_args(arguments)
    old = {p.name for p in options.approved.glob("*.png")}
    new = {p.name for p in options.new.glob("*.png")}
    if not old:
        print(f"no approved pictures in {options.approved}")
        return 1
    problems = [f"{name}: was not drawn" for name in sorted(old - new)]
    problems += [f"{name}: has no approved picture" for name in sorted(new - old)]
    both = sorted(old & new)
    with multiprocessing.Pool() as pool:
        found = pool.starmap(difference, [(options.approved / n, options.new / n, options.differences) for n in both])
    problems += [f"{name}: {why}" for name, why in zip(both, found) if why]
    print("\n".join(problems) or f"{len(both)} pictures match")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
