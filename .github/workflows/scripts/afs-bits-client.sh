#!/bin/sh
# The Linux client of the runner, through the ssh tunnel on 2049.
#   afs-bits-client.sh setup
#   afs-bits-client.sh stock    phase A: the stock server
#   afs-bits-client.sh acl      phase B: SETATTR/GETATTR of the AFS bits
#   afs-bits-client.sh lock     phase B: read and write locks
set -u
h=$(cd $(dirname $0) && pwd)
W=/dev/shm/afs; mkdir -p $W; chmod 777 $W; cp $h/lk.py $W/; chmod 755 $W/lk.py
T=/sys/kernel/tracing
srv() { timeout 60 ssh -o ConnectTimeout=10 freebsd "sh /var/tmp/afs-bits-vm.sh srv $*"; }
mnt() {
	sudo umount -f /mnt/nfs 2>/dev/null
	sudo mount -t nfs -o vers=4.1,proto=tcp,port=2049,sec=sys,soft,timeo=50,retrans=2 \
	    127.0.0.1:$1 /mnt/nfs || exit 1
}
trace_on() {
	echo 0 | sudo tee $T/tracing_on >/dev/null
	echo | sudo tee $T/trace >/dev/null
	for e in nfs4_set_acl nfs4_get_acl nfs4_set_lock nfs4_get_lock nfs4_setattr; do
		sudo test -d $T/events/nfs4/$e && echo 1 | sudo tee $T/events/nfs4/$e/enable >/dev/null
	done
	echo 1 | sudo tee $T/tracing_on >/dev/null
}
cap_on() {
	sudo rm -f $W/cap.pcap
	sudo tcpdump -i lo -s 0 -w $W/cap.pcap tcp port 2049 >/dev/null 2>&1 &
	sleep 2
}
cap_show() {
	sleep 1; sudo pkill -x tcpdump; sleep 1
	echo "-- SETATTR/GETATTR(acl)/LOCK replies on the wire (frame, op, status)"
	sudo tshark -r $W/cap.pcap -Y 'nfs.opcode == 34 || nfs.opcode == 12 || (nfs.opcode == 9 && nfs.fattr4.attr_vals)' \
	    -T fields -e frame.number -e rpc.msgtyp -e nfs.opcode -e nfs.nfsstat4 2>/dev/null |
	    awk '$2 == 1' | head -40
	sudo cp $W/cap.pcap $OUT/cap-$1.pcap 2>/dev/null || :
}
trace_show() {
	echo "-- nfs4 trace events (count, event)"
	sudo cat $T/trace | grep -v '^#' | sed -E 's/^.*\] [^ ]+ +[0-9.]+: //' |
	    sed -E 's/fileid=[^ ]+ fhandle=[^ ]+ //; s/stateid=[^ ]+ //' | sort | uniq -c
	echo | sudo tee $T/trace >/dev/null
}
acl=$h/nfs4acl.py
OUT=${OUT:-$PWD/out}
# The same ACL in FreeBSD's ae_perm bits (sys/acl.h), for acl-raw on
# the server: r = READ_DATA|EXECUTE|READ_ATTRIBUTES|READ_ACL|SYNCHRONIZE
# 0x9209, k = ACL_AFS_LOCK 0x10000, the nine = 0x1ff0000, w|append 0x30.
LOC="owner@:-1:0xfff9:0x0:allow owner@:-1:0xfff9:0xb:allow
user:5002:0x9209:0x0:allow user:5002:0x9209:0xb:allow
user:5003:0x9209:0x0:allow user:5003:0x19209:0xb:allow
user:5004:0x9209:0x0:allow user:5004:0x1ff9209:0xb:allow
user:5005:0x9209:0x0:allow user:5005:0x9239:0xb:allow
everyone@:-1:0x9209:0x0:allow"
# The ACL of d, in the wire form: type:flag:mask:who.  Flags 0xb are
# FILE_INHERIT|DIRECTORY_INHERIT|INHERIT_ONLY: under aclscope=directory
# those entries decide for the files in d.
#   5002 r                     5003 r + k (0x800)
#   5004 r + all nine AFS bits 5005 r + w
DIR="A:0x0:0x001f01ff:OWNER@ A:0xb:0x001f01ff:OWNER@
A:0x0:0x001200a1:5002 A:0xb:0x001200a1:5002
A:0x0:0x001200a1:5003 A:0xb:0x001208a1:5003
A:0x0:0x001200a1:5004 A:0xb:0x3c12f8a1:5004
A:0x0:0x001200a1:5005 A:0xb:0x001200a7:5005
A:0x0:0x001200a1:EVERYONE@"
case $1 in
setup)
	sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q nfs-common tshark tcpdump >/dev/null 2>&1
	tshark -v | head -1
	sudo modprobe nfsv4
	echo Y | sudo tee /sys/module/nfs/parameters/nfs4_disable_idmapping >/dev/null
	sudo groupadd -g 5000 nfsg
	for u in 1 2 3 4 5; do sudo useradd -u 500$u -g 5000 -m nu$u; done
	sudo mkdir -p /mnt/nfs
	uname -r
	;;
