#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct Closure Closure;
typedef int64_t (*FnPtr)(const Closure *, int64_t);

struct Closure {
    FnPtr fn;
    int64_t a, b, c;
};

static int64_t run_affine(const Closure *cl, int64_t x) {
    return (int64_t)((uint64_t)x * (uint64_t)cl->a + (uint64_t)cl->b);
}

static int64_t run_clamp(const Closure *cl, int64_t x) {
    return x < cl->a ? cl->a : (x > cl->b ? cl->b : x);
}

static int64_t run_xor_mix(const Closure *cl, int64_t x) {
    uint64_t u = (uint64_t)x;
    uint64_t m = (uint64_t)cl->a;
    unsigned s = (unsigned)((uint64_t)cl->b % 16ULL);
    return (int64_t)(u ^ (u >> s) ^ m);
}

static int64_t run_piecewise(const Closure *cl, int64_t x) {
    if (x >= cl->a) return (int64_t)((uint64_t)x * (uint64_t)cl->b + (uint64_t)cl->c);
    return (int64_t)((uint64_t)x + (uint64_t)cl->c);
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t n = 2000000 + extra * 50000;

    Closure stages[12];
    for (int64_t k = 0; k < 12; k++) {
        if (k % 4 == 0) stages[k] = (Closure){run_affine, k + 3, k * 17 - 5, 0};
        else if (k % 4 == 1) stages[k] = (Closure){run_clamp, -50000 - k * 1000, 50000 + k * 1000, 0};
        else if (k % 4 == 2) stages[k] = (Closure){run_xor_mix, 0x5a5a + k * 131, k + 3, 0};
        else stages[k] = (Closure){run_piecewise, k * 200 - 500, 2, k * 11 + 7};
    }

    int64_t sum = 0;
    uint64_t chk = 0;
    for (uint64_t i = 0; i < n; i++) {
        int64_t v = (int64_t)i * 13 - 200000;
        for (size_t s = 0; s < 12; s++) {
            v = stages[s].fn(&stages[s], v);
        }
        sum = (int64_t)((uint64_t)sum + (uint64_t)v);
        chk = chk * 131ULL + (uint64_t)v;
    }

    printf("combinator_pipe=%llu:%lld:%llu\n",
           (unsigned long long)n, (long long)sum, (unsigned long long)chk);
    return 0;
}
