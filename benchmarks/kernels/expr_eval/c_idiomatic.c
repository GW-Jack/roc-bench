#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef enum { E_NUM, E_VAR, E_ADD, E_SUB, E_MUL, E_IFPOS } ExprKind;

typedef struct Expr {
    ExprKind kind;
    int64_t val;
    struct Expr *a;
    struct Expr *b;
    struct Expr *c;
} Expr;

static inline uint64_t next_rng(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

static Expr *mk_node(ExprKind k, int64_t v, Expr *a, Expr *b, Expr *c) {
    Expr *e = (Expr *)malloc(sizeof(Expr));
    if (!e) exit(1);
    e->kind = k; e->val = v; e->a = a; e->b = b; e->c = c;
    return e;
}

static void free_expr(Expr *e) {
    if (!e) return;
    free_expr(e->a);
    free_expr(e->b);
    free_expr(e->c);
    free(e);
}

static Expr *gen_expr(unsigned depth, uint64_t *st) {
    uint64_t s1 = next_rng(*st);
    uint64_t r = (s1 >> 24) % 100ULL;
    if (depth == 0 || r < 30) {
        uint64_t s2 = next_rng(s1);
        *st = s2;
        if (((s2 >> 24) % 3ULL) == 0) {
            return mk_node(E_VAR, (int64_t)((s2 >> 16) % 4ULL), NULL, NULL, NULL);
        } else {
            return mk_node(E_NUM, (int64_t)((s2 >> 16) % 11ULL) - 3, NULL, NULL, NULL);
        }
    }
    *st = s1;
    uint64_t kind = r % 4ULL;
    if (kind == 0) {
        Expr *a = gen_expr(depth - 1, st);
        Expr *b = gen_expr(depth - 1, st);
        return mk_node(E_ADD, 0, a, b, NULL);
    } else if (kind == 1) {
        Expr *a = gen_expr(depth - 1, st);
        Expr *b = gen_expr(depth - 1, st);
        return mk_node(E_SUB, 0, a, b, NULL);
    } else if (kind == 2) {
        Expr *a = gen_expr(depth - 1, st);
        Expr *b = gen_expr(depth - 1, st);
        return mk_node(E_MUL, 0, a, b, NULL);
    } else {
        Expr *c = gen_expr(depth - 1, st);
        Expr *t = gen_expr(depth - 1, st);
        Expr *f = gen_expr(depth - 1, st);
        return mk_node(E_IFPOS, 0, c, t, f);
    }
}

static Expr *simplify(Expr *e) {
    if (e->kind == E_NUM || e->kind == E_VAR) return e;
    if (e->kind == E_ADD) {
        Expr *sl = simplify(e->a);
        Expr *sr = simplify(e->b);
        e->a = NULL; e->b = NULL;
        if (sl->kind == E_NUM && sl->val == 0) {
            free(sl); free(e); return sr;
        }
        if (sl->kind == E_NUM && sr->kind == E_NUM) {
            int64_t v = (int64_t)((uint64_t)sl->val + (uint64_t)sr->val);
            free(sl); free(sr); e->kind = E_NUM; e->val = v; return e;
        }
        if (sr->kind == E_NUM && sr->val == 0) {
            free(sr); free(e); return sl;
        }
        e->a = sl; e->b = sr; return e;
    }
    if (e->kind == E_SUB) {
        Expr *sl = simplify(e->a);
        Expr *sr = simplify(e->b);
        e->a = NULL; e->b = NULL;
        if (sr->kind == E_NUM && sr->val == 0) {
            free(sr); free(e); return sl;
        }
        if (sl->kind == E_NUM && sr->kind == E_NUM) {
            int64_t v = (int64_t)((uint64_t)sl->val - (uint64_t)sr->val);
            free(sl); free(sr); e->kind = E_NUM; e->val = v; return e;
        }
        e->a = sl; e->b = sr; return e;
    }
    if (e->kind == E_MUL) {
        Expr *sl = simplify(e->a);
        Expr *sr = simplify(e->b);
        e->a = NULL; e->b = NULL;
        if (sl->kind == E_NUM && sl->val == 0) {
            free_expr(sr); free(e); return sl;
        }
        if (sl->kind == E_NUM && sl->val == 1) {
            free(sl); free(e); return sr;
        }
        if (sl->kind == E_NUM && sr->kind == E_NUM) {
            int64_t v = (int64_t)((uint64_t)sl->val * (uint64_t)sr->val);
            free(sl); free(sr); e->kind = E_NUM; e->val = v; return e;
        }
        if (sr->kind == E_NUM && sr->val == 0) {
            free_expr(sl); free(e); return sr;
        }
        if (sr->kind == E_NUM && sr->val == 1) {
            free(sr); free(e); return sl;
        }
        e->a = sl; e->b = sr; return e;
    }
    // E_IFPOS
    Expr *sc = simplify(e->a);
    Expr *t = e->b;
    Expr *f = e->c;
    e->a = NULL; e->b = NULL; e->c = NULL;
    if (sc->kind == E_NUM) {
        int64_t cond = sc->val;
        free(sc); free(e);
        if (cond > 0) {
            free_expr(f);
            return simplify(t);
        } else {
            free_expr(t);
            return simplify(f);
        }
    }
    e->a = sc; e->b = simplify(t); e->c = simplify(f);
    return e;
}

static uint64_t count_nodes(const Expr *e) {
    if (e->kind == E_NUM || e->kind == E_VAR) return 1;
    if (e->kind == E_IFPOS) return 1 + count_nodes(e->a) + count_nodes(e->b) + count_nodes(e->c);
    return 1 + count_nodes(e->a) + count_nodes(e->b);
}

static int64_t eval_expr(const Expr *e, int64_t v0, int64_t v1, int64_t v2, int64_t v3) {
    switch (e->kind) {
        case E_NUM: return e->val;
        case E_VAR: return e->val == 0 ? v0 : (e->val == 1 ? v1 : (e->val == 2 ? v2 : v3));
        case E_ADD: return (int64_t)((uint64_t)eval_expr(e->a, v0, v1, v2, v3) + (uint64_t)eval_expr(e->b, v0, v1, v2, v3));
        case E_SUB: return (int64_t)((uint64_t)eval_expr(e->a, v0, v1, v2, v3) - (uint64_t)eval_expr(e->b, v0, v1, v2, v3));
        case E_MUL: return (int64_t)((uint64_t)eval_expr(e->a, v0, v1, v2, v3) * (uint64_t)eval_expr(e->b, v0, v1, v2, v3));
        case E_IFPOS:
            return eval_expr(e->a, v0, v1, v2, v3) > 0
                ? eval_expr(e->b, v0, v1, v2, v3)
                : eval_expr(e->c, v0, v1, v2, v3);
    }
    return 0;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t trees = 18000 + extra * 500;

    uint64_t state = 0xfeedfacecafebeefULL + extra * 7919ULL;
    uint64_t nodes_after = 0;
    uint64_t matched = 0;
    uint64_t chk = 0;

    for (uint64_t i = 0; i < trees; i++) {
        Expr *e = gen_expr(6, &state);
        int64_t v0 = (int64_t)(i % 7) - 3;
        int64_t v1 = (int64_t)((i * 3 + 1) % 9) - 4;
        int64_t v2 = (int64_t)((i * 5 + 2) % 11) - 5;
        int64_t v3 = (int64_t)((i * 7 + 3) % 13) - 6;

        int64_t r_orig = eval_expr(e, v0, v1, v2, v3);
        Expr *simp = simplify(e);
        int64_t r_simp = eval_expr(simp, v0, v1, v2, v3);
        if (r_orig == r_simp) matched++;
        nodes_after += count_nodes(simp);
        chk = chk * 131ULL + (uint64_t)r_simp;
        free_expr(simp);
    }

    printf("expr_eval=%llu:%llu:%llu:%llu\n",
           (unsigned long long)trees,
           (unsigned long long)nodes_after,
           (unsigned long long)matched,
           (unsigned long long)chk);
    return 0;
}