stock)
	mnt /tank/st
	trace_on; cap_on
	echo "== SETATTR of the ACL with the AFS bits, to the stock server"
	sudo python3 $acl set /mnt/nfs/d $DIR; echo "rc=$?"
	echo "== the same without them"
	sudo python3 $acl set /mnt/nfs/d $(echo "$DIR" | sed -e 's/0x3c12f8a1/0x001200a1/' -e 's/0x001208a1/0x001200a1/'); echo "rc=$?"
	sudo python3 $acl get /mnt/nfs/d
	cap_show stock
	trace_show
	sudo umount /mnt/nfs
	;;
acl)
	NOAFS=$(echo "$DIR" | sed -e 's/0x3c12f8a1/0x001200a1/' -e 's/0x001208a1/0x001200a1/')
	KONLY=$(echo "$DIR" | sed -e 's/0x3c12f8a1/0x001200a1/')
	mnt /tank/as
	trace_on; cap_on
	echo "== SETATTR of d without the AFS bits (control)"
	sudo python3 $acl set /mnt/nfs/d $NOAFS; echo "rc=$?"
	srv raw /tank/as/d
	echo "== SETATTR of d with k only (5003)"
	sudo python3 $acl set /mnt/nfs/d $KONLY; echo "rc=$?"
	echo "== SETATTR of d with the AFS bits"
	sudo python3 $acl set /mnt/nfs/d $DIR; echo "rc=$?"
	echo "== on the server, the ACL ZFS keeps for d (acl-raw, ae_perm in FreeBSD's bits)"
	srv raw /tank/as/d
	echo "== set on the server, locally, on d2: the same ACL with the bits"
	srv setraw /tank/as/d2 $LOC; echo "rc=$?"
	srv raw /tank/as/d2
	mnt /tank/as
	echo "== GETATTR of d after a fresh mount"
	sudo python3 $acl get /mnt/nfs/d | tee $W/got.txt
	echo "== sent and got, compared"
	echo "$DIR" | tr ' ' '\n' | sort > $W/sent.txt
	sort $W/got.txt | diff $W/sent.txt - && echo "same"
	echo "== GETATTR of d2 (set locally)"
	sudo python3 $acl get /mnt/nfs/d2
	cap_show as
	trace_show
	echo "== the same SETATTR, aclscope=file"
	mnt /tank/af
	trace_on; cap_on
	sudo python3 $acl set /mnt/nfs/d $DIR; echo "rc=$?"
	sudo python3 $acl set /mnt/nfs/d $NOAFS; echo "rc=$? (without the bits)"
	cap_show af
	trace_show
	sudo umount /mnt/nfs
	;;
lock)
	# d if its ACL came through SETATTR, else d2 (set on the server)
	LD=${2:-d2}
	echo "lock tests in $LD"
	mnt /tank/as
	trace_on; cap_on
	for u in 2 3 4 5; do
		for k in sh ex; do
			printf 'nu%s %s client: ' $u $k
			sudo -u nu$u python3 $W/lk.py $k /mnt/nfs/$LD/f
		done
	done
	echo "== a read lock held while the server lists the state (nu3)"
	sudo -u nu3 python3 $W/lk.py sh /mnt/nfs/$LD/f 4 & sleep 2
	srv state /tank/as/$LD/f; wait $!
	echo "== server-local, the same users (control)"
	for u in 2 3 4 5; do for k in sh ex; do printf 'nu%s %s local: ' $u $k; srv lk $u $k /tank/as/$LD/f; done; done
	cap_show lock-$3
	trace_show
	sudo umount /mnt/nfs
	;;
esac
