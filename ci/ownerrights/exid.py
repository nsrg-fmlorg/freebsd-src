#!/usr/bin/env python3
"""The EXCHANGE_ID flag that tells a client that handles all of an ACL
(OWNER_RIGHTS@, CREATOR_OWNER@, CREATOR_GROUP@, the who values RFC 8881
6.2.1.5 does not list) from one that does not.  The flag is of no RFC; its
bit is vfs.nfsd.exchid_extwho, 0 unless set.  See sys/fs/nfs/nfsproto.h.

From pynfs's nfs4.1 directory, with "ssh freebsd" reaching the server and
its port 2049 forwarded here:
    exid.py BASE
BASE is a directory on ZFS, as a path from the server's root, that root
may write, exported by /etc/exports as nfs-server.sh writes it.

A session made with the flag, while the server takes it, is a new client;
one made without it, an old one.  What the object's ACL is afterwards is
read as root through the acl of a new client that is kept for the whole
run (the server keeps what a client ID said, whatever the sysctl becomes
later).  Each check prints ok or FAILED; the last line counts the
FAILED ones.
"""
import os, subprocess, sys
import nfs_ops, nfs4client, nfs4lib
from xdrdef.nfs4_const import *
from xdrdef.nfs4_type import *
from rpc.security import AuthSys
from server41tests.environment import create_file, close_file, use_obj
op = nfs_ops.NFS4ops()

base = sys.argv[1].strip('/').encode().split(b'/')
F = 0x800		# NFSV4EXCH_SUPPEXTWHO_TENTATIVE
OTHER = 0x1000		# a bit no RFC assigns, which the server is not set to
XDACL = 95		# the attribute of the version before, no longer served
stamp = b'%d' % os.getpid()
GETFACL = '/var/tmp/or/bin/getfacl'
fails = 0
count = 0

def name(st):
    return nfsstat4.get(st, st) if isinstance(st, int) and \
        not isinstance(st, bool) else st
def t(what, got, want):
    global fails, count
    # A list of statuses is any of them; a list of ACEs is the one value.
    if not isinstance(want, list) or (want and isinstance(want[0], tuple)) or \
       (not want and isinstance(got, list)):
        want = [want]
    ok = got in want
    print('%s %s: got %s, want %s' % ('ok    ' if ok else 'FAILED', what,
          name(got), [name(w) for w in want]))
    sys.stdout.flush()
    fails += not ok
    count += 1

def srv(cmd):
    r = subprocess.run(['ssh', 'freebsd', cmd], capture_output=True, text=True)
    return r.returncode, (r.stdout + r.stderr).strip()
def sysctl(k, v):
    rc, out = srv('sysctl %s=%d' % (k, v))
    return rc
def exports(opt):
    """The export of BASE's file system, with opt added (nfs-server.sh)."""
    srv("sed -i '' -E 's/ -extwho=[a-z]+//; s/^(\\/[^ ]*) /\\1 %s/' /etc/exports"
        " && service mountd onereload >/dev/null 2>&1; sleep 1" %
        (opt + ' ' if opt else ''))
    rc, out = srv('cat /etc/exports')
    print('         | exports: ' + ' / '.join(out.splitlines()))

def client(tag, uid, gid, gids, flags=0, expect=NFS4_OK):
    c = nfs4client.NFS4Client(b'127.0.0.1', 2049, 1)
    c.set_cred(AuthSys().init_cred(uid=uid, gid=gid, name=b'x', gids=gids))
    return c, c.new_client(b'exid-' + tag + stamp, flags=flags, expect=expect)
def session(tag, uid, gid, gids, flags=0):
    c, rec = client(tag, uid, gid, gids, flags)
    s = rec.create_session()
    s.compound([op.reclaim_complete(FALSE)])
    s.eir_flags = rec.flags
    return s
ZERO = stateid4(0, b'\0' * 12)

