#!/bin/sh
# The Linux side, once: the NFS client, the ACL tools, and the same
# members as on the server, as AUTH_SYS carries numbers.
sudo apt-get install -y -q nfs-common nfs4-acl-tools attr rsync vim-tiny >/dev/null 2>&1
sudo modprobe nfs || {
	sudo apt-get install -y -q "linux-modules-extra-$(uname -r)" >/dev/null 2>&1
	sudo modprobe nfs
}
sudo modprobe nfsv4
echo Y | sudo tee /sys/module/nfs/parameters/nfs4_disable_idmapping >/dev/null
sudo groupadd -g 2000 orusers; sudo groupadd -g 3000 proj; sudo groupadd -g 3001 solo
sudo useradd -u 2001 -g 2000 -G proj,solo -m m1
sudo useradd -u 2002 -g 2000 -G proj -m m2
sudo useradd -u 2003 -g 2000 -m out
id m1; id m2; id out
which nfs4_getfacl nfs4_setfacl vi rsync
