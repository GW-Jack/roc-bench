#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

static const size_t SIZE_CLASS[6] = {16, 48, 128, 512, 2048, 4096};

// Free-list slab pool per size class (zero malloc/free churn in steady state)
typedef struct FreeNode {
    struct FreeNode *next;
} FreeNode;

typedef struct {
    uint8_t *data;
    size_t len;
    int cls;
} Buf;

static FreeNode *pools[6] = {0};

static inline uint8_t *slab_alloc(int cls) {
    if (pools[cls]) {
        FreeNode *n = pools[cls];
        pools[cls] = n->next;
        return (uint8_t *)n;
    }
    return (uint8_t *)malloc(SIZE_CLASS[cls]);
}

static inline void slab_free(int cls, uint8_t *p) {
    if (!p) return;
    FreeNode *n = (FreeNode *)p;
    n->next = pools[cls];
    pools[cls] = n;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t slots = 1024;
    const uint64_t ops = 160000ULL + extra * 4000ULL;

    Buf table[1024] = {0};
    uint64_t rng = 0x76543210fedcba99ULL + extra * 4093ULL;
    uint64_t live_bytes = 0, alloc_bytes = 0, chk = 0;

    for (uint64_t op = 0; op < ops; op++) {
        rng = lcg_next(rng);
        size_t slot = (size_t)((rng >> 16) & 1023ULL);
        uint64_t action = (rng >> 28) % 10ULL;

        size_t old_len = table[slot].len;
        if (action < 7) {
            int cls = (int)((rng >> 36) % 6ULL);
            size_t sz = SIZE_CLASS[cls];
            if (old_len > 0) slab_free(table[slot].cls, table[slot].data);
            uint8_t *p = slab_alloc(cls);
            memset(p, (int)((rng >> 24) & 0xFF), sz);
            p[0] = (uint8_t)(rng >> 8);
            p[sz - 1] = (uint8_t)(rng >> 16);
            p[sz >> 1] = (uint8_t)(rng >> 32);
            table[slot].data = p;
            table[slot].len = sz;
            table[slot].cls = cls;
            live_bytes = live_bytes + sz - old_len;
            alloc_bytes += sz;
        } else if (action == 7) {
            if (old_len > 0) {
                slab_free(table[slot].cls, table[slot].data);
                table[slot].data = NULL;
                table[slot].len = 0;
                live_bytes -= old_len;
            }
        } else {
            size_t clen = table[slot].len;
            if (clen > 0) {
                const uint8_t *p = table[slot].data;
                chk = chk * 131ULL + (uint64_t)p[0] + ((uint64_t)p[clen >> 1] << 8) + ((uint64_t)p[clen - 1] << 16);
            }
        }
    }

    printf("mixed_heap_churn=%llu:%llu:%llu:%llu\n",
           (unsigned long long)ops,
           (unsigned long long)live_bytes,
           (unsigned long long)alloc_bytes,
           (unsigned long long)chk);
    return 0;
}
