#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/event.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

static int listener = -1, queue = -1, client = -1, guard = -1;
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

void okiro_close_server(void) {
    if (client >= 0) close(client);
    if (queue >= 0) close(queue);
    if (listener >= 0) close(listener);
    if (bound.st_ino) remove_socket(&bound);
    if (guard >= 0) close(guard);
    client = queue = listener = guard = -1;
    bound = (struct stat){0};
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

    // Serialize the gap between probing a stale socket and publishing its replacement.
    char lock[sizeof(endpoint.sun_path) + sizeof(".lock")];
    snprintf(lock, sizeof(lock), "%s.lock", endpoint.sun_path);
    guard = open(lock, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW | O_EXLOCK | O_NONBLOCK, 0600);
    if (guard < 0) return errno == EWOULDBLOCK ? -2 : -3;
    struct stat file;
    if (fstat(guard, &file) || !S_ISREG(file.st_mode) || file.st_uid != geteuid()) return -3;
    if (exists) remove_socket(&st);
    return 0;
}

int32_t okiro_arm_tick(void) {
    struct kevent timer;
    EV_SET(&timer, 1, EVFILT_TIMER, EV_ADD | EV_ENABLE, NOTE_SECONDS | NOTE_MACH_CONTINUOUS_TIME, 1, NULL);
    return kevent(queue, &timer, 1, NULL, 0, NULL);
}

int32_t okiro_open_server(const char *path, size_t n) {
    if (address(&endpoint, path, n)) return -1;
    sigset_t mask;
    sigemptyset(&mask);
    sigaddset(&mask, SIGTERM);
    sigaddset(&mask, SIGINT);
    if (sigprocmask(SIG_BLOCK, &mask, NULL) || signal(SIGPIPE, SIG_IGN) == SIG_ERR) return -4;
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
    queue = kqueue();
    if (queue < 0 || fcntl(queue, F_SETFD, FD_CLOEXEC) < 0) goto fail;
    struct kevent events[4];
    EV_SET(&events[0], SIGTERM, EVFILT_SIGNAL, EV_ADD, 0, 0, NULL);
    EV_SET(&events[1], SIGINT, EVFILT_SIGNAL, EV_ADD, 0, 0, NULL);
    EV_SET(&events[2], listener, EVFILT_READ, EV_ADD, 0, 0, NULL);
    EV_SET(&events[3], 2, EVFILT_TIMER, EV_ADD, NOTE_SECONDS | NOTE_MACH_CONTINUOUS_TIME, 30, NULL);
    if (kevent(queue, events, 4, NULL, 0, NULL) || okiro_arm_tick()) goto fail;
    return 0;
fail:
    okiro_close_server();
    return result;
}

int32_t okiro_next_event(void *data, size_t capacity) {
    for (;;) {
        struct kevent event;
        int n = kevent(queue, NULL, 0, &event, 1, NULL);
        if (n < 0 && errno == EINTR) continue;
        if (n != 1 || (event.flags & EV_ERROR)) return -2;
        if (event.filter == EVFILT_SIGNAL) return -1;
        if (event.filter == EVFILT_TIMER) return event.ident == 1 ? 0 : -3;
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
