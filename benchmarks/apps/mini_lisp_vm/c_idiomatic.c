#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef enum { TOK_LPAREN, TOK_RPAREN, TOK_INT, TOK_SYM } TokKind;
typedef struct {
    TokKind kind;
    int64_t ival;
    char sym[24];
} Token;

typedef struct {
    Token *data;
    size_t len, cap;
} TokVec;

static void tv_push(TokVec *v, Token t) {
    if (v->len == v->cap) {
        v->cap = v->cap ? v->cap * 2 : 128;
        v->data = (Token *)realloc(v->data, v->cap * sizeof(Token));
    }
    v->data[v->len++] = t;
}

static bool is_ws(char c) { return c == ' ' || c == '\t' || c == '\n' || c == '\r'; }
static bool is_digit(char c) { return c >= '0' && c <= '9'; }
static bool is_delim(char c) { return is_ws(c) || c == '(' || c == ')'; }

static TokVec tokenize(const char *src) {
    TokVec out = {NULL, 0, 0};
    size_t n = strlen(src), pos = 0;
    while (pos < n) {
        char c = src[pos];
        if (is_ws(c)) { pos++; }
        else if (c == '(') { Token t = {TOK_LPAREN, 0, ""}; tv_push(&out, t); pos++; }
        else if (c == ')') { Token t = {TOK_RPAREN, 0, ""}; tv_push(&out, t); pos++; }
        else {
            size_t start = pos;
            while (pos < n && !is_delim(src[pos])) pos++;
            size_t len = pos - start;
            bool neg = (src[start] == '-' && len > 1 && is_digit(src[start + 1]));
            if (is_digit(src[start]) || neg) {
                int64_t v = 0;
                for (size_t k = neg ? start + 1 : start; k < pos; k++) v = v * 10 + (src[k] - '0');
                Token t = {TOK_INT, neg ? -v : v, ""};
                tv_push(&out, t);
            } else {
                Token t = {TOK_SYM, 0, ""};
                size_t cl = len < 23 ? len : 23;
                memcpy(t.sym, src + start, cl);
                t.sym[cl] = '\0';
                tv_push(&out, t);
            }
        }
    }
    return out;
}

typedef enum { EX_LIT, EX_VAR, EX_BIN, EX_SET, EX_IF, EX_WHILE, EX_BEGIN, EX_CALL } ExprKind;
typedef struct Expr Expr;
struct Expr {
    ExprKind kind;
    int64_t ival;
    uint8_t binop;
    char name[24];
    Expr *a, *b, *c;
    Expr **items;
    size_t n_items;
};

static Expr *mk_expr(ExprKind k) {
    Expr *e = (Expr *)calloc(1, sizeof(Expr));
    e->kind = k;
    return e;
}

static void free_expr(Expr *e) {
    if (!e) return;
    free_expr(e->a); free_expr(e->b); free_expr(e->c);
    for (size_t i = 0; i < e->n_items; i++) free_expr(e->items[i]);
    free(e->items);
    free(e);
}

static int binop_from_str(const char *s) {
    if (strcmp(s, "+") == 0) return 3;
    if (strcmp(s, "-") == 0) return 4;
    if (strcmp(s, "*") == 0) return 5;
    if (strcmp(s, "/") == 0) return 6;
    if (strcmp(s, "%") == 0) return 7;
    if (strcmp(s, "<") == 0) return 8;
    if (strcmp(s, "<=") == 0) return 9;
    if (strcmp(s, "==") == 0) return 10;
    if (strcmp(s, "!=") == 0) return 11;
    return -1;
}

static Expr *parse_expr(const TokVec *tv, size_t *pos);