ALLOW, DENY = ACE4_ACCESS_ALLOWED_ACE_TYPE, ACE4_ACCESS_DENIED_ACE_TYPE
FD = ACE4_FILE_INHERIT_ACE | ACE4_DIRECTORY_INHERIT_ACE
IO = ACE4_INHERIT_ONLY_ACE
RD = ACE4_READ_DATA | ACE4_READ_ATTRIBUTES | ACE4_READ_ACL | ACE4_SYNCHRONIZE
def ace(who, mask=RD, flag=0, typ=ALLOW):
    return nfsace4(typ, flag, mask, who)
def key(e, noinh=False):
    f = e.flag & ~ACE4_INHERITED_ACE if noinh else e.flag
    return (e.type, f, e.access_mask, e.who)
def keys(l, noinh=False):
    return [key(e, noinh) for e in l]
EXT = (b'OWNER_RIGHTS@', b'CREATOR_OWNER@', b'CREATOR_GROUP@')
def ext(e):
    return e.who in EXT
E = ace(b'OWNER_RIGHTS@', ACE4_READ_ACL)
A = ace(b'2003')
B = ace(b'3000', RD | ACE4_WRITE_DATA, ACE4_IDENTIFIER_GROUP)
C = ace(b'EVERYONE@', ACE4_READ_ATTRIBUTES | ACE4_READ_ACL | ACE4_SYNCHRONIZE)
X = ace(b'2002')
OWN = ace(b'OWNER@', RD | ACE4_WRITE_DATA | ACE4_APPEND_DATA | ACE4_WRITE_ACL |
          ACE4_WRITE_ATTRIBUTES)
def show(l):
    if not isinstance(l, list):
        return name(l)
    return '[' + ' '.join('%s%s%s' % (e.who.decode(),
        '+I' if e.flag & ACE4_INHERITED_ACE else '',
        '/D' if e.type == DENY else '') for e in l) + ']'

def get(s, fh, attr):
    """The ACEs, the status, or None where the reply has no such attribute."""
    r = s.compound([op.putfh(fh), op.getattr(nfs4lib.list2bitmap([attr]))])
    if r.status != NFS4_OK:
        return r.status
    v = r.resarray[-1].obj_attributes.get(attr)
    if v is None:
        return None
    return v if attr == FATTR4_ACL else v.na41_aces
def val(attr, aces, flag=0):
    return aces if attr == FATTR4_ACL else nfsacl41(flag, aces)
def put(s, fh, attr, aces, flag=0):
    return s.compound([op.putfh(fh), op.setattr(ZERO, {attr: val(attr, aces, flag)})]).status
def verify(s, fh, attr, aces, neg=False):
    fa = {attr: val(attr, aces)}
    return s.compound([op.putfh(fh), (op.nverify if neg else op.verify)(fa)]).status

# The new client that reads and stores the truth, made while the server
# takes the flag; it keeps it after the sysctl is set back.
t('sysctl vfs.nfsd.exchid_extwho=0x%x' % F, sysctl('vfs.nfsd.exchid_extwho', F), 0)
xroot = session(b'xroot', 0, 0, [], F)
def truth(fh):
    return get(xroot, fh, FATTR4_ACL)
def store(fh, aces):
    st = put(xroot, fh, FATTR4_DACL, aces)
    if st != NFS4_OK:
        t('store an ACL through the dacl of a new client %s' % show(aces), st,
          NFS4_OK)
def fh_of(path, s=None):
    r = (s or xroot).compound(use_obj(path) + [op.getfh()])
    return r.resarray[-1].object if r.status == NFS4_OK else None
def exists(path):
    return xroot.compound(use_obj(path)).status
def getfacl(path):
    rc, out = srv('%s -q /%s' % (GETFACL, b'/'.join(path).decode()))
    for l in out.splitlines():
        print('         | ' + l.strip())

def keep(old, new):
    """What setting new through an old client's acl or dacl makes of old
    (decided 2026-12-11): the ACEs it was not shown stay in front or at the
    end where they were; None for one between the others, which the server
    refuses.  Written apart from the kernel's acl_nfs4_keep_extwho_ends()."""
    nk = [k for k, e in enumerate(old) if not ext(e)]
    if any(ext(e) and nk and nk[0] < k < nk[-1] for k, e in enumerate(old)):
        # Given back as shown, it is let through and changes nothing.
        if keys([e for e in old if not ext(e)]) == keys(new):
            return list(old)
        return None
    if not nk:
        return list(old) + list(new)
    return old[:nk[0]] + list(new) + old[nk[-1] + 1:]

