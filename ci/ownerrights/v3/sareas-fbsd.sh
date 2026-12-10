#!/bin/sh
# sareas-fbsd.sh LABEL...: the v3 areas in /tank/s (aclmode and
# aclinherit passthrough, made by t-local.sh), one pair per client.
. /var/tmp/or/ci/lib.sh
built
for L; do
	for d in /tank/s/v3or-$L /tank/s/v3st-$L; do
		rm -rf $d; mkdir $d; chown root:proj $d; chmod 770 $d
		case $d in *v3or-*) a="$ORI,$GRP" ;; *) a="$GRP" ;; esac
		setfacl -m "$a" $d; echo "$d setfacl rc=$?"
		getfacl -q $d | sed 's/^/    /'
	done
done
chmod 777 /tank/s
