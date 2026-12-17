#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#if defined(__aarch64__)
#include <arm_neon.h>
#elif defined(__x86_64__) && defined(__SHA__)
#include <immintrin.h>
#endif

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

static inline uint32_t rotr32(uint32_t x, unsigned n) {
    return (x >> n) | (x << (32 - n));
}

static const uint32_t SHA256_K[64] = {
    0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
    0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
    0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
    0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
    0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
    0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
    0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
    0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2
};

static inline uint32_t load_be32(const uint8_t *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | (uint32_t)p[3];
}

static inline void store_be32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v >> 24); p[1] = (uint8_t)(v >> 16);
    p[2] = (uint8_t)(v >> 8);  p[3] = (uint8_t)v;
}

static void sha256_compress(uint32_t h[8], const uint8_t blk[64]) {
#if defined(__aarch64__) && defined(__ARM_FEATURE_SHA2)
    uint32x4_t abcd0 = vld1q_u32(h);
    uint32x4_t efgh0 = vld1q_u32(h + 4);
    uint32x4_t abcd = abcd0;
    uint32x4_t efgh = efgh0;

    uint32x4_t m0 = vreinterpretq_u32_u8(vrev32q_u8(vld1q_u8(blk + 0)));
    uint32x4_t m1 = vreinterpretq_u32_u8(vrev32q_u8(vld1q_u8(blk + 16)));
    uint32x4_t m2 = vreinterpretq_u32_u8(vrev32q_u8(vld1q_u8(blk + 32)));
    uint32x4_t m3 = vreinterpretq_u32_u8(vrev32q_u8(vld1q_u8(blk + 48)));

#define SHA256_4R(IDX, M0, M1, M2, M3, SCHED) do { \
    uint32x4_t tmp = vaddq_u32((M0), vld1q_u32(SHA256_K + (IDX))); \
    uint32x4_t saved = abcd; \
    abcd = vsha256hq_u32(abcd, efgh, tmp); \
    efgh = vsha256h2q_u32(efgh, saved, tmp); \
    if (SCHED) { (M0) = vsha256su1q_u32(vsha256su0q_u32((M0), (M1)), (M2), (M3)); } \
} while (0)

    SHA256_4R(0,  m0, m1, m2, m3, 1);
    SHA256_4R(4,  m1, m2, m3, m0, 1);
    SHA256_4R(8,  m2, m3, m0, m1, 1);
    SHA256_4R(12, m3, m0, m1, m2, 1);
    SHA256_4R(16, m0, m1, m2, m3, 1);
    SHA256_4R(20, m1, m2, m3, m0, 1);
    SHA256_4R(24, m2, m3, m0, m1, 1);
    SHA256_4R(28, m3, m0, m1, m2, 1);
    SHA256_4R(32, m0, m1, m2, m3, 1);
    SHA256_4R(36, m1, m2, m3, m0, 1);
    SHA256_4R(40, m2, m3, m0, m1, 1);
    SHA256_4R(44, m3, m0, m1, m2, 1);
    SHA256_4R(48, m0, m1, m2, m3, 0);
    SHA256_4R(52, m1, m2, m3, m0, 0);
    SHA256_4R(56, m2, m3, m0, m1, 0);
    SHA256_4R(60, m3, m0, m1, m2, 0);
#undef SHA256_4R

    vst1q_u32(h, vaddq_u32(abcd, abcd0));
    vst1q_u32(h + 4, vaddq_u32(efgh, efgh0));
