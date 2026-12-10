#!/bin/sh
# v3-server-fbsd.sh: after nfs-server.sh, serve NFSv3 as well.  The
# clients outside come through the runner's port mappings, from QEMU's
# gateway 10.0.2.2 and from ports that are not reserved; mountd on a
# fixed port (4046) the runner maps.
cat >/etc/exports <<EOT
V4: / -sec=sys
/tank/s -maproot=root 127.0.0.1
/tank/s -maproot=root -network 192.168.122.0/24
EOT
sysrc nfsv4_server_only=NO rpcbind_enable=YES 'mountd_flags=-r -n -p 4046' >/dev/null
service rpcbind onestatus >/dev/null 2>&1 || service rpcbind onestart
service mountd onerestart
# rc.d/nfsd set the lowest version to 4 for nfsv4_server_only and does
# not set it back.
sysctl vfs.nfsd.server_min_nfsvers=2
service nfsd onerestart
sysctl vfs.nfsd.nfs_privport=0 vfs.nfsd.server_min_nfsvers vfs.nfsd.server_max_nfsvers
sleep 2
rpcinfo -p 127.0.0.1
showmount -e 127.0.0.1
