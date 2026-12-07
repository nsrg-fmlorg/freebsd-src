#!/bin/sh
# What the release's nfsd answers to OWNER_RIGHTS@, from the Linux client.
# /tank3 is a pool the release can write.
OUT=$1
m=/mnt/old
{
	sudo mkdir -p $m
	sudo mount -t nfs -o vers=4.1,proto=tcp,port=2049,addr=127.0.0.1,clientaddr=127.0.0.1,sec=sys,hard,timeo=100,retrans=2 \
	    127.0.0.1:/tank3 $m || exit 1
	sudo mkdir -p $m/d/o; sudo nfs4_getfacl $m/d/o
	sudo nfs4_setfacl -a A:fd:OWNER_RIGHTS@:c $m/d/o
	echo "  nfs4_setfacl OWNER_RIGHTS@ rc=$?"
	sudo nfs4_setfacl -a A:fdg:3000:rx $m/d/o
	echo "  nfs4_setfacl group rc=$?"
	sudo nfs4_getfacl $m/d/o
	sudo umount $m
} 2>&1 | tee "$OUT/nfs-linux-old.txt"
