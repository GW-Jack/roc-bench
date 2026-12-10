#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef enum { E_NUM, E_VAR, E_ADD, E_SUB, E_MUL, E_IFPOS } ExprKind;

typedef struct {
    int64_t val;
    int32_t a, b, c;
    uint8_t kind;
} Node;

typedef struct {
    Node *nodes;
    int32_t len;
} Arena;

static inline uint64_t next_rng(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

static inline int32_t mk_node(Arena *ar, uint8_t k, int64_t v, int32_t a, int32_t b, int32_t c) {
    int32_t id = ar->len++;
    ar->nodes[id] = (Node){v, a, b, c, k};
    return id;
}

static int32_t gen_expr(Arena *ar, unsigned depth, uint64_t *st) {
    uint64_t s1 = next_rng(*st);
    uint64_t r = (s1 >> 24) % 100ULL;
    if (depth == 0 || r < 30) {
        uint64_t s2 = next_rng(s1);
        *st = s2;
        if (((s2 >> 24) % 3ULL) == 0) {
            return mk_node(ar, E_VAR, (int64_t)((s2 >> 16) % 4ULL), -1, -1, -1);
        }
        return mk_node(ar, E_NUM, (int64_t)((s2 >> 16) % 11ULL) - 3, -1, -1, -1);
    }
    *st = s1;
    uint64_t kind = r % 4ULL;
    if (kind == 0) {
        int32_t a = gen_expr(ar, depth - 1, st);
        int32_t b = gen_expr(ar, depth - 1, st);
        return mk_node(ar, E_ADD, 0, a, b, -1);
    } else if (kind == 1) {
        int32_t a = gen_expr(ar, depth - 1, st);
        int32_t b = gen_expr(ar, depth - 1, st);
        return mk_node(ar, E_SUB, 0, a, b, -1);
    } else if (kind == 2) {
        int32_t a = gen_expr(ar, depth - 1, st);
        int32_t b = gen_expr(ar, depth - 1, st);
        return mk_node(ar, E_MUL, 0, a, b, -1);
    }
    int32_t c = gen_expr(ar, depth - 1, st);
    int32_t t = gen_expr(ar, depth - 1, st);
    int32_t f = gen_expr(ar, depth - 1, st);
    return mk_node(ar, E_IFPOS, 0, c, t, f);
}

static int32_t simplify(Arena *ar, int32_t id) {
    Node *n = &ar->nodes[id];
    if (n->kind == E_NUM || n->kind == E_VAR) return id;
    if (n->kind == E_ADD) {
        int32_t sl = simplify(ar, n->a);
        int32_t sr = simplify(ar, n->b);
        if (ar->nodes[sl].kind == E_NUM && ar->nodes[sl].val == 0) return sr;
        if (ar->nodes[sl].kind == E_NUM && ar->nodes[sr].kind == E_NUM) {
            ar->nodes[id].kind = E_NUM;
            ar->nodes[id].val = (int64_t)((uint64_t)ar->nodes[sl].val + (uint64_t)ar->nodes[sr].val);
            return id;
        }
        if (ar->nodes[sr].kind == E_NUM && ar->nodes[sr].val == 0) return sl;
        ar->nodes[id].a = sl; ar->nodes[id].b = sr; return id;
    }
    if (n->kind == E_SUB) {
        int32_t sl = simplify(ar, n->a);
        int32_t sr = simplify(ar, n->b);
        if (ar->nodes[sr].kind == E_NUM && ar->nodes[sr].val == 0) return sl;
        if (ar->nodes[sl].kind == E_NUM && ar->nodes[sr].kind == E_NUM) {
            ar->nodes[id].kind = E_NUM;
            ar->nodes[id].val = (int64_t)((uint64_t)ar->nodes[sl].val - (uint64_t)ar->nodes[sr].val);
            return id;
        }
        ar->nodes[id].a = sl; ar->nodes[id].b = sr; return id;
    }
    if (n->kind == E_MUL) {
        int32_t sl = simplify(ar, n->a);
        int32_t sr = simplify(ar, n->b);
        if (ar->nodes[sl].kind == E_NUM && ar->nodes[sl].val == 0) return sl;
        if (ar->nodes[sl].kind == E_NUM && ar->nodes[sl].val == 1) return sr;
        if (ar->nodes[sl].kind == E_NUM && ar->nodes[sr].kind == E_NUM) {
            ar->nodes[id].kind = E_NUM;
            ar->nodes[id].val = (int64_t)((uint64_t)ar->nodes[sl].val * (uint64_t)ar->nodes[sr].val);
            return id;
        }
        if (ar->nodes[sr].kind == E_NUM && ar->nodes[sr].val == 0) return sr;
        if (ar->nodes[sr].kind == E_NUM && ar->nodes[sr].val == 1) return sl;
        ar->nodes[id].a = sl; ar->nodes[id].b = sr; return id;
    }
    int32_t sc = simplify(ar, n->a);
    int32_t t = n->b, f = n->c;
    if (ar->nodes[sc].kind == E_NUM) {
        return ar->nodes[sc].val > 0 ? simplify(ar, t) : simplify(ar, f);
    }
    ar->nodes[id].a = sc;
    ar->nodes[id].b = simplify(ar, t);
    ar->nodes[id].c = simplify(ar, f);
    return id;
}

static uint64_t count_nodes(const Node *nodes, int32_t id) {
    const Node *n = &nodes[id];
    if (n->kind == E_NUM || n->kind == E_VAR) return 1;
    if (n->kind == E_IFPOS) return 1 + count_nodes(nodes, n->a) + count_nodes(nodes, n->b) + count_nodes(nodes, n->c);
    return 1 + count_nodes(nodes, n->a) + count_nodes(nodes, n->b);
}

static int64_t eval_expr(const Node *nodes, int32_t id, const int64_t env[4]) {
    const Node *n = &nodes[id];
    switch (n->kind) {
        case E_NUM: return n->val;
        case E_VAR: return env[n->val];
        case E_ADD: return (int64_t)((uint64_t)eval_expr(nodes, n->a, env) + (uint64_t)eval_expr(nodes, n->b, env));
        case E_SUB: return (int64_t)((uint64_t)eval_expr(nodes, n->a, env) - (uint64_t)eval_expr(nodes, n->b, env));
        case E_MUL: return (int64_t)((uint64_t)eval_expr(nodes, n->a, env) * (uint64_t)eval_expr(nodes, n->b, env));
        case E_IFPOS:
            return eval_expr(nodes, n->a, env) > 0
                ? eval_expr(nodes, n->b, env)
                : eval_expr(nodes, n->c, env);
    }
    return 0;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t trees = 18000 + extra * 500;

    Arena ar = { (Node *)malloc(4096 * sizeof(Node)), 0 };
    if (!ar.nodes) return 1;

    uint64_t state = 0xfeedfacecafebeefULL + extra * 7919ULL;
    uint64_t nodes_after = 0;
    uint64_t matched = 0;
    uint64_t chk = 0;

    for (uint64_t i = 0; i < trees; i++) {
        ar.len = 0;
        int32_t root = gen_expr(&ar, 6, &state);
        int64_t env[4] = {
            (int64_t)(i % 7) - 3,
            (int64_t)((i * 3 + 1) % 9) - 4,
            (int64_t)((i * 5 + 2) % 11) - 5,
            (int64_t)((i * 7 + 3) % 13) - 6
        };

        int64_t r_orig = eval_expr(ar.nodes, root, env);
        int32_t simp = simplify(&ar, root);
        int64_t r_simp = eval_expr(ar.nodes, simp, env);
        if (r_orig == r_simp) matched++;
        nodes_after += count_nodes(ar.nodes, simp);
        chk = chk * 131ULL + (uint64_t)r_simp;
    }

    printf("expr_eval=%llu:%llu:%llu:%llu\n",
           (unsigned long long)trees,
           (unsigned long long)nodes_after,
           (unsigned long long)matched,
           (unsigned long long)chk);
    free(ar.nodes);
    return 0;
}
