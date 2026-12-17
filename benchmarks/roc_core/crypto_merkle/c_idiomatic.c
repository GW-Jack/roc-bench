#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

static inline uint32_t rotr32(uint32_t x, unsigned n) {
    return (x >> n) | (x << (32 - n));
}

// --- Standard FIPS 180-4 SHA-256 ---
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

typedef struct {
    uint32_t h[8];
    uint8_t buf[64];
    size_t blen;
    uint64_t total;
} Sha256;

static void sha256_init(Sha256 *c) {
    c->h[0]=0x6a09e667; c->h[1]=0xbb67ae85; c->h[2]=0x3c6ef372; c->h[3]=0xa54ff53a;
    c->h[4]=0x510e527f; c->h[5]=0x9b05688c; c->h[6]=0x1f83d9ab; c->h[7]=0x5be0cd19;
    c->blen = 0; c->total = 0;
}

static void sha256_block(Sha256 *c, const uint8_t blk[64]) {
    uint32_t w[64];
    for (int i = 0; i < 16; i++) {
        w[i] = ((uint32_t)blk[4*i] << 24) | ((uint32_t)blk[4*i+1] << 16) |
               ((uint32_t)blk[4*i+2] << 8) | (uint32_t)blk[4*i+3];
    }
    for (int i = 16; i < 64; i++) {
        uint32_t s0 = rotr32(w[i-15], 7) ^ rotr32(w[i-15], 18) ^ (w[i-15] >> 3);
        uint32_t s1 = rotr32(w[i-2], 17) ^ rotr32(w[i-2], 19) ^ (w[i-2] >> 10);
        w[i] = w[i-16] + s0 + w[i-7] + s1;
    }
    uint32_t a=c->h[0], b=c->h[1], cc=c->h[2], d=c->h[3], e=c->h[4], f=c->h[5], g=c->h[6], h=c->h[7];
    for (int i = 0; i < 64; i++) {
        uint32_t S1 = rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25);
        uint32_t ch = (e & f) ^ ((~e) & g);
        uint32_t t1 = h + S1 + ch + SHA256_K[i] + w[i];
        uint32_t S0 = rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22);
        uint32_t maj = (a & b) ^ (a & cc) ^ (b & cc);
        uint32_t t2 = S0 + maj;
        h = g; g = f; f = e; e = d + t1; d = cc; cc = b; b = a; a = t1 + t2;
    }
    c->h[0]+=a; c->h[1]+=b; c->h[2]+=cc; c->h[3]+=d;
    c->h[4]+=e; c->h[5]+=f; c->h[6]+=g; c->h[7]+=h;
}

static void sha256_update(Sha256 *c, const uint8_t *data, size_t len) {
    c->total += len;
    while (len > 0) {
        size_t take = 64 - c->blen;
        if (take > len) take = len;
        memcpy(c->buf + c->blen, data, take);
        c->blen += take; data += take; len -= take;
        if (c->blen == 64) { sha256_block(c, c->buf); c->blen = 0; }
    }
}

static void sha256_final(Sha256 *c, uint8_t out[32]) {
    uint64_t bits = c->total * 8ULL;
    uint8_t pad = 0x80;
    sha256_update(c, &pad, 1);
    uint8_t zero = 0;
    while (c->blen != 56) sha256_update(c, &zero, 1);
    uint8_t lb[8];
    for (int i = 0; i < 8; i++) lb[i] = (uint8_t)(bits >> (56 - 8 * i));
    sha256_update(c, lb, 8);
    for (int i = 0; i < 8; i++) {
        out[4*i]   = (uint8_t)(c->h[i] >> 24);
        out[4*i+1] = (uint8_t)(c->h[i] >> 16);
        out[4*i+2] = (uint8_t)(c->h[i] >> 8);
        out[4*i+3] = (uint8_t)(c->h[i]);
    }
}

// --- Standard BLAKE3 (single-chunk <= 1024 bytes, covers both 128B leaves and <=1024B root stream) ---
static const uint32_t B3_IV[8] = {
    0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
    0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19
};
static const uint8_t B3_PERM[16] = {2,6,3,10,7,0,4,13,1,11,12,5,9,14,15,8};

