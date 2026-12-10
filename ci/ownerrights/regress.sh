#!/bin/sh
# regress.sh SRC [built]: tests/sys/acl of the tree, with the release's
# setfacl, getfacl and zpool or with the built ones.
. /var/tmp/or/ci/lib.sh
S=$1
T='00 01 02 03 04'
# 05 is about owner_rights@, which the release's setfacl cannot parse.
[ "${2:-}" = built ] && { built; T="$T 05"; }
proof >&2
cd $S/tests/sys/acl || exit 1
for t in $T; do
	echo "### $t.sh"
	sh ./$t.sh 2>$O/out/regress-$t.err
	echo "rc=$?"
	grep -c . $O/out/regress-$t.err | sed 's/^/stderr lines: /'
	grep -E -- '-- failed|commands \(' $O/out/regress-$t.err | cut -c1-120
	[ -z "${REGTAG:-}" ] || cp $O/out/regress-$t.err $O/out/regress-$REGTAG-$t.err
done
