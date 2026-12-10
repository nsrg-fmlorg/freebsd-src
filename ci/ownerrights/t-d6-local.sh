#!/bin/sh
# draft-ietf-nfsv4-acls-update-06 on the machine itself: the mask bits from
# the mode (6.3), deletion (8.3.20), the extended attribute bits (8.3.1,
# 8.3.8), O_APPEND under APPEND_DATA (8.3.6), aclmode=full (10.7.1).  On
# its own dataset, destroyed at the end.
. /var/tmp/or/ci/lib.sh
built
proof
sysctl vfs.zfs.acl_trivial_old vfs.zfs.acl_delete_old vfs.zfs.acl_mode_old
zfs create -o aclmode=passthrough -o aclinherit=passthrough tank/d6l
D=/tank/d6l
chmod 777 $D

echo; echo "### 6.3 a chmod, and getfacl"
for m in 0 1; do
	sysctl vfs.zfs.acl_trivial_old=$m
	rm -f $D/m; echo x > $D/m; chmod 644 $D/m
	getfacl -q $D/m | sed 's/^/    /'
	ls -l $D/m | cut -c1-11
done
sysctl vfs.zfs.acl_trivial_old=0

echo; echo "### 6.3 ls -l of a file whose ACL ZFS made from the mode"
ls -l $D/m | cut -c1-11
[ "$(ls -l $D/m | cut -c11)" = " " ] && echo "ok     no + on a trivial ACL" ||
    echo "FAILED a + on a trivial ACL"

echo; echo "### 10.5 the mode read back after chmod, by each computation"
for old in 0 1 2; do
	sysctl vfs.zfs.acl_mode_old=$old
	for m in 754 457 640 407 070 1777; do
		chmod $m $D/m; printf ' %s->%s' $m $(stat -f %Lp $D/m)
	done; echo
	# Every one of the 512 modes, by chmod and stat, then with chown.
	bad=0; badc=0; m=0
	while [ $m -lt 512 ]; do
		o=$(printf %o $m)
		chmod $o $D/m
		[ "$(stat -f %Lp $D/m)" = "$o" ] || bad=$((bad + 1))
		chown m$((m % 2 + 1)) $D/m
		[ "$(stat -f %Lp $D/m)" = "$o" ] || badc=$((badc + 1))
		m=$((m + 1))
	done
	echo "  acl_mode_old=$old: of 512 modes, $bad do not read back after chmod, $badc after chown"
	if [ $old = 2 ]; then
		[ $bad -gt 0 ] && echo "ok     some differ under 2" || echo "FAILED none differ under 2"
	else
		[ $bad = 0 ] && [ $badc = 0 ] && echo "ok     all read back" ||
		    echo "FAILED not all read back"
	fi
done
sysctl vfs.zfs.acl_mode_old=0

echo; echo "### 8.3.1 the extended attribute permissions in getfacl and setfacl"
for old in 1 0; do
	sysctl vfs.zfs.acl_trivial_old=$old >/dev/null
	rm -f $D/t$old; echo x > $D/t$old; chmod 644 $D/t$old
	getfacl -q $D/t$old | sed "s/^/    trivial_old=$old /"
done
n=$(getfacl -q $D/t1 | grep -c -E ':[-rwxpDdaARWcCos]{14}[eE]+:')
[ "$n" = 0 ] && echo "ok     trivial_old=1: no e or E, the text as before" || echo "FAILED trivial_old=1: $n entries with e or E"
n=$(getfacl -q $D/t0 | grep -c -E ':[-rwxpDdaARWcCos]{14}e:')
[ "$n" = 3 ] && echo "ok     trivial_old=0: e on owner@, group@ and everyone@ (644)" || echo "FAILED trivial_old=0: e on $n entries"
# Round trip: an ACL with both bits, written as getfacl shows it (short and
# verbose) into a fresh file with setfacl -M, read back the same.
setfacl -m u:m2:rwE::allow,u:out:e::deny $D/t0
for v in '' -v; do
	getfacl -q $v $D/t0 > $O/out/rt.acl || { echo "FAILED getfacl $v"; continue; }
	sed 's/^/    /' $O/out/rt.acl
	rm -f $D/rt; echo x > $D/rt; chmod 644 $D/rt
	# setfacl -M merges, so the order of the entries may differ.
	setfacl -M $O/out/rt.acl $D/rt && getfacl -q $v $D/rt | sort |
	    diff - $(sort $O/out/rt.acl > $O/out/rt.sorted; echo $O/out/rt.sorted) &&
	    echo "ok     getfacl $v, setfacl -M: the same ACL" || echo "FAILED round trip getfacl $v"
