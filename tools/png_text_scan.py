#!/usr/bin/env python3
"""Scan the text chunks (tEXt, zTXt, iTXt) of PNG files for private-project terms.

check.sh scans text with grep -I, which skips binary files, so image metadata needs its own pass.
Usage: png_text_scan.py TERMS_FILE PATH... (files or folders). Exit 1 and print file:chunk:line on a match.
"""
import re
import struct
import sys
import zlib
from pathlib import Path

SIGNATURE = b"\x89PNG\r\n\x1a\n"


def chunks(data):
    pos = len(SIGNATURE)
    while pos + 8 <= len(data):
        length, kind = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + length]
        yield kind, body
        pos += 12 + length
        if kind == b"IEND":
            return


def texts(kind, body):
    if kind == b"tEXt":
        yield body.replace(b"\0", b"\n")
    elif kind == b"zTXt":
        keyword, _, rest = body.partition(b"\0")
        try:
            yield keyword + b"\n" + zlib.decompress(rest[1:])
        except zlib.error:
            yield body
    elif kind == b"iTXt":
        keyword, _, rest = body.partition(b"\0")
        compressed = rest[:1] == b"\x01"
        rest = rest[2:]
        _, _, rest = rest.partition(b"\0")
        _, _, rest = rest.partition(b"\0")
        if compressed:
            try:
                rest = zlib.decompress(rest)
            except zlib.error:
                pass
        yield keyword + b"\n" + rest


def main(argv):
    terms = [t for t in Path(argv[1]).read_text().splitlines() if t.strip()]
    pattern = re.compile("|".join("(?:%s)" % t for t in terms), re.IGNORECASE)
    files = []
    for arg in argv[2:]:
        p = Path(arg)
        files += sorted(p.rglob("*.png")) if p.is_dir() else [p] if p.suffix == ".png" else []
    hits = 0
    for f in files:
        data = f.read_bytes()
        if not data.startswith(SIGNATURE):
            continue
        for kind, body in chunks(data):
            for text in texts(kind, body):
                for line in text.decode("utf-8", "replace").splitlines():
                    if pattern.search(line):
                        print("%s:%s:%s" % (f, kind.decode(), line[:120]))
                        hits += 1
    print("png text scan: %d files, %d hits" % (len(files), hits))
    return 1 if hits else 0


sys.exit(main(sys.argv))
