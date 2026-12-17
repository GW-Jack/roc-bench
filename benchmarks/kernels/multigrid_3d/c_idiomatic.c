#pragma STDC FP_CONTRACT OFF
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline size_t idx3(size_t n, size_t z, size_t y, size_t x) {
    return (z * n + y) * n + x;
}

static void smooth_3d(double *u, const double *rhs, size_t n, double h2, int iters) {
    size_t total = n * n * n;
    double *un = (double *)calloc(total, sizeof(double));
    const double w = 2.0 / 3.0, inv6 = 1.0 / 6.0;
    for (int it = 0; it < iters; it++) {
        for (size_t z = 1; z + 1 < n; z++) {
            for (size_t y = 1; y + 1 < n; y++) {
                size_t row = (z * n + y) * n;
                for (size_t x = 1; x + 1 < n; x++) {
                    size_t c = row + x;
                    double nb = u[c - 1] + u[c + 1] + u[c - n] + u[c + n] + u[c - n * n] + u[c + n * n];
                    double jac = (nb + h2 * rhs[c]) * inv6;
                    un[c] = (1.0 - w) * u[c] + w * jac;
                }
            }
        }
        for (size_t i = 0; i < total; i++) u[i] = un[i];
    }
    free(un);
}

static void residual_3d(const double *u, const double *rhs, double *r, size_t n, double inv_h2) {
    size_t total = n * n * n;
    for (size_t i = 0; i < total; i++) r[i] = 0.0;
    for (size_t z = 1; z + 1 < n; z++) {
        for (size_t y = 1; y + 1 < n; y++) {
            size_t row = (z * n + y) * n;
            for (size_t x = 1; x + 1 < n; x++) {
                size_t c = row + x;
                double nb = u[c - 1] + u[c + 1] + u[c - n] + u[c + n] + u[c - n * n] + u[c + n * n];
                r[c] = rhs[c] - (6.0 * u[c] - nb) * inv_h2;
            }
        }
    }
}

static void restrict_3d(const double *fine, double *coarse, size_t n) {
    size_t nc = (n + 1) / 2;
    for (size_t i = 0; i < nc * nc * nc; i++) coarse[i] = 0.0;
    for (size_t cz = 1; cz + 1 < nc; cz++) {
        size_t fz = cz * 2;
        for (size_t cy = 1; cy + 1 < nc; cy++) {
            size_t fy = cy * 2;
            for (size_t cx = 1; cx + 1 < nc; cx++) {
                size_t fx = cx * 2;
                size_t fc = idx3(n, fz, fy, fx);
                double nb = fine[fc - 1] + fine[fc + 1] + fine[fc - n] + fine[fc + n] + fine[fc - n * n] + fine[fc + n * n];
                coarse[idx3(nc, cz, cy, cx)] = 0.5 * fine[fc] + nb / 12.0;
            }
        }
    }
}

