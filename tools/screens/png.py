"""Just enough PNG and XWD for the screenshots (ROADMAP #041). Stdlib only.

An image is (width, height, pixels), where pixels is a bytes object of RGB triples, row by row,
or RGBA quads where a function says so (the README's hero, ROADMAP #023).
"""

import struct
import zlib

PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"


def _chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def write_png(path, width, height, pixels, alpha=False, filtered=False):
    """8-bit RGB (or RGBA), unfiltered: the watch screens are mostly flat black, which zlib packs well.
    `filtered` picks the better of Sub and Up for each row, which packs gradients and photos-like
    images (the store banner) far smaller."""
    channels = 4 if alpha else 3
    stride = width * channels
    rows = []
    previous = bytes(stride)
    for y in range(height):
        row = pixels[y * stride:(y + 1) * stride]
        best = (0, row)
        if filtered:
            sub = bytes(row[:channels]) + bytes((row[i] - row[i - channels]) & 0xFF
                                                for i in range(channels, stride))
            up = bytes((row[i] - previous[i]) & 0xFF for i in range(stride))
            cost = lambda r: sum(v if v < 128 else 256 - v for v in r)  # noqa: E731
            best = min(((1, sub), (2, up), best), key=lambda c: cost(c[1]))
        rows.append(bytes([best[0]]) + best[1])
        previous = row
    raw = b"".join(rows)
    header = struct.pack(">IIBBBBB", width, height, 8, 6 if alpha else 2, 0, 0, 0)
    with open(path, "wb") as f:
        f.write(PNG_SIGNATURE + _chunk(b"IHDR", header)
                + _chunk(b"IDAT", zlib.compress(raw, 9)) + _chunk(b"IEND", b""))


def _paeth(a, b, c):
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    return b if pb <= pc else c


def read_png(path, alpha=False):
    """Reads an 8-bit RGB or RGBA PNG, as written here or by an image editor. With alpha, the
    pixels come back as RGBA (opaque for an RGB file); without it, any alpha is dropped."""
    with open(path, "rb") as f:
        data = f.read()
    if not data.startswith(PNG_SIGNATURE):
        raise ValueError(f"{path}: not a PNG")
    pos, idat, width = 8, bytearray(), 0
    while pos < len(data):
        length, kind = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + length]
        if kind == b"IHDR":
            width, height, depth, color, _, _, interlace = struct.unpack(">IIBBBBB", body)
            if depth != 8 or color not in (2, 6) or interlace:
                raise ValueError(f"{path}: only 8-bit RGB or RGBA, not interlaced")
            channels = 3 if color == 2 else 4
        elif kind == b"IDAT":
            idat += body
        pos += 12 + length
    raw = zlib.decompress(bytes(idat))
    stride = width * channels
    out = bytearray()
    previous = bytearray(stride)
    for y in range(height):
        kind = raw[y * (stride + 1)]
        row = bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        for i in range(stride if kind else 0):
            left = row[i - channels] if i >= channels else 0
            up = previous[i]
            corner = previous[i - channels] if i >= channels else 0
            if kind == 1:
                row[i] = (row[i] + left) & 0xFF
            elif kind == 2:
                row[i] = (row[i] + up) & 0xFF
            elif kind == 3:
                row[i] = (row[i] + (left + up) // 2) & 0xFF
            elif kind == 4:
                row[i] = (row[i] + _paeth(left, up, corner)) & 0xFF
        previous = row
        if channels == 3 and alpha:
            for x in range(width):
                out += row[x * 3:x * 3 + 3] + b"\xff"
        elif channels == 3 or alpha:
            out += row
        else:
            for x in range(width):
                out += row[x * 4:x * 4 + 3]
    return width, height, bytes(out)


class Xwd:
    """Xvfb's -fbdir framebuffer file: a 32-bit TrueColor XWD dump, rewritten in place as the
    screen changes. Reads a rectangle of it as RGB."""

    def __init__(self, path):
        self.path = path
        with open(path, "rb") as f:
            header = f.read(100)
        fields = struct.unpack(">25I", header)
        size, _, _, _, self.width, self.height = fields[:6]
        byte_order, bits_per_pixel, self.stride = fields[7], fields[11], fields[12]
        colours = fields[19]
        if bits_per_pixel != 32:
            raise ValueError(f"{path}: {bits_per_pixel} bits per pixel, expected 32")
        self.little = byte_order == 0
        self.offset = size + colours * 12

    def read(self, x, y, width, height):
        out = bytearray()
        with open(self.path, "rb") as f:
            for row in range(y, y + height):
                f.seek(self.offset + row * self.stride + x * 4)
                line = f.read(width * 4)
                rgb = bytearray(width * 3)
                # Little-endian pixels are B, G, R, X in memory; big-endian X, R, G, B.
                first, step = (2, -1) if self.little else (1, 1)
                for channel in range(3):
                    rgb[channel::3] = line[first + step * channel::4]
                out += rgb
        return bytes(out)