static Expr *parse_list(const TokVec *tv, size_t *pos) {
    const char *head = (*pos < tv->len && tv->data[*pos].kind == TOK_SYM) ? tv->data[*pos].sym : "";
    (*pos)++;
    if (strcmp(head, "set") == 0) {
        Expr *e = mk_expr(EX_SET);
        strcpy(e->name, tv->data[*pos].sym);
        (*pos)++;
        e->a = parse_expr(tv, pos);
        (*pos)++; // ')'
        return e;
    } else if (strcmp(head, "if") == 0) {
        Expr *e = mk_expr(EX_IF);
        e->a = parse_expr(tv, pos);
        e->b = parse_expr(tv, pos);
        e->c = parse_expr(tv, pos);
        (*pos)++;
        return e;
    } else if (strcmp(head, "while") == 0) {
        Expr *e = mk_expr(EX_WHILE);
        e->a = parse_expr(tv, pos);
        e->b = parse_expr(tv, pos);
        (*pos)++;
        return e;
    } else if (strcmp(head, "begin") == 0) {
        Expr *e = mk_expr(EX_BEGIN);
        size_t cap = 8;
        e->items = (Expr **)malloc(cap * sizeof(Expr *));
        while (*pos < tv->len && tv->data[*pos].kind != TOK_RPAREN) {
            if (e->n_items == cap) { cap *= 2; e->items = (Expr **)realloc(e->items, cap * sizeof(Expr *)); }
            e->items[e->n_items++] = parse_expr(tv, pos);
        }
        (*pos)++;
        return e;
    } else {
        int bo = binop_from_str(head);
        if (bo >= 0) {
            Expr *e = mk_expr(EX_BIN);
            e->binop = (uint8_t)bo;
            e->a = parse_expr(tv, pos);
            e->b = parse_expr(tv, pos);
            (*pos)++;
            return e;
        } else {
            Expr *e = mk_expr(EX_CALL);
            strcpy(e->name, head);
            size_t cap = 4;
            e->items = (Expr **)malloc(cap * sizeof(Expr *));
            while (*pos < tv->len && tv->data[*pos].kind != TOK_RPAREN) {
                if (e->n_items == cap) { cap *= 2; e->items = (Expr **)realloc(e->items, cap * sizeof(Expr *)); }
                e->items[e->n_items++] = parse_expr(tv, pos);
            }
            (*pos)++;
            return e;
        }
    }
}

static Expr *parse_expr(const TokVec *tv, size_t *pos) {
    if (*pos >= tv->len) return mk_expr(EX_LIT);
    Token t = tv->data[*pos];
    if (t.kind == TOK_INT) { (*pos)++; Expr *e = mk_expr(EX_LIT); e->ival = t.ival; return e; }
    if (t.kind == TOK_SYM) { (*pos)++; Expr *e = mk_expr(EX_VAR); strcpy(e->name, t.sym); return e; }
    if (t.kind == TOK_LPAREN) { (*pos)++; return parse_list(tv, pos); }
    (*pos)++;
    return mk_expr(EX_LIT);
}

typedef struct {
    char name[24];
    char params[8][24];
    size_t n_params;
    Expr *body;
} FnDef;

typedef struct { uint8_t op; int64_t arg0; uint64_t arg1; } Instr;
typedef struct { uint64_t entry_ip, n_params, n_locals; } CompiledFn;

typedef struct {
    Instr *code; size_t len, cap;
    CompiledFn fns[16];
    char fn_names[16][24];
    size_t n_fns;
    uint64_t main_entry, main_locals;
} Bytecode;

static void emit(Bytecode *bc, uint8_t op, int64_t a0, uint64_t a1) {
    if (bc->len == bc->cap) {
        bc->cap = bc->cap ? bc->cap * 2 : 128;
        bc->code = (Instr *)realloc(bc->code, bc->cap * sizeof(Instr));
    }
    bc->code[bc->len++] = (Instr){op, a0, a1};
}

typedef struct { char names[32][24]; size_t count; } LocalEnv;

static size_t ensure_local(LocalEnv *env, const char *name) {
    for (size_t i = 0; i < env->count; i++) {
        if (strcmp(env->names[i], name) == 0) return i;
    }
    strcpy(env->names[env->count], name);
    return env->count++;
}

static size_t find_fn(const Bytecode *bc, const char *name) {
    for (size_t i = 0; i < bc->n_fns; i++) {
        if (strcmp(bc->fn_names[i], name) == 0) return i;
    }
    return 0;
}

