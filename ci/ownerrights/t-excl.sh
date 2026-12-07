#!/bin/sh
# t-excl.sh [built]: what an exclusive create makes of the mode and of an
# inherited ACL, on ZFS itself and through the NFSv4.1 and NFSv4.0 clients
# of the same kernel: mkstemp, and the tools that make their file with
# O_EXCL.  Run by the release's kernel and by the built ones.
. /var/tmp/or/ci/lib.sh
[ "${1:-}" = built ] && built
proof
P=$O/pool
mkdir -p $P /mnt/x
rm -f $P/xcl.img; truncate -s 256m $P/xcl.img
zpool create -f -m /xcl xcl $P/xcl.img || exit 1
zfs create -o aclinherit=passthrough -o aclmode=passthrough xcl/s
zfs create xcl/d
zfs create -o aclmode=restricted xcl/r
chmod 755 /xcl
area /xcl/s/stock "$GRP"
area /xcl/d/stock "$GRP"
area /xcl/r/stock "$GRP"
if [ "${1:-}" = built ]; then
	area /xcl/s/or "$ORI,$GRP"
	area /xcl/d/or "$ORI,$GRP"
	area /xcl/r/or "$ORI,$GRP"
fi
sources
sh /var/tmp/or/ci/nfs-server.sh /xcl/s /xcl/d /xcl/r 2>&1 | grep -E 'probe|^[0-9]'
show() { stat -f '    mode %Sp owner %Su:%Sg' $1; getfacl -q $1 | sed 's/^/    /'; }
# excl NAME COMMAND: the file a tool makes through the mount, as the
# server has it.
excl() {
	rm -f $D/$1; made=$1; shift
	as m1 "$*"
	if [ -e $D/$made ]; then
		show $D/$made
	else
		echo "    $made is not there"
	fi
}
for v in 1 0; do
	for ds in s d r; do
		mount -t nfs -o nfsv4,minorversion=$v 127.0.0.1:/xcl/$ds /mnt/x ||
		    continue
		for a in stock or; do
			[ -d /xcl/$ds/$a ] || continue
			echo "##### xcl/$ds/$a, NFSv4.$v"
			D=/xcl/$ds/$a; M=/mnt/x/$a
			rm -f /xcl/$ds/$a/l.* /xcl/$ds/$a/n.*
			as m1 "mktemp /xcl/$ds/$a/l.XXXXXX"
			for f in /xcl/$ds/$a/l.*; do [ -e $f ] && show $f; done
			as m1 "mktemp /mnt/x/$a/n.XXXXXX"
			for f in /xcl/$ds/$a/n.*; do [ -e $f ] && show $f; done
			# What an editor does next, where the create failed.
			fresh /mnt/x/$a/f
			as m1 "vim -u NONE -i NONE -es -c 'normal Ax' -c wq /mnt/x/$a/f"
			echo "    content: $(tr '\n' '|' </xcl/$ds/$a/f)"
			PIPE=1 as m1 "vim -u NONE -i NONE -es -c 'normal Ay' -c wq /mnt/x/$a/f"
			echo "    content: $(tr '\n' '|' </xcl/$ds/$a/f)"
			excl i "install -m 640 /var/tmp/src $M/i"
			excl f "tar -xf /var/tmp/t.tar -C $M"
			excl r "rsync -rlt /var/tmp/src $M/r"
			fresh $M/s; as m1 "sed -i '' s/a/b/ $M/s"; show $D/s
			echo "    content: $(tr '\n' '|' <$D/s)"
		done
		umount /mnt/x
	done
done
service nfsd onestop >/dev/null 2>&1; service mountd onestop >/dev/null 2>&1
zpool destroy xcl
