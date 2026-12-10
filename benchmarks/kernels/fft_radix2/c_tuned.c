#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static const double PI = 3.14159265358979323846;

static void fft_transform(size_t n, double * restrict re, double * restrict im,
                          double * restrict tw_re, double * restrict tw_im, double dir) {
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
        double wre = 1.0, wim = 0.0;
        for (size_t k = 0; k < half; k++) {
            tw_re[k] = wre;
            tw_im[k] = wim;
            double nwre = wre * wlen_re - wim * wlen_im;
            double nwim = wre * wlen_im + wim * wlen_re;
            wre = nwre;
            wim = nwim;
        }

        for (size_t start = 0; start < n; start += len) {
            double * restrict ru = re + start;
            double * restrict iu = im + start;
            double * restrict rv = ru + half;
            double * restrict iv = iu + half;
            for (size_t k = 0; k < half; k++) {
                const double ure = ru[k];
                const double uim = iu[k];
                const double vre0 = rv[k];
                const double vim0 = iv[k];
                const double tr = tw_re[k];
                const double ti = tw_im[k];
                const double vre = vre0 * tr - vim0 * ti;
                const double vim = vre0 * ti + vim0 * tr;
                ru[k] = ure + vre;
                iu[k] = uim + vim;
                rv[k] = ure - vre;
                iv[k] = uim - vim;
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
    double *tw_re = (double *)malloc((n / 2) * sizeof(double));
    double *tw_im = (double *)malloc((n / 2) * sizeof(double));
    if (!re || !im || !tw_re || !tw_im) return 1;

    for (size_t i = 0; i < n; i++) {
        re[i] = (double)((i * 7 + extra) % 101) * 0.01 - 0.5;
        im[i] = (double)((i * 13 + 3) % 97) * 0.01 - 0.5;
    }

    double energy = 0.0;
    for (size_t rep = 0; rep < reps; rep++) {
        fft_transform(n, re, im, tw_re, tw_im, -1.0);
        for (size_t s = 0; s < n; s += 64) {
            energy += (re[s] * re[s] + im[s] * im[s]) * inv_n;
        }
        fft_transform(n, re, im, tw_re, tw_im, 1.0);
        for (size_t k = 0; k < n; k++) {
            re[k] *= inv_n;
            im[k] *= inv_n;
        }
    }

    printf("fft_radix2=%.6f\n", energy);
    free(re);
    free(im);
    free(tw_re);
    free(tw_im);
    return 0;
}
