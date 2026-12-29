/* Fixed Linux x86-64 guest for isolated_runner_test.py. No host runtime files. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/capability.h>
#include <netinet/in.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/syscall.h>
#include <sys/un.h>
#include <unistd.h>

extern char **environ;

static const char summary_path[] = "/work/summary.json";
static char block[4096];

static int write_artifact(const char *bytes, size_t size)
{
    int fd = open(summary_path, O_WRONLY | O_CREAT | O_EXCL, 0600);
    if (fd < 0)
        return 1;
    ssize_t written = write(fd, bytes, size);
    return close(fd) != 0 || written != (ssize_t)size;
}

static uint32_t little_endian(const unsigned char *bytes, size_t width)
{
    uint32_t number = 0;
    for (size_t i = 0; i < width; ++i)
        number |= (uint32_t)bytes[i] << (8 * i);
    return number;
}

static int summarize(void)
{
    unsigned char data[25];
    int fd = open("/inputs/0", O_RDONLY);
    if (fd < 0)
        return 1;
    ssize_t size = read(fd, data, sizeof(data));
    if (close(fd) != 0)
        return 1;
    if (size != 24 || memcmp(data, "ORCA", 4) != 0 || little_endian(data + 4, 2) != 3) {
        static const char reason[] = "Malformed recording.\n";
        return write(STDERR_FILENO, reason, sizeof(reason) - 1) < 0 ? 1 : 2;
    }
    uint32_t frame = 0;
    uint32_t max_value = 0;
    for (size_t i = 6; i < 24; i += 6) {
        uint32_t value = little_endian(data + i + 4, 2);
        if (i == 6 || value > max_value) {
            frame = little_endian(data + i, 4);
            max_value = value;
        }
    }
    char json[96];
    int length = snprintf(json, sizeof(json), "{\"count\":3,\"frame\":%u,\"max_value\":%u}",
                          frame, max_value);
    return length <= 0 || (size_t)length >= sizeof(json) || write_artifact(json, (size_t)length);
}

static int denied_open(const char *path, int flags, int expected)
{
    int fd = open(path, flags, 0600);
    if (fd < 0)
        return errno == expected;
    close(fd);
    return 0;
}

static int denied_call(long result)
{
    return result == -1 && errno == EPERM;
}

static int read_only_mount(const char *mount, const char *target, int create)
{
    struct statvfs info;
    if (statvfs(mount, &info) != 0 || (info.f_flag & ST_RDONLY) == 0)
        return 0;
    int fd = open(target, O_WRONLY | create, 0600);
    if (fd < 0)
        return errno == EROFS || errno == EACCES;
    close(fd);
    return 0;
}

static int check_boundary(const char *sentinels, const char *loopback_port, const char *outbound_port)
{
    struct __user_cap_header_struct header = { .version = _LINUX_CAPABILITY_VERSION_3 };
    struct __user_cap_data_struct capabilities[2] = {0};
    char cwd[64];
    if (environ[0] == NULL || strcmp(environ[0], "PWD=/work") != 0 || environ[1] != NULL
            || geteuid() == 0 || prctl(PR_GET_NO_NEW_PRIVS, 0, 0, 0, 0) != 1
            || syscall(SYS_capget, &header, capabilities) != 0
            || capabilities[0].effective || capabilities[1].effective
            || capabilities[0].permitted || capabilities[1].permitted
            || capabilities[0].inheritable || capabilities[1].inheritable
            || getcwd(cwd, sizeof(cwd)) == NULL || strcmp(cwd, "/work") != 0)
        return 1;
    char byte;
    if (read(STDIN_FILENO, &byte, 1) != 0)
        return 1;
    for (int fd = 0; fd < 256; ++fd) {
        struct stat info;
        int result = fstat(fd, &info);
        if (fd < 3 ? result != 0 || !S_ISFIFO(info.st_mode) : result != -1 || errno != EBADF)
            return 1;
    }
    static const char *names[] = {"sibling", "project/project.godot", "home/config", "vault/token",
                                  "editor.sock"};
    for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); ++i) {
        char path[256];
        int length = snprintf(path, sizeof(path), "%s/%s", sentinels, names[i]);
        if (length < 0 || (size_t)length >= sizeof(path)
                || !denied_open(path, O_RDONLY, ENOENT) || !denied_open(path, O_WRONLY, ENOENT))
            return 1;
    }
    static const char *absent[] = {"/proc", "/sys", "/dev", "/run", "/tmp", "/home", "/etc",
                                   "/inputs/1", "/work/../inputs/events.orcarec", "/bin", "/usr"};
    for (size_t i = 0; i < sizeof(absent) / sizeof(absent[0]); ++i) {
        if (!denied_open(absent[i], O_RDONLY, ENOENT))
            return 1;
    }
    struct statvfs scratch;
    if (statvfs("/work", &scratch) != 0 || scratch.f_blocks * scratch.f_frsize != 32 * 1024 * 1024
            || scratch.f_files != 128 || (scratch.f_flag & (ST_NODEV | ST_NOSUID | ST_NOEXEC))
            != (ST_NODEV | ST_NOSUID | ST_NOEXEC))
        return 1;
    if (!read_only_mount("/inputs/0", "/inputs/0", 0)
            || !read_only_mount("/fixture/job", "/fixture/job", 0)
            || !read_only_mount("/", "/unexpected", O_CREAT))
        return 1;

    struct sockaddr_in peers[] = {
        {.sin_family = AF_INET, .sin_port = htons((uint16_t)atoi(loopback_port)),
         .sin_addr.s_addr = htonl(INADDR_LOOPBACK)},
        {.sin_family = AF_INET, .sin_port = htons((uint16_t)atoi(outbound_port)),
         .sin_addr.s_addr = htonl(0xc0000201)}
    };
    for (size_t i = 0; i < sizeof(peers) / sizeof(peers[0]); ++i) {
        if (!denied_call(syscall(SYS_socket, AF_INET, SOCK_STREAM, 0))
                || !denied_call(syscall(SYS_connect, 0, &peers[i], sizeof(peers[i]))))
            return 1;
    }
    struct sockaddr_un local_peer = {.sun_family = AF_UNIX};
    int length = snprintf(local_peer.sun_path, sizeof(local_peer.sun_path), "%s/editor.sock", sentinels);
    if (length < 0 || (size_t)length >= sizeof(local_peer.sun_path)
            || !denied_call(syscall(SYS_socket, AF_UNIX, SOCK_STREAM, 0))
            || !denied_call(syscall(SYS_connect, 0, &local_peer, sizeof(local_peer)))
            || !denied_call(syscall(SYS_unshare, 0))
            || !denied_call(syscall(SYS_setns, -1, 0))
            || !denied_call(syscall(SYS_mount, NULL, NULL, NULL, 0, NULL))
            || !denied_call(syscall(SYS_msgctl, -1, 0, NULL))
            || !denied_call(syscall(SYS_keyctl, -1, 0, 0, 0, 0))
            || !denied_call(syscall(SYS_ptrace, -1, -1, NULL, NULL))
            || !denied_call(syscall(SYS_open_by_handle_at, -1, NULL, 0))
            || !denied_call(syscall(SYS_io_uring_setup, 0, NULL)))
        return 1;
    struct sockaddr_un abstract_peer = {.sun_family = AF_UNIX, .sun_path = "\0orca-ga3-fixture"};
    if (!denied_call(syscall(SYS_connect, 0, &abstract_peer,
                             sizeof(sa_family_t) + sizeof("\0orca-ga3-fixture") - 1)))
        return 1;
    return summarize();
}

static int fill_disk(void)
{
    int fd = open("/work/filler", O_WRONLY | O_CREAT | O_EXCL, 0600);
    if (fd < 0)
        return 1;
    size_t written = 0;
    while (written <= 32 * 1024 * 1024) {
        ssize_t size = write(fd, block, sizeof(block));
        if (size < 0 && errno == ENOSPC)
            break;
        if (size <= 0)
            return 1;
        written += (size_t)size;
    }
    return close(fd) != 0 || unlink("/work/filler") != 0 || written != 32 * 1024 * 1024 || summarize();
}

static int fill_inodes(void)
{
    char path[64];
    unsigned int count = 0;
    for (; count < 129; ++count) {
        snprintf(path, sizeof(path), "/work/inode-%u", count);
        int fd = open(path, O_WRONLY | O_CREAT | O_EXCL, 0600);
        if (fd < 0 && errno == ENOSPC)
            break;
        if (fd < 0 || close(fd) != 0)
            return 1;
    }
    for (unsigned int i = 0; i < count; ++i) {
        snprintf(path, sizeof(path), "/work/inode-%u", i);
        if (unlink(path) != 0)
            return 1;
    }
    return count != 127 || summarize();
}

static int fill_memory(void)
{
    const size_t bytes = 384 * 1024 * 1024;
    volatile unsigned char *memory = mmap(NULL, bytes, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (memory != MAP_FAILED) {
        for (size_t offset = 0; offset < bytes; offset += 4096)
            memory[offset] = 1;
    }
    return 1; /* The cgroup must stop this job and record an OOM kill. */
}

