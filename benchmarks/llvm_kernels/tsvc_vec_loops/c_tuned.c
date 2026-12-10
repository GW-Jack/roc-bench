#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

static void run_kernels(double *restrict a, const double *restrict b, double *restrict c, const double *restrict d, size_t n, uint64_t reps, double *out_sum, uint64_t *out_idx) {
    double red_sum = 0.0;
    uint64_t argmax_sum = 0;

    for (uint64_t r = 0; r < reps; r++) {
        for (size_t k = 0; k < n; k++) a[k] = b[k] + c[k] * 0.5;
        for (size_t k = 1; k < n; k += 2) a[k] = a[k - 1] + b[k] * 0.25;
        for (size_t k = 0; k < n; k++) a[k] += (b[k] > 0.0 ? b[k] * c[k] : 0.0);
        for (size_t k = 0; k + 1 < n; k++) {
            if (b[k] < 0.0) c[k + 1] = a[k] + d[k] * 0.125;
            else a[k] = c[k] + d[k] * 0.125;
        }
        for (size_t k = 0; k + 1 < n; k++) a[k] = a[k + 1] + b[k] * 0.0625;

        double s = 0.0, dot = 0.0, best_v = a[0];
        uint64_t best_i = 0;
        for (size_t k = 0; k < n; k++) {
            double av = a[k];
            s += av;
            dot += av * d[k];
            if (av > best_v) { best_v = av; best_i = (uint64_t)k; }
        }
        red_sum += (s + dot) * 0.001 + best_v;
        argmax_sum += best_i;
    }
    *out_sum = red_sum;
    *out_idx = argmax_sum;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 32768;
    const uint64_t reps = 50ULL + extra * 2ULL;

    double *a = (double *)malloc(n * sizeof(double));
    double *b = (double *)malloc(n * sizeof(double));
    double *c = (double *)malloc(n * sizeof(double));
    double *d = (double *)malloc(n * sizeof(double));

    uint64_t rng = 0x123456789abcdef1ULL + extra * 4093ULL;
    for (size_t i = 0; i < n; i++) {
        rng = lcg_next(rng); a[i] = ((double)((rng >> 24) % 2001ULL) - 1000.0) * 0.001;
        rng = lcg_next(rng); b[i] = ((double)((rng >> 24) % 2001ULL) - 1000.0) * 0.001;
        rng = lcg_next(rng); c[i] = ((double)((rng >> 24) % 2001ULL) - 1000.0) * 0.001;
        rng = lcg_next(rng); d[i] = ((double)((rng >> 24) % 2001ULL) - 1000.0) * 0.001;
    }

    double red_sum = 0.0;
    uint64_t argmax_sum = 0;
    run_kernels(a, b, c, d, n, reps, &red_sum, &argmax_sum);

    printf("tsvc_vec_loops:%llu:%llu=%.12g\n",
           (unsigned long long)reps, (unsigned long long)argmax_sum, red_sum);
    free(a); free(b); free(c); free(d);
    return 0;
}
