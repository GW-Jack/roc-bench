#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

// Tuned arena-allocated compiler + computed-goto threaded bytecode VM
typedef enum { TOK_LPAREN, TOK_RPAREN, TOK_INT, TOK_SYM } TokKind;
typedef struct { TokKind kind; int64_t ival; const char *ptr; uint8_t len; } Token;
typedef struct { uint8_t op; int64_t arg0; uint64_t arg1; } Instr;
typedef struct { uint64_t entry_ip, n_params, n_locals; } CompiledFn;

static inline bool is_ws(char c) { return c == ' ' || c == '\t' || c == '\n' || c == '\r'; }
static inline bool is_digit(char c) { return c >= '0' && c <= '9'; }

static size_t tokenize(const char *src, Token *out) {
    size_t n = 0;
    const char *p = src;
    while (*p) {
        if (is_ws(*p)) { p++; continue; }
        if (*p == '(') { out[n++] = (Token){TOK_LPAREN, 0, p, 1}; p++; continue; }
        if (*p == ')') { out[n++] = (Token){TOK_RPAREN, 0, p, 1}; p++; continue; }
        const char *st = p;
        while (*p && !is_ws(*p) && *p != '(' && *p != ')') p++;
        size_t len = (size_t)(p - st);
        bool neg = (*st == '-' && len > 1 && is_digit(st[1]));
        if (is_digit(*st) || neg) {
            int64_t v = 0;
            for (const char *q = neg ? st + 1 : st; q < p; q++) v = v * 10 + (*q - '0');
            out[n++] = (Token){TOK_INT, neg ? -v : v, st, (uint8_t)len};
        } else {
            out[n++] = (Token){TOK_SYM, 0, st, (uint8_t)len};
        }
    }
    return n;
}

static inline bool tok_eq(Token t, const char *lit) {
    size_t n = strlen(lit);
    return t.len == n && memcmp(t.ptr, lit, n) == 0;
}

typedef struct {
    Instr code[512];
    size_t len;
    CompiledFn fns[16];
    Token fn_names[16];
    size_t n_fns;
    uint64_t main_entry, main_locals;
} Bytecode;

typedef struct { Token names[32]; size_t count; } LocalEnv;

static size_t ensure_local(LocalEnv *env, Token name) {
    for (size_t i = 0; i < env->count; i++) {
        if (env->names[i].len == name.len && memcmp(env->names[i].ptr, name.ptr, name.len) == 0) return i;
    }
    env->names[env->count] = name;
    return env->count++;
}

static size_t find_fn(const Bytecode *bc, Token name) {
    for (size_t i = 0; i < bc->n_fns; i++) {
        if (bc->fn_names[i].len == name.len && memcmp(bc->fn_names[i].ptr, name.ptr, name.len) == 0) return i;
    }
    return 0;
}

static int binop_of(Token t) {
    if (t.len == 1) {
        switch (t.ptr[0]) {
            case '+': return 3; case '-': return 4; case '*': return 5;
            case '/': return 6; case '%': return 7; case '<': return 8;
        }
    } else if (t.len == 2) {
        if (t.ptr[0] == '<' && t.ptr[1] == '=') return 9;
        if (t.ptr[0] == '=' && t.ptr[1] == '=') return 10;
        if (t.ptr[0] == '!' && t.ptr[1] == '=') return 11;
    }
    return -1;
}

