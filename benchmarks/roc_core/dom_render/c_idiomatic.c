#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef enum { DOM_TEXT, DOM_ELEM } DomKind;

typedef struct Dom {
    DomKind kind;
    const char *tag;
    const char *cls;
    char *text;
    struct Dom **kids;
    size_t n_kids;
} Dom;

typedef struct {
    char *data;
    size_t len;
    size_t cap;
} StrBuf;

static void sb_append(StrBuf *sb, const char *s, size_t n) {
    if (sb->len + n > sb->cap) {
        size_t ncap = sb->cap ? sb->cap * 2 : 256;
        while (ncap < sb->len + n) ncap *= 2;
        sb->data = (char *)realloc(sb->data, ncap);
        if (!sb->data) exit(1);
        sb->cap = ncap;
    }
    memcpy(sb->data + sb->len, s, n);
    sb->len += n;
}

static const char *tag_for(uint64_t k) {
    static const char *t[4] = {"div", "section", "article", "span"};
    return t[k];
}

static const char *class_for(uint64_t k) {
    static const char *c[5] = {"card", "panel", "row", "badge-primary", "item-container-wide-layout"};
    return c[k];
}

static size_t fmt_u64(char *dst, uint64_t v) {
    char tmp[24];
    size_t n = 0;
    do { tmp[n++] = (char)('0' + (v % 10ULL)); v /= 10ULL; } while (v != 0);
    for (size_t i = 0; i < n; i++) dst[i] = tmp[n - 1 - i];
    return n;
}

static Dom *build_dom(unsigned depth, uint64_t *st) {
    uint64_t s1 = (*st) * 6364136223846793005ULL + 1442695040888963407ULL;
    Dom *n = (Dom *)malloc(sizeof(Dom));
    if (!n) exit(1);
    if (depth == 0) {
        *st = s1;
        n->kind = DOM_TEXT;
        n->tag = NULL; n->cls = NULL; n->kids = NULL; n->n_kids = 0;
        n->text = (char *)malloc(32);
        if (!n->text) exit(1);
        memcpy(n->text, "val-", 4);
        size_t len = fmt_u64(n->text + 4, (s1 >> 24) % 10000ULL);
        n->text[4 + len] = '\0';
        return n;
    }
    n->kind = DOM_ELEM;
    n->tag = tag_for((s1 >> 24) % 4ULL);
    n->cls = class_for((s1 >> 16) % 5ULL);
    n->text = NULL;
    size_t nk = 2 + (size_t)((s1 >> 8) % 3ULL);
    n->n_kids = nk;
    n->kids = (Dom **)malloc(nk * sizeof(Dom *));
    if (!n->kids) exit(1);
    *st = s1;
    for (size_t i = 0; i < nk; i++) {
        n->kids[i] = build_dom(depth - 1, st);
    }
    return n;
}

static void render_dom(const Dom *n, StrBuf *sb) {
    if (n->kind == DOM_TEXT) {
        sb_append(sb, n->text, strlen(n->text));
        return;
    }
    sb_append(sb, "<", 1);
    sb_append(sb, n->tag, strlen(n->tag));
    sb_append(sb, " class=\"", 8);
    sb_append(sb, n->cls, strlen(n->cls));
    sb_append(sb, "\">", 2);
    for (size_t i = 0; i < n->n_kids; i++) {
        render_dom(n->kids[i], sb);
    }
    sb_append(sb, "</", 2);
    sb_append(sb, n->tag, strlen(n->tag));
    sb_append(sb, ">", 1);
}

static void free_dom(Dom *n) {
    if (!n) return;
    if (n->kind == DOM_TEXT) {
        free(n->text);
    } else {
        for (size_t i = 0; i < n->n_kids; i++) free_dom(n->kids[i]);
        free(n->kids);
    }
    free(n);
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t docs = 1600 + extra * 40;

    uint64_t state = 0x1234567890abcdefULL + extra * 7919ULL;
    uint64_t total_bytes = 0;
    uint64_t chk = 0;

    for (uint64_t d = 0; d < docs; d++) {
        Dom *root = build_dom(4, &state);
        StrBuf sb = {NULL, 0, 0};
        render_dom(root, &sb);
        total_bytes += sb.len;
        for (size_t k = 0; k < sb.len; k++) {
            chk = chk * 131ULL + (uint8_t)sb.data[k];
        }
        free(sb.data);
        free_dom(root);
    }

    printf("dom_render=%llu:%llu:%llu\n",
           (unsigned long long)docs,
           (unsigned long long)total_bytes,
           (unsigned long long)chk);
    return 0;
}
