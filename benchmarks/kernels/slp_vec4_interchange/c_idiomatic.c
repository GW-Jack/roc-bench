#pragma STDC FP_CONTRACT OFF
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct { float x, y, z, w; } Vec4;

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

static inline Vec4 transform_vec4(Vec4 v, Vec4 s, Vec4 t) {
    float x1 = v.x * s.x + t.x;
    float y1 = v.y * s.y + t.y;
    float z1 = v.z * s.z + t.z;
    float w1 = v.w * s.w + t.w;
    return (Vec4){
        x1 * 0.95f - y1 * 0.05f + 0.01f,
        y1 * 0.95f + z1 * 0.05f - 0.01f,
        z1 * 0.95f - w1 * 0.05f + 0.02f,
        w1 * 0.95f + x1 * 0.05f - 0.02f,
    };
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n_vecs = 65536 + (size_t)extra * 2048;
    const size_t dim = 256;
    const uint64_t reps = 24ULL + extra;

    Vec4 *vecs = (Vec4 *)malloc(n_vecs * sizeof(Vec4));
    uint64_t rng = 0xabcdef1234567895ULL + extra * 1009ULL;
    for (size_t i = 0; i < n_vecs; i++) {
        rng = lcg_next(rng); float vx = ((float)((rng >> 24) % 1001ULL) - 500.0f) * 0.002f;
        rng = lcg_next(rng); float vy = ((float)((rng >> 24) % 1001ULL) - 500.0f) * 0.002f;
        rng = lcg_next(rng); float vz = ((float)((rng >> 24) % 1001ULL) - 500.0f) * 0.002f;
        rng = lcg_next(rng); float vw = ((float)((rng >> 24) % 1001ULL) - 500.0f) * 0.002f;
        vecs[i] = (Vec4){vx, vy, vz, vw};
    }

    Vec4 s = {1.01f, 0.99f, 1.02f, 0.98f};
    Vec4 t = {0.005f, -0.003f, 0.004f, -0.002f};
    for (int p = 0; p < 12; p++) {
        for (size_t j = 0; j < n_vecs; j++) vecs[j] = transform_vec4(vecs[j], s, t);
    }
    double s1 = 0.0;
    for (size_t k = 0; k < n_vecs; k++) {
        s1 += (double)vecs[k].x + (double)vecs[k].y + (double)vecs[k].z + (double)vecs[k].w;
    }
    free(vecs);

    size_t total = dim * dim;
    double *a = (double *)malloc(total * sizeof(double));
    double *b = (double *)malloc(total * sizeof(double));
    for (size_t i = 0; i < total; i++) {
        a[i] = (double)(i % 197) * 0.01;
        b[i] = (double)((i * 7) % 199) * 0.01;
    }
    for (uint64_t r = 0; r < reps; r++) {
        for (size_t col = 0; col < dim; col++) {
            for (size_t row = 0; row < dim; row++) {
                size_t idx = row * dim + col;
                a[idx] = a[idx] * 0.995 + b[idx] * 0.005;
            }
        }
    }
    double s2 = 0.0;
    for (size_t k = 0; k < total; k++) s2 += a[k];
    free(a); free(b);

    printf("slp_vec4_interchange:%zu:%llu=%.12g\n",
           n_vecs, (unsigned long long)reps, s1 + s2 * 0.01);
    return 0;
}
