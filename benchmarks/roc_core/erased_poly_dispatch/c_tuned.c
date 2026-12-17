#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    char *data;
    size_t len, cap;
} StrBuf;

static inline void sb_ensure(StrBuf *sb, size_t need) {
    if (sb->len + need > sb->cap) {
        size_t ncap = sb->cap ? sb->cap * 2 : 1024;
        while (ncap < sb->len + need) ncap *= 2;
        sb->data = (char *)realloc(sb->data, ncap);
        if (!sb->data) abort();
        sb->cap = ncap;
    }
}

static inline void sb_append_u64(StrBuf *sb, uint64_t v) {
    char tmp[24];
    size_t n = 0;
    do { tmp[n++] = (char)('0' + (v % 10u)); v /= 10u; } while (v != 0);
    sb_ensure(sb, n);
    for (size_t i = 0; i < n; i++) sb->data[sb->len++] = tmp[n - 1 - i];
}

static inline void sb_append_i64(StrBuf *sb, int64_t v) {
    if (v < 0) {
        sb_ensure(sb, 1);
        sb->data[sb->len++] = '-';
        sb_append_u64(sb, (uint64_t)(-(v + 1)) + 1ULL);
    } else {
        sb_append_u64(sb, (uint64_t)v);
    }
}

static inline void sb_append_ch(StrBuf *sb, char ch) {
    sb_ensure(sb, 1);
    sb->data[sb->len++] = ch;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    uint64_t poly_steps = 400000ULL + extra * 10000ULL;

    // Monomorphized/devirtualized loops (matching Roc `where` static specialization)
    int64_t c_v = 11, c_bias = 5;
    uint64_t s_ctr = 0;
    for (uint64_t i = 0; i < poly_steps; i++) {
        uint64_t k = i + extra;
        c_v = (int64_t)((uint64_t)c_v + (k % 97ULL) + (uint64_t)c_bias);
        c_bias ^= (int64_t)(k % 13ULL);
        s_ctr += (uint64_t)(c_v ^ (int64_t)((uint64_t)c_bias * 3ULL));
    }

    int64_t d_e = 100, d_fl = -50;
    uint64_t s_dec = 0;
    for (uint64_t i = 0; i < poly_steps; i++) {
        uint64_t k = i + extra + 1ULL;
        int64_t imp = (int64_t)((k * 17ULL) % 101ULL) - 40;
        int64_t dec = d_e - (d_e / 8) + imp;
        d_e = dec < d_fl ? d_fl : dec;
        s_dec += (uint64_t)d_e + (uint64_t)d_fl;
    }

    uint64_t x0 = 0x123456789abcdef1ULL + extra, x1 = 0xfedcba9876543217ULL;
    uint64_t s_xor = 0;
    for (uint64_t i = 0; i < poly_steps; i++) {
        uint64_t k = i + extra + 2ULL;
        uint64_t t = (x0 ^ (x0 << 13)) + k;
        uint64_t nx0 = x1;
        uint64_t nx1 = (x1 ^ (x1 >> 7) ^ t) + 0x9e3779b97f4a7c15ULL;
        x0 = nx0; x1 = nx1;
        s_xor += (x0 ^ x1) % 1000000007ULL;
    }

    int64_t r_sum = 0, r_prev = 0, r_w = 7;
    uint64_t s_rol = 0;
    for (uint64_t i = 0; i < poly_steps; i++) {
        uint64_t k = i + extra + 3ULL;
        int64_t x = (int64_t)(k % 53ULL) * r_w;
        r_sum = (int64_t)((uint64_t)r_sum + (uint64_t)x - (uint64_t)(r_prev / 2));
        r_prev = x;
        s_rol += (uint64_t)r_sum + (uint64_t)r_prev + (uint64_t)r_w;
    }

    static const int64_t tbl0[8] = {3, 7, 11, 13, 17, 19, 23, 29};
    static const int64_t tbl2[8] = {5, -3, 9, -7, 13, -11, 17, -15};
    uint8_t kinds[16];
    int64_t params[16];
    for (uint64_t k = 0; k < 16; k++) {
        uint64_t kind = k + extra;
        kinds[k] = (uint8_t)(kind % 4ULL);
        if (kinds[k] == 0) params[k] = (int64_t)kind;
        else if (kinds[k] == 1) params[k] = (int64_t)(kind * 5ULL + 3ULL);
        else if (kinds[k] == 3) params[k] = (int64_t)((kind * 0x517cc1b7ULL) % 1021ULL);
        else params[k] = 0;
    }

    uint64_t erased_iters = 125000ULL + extra * 2500ULL;
    int64_t erased_acc = (int64_t)((s_ctr + s_dec) ^ (s_xor + s_rol));
    for (uint64_t j = 0; j < erased_iters; j++) {
        int64_t cur = (int64_t)((uint64_t)erased_acc + j);
        for (int k = 0; k < 16; k++) {
            switch (kinds[k]) {
                case 0: cur = (int64_t)((uint64_t)cur + (uint64_t)tbl0[((uint64_t)cur) % 8ULL]) ^ params[k]; break;
                case 1: cur = (int64_t)((uint64_t)cur * 3ULL + (uint64_t)params[k]); break;
                case 2: cur = (int64_t)((uint64_t)cur - (uint64_t)tbl2[(((uint64_t)cur) >> 2) % 8ULL] + (uint64_t)(cur / 16)); break;
                default: cur = (int64_t)((uint64_t)(cur ^ params[k]) + 11ULL); break;
            }
        }
        erased_acc = cur;
    }

    uint64_t log_iters = 30000ULL + extra * 500ULL;
    StrBuf sb = {(char *)malloc(524288), 0, 524288};
    for (uint64_t m = 0; m < log_iters; m++) {
        int64_t base_v = (int64_t)((uint64_t)erased_acc + m);
        sb_append_u64(&sb, m + 2ULL);
        sb_append_ch(&sb, ':');
        sb_append_i64(&sb, ((int64_t)((uint64_t)base_v + 38ULL)) % 1000);
        sb_append_ch(&sb, '/');
        sb_append_u64(&sb, (m + 1ULL) % 31ULL);
        sb_append_ch(&sb, '/');
        sb_append_u64(&sb, m % 31ULL);
        sb_append_ch(&sb, ';');
    }

    int64_t poly_sum = (int64_t)(s_ctr + s_dec + s_xor + s_rol);
    printf("erased_poly_dispatch=%lld:%lld:%llu\n",
           (long long)poly_sum, (long long)erased_acc, (unsigned long long)sb.len);
    free(sb.data);
    return 0;
}
