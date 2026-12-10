#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    uint8_t is_text;
    uint8_t tag_idx;
    uint8_t cls_idx;
    uint8_t n_kids;
    uint16_t val;
    int32_t kids[4];
} FlatDom;

typedef struct {
    FlatDom *nodes;
    int32_t len;
} Arena;

static int32_t build_dom(Arena *ar, unsigned depth, uint64_t *st) {
    uint64_t s1 = (*st) * 6364136223846793005ULL + 1442695040888963407ULL;
    int32_t id = ar->len++;
    if (depth == 0) {
        *st = s1;
        ar->nodes[id] = (FlatDom){1, 0, 0, 0, (uint16_t)((s1 >> 24) % 10000ULL), {-1, -1, -1, -1}};
        return id;
    }
    uint8_t ti = (uint8_t)((s1 >> 24) % 4ULL);
    uint8_t ci = (uint8_t)((s1 >> 16) % 5ULL);
    uint8_t nk = (uint8_t)(2 + ((s1 >> 8) % 3ULL));
    ar->nodes[id] = (FlatDom){0, ti, ci, nk, 0, {-1, -1, -1, -1}};
    *st = s1;
    for (uint8_t i = 0; i < nk; i++) {
        ar->nodes[id].kids[i] = build_dom(ar, depth - 1, st);
    }
    return id;
}

static inline char *write_u64(char *p, uint64_t v) {
    char rev[16];
    int n = 0;
    do { rev[n++] = (char)('0' + (v % 10)); v /= 10; } while (v > 0);
    while (n > 0) *p++ = rev[--n];
    return p;
}

static char *render_dom(const FlatDom *nodes, int32_t id, char *p) {
    static const char *tags[4] = {"div", "section", "article", "span"};
    static const size_t tag_lens[4] = {3, 7, 7, 4};
    static const char *clss[5] = {"card", "panel", "row", "badge-primary", "item-container-wide-layout"};
    static const size_t cls_lens[5] = {4, 5, 3, 13, 26};

    const FlatDom *n = &nodes[id];
    if (n->is_text) {
        memcpy(p, "val-", 4); p += 4;
        return write_u64(p, n->val);
    }
    *p++ = '<';
    memcpy(p, tags[n->tag_idx], tag_lens[n->tag_idx]); p += tag_lens[n->tag_idx];
    memcpy(p, " class=\"", 8); p += 8;
    memcpy(p, clss[n->cls_idx], cls_lens[n->cls_idx]); p += cls_lens[n->cls_idx];
    *p++ = '"'; *p++ = '>';
    for (uint8_t i = 0; i < n->n_kids; i++) {
        p = render_dom(nodes, n->kids[i], p);
    }
    *p++ = '<'; *p++ = '/';
    memcpy(p, tags[n->tag_idx], tag_lens[n->tag_idx]); p += tag_lens[n->tag_idx];
    *p++ = '>';
    return p;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t docs = 1600 + extra * 40;

    Arena ar = {(FlatDom *)malloc(1024 * sizeof(FlatDom)), 0};
    char *buf = (char *)malloc(65536);
    if (!ar.nodes || !buf) return 1;

    uint64_t state = 0x1234567890abcdefULL + extra * 7919ULL;
    uint64_t total_bytes = 0;
    uint64_t chk = 0;

    for (uint64_t d = 0; d < docs; d++) {
        ar.len = 0;
        int32_t root = build_dom(&ar, 4, &state);
        char *end = render_dom(ar.nodes, root, buf);
        size_t len = (size_t)(end - buf);
        total_bytes += len;
        for (size_t k = 0; k < len; k++) {
            chk = chk * 131ULL + (uint8_t)buf[k];
        }
    }

    printf("dom_render=%llu:%llu:%llu\n",
           (unsigned long long)docs,
           (unsigned long long)total_bytes,
           (unsigned long long)chk);
    free(buf); free(ar.nodes);
    return 0;
}
