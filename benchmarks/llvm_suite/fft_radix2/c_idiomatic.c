#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static const double PI = 3.14159265358979323846;

static void fft_transform(size_t n, double *re, double *im, double dir) {
    size_t j = 0;
    for (size_t i = 1; i < n; i++) {
        size_t bit = n >> 1;
        while (j >= bit) {
            j -= bit;
            bit >>= 1;
        }
        j += bit;
        if (i < j) {
            double tr = re[i];
            double ti = im[i];
            re[i] = re[j];
            im[i] = im[j];
            re[j] = tr;
            im[j] = ti;
        }
    }

    for (size_t len = 2; len <= n; len <<= 1) {
        const size_t half = len >> 1;
        const double ang = dir * 2.0 * PI / (double)len;
        const double wlen_re = cos(ang);
        const double wlen_im = sin(ang);

        for (size_t start = 0; start < n; start += len) {
            double wre = 1.0;
            double wim = 0.0;
            for (size_t k = 0; k < half; k++) {
                const size_t idx_u = start + k;
                const size_t idx_v = idx_u + half;
                const double ure = re[idx_u];
                const double uim = im[idx_u];
                const double vre0 = re[idx_v];
                const double vim0 = im[idx_v];
                const double vre = vre0 * wre - vim0 * wim;
                const double vim = vre0 * wim + vim0 * wre;

                re[idx_u] = ure + vre;
                im[idx_u] = uim + vim;
                re[idx_v] = ure - vre;
                im[idx_v] = uim - vim;

                const double next_wre = wre * wlen_re - wim * wlen_im;
                const double next_wim = wre * wlen_im + wim * wlen_re;
                wre = next_wre;
                wim = next_wim;
            }
        }
    }
}

int main(int argc, char **argv) {
    (void)argv;
    size_t extra = argc > 1 ? (size_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 65536;
    const size_t reps = 10 + extra;
    const double inv_n = 1.0 / (double)n;

    double *re = (double *)malloc(n * sizeof(double));
    double *im = (double *)malloc(n * sizeof(double));
    if (!re || !im) return 1;

    for (size_t i = 0; i < n; i++) {
        re[i] = (double)((i * 7 + extra) % 101) * 0.01 - 0.5;
        im[i] = (double)((i * 13 + 3) % 97) * 0.01 - 0.5;
    }

    double energy = 0.0;
    for (size_t rep = 0; rep < reps; rep++) {
        fft_transform(n, re, im, -1.0);
        for (size_t s = 0; s < n; s += 64) {
            energy += (re[s] * re[s] + im[s] * im[s]) * inv_n;
        }
        fft_transform(n, re, im, 1.0);
        for (size_t k = 0; k < n; k++) {
            re[k] *= inv_n;
            im[k] *= inv_n;
        }
    }

    printf("fft_radix2=%.6f\n", energy);
    free(re);
    free(im);
    return 0;
}
