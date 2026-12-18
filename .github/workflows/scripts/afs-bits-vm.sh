#!/bin/sh
# The server side, in the FreeBSD VM.
#   stock                 stock kernel and ZFS: pool, export (phase A)
#   build ZFS_REV         build OpenZFS ZFS_REV (userland and module)
#   load                  load it, pool, aclscope=directory and =file
#                         datasets, export (phase B)
#   unload
#   srv CMD...            helpers the client calls over ssh
set -u
export PATH=/usr/local/sbin:/usr/local/bin:$PATH
out=/var/tmp/out
mkdir -p $out
z=/var/tmp/zfs
users() {
	pw groupadd nfsg -g 5000 2>/dev/null
	for u in 1 2 3 4 5; do pw useradd nu$u -u 500$u -g 5000 2>/dev/null; done
	return 0
}
export_it() {
	{ echo 'V4: / -sec=sys'; for p; do echo "$p -maproot=root"; done; } > /etc/exports
	sysctl vfs.nfsd.enable_stringtouid=1 vfs.nfsd.issue_delegations=0
	sysctl vfs.nfsd.server_min_minorversion4=1 2>/dev/null
	# Restart, not reload: after the reboot nfsd and mountd come up
	# from rc.conf with the exports of phase A, and a reload left the
	# new datasets unexported (SETATTR then got NFS4ERR_NOFILEHANDLE,
	# which nfsd returns for a modifying op on an unexported vnode).
	sysrc rpcbind_enable=YES mountd_enable=YES nfs_server_enable=YES \
	    nfsv4_server_enable=YES nfsv4_server_only=YES \
	    nfs_reserved_port_only=NO >/dev/null
	service nfsd stop >/dev/null 2>&1; service mountd stop >/dev/null 2>&1
	service rpcbind start; service mountd start; service nfsd start
	cat /etc/exports
	sysctl vfs.nfsd.nfs_privport=0
	sleep 2
	showmount -e 127.0.0.1 || :
}
case $1 in
stock)
	set -x
	users
	cc -o /var/tmp/acl-raw /var/tmp/acl-raw.c || exit 1
	kldload zfs 2>/dev/null; kldstat | grep -i zfs
	truncate -s 1g /var/tmp/pool.img
	zpool create -f -O aclmode=passthrough -O aclinherit=passthrough tank /var/tmp/pool.img || exit 1
	zfs create tank/st && mkdir /tank/st/d && chmod 0777 /tank/st/d
	zfs get -H acltype tank/st
	export_it /tank/st
	;;
build)
	set -x
	T=$2
	export ASSUME_ALWAYS_YES=YES MAKE=gmake
	pkg install -y autoconf automake gettext-runtime git gmake libtool \
	    pkgconf python3 >/dev/null || exit 1
	mkdir -p /usr/src && tar -C /usr/src -xzf /var/tmp/sys.tgz || exit 1
	git config --global --add safe.directory '*'
	git clone -q --filter=blob:none https://github.com/nsrg-fmlorg/zfs.git $z || exit 1
	cd $z && git checkout -q $T || exit 1
	git log --oneline -3
	ncpu=$(sysctl -n hw.ncpu)
	files=$(git diff --name-only $T~1 $T -- '*.c' '*.h' | tr '\n' '|' | sed 's/|$//')
	extra="-Wextra -Wno-unused-parameter -Wno-sign-compare -Wno-missing-field-initializers"
	./autogen.sh >/dev/null 2>&1
	./configure --with-config=user --prefix=/usr/local \
	    --with-libintl-prefix=/usr/local >$out/configure-user.log 2>&1 &&
	    gmake -j$ncpu >$out/build-user.log 2>&1 &&
	    gmake install >$out/install-user.log 2>&1 || { tail -40 $out/*user.log; exit 1; }
	for r in base tip; do
		rev=$T; [ $r = base ] && rev=$T~1
		w=/var/tmp/zw-$r
		git worktree add -q --detach $w $rev
		(cd $w && ./autogen.sh >/dev/null 2>&1 &&
		    ./configure --with-config=kernel >/dev/null 2>&1 &&
		    gmake -C module gitrev >/dev/null 2>&1;
		    make -C module -f Makefile.bsd -j$ncpu SYSDIR=/usr/src/sys \
		    WITH_DEBUG=true WERROR= "CWARNEXTRA+=$extra" \
		    >$out/kmod-$r.log 2>&1) || { tail -40 $out/kmod-$r.log; exit 1; }
		cp $w/module/openzfs.ko /var/tmp/openzfs-$r.ko || exit 1
		grep 'warning:' $out/kmod-$r.log | sed -e "s|$w/||" -e 's|^\.\./||' \
		    -e 's/:[0-9]*:[0-9]*:/:/' | sed -E 's|^.*/?(module/)|\1|' |
		    grep -E "($files):" | sort -u > $out/zwarn-$r.txt
		echo "$r: $(grep -c 'warning:' $out/kmod-$r.log) warnings, $(wc -l < $out/zwarn-$r.txt) in $files"
	done
	comm -13 $out/zwarn-base.txt $out/zwarn-tip.txt | tee $out/zwarn-new.txt
	echo "new ZFS warnings: $(wc -l < $out/zwarn-new.txt)"
	;;
load)
	set -x
	kldstat -q -m zfs && { echo "zfs already loaded"; exit 1; }
	users
	cc -o /var/tmp/acl-raw /var/tmp/acl-raw.c || exit 1
	kldload /var/tmp/openzfs-tip.ko || exit 1
	sysctl -n vfs.zfs.version.module
	truncate -s 2g /var/tmp/pool.img
	zpool create -f -O aclmode=passthrough -O aclinherit=passthrough tank /var/tmp/pool.img || exit 1
	zfs create -o aclscope=directory tank/as || exit 1
	zfs create tank/af || exit 1
	zfs get -H aclscope,acltype tank/as tank/af
	for d in /tank/as/d /tank/as/d2 /tank/af/d; do mkdir $d && chmod 0777 $d; done
	for d in /tank/as/d /tank/as/d2; do
		echo hello > $d/f && chown nu1:nfsg $d/f && chmod 0644 $d/f
	done
	chmod 0755 /tank/as /tank/af
	export_it /tank/as /tank/af
	;;
unload)
	set -x
	service nfsd stop; service mountd stop
	zpool export tank || zpool export -f tank
	rm -f /var/tmp/pool.img
	kldunload openzfs-tip.ko 2>/dev/null || kldunload -n zfs
	exit 0
	;;
srv)
	shift
	case $1 in
	raw)	/var/tmp/acl-raw get $2 ;;
	setraw)	p=$2; shift 2; /var/tmp/acl-raw set $p "$@" ;;
	sysctl)	sysctl $2 ;;
	state)	nfsdumpstate -l $2 | sed 1d ;;
	lk)	su -m nu$2 -c "python3 /var/tmp/lk.py $3 $4" ;;
	nfsd)	service nfsd stop >/dev/null 2>&1
		sysctl vfs.nfsd.enable_locallocks=$2 vfs.nfsd.issue_delegations=$3
		service nfsd start >/dev/null 2>&1; sleep 2; pgrep -x nfsd >/dev/null && echo "nfsd up" ;;
	esac
	;;
esac
