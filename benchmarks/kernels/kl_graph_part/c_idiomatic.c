#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static void run_kl(size_t nv, uint64_t extra, uint64_t *out_cut, uint64_t *out_swaps) {
    uint8_t *adj = (uint8_t *)calloc(nv * nv, 1);
    uint64_t rng = 0x736f6d6570736575ULL + extra * 4093ULL;
    for (size_t u = 0; u < nv; u++) {
        for (int e = 0; e < 6; e++) {
            rng = rng * 6364136223846793005ULL + 1442695040888963407ULL;
            int same_comm = ((rng >> 16) % 10ULL) < 7;
            size_t cbase = (u / 64) * 64;
            size_t v = same_comm ? (cbase + (size_t)((rng >> 24) % 64ULL)) : (size_t)((rng >> 24) % nv);
            if (v != u) { adj[u * nv + v] = 1; adj[v * nv + u] = 1; }
        }
    }

    size_t *row_ptr = (size_t *)malloc((nv + 1) * sizeof(size_t));
    size_t *col_idx = (size_t *)malloc(nv * nv * sizeof(size_t));
    size_t nnz = 0;
    row_ptr[0] = 0;
    for (size_t r = 0; r < nv; r++) {
        for (size_t c = 0; c < nv; c++) {
            if (adj[r * nv + c]) col_idx[nnz++] = c;
        }
        row_ptr[r + 1] = nnz;
    }

    uint8_t *side = (uint8_t *)malloc(nv);
    for (size_t i = 0; i < nv; i++) side[i] = (uint8_t)(i & 1);

    size_t half = nv / 2;
    uint64_t passes = 30ULL + (extra % 4ULL) * 2ULL;
    uint64_t total_swaps = 0;

    int64_t *dval = (int64_t *)malloc(nv * sizeof(int64_t));
    uint8_t *locked = (uint8_t *)malloc(nv);
    size_t *swap_a = (size_t *)malloc(half * sizeof(size_t));
    size_t *swap_b = (size_t *)malloc(half * sizeof(size_t));
    int64_t *gains = (int64_t *)malloc(half * sizeof(int64_t));

    for (uint64_t pass = 0; pass < passes; pass++) {
        for (size_t v = 0; v < nv; v++) {
            uint8_t sv = side[v];
            int64_t ext = 0, inl = 0;
            for (size_t ei = row_ptr[v]; ei < row_ptr[v + 1]; ei++) {
                if (side[col_idx[ei]] == sv) inl++; else ext++;
            }
            dval[v] = ext - inl;
            locked[v] = 0;
        }
        for (size_t step = 0; step < half; step++) {
            size_t ba = 0, bb = 0;
            int64_t bg = -1000000;
            for (size_t a = 0; a < nv; a++) {
                if (side[a] == 0 && !locked[a]) {
                    int64_t da = dval[a];
                    const uint8_t *arow = adj + a * nv;
                    for (size_t b = 0; b < nv; b++) {
                        if (side[b] == 1 && !locked[b]) {
                            int64_t g = da + dval[b] - 2 * (int64_t)arow[b];
                            if (g > bg) { bg = g; ba = a; bb = b; }
                        }
                    }
                }
            }
            locked[ba] = 1; locked[bb] = 1;
            swap_a[step] = ba; swap_b[step] = bb; gains[step] = bg;
            for (size_t ei = row_ptr[ba]; ei < row_ptr[ba + 1]; ei++) {
                size_t nb = col_idx[ei];
                if (!locked[nb]) dval[nb] += (side[nb] == 0 ? 2 : -2);
            }
            for (size_t ei = row_ptr[bb]; ei < row_ptr[bb + 1]; ei++) {
                size_t nb = col_idx[ei];
                if (!locked[nb]) dval[nb] += (side[nb] == 1 ? 2 : -2);
            }
        }
        int64_t pref = 0, max_pref = 0;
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
        for (size_t ei = row_ptr[v]; ei < row_ptr[v + 1]; ei++) {
            size_t nb = col_idx[ei];
            if (nb > v && side[nb] != side[v]) cut++;
        }
    }
    *out_cut = cut;
    *out_swaps = total_swaps;
    free(adj); free(row_ptr); free(col_idx); free(side);
    free(dval); free(locked); free(swap_a); free(swap_b); free(gains);
}

typedef enum { QT_BLACK, QT_WHITE, QT_GREY } QKind;
typedef struct QNode QNode;
struct QNode { QKind kind; QNode *c[4]; };

static QNode *build_qt(uint64_t level, uint64_t x, uint64_t y, uint64_t seed) {
    QNode *n = (QNode *)calloc(1, sizeof(QNode));
    if (level == 0) {
        uint64_t h = (x * 73856093ULL) ^ (y * 19349663ULL) ^ seed;
        n->kind = (h % 3ULL) == 0 ? QT_BLACK : QT_WHITE;
        return n;
    }
    uint64_t h = ((x + level) * 2654435761ULL) ^ (y * 2246822519ULL) ^ seed;
    if (level <= 3 && (h % 7ULL) == 0) { n->kind = QT_BLACK; return n; }
    if (level <= 3 && (h % 7ULL) == 1) { n->kind = QT_WHITE; return n; }
    n->kind = QT_GREY;
    uint64_t half = 1ULL << (level - 1);
    n->c[0] = build_qt(level - 1, x, y, seed);
    n->c[1] = build_qt(level - 1, x + half, y, seed);
    n->c[2] = build_qt(level - 1, x, y + half, seed);
    n->c[3] = build_qt(level - 1, x + half, y + half, seed);
    return n;
}

static void walk_qt(const QNode *n, uint64_t size, uint64_t *area, uint64_t *perim) {
    if (n->kind == QT_BLACK) { *area += size * size; *perim += size * 4; return; }
    if (n->kind == QT_WHITE) return;
    uint64_t half = size / 2;
    for (int i = 0; i < 4; i++) walk_qt(n->c[i], half, area, perim);
}

static void free_qt(QNode *n) {
    if (!n) return;
    if (n->kind == QT_GREY) for (int i = 0; i < 4; i++) free_qt(n->c[i]);
    free(n);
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
        QNode *qt = build_qt(6, 0, 0, 0x12345678ULL + t * 1000003ULL + extra * 31ULL);
        walk_qt(qt, 64, &area_sum, &perim_sum);
        free_qt(qt);
    }

    printf("kl_graph_part=%llu:%llu:%llu:%llu\n",
           (unsigned long long)cut, (unsigned long long)swaps,
           (unsigned long long)area_sum, (unsigned long long)perim_sum);
    return 0;
}
