#!/bin/sh
# t-control.sh [built]: areas without OWNER_RIGHTS@, to be run by the
# release's kernel and tools and by the built ones.  The two outputs have
# to be the same.
. /var/tmp/or/ci/lib.sh
[ "${1:-}" = built ] && built
proof >&2
P=$O/pool
mkdir -p $P
rm -f $P/ctl.img; truncate -s 256m $P/ctl.img
zpool create -f -m /ctl ctl $P/ctl.img || exit 1
zfs create -o aclinherit=passthrough -o aclmode=passthrough ctl/s
zfs create ctl/d
zfs create -o aclmode=restricted ctl/r
area /ctl/s/stock "$GRP"
area /ctl/s/full "$GRPFULL"
area /ctl/d/stock "$GRP"
area /ctl/r/stock "$GRP"
tools /ctl/s/stock 'passthrough, members without write_acl'
tools /ctl/s/full 'passthrough, members with full_set'
tools /ctl/d/stock 'the default aclmode and aclinherit'
tools /ctl/r/stock 'aclmode=restricted'
zpool destroy ctl
