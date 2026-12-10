#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

typedef struct { uint64_t order_id, cust_id, category; int64_t amount; } OrderRow;
typedef struct { uint64_t cust_id, region, tier; } CustomerRow;
typedef struct { uint64_t id_lo, id_hi, tier_filter, cat_mask, limit; int64_t min_amount; } QueryPlan;
typedef struct { uint64_t region, row_count; int64_t sum_amount, max_amount; } GroupAgg;

// Order-16 B-tree index
#define MAX_KEYS 15
typedef struct BNode BNode;
struct BNode {
    bool is_leaf;
    size_t n_keys;
    uint64_t keys[MAX_KEYS + 1];
    uint64_t vals[MAX_KEYS + 1];
    BNode *children[MAX_KEYS + 2];
};

static BNode *new_node(bool is_leaf) {
    BNode *n = (BNode *)calloc(1, sizeof(BNode));
    n->is_leaf = is_leaf;
    return n;
}

static void free_btree(BNode *n) {
    if (!n) return;
    if (!n->is_leaf) {
        for (size_t i = 0; i <= n->n_keys; i++) free_btree(n->children[i]);
    }
    free(n);
}

static size_t lower_bound_u64(const uint64_t *arr, size_t n, uint64_t target) {
    size_t lo = 0, hi = n;
    while (lo < hi) {
        size_t mid = lo + (hi - lo) / 2;
        if (arr[mid] < target) lo = mid + 1;
        else hi = mid;
    }
    return lo;
}

static BNode *btree_insert_rec(BNode *node, uint64_t key, uint64_t val, uint64_t *split_key) {
    if (node->is_leaf) {
        size_t idx = lower_bound_u64(node->keys, node->n_keys, key);
        memmove(node->keys + idx + 1, node->keys + idx, (node->n_keys - idx) * sizeof(uint64_t));
        memmove(node->vals + idx + 1, node->vals + idx, (node->n_keys - idx) * sizeof(uint64_t));
        node->keys[idx] = key;
        node->vals[idx] = val;
        node->n_keys++;
        if (node->n_keys <= MAX_KEYS) return NULL;
        size_t mid = node->n_keys / 2;
        BNode *right = new_node(true);
        right->n_keys = node->n_keys - mid;
        memcpy(right->keys, node->keys + mid, right->n_keys * sizeof(uint64_t));
        memcpy(right->vals, node->vals + mid, right->n_keys * sizeof(uint64_t));
        node->n_keys = mid;
        *split_key = right->keys[0];
        return right;
    } else {
        size_t ci = 0;
        while (ci < node->n_keys && node->keys[ci] <= key) ci++;
        uint64_t child_sep = 0;
        BNode *child_right = btree_insert_rec(node->children[ci], key, val, &child_sep);
        if (!child_right) return NULL;
        memmove(node->keys + ci + 1, node->keys + ci, (node->n_keys - ci) * sizeof(uint64_t));
        memmove(node->children + ci + 2, node->children + ci + 1, (node->n_keys - ci) * sizeof(BNode *));
        node->keys[ci] = child_sep;
        node->children[ci + 1] = child_right;
        node->n_keys++;
        if (node->n_keys <= MAX_KEYS) return NULL;
        size_t mid = node->n_keys / 2;
        *split_key = node->keys[mid];
        BNode *right = new_node(false);
        right->n_keys = node->n_keys - mid - 1;
        memcpy(right->keys, node->keys + mid + 1, right->n_keys * sizeof(uint64_t));
        memcpy(right->children, node->children + mid + 1, (right->n_keys + 1) * sizeof(BNode *));
        node->n_keys = mid;
        return right;
    }
}

static BNode *btree_insert(BNode *root, uint64_t key, uint64_t val) {
    uint64_t sep = 0;
    BNode *right = btree_insert_rec(root, key, val, &sep);
    if (!right) return root;
    BNode *nr = new_node(false);
    nr->n_keys = 1;
    nr->keys[0] = sep;
    nr->children[0] = root;
    nr->children[1] = right;
    return nr;
}

typedef struct { uint64_t *data; size_t len, cap; } U64Vec;
static void vec_push(U64Vec *v, uint64_t x) {
    if (v->len == v->cap) {
        v->cap = v->cap ? v->cap * 2 : 256;
        v->data = (uint64_t *)realloc(v->data, v->cap * sizeof(uint64_t));
    }
    v->data[v->len++] = x;
}

static void btree_scan(const BNode *n, uint64_t lo, uint64_t hi, U64Vec *out) {
    if (n->is_leaf) {
        size_t i = lower_bound_u64(n->keys, n->n_keys, lo);
        while (i < n->n_keys && n->keys[i] <= hi) {
            vec_push(out, n->vals[i]);
            i++;
        }
    } else {
        size_t i = 0;
        while (i < n->n_keys && n->keys[i] <= lo) i++;
        while (i <= n->n_keys) {
            btree_scan(n->children[i], lo, hi, out);
            if (i < n->n_keys && n->keys[i] > hi) break;
            i++;
        }
    }
}

