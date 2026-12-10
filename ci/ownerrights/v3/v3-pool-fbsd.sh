#!/bin/sh
# v3-pool-fbsd.sh: the pool of t-local.sh, tank/s with aclmode and
# aclinherit passthrough, made with the built zpool and zfs.
. /var/tmp/or/ci/lib.sh
built
proof
mkdir -p $O/pool
truncate -s 512m $O/pool/tank.img
zpool create -f -m /tank tank $O/pool/tank.img; echo "zpool create rc=$?"
zpool get -H feature@acl_owner_rights tank
zfs create -o aclinherit=passthrough -o aclmode=passthrough tank/s
zfs get -H -o name,property,value aclmode,aclinherit tank/s