n = [0]
def newfile(d, s=None, attrs=None, how=GUARDED4, tag=b'f'):
    n[0] += 1
    p = d + [b'%s%s-%d' % (tag, stamp, n[0])]
    r = create_file(s or xroot, p[-1], path=p,
                    attrs={FATTR4_MODE: 0o664} if attrs is None else attrs,
                    mode=how, verifier=b'12345678')
    if r.status != NFS4_OK:
        return p, None, r.status
    fh, sid = r.resarray[-1].object, r.resarray[-2].stateid
    return p, fh, sid

def mkdirs(d):
    """plain, and area whose ACL hands OWNER_RIGHTS@ and the group's ACE
    down; m2 holds WRITE_ACL by an ACE in both."""
    for p in (d, d + [b'area'], d + [b'plain']):
        r = xroot.compound(use_obj(p[:-1]) + [op.create(createtype4(NF4DIR), p[-1],
            {FATTR4_MODE: 0o777})])
        if r.status != NFS4_OK:
            t('mkdir %s' % p[-1].decode(), r.status, NFS4_OK)
    G = ace(b'3000', 0x1f01ff & ~(ACE4_WRITE_ACL | ACE4_WRITE_OWNER),
            FD | ACE4_IDENTIFIER_GROUP)
    full = ace(b'OWNER@', 0x1f01ff)
    Ei = ace(b'OWNER_RIGHTS@', ACE4_READ_ACL, FD)
    W2 = ace(b'2002', ACE4_WRITE_ACL, FD)
    store(fh_of(d + [b'area']), [Ei, W2, G, full])
    store(fh_of(d + [b'plain']), [W2, G, full])

MOUTHS = [('acl', FATTR4_ACL), ('dacl', FATTR4_DACL)]
SHAPES = [('first', [E, A, B, C]), ('between', [A, E, B, C]), ('last', [A, B, C, E])]

################################################################ EXCHANGE_ID
def exchange():
    print('##### EXCHANGE_ID')
    for v, why in ((1, 'an assigned bit, SUPP_MOVED_REFER'),
                   (4, 'an assigned bit, SUPP_FENCE_OPS (RFC 7862)'),
                   (F | OTHER, 'two bits'), (0x40000000, 'UPD_CONFIRMED_REC_A')):
        t('sysctl vfs.nfsd.exchid_extwho=0x%x, %s, refused' % (v, why),
          sysctl('vfs.nfsd.exchid_extwho', v) != 0, True)
    rc, out = srv('sysctl -n vfs.nfsd.exchid_extwho')
    t('vfs.nfsd.exchid_extwho stays',
      [l for l in out.splitlines() if l.isdigit()], [[str(F)]])
    c, rec = client(b'e1', 0, 0, [], F)
    t('server takes the flag: the client with it, eir_flags has it',
      bool(rec.flags & F), True)
    c, rec = client(b'e2', 0, 0, [], 0)
    t('server takes the flag: the client without it, eir_flags has it not',
      bool(rec.flags & F), False)
    c, rec = client(b'e3', 0, 0, [], OTHER, NFS4ERR_INVAL)
    t('server takes the flag: another unassigned bit is NFS4ERR_INVAL', rec, None)
    c, rec = client(b'e4', 0, 0, [], F | OTHER, NFS4ERR_INVAL)
    t('server takes the flag: it with another unassigned bit is NFS4ERR_INVAL',
      rec, None)
    t('sysctl vfs.nfsd.exchid_extwho=0', sysctl('vfs.nfsd.exchid_extwho', 0), 0)
    c, rec = client(b'e5', 0, 0, [], F, NFS4ERR_INVAL)
    t('server set to 0: the flag is NFS4ERR_INVAL (RFC 8881 18.35.3)', rec, None)
    c, rec = client(b'e6', 0, 0, [], 0)
    t('server set to 0: the client without it, eir_flags has it not',
      bool(rec.flags & F), False)
    sysctl('vfs.nfsd.exchid_extwho', F)