static inline void b3_g(uint32_t st[16], int a, int b, int c, int d, uint32_t mx, uint32_t my) {
    st[a] = st[a] + st[b] + mx; st[d] = rotr32(st[d] ^ st[a], 16);
    st[c] = st[c] + st[d];      st[b] = rotr32(st[b] ^ st[c], 12);
    st[a] = st[a] + st[b] + my; st[d] = rotr32(st[d] ^ st[a], 8);
    st[c] = st[c] + st[d];      st[b] = rotr32(st[b] ^ st[c], 7);
}

static void b3_compress(const uint32_t cv[8], const uint8_t blk[64], uint32_t blen, uint64_t counter, uint32_t flags, uint32_t out[16]) {
    uint32_t m[16];
    for (int i = 0; i < 16; i++) {
        m[i] = (uint32_t)blk[4*i] | ((uint32_t)blk[4*i+1] << 8) |
               ((uint32_t)blk[4*i+2] << 16) | ((uint32_t)blk[4*i+3] << 24);
    }
    uint32_t st[16] = {
        cv[0], cv[1], cv[2], cv[3], cv[4], cv[5], cv[6], cv[7],
        B3_IV[0], B3_IV[1], B3_IV[2], B3_IV[3],
        (uint32_t)counter, (uint32_t)(counter >> 32), blen, flags
    };
    for (int r = 0; r < 7; r++) {
        b3_g(st, 0,4, 8,12, m[0], m[1]); b3_g(st, 1,5, 9,13, m[2], m[3]);
        b3_g(st, 2,6,10,14, m[4], m[5]); b3_g(st, 3,7,11,15, m[6], m[7]);
        b3_g(st, 0,5,10,15, m[8], m[9]); b3_g(st, 1,6,11,12, m[10], m[11]);
        b3_g(st, 2,7, 8,13, m[12], m[13]); b3_g(st, 3,4, 9,14, m[14], m[15]);
        if (r < 6) {
            uint32_t tmp[16];
            for (int i = 0; i < 16; i++) tmp[i] = m[B3_PERM[i]];
            memcpy(m, tmp, sizeof(m));
        }
    }
    for (int i = 0; i < 8; i++) { st[i] ^= st[i + 8]; st[i + 8] ^= cv[i]; }
    memcpy(out, st, sizeof(st));
}

static void blake3_hash_le1024(const uint8_t *data, size_t len, uint8_t out[32]) {
    uint32_t cv[8];
    memcpy(cv, B3_IV, sizeof(cv));
    size_t pos = 0;
    uint32_t blk_idx = 0;
    uint32_t words[16];
    do {
        uint8_t blk[64] = {0};
        size_t take = (len - pos > 64) ? 64 : (len - pos);
        if (take > 0) memcpy(blk, data + pos, take);
        pos += take;
        uint32_t flags = 0;
        if (blk_idx == 0) flags |= 1u; // CHUNK_START
        if (pos == len) flags |= (2u | 8u); // CHUNK_END | ROOT
        b3_compress(cv, blk, (uint32_t)take, 0, flags, words);
        memcpy(cv, words, sizeof(cv));
        blk_idx++;
    } while (pos < len);
    for (int i = 0; i < 8; i++) {
        out[4*i]   = (uint8_t)(words[i]);
        out[4*i+1] = (uint8_t)(words[i] >> 8);
        out[4*i+2] = (uint8_t)(words[i] >> 16);
        out[4*i+3] = (uint8_t)(words[i] >> 24);
    }
}

