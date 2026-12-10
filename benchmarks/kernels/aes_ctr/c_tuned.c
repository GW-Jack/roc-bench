#include <stdint.h>
#include <stdio.h>

static uint8_t sbox[256];
static uint32_t Te0[256], Te1[256], Te2[256], Te3[256];

static inline uint8_t xtime(uint8_t x) {
    return (uint8_t)((x << 1) ^ ((x & 0x80) ? 0x1b : 0x00));
}

static uint8_t gf_mul(uint8_t a, uint8_t b) {
    uint8_t p = 0;
    for (int i = 0; i < 8; i++) {
        if (b & 1) p ^= a;
        a = xtime(a);
        b >>= 1;
    }
    return p;
}

static uint8_t gf_inv(uint8_t a) {
    if (a == 0) return 0;
    uint8_t res = 1, base = a;
    for (unsigned exp = 254; exp > 0; exp >>= 1) {
        if (exp & 1) res = gf_mul(res, base);
        base = gf_mul(base, base);
    }
    return res;
}

static inline uint8_t rotl8(uint8_t x, unsigned s) {
    return (uint8_t)((x << s) | (x >> (8 - s)));
}

static void build_tables(void) {
    for (int i = 0; i < 256; i++) {
        uint8_t b = gf_inv((uint8_t)i);
        uint8_t s = (uint8_t)(b ^ rotl8(b, 1) ^ rotl8(b, 2) ^ rotl8(b, 3) ^ rotl8(b, 4) ^ 0x63);
        sbox[i] = s;
        uint8_t s2 = xtime(s);
        uint8_t s3 = (uint8_t)(s2 ^ s);
        uint32_t t0 = ((uint32_t)s2 << 24) | ((uint32_t)s << 16) | ((uint32_t)s << 8) | (uint32_t)s3;
        Te0[i] = t0;
        Te1[i] = (t0 >> 8) | (t0 << 24);
        Te2[i] = (t0 >> 16) | (t0 << 16);
        Te3[i] = (t0 >> 24) | (t0 << 8);
    }
}

static inline uint32_t sub_word(uint32_t w) {
    return ((uint32_t)sbox[(w >> 24) & 0xff] << 24) |
           ((uint32_t)sbox[(w >> 16) & 0xff] << 16) |
           ((uint32_t)sbox[(w >> 8) & 0xff] << 8) |
           ((uint32_t)sbox[w & 0xff]);
}

static inline uint32_t rot_word(uint32_t w) {
    return (w << 8) | (w >> 24);
}

static void expand_key(uint32_t rk[44], uint32_t k0, uint32_t k1, uint32_t k2, uint32_t k3) {
    rk[0] = k0; rk[1] = k1; rk[2] = k2; rk[3] = k3;
    uint8_t rcon = 1;
    for (int i = 4; i < 44; i++) {
        uint32_t tmp = rk[i - 1];
        if (i % 4 == 0) {
            tmp = sub_word(rot_word(tmp)) ^ ((uint32_t)rcon << 24);
            rcon = xtime(rcon);
        }
        rk[i] = rk[i - 4] ^ tmp;
    }
}

