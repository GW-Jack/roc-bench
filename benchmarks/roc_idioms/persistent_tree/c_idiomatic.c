#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct TNode {
    int64_t key;
    int64_t val;
    uint64_t prio;
    uint32_t rc;
    struct TNode *left;
    struct TNode *right;
} TNode;

static inline uint64_t key_prio(int64_t k) {
    uint64_t u = (uint64_t)k * 0x9e3779b97f4a7c15ULL;
    return (u ^ (u >> 30)) * 0xbf58476d1ce4e5b9ULL;
}

static inline TNode *inc_ref(TNode *n) {
    if (n) n->rc++;
    return n;
}

static void dec_ref(TNode *n) {
    while (n) {
        if (--n->rc > 0) return;
        TNode *l = n->left;
        TNode *r = n->right;
        free(n);
        dec_ref(l);
        n = r;
    }
}

static TNode *mk_node(int64_t k, int64_t v, uint64_t p, TNode *l, TNode *r) {
    TNode *n = (TNode *)malloc(sizeof(TNode));
    if (!n) exit(1);
    n->key = k; n->val = v; n->prio = p; n->rc = 1;
    n->left = l; n->right = r;
    return n;
}

static void split_treap(const TNode *t, int64_t key, TNode **out_l, TNode **out_r) {
    if (!t) { *out_l = NULL; *out_r = NULL; return; }
    if (t->key < key) {
        TNode *sl, *sr;
        split_treap(t->right, key, &sl, &sr);
        *out_l = mk_node(t->key, t->val, t->prio, inc_ref(t->left), sl);
        *out_r = sr;
    } else {
        TNode *sl, *sr;
        split_treap(t->left, key, &sl, &sr);
        *out_l = sl;
        *out_r = mk_node(t->key, t->val, t->prio, sr, inc_ref(t->right));
    }
}

static TNode *merge_treap(TNode *a, TNode *b) {
    if (!a) return inc_ref(b);
    if (!b) return inc_ref(a);
    if (a->prio >= b->prio) {
        return mk_node(a->key, a->val, a->prio, inc_ref(a->left), merge_treap(a->right, b));
    }
    return mk_node(b->key, b->val, b->prio, merge_treap(a, b->left), inc_ref(b->right));
}

static TNode *insert_treap(TNode *t, int64_t key, int64_t val) {
    TNode *l1, *r1, *l2, *r2;
    split_treap(t, key, &l1, &r1);
    split_treap(r1, key + 1, &l2, &r2);
    TNode *fresh = mk_node(key, val, key_prio(key), NULL, NULL);
    TNode *m1 = merge_treap(l1, fresh);
    TNode *res = merge_treap(m1, r2);
    dec_ref(l1); dec_ref(r1); dec_ref(l2); dec_ref(r2); dec_ref(fresh); dec_ref(m1); dec_ref(t);
    return res;
}

static TNode *delete_treap(TNode *t, int64_t key) {
    TNode *l1, *r1, *l2, *r2;
    split_treap(t, key, &l1, &r1);
    split_treap(r1, key + 1, &l2, &r2);
    TNode *res = merge_treap(l1, r2);
    dec_ref(l1); dec_ref(r1); dec_ref(l2); dec_ref(r2); dec_ref(t);
    return res;
}

static int64_t lookup_treap(const TNode *t, int64_t key) {
    while (t) {
        if (key < t->key) t = t->left;
        else if (key > t->key) t = t->right;
        else return t->val;
    }
    return 0;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t ops = 24000 + extra * 800;

    TNode *cur = NULL;
    TNode *snaps[128];
    size_t n_snaps = 0;

    uint64_t state = 0x1111222233334445ULL + extra * 7919ULL;
    for (uint64_t i = 0; i < ops; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        int64_t key = (int64_t)((state >> 20) % 8000ULL);
        uint64_t action = (state >> 16) % 5ULL;
        if (action == 0) {
            cur = delete_treap(cur, key);
        } else {
            int64_t val = (int64_t)((i * 7 + 3) % 5000ULL) + 1;
            cur = insert_treap(cur, key, val);
        }
        if ((i % 500) == 499) {
            snaps[n_snaps++] = inc_ref(cur);
        }
    }

    int64_t sum = 0;
    uint64_t chk = 0;
    for (size_t si = 0; si < n_snaps; si++) {
        for (size_t q = 0; q < 200; q++) {
            int64_t qkey = (int64_t)((q * 37 + si * 13) % 8000);
            int64_t v = lookup_treap(snaps[si], qkey);
            sum += v;
            chk = chk * 131ULL + (uint64_t)v;
        }
    }

    printf("persistent_tree=%llu:%zu:%lld:%llu\n",
           (unsigned long long)ops, n_snaps, (long long)sum, (unsigned long long)chk);
    for (size_t si = 0; si < n_snaps; si++) dec_ref(snaps[si]);
    dec_ref(cur);
    return 0;
}
