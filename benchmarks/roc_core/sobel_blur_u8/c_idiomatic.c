#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline int32_t abs_i32(int32_t x) { return x < 0 ? -x : x; }

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t w = 1024;
    const size_t h = 1024 + (size_t)extra * 16;
    const size_t total = w * h;

    uint8_t *img = (uint8_t *)malloc(total);
    uint8_t *blur = (uint8_t *)calloc(total, 1);
    if (!img || !blur) return 1;

    uint64_t state = 0x12345678abcdef01ULL + extra * 7919ULL;
    for (size_t y = 0; y < h; y++) {
        int32_t dy = (int32_t)y - 512;
        for (size_t x = 0; x < w; x++) {
            int32_t dx = (int32_t)x - 512;
            state = state * 6364136223846793005ULL + 1442695040888963407ULL;
            int32_t noise = (int32_t)((state >> 24) & 31ULL);
            int32_t ring = ((dx * dx + dy * dy) / 1024) % 220;
            img[y * w + x] = (uint8_t)((ring + noise) & 255);
        }
    }

    for (size_t y = 1; y < h - 1; y++) {
        size_t row = y * w, up = row - w, dn = row + w;
        for (size_t x = 1; x < w - 1; x++) {
            int32_t acc = img[up + x - 1] + 2 * img[up + x] + img[up + x + 1]
                        + 2 * img[row + x - 1] + 4 * img[row + x] + 2 * img[row + x + 1]
                        + img[dn + x - 1] + 2 * img[dn + x] + img[dn + x + 1];
            blur[row + x] = (uint8_t)(acc / 16);
        }
    }

    uint64_t strong = 0, chk = 0;
    for (size_t y = 1; y < h - 1; y++) {
        size_t row = y * w, up = row - w, dn = row + w;
        for (size_t x = 1; x < w - 1; x++) {
            int32_t tl = blur[up + x - 1], tc = blur[up + x], tr = blur[up + x + 1];
            int32_t ml = blur[row + x - 1], mr = blur[row + x + 1];
            int32_t bl = blur[dn + x - 1], bc = blur[dn + x], br = blur[dn + x + 1];
            int32_t gx = (tr + 2 * mr + br) - (tl + 2 * ml + bl);
            int32_t gy = (bl + 2 * bc + br) - (tl + 2 * tc + tr);
            int32_t mag0 = abs_i32(gx) + abs_i32(gy);
            uint64_t mag = mag0 > 255 ? 255 : (uint64_t)mag0;
            if (mag >= 128) strong++;
            chk = chk * 131ULL + mag;
        }
    }

    printf("sobel_blur_u8=%zu:%llu:%llu\n", h, (unsigned long long)strong, (unsigned long long)chk);
    free(blur); free(img);
    return 0;
}