################################################################ views
def views(d, new, old, where):
    """A new and an old client side by side, through the acl and the dacl."""
    for mn, attr in MOUTHS:
        for sn, S in SHAPES:
            w = '%s, %s, OWNER_RIGHTS@ %s' % (where, mn, sn)
            p, fh, sid = newfile(d)
            close_file(xroot, fh, sid)
            # The new client: all of it, set as given.
            store(fh, S)
            g = get(new, fh, attr)
            t('%s, new client: read %s' % (w, show(g)),
              keys(g) if isinstance(g, list) else g, keys(S))
            for what, N in (('written back as read', S),
                            ('OWNER_RIGHTS@ moved', [A, B, C, E] if sn != 'last'
                             else [E, A, B, C]),
                            ('OWNER_RIGHTS@ taken out', [A, B, C]),
                            ('one ACE added in front', [X] + S),
                            ('a DENY of OWNER_RIGHTS@ put first',
                             [ace(b'OWNER_RIGHTS@', ACE4_WRITE_ACL, 0, DENY)] + S)):
                store(fh, S)
                st = put(new, fh, attr, N)
                v = truth(fh)
                t('%s, new client: %s, SETATTR' % (w, what), st, NFS4_OK)
                t('%s, new client: %s, the ACL afterwards %s' % (w, what, show(v)),
                  keys(v), keys(N))
            store(fh, S)
            st = put(new, fh, attr, [])
            v = truth(fh)
            t('%s, new client: an ACL of no ACEs, SETATTR' % w, st, NFS4_OK)
            t('%s, new client: an ACL of no ACEs, OWNER_RIGHTS@ afterwards' % w,
              [e.who for e in v].count(b'OWNER_RIGHTS@'), 0)
            if sn == 'first':
                store(fh, S)
                t('%s, new client: VERIFY of the whole ACL' % w,
                  verify(new, fh, attr, S), NFS4_OK)
                t('%s, new client: NVERIFY of the whole ACL' % w,
                  verify(new, fh, attr, S, True), NFS4ERR_SAME)
                t('%s, new client: VERIFY without OWNER_RIGHTS@' % w,
                  verify(new, fh, attr, [A, B, C]), NFS4ERR_NOT_SAME)

            # The old client: the rest, and what it does not see stays.
            vis = [e for e in S if not ext(e)]
            store(fh, S)
            g = get(old, fh, attr)
            t('%s, old client: read %s' % (w, show(g)),
              keys(g) if isinstance(g, list) else g, keys(vis))
            if not isinstance(g, list):
                continue
            for what, N in (('written back as read', g),
                            ('one ACE added in front', [X] + g),
                            ('one ACE added at the end', g + [X]),
                            ('the last ACE taken out', g[:-1]),
                            ('all but the first taken out', g[:1])):
                store(fh, S)
                st = put(old, fh, attr, N)
                v = truth(fh)
                k = keep(S, N)
                t('%s, old client: %s, SETATTR' % (w, what), st,
                  NFS4_OK if k is not None else NFS4ERR_ACCESS)
                t('%s, old client: %s, the ACL afterwards %s' % (w, what, show(v)),
                  keys(v), keys(k if k is not None else S))
            store(fh, S)
            st = put(old, fh, attr, [])
            v = truth(fh)
            t('%s, old client: an ACL of no ACEs, SETATTR' % w, st,
              NFS4_OK if keep(S, []) is not None else NFS4ERR_ACCESS)
            t('%s, old client: an ACL of no ACEs, OWNER_RIGHTS@ afterwards' % w,
              [e.who for e in v].count(b'OWNER_RIGHTS@'), 1)
            store(fh, [A, B, C])
            for who in EXT:
                if who != b'OWNER_RIGHTS@' and mn == 'dacl':
                    continue
                Q = ace(who, ACE4_READ_ACL)
                st = put(old, fh, attr, [Q, A, B, C])
                v = truth(fh)
                # A CREATOR_*@ that is not inherit-only on a file is
                # NFS4ERR_INVAL whoever writes it (d6.py).
                t('%s, old client: %s written through it' % (w, who.decode()), st,
                  NFS4ERR_BADOWNER if who == b'OWNER_RIGHTS@' else
                  [NFS4ERR_BADOWNER, NFS4ERR_INVAL])
                t('%s, old client: %s written, the ACL afterwards %s' %
                  (w, who.decode(), show(v)), keys(v), keys([A, B, C]))
            if sn == 'first':
                store(fh, S)
                t('%s, old client: VERIFY of what it shows' % w,
                  verify(old, fh, attr, vis), NFS4_OK)
                t('%s, old client: NVERIFY of what it shows' % w,
                  verify(old, fh, attr, vis, True), NFS4ERR_SAME)
                t('%s, old client: VERIFY of the whole ACL' % w,
                  verify(old, fh, attr, S), NFS4ERR_NOT_SAME)
            if sn == 'between' and attr == FATTR4_ACL:
                store(fh, S)
                getfacl(p)