static inline void aes_encrypt_ttable(const uint32_t * restrict rk, uint32_t * restrict out,
                                      uint32_t in0, uint32_t in1, uint32_t in2, uint32_t in3) {
    uint32_t s0 = in0 ^ rk[0];
    uint32_t s1 = in1 ^ rk[1];
    uint32_t s2 = in2 ^ rk[2];
    uint32_t s3 = in3 ^ rk[3];
    uint32_t t0, t1, t2, t3;

    for (int r = 1; r <= 9; r++) {
        t0 = Te0[s0 >> 24] ^ Te1[(s1 >> 16) & 0xff] ^ Te2[(s2 >> 8) & 0xff] ^ Te3[s3 & 0xff] ^ rk[r * 4];
        t1 = Te0[s1 >> 24] ^ Te1[(s2 >> 16) & 0xff] ^ Te2[(s3 >> 8) & 0xff] ^ Te3[s0 & 0xff] ^ rk[r * 4 + 1];
        t2 = Te0[s2 >> 24] ^ Te1[(s3 >> 16) & 0xff] ^ Te2[(s0 >> 8) & 0xff] ^ Te3[s1 & 0xff] ^ rk[r * 4 + 2];
        t3 = Te0[s3 >> 24] ^ Te1[(s0 >> 16) & 0xff] ^ Te2[(s1 >> 8) & 0xff] ^ Te3[s2 & 0xff] ^ rk[r * 4 + 3];
        s0 = t0; s1 = t1; s2 = t2; s3 = t3;
    }

    out[0] = (((uint32_t)sbox[s0 >> 24] << 24) | ((uint32_t)sbox[(s1 >> 16) & 0xff] << 16) |
              ((uint32_t)sbox[(s2 >> 8) & 0xff] << 8) | (uint32_t)sbox[s3 & 0xff]) ^ rk[40];
    out[1] = (((uint32_t)sbox[s1 >> 24] << 24) | ((uint32_t)sbox[(s2 >> 16) & 0xff] << 16) |
              ((uint32_t)sbox[(s3 >> 8) & 0xff] << 8) | (uint32_t)sbox[s0 & 0xff]) ^ rk[41];
    out[2] = (((uint32_t)sbox[s2 >> 24] << 24) | ((uint32_t)sbox[(s3 >> 16) & 0xff] << 16) |
              ((uint32_t)sbox[(s0 >> 8) & 0xff] << 8) | (uint32_t)sbox[s1 & 0xff]) ^ rk[42];
    out[3] = (((uint32_t)sbox[s3 >> 24] << 24) | ((uint32_t)sbox[(s0 >> 16) & 0xff] << 16) |
              ((uint32_t)sbox[(s1 >> 8) & 0xff] << 8) | (uint32_t)sbox[s2 & 0xff]) ^ rk[43];
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t blocks = 400000 + extra * 5000;

    build_tables();
    uint32_t rk[44];
    expand_key(rk, 0x2b7e1516U, 0x28aed2a6U, 0xabf71588U, 0x09cf4f3cU);

    uint64_t chk = 0;
    uint64_t matched = 0;
    for (uint64_t b = 0; b < blocks; b++) {
        uint32_t p0 = (uint32_t)(b * 2654435761ULL);
        uint32_t p1 = (uint32_t)((b + 1) * 2246822519ULL);
        uint32_t p2 = (uint32_t)((b + 2) * 3266489917ULL);
        uint32_t p3 = (uint32_t)((b + 3) * 668265263ULL);

        uint32_t ks[4];
        aes_encrypt_ttable(rk, ks, 0xf0f1f2f3U, 0xf4f5f6f7U, 0xf8f9fafbU, (uint32_t)b);
        uint32_t c0 = p0 ^ ks[0];
        uint32_t c1 = p1 ^ ks[1];
        uint32_t c2 = p2 ^ ks[2];
        uint32_t c3 = p3 ^ ks[3];

        chk = chk * 131ULL + c0;
        chk = chk * 131ULL + c1;
        chk = chk * 131ULL + c2;
        chk = chk * 131ULL + c3;

        if ((b & 15ULL) == 0) {
            uint32_t ks2[4];
            aes_encrypt_ttable(rk, ks2, 0xf0f1f2f3U, 0xf4f5f6f7U, 0xf8f9fafbU, (uint32_t)b);
            if ((c0 ^ ks2[0]) == p0 && (c1 ^ ks2[1]) == p1 &&
                (c2 ^ ks2[2]) == p2 && (c3 ^ ks2[3]) == p3) {
                matched++;
            }
        }
    }

    printf("aes_ctr=%llu:%llu:%llu\n",
           (unsigned long long)blocks,
           (unsigned long long)matched,
           (unsigned long long)chk);
    return 0;
}
