#pragma STDC FP_CONTRACT OFF
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline double wrap_delta(double d, double box_l) {
    double half = box_l * 0.5;
    if (d > half) return d - box_l;
    if (d < -half) return d + box_l;
    return d;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t nc = 6, n_cells = nc * nc * nc, per_cell = 8, n_atoms = n_cells * per_cell;
    const double box_l = 12.0, cell_l = box_l / (double)nc, rcut2 = 4.0, dt = 0.002;
    const uint64_t steps = 12ULL + extra;

    double *rx = (double *)malloc(n_atoms * sizeof(double));
    double *ry = (double *)malloc(n_atoms * sizeof(double));
    double *rz = (double *)malloc(n_atoms * sizeof(double));
    double *vx = (double *)malloc(n_atoms * sizeof(double));
    double *vy = (double *)malloc(n_atoms * sizeof(double));
    double *vz = (double *)malloc(n_atoms * sizeof(double));
    double *fx = (double *)malloc(n_atoms * sizeof(double));
    double *fy = (double *)malloc(n_atoms * sizeof(double));
    double *fz = (double *)malloc(n_atoms * sizeof(double));

    uint64_t rng = 0x243f6a8885a308d5ULL + extra * 4099ULL;
    size_t idx = 0;
    for (size_t cz = 0; cz < nc; cz++) {
        for (size_t cy = 0; cy < nc; cy++) {
            for (size_t cx = 0; cx < nc; cx++) {
                for (size_t p = 0; p < per_cell; p++) {
                    rng = rng * 6364136223846793005ULL + 1442695040888963407ULL;
                    double jx = ((double)((rng >> 24) % 101ULL) - 50.0) * 0.002;
                    rng = rng * 6364136223846793005ULL + 1442695040888963407ULL;
                    double jy = ((double)((rng >> 24) % 101ULL) - 50.0) * 0.002;
                    rng = rng * 6364136223846793005ULL + 1442695040888963407ULL;
                    double jz = ((double)((rng >> 24) % 101ULL) - 50.0) * 0.002;
                    rx[idx] = (double)cx * cell_l + ((double)(p & 1) + 0.25) * (cell_l * 0.5) + jx;
                    ry[idx] = (double)cy * cell_l + ((double)((p >> 1) & 1) + 0.25) * (cell_l * 0.5) + jy;
                    rz[idx] = (double)cz * cell_l + ((double)((p >> 2) & 1) + 0.25) * (cell_l * 0.5) + jz;
                    vx[idx] = jx * 2.0; vy[idx] = jy * 2.0; vz[idx] = jz * 2.0;
                    idx++;
                }
            }
        }
    }

    size_t *nbr_cells = (size_t *)malloc(n_cells * 27 * sizeof(size_t));
    for (size_t c = 0; c < n_cells; c++) {
        size_t cx = c % nc, cy = (c / nc) % nc, cz = c / (nc * nc);
        size_t k = 0;
        for (size_t dz = 0; dz < 3; dz++)
            for (size_t dy = 0; dy < 3; dy++)
                for (size_t dx = 0; dx < 3; dx++)
                    nbr_cells[c * 27 + k++] = ((((cz + nc - 1 + dz) % nc) * nc + ((cy + nc - 1 + dy) % nc)) * nc) + ((cx + nc - 1 + dx) % nc);
    }

    size_t *head = (size_t *)malloc(n_cells * sizeof(size_t));
    size_t *next = (size_t *)malloc(n_atoms * sizeof(size_t));
    double pot_total = 0.0, kin_total = 0.0;

    for (uint64_t st = 0; st < steps; st++) {
        for (size_t c = 0; c < n_cells; c++) head[c] = n_atoms;
        for (size_t a = 0; a < n_atoms; a++) {
            size_t ix = (size_t)(rx[a] / cell_l); if (ix >= nc) ix = nc - 1;
            size_t iy = (size_t)(ry[a] / cell_l); if (iy >= nc) iy = nc - 1;
            size_t iz = (size_t)(rz[a] / cell_l); if (iz >= nc) iz = nc - 1;
            size_t cid = (iz * nc + iy) * nc + ix;
            next[a] = head[cid];
            head[cid] = a;
            fx[a] = fy[a] = fz[a] = 0.0;
        }

        double pot = 0.0;
        for (size_t c = 0; c < n_cells; c++) {
            for (size_t i = head[c]; i < n_atoms; i = next[i]) {
                double xi = rx[i], yi = ry[i], zi = rz[i];
                double fxi = 0.0, fyi = 0.0, fzi = 0.0;
                for (size_t ni = 0; ni < 27; ni++) {
                    size_t ncid = nbr_cells[c * 27 + ni];
                    for (size_t j = head[ncid]; j < n_atoms; j = next[j]) {
                        if (j == i) continue;
                        double dx = wrap_delta(xi - rx[j], box_l);
                        double dy = wrap_delta(yi - ry[j], box_l);
                        double dz = wrap_delta(zi - rz[j], box_l);
                        double r2 = dx * dx + dy * dy + dz * dz;
                        if (r2 < rcut2 && r2 > 0.09) {
                            double inv_r2 = 1.0 / r2;
                            double inv_r6 = inv_r2 * inv_r2 * inv_r2;
                            double fmag = 24.0 * inv_r2 * inv_r6 * (2.0 * inv_r6 - 1.0);
                            fxi += fmag * dx; fyi += fmag * dy; fzi += fmag * dz;
                            pot += 2.0 * inv_r6 * (inv_r6 - 1.0);
                        }
                    }
                }
                fx[i] = fxi; fy[i] = fyi; fz[i] = fzi;
            }
        }

        double kin = 0.0;
        for (size_t u = 0; u < n_atoms; u++) {
            vx[u] += fx[u] * dt; vy[u] += fy[u] * dt; vz[u] += fz[u] * dt;
            double nrx = rx[u] + vx[u] * dt;
            double nry = ry[u] + vy[u] * dt;
            double nrz = rz[u] + vz[u] * dt;
            if (nrx < 0.0) nrx += box_l; else if (nrx >= box_l) nrx -= box_l;
            if (nry < 0.0) nry += box_l; else if (nry >= box_l) nry -= box_l;
            if (nrz < 0.0) nrz += box_l; else if (nrz >= box_l) nrz -= box_l;
            rx[u] = nrx; ry[u] = nry; rz[u] = nrz;
            kin += 0.5 * (vx[u] * vx[u] + vy[u] * vy[u] + vz[u] * vz[u]);
        }
        pot_total += pot;
        kin_total += kin;
    }

    printf("comd_neighbors:%zu:%llu=%.12g\n",
           n_atoms, (unsigned long long)steps, (pot_total + kin_total) / (double)steps);
    free(rx); free(ry); free(rz); free(vx); free(vy); free(vz); free(fx); free(fy); free(fz);
    free(nbr_cells); free(head); free(next);
    return 0;
}
