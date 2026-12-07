#!/bin/sh
# excl.sh OUT NAME: the SETATTR after an exclusive create, by hand, against
# the areas t-local.sh made in tank/s.  The forward of port 2049 is up.
OUT=$1
{
	(cd "$HOME/pynfs/nfs4.0" && timeout 120 python3 ./excl40.py \
	    /tank/s/or /tank/s/stock)
	(cd "$HOME/pynfs/nfs4.1" && timeout 120 python3 ./excl41.py /tank/s/or)
} 2>&1 | tee "$OUT/excl-pynfs-$2.txt"
