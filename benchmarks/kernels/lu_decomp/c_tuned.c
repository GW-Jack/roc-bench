#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static void lu_factor(double * restrict a, size_t n) {
    // Row-oriented Gaussian elimination (kij order) for contiguous inner loop vectorization
    for (size_t k = 0; k < n; k++) {
        const double * restrict k_row = a + k * n;
        const double inv_piv = 1.0 / k_row[k];
        for (size_t i = k + 1; i < n; i++) {
            double * restrict i_row = a + i * n;
            const double mult = i_row[k] * inv_piv;
            i_row[k] = mult;
            for (size_t j = k + 1; j < n; j++) {
                i_row[j] -= mult * k_row[j];
            }
        }
    }
}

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

    lu_factor(a, n);

    double sum = 0.0;
    for (size_t idx = 0; idx < total; idx++) {
        sum += a[idx] * (double)((idx % 13) + 1);
    }

    printf("lu_decomp=%.6f\n", sum);
    free(a);
    return 0;
}
