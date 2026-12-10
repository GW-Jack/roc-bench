#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline double wrap_delta(double d, double box_l) {
    double half = box_l * 0.5;
    if (d > half) d -= box_l;
    else if (d < -half) d += box_l;
    return d;
}

// Tuned AoS packed per-cell contiguous atom arrays (spatial locality + restrict)
typedef struct { double x, y, z; } Vec3;

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t nc = 6, n_cells = nc * nc * nc, per_cell = 8, n_atoms = n_cells * per_cell;
    const double box_l = 12.0, cell_l = box_l / (double)nc, inv_cell = 1.0 / cell_l, rcut2 = 4.0, dt = 0.002;
    const uint64_t steps = 12ULL + extra;

    Vec3 *restrict r = (Vec3 *)malloc(n_atoms * sizeof(Vec3));
    Vec3 *restrict v = (Vec3 *)malloc(n_atoms * sizeof(Vec3));
    Vec3 *restrict f = (Vec3 *)malloc(n_atoms * sizeof(Vec3));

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
                    r[idx] = (Vec3){
                        (double)cx * cell_l + ((double)(p & 1) + 0.25) * (cell_l * 0.5) + jx,
                        (double)cy * cell_l + ((double)((p >> 1) & 1) + 0.25) * (cell_l * 0.5) + jy,
                        (double)cz * cell_l + ((double)((p >> 2) & 1) + 0.25) * (cell_l * 0.5) + jz,
                    };
                    v[idx] = (Vec3){jx * 2.0, jy * 2.0, jz * 2.0};
                    idx++;
                }
            }
        }
    }

    uint16_t nbr_cells[216][27];
    for (size_t c = 0; c < n_cells; c++) {
        size_t cx = c % nc, cy = (c / nc) % nc, cz = c / (nc * nc), k = 0;
        for (size_t dz = 0; dz < 3; dz++)
            for (size_t dy = 0; dy < 3; dy++)
                for (size_t dx = 0; dx < 3; dx++)
                    nbr_cells[c][k++] = (uint16_t)(((((cz + nc - 1 + dz) % nc) * nc + ((cy + nc - 1 + dy) % nc)) * nc) + ((cx + nc - 1 + dx) % nc));
    }

    uint16_t cell_atoms[216][32];
    uint8_t cell_cnt[216];
    double pot_total = 0.0, kin_total = 0.0;

    for (uint64_t st = 0; st < steps; st++) {
        for (size_t c = 0; c < n_cells; c++) cell_cnt[c] = 0;
        for (size_t a = 0; a < n_atoms; a++) {
            size_t ix = (size_t)(r[a].x * inv_cell); if (ix >= nc) ix = nc - 1;
            size_t iy = (size_t)(r[a].y * inv_cell); if (iy >= nc) iy = nc - 1;
            size_t iz = (size_t)(r[a].z * inv_cell); if (iz >= nc) iz = nc - 1;
            size_t cid = (iz * nc + iy) * nc + ix;
            cell_atoms[cid][cell_cnt[cid]++] = (uint16_t)a;
        }

        double pot = 0.0;
        for (size_t c = 0; c < n_cells; c++) {
            uint8_t ci_n = cell_cnt[c];
            for (uint8_t ii = 0; ii < ci_n; ii++) {
                size_t i = cell_atoms[c][ii];
                Vec3 ri = r[i];
                double fxi = 0.0, fyi = 0.0, fzi = 0.0;
                for (int ni = 0; ni < 27; ni++) {
                    size_t ncid = nbr_cells[c][ni];
                    uint8_t cj_n = cell_cnt[ncid];
                    const uint16_t *ja = cell_atoms[ncid];
                    for (uint8_t jj = 0; jj < cj_n; jj++) {
                        size_t j = ja[jj];
                        if (j == i) continue;
                        double dx = wrap_delta(ri.x - r[j].x, box_l);
                        double dy = wrap_delta(ri.y - r[j].y, box_l);
                        double dz = wrap_delta(ri.z - r[j].z, box_l);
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
                f[i] = (Vec3){fxi, fyi, fzi};
            }
        }

        double kin = 0.0;
        for (size_t u = 0; u < n_atoms; u++) {
            v[u].x += f[u].x * dt; v[u].y += f[u].y * dt; v[u].z += f[u].z * dt;
            double nx = r[u].x + v[u].x * dt;
            double ny = r[u].y + v[u].y * dt;
            double nz = r[u].z + v[u].z * dt;
            if (nx < 0.0) nx += box_l; else if (nx >= box_l) nx -= box_l;
            if (ny < 0.0) ny += box_l; else if (ny >= box_l) ny -= box_l;
            if (nz < 0.0) nz += box_l; else if (nz >= box_l) nz -= box_l;
            r[u] = (Vec3){nx, ny, nz};
            kin += 0.5 * (v[u].x * v[u].x + v[u].y * v[u].y + v[u].z * v[u].z);
        }
        pot_total += pot;
        kin_total += kin;
    }

    printf("comd_neighbors:%zu:%llu=%.12g\n",
           n_atoms, (unsigned long long)steps, (pot_total + kin_total) / (double)steps);
    free(r); free(v); free(f);
    return 0;
}
