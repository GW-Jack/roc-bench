#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static void init_weights(float *w, size_t count, uint64_t *st) {
    uint64_t s = *st;
    for (size_t i = 0; i < count; i++) {
        s = s * 6364136223846793005ULL + 1442695040888963407ULL;
        w[i] = ((float)((s >> 24) & 1023ULL) / 1024.0f - 0.5f) * 0.25f;
    }
    *st = s;
}

static void linear_relu_fast(const float * restrict x, const float * restrict w,
                             const float * restrict b, float * restrict out,
                             size_t in_d, size_t out_d, bool relu) {
    for (size_t o = 0; o < out_d; o++) {
        const float * restrict row = w + o * in_d;
        float acc = b[o];
        for (size_t k = 0; k < in_d; k++) {
            acc += row[k] * x[k];
        }
        out[o] = (relu && acc < 0.0f) ? 0.0f : acc;
    }
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t batch = 4096 + (size_t)extra * 128;
    const size_t d0 = 64, d1 = 128, d2 = 64, d3 = 16;

    float *w1 = (float *)malloc(d1 * d0 * sizeof(float));
    float *b1 = (float *)malloc(d1 * sizeof(float));
    float *w2 = (float *)malloc(d2 * d1 * sizeof(float));
    float *b2 = (float *)malloc(d2 * sizeof(float));
    float *w3 = (float *)malloc(d3 * d2 * sizeof(float));
    float *b3 = (float *)malloc(d3 * sizeof(float));
    if (!w1 || !b1 || !w2 || !b2 || !w3 || !b3) return 1;

    uint64_t state = 0x1122334455667789ULL;
    init_weights(w1, d1 * d0, &state);
    init_weights(b1, d1, &state);
    init_weights(w2, d2 * d1, &state);
    init_weights(b2, d2, &state);
    init_weights(w3, d3 * d2, &state);
    init_weights(b3, d3, &state);
    state += extra * 7919ULL;

    float x[64], h1[128], h2[64], y[16];
    float sum = 0.0f;
    for (size_t b = 0; b < batch; b++) {
        for (size_t i = 0; i < d0; i++) {
            state = state * 6364136223846793005ULL + 1442695040888963407ULL;
            x[i] = (float)((state >> 24) & 255ULL) / 128.0f - 1.0f;
        }
        linear_relu_fast(x, w1, b1, h1, d0, d1, true);
        linear_relu_fast(h1, w2, b2, h2, d1, d2, true);
        linear_relu_fast(h2, w3, b3, y, d2, d3, false);
        for (size_t o = 0; o < d3; o++) sum += y[o] * (float)(o + 1);
    }

    printf("mlp_f32=%.6f\n", (double)sum);
    free(b3); free(w3); free(b2); free(w2); free(b1); free(w1);
    return 0;
}
