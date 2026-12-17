#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef enum { S_NUM, S_ADD, S_SUB, S_MUL, S_MIN, S_MAX, S_NEG, S_ABS } Kind;

typedef struct SExpr {
    Kind kind;
    int64_t val;
    struct SExpr *a;
    struct SExpr *b;
} SExpr;

typedef struct {
    char *data;
    size_t len;
    size_t cap;
} StrBuf;

static void sb_append(StrBuf *sb, const char *s, size_t n) {
    if (sb->len + n + 1 > sb->cap) {
        size_t ncap = sb->cap ? sb->cap * 2 : 128;
        while (ncap < sb->len + n + 1) ncap *= 2;
        sb->data = (char *)realloc(sb->data, ncap);
        if (!sb->data) exit(1);
        sb->cap = ncap;
    }
    memcpy(sb->data + sb->len, s, n);
    sb->len += n;
    sb->data[sb->len] = '\0';
}

static void sb_append_i64(StrBuf *sb, int64_t v) {
    char tmp[24];
    uint64_t u;
    if (v < 0) {
        sb_append(sb, "-", 1);
        u = (uint64_t)(-(v + 1)) + 1ULL;
    } else {
        u = (uint64_t)v;
    }
    size_t n = 0;
    do { tmp[n++] = (char)('0' + (u % 10ULL)); u /= 10ULL; } while (u != 0);
    for (size_t i = 0; i < n / 2; i++) {
        char c = tmp[i];
        tmp[i] = tmp[n - 1 - i];
        tmp[n - 1 - i] = c;
    }
    sb_append(sb, tmp, n);
}

static void gen_sexpr_str(unsigned depth, uint64_t *st, StrBuf *sb) {
    uint64_t s1 = (*st) * 6364136223846793005ULL + 1442695040888963407ULL;
    *st = s1;
    uint64_t r = (s1 >> 24) % 100ULL;
    if (depth == 0 || r < 30) {
        int64_t v = (int64_t)((s1 >> 16) % 41ULL) - 20;
        sb_append_i64(sb, v);
        return;
    }
    uint64_t k = r % 7ULL;
    if (k == 0) {
        sb_append(sb, "(~ ", 3);
        gen_sexpr_str(depth - 1, st, sb);
        sb_append(sb, ")", 1);
    } else if (k == 1) {
        sb_append(sb, "(a ", 3);
        gen_sexpr_str(depth - 1, st, sb);
        sb_append(sb, ")", 1);
    } else {
        const char *op = k == 2 ? "(+ " : (k == 3 ? "(- " : (k == 4 ? "(* " : (k == 5 ? "(m " : "(M ")));
        sb_append(sb, op, 3);
        gen_sexpr_str(depth - 1, st, sb);
        sb_append(sb, " ", 1);
        gen_sexpr_str(depth - 1, st, sb);
        sb_append(sb, ")", 1);
    }
}

static SExpr *mk_node(Kind k, int64_t v, SExpr *a, SExpr *b) {
    SExpr *e = (SExpr *)malloc(sizeof(SExpr));
    if (!e) exit(1);
    e->kind = k; e->val = v; e->a = a; e->b = b;
    return e;
}

static void free_expr(SExpr *e) {
    if (!e) return;
    free_expr(e->a);
    free_expr(e->b);
    free(e);
}

static void skip_ws(const char **p) {
    while (**p == ' ') (*p)++;
}

static SExpr *parse_expr(const char **p) {
    skip_ws(p);
    if (**p == '\0') return NULL;
    if (**p == '(') {
        (*p)++;
        skip_ws(p);
        char op = **p;
        if (!op) return NULL;
        (*p)++;
        if (op == '~' || op == 'a') {
            SExpr *a = parse_expr(p);
            if (!a) return NULL;
            skip_ws(p);
            if (**p != ')') { free_expr(a); return NULL; }
            (*p)++;
            return mk_node(op == '~' ? S_NEG : S_ABS, 0, a, NULL);
        }
        Kind k;
        if (op == '+') k = S_ADD;
        else if (op == '-') k = S_SUB;
        else if (op == '*') k = S_MUL;
        else if (op == 'm') k = S_MIN;
        else if (op == 'M') k = S_MAX;
        else return NULL;
        SExpr *a = parse_expr(p);
        if (!a) return NULL;
        SExpr *b = parse_expr(p);
        if (!b) { free_expr(a); return NULL; }
        skip_ws(p);
        if (**p != ')') { free_expr(a); free_expr(b); return NULL; }
        (*p)++;
        return mk_node(k, 0, a, b);
    }
    bool neg = false;
    if (**p == '-') { neg = true; (*p)++; }
    const char *start = *p;
    int64_t acc = 0;
    while (**p >= '0' && **p <= '9') {
        acc = acc * 10 + (**p - '0');
        (*p)++;
    }
    if (*p == start) return NULL;
    return mk_node(S_NUM, neg ? -acc : acc, NULL, NULL);
}

static int64_t eval_sexpr(const SExpr *e) {
    switch (e->kind) {
        case S_NUM: return e->val;
        case S_ADD: return (int64_t)((uint64_t)eval_sexpr(e->a) + (uint64_t)eval_sexpr(e->b));
        case S_SUB: return (int64_t)((uint64_t)eval_sexpr(e->a) - (uint64_t)eval_sexpr(e->b));
        case S_MUL: return (int64_t)((uint64_t)eval_sexpr(e->a) * (uint64_t)eval_sexpr(e->b));
        case S_MIN: { int64_t a = eval_sexpr(e->a), b = eval_sexpr(e->b); return a < b ? a : b; }
        case S_MAX: { int64_t a = eval_sexpr(e->a), b = eval_sexpr(e->b); return a > b ? a : b; }
        case S_NEG: return (int64_t)(0ULL - (uint64_t)eval_sexpr(e->a));
        case S_ABS: { int64_t a = eval_sexpr(e->a); return a < 0 ? (int64_t)(0ULL - (uint64_t)a) : a; }
    }
    return 0;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t n = 36000 + extra * 1000;

    uint64_t state = 0xabcdef1234567891ULL + extra * 7919ULL;
    uint64_t ok_cnt = 0;
    uint64_t chk = 0;

    for (uint64_t i = 0; i < n; i++) {
        StrBuf sb = {NULL, 0, 0};
        gen_sexpr_str(5, &state, &sb);
        const char *p = sb.data;
        SExpr *e = parse_expr(&p);
        if (e) {
            ok_cnt++;
            int64_t v = eval_sexpr(e);
            chk = chk * 131ULL + (uint64_t)v;
            free_expr(e);
        }
        free(sb.data);
    }

    printf("sexpr_parser=%llu:%llu:%llu\n",
           (unsigned long long)n, (unsigned long long)ok_cnt, (unsigned long long)chk);
    return 0;
}
