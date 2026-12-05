#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct Node {
    int is_leaf;
    int64_t val;
    struct Node *left;
    struct Node *right;
} Node;

static Node *make_tree(uint64_t depth, int64_t item) {
    Node *n = (Node *)malloc(sizeof(Node));
    if (depth == 0) {
        n->is_leaf = 1;
        n->val = item;
        n->left = NULL;
        n->right = NULL;
    } else {
        n->is_leaf = 0;
        n->val = 0;
        n->left = make_tree(depth - 1, item * 2 - 1);
        n->right = make_tree(depth - 1, item * 2);
    }
    return n;
}

static int64_t check_tree(const Node *n) {
    if (n->is_leaf) return n->val;
    return check_tree(n->left) - check_tree(n->right) + 1;
}

static void free_tree(Node *n) {
    if (!n->is_leaf) {
        free_tree(n->left);
        free_tree(n->right);
    }
    free(n);
}

int main(void) {
    int64_t acc = 0;
    for (uint64_t iter = 0; iter < 12; iter++) {
        Node *t = make_tree(13, (int64_t)(iter % 5));
        acc += check_tree(t);
        free_tree(t);
    }
    printf("%lld\n", (long long)acc);
    return 0;
}
