#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <string.h>
#include <sys/event.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

static int listener = -1, queue = -1, client = -1;
static struct sockaddr_un endpoint;
static struct stat bound;

static int address(struct sockaddr_un *addr, const char *path, size_t n) {
    if (!n || n >= sizeof(addr->sun_path) || memchr(path, 0, n)) return -1;
    *addr = (struct sockaddr_un){.sun_family = AF_UNIX, .sun_len = sizeof(*addr)};
    memcpy(addr->sun_path, path, n);
    return 0;
}

static int setup(int fd) {
    if (fd < 0) return -1;
    int yes = 1;
    if (fcntl(fd, F_SETFD, FD_CLOEXEC) < 0 || fcntl(fd, F_SETFL, O_NONBLOCK) < 0 ||
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof(yes)) < 0) {
        close(fd);
        return -1;
    }
    return fd;
}

static int same_user(int fd) {
    uid_t uid;
    gid_t gid;
    return getpeereid(fd, &uid, &gid) == 0 && uid == geteuid();
}

uint64_t okiro_now_ns(void) {
    return clock_gettime_nsec_np(CLOCK_MONOTONIC);
}

static int64_t now_ms(void) {
    return (int64_t)(okiro_now_ns() / 1000000);
}

static int ready(int fd, short events, int64_t deadline) {
    struct pollfd item = {.fd = fd, .events = events};
    for (;;) {
        int64_t left = deadline - now_ms();
        if (left <= 0) return 0;
        int rc = poll(&item, 1, (int)left);
        if (rc >= 0 || errno != EINTR) return rc > 0;
    }
}

static int dial(const struct sockaddr_un *addr) {
    int fd = setup(socket(AF_UNIX, SOCK_STREAM, 0));
    if (fd < 0) return -1;
    if (connect(fd, (const struct sockaddr *)addr, sizeof(*addr)) == 0) return fd;
    int error = errno;
    if (error == EINPROGRESS && ready(fd, POLLOUT, now_ms() + 300)) {
        socklen_t size = sizeof(error);
        if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &size) == 0 && !error) return fd;
    }
    close(fd);
    errno = error;
    return -1;
}

// A single deadline covers the prefix and body, even when a peer trickles bytes.
static int transfer(int fd, void *buffer, size_t len, int writing, int64_t deadline) {
    uint8_t *p = buffer;
    while (len) {
        if (now_ms() >= deadline) return 0;
        ssize_t n = writing ? send(fd, p, len, 0) : recv(fd, p, len, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
            if (ready(fd, writing ? POLLOUT : POLLIN, deadline)) continue;
        }
        if (n <= 0) return 0;
        p += n;
        len -= (size_t)n;
    }
    return 1;
}

static int send_frame(int fd, const void *data, size_t len) {
    if (!len || len > UINT32_MAX) return 0;
    uint32_t header = htonl((uint32_t)len);
    int64_t deadline = now_ms() + 250;
    return transfer(fd, &header, sizeof(header), 1, deadline) &&
           transfer(fd, (void *)data, len, 1, deadline);
}

static int receive_frame(int fd, void *data, size_t capacity, int timeout_ms) {
    int64_t deadline = now_ms() + timeout_ms;
    uint32_t header;
    if (!transfer(fd, &header, sizeof(header), 0, deadline)) return -1;
    uint32_t n = ntohl(header);
    if (!n || n > capacity || !transfer(fd, data, n, 0, deadline)) return -1;
    return (int)n;
}

int32_t okiro_exchange(const char *path, size_t n, const void *data, size_t len,
                       void *response, size_t capacity) {
    struct sockaddr_un addr;
    if (address(&addr, path, n)) return -2;
    int fd = dial(&addr);
    if (fd < 0) return -1;
    int result = -3;
    if (same_user(fd) && send_frame(fd, data, len))
        result = receive_frame(fd, response, capacity, 10000);
    close(fd);
    return result;
}

static int owned_socket(const struct stat *st) {
    return S_ISSOCK(st->st_mode) && st->st_uid == geteuid();
}

static void remove_socket(const struct stat *expected) {
    struct stat st;
    if (!lstat(endpoint.sun_path, &st) && owned_socket(&st) &&
        st.st_dev == expected->st_dev && st.st_ino == expected->st_ino)
        unlink(endpoint.sun_path);
}

enum { TICK = 1, POWER_SWEEP, CONFIG_SETTLE };
enum { DETACHED = NOTE_DELETE | NOTE_RENAME | NOTE_REVOKE };
static char config_path[PATH_MAX];
static int dir_watch = -1, file_watch = -1;

