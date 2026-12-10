#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static void jacobi_step(const double * restrict src, double * restrict dst, size_t n) {
    for (size_t i = 1; i < n - 1; i++) {
        const double * restrict up = src + (i - 1) * n;
        const double * restrict mid = src + i * n;
        const double * restrict dn = src + (i + 1) * n;
        double * restrict out = dst + i * n;
        for (size_t j = 1; j < n - 1; j++) {
            out[j] = 0.2 * (mid[j] + mid[j - 1] + mid[j + 1] + dn[j] + up[j]);
        }
    }
}

int main(int argc, char **argv) {
    (void)argv;
    size_t extra = argc > 1 ? (size_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 512 + extra * 8;
    const size_t tsteps = 80;
    const size_t total = n * n;
    const double nf = (double)n;

    double *a = (double *)malloc(total * sizeof(double));
    double *b = (double *)malloc(total * sizeof(double));
    if (!a || !b) return 1;

    for (size_t i = 0; i < n; i++) {
        for (size_t j = 0; j < n; j++) {
            a[i * n + j] = (double)(i * (j + 2) + 2) / nf;
            b[i * n + j] = (double)(i * (j + 3) + 3) / nf;
        }
    }

    for (size_t t = 0; t < tsteps; t++) {
        jacobi_step(a, b, n);
        jacobi_step(b, a, n);
    }

    double sum = 0.0;
    for (size_t idx = 0; idx < total; idx++) {
        sum += a[idx] * (double)((idx % 17) + 1);
    }

    printf("jacobi_2d=%.6f\n", sum);
    free(a);
    free(b);
    return 0;
}