static void prolong_add_3d(double *u, const double *coarse, size_t n) {
    size_t nc = (n + 1) / 2;
    for (size_t cz = 0; cz + 1 < nc; cz++) {
        size_t fz = cz * 2;
        for (size_t cy = 0; cy + 1 < nc; cy++) {
            size_t fy = cy * 2;
            for (size_t cx = 0; cx + 1 < nc; cx++) {
                size_t fx = cx * 2;
                double c000 = coarse[idx3(nc, cz, cy, cx)];
                double c001 = coarse[idx3(nc, cz, cy, cx + 1)];
                double c010 = coarse[idx3(nc, cz, cy + 1, cx)];
                double c011 = coarse[idx3(nc, cz, cy + 1, cx + 1)];
                double c100 = coarse[idx3(nc, cz + 1, cy, cx)];
                double c101 = coarse[idx3(nc, cz + 1, cy, cx + 1)];
                double c110 = coarse[idx3(nc, cz + 1, cy + 1, cx)];
                double c111 = coarse[idx3(nc, cz + 1, cy + 1, cx + 1)];

                if (fz > 0 && fy > 0 && fx > 0) u[idx3(n, fz, fy, fx)] += c000;
                if (fz > 0 && fy > 0 && fx + 1 < n - 1) u[idx3(n, fz, fy, fx + 1)] += 0.5 * (c000 + c001);
                if (fz > 0 && fy + 1 < n - 1 && fx > 0) u[idx3(n, fz, fy + 1, fx)] += 0.5 * (c000 + c010);
                if (fz > 0 && fy + 1 < n - 1 && fx + 1 < n - 1) u[idx3(n, fz, fy + 1, fx + 1)] += 0.25 * (c000 + c001 + c010 + c011);
                if (fz + 1 < n - 1 && fy > 0 && fx > 0) u[idx3(n, fz + 1, fy, fx)] += 0.5 * (c000 + c100);
                if (fz + 1 < n - 1 && fy > 0 && fx + 1 < n - 1) u[idx3(n, fz + 1, fy, fx + 1)] += 0.25 * (c000 + c001 + c100 + c101);
                if (fz + 1 < n - 1 && fy + 1 < n - 1 && fx > 0) u[idx3(n, fz + 1, fy + 1, fx)] += 0.25 * (c000 + c010 + c100 + c110);
                if (fz + 1 < n - 1 && fy + 1 < n - 1 && fx + 1 < n - 1) u[idx3(n, fz + 1, fy + 1, fx + 1)] += 0.125 * (c000 + c001 + c010 + c011 + c100 + c101 + c110 + c111);
            }
        }
    }
}

static void vcycle(double *u, const double *rhs, size_t n, double h) {
    double h2 = h * h;
    if (n <= 5) {
        smooth_3d(u, rhs, n, h2, 12);
        return;
    }
    smooth_3d(u, rhs, n, h2, 2);
    size_t total = n * n * n;
    size_t nc = (n + 1) / 2;
    size_t nct = nc * nc * nc;
    double *res = (double *)malloc(total * sizeof(double));
    double *rc = (double *)malloc(nct * sizeof(double));
    double *ec = (double *)calloc(nct, sizeof(double));
    residual_3d(u, rhs, res, n, 1.0 / h2);
    restrict_3d(res, rc, n);
    vcycle(ec, rc, nc, h * 2.0);
    prolong_add_3d(u, ec, n);
    smooth_3d(u, rhs, n, h2, 2);
    free(res); free(rc); free(ec);
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n = 33;
    const uint64_t cycles = 50ULL + extra * 4ULL;
    const size_t total = n * n * n;
    const double h = 1.0 / (double)(n - 1);

    double *rhs = (double *)calloc(total, sizeof(double));
    double *u = (double *)calloc(total, sizeof(double));
    for (size_t z = 1; z + 1 < n; z++) {
        double zf = (double)z * h - 0.5;
        for (size_t y = 1; y + 1 < n; y++) {
            double yf = (double)y * h - 0.5;
            for (size_t x = 1; x + 1 < n; x++) {
                double xf = (double)x * h - 0.5;
                double r2 = xf * xf + yf * yf + zf * zf;
                rhs[idx3(n, z, y, x)] = (1.0 - 4.0 * r2) * (((x + y + z) % 2 == 0) ? 1.0 : 0.75);
            }
        }
    }

    for (uint64_t c = 0; c < cycles; c++) vcycle(u, rhs, n, h);

    double *res = (double *)malloc(total * sizeof(double));
    residual_3d(u, rhs, res, n, 1.0 / (h * h));
    double u_norm = 0.0, r_norm = 0.0;
    for (size_t k = 0; k < total; k++) { u_norm += u[k] * u[k]; r_norm += res[k] * res[k]; }
    double metric = sqrt(u_norm) + sqrt(r_norm) * 0.001;
    printf("multigrid_3d:%zu:%llu=%.12g\n", n, (unsigned long long)cycles, metric);
    free(rhs); free(u); free(res);
    return 0;
}
