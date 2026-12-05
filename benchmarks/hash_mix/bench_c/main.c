#include <stdint.h>
#include <stdio.h>

int main(void) {
    uint64_t state = 0x243f6a8885a308d3ULL;
    uint64_t acc = 0xcbf29ce484222325ULL;
    for (uint64_t i = 0; i < 2000000; i++) {
        state += 0x9e3779b97f4a7c15ULL;
        uint64_t z1 = (state ^ (state >> 30)) * 0xbf58476d1ce4e5b9ULL;
        uint64_t z2 = (z1 ^ (z1 >> 27)) * 0x94d049bb133111ebULL;
        uint64_t v = z2 ^ (z2 >> 31);
        acc = (acc ^ v) * 0x100000001b3ULL;
    }
    printf("%llu\n", (unsigned long long)acc);
    return 0;
}
