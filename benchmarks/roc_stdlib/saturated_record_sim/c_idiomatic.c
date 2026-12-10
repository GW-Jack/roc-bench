#include <limits.h>
#include <stdint.h>
#include <stdio.h>

typedef struct {
    uint64_t tick, rng;
    int32_t ch0, ch1, ch2, ch3, gain0, gain1, bias, peak;
    uint64_t clip_hi, clip_lo, ovf_count;
    int64_t energy;
    uint64_t mode, checksum;
} RigState;

static inline int32_t i32_add_sat(int32_t a, int32_t b) {
    int64_t s = (int64_t)a + (int64_t)b;
    if (s > INT32_MAX) return INT32_MAX;
    if (s < INT32_MIN) return INT32_MIN;
    return (int32_t)s;
}

static inline int32_t i32_sub_sat(int32_t a, int32_t b) {
    int64_t s = (int64_t)a - (int64_t)b;
    if (s > INT32_MAX) return INT32_MAX;
    if (s < INT32_MIN) return INT32_MIN;
    return (int32_t)s;
}

static inline int32_t i32_mul_sat(int32_t a, int32_t b) {
    int64_t s = (int64_t)a * (int64_t)b;
    if (s > INT32_MAX) return INT32_MAX;
    if (s < INT32_MIN) return INT32_MIN;
    return (int32_t)s;
}

static RigState step_rig(RigState st) {
    uint64_t s1 = st.rng * 6364136223846793005ULL + 1442695040888963407ULL;
    int32_t raw0 = (int32_t)((s1 >> 16) % 100001ULL) - 50000;
    int32_t raw1 = (int32_t)((s1 >> 28) % 100001ULL) - 50000;
    uint64_t sel = (s1 >> 48) % 4ULL;

    int32_t scaled0 = i32_mul_sat(raw0, st.gain0);
    int32_t scaled1 = i32_mul_sat(raw1, st.gain1);
    int32_t mixed = i32_sub_sat(i32_add_sat(scaled0, scaled1), st.bias);

    if (mixed == INT32_MAX) st.clip_hi++;
    if (mixed == INT32_MIN) st.clip_lo++;
    if (mixed > st.peak) st.peak = mixed;

    int64_t prod = 0, e2 = 0;
    if (!__builtin_mul_overflow((int64_t)mixed, 1000000000LL, &prod) &&
        !__builtin_add_overflow(st.energy, prod, &e2)) {
        st.energy = e2;
    } else {
        st.energy = st.energy / 2;
        st.ovf_count++;
    }

    st.tick++;
    st.rng = s1;
    st.checksum = st.checksum * 131ULL + (uint64_t)(int64_t)mixed;

    if (sel == 0) {
        st.ch0 = mixed;
        st.gain0 = i32_add_sat(st.gain0, 17);
        st.mode = 0;
    } else if (sel == 1) {
        st.ch1 = mixed;
        st.gain1 = i32_sub_sat(st.gain1, 13);
        st.mode = 1;
    } else if (sel == 2) {
        st.ch2 = i32_add_sat(st.ch0, mixed);
        st.bias = i32_add_sat(st.bias, 97);
        st.mode = 2;
    } else {
        st.ch3 = i32_sub_sat(st.ch1, mixed);
        st.gain0 = 12000;
        st.gain1 = -11000;
        st.mode = 3;
    }
    return st;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t steps = 1200000ULL + extra * 40000ULL;

    RigState st = {0, 0x0fedcba987654321ULL + extra * 65521ULL, 0, 0, 0, 0, 45000, -42000, 1000, INT32_MIN, 0, 0, 0, 0, 0, 1469598103934665603ULL};
    for (uint64_t i = 0; i < steps; i++) st = step_rig(st);

    printf("saturated_record_sim=%llu:%llu:%llu:%llu:%lld:%llu\n",
           (unsigned long long)st.tick,
           (unsigned long long)st.clip_hi,
           (unsigned long long)st.clip_lo,
           (unsigned long long)st.ovf_count,
           (long long)st.energy,
           (unsigned long long)st.checksum);
    return 0;
}
