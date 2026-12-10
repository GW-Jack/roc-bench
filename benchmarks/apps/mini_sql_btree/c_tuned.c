#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

// Tuned sorted dense index array + direct array join + insertion-sort top-k
typedef struct { uint64_t order_id; uint32_t cust_id; uint32_t category; int32_t amount; } CompactOrder;
typedef struct { uint8_t region, tier; } CompactCust;
typedef struct { uint64_t region, row_count; int64_t sum_amount, max_amount; } GroupAgg;

static int cmp_order(const void *a, const void *b) {
    uint64_t ka = ((const CompactOrder *)a)->order_id;
    uint64_t kb = ((const CompactOrder *)b)->order_id;
    return (ka > kb) - (ka < kb);
}

static size_t lower_bound_ord(const CompactOrder *arr, size_t n, uint64_t target) {
    size_t lo = 0, hi = n;
    while (lo < hi) {
        size_t mid = lo + ((hi - lo) >> 1);
        if (arr[mid].order_id < target) lo = mid + 1;
        else hi = mid;
    }
    return lo;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n_customers = 512;
    const size_t n_orders = 8000 + (size_t)extra * 200;
    const uint64_t n_queries = 360ULL + extra * 12ULL;

    uint64_t rng = 0x55aa33cc11ee7799ULL + extra * 4099ULL;
    CompactCust custs[512];
    for (size_t c = 0; c < n_customers; c++) {
        rng = lcg_next(rng);
        custs[c] = (CompactCust){(uint8_t)((rng >> 16) & 15ULL), (uint8_t)(1 + ((rng >> 24) & 3ULL))};
    }

    CompactOrder *orders = (CompactOrder *)malloc(n_orders * sizeof(CompactOrder));
    for (size_t o = 0; o < n_orders; o++) {
        rng = lcg_next(rng);
        uint64_t oid = ((((uint64_t)o * 2654435761ULL) >> 12) % 100000ULL) * 10ULL + ((uint64_t)o % 10ULL);
        orders[o] = (CompactOrder){oid, (uint32_t)((rng >> 16) & 511ULL), (uint32_t)((rng >> 40) & 7ULL), (int32_t)(50 + ((rng >> 24) % 1951ULL))};
    }
    qsort(orders, n_orders, sizeof(CompactOrder), cmp_order);

    uint64_t total_rows = 0, top_hash = 1469598103934665603ULL;
    int64_t total_amount = 0;

    for (uint64_t q = 0; q < n_queries; q++) {
        rng = lcg_next(rng);
        uint64_t lo = ((rng >> 16) % 70000ULL) * 10ULL;
        uint64_t span = (8000ULL + ((rng >> 28) % 16000ULL)) * 10ULL;
        uint64_t hi = lo + span;
        int32_t min_amt = (int32_t)(100ULL + ((rng >> 36) % 800ULL));
        uint8_t tier = (uint8_t)(q % 5ULL);
        uint64_t cmask = 15ULL + ((q * 17ULL) % 240ULL);
        size_t lim = (size_t)(4ULL + (q & 7ULL));

        GroupAgg gmap[16];
        uint16_t gmask = 0;
        for (size_t i = lower_bound_ord(orders, n_orders, lo); i < n_orders && orders[i].order_id <= hi; i++) {
            CompactOrder ord = orders[i];
            if (ord.amount >= min_amt && ((cmask >> ord.category) & 1ULL)) {
                CompactCust cust = custs[ord.cust_id];
                if (tier == 0 || cust.tier == tier) {
                    size_t rg = cust.region;
                    if (!(gmask & (1u << rg))) {
                        gmask |= (uint16_t)(1u << rg);
                        gmap[rg] = (GroupAgg){rg, 1, ord.amount, ord.amount};
                    } else {
                        gmap[rg].row_count++;
                        gmap[rg].sum_amount += ord.amount;
                        if (ord.amount > gmap[rg].max_amount) gmap[rg].max_amount = ord.amount;
                    }
                }
            }
        }
        GroupAgg aggs[16];
        size_t na = 0;
        for (size_t rg = 0; rg < 16; rg++) if (gmask & (1u << rg)) aggs[na++] = gmap[rg];
        for (size_t i = 1; i < na; i++) {
            GroupAgg key = aggs[i];
            size_t j = i;
            while (j > 0 && (aggs[j - 1].sum_amount < key.sum_amount ||
                             (aggs[j - 1].sum_amount == key.sum_amount && aggs[j - 1].region > key.region))) {
                aggs[j] = aggs[j - 1];
                j--;
            }
            aggs[j] = key;
        }
        size_t take = na < lim ? na : lim;
        for (size_t k = 0; k < take; k++) {
            total_rows += aggs[k].row_count;
            total_amount += aggs[k].sum_amount;
            top_hash = ((top_hash ^ aggs[k].region) * 1099511628211ULL) ^ (uint64_t)aggs[k].max_amount;
        }
    }

    printf("mini_sql_btree=%zu:%llu:%llu:%lld:%llu\n",
           n_orders, (unsigned long long)n_queries,
           (unsigned long long)total_rows, (long long)total_amount, (unsigned long long)top_hash);
    free(orders);
    return 0;
}
