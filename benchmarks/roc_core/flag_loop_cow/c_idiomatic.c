#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

typedef struct {
    uint64_t *data;
    size_t len;
    size_t cap;
} U64Vec;

static void vec_push(U64Vec *v, uint64_t x) {
    if (v->len == v->cap) {
        size_t nc = v->cap ? v->cap * 2 : 256;
        v->data = (uint64_t *)realloc(v->data, nc * sizeof(uint64_t));
        v->cap = nc;
    }
    v->data[v->len++] = x;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t n_frames = 900ULL + extra * 30ULL;
    const uint64_t frame_elems = 1800ULL;

    size_t cap = (size_t)(n_frames * (frame_elems * 2 + 1));
    uint8_t *stream = (uint8_t *)malloc(cap);
    size_t slen = 0;

    uint64_t rng = 0xabcdef0123456789ULL + extra * 8191ULL;
    for (uint64_t f = 0; f < n_frames; f++) {
        for (uint64_t k = 0; k < frame_elems; k++) {
            rng = lcg_next(rng);
            uint8_t b0 = (uint8_t)((rng >> 24) % 254ULL);
            stream[slen++] = b0;
            if (b0 >= 128) {
                stream[slen++] = (uint8_t)((rng >> 32) % 255ULL);
            }
        }
        stream[slen++] = 0xFF;
    }

    size_t pos = 0;
    uint64_t decoded_total = 0, kept_total = 0, budget_sum = 0, crc_xor = 0;

    while (pos < slen) {
        U64Vec out = {NULL, 0, 0};
        uint64_t crc = 1469598103934665603ULL;
        bool done = false;
        while (!done) {
            if (pos >= slen) {
                done = true;
            } else {
                uint8_t tag = stream[pos++];
                if (tag == 0xFF) {
                    done = true;
                } else if (tag < 128) {
                    uint64_t val = tag;
                    vec_push(&out, val);
                    crc = (crc ^ val) * 1099511628211ULL;
                } else if (pos >= slen) {
                    done = true;
                } else {
                    uint64_t lo = tag & 0x7F;
                    uint64_t hi = stream[pos++];
                    uint64_t val = lo + (hi << 7);
                    vec_push(&out, val);
                    crc = (crc ^ val) * 1099511628211ULL;
                }
            }
        }
        decoded_total += out.len;
        crc_xor ^= crc;

        U64Vec kept = {NULL, 0, 0};
        uint64_t sum = 0;
        for (size_t i = 0; i < out.len; i++) {
            uint64_t v = out.data[i];
            if (v % 3 != 0) {
                if (sum + v > 2000000ULL) break;
                sum += v;
                vec_push(&kept, v);
            }
        }
        kept_total += kept.len;
        budget_sum += sum;
        free(out.data);
        free(kept.data);
    }

    printf("flag_loop_cow=%llu:%llu:%llu:%llu:%llu\n",
           (unsigned long long)n_frames,
           (unsigned long long)decoded_total,
           (unsigned long long)kept_total,
           (unsigned long long)budget_sum,
           (unsigned long long)crc_xor);
    free(stream);
    return 0;
}
