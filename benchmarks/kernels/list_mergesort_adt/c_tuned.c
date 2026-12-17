#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

/* Arena-pooled singly-linked list ADT (preserves genuine pointer-chasing linked-list mergesort). */
typedef struct Node {
    int64_t val;
    struct Node *next;
} Node;

static inline Node *merge_sorted(Node *a, Node *b) {
    Node dummy;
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

/* Bottom-up iterative linked-list mergesort (O(1) stack, genuine linked-list pointer rewiring). */
static Node *list_mergesort(Node *head) {
    if (!head || !head->next) return head;
    Node *bins[32] = {0};
    while (head) {
        Node *cur = head;
        head = head->next;
        cur->next = NULL;
        int b = 0;
        while (b < 31 && bins[b]) {
            cur = merge_sorted(bins[b], cur);
            bins[b] = NULL;
            b++;
        }
        bins[b] = cur;
    }
    Node *res = NULL;
    for (int b = 0; b < 32; b++) {
        if (bins[b]) res = res ? merge_sorted(bins[b], res) : bins[b];
    }
    return res;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t rounds = 30 + extra;
    const size_t chunk = 4096;

    Node *pool = (Node *)malloc(chunk * sizeof(Node));
    if (!pool) return 1;

    uint64_t state = 0x1020304050607081ULL + extra * 6151ULL;
    uint64_t total_kept = 0;
    uint64_t sorted_rounds = 0;
    uint64_t chk = 0;

    for (uint64_t r = 0; r < rounds; r++) {
        Node *lst = NULL;
        for (size_t i = 0; i < chunk; i++) {
            state = state * 6364136223846793005ULL + 1442695040888963407ULL;
            int64_t v = (int64_t)((state >> 20) % 100000ULL) - 50000;
            Node *n = &pool[i];
            n->val = v;
            n->next = lst;
            lst = n;
        }
        /* Map and filter in-place on the linked list. */
        Node dummy = {0, NULL};
        Node *tail = &dummy;
        for (Node *p = lst; p; p = p->next) {
            p->val = p->val * 3 + 1;
            if (p->val % 5 != 0) {
                tail->next = p;
                tail = p;
            }
        }
        tail->next = NULL;
        lst = list_mergesort(dummy.next);

        int64_t prev = -999999999LL;
        bool ok = true;
        for (Node *p = lst; p; p = p->next) {
            if (p->val < prev) ok = false;
            prev = p->val;
            total_kept++;
            chk = chk * 131ULL + (uint64_t)p->val;
        }
        if (ok) sorted_rounds++;
    }

    free(pool);
    printf("list_mergesort_adt=%llu:%llu:%llu:%llu\n",
           (unsigned long long)rounds,
           (unsigned long long)total_kept,
           (unsigned long long)sorted_rounds,
           (unsigned long long)chk);
    return 0;
}
