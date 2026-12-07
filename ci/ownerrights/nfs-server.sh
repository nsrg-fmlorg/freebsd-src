#!/bin/sh
# nfs-server.sh DIR...: export the file systems to this machine and to
# whatever comes in through the ssh forward, NFSv4 only, ids as numbers.
{
	echo 'V4: / -sec=sys'
	for d; do echo "$d -maproot=root 127.0.0.1"; done
} >/etc/exports
cat /etc/exports
sysrc nfsv4_server_enable=YES nfsv4_server_only=YES >/dev/null
sysctl vfs.nfsd.enable_stringtouid=1 vfs.nfs.enable_uidtostring=1
if service nfsd onestatus >/dev/null 2>&1; then
	service mountd onereload
else
	service nfsd onestart
fi
sleep 2
service nfsd onestatus; service mountd onestatus
sockstat -4 -l | grep -w 2049