static void compile_expr(Bytecode *bc, LocalEnv *env, const Expr *e) {
    switch (e->kind) {
        case EX_LIT: emit(bc, 0, e->ival, 0); break;
        case EX_VAR: emit(bc, 1, (int64_t)ensure_local(env, e->name), 0); break;
        case EX_BIN:
            compile_expr(bc, env, e->a);
            compile_expr(bc, env, e->b);
            emit(bc, e->binop, 0, 0);
            break;
        case EX_SET: {
            compile_expr(bc, env, e->a);
            size_t slot = ensure_local(env, e->name);
            emit(bc, 2, (int64_t)slot, 0);
            break;
        }
        case EX_IF: {
            compile_expr(bc, env, e->a);
            size_t jz = bc->len; emit(bc, 13, 0, 0);
            compile_expr(bc, env, e->b);
            size_t jmp = bc->len; emit(bc, 12, 0, 0);
            bc->code[jz].arg0 = (int64_t)bc->len;
            compile_expr(bc, env, e->c);
            bc->code[jmp].arg0 = (int64_t)bc->len;
            break;
        }
        case EX_WHILE: {
            size_t loop_ip = bc->len;
            compile_expr(bc, env, e->a);
            size_t jz = bc->len; emit(bc, 13, 0, 0);
            compile_expr(bc, env, e->b);
            emit(bc, 16, 0, 0);
            emit(bc, 12, (int64_t)loop_ip, 0);
            bc->code[jz].arg0 = (int64_t)bc->len;
            emit(bc, 0, 0, 0);
            break;
        }
        case EX_BEGIN:
            if (e->n_items == 0) { emit(bc, 0, 0, 0); }
            else {
                for (size_t i = 0; i < e->n_items; i++) {
                    compile_expr(bc, env, e->items[i]);
                    if (i + 1 < e->n_items) emit(bc, 16, 0, 0);
                }
            }
            break;
        case EX_CALL:
            for (size_t i = 0; i < e->n_items; i++) compile_expr(bc, env, e->items[i]);
            emit(bc, 14, (int64_t)find_fn(bc, e->name), (uint64_t)e->n_items);
            break;
    }
}

