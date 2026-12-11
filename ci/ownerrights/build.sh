#!/bin/sh
# build.sh SRC: in the VM, with the compiler of the release it runs.  Builds
# setfacl and getfacl with the acl(3) of the tree, libzfs with zpool and
# zfs, and the kernel with the ZFS module:
#	/boot/kernel.or		the tree
#	/boot/kernel.NAME	the same with the files under
#				/var/tmp/or/variants/NAME in place of the
#				tree's, for each NAME there
# Nothing of the release is replaced; the tools go to /var/tmp/or.
set -eu
S=$1
O=/var/tmp/or
J=$(sysctl -n hw.ncpu)
mkdir -p $O/bin $O/lib $O/out $O/obj/acl
uname -a
df -h / /usr /var/tmp | sort -u
sysctl hw.ncpu hw.physmem
cc --version | head -1
kldstat
ls /usr/src 2>/dev/null | head -3

echo "=== setfacl, getfacl"
I=$O/inc
mkdir -p $I/sys
cp $S/sys/sys/acl.h $S/sys/sys/unistd.h $I/sys/
P=$S/lib/libc/posix1e
for f in $P/acl_*.c $S/sys/kern/subr_acl_nfs4.c; do
	b=$(basename $f .c)
	# The symbol versions of acl_compat.c only make sense in libc.
	[ $b = acl_compat ] && continue
	cc -O2 -D_ACL_PRIVATE -I$I -I$S/lib/libc/include -I$P -c $f \
	    -o $O/obj/acl/$b.o
done
rm -f $O/obj/libacl.a
ar rcs $O/obj/libacl.a $O/obj/acl/*.o
cc -O2 -I$I -o $O/bin/setfacl $S/bin/setfacl/*.c $O/obj/libacl.a
cc -O2 -I$I -o $O/bin/getfacl $S/bin/getfacl/*.c $O/obj/libacl.a
cc -O2 -I$I -o $O/bin/acltype $O/ci/acltype.c $O/obj/libacl.a
# ls and mv with the acl(3) of the tree: acl_is_trivial_np() decides the
# "+" of ls -l and whether mv copies an ACL (tests/sys/acl).
cc -O2 -I$I -o $O/bin/ls $S/bin/ls/*.c $O/obj/libacl.a -lutil
cc -O2 -I$I -o $O/bin/mv $S/bin/mv/mv.c $O/obj/libacl.a
# mountd with the tree's sys/mount.h, for -extwho in exports(5).
cp $S/sys/sys/mount.h $I/sys/
cc -O2 -I$I -I$S/sbin/mount -o $O/bin/mountd $S/usr.sbin/mountd/mountd.c \
    $S/sbin/mount/getmntopts.c -lutil
ls -l $O/bin

echo "=== libzfs, zpool, zfs"
M="make -j$J WITHOUT_TESTS=yes WITHOUT_MAN=yes WITHOUT_DEBUG_FILES=yes"
# libspl is linked into zpool and zfs and is not installed anywhere.
for l in libspl libzfs; do
	(cd $S/cddl/lib/$l && $M >$O/out/$l.log 2>&1) ||
	    { tail -40 $O/out/$l.log; exit 1; }
done
L=$(cd $S/cddl/lib/libzfs && make -V .OBJDIR)
cp $L/libzfs.so.* $O/lib/
for p in zpool zfs; do
	(cd $S/cddl/sbin/$p && $M LDFLAGS=-L$L >$O/out/$p.log 2>&1) ||
	    { tail -40 $O/out/$p.log; exit 1; }
	cp "$(cd $S/cddl/sbin/$p && make -V .OBJDIR)/$p" $O/bin/
done
ls -l $O/bin $O/lib
LD_LIBRARY_PATH=$O/lib ldd $O/bin/zpool | grep libzfs

echo "=== kernel"
cat >$S/sys/amd64/conf/ORIGHTS <<C
include GENERIC
ident ORIGHTS
options INVARIANTS
options INVARIANT_SUPPORT
makeoptions MODULES_OVERRIDE="zfs"
C
(cd $S/sys/amd64/conf && config ORIGHTS)
K=$S/sys/amd64/compile/ORIGHTS
# DEBUG= leaves -g out: the symbols are not used and cost time and disk.
KM="make -j$J DEBUG="
date
(cd $K && $KM >$O/out/kernel.log 2>&1) || {
	grep -n -E 'error:|\*\*\* ' $O/out/kernel.log | head -40
	tail -30 $O/out/kernel.log; exit 1; }
date
(cd $K && $KM KODIR=/boot/kernel.or install >$O/out/kinstall.log 2>&1) ||
    { tail -30 $O/out/kinstall.log; exit 1; }

for v in $(ls $O/variants); do
	echo "=== kernel.$v"
	(cd $O/variants/$v && find . -type f) >$O/obj/swapped
	tar -C $S -cf $O/obj/full.tar -T $O/obj/swapped
	# -m: the files have to look newer than the objects made from the
	# others.
	tar -C $O/variants/$v -cf - . | tar -C $S -xmf -
	cat $O/obj/swapped
	(cd $K && $KM >$O/out/kernel-$v.log 2>&1) || {
		grep -n -E 'error:|\*\*\* ' $O/out/kernel-$v.log | head -40
		tail -30 $O/out/kernel-$v.log; exit 1; }
	(cd $K && $KM KODIR=/boot/kernel.$v install >>$O/out/kinstall.log 2>&1) ||
	    { tail -30 $O/out/kinstall.log; exit 1; }
	tar -C $S -xf $O/obj/full.tar
	(cd $S && xargs touch) <$O/obj/swapped
done
ls -ld /boot/kernel.*
sha256 /boot/kernel/kernel /boot/kernel.*/kernel /boot/kernel/zfs.ko \
    /boot/kernel.*/zfs.ko
df -h / | tail -1
(cd / && tar --zstd -cf $O/out/built.tar.zst boot/kernel.* var/tmp/or/bin \
    var/tmp/or/lib)
ls -l $O/out/built.tar.zst
