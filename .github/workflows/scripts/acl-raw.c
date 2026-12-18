/*
 * Read or write a file's NFSv4 ACL through the syscalls, without
 * libc's checks of ae_perm, so that bits libc does not know (the AFS
 * rights of sys/acl.h ACL_AFS_*, from the acl-afs-bits change) pass.
 *   acl-raw get PATH
 *   acl-raw set PATH TAG:ID:PERMHEX:FLAGSHEX:allow|deny ...
 * TAG is owner@ group@ everyone@ user group.
 */
#define _ACL_PRIVATE
#include <sys/types.h>
#include <sys/acl.h>
#include <err.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const char *
tagname(acl_tag_t t)
{
	switch (t) {
	case ACL_USER_OBJ: return ("owner@");
	case ACL_GROUP_OBJ: return ("group@");
	case ACL_EVERYONE: return ("everyone@");
	case ACL_USER: return ("user");
	case ACL_GROUP: return ("group");
	}
	return ("?");
}

int
main(int argc, char **argv)
{
	static struct acl a;
	int i;

	if (argc < 3)
		errx(2, "usage");
	if (strcmp(argv[1], "get") == 0) {
		a.acl_maxcnt = ACL_MAX_ENTRIES;
		if (__acl_get_file(argv[2], ACL_TYPE_NFS4, &a) != 0)
			err(1, "get %s", argv[2]);
		for (i = 0; i < (int)a.acl_cnt; i++) {
			struct acl_entry *e = &a.acl_entry[i];
			printf("%s:%d:0x%08x:0x%04x:%s\n", tagname(e->ae_tag),
			    (int)e->ae_id, (unsigned)e->ae_perm,
			    (unsigned)e->ae_flags,
			    e->ae_entry_type == ACL_ENTRY_TYPE_ALLOW ? "allow" :
			    e->ae_entry_type == ACL_ENTRY_TYPE_DENY ? "deny" : "?");
		}
		return (0);
	}
	a.acl_maxcnt = ACL_MAX_ENTRIES;
	for (i = 3; i < argc; i++) {
		struct acl_entry *e = &a.acl_entry[a.acl_cnt++];
		char *s = strdup(argv[i]), *t = strsep(&s, ":");
		char *id = strsep(&s, ":"), *perm = strsep(&s, ":");
		char *fl = strsep(&s, ":"), *ty = strsep(&s, ":");

		if (ty == NULL)
			errx(2, "bad entry %s", argv[i]);
		e->ae_tag = strcmp(t, "owner@") == 0 ? ACL_USER_OBJ :
		    strcmp(t, "group@") == 0 ? ACL_GROUP_OBJ :
		    strcmp(t, "everyone@") == 0 ? ACL_EVERYONE :
		    strcmp(t, "user") == 0 ? ACL_USER : ACL_GROUP;
		e->ae_id = (e->ae_tag == ACL_USER || e->ae_tag == ACL_GROUP) ?
		    (uid_t)atoi(id) : ACL_UNDEFINED_ID;
		e->ae_perm = strtoul(perm, NULL, 16);
		e->ae_flags = strtoul(fl, NULL, 16);
		e->ae_entry_type = strcmp(ty, "allow") == 0 ?
		    ACL_ENTRY_TYPE_ALLOW : ACL_ENTRY_TYPE_DENY;
	}
	if (__acl_set_file(argv[2], ACL_TYPE_NFS4, &a) != 0)
		err(1, "set %s", argv[2]);
	return (0);
}