struct signature {
    int error;
    dev_t device;
    ino_t inode;
    off_t size;
    struct timespec modified;
};

static struct signature observed, loaded;

static struct signature config_signature(void) {
    struct stat st;
    if (stat(config_path, &st)) return (struct signature){.error = errno};
    return (struct signature){0, st.st_dev, st.st_ino, st.st_size, st.st_mtimespec};
}

static int equal_signature(struct signature a, struct signature b) {
    return a.error == b.error && a.device == b.device && a.inode == b.inode &&
           a.size == b.size && a.modified.tv_sec == b.modified.tv_sec &&
           a.modified.tv_nsec == b.modified.tv_nsec;
}

static void drop_watch(int *fd) {
    if (*fd >= 0) close(*fd);
    *fd = -1;
}

static int current_node(int fd, const char *path) {
    struct stat held, named;
    return fd >= 0 && !fstat(fd, &held) && !stat(path, &named) &&
           held.st_dev == named.st_dev && held.st_ino == named.st_ino;
}

static void watch_node(int *slot, const char *path, int directory) {
    if (current_node(*slot, path)) return;
    drop_watch(slot);
    // A rename before kevent can leave a newly registered descriptor on a dead inode.
    for (int attempt = 0; attempt < 3; ++attempt) {
        int fd = open(path, O_EVTONLY | O_CLOEXEC | (directory ? O_DIRECTORY : 0));
        if (fd < 0) return;
        struct kevent event;
        unsigned notes = NOTE_WRITE | NOTE_ATTRIB | DETACHED;
        if (!directory) notes |= NOTE_EXTEND;
        EV_SET(&event, fd, EVFILT_VNODE, EV_ADD | EV_CLEAR, notes, 0, NULL);
        if (!kevent(queue, &event, 1, NULL, 0, NULL) && current_node(fd, path)) {
            *slot = fd;
            return;
        }
        close(fd);
    }
}

static void nearest_directory(char *path) {
    strlcpy(path, config_path, PATH_MAX);
    for (;;) {
        char *slash = strrchr(path, '/');
        if (!slash) {
            strlcpy(path, ".", PATH_MAX);
            return;
        }
        if (slash == path) {
            path[1] = '\0';
            return;
        }
        *slash = '\0';
        struct stat st;
        if (!stat(path, &st) && S_ISDIR(st.st_mode)) return;
    }
}

static struct signature refresh_watches(void) {
    char dir[PATH_MAX], after[PATH_MAX];
    nearest_directory(dir);
    // A missing child may appear before its ancestor starts reporting writes.
    for (int attempt = 0; attempt < 3; ++attempt) {
        watch_node(&dir_watch, dir, 1);
        nearest_directory(after);
        if (!strcmp(dir, after)) break;
        strlcpy(dir, after, sizeof(dir));
    }
    watch_node(&file_watch, config_path, 0);
    return config_signature();
}

// Snapshot before the Blood read so a concurrent save still triggers another pass.
void okiro_sync_config(void) {
    loaded = observed = refresh_watches();
}

static int config_changed(int settled) {
    struct signature next = refresh_watches();
    if (!equal_signature(next, observed)) {
        observed = next;
        if (equal_signature(observed, loaded)) return 0;
        struct kevent timer;
        EV_SET(&timer, CONFIG_SETTLE, EVFILT_TIMER, EV_ADD | EV_ONESHOT, 0, 90, NULL);
        if (!kevent(queue, &timer, 1, NULL, 0, NULL)) return 0;
    } else if (!settled || equal_signature(observed, loaded)) {
        return 0;
    }
    loaded = observed;
    return 1;
}

void okiro_close_server(void) {
    drop_watch(&file_watch);
    drop_watch(&dir_watch);
    if (client >= 0) close(client);
    if (queue >= 0) close(queue);
    if (listener >= 0) close(listener);
    if (bound.st_ino) remove_socket(&bound);
    client = queue = listener = -1;
    bound = (struct stat){0};
}

// Serialize stale-socket recovery through listen without creating a sidecar file.
static int lock_parent(void) {
    char parent[sizeof(endpoint.sun_path)];
    strlcpy(parent, endpoint.sun_path, sizeof(parent));
    char *slash = strrchr(parent, '/');
    if (slash == parent) parent[1] = 0;
    else if (slash) *slash = 0;
    return open(slash ? parent : ".", O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_EXLOCK | O_NONBLOCK);
}

