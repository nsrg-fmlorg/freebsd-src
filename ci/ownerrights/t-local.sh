#!/bin/sh
# OWNER_RIGHTS@ (draft-ietf-nfsv4-acls-update-06 8.4.3) in a group area on
# ZFS, on the machine itself.  The pool stays imported for the NFS scripts.
. /var/tmp/or/ci/lib.sh
built
proof
mkdir -p $O/pool
truncate -s 512m $O/pool/tank.img
zpool create -f -m /tank tank $O/pool/tank.img; echo "zpool create rc=$?"
zpool get -H feature@acl_owner_rights tank
zfs create -o aclinherit=passthrough -o aclmode=passthrough tank/s
zfs create tank/d
zfs get -H -o name,property,value aclmode,aclinherit tank/s tank/d

echo; echo "### areas"
area /tank/s/or "$ORI,$GRP"
area /tank/s/full "$ORI,$GRPFULL"
area /tank/s/stock "$GRP"
area /tank/d/or "$ORI,$GRP"
zpool sync tank; zpool get -H feature@acl_owner_rights tank
tools /tank/s/or 'OWNER_RIGHTS@ read_acl only, members without write_acl'
tools /tank/s/full 'OWNER_RIGHTS@ read_acl only, members with full_set'
tools /tank/s/stock 'no OWNER_RIGHTS@, members without write_acl'
tools /tank/d/or 'OWNER_RIGHTS@ under the default aclmode and aclinherit'

echo; echo "### other forms of the entry"
mkdir /tank/s/x; chown m1:proj /tank/s/x
as root "setfacl -m owner_rights@:s::allow /tank/s/x"
getfacl -q /tank/s/x | sed 's/^/    /'
as m1 "getfacl -q /tank/s/x"
as m1 "chmod 700 /tank/s/x"
as root "setfacl -x owner_rights@:s::allow /tank/s/x"
as m1 "chmod 700 /tank/s/x"
as root "setfacl -m owner_rights@:C::deny /tank/s/x"
as m1 "chmod 750 /tank/s/x"
as root "setfacl -m owner_rights@:cC::allow /tank/s/x"
getfacl -q /tank/s/x | sed 's/^/    /'
as m1 "chmod 755 /tank/s/x"
getfacl -q /tank/s/x | sed 's/^/    /'
echo "--- inherit-only on a directory does not bind the directory itself"
mkdir /tank/s/y; chown m1:proj /tank/s/y
as root "setfacl -m owner_rights@:c:fdi:allow /tank/s/y"
as m1 "chmod 750 /tank/s/y"
as m1 "sh -c 'echo z > /tank/s/y/z; chmod 600 /tank/s/y/z'"
getfacl -q /tank/s/y/z | sed 's/^/    /'
echo "--- added to a file whose owner@ entry still grants write_acl"
rm -f /tank/s/e; su -m m1 -c "umask 022; echo e > /tank/s/e"
as root "setfacl -m owner_rights@:c::allow /tank/s/e"
getfacl -q /tank/s/e | sed 's/^/    /'
as m1 "chmod 600 /tank/s/e"
getfacl -q /tank/s/e | sed 's/^/    /'
as m1 "chmod 644 /tank/s/e"
echo "--- UFS with NFSv4 ACLs refuses the tag"
MD=$(mdconfig -at swap -s 64m)
newfs -q /dev/$MD >/dev/null; mkdir -p /mnt/ufs
mount -o nfsv4acls /dev/$MD /mnt/ufs; mount | grep ' /mnt/ufs '
mkdir /mnt/ufs/d
as root "setfacl -m g:proj:rwx:fd:allow /mnt/ufs/d"
as root "setfacl -m owner_rights@:c:fd:allow /mnt/ufs/d"
getfacl -q /mnt/ufs/d | sed 's/^/    /'
umount /mnt/ufs; mdconfig -d -u $MD