static void *idle_thread(void *unused)
{
    (void)unused;
    for (;;)
        pause();
    return NULL;
}

static int fill_tasks(void)
{
    pid_t child = fork();
    if (child < 0)
        return 1;
    if (child == 0)
        idle_thread(NULL);
    for (int i = 0; i < 8; ++i) {
        pthread_t thread;
        int error = pthread_create(&thread, NULL, idle_thread, NULL);
        if (error != 0)
            return error == EAGAIN ? summarize() : 1;
    }
    return 1;
}

static int burn_cpu(void)
{
    for (int i = 0; i < 3; ++i) {
        pid_t child = fork();
        if (child < 0)
            return 1;
        if (child == 0)
            break;
    }
    volatile uint64_t counter = 0;
    for (;;)
        ++counter;
}

static int detach_child(void)
{
    pid_t child = fork();
    if (child < 0)
        return 1;
    if (child == 0) {
        if (setsid() < 0)
            return 1;
        memset(block, 'D', sizeof(block));
        for (;;) {
            if (write(STDOUT_FILENO, block, sizeof(block)) != sizeof(block))
                return 1;
            usleep(10000);
        }
    }
    for (;;)
        pause();
}

static int flood_output(void)
{
    for (;;) {
        memset(block, 'O', sizeof(block));
        if (write(STDOUT_FILENO, block, sizeof(block)) != sizeof(block))
            return 1;
        memset(block, 'E', sizeof(block));
        if (write(STDERR_FILENO, block, sizeof(block)) != sizeof(block))
            return 1;
    }
}