#else
    uint32_t w[64];
    for (int i = 0; i < 16; i++) w[i] = load_be32(blk + 4 * i);
    for (int i = 16; i < 64; i++) {
        uint32_t s0 = rotr32(w[i-15], 7) ^ rotr32(w[i-15], 18) ^ (w[i-15] >> 3);
        uint32_t s1 = rotr32(w[i-2], 17) ^ rotr32(w[i-2], 19) ^ (w[i-2] >> 10);
        w[i] = w[i-16] + s0 + w[i-7] + s1;
    }
    uint32_t a=h[0], b=h[1], c=h[2], d=h[3], e=h[4], f=h[5], g=h[6], hh=h[7];
    for (int i = 0; i < 64; i++) {
        uint32_t t1 = hh + (rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25)) + ((e & f) ^ ((~e) & g)) + SHA256_K[i] + w[i];
        uint32_t t2 = (rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22)) + ((a & b) ^ (a & c) ^ (b & c));
        hh = g; g = f; f = e; e = d + t1; d = c; c = b; b = a; a = t1 + t2;
    }
    h[0]+=a; h[1]+=b; h[2]+=c; h[3]+=d; h[4]+=e; h[5]+=f; h[6]+=g; h[7]+=hh;
#endif
}

static void sha256_one_shot(const uint8_t *data, size_t len, uint8_t out[32]) {
    uint32_t h[8] = {
        0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,
        0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19
    };
    size_t pos = 0;
    while (pos + 64 <= len) { sha256_compress(h, data + pos); pos += 64; }
    uint8_t tail[128] = {0};
    size_t rem = len - pos;
    if (rem) memcpy(tail, data + pos, rem);
    tail[rem] = 0x80;
    size_t pad_len = (rem < 56) ? 64 : 128;
    uint64_t bits = (uint64_t)len * 8ULL;
    for (int i = 0; i < 8; i++) tail[pad_len - 8 + i] = (uint8_t)(bits >> (56 - 8 * i));
    sha256_compress(h, tail);
    if (pad_len == 128) sha256_compress(h, tail + 64);
    for (int i = 0; i < 8; i++) store_be32(out + 4 * i, h[i]);
}

static const uint32_t B3_IV[8] = {
    0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
    0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19
};

static const uint8_t B3_SCHED[7][16] = {
    {0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15},
    {2,6,3,10,7,0,4,13,1,11,12,5,9,14,15,8},
    {3,4,10,12,13,2,7,14,6,5,9,0,11,15,8,1},
    {10,7,12,9,14,3,13,15,4,0,11,2,5,8,1,6},
    {12,13,9,11,15,10,14,8,7,2,5,3,0,1,6,4},
    {9,14,11,5,8,12,15,1,13,3,0,10,2,6,4,7},
    {11,15,5,0,1,9,8,6,14,10,2,12,3,4,7,13}
};

#if defined(__aarch64__)
static inline uint32x4_t neon_rotr16(uint32x4_t x) {
    return vreinterpretq_u32_u16(vrev32q_u16(vreinterpretq_u16_u32(x)));
}
static inline uint32x4_t neon_rotr12(uint32x4_t x) {
    return vsriq_n_u32(vshlq_n_u32(x, 20), x, 12);
}
static inline uint32x4_t neon_rotr8(uint32x4_t x) {
    static const uint8_t tbl[16] = {1,2,3,0, 5,6,7,4, 9,10,11,8, 13,14,15,12};
    return vreinterpretq_u32_u8(vqtbl1q_u8(vreinterpretq_u8_u32(x), vld1q_u8(tbl)));
}
static inline uint32x4_t neon_rotr7(uint32x4_t x) {
    return vsriq_n_u32(vshlq_n_u32(x, 25), x, 7);
}
static inline void b3_g4(uint32x4_t *r0, uint32x4_t *r1, uint32x4_t *r2, uint32x4_t *r3,
                         uint32x4_t mx, uint32x4_t my) {
    *r0 = vaddq_u32(vaddq_u32(*r0, *r1), mx);
    *r3 = neon_rotr16(veorq_u32(*r3, *r0));
    *r2 = vaddq_u32(*r2, *r3);
    *r1 = neon_rotr12(veorq_u32(*r1, *r2));
    *r0 = vaddq_u32(vaddq_u32(*r0, *r1), my);
    *r3 = neon_rotr8(veorq_u32(*r3, *r0));
    *r2 = vaddq_u32(*r2, *r3);
    *r1 = neon_rotr7(veorq_u32(*r1, *r2));
}
#endif

