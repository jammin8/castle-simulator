#pragma once
#include "road.hpp"
#include <algorithm>
#include <cmath>
#include <string>
#include <vector>

namespace pave {
using ways::At; using ways::cloud; using ways::ease;
inline double chance(int a, int b, int c) { uint32_t v = uint32_t(a) * 73856093u ^ uint32_t(b) * 19349663u ^ uint32_t(c) * 83492791u; v = (v ^ (v >> 15)) * 0x2c1b3c6du; v = (v ^ (v >> 12)) * 0x297a2d39u; return ((v ^ (v >> 15)) >> 8) / 16777216.0; }
inline double bell(int a, int b, int c) { return (chance(a, b, c) + chance(a, b, c + 101) + chance(a, b, c + 211) - 1.5) * 2; }
inline double hold(double v, double a, double b) { return v < a ? a : v > b ? b : v; }
constexpr double EDGE = 1.8;
constexpr double FILL = 0.0025;
constexpr double lowest = -0.05, highest = 0.035;

struct Floor { bool cobble = false; double turn = 0, big = 0.135; int seed = 1; std::vector<ways::Road> walks, drains; };

inline double dirt(double x, double z, int seed) { double fill = cloud(x / 1.7, z / 1.7, seed + 61) + 0.5 * cloud(x / 0.5, z / 0.5, seed + 62); return -0.019 + 0.017 * ease(0.15, 0.85, fill) + 0.0035 * cloud(x / 0.17, z / 0.17, seed + 63) + 0.0018 * cloud(x / 0.055, z / 0.055, seed + 64); }

struct Stone { double h, e; };
inline Stone cobble(double x, double z, double big, double worn, double open, int seed) {
    x += 0.012 * cloud(x / 0.19, z / 0.19, seed + 1); z += 0.012 * cloud(x / 0.19, z / 0.19, seed + 2); double a = x / big, b = z / (big * 0.92); int i0 = std::floor(a), j0 = std::floor(b); double best = 1e9; struct Seed { double x, z, w; int i, j; }; Seed s[80]; int n = 0, own = 0;
    auto lost = [&](int i, int j) { return chance(i, j, seed + 3) < 0.20; };
    auto root = [&](int& i, int& j) { double c = chance(i, j, seed + 71); int u = i, v = j; if (c < 0.26) u--; else if (c < 0.50) v--; else return; double d = chance(u, v, seed + 71); if (d >= 0.50 && !lost(u, v)) i = u, j = v; };
    for (int j = j0 - 3; j <= j0 + 3; j++) for (int i = i0 - 3; i <= i0 + 3; i++) {
        double px = (i + 0.5 + 0.5 * (j & 1) + 0.84 * (chance(i, j, seed + 4) - 0.5)) * big, pz = (j + 0.5 + 0.84 * (chance(i, j, seed + 5) - 0.5)) * big * 0.92; auto put = [&](double qx, double qz, double r, int gi, int gj) { double d = (x - qx) * (x - qx) + (z - qz) * (z - qz) - r; if (d < best) best = d, own = n; if (n < 80) s[n++] = {qx, qz, r, gi, gj}; };
        if (!lost(i, j)) { double r = big * 0.52 * chance(i, j, seed + 6); int gi = i, gj = j; root(gi, gj); put(px, pz, r * r, gi, gj); }
        else if (chance(i, j, seed + 72) < 0.75) put(px, pz, -big * big * (0.05 + 0.10 * chance(i, j, seed + 73)), i, j);
    }
    int bi = s[own].i, bj = s[own].j; double bx = 0, bz = 0, m = 0, k = 0.006, sum = 0, e = 1e9; for (int q = 0; q < n; q++) if (s[q].i == bi && s[q].j == bj) bx += s[q].x, bz += s[q].z, m++; bx /= m; bz /= m;
    for (int o = 0; o < n; o++) if (s[o].i == bi && s[o].j == bj) { double mine = (x - s[o].x) * (x - s[o].x) + (z - s[o].z) * (z - s[o].z) - s[o].w; if (mine > best + 0.03 * big * big && o != own) continue; double t = 0; for (int q = 0; q < n; q++) if (s[q].i != bi || s[q].j != bj) { double ex = s[q].x - s[o].x, ez = s[q].z - s[o].z, l = std::sqrt(ex * ex + ez * ez) + 1e-9, d = ((x - s[q].x) * (x - s[q].x) + (z - s[q].z) * (z - s[q].z) - s[q].w - mine) / (2 * l); if (d < 0.08) t += std::exp(-d / k); } sum = o == own ? t : sum; if (o == own) e = -k * std::log(t + 1e-9); }
    e += 0.0028 * cloud(x / 0.05, z / 0.05, seed + 74) - 0.020 * ease(0.30, 0.90, cloud(x / 0.075, z / 0.075, seed + 75)); e -= 0.0015 + 0.004 * chance(bi, bj, seed + 7); double g = 6.2832 * chance(bi, bj, seed + 17), cs = std::cos(g), sn = std::sin(g), u = (x - bx) * cs + (z - bz) * sn, v = (z - bz) * cs - (x - bx) * sn, size = big * (m > 1 ? 0.80 : 0.52); double kind = chance(bi, bj, seed + 18); if (kind < 0.35) { double cut = size * (0.40 + 0.35 * chance(bi, bj, seed + 19)); e = std::min(e, cut - u - 0.35 * v); } e = std::min(e, size * 1.25 - std::hypot(u, v)); if (chance(bi, bj, seed + 8) < 0.012 * (1 - worn)) return {-0.05, -std::min(std::max(e, 0.0), 0.05) - 0.002};
    double prouder = 0.45 + 0.55 * open, t = hold(e / ((0.016 + 0.020 * chance(bi, bj, seed + 9)) * (1 + 0.8 * open)), 0, 1), round = chance(bi, bj, seed + 10), top = -(0.009 + 0.004 * round + 0.007 * open) * (1 - t) * (1 - t) - (round > 0.7 ? 0.006 : 0.002) * std::pow(1 - hold(e / (big * 0.42), 0, 1), 2) * (1 - 0.6 * worn);
    double lift = 0.0042 * prouder * bell(bi, bj, seed + 12) * (1 - 0.4 * worn) - (chance(bi, bj, seed + 15) < 0.05 ? 0.007 : 0), tx = 0.045 * prouder * bell(bi, bj, seed + 13), tz = 0.045 * prouder * bell(bi, bj, seed + 14);
    return {e > 0 ? 0.010 + lift + top + hold(tx * (x - bx) + tz * (z - bz), -0.006, 0.006) + 0.0012 * cloud(x / 0.06, z / 0.06, seed + 16) + 0.0009 * cloud(x / 0.028, z / 0.028, seed + 20) : -0.05, e};
}
inline Stone slab(double s, double d, double row, double long_, double worn, int seed, double room, double low = -1e9, double high = 1e9) {
    double s0 = s; s += 0.020 * cloud(s / 0.7, d / 0.7, seed + 21); d += 0.020 * cloud(s0 / 0.7 + 9, d / 0.7, seed + 22); auto line = [&](int k) { return (k + 0.62 * (chance(k, 7, seed + 23) - 0.5)) * row; }; int k = std::floor(d / row); while (line(k) > d) k--; while (line(k + 1) <= d) k++;
    double span = long_ * (0.75 + 0.6 * chance(k, 3, seed + 24)), off = 31.7 * chance(k, 5, seed + 25); auto cut = [&](int i) { return (i + 0.66 * (chance(i, k, seed + 26) - 0.5)) * span - off; }; int i = std::floor((s + off) / span); while (cut(i) > s) i--; while (cut(i + 1) <= s) i++;
    double a0 = cut(i), a1 = cut(i + 1), b0 = line(k), b1 = line(k + 1); int part = 0; if (b1 - b0 > row * 0.95 && chance(i, k, seed + 27) < 0.35) { double m = mix(b0, b1, 0.35 + 0.3 * chance(i, k, seed + 28)); if (d < m) b1 = m; else b0 = m, part = 1; }
    double cs = (a0 + a1) / 2, cd = (b0 + b1) / 2; if (cd < low || cd > high) return {-1, -1}; int id = k * 2 + part; double skew = 0.055 * bell(i, id, seed + 29), hs = (a1 - a0) / 2 - 0.006 - 0.012 * chance(i, id, seed + 30), hd = (b1 - b0) / 2 - 0.006 - 0.010 * chance(i, id, seed + 31), u = s - cs - skew * (d - cd), v = d - cd - skew * 0.4 * (s - cs), r = 0.025 + 0.05 * chance(i, id, seed + 32);
    double qx = std::fabs(u) - hs + r, qy = std::fabs(v) - hd + r, e = r - std::hypot(std::max(qx, 0.0), std::max(qy, 0.0)) - std::min(std::max(qx, qy), 0.0); e += 0.009 * cloud(s / 0.15, d / 0.15, seed + 33);
    double nick = chance(i, id, seed + 34); if (nick < 0.30) { double sx = nick < 0.15 ? 1 : -1, sy = std::fmod(nick * 40, 2) < 1 ? 1 : -1, c = hs + hd - (0.06 + 0.12 * chance(i, id, seed + 35)); e = std::min(e, (c - sx * u - sy * v) * 0.7071); }
    double lift = 0.0065 * bell(i, id, seed + 36) - (chance(i, id, seed + 37) < 0.10 ? 0.014 : 0), tx = hold(0.013 * bell(i, id, seed + 38), -0.03, 0.03), ty = hold(0.017 * bell(i, id, seed + 39), -0.04, 0.04);
    double split = 0; if (chance(i, id, seed + 40) < 0.20) { double g = 0.9 * bell(i, id, seed + 41), c = (u * std::cos(g) + v * std::sin(g)) + 0.10 * bell(i, id, seed + 42) + 0.02 * cloud(s / 0.12, d / 0.12, seed + 43); e = std::min(e, std::fabs(c) - 0.004); split = c > 0 ? 0.006 : -0.002; }
    double edge_ = hold(e / (std::max(0.030, 1.3 * room) + 0.025 * worn), 0, 1), bow = 0.006 * (hold(1 - u * u / (hs * hs), 0, 1) * hold(1 - v * v / (hd * hd), 0, 1) - 0.5) * (1 - 2 * chance(i, id, seed + 44) * (0.6 + worn));
    return {0.009 + lift + split + tx * u + ty * v + bow - 0.016 * (1 - edge_) * (1 - edge_) + 0.0028 * cloud(s / 0.16, d / 0.16, seed + 45) * (1 - 0.6 * worn) + 0.0009 * cloud(s / 0.045, d / 0.045, seed + 46), e};
}
inline double walked(const Floor& f, double x, double z, double& s, double& d, int& which, double reach = 1.6) {
    double w = 0; which = -1; double best = 1e9; for (size_t k = 0; k < f.walks.size(); k++) { double a, b; if (!ways::near(f.walks[k], x, z, reach, a, b)) continue; double wide = std::max(0.35, f.walks[k].width / 2) * (1 + 0.25 * cloud(x / 1.4, z / 1.4, f.seed + 71)); w = std::max(w, std::exp(-(b / wide) * (b / wide))); if (std::fabs(b) < best) best = std::fabs(b), s = a, d = b, which = k; } return w;
}
inline double height(const Floor& f, double x, double z, double room, double open = 0) {
    double fade = 1 - ease(0.06, 0.15, room), s = 0, d = 0; int which; double worn = walked(f, x, z, s, d, which), base = 0.010 * cloud(x / 2.6, z / 2.6, f.seed + 51) + 0.005 * cloud(x / 0.9, z / 0.9, f.seed + 52) - 0.010 * worn; int drain = -1; double ds = 0, dd = 0; for (size_t k = 0; k < f.drains.size() && drain < 0; k++) if (ways::near(f.drains[k], x, z, 0.8, ds, dd)) drain = k;
    double gut = drain < 0 ? 0 : 1 - ease(0.10, 0.42, std::fabs(dd)); if (fade <= 0) return hold(base - 0.028 * gut, lowest, highest); double old = dirt(x, z, f.seed), soil = f.cobble ? mix(FILL + 0.35 * (old + 0.0105), old, open * (1 - worn)) : old - 0.006 * worn; Stone q{-1, -1};
    if (f.cobble) {
        if (drain >= 0 && std::fabs(dd) < 0.30 && ds > 0.02 && ds < f.drains[drain].s.back() - 0.02) { q = slab(ds, dd + 0.15, 0.30, 0.42, 0.8, f.seed + 700 + drain, room, -0.01, 0.31); }
        if (q.e < 0.0 && which >= 0 && s > 0.02 && s < f.walks[which].s.back() - 0.02 && f.walks[which].width > 0.9) { double half = f.walks[which].width / 2; Stone t = slab(s, d, 0.48, 0.62, worn, f.seed + 500 + 13 * which, room, -half, half); if (t.e > -0.05) q = t, soil = 0.5 * (old - 0.006 * worn + soil); }
        if (q.e < -0.012) { q = cobble(x, z, f.big, worn, open * (1 - worn), f.seed); soil += 0.0080 * (1 - 0.5 * worn) * cloud(x / 0.24, z / 0.24, f.seed + 76) + 0.0022 * cloud(x / 0.035, z / 0.035, f.seed + 77);
            if (q.e < -0.003) { double room_ = -q.e - 0.003; Stone t = cobble(x + 5.3, z + 2.9, f.big * 0.42, worn, open * (1 - worn), f.seed + 900); if (t.e > 0) { double r = std::min(t.e, room_ * 1.5); t.e = r; t.h = std::min(t.h, 0.008) - 0.0035 - 0.004 * cloud(x / 0.3, z / 0.3, f.seed + 78); if (r > 0.001) q = t; } } }
    } else { double cs = std::cos(f.turn), sn = std::sin(f.turn); q = slab(cs * x + sn * z, -sn * x + cs * z, 0.50, 0.66, worn, f.seed, room); soil += 0.010 * ease(0.0, 0.7, cloud(x / 0.8, z / 0.8, f.seed + 65)) * (1 - worn); }
    double top = q.e > 0 ? std::min(q.h, -0.020 + q.e * 0.034 / (EDGE * room)) : -0.05, k = std::max(0.004, 0.18 * room), h = std::max(top, soil) + k * std::log(1 + std::exp(-std::fabs(top - soil) / k)) - 0.002; return hold(base + fade * h - 0.028 * gut, lowest, highest);
}
}