static int invalid_artifact(const char *kind)
{
    if (strcmp(kind, "symlink") == 0)
        return symlink("/inputs/0", summary_path) != 0;
    if (strcmp(kind, "hardlink") == 0)
        return write_artifact("{}", 2) || link(summary_path, "/work/alias") != 0;
    if (strcmp(kind, "directory") == 0)
        return mkdir(summary_path, 0700) != 0;
    if (strcmp(kind, "fifo") == 0)
        return mkfifo(summary_path, 0600) != 0;
    if (strcmp(kind, "oversize") == 0)
        return write_artifact("", 0) || truncate(summary_path, 65537) != 0;
    if (strcmp(kind, "extra") == 0)
        return summarize() || mkdir("/work/undeclared", 0700) != 0;
    if (strcmp(kind, "duplicate") == 0) {
        static const char duplicate[] = "{\"count\":3,\"count\":3,\"frame\":17,\"max_value\":9}";
        return write_artifact(duplicate, sizeof(duplicate) - 1);
    }
    if (strcmp(kind, "wrong-type") == 0) {
        static const char bad_type[] = "{\"count\":true,\"frame\":17,\"max_value\":9}";
        return write_artifact(bad_type, sizeof(bad_type) - 1);
    }
    if (strcmp(kind, "malformed") == 0)
        return write_artifact("{", 1);
    return 1;
}

int main(int argc, char **argv)
{
    if (argc == 1)
        return summarize();
    if (argc == 5 && strcmp(argv[1], "boundary") == 0)
        return check_boundary(argv[2], argv[3], argv[4]);
    if (argc == 3 && strcmp(argv[1], "artifact") == 0)
        return invalid_artifact(argv[2]);
    if (argc != 2)
        return 1;
    if (strcmp(argv[1], "cpu") == 0)
        return burn_cpu();
    if (strcmp(argv[1], "idle") == 0) {
        for (;;)
            pause();
    }
    if (strcmp(argv[1], "disk") == 0)
        return fill_disk();
    if (strcmp(argv[1], "inodes") == 0)
        return fill_inodes();
    if (strcmp(argv[1], "pids") == 0)
        return fill_tasks();
    if (strcmp(argv[1], "memory") == 0)
        return fill_memory();
    if (strcmp(argv[1], "detach") == 0)
        return detach_child();
    if (strcmp(argv[1], "output") == 0)
        return flood_output();
    return 1;
}