static void to_hex(const uint8_t d[32], char hex[65]) {
    static const char *H = "0123456789abcdef";
    for (int i = 0; i < 32; i++) {
        hex[2*i] = H[d[i] >> 4];
        hex[2*i+1] = H[d[i] & 15];
    }
    hex[64] = '\0';
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n_leaves = 1024;
    const uint64_t rounds = 20ULL + extra;

    Sha256 stream_sha;
    sha256_init(&stream_sha);
    uint8_t b3_roots[2048];
    size_t b3_len = 0;

    uint8_t (*cur_lvl)[64] = (uint8_t (*)[64])malloc(n_leaves * 64);
    uint8_t (*nxt_lvl)[32] = (uint8_t (*)[32])malloc(n_leaves * 32);
    uint8_t (*cur32)[32] = (uint8_t (*)[32])malloc(n_leaves * 32);

    for (uint64_t r = 0; r < rounds; r++) {
        for (size_t i = 0; i < n_leaves; i++) {
            uint64_t s = 0x13572468ace0bdf1ULL + r * 1000003ULL + (uint64_t)i * 7919ULL + extra * 131ULL;
            uint8_t blk[128];
            for (int k = 0; k < 128; k++) { s = lcg_next(s); blk[k] = (uint8_t)(s >> 40); }
            Sha256 sh; sha256_init(&sh); sha256_update(&sh, blk, 128); sha256_final(&sh, cur_lvl[i]);
            blake3_hash_le1024(blk, 128, cur_lvl[i] + 32);
        }
        // Level 0: combine 64B leaves -> 32B nodes
        size_t n = n_leaves / 2;
        for (size_t i = 0; i < n; i++) {
            Sha256 sh; sha256_init(&sh);
            sha256_update(&sh, cur_lvl[2*i], 64);
            sha256_update(&sh, cur_lvl[2*i + 1], 64);
            sha256_final(&sh, cur32[i]);
        }
        while (n > 1) {
            size_t half = n / 2;
            for (size_t i = 0; i < half; i++) {
                Sha256 sh; sha256_init(&sh);
                sha256_update(&sh, cur32[2*i], 32);
                sha256_update(&sh, cur32[2*i + 1], 32);
                sha256_final(&sh, nxt_lvl[i]);
            }
            memcpy(cur32, nxt_lvl, half * 32);
            n = half;
        }
        sha256_update(&stream_sha, cur32[0], 32);
        memcpy(b3_roots + b3_len, cur32[0], 32);
        b3_len += 32;
    }

    uint8_t f_sha[32], f_b3[32];
    sha256_final(&stream_sha, f_sha);
    // b3_len is (20+extra)*32 <= 1376 bytes (fits in b3_roots[2048]); handle 2-chunk BLAKE3 when > 1024
    if (b3_len <= 1024) {
        blake3_hash_le1024(b3_roots, b3_len, f_b3);
    } else {
        // 2-chunk BLAKE3 parent merge (reached when rounds > 32, i.e., extra > 12)
        uint32_t cv0[8], cv1[8], words[16];
        memcpy(cv0, B3_IV, sizeof(cv0));
        for (size_t p = 0; p < 1024; p += 64) {
            uint32_t fl = (p == 0 ? 1u : 0u) | (p + 64 == 1024 ? 2u : 0u);
            b3_compress(cv0, b3_roots + p, 64, 0, fl, words);
            memcpy(cv0, words, sizeof(cv0));
        }
        memcpy(cv1, B3_IV, sizeof(cv1));
        for (size_t p = 1024; p < b3_len; p += 64) {
            uint8_t blk[64] = {0};
            size_t take = (b3_len - p > 64) ? 64 : (b3_len - p);
            memcpy(blk, b3_roots + p, take);
            uint32_t fl = (p == 1024 ? 1u : 0u) | (p + take == b3_len ? 2u : 0u);
            b3_compress(cv1, blk, (uint32_t)take, 1, fl, words);
            memcpy(cv1, words, sizeof(cv1));
        }
        uint8_t parent[64];
        for (int i = 0; i < 8; i++) {
            parent[4*i] = (uint8_t)cv0[i]; parent[4*i+1] = (uint8_t)(cv0[i]>>8);
            parent[4*i+2] = (uint8_t)(cv0[i]>>16); parent[4*i+3] = (uint8_t)(cv0[i]>>24);
            parent[32+4*i] = (uint8_t)cv1[i]; parent[32+4*i+1] = (uint8_t)(cv1[i]>>8);
            parent[32+4*i+2] = (uint8_t)(cv1[i]>>16); parent[32+4*i+3] = (uint8_t)(cv1[i]>>24);
        }
        b3_compress(B3_IV, parent, 64, 0, 4u | 8u, words);
        for (int i = 0; i < 8; i++) {
            f_b3[4*i] = (uint8_t)words[i]; f_b3[4*i+1] = (uint8_t)(words[i]>>8);
            f_b3[4*i+2] = (uint8_t)(words[i]>>16); f_b3[4*i+3] = (uint8_t)(words[i]>>24);
        }
    }

    char hs[65], hb[65];
    to_hex(f_sha, hs);
    to_hex(f_b3, hb);
    printf("crypto_merkle=%llu:%s:%s\n", (unsigned long long)rounds, hs, hb);

    free(cur_lvl); free(nxt_lvl); free(cur32);
    return 0;
}
