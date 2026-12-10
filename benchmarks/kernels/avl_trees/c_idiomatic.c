#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct Node {
    int64_t key;
    int64_t height;
    struct Node *left;
    struct Node *right;
} Node;

static inline int64_t node_height(const Node *n) {
    return n ? n->height : 0;
}

static inline void update_height(Node *n) {
    int64_t hl = node_height(n->left);
    int64_t hr = node_height(n->right);
    n->height = 1 + (hl > hr ? hl : hr);
}

static Node *rot_right(Node *y) {
    Node *x = y->left;
    Node *b = x->right;
    x->right = y;
    y->left = b;
    update_height(y);
    update_height(x);
    return x;
}

static Node *rot_left(Node *x) {
    Node *y = x->right;
    Node *b = y->left;
    y->left = x;
    x->right = b;
    update_height(x);
    update_height(y);
    return y;
}

static Node *balance(Node *n) {
    update_height(n);
    int64_t bf = node_height(n->left) - node_height(n->right);
    if (bf > 1) {
        if (node_height(n->left->left) < node_height(n->left->right)) {
            n->left = rot_left(n->left);
        }
        return rot_right(n);
    }
    if (bf < -1) {
        if (node_height(n->right->right) < node_height(n->right->left)) {
            n->right = rot_right(n->right);
        }
        return rot_left(n);
    }
    return n;
}

static Node *insert(Node *n, int64_t key) {
    if (!n) {
        Node *fresh = (Node *)malloc(sizeof(Node));
        if (!fresh) exit(1);
        fresh->key = key;
        fresh->height = 1;
        fresh->left = NULL;
        fresh->right = NULL;
        return fresh;
    }
    if (key < n->key) {
        n->left = insert(n->left, key);
        return balance(n);
    } else if (key > n->key) {
        n->right = insert(n->right, key);
        return balance(n);
    }
    return n;
}

static bool contains(const Node *n, int64_t key) {
    while (n) {
        if (key < n->key) {
            n = n->left;
        } else if (key > n->key) {
            n = n->right;
        } else {
            return true;
        }
    }
    return false;
}

static void fold_inorder(const Node *n, uint64_t *count, uint64_t *chk) {
    if (!n) return;
    fold_inorder(n->left, count, chk);
    (*count)++;
    *chk = (*chk) * 131ULL + (uint64_t)n->key;
    fold_inorder(n->right, count, chk);
}

static void free_tree(Node *n) {
    if (!n) return;
    free_tree(n->left);
    free_tree(n->right);
    free(n);
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t n = 120000 + extra * 1000;

    Node *tree = NULL;
    uint64_t state = 123456789ULL + extra * 7919ULL;
    for (uint64_t i = 0; i < n; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        int64_t key = (int64_t)((state >> 16) % 200000ULL);
        tree = insert(tree, key);
    }

    uint64_t hits = 0;
    uint64_t qstate = 987654321ULL + extra * 104729ULL;
    for (uint64_t q = 0; q < n; q++) {
        qstate = qstate * 6364136223846793005ULL + 1442695040888963407ULL;
        int64_t qkey = (int64_t)((qstate >> 16) % 200000ULL);
        if (contains(tree, qkey)) hits++;
    }

    int64_t h = node_height(tree);
    uint64_t count = 0;
    uint64_t chk = 0;
    fold_inorder(tree, &count, &chk);

    printf("avl_trees=%llu:%lld:%llu:%llu\n",
           (unsigned long long)count,
           (long long)h,
           (unsigned long long)hits,
           (unsigned long long)chk);
    free_tree(tree);
    return 0;
}
