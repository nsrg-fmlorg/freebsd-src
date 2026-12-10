#!/bin/sh
# build-tools.sh SRC: in the VM, after build.sh.  Builds, with the acl(3)
# of the tree, cp and find of the tree, and from /var/tmp/or/ext (put
# there by the workflow): bsdtar of the libarchive branch, libsunacl of
# its branch, and Samba of its branch against that libsunacl.  Nothing of
# the release is replaced.
#	/var/tmp/or/bin/{cp,find,bsdtar}
#	/var/tmp/or/sunacl/{include,lib}
#	/var/tmp/or/samba
set -eu
S=$1
O=/var/tmp/or
E=$O/ext
J=$(sysctl -n hw.ncpu)
I=$O/inc
date

echo "=== cp, find"
cc -O2 -D_ACL_PRIVATE -I$I -o $O/bin/cp $S/bin/cp/*.c $O/obj/libacl.a
mkdir -p $O/obj/find
yacc -o $O/obj/find/getdate.c $S/usr.bin/find/getdate.y
cc -O2 -I$I -I$S/usr.bin/find -o $O/bin/find $S/usr.bin/find/*.c \
    $O/obj/find/getdate.c $O/obj/libacl.a
ls -l $O/bin/cp $O/bin/find

echo "=== acl(3) of the tree, position independent, for libsunacl"
mkdir -p $O/obj/aclpic
P=$S/lib/libc/posix1e
for f in $P/acl_*.c $S/sys/kern/subr_acl_nfs4.c; do
	b=$(basename $f .c)
	[ $b = acl_compat ] && continue
	cc -O2 -fPIC -D_ACL_PRIVATE -I$I -I$S/lib/libc/include -I$P -c $f \
	    -o $O/obj/aclpic/$b.o
done

echo "=== libsunacl"
L=$O/sunacl
mkdir -p $L/include $L/lib
(cd $E/libsunacl && git log -1 --format='%h %s' 2>/dev/null || true)
cc -O2 -fPIC -D_ACL_PRIVATE -D'__FBSDID(x)=' -I$I -c $E/libsunacl/libsunacl.c \
    -o $O/obj/libsunacl.o
cc -O2 -fPIC -D_ACL_PRIVATE -D'__FBSDID(x)=' -I$I -c \
    $E/libsunacl/opensolaris_acl.c -o $O/obj/opensolaris_acl.o
# -Bsymbolic: its acl_*() are the tree's, not the release's libc ones.
cc -shared -Wl,-Bsymbolic -Wl,-soname,libsunacl.so.1 -o $L/lib/libsunacl.so.1 \
    $O/obj/libsunacl.o $O/obj/opensolaris_acl.o $O/obj/aclpic/*.o
ln -sf libsunacl.so.1 $L/lib/libsunacl.so
cp $E/libsunacl/sunacl.h $L/include/
ls -l $L/lib $L/include

echo "=== star, run with the tree's acl(3) put in front of libc's"
cc -shared -o $O/lib/libacltree.so $O/obj/aclpic/*.o
(cd $E/schilytools && make COPTX="-I$I" >$O/out/star-build.log 2>&1) ||
    { grep -n 'error' $O/out/star-build.log | head -20; tail -20 $O/out/star-build.log; exit 1; }
st=$(find $E/schilytools/star/OBJ -name star -type f | head -1)
cp $st $O/bin/star
LD_PRELOAD=$O/lib/libacltree.so $O/bin/star -version 2>&1 | head -2

echo "=== libarchive (bsdtar)"
mkdir -p $O/obj/la
(cd $O/obj/la && cmake -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_FLAGS="-I$I" \
    -DCMAKE_C_STANDARD_LIBRARIES="$O/obj/libacl.a" \
    -DENABLE_TEST=OFF -DENABLE_CPIO=OFF -DENABLE_CAT=OFF -DENABLE_UNZIP=OFF \
    -DBUILD_SHARED_LIBS=OFF -DENABLE_OPENSSL=OFF -DENABLE_LIBXML2=OFF \
    -DENABLE_EXPAT=OFF $E/libarchive >$O/out/la-cmake.log 2>&1) ||
    { tail -30 $O/out/la-cmake.log; exit 1; }
grep -E 'ARCHIVE_ACL' $O/obj/la/build/config.h $O/obj/la/config.h 2>/dev/null || true
(cd $O/obj/la && ninja -j$J bsdtar >$O/out/la-build.log 2>&1) ||
    { grep -n 'error' $O/out/la-build.log | head -20; tail -20 $O/out/la-build.log; exit 1; }
cp $O/obj/la/bin/bsdtar $O/bin/bsdtar
$O/bin/bsdtar --version
nm $O/bin/bsdtar | grep -c ' T acl_' || true

echo "=== Samba"
date
cd $E/samba
export CPPFLAGS="-I$L/include -I/usr/local/include"
export LDFLAGS="-L$L/lib -Wl,-rpath,$L/lib -L/usr/local/lib -lintl"
./configure --prefix=$O/samba --without-ad-dc --disable-python \
    --without-ldap --without-ads --without-json --without-libarchive \
    --without-pam --without-winbind --without-quotas --without-systemd \
    --without-gpgme --disable-cups --disable-iprint --without-regedit \
    --without-lttng --without-libunwind --without-dmapi --without-fam \
    --without-ldb-lmdb --with-shared-modules='!vfs_streams_xattr' \
    >$O/out/samba-configure.log 2>&1 ||
    { tail -40 $O/out/samba-configure.log; exit 1; }
grep -n 'sunacl' $O/out/samba-configure.log | head
grep -n 'HAVE_FREEBSD_SUNACL_H\|HAVE_ACL\b' bin/default/include/config.h | head
make -j$J >$O/out/samba-build.log 2>&1 ||
    { grep -n 'error' $O/out/samba-build.log | head -30; tail -30 $O/out/samba-build.log; exit 1; }
make install >$O/out/samba-install.log 2>&1 ||
    { tail -30 $O/out/samba-install.log; exit 1; }
ls $O/samba/sbin $O/samba/bin | head -40
ls $O/samba/lib/vfs | grep -E 'zfsacl|nfs4' || true
ldd $O/samba/lib/vfs/zfsacl.so | grep sunacl
date
