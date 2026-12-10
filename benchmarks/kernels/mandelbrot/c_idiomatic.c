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
        uint64_t byte_acc = 0;
        size_t bit_num = 0;
        for (size_t x = 0; x < size; x++) {
            double cr = (double)x * inv_size - 1.5;
            double zr = 0.0, zi = 0.0, tr = 0.0, ti = 0.0;
            for (int iter = 0; iter < 50 && (tr + ti) <= 4.0; iter++) {
                zi = 2.0 * zr * zi + ci;
                zr = tr - ti + cr;
                tr = zr * zr;
                ti = zi * zi;
            }
            byte_acc = (byte_acc << 1) | ((tr + ti) <= 4.0 ? 1ULL : 0ULL);
            bit_num++;
            if (bit_num == 8) {
                chk = chk * 131ULL + byte_acc;
                bytes++;
                byte_acc = 0;
                bit_num = 0;
            }
        }
        if (bit_num > 0) {
            byte_acc <<= (8 - bit_num);
            chk = chk * 131ULL + byte_acc;
            bytes++;
        }
    }

    printf("mandelbrot=%zu:%llu:%llu\n", size, (unsigned long long)bytes, (unsigned long long)chk);
    return 0;
}