static int claim_path(void) {
    struct stat st;
    int exists = lstat(endpoint.sun_path, &st) == 0;
    if (exists) {
        if (!owned_socket(&st)) return -3;
        int probe = dial(&endpoint);
        if (probe >= 0) {
            close(probe);
            return -2;
        }
        if (errno != ECONNREFUSED) return -3;
    } else if (errno != ENOENT) return -3;

    if (exists) remove_socket(&st);
    return 0;
}

int32_t okiro_arm_tick(void) {
    struct kevent timer;
    EV_SET(&timer, TICK, EVFILT_TIMER, EV_ADD | EV_ENABLE, NOTE_SECONDS | NOTE_MACH_CONTINUOUS_TIME, 1, NULL);
    return kevent(queue, &timer, 1, NULL, 0, NULL);
}

int32_t okiro_open_server(const char *path, size_t n, const char *config, size_t len) {
    if (!len || len >= sizeof(config_path) || memchr(config, 0, len)) return -5;
    memcpy(config_path, config, len);
    config_path[len] = '\0';
    if (address(&endpoint, path, n)) return -1;
    sigset_t mask;
    sigemptyset(&mask);
    sigaddset(&mask, SIGTERM);
    sigaddset(&mask, SIGINT);
    if (sigprocmask(SIG_BLOCK, &mask, NULL) || signal(SIGPIPE, SIG_IGN) == SIG_ERR) return -4;
    int guard = lock_parent();
    if (guard < 0) return errno == EWOULDBLOCK ? -2 : -3;
    int result = claim_path();
    if (result) goto fail;
    result = -4;
    listener = setup(socket(AF_UNIX, SOCK_STREAM, 0));
    if (listener < 0) goto fail;
    mode_t previous = umask(0177);
    int status = bind(listener, (struct sockaddr *)&endpoint, sizeof(endpoint));
    umask(previous);
    if (status || lstat(endpoint.sun_path, &bound) || !owned_socket(&bound) ||
        chmod(endpoint.sun_path, 0600) || listen(listener, 32)) goto fail;
    close(guard);
    guard = -1;
    queue = kqueue();
    if (queue < 0 || fcntl(queue, F_SETFD, FD_CLOEXEC) < 0) goto fail;
    struct kevent events[4];
    EV_SET(&events[0], SIGTERM, EVFILT_SIGNAL, EV_ADD, 0, 0, NULL);
    EV_SET(&events[1], SIGINT, EVFILT_SIGNAL, EV_ADD, 0, 0, NULL);
    EV_SET(&events[2], listener, EVFILT_READ, EV_ADD, 0, 0, NULL);
    EV_SET(&events[3], POWER_SWEEP, EVFILT_TIMER, EV_ADD, NOTE_SECONDS | NOTE_MACH_CONTINUOUS_TIME, 30, NULL);
    if (kevent(queue, events, 4, NULL, 0, NULL) || okiro_arm_tick()) goto fail;
    okiro_sync_config();
    return 0;
fail:
    okiro_close_server();
    if (guard >= 0) close(guard);
    return result;
}

int32_t okiro_next_event(void *data, size_t capacity) {
    for (;;) {
        struct kevent event;
        int n = kevent(queue, NULL, 0, &event, 1, NULL);
        if (n < 0 && errno == EINTR) continue;
        if (n != 1 || (event.flags & EV_ERROR)) return -2;
        if (event.filter == EVFILT_SIGNAL) return -1;
        if (event.filter == EVFILT_VNODE) {
            if (event.fflags & DETACHED) {
                if (event.ident == (uintptr_t)dir_watch) drop_watch(&dir_watch);
                if (event.ident == (uintptr_t)file_watch) drop_watch(&file_watch);
            }
            if (config_changed(0)) return -4;
            continue;
        }
        if (event.filter == EVFILT_TIMER) {
            if (event.ident == TICK) return 0;
            if (config_changed(event.ident == CONFIG_SETTLE)) return -4;
            if (event.ident == POWER_SWEEP) return -3;
            continue;
        }
        int fd = accept(listener, NULL, NULL);
        if (fd < 0) {
            if (errno == EINTR || errno == EAGAIN || errno == ECONNABORTED) continue;
            return -2;
        }
        client = setup(fd);
        if (client < 0) continue;
        int len = same_user(client) ? receive_frame(client, data, capacity, 200) : -1;
        if (len > 0) return len;
        close(client);
        client = -1;
    }
}

void okiro_reply(const void *data, size_t len) {
    send_frame(client, data, len);
    close(client);
    client = -1;
}
