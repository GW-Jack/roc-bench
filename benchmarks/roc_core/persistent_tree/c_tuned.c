#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
    int64_t key;
    int64_t val;
    uint64_t prio;
    int32_t left;
    int32_t right;
} PNode;

typedef struct {
    PNode *nodes;
    int32_t len;
    int32_t cap;
} Arena;

static inline uint64_t key_prio(int64_t k) {
    uint64_t u = (uint64_t)k * 0x9e3779b97f4a7c15ULL;
    return (u ^ (u >> 30)) * 0xbf58476d1ce4e5b9ULL;
}

static inline int32_t alloc_node(Arena *ar, int64_t k, int64_t v, uint64_t p, int32_t l, int32_t r) {
    if (ar->len >= ar->cap) {
        ar->cap *= 2;
        ar->nodes = (PNode *)realloc(ar->nodes, (size_t)ar->cap * sizeof(PNode));
        if (!ar->nodes) exit(1);
    }
    int32_t id = ar->len++;
    ar->nodes[id] = (PNode){k, v, p, l, r};
    return id;
}

static void split_treap(Arena *ar, int32_t t, int64_t key, int32_t *out_l, int32_t *out_r) {
    if (!t) { *out_l = 0; *out_r = 0; return; }
    PNode cur = ar->nodes[t];
    if (cur.key < key) {
        int32_t sl, sr;
        split_treap(ar, cur.right, key, &sl, &sr);
        *out_l = alloc_node(ar, cur.key, cur.val, cur.prio, cur.left, sl);
        *out_r = sr;
    } else {
        int32_t sl, sr;
        split_treap(ar, cur.left, key, &sl, &sr);
        *out_l = sl;
        *out_r = alloc_node(ar, cur.key, cur.val, cur.prio, sr, cur.right);
    }
}

static int32_t merge_treap(Arena *ar, int32_t a, int32_t b) {
    if (!a) return b;
    if (!b) return a;
    PNode na = ar->nodes[a];
    PNode nb = ar->nodes[b];
    if (na.prio >= nb.prio) {
        int32_t nr = merge_treap(ar, na.right, b);
        return alloc_node(ar, na.key, na.val, na.prio, na.left, nr);
    }
    int32_t nl = merge_treap(ar, a, nb.left);
    return alloc_node(ar, nb.key, nb.val, nb.prio, nl, nb.right);
}

static int64_t lookup_treap(const PNode * restrict nodes, int32_t t, int64_t key) {
    while (t) {
        const PNode *n = &nodes[t];
        if (key < n->key) t = n->left;
        else if (key > n->key) t = n->right;
        else return n->val;
    }
    return 0;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t ops = 24000 + extra * 800;

    Arena ar = {(PNode *)malloc(1048576 * sizeof(PNode)), 1, 1048576};
    if (!ar.nodes) return 1;

    int32_t cur = 0;
    int32_t snaps[128];
    size_t n_snaps = 0;

    uint64_t state = 0x1111222233334445ULL + extra * 7919ULL;
    for (uint64_t i = 0; i < ops; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        int64_t key = (int64_t)((state >> 20) % 8000ULL);
        uint64_t action = (state >> 16) % 5ULL;
        int32_t l1, r1, l2, r2;
        split_treap(&ar, cur, key, &l1, &r1);
        split_treap(&ar, r1, key + 1, &l2, &r2);
        if (action == 0) {
            cur = merge_treap(&ar, l1, r2);
        } else {
            int64_t val = (int64_t)((i * 7 + 3) % 5000ULL) + 1;
            int32_t fresh = alloc_node(&ar, key, val, key_prio(key), 0, 0);
            int32_t m1 = merge_treap(&ar, l1, fresh);
            cur = merge_treap(&ar, m1, r2);
        }
        if ((i % 500) == 499) snaps[n_snaps++] = cur;
    }

    int64_t sum = 0;
    uint64_t chk = 0;
    for (size_t si = 0; si < n_snaps; si++) {
        for (size_t q = 0; q < 200; q++) {
            int64_t qkey = (int64_t)((q * 37 + si * 13) % 8000);
            int64_t v = lookup_treap(ar.nodes, snaps[si], qkey);
            sum += v;
            chk = chk * 131ULL + (uint64_t)v;
        }
    }

    printf("persistent_tree=%llu:%zu:%lld:%llu\n",
           (unsigned long long)ops, n_snaps, (long long)sum, (unsigned long long)chk);
    free(ar.nodes);
    return 0;
}
