#include <stdint.h>
#include <stdio.h>

typedef struct Closure Closure;
typedef int64_t (*StateFn)(const Closure *self, const Closure *table, uint64_t rem, int64_t acc, uint64_t rng);

struct Closure {
    StateFn fn;
    int64_t a;
    uint64_t b;
};

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

static int64_t add_state(const Closure *self, const Closure *table, uint64_t rem, int64_t acc, uint64_t rng) {
    if (rem == 0) return acc;
    uint64_t nrng = lcg_next(rng);
    int64_t delta = (int64_t)((nrng >> (self->b & 63)) % 97ULL) - 48 + self->a;
    int64_t nacc = (int64_t)((uint64_t)acc + (uint64_t)delta);
    size_t idx = (size_t)((nrng >> 20) % 4ULL);
    return table[idx].fn(&table[idx], table, rem - 1, nacc, nrng);
}

static int64_t mul_state(const Closure *self, const Closure *table, uint64_t rem, int64_t acc, uint64_t rng) {
    if (rem == 0) return acc;
    uint64_t nrng = lcg_next(rng);
    int64_t step = (int64_t)((nrng >> 28) % 19ULL) - 9;
    uint64_t nacc = (uint64_t)acc * (uint64_t)self->a + (uint64_t)step + (uint64_t)(int64_t)self->b;
    size_t idx = (size_t)((nrng >> 20) % 4ULL);
    return table[idx].fn(&table[idx], table, rem - 1, (int64_t)nacc, nrng);
}

static int64_t xor_state(const Closure *self, const Closure *table, uint64_t rem, int64_t acc, uint64_t rng) {
    if (rem == 0) return acc;
    uint64_t nrng = lcg_next(rng);
    int64_t mix = (int64_t)((nrng >> (self->b & 63)) % 1021ULL) ^ self->a;
    int64_t nacc = (int64_t)((uint64_t)(acc ^ mix) + 13ULL);
    size_t idx = (size_t)((nrng >> 20) % 4ULL);
    return table[idx].fn(&table[idx], table, rem - 1, nacc, nrng);
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t steps = 1500000ULL + extra * 50000ULL;

    Closure table[4] = {
        {add_state, 7, 16},
        {mul_state, 3, (uint64_t)(int64_t)-11},
        {xor_state, 0x5a5a, 24},
        {add_state, -5, 32},
    };

    uint64_t seed = 0x0123456789abcdefULL + extra * 31337ULL;
    int64_t res = table[0].fn(&table[0], table, steps, 42, seed);
    printf("cps_trampoline=%llu:%lld\n", (unsigned long long)steps, (long long)res);
    return 0;
}
