#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static const double PI = 3.14159265358979323846;

typedef struct { double x, y, z; } Vec3;

typedef struct {
    double cx[32], cy[32], cz[32], r2[32], inv_r[32], refl[32], col[32];
} SceneSOA;

static inline double vdot(Vec3 a, Vec3 b) {
    return a.x * b.x + a.y * b.y + a.z * b.z;
}

static inline Vec3 vnorm(Vec3 v) {
    double inv = 1.0 / sqrt(v.x * v.x + v.y * v.y + v.z * v.z);
    return (Vec3){v.x * inv, v.y * inv, v.z * inv};
}

static bool in_shadow_soa(const SceneSOA * restrict s, Vec3 ro, Vec3 rd) {
    for (int i = 0; i < 32; i++) {
        double ocx = ro.x - s->cx[i];
        double ocy = ro.y - s->cy[i];
        double ocz = ro.z - s->cz[i];
        double b = ocx * rd.x + ocy * rd.y + ocz * rd.z;
        double c = ocx * ocx + ocy * ocy + ocz * ocz - s->r2[i];
        double disc = b * b - c;
        if (disc > 0.0) {
            double sd = sqrt(disc);
            if ((-b - sd) > 1e-4 || (-b + sd) > 1e-4) return true;
        }
    }
    return false;
}

static double trace_soa(const SceneSOA * restrict s, Vec3 light_dir, Vec3 ro, Vec3 rd, int depth) {
    double best_t = 1e9;
    int best_idx = -2; // -2 none, -1 plane, >=0 sphere
    if (rd.y < -1e-6) {
        double tp = (-1.5 - ro.y) / rd.y;
        if (tp > 1e-4 && tp < best_t) {
            best_t = tp;
            best_idx = -1;
        }
    }
    for (int i = 0; i < 32; i++) {
        double ocx = ro.x - s->cx[i];
        double ocy = ro.y - s->cy[i];
        double ocz = ro.z - s->cz[i];
        double b = ocx * rd.x + ocy * rd.y + ocz * rd.z;
        double c = ocx * ocx + ocy * ocy + ocz * ocz - s->r2[i];
        double disc = b * b - c;
        if (disc > 0.0) {
            double sd = sqrt(disc);
            double t0 = -b - sd;
            double t = t0 > 1e-4 ? t0 : (-b + sd);
            if (t > 1e-4 && t < best_t) {
                best_t = t;
                best_idx = i;
            }
        }
    }
    if (best_idx == -2) {
        return 0.15 + 0.35 * (rd.y > 0.0 ? rd.y : 0.0);
    }
    Vec3 n;
    double refl, col;
    if (best_idx == -1) {
        n = (Vec3){0.0, 1.0, 0.0};
        refl = 0.35;
        double px = ro.x + rd.x * best_t;
        double pz = ro.z + rd.z * best_t;
        col = 0.5 + 0.3 * sin(px * 1.5) * cos(pz * 1.5);
    } else {
        double inv_r = s->inv_r[best_idx];
        n = (Vec3){(ro.x + rd.x * best_t - s->cx[best_idx]) * inv_r,
                   (ro.y + rd.y * best_t - s->cy[best_idx]) * inv_r,
                   (ro.z + rd.z * best_t - s->cz[best_idx]) * inv_r};
        refl = s->refl[best_idx];
        col = s->col[best_idx];
    }
    Vec3 p = {ro.x + rd.x * best_t + n.x * 1e-4,
              ro.y + rd.y * best_t + n.y * 1e-4,
              ro.z + rd.z * best_t + n.z * 1e-4};
    double ndotl = vdot(n, light_dir);
    double diff = (ndotl > 0.0 && !in_shadow_soa(s, p, light_dir)) ? ndotl : 0.0;
    double local_val = col * (0.15 + 0.85 * diff);
    if (depth > 0 && refl > 0.0) {
        double dn = vdot(rd, n);
        Vec3 rr = vnorm((Vec3){rd.x - 2.0 * dn * n.x,
                               rd.y - 2.0 * dn * n.y,
                               rd.z - 2.0 * dn * n.z});
        double ref_val = trace_soa(s, light_dir, p, rr, depth - 1);
        return local_val * (1.0 - refl) + ref_val * refl;
    }
    return local_val;
}

int main(int argc, char **argv) {
    (void)argv;
    size_t extra = argc > 1 ? (size_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t w = 320;
    const size_t h = 240 + extra * 4;

    SceneSOA scene;
    for (int i = 0; i < 32; i++) {
        double fi = (double)i;
        double ang = fi * 0.61803398875 * 2.0 * PI;
        double rad = 1.2 + (fi / 32.0) * 4.5;
        double r = 0.35 + (double)(i % 4) * 0.12;
        scene.cx[i] = cos(ang) * rad;
        scene.cy[i] = -0.8 + (double)(i % 5) * 0.55;
        scene.cz[i] = 5.5 + sin(ang) * rad;
        scene.r2[i] = r * r;
        scene.inv_r[i] = 1.0 / r;
        scene.refl[i] = (i % 3 == 0) ? 0.55 : 0.2;
        scene.col[i] = 0.35 + (double)(i % 7) * 0.09;
    }

    Vec3 light_dir = vnorm((Vec3){0.55, 0.78, -0.32});
    Vec3 cam = {0.0, 0.6, -2.2};
    double aspect = (double)w / (double)h;

    double sum = 0.0;
    for (size_t y = 0; y < h; y++) {
        double ndc_y = 1.0 - 2.0 * ((double)y + 0.5) / (double)h;
        for (size_t x = 0; x < w; x++) {
            double ndc_x = (2.0 * ((double)x + 0.5) / (double)w - 1.0) * aspect;
            Vec3 rd = vnorm((Vec3){ndc_x, ndc_y, 1.6});
            sum += trace_soa(&scene, light_dir, cam, rd, 3);
        }
    }

    printf("ray_sphere=%.6f\n", sum);
    return 0;
}
