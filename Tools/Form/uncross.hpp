#pragma once
#include "mesh.hpp"
#include <algorithm>

struct Uncross {
    static double side(V3 a, V3 b, V3 c, V3 d) { return dot(cross(b - a, c - a), d - a); }
    static bool pierces(V3 a, V3 b, V3 p, V3 q, V3 r) {
        V3 n = cross(q - p, r - p); double l = len(n); if (l < 1e-12) return false;
        double u = dot(a - p, n) / l, v = dot(b - p, n) / l; const double e = 1e-6;
        if (!((u > e && v < -e) || (u < -e && v > e))) return false;
        double x = side(a, b, p, q), y = side(a, b, q, r), z = side(a, b, r, p);
        return (x > 0 && y > 0 && z > 0) || (x < 0 && y < 0 && z < 0);
    }
    static size_t find(const Mesh& m, const std::vector<uint8_t>& loose, std::vector<uint8_t>& hit, double cell = 0.6) {
        struct Seat { uint64_t key; int f; };
        std::vector<Seat> seats; size_t count = m.faces(), pairs = 0;
        auto at = [&](double v) { return (int)std::floor(v / cell); };
        auto key = [](int x, int y, int z) { return (uint64_t(uint32_t(x + 1048576)) << 42) | (uint64_t(uint32_t(y + 1048576)) << 21) | uint64_t(uint32_t(z + 1048576)); };
        auto low = [&](int f) { V3 a = m.p[m.org[3 * f]], b = m.p[m.org[3 * f + 1]], c = m.p[m.org[3 * f + 2]]; return V3{std::min({a.x, b.x, c.x}), std::min({a.y, b.y, c.y}), std::min({a.z, b.z, c.z})}; };
        auto high = [&](int f) { V3 a = m.p[m.org[3 * f]], b = m.p[m.org[3 * f + 1]], c = m.p[m.org[3 * f + 2]]; return V3{std::max({a.x, b.x, c.x}), std::max({a.y, b.y, c.y}), std::max({a.z, b.z, c.z})}; };
        std::vector<uint8_t> near(m.p.size(), 0); std::vector<uint64_t> live;
        auto each = [&](int f, auto&& act) { V3 a = low(f), b = high(f); for (int x = at(a.x); x <= at(b.x); x++) for (int y = at(a.y); y <= at(b.y); y++) for (int z = at(a.z); z <= at(b.z); z++) act(key(x, y, z)); };
        auto moves = [&](int f) { return loose[m.org[3 * f]] || loose[m.org[3 * f + 1]] || loose[m.org[3 * f + 2]]; };
        for (size_t f = 0; f < count; f++) if (moves(f)) each(f, [&](uint64_t k) { live.push_back(k); });
        std::sort(live.begin(), live.end()); live.erase(std::unique(live.begin(), live.end()), live.end());
        for (size_t f = 0; f < count; f++) each(f, [&](uint64_t k) { if (std::binary_search(live.begin(), live.end(), k)) seats.push_back({k, (int)f}); });
        std::sort(seats.begin(), seats.end(), [](const Seat& a, const Seat& b) { return a.key < b.key || (a.key == b.key && a.f < b.f); });
        for (size_t s = 0; s < seats.size();) {
            size_t e = s; while (e < seats.size() && seats[e].key == seats[s].key) e++;
            for (size_t i = s; i < e; i++) {
                int f = seats[i].f; V3 a = low(f), b = high(f); bool free = moves(f);
                for (size_t j = i + 1; j < e; j++) {
                    int g = seats[j].f; if (!free && !moves(g)) continue; V3 c = low(g), d = high(g);
                    if (a.x > d.x || c.x > b.x || a.y > d.y || c.y > b.y || a.z > d.z || c.z > b.z) continue;
                    if (key(at(std::max(a.x, c.x)), at(std::max(a.y, c.y)), at(std::max(a.z, c.z))) != seats[s].key) continue;
                    const int *u = &m.org[3 * f], *v = &m.org[3 * g]; int same = 0; for (int x = 0; x < 3; x++) for (int y = 0; y < 3; y++) same += u[x] == v[y]; if (same > 1) continue;
                    auto through = [&](const int* u, const int* v) { for (int x = 0; x < 3; x++) { int p = u[x], q = u[(x + 1) % 3]; if (p == v[0] || p == v[1] || p == v[2] || q == v[0] || q == v[1] || q == v[2]) continue; if (pierces(m.p[p], m.p[q], m.p[v[0]], m.p[v[1]], m.p[v[2]])) return true; } return false; };
                    if (through(u, v) || through(v, u)) { pairs++; for (int x = 0; x < 3; x++) hit[u[x]] = hit[v[x]] = 1; }
                }
            }
            s = e;
        }
        return pairs;
    }
    static void run(Mesh& m, const std::vector<V3>& was, int rounds = 5) {
        std::vector<uint8_t> loose(m.p.size(), 0), hit(m.p.size(), 0); std::vector<V3> far = m.p; std::vector<float> share(m.p.size(), 1);
        for (size_t v = 0; v < m.p.size(); v++) loose[v] = m.p[v].x != was[v].x || m.p[v].y != was[v].y || m.p[v].z != was[v].z;
        for (int k = 0; k < rounds; k++) {
            std::fill(hit.begin(), hit.end(), 0); size_t n = find(m, loose, hit), back = 0;
            for (size_t v = 0; v < m.p.size(); v++) if (hit[v] && loose[v]) { share[v] = k + 2 >= rounds || share[v] < 0.2 ? 0 : share[v] * 0.4f; m.p[v] = was[v] + (far[v] - was[v]) * share[v]; if (share[v] == 0) loose[v] = 0; back++; }
            printf("uncross %d: %zu pairs cross, %zu points drawn back\n", k + 1, n, back); if (!back) break;
        }
    }
};
