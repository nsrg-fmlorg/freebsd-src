#!/usr/bin/env python3
"""notag.py nfs_commonacl.c: the file with the tag of OWNER_RIGHTS@ taken
out of what nfsrv_buildacl() can name, on stdout.  For the kernel that
stands for an NFS server older than its file system."""
import sys
s = open(sys.argv[1]).read()
for old, new in (
    ('\t\tcase ACL_EVERYONE:\n\t\tcase ACL_OWNER_RIGHTS:\n'
     '\t\tcase ACL_CREATOR_OWNER:\n',
     '\t\tcase ACL_EVERYONE:\n\t\tcase ACL_CREATOR_OWNER:\n'),
    ('\t\tcase ACL_OWNER_RIGHTS:\n'
     '\t\t\t/* draft-ietf-nfsv4-acls-update-06 8.4.3 */\n'
     '\t\t\tisowner = 1;\n'
     '\t\t\tname = "OWNER_RIGHTS@";\n'
     '\t\t\tnamelen = 13;\n'
     '\t\t\tbreak;\n', '')):
    if s.count(old) != 1:
        sys.exit('notag.py: %r is there %d times' % (old, s.count(old)))
    s = s.replace(old, new)
sys.stdout.write(s)
