#include <stdint.h>
#include <stdio.h>

static uint8_t sbox[256];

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

static void build_sbox(void) {
    for (int i = 0; i < 256; i++) {
        uint8_t b = gf_inv((uint8_t)i);
        sbox[i] = (uint8_t)(b ^ rotl8(b, 1) ^ rotl8(b, 2) ^ rotl8(b, 3) ^ rotl8(b, 4) ^ 0x63);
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

static inline uint32_t mix_col(uint8_t a0, uint8_t a1, uint8_t a2, uint8_t a3) {
    uint8_t t = (uint8_t)(a0 ^ a1 ^ a2 ^ a3);
    uint8_t r0 = (uint8_t)(a0 ^ t ^ xtime((uint8_t)(a0 ^ a1)));
    uint8_t r1 = (uint8_t)(a1 ^ t ^ xtime((uint8_t)(a1 ^ a2)));
    uint8_t r2 = (uint8_t)(a2 ^ t ^ xtime((uint8_t)(a2 ^ a3)));
    uint8_t r3 = (uint8_t)(a3 ^ t ^ xtime((uint8_t)(a3 ^ a0)));
    return ((uint32_t)r0 << 24) | ((uint32_t)r1 << 16) | ((uint32_t)r2 << 8) | (uint32_t)r3;
}

static void aes_encrypt_block(const uint32_t rk[44], uint32_t out[4],
                              uint32_t in0, uint32_t in1, uint32_t in2, uint32_t in3) {
    uint32_t w0 = in0 ^ rk[0];
    uint32_t w1 = in1 ^ rk[1];
    uint32_t w2 = in2 ^ rk[2];
    uint32_t w3 = in3 ^ rk[3];

    for (int r = 1; r <= 9; r++) {
        uint32_t c0 = mix_col(sbox[w0 >> 24], sbox[(w1 >> 16) & 0xff], sbox[(w2 >> 8) & 0xff], sbox[w3 & 0xff]);
        uint32_t c1 = mix_col(sbox[w1 >> 24], sbox[(w2 >> 16) & 0xff], sbox[(w3 >> 8) & 0xff], sbox[w0 & 0xff]);
        uint32_t c2 = mix_col(sbox[w2 >> 24], sbox[(w3 >> 16) & 0xff], sbox[(w0 >> 8) & 0xff], sbox[w1 & 0xff]);
        uint32_t c3 = mix_col(sbox[w3 >> 24], sbox[(w0 >> 16) & 0xff], sbox[(w1 >> 8) & 0xff], sbox[w2 & 0xff]);
        w0 = c0 ^ rk[r * 4];
        w1 = c1 ^ rk[r * 4 + 1];
        w2 = c2 ^ rk[r * 4 + 2];
        w3 = c3 ^ rk[r * 4 + 3];
    }

    out[0] = (((uint32_t)sbox[w0 >> 24] << 24) | ((uint32_t)sbox[(w1 >> 16) & 0xff] << 16) |
              ((uint32_t)sbox[(w2 >> 8) & 0xff] << 8) | (uint32_t)sbox[w3 & 0xff]) ^ rk[40];
    out[1] = (((uint32_t)sbox[w1 >> 24] << 24) | ((uint32_t)sbox[(w2 >> 16) & 0xff] << 16) |
              ((uint32_t)sbox[(w3 >> 8) & 0xff] << 8) | (uint32_t)sbox[w0 & 0xff]) ^ rk[41];
    out[2] = (((uint32_t)sbox[w2 >> 24] << 24) | ((uint32_t)sbox[(w3 >> 16) & 0xff] << 16) |
              ((uint32_t)sbox[(w0 >> 8) & 0xff] << 8) | (uint32_t)sbox[w1 & 0xff]) ^ rk[42];
    out[3] = (((uint32_t)sbox[w3 >> 24] << 24) | ((uint32_t)sbox[(w0 >> 16) & 0xff] << 16) |
              ((uint32_t)sbox[(w1 >> 8) & 0xff] << 8) | (uint32_t)sbox[w2 & 0xff]) ^ rk[43];
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t blocks = 400000 + extra * 5000;

    build_sbox();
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
        aes_encrypt_block(rk, ks, 0xf0f1f2f3U, 0xf4f5f6f7U, 0xf8f9fafbU, (uint32_t)b);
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
            aes_encrypt_block(rk, ks2, 0xf0f1f2f3U, 0xf4f5f6f7U, 0xf8f9fafbU, (uint32_t)b);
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
