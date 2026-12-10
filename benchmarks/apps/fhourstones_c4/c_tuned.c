#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct { uint64_t key; int64_t val; } TTEntry;

static const uint64_t COL_ORDER[7] = {3, 2, 4, 1, 5, 0, 6};

static inline bool is_alignment(uint64_t p) {
    uint64_t m = p & (p >> 7);
    if (m & (m >> 14)) return true;
    m = p & (p >> 6);
    if (m & (m >> 12)) return true;
    m = p & (p >> 8);
    if (m & (m >> 16)) return true;
    m = p & (p >> 1);
    return (m & (m >> 2)) != 0;
}

static inline bool is_win(uint64_t pos, uint64_t mask, uint64_t c) {
    uint64_t col_mask = 63ULL << (c * 7);
    return is_alignment(pos | ((mask + (1ULL << (c * 7))) & col_mask));
}

static int64_t negamax(uint64_t pos, uint64_t mask, uint64_t moves, int64_t alpha, int64_t beta, uint64_t depth, TTEntry *restrict tt, uint64_t *restrict nodes) {
    (*nodes)++;
    if (moves >= 42) return 0;

    for (int ci = 0; ci < 7; ci++) {
        uint64_t c = COL_ORDER[ci];
        if ((mask & (1ULL << (c * 7 + 5))) == 0 && is_win(pos, mask, c)) {
            return (int64_t)(43 - moves) >> 1;
        }
    }
    if (depth == 0) return 0;

    int64_t max_possible = (int64_t)(41 - moves) >> 1;
    uint64_t k = pos + mask;
    size_t slot = (size_t)(((k * 11400714819323198485ULL) >> 48) & 65535ULL);
    if (k != 0 && tt[slot].key == k) {
        int64_t packed = tt[slot].val;
        uint64_t sd = (uint64_t)(packed >> 16);
        int64_t ub = (packed & 0xFFFF) - 1024;
        if (sd >= depth && ub < beta) beta = ub;
    }
    if (max_possible < beta) beta = max_possible;
    if (alpha >= beta) return beta;

    uint64_t opp_pos = pos ^ mask;
    for (int i = 0; i < 7; i++) {
        uint64_t c = COL_ORDER[i];
        if ((mask & (1ULL << (c * 7 + 5))) == 0) {
            uint64_t nmask = mask | (mask + (1ULL << (c * 7)));
            int64_t sc = -negamax(opp_pos, nmask, moves + 1, -beta, -alpha, depth - 1, tt, nodes);
            if (sc >= beta) return sc;
            if (sc > alpha) alpha = sc;
        }
    }

    tt[slot].key = k;
    tt[slot].val = ((int64_t)depth << 16) | ((alpha + 1024) & 0xFFFF);
    return alpha;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t n_positions = 14ULL + extra;
    const uint64_t search_depth = 13ULL;

    TTEntry *tt = (TTEntry *)calloc(65536, sizeof(TTEntry));
    uint64_t score_hash = 1469598103934665603ULL;
    uint64_t total_nodes = 0;

    for (uint64_t i = 0; i < n_positions; i++) {
        uint64_t seed = 0x1122334455667781ULL + i * 1000003ULL + extra * 97ULL;
        uint64_t pos = 0, mask = 0, moves = 0;
        uint64_t plies = 10 + (i % 5);
        for (uint64_t p = 0; p < plies; p++) {
            seed = seed * 6364136223846793005ULL + 1442695040888963407ULL;
            uint64_t c0 = (seed >> 24) % 7ULL;
            for (uint64_t t = 0; t < 7; t++) {
                uint64_t c = (c0 + t) % 7ULL;
                if ((mask & (1ULL << (c * 7 + 5))) == 0 && !is_win(pos, mask, c)) {
                    pos ^= mask;
                    mask |= (mask + (1ULL << (c * 7)));
                    moves++;
                    break;
                }
            }
        }
        uint64_t nodes = 0;
        int64_t sc = negamax(pos, mask, moves, -25, 25, search_depth, tt, &nodes);
        total_nodes += nodes;
        score_hash = (score_hash ^ (uint64_t)(sc + 64)) * 1099511628211ULL;
    }

    printf("fhourstones_c4=%llu:%llu:%llu\n",
           (unsigned long long)n_positions,
           (unsigned long long)total_nodes,
           (unsigned long long)score_hash);
    free(tt);
    return 0;
}
