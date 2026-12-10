#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
    int64_t x, y;
} Pt;

static int cmp_pt(const void *pa, const void *pb) {
    const Pt *a = (const Pt *)pa;
    const Pt *b = (const Pt *)pb;
    if (a->x != b->x) return a->x < b->x ? -1 : 1;
    if (a->y != b->y) return a->y < b->y ? -1 : 1;
    return 0;
}

static inline int64_t cross(Pt o, Pt a, Pt b) {
    return (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x);
}

static inline int64_t dist2(Pt a, Pt b) {
    int64_t dx = a.x - b.x;
    int64_t dy = a.y - b.y;
    return dx * dx + dy * dy;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 250000 + (size_t)extra * 5000;
    const int64_t r2 = 10000000000LL;

    Pt *pts = (Pt *)malloc(n * sizeof(Pt));
    Pt *hull = (Pt *)malloc((n + 2) * sizeof(Pt));
    if (!pts || !hull) return 1;

    uint64_t state = 0x3141592653589793ULL + extra * 7919ULL;
    size_t count = 0;
    while (count < n) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        int64_t x = (int64_t)((state >> 20) % 200001ULL) - 100000;
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        int64_t y = (int64_t)((state >> 20) % 200001ULL) - 100000;
        if (x * x + y * y <= r2) {
            pts[count++] = (Pt){x, y};
        }
    }

    qsort(pts, n, sizeof(Pt), cmp_pt);

    size_t k = 0;
    for (size_t i = 0; i < n; i++) {
        while (k >= 2 && cross(hull[k - 2], hull[k - 1], pts[i]) <= 0) k--;
        hull[k++] = pts[i];
    }
    size_t t = k + 1;
    for (size_t j = n - 1; j > 0; j--) {
        Pt p = pts[j - 1];
        while (k >= t && cross(hull[k - 2], hull[k - 1], p) <= 0) k--;
        hull[k++] = p;
    }
    size_t h_len = k > 1 ? k - 1 : k;

    int64_t area2 = 0;
    int64_t max_d2 = 0;
    for (size_t a = 0; a < h_len; a++) {
        Pt pa = hull[a];
        Pt pb = hull[(a + 1) % h_len];
        area2 += pa.x * pb.y - pa.y * pb.x;
        for (size_t b = a + 1; b < h_len; b++) {
            int64_t d = dist2(pa, hull[b]);
            if (d > max_d2) max_d2 = d;
        }
    }

    printf("convex_hull=%zu:%zu:%lld:%lld\n",
           n, h_len, (long long)area2, (long long)max_d2);
    free(hull);
    free(pts);
    return 0;
}