def creators(d, new, old, where):
    """CREATOR_OWNER@ and CREATOR_GROUP@ go to the new client alone."""
    cd = d + [b'cr%s' % stamp]
    r = xroot.compound(use_obj(d) + [op.create(createtype4(NF4DIR), cd[-1],
        {FATTR4_MODE: 0o777}), op.getfh()])
    fh = r.resarray[-1].object if r.status == NFS4_OK else None
    CO = ace(b'CREATOR_OWNER@', RD, FD | IO)
    # The server gives CREATOR_GROUP@ ACE4_IDENTIFIER_GROUP, as GROUP@.
    CG = ace(b'CREATOR_GROUP@', RD, FD | IO | ACE4_IDENTIFIER_GROUP)
    full = ace(b'OWNER@', 0x1f01ff)
    S = [CO, CG, full]
    t('%s, new client: CREATOR_OWNER@ and CREATOR_GROUP@ set' % where,
      put(new, fh, FATTR4_ACL, S), NFS4_OK)
    t('%s, new client: they read back' % where,
      keys(get(new, fh, FATTR4_ACL)), keys(S))
    t('%s, old client: it sees OWNER@ alone' % where,
      keys(get(old, fh, FATTR4_ACL)), keys([full]))

def created(d, given, roots):
    """A CREATE or OPEN that gives an ACL, where OWNER_RIGHTS@ is inherited
    (area) and where it is not (plain); given is
    vfs.nfsd.create_acl_asgiven."""
    area, plain = d + [b'area'], d + [b'plain']
    N = [OWN, A]
    for kind_c, cl in roots:
        for who, s in cl:
            for where, dd, inh in (('OWNER_RIGHTS@ inherited', area, True),
                                   ('none inherited', plain, False)):
                for mn, attr in MOUTHS:
                    for kind in ('OPEN UNCHECKED4', 'OPEN EXCLUSIVE4_1',
                                 'CREATE of a directory'):
                        w = '%s client, %s, %s: %s with the %s' % (kind_c, where,
                                                                  who, kind, mn)
                        n[0] += 1
                        p = dd + [b'c%s-%d' % (stamp, n[0])]
                        at = {attr: val(attr, N)}
                        if kind.startswith('OPEN'):
                            r = create_file(s, p[-1], path=p, attrs=at,
                                mode=UNCHECKED4 if 'UNCH' in kind else EXCLUSIVE4_1,
                                verifier=b'12345678')
                        else:
                            r = s.compound(use_obj(dd) + [op.create(
                                createtype4(NF4DIR), p[-1], at)])
                        isdir = kind.startswith('CREATE')
                        if inh and not given and who == 'a member':
                            want = NFS4ERR_PERM
                        else:
                            want = NFS4_OK
                        t(w, r.status, want)
                        if r.status != NFS4_OK:
                            t('%s: nothing was made' % w, exists(p), NFS4ERR_NOENT)
                            continue
                        if kind.startswith('OPEN'):
                            close_file(s, r.resarray[-1].object,
                                       r.resarray[-2].stateid)
                        v = truth(fh_of(p))
                        # An old client's ACL leaves what was inherited in
                        # front; a new client's is the whole ACL.
                        kept = inh and kind_c == 'old'
                        e0 = ace(b'OWNER_RIGHTS@', ACE4_READ_ACL, FD if isdir else 0)
                        t('%s: the ACL %s' % (w, show(v)), keys(v, True),
                          keys(([e0] if kept else []) + N, True))
    # A new client may give OWNER_RIGHTS@ at creation; an old one may not.
    for kind_c, s, want in (('new', roots[0][1][-1][1], NFS4_OK),
                            ('old', roots[1][1][-1][1], NFS4ERR_BADOWNER)):
        n[0] += 1
        p = plain + [b'e%s-%d' % (stamp, n[0])]
        r = create_file(s, p[-1], path=p, attrs={FATTR4_ACL: [E, OWN, A]},
                        mode=UNCHECKED4)
        t('%s client, root: OPEN with OWNER_RIGHTS@ in the acl' % kind_c,
          r.status, want)
        if r.status == NFS4_OK:
            close_file(s, r.resarray[-1].object, r.resarray[-2].stateid)
            v = truth(fh_of(p))
            t('%s client, root: OPEN with OWNER_RIGHTS@, the ACL %s' % (kind_c,
              show(v)), keys(v, True), keys([E, OWN, A], True))
        else:
            t('%s client: nothing was made' % kind_c, exists(p), NFS4ERR_NOENT)

