#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

// Trail-based undo DPLL (zero array copies per recursion) + bitmask literal check
typedef struct {
    int8_t v0, v1, v2;
    int8_t s0, s1, s2;
} Clause;

static bool dpll_trail(const Clause * restrict clauses, size_t nvars, size_t nclauses,
                       int8_t * restrict assign, uint8_t * restrict trail, size_t trail_top) {
    size_t saved = trail_top;
    bool progress = true;
    while (progress) {
        progress = false;
        for (size_t ci = 0; ci < nclauses; ci++) {
            const Clause c = clauses[ci];
            int8_t a0 = (int8_t)(assign[c.v0] * c.s0);
            int8_t a1 = (int8_t)(assign[c.v1] * c.s1);
            int8_t a2 = (int8_t)(assign[c.v2] * c.s2);
            if ((a0 | a1 | a2) == 1 || a0 == 1 || a1 == 1 || a2 == 1) continue;
            int undef = (a0 == 0) + (a1 == 0) + (a2 == 0);
            if (undef == 0) {
                while (trail_top > saved) assign[trail[--trail_top]] = 0;
                return false;
            }
            if (undef == 1) {
                int8_t uv, us;
                if (a0 == 0) { uv = c.v0; us = c.s0; }
                else if (a1 == 0) { uv = c.v1; us = c.s1; }
                else { uv = c.v2; us = c.s2; }
                assign[uv] = us;
                trail[trail_top++] = (uint8_t)uv;
                progress = true;
            }
        }
    }

    size_t pick = 0;
    for (size_t v = 1; v <= nvars; v++) {
        if (assign[v] == 0) { pick = v; break; }
    }
    if (pick == 0) return true;

    assign[pick] = 1;
    trail[trail_top] = (uint8_t)pick;
    if (dpll_trail(clauses, nvars, nclauses, assign, trail, trail_top + 1)) return true;

    assign[pick] = -1;
    if (dpll_trail(clauses, nvars, nclauses, assign, trail, trail_top + 1)) return true;

    assign[pick] = 0;
    while (trail_top > saved) assign[trail[--trail_top]] = 0;
    return false;
}

static bool verify_sat(const Clause *clauses, size_t nclauses, const int8_t *assign) {
    for (size_t ci = 0; ci < nclauses; ci++) {
        const Clause c = clauses[ci];
        if (assign[c.v0] * c.s0 != 1 &&
            assign[c.v1] * c.s1 != 1 &&
            assign[c.v2] * c.s2 != 1) {
            return false;
        }
    }
    return true;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t instances = 60 + extra * 3;
    const size_t nvars = 42;
    const size_t nclauses = 178;

    Clause clauses[178];
    uint64_t state = 0x5555aaaa3333ccccULL + extra * 7919ULL;
    uint64_t sat_cnt = 0, verified = 0, chk = 0;

    for (uint64_t inst = 0; inst < instances; inst++) {
        for (size_t ci = 0; ci < nclauses; ci++) {
            int8_t vs[3], ss[3];
            for (size_t k = 0; k < 3; k++) {
                state = state * 6364136223846793005ULL + 1442695040888963407ULL;
                vs[k] = (int8_t)(((state >> 24) % nvars) + 1);
                ss[k] = ((state >> 16) & 1ULL) == 0 ? 1 : -1;
            }
            clauses[ci] = (Clause){vs[0], vs[1], vs[2], ss[0], ss[1], ss[2]};
        }
        int8_t assign[64] = {0};
        uint8_t trail[64];
        if (dpll_trail(clauses, nvars, nclauses, assign, trail, 0)) {
            sat_cnt++;
            if (verify_sat(clauses, nclauses, assign)) verified++;
            chk = chk * 131ULL + 1ULL;
        } else {
            chk = chk * 131ULL + 2ULL;
        }
    }

    printf("sat_dpll=%llu:%llu:%llu:%llu\n",
           (unsigned long long)instances,
           (unsigned long long)sat_cnt,
           (unsigned long long)verified,
           (unsigned long long)chk);
    return 0;
}
