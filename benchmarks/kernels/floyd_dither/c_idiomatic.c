#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t w = 1024, h = 768 + (size_t)extra * 16;
    const size_t total = w * h;

    int32_t *buf = (int32_t *)malloc(total * sizeof(int32_t));
    for (size_t y = 0; y < h; y++) {
        for (size_t x = 0; x < w; x++) {
            uint64_t px = ((x * 255ULL) / w + (y * 255ULL) / h + ((x ^ y) % 64ULL)) / 2ULL;
            buf[y * w + x] = px > 255 ? 255 : (int32_t)px;
        }
    }

    uint64_t ones_sum = 0;
    uint64_t hash = 1469598103934665603ULL;

    for (size_t y = 0; y < h; y++) {
        size_t rm = y * w, rn = (y + 1) * w;
        int has_next = (y + 1 < h);
        for (size_t x = 0; x < w; x++) {
            int32_t old_px = buf[rm + x];
            if (old_px < 0) old_px = 0;
            else if (old_px > 255) old_px = 255;
            int32_t level = old_px < 43 ? 0 : (old_px < 128 ? 85 : (old_px < 213 ? 170 : 255));
            int32_t err = old_px - level;
            buf[rm + x] = level;
            if (x + 1 < w) buf[rm + x + 1] += (err * 7) / 16;
            if (has_next) {
                if (x > 0) buf[rn + x - 1] += (err * 3) / 16;
                buf[rn + x] += (err * 5) / 16;
                if (x + 1 < w) buf[rn + x + 1] += err / 16;
            }
            ones_sum += (uint64_t)level;
            if ((x & 31) == 0) hash = (hash ^ (uint64_t)level) * 1099511628211ULL;
        }
    }

    printf("floyd_dither=%zux%zu:%llu:%llu\n", w, h, (unsigned long long)ones_sum, (unsigned long long)hash);
    free(buf);
    return 0;
}
