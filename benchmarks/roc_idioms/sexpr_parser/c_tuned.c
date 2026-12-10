#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static char *write_i64(char *p, int64_t v) {
    if (v < 0) { *p++ = '-'; v = -v; }
    char rev[24];
    int n = 0;
    do { rev[n++] = (char)('0' + (v % 10)); v /= 10; } while (v > 0);
    while (n > 0) *p++ = rev[--n];
    return p;
}

static char *gen_sexpr_buf(unsigned depth, uint64_t *st, char *p) {
    uint64_t s1 = (*st) * 6364136223846793005ULL + 1442695040888963407ULL;
    *st = s1;
    uint64_t r = (s1 >> 24) % 100ULL;
    if (depth == 0 || r < 30) {
        int64_t v = (int64_t)((s1 >> 16) % 41ULL) - 20;
        return write_i64(p, v);
    }
    uint64_t k = r % 7ULL;
    if (k == 0) {
        memcpy(p, "(~ ", 3); p += 3;
        p = gen_sexpr_buf(depth - 1, st, p);
        *p++ = ')';
        return p;
    } else if (k == 1) {
        memcpy(p, "(a ", 3); p += 3;
        p = gen_sexpr_buf(depth - 1, st, p);
        *p++ = ')';
        return p;
    }
    static const char ops[5] = {'+', '-', '*', 'm', 'M'};
    *p++ = '('; *p++ = ops[k - 2]; *p++ = ' ';
    p = gen_sexpr_buf(depth - 1, st, p);
    *p++ = ' ';
    p = gen_sexpr_buf(depth - 1, st, p);
    *p++ = ')';
    return p;
}

// Single-pass parse-and-eval without allocating AST nodes
static bool parse_eval(const char **p, int64_t *out) {
    while (**p == ' ') (*p)++;
    if (**p == '\0') return false;
    if (**p == '(') {
        (*p)++;
        while (**p == ' ') (*p)++;
        char op = **p;
        if (!op) return false;
        (*p)++;
        int64_t a, b;
        if (op == '~' || op == 'a') {
            if (!parse_eval(p, &a)) return false;
            while (**p == ' ') (*p)++;
            if (**p != ')') return false;
            (*p)++;
            *out = op == '~' ? (int64_t)(0ULL - (uint64_t)a)
                             : (a < 0 ? (int64_t)(0ULL - (uint64_t)a) : a);
            return true;
        }
        if (!parse_eval(p, &a) || !parse_eval(p, &b)) return false;
        while (**p == ' ') (*p)++;
        if (**p != ')') return false;
        (*p)++;
        switch (op) {
            case '+': *out = (int64_t)((uint64_t)a + (uint64_t)b); return true;
            case '-': *out = (int64_t)((uint64_t)a - (uint64_t)b); return true;
            case '*': *out = (int64_t)((uint64_t)a * (uint64_t)b); return true;
            case 'm': *out = a < b ? a : b; return true;
            case 'M': *out = a > b ? a : b; return true;
            default: return false;
        }
    }
    bool neg = false;
    if (**p == '-') { neg = true; (*p)++; }
    const char *start = *p;
    int64_t acc = 0;
    while (**p >= '0' && **p <= '9') {
        acc = acc * 10 + (**p - '0');
        (*p)++;
    }
    if (*p == start) return false;
    *out = neg ? -acc : acc;
    return true;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t n = 36000 + extra * 1000;

    char buf[4096];
    uint64_t state = 0xabcdef1234567891ULL + extra * 7919ULL;
    uint64_t ok_cnt = 0;
    uint64_t chk = 0;

    for (uint64_t i = 0; i < n; i++) {
        char *end = gen_sexpr_buf(5, &state, buf);
        *end = '\0';
        const char *p = buf;
        int64_t v = 0;
        if (parse_eval(&p, &v)) {
            ok_cnt++;
            chk = chk * 131ULL + (uint64_t)v;
        }
    }

    printf("sexpr_parser=%llu:%llu:%llu\n",
           (unsigned long long)n, (unsigned long long)ok_cnt, (unsigned long long)chk);
    return 0;
}
