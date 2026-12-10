#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static inline int8_t lit_val(const int8_t *assign, int32_t lit) {
    return lit > 0 ? assign[lit] : (int8_t)(-assign[-lit]);
}

static bool dpll(const int32_t *clauses, size_t nvars, size_t nclauses, int8_t *assign) {
    int8_t local[64];
    memcpy(local, assign, nvars + 1);

    bool progress = true;
    while (progress) {
        progress = false;
        for (size_t ci = 0; ci < nclauses; ci++) {
            int32_t l0 = clauses[ci * 3];
            int32_t l1 = clauses[ci * 3 + 1];
            int32_t l2 = clauses[ci * 3 + 2];
            int8_t v0 = lit_val(local, l0);
            int8_t v1 = lit_val(local, l1);
            int8_t v2 = lit_val(local, l2);
            if (v0 == 1 || v1 == 1 || v2 == 1) continue;
            int undef = 0;
            int32_t unit_lit = 0;
            if (v0 == 0) { undef++; unit_lit = l0; }
            if (v1 == 0) { undef++; unit_lit = l1; }
            if (v2 == 0) { undef++; unit_lit = l2; }
            if (undef == 0) return false;
            if (undef == 1) {
                if (unit_lit > 0) local[unit_lit] = 1;
                else local[-unit_lit] = -1;
                progress = true;
            }
        }
    }

    size_t pick = 0;
    for (size_t v = 1; v <= nvars; v++) {
        if (local[v] == 0) { pick = v; break; }
    }
    if (pick == 0) {
        memcpy(assign, local, nvars + 1);
        return true;
    }

    local[pick] = 1;
    if (dpll(clauses, nvars, nclauses, local)) {
        memcpy(assign, local, nvars + 1);
        return true;
    }
    local[pick] = -1;
    if (dpll(clauses, nvars, nclauses, local)) {
        memcpy(assign, local, nvars + 1);
        return true;
    }
    return false;
}

static bool verify_sat(const int32_t *clauses, size_t nclauses, const int8_t *assign) {
    for (size_t ci = 0; ci < nclauses; ci++) {
        if (lit_val(assign, clauses[ci * 3]) != 1 &&
            lit_val(assign, clauses[ci * 3 + 1]) != 1 &&
            lit_val(assign, clauses[ci * 3 + 2]) != 1) {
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

    int32_t clauses[178 * 3];
    uint64_t state = 0x5555aaaa3333ccccULL + extra * 7919ULL;
    uint64_t sat_cnt = 0, verified = 0, chk = 0;

    for (uint64_t inst = 0; inst < instances; inst++) {
        for (size_t ci = 0; ci < nclauses; ci++) {
            for (size_t k = 0; k < 3; k++) {
                state = state * 6364136223846793005ULL + 1442695040888963407ULL;
                int32_t v = (int32_t)(((state >> 24) % nvars) + 1);
                int32_t s = ((state >> 16) & 1ULL) == 0 ? 1 : -1;
                clauses[ci * 3 + k] = v * s;
            }
        }
        int8_t assign[64] = {0};
        if (dpll(clauses, nvars, nclauses, assign)) {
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
