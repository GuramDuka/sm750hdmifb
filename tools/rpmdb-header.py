#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Print selected fields of rpm package headers straight from rpmdb.sqlite.

Purpose: the rpm database keeps each installed package's immutable header as a
blob in its sqlite store.  When a transaction report names a package by header
number (hnum) and the rpm client refuses to say more, this reads that header
directly and prints name, epoch, version, release, arch, summary, size, build
time and the file list entries that match a few interesting substrings (gbm,
glvnd, sm750, nvidia).  It was used read-only to identify a skipped header
during the mesa packaging work.

It opens /usr/lib/sysimage/rpm/rpmdb.sqlite with mode=ro and never writes to
the database or to the filesystem.

Usage: rpmdb-header.py [--db PATH] HNUM...

Exit codes: 0 every requested header printed (missing ones are reported per
hnum), 2 bad usage, 1 database unavailable.

Provenance: written during the SM750 Mesa gallium work (T7 rpm header
inspection); recovered from scratch on 2026-12-03, scratch path
/mega/tmp/sm750/t7r3/hdr.py.
"""

import sqlite3
import struct
import sys

DEFAULT_DB = "file:/usr/lib/sysimage/rpm/rpmdb.sqlite?mode=ro"
MATCHES = ("gbm", "glvnd", "sm750", "nvidia")


def parse(blob):
    """Return helpers for STRING, STRING_ARRAY and INT32 header tags."""
    il, _dl = struct.unpack("!II", blob[:8])
    index = []
    offset = 8
    for _ in range(il):
        tag, typ, doff, cnt = struct.unpack("!IIII", blob[offset:offset + 16])
        index.append((tag, typ, doff, cnt))
        offset += 16
    data = blob[8 + 16 * il:]
    tags = {}
    for tag, typ, doff, cnt in index:
        tags.setdefault(tag, (typ, doff, cnt))

    def string(tag):
        if tag not in tags:
            return None
        typ, doff, _cnt = tags[tag]
        if typ != 6:  # STRING
            return None
        return data[doff:data.index(b"\0", doff)].decode("utf-8", "replace")

    def string_array(tag):
        if tag not in tags:
            return []
        typ, doff, cnt = tags[tag]
        if typ != 8:  # STRING_ARRAY
            return []
        values = []
        pos = doff
        for _ in range(cnt):
            end = data.index(b"\0", pos)
            values.append(data[pos:end].decode("utf-8", "replace"))
            pos = end + 1
        return values

    def int32(tag):
        if tag not in tags:
            return []
        typ, doff, cnt = tags[tag]
        if typ != 4:  # INT32
            return []
        return list(struct.unpack("!%di" % cnt, data[doff:doff + 4 * cnt]))

    return string, string_array, int32


def show(con, hnum):
    row = con.execute("select blob from Packages where hnum=?",
                      (hnum,)).fetchone()
    if not row:
        print(hnum, "MISSING")
        return
    string, string_array, int32 = parse(row[0])
    print("hnum", hnum)
    print(" name", string(1000), "epoch", string(1003), "version",
          string(1001), "release", string(1002), "arch", string(1022))
    print(" summary", (string(1004) or "")[:100])
    print(" size", int32(1009), "buildtime", int32(1006))
    dirs = string_array(1118)
    bases = string_array(1117)
    didx = int32(1116)
    print(" files", len(bases), "dirs", dirs[:5], "didx", didx[:5])
    for pat in MATCHES:
        hits = []
        for i in range(min(len(bases), len(didx))):
            directory = dirs[didx[i]]
            if pat in bases[i].lower() or pat in directory.lower():
                hits.append(directory + ("/" if not directory.endswith("/")
                                         else "") + bases[i])
        if hits:
            print(" match", pat, hits[:10])


def main(argv):
    db = DEFAULT_DB
    args = argv[1:]
    if args[:1] == ["--db"]:
        if len(args) < 2:
            sys.stderr.write("usage: rpmdb-header.py [--db PATH] HNUM...\n")
            return 2
        db = args[1]
        args = args[2:]
    if not args:
        sys.stderr.write("usage: rpmdb-header.py [--db PATH] HNUM...\n")
        return 2
    try:
        hnums = [int(arg) for arg in args]
    except ValueError:
        sys.stderr.write("rpmdb-header: header numbers must be integers\n")
        return 2
    try:
        con = sqlite3.connect(db, uri=True)
        for hnum in hnums:
            show(con, hnum)
    except sqlite3.Error as exc:
        sys.stderr.write("rpmdb-header: %s\n" % exc)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
