#pragma once
#include "guard.hpp"

struct WallSkin {
    static uint32_t mixed(uint32_t v) { v = (v ^ (v >> 15)) * 0x2c1b3c6du; v = (v ^ (v >> 12)) * 0x297a2d39u; return v ^ (v >> 15); }
    static double chance(int a, int b, int c, int s) { return (mixed(uint32_t(a) * 73856093u ^ uint32_t(b) * 19349663u ^ uint32_t(c) * 83492791u ^ uint32_t(s) * 2654435761u) >> 8) / 16777216.0; }
    static double noise(V3 p, double wave, int s) {
        p = p * (1 / wave); double fx = std::floor(p.x), fy = std::floor(p.y), fz = std::floor(p.z); int i = fx, j = fy, k = fz; double u = p.x - fx, v = p.y - fy, w = p.z - fz;
        u = u * u * (3 - 2 * u); v = v * v * (3 - 2 * v); w = w * w * (3 - 2 * w); auto r = [&](int a, int b, int c) { return chance(i + a, j + b, k + c, s); };
        return mix(mix(mix(r(0, 0, 0), r(1, 0, 0), u), mix(r(0, 1, 0), r(1, 1, 0), u), v), mix(mix(r(0, 0, 1), r(1, 0, 1), u), mix(r(0, 1, 1), r(1, 1, 1), u), v), w) * 2 - 1;
    }
    struct Way { double swell, stone, high, wide, pits; };
    static Way way(int kind) {
        switch (kind) {
            case 18: return {1, 1, 0.34, 0.52, 1};
            case 19: return {0.8, 1.25, 0.44, 0.72, 0.5};
            case 20: return {0.6, 0.9, 0.5, 0.8, 0.6};
            case 21: return {0.45, 0.45, 0.5, 0.55, 0};
            case 22: return {0.2, 0.3, 0.6, 0.9, 0};
            case 23: return {0.7, 0.35, 0.5, 0.6, 0};
            case 25: return {0.35, 0.6, 0.38, 0.6, 0.3};
            case 28: return {1.2, 1.9, 0.3, 0.42, 0};
            case 30: return {1.4, 1.2, 0.5, 0.6, 0};
            default: return {0, 0, 1, 1, 0};
        }
    }
    static double at(V3 p, const Way& w) {
        double c = 0.8, s = 0.6; V3 q{c * p.x + s * p.z, p.y + 0.09 * noise(p, 2.7, 5), c * p.z - s * p.x};
        int row = std::floor(q.y / w.high); double slip = chance(row, 3, 7, 11); int i = std::floor(q.x / w.wide + slip), k = std::floor(q.z / w.wide + 0.37 * slip);
        double h = w.swell * (0.032 * noise(p, 4.3, 1) + 0.020 * noise(p, 1.6, 2)) + w.stone * (0.015 * (2 * chance(i, row, k, 3) - 1) + 0.006 * (2 * slip - 1) + 0.005 * noise(p, 0.4, 4));
        double pit = chance(i, row, k, 9); if (pit < 0.012 * w.pits) h -= 0.022 + pit; return h;
    }
    static size_t press(Mesh& m, double much, const std::function<bool(int)>& keep) {
        const int built = 18; vector<V3> to = m.p, was = m.p; size_t moved = 0;
        parallel(m.p.size(), [&](size_t s, size_t e) {
            for (size_t v = s; v < e; v++) {
                if (m.vhe[v] < 0) continue;
                V3 n{}; Way w{1e9, 1e9, 0, 0, 1e9}; bool stone = false, still = false, line = false;
                m.around(v, [&](int h) {
                    int f = h / 3, k = m.kind[f]; if (keep(f)) still = true; if (m.feat[h]) line = true; if (k < built || k == 255) return; Way q = way(k); if (q.stone <= 0) return;
                    V3 a = m.p[m.dst(h)] - m.p[v], b = m.p[m.org[Mesh::pv(h)]] - m.p[v]; double l = len(a) * len(b); if (l < 1e-12) return; n = n + unit(cross(a, b)) * std::acos(clampd(dot(a, b) / l, -1, 1)); stone = true;
                    if (q.stone < w.stone) w = q;
                });
                if (!stone || still) continue; double l = len(n); if (l < 1e-6) continue;
                double h = much * at(m.p[v], w); if (line) h = 0.8 * min(h, 0.012); to[v] = m.p[v] + n * (h / l);
            }
        });
        for (size_t v = 0; v < m.p.size(); v++) {
            if (m.vhe[v] < 0 || (to[v].x == m.p[v].x && to[v].y == m.p[v].y && to[v].z == m.p[v].z)) continue;
            V3 q = to[v]; for (int k = 0; k < 4; k++) { if (m.staysFlat(v, -1, q, 0.55)) { m.p[v] = q; moved++; break; } q = (q + m.p[v]) * 0.5; }
        }
        printf("wall points drawn back from another surface %zu\n", Guard::settle(m, was, built));
        return moved;
    }
};
