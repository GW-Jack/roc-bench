#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
    double cx, cy, m;
    int32_t child[4];
    int32_t is_leaf;
} QNode;

typedef struct {
    QNode *nodes;
    int32_t len;
    int32_t cap;
} Arena;

static int32_t arena_alloc(Arena *a, int32_t is_leaf, double cx, double cy, double m) {
    if (a->len >= a->cap) {
        a->cap *= 2;
        a->nodes = (QNode *)realloc(a->nodes, (size_t)a->cap * sizeof(QNode));
        if (!a->nodes) exit(1);
    }
    int32_t id = a->len++;
    QNode *n = &a->nodes[id];
    n->cx = cx;
    n->cy = cy;
    n->m = m;
    n->is_leaf = is_leaf;
    n->child[0] = n->child[1] = n->child[2] = n->child[3] = -1;
    return id;
}

static int32_t insert_body(Arena *a, int32_t id, double bx, double by, double size,
                           double px, double py, double pm, unsigned depth) {
    if (id < 0) {
        return arena_alloc(a, 1, px, py, pm);
    }
    if (a->nodes[id].is_leaf) {
        if (depth >= 16) {
            QNode *n = &a->nodes[id];
            double tot = n->m + pm;
            n->cx = (n->cx * n->m + px * pm) / tot;
            n->cy = (n->cy * n->m + py * pm) / tot;
            n->m = tot;
            return id;
        }
        double lx = a->nodes[id].cx, ly = a->nodes[id].cy, lm = a->nodes[id].m;
        a->nodes[id].is_leaf = 0;
        a->nodes[id].cx = 0.0; a->nodes[id].cy = 0.0; a->nodes[id].m = 0.0;
        insert_body(a, id, bx, by, size, lx, ly, lm, depth);
        return insert_body(a, id, bx, by, size, px, py, pm, depth);
    }
    QNode *n = &a->nodes[id];
    double new_m = n->m + pm;
    n->cx = (n->cx * n->m + px * pm) / new_m;
    n->cy = (n->cy * n->m + py * pm) / new_m;
    n->m = new_m;
    double half = size * 0.5;
    double mx = bx + half;
    double my = by + half;
    int qx = px >= mx ? 1 : 0;
    int qy = py >= my ? 1 : 0;
    int ci = qy * 2 + qx;
    int32_t child = a->nodes[id].child[ci];
    int32_t nchild = insert_body(a, child, qx ? mx : bx, qy ? my : by, half, px, py, pm, depth + 1);
    a->nodes[id].child[ci] = nchild;
    return id;
}

static void calc_force(const QNode * restrict nodes, int32_t id, double size,
                       double px, double py, double eps2, double theta2,
                       double * restrict fx, double * restrict fy) {
    const QNode *n = &nodes[id];
    double dx = n->cx - px;
    double dy = n->cy - py;
    double d2 = dx * dx + dy * dy + eps2;
    if (n->is_leaf || size * size < theta2 * d2) {
        double inv = n->m / (d2 * sqrt(d2));
        *fx += dx * inv;
        *fy += dy * inv;
        return;
    }
    double half = size * 0.5;
    for (int i = 0; i < 4; i++) {
        int32_t c = n->child[i];
        if (c >= 0) calc_force(nodes, c, half, px, py, eps2, theta2, fx, fy);
    }
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 4000 + (size_t)extra * 100;
    const size_t steps = 10;
    const double dt = 0.0005;
    const double eps2 = 0.0025;
    const double theta2 = 0.25;

    double *px = (double *)malloc(n * sizeof(double));
    double *py = (double *)malloc(n * sizeof(double));
    double *vx = (double *)calloc(n, sizeof(double));
    double *vy = (double *)calloc(n, sizeof(double));
    double *pm = (double *)malloc(n * sizeof(double));
    if (!px || !py || !vx || !vy || !pm) return 1;

    uint64_t state = 0xabcdef1234567891ULL + extra * 4999ULL;
    for (size_t i = 0; i < n; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        double rx = (double)((state >> 24) & 65535ULL) / 65536.0;
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        double ry = (double)((state >> 24) & 65535ULL) / 65536.0;
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        double rm = (double)((state >> 24) & 65535ULL) / 65536.0;
        px[i] = -0.8 + rx * 1.6;
        py[i] = -0.8 + ry * 1.6;
        pm[i] = 0.5 + rm;
    }

    Arena arena = { (QNode *)malloc(32768 * sizeof(QNode)), 0, 32768 };
    if (!arena.nodes) return 1;

    for (size_t s = 0; s < steps; s++) {
        arena.len = 0;
        int32_t root = -1;
        for (size_t j = 0; j < n; j++) {
            root = insert_body(&arena, root, -2.0, -2.0, 4.0, px[j], py[j], pm[j], 0);
        }
        for (size_t k = 0; k < n; k++) {
            double fx = 0.0, fy = 0.0;
            if (root >= 0) calc_force(arena.nodes, root, 4.0, px[k], py[k], eps2, theta2, &fx, &fy);
            vx[k] += fx * dt;
            vy[k] += fy * dt;
            px[k] += vx[k] * dt;
            py[k] += vy[k] * dt;
        }
    }

    double sum = 0.0;
    for (size_t i = 0; i < n; i++) {
        sum += px[i] * 1.3 + py[i] * 0.7 + vx[i] * vx[i] + vy[i] * vy[i];
    }

    printf("bh_barnes_hut=%.6f\n", sum);
    free(arena.nodes);
    free(px); free(py); free(vx); free(vy); free(pm);
    return 0;
}
