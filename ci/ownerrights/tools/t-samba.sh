#!/bin/sh
# t-samba.sh: Samba's vfs_zfsacl on a ZFS dataset with OWNER_RIGHTS@,
# CREATOR_OWNER@ and CREATOR_GROUP@, through smbcacls on the loopback.
# First the release's Samba (pkg, with the release's libsunacl), then the
# one built from the branch with the libsunacl of its branch, in three
# shares: as it comes, zfsacl:extended who = no, nfs4:creator who = no.
# The ACL on ZFS is read with ACL_TYPE_NFS4X (acltype get 5) each time.
. /var/tmp/or/ci/lib.sh
# zpool and zfs of the tree; the release's know nothing of the feature.
# The release's tools below are named by their paths.
built
B=$O/bin
U=0
whole() { $B/acltype get 5 "$1" 2>&1 | grep -v '^#' | tr '\n' ' ' | sed 's/  */ /g'; }
cnt() { $B/acltype get 5 "$1" 2>/dev/null | grep -c "$2"; }
ck() {
	if [ "$2" = "$3" ]; then echo "  ok: $1 ($2)"
	else echo "  UNEXPECTED: $1: got $2, want $3"; U=$((U + 1)); fi
}
run() { echo "\$ $*"; o=$("$@" 2>&1); r=$?; [ -z "$o" ] || printf '%s\n' "$o" | sed 's/^/    /'; echo "    rc=$r"; return $r; }

zpool list tank >/dev/null 2>&1 || sh /var/tmp/or/ci/import.sh tank
zfs create -o aclinherit=passthrough -o aclmode=passthrough tank/smb 2>/dev/null
D=/tank/smb; chmod 777 $D
F1A='owner_rights@:c::allow,group:proj:rw::allow,owner@:rw::allow,everyone@:r::allow'
D1A='creator_owner@:rw:fi:allow,creator_group@:r:di:allow,owner_rights@:c:fd:allow,owner@:full_set::allow,everyone@:rx::allow'
reset() {
	rm -rf $D/f $D/d
	echo f > $D/f; chown m1:proj $D/f; $B/acltype set 5 $D/f "$F1A" >/dev/null
	mkdir $D/d; chown m1:proj $D/d; $B/acltype set 5 $D/d "$D1A" >/dev/null
}

SM=$O/sm
conf() { # SBIN: smb.conf for that Samba
	rm -rf $SM; mkdir -p $SM/priv $SM/lock $SM/state $SM/cache $SM/pid $SM/log
	cat >$SM/smb.conf <<S
[global]
	server role = standalone server
	workgroup = WG
	netbios name = OR
	passdb backend = tdbsam
	private dir = $SM/priv
	lock directory = $SM/lock
	state directory = $SM/state
	cache directory = $SM/cache
	pid directory = $SM/pid
	ncalrpc dir = $SM/lock/ncalrpc
	log file = $SM/log/log.%m
	log level = 3 vfs:10
	interfaces = lo0
	bind interfaces only = yes
	smb ports = 445
	disable spoolss = yes
	load printers = no
[x]
	path = $D
	read only = no
	vfs objects = zfsacl
	nfs4:mode = simple
	nfs4:acedup = merge
	admin users = root
[o]
	path = $D
	read only = no
	vfs objects = zfsacl
	zfsacl:extended who = no
	nfs4:mode = simple
	nfs4:acedup = merge
	admin users = root
[cn]
	path = $D
	read only = no
	vfs objects = zfsacl
	nfs4:creator who = no
	nfs4:mode = simple
	nfs4:acedup = merge
	admin users = root
S
}
start() { # PREFIX
	conf
	# The package has smbpasswd in sbin, a build from source in bin.
	p=$1/smbpasswd; [ -x $p ] || p=${1%/sbin}/bin/smbpasswd
	printf 'pw\npw\n' | $p -c $SM/smb.conf -s -a root >/dev/null
	printf 'pw\npw\n' | $p -c $SM/smb.conf -s -a m1 >/dev/null
	$1/smbd -s $SM/smb.conf -D; sleep 3
	pgrep -lf smbd | head -2
}
stop() { kill $(cat $SM/pid/smbd.pid) 2>/dev/null; sleep 2; }
UA='-U root%pw'

