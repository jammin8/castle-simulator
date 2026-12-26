#pragma once
#include "crag.hpp"
namespace rock {
struct Work {
    std::function<double(V3)> field; std::function<double(double, double)> top, bare, soil, side, keep; std::function<bool(double, double)> inside;
    uint64_t seed = 1; struct Cut { string kind; vector<V3> p; }; vector<Cut> cuts; vector<string> notes; int why[5] = {};
    double hit(V3 p, V3 d, double far) const { double t = 0; while (t < far) { double v = field(p + d * t); if (v < 0.004) return t; t += max(0.012, v * 0.6); } return -1; }
    V3 slope(V3 p, double e = 0.12) const { return unit({field(p + V3{e, 0, 0}) - field(p - V3{e, 0, 0}), field(p + V3{0, e, 0}) - field(p - V3{0, e, 0}), field(p + V3{0, 0, e}) - field(p - V3{0, 0, e})}); }
    void box(const string& kind, V3 c, V3 u, V3 v, V3 n, double a0, double a1, double b0, double b1, double c0, double c1, double lean, Rng& r) {
        vector<V3> q; for (int i = 0; i < 8; i++) { double a = i & 1 ? a1 : a0, b = i & 2 ? b1 : b0, w = i & 4 ? c1 : c0; a += (i & 1 ? 1 : -1) * (i & 2 ? lean : 0) * (b1 - b0) + r.range(-0.02, 0.02) * min(1.0, a1 - a0); q.push_back(c + u * a + v * b + n * w); } cuts.push_back({kind, q});
    }
    int strokes(V3 p, V3 n, double wide, double tall, double lean, Rng& r, bool known = false) {
        V3 u = unit(cross(V3{0, 1, 0}, n)), v = unit(cross(n, u)); if (v.y < 0) v = v * -1; int made = 0; double a = lean, gap = r.range(0.10, 0.14); V3 e = u * std::cos(a) + v * std::sin(a), f = u * std::sin(a) - v * std::cos(a); int rows = (int)(tall / 0.42) + 1, line = (int)(wide / gap);
        for (int i = 0; i < line; i++) for (int j = 0; j < rows; j++) {
            if (r.u() < 0.22) continue; double l = r.range(0.24, 0.46); V3 c = p + f * ((i - 0.5 * line) * gap + r.range(-0.02, 0.02)) + e * ((j - 0.5 * (rows - 1)) * 0.46 + r.range(-0.07, 0.07)); V3 s = c + e * (0.4 * l) + n * 0.25, t = c - e * (0.4 * l) + n * 0.25; double h0 = known ? 0.25 : hit(s, n * -1, 0.5), h1 = known ? 0.25 : hit(t, n * -1, 0.5); if (h0 < 0 || h1 < 0 || std::fabs(h0 - h1) > 0.07) continue;
            V3 A = s - n * h0, B = t - n * h1, g = unit(A - B), m = (A + B) * 0.5; if (known ? field(A - n * 0.05) > -0.02 || field(B - n * 0.05) > -0.02 : field(m - n * 0.035) > 0.01 || field(m + n * 0.035) < -0.01) continue; double w = r.range(0.017, 0.026), d = r.range(0.018, 0.032); vector<V3> q; for (int k = -1; k <= 1; k += 2) { V3 c2 = m + g * (0.5 * l * k); q.push_back(c2 + f * w + n * 0.03); q.push_back(c2 - f * w + n * 0.03); q.push_back(m + g * (0.38 * l * k) - n * d); } cuts.push_back({"stroke", q}); made++;
        } return made;
    }
    void seats(const vector<std::pair<double, double>>& ring) {
        size_t n = ring.size(); for (size_t i = 0; i < n; i++) {
            auto [ax, az] = ring[i]; auto [bx, bz] = ring[(i + 1) % n]; double l = std::hypot(bx - ax, bz - az); if (l < 1) continue; V3 u{(bx - ax) / l, 0, (bz - az) / l}, o{-u.z, 0, u.x}; if (inside(ax + u.x * l / 2 + o.x * 0.5, az + u.z * l / 2 + o.z * 0.5)) o = o * -1; Rng r(stir(seed, 8000 + i)); double s = r.range(0.2, 2.5), half = 0; if (side) while (half < 3 && side(ax + u.x * l / 2 + o.x * half, az + u.z * l / 2 + o.z * half) < 0) half += 0.05;
            while (s < l - 0.8) {
                double L = clampd(r.logn(2.3, 0.5), 0.8, min(5.5, l - s)); auto at = [&](double t, double w) { return V3{ax + u.x * t + o.x * (w + half), 0, az + u.z * t + o.z * (w + half)}; }; double mid = s + L / 2; s += L + clampd(r.logn(1.7, 0.7), 0.3, 7); V3 c = at(mid, 0); if (keep(c.x + o.x, c.z + o.z) < 1.0) { why[0]++; continue; }
                vector<double> near; double earth = 0; for (double t = mid - L / 2; t <= mid + L / 2; t += 0.25) { V3 q = at(t, 0.35); near.push_back(top(q.x, q.z)); earth += soil(q.x, q.z); } earth /= near.size(); if (earth > 0.35) { why[1]++; continue; } std::sort(near.begin(), near.end()); double high = near[(size_t)(0.8 * (near.size() - 1))], y = high - clampd(r.logn(0.34, 0.45), 0.16, 0.75); if (y < bare(c.x, c.z) - 1.9) { why[2]++; continue; }
                double w = -1; for (double q = 0.4; q < 2.5 && w < 0; q += 0.1) { bool clear = true; for (double t = mid - L / 2; t <= mid + L / 2 && clear; t += 0.25) for (double k = 0; k <= 0.35; k += 0.15) { V3 g = at(t, q + k); if (top(g.x, g.z) > y + 0.12) clear = false; } if (clear) w = q; } if (w < 0) { why[3]++; continue; } double much = 0; int m = 0; for (double t = mid - L / 2; t <= mid + L / 2; t += 0.25) for (double q = 0.1; q < w; q += 0.15) { V3 g = at(t, q); much += max(0.0, top(g.x, g.z) - y); m++; } if (much / m < 0.05) { why[4]++; continue; }
                V3 v = unit(V3{0, 1, 0} + u * r.range(-0.02, 0.02) + o * r.range(0.0, 0.035)), a = unit(u + o * r.range(-0.05, 0.05)); box("seat", {c.x, y, c.z}, a, v, o, -L / 2, L / 2, 0, 2.8, -0.8, w + 0.06, r.range(0.02, 0.10), r);
                for (int k = -1; k <= 1; k += 2) { V3 q = at(mid + k * (L / 2 + 0.08), 0.5 * w); double tall = min(1.3, top(q.x, q.z) - y); if (tall < 0.35) continue; V3 p = at(mid + k * L / 2, 0.5 * w); p.y = y + 0.5 * tall; strokes(p, a * (-1.0 * k), w * 0.9, tall * 0.9, r.range(0.9, 1.2), r, true); }
                notes.push_back("seat " + std::to_string(c.x) + " " + std::to_string(y) + " " + std::to_string(c.z) + " long " + std::to_string(L) + " wide " + std::to_string(w));
            }
        }
    }
    void sockets(const vector<std::pair<double, double>>& ring) {
        size_t n = ring.size(); for (size_t i = 0; i < n; i++) {
            auto [ax, az] = ring[i]; auto [bx, bz] = ring[(i + 1) % n]; double l = std::hypot(bx - ax, bz - az); if (l < 3) continue; V3 u{(bx - ax) / l, 0, (bz - az) / l}, o{-u.z, 0, u.x}; if (inside(ax + u.x * l / 2 + o.x * 0.5, az + u.z * l / 2 + o.z * 0.5)) o = o * -1; Rng r(stir(seed, 8200 + i));
            for (double s = r.range(1, 7); s < l - 3; s += r.range(7, 17)) {
                if (r.u() < 0.35) continue; int count = 2 + (int)(r.u() * 4); double gap = r.range(1.15, 1.9), y0 = bare(ax + u.x * s, az + u.z * s) - r.range(0.9, 3.2); vector<std::pair<V3, V3>> found;
                for (int k = 0; k < count; k++) { double t = s + k * gap; if (t > l - 0.5) break; V3 p{ax + u.x * t + o.x * 7, y0 + r.range(-0.04, 0.04), az + u.z * t + o.z * 7}; if (keep(p.x - 5 * o.x, p.z - 5 * o.z) < 1.2 || field(p) < 0.3) continue; double h = hit(p, o * -1, 7.5); if (h < 0) continue; V3 q = p - o * h, m = slope(q, 0.2); if (dot(m, o) < 0.72 || std::fabs(m.y) > 0.45) continue; if (!found.empty() && std::fabs(dot(q - found.back().first, o)) > 0.55) continue; found.push_back({q, m}); }
                if (found.size() < 2) continue; double w = r.range(0.10, 0.145), h = r.range(0.11, 0.16);
                for (auto& [q, m] : found) { V3 f = unit(o * 0.6 + V3{m.x, 0, m.z} * 0.4), a = unit(cross(V3{0, 1, 0}, f)); box("socket", q, a, {0, 1, 0}, unit(f + V3{0, r.range(0.02, 0.10), 0}), -w, w, -h, h, -r.range(0.24, 0.42), 0.5, 0, r); } notes.push_back("sockets " + std::to_string(found.size()) + " at " + std::to_string(found[0].first.x) + " " + std::to_string(found[0].first.y) + " " + std::to_string(found[0].first.z));
            }
        }
    }
    void ditch(const vector<std::array<double, 3>>& line) {
        for (size_t i = 0; i + 1 < line.size(); i++) {
            double ax = line[i][0], az = line[i][2], bx = line[i + 1][0], bz = line[i + 1][2], l = std::hypot(bx - ax, bz - az); V3 u{(bx - ax) / l, 0, (bz - az) / l}; Rng r(stir(seed, 8400 + i));
            for (int way = -1; way <= 1; way += 2) { V3 o = V3{-u.z, 0, u.x} * (double)way;
                for (double s = r.range(0.5, 3); s < l; s += r.range(1.6, 5.5)) { double t = s / l, floorY = mix(line[i][1], line[i + 1][1], t), y = floorY + r.range(1.0, 4.6); V3 p{ax + u.x * s, y, az + u.z * s}; if (keep(p.x + o.x * 4, p.z + o.z * 4) < 1.2 || field(p) < 0.2) continue; double h = hit(p, o, 14); if (h < 0) continue; V3 q = p + o * h, m = slope(q, 0.2); if (std::fabs(m.y) > 0.5) continue; strokes(q, m, r.range(0.6, 1.9), r.range(0.4, 1.3), (r.u() < 0.8 ? 1 : -1) * r.range(0.85, 1.25), r); }
                for (double s = r.range(1, 8); s < l - 2; s += r.range(7, 16)) { double L = clampd(r.logn(3.2, 0.4), 1.6, 6.5), t = min(1.0, (s + L / 2) / l), floorY = mix(line[i][1], line[i + 1][1], t), rim = -1e9; V3 c{ax + u.x * (s + L / 2), 0, az + u.z * (s + L / 2)}; if (keep(c.x + o.x * 4, c.z + o.z * 4) < 1.2) continue;
                    for (double q = 2; q < 9; q += 0.5) rim = max(rim, top(c.x + o.x * q, c.z + o.z * q)); if (rim < floorY + 2.6) continue; double a = r.range(0.5, 0.9), b = r.range(0.5, 0.9), y1 = max(floorY + 1.1, rim - a - b - r.range(0.0, 1.2)), y2 = y1 + a; V3 g = unit(o + u * r.range(-0.12, 0.12)); V3 p1 = c, p2 = c; p1.y = y1 + 0.2; p2.y = y2 + 0.2; if (field(p1) < 0.2 || field(p2) < 0.2) continue; double h1 = hit(p1, g, 14), h2 = hit(p2, g, 14); if (h1 < 0 || h2 < 0) continue; double d1 = h1 + r.range(0.3, 0.8), d2 = max(h2, d1) + r.range(0.45, 0.95); V3 side_ = unit(cross(V3{0, 1, 0}, g)), up = unit(V3{0, 1, 0} + g * r.range(-0.03, 0.03)); c.y = 0;
                    box("step", {c.x, y1, c.z}, side_, up, g, -L / 2, L / 2, 0, 9, 1.0, d1, 0, r); double L2 = L * r.range(0.55, 0.92), off = r.range(-0.5, 0.5) * (L - L2); box("step", {c.x, y2, c.z}, side_, up, g, off - L2 / 2, off + L2 / 2, 0, 9, 1.0, d2, 0, r); V3 face = c + g * d1; face.y = y1 + 0.5 * a; strokes(face, g * -1, L * 0.8, a * 0.8, r.range(0.9, 1.2), r, true); notes.push_back("quarry step " + std::to_string(c.x) + " " + std::to_string(y1) + " " + std::to_string(c.z)); }
            }
        }
    }
    void save(const string& path) const { std::ofstream o(path); o.precision(6); for (auto& c : cuts) { o << c.kind << ' ' << c.p.size(); for (auto& q : c.p) o << ' ' << q.x << ' ' << q.y << ' ' << q.z; o << '\n'; } }
};
}
