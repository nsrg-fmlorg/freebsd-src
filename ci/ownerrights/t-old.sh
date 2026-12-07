#!/bin/sh
# The release's kernel, ZFS module and tools against the pools the new
# ones made.  tank and tank2 have acl_owner_rights active, tank3 has it
# enabled and unused.
. /var/tmp/or/ci/lib.sh
proof
P=$O/pool
zpool import -d $P 2>&1 | grep -E 'pool:|state:|status:|action:|acl_owner|org\.'
for p in tank tank2; do
	zpool import -d $P $p; echo "  import $p rc=$?"
	zpool import -d $P -o readonly=on $p; echo "  import $p readonly rc=$?"
	zpool get -H readonly $p 2>&1
done
echo "--- what the old module makes of the entry"
getfacl -q /tank/s/or/n 2>&1 | sed 's/^/    /'
touch /tank/s/or/w; echo "  write rc=$?"
as m1 "chmod 600 /tank/s/or/n"
zpool export tank; zpool export tank2
zpool import -d $P tank3; echo "  import tank3 rc=$?"
zpool get -H readonly tank3; zpool get -H feature@acl_owner_rights tank3 2>&1
touch /tank3/q; echo "  write tank3 rc=$?"
