#!/usr/bin/env python3
"""Where an ACE that the acl and the dacl do not show ends up when a client
of those writes an ACL back, and what that does to who may write: measured
against a model of the evaluation, ACE by ACE.  Adapted from
netbsd-zfs/2026-12-11-xdacl-order/real/xorder.py (the same 104 cases) to
the EXCHANGE_ID flag: the whole ACL is read and set through the dacl of a
client that sets EXCHGID4_FLAG_SUPP_EXT_WHO, and the old client is one
that does not.

From pynfs's nfs4.1 directory, with the server answering on 127.0.0.1:2049,
the xdacl served and the acl and the dacl leaving the extended ACEs out:
    exorder.py BASE RULE
BASE is a directory on a ZFS dataset with aclinherit=passthrough and
aclmode=passthrough, as a path from the server's root, that root may write;
RULE is what the server is to do with the entries the old client was not
shown: keep (after as many of the others as before them, the version
before), strict (decided 2026-12-11: in front or at the end as they were,
NFS4ERR_ACCESS and nothing changed for one between the others), or ends
(the same, but an ACL given back as the client was shown it is let through
and changes nothing).

For each case: root sets S through the xdacl on a directory (or a file),
a file is made in the directory by the creator and ACCESS asked by each of
four users; root then writes N through the dacl (or the acl), reads the
result back through the xdacl, and the same is done again.  The model says
what the result and the answers of ACCESS should be; each line compares.
Users: 2000 owns the directory, 2001 makes the file, 2002 is in the group
3000 as well, 2003 is not.
"""
import itertools, os, random, subprocess, sys
import nfs_ops, nfs4client, nfs4lib
from xdrdef.nfs4_const import *
from xdrdef.nfs4_type import *
from rpc.security import AuthSys
from server41tests.environment import create_file, close_file, use_obj
op = nfs_ops.NFS4ops()

base = sys.argv[1].strip('/').encode().split(b'/')
RULE = sys.argv[2]
assert RULE in ('keep', 'strict', 'ends')
XDACL = 'whole'
EXTWHO = 0x800
stamp = b'%d' % os.getpid()
ZERO = stateid4(0, b'\0' * 12)

def session(tag, uid, gid, gids):
    c = nfs4client.NFS4Client(b'127.0.0.1', 2049, 1)
    c.set_cred(AuthSys().init_cred(uid=uid, gid=gid, name=b'x', gids=gids))
    return c.new_client_session(b'xorder-' + tag + stamp)
G = 3000
USERS = {'p': (2000, [G]), 'c': (2001, [G]), 'm': (2002, [G]), 'o': (2003, [2003])}
root = session(b'root', 0, 0, [])
subprocess.run(['ssh', 'freebsd', 'sysctl vfs.nfsd.exchid_extwho=%d' % EXTWHO],
               capture_output=True)
_c = nfs4client.NFS4Client(b'127.0.0.1', 2049, 1)
_c.set_cred(AuthSys().init_cred(uid=0, gid=0, name=b'x', gids=[]))
xroot = _c.new_client_session(b'xorder-x' + stamp, flags=EXTWHO)
subprocess.run(['ssh', 'freebsd', 'sysctl vfs.nfsd.exchid_extwho=0'],
               capture_output=True)
S = {k: session(k.encode(), u, g[0], g) for k, (u, g) in USERS.items()}