# share SBIN BIN SHARE LABEL
share() {
	c="$2/smbcacls $UA --numeric"
	echo; echo "##### $4: share $3"
	reset
	echo "  f on ZFS: $(whole $D/f)"
	run $c //127.0.0.1/$3 f
	nsid=$($c //127.0.0.1/$3 f 2>/dev/null | grep -c '^ACL:S-1-3-4:')
	echo "  OWNER RIGHTS (S-1-3-4) rows seen: $nsid"
	run $c -a 'ACL:S-1-22-1-2003:ALLOWED/0x0/R' //127.0.0.1/$3 f
	echo "  after -a: $(whole $D/f)"
	na=$(cnt $D/f owner_rights@)
	reset
	sd=$($c //127.0.0.1/$3 f 2>/dev/null | grep '^ACL:' | tr '\n' ',' | sed 's/,$//')
	run $c -S "$sd,ACL:S-1-22-1-2003:ALLOWED/0x0/R" //127.0.0.1/$3 f
	echo "  after -S (read, one row added, set whole): $(whole $D/f)"
	ns=$(cnt $D/f owner_rights@)
	echo "--- OWNER RIGHTS added from SMB to a file without it"
	rm -f $D/g; echo g > $D/g; chown m1:proj $D/g
	$B/acltype set 5 $D/g 'group:proj:rw::allow,owner@:rw::allow,everyone@:r::allow' >/dev/null
	run $c -a 'ACL:S-1-3-4:ALLOWED/0x0/0x00020000' //127.0.0.1/$3 g
	echo "  g: $(whole $D/g)"
	ng=$(cnt $D/g owner_rights@)
	echo "--- the directory with CREATOR_OWNER@ and CREATOR_GROUP@"
	run $c //127.0.0.1/$3 d
	sd=$($c //127.0.0.1/$3 d 2>/dev/null | grep '^ACL:' | tr '\n' ',' | sed 's/,$//')
	run $c -S "$sd" //127.0.0.1/$3 d
	echo "  d after -S as read: $(whole $D/d)"
	nco=$(cnt $D/d creator_owner@); ncg=$(cnt $D/d creator_group@); nor=$(cnt $D/d owner_rights@)
	echo "--- the owner (m1) changing its own ACL from SMB"
	reset
	run $2/smbcacls -U m1%pw --numeric -a 'ACL:S-1-22-1-2003:ALLOWED/0x0/R' //127.0.0.1/$3 f
	echo "  f: $(whole $D/f)"
	nm=$(cnt $D/f 'user:2003')
	echo "  counts: seen=$nsid add=$na set=$ns added=$ng creator_owner=$nco creator_group=$ncg dir_or=$nor owner_change=$nm"
}

echo "### the release's Samba"
P=$(pkg search -q '^samba4[0-9]*-' | sort -V | tail -1)
echo "  $P"
env ASSUME_ALWAYS_YES=yes pkg install -y $P >$O/out/pkg-samba.log 2>&1 || tail -5 $O/out/pkg-samba.log
pkg info -q libsunacl 2>/dev/null
start /usr/local/sbin
# smbpasswd and smbcacls of the package are in /usr/local/bin
share /usr/local/sbin /usr/local/bin x 'release'
ck "release: OWNER RIGHTS not seen" $nsid 0
ck "release: -a keeps OWNER_RIGHTS@" $na 1
ck "release: -S keeps OWNER_RIGHTS@" $ns 1
ck "release: the owner cannot change it" $nm 0
stop

echo; echo "### the branch's Samba"
Q=$O/samba
ldd $Q/lib/vfs/zfsacl.so | grep sunacl
start $Q/sbin
share $Q/sbin $Q/bin x 'branch, as it comes'
ck "x: OWNER RIGHTS seen" $nsid 1
ck "x: -a keeps OWNER_RIGHTS@" $na 1
ck "x: -S keeps OWNER_RIGHTS@" $ns 1
ck "x: OWNER RIGHTS added from SMB" $ng 1
ck "x: CREATOR_OWNER@ kept (creator who = yes)" $nco 1
ck "x: CREATOR_GROUP@ kept (creator who = yes)" $ncg 1
ck "x: the directory's OWNER_RIGHTS@ kept" $nor 1
ck "x: the owner cannot change it" $nm 0
share $Q/sbin $Q/bin o 'branch, zfsacl:extended who = no'
ck "o: OWNER RIGHTS not seen" $nsid 0
ck "o: -S keeps OWNER_RIGHTS@" $ns 1
ck "o: OWNER RIGHTS from SMB not stored" $ng 0
share $Q/sbin $Q/bin cn 'branch, nfs4:creator who = no'
ck "cn: CREATOR OWNER stored as OWNER@" $nco 0
ck "cn: CREATOR GROUP stored as GROUP@" $ncg 0
stop
echo "--- smbd log lines about the ACL"
grep -h -i -E 'special|owner rights|unknown|ACE_|facl|ENOSYS' $SM/log/log.* 2>/dev/null | sort | uniq -c | sort -rn | head -30
echo; echo "unexpected: $U"
