#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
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

    uint64_t *vals = (uint64_t *)malloc(frame_elems * sizeof(uint64_t));
    size_t pos = 0;
    uint64_t decoded_total = 0, kept_total = 0, budget_sum = 0, crc_xor = 0;

    while (pos < slen) {
        size_t nvals = 0;
        uint64_t crc = 1469598103934665603ULL;
        while (pos < slen) {
            uint8_t tag = stream[pos++];
            if (tag == 0xFF) break;
            uint64_t val;
            if (tag < 128) {
                val = tag;
            } else {
                if (pos >= slen) break;
                val = (uint64_t)(tag & 0x7F) + ((uint64_t)stream[pos++] << 7);
            }
            vals[nvals++] = val;
            crc = (crc ^ val) * 1099511628211ULL;
        }
        decoded_total += nvals;
        crc_xor ^= crc;

        uint64_t sum = 0;
        for (size_t i = 0; i < nvals; i++) {
            uint64_t v = vals[i];
            if (v % 3 != 0) {
                if (sum + v > 2000000ULL) break;
                sum += v;
                kept_total++;
            }
        }
        budget_sum += sum;
    }

    printf("flag_loop_cow=%llu:%llu:%llu:%llu:%llu\n",
           (unsigned long long)n_frames,
           (unsigned long long)decoded_total,
           (unsigned long long)kept_total,
           (unsigned long long)budget_sum,
           (unsigned long long)crc_xor);
    free(vals);
    free(stream);
    return 0;
}
