#!/bin/sh
# t-exid-linuxsrv.sh OUT: the runner's own Linux nfsd, of the release's
# kernel, which refuses an eia_flags bit it does not know, against the
# built FreeBSD client with vfs.nfs.exchid_extwho set and not.  The client
# has to send its EXCHANGE_ID again without the flag.  Each check prints
# ok or FAILED; the last line counts the FAILED ones.
OUT=$1
fails=0 count=0
chk() {
	count=$((count + 1))
	if [ "$2" = "$3" ]; then echo "ok     $1: got $2"
	else echo "FAILED $1: got $2, want $3"; fails=$((fails + 1)); fi
}
{
uname -r
sudo apt-get install -y -q nfs-kernel-server >/dev/null 2>&1
sudo mkdir -p /srv/exid; echo a | sudo tee /srv/exid/f >/dev/null; sudo chmod 777 /srv/exid
echo '/srv/exid 127.0.0.1(rw,no_root_squash,insecure,no_subtree_check,fsid=0)' | sudo tee /etc/exports
sudo systemctl restart nfs-kernel-server; sudo exportfs -ra; sudo exportfs -v
ssh -f -N -o ExitOnForwardFailure=yes -R 22049:127.0.0.1:2049 freebsd
sleep 2
for cli in 2048 0; do
	ssh freebsd "sysctl vfs.nfs.exchid_extwho=$cli" >/dev/null
	ssh freebsd 'mkdir -p /mnt/ls; timeout 120 mount -t nfs -o nfsv4,minorversion=1,port=22049 127.0.0.1:/ /mnt/ls'
	chk "client $cli: mount" $? 0
	chk "client $cli: read a file" "$(ssh freebsd 'cat /mnt/ls/f')" a
	ssh freebsd 'echo b > /mnt/ls/g'
	chk "client $cli: write a file" "$(cat /srv/exid/g)" b
	ssh freebsd '/var/tmp/or/bin/acltype get 5 /mnt/ls/f' >/dev/null 2>&1
	chk "client $cli: ACL_TYPE_NFS4X does not read (an old client)" $? 1
	sudo rm -f /srv/exid/g
	ssh freebsd 'umount /mnt/ls'
done
ssh freebsd 'sysctl vfs.nfs.exchid_extwho=0' >/dev/null
pkill -f -- '-R 22049:127.0.0.1:2049' || true
sudo systemctl stop nfs-kernel-server
echo "checks: $count"
echo "unexpected: $fails"
} 2>&1 | tee "$OUT/exid-linuxsrv.txt"
