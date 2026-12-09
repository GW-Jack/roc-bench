#include <stdint.h>
#include <stdio.h>

typedef struct {
    double x, y, z;
} State;

static inline State deriv(State s) {
    const double sigma = 10.0;
    const double rho = 28.0;
    const double beta = 8.0 / 3.0;
    return (State){
        sigma * (s.y - s.x),
        s.x * (rho - s.z) - s.y,
        s.x * s.y - beta * s.z
    };
}

static inline State rk4_step(State s, double dt) {
    double half = dt * 0.5;
    State k1 = deriv(s);
    State k2 = deriv((State){s.x + half * k1.x, s.y + half * k1.y, s.z + half * k1.z});
    State k3 = deriv((State){s.x + half * k2.x, s.y + half * k2.y, s.z + half * k2.z});
    State k4 = deriv((State){s.x + dt * k3.x, s.y + dt * k3.y, s.z + dt * k3.z});
    double c = dt / 6.0;
    return (State){
        s.x + c * (k1.x + 2.0 * k2.x + 2.0 * k3.x + k4.x),
        s.y + c * (k1.y + 2.0 * k2.y + 2.0 * k3.y + k4.y),
        s.z + c * (k1.z + 2.0 * k2.z + 2.0 * k3.z + k4.z)
    };
}

int main(int argc, char **argv) {
    (void)argv;
    size_t extra = argc > 1 ? (size_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t trajs = 4000 + extra * 100;
    const size_t steps = 500;
    const double dt = 0.002;

    double sum = 0.0;
    for (size_t i = 0; i < trajs; i++) {
        double fi = (double)i / (double)trajs;
        State s = {1.0 + fi * 2.0, 1.0 - fi * 1.5, 1.0 + fi * 3.0};
        for (size_t t = 0; t < steps; t++) {
            s = rk4_step(s, dt);
        }
        sum += s.x * 0.7 + s.y * 0.5 + s.z * 0.3;
    }

    printf("rk4_ode=%.6f\n", sum);
    return 0;
}
