#include <stdint.h>
#include <stdio.h>

static const uint32_t MASK13 = (1U << 13) - 1;

static uint64_t solve13(uint32_t cols, uint32_t d1, uint32_t d2) {
    uint32_t avail = MASK13 & ~(cols | d1 | d2);
    if (cols == MASK13) return 1;
    uint64_t total = 0;
    while (avail) {
        uint32_t bit = avail & (uint32_t)(-(int32_t)avail);
        avail ^= bit;
        total += solve13(cols | bit, (d1 | bit) << 1, (d2 | bit) >> 1);
    }
    return total;
}

static uint64_t solve_forbid(uint32_t forbid) {
    uint32_t avail = MASK13 & ~(1U << forbid);
    uint64_t total = 0;
    while (avail) {
        uint32_t bit = avail & (uint32_t)(-(int32_t)avail);
        avail ^= bit;
        total += solve13(bit, bit << 1, bit >> 1);
    }
    return total;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t n = 13;
    const uint64_t reps = 20 + extra;

    uint64_t total_sols = 0;
    uint64_t chk = 0;
    for (uint64_t rep = 0; rep < reps; rep++) {
        uint64_t sols = solve_forbid((uint32_t)(rep % n));
        total_sols += sols;
        chk = chk * 131ULL + sols;
    }

    printf("queens_13=%llu:%llu:%llu\n",
           (unsigned long long)reps,
           (unsigned long long)total_sols,
           (unsigned long long)chk);
    return 0;
}
