#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

// Two-row streaming error buffer (no full-image 3 MB buffer allocation; L1-cache resident)
int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t w = 1024, h = 768 + (size_t)extra * 16;

    int32_t cur_err[1026] = {0};
    int32_t nxt_err[1026] = {0};

    uint64_t ones_sum = 0;
    uint64_t hash = 1469598103934665603ULL;

    for (size_t y = 0; y < h; y++) {
        uint64_t y_term = (y * 255ULL) / h;
        int32_t carry = 0;
        for (size_t x = 0; x < w; x++) {
            uint64_t px = ((x * 255ULL) / w + y_term + ((x ^ y) & 63ULL)) >> 1;
            int32_t old_px = (px > 255 ? 255 : (int32_t)px) + cur_err[x + 1] + carry;
            cur_err[x + 1] = 0;
            if (old_px < 0) old_px = 0;
            else if (old_px > 255) old_px = 255;
            int32_t level = old_px < 43 ? 0 : (old_px < 128 ? 85 : (old_px < 213 ? 170 : 255));
            int32_t err = old_px - level;
            carry = (err * 7) / 16;
            nxt_err[x] += (err * 3) / 16;
            nxt_err[x + 1] += (err * 5) / 16;
            nxt_err[x + 2] += err / 16;
            ones_sum += (uint64_t)level;
            if ((x & 31) == 0) hash = (hash ^ (uint64_t)level) * 1099511628211ULL;
        }
        for (size_t x = 0; x < w + 2; x++) { cur_err[x] = nxt_err[x]; nxt_err[x] = 0; }
    }

    printf("floyd_dither=%zux%zu:%llu:%llu\n", w, h, (unsigned long long)ones_sum, (unsigned long long)hash);
    return 0;
}
