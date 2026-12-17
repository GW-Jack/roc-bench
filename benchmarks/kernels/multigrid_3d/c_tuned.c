#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static inline size_t idx3(size_t n, size_t z, size_t y, size_t x) {
    return (z * n + y) * n + x;
}

typedef struct {
    double *u[4], *tmp[4], *rhs[4], *res[4];
    size_t n[4];
} MGLevels;

static void smooth_3d(double *restrict u, double *restrict un, const double *restrict rhs, size_t n, double h2, int iters) {
    size_t n2 = n * n;
    const double w = 2.0 / 3.0, omw = 1.0 / 3.0, winv6 = (2.0 / 3.0) / 6.0;
    for (int it = 0; it < iters; it++) {
        for (size_t z = 1; z + 1 < n; z++) {
            for (size_t y = 1; y + 1 < n; y++) {
                size_t row = (z * n + y) * n;
                for (size_t x = 1; x + 1 < n; x++) {
                    size_t c = row + x;
                    double nb = u[c - 1] + u[c + 1] + u[c - n] + u[c + n] + u[c - n2] + u[c + n2];
                    un[c] = omw * u[c] + winv6 * (nb + h2 * rhs[c]);
                }
            }
        }
        memcpy(u, un, n * n2 * sizeof(double));
    }
}

static void residual_3d(const double *restrict u, const double *restrict rhs, double *restrict r, size_t n, double inv_h2) {
    size_t n2 = n * n;
    for (size_t z = 1; z + 1 < n; z++) {
        for (size_t y = 1; y + 1 < n; y++) {
            size_t row = (z * n + y) * n;
            for (size_t x = 1; x + 1 < n; x++) {
                size_t c = row + x;
                double nb = u[c - 1] + u[c + 1] + u[c - n] + u[c + n] + u[c - n2] + u[c + n2];
                r[c] = rhs[c] - (6.0 * u[c] - nb) * inv_h2;
            }
        }
    }
}

static void vcycle_lvl(MGLevels *mg, int lvl, double h) {
    size_t n = mg->n[lvl];
    double h2 = h * h;
    if (lvl == 3) {
        smooth_3d(mg->u[lvl], mg->tmp[lvl], mg->rhs[lvl], n, h2, 12);
        return;
    }
    smooth_3d(mg->u[lvl], mg->tmp[lvl], mg->rhs[lvl], n, h2, 2);
    residual_3d(mg->u[lvl], mg->rhs[lvl], mg->res[lvl], n, 1.0 / h2);

    size_t nc = mg->n[lvl + 1];
    double *restrict rc = mg->rhs[lvl + 1];
    const double *restrict fine = mg->res[lvl];
    size_t n2 = n * n;
    for (size_t cz = 1; cz + 1 < nc; cz++) {
        for (size_t cy = 1; cy + 1 < nc; cy++) {
            for (size_t cx = 1; cx + 1 < nc; cx++) {
                size_t fc = idx3(n, cz * 2, cy * 2, cx * 2);
                double nb = fine[fc - 1] + fine[fc + 1] + fine[fc - n] + fine[fc + n] + fine[fc - n2] + fine[fc + n2];
                rc[idx3(nc, cz, cy, cx)] = 0.5 * fine[fc] + nb * (1.0 / 12.0);
            }
        }
    }
    memset(mg->u[lvl + 1], 0, nc * nc * nc * sizeof(double));
    memset(mg->tmp[lvl + 1], 0, nc * nc * nc * sizeof(double));
    vcycle_lvl(mg, lvl + 1, h * 2.0);

    double *restrict u = mg->u[lvl];
    const double *restrict coarse = mg->u[lvl + 1];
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
    smooth_3d(mg->u[lvl], mg->tmp[lvl], mg->rhs[lvl], n, h2, 2);
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t cycles = 50ULL + extra * 4ULL;
    const size_t n = 33;
    const double h = 1.0 / (double)(n - 1);

    MGLevels mg;
    size_t szs[4] = {33, 17, 9, 5};
    for (int l = 0; l < 4; l++) {
        mg.n[l] = szs[l];
        size_t t = szs[l] * szs[l] * szs[l];
        mg.u[l] = (double *)calloc(t, sizeof(double));
        mg.tmp[l] = (double *)calloc(t, sizeof(double));
        mg.rhs[l] = (double *)calloc(t, sizeof(double));
        mg.res[l] = (double *)calloc(t, sizeof(double));
    }

    for (size_t z = 1; z + 1 < n; z++) {
        double zf = (double)z * h - 0.5;
        for (size_t y = 1; y + 1 < n; y++) {
            double yf = (double)y * h - 0.5;
            for (size_t x = 1; x + 1 < n; x++) {
                double xf = (double)x * h - 0.5;
                double r2 = xf * xf + yf * yf + zf * zf;
                mg.rhs[0][idx3(n, z, y, x)] = (1.0 - 4.0 * r2) * (((x + y + z) & 1) == 0 ? 1.0 : 0.75);
            }
        }
    }

    for (uint64_t c = 0; c < cycles; c++) vcycle_lvl(&mg, 0, h);
    residual_3d(mg.u[0], mg.rhs[0], mg.res[0], n, 1.0 / (h * h));
    double u_norm = 0.0, r_norm = 0.0;
    for (size_t k = 0; k < n * n * n; k++) { u_norm += mg.u[0][k] * mg.u[0][k]; r_norm += mg.res[0][k] * mg.res[0][k]; }
    printf("multigrid_3d:%zu:%llu=%.12g\n", n, (unsigned long long)cycles, sqrt(u_norm) + sqrt(r_norm) * 0.001);
    for (int l = 0; l < 4; l++) { free(mg.u[l]); free(mg.tmp[l]); free(mg.rhs[l]); free(mg.res[l]); }
    return 0;
}
