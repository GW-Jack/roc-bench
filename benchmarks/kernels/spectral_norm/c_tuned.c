#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline double eval_a(size_t i, size_t j) {
    size_t ij = i + j;
    return 1.0 / (double)(((ij * (ij + 1)) >> 1) + i + 1);
}

static void eval_a_times_u(size_t n, const double *restrict u, double *restrict out) {
    for (size_t i = 0; i < n; i++) {
        double s0 = 0.0, s1 = 0.0;
        size_t j = 0;
        for (; j + 1 < n; j += 2) {
            s0 += eval_a(i, j) * u[j];
            s1 += eval_a(i, j + 1) * u[j + 1];
        }
        if (j < n) s0 += eval_a(i, j) * u[j];
        out[i] = s0 + s1;
    }
}

static void eval_at_times_u(size_t n, const double *restrict u, double *restrict out) {
    for (size_t i = 0; i < n; i++) {
        double s0 = 0.0, s1 = 0.0;
        size_t j = 0;
        for (; j + 1 < n; j += 2) {
            s0 += eval_a(j, i) * u[j];
            s1 += eval_a(j + 1, i) * u[j + 1];
        }
        if (j < n) s0 += eval_a(j, i) * u[j];
        out[i] = s0 + s1;
    }
}

int main(int argc, char **argv) {
    (void)argv;
    size_t extra = argc > 1 ? (size_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 1500 + extra * 10;

    double *u = (double *)malloc(n * sizeof(double));
    double *v = (double *)malloc(n * sizeof(double));
    double *tmp = (double *)malloc(n * sizeof(double));
    if (!u || !v || !tmp) return 1;
    for (size_t i = 0; i < n; i++) u[i] = 1.0;

    for (int iter = 0; iter < 10; iter++) {
        eval_a_times_u(n, u, tmp);
        eval_at_times_u(n, tmp, v);
        eval_a_times_u(n, v, tmp);
        eval_at_times_u(n, tmp, u);
    }

    double vbv = 0.0, vv = 0.0;
    for (size_t i = 0; i < n; i++) {
        vbv += u[i] * v[i];
        vv += v[i] * v[i];
    }
    double scaled = sqrt(vbv / vv) * 1000000000.0;
    printf("spectral=%.6f\n", scaled);
    free(u);
    free(v);
    free(tmp);
    return 0;
}
