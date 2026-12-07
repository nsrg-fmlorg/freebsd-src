#!/bin/sh
# t-note.sh: the line ZFS writes to the kernel log when a chmod under
# aclmode=discard empties an ACL that has OWNER_RIGHTS@.  One line for a
# mounted dataset, however many files; none where nothing was lost.
. /var/tmp/or/ci/lib.sh
built
proof
P=$O/pool
N=10000
rm -f $P/note.img; truncate -s 1g $P/note.img
zpool create -f -m /note note $P/note.img || exit 1
zfs create note/a
zfs create note/b
zfs create -o aclmode=passthrough note/p
zfs create note/plain
zfs get -H -o name,value aclmode note/a note/b note/p note/plain
for d in a b p; do area /note/$d/or "$ORI,$GRP"; done
# rsync -a makes the first like its source, a directory of root's.
area /note/a/or2 "$ORI,$GRP"
area /note/plain/stock "$GRP"
lines() { dmesg -a | grep -c 'as aclmode=discard has it'; }
rm -rf /var/tmp/many; mkdir /var/tmp/many
(cd /var/tmp/many && jot $N | xargs touch)
echo "--- $N files by m1 in note/a/or, then root's rsync -a over them"
su -m m1 -c "cp -R /var/tmp/many/ /note/a/or/"
# Another mode at the source, for rsync to have one to set.
(cd /var/tmp/many && jot $N | xargs chmod 600)
echo "  files: $(ls /note/a/or | wc -l)"
getfacl -q /note/a/or/1 | sed 's/^/    /'
echo "  lines before: $(lines)"
rsync -a /var/tmp/many/ /note/a/or/; echo "  rsync rc=$?"
getfacl -q /note/a/or/1 | sed 's/^/    /'
(cd /note/a/or && jot $N | xargs getfacl -q) >$O/out/note-acls.txt
echo "  files left with the group's entry: $(grep -c 'group:proj' $O/out/note-acls.txt)"
echo "  files with owner_rights@: $(grep -c 'owner_rights@' $O/out/note-acls.txt)"
rm -f $O/out/note-acls.txt
echo "  lines after: $(lines)"
echo "--- one chmod in another dataset"
su -m m1 -c "sh -c 'echo a > /note/b/or/f'"
chmod 640 /note/b/or/f; echo "  lines: $(lines)"
chmod 600 /note/b/or/f; echo "  lines after a second chmod: $(lines)"
echo "--- aclmode=passthrough: nothing is lost"
su -m m1 -c "sh -c 'echo a > /note/p/or/f'"
chmod 640 /note/p/or/f; getfacl -q /note/p/or/f | sed 's/^/    /'
echo "  lines: $(lines)"
echo "--- aclmode=discard without OWNER_RIGHTS@: as it always was"
su -m m1 -c "sh -c 'echo a > /note/plain/stock/f'"
chmod 640 /note/plain/stock/f; getfacl -q /note/plain/stock/f | sed 's/^/    /'
echo "  lines: $(lines)"
echo "--- note/a mounted again"
su -m m1 -c "sh -c 'echo a > /note/a/or2/f'"
chmod 640 /note/a/or2/f; echo "  lines before the mount: $(lines)"
zfs unmount note/a; zfs mount note/a
su -m m1 -c "sh -c 'echo a > /note/a/or2/g'"
chmod 640 /note/a/or2/g; echo "  lines: $(lines)"
dmesg -a | grep 'as aclmode=discard has it' | sed 's/^/    /'
zpool destroy note
rm -rf /var/tmp/many
