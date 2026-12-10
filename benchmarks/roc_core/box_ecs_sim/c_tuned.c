#include <stdint.h>
#include <stdio.h>

typedef struct {
    uint64_t tick;
    int64_t px, py, vx, vy;
    int64_t hp, mana, score, combo, shield, bonus;
    uint64_t rng;
} World;

static inline void step_in_place(World * restrict w, uint64_t mode) {
    uint64_t s1 = w->rng * 6364136223846793005ULL + 1442695040888963407ULL;
    uint64_t ev = (s1 >> 24) & 15ULL;
    int64_t dvx = (int64_t)((s1 >> 16) % 7ULL) - 3;
    int64_t dvy = (int64_t)((s1 >> 8) % 7ULL) - 3;

    int64_t nvx = w->vx + dvx + (mode == 1) - 0;
    int64_t nvy = w->vy + dvy - (mode == 2);
    if (nvx > 20) nvx = 20; else if (nvx < -20) nvx = -20;
    if (nvy > 20) nvy = 20; else if (nvy < -20) nvy = -20;

    int64_t npx = w->px + nvx;
    int64_t npy = w->py + nvy;
    if (npx > 1000) npx = 2000 - npx; else if (npx < -1000) npx = -2000 - npx;
    if (npy > 1000) npy = 2000 - npy; else if (npy < -1000) npy = -2000 - npy;

    int64_t dmg = ev < 3 ? (int64_t)(ev + 2) * 5 : 0;
    int64_t absorbed = dmg <= w->shield ? dmg : w->shield;
    int64_t rem_dmg = dmg - absorbed;
    int64_t nshield = w->shield - absorbed + (ev == 12 ? 15 : 0);
    if (nshield > 100) nshield = 100;

    int64_t heal = (ev == 14 && w->mana >= 10) ? 12 : 0;
    int64_t nhp = w->hp - rem_dmg + heal;
    if (nhp <= 0) nhp = 100; else if (nhp > 200) nhp = 200;

    int64_t nmana = w->mana + 3 - (ev == 14 && w->mana >= 10 ? 10 : 0) - (ev == 13 && w->mana >= 20 ? 20 : 0);
    if (nmana > 100) nmana = 100; else if (nmana < 0) nmana = 0;

    int64_t ncombo = rem_dmg > 0 ? 0 : (ev >= 6 && ev <= 11 ? w->combo + 1 : w->combo);
    int64_t gain = (ev == 13 && w->mana >= 20) ? (50 + ncombo * 4)
                 : (ev >= 6 && ev <= 11 ? (10 + ncombo * 2) : 1);
    int64_t nbonus = w->bonus + (((npx + npy) % 17 == 0) ? 7 : 0);

    w->tick++;
    w->px = npx; w->py = npy; w->vx = nvx; w->vy = nvy;
    w->hp = nhp; w->mana = nmana; w->score += gain;
    w->combo = ncombo; w->shield = nshield; w->bonus = nbonus; w->rng = s1;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t steps = 1500000ULL + extra * 50000ULL;

    World w = {0, 0, 0, 2, -1, 150, 50, 0, 0, 25, 0, 0x13579bdf2468ace1ULL + extra * 7919ULL};
    for (uint64_t i = 0; i < steps; i++) {
        step_in_place(&w, i % 3);
    }

    uint64_t chk = (uint64_t)w.px;
    chk = chk * 131ULL + (uint64_t)w.py;
    chk = chk * 131ULL + (uint64_t)w.mana;
    chk = chk * 131ULL + (uint64_t)w.shield;
    chk = chk * 131ULL + (uint64_t)w.bonus;

    printf("box_ecs_sim=%llu:%lld:%lld:%llu\n",
           (unsigned long long)w.tick,
           (long long)w.score,
           (long long)w.hp,
           (unsigned long long)chk);
    return 0;
}
