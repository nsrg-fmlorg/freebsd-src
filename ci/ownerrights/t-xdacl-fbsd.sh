#!/bin/sh
# t-xdacl-fbsd.sh MINOR: OWNER_RIGHTS@ through the NFSv4 client of the
# booted kernel, from the server in the same kernel, with the server's
# switches as they are set (vfs.nfsd.xdacl, vfs.acl_nfs4_extwho).  The
# built getfacl and setfacl take ACL_TYPE_NFS4X, the xdacl, where the
# client says the server has it, and ACL_TYPE_NFS4, the acl, elsewhere.
# What the server holds is read on /tank/s with the new type.
. /var/tmp/or/ci/lib.sh
built
proof
V=$1
m=/mnt/xs
B=$O/bin
sysctl vfs.nfsd.xdacl vfs.acl_nfs4_extwho vfs.nfsd.create_acl_asgiven
truth() { echo "    server: $($B/acltype get 5 $1 | tr '\n' ' ' | sed 's/  */ /g')"; }
D=/tank/s/xf$V; rm -rf $D; mkdir $D; chown root:proj $D; chmod 770 $D
$B/acltype set 5 $D "owner_rights@:c:fd:allow,group:proj:rwxpDdaARWcs:fd:allow,owner@:full_set::allow" >/dev/null
# Made through the client: a file made anew on the server would leave the
# client with a stale handle for the name.
mk() { rm -f $f; su -m m1 -c "umask 022; echo a > $f"; }
mkdir -p $m
mount -t nfs -o nfsv4,minorversion=$V 127.0.0.1:/tank/s $m
echo "mount rc=$?"
f=$m/xf$V/f
mk; echo "--- f as made by m1"; truth $D/f
echo "  getfacl through the client:"; getfacl -q $f 2>&1 | sed 's/^/    /'
echo "  acltype 4 and 5 through the client:"
$B/acltype get 4 $f 2>&1 | sed 's/^/    4: /'; $B/acltype get 5 $f 2>&1 | sed 's/^/    5: /'
echo "--- root writes back what getfacl shows (getfacl | setfacl -b -M)"
mk; getfacl -q $f >/var/tmp/xf.txt 2>/var/tmp/xf.err; setfacl -b -M /var/tmp/xf.txt $f
echo "  rc=$?"; truth $D/f
echo "--- root adds an entry (setfacl -m u:out:r::allow)"
mk; setfacl -m u:out:r::allow $f; echo "  rc=$?"; truth $D/f
echo "--- root strips the ACL (setfacl -b)"
mk; setfacl -b $f; echo "  rc=$?"; truth $D/f
echo "--- root takes OWNER_RIGHTS@ out (setfacl -x owner_rights@:c::allow)"
mk; setfacl -x owner_rights@:c::allow $f; echo "  rc=$?"; truth $D/f
echo "--- root puts OWNER_RIGHTS@ in through each type"
mk; $B/acltype set 5 $f "owner_rights@:C::deny,owner@:rw::allow,everyone@:r::allow"; truth $D/f
mk; $B/acltype set 4 $f "owner_rights@:C::deny,owner@:rw::allow,everyone@:r::allow"; truth $D/f
echo "--- the member, as ever"
mk; as m1 "chmod 600 $f"; as m1 "setfacl -m u:out:r::allow $f"; truth $D/f
umount $m