# The model's ACE: (who, type, mask, inh).  mask 'w' is WRITE_DATA and
# APPEND_DATA, '-' READ_DATA.  inh N none, F file_inherit, I file_inherit
# and inherit_only.
W = ACE4_WRITE_DATA | ACE4_APPEND_DATA
# What G0 gives everyone on the directory, for the creator to make a file:
# all but WRITE_ACL and WRITE_OWNER, as the group's ACE of xdacl.py's area.
GM = 0x1f01ff & ~(ACE4_WRITE_ACL | ACE4_WRITE_OWNER)
EXT = ('CREATOR_OWNER@', 'CREATOR_GROUP@', 'OWNER_RIGHTS@')
def to_ace(a):
    who, t, m, i = a
    flag = {'N': 0, 'F': ACE4_FILE_INHERIT_ACE,
            'I': ACE4_FILE_INHERIT_ACE | ACE4_INHERIT_ONLY_ACE}[i]
    if who == '3000':
        flag |= ACE4_IDENTIFIER_GROUP
    mask = {'w': W, '-': ACE4_READ_DATA, 'g': GM}[m]
    typ = ACE4_ACCESS_ALLOWED_ACE_TYPE if t == 'A' else ACE4_ACCESS_DENIED_ACE_TYPE
    return nfsace4(typ, flag, mask, who.encode())
def from_ace(e):
    i = 'N'
    if e.flag & ACE4_FILE_INHERIT_ACE:
        i = 'I' if e.flag & ACE4_INHERIT_ONLY_ACE else 'F'
    m = e.access_mask & GM
    m = {W: 'w', ACE4_READ_DATA: '-', GM: 'g'}.get(m, hex(m))
    t = 'A' if e.type == ACE4_ACCESS_ALLOWED_ACE_TYPE else 'D'
    return (e.who.decode(), t, m, i)
def fmt(l):
    return '[' + ', '.join('%s:%s:%s%s' % (t, w, m, '' if i == 'N' else '(%s)' % i.lower())
                           for w, t, m, i in l) + ']'
def is_ext(a):
    return a[0] in EXT

def mids(S0):
    """Whether an entry the old client is not shown stands between two it
    is shown."""
    nk = [k for k, a in enumerate(S0) if not is_ext(a)]
    return any(is_ext(a) and nk and nk[0] < k < nk[-1] for k, a in enumerate(S0))
def ends(S0, N):
    nk = [k for k, a in enumerate(S0) if not is_ext(a)]
    if not nk:
        return [a for a in S0] + list(N)
    return S0[:nk[0]] + list(N) + S0[nk[-1] + 1:]
def keep(S0, N):
    new, j = [], 0
    for a in S0:
        if is_ext(a):
            new.append(a)
        elif j < len(N):
            new.append(N[j]); j += 1
    return new + N[j:]

# Evaluation of w, first match, as zfs_zaccess_aces_check().  'U': nothing
# decides, which no ACE grants and so is refused.
def member(pr, grp):
    return grp in USERS[pr][1]
def evaluate(acl, owner, isdir):
    out = {}
    for pr in USERS:
        r = 'U'
        for who, t, m, i in acl:
            # A mask the model does not name (the ACL a mode makes, after
            # an ACL of no ACEs) decides as far as it has WRITE_DATA.
            if m.startswith('0x'):
                if not int(m, 16) & ACE4_WRITE_DATA:
                    continue
            elif m not in ('w', 'g'):
                continue
            if isdir and i == 'I':
                continue
            if who in ('CREATOR_OWNER@', 'CREATOR_GROUP@'):
                continue
            hit = {'OWNER@': pr == owner, 'OWNER_RIGHTS@': pr == owner,
                   'GROUP@': member(pr, G), 'EVERYONE@': True,
                   '2002': pr == 'm', '2001': pr == 'c',
                   '3000': member(pr, G)}[who]
            if hit:
                r = t
                break
        out[pr] = r
    return out
def inherit(acl):
    ch = []
    for who, t, m, i in acl:
        if i == 'N':
            continue
        who = {'CREATOR_OWNER@': '2001', 'CREATOR_GROUP@': '3000'}.get(who, who)
        ch.append((who, t, m, 'N'))
    return ch

# What the server says.
def fh_of(path):
    r = root.compound(use_obj(path) + [op.getfh()])
    return r.resarray[-1].object if r.status == NFS4_OK else None
