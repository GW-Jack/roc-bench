#pragma STDC FP_CONTRACT OFF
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

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t d_in = 64, d_hid = 64, d_out = 16, n_samples = 64;
    const uint64_t epochs = 100ULL + extra * 4ULL;
    const float lr = 0.015f, mom = 0.85f;

    float *w1 = (float *)malloc(d_in * d_hid * sizeof(float));
    float *v1 = (float *)calloc(d_in * d_hid, sizeof(float));
    float *w2 = (float *)malloc(d_hid * d_out * sizeof(float));
    float *v2 = (float *)calloc(d_hid * d_out, sizeof(float));
    float *xs = (float *)malloc(n_samples * d_in * sizeof(float));
    float *ys = (float *)malloc(n_samples * d_out * sizeof(float));

    uint64_t rng = 0x9e3779b97f4a7c15ULL + extra * 65521ULL;
    for (size_t i = 0; i < d_in * d_hid; i++) {
        rng = rng * 6364136223846793005ULL + 1442695040888963407ULL;
        w1[i] = ((float)((rng >> 24) % 2001ULL) - 1000.0f) * 0.0004f;
    }
    for (size_t i = 0; i < d_hid * d_out; i++) {
        rng = rng * 6364136223846793005ULL + 1442695040888963407ULL;
        w2[i] = ((float)((rng >> 24) % 2001ULL) - 1000.0f) * 0.0004f;
    }
    for (size_t s = 0; s < n_samples; s++) {
        for (size_t k = 0; k < d_in; k++) {
            rng = rng * 6364136223846793005ULL + 1442695040888963407ULL;
            xs[s * d_in + k] = ((float)((rng >> 24) % 2001ULL) - 1000.0f) * 0.001f;
        }
        for (size_t o = 0; o < d_out; o++) {
            ys[s * d_out + o] = ((s % d_out) == o) ? 0.8f : -0.2f;
        }
    }

    float pre1[64], act1[64], out_err[16], hid_err[64];
    double loss_sum = 0.0;

    for (uint64_t ep = 0; ep < epochs; ep++) {
        double ep_loss = 0.0;
        for (size_t si = 0; si < n_samples; si++) {
            const float *x = xs + si * d_in;
            const float *y = ys + si * d_out;
            for (size_t h = 0; h < d_hid; h++) {
                const float *wr = w1 + h * d_in;
                float acc = 0.0f;
                for (size_t k = 0; k < d_in; k++) acc += x[k] * wr[k];
                pre1[h] = acc;
                act1[h] = softsign(acc);
            }
            for (size_t o = 0; o < d_out; o++) {
                const float *wr = w2 + o * d_hid;
                float acc = 0.0f;
                for (size_t h = 0; h < d_hid; h++) acc += act1[h] * wr[h];
                float diff = softsign(acc) - y[o];
                ep_loss += (double)(diff * diff);
                out_err[o] = diff * softsign_grad(acc);
            }
            for (size_t h = 0; h < d_hid; h++) {
                float g = 0.0f;
                for (size_t o = 0; o < d_out; o++) g += out_err[o] * w2[o * d_hid + h];
                hid_err[h] = g * softsign_grad(pre1[h]);
            }
            for (size_t o = 0; o < d_out; o++) {
                float eo = out_err[o];
                for (size_t h = 0; h < d_hid; h++) {
                    size_t idx = o * d_hid + h;
                    float vel = mom * v2[idx] - lr * eo * act1[h];
                    v2[idx] = vel;
                    w2[idx] += vel;
                }
            }
            for (size_t h = 0; h < d_hid; h++) {
                float eh = hid_err[h];
                for (size_t k = 0; k < d_in; k++) {
                    size_t idx = h * d_in + k;
                    float vel = mom * v1[idx] - lr * eh * x[k];
                    v1[idx] = vel;
                    w1[idx] += vel;
                }
            }
        }
        loss_sum += ep_loss / (double)n_samples;
    }

    printf("backprop_train:%llu:%zu=%.12g\n", (unsigned long long)epochs, n_samples, loss_sum);
    free(w1); free(v1); free(w2); free(v2); free(xs); free(ys);
    return 0;
}
