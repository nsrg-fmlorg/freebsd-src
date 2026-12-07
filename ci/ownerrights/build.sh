#!/bin/sh
# build.sh SRC: in the VM, with the compiler of the release it runs.  Builds
# setfacl and getfacl with the acl(3) of the tree, libzfs with zpool and
# zfs, and two kernels with the ZFS module:
#	/boot/kernel.or	the whole series
#	/boot/kernel.so	the same with nfs_commonacl.c as of the nfsd commit,
#			so the NFS client in it does not know OWNER_RIGHTS@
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
cp $S/sys/sys/acl.h $I/sys/acl.h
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

echo "=== the kernel whose client does not know the who"
cp $S/sys/fs/nfs/nfs_commonacl.c $O/obj/nfs_commonacl.c.full
cp $O/srvonly/nfs_commonacl.c $S/sys/fs/nfs/nfs_commonacl.c
(cd $K && $KM >$O/out/kernel-so.log 2>&1) ||
    { tail -30 $O/out/kernel-so.log; exit 1; }
(cd $K && $KM KODIR=/boot/kernel.so install >>$O/out/kinstall.log 2>&1) ||
    { tail -30 $O/out/kinstall.log; exit 1; }
cp $O/obj/nfs_commonacl.c.full $S/sys/fs/nfs/nfs_commonacl.c
touch $S/sys/fs/nfs/nfs_commonacl.c
ls -l /boot/kernel.or /boot/kernel.so
sha256 /boot/kernel/kernel /boot/kernel.or/kernel /boot/kernel.so/kernel \
    /boot/kernel/zfs.ko /boot/kernel.or/zfs.ko /boot/kernel.so/zfs.ko
df -h / | tail -1
tar -C / --zstd -cf $O/out/built.tar.zst boot/kernel.or boot/kernel.so \
    var/tmp/or/bin var/tmp/or/lib
ls -l $O/out/built.tar.zst
