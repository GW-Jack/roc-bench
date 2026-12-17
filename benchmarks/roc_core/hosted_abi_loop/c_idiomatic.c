#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    uint64_t a;
    uint64_t b;
    uint64_t c;
    uint64_t d;
} BenchRec;

static size_t fmt_u64(char *dst, uint64_t v) {
    char tmp[24];
    size_t n = 0;
    do {
        tmp[n++] = (char)('0' + (v % 10u));
        v /= 10u;
    } while (v != 0);
    for (size_t i = 0; i < n; i++) dst[i] = tmp[n - 1 - i];
    return n;
}

__attribute__((noinline))
static uint64_t host_mix_u64(uint64_t x, uint64_t y) {
    __asm__ volatile("" : "+r"(x), "+r"(y) : : "memory");
    uint64_t z = (x ^ (y * 0x9e3779b97f4a7c15ULL)) + 0xbf58476d1ce4e5b9ULL;
    z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ULL;
    return z ^ (z >> 27);
}

__attribute__((noinline))
static BenchRec host_step_rec(BenchRec r) {
    __asm__ volatile("" : "+r"(r.a) : : "memory");
    BenchRec out;
    out.a = r.a + (r.b ^ 0x517cc1b727220a95ULL);
    out.b = (r.b * 6364136223846793005ULL) + r.c + 1ULL;
    out.c = r.c ^ (r.d >> 13) ^ (out.a << 7);
    out.d = r.d + (out.b >> 17) + 3ULL;
    return out;
}

__attribute__((noinline))
static uint64_t host_hash_str(char *s, size_t len, int heap, uint64_t seed) {
    __asm__ volatile("" : "+r"(s), "+r"(len) : : "memory");
    uint64_t h = seed ^ 0xcbf29ce484222325ULL;
    for (size_t i = 0; i < len; i++) {
        h ^= (uint64_t)(uint8_t)s[i];
        h *= 0x100000001b3ULL;
    }
    if (heap) free(s);
    return h;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    uint64_t iters = 300000ULL + extra * 5000ULL;

    BenchRec rec = {1ULL + extra, 0x9e3779b97f4a7c15ULL, 0x123456789abcdef0ULL, 7ULL};
    uint64_t acc = 0xdeadbeefcafebabeULL ^ extra;

    for (uint64_t i = 0; i < iters; i++) {
        uint64_t m = host_mix_u64(acc, i);
        rec = host_step_rec(rec);
        uint64_t next_acc = (m ^ rec.a) + rec.d;
        if ((i & 3ULL) == 0) {
            if ((i & 4ULL) == 0) {
                char buf[32];
                memcpy(buf, "evt:", 4);
                size_t n = 4 + fmt_u64(buf + 4, i % 997ULL);
                acc = host_hash_str(buf, n, 0, next_acc);
            } else {
                char *buf = (char *)malloc(64);
                if (!buf) abort();
                memcpy(buf, "payload:region=us-west-01,seq=", 30);
                size_t n = 30 + fmt_u64(buf + 30, i % 9973ULL);
                acc = host_hash_str(buf, n, 1, next_acc);
            }
        } else {
            acc = next_acc;
        }
    }

    printf("hosted_abi_loop=%llu:%llu:%llu:%llu:%llu\n",
           (unsigned long long)acc, (unsigned long long)rec.a,
           (unsigned long long)rec.b, (unsigned long long)rec.c,
           (unsigned long long)rec.d);
    return 0;
}
