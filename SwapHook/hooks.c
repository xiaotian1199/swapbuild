#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <stdlib.h>
#include <unistd.h>
#include <errno.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <dlfcn.h>

extern int account_swap_rewrite(const uint8_t *in, size_t inLen, uint8_t *out, size_t outCap);

static ssize_t (*real_send)(int, const void *, size_t, int);
static ssize_t (*real_sendto)(int, const void *, size_t, int, const struct sockaddr *, socklen_t);
ssize_t my_send(int, const void *, size_t, int);
ssize_t my_sendto(int, const void *, size_t, int, const struct sockaddr *, socklen_t);

static int is_mine(void *p) {
    if (!p) return 1;
    if (p == (void *)&my_send || p == (void *)&my_sendto) return 1;
    Dl_info info;
    if (dladdr(p, &info) && info.dli_fname && strstr(info.dli_fname, "AccountSwap")) return 1;
    return 0;
}

static void resolve(void) {
    void *p = dlsym(RTLD_NEXT, "send");
    if (!is_mine(p)) real_send = (ssize_t (*)(int, const void *, size_t, int))p;
    p = dlsym(RTLD_NEXT, "sendto");
    if (!is_mine(p)) real_sendto = (ssize_t (*)(int, const void *, size_t, int, const struct sockaddr *, socklen_t))p;
    if (!real_send || !real_sendto) {
        void *h = dlopen("/usr/lib/libsystem.B.dylib", RTLD_LAZY | RTLD_LOCAL);
        if (h) {
            if (!real_send) { p = dlsym(h, "send"); if (!is_mine(p)) real_send = (ssize_t (*)(int, const void *, size_t, int))p; }
            if (!real_sendto) { p = dlsym(h, "sendto"); if (!is_mine(p)) real_sendto = (ssize_t (*)(int, const void *, size_t, int, const struct sockaddr *, socklen_t))p; }
        }
    }
}

static int is_game_fd(int fd) {
    struct sockaddr_storage ss;
    socklen_t sl = sizeof(ss);
    if (getpeername(fd, (struct sockaddr *)&ss, &sl) != 0) return 0;
    int port = 0;
    if (ss.ss_family == AF_INET) port = ntohs(((struct sockaddr_in *)&ss)->sin_port);
    else if (ss.ss_family == AF_INET6) port = ntohs(((struct sockaddr_in6 *)&ss)->sin6_port);
    return port == 30101;
}

static ssize_t try_rewrite(int fd, const uint8_t *buf, size_t len, int flags) {
    if (!real_send || len < 4 || len > 60000) return -1;
    size_t total = ((size_t)buf[0] << 8) | (size_t)buf[1];
    if (total == 0 || total + 2 != len) return -1;
    uint8_t tmp[65536];
    int n = account_swap_rewrite(buf + 2, len - 2, tmp, sizeof(tmp));
    if (n <= 0) return -1;
    uint8_t *full = (uint8_t *)malloc((size_t)n + 2);
    if (!full) return -1;
    full[0] = (uint8_t)((n >> 8) & 0xff);
    full[1] = (uint8_t)(n & 0xff);
    memcpy(full + 2, tmp, (size_t)n);
    size_t sent = 0, all = (size_t)n + 2;
    while (sent < all) {
        ssize_t w = real_send(fd, full + sent, all - sent, flags);
        if (w <= 0) break;
        sent += (size_t)w;
    }
    free(full);
    return (ssize_t)len;
}

ssize_t my_send(int fd, const void *buf, size_t len, int flags) {
    if (!real_send) resolve();
    if (!real_send) { errno = ENOSYS; return -1; }
    if (len >= 4 && len <= 60000 && is_game_fd(fd)) {
        ssize_t r = try_rewrite(fd, (const uint8_t *)buf, len, flags);
        if (r >= 0) return r;
    }
    return real_send(fd, buf, len, flags);
}

ssize_t my_sendto(int fd, const void *buf, size_t len, int flags, const struct sockaddr *addr, socklen_t alen) {
    if (!real_sendto) resolve();
    if (!real_sendto) { errno = ENOSYS; return -1; }
    if (len >= 4 && len <= 60000 && is_game_fd(fd)) {
        ssize_t r = try_rewrite(fd, (const uint8_t *)buf, len, flags);
        if (r >= 0) return r;
    }
    return real_sendto(fd, buf, len, flags, addr, alen);
}

#define DYLD_INTERPOSE(_replacement,_replacee) \
    __attribute__((used)) static struct { const void *replacement; const void *replacee; } _interpose_##_replacee \
    __attribute__((section("__DATA,__interpose"))) = { (const void *)(unsigned long)&_replacement, (const void *)(unsigned long)&_replacee };

DYLD_INTERPOSE(my_send, send)
DYLD_INTERPOSE(my_sendto, sendto)
