#!/bin/sh
# pynfs.sh OUT: pynfs on the runner, for the scripts that speak NFSv4 to the
# server themselves through the forward of port 2049.
set -eu
OUT=$1
REV=cd4701827a8261fedbfb4c6e39029fb9671321a6
[ -d "$HOME/pynfs" ] && exit 0
sudo apt-get install -y -q libkrb5-dev python3-dev swig python3-gssapi \
    python3-ply python3-setuptools >/dev/null
git clone -q git://git.linux-nfs.org/projects/cdmackay/pynfs.git "$HOME/pynfs"
git -C "$HOME/pynfs" checkout -q "$REV"
(cd "$HOME/pynfs" && python3 setup.py build) >"$OUT/pynfs-build.log" 2>&1 ||
    { tail -20 "$OUT/pynfs-build.log"; exit 1; }
cp "$(dirname "$0")/excl40.py" "$HOME/pynfs/nfs4.0/"
cp "$(dirname "$0")/excl41.py" "$HOME/pynfs/nfs4.1/"
