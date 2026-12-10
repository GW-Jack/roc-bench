#include <limits.h>
#include <stdint.h>
#include <stdio.h>

static inline int32_t clamp_i32(int64_t s) {
    return (int32_t)(s > INT32_MAX ? INT32_MAX : (s < INT32_MIN ? INT32_MIN : s));
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t steps = 1200000ULL + extra * 40000ULL;

    uint64_t rng = 0x0fedcba987654321ULL + extra * 65521ULL;
    int32_t ch0 = 0, ch1 = 0, ch2 = 0, ch3 = 0;
    int32_t gain0 = 45000, gain1 = -42000, bias = 1000, peak = INT32_MIN;
    uint64_t clip_hi = 0, clip_lo = 0, ovf_count = 0;
    int64_t energy = 0;
    uint64_t checksum = 1469598103934665603ULL;

    for (uint64_t i = 0; i < steps; i++) {
        rng = rng * 6364136223846793005ULL + 1442695040888963407ULL;
        int32_t raw0 = (int32_t)((rng >> 16) % 100001ULL) - 50000;
        int32_t raw1 = (int32_t)((rng >> 28) % 100001ULL) - 50000;
        unsigned sel = (unsigned)((rng >> 48) & 3ULL);

        int32_t scaled0 = clamp_i32((int64_t)raw0 * (int64_t)gain0);
        int32_t scaled1 = clamp_i32((int64_t)raw1 * (int64_t)gain1);
        int32_t mixed = clamp_i32((int64_t)clamp_i32((int64_t)scaled0 + (int64_t)scaled1) - (int64_t)bias);

        clip_hi += (mixed == INT32_MAX);
        clip_lo += (mixed == INT32_MIN);
        if (mixed > peak) peak = mixed;

        int64_t prod, e2;
        if (!__builtin_mul_overflow((int64_t)mixed, 1000000000LL, &prod) &&
            !__builtin_add_overflow(energy, prod, &e2)) {
            energy = e2;
        } else {
            energy /= 2;
            ovf_count++;
        }

        checksum = checksum * 131ULL + (uint64_t)(int64_t)mixed;
        switch (sel) {
            case 0: ch0 = mixed; gain0 = clamp_i32((int64_t)gain0 + 17); break;
            case 1: ch1 = mixed; gain1 = clamp_i32((int64_t)gain1 - 13); break;
            case 2: ch2 = clamp_i32((int64_t)ch0 + mixed); bias = clamp_i32((int64_t)bias + 97); break;
            default: ch3 = clamp_i32((int64_t)ch1 - mixed); gain0 = 12000; gain1 = -11000; break;
        }
    }
    (void)ch2; (void)ch3; (void)peak;

    printf("saturated_record_sim=%llu:%llu:%llu:%llu:%lld:%llu\n",
           (unsigned long long)steps,
           (unsigned long long)clip_hi,
           (unsigned long long)clip_lo,
           (unsigned long long)ovf_count,
           (long long)energy,
           (unsigned long long)checksum);
    return 0;
}
