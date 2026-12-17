#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline float softsign(float x) {
    float ax = x < 0.0f ? -x : x;
    return x / (1.0f + ax);
}

static inline float softsign_grad(float x) {
    float ax = x < 0.0f ? -x : x;
    float d = 1.0f + ax;
    return 1.0f / (d * d);
}

static void train(float *restrict w1, float *restrict v1, float *restrict w2, float *restrict v2,
                  const float *restrict xs, const float *restrict ys, uint64_t epochs, double *out_loss) {
    const float lr = 0.015f, mom = 0.85f;
    float pre1[64], act1[64], out_err[16], hid_err[64];
    double loss_sum = 0.0;

    for (uint64_t ep = 0; ep < epochs; ep++) {
        double ep_loss = 0.0;
        for (size_t si = 0; si < 64; si++) {
            const float *restrict x = xs + si * 64;
            const float *restrict y = ys + si * 16;
            for (size_t h = 0; h < 64; h++) {
                const float *restrict wr = w1 + h * 64;
                float acc = 0.0f;
                for (size_t k = 0; k < 64; k++) acc += x[k] * wr[k];
                pre1[h] = acc;
                act1[h] = softsign(acc);
            }
            for (size_t o = 0; o < 16; o++) {
                const float *restrict wr = w2 + o * 64;
                float acc = 0.0f;
                for (size_t h = 0; h < 64; h++) acc += act1[h] * wr[h];
                float diff = softsign(acc) - y[o];
                ep_loss += (double)(diff * diff);
                out_err[o] = diff * softsign_grad(acc);
            }
            for (size_t h = 0; h < 64; h++) hid_err[h] = 0.0f;
            for (size_t o = 0; o < 16; o++) {
                float eo = out_err[o];
                float *restrict wr = w2 + o * 64;
                float *restrict vr = v2 + o * 64;
                for (size_t h = 0; h < 64; h++) {
                    hid_err[h] += eo * wr[h];
                    float vel = mom * vr[h] - lr * eo * act1[h];
                    vr[h] = vel;
                    wr[h] += vel;
                }
            }
            for (size_t h = 0; h < 64; h++) {
                float eh = hid_err[h] * softsign_grad(pre1[h]);
                float *restrict wr = w1 + h * 64;
                float *restrict vr = v1 + h * 64;
                for (size_t k = 0; k < 64; k++) {
                    float vel = mom * vr[k] - lr * eh * x[k];
                    vr[k] = vel;
                    wr[k] += vel;
                }
            }
        }
        loss_sum += ep_loss / 64.0;
    }
    *out_loss = loss_sum;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t epochs = 100ULL + extra * 4ULL;

    float *w1 = (float *)malloc(64 * 64 * sizeof(float));
    float *v1 = (float *)calloc(64 * 64, sizeof(float));
    float *w2 = (float *)malloc(64 * 16 * sizeof(float));
    float *v2 = (float *)calloc(64 * 16, sizeof(float));
    float *xs = (float *)malloc(64 * 64 * sizeof(float));
    float *ys = (float *)malloc(64 * 16 * sizeof(float));

    uint64_t rng = 0x9e3779b97f4a7c15ULL + extra * 65521ULL;
    for (size_t i = 0; i < 64 * 64; i++) { rng = rng * 6364136223846793005ULL + 1442695040888963407ULL; w1[i] = ((float)((rng >> 24) % 2001ULL) - 1000.0f) * 0.0004f; }
    for (size_t i = 0; i < 64 * 16; i++) { rng = rng * 6364136223846793005ULL + 1442695040888963407ULL; w2[i] = ((float)((rng >> 24) % 2001ULL) - 1000.0f) * 0.0004f; }
    for (size_t s = 0; s < 64; s++) {
        for (size_t k = 0; k < 64; k++) { rng = rng * 6364136223846793005ULL + 1442695040888963407ULL; xs[s * 64 + k] = ((float)((rng >> 24) % 2001ULL) - 1000.0f) * 0.001f; }
        for (size_t o = 0; o < 16; o++) ys[s * 16 + o] = ((s & 15) == o) ? 0.8f : -0.2f;
    }

    double loss_sum = 0.0;
    train(w1, v1, w2, v2, xs, ys, epochs, &loss_sum);
    printf("backprop_train:%llu:64=%.12g\n", (unsigned long long)epochs, loss_sum);
    free(w1); free(v1); free(w2); free(v2); free(xs); free(ys);
    return 0;
}
