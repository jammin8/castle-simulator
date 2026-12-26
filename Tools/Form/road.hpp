#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <fstream>
#include <functional>
#include <sstream>
#include <string>
#include <vector>
namespace ways {
struct Lay { const char* kind; int version; double x, z, weight; };
struct At { double x, z; };
struct Line { double left, right, main, second, strength; };
struct Road { std::string name; double width; std::vector<At> p; std::vector<double> s; double x0 = -1e9, x1 = 1e9, z0 = -1e9, z1 = 1e9; std::vector<Line> line; double reach = 0; };
struct Yard { std::string name; std::vector<At> ring; };
inline double ease(double a, double b, double v) { double t = std::clamp((v - a) / (b - a), 0.0, 1.0); return t * t * (3 - 2 * t); }
inline double chance(int a, int b) { uint32_t v = uint32_t(a) * 73856093u ^ uint32_t(b) * 19349663u; v = (v ^ (v >> 15)) * 0x2c1b3c6du; v = (v ^ (v >> 12)) * 0x297a2d39u; return ((v ^ (v >> 15)) >> 8) / 16777216.0; }
inline double drift(double s, double size, int seed) { double k = std::floor(s / size), t = ease(0, 1, s / size - k); return (1 - t) * (2 * chance(int(k), seed) - 1) + t * (2 * chance(int(k) + 1, seed) - 1); }
inline double cloud(double x, double z, int seed) {
    double r = 0, a = 1, all = 0;
    for (int o = 0; o < 3; o++) { double i = std::floor(x), j = std::floor(z), u = ease(0, 1, x - i), v = ease(0, 1, z - j); auto c = [&](double p, double q) { return 2 * chance(int(p) * 257 + int(q), seed + o) - 1; }; r += a * ((c(i, j) * (1 - u) + c(i + 1, j) * u) * (1 - v) + (c(i, j + 1) * (1 - u) + c(i + 1, j + 1) * u) * v); all += a; a *= 0.55; double t = 1.9 * (0.8 * x - 0.6 * z) + 3.7; z = 1.9 * (0.6 * x + 0.8 * z) + 1.3; x = t; }
    return r / all;
}
inline Road road(const std::string& name, double width, const std::vector<At>& q) {
    Road r{name, width, {}, {}}; int n = q.size(); auto g = [&](int i) { return i < 0 ? At{2 * q[0].x - q[1].x, 2 * q[0].z - q[1].z} : i >= n ? At{2 * q[n - 1].x - q[n - 2].x, 2 * q[n - 1].z - q[n - 2].z} : q[i]; };
    for (int i = 0; i + 1 < n; i++) {
        At a = g(i - 1), b = g(i), c = g(i + 1), d = g(i + 2); auto root = [](At u, At v) { return std::sqrt(std::max(1e-3, std::hypot(u.x - v.x, u.z - v.z))); }; double t1 = root(a, b), t2 = t1 + root(b, c), t3 = t2 + root(c, d); int m = std::max(1, int(std::hypot(c.x - b.x, c.z - b.z) / 0.5));
        auto way = [&](double A, double B, double C, double D, double t) { double e = A + (B - A) * t / t1, f = B + (C - B) * (t - t1) / (t2 - t1), h = C + (D - C) * (t - t2) / (t3 - t2), u = e + (f - e) * t / t2, v = f + (h - f) * (t - t1) / (t3 - t1); return u + (v - u) * (t - t1) / (t2 - t1); };
        for (int k = 0; k < m; k++) { double t = t1 + (t2 - t1) * k / m; r.p.push_back({way(a.x, b.x, c.x, d.x, t), way(a.z, b.z, c.z, d.z, t)}); }
    }
    r.p.push_back(q[n - 1]); r.s.assign(r.p.size(), 0); for (size_t i = 1; i < r.p.size(); i++) r.s[i] = r.s[i - 1] + std::hypot(r.p[i].x - r.p[i - 1].x, r.p[i].z - r.p[i - 1].z);
    r.x0 = r.z0 = 1e9; r.x1 = r.z1 = -1e9; r.reach = width / 2; for (const auto& a : r.p) { r.x0 = std::min(r.x0, a.x); r.x1 = std::max(r.x1, a.x); r.z0 = std::min(r.z0, a.z); r.z1 = std::max(r.z1, a.z); } return r;
}
inline Line line(const Road& r, double s) {
    size_t i = std::upper_bound(r.s.begin(), r.s.end(), s) - r.s.begin(); if (i == 0) return r.line.front(); if (i >= r.line.size()) return r.line.back(); double t = (s - r.s[i - 1]) / std::max(1e-9, r.s[i] - r.s[i - 1]); const Line &a = r.line[i - 1], &b = r.line[i];
    auto mix = [&](double u, double v) { return u + (v - u) * t; }; return {mix(a.left, b.left), mix(a.right, b.right), mix(a.main, b.main), mix(a.second, b.second), mix(a.strength, b.strength)};
}
inline double half(const Road& r, double s, double d) { if (r.line.empty()) return r.width / 2; Line q = line(r, s); return d < 0 ? q.left : q.right; }
inline double widest(const Road& r) { if (r.reach > 0) return r.reach; double w = r.width / 2; for (const auto& q : r.line) w = std::max({w, q.left, q.right}); return w; }
inline int measured(const std::string& path, std::vector<Road>& roads) {
    std::ifstream f(path); std::string text; int n = 0;
    while (std::getline(f, text)) {
        std::istringstream in(text); std::string name; in >> name; Road q; double x, z, a, b, c, e, g; while (in >> x >> z >> a >> b >> c >> e >> g) { q.p.push_back({x, z}); q.line.push_back({a, b, c, e, g}); } if (q.p.size() < 2) continue;
        q.s.assign(q.p.size(), 0); q.x0 = q.z0 = 1e9; q.x1 = q.z1 = -1e9; for (size_t i = 0; i < q.p.size(); i++) { if (i) q.s[i] = q.s[i - 1] + std::hypot(q.p[i].x - q.p[i - 1].x, q.p[i].z - q.p[i - 1].z); q.x0 = std::min(q.x0, q.p[i].x); q.x1 = std::max(q.x1, q.p[i].x); q.z0 = std::min(q.z0, q.p[i].z); q.z1 = std::max(q.z1, q.p[i].z); }
        for (auto& r : roads) if (r.name == name) { q.name = r.name; q.width = r.width; q.reach = widest(q); r = q; n++; break; }
    }
    return n;
}
inline bool near(const Road& r, double x, double z, double reach, double& s, double& d) {
    if (x < r.x0 - reach || x > r.x1 + reach || z < r.z0 - reach || z > r.z1 + reach) return false; double best = reach * reach; bool hit = false;
    for (size_t i = 0; i + 1 < r.p.size(); i++) {
        if (std::fabs(r.p[i].x - x) + std::fabs(r.p[i].z - z) > 1.42 * reach + 1.5) { double jump = std::hypot(r.p[i].x - x, r.p[i].z - z) - reach - 1; if (jump > 2) { size_t k = size_t(jump / 0.55); if (k > 1 && i + k < r.p.size() && r.s[i + k] - r.s[i] < jump) { i += k - 1; continue; } } }
        double ax = r.p[i].x, az = r.p[i].z, bx = r.p[i + 1].x - ax, bz = r.p[i + 1].z - az, l = bx * bx + bz * bz, t = l > 0 ? std::clamp(((x - ax) * bx + (z - az) * bz) / l, 0.0, 1.0) : 0, ex = x - ax - bx * t, ez = z - az - bz * t, e = ex * ex + ez * ez;
        if (e < best) { best = e; hit = true; s = r.s[i] + std::sqrt(l) * t; d = std::sqrt(e) * (bx * ez - bz * ex < 0 ? -1 : 1); }
    }
    return hit;
}
inline double inside(const Yard& y, double x, double z) {
    bool in = false; double far = 1e9; size_t n = y.ring.size();
    for (size_t i = 0, j = n - 1; i < n; j = i++) { At a = y.ring[i], b = y.ring[j]; if ((a.z > z) != (b.z > z) && x < (b.x - a.x) * (z - a.z) / (b.z - a.z) + a.x) in = !in; double bx = b.x - a.x, bz = b.z - a.z, t = std::clamp(((x - a.x) * bx + (z - a.z) * bz) / (bx * bx + bz * bz), 0.0, 1.0); far = std::min(far, std::hypot(x - a.x - bx * t, z - a.z - bz * t)); }
    return in ? far : -far;
}
inline At place(const Road& r, double s) { size_t i = std::upper_bound(r.s.begin(), r.s.end(), s) - r.s.begin(); if (i == 0) return r.p.front(); if (i >= r.p.size()) return r.p.back(); double t = (s - r.s[i - 1]) / std::max(1e-9, r.s[i] - r.s[i - 1]); return {r.p[i - 1].x + (r.p[i].x - r.p[i - 1].x) * t, r.p[i - 1].z + (r.p[i].z - r.p[i - 1].z) * t}; }
struct Ground {
    int w = 0, h = 0; double step = 2, x0 = 0, z0 = 0; std::vector<float> damp, bare;
    Ground() {}
    Ground(const float* height, const uint8_t* kind, int W, int H, double cell, double left, double top) {
        const int k = std::max(1, int(std::lround(step / cell))); step = k * cell; w = W / k; h = H / k; x0 = left; z0 = top; std::vector<float> a(size_t(w) * h), near(size_t(w) * h); bare.assign(size_t(w) * h, 0);
        for (int j = 0; j < h; j++) for (int i = 0; i < w; i++) { double t = 0, stone = 0, water = 0; for (int v = 0; v < k; v++) for (int u = 0; u < k; u++) { size_t o = size_t(j * k + v) * W + i * k + u; t += height[o]; int q = kind[o]; stone += q <= 2; water += q == 11 || q == 12 || q == 14 || q == 15; } size_t o = size_t(j) * w + i; a[o] = float(t / (k * k)); bare[o] = float(stone / (k * k)); near[o] = float(water / (k * k)); }
        auto soft = [&](std::vector<float> q, double metres) { int R = std::max(1, int(metres / step)); for (int pass = 0; pass < 3; pass++) for (int way = 0; way < 2; way++) { std::vector<float> o(q.size()); for (int j = 0; j < h; j++) for (int i = 0; i < w; i++) { double t = 0; for (int e = -R; e <= R; e++) { int u = way ? i : std::clamp(i + e, 0, w - 1), v = way ? std::clamp(j + e, 0, h - 1) : j; t += q[size_t(v) * w + u]; } o[size_t(j) * w + i] = float(t / (2 * R + 1)); } q.swap(o); } return q; };
        auto fine = soft(a, 2), wide = soft(a, 8), wetland = soft(near, 6); bare = soft(bare, 2); damp.resize(a.size());
        for (int j = 0; j < h; j++) for (int i = 0; i < w; i++) { size_t o = size_t(j) * w + i; auto at = [&](int u, int v) { return fine[size_t(std::clamp(v, 0, h - 1)) * w + std::clamp(u, 0, w - 1)]; }; double gx = (at(i + 1, j) - at(i - 1, j)) / (2 * step), gz = (at(i, j + 1) - at(i, j - 1)) / (2 * step), slope = std::hypot(gx, gz), hollow = wide[o] - fine[o]; damp[o] = float(std::clamp(0.50 + 0.9 * std::clamp(hollow, -0.4, 0.5) - 2.6 * std::max(0.0, slope - 0.05) + 1.6 * wetland[o] - 0.9 * bare[o], 0.0, 1.0)); }
    }
    double get(const std::vector<float>& q, double x, double z) const { if (q.empty()) return 0; double a = (x - x0) / step - 0.5, b = (z - z0) / step - 0.5; int i = std::floor(a), j = std::floor(b); double u = a - i, v = b - j; auto c = [&](int m, int n) { return double(q[size_t(std::clamp(n, 0, h - 1)) * w + std::clamp(m, 0, w - 1)]); }; return (c(i, j) * (1 - u) + c(i + 1, j) * u) * (1 - v) + (c(i, j + 1) * (1 - u) + c(i + 1, j + 1) * u) * v; }
};
inline void ruts(std::vector<Lay>& out, int seed, double s, double d, double weight, const Road& road, const Ground& ground) {
    const double piece = 9, blend = 2.4; double k = std::floor(s / piece), t = (s - k * piece) / blend; double old = t < 1 ? 1 - ease(0, 1, t) : 0;
    for (int e = 0; e < 2; e++) {
        double w = e ? old : 1 - old; if (w <= 0.001) continue; int q = int(k) - e; At c = place(road, (q + 0.5) * piece); double wet = ground.damp.empty() ? (road.name == "mill" ? 0.75 : road.name == "crown" ? 0.25 : 0.5) : ground.get(ground.damp, c.x, c.z); wet += 0.16 * (chance(q, seed) - 0.5);
        int pick = wet < 0.36 ? 1 : wet < 0.66 ? 2 : 3; double turn = chance(q, seed + 2) < 0.5 ? 1 : -1; out.push_back({"cart", pick, turn * s + 12.8 * chance(q, seed + 3), 6.4 + turn * d, w * weight});
    }
}
inline void trail(std::vector<Lay>& out, int seed, double s, double d, double weight) {
    const double piece = 9, blend = 2.4; double k = std::floor(s / piece), t = (s - k * piece) / blend, old = t < 1 ? 1 - ease(0, 1, t) : 0;
    for (int e = 0; e < 2; e++) { double w = e ? old : 1 - old; if (w <= 0.001) continue; int q = int(k) - e, v = 1 + int(3 * chance(q, seed + 11)) % 3; double turn = chance(q, seed + 13) < 0.5 ? -1 : 1; out.push_back({"trail", v, turn * s + 12.8 * chance(q, seed + 17), 6.4 + d, weight * w}); }
}
inline double mixed(double e, double x, double z, int seed) { double a = std::fabs(e - 0.15); if (a > 2.4) return e < 0 ? 1 : 0; double w = 1 - ease(0.7, 2.3, a); return 1 - ease(-0.09, 0.09, e + w * (1.25 * cloud(x / 0.75, z / 0.75, seed) + 0.55 * cloud(x / 0.21, z / 0.21, seed + 5))); }
struct Plan {
    std::vector<Road> paths; std::vector<Road> roads; std::vector<Yard> yards; std::vector<At> bridges, gates; Ground ground;
    double lawn(double x, double z) const {
        double s = 0, d = 0, close = 0; for (const auto& r : roads) if (near(r, x, z, 16, s, d)) close = std::max(close, 1 - ease(half(r, s, d) + 1, 16, std::fabs(d))); for (At g : gates) close = std::max(close, 1 - ease(8, 40, std::hypot(x - g.x, z - g.z))); for (const auto& y : yards) close = std::max(close, ease(-22, -2, inside(y, x, z)));
        double q = cloud(x / 15, z / 15, 31) + 0.22 * cloud(x / 3.1, z / 3.1, 37); return ease(0.02, 0.20, q + 0.42 * close - 0.10);
    }
    std::vector<Lay> at(double x, double z) const {
        std::vector<Lay> out; double left = 1; auto put = [&](const char* kind, double w) { if (w > 0.001 && left > 0.001) { out.push_back({kind, 0, x, z, left * w}); left *= 1 - w; } }; double stone = 0, s = 0, d = 0;
        for (const auto& y : yards) if (y.name == "unloading" || y.name == "keep") stone = std::max(stone, ease(-0.4, 0.5, inside(y, x, z) + 0.5 * cloud(x / 1.4, z / 1.4, 5)));
        for (At b : bridges) stone = std::max(stone, 1 - ease(4.5, 6.0, std::hypot(x - b.x, z - b.z)));
        for (At g : gates) stone = std::max(stone, 1 - ease(3.4, 5.2, std::hypot(x - g.x, z - g.z) + 1.6 * cloud(x / 2.2, z / 2.2, 9)));
        for (const auto& r : roads) if (r.name == "crown" && z < 7 && near(r, x, z, 5, s, d)) stone = std::max(stone, (1 - ease(6.0, 7.0, z)) * (1 - ease(0.42 * r.width, 0.55 * r.width, std::fabs(d) + 0.3 * drift(s, 1.1, 3))));
        put("cobble", stone); int id = 0;
        for (const auto& r : roads) {
            id++; bool cart = r.width >= 4.4; if (!near(r, x, z, widest(r) + 2.5, s, d)) continue; double half = ways::half(r, s, d); double ragged = (r.line.empty() ? 1 : 0.4) * (0.35 * drift(s, 1.9, 40 + id) + 0.18 * drift(s, 0.6, 60 + id));
            if (cart) {
                double off = r.line.empty() ? d - 0.45 * drift(s, 17, 80 + id) * std::max(0.0, half - 2) : d - line(r, s).main, w = left * (1 - ease(1.35, 2.3, std::fabs(off))); w *= 1 - 0.8 * ground.get(ground.bare, x, z); if (w > 0.001) { ruts(out, 100 * id, s, off, w, r, ground); left -= w; }
                if (r.name == "crown") put("gravel", mixed(std::fabs(d) + ragged - half, x, z, 60 + id)); else put("trod", mixed(std::fabs(d) + ragged - half - 0.1, x, z, 60 + id));
            } else if (r.name == "scree" || r.name == "screepass") put("chips", 0.6 * mixed(std::fabs(d) + ragged - half + 0.05, x, z, 60 + id)); else { double w = left * (1 - ease(1.0, 1.7, std::fabs(d))); if (w > 0.001) { trail(out, 100 * id, s, d, w); left -= w; } put("trod", 0.9 * mixed(std::fabs(d) + ragged - half + 0.05, x, z, 60 + id)); }
        }
        for (const auto& r : paths) { id++; if (!near(r, x, z, 1.75, s, d)) continue; double end = ease(0, 1.2, std::min(s, r.s.back() - s)), w = left * end * (1 - ease(0.95, 1.7, std::fabs(d))); if (w > 0.001) { trail(out, 100 * id, s, d, w); left -= w; } }
        double ward = -9, hard = -9, rag = 0.9 * cloud(x / 2.6, z / 2.6, 7);
        for (const auto& y : yards) { double in = inside(y, x, z); if (y.name == "west" || y.name == "middle" || y.name == "east") ward = in > 0 && ward > 0 ? in + ward : std::max(ward, in); else if (y.name == "front" || y.name == "north") hard = std::max(hard, in); }
        put("gravel", mixed(-hard - rag + 0.3, x, z, 201)); if (ward > -1.5) { double w = mixed(-ward - rag + 0.3, x, z, 203); put("mire", w * 0.85 * ease(0.05, 0.40, cloud(x / 11, z / 11, 21))); put("trod", w); }
        return out;
    }
};
}
