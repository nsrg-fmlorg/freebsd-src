#!/bin/sh
# FreeBSD clients of the patched server.
#   afs-bits-fbclient.sh boot      start a stock FreeBSD 15.2 VM (cli)
#                                  beside the server, with anyvm, as
#                                  vmactions does
#   afs-bits-fbclient.sh stock     the stock client: GETATTR of the ACLs
#   afs-bits-fbclient.sh patched   the server's own (patched) client,
#                                  over a loopback mount
set -u
h=$(cd $(dirname $0) && pwd)
case $1 in
boot)
	D=$RUNNER_TEMP/anyvm; mkdir -p $D
	curl -sfL -o $D/anyvm.py https://raw.githubusercontent.com/anyvm-org/anyvm/v0.7.9/anyvm.py || exit 1
	python3 $D/anyvm.py --os freebsd --release 15.2 --builder 2.3.2 --detach \
	    --ssh-name cli --vnc off --mem 2048 --cpu 2 --data-dir $D >$D/boot.log 2>&1 ||
	    { tail -30 $D/boot.log; exit 1; }
	ssh -o ConnectTimeout=20 cli 'freebsd-version -ku; uname -v' || { tail -30 $D/boot.log; exit 1; }
	scp $h/acl-raw.c cli:/var/tmp/
	# The client reaches the server through the runner: a reverse
	# forward of its own 2049 to the runner's, which is the tunnel to
	# the server VM.
	ssh -f -N -o ExitOnForwardFailure=yes -R 2049:127.0.0.1:2049 cli || exit 1
	ssh cli 'cc -D_ACL_PRIVATE -o /var/tmp/acl-raw /var/tmp/acl-raw.c && sysctl vfs.nfs.enable_uidtostring=1 2>/dev/null; kldload nfscl 2>/dev/null; mkdir -p /mnt/nfs'
	;;
stock)
	ssh cli 'set -x
	    mount -t nfs -o nfsv4,minorversion=1,port=2049,retrycnt=1 127.0.0.1:/tank/as /mnt/nfs || exit 1
	    ls -ld /mnt/nfs/d
	    getfacl /mnt/nfs; echo "rc=$?"
	    getfacl /mnt/nfs/d; echo "rc=$?"; getfacl /mnt/nfs/d2; echo "rc=$?"
	    /var/tmp/acl-raw get /mnt/nfs/d; echo "rc=$?"; /var/tmp/acl-raw get /mnt/nfs/d2; echo "rc=$?"
	    ls -l /mnt/nfs/d2; echo "rc=$?"
	    umount /mnt/nfs' 2>&1
	;;
patched)
	ssh freebsd 'set -x
	    mkdir -p /mnt/nfs
	    mount -t nfs -o nfsv4,minorversion=1 127.0.0.1:/tank/as /mnt/nfs || exit 1
	    /var/tmp/acl-raw get /mnt/nfs/d; echo "rc=$?"; /var/tmp/acl-raw get /mnt/nfs/d2; echo "rc=$?"
	    getfacl /mnt/nfs/d; echo "rc=$?"; getfacl /mnt/nfs/d2; echo "rc=$?"
	    umount /mnt/nfs' 2>&1
	;;
esac
