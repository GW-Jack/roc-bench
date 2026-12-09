#pragma STDC FP_CONTRACT OFF
#include <stdint.h>
#include <stdio.h>

int main(int argc, char **argv) {
    (void)argv;
    size_t extra = argc > 1 ? (size_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t size = 1600 + extra * 16;
    const double inv_size = 2.0 / (double)size;

    uint64_t chk = 0;
    uint64_t bytes = 0;

    for (size_t y = 0; y < size; y++) {
        double ci = (double)y * inv_size - 1.0;
        for (size_t x = 0; x < size; x += 8) {
            double cr[8];
            for (int k = 0; k < 8; k++) cr[k] = (double)(x + (size_t)k) * inv_size - 1.5;
            double zr[8] = {0}, zi[8] = {0}, tr[8] = {0}, ti[8] = {0};
            for (int iter = 0; iter < 50; iter++) {
                int any = 0;
                for (int k = 0; k < 8; k++) {
                    if (tr[k] + ti[k] <= 4.0) {
                        zi[k] = 2.0 * zr[k] * zi[k] + ci;
                        zr[k] = tr[k] - ti[k] + cr[k];
                        tr[k] = zr[k] * zr[k];
                        ti[k] = zi[k] * zi[k];
                        any = 1;
                    }
                }
                if (!any) break;
            }
            uint64_t byte_acc = 0;
            for (int k = 0; k < 8; k++) {
                byte_acc = (byte_acc << 1) | ((tr[k] + ti[k]) <= 4.0 ? 1ULL : 0ULL);
            }
            chk = chk * 131ULL + byte_acc;
            bytes++;
        }
    }

    printf("mandelbrot=%zu:%llu:%llu\n", size, (unsigned long long)bytes, (unsigned long long)chk);
    return 0;
}
