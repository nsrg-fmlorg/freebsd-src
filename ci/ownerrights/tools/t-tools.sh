#!/bin/sh
# t-tools.sh: the tools that read and write ACLs on the server itself, the
# release's and the ones built from the branches, on ZFS with
# OWNER_RIGHTS@, CREATOR_OWNER@ and CREATOR_GROUP@, and copying them to
# file systems that cannot hold them.  The ACL an object ends up with is
# read with ACL_TYPE_NFS4X (acltype get 5) every time.  Rows that are not
# as the design says are counted; the last line is "unexpected: N".
. /var/tmp/or/ci/lib.sh
# zpool and zfs of the tree; the release's know nothing of the feature.
# The release's tools below are named by their paths.
built
B=$O/bin
proof
for b in cp mv ls find bsdtar; do
	[ -x $B/$b ] && echo "built $b: $(sha256 -q $B/$b | cut -c1-12)"
done
U=0
whole() { $B/acltype get 5 "$1" 2>&1 | grep -v '^#' | tr '\n' ' ' | sed 's/  */ /g'; }
next() { $B/acltype get 5 "$1" 2>/dev/null | grep -c -E 'owner_rights@|creator_(owner|group)@'; }
# ck LABEL GOT WANT
ck() {
	if [ "$2" = "$3" ]; then echo "  ok: $1 ($2)"
	else echo "  UNEXPECTED: $1: got $2, want $3"; U=$((U + 1)); fi
}
run() { echo "\$ $*"; o=$("$@" 2>&1); r=$?; [ -z "$o" ] || printf '%s\n' "$o" | sed 's/^/    /'; echo "    rc=$r"; return $r; }

echo "### file systems"
mkdir -p $O/pool
truncate -s 512m $O/pool/tank.img $O/pool/tank2.img
zpool create -f -m /tank tank $O/pool/tank.img
zfs create -o aclinherit=passthrough -o aclmode=passthrough tank/s
zfs create -o aclinherit=passthrough -o aclmode=passthrough tank/s2
# A pool that cannot hold the entries: an older pool.
zpool create -f -o feature@acl_owner_rights=disabled -m /tank2 tank2 $O/pool/tank2.img
zfs set aclinherit=passthrough aclmode=passthrough tank2
zpool get -H feature@acl_owner_rights tank tank2
md4=$(mdconfig -a -t swap -s 128m); newfs -U /dev/$md4 >/dev/null
tunefs -N enable /dev/$md4 >/dev/null; mkdir -p /ufs4; mount -o nfsv4acls /dev/$md4 /ufs4
md0=$(mdconfig -a -t swap -s 128m); newfs -U /dev/$md0 >/dev/null
mkdir -p /ufs0; mount /dev/$md0 /ufs0
mkdir -p /tmpfs; mount -t tmpfs tmpfs /tmpfs
for d in /tank/s /tank/s2 /tank2 /ufs4 /ufs0 /tmpfs; do
	printf '  %-8s _PC_ACL_NFS4=%s _PC_ACL_NFS4X=%s\n' $d \
	    "$(getconf _PC_ACL_NFS4 $d 2>&1 || echo -)" "$(getconf _PC_ACL_NFS4X $d 2>&1 || echo -)"
done
sysctl vfs.acl_nfs4_extwho

F1A='owner_rights@:c::allow,group:proj:rw::allow,user:2003:r::allow,owner@:rw::allow,everyone@:r::allow'
D1A='creator_owner@:rw:fi:allow,creator_group@:r:di:allow,owner_rights@:c:fd:allow,owner@:full_set::allow,group@:rx::allow,everyone@:rx::allow'
F0A='group:proj:rw::allow,owner@:rw::allow,everyone@:r::allow'
AREA='owner_rights@:c:fd:allow,group:proj:full_set:fd:allow,owner@:full_set::allow,everyone@:rx::allow'
src() { # make the sources anew under DIR
	rm -rf $1/f1 $1/d1 $1/f0
	echo f1 > $1/f1; chown m1:proj $1/f1; $B/acltype set 5 $1/f1 "$F1A" >/dev/null
	mkdir $1/d1; chown m1:proj $1/d1; $B/acltype set 5 $1/d1 "$D1A" >/dev/null
	echo f0 > $1/f0; chown m1:proj $1/f0; $B/acltype set 5 $1/f0 "$F0A" >/dev/null
}
area() { rm -rf $1; mkdir -p $1; chown root:proj $1; $B/acltype set 5 $1 "$AREA" >/dev/null; }
S=/tank/s/src; mkdir -p $S; src $S
echo "  f1: $(whole $S/f1)"
echo "  d1: $(whole $S/d1)"
echo "  f0: $(whole $S/f0)"
echo "  what the release's getfacl shows of f1:"; /bin/getfacl -q $S/f1 | sed 's/^/    /'