// Single-pass direct parse-to-bytecode compiler (zero AST heap allocations)
static void compile_tok(const Token *tv, size_t n, size_t *pos, Bytecode *bc, LocalEnv *env) {
    Token t = tv[(*pos)++];
    if (t.kind == TOK_INT) { bc->code[bc->len++] = (Instr){0, t.ival, 0}; return; }
    if (t.kind == TOK_SYM) { bc->code[bc->len++] = (Instr){1, (int64_t)ensure_local(env, t), 0}; return; }
    // '('
    Token head = tv[(*pos)++];
    if (tok_eq(head, "set")) {
        Token vn = tv[(*pos)++];
        compile_tok(tv, n, pos, bc, env);
        bc->code[bc->len++] = (Instr){2, (int64_t)ensure_local(env, vn), 0};
        (*pos)++;
    } else if (tok_eq(head, "if")) {
        compile_tok(tv, n, pos, bc, env);
        size_t jz = bc->len++; bc->code[jz] = (Instr){13, 0, 0};
        compile_tok(tv, n, pos, bc, env);
        size_t jmp = bc->len++; bc->code[jmp] = (Instr){12, 0, 0};
        bc->code[jz].arg0 = (int64_t)bc->len;
        compile_tok(tv, n, pos, bc, env);
        bc->code[jmp].arg0 = (int64_t)bc->len;
        (*pos)++;
    } else if (tok_eq(head, "while")) {
        size_t lip = bc->len;
        compile_tok(tv, n, pos, bc, env);
        size_t jz = bc->len++; bc->code[jz] = (Instr){13, 0, 0};
        compile_tok(tv, n, pos, bc, env);
        bc->code[bc->len++] = (Instr){16, 0, 0};
        bc->code[bc->len++] = (Instr){12, (int64_t)lip, 0};
        bc->code[jz].arg0 = (int64_t)bc->len;
        bc->code[bc->len++] = (Instr){0, 0, 0};
        (*pos)++;
    } else if (tok_eq(head, "begin")) {
        size_t count = 0;
        while (*pos < n && tv[*pos].kind != TOK_RPAREN) {
            if (count > 0) bc->code[bc->len++] = (Instr){16, 0, 0};
            compile_tok(tv, n, pos, bc, env);
            count++;
        }
        if (count == 0) bc->code[bc->len++] = (Instr){0, 0, 0};
        (*pos)++;
    } else {
        int bo = binop_of(head);
        if (bo >= 0) {
            compile_tok(tv, n, pos, bc, env);
            compile_tok(tv, n, pos, bc, env);
            bc->code[bc->len++] = (Instr){(uint8_t)bo, 0, 0};
            (*pos)++;
        } else {
            uint64_t argc = 0;
            while (*pos < n && tv[*pos].kind != TOK_RPAREN) {
                compile_tok(tv, n, pos, bc, env);
                argc++;
            }
            (*pos)++;
            bc->code[bc->len++] = (Instr){14, (int64_t)find_fn(bc, head), argc};
        }
    }
}

static void skip_form(const Token *tv, size_t *pos) {
    if (tv[*pos].kind != TOK_LPAREN) { (*pos)++; return; }
    int depth = 0;
    do {
        if (tv[*pos].kind == TOK_LPAREN) depth++;
        else if (tv[*pos].kind == TOK_RPAREN) depth--;
        (*pos)++;
    } while (depth > 0);
}