def exclusive(d, given, members):
    """The SETATTR after an EXCLUSIVE4 create, RFC 8881 s6.4.3, case 4, in
    a place that hands OWNER_RIGHTS@ down: the ACL only with
    vfs.nfsd.create_acl_asgiven, and then as the old client's acl, which
    keeps what was inherited, for a new client too."""
    area = d + [b'area']
    N = [OWN, A]
    for kind_c, s in members:
        for mn, attr in MOUTHS:
            w = '%s client, after EXCLUSIVE4, the owner: SETATTR of the %s' % (
                kind_c, mn)
            p, fh, sid = newfile(area, s, {}, EXCLUSIVE4)
            if fh is None:
                t('EXCLUSIVE4 by a member', sid, NFS4_OK)
                continue
            st = put(s, fh, attr, N)
            want = NFS4_OK if given and attr == FATTR4_ACL else NFS4ERR_PERM
            t(w, st, want)
            v = truth(fh)
            t('%s: OWNER_RIGHTS@ still in the ACL %s' % (w, show(v)),
              any(ext(e) for e in v), True)
            close_file(s, fh, sid)

def no_xdacl(d, s, kind_c):
    """The xdacl of the version before is a number the server does not
    know."""
    r = s.compound(use_obj(d) + [op.getattr(nfs4lib.list2bitmap(
        [FATTR4_SUPPORTED_ATTRS, FATTR4_SUPPATTR_EXCLCREAT]))])
    at = r.resarray[-1].obj_attributes
    sup = nfs4lib.bitmap2list(at[FATTR4_SUPPORTED_ATTRS])
    t('%s client: supported_attrs has no %d' % (kind_c, XDACL), XDACL in sup, False)
    t('%s client: suppattr_exclcreat has no %d' % (kind_c, XDACL),
      XDACL in nfs4lib.bitmap2list(at[FATTR4_SUPPATTR_EXCLCREAT]), False)
    nfs4lib.bitnum2packer[XDACL] = 'pack_fattr4_dacl'
    nfs4lib.bitnum2unpacker[XDACL] = 'unpack_fattr4_dacl'
    fh = fh_of(d, s)
    r = s.compound([op.putfh(fh), op.getattr(nfs4lib.list2bitmap(
        [FATTR4_TYPE, XDACL]))])
    t('%s client: GETATTR of %d gives nothing for it' % (kind_c, XDACL),
      r.status == NFS4_OK and XDACL not in r.resarray[-1].obj_attributes, True)
    st = s.compound([op.putfh(fh), op.setattr(ZERO,
        {XDACL: nfsacl41(0, [OWN])})]).status
    t('%s client: SETATTR of %d' % (kind_c, XDACL), st, NFS4ERR_ATTRNOTSUPP)

