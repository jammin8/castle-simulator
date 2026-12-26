#pragma once
#include "road.hpp"
#include <fstream>
namespace foot {
using ways::ease; using ways::cloud; using ways::chance;
struct Share { double turf = 1, trod = 0, scree = 0, foot = 0, rock = 0, road = 0; };
struct Edge {
    static constexpr int W = 2049, H = 2305; std::vector<uint8_t> wall, much, rock, rill, deep, road, lawn;
    bool load(const std::string& path) {
        std::ifstream f(path, std::ios::binary); if (!f) return false;
        for (auto q : {&wall, &much, &rock, &rill, &deep, &road, &lawn}) { q->resize(size_t(W) * H); f.read((char*)q->data(), q->size()); }
        if (!f) { wall.clear(); return false; } return true;
    }
    bool ready() const { return !wall.empty(); }
    double get(const std::vector<uint8_t>& q, double x, double z) const {
        double a = (x + 256) * 4, b = (z + 312) * 4; if (a < 0 || b < 0 || a >= W - 1 || b >= H - 1) return 255; int i = int(a), j = int(b); a -= i; b -= j; size_t o = size_t(j) * W + i;
        return (q[o] * (1 - a) + q[o + 1] * a) * (1 - b) + (q[o + W] * (1 - a) + q[o + W + 1] * a) * b;
    }
};
inline double stone(double x, double z, double r, int i, int j, int seed) {
    double top = r * (0.26 + 0.40 * chance(i * 31 + j, seed + 1)), lean = 6.2831853 * chance(i * 17 + j, seed + 2), tilt = 0.40 * chance(i + j * 13, seed + 3); double flat = 0.58 + 0.42 * chance(i * 23 + j * 3, seed + 6), c = std::cos(lean + 1.1), s = std::sin(lean + 1.1), k = 1 / r, bx = 0.16 * r * cloud(x * k * 1.3 + i, z * k * 1.3 + j, seed + 12), bz = 0.16 * r * cloud(x * k * 1.3 + j, z * k * 1.3 - i, seed + 14); x += bx; z += bz;
    double h = top + tilt * (x * std::cos(lean) + z * std::sin(lean)), u = x * c + z * s, v = (z * c - x * s) / flat, way = 6.2831853 * chance(i * 3 + j * 19, seed + 5); int n = 6 + int(4 * chance(i * 7 + j * 5, seed + 4)); double m = 0.22 * r;
    for (int q = 0; q < n; q++) { double a = way + 6.2831853 * (q + 0.9 * (chance(i * 11 + q, seed + j) - 0.5)) / n, steep = q % 3 == 2 ? 0.35 + 0.4 * chance(i + q * 29, seed + 7 + j) : 0.9 + 2.4 * chance(i + q * 29, seed + 7 + j), out = r * (q % 3 == 2 ? 1.25 : 0.70 + 0.30 * chance(i * 5 + q * 3, seed + 9 + j)), e = (out - u * std::cos(a) - v * std::sin(a)) * steep, t = std::max(0.0, m - std::fabs(h - e)); h = std::min(h, e) - t * t / (4 * m); }
    return h + 0.07 * r * cloud(x * k * 2.6, z * k * 2.6, seed + 16);
}
inline double stones(double x, double z, double room, const std::function<double(double, double, double)>& many) {
    static const double cell[4] = {0.13, 0.27, 0.58, 1.05}; double best = 0;
    for (int l = 0; l < 4; l++) {
        double c = cell[l]; if (0.5 * c < 1.4 * room) continue; double fi = std::floor(x / c), fj = std::floor(z / c);
        for (int b = -1; b <= 1; b++) for (int a = -1; a <= 1; a++) {
            int i = int(fi) + a, j = int(fj) + b, seed = 700 + 40 * l; double cx = (i + 0.15 + 0.7 * chance(i * 257 + j, seed)) * c, cz = (j + 0.15 + 0.7 * chance(j * 263 + i, seed + 20)) * c, r = c * (0.20 + 0.34 * std::pow(chance(i * 269 + j * 3, seed + 21), 1.7)); double dx = x - cx, dz = z - cz; if (dx * dx + dz * dz > 1.7 * r * r) continue;
            if (chance(i * 271 + j * 7, seed + 22) > many(cx, cz, r)) continue; best = std::max(best, stone(dx, dz, r, i, j, seed));
        }
    }
    return best;
}
inline double soft(double h, double high, double low) { return h > high ? high + 0.6 * high * std::tanh((h - high) / (0.6 * high)) : h < -low ? -low + 0.6 * low * std::tanh((h + low) / (0.6 * low)) : h; }
inline double calm(double x, double z, int seed) { return 0.26 + 1.12 * ease(-0.12, 0.62, cloud(x / 6.5, z / 6.5, seed) + 0.40 * cloud(x / 1.6, z / 1.6, seed + 4)); }
inline double bank(const Edge& e, double x, double z, double room, double& d) {
    d = e.get(e.wall, x, z) * 0.02; if (d > 3) return 0; double m = e.get(e.much, x, z) / 255, wide = cloud(x / 3.1, z / 3.1, 311), near = cloud(x / 0.9, z / 0.9, 317), tall = m * (0.04 + 0.33 * ease(-0.45, 0.75, wide + 0.45 * near)), w = 0.22 + 2.3 * tall + 0.25 * near * m;
    if (w < 0.05 || d >= w) return 0; tall *= std::min(1.0, w / (1.6 * room)); double t = 1 - d / w; return tall * t * std::sqrt(t);
}
inline double lay(const Edge& e, double x, double z, double room, const Share& s) {
    if (!e.ready()) return 0; double d, h = bank(e, x, z, room, d), line = e.get(e.rill, x, z) * 0.01, k = e.get(e.deep, x, z) / 255 * (1 - s.road) * (1 - 0.8 * s.rock);
    if (k > 0.02 && line < 1.2) { double w = 0.10 + 0.16 * k * (1 + 0.6 * cloud(x / 1.7, z / 1.7, 331)), q = line / w, cut = (0.02 + 0.09 * k) * (0.55 * s.turf + 1.0 * (s.scree + s.trod + s.foot)) / std::max(1e-6, s.turf + s.trod + s.scree + s.foot + s.rock); cut *= std::min(1.0, w / (1.1 * room)); h -= cut * std::exp(-std::pow(q, 2.6)) * (0.75 + 0.5 * cloud(x / 0.6, z / 0.6, 333)); double lip = (line - 1.7 * w) / (0.7 * w); h += 0.22 * cut * std::exp(-lip * lip); }
    auto many = [&](double cx, double cz, double r) {
        double a = e.get(e.wall, cx, cz) * 0.02, b = e.get(e.rock, cx, cz) * 0.02, m = e.get(e.much, cx, cz) / 255, group = cloud(cx / 2.3, cz / 2.3, 341), some = ease(-0.25, 0.6, group), rare = std::pow(ease(0.1, 0.75, cloud(cx / 5.5, cz / 5.5, 347)), 2), small = std::pow(0.05 / std::max(0.02, r), 0.55);
        double p = m * (0.05 + 0.75 * some) * std::exp(-a / 0.55) + 0.35 * m * some * std::exp(-a / 1.5); p = std::max(p, (0.08 + 0.75 * some) * std::exp(-b / 0.9)); double field = rare * (0.10 * s.turf + 0.22 * s.trod + 0.35 * s.foot + 0.30 * s.scree) + 0.30 * k * std::exp(-line / 0.3); p = std::max(p, field);
        return std::min(0.85, p * small * (1 - 0.85 * s.road));
    };
    return h + stones(x, z, room, many);
}
}
