#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n_vecs = 65536 + (size_t)extra * 2048;
    const size_t dim = 256;
    const uint64_t reps = 24ULL + extra;

    // SoA layout for maximum SIMD throughput
    float *restrict vx = (float *)malloc(n_vecs * sizeof(float));
    float *restrict vy = (float *)malloc(n_vecs * sizeof(float));
    float *restrict vz = (float *)malloc(n_vecs * sizeof(float));
    float *restrict vw = (float *)malloc(n_vecs * sizeof(float));

    uint64_t rng = 0xabcdef1234567895ULL + extra * 1009ULL;
    for (size_t i = 0; i < n_vecs; i++) {
        rng = lcg_next(rng); vx[i] = ((float)((rng >> 24) % 1001ULL) - 500.0f) * 0.002f;
        rng = lcg_next(rng); vy[i] = ((float)((rng >> 24) % 1001ULL) - 500.0f) * 0.002f;
        rng = lcg_next(rng); vz[i] = ((float)((rng >> 24) % 1001ULL) - 500.0f) * 0.002f;
        rng = lcg_next(rng); vw[i] = ((float)((rng >> 24) % 1001ULL) - 500.0f) * 0.002f;
    }

    for (int p = 0; p < 12; p++) {
        for (size_t j = 0; j < n_vecs; j++) {
            float x1 = vx[j] * 1.01f + 0.005f;
            float y1 = vy[j] * 0.99f - 0.003f;
            float z1 = vz[j] * 1.02f + 0.004f;
            float w1 = vw[j] * 0.98f - 0.002f;
            vx[j] = x1 * 0.95f - y1 * 0.05f + 0.01f;
            vy[j] = y1 * 0.95f + z1 * 0.05f - 0.01f;
            vz[j] = z1 * 0.95f - w1 * 0.05f + 0.02f;
            vw[j] = w1 * 0.95f + x1 * 0.05f - 0.02f;
        }
    }
    double s1 = 0.0;
    for (size_t k = 0; k < n_vecs; k++) s1 += (double)vx[k] + (double)vy[k] + (double)vz[k] + (double)vw[k];
    free(vx); free(vy); free(vz); free(vw);

    // Interchanged row-major unit-stride loop
    size_t total = dim * dim;
    double *restrict a = (double *)malloc(total * sizeof(double));
    double *restrict b = (double *)malloc(total * sizeof(double));
    for (size_t i = 0; i < total; i++) {
        a[i] = (double)(i % 197) * 0.01;
        b[i] = (double)((i * 7) % 199) * 0.01;
    }
    for (uint64_t r = 0; r < reps; r++) {
        for (size_t idx = 0; idx < total; idx++) {
            a[idx] = a[idx] * 0.995 + b[idx] * 0.005;
        }
    }
    double s2 = 0.0;
    for (size_t k = 0; k < total; k++) s2 += a[k];
    free(a); free(b);

    printf("slp_vec4_interchange:%zu:%llu=%.12g\n",
           n_vecs, (unsigned long long)reps, s1 + s2 * 0.01);
    return 0;
}
