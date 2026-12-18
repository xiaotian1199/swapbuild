#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

void my_exit(int status) {
    fprintf(stderr, "[AccountSwap] blocked exit(%d) caller=%p\n", status, __builtin_return_address(0));
}
void my__exit(int status) {
    fprintf(stderr, "[AccountSwap] blocked _exit(%d) caller=%p\n", status, __builtin_return_address(0));
}
void my_abort(void) {
    fprintf(stderr, "[AccountSwap] blocked abort caller=%p\n", __builtin_return_address(0));
}

#define DYLD_INTERPOSE(_replacement,_replacee) \
    __attribute__((used)) static struct { const void *replacement; const void *replacee; } _interpose_##_replacee \
    __attribute__((section("__DATA,__interpose"))) = { (const void *)(unsigned long)&_replacement, (const void *)(unsigned long)&_replacee };

DYLD_INTERPOSE(my_exit, exit)
DYLD_INTERPOSE(my__exit, _exit)
DYLD_INTERPOSE(my_abort, abort)
