#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <stdlib.h>
#include <unistd.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>

extern int account_swap_rewrite(const uint8_t *in, size_t inLen, uint8_t *out, size_t outCap);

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
    if (len < 4 || len > 60000) return -1;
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
        ssize_t w = send(fd, full + sent, all - sent, flags);
        if (w <= 0) break;
        sent += (size_t)w;
    }
    free(full);
    return (ssize_t)len;
}

ssize_t my_send(int fd, const void *buf, size_t len, int flags) {
    if (len >= 4 && len <= 60000 && is_game_fd(fd)) {
        ssize_t r = try_rewrite(fd, (const uint8_t *)buf, len, flags);
        if (r >= 0) return r;
    }
    return send(fd, buf, len, flags);
}

ssize_t my_sendto(int fd, const void *buf, size_t len, int flags, const struct sockaddr *addr, socklen_t alen) {
    if (len >= 4 && len <= 60000 && is_game_fd(fd)) {
        ssize_t r = try_rewrite(fd, (const uint8_t *)buf, len, flags);
        if (r >= 0) return r;
    }
    return sendto(fd, buf, len, flags, addr, alen);
}

#define DYLD_INTERPOSE(_replacement,_replacee) \
    __attribute__((used)) static struct { const void *replacement; const void *replacee; } _interpose_##_replacee \
    __attribute__((section("__DATA,__interpose"))) = { (const void *)(unsigned long)&_replacement, (const void *)(unsigned long)&_replacee };

DYLD_INTERPOSE(my_send, send)
DYLD_INTERPOSE(my_sendto, sendto)