def getacl(fh, attr):
    s = root
    if attr == XDACL:
        s, attr = xroot, FATTR4_DACL
    r = s.compound([op.putfh(fh), op.getattr(nfs4lib.list2bitmap([attr]))])
    if r.status != NFS4_OK:
        return r.status
    v = r.resarray[-1].obj_attributes.get(attr)
    if v is None:
        return None
    return [from_ace(e) for e in (v if attr == FATTR4_ACL else v.na41_aces)]
def setacl(fh, attr, l):
    s = root
    if attr == XDACL:
        s, attr = xroot, FATTR4_DACL
    aces = [to_ace(a) for a in l]
    v = aces if attr == FATTR4_ACL else nfsacl41(0, aces)
    return s.compound([op.putfh(fh), op.setattr(ZERO, {attr: v})]).status
def chown(fh, owner, group):
    return root.compound([op.putfh(fh), op.setattr(ZERO,
        {FATTR4_OWNER: owner, FATTR4_OWNER_GROUP: group})]).status
def access(fh):
    out = {}
    for pr, s in S.items():
        r = s.compound([op.putfh(fh), op.access(ACCESS4_MODIFY)])
        if r.status != NFS4_OK:
            out[pr] = 'E%d' % r.status
        else:
            out[pr] = 'A' if r.resarray[-1].access & ACCESS4_MODIFY else 'D'
    return out
n = [0]
def mkdir(d, name):
    r = root.compound(use_obj(d) + [op.create(createtype4(NF4DIR), name, {FATTR4_MODE: 0o777})])
    return d + [name] if r.status == NFS4_OK else r.status
def mkfile(s, d, tag):
    n[0] += 1
    p = d + [b'%s-%d' % (tag, n[0])]
    r = create_file(s, p[-1], path=p, attrs={}, mode=GUARDED4)
    if r.status != NFS4_OK:
        return r.status
    fh, sid = r.resarray[-1].object, r.resarray[-2].stateid
    close_file(s, fh, sid)
    return fh

counts = {}
def count(k, ok):
    a = counts.setdefault(k, [0, 0])
    a[0] += 1
    a[1] += not ok
def said(what, got, want):
    ok = got == want
    print('  %s %s: got %s, want %s' % ('ok    ' if ok else 'FAILED', what, got, want))
    sys.stdout.flush()
    return ok
def answers(got, want):
    """'U' is wanted as a refusal; told apart in the line."""
    w2 = {k: ('D' if v == 'U' else v) for k, v in want.items()}
    return got == w2

G0 = ('EVERYONE@', 'A', 'g', 'N')
def pos_of(Sx):
    nk = [k for k, a in enumerate(Sx) if not is_ext(a)]
    ek = [k for k, a in enumerate(Sx) if is_ext(a)]
    if mids(Sx):
        return 'mid'
    return 'head' if not nk or all(k < nk[0] for k in ek) else 'tail'
def answers_of(acl):
    w = outcome(acl, G0 in acl or any(a[3] == 'I' for a in acl))
    return {k: ('D' if v == 'U' else v) for k, v in w.items()}