static void b3_compress(const uint32_t cv[8], const uint8_t blk[64], uint32_t blen, uint64_t counter, uint32_t flags, uint32_t out[16]) {
    uint32_t m[16];
    memcpy(m, blk, 64);
#if defined(__aarch64__)
    uint32x4_t r0 = vld1q_u32(cv);
    uint32x4_t r1 = vld1q_u32(cv + 4);
    uint32x4_t r2 = vld1q_u32(B3_IV);
    uint32_t r3_init[4] = {(uint32_t)counter, (uint32_t)(counter >> 32), blen, flags};
    uint32x4_t r3 = vld1q_u32(r3_init);

    for (int r = 0; r < 7; r++) {
        const uint8_t *p = B3_SCHED[r];
        uint32_t cx[4] = {m[p[0]], m[p[2]], m[p[4]], m[p[6]]};
        uint32_t cy[4] = {m[p[1]], m[p[3]], m[p[5]], m[p[7]]};
        b3_g4(&r0, &r1, &r2, &r3, vld1q_u32(cx), vld1q_u32(cy));

        r1 = vextq_u32(r1, r1, 1);
        r2 = vextq_u32(r2, r2, 2);
        r3 = vextq_u32(r3, r3, 3);

        uint32_t dx[4] = {m[p[8]], m[p[10]], m[p[12]], m[p[14]]};
        uint32_t dy[4] = {m[p[9]], m[p[11]], m[p[13]], m[p[15]]};
        b3_g4(&r0, &r1, &r2, &r3, vld1q_u32(dx), vld1q_u32(dy));

        r1 = vextq_u32(r1, r1, 3);
        r2 = vextq_u32(r2, r2, 2);
        r3 = vextq_u32(r3, r3, 1);
    }
    uint32x4_t cv0 = vld1q_u32(cv);
    uint32x4_t cv1 = vld1q_u32(cv + 4);
    vst1q_u32(out + 0, veorq_u32(r0, r2));
    vst1q_u32(out + 4, veorq_u32(r1, r3));
    vst1q_u32(out + 8, veorq_u32(r2, cv0));
    vst1q_u32(out + 12, veorq_u32(r3, cv1));
#else
#define B3_G(s, a, b, c, d, x, y) do { \
    s[a] = s[a] + s[b] + (x); s[d] = rotr32(s[d] ^ s[a], 16); \
    s[c] = s[c] + s[d];       s[b] = rotr32(s[b] ^ s[c], 12); \
    s[a] = s[a] + s[b] + (y); s[d] = rotr32(s[d] ^ s[a], 8);  \
    s[c] = s[c] + s[d];       s[b] = rotr32(s[b] ^ s[c], 7);  \
} while (0)
    uint32_t s[16] = {
        cv[0], cv[1], cv[2], cv[3], cv[4], cv[5], cv[6], cv[7],
        B3_IV[0], B3_IV[1], B3_IV[2], B3_IV[3],
        (uint32_t)counter, (uint32_t)(counter >> 32), blen, flags
    };
    for (int r = 0; r < 7; r++) {
        const uint8_t *p = B3_SCHED[r];
        B3_G(s, 0,4, 8,12, m[p[0]], m[p[1]]);   B3_G(s, 1,5, 9,13, m[p[2]], m[p[3]]);
        B3_G(s, 2,6,10,14, m[p[4]], m[p[5]]);   B3_G(s, 3,7,11,15, m[p[6]], m[p[7]]);
        B3_G(s, 0,5,10,15, m[p[8]], m[p[9]]);   B3_G(s, 1,6,11,12, m[p[10]], m[p[11]]);
        B3_G(s, 2,7, 8,13, m[p[12]], m[p[13]]); B3_G(s, 3,4, 9,14, m[p[14]], m[p[15]]);
    }
    for (int i = 0; i < 8; i++) { out[i] = s[i] ^ s[i + 8]; out[i + 8] = s[i + 8] ^ cv[i]; }
#undef B3_G
#endif
}

static void blake3_hash_128(const uint8_t blk[128], uint8_t out[32]) {
    uint32_t w[16];
    b3_compress(B3_IV, blk, 64, 0, 1u, w);
    b3_compress(w, blk + 64, 64, 0, 2u | 8u, w);
    memcpy(out, w, 32);
}

