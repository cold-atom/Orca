#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* Linux-only fault injection, loaded only into disposable helper processes. */
int linkat(int from_fd, const char *from, int to_fd, const char *to, int flags)
{
    if (getenv("ORCA_TEST_STAGING_UNLINK_FAIL") || getenv("ORCA_TEST_GROW_CAPTURE")) {
        int (*link_entry)(int, const char *, int, const char *, int) = dlsym(RTLD_NEXT, "linkat");
        return link_entry(from_fd, from, to_fd, to, flags);
    }
    errno = EOPNOTSUPP;
    return -1;
}

int unlinkat(int fd, const char *name, int flags)
{
    if (getenv("ORCA_TEST_STAGING_UNLINK_FAIL") && !strncmp(name, ".orca_tmp_", 10) && !flags) {
        errno = EACCES;
        return -1;
    }
    int (*unlink_entry)(int, const char *, int) = dlsym(RTLD_NEXT, "unlinkat");
    return unlink_entry(fd, name, flags);
}

int renameat2(int from_fd, const char *from, int to_fd, const char *to, unsigned int flags)
{
    if (getenv("ORCA_TEST_NO_EXCLUSIVE_RENAME")) {
        errno = EOPNOTSUPP;
        return -1;
    }
    int (*rename_entry)(int, const char *, int, const char *, unsigned int) =
        dlsym(RTLD_NEXT, "renameat2");
    const int result = rename_entry(from_fd, from, to_fd, to, flags);
    if (!result && getenv("ORCA_TEST_GROW_CAPTURE") && !strncmp(to, ".orca_backup_", 13)) {
        const int file = openat(to_fd, to, O_WRONLY | O_NOFOLLOW | O_CLOEXEC);
        if (file >= 0) {
            ftruncate(file, 2097153);
            close(file);
        }
    }
    return result;
}
