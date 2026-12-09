#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static const double PI = 3.14159265358979323846;

typedef struct { double x, y, z; } Vec3;
typedef struct { double cx, cy, cz, r, refl, col; } Sphere;
typedef struct { bool hit; double t, nx, ny, nz, refl, col; } Hit;

static inline double vdot(Vec3 a, Vec3 b) {
    return a.x * b.x + a.y * b.y + a.z * b.z;
}

static inline Vec3 vnorm(Vec3 v) {
    double inv = 1.0 / sqrt(v.x * v.x + v.y * v.y + v.z * v.z);
    return (Vec3){v.x * inv, v.y * inv, v.z * inv};
}

static Hit intersect_scene(const Sphere *spheres, size_t count, Vec3 ro, Vec3 rd) {
    Hit best = {false, 1e9, 0.0, 1.0, 0.0, 0.0, 0.0};
    if (rd.y < -1e-6) {
        double tp = (-1.5 - ro.y) / rd.y;
        if (tp > 1e-4 && tp < best.t) {
            best.hit = true;
            best.t = tp;
            best.nx = 0.0; best.ny = 1.0; best.nz = 0.0;
            best.refl = 0.35;
            double px = ro.x + rd.x * tp;
            double pz = ro.z + rd.z * tp;
            best.col = 0.5 + 0.3 * sin(px * 1.5) * cos(pz * 1.5);
        }
    }
    for (size_t i = 0; i < count; i++) {
        const Sphere *sp = &spheres[i];
        double ocx = ro.x - sp->cx;
        double ocy = ro.y - sp->cy;
        double ocz = ro.z - sp->cz;
        double b = ocx * rd.x + ocy * rd.y + ocz * rd.z;
        double c = ocx * ocx + ocy * ocy + ocz * ocz - sp->r * sp->r;
        double disc = b * b - c;
        if (disc > 0.0) {
            double sd = sqrt(disc);
            double t0 = -b - sd;
            double t1 = -b + sd;
            double t = t0 > 1e-4 ? t0 : t1;
            if (t > 1e-4 && t < best.t) {
                best.hit = true;
                best.t = t;
                double inv_r = 1.0 / sp->r;
                best.nx = (ro.x + rd.x * t - sp->cx) * inv_r;
                best.ny = (ro.y + rd.y * t - sp->cy) * inv_r;
                best.nz = (ro.z + rd.z * t - sp->cz) * inv_r;
                best.refl = sp->refl;
                best.col = sp->col;
            }
        }
    }
    return best;
}

static bool in_shadow(const Sphere *spheres, size_t count, Vec3 ro, Vec3 rd) {
    for (size_t i = 0; i < count; i++) {
        const Sphere *sp = &spheres[i];
        double ocx = ro.x - sp->cx;
        double ocy = ro.y - sp->cy;
        double ocz = ro.z - sp->cz;
        double b = ocx * rd.x + ocy * rd.y + ocz * rd.z;
        double c = ocx * ocx + ocy * ocy + ocz * ocz - sp->r * sp->r;
        double disc = b * b - c;
        if (disc > 0.0) {
            double sd = sqrt(disc);
            if ((-b - sd) > 1e-4 || (-b + sd) > 1e-4) return true;
        }
    }
    return false;
}

static double trace(const Sphere *spheres, size_t count, Vec3 light_dir, Vec3 ro, Vec3 rd, int depth) {
    Hit h = intersect_scene(spheres, count, ro, rd);
    if (!h.hit) {
        return 0.15 + 0.35 * (rd.y > 0.0 ? rd.y : 0.0);
    }
    Vec3 p = {ro.x + rd.x * h.t + h.nx * 1e-4,
              ro.y + rd.y * h.t + h.ny * 1e-4,
              ro.z + rd.z * h.t + h.nz * 1e-4};
    Vec3 n = {h.nx, h.ny, h.nz};
    double ndotl = vdot(n, light_dir);
    double diff = (ndotl > 0.0 && !in_shadow(spheres, count, p, light_dir)) ? ndotl : 0.0;
    double local_val = h.col * (0.15 + 0.85 * diff);
    if (depth > 0 && h.refl > 0.0) {
        double dn = vdot(rd, n);
        Vec3 rr = vnorm((Vec3){rd.x - 2.0 * dn * n.x,
                               rd.y - 2.0 * dn * n.y,
                               rd.z - 2.0 * dn * n.z});
        double ref_val = trace(spheres, count, light_dir, p, rr, depth - 1);
        return local_val * (1.0 - h.refl) + ref_val * h.refl;
    }
    return local_val;
}

int main(int argc, char **argv) {
    (void)argv;
    size_t extra = argc > 1 ? (size_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t w = 320;
    const size_t h = 240 + extra * 4;
    const size_t count = 32;

    Sphere spheres[32];
    for (size_t i = 0; i < count; i++) {
        double fi = (double)i;
        double ang = fi * 0.61803398875 * 2.0 * PI;
        double rad = 1.2 + (fi / (double)count) * 4.5;
        spheres[i] = (Sphere){
            cos(ang) * rad,
            -0.8 + (double)(i % 5) * 0.55,
            5.5 + sin(ang) * rad,
            0.35 + (double)(i % 4) * 0.12,
            (i % 3 == 0) ? 0.55 : 0.2,
            0.35 + (double)(i % 7) * 0.09
        };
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
            sum += trace(spheres, count, light_dir, cam, rd, 3);
        }
    }

    printf("ray_sphere=%.6f\n", sum);
    return 0;
}
