#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
    int64_t key;
    int32_t left;
    int32_t right;
    int32_t height;
} Node;

typedef struct {
    Node *nodes;
    int32_t next;
} Pool;

static inline int32_t node_height(const Pool *p, int32_t idx) {
    return idx ? p->nodes[idx].height : 0;
}

static inline void update_height(Pool *p, int32_t idx) {
    int32_t hl = node_height(p, p->nodes[idx].left);
    int32_t hr = node_height(p, p->nodes[idx].right);
    p->nodes[idx].height = 1 + (hl > hr ? hl : hr);
}

static int32_t rot_right(Pool *p, int32_t y) {
    int32_t x = p->nodes[y].left;
    int32_t b = p->nodes[x].right;
    p->nodes[x].right = y;
    p->nodes[y].left = b;
    update_height(p, y);
    update_height(p, x);
    return x;
}

static int32_t rot_left(Pool *p, int32_t x) {
    int32_t y = p->nodes[x].right;
    int32_t b = p->nodes[y].left;
    p->nodes[y].left = x;
    p->nodes[x].right = b;
    update_height(p, x);
    update_height(p, y);
    return y;
}

static int32_t balance(Pool *p, int32_t idx) {
    update_height(p, idx);
    int32_t l = p->nodes[idx].left;
    int32_t r = p->nodes[idx].right;
    int32_t bf = node_height(p, l) - node_height(p, r);
    if (bf > 1) {
        if (node_height(p, p->nodes[l].left) < node_height(p, p->nodes[l].right)) {
            p->nodes[idx].left = rot_left(p, l);
        }
        return rot_right(p, idx);
    }
    if (bf < -1) {
        if (node_height(p, p->nodes[r].right) < node_height(p, p->nodes[r].left)) {
            p->nodes[idx].right = rot_right(p, r);
        }
        return rot_left(p, idx);
    }
    return idx;
}

static int32_t insert(Pool *p, int32_t idx, int64_t key) {
    if (!idx) {
        int32_t fresh = p->next++;
        p->nodes[fresh].key = key;
        p->nodes[fresh].left = 0;
        p->nodes[fresh].right = 0;
        p->nodes[fresh].height = 1;
        return fresh;
    }
    int64_t k = p->nodes[idx].key;
    if (key < k) {
        int32_t nl = insert(p, p->nodes[idx].left, key);
        p->nodes[idx].left = nl;
        return balance(p, idx);
    } else if (key > k) {
        int32_t nr = insert(p, p->nodes[idx].right, key);
        p->nodes[idx].right = nr;
        return balance(p, idx);
    }
    return idx;
}

static bool contains(const Pool *p, int32_t idx, int64_t key) {
    while (idx) {
        int64_t k = p->nodes[idx].key;
        if (key < k) {
            idx = p->nodes[idx].left;
        } else if (key > k) {
            idx = p->nodes[idx].right;
        } else {
            return true;
        }
    }
    return false;
}

static void fold_inorder(const Pool *p, int32_t idx, uint64_t *count, uint64_t *chk) {
    if (!idx) return;
    fold_inorder(p, p->nodes[idx].left, count, chk);
    (*count)++;
    *chk = (*chk) * 131ULL + (uint64_t)p->nodes[idx].key;
    fold_inorder(p, p->nodes[idx].right, count, chk);
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t n = 120000 + extra * 1000;

    Pool pool;
    pool.nodes = (Node *)malloc((n + 2) * sizeof(Node));
    if (!pool.nodes) return 1;
    pool.next = 1;

    int32_t tree = 0;
    uint64_t state = 123456789ULL + extra * 7919ULL;
    for (uint64_t i = 0; i < n; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        int64_t key = (int64_t)((state >> 16) % 200000ULL);
        tree = insert(&pool, tree, key);
    }

    uint64_t hits = 0;
    uint64_t qstate = 987654321ULL + extra * 104729ULL;
    for (uint64_t q = 0; q < n; q++) {
        qstate = qstate * 6364136223846793005ULL + 1442695040888963407ULL;
        int64_t qkey = (int64_t)((qstate >> 16) % 200000ULL);
        if (contains(&pool, tree, qkey)) hits++;
    }

    int32_t h = node_height(&pool, tree);
    uint64_t count = 0;
    uint64_t chk = 0;
    fold_inorder(&pool, tree, &count, &chk);

    printf("avl_trees=%llu:%d:%llu:%llu\n",
           (unsigned long long)count,
           h,
           (unsigned long long)hits,
           (unsigned long long)chk);
    free(pool.nodes);
    return 0;
}
