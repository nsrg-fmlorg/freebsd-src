#!/bin/sh
# t-xdacl-linux.sh OUT VERS: the release's Linux client and nfs4-acl-tools,
# which know nothing of the xdacl, against the FreeBSD server with its
# switches as they are set.  For each change made from here, the ACL the
# server holds, read there with ACL_TYPE_NFS4X.
OUT=$1
VERS=$2
m=/mnt/xl
B=/var/tmp/or/bin
A=$OUT/xl-acl.txt
srv() { ssh freebsd "$B/acltype get 5 /tank/s/$1" | tr '\n' ' ' | sed 's/  */ /g'; }
truth() { echo "    server: $(srv $1)"; }
# Made through the client, so that it holds no stale handle for the name.
mk() { sudo rm -f $m/xl/f; sudo -u m1 sh -c "umask 022; echo a > $m/xl/f"; }
{
	uname -r; dpkg -s nfs4-acl-tools 2>/dev/null | grep -i '^version'
	ssh freebsd 'sysctl vfs.nfsd.xdacl vfs.acl_nfs4_extwho'
	ssh freebsd "rm -rf /tank/s/xl; mkdir /tank/s/xl; chown root:proj /tank/s/xl; chmod 770 /tank/s/xl;
	    $B/acltype set 5 /tank/s/xl 'owner_rights@:c:fd:allow,group:proj:rwxpDdaARWcs:fd:allow,owner@:full_set::allow'" >/dev/null
	sudo mkdir -p $m
	sudo mount -t nfs -o vers=$VERS,proto=tcp,port=2049,addr=127.0.0.1,clientaddr=127.0.0.1,sec=sys,hard,timeo=100,retrans=2 \
	    127.0.0.1:/tank/s $m; echo "mount rc=$?"
	f=$m/xl/f
	mk; echo "--- f as made by m1"; truth xl/f
	echo "  nfs4_getfacl:"; sudo nfs4_getfacl $f 2>&1 | sed 's/^/    /'
	echo "  nfs4_getfacl --dacl:"; sudo nfs4_getfacl --dacl $f 2>&1 | sed 's/^/    /'
	echo "--- root copies the ACL back as text (nfs4_getfacl | nfs4_setfacl -S)"
	mk; sudo nfs4_getfacl $f >$A; sudo nfs4_setfacl -S $A $f
	echo "  rc=$?"; truth xl/f
	echo "--- root writes the raw xattr back (getfattr | setfattr system.nfs4_acl)"
	mk; v=$(sudo getfattr -e hex -n system.nfs4_acl $f 2>/dev/null | sed -n 's/^system.nfs4_acl=//p')
	sudo setfattr -n system.nfs4_acl -v "$v" $f; echo "  rc=$?"; truth xl/f
	echo "--- root adds an ACE in front (nfs4_setfacl -a A::2003:r)"
	mk; sudo nfs4_setfacl -a A::2003:r $f; echo "  rc=$?"; truth xl/f
	echo "--- root adds an ACE at the end (nfs4_setfacl -a A::2003:r 3)"
	mk; sudo nfs4_setfacl -a A::2003:r 3 $f; echo "  rc=$?"; truth xl/f
	echo "--- root sets an ACL of its own (nfs4_setfacl -s)"
	mk; sudo nfs4_setfacl -s A::OWNER@:rwatTnNcCy,A::EVERYONE@:rtncy $f; echo "  rc=$?"; truth xl/f
	echo "--- root writes OWNER_RIGHTS@ (nfs4_setfacl -a A::OWNER_RIGHTS@:c)"
	mk; sudo nfs4_setfacl -a A::OWNER_RIGHTS@:c $f; echo "  rc=$?"; truth xl/f
	echo "--- the member's chmod and nfs4_setfacl, as ever"
	mk; sudo -u m1 chmod 600 $f; echo "  chmod rc=$?"
	sudo -u m1 nfs4_setfacl -a A::2003:r $f; echo "  nfs4_setfacl rc=$?"; truth xl/f
	echo "--- root: chmod 660"
	mk; sudo chmod 660 $f; echo "  rc=$?"; truth xl/f
	sudo umount $m
} 2>&1 | tee "$OUT/xdacl-linux-$VERS${TAG:-}.txt"
