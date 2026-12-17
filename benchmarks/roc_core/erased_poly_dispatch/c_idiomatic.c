#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// 1. Static/vtable polymorphic models matching Roc `where` types
typedef struct { int64_t v, bias; } Counter;
typedef struct { int64_t energy, floor_v; } Decay;
typedef struct { uint64_t s0, s1; } XorMix;
typedef struct { int64_t sum, prev, weight; } Rolling;

static void counter_step(void *p, uint64_t k) {
    Counter *c = (Counter *)p;
    c->v = (int64_t)((uint64_t)c->v + (k % 97ULL) + (uint64_t)c->bias);
    c->bias ^= (int64_t)(k % 13ULL);
}
static int64_t counter_score(const void *p) {
    const Counter *c = (const Counter *)p;
    return c->v ^ (int64_t)((uint64_t)c->bias * 3ULL);
}

static void decay_step(void *p, uint64_t k) {
    Decay *d = (Decay *)p;
    int64_t impulse = (int64_t)((k * 17ULL) % 101ULL) - 40;
    int64_t decayed = d->energy - (d->energy / 8) + impulse;
    d->energy = decayed < d->floor_v ? d->floor_v : decayed;
}
static int64_t decay_score(const void *p) {
    const Decay *d = (const Decay *)p;
    return (int64_t)((uint64_t)d->energy + (uint64_t)d->floor_v);
}

static void xormix_step(void *p, uint64_t k) {
    XorMix *x = (XorMix *)p;
    uint64_t t = (x->s0 ^ (x->s0 << 13)) + k;
    uint64_t ns0 = x->s1;
    uint64_t ns1 = (x->s1 ^ (x->s1 >> 7) ^ t) + 0x9e3779b97f4a7c15ULL;
    x->s0 = ns0;
    x->s1 = ns1;
}
static int64_t xormix_score(const void *p) {
    const XorMix *x = (const XorMix *)p;
    return (int64_t)((x->s0 ^ x->s1) % 1000000007ULL);
}

static void rolling_step(void *p, uint64_t k) {
    Rolling *r = (Rolling *)p;
    int64_t x = (int64_t)(k % 53ULL) * r->weight;
    r->sum = (int64_t)((uint64_t)r->sum + (uint64_t)x - (uint64_t)(r->prev / 2));
    r->prev = x;
}
static int64_t rolling_score(const void *p) {
    const Rolling *r = (const Rolling *)p;
    return (int64_t)((uint64_t)r->sum + (uint64_t)r->prev + (uint64_t)r->weight);
}

typedef struct {
    void (*step)(void *, uint64_t);
    int64_t (*score)(const void *);
} ModelVTable;

static int64_t run_model(void *st, const ModelVTable *vt, uint64_t n_steps, uint64_t offset) {
    uint64_t acc = 0;
    for (uint64_t i = 0; i < n_steps; i++) {
        vt->step(st, i + offset);
        acc += (uint64_t)vt->score(st);
    }
    return (int64_t)acc;
}

// 2. Erased closures
typedef struct {
    int64_t (*fn)(const void *env, int64_t x);
    void *env;
} Stage;

typedef struct { int64_t tbl[8]; int64_t kind; } Env0;
typedef struct { int64_t bias; } Env1;
typedef struct { int64_t tbl[8]; } Env2;
typedef struct { int64_t mask; } Env3;

static int64_t stage_fn0(const void *e, int64_t x) {
    const Env0 *env = (const Env0 *)e;
    uint64_t idx = ((uint64_t)x) % 8ULL;
    return (int64_t)((uint64_t)x + (uint64_t)env->tbl[idx]) ^ env->kind;
}
static int64_t stage_fn1(const void *e, int64_t x) {
    const Env1 *env = (const Env1 *)e;
    return (int64_t)((uint64_t)x * 3ULL + (uint64_t)env->bias);
}
static int64_t stage_fn2(const void *e, int64_t x) {
    const Env2 *env = (const Env2 *)e;
    uint64_t idx = (((uint64_t)x) >> 2) % 8ULL;
    return (int64_t)((uint64_t)x - (uint64_t)env->tbl[idx] + (uint64_t)(x / 16));
}
static int64_t stage_fn3(const void *e, int64_t x) {
    const Env3 *env = (const Env3 *)e;
    return (int64_t)((uint64_t)(x ^ env->mask) + 11ULL);
}

// 3. String log builder
typedef struct {
    char *data;
    size_t len, cap;
} StrBuf;

static void sb_append(StrBuf *sb, const char *s, size_t n) {
    if (sb->len + n > sb->cap) {
        size_t ncap = sb->cap ? sb->cap * 2 : 1024;
        while (ncap < sb->len + n) ncap *= 2;
        sb->data = (char *)realloc(sb->data, ncap);
        if (!sb->data) abort();
        sb->cap = ncap;
    }
    memcpy(sb->data + sb->len, s, n);
    sb->len += n;
}

