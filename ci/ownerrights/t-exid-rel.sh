#!/bin/sh
# t-exid-rel.sh client|server REL OUT: from the runner, a FreeBSD release
# in a second VM (ssh REL, made by anyvm) against the VM with the built
# kernel (ssh freebsd).
#   client: the release's NFSv4 client, which sends no
#           EXCHGID4_FLAG_SUPP_EXT_WHO, and its getfacl and setfacl,
#           against the built server with vfs.nfsd.exchid_extwho set;
#           it is an old client and the server keeps OWNER_RIGHTS@ from it.
#   server: the release's server, which knows no such flag, and the
#           built client with vfs.nfs.exchid_extwho set; the client has to
#           send its EXCHANGE_ID again without the flag, and is an old one.
# Each check prints ok or FAILED; the last line counts the FAILED ones.
MODE=$1 REL=$2 OUT=$3
B=/var/tmp/or/bin
F=2048
fails=0 count=0
chk() { # what got want
	count=$((count + 1))
	if [ "$2" = "$3" ]; then echo "ok     $1: got $2"
	else echo "FAILED $1: got $2, want $3"; fails=$((fails + 1)); fi
}
{
echo "release: $(ssh $REL 'uname -rv')"
echo "built:   $(ssh freebsd 'uname -v')"
case $MODE in
client)
	ssh freebsd "sysctl vfs.nfsd.exchid_extwho=$F vfs.acl_nfs4_extwho=0" >/dev/null
	ssh -f -N -o ExitOnForwardFailure=yes -L 2049:127.0.0.1:2049 freebsd
	ssh -f -N -o ExitOnForwardFailure=yes -R 2049:127.0.0.1:2049 $REL
	sleep 2
	has() { ssh freebsd "$B/acltype get 5 /tank/s/rl/f | grep -c '$1'" | tr -d ' '; }
	for v in 1 0; do
		ssh freebsd "rm -rf /tank/s/rl; mkdir /tank/s/rl; chmod 777 /tank/s/rl; echo a > /tank/s/rl/f;
		    $B/acltype set 5 /tank/s/rl/f 'user:2003:r::allow,owner_rights@:c::allow,owner@:full_set::allow,everyone@:r::allow'" >/dev/null
		ssh $REL "mkdir -p /mnt/rl; mount -t nfs -o nfsv4,minorversion=$v 127.0.0.1:/tank/s /mnt/rl"
		chk "4.$v: mount" $? 0
		n=$(ssh $REL 'getfacl -q /mnt/rl/rl/f' 2>/dev/null | grep -c owner_rights)
		chk "4.$v: the release's getfacl shows no owner_rights@" "$n" 0
		n=$(ssh $REL 'getfacl -q /mnt/rl/rl/f' 2>/dev/null | grep -c 'user:2003')
		chk "4.$v: the release's getfacl shows user:2003" "$n" 1
		ssh $REL 'getfacl -q /mnt/rl/rl/f > /var/tmp/rl.txt && setfacl -b -M /var/tmp/rl.txt /mnt/rl/rl/f'
		chk "4.$v: getfacl | setfacl -b -M: rc" $? 0
		chk "4.$v: getfacl | setfacl -b -M: owner_rights@ on the server" "$(has owner_rights@)" 1
		ssh $REL 'setfacl -m u:2002:r::allow /mnt/rl/rl/f'
		chk "4.$v: setfacl -m u:2002:r: rc" $? 0
		chk "4.$v: setfacl -m u:2002:r: owner_rights@ on the server" "$(has owner_rights@)" 1
		chk "4.$v: setfacl -m u:2002:r: user 2002 (m2) on the server" "$(has user:m2)" 1
		ssh $REL 'setfacl -x u:2003:r::allow /mnt/rl/rl/f'
		chk "4.$v: setfacl -x u:2003: rc" $? 0
		chk "4.$v: setfacl -x u:2003: owner_rights@ on the server" "$(has owner_rights@)" 1
		ssh $REL 'chmod 640 /mnt/rl/rl/f'
		chk "4.$v: chmod 640: owner_rights@ on the server" "$(has owner_rights@)" 1
		ssh $REL 'umount /mnt/rl'
	done
	pkill -f -- '-R 2049:127.0.0.1:2049' || true
	pkill -f -- '-L 2049:127.0.0.1:2049' || true
	ssh freebsd 'sysctl vfs.nfsd.exchid_extwho=0' >/dev/null
	;;
server)
	scp -q ci/ownerrights/nfs-server.sh $REL:/var/tmp/
	ssh $REL 'kldload -n zfs; mdconfig -a -t swap -s 512m -u 9 2>/dev/null;
	    zpool create -f rp /dev/md9 2>/dev/null; zfs create rp/s 2>/dev/null; zfs set aclmode=passthrough rp/s;
	    echo a > /rp/s/f; setfacl -m u:2003:r::allow /rp/s/f; chmod 777 /rp/s;
	    sh /var/tmp/nfs-server.sh /rp/s' >"$OUT/rel-server-$REL-setup.txt" 2>&1
	ssh -f -N -o ExitOnForwardFailure=yes -L 12049:127.0.0.1:2049 $REL
	ssh -f -N -o ExitOnForwardFailure=yes -R 12049:127.0.0.1:12049 freebsd
	sleep 2
	for cli in $F 0; do
		ssh freebsd "sysctl vfs.nfs.exchid_extwho=$cli" >/dev/null
		ssh freebsd 'mkdir -p /mnt/rs; timeout 120 mount -t nfs -o nfsv4,minorversion=1,port=12049 127.0.0.1:/rp/s /mnt/rs'
		chk "client $cli: mount" $? 0
		n=$(ssh freebsd "$B/getfacl -q /mnt/rs/f" 2>/dev/null | grep -c -E 'user:(2003|out):')
		chk "client $cli: getfacl shows user:2003" "$n" 1
		ssh freebsd "$B/acltype get 5 /mnt/rs/f" >/dev/null 2>&1
		chk "client $cli: ACL_TYPE_NFS4X does not read (an old client)" $? 1
		ssh freebsd "$B/setfacl -m u:2002:r::allow /mnt/rs/f"
		chk "client $cli: setfacl -m u:2002:r: rc" $? 0
		n=$(ssh $REL 'getfacl -q /rp/s/f' | grep -c 'user:2002')
		chk "client $cli: user:2002 on the release's server" "$n" 1
		ssh $REL 'setfacl -x u:2002:r::allow /rp/s/f'
		ssh freebsd 'umount /mnt/rs'
	done
	ssh freebsd 'sysctl vfs.nfs.exchid_extwho=0' >/dev/null
	pkill -f -- '-R 12049:127.0.0.1:12049' || true
	pkill -f -- '-L 12049:127.0.0.1:2049' || true
	;;
esac
echo "checks: $count"
echo "unexpected: $fails"
} 2>&1 | tee "$OUT/exid-rel-$MODE-$REL.txt"
