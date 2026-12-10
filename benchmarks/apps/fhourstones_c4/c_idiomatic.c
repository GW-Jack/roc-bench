#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct { uint64_t pos, mask, moves; } Board;
typedef struct { uint64_t *keys; int64_t *vals; uint64_t mask; } TT;

static const uint64_t COL_ORDER[7] = {3, 2, 4, 1, 5, 0, 6};

static inline uint64_t top_mask(uint64_t c) { return 1ULL << (c * 7 + 5); }
static inline uint64_t bottom_mask(uint64_t c) { return 1ULL << (c * 7); }
static inline bool can_play(Board b, uint64_t c) { return (b.mask & top_mask(c)) == 0; }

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

static inline bool is_winning_move(Board b, uint64_t c) {
    uint64_t col_mask = ((1ULL << 6) - 1ULL) << (c * 7);
    uint64_t played = b.pos | ((b.mask + bottom_mask(c)) & col_mask);
    return is_alignment(played);
}

static inline Board play_col(Board b, uint64_t c) {
    return (Board){b.pos ^ b.mask, b.mask | (b.mask + bottom_mask(c)), b.moves + 1};
}

static inline uint64_t tt_slot(uint64_t k, uint64_t mask) {
    return ((k * 11400714819323198485ULL) >> 48) & mask;
}

static int64_t negamax(Board b, int64_t alpha, int64_t beta, uint64_t depth, TT *tt, uint64_t *nodes) {
    (*nodes)++;
    if (b.moves >= 42) return 0;

    for (int ci = 0; ci < 7; ci++) {
        uint64_t c = COL_ORDER[ci];
        if (can_play(b, c) && is_winning_move(b, c)) {
            return (int64_t)(43 - b.moves) / 2;
        }
    }
    if (depth == 0) return 0;

    int64_t max_possible = (int64_t)(41 - b.moves) / 2;
    uint64_t k = b.pos + b.mask;
    uint64_t slot = tt_slot(k, tt->mask);
    if (k != 0 && tt->keys[slot] == k) {
        int64_t packed = tt->vals[slot];
        uint64_t sd = (uint64_t)(packed >> 16);
        int64_t ub = (packed & 0xFFFF) - 1024;
        if (sd >= depth && ub < beta) beta = ub;
    }
    if (max_possible < beta) beta = max_possible;
    if (alpha >= beta) return beta;

    for (int i = 0; i < 7; i++) {
        uint64_t c = COL_ORDER[i];
        if (can_play(b, c)) {
            int64_t sc = -negamax(play_col(b, c), -beta, -alpha, depth - 1, tt, nodes);
            if (sc >= beta) return sc;
            if (sc > alpha) alpha = sc;
        }
    }

    tt->keys[slot] = k;
    tt->vals[slot] = ((int64_t)depth << 16) | ((alpha + 1024) & 0xFFFF);
    return alpha;
}

static Board build_position(uint64_t seed, uint64_t plies) {
    Board b = {0, 0, 0};
    for (uint64_t p = 0; p < plies; p++) {
        seed = seed * 6364136223846793005ULL + 1442695040888963407ULL;
        uint64_t c0 = (seed >> 24) % 7ULL;
        for (uint64_t t = 0; t < 7; t++) {
            uint64_t c = (c0 + t) % 7ULL;
            if (can_play(b, c) && !is_winning_move(b, c)) {
                b = play_col(b, c);
                break;
            }
        }
    }
    return b;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t n_positions = 14ULL + extra;
    const uint64_t search_depth = 13ULL;

    TT tt = {
        (uint64_t *)calloc(65536, sizeof(uint64_t)),
        (int64_t *)calloc(65536, sizeof(int64_t)),
        65535ULL
    };

    uint64_t score_hash = 1469598103934665603ULL;
    uint64_t total_nodes = 0;

    for (uint64_t i = 0; i < n_positions; i++) {
        uint64_t seed = 0x1122334455667781ULL + i * 1000003ULL + extra * 97ULL;
        Board b = build_position(seed, 10 + (i % 5));
        uint64_t nodes = 0;
        int64_t sc = negamax(b, -25, 25, search_depth, &tt, &nodes);
        total_nodes += nodes;
        score_hash = (score_hash ^ (uint64_t)(sc + 64)) * 1099511628211ULL;
    }

    printf("fhourstones_c4=%llu:%llu:%llu\n",
           (unsigned long long)n_positions,
           (unsigned long long)total_nodes,
           (unsigned long long)score_hash);

    free(tt.keys);
    free(tt.vals);
    return 0;
}
