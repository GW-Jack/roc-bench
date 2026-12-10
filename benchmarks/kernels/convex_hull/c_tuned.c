#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
    int64_t x, y;
} Pt;

static inline uint64_t pack_pt(Pt p) {
    uint64_t ux = (uint64_t)(p.x + 100000);
    uint64_t uy = (uint64_t)(p.y + 100000);
    return (ux << 20) | uy;
}

static void radix_sort_pts(uint64_t * restrict a, uint64_t * restrict tmp, size_t n) {
    // 4-pass 10-bit LSD radix sort over 40-bit packed (x, y)
    for (unsigned shift = 0; shift < 40; shift += 10) {
        size_t cnt[1024] = {0};
        for (size_t i = 0; i < n; i++) cnt[(a[i] >> shift) & 1023U]++;
        size_t sum = 0;
        for (size_t b = 0; b < 1024; b++) {
            size_t c = cnt[b];
            cnt[b] = sum;
            sum += c;
        }
        for (size_t i = 0; i < n; i++) {
            uint64_t v = a[i];
            tmp[cnt[(v >> shift) & 1023U]++] = v;
        }
        uint64_t *sw = a; a = tmp; tmp = sw;
    }
}

static inline Pt unpack_pt(uint64_t v) {
    return (Pt){(int64_t)(v >> 20) - 100000, (int64_t)(v & 0xfffffULL) - 100000};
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

    uint64_t *packed = (uint64_t *)malloc(n * sizeof(uint64_t));
    uint64_t *tmp = (uint64_t *)malloc(n * sizeof(uint64_t));
    Pt *hull = (Pt *)malloc((n + 2) * sizeof(Pt));
    if (!packed || !tmp || !hull) return 1;

    uint64_t state = 0x3141592653589793ULL + extra * 7919ULL;
    size_t count = 0;
    while (count < n) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        int64_t x = (int64_t)((state >> 20) % 200001ULL) - 100000;
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        int64_t y = (int64_t)((state >> 20) % 200001ULL) - 100000;
        if (x * x + y * y <= r2) {
            packed[count++] = pack_pt((Pt){x, y});
        }
    }

    radix_sort_pts(packed, tmp, n);

    size_t k = 0;
    for (size_t i = 0; i < n; i++) {
        Pt p = unpack_pt(packed[i]);
        while (k >= 2 && cross(hull[k - 2], hull[k - 1], p) <= 0) k--;
        hull[k++] = p;
    }
    size_t t = k + 1;
    for (size_t j = n - 1; j > 0; j--) {
        Pt p = unpack_pt(packed[j - 1]);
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
    free(tmp);
    free(packed);
    return 0;
}
