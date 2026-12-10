#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

static const size_t SIZE_CLASS[6] = {16, 48, 128, 512, 2048, 4096};

typedef struct {
    uint8_t *data;
    size_t len;
} Buf;

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t slots = 1024;
    const uint64_t ops = 160000ULL + extra * 4000ULL;

    Buf *table = (Buf *)calloc(slots, sizeof(Buf));
    uint64_t rng = 0x76543210fedcba99ULL + extra * 4093ULL;
    uint64_t live_bytes = 0, alloc_bytes = 0, chk = 0;

    for (uint64_t op = 0; op < ops; op++) {
        rng = lcg_next(rng);
        size_t slot = (size_t)((rng >> 16) % slots);
        uint64_t action = (rng >> 28) % 10ULL;

        size_t old_len = table[slot].len;
        if (action < 7) {
            size_t sz = SIZE_CLASS[(rng >> 36) % 6ULL];
            uint8_t *p = (uint8_t *)malloc(sz);
            memset(p, (int)((rng >> 24) & 0xFF), sz);
            p[0] = (uint8_t)(rng >> 8);
            p[sz - 1] = (uint8_t)(rng >> 16);
            p[sz / 2] = (uint8_t)(rng >> 32);
            free(table[slot].data);
            table[slot].data = p;
            table[slot].len = sz;
            live_bytes = live_bytes + sz - old_len;
            alloc_bytes += sz;
        } else if (action == 7) {
            if (old_len > 0) {
                free(table[slot].data);
                table[slot].data = NULL;
                table[slot].len = 0;
                live_bytes -= old_len;
            }
        } else {
            size_t clen = table[slot].len;
            if (clen > 0) {
                const uint8_t *p = table[slot].data;
                chk = chk * 131ULL + (uint64_t)p[0] + ((uint64_t)p[clen / 2] << 8) + ((uint64_t)p[clen - 1] << 16);
            }
        }
    }

    printf("mixed_heap_churn=%llu:%llu:%llu:%llu\n",
           (unsigned long long)ops,
           (unsigned long long)live_bytes,
           (unsigned long long)alloc_bytes,
           (unsigned long long)chk);

    for (size_t i = 0; i < slots; i++) free(table[i].data);
    free(table);
    return 0;
}
