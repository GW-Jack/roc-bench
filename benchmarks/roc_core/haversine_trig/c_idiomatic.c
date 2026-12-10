#pragma STDC FP_CONTRACT OFF
#include <math.h>
#include <stdint.h>
#include <stdio.h>

static inline uint64_t lcg_next(uint64_t s) {
    return s * 6364136223846793005ULL + 1442695040888963407ULL;
}

static inline double u64_to_unit(uint64_t s) {
    return (double)(s >> 11) / 9007199254740992.0;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    const uint64_t n = 180000ULL + extra * 10000ULL;

    const double deg_to_rad = 0.017453292519943295;
    const double earth_r = 6371.0088;

    uint64_t rng = 0x243f6a8885a308d3ULL + extra * 1315423911ULL;
    double total_km = 0.0, bearing_sum = 0.0, tan_sum = 0.0;

    for (uint64_t i = 0; i < n; i++) {
        rng = lcg_next(rng);
        double lat1 = (u64_to_unit(rng) * 160.0 - 80.0) * deg_to_rad;
        rng = lcg_next(rng);
        double lon1 = (u64_to_unit(rng) * 360.0 - 180.0) * deg_to_rad;
        rng = lcg_next(rng);
        double lat2 = (u64_to_unit(rng) * 160.0 - 80.0) * deg_to_rad;
        rng = lcg_next(rng);
        double lon2 = (u64_to_unit(rng) * 360.0 - 180.0) * deg_to_rad;

        double dlat = lat2 - lat1;
        double dlon = lon2 - lon1;
        double sdlat = sin(dlat * 0.5);
        double sdlon = sin(dlon * 0.5);
        double c1 = cos(lat1);
        double c2 = cos(lat2);

        double a = sdlat * sdlat + c1 * c2 * sdlon * sdlon;
        if (a > 1.0) a = 1.0;
        else if (a < 0.0) a = 0.0;
        total_km += 2.0 * earth_r * asin(sqrt(a));

        double y = sin(dlon) * c2;
        double x = c1 * sin(lat2) - sin(lat1) * c2 * cos(dlon);
        bearing_sum += atan2(y, x);
        tan_sum += tan(dlat * 0.25);
    }

    double avg_km = total_km / (double)n;
    double avg_brg = bearing_sum / (double)n;
    double avg_tan = tan_sum / (double)n;
    double combined = avg_km + avg_brg * 1000.0 + avg_tan * 10000.0;
    printf("haversine_trig:%llu=%.12g\n", (unsigned long long)n, combined);
    return 0;
}
