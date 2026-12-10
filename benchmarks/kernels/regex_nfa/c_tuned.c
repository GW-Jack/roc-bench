#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef enum {
    ST_MATCH,
    ST_CHAR,
    ST_SET3,
    ST_WILD,
    ST_SPLIT,
} StateKind;

typedef struct {
    StateKind kind;
    uint8_t a, b, c;
    uint32_t out1, out2;
} State;

typedef struct {
    State states[64];
    uint32_t len;
    uint64_t start_mask;
    // Precomputed bit-parallel transition table: trans[char_class][state_idx] -> eps_closure(next)
    uint64_t eps_tab[64];
    uint64_t char_mask[4]; // bitmask of states accepting 'a','c','g','t'
} FastNFA;

static inline int dna_idx(uint8_t ch) {
    return ch == 'a' ? 0 : (ch == 'c' ? 1 : (ch == 'g' ? 2 : 3));
}

static uint32_t add_state(FastNFA *n, State s) {
    uint32_t id = n->len++;
    n->states[id] = s;
    return id;
}

static uint32_t compile_lit(FastNFA *n, uint8_t ch, uint32_t next) {
    return add_state(n, (State){ST_CHAR, ch, 0, 0, next, 0});
}
static uint32_t compile_set3(FastNFA *n, uint8_t a, uint8_t b, uint8_t c, uint32_t next) {
    return add_state(n, (State){ST_SET3, a, b, c, next, 0});
}
static uint32_t compile_wild(FastNFA *n, uint32_t next) {
    return add_state(n, (State){ST_WILD, 0, 0, 0, next, 0});
}
static uint32_t compile_seq_bytes(FastNFA *n, const char *str, size_t len, uint32_t next) {
    uint32_t cur = next;
    for (size_t i = len; i > 0; i--) cur = compile_lit(n, (uint8_t)str[i - 1], cur);
    return cur;
}
static uint32_t compile_alt(FastNFA *n, uint32_t s1, uint32_t s2) {
    return add_state(n, (State){ST_SPLIT, 0, 0, 0, s1, s2});
}

static uint64_t eps_closure(const FastNFA *n, uint64_t mask) {
    bool changed = true;
    while (changed) {
        changed = false;
        uint64_t pending = mask;
        while (pending) {
            unsigned idx = (unsigned)__builtin_ctzll(pending);
            pending &= pending - 1;
            if (n->states[idx].kind == ST_SPLIT) {
                uint64_t add = (1ULL << n->states[idx].out1) | (1ULL << n->states[idx].out2);
                if ((mask | add) != mask) {
                    mask |= add;
                    changed = true;
                }
            }
        }
    }
    return mask;
}

static void finish_nfa(FastNFA *n, uint32_t start) {
    n->start_mask = eps_closure(n, 1ULL << start);
    static const uint8_t DNA[4] = {'a', 'c', 'g', 't'};
    for (int d = 0; d < 4; d++) n->char_mask[d] = 0;
    for (uint32_t i = 0; i < n->len; i++) {
        const State *st = &n->states[i];
        n->eps_tab[i] = (st->kind == ST_CHAR || st->kind == ST_SET3 || st->kind == ST_WILD)
            ? eps_closure(n, 1ULL << st->out1) : 0;
        for (int d = 0; d < 4; d++) {
            uint8_t ch = DNA[d];
            if ((st->kind == ST_CHAR && ch == st->a) ||
                (st->kind == ST_SET3 && (ch == st->a || ch == st->b || ch == st->c)) ||
                (st->kind == ST_WILD)) {
                n->char_mask[d] |= (1ULL << i);
            }
        }
    }
}

