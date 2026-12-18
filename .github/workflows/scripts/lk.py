#!/usr/bin/env python3
# Take a read (sh) or write (ex) POSIX lock on PATH without waiting,
# opening it read-only or read-write to match, and print the outcome.
import errno, fcntl, os, sys
kind, path = sys.argv[1], sys.argv[2]
try:
    fd = os.open(path, os.O_RDONLY if kind == "sh" else os.O_RDWR)
except OSError as e:
    print("open: %s" % errno.errorcode[e.errno]); sys.exit(2)
try:
    fcntl.lockf(fd, (fcntl.LOCK_SH if kind == "sh" else fcntl.LOCK_EX) | fcntl.LOCK_NB)
    print("lock %s: OK" % kind)
    if len(sys.argv) > 3:
        import time; time.sleep(float(sys.argv[3]))
except OSError as e:
    print("lock %s: %s" % (kind, errno.errorcode[e.errno]))