static QueryPlan parse_query(const char *sql) {
    QueryPlan p = {0, 1000000ULL, 0, 255, 16, 0};
    char copy[256];
    strncpy(copy, sql, sizeof(copy) - 1);
    copy[sizeof(copy) - 1] = '\0';
    char *toks[64];
    size_t n = 0;
    char *tok = strtok(copy, " ");
    while (tok && n < 64) { toks[n++] = tok; tok = strtok(NULL, " "); }
    for (size_t i = 0; i < n; ) {
        if (strcmp(toks[i], "BETWEEN") == 0 && i + 3 < n) {
            p.id_lo = strtoull(toks[i + 1], NULL, 10);
            p.id_hi = strtoull(toks[i + 3], NULL, 10);
            i += 4;
        } else if (strcmp(toks[i], "amount") == 0 && i + 2 < n) {
            p.min_amount = strtoll(toks[i + 2], NULL, 10);
            i += 3;
        } else if (strcmp(toks[i], "tier") == 0 && i + 2 < n) {
            p.tier_filter = strtoull(toks[i + 2], NULL, 10);
            i += 3;
        } else if (strcmp(toks[i], "catmask") == 0 && i + 2 < n) {
            p.cat_mask = strtoull(toks[i + 2], NULL, 10);
            i += 3;
        } else if (strcmp(toks[i], "LIMIT") == 0 && i + 1 < n) {
            p.limit = strtoull(toks[i + 1], NULL, 10);
            i += 2;
        } else {
            i++;
        }
    }
    return p;
}

static int cmp_agg(const void *pa, const void *pb) {
    const GroupAgg *a = (const GroupAgg *)pa;
    const GroupAgg *b = (const GroupAgg *)pb;
    if (a->sum_amount > b->sum_amount) return -1;
    if (a->sum_amount < b->sum_amount) return 1;
    if (a->region < b->region) return -1;
    if (a->region > b->region) return 1;
    return 0;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t n_customers = 512;
    const size_t n_orders = 8000 + (size_t)extra * 200;
    const uint64_t n_queries = 360ULL + extra * 12ULL;

    uint64_t rng = 0x55aa33cc11ee7799ULL + extra * 4099ULL;
    CustomerRow *custs = (CustomerRow *)malloc(n_customers * sizeof(CustomerRow));
    for (size_t c = 0; c < n_customers; c++) {
        rng = lcg_next(rng);
        custs[c] = (CustomerRow){(uint64_t)c, (rng >> 16) % 16ULL, 1ULL + ((rng >> 24) % 4ULL)};
    }

    OrderRow *orders = (OrderRow *)malloc(n_orders * sizeof(OrderRow));
    BNode *root = new_node(true);
    for (size_t o = 0; o < n_orders; o++) {
        rng = lcg_next(rng);
        uint64_t oid = ((((uint64_t)o * 2654435761ULL) >> 12) % 100000ULL) * 10ULL + ((uint64_t)o % 10ULL);
        orders[o] = (OrderRow){oid, (rng >> 16) % n_customers, (rng >> 40) % 8ULL, 50 + (int64_t)((rng >> 24) % 1951ULL)};
        root = btree_insert(root, oid, (uint64_t)o);
    }

    uint64_t total_rows = 0, top_hash = 1469598103934665603ULL;
    int64_t total_amount = 0;
    char sql[256];

    for (uint64_t q = 0; q < n_queries; q++) {
        rng = lcg_next(rng);
        uint64_t lo = ((rng >> 16) % 70000ULL) * 10ULL;
        uint64_t span = (8000ULL + ((rng >> 28) % 16000ULL)) * 10ULL;
        uint64_t hi = lo + span;
        uint64_t min_amt = 100ULL + ((rng >> 36) % 800ULL);
        uint64_t tier = q % 5ULL;
        uint64_t cmask = 15ULL + ((q * 17ULL) % 240ULL);
        uint64_t lim = 4ULL + (q % 8ULL);

        snprintf(sql, sizeof(sql),
                 "SELECT region, SUM(amount) FROM orders JOIN customers WHERE id BETWEEN %llu AND %llu AND amount >= %llu AND tier = %llu AND catmask = %llu LIMIT %llu",
                 (unsigned long long)lo, (unsigned long long)hi, (unsigned long long)min_amt,
                 (unsigned long long)tier, (unsigned long long)cmask, (unsigned long long)lim);
        QueryPlan plan = parse_query(sql);

        U64Vec rids = {NULL, 0, 0};
        btree_scan(root, plan.id_lo, plan.id_hi, &rids);

        GroupAgg gmap[16];
        bool gused[16] = {false};
        for (size_t i = 0; i < rids.len; i++) {
            OrderRow ord = orders[rids.data[i]];
            if (ord.amount >= plan.min_amount && ((plan.cat_mask >> ord.category) & 1ULL)) {
                CustomerRow cust = custs[ord.cust_id];
                if (plan.tier_filter == 0 || cust.tier == plan.tier_filter) {
                    size_t rg = (size_t)cust.region;
                    if (!gused[rg]) {
                        gused[rg] = true;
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
        for (size_t rg = 0; rg < 16; rg++) if (gused[rg]) aggs[na++] = gmap[rg];
        qsort(aggs, na, sizeof(GroupAgg), cmp_agg);
        size_t take = na < plan.limit ? na : (size_t)plan.limit;
        for (size_t k = 0; k < take; k++) {
            total_rows += aggs[k].row_count;
            total_amount += aggs[k].sum_amount;
            top_hash = ((top_hash ^ aggs[k].region) * 1099511628211ULL) ^ (uint64_t)aggs[k].max_amount;
        }
        free(rids.data);
    }

    printf("mini_sql_btree=%zu:%llu:%llu:%lld:%llu\n",
           n_orders, (unsigned long long)n_queries,
           (unsigned long long)total_rows, (long long)total_amount, (unsigned long long)top_hash);
    free_btree(root);
    free(orders);
    free(custs);
    return 0;
}
