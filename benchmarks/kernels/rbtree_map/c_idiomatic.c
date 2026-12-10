#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct RBNode {
    int64_t key;
    int64_t val;
    struct RBNode *left;
    struct RBNode *right;
    bool red;
} RBNode;

static inline bool is_red(const RBNode *n) {
    return n != NULL && n->red;
}

static RBNode *balance_left(RBNode *z) {
    RBNode *l = z->left;
    if (is_red(l)) {
        if (is_red(l->left)) {
            RBNode *x = l->left;
            z->left = l->right;
            l->right = z;
            l->red = true;
            x->red = false;
            z->red = false;
            return l;
        }
        if (is_red(l->right)) {
            RBNode *y = l->right;
            l->right = y->left;
            z->left = y->right;
            y->left = l;
            y->right = z;
            y->red = true;
            l->red = false;
            z->red = false;
            return y;
        }
    }
    return z;
}

static RBNode *balance_right(RBNode *x) {
    RBNode *r = x->right;
    if (is_red(r)) {
        if (is_red(r->left)) {
            RBNode *y = r->left;
            x->right = y->left;
            r->left = y->right;
            y->left = x;
            y->right = r;
            y->red = true;
            x->red = false;
            r->red = false;
            return y;
        }
        if (is_red(r->right)) {
            RBNode *z = r->right;
            x->right = r->left;
            r->left = x;
            r->red = true;
            x->red = false;
            z->red = false;
            return r;
        }
    }
    return x;
}

static RBNode *ins(RBNode *n, int64_t key, int64_t val) {
    if (!n) {
        RBNode *fresh = (RBNode *)malloc(sizeof(RBNode));
        if (!fresh) exit(1);
        fresh->key = key;
        fresh->val = val;
        fresh->left = NULL;
        fresh->right = NULL;
        fresh->red = true;
        return fresh;
    }
    if (key < n->key) {
        n->left = ins(n->left, key, val);
        return n->red ? n : balance_left(n);
    } else if (key > n->key) {
        n->right = ins(n->right, key, val);
        return n->red ? n : balance_right(n);
    }
    n->val = val;
    return n;
}

static RBNode *insert_rb(RBNode *root, int64_t key, int64_t val) {
    root = ins(root, key, val);
    root->red = false;
    return root;
}

static int64_t lookup_rb(const RBNode *n, int64_t key) {
    while (n) {
        if (key < n->key) n = n->left;
        else if (key > n->key) n = n->right;
        else return n->val;
    }
    return 0;
}

static void fold_rb(const RBNode *n, uint64_t *count, uint64_t *chk) {
    if (!n) return;
    fold_rb(n->left, count, chk);
    (*count)++;
    *chk = (*chk) * 131ULL + ((uint64_t)n->key ^ (uint64_t)n->val);
    fold_rb(n->right, count, chk);
}

static void free_rb(RBNode *n) {
    if (!n) return;
    free_rb(n->left);
    free_rb(n->right);
    free(n);
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t n = 40000 + extra * 500;

    RBNode *tree = NULL;
    uint64_t state = 0x1234abcd5678ef01ULL + extra * 7919ULL;
    for (uint64_t i = 0; i < n; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        int64_t key = (int64_t)((state >> 16) % 60000ULL);
        int64_t val = (int64_t)((i * 3 + 7) % 10000ULL) + 1;
        tree = insert_rb(tree, key, val);
    }

    int64_t sum_hits = 0;
    uint64_t qstate = 0xfedcba9876543211ULL + extra * 104729ULL;
    for (uint64_t q = 0; q < n; q++) {
        qstate = qstate * 6364136223846793005ULL + 1442695040888963407ULL;
        int64_t qkey = (int64_t)((qstate >> 16) % 60000ULL);
        sum_hits += lookup_rb(tree, qkey);
    }

    uint64_t count = 0, chk = 0;
    fold_rb(tree, &count, &chk);

    printf("rbtree_map=%llu:%lld:%llu\n",
           (unsigned long long)count, (long long)sum_hits, (unsigned long long)chk);
    free_rb(tree);
    return 0;
}