def run_case(top, label, kind, Sx, N, mouth, changed, ideals=None):
    """Sx: the ACL set through the xdacl; N: what the old client writes,
    None for 'nothing', the list otherwise ([] for clear)."""
    print('### %s %s (model: %s)' % (label, kind, changed))
    print('  S %s' % fmt(Sx))
    obj_dir = G0 in Sx
    if obj_dir:
        n[0] += 1
        d = mkdir(top, b'c-%d' % n[0])
        fh = fh_of(d) if isinstance(d, list) else None
        if fh is None:
            said('mkdir', d, NFS4_OK)
            count(('set', kind), False)
            return
        chown(fh, b'2000', b'3000')
    else:
        d = top
        fh = mkfile(S['p'], top, b'or')
        if not isinstance(fh, bytes):
            said('the owner makes the file', fh, NFS4_OK)
            count(('set', kind), False)
            return
        chown(fh, b'2000', b'3000')
    st = setacl(fh, XDACL, Sx)
    ok = said('S through the xdacl', st, NFS4_OK)
    got_S = getacl(fh, XDACL)
    ok &= said('read back', fmt(got_S) if isinstance(got_S, list) else got_S, fmt(Sx))
    count(('set', kind), ok)
    if not ok:
        return
    def measure(acl, when):
        if obj_dir:
            child = mkfile(S['c'], d, b'f')
            if not isinstance(child, bytes):
                said('%s: the creator makes a file' % when, child, NFS4_OK)
                return None
            want = evaluate(inherit(acl), 'c', False)
            got = access(child)
            r = root.compound([op.putfh(child), op.getattr(nfs4lib.list2bitmap(
                [FATTR4_OWNER, FATTR4_OWNER_GROUP]))])
            if r.status == NFS4_OK:
                a = r.resarray[-1].obj_attributes
                print('  the file: owner %s, group %s' % (a.get(FATTR4_OWNER),
                      a.get(FATTR4_OWNER_GROUP)))
        else:
            want = evaluate(acl, 'p', False)
            got = access(fh)
        good = answers(got, want)
        print('  %s %s: ACCESS %s, model %s' % ('ok    ' if good else 'FAILED', when,
              ' '.join('%s=%s' % kv for kv in sorted(got.items())),
              ' '.join('%s=%s' % kv for kv in sorted(want.items()))))
        return good, got, want
    r0 = measure(Sx, 'before')
    if r0 is None:
        count(('before', kind), False); return
    count(('before', kind), r0[0])
    st = setacl(fh, mouth, N)
    if RULE == 'ends' and mids(Sx) and list(N) == [a for a in Sx if not is_ext(a)]:
        # What the client was shown, given back unchanged: let through,
        # and the ACL is as it was (decided 2026-12-11, with NetBSD's).
        ok = said('N through the %s %s, an entry between, unchanged: let through' % (
            {FATTR4_DACL: 'dacl', FATTR4_ACL: 'acl'}[mouth], fmt(N)), st, NFS4_OK)
        whole = getacl(fh, XDACL)
        ok &= said('the whole ACL is as it was', fmt(whole) if isinstance(whole, list)
                   else whole, fmt(Sx))
        count(('write', kind), ok)
        r1 = measure(Sx, 'after')
        if r1 is None:
            count(('after', kind), False); return
        count(('after', kind), r1[0])
        count(('let-through-unchanged', pos_of(Sx)), ok and r0[1] == r1[1])
        return
    if RULE in ('ends', 'strict') and mids(Sx):
        # Refused, and nothing changed.
        ok = said('N through the %s %s, an entry between: refused' % (
            {FATTR4_DACL: 'dacl', FATTR4_ACL: 'acl'}[mouth], fmt(N)), st, NFS4ERR_ACCESS)
        whole = getacl(fh, XDACL)
        ok &= said('the whole ACL is as it was', fmt(whole) if isinstance(whole, list)
                   else whole, fmt(Sx))
        count(('write', kind), ok)
        r1 = measure(Sx, 'after')
        if r1 is None:
            count(('after', kind), False); return
        count(('after', kind), r1[0])
        moved = r0[1] != r1[1]
        print('  the answers %s' % ('changed' if moved else 'stayed'))
        count(('refused', pos_of(Sx)), ok and not moved)
        return
    ok = said('N through the %s %s' % ({FATTR4_DACL: 'dacl', FATTR4_ACL: 'acl'}[mouth], fmt(N)), st, NFS4_OK)
    # What the old client is shown now: the N the server took.  For an
    # empty one, the ACL the mode makes.
    shown = getacl(fh, FATTR4_DACL)
    whole = getacl(fh, XDACL)
    if mouth == FATTR4_ACL:
        # The acl sets ACL4_PROTECTED and nothing else differs here.
        pass
    if not ok or not isinstance(shown, list) or not isinstance(whole, list):
        count(('write', kind), False); return
    if N:
        ok &= said('the old port shows N', fmt(shown), fmt(N))
    want_whole = (keep if RULE == 'keep' else ends)(Sx, shown)
    ok &= said('the whole ACL is keep(S, N)', fmt(whole), fmt(want_whole))
    print('  whole %s' % fmt(whole))
    count(('write', kind), ok)
    r1 = measure(want_whole, 'after')
    if r1 is None:
        count(('after', kind), False); return
    count(('after', kind), r1[0])
    moved = r0[1] != r1[1]
    print('  the answers %s' % ('changed' if moved else 'stayed'))
    count(('answers-changed' if moved else 'answers-stayed', kind), True)
    # Against where the old client meant the entry to be (both ways of
    # following it by its neighbours), what the server did moved it.
    if ideals is not None and N:
        off = all(r1[1] != answers_of(i) for i in ideals)
        count(('by-position-' + ('moved' if off else 'kept'), pos_of(Sx)), True)