rc, out = srv('uname -v | cut -c1-60; sysctl vfs.nfsd.exchid_extwho '
              'vfs.acl_nfs4_extwho vfs.nfsd.create_acl_asgiven')
print(out)
exchange()
xm1 = session(b'xm1', 2001, 2000, [3000, 3001], F)
xm2 = session(b'xm2', 2002, 2000, [3000], F)
oroot = session(b'oroot', 0, 0, [])
om1 = session(b'om1', 2001, 2000, [3000, 3001])
om2 = session(b'om2', 2002, 2000, [3000])
t('the new clients have the flag in eir_flags',
  [bool(s.eir_flags & F) for s in (xroot, xm1, xm2)], [[True] * 3])
t('the old clients do not',
  [bool(s.eir_flags & F) for s in (oroot, om1, om2)], [[False] * 3])

d = base + [b'ex%s' % stamp]
mkdirs(d)
no_xdacl(d, xroot, 'new')
no_xdacl(d, oroot, 'old')
views(d + [b'plain'], xroot, oroot, 'flag')
creators(d, xroot, oroot, 'flag')
for given in (0, 1):
    print('### vfs.nfsd.create_acl_asgiven=%d' % given)
    sysctl('vfs.nfsd.create_acl_asgiven', given)
    created(d, given, [('new', [('a member', xm1), ('a member with WRITE_ACL', xm2),
                                ('root', xroot)]),
                       ('old', [('a member', om1), ('a member with WRITE_ACL', om2),
                                ('root', oroot)])])
    exclusive(d, given, [('new', xm1), ('old', om1)])
sysctl('vfs.nfsd.create_acl_asgiven', 0)

# The server keeps what the client ID said: with the sysctl set back, the
# clients made before stay as they were, and a new EXCHANGE_ID with the
# flag is refused.
print('##### vfs.nfsd.exchid_extwho=0 after the clients were made')
sysctl('vfs.nfsd.exchid_extwho', 0)
views(d + [b'plain'], xroot, oroot, 'sysctl 0 later')
sysctl('vfs.nfsd.exchid_extwho', F)

# exports(5): -extwho=old shows the new client the acl as the old one;
# -extwho=new shows the old client all of it.  The truth is read through
# the dacl of the new client made before, under the same override, so it
# is read after the export is put back.
print('##### exports -extwho=old and -extwho=new')
for opt, new_sees in (('-extwho=old', False), ('-extwho=new', True)):
    p, fh, sid = newfile(d + [b'plain'])
    close_file(xroot, fh, sid)
    S = [A, E, B, C]
    store(fh, S)
    exports(opt)
    for kind_c, s in (('new', xroot), ('old', oroot)):
        sees = new_sees
        for mn, attr in MOUTHS:
            g = get(s, fh, attr)
            t('%s, %s client: %s read %s' % (opt, kind_c, mn, show(g)),
              keys(g) if isinstance(g, list) else g,
              keys(S if sees else [e for e in S if not ext(e)]))
        st = put(s, fh, FATTR4_ACL, [E, A, B, C])
        t('%s, %s client: OWNER_RIGHTS@ written through the acl' % (opt, kind_c),
          st, NFS4_OK if sees else NFS4ERR_BADOWNER)
        exports('')
        v = truth(fh)
        t('%s, %s client: the ACL afterwards %s' % (opt, kind_c, show(v)), keys(v),
          keys([E, A, B, C] if sees else S))
        store(fh, S)
        exports(opt)
    exports('')

print('--- the area, by getfacl on the server')
getfacl(d + [b'area'])
sysctl('vfs.nfsd.exchid_extwho', 0)
print('checks: %d' % count)
print('unexpected: %d' % fails)
