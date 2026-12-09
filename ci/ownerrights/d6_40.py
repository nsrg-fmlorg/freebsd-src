#!/usr/bin/env python3
"""ACL_Choice, the dacl and the sacl are of NFSv4.1 on
(draft-ietf-nfsv4-acls-update-06 L3884, RFC 8881 5.6).  In NFSv4.0 their
numbers are ones the server does not know, with vfs.nfsd.acl_choice set or
not.  From pynfs's nfs4.0 directory, with "ssh freebsd" reaching the server:
    d6_40.py DIR
"""
import os, struct, subprocess, sys
sys.path.insert(0, os.getcwd())
import use_local
sys.path.insert(0, os.path.join(os.getcwd(), 'lib'))
import nfs4lib, nfs_ops, rpc.rpc as rpc
from xdrdef.nfs4_const import *
from xdrdef.nfs4_type import fattr4, stateid4
op = nfs_ops.NFS4ops()
nfs4lib.SHOW_TRAFFIC = 0

d = sys.argv[1].strip('/').encode().split(b'/')
ACC, DACL, SACL = 94, 58, 59
pid = b'%d' % os.getpid()
fails = 0
def t(what, got, want):
    global fails
    ok = got == want
    n = lambda v: nfsstat4.get(v, v) if isinstance(v, int) and not isinstance(v, bool) else v
    print('%s %s: got %s, want %s' % ('ok    ' if ok else 'FAILED', what, n(got), n(want)))
    sys.stdout.flush()
    fails += not ok

c = nfs4lib.NFS4Client(b'd6-40-' + pid, host=b'127.0.0.1', port=2049,
                       homedir=d, sec_list=[rpc.SecAuthSys(0, b'x', 0, 0, [])])
c.init_connection()
ZERO = stateid4(0, b'\0' * 12)
for a in (0, 1):
    subprocess.run(['ssh', 'freebsd', 'sysctl -w vfs.nfsd.acl_choice=%d' % a],
                   capture_output=True)
    w = 'NFSv4.0, vfs.nfsd.acl_choice=%d' % a
    r = c.compound(c.use_obj(d) + [op.getattr(nfs4lib.list2bitmap(
        [FATTR4_SUPPORTED_ATTRS, FATTR4_TYPE]))])
    t('%s: GETATTR' % w, r.status, NFS4_OK)
    if r.status == NFS4_OK:
        sup = nfs4lib.bitmap2list(r.resarray[-1].obj_attributes[FATTR4_SUPPORTED_ATTRS])
        t('%s: supported_attrs past mounted_on_fileid' % w,
          [x for x in sup if x > FATTR4_MOUNTED_ON_FILEID], [])
    for num in (ACC, DACL, SACL):
        # Asked for alone, so that nothing has to be decoded.
        r = c.compound(c.use_obj(d) + [op.getattr(nfs4lib.list2bitmap([num]))])
        t('%s: GETATTR of %d gives nothing for it' % (w, num),
          (r.status, sorted(r.resarray[-1].obj_attributes.keys()) if r.status == NFS4_OK
           else None), (NFS4_OK, []))
    for num in (DACL, SACL):
        fa = fattr4(nfs4lib.list2bitmap([num]), struct.pack('>II', 0, 0))
        r = c.compound(c.use_obj(d) + [op.setattr(ZERO, fa)])
        t('%s: SETATTR of %d' % (w, num), r.status, NFS4ERR_ATTRNOTSUPP)
subprocess.run(['ssh', 'freebsd', 'sysctl -w vfs.nfsd.acl_choice=0'], capture_output=True)
print('unexpected: %d' % fails)
