#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    (void)argv;
    size_t extra = argc > 1 ? (size_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 400 + extra * 8;
    const size_t total = n * n;
    const double nf = (double)n;

    double *a = (double *)malloc(total * sizeof(double));
    if (!a) return 1;

    for (size_t i = 0; i < n; i++) {
        for (size_t j = 0; j < n; j++) {
            a[i * n + j] = (i == j) ? (nf + 1.0) : (1.0 / (1.0 + (double)((i + j) % 29)));
        }
    }

    for (size_t i = 0; i < n; i++) {
        for (size_t j = 0; j < i; j++) {
            double s = a[i * n + j];
            for (size_t k = 0; k < j; k++) {
                s -= a[i * n + k] * a[k * n + j];
            }
            a[i * n + j] = s / a[j * n + j];
        }
        for (size_t j = i; j < n; j++) {
            double s = a[i * n + j];
            for (size_t k = 0; k < i; k++) {
                s -= a[i * n + k] * a[k * n + j];
            }
            a[i * n + j] = s;
        }
    }

    double sum = 0.0;
    for (size_t idx = 0; idx < total; idx++) {
        sum += a[idx] * (double)((idx % 13) + 1);
    }

    printf("lu_decomp=%.6f\n", sum);
    free(a);
    return 0;
}
