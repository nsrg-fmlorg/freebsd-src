#!/bin/sh
# The server side, in the FreeBSD VM running the kernel of the fix.
#   build ZFS_BASE ZFS_TIP  build the ZFS userland (tip) and the module
#                           of each, with -Wextra, and list the new
#                           warnings in the files the ZFS change touches
#   load base|tip           load that module, make the pool, the
#                           aclscope=directory dataset and the export
#   unload                  undo load
#   srv CMD...              helpers the client calls over ssh
set -u
export PATH=/usr/local/sbin:/usr/local/bin:$PATH
out=/var/tmp/out
mkdir -p $out
z=/var/tmp/zfs
case $1 in
build)
	set -x
	B=$2 T=$3
	export ASSUME_ALWAYS_YES=YES MAKE=gmake
	pkg install -y autoconf automake gettext-runtime git gmake libtool \
	    pkgconf python3 >/dev/null || exit 1
	mkdir -p /usr/src && tar -C /usr/src -xzf /var/tmp/sys.tgz || exit 1
	git config --global --add safe.directory '*'
	git clone -q --filter=blob:none https://github.com/zakinko/zfs.git $z || exit 1
	cd $z && git checkout -q $T || exit 1
	ncpu=$(sysctl -n hw.ncpu)
	files=$(git diff --name-only $B $T -- '*.c' '*.h' | tr '\n' '|' | sed 's/|$//')
	extra="-Wextra -Wno-unused-parameter -Wno-sign-compare -Wno-missing-field-initializers"
	./autogen.sh >/dev/null 2>&1
	./configure --with-config=user --prefix=/usr/local \
	    --with-libintl-prefix=/usr/local >$out/configure-user.log 2>&1 &&
	    gmake -j$ncpu >$out/build-user.log 2>&1 &&
	    gmake install >$out/install-user.log 2>&1 || { tail -40 $out/*user.log; exit 1; }
	for r in base tip; do
		rev=$B; [ $r = tip ] && rev=$T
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
	ls -l /var/tmp/openzfs-*.ko
	;;
load)
	set -x
	kldstat -q -m zfs && { echo "zfs already loaded"; exit 1; }
	# A panic writes a textdump to swap and resets, and savecore
	# picks it up at boot, for the crash step of the workflow.
	sw=$(swapinfo | awk 'NR == 2 { print $1 }')
	echo "swap: $sw"
	if [ -n "$sw" ]; then
		dumpon -v $sw && sysrc dumpdev=$sw >/dev/null
		sysctl debug.ddb.textdump.pending=1
		ddb script kdb.enter.panic="textdump set; capture on; show pcpu; bt; ps; show alllocks; show lockedvnods; capture off; call doadump; reset"
		ddb script kdb.enter.witness="textdump set; capture on; bt; show alllocks; capture off; call doadump; reset"
	fi
	kldload /var/tmp/openzfs-$2.ko || exit 1
	sysctl -n vfs.zfs.version.module
	kldstat | grep -i zfs
	truncate -s 2g /var/tmp/pool.img
	zpool create -f -O aclmode=passthrough tank /var/tmp/pool.img || exit 1
	zfs create -o aclinherit=passthrough -o aclscope=directory tank/as || exit 1
	zfs get -H aclscope,acltype tank/as
	pw groupadd nfsg -g 5000 2>/dev/null
	pw useradd nu1 -u 5001 -g 5000 2>/dev/null
	pw useradd nu2 -u 5002 -g 5000 2>/dev/null
	d=/tank/as/d
	mkdir $d && chmod 0700 $d && setfacl -b $d
	setfacl -a 0 user:nu2:x:d:allow $d
	setfacl -a 0 user:nu1:rwpdaARWcs:fdi:allow $d
	setfacl -a 0 user:nu1:rwxpDaRcs:d:allow $d
	chmod 0755 /tank/as
	echo hello > $d/f && chown nu1:nfsg $d/f
	getfacl $d
	printf 'V4: / -sec=sys\n/tank/as -maproot=root\n' > /etc/exports
	sysctl vfs.nfsd.enable_stringtouid=1
	sysctl vfs.nfsd.issue_delegations=1
	sysctl vfs.nfsd.server_min_minorversion4=1 2>/dev/null
	if ! pgrep -q -x nfsd; then
		sysrc rpcbind_enable=YES mountd_enable=YES nfs_server_enable=YES \
		    nfsv4_server_enable=YES nfsv4_server_only=YES \
		    nfs_reserved_port_only=NO >/dev/null
		service rpcbind start; service mountd start; service nfsd start
	else
		service mountd reload
	fi
	# The client comes through the ssh tunnel, from an unreserved port.
	sysctl vfs.nfsd.nfs_privport=0
	sleep 2
	showmount -e 127.0.0.1 || :
	sysctl vfs.nfsd.issue_delegations
	;;
unload)
	set -x
	service nfsd stop; service mountd stop
	zpool export tank || zpool export -f tank
	rm -f /var/tmp/pool.img
	kldunload openzfs-base.ko 2>/dev/null || kldunload openzfs-tip.ko 2>/dev/null ||
	    kldunload -n zfs
	kldstat | grep -i zfs && exit 1
	exit 0
	;;
srv)
	shift
	case $1 in
	grant)	setfacl -a 0 user:nu2:rwpaRcs:fdi:allow /tank/as/d ;;
	revoke)	setfacl -x 0 /tank/as/d ;;
	state)	nfsdumpstate -l /tank/as/d/f | sed 1d ;;
	acl)	getfacl -q /tank/as/d | head -3 ;;
	reset)	d=/tank/as/d
		setfacl -b $d
		setfacl -a 0 user:nu2:x:d:allow $d
		setfacl -a 0 user:nu1:rwpdaARWcs:fdi:allow $d
		setfacl -a 0 user:nu1:rwxpDaRcs:d:allow $d ;;
	esac
	;;
esac
