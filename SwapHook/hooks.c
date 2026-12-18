#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <signal.h>
#include <pthread.h>
#include <dlfcn.h>

void my_exit(int status) { fprintf(stderr, "[AccountSwap] blocked exit(%d)\n", status); }
void my__exit(int status) { fprintf(stderr, "[AccountSwap] blocked _exit(%d)\n", status); }
void my_abort(void) { fprintf(stderr, "[AccountSwap] blocked abort\n"); }
int my_raise(int sig) { fprintf(stderr, "[AccountSwap] blocked raise(%d)\n", sig); return 0; }
int my_pthread_kill(pthread_t t, int sig) {
    if (pthread_equal(t, pthread_self())) { fprintf(stderr, "[AccountSwap] blocked pthread_kill(self,%d)\n", sig); return 0; }
    static int (*orig)(pthread_t, int);
    if (!orig) orig = (int (*)(pthread_t, int))dlsym(RTLD_NEXT, "pthread_kill");
    return orig ? orig(t, sig) : 0;
}
int my_kill(pid_t pid, int sig) {
    if (pid == getpid() || pid == 0 || pid == -1) { fprintf(stderr, "[AccountSwap] blocked kill(%d,%d)\n", (int)pid, sig); return 0; }
    static int (*orig)(pid_t, int);
    if (!orig) orig = (int (*)(pid_t, int))dlsym(RTLD_NEXT, "kill");
    return orig ? orig(pid, sig) : -1;
}

#define DYLD_INTERPOSE(_replacement,_replacee) \
    __attribute__((used)) static struct { const void *replacement; const void *replacee; } _interpose_##_replacee \
    __attribute__((section("__DATA,__interpose"))) = { (const void *)(unsigned long)&_replacement, (const void *)(unsigned long)&_replacee };

DYLD_INTERPOSE(my_exit, exit)
DYLD_INTERPOSE(my__exit, _exit)
DYLD_INTERPOSE(my_abort, abort)
DYLD_INTERPOSE(my_raise, raise)
DYLD_INTERPOSE(my_pthread_kill, pthread_kill)
DYLD_INTERPOSE(my_kill, kill)