echo; echo "### cp -p and cp -pR"
for c in /bin/cp $B/cp; do
	for t in /tank/s /tank/s2 /tank2 /ufs4 /ufs0 /tmpfs; do
		D=$t/cp; rm -rf $D; mkdir -p $D
		echo "--- $c -p f1 -> $t"; run $c -p $S/f1 $D/f1; r=$?
		echo "    $(whole $D/f1)"
		n=$(next $D/f1)
		echo "--- $c -pR d1 -> $t"; run $c -pR $S/d1 $D/d1; rd=$?
		echo "    $(whole $D/d1)"
		nd=$(next $D/d1)
		if [ $c = /bin/cp ]; then
			case $t in /tank/s|/tank/s2|/tank2|/ufs4)
				ck "release cp -p f1 to $t: entries" $n 0;; esac
			continue
		fi
		case $t in
		/tank/s|/tank/s2)
			ck "cp -p f1 to $t: rc" $r 0; ck "cp -p f1 to $t: entries" $n 1
			ck "cp -pR d1 to $t: rc" $rd 0; ck "cp -pR d1 to $t: entries" $nd 3;;
		/tank2|/ufs4)
			ck "cp -p f1 to $t: rc (refused as any ACL it cannot hold)" $r 1
			ck "cp -pR d1 to $t: rc" $rd 1;;
		/ufs0|/tmpfs)
			# The release's cp refuses an ACL there as well (below).
			ck "cp -p f1 to $t: rc" $r 1;;
		esac
	done
done
echo "--- the release's cp with an ACL with none of the entries, to each (the behaviour to match)"
for t in /tank2 /ufs4 /ufs0 /tmpfs; do
	D=$t/cp0; rm -rf $D; mkdir -p $D
	run /bin/cp -p $S/f0 $D/f0; echo "    $(whole $D/f0)"
done
echo "--- f0 (none of the entries) into an area that inherits OWNER_RIGHTS@"
for c in /bin/cp $B/cp; do
	area /tank/s2/area; run $c -p $S/f0 /tank/s2/area/f0
	echo "    $(whole /tank/s2/area/f0)"
	ck "$c -p f0 into the area keeps the inherited OWNER_RIGHTS@" $(next /tank/s2/area/f0) 1
done

echo; echo "### mv to another file system"
for c in /bin/mv $B/mv; do
	for t in /tank/s2 /tank2 /ufs4; do
		src $S; D=$t/mv; rm -rf $D; mkdir -p $D
		echo "--- $c f1 -> $t"; run $c $S/f1 $D/f1
		echo "    $(whole $D/f1)"; n=$(next $D/f1)
		case $c:$t in
		$B/mv:/tank/s2) ck "mv f1 to $t: entries" $n 1;;
		/bin/mv:/tank/s2) ck "release mv f1 to $t: entries" $n 0;;
		esac
	done
done
src $S

echo; echo "### ls -l and find -acl, an ACL with nothing but OWNER_RIGHTS@ beyond the mode"
L=/tank/s/lsf; rm -f $L; echo l > $L; chmod 644 $L
$B/setfacl -a 0 owner_rights@:c::allow $L; echo "    $(whole $L)"
echo "  release: $(/bin/ls -l $L | cut -c1-12)   built: $($B/ls -l $L | cut -c1-12)"
# The release's ls and find, against a file with only the mode's ACL: they
# cannot tell OWNER_RIGHTS@, which ACL_TYPE_NFS4 leaves out, so they show
# for $L whatever they show for that file.
T=/tank/s/lst; rm -f $T; echo t > $T; chmod 644 $T
echo "  release, a file with only the mode's ACL: $(/bin/ls -l $T | cut -c1-12)"
ck "release ls -l shows as for a trivial ACL" "$(/bin/ls -l $L | cut -c11)" "$(/bin/ls -l $T | cut -c11)"
ck "built ls -l shows +" "$($B/ls -l $L | cut -c11)" "+"
ck "release find -acl as for a trivial ACL" "$(/usr/bin/find $L -acl | wc -l | tr -d ' ')" "$(/usr/bin/find $T -acl | wc -l | tr -d ' ')"
ck "built find -acl" "$($B/find $L -acl | wc -l | tr -d ' ')" 1
ck "built ls -l of the trivial file shows no +" "$($B/ls -l $T | cut -c11)" " "
ck "built find -acl of the trivial file" "$($B/find $T -acl | wc -l | tr -d ' ')" 0

