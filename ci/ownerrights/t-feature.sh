#!/bin/sh
# The acl_owner_rights feature.  After t-local.sh, which left tank
# imported with the feature active.  Leaves tank2 (active) and tank3
# (enabled, never used) exported for the release's kernel to try.
. /var/tmp/or/ci/lib.sh
built
proof
P=$O/pool
zpool get -H feature@acl_owner_rights tank
echo "--- send | recv within the pool"
zfs snapshot tank/s@a && zfs send tank/s@a | zfs recv tank/r
echo "  send|recv rc=$?"
getfacl -q /tank/r/or/n 2>&1 | sed 's/^/    /'
as m1 "sh -c 'echo q > /tank/r/or/q; chmod 600 /tank/r/or/q'"

echo "--- a pool with the feature disabled"
truncate -s 256m $P/tank2.img
zpool create -f -o feature@acl_owner_rights=disabled -m /tank2 tank2 \
    $P/tank2.img; echo "  create tank2 rc=$?"
zfs set aclinherit=passthrough tank2; zfs set aclmode=passthrough tank2
zpool get -H feature@acl_owner_rights tank2
mkdir /tank2/d
setfacl -m 'g:wheel:rwx:fd:allow' /tank2/d
echo "  setfacl without owner_rights@ rc=$?"
setfacl -m 'owner_rights@:c:fd:allow' /tank2/d
echo "  setfacl owner_rights@ rc=$?"
getfacl -q /tank2/d | sed 's/^/    /'
zfs send tank/s@a | zfs recv tank2/r; echo "  recv into tank2 rc=$?"
zpool get -H feature@acl_owner_rights tank2
echo "--- enable it, then the same"
zpool set feature@acl_owner_rights=enabled tank2
zpool get -H feature@acl_owner_rights tank2
setfacl -m 'owner_rights@:c:fd:allow' /tank2/d
echo "  setfacl owner_rights@ rc=$?"
getfacl -q /tank2/d | sed 's/^/    /'
zpool sync tank2; zpool get -H feature@acl_owner_rights tank2
zfs send tank/s@a | zfs recv tank2/r; echo "  recv into tank2 rc=$?"
getfacl -q /tank2/r/or/n 2>&1 | sed 's/^/    /'
echo "--- a pool that has the feature and never uses it"
truncate -s 256m $P/tank3.img
zpool create -f -m /tank3 tank3 $P/tank3.img; echo p > /tank3/p
mkdir /tank3/d; chmod 777 /tank3/d
zpool get -H feature@acl_owner_rights tank3
zpool export tank2; zpool export tank3
