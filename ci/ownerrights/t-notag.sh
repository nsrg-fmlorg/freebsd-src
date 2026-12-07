#!/bin/sh
# t-notag.sh: on the kernel whose NFS code has no who for the tag of
# OWNER_RIGHTS@, as it would be for a tag ZFS learnt first.  The server
# must fail a GETATTR of such an ACL instead of returning the rest of it,
# and the client must not send an ACL short of the entry.
. /var/tmp/or/ci/lib.sh
built
proof
m=/mnt/s
mkdir -p $m
fresh /tank/s/or/f; fresh /tank/s/stock/f
echo "--- the file on the server"
getfacl -q /tank/s/or/f | sed 's/^/    /'
mount -t nfs -o nfsv4,minorversion=1 127.0.0.1:/tank/s $m
echo "mount rc=$?"
echo "--- through the client: the attributes without the ACL"
ls -l $m/or/f; echo "  ls rc=$?"
ls $m/or >/dev/null; echo "  ls of the directory rc=$?"
echo "--- the ACL"
getfacl $m/or/f 2>&1 | sed 's/^/    /'
getfacl -q $m/or/f >/dev/null 2>&1; echo "  getfacl rc=$?"
echo "--- an ACL without the entry, in the same file system"
getfacl -q $m/stock/f 2>&1 | sed 's/^/    /'
getfacl -q $m/stock/f >/dev/null 2>&1; echo "  getfacl rc=$?"
echo "--- the client asked to send the entry"
setfacl -m owner_rights@:c::allow $m/stock/f; echo "  setfacl rc=$?"
echo "  as the server has it"; getfacl -q /tank/s/stock/f | sed 's/^/    /'
umount $m || umount -f $m; echo "umount rc=$?"
