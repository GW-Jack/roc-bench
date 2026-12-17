#pragma STDC FP_CONTRACT OFF
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static void box_blur_3x3(const float *src, float *dst, size_t w, size_t h) {
    const float inv9 = 0.11111111f;
    for (size_t y = 1; y + 1 < h; y++) {
        size_t ru = (y - 1) * w, rm = y * w, rd = (y + 1) * w;
        for (size_t x = 1; x + 1 < w; x++) {
            float s = src[ru + x - 1] + src[ru + x] + src[ru + x + 1]
                    + src[rm + x - 1] + src[rm + x] + src[rm + x + 1]
                    + src[rd + x - 1] + src[rd + x] + src[rd + x + 1];
            dst[rm + x] = s * inv9;
        }
    }
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t w = 384, h = 1536 + (size_t)extra * 32;
    const size_t total = w * h;

    float *img = (float *)malloc(total * sizeof(float));
    float *ixx = (float *)calloc(total, sizeof(float));
    float *iyy = (float *)calloc(total, sizeof(float));
    float *ixy = (float *)calloc(total, sizeof(float));
    float *sxx = (float *)calloc(total, sizeof(float));
    float *syy = (float *)calloc(total, sizeof(float));
    float *sxy = (float *)calloc(total, sizeof(float));
    float *resp = (float *)calloc(total, sizeof(float));

    for (size_t y = 0; y < h; y++) {
        for (size_t x = 0; x < w; x++) {
            size_t c1 = ((x / 24) + (y / 24)) % 2;
            size_t c2 = (((x + y) / 32) + ((x + 4096 - y) / 32)) % 2;
            img[y * w + x] = (c1 == 0 ? 0.2f : 0.8f) + (c2 == 0 ? 0.0f : 0.15f);
        }
    }

    for (size_t y = 1; y + 1 < h; y++) {
        size_t ru = (y - 1) * w, rm = y * w, rd = (y + 1) * w;
        for (size_t x = 1; x + 1 < w; x++) {
            float tl = img[ru + x - 1], tc = img[ru + x], tr = img[ru + x + 1];
            float ml = img[rm + x - 1], mr = img[rm + x + 1];
            float bl = img[rd + x - 1], bc = img[rd + x], br = img[rd + x + 1];
            float gx = (tr + 2.0f * mr + br) - (tl + 2.0f * ml + bl);
            float gy = (bl + 2.0f * bc + br) - (tl + 2.0f * tc + tr);
            ixx[rm + x] = gx * gx;
            iyy[rm + x] = gy * gy;
            ixy[rm + x] = gx * gy;
        }
    }

    box_blur_3x3(ixx, sxx, w, h);
    box_blur_3x3(iyy, syy, w, h);
    box_blur_3x3(ixy, sxy, w, h);

    for (size_t y = 2; y + 2 < h; y++) {
        for (size_t x = 2; x + 2 < w; x++) {
            size_t idx = y * w + x;
            float a = sxx[idx], b = syy[idx], c = sxy[idx];
            float tr = a + b;
            resp[idx] = (a * b - c * c) - 0.04f * tr * tr;
        }
    }

    uint64_t corners = 0;
    double resp_sum = 0.0;
    for (size_t y = 3; y + 3 < h; y++) {
        size_t ru = (y - 1) * w, rm = y * w, rd = (y + 1) * w;
        for (size_t x = 3; x + 3 < w; x++) {
            float v = resp[rm + x];
            if (v > 0.05f &&
                v >= resp[ru + x - 1] && v >= resp[ru + x] && v >= resp[ru + x + 1] &&
                v >= resp[rm + x - 1] && v > resp[rm + x + 1] &&
                v > resp[rd + x - 1] && v > resp[rd + x] && v > resp[rd + x + 1]) {
                corners++;
                resp_sum += (double)v;
            }
        }
    }

    printf("harris_corners:%zux%zu:%llu=%.12g\n", w, h, (unsigned long long)corners, resp_sum);
    free(img); free(ixx); free(iyy); free(ixy); free(sxx); free(syy); free(sxy); free(resp);
    return 0;
}
