#pragma once
#include "mesh.hpp"

struct RockPoint { V3 at, out; double slope, hard, room, wall; };

inline uint32_t rockHash(int a, int b, int c, int s) {
    uint32_t v = uint32_t(a) * 73856093u ^ uint32_t(b) * 19349663u ^ uint32_t(c) * 83492791u ^ uint32_t(s) * 2654435761u;
    v = (v ^ (v >> 15)) * 0x2c1b3c6du; v = (v ^ (v >> 12)) * 0x297a2d39u; return v ^ (v >> 15);
}
inline double rockRandom(int a, int b, int c, int s) { return (rockHash(a, b, c, s) >> 8) / 16777216.0; }
inline double rockNoise(V3 p, int s) {
    int i = std::floor(p.x), j = std::floor(p.y), k = std::floor(p.z); double u = p.x - i, v = p.y - j, w = p.z - k;
    u = u * u * (3 - 2 * u); v = v * v * (3 - 2 * v); w = w * w * (3 - 2 * w);
    auto r = [&](int a, int b, int c) { return rockRandom(i + a, j + b, k + c, s); };
    return mix(mix(mix(r(0, 0, 0), r(1, 0, 0), u), mix(r(0, 1, 0), r(1, 1, 0), u), v), mix(mix(r(0, 0, 1), r(1, 0, 1), u), mix(r(0, 1, 1), r(1, 1, 1), u), v), w) * 2 - 1;
}
struct RockFrame { V3 bed = unit({0.150, 0.980, -0.130}), one = unit({0.848, 0, 0.530}), two = unit({-0.530, 0, 0.848}); };

inline double rockBlocks(V3 q, double along, double across, double thick, double bevel, int seed) {
    static const RockFrame f;
    double c = dot(q, f.bed) / thick; c += 0.42 * rockNoise({c * 0.6, 3.1, seed * 0.7}, seed + 5);
    auto edge = [&](double v, double size, int& cell, double& blend, int& next) {
        cell = std::floor(v); double t = v - cell, w = min(0.45, bevel / size);
        if (t < w) { next = cell - 1; blend = 0.5 - 0.5 * smooth(0, w, t); } else if (t > 1 - w) { next = cell + 1; blend = 0.5 * smooth(1 - w, 1, t); } else { next = cell; blend = 0; }
    };
    int k, k2; double bk; edge(c, thick, k, bk, k2);
    auto layer = [&](int bed) {
        double u = dot(q, f.one) / along, a = u + 9.7 * rockRandom(bed, 1, 7, seed) + 0.5 * rockNoise({u * 0.7, bed * 1.7, 0.3}, seed + 11);
        int i, i2; double bi; edge(a, along, i, bi, i2);
        auto row = [&](int col) {
            double t = dot(q, f.two) / across, b = t + 9.7 * rockRandom(bed, col, 3, seed) + 0.5 * rockNoise({t * 0.7, bed * 1.3, col * 0.9}, seed + 17);
            int j, j2; double bj; edge(b, across, j, bj, j2);
            auto value = [&](int n) { double r = rockRandom(col, n, bed, seed + 23); return r < 0.18 ? -1.0 + r : (r - 0.5) * 0.9; };
            return bj > 0 ? mix(value(j), value(j2), bj) : value(j);
        };
        return bi > 0 ? mix(row(i), row(i2), bi) : row(i);
    };
    return bk > 0 ? mix(layer(k), layer(k2), bk) : layer(k);
}
inline V3 rockShift(const RockPoint& r, double growth) {
    double steep = smooth(0.45, 1.25, r.slope), power = r.hard * (0.16 + 0.84 * steep) * growth;
    if (power < 0.01) return {0, 0, 0};
    V3 q = r.at + V3{rockNoise(r.at * 0.055, 1), rockNoise(r.at * 0.055, 2), rockNoise(r.at * 0.055, 3)} * 2.6 + V3{rockNoise(r.at * 0.21, 4), rockNoise(r.at * 0.21, 5), rockNoise(r.at * 0.21, 6)} * 0.45;
    double broken = 0.55 + 0.6 * rockNoise(r.at * 0.045, 9), d = 0, far = smooth(60, 200, r.wall), high = smooth(120, 420, r.wall);
    auto add = [&](double a, double b, double c, double amount, double bevel, int seed) { double keep = smooth(1.1, 2.4, min(a, c) / r.room); if (keep > 0 && amount > 0) d += keep * amount * rockBlocks(q, a, b, c, bevel, seed); };
    add(70, 90, 44, 11 * high, 6, 71); add(27, 34, 17, 4.2 * far, 2.2, 72); add(10.5, 13.5, 6.8, 1.9, 0.9, 73); add(4.1, 5.6, 2.7, 0.85, 0.34, 74);
    add(1.55, 2.1, 1.05, 0.36 * clampd(broken + 0.4, 0.2, 1.2), 0.14, 75); add(0.62, 0.85, 0.44, 0.13 * clampd(broken + 0.2, 0, 1.2), 0.07, 76);
    return r.out * (d * power);
}
