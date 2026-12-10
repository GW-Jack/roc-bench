#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct Node {
    int64_t val;
    struct Node *next;
} Node;

static Node *cons(int64_t v, Node *next) {
    Node *n = (Node *)malloc(sizeof(Node));
    if (!n) exit(1);
    n->val = v;
    n->next = next;
    return n;
}

static void free_list(Node *xs) {
    while (xs) {
        Node *n = xs->next;
        free(xs);
        xs = n;
    }
}

static Node *map_list(Node *xs) {
    for (Node *p = xs; p; p = p->next) {
        p->val = p->val * 3 + 1;
    }
    return xs;
}

static Node *filter_list(Node *xs) {
    Node dummy = {0, NULL};
    Node *tail = &dummy;
    while (xs) {
        Node *next = xs->next;
        if (xs->val % 5 != 0) {
            tail->next = xs;
            tail = xs;
            tail->next = NULL;
        } else {
            free(xs);
        }
        xs = next;
    }
    return dummy.next;
}

static Node *merge_sorted(Node *a, Node *b) {
    Node dummy = {0, NULL};
    Node *tail = &dummy;
    while (a && b) {
        if (a->val <= b->val) {
            tail->next = a;
            a = a->next;
        } else {
            tail->next = b;
            b = b->next;
        }
        tail = tail->next;
    }
    tail->next = a ? a : b;
    return dummy.next;
}

static Node *list_mergesort(Node *xs) {
    if (!xs || !xs->next) return xs;
    Node *a = NULL, *b = NULL;
    bool to_a = true;
    while (xs) {
        Node *next = xs->next;
        if (to_a) {
            xs->next = a;
            a = xs;
        } else {
            xs->next = b;
            b = xs;
        }
        to_a = !to_a;
        xs = next;
    }
    return merge_sorted(list_mergesort(a), list_mergesort(b));
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t rounds = 30 + extra;
    const uint64_t chunk = 4096;

    uint64_t state = 0x1020304050607081ULL + extra * 6151ULL;
    uint64_t total_kept = 0;
    uint64_t sorted_rounds = 0;
    uint64_t chk = 0;

    for (uint64_t r = 0; r < rounds; r++) {
        Node *lst = NULL;
        for (uint64_t i = 0; i < chunk; i++) {
            state = state * 6364136223846793005ULL + 1442695040888963407ULL;
            int64_t v = (int64_t)((state >> 20) % 100000ULL) - 50000;
            lst = cons(v, lst);
        }
        lst = map_list(lst);
        lst = filter_list(lst);
        lst = list_mergesort(lst);

        int64_t prev = -999999999LL;
        bool ok = true;
        for (Node *p = lst; p; p = p->next) {
            if (p->val < prev) ok = false;
            prev = p->val;
            total_kept++;
            chk = chk * 131ULL + (uint64_t)p->val;
        }
        if (ok) sorted_rounds++;
        free_list(lst);
    }

    printf("list_mergesort_adt=%llu:%llu:%llu:%llu\n",
           (unsigned long long)rounds,
           (unsigned long long)total_kept,
           (unsigned long long)sorted_rounds,
           (unsigned long long)chk);
    return 0;
}