# The cases.  Model of enum.py: the result differs from both ways of
# following the ACE by its content (changed) or not.
def ideal(S0, N_ids, extra, succ):
    res = [('n', x) for x in N_ids]
    exts = [k for k, a in enumerate(S0) if is_ext(a)]
    for e in (reversed(exts) if succ else exts):
        rng = range(e + 1, len(S0)) if succ else range(e - 1, -1, -1)
        anchor = next((q for q in rng if not is_ext(S0[q]) and q in N_ids), None)
        if anchor is None:
            pos = len(res) if succ else 0
        else:
            pos = [k for k, r in enumerate(res) if r == ('n', anchor)][0] + (0 if succ else 1)
        if succ:
            while pos > 0 and res[pos - 1][0] == 'e':
                pos -= 1
        else:
            while pos < len(res) and res[pos][0] == 'e':
                pos += 1
        res.insert(pos, ('e', e))
    return [S0[x] if k == 'e' or x >= 0 else extra[x] for k, x in res]
def outcome(acl, obj_dir):
    return evaluate(inherit(acl), 'c', False) if obj_dir else evaluate(acl, 'p', False)

def ideals_for(S0, N, obj_dir):
    """The two places by the neighbours, for an N made of S0's own entries
    and new ones."""
    ids, extra = [], {}
    for a in N:
        if a in S0 and not is_ext(a):
            ids.append(S0.index(a))
        else:
            extra[-1 - len(extra)] = a
            ids.append(-len(extra))
    return [ideal(S0, ids, extra, False), ideal(S0, ids, extra, True)]
def edits(S0, obj_dir, alphabet):
    V = [k for k, a in enumerate(S0) if not is_ext(a)]
    for x in alphabet:
        yield 'prepend', [-1] + V, {-1: x}
        yield 'append', V + [-1], {-1: x}
    for j in range(len(V)):
        if obj_dir and S0[V[j]] == G0:
            continue
        yield 'delete', V[:j] + V[j + 1:], {}
    for p in itertools.permutations(V):
        if list(p) != V:
            yield 'permute', list(p), {}
    yield 'same', list(V), {}

def can_create(acl):
    return evaluate(acl, 'p', True)['c'] == 'A'