static void run_source(const char *src, int64_t *out_res, uint64_t *out_steps) {
    Token tv[512];
    size_t n = tokenize(src, tv);
    Bytecode bc = {0};

    // Pass 1: register function names
    size_t p = 0;
    while (p < n) {
        if (tv[p].kind == TOK_LPAREN && tok_eq(tv[p + 1], "fn")) {
            bc.fn_names[bc.n_fns++] = tv[p + 2];
        }
        skip_form(tv, &p);
    }

    // Pass 2: compile functions & main
    p = 0;
    size_t fi = 0;
    while (p < n) {
        if (tv[p].kind == TOK_LPAREN && tok_eq(tv[p + 1], "fn")) {
            bc.fns[fi].entry_ip = bc.len;
            LocalEnv env = {0};
            p += 4;
            size_t np = 0;
            while (tv[p].kind != TOK_RPAREN) { ensure_local(&env, tv[p++]); np++; }
            p++; // ')'
            bc.fns[fi].n_params = np;
            compile_tok(tv, n, &p, &bc, &env);
            bc.code[bc.len++] = (Instr){15, 0, 0};
            bc.fns[fi].n_locals = env.count;
            p++; // ')'
            fi++;
        } else {
            bc.main_entry = bc.len;
            LocalEnv menv = {0};
            compile_tok(tv, n, &p, &bc, &menv);
            bc.code[bc.len++] = (Instr){15, 0, 0};
            bc.main_locals = menv.count;
        }
    }

    int64_t stack[4096] = {0};
    struct { uint64_t ret_ip, base; } frames[256];
    size_t fsp = 0;
    uint64_t sp = bc.main_locals, base = 0, ip = bc.main_entry, steps = 0;
    const Instr *code = bc.code;

    static const void *dispatch[] = {
        &&op0, &&op1, &&op2, &&op3, &&op4, &&op5, &&op6, &&op7,
        &&op8, &&op9, &&op10, &&op11, &&op12, &&op13, &&op14, &&op15, &&op16
    };
#define NEXT() do { Instr ins = code[ip++]; steps++; goto *dispatch[ins.op]; } while (0)
    Instr ins = code[ip++]; steps++; goto *dispatch[ins.op];
op0:  stack[sp++] = ins.arg0; ins = code[ip++]; steps++; goto *dispatch[ins.op];
op1:  stack[sp++] = stack[base + (uint64_t)ins.arg0]; ins = code[ip++]; steps++; goto *dispatch[ins.op];
op2:  stack[base + (uint64_t)ins.arg0] = stack[sp - 1]; ins = code[ip++]; steps++; goto *dispatch[ins.op];
op3:  stack[sp - 2] = (int64_t)((uint64_t)stack[sp - 2] + (uint64_t)stack[sp - 1]); sp--; ins = code[ip++]; steps++; goto *dispatch[ins.op];
op4:  stack[sp - 2] = (int64_t)((uint64_t)stack[sp - 2] - (uint64_t)stack[sp - 1]); sp--; ins = code[ip++]; steps++; goto *dispatch[ins.op];
op5:  stack[sp - 2] = (int64_t)((uint64_t)stack[sp - 2] * (uint64_t)stack[sp - 1]); sp--; ins = code[ip++]; steps++; goto *dispatch[ins.op];
op6:  stack[sp - 2] = stack[sp - 1] ? (stack[sp - 2] / stack[sp - 1]) : 0; sp--; ins = code[ip++]; steps++; goto *dispatch[ins.op];
op7:  stack[sp - 2] = stack[sp - 1] ? (stack[sp - 2] % stack[sp - 1]) : 0; sp--; ins = code[ip++]; steps++; goto *dispatch[ins.op];
op8:  stack[sp - 2] = stack[sp - 2] < stack[sp - 1] ? 1 : 0; sp--; ins = code[ip++]; steps++; goto *dispatch[ins.op];
op9:  stack[sp - 2] = stack[sp - 2] <= stack[sp - 1] ? 1 : 0; sp--; ins = code[ip++]; steps++; goto *dispatch[ins.op];
op10: stack[sp - 2] = stack[sp - 2] == stack[sp - 1] ? 1 : 0; sp--; ins = code[ip++]; steps++; goto *dispatch[ins.op];
op11: stack[sp - 2] = stack[sp - 2] != stack[sp - 1] ? 1 : 0; sp--; ins = code[ip++]; steps++; goto *dispatch[ins.op];
op12: ip = (uint64_t)ins.arg0; ins = code[ip++]; steps++; goto *dispatch[ins.op];
op13: if (stack[--sp] == 0) ip = (uint64_t)ins.arg0; ins = code[ip++]; steps++; goto *dispatch[ins.op];
op14: {
        CompiledFn fn = bc.fns[(uint64_t)ins.arg0];
        frames[fsp].ret_ip = ip; frames[fsp].base = base; fsp++;
        uint64_t nb = sp - ins.arg1; base = nb; sp = nb + fn.n_locals; ip = fn.entry_ip;
        ins = code[ip++]; steps++; goto *dispatch[ins.op];
    }
op15: {
        int64_t rv = stack[sp - 1];
        if (fsp == 0) { *out_res = rv; *out_steps = steps; return; }
        fsp--; stack[base] = rv; sp = base + 1; base = frames[fsp].base; ip = frames[fsp].ret_ip;
        ins = code[ip++]; steps++; goto *dispatch[ins.op];
    }
op16: sp--; ins = code[ip++]; steps++; goto *dispatch[ins.op];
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
