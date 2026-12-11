#!/bin/sh
# t-exid-linux.sh OUT VERS: the release's Linux client and nfs4-acl-tools,
# whose EXCHANGE_ID has no EXCHGID4_FLAG_SUPP_EXT_WHO, against the built
# FreeBSD server with vfs.nfsd.exchid_extwho set: an old client, from which
# the server keeps OWNER_RIGHTS@.  Then the same host with -extwho=new in
# exports(5), which shows it all of the ACL.  What the server holds is read
# there with ACL_TYPE_NFS4X.  Each check prints ok or FAILED; the last line
# counts the FAILED ones.
OUT=$1
VERS=$2
m=/mnt/xl
B=/var/tmp/or/bin
A=$OUT/xl-acl.txt
fails=0 count=0
chk() {
	count=$((count + 1))
	if [ "$2" = "$3" ]; then echo "ok     $1: got $2"
	else echo "FAILED $1: got $2, want $3"; fails=$((fails + 1)); fi
}
has() { ssh freebsd "$B/acltype get 5 /tank/s/xl/f | grep -c '$1'" | tr -d ' '; }
mk() { sudo rm -f $m/xl/f; sudo -u m1 sh -c "umask 022; echo a > $m/xl/f"; }
exports() {
	ssh freebsd "sed -i '' -E 's/ -extwho=[a-z]+//; s/^(\/[^ ]*) /\1 $1 /' /etc/exports; service mountd onereload >/dev/null 2>&1"
	sleep 1
}
mnt() {
	sudo mount -t nfs -o vers=$VERS,proto=tcp,port=2049,addr=127.0.0.1,clientaddr=127.0.0.1,sec=sys,hard,timeo=100,retrans=2 \
	    127.0.0.1:/tank/s $m
}
{
	uname -r; dpkg -s nfs4-acl-tools 2>/dev/null | grep -i '^version'
	ssh freebsd 'sysctl vfs.nfsd.exchid_extwho=2048 vfs.acl_nfs4_extwho=0'
	ssh freebsd "rm -rf /tank/s/xl; mkdir /tank/s/xl; chown root:proj /tank/s/xl; chmod 770 /tank/s/xl;
	    $B/acltype set 5 /tank/s/xl 'owner_rights@:c:fd:allow,group:proj:rwxpDdaARWcs:fd:allow,owner@:full_set::allow'" >/dev/null
	sudo mkdir -p $m
	mnt; chk "mount" $? 0
	f=$m/xl/f
	mk; chk "f has the inherited owner_rights@ on the server" "$(has owner_rights@)" 1
	chk "nfs4_getfacl shows no OWNER_RIGHTS@" "$(sudo nfs4_getfacl $f 2>&1 | grep -c OWNER_RIGHTS)" 0
	if [ "$VERS" != 4.0 ]; then
		chk "nfs4_getfacl --dacl shows no OWNER_RIGHTS@" "$(sudo nfs4_getfacl --dacl $f 2>&1 | grep -c OWNER_RIGHTS)" 0
	fi
	mk; sudo nfs4_getfacl $f >$A; sudo nfs4_setfacl -S $A $f
	chk "nfs4_getfacl | nfs4_setfacl -S: rc" $? 0
	chk "nfs4_getfacl | nfs4_setfacl -S: owner_rights@ on the server" "$(has owner_rights@)" 1
	mk; v=$(sudo getfattr -e hex -n system.nfs4_acl $f 2>/dev/null | sed -n 's/^system.nfs4_acl=//p')
	sudo setfattr -n system.nfs4_acl -v "$v" $f
	chk "raw system.nfs4_acl written back: rc" $? 0
	chk "raw system.nfs4_acl written back: owner_rights@ on the server" "$(has owner_rights@)" 1
	mk; sudo nfs4_setfacl -a A::2003:r $f
	chk "nfs4_setfacl -a A::2003:r: owner_rights@ on the server" "$(has owner_rights@)" 1
	chk "nfs4_setfacl -a A::2003:r: user 2003 (out) on the server" "$(has 'user:out')" 1
	mk; sudo nfs4_setfacl -s A::OWNER@:rwatTnNcCy,A::EVERYONE@:rtncy $f
	chk "nfs4_setfacl -s: rc" $? 0
	chk "nfs4_setfacl -s: owner_rights@ on the server" "$(has owner_rights@)" 1
	mk; sudo nfs4_setfacl -a A::OWNER_RIGHTS@:C $f 2>/dev/null
	chk "nfs4_setfacl -a A::OWNER_RIGHTS@:C: refused" "$([ $? != 0 ] && echo refused)" refused
	chk "nfs4_setfacl -a A::OWNER_RIGHTS@:C: not on the server" "$(has 'owner_rights@:-*C')" 0
	mk; sudo chmod 660 $f
	chk "chmod 660: owner_rights@ on the server" "$(has owner_rights@)" 1
	sudo umount $m
	echo "--- exports -extwho=new"
	exports -extwho=new
	mnt; chk "-extwho=new: mount" $? 0
	mk; chk "-extwho=new: nfs4_getfacl shows OWNER_RIGHTS@" "$(sudo nfs4_getfacl $f 2>&1 | grep -c OWNER_RIGHTS)" 1
	sudo nfs4_setfacl -a A::OWNER_RIGHTS@:C $f
	chk "-extwho=new: nfs4_setfacl -a A::OWNER_RIGHTS@:C: rc" $? 0
	chk "-extwho=new: OWNER_RIGHTS@:C on the server" "$(has 'owner_rights@:-*C')" 1
	sudo umount $m
	exports ''
	echo "checks: $count"
	echo "unexpected: $fails"
} 2>&1 | tee "$OUT/exid-linux-$VERS.txt"
