#!/bin/sh
# t-exid-fbsd.sh MINOR SRV CLI: the NFSv4 client of the booted kernel
# against the server in the same kernel, the server's
# vfs.nfsd.exchid_extwho set to SRV and the client's vfs.nfs.exchid_extwho
# to CLI.  The client is a new one where both are the same bit and not 0;
# a client whose bit the server refuses sends its EXCHANGE_ID again
# without it and is an old one, as is one set to 0.  The built getfacl and
# setfacl take ACL_TYPE_NFS4X where the client says it has it.  What the
# server holds is read on /tank/s with the new type.  Each check prints ok
# or FAILED; the last line counts the FAILED ones.
. /var/tmp/or/ci/lib.sh
built
V=$1 SRV=$2 CLI=$3
m=/mnt/xe
B=$O/bin
new=0
[ "$SRV" != 0 ] && [ "$SRV" = "$CLI" ] && [ "$V" != 0 ] && new=1
sysctl vfs.nfsd.exchid_extwho=$SRV vfs.nfs.exchid_extwho=$CLI vfs.acl_nfs4_extwho=0
echo "minor $V server $SRV client $CLI: expect a$( [ $new = 1 ] && echo ' new' || echo 'n old') client"
fails=0 count=0
chk() { # what got want
	count=$((count + 1))
	if [ "$2" = "$3" ]; then echo "ok     $1: got $2"
	else echo "FAILED $1: got $2, want $3"; fails=$((fails + 1)); fi
}
has() { $B/acltype get 5 $1 | grep -c "$2" | tr -d ' '; }
D=/tank/s/xe$V-$SRV-$CLI; rm -rf $D; mkdir $D; chown root:proj $D; chmod 770 $D
$B/acltype set 5 $D "owner_rights@:c:fd:allow,group:proj:rwxpDdaARWcs:fd:allow,owner@:full_set::allow" >/dev/null
mk() { rm -f $f; su -m m1 -c "umask 022; echo a > $f"; }
mkdir -p $m
mount -t nfs -o nfsv4,minorversion=$V 127.0.0.1:/tank/s $m
chk "mount" $? 0
f=$m/xe$V-$SRV-$CLI/f
S=$D/f
mk
chk "f has the inherited owner_rights@ on the server" "$(has $S owner_rights@)" 1
n=$(getfacl -q $f 2>/dev/null | grep -c owner_rights@)
chk "getfacl through the client shows owner_rights@" "$n" $new
$B/acltype get 5 $f >/dev/null 2>&1
chk "ACL_TYPE_NFS4X through the client reads" $? $((1 - new))
n=$($B/acltype get 4 $f 2>/dev/null | grep -c owner_rights@)
chk "ACL_TYPE_NFS4 through the client shows owner_rights@" "$n" 0
getfacl -q $f >/var/tmp/xe.txt 2>/dev/null; setfacl -b -M /var/tmp/xe.txt $f
chk "getfacl | setfacl -M: rc" $? 0
chk "getfacl | setfacl -M: owner_rights@ on the server" "$(has $S owner_rights@)" 1
setfacl -m u:out:r::allow $f
chk "setfacl -m u:out:r: rc" $? 0
chk "setfacl -m u:out:r: owner_rights@ on the server" "$(has $S owner_rights@)" 1
chk "setfacl -m u:out:r: user:out on the server" "$(has $S user:out)" 1
$B/acltype set 4 $f "user:out:r::allow,owner@:rw::allow,everyone@:r::allow" >/dev/null 2>&1
chk "ACL_TYPE_NFS4 without it: rc" $? 0
chk "ACL_TYPE_NFS4 without it: owner_rights@ on the server" "$(has $S owner_rights@)" 1
$B/acltype set 4 $f "owner_rights@:C::deny,owner@:rw::allow,everyone@:r::allow" >/dev/null 2>&1
chk "ACL_TYPE_NFS4 with owner_rights@:C::deny: refused" $? 1
chk "ACL_TYPE_NFS4 with owner_rights@:C::deny: on the server" "$(has $S owner_rights@:-*C)" 0
$B/acltype set 5 $f "owner_rights@:C::deny,owner@:rw::allow,everyone@:r::allow" >/dev/null 2>&1
chk "ACL_TYPE_NFS4X with owner_rights@:C::deny: rc" $? $((1 - new))
chk "ACL_TYPE_NFS4X with owner_rights@:C::deny: set as given" "$(has $S owner_rights@:-*C)" $new
if [ $new = 1 ]; then
	$B/acltype set 5 $f "user:out:r::allow,owner@:rw::allow,everyone@:r::allow" >/dev/null 2>&1
	chk "ACL_TYPE_NFS4X without it: rc" $? 0
	chk "ACL_TYPE_NFS4X without it: owner_rights@ gone on the server" "$(has $S owner_rights@)" 0
	mk; setfacl -x owner_rights@:c::allow $f
	chk "setfacl -x owner_rights@:c::allow: rc" $? 0
	chk "setfacl -x owner_rights@:c::allow: gone on the server" "$(has $S owner_rights@)" 0
	d=$m/xe$V-$SRV-$CLI/cr; mkdir $d
	setfacl -m creator_owner@:rwxp:fdi:allow,creator_group@:rx:fdi:allow $d
	chk "setfacl -m creator_owner@,creator_group@: rc" $? 0
	chk "creator_owner@ on the server" "$(has $D/cr creator_owner@)" 1
	n=$(getfacl -q $d | grep -c creator_)
	chk "getfacl through the client shows creator_owner@ and creator_group@" "$n" 2
fi
mk; as m1 "chmod 600 $f"
chk "the member's chmod: owner_rights@ on the server" "$(has $S owner_rights@)" 1
umount $m
echo "checks: $count"
echo "unexpected: $fails"
sysctl vfs.nfsd.exchid_extwho=0 vfs.nfs.exchid_extwho=0 >/dev/null
