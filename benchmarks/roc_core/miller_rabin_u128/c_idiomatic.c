#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>

static inline uint64_t mul_mod(uint64_t a, uint64_t b, uint64_t m) {
    return (uint64_t)(((__uint128_t)a * (__uint128_t)b) % (__uint128_t)m);
}

static uint64_t pow_mod(uint64_t base, uint64_t exp, uint64_t mod) {
    uint64_t res = 1;
    uint64_t b = base % mod;
    while (exp > 0) {
        if (exp & 1ULL) res = mul_mod(res, b, mod);
        b = mul_mod(b, b, mod);
        exp >>= 1;
    }
    return res;
}

static bool check_witness(uint64_t n, uint64_t d, uint64_t s, uint64_t a) {
    if (a % n == 0) return true;
    uint64_t x = pow_mod(a, d, n);
    if (x == 1 || x == n - 1) return true;
    for (uint64_t r = 1; r < s; r++) {
        x = mul_mod(x, x, n);
        if (x == n - 1) return true;
    }
    return false;
}

static bool is_prime_u64(uint64_t n) {
    if (n < 2) return false;
    if (n == 2 || n == 3 || n == 5 || n == 7) return true;
    if (n % 2 == 0 || n % 3 == 0 || n % 5 == 0) return false;
    uint64_t d = n - 1, s = 0;
    while ((d & 1ULL) == 0) { d >>= 1; s++; }
    static const uint64_t bases[7] = {2, 325, 9375, 28178, 450775, 9780504, 1795265022};
    for (int i = 0; i < 7; i++) {
        if (!check_witness(n, d, s, bases[i])) return false;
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
        if (is_prime_u64(cand)) {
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