done
getfacl -q $D/rt | grep -q 'user:m2:rw.*E:' && getfacl -q $D/rt | grep -q 'user:out:-*e:' &&
    echo "ok     both bits arrived" || echo "FAILED a bit lost"
sysctl vfs.zfs.acl_trivial_old=0 >/dev/null

echo; echo "### 8.4.3 creator_owner@ and creator_group@ in getfacl and setfacl"
mkdir -p $D/cr; chmod 777 $D/cr
if setfacl -m creator_owner@:rwxp:fdi:allow,creator_group@:rx:fdi:allow $D/cr; then
	getfacl -q $D/cr | sed 's/^/    /'
	n=$(getfacl -q $D/cr | grep -c -E '^ *creator_(owner|group)@:')
	[ "$n" = 2 ] && echo "ok     getfacl shows both" || echo "FAILED getfacl shows $n"
	# Round trip: the text getfacl gives, set again with setfacl -M.
	getfacl -q $D/cr > $O/out/cr.acl
	mkdir -p $D/cr2; setfacl -M $O/out/cr.acl $D/cr2 &&
	    getfacl -q $D/cr2 | diff $O/out/cr.acl - && echo "ok     setfacl -M of it gives the same" ||
	    echo "FAILED round trip"
	as m1 "mkdir $D/cr/sub"
	getfacl -q $D/cr/sub | sed 's/^/    /'
	getfacl -qn $D/cr/sub | grep -q '^ *user:2001:' && echo "ok     m1's directory has user 2001" ||
	    echo "FAILED no entry of m1"
else
	echo "FAILED setfacl -m creator_owner@"
fi
setfacl -m creator_owner@:rwxp::allow $D/m 2>/dev/null && echo "FAILED not inherit-only taken" ||
    echo "ok     creator_owner@ not inherit-only refused"

echo; echo "### 8.3.20 deletion"
mkdir -p $D/ro $D/rw; chmod 755 $D/ro; chmod 777 $D/rw
for old in 0 1; do
	sysctl vfs.zfs.acl_delete_old=$old
	echo x > $D/ro/a; setfacl -m everyone@:d::allow $D/ro/a
	as m2 "rm -f $D/ro/a"
	echo x > $D/rw/b; setfacl -m u:m2:d::deny $D/rw/b
	as m2 "rm -f $D/rw/b"
	echo x > $D/rw/c
	as m2 "rm -f $D/rw/c"
	mkdir -p $D/st; chmod 1777 $D/st; echo x > $D/st/d
	as m2 "rm -f $D/st/d"
	ls $D/ro $D/rw $D/st | tr '\n' ' '; echo
	rm -f $D/ro/a $D/rw/b $D/rw/c $D/st/d
done
sysctl vfs.zfs.acl_delete_old=0

echo; echo "### 8.3.8 extended attributes (the user namespace)"
echo x > $D/x; chmod 666 $D/x
setextattr user k v $D/x
as m2 "getextattr -q user k $D/x"
as m2 "setextattr user k w $D/x"
echo; echo "### 8.3.6 O_APPEND under APPEND_DATA"
echo 0123456789 > $D/ap; chmod 644 $D/ap
setfacl -m u:m2:pR::allow $D/ap
as m2 "sh -c 'echo app >> $D/ap'"
as m2 "sh -c 'echo over > $D/ap'"
cat $D/ap | sed 's/^/    /'

echo; echo "### 10.7.1 aclmode=full"
zfs set aclmode=full tank/d6l
echo x > $D/full; chmod 666 $D/full
setfacl -m u:out:rw::allow $D/full
as out "cat $D/full"
chmod 640 $D/full
getfacl -q $D/full | sed 's/^/    /'
as out "cat $D/full"
chmod 644 $D/full
as out "cat $D/full"
zfs get -H -o property,value aclmode tank/d6l
zfs set aclmode=passthrough tank/d6l

zfs destroy -r tank/d6l
