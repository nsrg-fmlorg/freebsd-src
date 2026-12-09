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

echo; echo "### 10.5 the mode read back after chmod, by each computation"
for old in 0 1; do
	sysctl vfs.zfs.acl_mode_old=$old
	for m in 754 457 640 407 070 1777; do
		chmod $m $D/m; printf ' %s->%s' $m $(stat -f %Lp $D/m)
	done; echo
done
sysctl vfs.zfs.acl_mode_old=0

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
