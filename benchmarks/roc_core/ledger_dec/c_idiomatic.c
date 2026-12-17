#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef __int128 i128;
typedef unsigned __int128 u128;

#define DEC_SCALE 1000000000000000000ULL

static void mul_u128(u128 a, u128 b, u128 *hi_out, u128 *lo_out) {
    uint64_t a_lo = (uint64_t)a, a_hi = (uint64_t)(a >> 64);
    uint64_t b_lo = (uint64_t)b, b_hi = (uint64_t)(b >> 64);
    u128 p0 = (u128)a_lo * b_lo;
    u128 p1 = (u128)a_lo * b_hi;
    u128 p2 = (u128)a_hi * b_lo;
    u128 p3 = (u128)a_hi * b_hi;
    u128 mid = (p0 >> 64) + (uint64_t)p1 + (uint64_t)p2;
    *lo_out = (p0 & 0xffffffffffffffffULL) | (mid << 64);
    *hi_out = p3 + (p1 >> 64) + (p2 >> 64) + (mid >> 64);
}

static u128 udiv_u256_by_u64(u128 hi, u128 lo, uint64_t d) {
    uint64_t r = (uint64_t)(hi % d);
    u128 w1 = ((u128)r << 64) | (uint64_t)(lo >> 64);
    uint64_t q1 = (uint64_t)(w1 / d);
    uint64_t r1 = (uint64_t)(w1 % d);
    u128 w0 = ((u128)r1 << 64) | (uint64_t)lo;
    uint64_t q0 = (uint64_t)(w0 / d);
    return ((u128)q1 << 64) | q0;
}

static i128 dec_mul(i128 a, i128 b) {
    int neg = (a < 0) != (b < 0);
    u128 ua = a < 0 ? (u128)(-(a + 1)) + 1 : (u128)a;
    u128 ub = b < 0 ? (u128)(-(b + 1)) + 1 : (u128)b;
    u128 hi, lo;
    mul_u128(ua, ub, &hi, &lo);
    u128 mag = udiv_u256_by_u64(hi, lo, DEC_SCALE);
    return neg ? -(i128)mag : (i128)mag;
}

typedef enum {
    TX_DEPOSIT, TX_WITHDRAW, TX_TRANSFER, TX_FEE,
    TX_DIVIDEND, TX_INTEREST, TX_REBATE, TX_TAX
} TxKind;

typedef struct {
    TxKind kind;
    size_t a, b;
    i128 val;
} Tx;

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t n_txs = 1250000 + extra * 25000;
    const size_t n_accts = 64;

    const i128 D1000 = (i128)1000 * (i128)DEC_SCALE;
    const i128 D_FEE = (i128)2500000000000000ULL;      // 0.0025
    const i128 D_DIV = (i128)1500000000000000ULL;      // 0.0015
    const i128 D_INT = (i128)500000000000000ULL;       // 0.0005
    const i128 D_TAX = (i128)1000000000000000ULL;      // 0.001

    i128 accts[64];
    for (size_t i = 0; i < n_accts; i++) accts[i] = D1000;

    uint64_t state = 0x9876543210fedcb1ULL + extra * 7919ULL;
    for (uint64_t i = 0; i < n_txs; i++) {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        uint64_t kind = (state >> 24) % 8ULL;
        size_t a = (size_t)((state >> 16) % n_accts);
        size_t b = (size_t)((state >> 8) % n_accts);
        uint64_t amt_u = ((state >> 32) % 500ULL) + 1;
        i128 amt = (i128)amt_u * (i128)(DEC_SCALE / 10);

        Tx tx;
        tx.kind = (TxKind)kind;
        tx.a = a; tx.b = b;
        if (kind == 0) tx.val = amt;
        else if (kind == 1) tx.val = amt / 2;
        else if (kind == 2) tx.val = amt / 4;
        else if (kind == 3) tx.val = D_FEE;
        else if (kind == 4) tx.val = D_DIV;
        else if (kind == 5) tx.val = D_INT;
        else if (kind == 6) tx.val = amt / 20;
        else tx.val = D_TAX;

        switch (tx.kind) {
            case TX_DEPOSIT:  accts[tx.a] += tx.val; break;
            case TX_WITHDRAW: if (accts[tx.a] >= tx.val) accts[tx.a] -= tx.val; break;
            case TX_TRANSFER:
                if (tx.a != tx.b && accts[tx.a] >= tx.val) {
                    accts[tx.a] -= tx.val;
                    accts[tx.b] += tx.val;
                }
                break;
            case TX_FEE:      accts[tx.a] -= dec_mul(accts[tx.a], tx.val); break;
            case TX_DIVIDEND: accts[tx.a] += dec_mul(accts[tx.a], tx.val); break;
            case TX_INTEREST: accts[tx.a] += dec_mul(accts[tx.a], tx.val); break;
            case TX_REBATE:   accts[tx.a] += tx.val; break;
            case TX_TAX:
                if (accts[tx.a] > D1000) {
                    accts[tx.a] -= dec_mul(accts[tx.a] - D1000, tx.val);
                }
                break;
        }
    }

    i128 total = 0;
    for (size_t i = 0; i < n_accts; i++) total += accts[i];
    double as_f64 = (double)total / (double)DEC_SCALE;
    printf("ledger_dec=%.6f\n", as_f64);
    return 0;
}
