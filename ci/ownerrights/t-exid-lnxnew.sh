#!/bin/sh
# t-exid-lnxnew.sh FLAG: in a virtme-ng guest of the Linux kernel of the
# same change (zakinko/linux, release acl-ownerrights-exid1-kernel), its
# client with exchid_extwho set to FLAG against the built FreeBSD server,
# whose vfs.nfsd.exchid_extwho the runner set to 0x800; the server's port
# 2049 is the host's, 10.0.2.2.  The file f the runner made has
# OWNER_RIGHTS@.  With 0x800 the client is a new one and sees it, through
# system.nfs4_acl as nfs4_getfacl reads it; with 0 an old one.  Each
# check prints ok or FAILED; the last line counts the FAILED ones.
F=$1
fails=0 count=0
chk() {
	count=$((count + 1))
	if [ "$2" = "$3" ]; then echo "ok     $1: got $2"
	else echo "FAILED $1: got $2, want $3"; fails=$((fails + 1)); fi
}
uname -r
dev=$(ls /sys/class/net | grep -v '^lo$' | head -1)
ip link set lo up; ip link set $dev up
ip addr add 10.0.2.15/24 dev $dev; ip route add default via 10.0.2.2
echo Y > /sys/module/nfs/parameters/nfs4_disable_idmapping
echo "$F" > /sys/module/nfs/parameters/exchid_extwho
new=0; [ "$F" != 0 ] && new=1
for v in 4.1 4.2; do
	m=/run/ln$v; mkdir -p $m
	timeout 60 mount -t nfs -o vers=$v,nolock,actimeo=0 10.0.2.2:/tank/s $m
	chk "$F 4.$v: mount" $? 0
	n=$(nfs4_getfacl $m/ln/f 2>&1 | grep -c OWNER_RIGHTS@)
	chk "$F 4.$v: nfs4_getfacl shows OWNER_RIGHTS@" "$n" $new
	nfs4_getfacl $m/ln/f > /run/a.txt 2>&1; nfs4_setfacl -S /run/a.txt $m/ln/f
	chk "$F 4.$v: nfs4_getfacl | nfs4_setfacl -S: rc" $? 0
	n=$(nfs4_getfacl $m/ln/f 2>&1 | grep -c OWNER_RIGHTS@)
	chk "$F 4.$v: after the copy back, OWNER_RIGHTS@ seen" "$n" $new
	nfs4_setfacl -a A::OWNER_RIGHTS@:C $m/ln/f 2>/dev/null
	r=$([ $? = 0 ] && echo set || echo refused)
	chk "$F 4.$v: nfs4_setfacl -a A::OWNER_RIGHTS@:C" $r $([ $new = 1 ] && echo set || echo refused)
	if [ $new = 1 ]; then
		nfs4_setfacl -x A::OWNER_RIGHTS@:C $m/ln/f
		chk "$F 4.$v: nfs4_setfacl -x it again: rc" $? 0
	fi
	umount $m
done
echo "checks: $count"
echo "unexpected: $fails"
