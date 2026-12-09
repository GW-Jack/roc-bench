#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

// Structure-of-Arrays SIMD-friendly vectorized RK4 integrator across all trajectories simultaneously
int main(int argc, char **argv) {
    (void)argv;
    size_t extra = argc > 1 ? (size_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t trajs = 4000 + extra * 100;
    const size_t steps = 500;
    const double dt = 0.002;
    const double half = dt * 0.5;
    const double c = dt / 6.0;
    const double sigma = 10.0;
    const double rho = 28.0;
    const double beta = 8.0 / 3.0;

    double * restrict xs = (double *)malloc(trajs * sizeof(double));
    double * restrict ys = (double *)malloc(trajs * sizeof(double));
    double * restrict zs = (double *)malloc(trajs * sizeof(double));
    if (!xs || !ys || !zs) return 1;

    for (size_t i = 0; i < trajs; i++) {
        double fi = (double)i / (double)trajs;
        xs[i] = 1.0 + fi * 2.0;
        ys[i] = 1.0 - fi * 1.5;
        zs[i] = 1.0 + fi * 3.0;
    }

    for (size_t t = 0; t < steps; t++) {
        for (size_t i = 0; i < trajs; i++) {
            double x = xs[i], y = ys[i], z = zs[i];
            double k1x = sigma * (y - x);
            double k1y = x * (rho - z) - y;
            double k1z = x * y - beta * z;

            double x2 = x + half * k1x, y2 = y + half * k1y, z2 = z + half * k1z;
            double k2x = sigma * (y2 - x2);
            double k2y = x2 * (rho - z2) - y2;
            double k2z = x2 * y2 - beta * z2;

            double x3 = x + half * k2x, y3 = y + half * k2y, z3 = z + half * k2z;
            double k3x = sigma * (y3 - x3);
            double k3y = x3 * (rho - z3) - y3;
            double k3z = x3 * y3 - beta * z3;

            double x4 = x + dt * k3x, y4 = y + dt * k3y, z4 = z + dt * k3z;
            double k4x = sigma * (y4 - x4);
            double k4y = x4 * (rho - z4) - y4;
            double k4z = x4 * y4 - beta * z4;

            xs[i] = x + c * (k1x + 2.0 * k2x + 2.0 * k3x + k4x);
            ys[i] = y + c * (k1y + 2.0 * k2y + 2.0 * k3y + k4y);
            zs[i] = z + c * (k1z + 2.0 * k2z + 2.0 * k3z + k4z);
        }
    }

    double sum = 0.0;
    for (size_t i = 0; i < trajs; i++) {
        sum += xs[i] * 0.7 + ys[i] * 0.5 + zs[i] * 0.3;
    }

    printf("rk4_ode=%.6f\n", sum);
    free(zs); free(ys); free(xs);
    return 0;
}