static inline bool nfa_search_fast(const FastNFA * restrict n, const uint8_t * restrict buf, size_t len) {
    uint64_t cur = n->start_mask;
    for (size_t i = 0; i < len; i++) {
        uint64_t active = cur & n->char_mask[dna_idx(buf[i])];
        uint64_t next = n->start_mask;
        while (active) {
            unsigned idx = (unsigned)__builtin_ctzll(active);
            active &= active - 1;
            next |= n->eps_tab[idx];
        }
        if (next & 1ULL) return true;
        cur = next;
    }
    return false;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t records = 50000 + (size_t)extra * 1000;
    const size_t rec_len = 48;
    const size_t total_bytes = records * rec_len;

    uint8_t *buf = (uint8_t *)malloc(total_bytes);
    if (!buf) return 1;

    static const uint8_t DNA[4] = {'a', 'c', 'g', 't'};
    uint64_t state = 0x243f6a8885a308d3ULL + extra * 8191ULL;
    for (size_t i = 0; i < total_bytes; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        buf[i] = DNA[(state >> 30) & 3ULL];
    }

    FastNFA p1 = {.len = 1};
    p1.states[0].kind = ST_MATCH;
    finish_nfa(&p1, compile_alt(&p1, compile_seq_bytes(&p1, "agggta", 6, 0),
                                     compile_seq_bytes(&p1, "taccct", 6, 0)));

    FastNFA p2 = {.len = 1};
    p2.states[0].kind = ST_MATCH;
    uint32_t p2a = compile_set3(&p2, 'c', 'g', 't', compile_seq_bytes(&p2, "gggta", 5, 0));
    uint32_t p2b = compile_seq_bytes(&p2, "taccc", 5, compile_set3(&p2, 'a', 'c', 'g', 0));
    finish_nfa(&p2, compile_alt(&p2, p2a, p2b));

    FastNFA p3 = {.len = 1};
    p3.states[0].kind = ST_MATCH;
    uint32_t p3_tt = compile_seq_bytes(&p3, "tt", 2, 0);
    uint32_t p3_star = add_state(&p3, (State){ST_SPLIT, 0, 0, 0, p3_tt, p3_tt});
    uint32_t p3_ag = compile_set3(&p3, 'a', 'g', 'g', p3_star);
    p3.states[p3_star].out1 = p3_ag;
    uint32_t p3_g = compile_lit(&p3, 'g', p3_star);
    uint32_t p3_plus_sp = add_state(&p3, (State){ST_SPLIT, 0, 0, 0, p3_g, p3_g});
    uint32_t p3_ct = compile_set3(&p3, 'c', 't', 't', p3_plus_sp);
    p3.states[p3_plus_sp].out1 = p3_ct;
    finish_nfa(&p3, compile_lit(&p3, 'a', p3_ct));

    FastNFA p4 = {.len = 1};
    p4.states[0].kind = ST_MATCH;
    uint32_t p4_g = compile_lit(&p4, 'g', 0);
    uint32_t p4_ac = compile_alt(&p4, compile_lit(&p4, 'a', p4_g), compile_lit(&p4, 'c', p4_g));
    uint32_t p4_tt = compile_seq_bytes(&p4, "tt", 2, p4_ac);
    uint32_t p4_w2 = compile_wild(&p4, p4_tt);
    uint32_t p4_w1 = compile_wild(&p4, p4_w2);
    finish_nfa(&p4, compile_seq_bytes(&p4, "gg", 2, p4_w1));

    uint64_t matches = 0;
    uint64_t chk = 0;
    for (size_t r = 0; r < records; r++) {
        const uint8_t *rec = buf + r * rec_len;
        uint64_t bits = 0;
        if (nfa_search_fast(&p1, rec, rec_len)) { matches++; bits |= 1; }
        if (nfa_search_fast(&p2, rec, rec_len)) { matches++; bits |= 2; }
        if (nfa_search_fast(&p3, rec, rec_len)) { matches++; bits |= 4; }
        if (nfa_search_fast(&p4, rec, rec_len)) { matches++; bits |= 8; }
        chk = chk * 131ULL + bits;
    }

    printf("regex_nfa=%zu:%llu:%llu\n",
           records, (unsigned long long)matches, (unsigned long long)chk);
    free(buf);
    return 0;
}
