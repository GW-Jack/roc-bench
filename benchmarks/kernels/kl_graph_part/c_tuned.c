#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

// Tuned KL using compact active side lists + direct recursive quadtree evaluation (zero heap nodes)
static void run_kl(size_t nv, uint64_t extra, uint64_t *out_cut, uint64_t *out_swaps) {
    uint8_t adj[192 * 192] = {0};
    uint64_t rng = 0x736f6d6570736575ULL + extra * 4093ULL;
    for (size_t u = 0; u < nv; u++) {
        for (int e = 0; e < 6; e++) {
            rng = rng * 6364136223846793005ULL + 1442695040888963407ULL;
            int same_comm = ((rng >> 16) % 10ULL) < 7;
            size_t cbase = (u & ~63u);
            size_t v = same_comm ? (cbase + (size_t)((rng >> 24) & 63ULL)) : (size_t)((rng >> 24) % nv);
            if (v != u) { adj[u * nv + v] = 1; adj[v * nv + u] = 1; }
        }
    }

    uint16_t row_ptr[193], col_idx[192 * 32];
    uint16_t nnz = 0;
    row_ptr[0] = 0;
    for (size_t r = 0; r < nv; r++) {
        for (size_t c = 0; c < nv; c++) if (adj[r * nv + c]) col_idx[nnz++] = (uint16_t)c;
        row_ptr[r + 1] = nnz;
    }

    uint8_t side[192];
    for (size_t i = 0; i < nv; i++) side[i] = (uint8_t)(i & 1);
    const size_t half = nv / 2;
    uint64_t passes = 30ULL + (extra & 3ULL) * 2ULL;
    uint64_t total_swaps = 0;

    int32_t dval[192];
    uint8_t locked[192];
    uint16_t list0[96], list1[96], swap_a[96], swap_b[96];
    int32_t gains[96];

    for (uint64_t pass = 0; pass < passes; pass++) {
        size_t n0 = 0, n1 = 0;
        for (size_t v = 0; v < nv; v++) {
            uint8_t sv = side[v];
            int32_t ext = 0, inl = 0;
            for (uint16_t ei = row_ptr[v]; ei < row_ptr[v + 1]; ei++) {
                if (side[col_idx[ei]] == sv) inl++; else ext++;
            }
            dval[v] = ext - inl;
            locked[v] = 0;
            if (sv == 0) list0[n0++] = (uint16_t)v;
            else list1[n1++] = (uint16_t)v;
        }
        for (size_t step = 0; step < half; step++) {
            size_t ba_idx = 0, bb_idx = 0;
            int32_t bg = -1000000;
            for (size_t ia = 0; ia < n0; ia++) {
                uint16_t a = list0[ia];
                int32_t da = dval[a];
                const uint8_t *arow = adj + (size_t)a * nv;
                for (size_t ib = 0; ib < n1; ib++) {
                    uint16_t b = list1[ib];
                    int32_t g = da + dval[b] - 2 * (int32_t)arow[b];
                    if (g > bg) { bg = g; ba_idx = ia; bb_idx = ib; }
                }
            }
            uint16_t ba = list0[ba_idx], bb = list1[bb_idx];
            // Swap-remove preserves relative search? Order of equal-gain ties can differ if unordered!
            // Keep exact order via memmove over <= 96 uint16_t (192 bytes, L1-hot)
            for (size_t k = ba_idx; k + 1 < n0; k++) list0[k] = list0[k + 1];
            n0--;
            for (size_t k = bb_idx; k + 1 < n1; k++) list1[k] = list1[k + 1];
            n1--;
            locked[ba] = 1; locked[bb] = 1;
            swap_a[step] = ba; swap_b[step] = bb; gains[step] = bg;
            for (uint16_t ei = row_ptr[ba]; ei < row_ptr[ba + 1]; ei++) {
                uint16_t nb = col_idx[ei];
                if (!locked[nb]) dval[nb] += (side[nb] == 0 ? 2 : -2);
            }
            for (uint16_t ei = row_ptr[bb]; ei < row_ptr[bb + 1]; ei++) {
                uint16_t nb = col_idx[ei];
                if (!locked[nb]) dval[nb] += (side[nb] == 1 ? 2 : -2);
            }
        }
        int32_t pref = 0, max_pref = 0;
        size_t best_k = 0;
        for (size_t k = 0; k < half; k++) {
            pref += gains[k];
            if (pref > max_pref) { max_pref = pref; best_k = k + 1; }
        }
        for (size_t k = 0; k < best_k; k++) { side[swap_a[k]] = 1; side[swap_b[k]] = 0; }
        total_swaps += best_k;
    }

    uint64_t cut = 0;
    for (size_t v = 0; v < nv; v++) {
        for (uint16_t ei = row_ptr[v]; ei < row_ptr[v + 1]; ei++) {
            uint16_t nb = col_idx[ei];
            if (nb > v && side[nb] != side[v]) cut++;
        }
    }
    *out_cut = cut;
    *out_swaps = total_swaps;
}

static void eval_qt(uint64_t level, uint64_t x, uint64_t y, uint64_t size, uint64_t seed, uint64_t *area, uint64_t *perim) {
    if (level == 0) {
        uint64_t h = (x * 73856093ULL) ^ (y * 19349663ULL) ^ seed;
        if ((h % 3ULL) == 0) { *area += size * size; *perim += size * 4; }
        return;
    }
    uint64_t h = ((x + level) * 2654435761ULL) ^ (y * 2246822519ULL) ^ seed;
    uint64_t m = h % 7ULL;
    if (level <= 3 && m == 0) { *area += size * size; *perim += size * 4; return; }
    if (level <= 3 && m == 1) return;
    uint64_t half = size >> 1;
    uint64_t step = 1ULL << (level - 1);
    eval_qt(level - 1, x, y, half, seed, area, perim);
    eval_qt(level - 1, x + step, y, half, seed, area, perim);
    eval_qt(level - 1, x, y + step, half, seed, area, perim);
    eval_qt(level - 1, x + step, y + step, half, seed, area, perim);
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;

    uint64_t cut = 0, swaps = 0;
    run_kl(192, extra, &cut, &swaps);

    uint64_t area_sum = 0, perim_sum = 0;
    uint64_t qt_trees = 90ULL + extra * 4ULL;
    for (uint64_t t = 0; t < qt_trees; t++) {
        eval_qt(6, 0, 0, 64, 0x12345678ULL + t * 1000003ULL + extra * 31ULL, &area_sum, &perim_sum);
    }

    printf("kl_graph_part=%llu:%llu:%llu:%llu\n",
           (unsigned long long)cut, (unsigned long long)swaps,
           (unsigned long long)area_sum, (unsigned long long)perim_sum);
    return 0;
}
