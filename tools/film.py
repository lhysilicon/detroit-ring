#!/usr/bin/env python3
"""A folder of frames -> one animated WebP with rounded corners:  film.py <folder> <out.webp> <ms a frame> <corner radius> [quality]

The usual encoder compares every frame with the one before it. A light that fades slowly changes too little from one frame to the
next to count, so it stays as it was until a key frame comes, and then it jumps. This one remembers how each block looked when it
was last drawn and draws it again as soon as you could see the difference. Fades are smooth, and what stands still costs nothing.
"""
import glob, io, struct, sys
import numpy as np
from PIL import Image, ImageDraw

LEAD = 8                    # frames from before the start: they are faded into the end, so that the loop closes
B = 16                      # a block, in pixels
EVEN, SHARP = 1.4, 10       # how far a block may be off, in 255ths: on the average, and in any one pixel
FINE, FAST = 72, 52         # quality; while most of the picture moves, less will do, and it is drawn again once it stands still


def blocks(a, how):         # one number for each block
    h, w = a.shape
    a = np.pad(a, ((0, -h % B), (0, -w % B)), "edge")
    return how(how(a.reshape(len(a), -1, B), 2).reshape(-(-h // B), B, -1), 1)


def spread(m):              # the marked blocks and their neighbours
    p = np.pad(m, 1)
    return p[1:-1, 1:-1] | p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:] | p[:-2, :-2] | p[2:, 2:] | p[:-2, 2:] | p[2:, :-2]


def pixels(m, h, w):        # back from blocks to pixels
    return m.repeat(B, 0).repeat(B, 1)[:h, :w]


def still(image, quality):  # the chunks of one WebP picture that hold the picture itself
    f = io.BytesIO(); image.save(f, "WEBP", quality=quality, method=4, exact=True)
    d, i, out = f.getvalue(), 12, b""
    while i < len(d):
        size = struct.unpack("<I", d[i + 4:i + 8])[0] + 8; size += size & 1
        if d[i:i + 4] in (b"ALPH", b"VP8 ", b"VP8L"): out += d[i:i + size]
        i += size
    return out


def u24(n): return struct.pack("<I", n)[:3]
def chunk(name, data): return name + struct.pack("<I", len(data)) + data + b"\0" * (len(data) & 1)


def film(folder, out, ms, corner, fine=FINE):
    files = sorted(glob.glob(folder + "/f*.png")); n = len(files) - LEAD
    read = lambda k: np.asarray(Image.open(files[k]).convert("RGB"), np.float32)
    h, w = read(0).shape[:2]
    shape = Image.new("L", (w * 2, h * 2), 0)
    ImageDraw.Draw(shape).rounded_rectangle((0, 0, w * 2 - 1, h * 2 - 1), corner * 2, fill=255)
    shape = np.asarray(shape.resize((w, h), Image.LANCZOS)); solid = shape == 255
    seen = rough = age = None           # each block as last drawn; whether that was in a hurry; how many frames ago
    frames = []                         # [x, y, w, h, ms, flags, data]
    for i in range(n):
        now = read(LEAD + i); k = i - (n - LEAD)
        if k >= 0: now += (read(k) - now) * (k + 1) / (LEAD + 1)
        now = np.rint(now).astype(np.int16)
        if i == 0:
            frames.append([0, 0, w, h, ms, 2, still(Image.fromarray(np.dstack([now, shape]).astype(np.uint8)), fine)])
            seen = now; rough = np.zeros((-(-h // B), -(-w // B)), bool); age = np.zeros(rough.shape, int)
            continue
        diff = np.abs(now - seen).max(2)
        draw = (blocks(diff, np.mean) >= EVEN) | (blocks(diff, np.max) >= SHARP)
        fast = draw.mean() > 0.5
        if not fast: draw |= rough & (age >= 2)
        age += 1
        if not draw.any(): frames[-1][4] += ms; continue
        rows, cols = np.flatnonzero(draw.any(1)), np.flatnonzero(draw.any(0))
        y, x, y2, x2 = rows[0] * B, cols[0] * B, min(h, (rows[-1] + 1) * B), min(w, (cols[-1] + 1) * B)
        # what is not drawn stays see-through; under it, a flat colour close to the real one, which costs nothing and leaves no seam
        here = pixels(draw, h, w)
        picture = Image.fromarray(now.astype(np.uint8))
        flat = picture.reduce(B).resize((-(-w // B) * B, -(-h // B) * B), Image.NEAREST).crop((0, 0, w, h))
        flat.paste(picture, mask=Image.fromarray(pixels(spread(draw), h, w).astype(np.uint8) * 255))
        flat.putalpha(Image.fromarray((here & solid).astype(np.uint8) * 255))
        part = flat.crop((x, y, x2, y2))
        if part.getextrema()[3][0] == 255: part = part.convert("RGB")
        frames.append([x, y, x2 - x, y2 - y, ms, 0, still(part, FAST if fast else fine)])
        seen[here] = now[here]; rough[draw] = fast; age[draw] = 0
    body = chunk(b"VP8X", bytes([0x12, 0, 0, 0]) + u24(w - 1) + u24(h - 1)) + chunk(b"ANIM", bytes(6))
    for x, y, fw, fh, t, flags, data in frames:
        body += chunk(b"ANMF", u24(x // 2) + u24(y // 2) + u24(fw - 1) + u24(fh - 1) + u24(t) + bytes([flags]) + data)
    open(out, "wb").write(b"RIFF" + struct.pack("<I", len(body) + 4) + b"WEBP" + body)
    print(f"{out}: {len(frames)} pictures for {n} frames, {(len(body) + 12) / 1e6:.2f} MB")


if __name__ == "__main__":
    film(sys.argv[1], sys.argv[2], *map(int, sys.argv[3:]))
