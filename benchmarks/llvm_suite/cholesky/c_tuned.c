#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static void cholesky_factor(double * restrict a, size_t n) {
    for (size_t i = 0; i < n; i++) {
        double * restrict i_row = a + i * n;
        for (size_t j = 0; j < i; j++) {
            const double * restrict j_row = a + j * n;
            double s = i_row[j];
            for (size_t k = 0; k < j; k++) {
                s -= i_row[k] * j_row[k];
            }
            i_row[j] = s / j_row[j];
        }
        double diag = i_row[i];
        for (size_t k = 0; k < i; k++) {
            diag -= i_row[k] * i_row[k];
        }
        i_row[i] = sqrt(diag);
    }
}

int main(int argc, char **argv) {
    (void)argv;
    size_t extra = argc > 1 ? (size_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 560 + extra * 8;
    const size_t total = n * n;
    const double nf = (double)n;

    double *a = (double *)malloc(total * sizeof(double));
    if (!a) return 1;

    for (size_t i = 0; i < n; i++) {
        for (size_t j = 0; j < n; j++) {
            a[i * n + j] = (i == j) ? (nf + 2.0) : (1.0 / (1.0 + (double)((i + j) % 23)));
        }
    }

    cholesky_factor(a, n);

    double sum = 0.0;
    for (size_t i = 0; i < n; i++) {
        for (size_t j = 0; j <= i; j++) {
            sum += a[i * n + j] * (double)(((i + j) % 13) + 1);
        }
    }

    printf("cholesky=%.6f\n", sum);
    free(a);
    return 0;
}
