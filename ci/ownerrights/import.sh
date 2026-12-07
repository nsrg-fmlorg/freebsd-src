#!/bin/sh
# import.sh POOL: after a reboot, with the built zpool.
. /var/tmp/or/ci/lib.sh
built
kldstat -q -m zfs || kldload zfs
zpool import -d $O/pool "$1"; echo "import $1 rc=$?"
zpool get -H feature@acl_owner_rights "$1"
