/*
 * acltype get TYPE PATH, acltype set TYPE PATH TEXT: read or set an NFSv4
 * ACL through the type given by number, 4 (ACL_TYPE_NFS4) or 5
 * (ACL_TYPE_NFS4X), with the acl(3) of the tree.  Prints the ACL, or the
 * errno of the call.
 */
#include <sys/types.h>
#include <sys/acl.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int
main(int argc, char *argv[])
{
	acl_t acl;
	char *t;
	int type;

	if (argc < 4 || (strcmp(argv[1], "set") == 0 && argc < 5)) {
		fprintf(stderr, "usage: acltype get|set TYPE PATH [TEXT]\n");
		return (2);
	}
	type = atoi(argv[2]);
	if (strcmp(argv[1], "set") == 0) {
		acl = acl_from_text(argv[4]);
		if (acl == NULL) {
			printf("acl_from_text: %s\n", strerror(errno));
			return (1);
		}
		if (acl_set_file(argv[3], type, acl) != 0) {
			printf("acl_set_file type %d: %s\n", type,
			    strerror(errno));
			return (1);
		}
		printf("acl_set_file type %d: ok\n", type);
		return (0);
	}
	acl = acl_get_file(argv[3], type);
	if (acl == NULL) {
		printf("acl_get_file type %d: %s\n", type, strerror(errno));
		return (1);
	}
	t = acl_to_text_np(acl, NULL, 0);
	printf("%s", t != NULL ? t : "(acl_to_text_np failed)\n");
	return (0);
}
