#!/bin/sh
# t-nfs-fbsd.sh MINOR: the areas t-local.sh made in tank/s, through the
# NFSv4 client of this kernel, mounted from the server in the same kernel.
# The ACL the server holds is read on /tank/s directly.
. /var/tmp/or/ci/lib.sh
built
proof
V=$1
m=/mnt/s
mkdir -p $m
mount -t nfs -o nfsv4,minorversion=$V 127.0.0.1:/tank/s $m
echo "mount rc=$?"; mount | grep " $m "
echo "--- the areas as the client shows them"
for d in or stock; do
	echo "  $m/$d"; getfacl -q $m/$d 2>&1 | sed 's/^/    /'
	echo "  getfacl rc=$?"
done
fresh $m/or/f
echo "  $m/or/f"; getfacl $m/or/f 2>&1 | sed 's/^/    /'
echo "  as the server has it"; getfacl -q /tank/s/or/f | sed 's/^/    /'
tools $m/or "OWNER_RIGHTS@ through the FreeBSD client, 4.$V" /tank/s/or
echo; echo "--- root writes back what getfacl shows (getfacl | setfacl -M)"
f=$m/or/f; fresh $f
getfacl -q $f >/var/tmp/acl.txt 2>/var/tmp/acl.err
echo "  getfacl rc=$? lines=$(wc -l </var/tmp/acl.txt)"
sed 's/^/    /' /var/tmp/acl.txt /var/tmp/acl.err
setfacl -b -M /var/tmp/acl.txt $f; echo "  setfacl -b -M rc=$?"
echo "  as the server has it"; getfacl -q /tank/s/or/f | sed 's/^/    /'
state $f /tank/s/or/f
echo "--- root adds an entry (setfacl -m u:out:r)"
fresh $f; setfacl -m u:out:r::allow $f; echo "  setfacl -m rc=$?"
echo "  as the server has it"; getfacl -q /tank/s/or/f | sed 's/^/    /'
state $f /tank/s/or/f
echo "--- root strips the ACL (setfacl -b)"
fresh $f; setfacl -b $f; echo "  setfacl -b rc=$?"
echo "  as the server has it"; getfacl -q /tank/s/or/f | sed 's/^/    /'
echo "--- root makes an area from the client"
rm -rf $m/nfs$V; mkdir $m/nfs$V; chown root:proj $m/nfs$V; chmod 770 $m/nfs$V
setfacl -m "$ORI,$GRP" $m/nfs$V; echo "  setfacl rc=$?"
echo "  as the server has it"; getfacl -q /tank/s/nfs$V | sed 's/^/    /'
as m1 "sh -c 'echo a > $m/nfs$V/f; chmod 600 $m/nfs$V/f'"
[ -e /tank/s/nfs$V/f ] && getfacl -q /tank/s/nfs$V/f | sed 's/^/    /'
umount $m || umount -f $m; echo "umount rc=$?"
