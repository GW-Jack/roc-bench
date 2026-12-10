#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef enum { EXPR_LIT, EXPR_VAR, EXPR_ADD, EXPR_CALL } ExprKind;

typedef struct Expr Expr;
struct Expr {
    ExprKind kind;
    int64_t lit;
    char name[16];
    Expr *a;
    Expr *b;
    int nargs;
};

static Expr *build_expr(unsigned depth, uint64_t seed) {
    uint64_t s1 = seed * 6364136223846793005ULL + 1442695040888963407ULL;
    Expr *e = (Expr *)malloc(sizeof(Expr));
    e->a = e->b = NULL;
    e->nargs = 0;
    if (depth == 0) {
        if (((s1 >> 16) % 2ULL) == 0) {
            e->kind = EXPR_LIT;
            e->lit = (int64_t)((s1 >> 24) % 2001ULL) - 1000;
        } else {
            e->kind = EXPR_VAR;
            snprintf(e->name, sizeof(e->name), "v_%llu", (unsigned long long)((s1 >> 24) % 64ULL));
        }
    } else {
        uint64_t kind = (s1 >> 16) % 3ULL;
        if (kind == 0) {
            e->kind = EXPR_ADD;
            e->a = build_expr(depth - 1, s1);
            e->b = build_expr(depth - 1, s1 ^ 0x9e3779b97f4a7c15ULL);
        } else if (kind == 1) {
            e->kind = EXPR_CALL;
            e->nargs = 2;
            e->a = build_expr(depth - 1, s1);
            e->b = build_expr(depth - 1, s1 + 17ULL);
            snprintf(e->name, sizeof(e->name), "fn_%llu", (unsigned long long)((s1 >> 32) % 16ULL));
        } else {
            e->kind = EXPR_CALL;
            e->nargs = 1;
            e->a = build_expr(depth - 1, s1);
            snprintf(e->name, sizeof(e->name), "op_%llu", (unsigned long long)((s1 >> 32) % 8ULL));
        }
    }
    return e;
}

static void free_expr(Expr *e) {
    if (!e) return;
    free_expr(e->a);
    free_expr(e->b);
    free(e);
}

typedef struct {
    char *data;
    size_t len;
    size_t cap;
} Buf;

static void buf_puts(Buf *b, const char *s, size_t n) {
    if (b->len + n + 1 > b->cap) {
        size_t nc = b->cap ? b->cap * 2 : 512;
        while (nc < b->len + n + 1) nc *= 2;
        b->data = (char *)realloc(b->data, nc);
        b->cap = nc;
    }
    memcpy(b->data + b->len, s, n);
    b->len += n;
}

static void inspect_expr(const Expr *e, Buf *b) {
    char tmp[64];
    switch (e->kind) {
        case EXPR_LIT: {
            int n = snprintf(tmp, sizeof(tmp), "Lit(%lld)", (long long)e->lit);
            buf_puts(b, tmp, (size_t)n);
            break;
        }
        case EXPR_VAR: {
            int n = snprintf(tmp, sizeof(tmp), "Var(\"%s\")", e->name);
            buf_puts(b, tmp, (size_t)n);
            break;
        }
        case EXPR_ADD:
            buf_puts(b, "Add(", 4);
            inspect_expr(e->a, b);
            buf_puts(b, ", ", 2);
            inspect_expr(e->b, b);
            buf_puts(b, ")", 1);
            break;
        case EXPR_CALL:
            buf_puts(b, "Call({ args: [", 14);
            inspect_expr(e->a, b);
            if (e->nargs == 2) {
                buf_puts(b, ", ", 2);
                inspect_expr(e->b, b);
            }
            buf_puts(b, "], name: \"", 10);
            buf_puts(b, e->name, strlen(e->name));
            buf_puts(b, "\" })", 4);
            break;
    }
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t trees = 5400ULL + extra * 180ULL;

    uint64_t total_bytes = 0;
    uint64_t hash = 1469598103934665603ULL;

    for (uint64_t i = 0; i < trees; i++) {
        Expr *t = build_expr(4, 0xabcdef1234567891ULL + i * 1000003ULL + extra * 37ULL);
        Buf b = {NULL, 0, 0};
        inspect_expr(t, &b);
        total_bytes += b.len;
        if ((i % 16) == 0) {
            for (size_t k = 0; k < b.len; k++) {
                hash = (hash ^ (uint64_t)(uint8_t)b.data[k]) * 1099511628211ULL;
            }
        }
        free(b.data);
        free_expr(t);
    }

    printf("inspect_ast=%llu:%llu:%llu\n",
           (unsigned long long)trees,
           (unsigned long long)total_bytes,
           (unsigned long long)hash);
    return 0;
}
