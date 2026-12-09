#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static void seidel_step(double * restrict a, size_t n) {
    const double inv9 = 1.0 / 9.0;
    for (size_t i = 1; i < n - 1; i++) {
        const double * restrict up = a + (i - 1) * n;
        double * restrict mid = a + i * n;
        const double * restrict dn = a + (i + 1) * n;
        double left = mid[0];
        for (size_t j = 1; j < n - 1; j++) {
            double v = (up[j - 1] + up[j] + up[j + 1] +
                        left + mid[j] + mid[j + 1] +
                        dn[j - 1] + dn[j] + dn[j + 1]) * inv9;
            mid[j] = v;
            left = v;
        }
    }
}

int main(int argc, char **argv) {
    (void)argv;
    size_t extra = argc > 1 ? (size_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 480 + extra * 8;
    const size_t tsteps = 60;
    const size_t total = n * n;
    const double nf = (double)n;

    double *a = (double *)malloc(total * sizeof(double));
    if (!a) return 1;

    for (size_t i = 0; i < n; i++) {
        for (size_t j = 0; j < n; j++) {
            a[i * n + j] = (double)(i * (j + 2) + 2) / nf;
        }
    }

    for (size_t t = 0; t < tsteps; t++) {
        seidel_step(a, n);
    }

    double sum = 0.0;
    for (size_t idx = 0; idx < total; idx++) {
        sum += a[idx] * (double)((idx % 19) + 1);
    }

    printf("seidel_2d=%.6f\n", sum);
    free(a);
    return 0;
}
