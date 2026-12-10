#include <stdint.h>
#include <stdio.h>

static uint64_t solve(uint64_t row, uint64_t n, uint64_t cols, uint64_t d1, uint64_t d2,
                      uint64_t mask, uint64_t forbid) {
    if (row == n) return 1;
    uint64_t avail = mask & ~(cols | d1 | d2);
    if (row == 0) {
        avail &= ~(1ULL << forbid);
    }
    uint64_t total = 0;
    while (avail) {
        uint64_t bit = avail & ~(avail - 1);
        avail ^= bit;
        total += solve(row + 1, n, cols | bit, (d1 | bit) << 1, (d2 | bit) >> 1, mask, forbid);
    }
    return total;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t n = 13;
    const uint64_t mask = (1ULL << n) - 1;
    const uint64_t reps = 20 + extra;

    uint64_t total_sols = 0;
    uint64_t chk = 0;
    for (uint64_t rep = 0; rep < reps; rep++) {
        uint64_t sols = solve(0, n, 0, 0, 0, mask, rep % n);
        total_sols += sols;
        chk = chk * 131ULL + sols;
    }

    printf("queens_13=%llu:%llu:%llu\n",
           (unsigned long long)reps,
           (unsigned long long)total_sols,
           (unsigned long long)chk);
    return 0;
}
