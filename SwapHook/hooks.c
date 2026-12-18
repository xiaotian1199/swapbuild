#include <stdio.h>
__attribute__((constructor)) static void account_swap_probe(void) {
    fprintf(stderr, "[AccountSwap] probe loaded\n");
}
