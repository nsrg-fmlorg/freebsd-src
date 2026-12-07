#!/bin/sh
# t-xdacl-local.sh: ACL_TYPE_NFS4 and ACL_TYPE_NFS4X on ZFS, on the machine
# itself, with the kernel's switch vfs.acl_nfs4_extwho as it comes (off)
# and then on.  The release's /bin/getfacl and /bin/setfacl are the
# programs that know only ACL_TYPE_NFS4; the built ones use the new type.
# What the object holds is read with the new type each time.
. /var/tmp/or/ci/lib.sh
proof
B=$O/bin
T=/tank/s/xl
truth() { echo "    whole: $($B/acltype get 5 $1 | tr '\n' ' ' | sed 's/  */ /g')"; }
old() { echo "    old:   $($B/acltype get 4 $1 | tr '\n' ' ' | sed 's/  */ /g')"; }
mk() { # file first|between|last
	rm -f $1; echo a > $1; chown m1:proj $1
	case $2 in
	first)   s="owner_rights@:c::allow,user:2003:r::allow,group:proj:rw::allow,everyone@:c::allow";;
	between) s="user:2003:r::allow,owner_rights@:c::allow,group:proj:rw::allow,everyone@:c::allow";;
	last)    s="user:2003:r::allow,group:proj:rw::allow,everyone@:c::allow,owner_rights@:c::allow";;
	esac
	$B/acltype set 5 $1 "$s" >/dev/null
}
sysctl vfs.acl_nfs4_extwho
rm -rf $T; mkdir -p $T
echo "--- tank/d (default aclinherit) through each type"
mk /tank/d/xl first; truth /tank/d/xl; old /tank/d/xl
for b in 0 1; do
	sysctl vfs.acl_nfs4_extwho=$b
	echo; echo "##### vfs.acl_nfs4_extwho=$b"
	for sh in first between last; do
		f=$T/f-$sh; echo "=== OWNER_RIGHTS@ $sh"
		mk $f $sh; truth $f; old $f
		echo "  release getfacl:"; /bin/getfacl -q $f 2>&1 | sed 's/^/    /'
		echo "  built getfacl:"; $B/getfacl -q $f 2>&1 | sed 's/^/    /'
		echo "--- written back as read, release (getfacl | setfacl -b -M)"
		/bin/getfacl -q $f > /var/tmp/xl.txt 2>&1
		/bin/setfacl -b -M /var/tmp/xl.txt $f; echo "  rc=$?"; truth $f
		echo "--- written back as read, acltype get 4 | set 4"
		mk $f $sh; a=$($B/acltype get 4 $f | tr '\n' ',' | sed 's/,$//')
		$B/acltype set 4 $f "$a"; truth $f
		echo "--- release setfacl -m u:out:r::allow (added in front)"
		mk $f $sh; /bin/setfacl -m u:out:r::allow $f; echo "  rc=$?"; truth $f
		echo "--- release setfacl -a 3 u:out:r::allow (added at the end)"
		mk $f $sh; /bin/setfacl -a 3 u:out:r::allow $f; echo "  rc=$?"; truth $f
		echo "--- release setfacl -x 0 (the first it shows taken out)"
		mk $f $sh; /bin/setfacl -x 0 $f; echo "  rc=$?"; truth $f
		echo "--- release setfacl -b"
		mk $f $sh; /bin/setfacl -b $f; echo "  rc=$?"; truth $f
		echo "--- OWNER_RIGHTS@ set through ACL_TYPE_NFS4"
		mk $f $sh; $B/acltype set 4 $f "owner_rights@:C::deny,everyone@:r::allow"
		truth $f
		echo "--- through ACL_TYPE_NFS4X: taken out, then moved"
		$B/acltype set 5 $f "user:2003:r::allow,everyone@:c::allow"; truth $f
		mk $f $sh
		$B/acltype set 5 $f "everyone@:c::allow,owner_rights@:c::allow"; truth $f
	done
	echo "--- the member's chmod and setfacl, as ever"
	mk $T/m first
	as m1 "chmod 600 $T/m"
	as m1 "/bin/setfacl -m u:out:r::allow $T/m"
	as m1 "$B/setfacl -x owner_rights@:c::allow $T/m"
	truth $T/m
done
sysctl vfs.acl_nfs4_extwho=0
echo; echo "--- the kernel's notices (once per mount)"
dmesg | grep -E 'OWNER_RIGHTS@' | sort | uniq -c
