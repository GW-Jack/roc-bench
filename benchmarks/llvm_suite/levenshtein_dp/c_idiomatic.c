#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline int64_t min3(int64_t a, int64_t b, int64_t c) {
    int64_t ab = a < b ? a : b;
    return ab < c ? ab : c;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t pairs = 500 + extra * 15;
    const size_t seq_len = 240;

    int64_t *prev = (int64_t *)malloc((seq_len + 1) * sizeof(int64_t));
    int64_t *curr = (int64_t *)malloc((seq_len + 1) * sizeof(int64_t));
    uint8_t s1[240];
    uint8_t s2[240];
    if (!prev || !curr) return 1;

    uint64_t state = 0x77771111aaaa5555ULL + extra * 8887ULL;
    int64_t total_dist = 0;
    uint64_t chk = 0;

    for (uint64_t p = 0; p < pairs; p++) {
        for (size_t i = 0; i < seq_len; i++) {
            state = state * 6364136223846793005ULL + 1442695040888963407ULL;
            uint8_t b1 = (uint8_t)((state >> 24) % 8ULL);
            s1[i] = b1;
            state = state * 6364136223846793005ULL + 1442695040888963407ULL;
            uint64_t mut = (state >> 24) % 10ULL;
            s2[i] = mut < 7 ? b1 : (uint8_t)((state >> 16) % 8ULL);
        }

        for (size_t j = 0; j <= seq_len; j++) prev[j] = (int64_t)j;
        for (size_t r = 1; r <= seq_len; r++) {
            uint8_t c1 = s1[r - 1];
            curr[0] = (int64_t)r;
            for (size_t c = 1; c <= seq_len; c++) {
                int64_t cost = (c1 == s2[c - 1]) ? 0 : 1;
                curr[c] = min3(prev[c] + 1, curr[c - 1] + 1, prev[c - 1] + cost);
            }
            int64_t *tmp = prev;
            prev = curr;
            curr = tmp;
        }

        int64_t dist = prev[seq_len];
        total_dist += dist;
        chk = chk * 131ULL + (uint64_t)dist;
    }

    printf("levenshtein_dp=%llu:%lld:%llu\n",
           (unsigned long long)pairs,
           (long long)total_dist,
           (unsigned long long)chk);
    free(prev);
    free(curr);
    return 0;
}
