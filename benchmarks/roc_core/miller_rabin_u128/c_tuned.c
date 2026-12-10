#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>

// Montgomery multiplication over 64-bit odd modulus (eliminates 128-bit division)
static inline uint64_t mont_inv(uint64_t n) {
    uint64_t inv = 1;
    for (int i = 0; i < 6; i++) inv *= 2ULL - n * inv;
    return -inv;
}

static inline uint64_t mont_mul(uint64_t a, uint64_t b, uint64_t n, uint64_t ninv) {
    __uint128_t t = (__uint128_t)a * b;
    uint64_t m = (uint64_t)t * ninv;
    __uint128_t u = (t + (__uint128_t)m * n) >> 64;
    return u >= n ? (uint64_t)(u - n) : (uint64_t)u;
}

static uint64_t mont_pow(uint64_t base_m, uint64_t exp, uint64_t n, uint64_t ninv, uint64_t one_m) {
    uint64_t res = one_m;
    uint64_t b = base_m;
    while (exp > 0) {
        if (exp & 1ULL) res = mont_mul(res, b, n, ninv);
        b = mont_mul(b, b, n, ninv);
        exp >>= 1;
    }
    return res;
}

static bool is_prime_fast(uint64_t n) {
    if (n < 2) return false;
    if (n == 2 || n == 3 || n == 5 || n == 7) return true;
    if ((n & 1ULL) == 0 || n % 3 == 0 || n % 5 == 0 || n % 7 == 0 || n % 11 == 0 || n % 13 == 0) {
        return n <= 13;
    }
    uint64_t d = n - 1;
    unsigned s = (unsigned)__builtin_ctzll(d);
    d >>= s;

    uint64_t ninv = mont_inv(n);
    uint64_t one_m = (uint64_t)(((__uint128_t)1 << 64) % n);
    uint64_t neg_one_m = n - one_m;
    uint64_t r2 = (uint64_t)(((__uint128_t)one_m * one_m) % n);

    static const uint64_t bases[7] = {2, 325, 9375, 28178, 450775, 9780504, 1795265022};
    for (int i = 0; i < 7; i++) {
        uint64_t a = bases[i] % n;
        if (a == 0) continue;
        uint64_t am = mont_mul(a, r2, n, ninv);
        uint64_t x = mont_pow(am, d, n, ninv, one_m);
        if (x == one_m || x == neg_one_m) continue;
        bool pass = false;
        for (unsigned r = 1; r < s; r++) {
            x = mont_mul(x, x, n, ninv);
            if (x == neg_one_m) { pass = true; break; }
        }
        if (!pass) return false;
    }
    return true;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t count = 60000ULL + extra * 2000ULL;
    const uint64_t base = 1000000000000000003ULL + extra * 2ULL;

    uint64_t primes = 0, chk = 0;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t cand = base + i * 2ULL;
        if (is_prime_fast(cand)) {
            primes++;
            chk = chk * 131ULL + cand;
        }
    }

    printf("miller_rabin_u128=%llu:%llu:%llu\n",
           (unsigned long long)count,
           (unsigned long long)primes,
           (unsigned long long)chk);
    return 0;
}
