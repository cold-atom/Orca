#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <stdlib.h>

/* Linux-only fault injection, loaded only into disposable helper processes. */
int linkat(int from_fd, const char *from, int to_fd, const char *to, int flags)
{
    errno = EOPNOTSUPP;
    return -1;
}

int renameat2(int from_fd, const char *from, int to_fd, const char *to, unsigned int flags)
{
    if (getenv("ORCA_TEST_NO_EXCLUSIVE_RENAME")) {
        errno = EOPNOTSUPP;
        return -1;
    }
    int (*rename_entry)(int, const char *, int, const char *, unsigned int) =
        dlsym(RTLD_NEXT, "renameat2");
    return rename_entry(from_fd, from, to_fd, to, flags);
}
