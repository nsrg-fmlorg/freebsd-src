#!/bin/sh
# t-nfs-linux.sh OUT VERS: OWNER_RIGHTS@ on the FreeBSD server from the
# Linux client of the runner, through an ssh forward of port 2049.  The
# ACL is set from here with nfs4_setfacl, so the who string crosses the
# server both ways.  For each action as a member: rc, the ACL, the content,
# and whether the other member can still read and write.
OUT=$1
VERS=$2
m=/mnt/or
W=/var/tmp/orw
GRP='rwaDdxtTnNcy'	# members: all but write_acl (C) and write_owner (o)
B='env PATH=/var/tmp/or/bin:/sbin:/bin:/usr/sbin:/usr/bin LD_LIBRARY_PATH=/var/tmp/or/lib'
nproj() { sudo nfs4_getfacl "$1" 2>/dev/null | grep -c ':3000:'; }
nori() { sudo nfs4_getfacl "$1" 2>/dev/null | grep -c 'OWNER_RIGHTS@'; }
as() {
	o=$(sudo -u "$1" sh -c "$2" 2>&1 </dev/null); r=$?
	echo "  rc=$r $1: $2" | cut -c1-120
	[ -z "$o" ] || echo "$o" | head -4 | sed 's/^/    out: /' | cut -c1-150
}
state() {
	if ! sudo test -e "$1"; then echo "  $1 is gone"; return; fi
	sudo stat -c '  mode %A owner %U:%G' "$1"
	for v in m1 m2 out; do
		sudo -u $v cat "$1" >/dev/null 2>&1 && r=r || r=-
		sudo -u $v sh -c ": >> '$1'" >/dev/null 2>&1 && w=w || w=-
		printf '  %s:%s%s' $v $r $w
	done
	echo "   named-proj=$(nproj "$1") owner_rights=$(nori "$1")"
	echo "  content: $(sudo cat "$1" | tr '\n' '|' | cut -c1-40)"
}
fresh() { sudo rm -f "$1"; sudo -u m1 sh -c "umask 022; echo a > '$1'"; }
try() { d=$1; u=$2; shift 2; f=$d/f; fresh $f; as $u "$*"; state $f; }
area() { # dir label extra-aces
	d=$1; echo; echo "##### $2 ($d)"
	sudo rm -rf $d; sudo mkdir -p $d; sudo chown 0:3000 $d; sudo chmod 770 $d
	sudo nfs4_setfacl -s "A::OWNER@:rwaDdxtTnNcCoy,A:fdg:3000:$GRP$3" $d
	echo "  nfs4_setfacl rc=$?"; sudo nfs4_getfacl $d | sed 's/^/    /'
	echo "  as the server has it"
	ssh freebsd "$B getfacl -q /tank/s/${d##*/}" | sed 's/^/    /'
	echo "--- f as created by m1"; fresh $d/f
	sudo nfs4_getfacl $d/f | sed 's/^/    /'; state $d/f
	f=$d/f
	try $d m1 "chmod 600 $f"
	try $d m1 "chmod 666 $f"
	try $d m1 "chmod 777 $f"
	try $d m2 "chmod 666 $f"
	try $d m1 "nfs4_setfacl -a A::2003:rw $f"
	try $d m1 "nfs4_setfacl -s A::OWNER@:rwatTnNcCy,A::GROUP@:rtncy,A::EVERYONE@:rtncy $f"
	try $d m1 "chgrp solo $f"
	try $d m1 "sh -c 'echo 1 >> $f'"
	try $d m1 "cp $W/src $f"
	try $d m1 "cp -p $W/src $f"
	try $d m1 "install -m 640 $W/src $f"
	try $d m1 "tar -xpf $W/t.tar -C $d"
	try $d m1 "tar -xf $W/t.tar -C $d"
	try $d m1 "rsync -a $W/src $f"
	try $d m1 "rsync -rlt $W/src $f"
	try $d m1 "vi -u NONE -es -c 'normal Ax' -c wq $f"
	try $d m1 "sed -i s/a/b/ $f"
	try $d m1 "sh -c 'echo new > $d/t && mv $d/t $f'"
	try $d m2 "sh -c 'echo new > $d/t && mv $d/t $f'"
	echo "--- inheritance"
	sudo rm -rf $d/n $d/sub
	as m1 "umask 022; echo n > $d/n; mkdir $d/sub"
	as m2 "umask 022; echo s > $d/sub/s"
	for x in $d/n $d/sub $d/sub/s; do
		echo "  $x"; sudo nfs4_getfacl $x | sed 's/^/    /'
		sudo test -d $x || state $x
	done
	echo "--- root copies the ACL back as text (nfs4_getfacl | nfs4_setfacl -S)"
	fresh $f; sudo nfs4_getfacl $f > $W/acl.txt
	sudo nfs4_setfacl -S $W/acl.txt $f; echo "  rc=$?"
	sudo nfs4_getfacl $f | sed 's/^/    /'; state $f
	echo "--- root writes the raw xattr back (getfattr | setfattr system.nfs4_acl)"
	fresh $f
	v=$(sudo getfattr -e hex -n system.nfs4_acl $f 2>/dev/null |
	    sed -n 's/^system.nfs4_acl=//p')
	echo "  $(echo "$v" | cut -c1-60)..."
	sudo setfattr -n system.nfs4_acl -v "$v" $f; echo "  rc=$?"
	sudo nfs4_getfacl $f | sed 's/^/    /'; state $f
	echo "--- root: chmod 660"
	fresh $f; sudo chmod 660 $f; echo "  rc=$?"
	sudo nfs4_getfacl $f | sed 's/^/    /'; state $f
}
{
	uname -a
	sudo mkdir -p $m $W; sudo chmod 777 $W
	printf 'xx\n' > $W/src; chmod 644 $W/src; touch -d 2026-01-01 $W/src
	(cd $W && rm -rf tt && mkdir tt && cp -p src tt/f && tar cf t.tar -C tt f)
	sudo mount -v -t nfs -o vers=$VERS,proto=tcp,port=2049,addr=127.0.0.1,clientaddr=127.0.0.1,sec=sys,hard,timeo=100,retrans=2 \
	    127.0.0.1:/tank/s $m || exit 1
	echo "--- the area made on the server, as Linux shows it"
	sudo nfs4_getfacl $m/or | sed 's/^/    /'
	area $m/lor$VERS 'OWNER_RIGHTS@ read_acl only' ',A:fd:OWNER_RIGHTS@:c'
	area $m/lstock$VERS 'no OWNER_RIGHTS@' ''
	sudo umount $m
} 2>&1 | tee "$OUT/nfs-linux-$VERS.txt"
