#pragma STDC FP_CONTRACT OFF
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

static int64_t parse_dec4_scaled(const char *s, size_t len) {
    size_t i = 0;
    int neg = 0;
    if (i < len && s[i] == '-') { neg = 1; i++; }
    int64_t ip = 0, fp = 0;
    int fdigits = 0;
    while (i < len && s[i] != '.') {
        ip = ip * 10 + (s[i] - '0');
        i++;
    }
    if (i < len && s[i] == '.') {
        i++;
        while (i < len && fdigits < 4) {
            fp = fp * 10 + (s[i] - '0');
            fdigits++;
            i++;
        }
    }
    while (fdigits < 4) { fp *= 10; fdigits++; }
    int64_t v = ip * 10000LL + fp;
    return neg ? -v : v;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t rows = 80000ULL + extra * 2500ULL;

    uint64_t rng = 0x85ebca6b9e3779b9ULL + extra * 65537ULL;
    double f64_acc = 0.0;
    int64_t dec_acc_scaled = 0; // 10^-4 units
    uint64_t fmt_count = 0, parsed_ok = 0;

    char line[96];
    char buf_f[64], buf_d[64];

    for (uint64_t i = 0; i < rows; i++) {
        rng = lcg_next(rng);
        int neg = (rng % 5) == 0;
        uint64_t p_int = (rng >> 8) % 5000ULL;
        uint64_t p_frac = (rng >> 20) % 10000ULL;
        uint64_t q_int = 1ULL + ((rng >> 32) % 250ULL);
        uint64_t q_frac = (rng >> 40) % 10000ULL;
        uint64_t w_frac = 1000ULL + ((rng >> 52) % 9000ULL);

        snprintf(line, sizeof(line), "%s%llu.%04llu,%llu.%04llu,0.%04llu",
                 neg ? "-" : "",
                 (unsigned long long)p_int, (unsigned long long)p_frac,
                 (unsigned long long)q_int, (unsigned long long)q_frac,
                 (unsigned long long)w_frac);

        char *c1 = strchr(line, ',');
        char *c2 = c1 ? strchr(c1 + 1, ',') : NULL;
        if (c1 && c2) {
            int64_t price_scaled = parse_dec4_scaled(line, (size_t)(c1 - line));
            char *endp = NULL;
            double qty = strtod(c1 + 1, &endp);
            double weight = strtod(c2 + 1, &endp);
            dec_acc_scaled += price_scaled;
            f64_acc += qty * weight;
            parsed_ok++;

            if ((i % 8) == 0) {
                int nf = snprintf(buf_f, sizeof(buf_f), "%.12g", f64_acc / (double)(i + 1));
                int nd = snprintf(buf_d, sizeof(buf_d), "%.4f", (double)price_scaled / 10000.0);
                if (nf > 0 && nd > 0) fmt_count++;
            }
        }
    }

    double avg_f64 = f64_acc / (double)rows;
    char dec_str[64];
    int64_t abs_d = dec_acc_scaled < 0 ? -dec_acc_scaled : dec_acc_scaled;
    int dn = snprintf(dec_str, sizeof(dec_str), "%s%lld.%04lld",
                      dec_acc_scaled < 0 ? "-" : "",
                      (long long)(abs_d / 10000LL),
                      (long long)(abs_d % 10000LL));
    while (dn > 0 && dec_str[dn - 1] == '0') dec_str[--dn] = '\0';
    if (dn > 0 && dec_str[dn - 1] == '.') dec_str[--dn] = '\0';
    printf("float_csv_serde:%llu:%llu:%llu:%s=%.12g\n",
           (unsigned long long)rows,
           (unsigned long long)parsed_ok,
           (unsigned long long)fmt_count,
           dec_str,
           avg_f64);
    return 0;
}