static void blake3_hash_roots(const uint8_t *data, size_t len, uint8_t out[32]) {
    uint32_t cv[8], w[16];
    if (len <= 1024) {
        memcpy(cv, B3_IV, 32);
        for (size_t p = 0; p < len; p += 64) {
            uint8_t blk[64] = {0};
            size_t take = len - p > 64 ? 64 : len - p;
            memcpy(blk, data + p, take);
            uint32_t fl = (p == 0 ? 1u : 0u) | (p + take == len ? (2u | 8u) : 0u);
            b3_compress(cv, blk, (uint32_t)take, 0, fl, w);
            memcpy(cv, w, 32);
        }
        memcpy(out, w, 32);
    } else {
        uint32_t cv0[8], cv1[8];
        memcpy(cv0, B3_IV, 32);
        for (size_t p = 0; p < 1024; p += 64) {
            b3_compress(cv0, data + p, 64, 0, (p == 0 ? 1u : 0u) | (p + 64 == 1024 ? 2u : 0u), w);
            memcpy(cv0, w, 32);
        }
        memcpy(cv1, B3_IV, 32);
        for (size_t p = 1024; p < len; p += 64) {
            uint8_t blk[64] = {0};
            size_t take = (len - p > 64) ? 64 : (len - p);
            memcpy(blk, data + p, take);
            uint32_t fl = (p == 1024 ? 1u : 0u) | (p + take == len ? 2u : 0u);
            b3_compress(cv1, blk, (uint32_t)take, 1, fl, w);
            memcpy(cv1, w, 32);
        }
        uint8_t parent[64];
        memcpy(parent, cv0, 32);
        memcpy(parent + 32, cv1, 32);
        b3_compress(B3_IV, parent, 64, 0, 4u | 8u, w);
        memcpy(out, w, 32);
    }
}

static void to_hex(const uint8_t d[32], char hex[65]) {
    static const char *H = "0123456789abcdef";
    for (int i = 0; i < 32; i++) { hex[2*i] = H[d[i] >> 4]; hex[2*i+1] = H[d[i] & 15]; }
    hex[64] = '\0';
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n_leaves = 1024;
    const uint64_t rounds = 20ULL + extra;

    uint8_t roots[2048];
    uint8_t (*cur_lvl)[64] = (uint8_t (*)[64])malloc(n_leaves * 64);
    uint8_t (*cur32)[32] = (uint8_t (*)[32])malloc(n_leaves * 32);

    for (uint64_t r = 0; r < rounds; r++) {
        for (size_t i = 0; i < n_leaves; i++) {
            uint64_t s = 0x13572468ace0bdf1ULL + r * 1000003ULL + (uint64_t)i * 7919ULL + extra * 131ULL;
            uint8_t blk[128];
            for (int k = 0; k < 128; k++) { s = lcg_next(s); blk[k] = (uint8_t)(s >> 40); }
            sha256_one_shot(blk, 128, cur_lvl[i]);
            blake3_hash_128(blk, cur_lvl[i] + 32);
        }
        size_t n = n_leaves / 2;
        for (size_t i = 0; i < n; i++) {
            sha256_one_shot(cur_lvl[2 * i], 128, cur32[i]);
        }
        while (n > 1) {
            size_t half = n / 2;
            for (size_t i = 0; i < half; i++) {
                sha256_one_shot(cur32[2 * i], 64, cur32[i]);
            }
            n = half;
        }
        memcpy(roots + r * 32, cur32[0], 32);
    }

    uint8_t f_sha[32], f_b3[32];
    sha256_one_shot(roots, (size_t)(rounds * 32), f_sha);
    blake3_hash_roots(roots, (size_t)(rounds * 32), f_b3);

    char hs[65], hb[65];
    to_hex(f_sha, hs);
    to_hex(f_b3, hb);
    printf("crypto_merkle=%llu:%s:%s\n", (unsigned long long)rounds, hs, hb);

    free(cur_lvl); free(cur32);
    return 0;
}
