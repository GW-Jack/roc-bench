#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    (void)argv;
    size_t extra = argc > 1 ? (size_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 480 + extra * 8;
    const size_t tsteps = 60;
    const size_t total = n * n;
    const double nf = (double)n;
    const double inv9 = 1.0 / 9.0;

    double *a = (double *)malloc(total * sizeof(double));
    if (!a) return 1;

    for (size_t i = 0; i < n; i++) {
        for (size_t j = 0; j < n; j++) {
            a[i * n + j] = (double)(i * (j + 2) + 2) / nf;
        }
    }

    for (size_t t = 0; t < tsteps; t++) {
        for (size_t i = 1; i < n - 1; i++) {
            for (size_t j = 1; j < n - 1; j++) {
                a[i * n + j] = (
                    a[(i - 1) * n + j - 1] + a[(i - 1) * n + j] + a[(i - 1) * n + j + 1] +
                    a[i * n + j - 1]       + a[i * n + j]       + a[i * n + j + 1] +
                    a[(i + 1) * n + j - 1] + a[(i + 1) * n + j] + a[(i + 1) * n + j + 1]
                ) * inv9;
            }
        }
    }

    double sum = 0.0;
    for (size_t idx = 0; idx < total; idx++) {
        sum += a[idx] * (double)((idx % 19) + 1);
    }

    printf("seidel_2d=%.6f\n", sum);
    free(a);
    return 0;
}
