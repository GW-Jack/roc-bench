#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
    int64_t key;
    int64_t val;
    int32_t left;
    int32_t right;
    uint8_t red;
} PoolNode;

typedef struct {
    PoolNode *nodes;
    int32_t next;
} Pool;

static inline bool is_red(const Pool *p, int32_t id) {
    return id != 0 && p->nodes[id].red != 0;
}

static int32_t balance_left(Pool *p, int32_t z) {
    int32_t l = p->nodes[z].left;
    if (is_red(p, l)) {
        int32_t ll = p->nodes[l].left;
        if (is_red(p, ll)) {
            p->nodes[z].left = p->nodes[l].right;
            p->nodes[l].right = z;
            p->nodes[l].red = 1;
            p->nodes[ll].red = 0;
            p->nodes[z].red = 0;
            return l;
        }
        int32_t lr = p->nodes[l].right;
        if (is_red(p, lr)) {
            p->nodes[l].right = p->nodes[lr].left;
            p->nodes[z].left = p->nodes[lr].right;
            p->nodes[lr].left = l;
            p->nodes[lr].right = z;
            p->nodes[lr].red = 1;
            p->nodes[l].red = 0;
            p->nodes[z].red = 0;
            return lr;
        }
    }
    return z;
}

static int32_t balance_right(Pool *p, int32_t x) {
    int32_t r = p->nodes[x].right;
    if (is_red(p, r)) {
        int32_t rl = p->nodes[r].left;
        if (is_red(p, rl)) {
            p->nodes[x].right = p->nodes[rl].left;
            p->nodes[r].left = p->nodes[rl].right;
            p->nodes[rl].left = x;
            p->nodes[rl].right = r;
            p->nodes[rl].red = 1;
            p->nodes[x].red = 0;
            p->nodes[r].red = 0;
            return rl;
        }
        int32_t rr = p->nodes[r].right;
        if (is_red(p, rr)) {
            p->nodes[x].right = p->nodes[r].left;
            p->nodes[r].left = x;
            p->nodes[r].red = 1;
            p->nodes[x].red = 0;
            p->nodes[rr].red = 0;
            return r;
        }
    }
    return x;
}

static int32_t ins(Pool *p, int32_t id, int64_t key, int64_t val) {
    if (!id) {
        int32_t f = p->next++;
        p->nodes[f] = (PoolNode){key, val, 0, 0, 1};
        return f;
    }
    int64_t k = p->nodes[id].key;
    if (key < k) {
        int32_t nl = ins(p, p->nodes[id].left, key, val);
        p->nodes[id].left = nl;
        return p->nodes[id].red ? id : balance_left(p, id);
    } else if (key > k) {
        int32_t nr = ins(p, p->nodes[id].right, key, val);
        p->nodes[id].right = nr;
        return p->nodes[id].red ? id : balance_right(p, id);
    }
    p->nodes[id].val = val;
    return id;
}

static int64_t lookup_rb(const Pool *p, int32_t id, int64_t key) {
    while (id) {
        int64_t k = p->nodes[id].key;
        if (key < k) id = p->nodes[id].left;
        else if (key > k) id = p->nodes[id].right;
        else return p->nodes[id].val;
    }
    return 0;
}

static void fold_rb(const Pool *p, int32_t id, uint64_t *count, uint64_t *chk) {
    if (!id) return;
    fold_rb(p, p->nodes[id].left, count, chk);
    (*count)++;
    *chk = (*chk) * 131ULL + ((uint64_t)p->nodes[id].key ^ (uint64_t)p->nodes[id].val);
    fold_rb(p, p->nodes[id].right, count, chk);
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t n = 40000 + extra * 500;

    Pool pool = {(PoolNode *)malloc((n + 2) * sizeof(PoolNode)), 1};
    if (!pool.nodes) return 1;

    int32_t tree = 0;
    uint64_t state = 0x1234abcd5678ef01ULL + extra * 7919ULL;
    for (uint64_t i = 0; i < n; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        int64_t key = (int64_t)((state >> 16) % 60000ULL);
        int64_t val = (int64_t)((i * 3 + 7) % 10000ULL) + 1;
        tree = ins(&pool, tree, key, val);
        pool.nodes[tree].red = 0;
    }

    int64_t sum_hits = 0;
    uint64_t qstate = 0xfedcba9876543211ULL + extra * 104729ULL;
    for (uint64_t q = 0; q < n; q++) {
        qstate = qstate * 6364136223846793005ULL + 1442695040888963407ULL;
        int64_t qkey = (int64_t)((qstate >> 16) % 60000ULL);
        sum_hits += lookup_rb(&pool, tree, qkey);
    }

    uint64_t count = 0, chk = 0;
    fold_rb(&pool, tree, &count, &chk);

    printf("rbtree_map=%llu:%lld:%llu\n",
           (unsigned long long)count, (long long)sum_hits, (unsigned long long)chk);
    free(pool.nodes);
    return 0;
}
