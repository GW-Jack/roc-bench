#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static double spmv_dot(const uint32_t * restrict row_ptr,
                       const uint32_t * restrict col_idx,
                       const double * restrict vals,
                       const double * restrict p,
                       double * restrict ap,
                       size_t m) {
    double pap = 0.0;
    for (size_t row = 0; row < m; row++) {
        uint32_t s = row_ptr[row];
        uint32_t e = row_ptr[row + 1];
        double acc = 0.0;
        for (uint32_t k = s; k < e; k++) {
            acc += vals[k] * p[col_idx[k]];
        }
        ap[row] = acc;
        pap += p[row] * acc;
    }
    return pap;
}

int main(int argc, char **argv) {
    (void)argv;
    size_t extra = argc > 1 ? (size_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t g = 160 + extra * 2;
    const size_t m = g * g;
    const size_t iters = 120;

    uint32_t *row_ptr = (uint32_t *)malloc((m + 1) * sizeof(uint32_t));
    uint32_t *col_idx = (uint32_t *)malloc(m * 5 * sizeof(uint32_t));
    double *vals = (double *)malloc(m * 5 * sizeof(double));
    double *x = (double *)calloc(m, sizeof(double));
    double *res = (double *)malloc(m * sizeof(double));
    double *p = (double *)malloc(m * sizeof(double));
    double *ap = (double *)malloc(m * sizeof(double));
    if (!row_ptr || !col_idx || !vals || !x || !res || !p || !ap) return 1;

    uint32_t nnz = 0;
    row_ptr[0] = 0;
    for (size_t r = 0; r < g; r++) {
        for (size_t c = 0; c < g; c++) {
            uint32_t idx = (uint32_t)(r * g + c);
            if (r > 0) { col_idx[nnz] = idx - (uint32_t)g; vals[nnz++] = -1.0; }
            if (c > 0) { col_idx[nnz] = idx - 1; vals[nnz++] = -1.0; }
            col_idx[nnz] = idx; vals[nnz++] = 4.05;
            if (c + 1 < g) { col_idx[nnz] = idx + 1; vals[nnz++] = -1.0; }
            if (r + 1 < g) { col_idx[nnz] = idx + (uint32_t)g; vals[nnz++] = -1.0; }
            row_ptr[idx + 1] = nnz;
        }
    }

    double rz = 0.0;
    for (size_t i = 0; i < m; i++) {
        double bi = 1.0 + (double)(i % 17) * 0.05;
        res[i] = bi;
        p[i] = bi;
        rz += bi * bi;
    }

    for (size_t it = 0; it < iters; it++) {
        double pap = spmv_dot(row_ptr, col_idx, vals, p, ap, m);
        double alpha = rz / pap;
        double rz_new = 0.0;
        for (size_t j = 0; j < m; j++) {
            x[j] += alpha * p[j];
            double nr = res[j] - alpha * ap[j];
            res[j] = nr;
            rz_new += nr * nr;
        }
        double beta = rz_new / rz;
        rz = rz_new;
        for (size_t j = 0; j < m; j++) {
            p[j] = res[j] + beta * p[j];
        }
    }

    double sum = 0.0;
    for (size_t idx = 0; idx < m; idx++) {
        sum += x[idx] * (double)((idx % 13) + 1);
    }

    printf("cg_spmv=%.6f\n", sum);
    free(ap); free(p); free(res); free(x); free(vals); free(col_idx); free(row_ptr);
    return 0;
}
