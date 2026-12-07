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
echo "--- UFS refuses the tag"
mkdir -p /var/tmp/ufsd
as root "setfacl -m owner_rights@:c::allow /var/tmp/ufsd"
mount | grep ' / '