static void sb_append_u64(StrBuf *sb, uint64_t v) {
    char tmp[24];
    size_t n = 0;
    do { tmp[n++] = (char)('0' + (v % 10u)); v /= 10u; } while (v != 0);
    for (size_t i = 0; i < n / 2; i++) {
        char c = tmp[i];
        tmp[i] = tmp[n - 1 - i];
        tmp[n - 1 - i] = c;
    }
    sb_append(sb, tmp, n);
}

static void sb_append_i64(StrBuf *sb, int64_t v) {
    if (v < 0) {
        sb_append(sb, "-", 1);
        sb_append_u64(sb, (uint64_t)(-(v + 1)) + 1ULL);
    } else {
        sb_append_u64(sb, (uint64_t)v);
    }
}

static void fmt_node_into(StrBuf *sb, uint64_t id, int64_t val, uint64_t depth) {
    if (depth == 0) {
        sb_append_u64(sb, id);
        sb_append(sb, ":", 1);
        sb_append_i64(sb, val % 1000);
    } else {
        fmt_node_into(sb, id + 1, (int64_t)((uint64_t)val + 19ULL), depth - 1);
        sb_append(sb, "/", 1);
        sb_append_u64(sb, id % 31ULL);
    }
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    uint64_t poly_steps = 400000ULL + extra * 10000ULL;

    Counter c = {11, 5};
    Decay d = {100, -50};
    XorMix x = {0x123456789abcdef1ULL + extra, 0xfedcba9876543217ULL};
    Rolling r = {0, 0, 7};
    static const ModelVTable vt_c = {counter_step, counter_score};
    static const ModelVTable vt_d = {decay_step, decay_score};
    static const ModelVTable vt_x = {xormix_step, xormix_score};
    static const ModelVTable vt_r = {rolling_step, rolling_score};

    int64_t s_ctr = run_model(&c, &vt_c, poly_steps, extra);
    int64_t s_dec = run_model(&d, &vt_d, poly_steps, extra + 1);
    int64_t s_xor = run_model(&x, &vt_x, poly_steps, extra + 2);
    int64_t s_rol = run_model(&r, &vt_r, poly_steps, extra + 3);

    Stage stages[16];
    for (uint64_t k = 0; k < 16; k++) {
        uint64_t kind = k + extra;
        uint64_t m = kind % 4ULL;
        if (m == 0) {
            Env0 *e = (Env0 *)malloc(sizeof(Env0));
            static const int64_t t[8] = {3, 7, 11, 13, 17, 19, 23, 29};
            memcpy(e->tbl, t, sizeof(t));
            e->kind = (int64_t)kind;
            stages[k] = (Stage){stage_fn0, e};
        } else if (m == 1) {
            Env1 *e = (Env1 *)malloc(sizeof(Env1));
            e->bias = (int64_t)(kind * 5ULL + 3ULL);
            stages[k] = (Stage){stage_fn1, e};
        } else if (m == 2) {
            Env2 *e = (Env2 *)malloc(sizeof(Env2));
            static const int64_t t[8] = {5, -3, 9, -7, 13, -11, 17, -15};
            memcpy(e->tbl, t, sizeof(t));
            stages[k] = (Stage){stage_fn2, e};
        } else {
            Env3 *e = (Env3 *)malloc(sizeof(Env3));
            e->mask = (int64_t)((kind * 0x517cc1b7ULL) % 1021ULL);
            stages[k] = (Stage){stage_fn3, e};
        }
    }

    uint64_t erased_iters = 125000ULL + extra * 2500ULL;
    int64_t erased_acc = (int64_t)(((uint64_t)s_ctr + (uint64_t)s_dec) ^ ((uint64_t)s_xor + (uint64_t)s_rol));
    for (uint64_t j = 0; j < erased_iters; j++) {
        int64_t cur = (int64_t)((uint64_t)erased_acc + j);
        for (int k = 0; k < 16; k++) {
            cur = stages[k].fn(stages[k].env, cur);
        }
        erased_acc = cur;
    }

    uint64_t log_iters = 30000ULL + extra * 500ULL;
    StrBuf sb = {(char *)malloc(524288), 0, 524288};
    for (uint64_t m = 0; m < log_iters; m++) {
        fmt_node_into(&sb, m, (int64_t)((uint64_t)erased_acc + m), 2);
        sb_append(&sb, ";", 1);
    }

    int64_t poly_sum = (int64_t)((uint64_t)s_ctr + (uint64_t)s_dec + (uint64_t)s_xor + (uint64_t)s_rol);
    printf("erased_poly_dispatch=%lld:%lld:%llu\n",
           (long long)poly_sum, (long long)erased_acc, (unsigned long long)sb.len);

    free(sb.data);
    for (int k = 0; k < 16; k++) free(stages[k].env);
    return 0;
}
