#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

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
        for (size_t i = 1; i < n - 1; i++) {
            for (size_t j = 1; j < n - 1; j++) {
                b[i * n + j] = 0.2 * (
                    a[i * n + j]
                    + a[i * n + j - 1]
                    + a[i * n + j + 1]
                    + a[(i + 1) * n + j]
                    + a[(i - 1) * n + j]
                );
            }
        }
        for (size_t i = 1; i < n - 1; i++) {
            for (size_t j = 1; j < n - 1; j++) {
                a[i * n + j] = 0.2 * (
                    b[i * n + j]
                    + b[i * n + j - 1]
                    + b[i * n + j + 1]
                    + b[(i + 1) * n + j]
                    + b[(i - 1) * n + j]
                );
            }
        }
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