static void run_source(const char *src, int64_t *out_res, uint64_t *out_steps) {
    TokVec tv = tokenize(src);
    FnDef fns[16];
    size_t n_fns = 0;
    Expr *main_e = NULL;
    size_t pos = 0;
    while (pos < tv.len) {
        if (tv.data[pos].kind == TOK_LPAREN && pos + 1 < tv.len &&
            tv.data[pos + 1].kind == TOK_SYM && strcmp(tv.data[pos + 1].sym, "fn") == 0) {
            FnDef *fd = &fns[n_fns++];
            strcpy(fd->name, tv.data[pos + 2].sym);
            fd->n_params = 0;
            pos += 4; // skip ( fn name (
            while (pos < tv.len && tv.data[pos].kind != TOK_RPAREN) {
                strcpy(fd->params[fd->n_params++], tv.data[pos++].sym);
            }
            pos++; // ')'
            fd->body = parse_expr(&tv, &pos);
            pos++; // ')'
        } else {
            main_e = parse_expr(&tv, &pos);
        }
    }

    Bytecode bc = {0};
    bc.n_fns = n_fns;
    for (size_t i = 0; i < n_fns; i++) strcpy(bc.fn_names[i], fns[i].name);
    for (size_t i = 0; i < n_fns; i++) {
        bc.fns[i].entry_ip = bc.len;
        bc.fns[i].n_params = fns[i].n_params;
        LocalEnv env = {0};
        for (size_t p = 0; p < fns[i].n_params; p++) ensure_local(&env, fns[i].params[p]);
        compile_expr(&bc, &env, fns[i].body);
        emit(&bc, 15, 0, 0);
        bc.fns[i].n_locals = env.count;
    }
    bc.main_entry = bc.len;
    LocalEnv menv = {0};
    compile_expr(&bc, &menv, main_e);
    emit(&bc, 15, 0, 0);
    bc.main_locals = menv.count;

    int64_t stack[4096] = {0};
    struct { uint64_t ret_ip, base; } frames[256];
    size_t fsp = 0;
    uint64_t sp = bc.main_locals, base = 0, ip = bc.main_entry, steps = 0;

    for (;;) {
        Instr ins = bc.code[ip++];
        steps++;
        switch (ins.op) {
            case 0: stack[sp++] = ins.arg0; break;
            case 1: stack[sp++] = stack[base + (uint64_t)ins.arg0]; break;
            case 2: stack[base + (uint64_t)ins.arg0] = stack[sp - 1]; break;
            case 3: stack[sp - 2] = (int64_t)((uint64_t)stack[sp - 2] + (uint64_t)stack[sp - 1]); sp--; break;
            case 4: stack[sp - 2] = (int64_t)((uint64_t)stack[sp - 2] - (uint64_t)stack[sp - 1]); sp--; break;
            case 5: stack[sp - 2] = (int64_t)((uint64_t)stack[sp - 2] * (uint64_t)stack[sp - 1]); sp--; break;
            case 6: stack[sp - 2] = stack[sp - 1] ? (stack[sp - 2] / stack[sp - 1]) : 0; sp--; break;
            case 7: stack[sp - 2] = stack[sp - 1] ? (stack[sp - 2] % stack[sp - 1]) : 0; sp--; break;
            case 8: stack[sp - 2] = stack[sp - 2] < stack[sp - 1] ? 1 : 0; sp--; break;
            case 9: stack[sp - 2] = stack[sp - 2] <= stack[sp - 1] ? 1 : 0; sp--; break;
            case 10: stack[sp - 2] = stack[sp - 2] == stack[sp - 1] ? 1 : 0; sp--; break;
            case 11: stack[sp - 2] = stack[sp - 2] != stack[sp - 1] ? 1 : 0; sp--; break;
            case 12: ip = (uint64_t)ins.arg0; break;
            case 13: if (stack[--sp] == 0) ip = (uint64_t)ins.arg0; break;
            case 14: {
                CompiledFn fn = bc.fns[(uint64_t)ins.arg0];
                frames[fsp].ret_ip = ip;
                frames[fsp].base = base;
                fsp++;
                uint64_t nb = sp - ins.arg1;
                base = nb;
                sp = nb + fn.n_locals;
                ip = fn.entry_ip;
                break;
            }
            case 15: {
                int64_t rv = stack[sp - 1];
                if (fsp == 0) {
                    *out_res = rv;
                    *out_steps = steps;
                    goto done;
                }
                fsp--;
                stack[base] = rv;
                sp = base + 1;
                base = frames[fsp].base;
                ip = frames[fsp].ret_ip;
                break;
            }
            default: sp--; break;
        }
    }

done:
    for (size_t i = 0; i < n_fns; i++) free_expr(fns[i].body);
    free_expr(main_e);
    free(bc.code);
    free(tv.data);
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t reps = 45ULL + extra * 2ULL;

    char src[1024];
    int64_t res_acc = 0;
    uint64_t steps_acc = 0;

    for (uint64_t r = 0; r < reps; r++) {
        int64_t rv; uint64_t st;
        snprintf(src, sizeof(src),
                 "(fn gcd (a b) (begin (while (!= b 0) (begin (set t (%% a b)) (set a b) (set b t))) a)) "
                 "(fn fib (k) (begin (set a 0) (set b 1) (set i 0) (while (< i k) (begin (set c (+ a b)) (set a b) (set b c) (set i (+ i 1)))) a)) "
                 "(begin (set acc 0) (set i 1) (while (<= i %llu) (begin (set acc (+ acc (gcd (fib (+ 10 (%% i 18))) (+ 37 (* i 13))))) (set i (+ i 1)))) acc)",
                 (unsigned long long)(35 + (r % 7)));
        run_source(src, &rv, &st); res_acc += rv; steps_acc += st;

        snprintf(src, sizeof(src),
                 "(fn is_prime (n) (if (< n 2) 0 (begin (set d 2) (set ok 1) (while (<= (* d d) n) (begin (if (== (%% n d) 0) (begin (set ok 0) (set d n)) (set d (+ d 1))))) ok))) "
                 "(begin (set cnt 0) (set sum 0) (set k 2) (while (<= k %llu) (begin (if (is_prime k) (begin (set cnt (+ cnt 1)) (set sum (+ sum k))) 0) (set k (+ k 1)))) (+ (* cnt 1000) (%% sum 997)))",
                 (unsigned long long)(180 + (r % 11) * 5));
        run_source(src, &rv, &st); res_acc += rv; steps_acc += st;

        snprintf(src, sizeof(src),
                 "(fn trib (k) (if (< k 2) k (if (== k 2) 1 (+ (+ (trib (- k 1)) (trib (- k 2))) (trib (- k 3)))))) (trib %llu)",
                 (unsigned long long)(12 + (r % 2)));
        run_source(src, &rv, &st); res_acc += rv; steps_acc += st;

        snprintf(src, sizeof(src),
                 "(fn csteps (x) (begin (set s 0) (while (!= x 1) (begin (if (== (%% x 2) 0) (set x (/ x 2)) (set x (+ (* x 3) 1))) (set s (+ s 1)))) s)) "
                 "(begin (set tot 0) (set i 1) (while (<= i %llu) (begin (set tot (+ tot (csteps i))) (set i (+ i 1)))) tot)",
                 (unsigned long long)(95 + (r % 9)));
        run_source(src, &rv, &st); res_acc += rv; steps_acc += st;
    }

    printf("mini_lisp_vm=%llu:%lld:%llu\n",
           (unsigned long long)reps, (long long)res_acc, (unsigned long long)steps_acc);
    return 0;
}
