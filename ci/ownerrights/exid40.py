#!/usr/bin/env python3
"""NFSv4.0 has no EXCHANGE_ID, so an NFSv4.0 client is shown the acl as a
client without the flag (see exid.py), unless the export says
-extwho=new.  The xdacl of the version before is a number the server does
not know.  From pynfs's nfs4.0 directory, with "ssh freebsd" reaching the
server:
    exid40.py DIR
DIR is a directory on ZFS as a path from the server's root.  What the
object holds is read on the server with ACL_TYPE_NFS4X (acltype).  Each
check prints ok or FAILED; the last line counts the FAILED ones.
"""
import os, struct, subprocess, sys
sys.path.insert(0, os.getcwd())
import use_local
sys.path.insert(0, os.path.join(os.getcwd(), 'lib'))
import nfs4lib, nfs_ops, rpc.rpc as rpc
from xdrdef.nfs4_const import *
from xdrdef.nfs4_type import fattr4, stateid4, nfsace4
op = nfs_ops.NFS4ops()
nfs4lib.SHOW_TRAFFIC = 0

d = sys.argv[1].strip('/').encode().split(b'/')
XDACL = 95
pid = b'%d' % os.getpid()
fails = 0
count = 0
def t(what, got, want):
    global fails, count
    ok = got == want
    n = lambda v: nfsstat4.get(v, v) if isinstance(v, int) and not isinstance(v, bool) else v
    print('%s %s: got %s, want %s' % ('ok    ' if ok else 'FAILED', what, n(got), n(want)))
    sys.stdout.flush()
    fails += not ok
    count += 1
def srv(cmd):
    r = subprocess.run(['ssh', 'freebsd', cmd], capture_output=True, text=True)
    return r.returncode, (r.stdout + r.stderr).strip()
def exports(opt):
    srv("sed -i '' -E 's/ -extwho=[a-z]+//; s/^(\\/[^ ]*) /\\1 %s/' /etc/exports"
        " && service mountd onereload >/dev/null 2>&1; sleep 1" %
        (opt + ' ' if opt else ''))
B = '/var/tmp/or/bin/acltype'
def whole(path):
    return srv('%s get 5 /%s' % (B, path))[1]

srv('sysctl vfs.nfsd.exchid_extwho=2048 vfs.acl_nfs4_extwho=0')
c = nfs4lib.NFS4Client(b'exid40-' + pid, host=b'127.0.0.1', port=2049,
                       homedir=d, sec_list=[rpc.SecAuthSys(0, b'x', 0, 0, [])])
c.init_connection()
ZERO = stateid4(0, b'\0' * 12)
r = c.compound(c.use_obj(d) + [op.getattr(nfs4lib.list2bitmap(
    [FATTR4_SUPPORTED_ATTRS, FATTR4_TYPE, XDACL]))])
t('GETATTR asking for %d too' % XDACL, r.status, NFS4_OK)
if r.status == NFS4_OK:
    at = r.resarray[-1].obj_attributes
    t('what came back', sorted(at.keys()), [FATTR4_SUPPORTED_ATTRS, FATTR4_TYPE])
fa = fattr4(nfs4lib.list2bitmap([XDACL]), struct.pack('>II', 0, 0))
t('SETATTR of %d' % XDACL, c.compound(c.use_obj(d) + [op.setattr(ZERO, fa)]).status,
  NFS4ERR_ATTRNOTSUPP)

f = d + [b'f40-' + pid]
path = b'/'.join(f).decode()
srv('rm -f /%s; echo a > /%s; %s set 5 /%s '
    '"user:2003:r::allow,owner_rights@:c::allow,everyone@:c::allow"' %
    (path, path, B, path))
E = nfsace4(ACE4_ACCESS_ALLOWED_ACE_TYPE, 0, ACE4_READ_ACL, b'OWNER_RIGHTS@')
U = nfsace4(ACE4_ACCESS_ALLOWED_ACE_TYPE, 0, ACE4_READ_DATA | ACE4_READ_ATTRIBUTES |
            ACE4_READ_ACL | ACE4_SYNCHRONIZE, b'2003')
O = nfsace4(ACE4_ACCESS_ALLOWED_ACE_TYPE, 0, 0x1f01ff, b'OWNER@')
for opt, sees in (('', False), ('-extwho=old', False), ('-extwho=new', True)):
    exports(opt)
    w = 'NFSv4.0, exports %s' % (opt or 'as they come')
    r = c.compound(c.use_obj(f) + [op.getattr(nfs4lib.list2bitmap([FATTR4_ACL]))])
    t('%s: GETATTR acl' % w, r.status, NFS4_OK)
    whos = [e.who for e in r.resarray[-1].obj_attributes[FATTR4_ACL]] \
        if r.status == NFS4_OK else []
    t('%s: OWNER_RIGHTS@ in the acl' % w, b'OWNER_RIGHTS@' in whos, sees)
    st = c.compound(c.use_obj(f) + [op.setattr(ZERO, {FATTR4_ACL: [U, O]})]).status
    t('%s: an acl without it, SETATTR' % w, st, NFS4_OK)
    t('%s: OWNER_RIGHTS@ on the server afterwards' % w,
      'owner_rights@' in whole(path), not sees)
    st = c.compound(c.use_obj(f) + [op.setattr(ZERO, {FATTR4_ACL: [E, U, O]})]).status
    t('%s: an acl with it, SETATTR' % w, st, NFS4_OK if sees else NFS4ERR_BADOWNER)
    t('%s: OWNER_RIGHTS@ on the server afterwards' % w,
      'owner_rights@' in whole(path), True)
exports('')
srv('sysctl vfs.nfsd.exchid_extwho=0')
print('checks: %d' % count)
print('unexpected: %d' % fails)
