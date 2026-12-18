#!/bin/sh
# The Linux client of the runner, against the FreeBSD server in the VM
# (through the ssh tunnel on 2049).  nu2 is given read and write on the
# directory d, reads or appends to d/f until it has a delegation, and
# then the server takes the right away again, by setfacl(1) on the
# server or by nfs4_setfacl(1) from this client as root (an NFSv4
# SETATTR of d).  Prints the seconds from that change until nu2 is
# refused, from one long-lived shell of nu2's, or never in 60 s, and
# nfsdumpstate for d/f before and after.
#   nfsd-recall-client.sh LABEL
L=$1
set -u
if [ ! -e /tmp/nfsd-recall-setup ]; then
	sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q nfs-common nfs4-acl-tools >/dev/null 2>&1
	sudo modprobe nfsv4
	echo Y | sudo tee /sys/module/nfs/parameters/nfs4_disable_idmapping >/dev/null
	sudo groupadd -g 5000 nfsg
	sudo useradd -u 5001 -g 5000 -m nu1
	sudo useradd -u 5002 -g 5000 -m nu2
	sudo mkdir -p /mnt/as
	touch /tmp/nfsd-recall-setup
fi
uname -r
srv() { timeout 60 ssh -o ConnectTimeout=10 freebsd "sh /var/tmp/nfsd-recall-vm.sh srv $*"; }
# soft, so that a server that stops answering ends the run instead of
# leaving nu2 in an uninterruptible read.
mnt() {
	sudo mount -t nfs -o vers=4.1,proto=tcp,port=2049,sec=sys,soft,timeo=50,retrans=2 \
	    127.0.0.1:/tank/as /mnt/as || exit 1
}
mnt
grep ' /mnt/as ' /proc/mounts
f=/mnt/as/d/f
flip=/tmp/nfsd-recall-flip
mkdir -p $flip; chmod 1777 $flip
cat > $flip/app.py <<'EOF'
import os, sys
fd = os.open(sys.argv[1], os.O_WRONLY | os.O_APPEND)
os.write(fd, b"x\n")
os.fsync(fd)
os.close(fd)
EOF
nfsrevoke() {
	sudo nfs4_getfacl /mnt/as/d > $flip/acl.in
	awk -F: '!($3 == "5002" && $2 ~ /f/)' $flip/acl.in > $flip/acl.out
	sudo nfs4_setfacl -S $flip/acl.out /mnt/as/d
}
# watch OP WANTRC CHANGE...: seconds from CHANGE to OP giving WANTRC.
watch() {
	op=$1 want=$2; shift 2
	rm -f $flip/t
	sudo -u nu2 bash -c '
		f=$1; op=$2; want=$3; out=$4; app=$5
		try() { if [ $op = read ]; then cat $f >/dev/null 2>&1; else python3 $app $f 2>/dev/null; fi; }
		try
		end=$((SECONDS + 60))
		while [ $SECONDS -lt $end ]; do
			try
			[ $? -eq $want ] && { date +%s.%N > $out; exit 0; }
			sleep 0.05
		done' _ $f $op $want $flip/t $flip/app.py &
	pid=$!
	sleep 2
	"$@" >/dev/null 2>&1
	t0=$(date +%s.%N)
	wait $pid
	if [ -s $flip/t ]; then echo "$(cat $flip/t) - $t0" | bc; else echo never; fi
}
for how in local nfs; do
	for op in read write; do
		# Each trial from a fresh mount and the ACL of load, so that
		# no delegation or cached answer is carried over.
		sudo umount /mnt/as; srv reset; mnt
		echo "[$L $how $op] grant (setfacl on the server), seconds until nu2 may: $(watch $op 0 srv grant)"
		echo "--- nfsdumpstate -l d/f, before:"; srv state
		if [ $how = local ]; then
			r=$(watch $op 1 srv revoke)
		else
			r=$(watch $op 1 nfsrevoke)
		fi
		echo "[$L $how $op] revoke ($how), seconds until nu2 is refused: $r"
		echo "--- nfsdumpstate -l d/f, after:"; srv state
		echo "--- ACL of d now:"; srv acl
	done
done
sudo umount /mnt/as
echo "client $L done"
