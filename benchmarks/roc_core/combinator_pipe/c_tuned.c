#include <stdint.h>
#include <stdio.h>

typedef enum { K_AFFINE, K_CLAMP, K_XOR, K_PIECE } Kind;

typedef struct {
    Kind kind;
    int64_t a, b, c;
} Stage;

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t n = 2000000 + extra * 50000;

    Stage stages[12];
    for (int64_t k = 0; k < 12; k++) {
        if (k % 4 == 0) stages[k] = (Stage){K_AFFINE, k + 3, k * 17 - 5, 0};
        else if (k % 4 == 1) stages[k] = (Stage){K_CLAMP, -50000 - k * 1000, 50000 + k * 1000, 0};
        else if (k % 4 == 2) stages[k] = (Stage){K_XOR, 0x5a5a + k * 131, k + 3, 0};
        else stages[k] = (Stage){K_PIECE, k * 200 - 500, 2, k * 11 + 7};
    }

    int64_t sum = 0;
    uint64_t chk = 0;
    for (uint64_t i = 0; i < n; i++) {
        int64_t v = (int64_t)i * 13 - 200000;
        for (size_t s = 0; s < 12; s++) {
            const Stage st = stages[s];
            switch (st.kind) {
                case K_AFFINE:
                    v = (int64_t)((uint64_t)v * (uint64_t)st.a + (uint64_t)st.b);
                    break;
                case K_CLAMP:
                    if (v < st.a) v = st.a;
                    else if (v > st.b) v = st.b;
                    break;
                case K_XOR: {
                    uint64_t u = (uint64_t)v;
                    v = (int64_t)(u ^ (u >> ((uint64_t)st.b & 15ULL)) ^ (uint64_t)st.a);
                    break;
                }
                case K_PIECE:
                    v = v >= st.a
                        ? (int64_t)((uint64_t)v * (uint64_t)st.b + (uint64_t)st.c)
                        : (int64_t)((uint64_t)v + (uint64_t)st.c);
                    break;
            }
        }
        sum = (int64_t)((uint64_t)sum + (uint64_t)v);
        chk = chk * 131ULL + (uint64_t)v;
    }

    printf("combinator_pipe=%llu:%lld:%llu\n",
           (unsigned long long)n, (long long)sum, (unsigned long long)chk);
    return 0;
}
