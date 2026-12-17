#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static void box_blur_3x3(const float *restrict src, float *restrict dst, size_t w, size_t h) {
    const float inv9 = 0.11111111f;
    for (size_t y = 1; y + 1 < h; y++) {
        const float *restrict u = src + (y - 1) * w;
        const float *restrict m = src + y * w;
        const float *restrict d = src + (y + 1) * w;
        float *restrict o = dst + y * w;
        for (size_t x = 1; x + 1 < w; x++) {
            o[x] = (u[x - 1] + u[x] + u[x + 1] + m[x - 1] + m[x] + m[x + 1] + d[x - 1] + d[x] + d[x + 1]) * inv9;
        }
    }
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t w = 384, h = 1536 + (size_t)extra * 32;
    const size_t total = w * h;

    float *restrict img = (float *)malloc(total * sizeof(float));
    float *restrict ixx = (float *)calloc(total, sizeof(float));
    float *restrict iyy = (float *)calloc(total, sizeof(float));
    float *restrict ixy = (float *)calloc(total, sizeof(float));
    float *restrict sxx = (float *)calloc(total, sizeof(float));
    float *restrict syy = (float *)calloc(total, sizeof(float));
    float *restrict sxy = (float *)calloc(total, sizeof(float));
    float *restrict resp = (float *)calloc(total, sizeof(float));

    for (size_t y = 0; y < h; y++) {
        for (size_t x = 0; x < w; x++) {
            size_t c1 = ((x / 24) + (y / 24)) & 1;
            size_t c2 = (((x + y) >> 5) + ((x + 4096 - y) >> 5)) & 1;
            img[y * w + x] = (c1 == 0 ? 0.2f : 0.8f) + (c2 == 0 ? 0.0f : 0.15f);
        }
    }

    for (size_t y = 1; y + 1 < h; y++) {
        const float *restrict u = img + (y - 1) * w;
        const float *restrict m = img + y * w;
        const float *restrict d = img + (y + 1) * w;
        size_t rm = y * w;
        for (size_t x = 1; x + 1 < w; x++) {
            float gx = (u[x + 1] + 2.0f * m[x + 1] + d[x + 1]) - (u[x - 1] + 2.0f * m[x - 1] + d[x - 1]);
            float gy = (d[x - 1] + 2.0f * d[x] + d[x + 1]) - (u[x - 1] + 2.0f * u[x] + u[x + 1]);
            ixx[rm + x] = gx * gx;
            iyy[rm + x] = gy * gy;
            ixy[rm + x] = gx * gy;
        }
    }

    box_blur_3x3(ixx, sxx, w, h);
    box_blur_3x3(iyy, syy, w, h);
    box_blur_3x3(ixy, sxy, w, h);

    for (size_t y = 2; y + 2 < h; y++) {
        size_t rm = y * w;
        for (size_t x = 2; x + 2 < w; x++) {
            float a = sxx[rm + x], b = syy[rm + x], c = sxy[rm + x];
            float tr = a + b;
            resp[rm + x] = (a * b - c * c) - 0.04f * tr * tr;
        }
    }

    uint64_t corners = 0;
    double resp_sum = 0.0;
    for (size_t y = 3; y + 3 < h; y++) {
        const float *restrict u = resp + (y - 1) * w;
        const float *restrict m = resp + y * w;
        const float *restrict d = resp + (y + 1) * w;
        for (size_t x = 3; x + 3 < w; x++) {
            float v = m[x];
            if (v > 0.05f &&
                v >= u[x - 1] && v >= u[x] && v >= u[x + 1] &&
                v >= m[x - 1] && v > m[x + 1] &&
                v > d[x - 1] && v > d[x] && v > d[x + 1]) {
                corners++;
                resp_sum += (double)v;
            }
        }
    }

    printf("harris_corners:%zux%zu:%llu=%.12g\n", w, h, (unsigned long long)corners, resp_sum);
    free(img); free(ixx); free(iyy); free(ixy); free(sxx); free(syy); free(sxy); free(resp);
    return 0;
}
