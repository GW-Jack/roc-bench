#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint64_t sieve_count(uint64_t limit) {
    uint8_t *is_prime = (uint8_t *)malloc((size_t)(limit + 1));
    memset(is_prime, 1, (size_t)(limit + 1));
    is_prime[0] = 0;
    is_prime[1] = 0;

    for (uint64_t p = 2; p * p <= limit; p++) {
        if (is_prime[p]) {
            for (uint64_t m = p * p; m <= limit; m += p) {
                is_prime[m] = 0;
            }
        }
    }

    uint64_t sum = 0;
    for (uint64_t i = 2; i <= limit; i++) {
        if (is_prime[i]) sum += i;
    }
    free(is_prime);
    return sum;
}

int main(void) {
    uint64_t acc = 0;
    for (int r = 0; r < 20; r++) {
        acc += sieve_count(100000);
    }
    printf("%llu\n", (unsigned long long)acc);
    return 0;
}
