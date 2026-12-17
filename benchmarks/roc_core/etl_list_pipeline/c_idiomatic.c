#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    uint64_t id;
    uint64_t sensor;
    int64_t reading;
    uint64_t flags;
} Event;

static inline int64_t trunc_div2(int64_t a) {
    return a / 2;
}

static Event *gen_batch(uint64_t seed, size_t n) {
    Event *out = (Event *)malloc(n * sizeof(Event));
    uint64_t s = seed;
    for (size_t i = 0; i < n; i++) {
        s = s * 6364136223846793005ULL + 1442695040888963407ULL;
        out[i].id = (uint64_t)i;
        out[i].sensor = (s >> 16) % 32ULL;
        out[i].reading = (int64_t)((s >> 24) % 2001ULL) - 1000;
        out[i].flags = (s >> 40) % 16ULL;
    }
    return out;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t rounds = 900ULL + extra * 30ULL;
    const size_t batch_size = 2048;

    uint64_t count_sum = 0;
    int64_t score_sum = 0;

    for (uint64_t r = 0; r < rounds; r++) {
        uint64_t seed_a = 0x1020304050607081ULL + r * 1000003ULL + extra * 97ULL;
        uint64_t seed_b = 0x9080706050403021ULL + r * 2000003ULL + extra * 193ULL;
        Event *ba = gen_batch(seed_a, batch_size);
        Event *bb = gen_batch(seed_b, batch_size);

        // Map
        for (size_t i = 0; i < batch_size; i++) {
            ba[i].reading = trunc_div2(ba[i].reading * 3 + (int64_t)ba[i].sensor * 7);
            bb[i].id += 10000ULL;
            bb[i].reading = trunc_div2(bb[i].reading * 5 - (int64_t)bb[i].sensor * 3);
        }

        // Filter
        Event *va = (Event *)malloc(batch_size * sizeof(Event));
        Event *vb = (Event *)malloc(batch_size * sizeof(Event));
        size_t na = 0, nb = 0;
        for (size_t i = 0; i < batch_size; i++) {
            if (ba[i].flags != 0 && ba[i].reading >= -600) va[na++] = ba[i];
            if (bb[i].flags != 0 && bb[i].reading >= -600) vb[nb++] = bb[i];
        }
        free(ba);
        free(bb);

        // Reverse B
        for (size_t i = 0; i < nb / 2; i++) {
            Event t = vb[i]; vb[i] = vb[nb - 1 - i]; vb[nb - 1 - i] = t;
        }

        // Join + concat tail_tag
        size_t n_merged = na + nb + 1;
        Event *merged = (Event *)malloc(n_merged * sizeof(Event));
        memcpy(merged, va, na * sizeof(Event));
        memcpy(merged + na, vb, nb * sizeof(Event));
        merged[na + nb] = (Event){r, 99, (int64_t)r * 11, 1};
        free(va);
        free(vb);

        // drop_at(3)
        if (n_merged > 10) {
            memmove(merged + 3, merged + 4, (n_merged - 4) * sizeof(Event));
            n_merged--;
        }
        // swap(1, n_merged - 2)
        if (n_merged > 4) {
            Event t = merged[1];
            merged[1] = merged[n_merged - 2];
            merged[n_merged - 2] = t;
        }

        // Map to score + fold
        int64_t *scored = (int64_t *)malloc(n_merged * sizeof(int64_t));
        for (size_t i = 0; i < n_merged; i++) {
            scored[i] = merged[i].reading * (int64_t)(merged[i].flags % 5ULL + 1ULL) +
                        (int64_t)(merged[i].id % 17ULL);
        }
        int64_t total = 0;
        for (size_t i = 0; i < n_merged; i++) total += scored[i];
        count_sum += (uint64_t)n_merged;
        score_sum += total;

        free(merged);
        free(scored);
    }

    printf("etl_list_pipeline=%llu:%llu:%lld\n",
           (unsigned long long)rounds,
           (unsigned long long)count_sum,
           (long long)score_sum);
    return 0;
}
