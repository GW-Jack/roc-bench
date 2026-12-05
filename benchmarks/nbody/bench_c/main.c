#include <math.h>
#include <stdint.h>
#include <stdio.h>

int main(void) {
    double x0 = 0.0, y0 = 0.0, vx0 = 0.0, vy0 = 0.0;
    double x1 = 1.0, y1 = 0.0, vx1 = 0.0, vy1 = 0.95;
    double x2 = -1.5, y2 = 0.3, vx2 = 0.1, vy2 = -0.75;

    const double dt = 0.001;
    const double m0 = 1.0, m1 = 0.01, m2 = 0.02;
    const double eps = 1.0e-4;

    for (uint64_t step = 0; step < 200000; step++) {
        double dx01 = x1 - x0, dy01 = y1 - y0;
        double r01 = sqrt(dx01 * dx01 + dy01 * dy01 + eps);
        double mag01 = dt / (r01 * r01 * r01);
        vx0 += dx01 * m1 * mag01;
        vy0 += dy01 * m1 * mag01;
        vx1 -= dx01 * m0 * mag01;
        vy1 -= dy01 * m0 * mag01;

        double dx02 = x2 - x0, dy02 = y2 - y0;
        double r02 = sqrt(dx02 * dx02 + dy02 * dy02 + eps);
        double mag02 = dt / (r02 * r02 * r02);
        vx0 += dx02 * m2 * mag02;
        vy0 += dy02 * m2 * mag02;
        vx2 -= dx02 * m0 * mag02;
        vy2 -= dy02 * m0 * mag02;

        double dx12 = x2 - x1, dy12 = y2 - y1;
        double r12 = sqrt(dx12 * dx12 + dy12 * dy12 + eps);
        double mag12 = dt / (r12 * r12 * r12);
        vx1 += dx12 * m2 * mag12;
        vy1 += dy12 * m2 * mag12;
        vx2 -= dx12 * m1 * mag12;
        vy2 -= dy12 * m1 * mag12;

        x0 += dt * vx0; y0 += dt * vy0;
        x1 += dt * vx1; y1 += dt * vy1;
        x2 += dt * vx2; y2 += dt * vy2;
    }

    int64_t checksum = (int64_t)llround((x0 + y0 + x1 + y1 + x2 + y2) * 10000.0);
    printf("%lld\n", (long long)checksum);
    return 0;
}
