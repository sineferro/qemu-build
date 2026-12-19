# SPDX-License-Identifier: GPL-2.0-only
"""Report which network modules an edk2 firmware image contains.

Usage: python3 -I edk2-modules.py <firmware.fd>...

The DXE modules sit inside LZMA-compressed GUID-defined sections, so the image
is searched after decompressing every such section (recursively). A module
counts as present when its FFS file GUID is found; its UI name is reported too.
Exit status is 0 whenever every image could be read, regardless of findings.
"""

import lzma
import struct
import sys
import uuid

LZMA_SECTION = uuid.UUID("ee4e5898-3914-4259-9d6e-dc7bd79403cf").bytes_le

MODULES = [
    ("HttpBootDxe", "ecebcb00-d9c8-11e4-af3d-8cdcd426c973"),
    ("HttpDxe", "2366c20f-e15a-11e3-8bf1-e4115b28bc50"),
    ("DnsDxe", "b219e140-dffc-11e3-b956-0022681e6906"),
    ("TlsDxe", "3aceb0c0-3c72-11e4-9a56-74d435052646"),
    ("TlsAuthConfigDxe", "7ca1024f-eb17-11e5-9dba-28d2447c4829"),
]


def expand(blob, depth=0):
    yield blob
    if depth > 4:
        return
    pos = blob.find(LZMA_SECTION)
    while pos >= 4:
        start = pos - 4
        size = int.from_bytes(blob[start:start + 3], "little")
        kind = blob[start + 3]
        if kind == 0x02 and size > 24:
            data_off = struct.unpack_from("<H", blob, pos + 16)[0]
            data = blob[start + data_off:start + size]
            try:
                out = lzma.LZMADecompressor(format=lzma.FORMAT_ALONE).decompress(data)
            except lzma.LZMAError:
                out = b""
            if out:
                yield from expand(out, depth + 1)
        pos = blob.find(LZMA_SECTION, pos + 1)


def main(paths):
    for path in paths:
        with open(path, "rb") as f:
            raw = f.read()
        blobs = list(expand(raw))
        print(f"{path}: {len(blobs) - 1} lzma sections decompressed")
        for name, guid in MODULES:
            g = uuid.UUID(guid).bytes_le
            ui = name.encode("utf-16-le")
            has_guid = any(g in b for b in blobs)
            has_ui = any(ui in b for b in blobs)
            state = "present" if has_guid else "absent"
            print(f"  {name:18} {state:8} (file guid {'found' if has_guid else 'not found'},"
                  f" ui name {'found' if has_ui else 'not found'})")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