echo; echo "### bsdtar"
X=$O/x; rm -rf $X; mkdir -p $X
for c in /usr/bin/tar $B/bsdtar; do
	n=$(basename $c); a=$X/$n.tar
	run $c --acls -cf $a -C $S f1 d1 f0
	echo "  the ACL records in $n.tar:"; strings $a | grep -a 'SCHILY.acl' | sed 's/^/    /'
done
ck "release tar puts no owner_rights@ in" "$(strings $X/tar.tar | grep -c 'owner_rights@')" 0
ck "built bsdtar puts owner_rights@ in (f1, d1)" "$(strings $X/bsdtar.tar | grep -c 'owner_rights@')" 2
ck "built bsdtar puts creator_owner@ in" "$(strings $X/bsdtar.tar | grep -c 'creator_owner@')" 1
for c in /usr/bin/tar $B/bsdtar; do
	for t in /tank/s2 /tank2 /ufs4 /ufs0 /tmpfs; do
		D=$t/x-$(basename $c); rm -rf $D; mkdir -p $D
		echo "--- $c -xpf bsdtar.tar -> $t"; run $c --acls -xpf $X/bsdtar.tar -C $D; r=$?
		for o in f1 d1 f0; do echo "    $o: $(whole $D/$o)"; done
		if [ $c = $B/bsdtar ]; then case $t in
		/tank/s2) ck "bsdtar -x to $t: rc" $r 0
			  ck "bsdtar -x to $t: f1" $(next $D/f1) 1
			  ck "bsdtar -x to $t: d1" $(next $D/d1) 3;;
		esac; fi
		if [ $c = /usr/bin/tar ] && [ $t = /tank/s2 ]; then
			ck "release tar -x of the new archive: f1 entries" $(next $D/f1) 0
		fi
	done
done
echo "--- the release's tar with the archive the release made (the behaviour to match)"
for t in /tank2 /ufs4 /ufs0 /tmpfs; do
	D=$t/x0; rm -rf $D; mkdir -p $D
	run /usr/bin/tar --acls -xpf $X/tar.tar -C $D; echo "    f0: $(whole $D/f0)"
done
echo "--- f0 (none of the entries) restored into an area that inherits OWNER_RIGHTS@"
for c in /usr/bin/tar $B/bsdtar; do
	area /tank/s2/area; run $c --acls -xpf $X/bsdtar.tar -C /tank/s2/area f0
	echo "    $(whole /tank/s2/area/f0)"
	ck "$c -x f0 into the area keeps the inherited OWNER_RIGHTS@" $(next /tank/s2/area/f0) 1
done

echo; echo "### star"
STAR="env LD_PRELOAD=$O/lib/libacltree.so $B/star"
src $S
for c in /usr/local/bin/star "$STAR"; do
	n=$(echo $c | sed 's/.* //; s,.*/,,')x; a=$X/star-$n.tar
	[ "$c" = /usr/local/bin/star ] && n=release && a=$X/star-release.tar
	run $c -c -acl artype=exustar f=$a -C $S f1 d1 f0
	echo "  ACL records:"; strings $a | grep -a 'SCHILY.acl' | sed 's/^/    /'
done
ck "release star puts no owner_rights@ in" "$(strings $X/star-release.tar | grep -c 'owner_rights@')" 0
ck "built star puts owner_rights@ in (f1, d1)" "$(strings $X/star-starx.tar | grep -c 'owner_rights@')" 2
for t in /tank/s2 /tank2 /ufs4 /tmpfs; do
	D=$t/st; rm -rf $D; mkdir -p $D
	(cd $D && run $STAR -x -acl -p f=$X/star-starx.tar); r=$?
	for o in f1 d1 f0; do echo "    $o: $(whole $D/$o)"; done
	[ $t = /tank/s2 ] && { ck "star -x to $t: f1" $(next $D/f1) 1; ck "star -x to $t: d1" $(next $D/d1) 3; }
done
area /tank/s2/area; (cd /tank/s2/area && run $STAR -x -acl -p f=$X/star-starx.tar f0)
ck "star -x f0 into the area keeps the inherited OWNER_RIGHTS@" $(next /tank/s2/area/f0) 1
echo "--- rsync -A (POSIX.1e ACLs only)"
D=/tank/s2/rs; rm -rf $D; mkdir -p $D; run rsync -aA $S/f1 $D/; echo "    $(whole $D/f1)"

echo; echo "unexpected: $U"
