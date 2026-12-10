#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static void scan_ac(const uint16_t * restrict go, const uint16_t * restrict out,
                    const uint8_t * restrict text, size_t n,
                    uint64_t * restrict out_hits, uint64_t * restrict out_chk) {
    uint32_t st = 0;
    uint64_t hits = 0;
    uint64_t chk = 0;
    for (size_t i = 0; i < n; i++) {
        st = go[(st << 3) | text[i]];
        uint16_t o = out[st];
        if (__builtin_expect(o != 0, 0)) {
            hits += o;
            chk = chk * 131ULL + (uint64_t)i * (uint64_t)o;
        }
    }
    *out_hits = hits;
    *out_chk = chk;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const size_t text_len = 2500000 + (size_t)extra * 50000;
    const size_t alpha = 8;

    uint16_t go[1024 * 8] = {0};
    uint16_t fail[1024] = {0};
    uint16_t out[1024] = {0};
    size_t num_states = 1;

    uint64_t pstate = 0x1122334455667789ULL;
    for (size_t p = 0; p < 96; p++) {
        pstate = pstate * 6364136223846793005ULL + 1442695040888963407ULL;
        size_t plen = 5 + (size_t)((pstate >> 24) % 5ULL);
        size_t cur = 0;
        for (size_t k = 0; k < plen; k++) {
            pstate = pstate * 6364136223846793005ULL + 1442695040888963407ULL;
            size_t ch = (size_t)((pstate >> 24) & 7ULL);
            uint16_t nxt = go[cur * alpha + ch];
            if (nxt == 0) {
                uint16_t nid = (uint16_t)(num_states++);
                go[cur * alpha + ch] = nid;
                cur = nid;
            } else {
                cur = nxt;
            }
        }
        out[cur]++;
    }

    uint16_t q[1024];
    size_t qhead = 0, qtail = 0;
    for (size_t c = 0; c < alpha; c++) {
        if (go[c] != 0) {
            fail[go[c]] = 0;
            q[qtail++] = go[c];
        }
    }
    while (qhead < qtail) {
        uint16_t u = q[qhead++];
        uint16_t fu = fail[u];
        for (size_t c = 0; c < alpha; c++) {
            uint16_t v = go[(size_t)u * alpha + c];
            if (v != 0) {
                uint16_t fv = go[(size_t)fu * alpha + c];
                fail[v] = fv;
                out[v] += out[fv];
                q[qtail++] = v;
            } else {
                go[(size_t)u * alpha + c] = go[(size_t)fu * alpha + c];
            }
        }
    }

    uint8_t *text = (uint8_t *)malloc(text_len);
    if (!text) return 1;
    uint64_t tstate = 0xabcdef9876543211ULL + extra * 4999ULL;
    for (size_t i = 0; i < text_len; i++) {
        tstate = tstate * 6364136223846793005ULL + 1442695040888963407ULL;
        text[i] = (uint8_t)((tstate >> 24) & 7ULL);
    }

    uint64_t hits = 0, chk = 0;
    scan_ac(go, out, text, text_len, &hits, &chk);

    printf("aho_corasick=%zu:%zu:%llu:%llu\n",
           text_len, num_states, (unsigned long long)hits, (unsigned long long)chk);
    free(text);
    return 0;
}
