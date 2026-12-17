#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
    uint64_t id;
    uint64_t sensor;
    int64_t reading;
    uint64_t flags;
} Event;

static inline int64_t trunc_div2(int64_t a) {
    return a / 2;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t rounds = 900ULL + extra * 30ULL;
    const size_t batch_size = 2048;

    Event *merged = (Event *)malloc((batch_size * 2 + 2) * sizeof(Event));
    Event *vb = (Event *)malloc(batch_size * sizeof(Event));

    uint64_t count_sum = 0;
    int64_t score_sum = 0;

    for (uint64_t r = 0; r < rounds; r++) {
        uint64_t sa = 0x1020304050607081ULL + r * 1000003ULL + extra * 97ULL;
        uint64_t sb = 0x9080706050403021ULL + r * 2000003ULL + extra * 193ULL;
        size_t na = 0, nb = 0;
        for (size_t i = 0; i < batch_size; i++) {
            sa = sa * 6364136223846793005ULL + 1442695040888963407ULL;
            uint64_t flags_a = (sa >> 40) & 15ULL;
            uint64_t sens_a = (sa >> 16) & 31ULL;
            int64_t rd_a = trunc_div2(((int64_t)((sa >> 24) % 2001ULL) - 1000) * 3 + (int64_t)sens_a * 7);
            if (flags_a != 0 && rd_a >= -600) {
                merged[na++] = (Event){(uint64_t)i, sens_a, rd_a, flags_a};
            }

            sb = sb * 6364136223846793005ULL + 1442695040888963407ULL;
            uint64_t flags_b = (sb >> 40) & 15ULL;
            uint64_t sens_b = (sb >> 16) & 31ULL;
            int64_t rd_b = trunc_div2(((int64_t)((sb >> 24) % 2001ULL) - 1000) * 5 - (int64_t)sens_b * 3);
            if (flags_b != 0 && rd_b >= -600) {
                vb[nb++] = (Event){(uint64_t)i + 10000ULL, sens_b, rd_b, flags_b};
            }
        }

        for (size_t i = 0; i < nb; i++) {
            merged[na + i] = vb[nb - 1 - i];
        }
        size_t n = na + nb;
        merged[n++] = (Event){r, 99, (int64_t)r * 11, 1};

        int64_t total = 0;
        size_t out_n = n > 10 ? n - 1 : n;
        for (size_t i = 0; i < n; i++) {
            if (n > 10 && i == 3) continue;
            total += merged[i].reading * (int64_t)(merged[i].flags % 5ULL + 1ULL) +
                     (int64_t)(merged[i].id % 17ULL);
        }
        count_sum += (uint64_t)out_n;
        score_sum += total;
    }

    printf("etl_list_pipeline=%llu:%llu:%lld\n",
           (unsigned long long)rounds,
           (unsigned long long)count_sum,
           (long long)score_sum);
    free(merged);
    free(vb);
    return 0;
}
