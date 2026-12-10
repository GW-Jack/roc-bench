#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static void gaussian_blur(const uint8_t * restrict img, uint8_t * restrict blur, size_t w, size_t h) {
    for (size_t y = 1; y < h - 1; y++) {
        const uint8_t * restrict up = img + (y - 1) * w;
        const uint8_t * restrict row = img + y * w;
        const uint8_t * restrict dn = img + (y + 1) * w;
        uint8_t * restrict out = blur + y * w;
        for (size_t x = 1; x < w - 1; x++) {
            int32_t acc = up[x - 1] + 2 * up[x] + up[x + 1]
                        + 2 * row[x - 1] + 4 * row[x] + 2 * row[x + 1]
                        + dn[x - 1] + 2 * dn[x] + dn[x + 1];
            out[x] = (uint8_t)(acc >> 4);
        }
    }
}

static void sobel_pass(const uint8_t * restrict blur, size_t w, size_t h,
                       uint64_t * restrict out_strong, uint64_t * restrict out_chk) {
    uint64_t strong = 0, chk = 0;
    uint8_t line_mag[1024];
    for (size_t y = 1; y < h - 1; y++) {
        const uint8_t * restrict up = blur + (y - 1) * w;
        const uint8_t * restrict row = blur + y * w;
        const uint8_t * restrict dn = blur + (y + 1) * w;
        for (size_t x = 1; x < w - 1; x++) {
            int32_t gx = (up[x + 1] + 2 * row[x + 1] + dn[x + 1]) - (up[x - 1] + 2 * row[x - 1] + dn[x - 1]);
            int32_t gy = (dn[x - 1] + 2 * dn[x] + dn[x + 1]) - (up[x - 1] + 2 * up[x] + up[x + 1]);
            int32_t ax = gx < 0 ? -gx : gx;
            int32_t ay = gy < 0 ? -gy : gy;
            int32_t m = ax + ay;
            line_mag[x] = (uint8_t)(m > 255 ? 255 : m);
        }
        for (size_t x = 1; x < w - 1; x++) {
            uint8_t m = line_mag[x];
            strong += (m >= 128);
            chk = chk * 131ULL + m;
        }
    }
    *out_strong = strong;
    *out_chk = chk;
}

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

    gaussian_blur(img, blur, w, h);
    uint64_t strong = 0, chk = 0;
    sobel_pass(blur, w, h, &strong, &chk);

    printf("sobel_blur_u8=%zu:%llu:%llu\n", h, (unsigned long long)strong, (unsigned long long)chk);
    free(blur); free(img);
    return 0;
}
