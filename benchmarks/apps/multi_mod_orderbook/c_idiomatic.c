#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static void format_i128(__int128 v, char *buf) {
    char tmp[48];
    int n = 0;
    unsigned __int128 u;
    int neg = 0;
    if (v < 0) {
        neg = 1;
        u = (unsigned __int128)(-(v + 1)) + 1;
    } else {
        u = (unsigned __int128)v;
    }
    do {
        tmp[n++] = (char)('0' + (int)(u % 10));
        u /= 10;
    } while (u);
    int p = 0;
    if (neg) buf[p++] = '-';
    while (n--) buf[p++] = tmp[n];
    buf[p] = '\0';
}

static inline uint64_t next_rng(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t n_orders = 320000ULL + extra * 10000ULL;

    const int64_t base_price = 9960;
    const size_t levels = 81;
    uint64_t *bids = (uint64_t *)calloc(levels, sizeof(uint64_t));
    uint64_t *asks = (uint64_t *)calloc(levels, sizeof(uint64_t));

    uint64_t rng = 0x3141592653589793ULL + extra * 7919ULL;
    uint64_t accepted = 0, rejected = 0, trades = 0, volume = 0;
    __int128 net_notional = 0, abs_notional = 0;
    uint64_t hash = 1469598103934665603ULL;

    for (uint64_t i = 0; i < n_orders; i++) {
        rng = next_rng(rng);
        bool is_buy = ((rng >> 16) % 2ULL) == 0;
        int64_t offset = (int64_t)((rng >> 20) % 81ULL) - 40;
        int64_t price = (i % 97ULL) == 13 ? -5 : (10000 + offset);
        uint64_t qty = (i % 113ULL) == 7 ? 0ULL : (1ULL + ((rng >> 32) % 200ULL));

        if (price <= 0 || qty == 0 || ((__int128)price * (__int128)qty > (__int128)50000000LL)) {
            rejected++;
            hash = hash * 1099511628211ULL + 7ULL;
            continue;
        }

        size_t lvl = (price >= base_price && (size_t)(price - base_price) < levels)
                         ? (size_t)(price - base_price)
                         : 0;
        uint64_t rem = qty, filled = 0, tr = 0;
        __int128 notional = 0;

        if (is_buy) {
            for (size_t lv = 0; lv <= lvl && rem > 0; lv++) {
                uint64_t avail = asks[lv];
                if (avail > 0) {
                    uint64_t take = avail < rem ? avail : rem;
                    asks[lv] = avail - take;
                    rem -= take;
                    filled += take;
                    notional += (__int128)(base_price + (int64_t)lv) * (__int128)take;
                    tr++;
                }
            }
            if (rem > 0) bids[lvl] += rem;
        } else {
            for (size_t lv = levels; lv-- > lvl && rem > 0;) {
                uint64_t avail = bids[lv];
                if (avail > 0) {
                    uint64_t take = avail < rem ? avail : rem;
                    bids[lv] = avail - take;
                    rem -= take;
                    filled += take;
                    notional -= (__int128)(base_price + (int64_t)lv) * (__int128)take;
                    tr++;
                }
                if (lv == lvl) break;
            }
            if (rem > 0) asks[lvl] += rem;
        }

        accepted++;
        trades += tr;
        volume += filled;
        net_notional += notional;
        abs_notional += (notional < 0 ? -notional : notional);
        hash = ((hash ^ filled) * 1099511628211ULL) ^ tr;
    }

    uint64_t rest_bids = 0, rest_asks = 0;
    for (size_t i = 0; i < levels; i++) {
        rest_bids += bids[i];
        rest_asks += asks[i];
    }

    char net_s[48], abs_s[48];
    format_i128(net_notional, net_s);
    format_i128(abs_notional, abs_s);

    printf("multi_mod_orderbook=%llu:%llu:%llu:%llu:%s:%s:%llu:%llu:%llu\n",
           (unsigned long long)accepted,
           (unsigned long long)rejected,
           (unsigned long long)trades,
           (unsigned long long)volume,
           net_s,
           abs_s,
           (unsigned long long)rest_bids,
           (unsigned long long)rest_asks,
           (unsigned long long)hash);

    free(bids);
    free(asks);
    return 0;
}
