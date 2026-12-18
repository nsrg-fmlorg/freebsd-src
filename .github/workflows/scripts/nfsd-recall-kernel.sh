#!/bin/sh
# Cross-build GENERIC from src/ as cross-bootstrap-tools.yml does, with
# -Wextra on top of the kernel's own warnings and -Werror off, and list
# the warnings in the files the change touches.  The tip also gets its
# modules, installed into a tarball for the VM, and the sys/ tree for
# building the ZFS module against.
#   nfsd-recall-kernel.sh base|tip BASE TIP
set -eu
which=$1 BASE=$2 TIP=$3
top=$PWD
mkdir -p out
export MAKEOBJDIRPREFIX=$top/obj
mkdir -p $MAKEOBJDIRPREFIX
X="--cross-bindir=/usr/lib/llvm-18/bin TARGET=amd64 TARGET_ARCH=amd64"
extra="-Wextra -Wno-unused-parameter -Wno-sign-compare -Wno-missing-field-initializers"
cd src
./tools/build/make.py $X kernel-toolchain -s -j$(nproc) >$top/out/toolchain.log 2>&1 ||
    { tail -60 $top/out/toolchain.log; exit 1; }
mods=
[ $which = base ] && mods=NO_MODULES=yes
# clang 18 does not know the FRED instructions in dtrace_asm.S of main.
[ $which = tip ] && mods=WITHOUT_MODULES=dtrace
./tools/build/make.py $X KERNCONF=GENERIC $mods WERROR= "CWARNEXTRA=$extra" \
    buildkernel -s -j$(nproc) >$top/out/build.log 2>&1 ||
    { tail -80 $top/out/build.log; exit 1; }
tail -5 $top/out/build.log > $top/out/build-tail.txt
# The files the change touches, as the warnings name them.
git -c safe.directory='*' fetch -q --depth=50 origin "$BASE" "$TIP" 2>/dev/null || :
files=$(git -c safe.directory='*' diff --name-only "$BASE" "$TIP" -- '*.c' '*.h' |
    sed 's|^sys/||' | tr '\n' '|' | sed 's/|$//')
echo "files: $files"
grep 'warning:' $top/out/build.log | sed -E -e 's|^(\.\./)+||' -e 's|^.*/src/sys/||' -e 's/:[0-9]+:[0-9]+:/:/' |
    grep -E "^($files):" | sort -u > $top/out/warn.txt || :
echo "warnings in the build: $(grep -c 'warning:' $top/out/build.log || :)"
echo "in the files of the change: $(wc -l < $top/out/warn.txt)"
cat $top/out/warn.txt
[ $which = base ] && exit 0
./tools/build/make.py $X KERNCONF=GENERIC $mods -DNO_ROOT -DWITHOUT_KERNEL_SYMBOLS \
    DESTDIR=$top/kroot installkernel -s >$top/out/install.log 2>&1 ||
    { tail -40 $top/out/install.log; exit 1; }
tar -C $top/kroot/boot -czf $top/out/kernel.tgz kernel
tar -czf $top/out/sys.tgz --exclude=sys/contrib/device-tree --exclude=sys/dts \
    --exclude=sys/contrib/dev --exclude=sys/contrib/openzfs sys
ls -l $top/out
