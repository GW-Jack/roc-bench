#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static int64_t edit_distance_1row(const uint8_t * restrict s1, const uint8_t * restrict s2, size_t n) {
    int32_t dp[241];
    for (size_t j = 0; j <= n; j++) dp[j] = (int32_t)j;
    for (size_t r = 1; r <= n; r++) {
        uint8_t c1 = s1[r - 1];
        int32_t prev_diag = dp[0];
        dp[0] = (int32_t)r;
        int32_t left = (int32_t)r;
        for (size_t c = 1; c <= n; c++) {
            int32_t up = dp[c];
            int32_t sub = prev_diag + (c1 != s2[c - 1]);
            int32_t best = up + 1 < left + 1 ? up + 1 : left + 1;
            if (sub < best) best = sub;
            prev_diag = up;
            dp[c] = best;
            left = best;
        }
    }
    return dp[n];
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t pairs = 500 + extra * 15;
    const size_t seq_len = 240;

    uint8_t s1[240];
    uint8_t s2[240];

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

        int64_t dist = edit_distance_1row(s1, s2, seq_len);
        total_dist += dist;
        chk = chk * 131ULL + (uint64_t)dist;
    }

    printf("levenshtein_dp=%llu:%lld:%llu\n",
           (unsigned long long)pairs,
           (long long)total_dist,
           (unsigned long long)chk);
    return 0;
}
