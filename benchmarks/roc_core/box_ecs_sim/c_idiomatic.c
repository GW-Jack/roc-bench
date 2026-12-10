#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
    uint64_t tick;
    int64_t px, py, vx, vy;
    int64_t hp, mana, score, combo, shield, bonus;
    uint64_t rng;
} World;

static World step_world(World w, uint64_t mode) {
    uint64_t s1 = w.rng * 6364136223846793005ULL + 1442695040888963407ULL;
    uint64_t ev = (s1 >> 24) % 16ULL;
    int64_t dvx = (int64_t)((s1 >> 16) % 7ULL) - 3;
    int64_t dvy = (int64_t)((s1 >> 8) % 7ULL) - 3;

    int64_t nvx0 = w.vx + dvx + (mode == 1 ? 1 : 0);
    int64_t nvy0 = w.vy + dvy - (mode == 2 ? 1 : 0);
    int64_t nvx = nvx0 > 20 ? 20 : (nvx0 < -20 ? -20 : nvx0);
    int64_t nvy = nvy0 > 20 ? 20 : (nvy0 < -20 ? -20 : nvy0);

    int64_t npx0 = w.px + nvx;
    int64_t npy0 = w.py + nvy;
    int64_t npx = npx0 > 1000 ? 1000 - (npx0 - 1000) : (npx0 < -1000 ? -1000 - (npx0 + 1000) : npx0);
    int64_t npy = npy0 > 1000 ? 1000 - (npy0 - 1000) : (npy0 < -1000 ? -1000 - (npy0 + 1000) : npy0);

    int64_t dmg = ev < 3 ? (int64_t)(ev + 2) * 5 : 0;
    int64_t absorbed = dmg <= w.shield ? dmg : w.shield;
    int64_t rem_dmg = dmg - absorbed;
    int64_t nshield0 = w.shield - absorbed + (ev == 12 ? 15 : 0);
    int64_t nshield = nshield0 > 100 ? 100 : nshield0;

    int64_t nhp0 = w.hp - rem_dmg + (ev == 14 && w.mana >= 10 ? 12 : 0);
    int64_t nhp = nhp0 <= 0 ? 100 : (nhp0 > 200 ? 200 : nhp0);

    int64_t nmana0 = w.mana + 3 - (ev == 14 && w.mana >= 10 ? 10 : 0) - (ev == 13 && w.mana >= 20 ? 20 : 0);
    int64_t nmana = nmana0 > 100 ? 100 : (nmana0 < 0 ? 0 : nmana0);

    int64_t ncombo = rem_dmg > 0 ? 0 : (ev >= 6 && ev <= 11 ? w.combo + 1 : w.combo);
    int64_t gain = (ev == 13 && w.mana >= 20) ? (50 + ncombo * 4)
                 : (ev >= 6 && ev <= 11 ? (10 + ncombo * 2) : 1);
    int64_t nbonus = w.bonus + (((npx + npy) % 17 == 0) ? 7 : 0);

    return (World){
        w.tick + 1, npx, npy, nvx, nvy, nhp, nmana, w.score + gain, ncombo, nshield, nbonus, s1
    };
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t steps = 1500000ULL + extra * 50000ULL;

    World *bw = (World *)malloc(sizeof(World));
    if (!bw) return 1;
    *bw = (World){0, 0, 0, 2, -1, 150, 50, 0, 0, 25, 0, 0x13579bdf2468ace1ULL + extra * 7919ULL};

    for (uint64_t i = 0; i < steps; i++) {
        *bw = step_world(*bw, i % 3);
    }

    uint64_t chk = (uint64_t)bw->px;
    chk = chk * 131ULL + (uint64_t)bw->py;
    chk = chk * 131ULL + (uint64_t)bw->mana;
    chk = chk * 131ULL + (uint64_t)bw->shield;
    chk = chk * 131ULL + (uint64_t)bw->bonus;

    printf("box_ecs_sim=%llu:%lld:%lld:%llu\n",
           (unsigned long long)bw->tick,
           (long long)bw->score,
           (long long)bw->hp,
           (unsigned long long)chk);
    free(bw);
    return 0;
}
