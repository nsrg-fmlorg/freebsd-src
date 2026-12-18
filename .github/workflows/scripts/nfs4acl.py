#!/usr/bin/env python3
# Read or write system.nfs4_acl (the XDR of the NFSv4 acl attribute)
# raw, so that mask bits nfs4-acl-tools drops pass as they are.
#   nfs4acl.py get PATH
#   nfs4acl.py set PATH TYPE:FLAGHEX:MASKHEX:WHO ...  (TYPE A or D)
import os, struct, sys

def get(path):
    b = os.getxattr(path, "system.nfs4_acl")
    n, = struct.unpack(">I", b[:4]); o = 4
    for _ in range(n):
        t, f, m, l = struct.unpack(">IIII", b[o:o+16]); o += 16
        w = b[o:o+l].decode(); o += (l + 3) & ~3
        print("%s:0x%x:0x%08x:%s" % ({0: "A", 1: "D"}.get(t, str(t)), f, m, w))

def put(path, aces):
    b = struct.pack(">I", len(aces))
    for a in aces:
        t, f, m, w = a.split(":", 3)
        w = w.encode()
        b += struct.pack(">IIII", {"A": 0, "D": 1}[t], int(f, 16), int(m, 16), len(w))
        b += w + b"\0" * (((len(w) + 3) & ~3) - len(w))
    os.setxattr(path, "system.nfs4_acl", b)

try:
    if sys.argv[1] == "get":
        get(sys.argv[2])
    else:
        put(sys.argv[2], sys.argv[3:])
except OSError as e:
    print("%s: errno %d %s" % (sys.argv[1], e.errno, os.strerror(e.errno)))
    sys.exit(1)
