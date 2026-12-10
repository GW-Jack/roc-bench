#include <stdint.h>
#include <stdio.h>

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t steps = 1500000ULL + extra * 50000ULL;

    uint64_t rng = 0x0123456789abcdefULL + extra * 31337ULL;
    uint64_t acc = 42ULL;
    unsigned state = 0;

    for (uint64_t rem = steps; rem > 0; rem--) {
        rng = lcg_next(rng);
        switch (state) {
            case 0: {
                int64_t delta = (int64_t)((rng >> 16) % 97ULL) - 48 + 7;
                acc += (uint64_t)delta;
                break;
            }
            case 1: {
                int64_t step = (int64_t)((rng >> 28) % 19ULL) - 9;
                acc = acc * 3ULL + (uint64_t)step + (uint64_t)(int64_t)-11;
                break;
            }
            case 2: {
                int64_t mix = (int64_t)((rng >> 24) % 1021ULL) ^ 0x5a5a;
                acc = (acc ^ (uint64_t)mix) + 13ULL;
                break;
            }
            default: {
                int64_t delta = (int64_t)((rng >> 32) % 97ULL) - 48 - 5;
                acc += (uint64_t)delta;
                break;
            }
        }
        state = (unsigned)((rng >> 20) & 3ULL);
    }

    printf("cps_trampoline=%llu:%lld\n", (unsigned long long)steps, (long long)(int64_t)acc);
    return 0;
}