def pick(obj_dir, ext_aces, normals, per=2, seed=1):
    rnd = random.Random(seed)
    pool = {}
    for e in ext_aces:
        for vs in itertools.product(normals, repeat=2):
            pre = [G0] if obj_dir else []
            V = pre + list(vs)
            for k in range(len(V) + 1):
                S0 = V[:k] + [e] + V[k:]
                for kind, N_ids, extra in edits(S0, obj_dir, normals):
                    N = [S0[x] if x >= 0 else extra[x] for x in N_ids]
                    got = keep(S0, N)
                    if obj_dir and not (can_create(S0) and can_create(got)):
                        continue
                    og = outcome(got, obj_dir)
                    ch = og != outcome(ideal(S0, N_ids, extra, False), obj_dir) and \
                         og != outcome(ideal(S0, N_ids, extra, True), obj_dir)
                    pos = 'head' if k == 0 else 'tail' if k == len(V) else 'mid'
                    pool.setdefault((e[0] + ':' + e[1], kind, ch), []).append((S0, N, pos))
    out = []
    for key in sorted(pool):
        l = pool[key]
        rnd.shuffle(l)
        # One of each place where there is one, up to per.
        seen, chosen = set(), []
        for c in l:
            if c[2] not in seen:
                seen.add(c[2]); chosen.append(c)
        out += [(key, c) for c in chosen[:per]]
    return out

DIRN = [(w, t, 'w', i) for w in ('OWNER@', 'GROUP@', 'EVERYONE@', '2002')
        for t in 'AD' for i in 'FI'] + [('EVERYONE@', 'A', '-', 'N')]
FILEN = [(w, t, 'w', 'N') for w in ('OWNER@', 'GROUP@', 'EVERYONE@', '2002')
         for t in 'AD'] + [('EVERYONE@', 'A', '-', 'N')]
CREATORS = [(w, t, 'w', 'I') for w in ('CREATOR_OWNER@', 'CREATOR_GROUP@') for t in 'AD']
ORS = [('OWNER_RIGHTS@', t, 'w', 'N') for t in 'AD']

top = mkdir(base, b'xorder-' + stamp)
if not isinstance(top, list):
    print('FAILED mkdir: %s' % top); sys.exit(0)
setacl(fh_of(top), XDACL, [('EVERYONE@', 'A', 'g', 'F'), ('EVERYONE@', 'A', 'g', 'N')])

# The two examples of the report, with G0 in front for the creator to
# be able to make the file: it is no ACE of the file's.
EX = [
    ('example 1', 'prepend',
     [G0, ('EVERYONE@', 'D', 'w', 'F'), ('CREATOR_OWNER@', 'A', 'w', 'I'), ('EVERYONE@', 'A', 'w', 'F')],
     [('2003', 'A', '-', 'N'), G0, ('EVERYONE@', 'D', 'w', 'F'), ('EVERYONE@', 'A', 'w', 'F')]),
    ('example 2', 'delete',
     [G0, ('OWNER@', 'A', 'w', 'N'), ('CREATOR_OWNER@', 'A', 'w', 'I'), ('EVERYONE@', 'D', 'w', 'F')],
     [G0, ('EVERYONE@', 'D', 'w', 'F')]),
]
for label, kind, Sx, N in EX:
    for mouth in (FATTR4_DACL, FATTR4_ACL):
        run_case(top, label, kind, Sx, N, mouth, 'changed')

for obj_dir, exts, normals in ((True, CREATORS, DIRN), (False, ORS, FILEN)):
    for (key, (S0, N, pos)) in pick(obj_dir, exts, normals):
        e, kind, ch = key
        run_case(top, '%s %s' % (e, pos), kind, S0, N, FATTR4_DACL,
                 'changed' if ch else 'unchanged', ideals_for(S0, N, obj_dir))
    # Clear: the server puts the ACL of the mode in; the model takes what
    # the old port shows afterwards as N.
    for e in exts:
        for k in (0, 1, 2):
            V = ([G0] if obj_dir else []) + [normals[0], normals[3]]
            S0 = V[:k] + [e] + V[k:]
            run_case(top, '%s k=%d' % (e[0] + ':' + e[1], k), 'clear', S0, [], FATTR4_DACL,
                     'mode ACL')

print()
print('what kind cases mismatched')
for k in sorted(counts):
    print('%-16s %-8s %4d %4d' % (k[0], k[1], counts[k][0], counts[k][1]))
bad = sum(v[1] for k, v in counts.items()
          if not k[0].startswith(('answers', 'by-position')))
print('mismatched: %d' % bad)
