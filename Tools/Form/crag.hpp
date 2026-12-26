#pragma once
#include "mesh.hpp"
#include <mutex>
#include <atomic>
#include <queue>

namespace rock {

inline uint64_t stir(uint64_t v) { v += 0x9E3779B97F4A7C15ull; v = (v ^ (v >> 30)) * 0xBF58476D1CE4E5B9ull; v = (v ^ (v >> 27)) * 0x94D049BB133111EBull; return v ^ (v >> 31); }
inline uint64_t stir(uint64_t a, uint64_t b) { return stir(a ^ (stir(b) + 0x632BE59BD9B4E019ull)); }
inline double unitOf(uint64_t h) { return (h >> 11) * (1.0 / 9007199254740992.0); }

struct Rng {
    uint64_t s;
    explicit Rng(uint64_t seed) : s(stir(seed)) {}
    double u() { s = stir(s); return unitOf(s); }
    double range(double a, double b) { return a + (b - a) * u(); }
    double gauss() { return std::sqrt(-2 * std::log(max(1e-12, u()))) * std::cos(6.283185307 * u()); }
    double logn(double median, double sigma) { return median * std::exp(sigma * gauss()); }
    V3 sphere() { double z = range(-1, 1), a = range(0, 6.283185307), r = std::sqrt(max(0.0, 1 - z * z)); return {r * std::cos(a), z, r * std::sin(a)}; }
};

inline uint32_t cellHash(int x, int y, int z, uint32_t seed) {
    uint32_t h = seed * 0x9E3779B1u + (uint32_t)x * 0x85EBCA77u; h = (h ^ (h >> 15)) * 0xC2B2AE3Du;
    h += (uint32_t)y * 0x27D4EB2Fu; h = (h ^ (h >> 13)) * 0x165667B1u;
    h += (uint32_t)z * 0x9E3779B1u; h = (h ^ (h >> 16)) * 0x85EBCA77u;
    return h ^ (h >> 14);
}

inline double noise(V3 p, uint32_t seed) {
    static const signed char g[16][3] = {{1,1,0},{-1,1,0},{1,-1,0},{-1,-1,0},{1,0,1},{-1,0,1},{1,0,-1},{-1,0,-1},{0,1,1},{0,-1,1},{0,1,-1},{0,-1,-1},{1,1,0},{0,-1,1},{-1,1,0},{0,-1,-1}};
    double fx = std::floor(p.x), fy = std::floor(p.y), fz = std::floor(p.z);
    int i = (int)fx, j = (int)fy, k = (int)fz; double x = p.x - fx, y = p.y - fy, z = p.z - fz;
    auto fade = [](double t) { return t * t * t * (t * (t * 6 - 15) + 10); };
    double u = fade(x), v = fade(y), w = fade(z), c[8];
    for (int q = 0; q < 8; q++) {
        int a = q & 1, b = (q >> 1) & 1, d = q >> 2;
        const signed char* n = g[cellHash(i + a, j + b, k + d, seed) & 15];
        c[q] = n[0] * (x - a) + n[1] * (y - b) + n[2] * (z - d);
    }
    double e0 = mix(mix(c[0], c[1], u), mix(c[2], c[3], u), v), e1 = mix(mix(c[4], c[5], u), mix(c[6], c[7], u), v);
    return mix(e0, e1, w);
}
inline double fbm(V3 p, int octaves, uint32_t seed, double gain = 0.5) {
    double a = 1, t = 0, n = 0;
    for (int o = 0; o < octaves; o++) { t += a * noise(p, seed + o * 131); n += a; a *= gain; p = V3{p.x * 2.03 + 11.3, p.y * 2.03 - 7.1, p.z * 2.03 + 3.7}; }
    return t / n;
}

inline double facets(V3 p, uint32_t seed, double tilt, double* edge = nullptr) {
    int ci = (int)std::floor(p.x), cj = (int)std::floor(p.y), ck = (int)std::floor(p.z);
    double best = 1e9, second = 1e9, value = 0;
    for (int k = ck - 1; k <= ck + 1; k++) for (int j = cj - 1; j <= cj + 1; j++) for (int i = ci - 1; i <= ci + 1; i++) {
        uint32_t h = cellHash(i, j, k, seed);
        V3 c{i + (h & 255) / 255.0, j + ((h >> 8) & 255) / 255.0, k + ((h >> 16) & 255) / 255.0}, d = p - c;
        double r = dot(d, d);
        if (r < best) {
            second = best; best = r;
            uint32_t q = cellHash(k, i, j, seed + 77);
            V3 n{((q & 255) / 127.5 - 1), (((q >> 8) & 255) / 127.5 - 1), (((q >> 16) & 255) / 127.5 - 1)};
            value = dot(d, n) * tilt + ((q >> 24) / 127.5 - 1) * 0.35;
        } else if (r < second) second = r;
    }
    if (edge) *edge = std::sqrt(second) - std::sqrt(best);
    return value;
}

inline double flakes(V3 p, uint32_t seed) {
    int ci = (int)std::floor(p.x), cj = (int)std::floor(p.y), ck = (int)std::floor(p.z); double best = 1e9, value = 0;
    for (int k = ck - 1; k <= ck + 1; k++) for (int j = cj - 1; j <= cj + 1; j++) for (int i = ci - 1; i <= ci + 1; i++) {
        uint32_t h = cellHash(i, j, k, seed); double x = std::fabs(p.x - i - (h & 255) / 255.0), y = std::fabs(p.y - j - ((h >> 8) & 255) / 255.0), z = std::fabs(p.z - k - ((h >> 16) & 255) / 255.0), r = max(x, max(y, z)) + 0.22 * (x + y + z);
        if (r < best) { best = r; double t = (h >> 24) / 255.0; value = t < 0.35 ? 0.08 * t : 0.028 + (t - 0.35) * (t - 0.35) * 2.3; }
    }
    return value;
}

struct Plane { V3 n; double d; int set; };
inline double side(const Plane& k, V3 p) { return dot(k.n, p) - k.d; }

struct Poly {
    vector<Plane> planes;
    vector<vector<V3>> faces;
    static Poly box(V3 lo, V3 hi) {
        Poly b; V3 c[8]; for (int i = 0; i < 8; i++) c[i] = {i & 1 ? hi.x : lo.x, i & 2 ? hi.y : lo.y, i & 4 ? hi.z : lo.z};
        int f[6][4] = {{0,4,6,2},{1,3,7,5},{0,1,5,4},{2,6,7,3},{0,2,3,1},{4,5,7,6}};
        V3 n[6] = {{-1,0,0},{1,0,0},{0,-1,0},{0,1,0},{0,0,-1},{0,0,1}};
        for (int i = 0; i < 6; i++) { b.planes.push_back({n[i], dot(n[i], c[f[i][0]]), 9}); b.faces.push_back({c[f[i][0]], c[f[i][1]], c[f[i][2]], c[f[i][3]]}); }
        return b;
    }
    bool empty() const { return faces.size() < 4; }
    bool clip(const Plane& k) {
        double lo = 1e9, hi = -1e9;
        for (auto& f : faces) for (auto& v : f) { double s = side(k, v); lo = min(lo, s); hi = max(hi, s); }
        if (hi <= 1e-6) return true;
        if (lo >= -1e-6) { faces.clear(); planes.clear(); return false; }
        vector<Plane> np; vector<vector<V3>> nf; vector<V3> cap;
        for (size_t i = 0; i < faces.size(); i++) {
            auto& f = faces[i]; vector<V3> g;
            for (size_t a = 0; a < f.size(); a++) {
                V3 p = f[a], q = f[(a + 1) % f.size()]; double s = side(k, p), t = side(k, q);
                if (s <= 0) g.push_back(p);
                if ((s < 0 && t > 0) || (s > 0 && t < 0)) { V3 x = p + (q - p) * (s / (s - t)); g.push_back(x); cap.push_back(x); }
                else if (s == 0) cap.push_back(p);
            }
            if (g.size() >= 3) { V3 a{}; for (size_t t = 1; t + 1 < g.size(); t++) a = a + cross(g[t] - g[0], g[t + 1] - g[0]); if (len(a) > 1e-8) { nf.push_back(g); np.push_back(planes[i]); } }
        }
        if (cap.size() >= 3) {
            V3 c{}; for (auto& v : cap) c = c + v; c = c * (1.0 / cap.size());
            V3 u = unit(cross(k.n, std::fabs(k.n.y) < 0.8 ? V3{0, 1, 0} : V3{1, 0, 0})), w = cross(k.n, u);
            vector<std::pair<double, V3>> turn; for (auto& v : cap) turn.push_back({std::atan2(dot(v - c, w), dot(v - c, u)), v});
            std::sort(turn.begin(), turn.end(), [](const std::pair<double, V3>& a, const std::pair<double, V3>& b) { return a.first < b.first; });
            cap.clear(); for (auto& t : turn) cap.push_back(t.second);
            vector<V3> g; for (auto& v : cap) if (g.empty() || len(v - g.back()) > 1e-6) g.push_back(v);
            while (g.size() > 1 && len(g.front() - g.back()) < 1e-6) g.pop_back();
            if (g.size() >= 3) { nf.push_back(g); np.push_back(k); }
        }
        faces.swap(nf); planes.swap(np);
        return !empty();
    }
    void measure(V3& c, double& vol) const {
        V3 o = faces[0][0]; vol = 0; c = {};
        for (auto& f : faces) for (size_t t = 1; t + 1 < f.size(); t++) { double v = dot(f[0] - o, cross(f[t] - o, f[t + 1] - o)) / 6; vol += v; c = c + (f[0] + f[t] + f[t + 1] + o) * (v / 4); }
        if (vol > 1e-12) c = c * (1 / vol); else c = o;
    }
    void bounds(V3& lo, V3& hi) const {
        lo = {1e9, 1e9, 1e9}; hi = {-1e9, -1e9, -1e9};
        for (auto& f : faces) for (auto& v : f) { lo = {min(lo.x, v.x), min(lo.y, v.y), min(lo.z, v.z)}; hi = {max(hi.x, v.x), max(hi.y, v.y), max(hi.z, v.z)}; }
    }
    double extent(V3 n) const { double a = 1e9, b = -1e9; for (auto& f : faces) for (auto& v : f) { double s = dot(n, v); a = min(a, s); b = max(b, s); } return b - a; }
    void span(V3 n, double& a, double& b) const { a = 1e9; b = -1e9; for (auto& f : faces) for (auto& v : f) { double s = dot(n, v); a = min(a, s); b = max(b, s); } }
};

inline double inside(const vector<Plane>& ps, V3 p, double limit = 1e9) { double m = -1e9; for (auto& k : ps) { m = max(m, side(k, p)); if (m > limit) return m; } return m; }

struct Fabric {
    V3 bed = unit({0.150, 0.980, -0.130});
    V3 one = unit({0.848, 0, 0.530});
    V3 two = unit({-0.530, 0, 0.848});
    double bedMedian = 0.38, bedSpread = 1.05, oneSpacing = 2.6, twoSpacing = 2.0;
    vector<double> at, strength, soft, under; vector<int> pack;
    struct Sheet { double at, strength; vector<std::pair<V3, double>> part; vector<V3> pin; }; V3 along[2]; double start[2] = {0, 0}; static constexpr double station = 12;
    std::pair<V3, double> plane(int s, int i, V3 c) const { const Sheet& q = sheet[s][i]; size_t k = (size_t)clampd(std::floor((dot(along[s], c) - start[s]) / station), 0, (double)q.part.size() - 1); if (q.strength > 0.6) return q.part[k]; uint64_t h = stir(stir(seed + 505 + s, i), (uint64_t)(bedOf(c) + 512) * 64 + k); double a = unitOf(h) + unitOf(stir(h)) - 1, t = unitOf(stir(h, 3)) - 0.5; V3 m = unit(q.part[k].first + along[s] * (0.62 * a * (1.15 - q.strength)) + bed * (0.34 * t)); return {m, dot(m, q.pin[k])}; }
    vector<Sheet> sheet[2]; vector<int> strong[2];
    struct Pack { double base, thick, hard; }; vector<double> forced;
    vector<Pack> packs;
    uint64_t seed = 1;
    double hardAt(double v) const { for (auto& p : packs) if (v >= p.base && v < p.base + p.thick) return p.hard; return 0.6; }
    void stack(double lo, double hi) {
        Rng r(stir(seed, 401)); double drift = 0, v = lo;
        at.clear(); strength.clear(); soft.clear(); under.clear(); double run = 0; pack.clear(); int packs_ = 0;
        while (v < hi) {
            drift = 0.72 * drift + 0.69 * r.gauss();
            at.push_back(v); strength.push_back(std::pow(r.u(), 0.8) + (r.u() < 0.12 ? 0.8 : 0));
            double hard = hardAt(v), thick = clampd(bedMedian * (packs.empty() ? 1.0 : mix(0.55, 1.5, hard)) * std::exp(bedSpread * drift), 0.07, 2.4);
            soft.push_back(thick < 0.22 ? r.range(0.35, 1.0) : r.u() < 0.14 ? r.range(0.3, 0.8) : r.range(0, 0.25));
            run += thick; bool seam = run > 1.5 && r.u() < 0.55; if (seam) { thick = r.range(0.12, 0.34); soft.back() = r.range(0.7, 1.0); strength.back() = max(strength.back(), 0.9); run = 0; } under.push_back(seam ? r.range(0.10, 0.36) : 0);
            packs_ += strength.back() > 0.8; pack.push_back(packs_); double next = v + thick; for (double q : forced) if (q > v + 1e-6 && q < next + 0.12) next = q; for (double q : forced) if (std::fabs(v - q) < 1e-6) strength.back() = 1.7; v = next;
        }
    }
    void sheets(V3 lo, V3 hi) {
        V3 middle = (lo + hi) * 0.5;
        for (int s = 0; s < 2; s++) {
            Rng r(stir(seed, 411 + s)); V3 n = s ? two : one, u = unit(cross(bed, n)); double a = 1e9, b = -1e9; for (int i = 0; i < 8; i++) { double v = dot(n, V3{i & 1 ? hi.x : lo.x, i & 2 ? hi.y : lo.y, i & 4 ? hi.z : lo.z}); a = min(a, v); b = max(b, v); }
            double v = a - 3, next = v + r.range(0, 4); sheet[s].clear(); strong[s].clear(); double u0 = 1e9, u1 = -1e9; for (int i = 0; i < 8; i++) { double w = dot(u, V3{i & 1 ? hi.x : lo.x, i & 2 ? hi.y : lo.y, i & 4 ? hi.z : lo.z}); u0 = min(u0, w); u1 = max(u1, w); } along[s] = u; start[s] = u0; int parts = (int)std::ceil((u1 - u0) / station); vector<double> strike; for (int k = 0; k < parts; k++) strike.push_back(clampd(0.17 * r.gauss(), -0.34, 0.34));
            while (v < b + 3) {
                double t = 0.72 * std::pow(r.u(), 1.3); if (v > next) { t = r.range(0.8, 1.0); next = v + clampd(r.logn(s ? 3.6 : 4.4, 0.5), 1.2, 11); }
                double tilt = mix(0.13, 0.045, t); V3 lean = u * (0.6 * tilt * r.gauss()) + bed * (0.6 * tilt * r.gauss()); Sheet one_; one_.at = v; one_.strength = t; for (int k = 0; k < parts; k++) { V3 m = unit(n + lean + u * (strike[k] + 0.8 * tilt * r.gauss()) + bed * (0.8 * tilt * r.gauss())), p = middle + n * (v - dot(n, middle)) + u * (u0 + (k + r.range(0.2, 0.8)) * station - dot(u, middle)); one_.part.push_back({m, dot(m, p)}); one_.pin.push_back(p); }
                if (t > 0.79) strong[s].push_back(sheet[s].size()); sheet[s].push_back(one_); v += s ? clampd(r.logn(0.25, 0.70), 0.09, 1.4) : clampd(r.logn(0.42, 1.0), 0.11, 3.1);
            }
        }
    }
    int cellOf(int s, V3 q) const { const auto& l = strong[s]; double here = dot(s ? two : one, q); int n = std::lower_bound(l.begin(), l.end(), here, [&](int a, double v) { return sheet[s][a].at < v; }) - l.begin(), m = l.size(); auto past = [&](int i) { const auto f = plane(s, l[i], q); return dot(f.first, q) > f.second; }; while (n < m && past(n)) n++; while (n > 0 && !past(n - 1)) n--; return n; }
    double slip(V3 q) const { uint64_t h = stir(seed + 1717, (uint64_t)cellOf(0, q) * 4096 + cellOf(1, q)); double u = unitOf(h), w = unitOf(stir(h)); return (u - 0.5) * 0.24 + (w < 0.12 ? 0.26 : w > 0.88 ? -0.26 : 0.0); }
    double local(int i, V3 q) const { if (strength[i] > 1.6) return strength[i]; uint64_t h = stir(stir(seed + 2323, (uint64_t)i), (uint64_t)cellOf(0, q) * 4096 + cellOf(1, q)); return strength[i] * (unitOf(h) < 0.44 ? 0.3 : 1.0); }
    int bedOf(V3 q) const { return bedAt(dot(bed, q) - slip(q)); }
    int packAt(double v) const { int b = bedAt(v); return b < 0 ? 0 : pack[b]; }
    bool exists(int s, int i, V3 c) const { return unitOf(stir(stir(seed + 71 * s, i), (uint64_t)((sheet[s][i].strength < 0.6 ? bedOf(c) + 700 : packAt(dot(bed, c))) * 4096 + (int)std::floor(dot(s ? one : two, c) / 7.0) + 1024))) < 0.14 + 0.92 * sheet[s][i].strength; }
    int pick(int s, V3 c, double v0, double v1) const {
        const vector<Sheet>& l = sheet[s]; V3 n = s ? two : one; double w = v1 - v0, a = v0 + 0.06 * w + 0.03, b = v1 - 0.06 * w - 0.03, best = 0; int id = -1; if (a >= b) return -1;
        size_t i = std::lower_bound(l.begin(), l.end(), a - 3, [](const Sheet& q, double v) { return q.at < v; }) - l.begin();
        for (; i < l.size() && l[i].at < b + 3; i++) { const auto f = plane(s, i, c); double x = dot(n, c) - (dot(f.first, c) - f.second) / dot(f.first, n); if (x < a || x > b) continue; double k = l[i].strength * (1 - 0.35 * std::fabs(2 * (x - v0) / w - 1)); if (k > best && exists(s, i, c)) { best = k; id = i; } }
        return id;
    }
    int bedAt(double v) const { return (int)(std::upper_bound(at.begin(), at.end(), v) - at.begin()) - 1; }
};

struct Block { vector<Plane> planes; V3 c, lo, hi; double vol, size; int state; uint64_t id; double inset; };
struct Joint { Plane k; vector<Plane> within; V3 lo, hi; double gap, depth, fade; int set; uint32_t seed; };

struct Buckets {
    double cell = 0.5; V3 lo; int nx = 0, ny = 0, nz = 0; vector<uint32_t> start, item;
    void build(V3 a, V3 b, double c, size_t n, const std::function<void(size_t, V3&, V3&)>& box) {
        cell = c; lo = a; nx = max(1, (int)std::ceil((b.x - a.x) / c)); ny = max(1, (int)std::ceil((b.y - a.y) / c)); nz = max(1, (int)std::ceil((b.z - a.z) / c));
        start.assign((size_t)nx * ny * nz + 1, 0);
        for (int turn = 0; turn < 2; turn++) {
            for (size_t i = 0; i < n; i++) {
                V3 p, q; box(i, p, q); int x0, y0, z0, x1, y1, z1;
                if (!range(p, q, x0, y0, z0, x1, y1, z1)) continue;
                for (int z = z0; z <= z1; z++) for (int y = y0; y <= y1; y++) for (int x = x0; x <= x1; x++) { size_t k = ((size_t)z * ny + y) * nx + x; if (!turn) start[k + 1]++; else item[start[k]++] = i; }
            }
            if (!turn) { for (size_t k = 1; k < start.size(); k++) start[k] += start[k - 1]; item.resize(start.back()); }
        }
        for (size_t k = start.size() - 1; k > 0; k--) start[k] = start[k - 1];
        start[0] = 0;
    }
    bool range(V3 p, V3 q, int& x0, int& y0, int& z0, int& x1, int& y1, int& z1) const {
        x0 = max(0, (int)std::floor((p.x - lo.x) / cell)); y0 = max(0, (int)std::floor((p.y - lo.y) / cell)); z0 = max(0, (int)std::floor((p.z - lo.z) / cell));
        x1 = min(nx - 1, (int)std::floor((q.x - lo.x) / cell)); y1 = min(ny - 1, (int)std::floor((q.y - lo.y) / cell)); z1 = min(nz - 1, (int)std::floor((q.z - lo.z) / cell));
        return x0 <= x1 && y0 <= y1 && z0 <= z1;
    }
    std::pair<const uint32_t*, const uint32_t*> near(V3 p) const {
        int x = (int)std::floor((p.x - lo.x) / cell), y = (int)std::floor((p.y - lo.y) / cell), z = (int)std::floor((p.z - lo.z) / cell);
        if (x < 0 || y < 0 || z < 0 || x >= nx || y >= ny || z >= nz) return {nullptr, nullptr};
        size_t k = ((size_t)z * ny + y) * nx + x; return {item.data() + start[k], item.data() + start[k + 1]};
    }
};

struct Crag {
    Fabric fabric;
    std::function<double(V3)> mass;
    std::function<double(V3)> steep = [](V3) { return 1.0; };
    std::function<double(V3, double)> within = [](V3, double) { return 1.0; };
    std::function<V3(V3)> fold = [](V3 p) { return p; };
    std::function<V3(V3)> unfold = [](V3 p) { return p; };
    std::function<double(V3)> foot = [](V3) { return 0.0; };
    std::function<bool(V3)> firm = [](V3) { return false; }; std::function<double(V3)> open = [](V3) { return 1.0; };
    std::function<double(V3)> beside = [](V3) { return 0.0; };
    std::function<double(V3)> crest = [](V3) { return 0.0; };
    std::function<double(V3)> cutAway = [](V3) { return -1.0; };
    std::unordered_map<uint64_t, vector<uint32_t>> late, still; vector<std::pair<V3, double>> calm; vector<std::pair<V3, double>> lips;
    V3 lo, hi, wideLo, wideHi;
    double reach = 0.46, skin = 1.3, fine = 0.05;
    vector<Block> blocks; vector<Joint> joints; vector<uint32_t> fallen;
    Buckets blockAt, jointAt;
    std::mutex gate;
    uint64_t seed = 1;

    V3 warp(V3 p) const {
        V3 a = p * (1 / 9.0), b = p * (1 / 1.9), c = p * (1 / 0.45), z = p * (1 / 31.0);
        uint32_t s = (uint32_t)seed;
        p = fold(p);
        return p + V3{1.5 * noise(z, s + 11) + 0.55 * noise(a, s + 1) + 0.07 * noise(b, s + 4) + 0.010 * noise(c, s + 7), 0.30 * noise(a, s + 2) + 0.045 * noise(b, s + 5) + 0.008 * noise(c, s + 8), 1.5 * noise(z, s + 13) + 0.55 * noise(a, s + 3) + 0.07 * noise(b, s + 6) + 0.010 * noise(c, s + 9)};
    }
    double shatter(V3 p) const { double n = noise(p * (1 / 6.5), (uint32_t)seed + 21) + 0.5 * noise(p * (1 / 2.6), (uint32_t)seed + 22); return clampd(std::exp(3.1 * n + 0.10), 0.20, 2.4); }
    double pressure(V3 q) const {
        q = unfold(q); double m = mass(q), s = steep(q);
        if (s > 0.01 && std::fabs(m) < 3.5) {
            int b = fabric.bedOf(fold(q));
            double soft = b >= 0 && b < (int)fabric.soft.size() ? fabric.soft[b] : 0;
            double where = clampd(0.5 + 1.1 * noise(q * (1 / 4.5), (uint32_t)seed + 31), 0, 1);
            double seam = b >= 0 && b < (int)fabric.under.size() ? fabric.under[b] : 0, runs = seam > 0 ? smooth(-0.07, 0.19, noise(V3{q.x / 13.0, 0, q.z / 13.0}, (uint32_t)seed + 600 + b)) : 0; m += s * (max(soft * 0.24 * where, seam * runs) - 0.05);
            double bays = noise(V3{q.x * 0.21, q.y * 0.05, q.z * 0.21}, (uint32_t)seed + 33) * 1.1 + noise(V3{q.x * 0.55, q.y * 0.16, q.z * 0.55}, (uint32_t)seed + 34) * 0.12;
            m += s * bays; double top = crest(q); if (top > 0) m += top * 2.6 * smooth(-0.22, 0.42, noise(V3{q.x / 3.9, 0, q.z / 3.9}, (uint32_t)seed + 35) + 0.45 * noise(V3{q.x / 1.5, 0, q.z / 1.5}, (uint32_t)seed + 36));
        }
        return m;
    }
    V3 swing(V3 n, V3 at, int set) const {
        double a = 0.40 * noise(at * (1 / 11.0), (uint32_t)seed + 41 + set) + 0.20 * noise(at * (1 / 3.0), (uint32_t)seed + 43 + set), t = 0.22 * noise(at * (1 / 4.0), (uint32_t)seed + 45 + set);
        V3 u = unit(cross(fabric.bed, n)); return unit(n + u * a + fabric.bed * t);
    }
    void finish(Poly body, uint64_t id, V3 g, vector<Block>& bs, Rng& r) const {
        V3 c, a, b; double v; body.measure(c, v); double size = std::cbrt(v); int cuts = size < 0.12 ? 0 : r.u() < 0.58 ? 0 : r.u() < 0.65 ? 1 : 2;
        auto put = [&](const Poly& q, int state, uint64_t k) { V3 p, u, w; double z; q.measure(p, z); if (z < 1e-6) return; q.bounds(u, w); double t = r.u(), l = std::cbrt(z); bs.push_back({q.planes, p, u, w, z, l, state, k, (t < 0.5 ? 0.012 * t : 0.006 + 0.085 * std::pow(t - 0.5, 1.6)) * clampd(l, 0.4, 1.4)}); };
        for (int i = 0; i < cuts; i++) {
            V3 n = unit(g * 0.9 + r.sphere() * r.range(0.6, 1.1)); if (dot(n, g) < 0.25) continue;
            double s0, s1; body.span(n, s0, s1); double d = s1 - (s1 - s0) * r.range(0.03, 0.08 + 0.20 * r.u() * r.u());
            Poly in = body, out = body; if (!in.clip({n, d, 3}) || !out.clip({n * -1, -d, 3})) continue;
            put(out, 0, stir(id, 30 + i)); body = in;
        }
        put(body, 1, id);
    }
    void split(Poly body, int level, uint64_t id, vector<Block>& bs, vector<Joint>& js, double lean = 0) const {
        V3 c, a, b; double vol; body.measure(c, vol);
        if (vol < 1e-5) return;
        body.bounds(a, b); double radius = 0.5 * len(b - a); if (within(c, radius) < 0) return; double m = pressure(c); Rng r(stir(id, 77));
        auto inset = [&](double size) { double t = r.u(); return (t < 0.5 ? 0.012 * t : 0.006 + 0.085 * std::pow(t - 0.5, 1.6)) * clampd(size, 0.4, 1.4); };
        auto keep = [&](int state) { bs.push_back({body.planes, c, a, b, vol, std::cbrt(vol), state, id, inset(std::cbrt(vol))}); };
        double low = m, high = m; if (radius > 0.9) { double step = max(0.75, radius / 4.5); auto look = [&](V3 q) { double v = pressure(q); low = min(low, v); high = max(high, v); }; for (double x = a.x + 0.5 * step; x < b.x; x += step) for (double y = a.y + 0.5 * step; y < b.y; y += step) for (double z = a.z + 0.5 * step; z < b.z; z += step) if (inside(body.planes, V3{x, y, z}) <= 0) look({x, y, z}); for (auto& f : body.faces) for (auto& q : f) look(c + (q - c) * 0.97); }
        if (low > 1.0) { keep(0); return; }
        if (high < -skin) { keep(1); return; }
        double wear = shatter(c), v0, v1, a0, a1, b0, b1; body.span(fabric.one, a0, a1); body.span(fabric.two, b0, b1); body.span(fabric.bed, v0, v1); double e1 = a1 - a0, e2 = b1 - b0;
        double deep = clampd((-high - 0.3) / 1.5, 0, 1), ease = 1 + 1.6 * deep;
        int one = fabric.pick(0, c, a0, a1), two = fabric.pick(1, c, b0, b1), bedPick = -1;
        double most = min(wear, 1.35); double q1 = e1 / (3.3 * most * ease) * (one < 0 ? 0.62 : 0.70 + 0.65 * fabric.sheet[0][one].strength), q2 = e2 / (2.5 * most * ease) * (two < 0 ? 0.62 : 0.70 + 0.65 * fabric.sheet[1][two].strength), q3 = 0;
        double thick = v1 - v0, best = 0, moved = fabric.slip(c); auto level_ = [&](int i) { return fabric.at[i] + (fabric.strength[i] > 1.6 ? 0.0 : moved); };
        for (int i = (int)(std::upper_bound(fabric.at.begin(), fabric.at.end(), v0 - 0.4) - fabric.at.begin()); i < (int)fabric.at.size() && fabric.at[i] < v1 + 0.4; i++) if (level_(i) > v0 + 0.05 * thick + 0.02 && level_(i) < v1 - 0.05 * thick - 0.02 && fabric.local(i, c) > best) { best = fabric.local(i, c); bedPick = i; }
        if (bedPick >= 0) q3 = thick / (1.45 * std::sqrt(min(wear, 1.7)) * ease) * (0.55 + 0.8 * best);
        if (one >= 0 && fabric.sheet[0][one].strength > 0.79 && e1 > 2.2) q1 *= e1 > 7 ? 4 : 1.7; if (two >= 0 && fabric.sheet[1][two].strength > 0.79 && e2 > 2.2) q2 *= e2 > 7 ? 4 : 1.7;
        double top = max(q1, max(q2, q3)), stop = clampd(1.9 - top, 0, 1);
        bool leaf = top < 0.85 || (top < 1.9 && r.u() < stop * 0.8) || level > 40;
        double big = max(e1, max(e2, thick)), small = min(e1, min(e2, thick)); double h = 0.08; V3 g{};
        bool cross_ = std::fabs(m + lean) < 0.5 * big && big > 0.7 && big < 8;
        if (cross_) g = unit({pressure(c + V3{h, 0, 0}) - pressure(c - V3{h, 0, 0}), pressure(c + V3{0, h, 0}) - pressure(c - V3{0, h, 0}), pressure(c + V3{0, 0, h}) - pressure(c - V3{0, 0, h})});
        bool face = cross_ && lean == 0;
        if (face) {
            double a1 = std::fabs(dot(g, fabric.one)) + r.range(-0.10, 0.10), a2 = std::fabs(dot(g, fabric.two)) + r.range(-0.10, 0.10), a3 = std::fabs(dot(g, fabric.bed)); Plane k; int set = a1 > a2 ? 1 : 2;
            if (a3 > max(a1, a2)) face = false;
            else {
                const vector<Fabric::Sheet>& l = fabric.sheet[set - 1]; V3 base = set == 1 ? fabric.one : fabric.two, foot = c - g * m; V3 n = base; double d = dot(n, foot), near = 0.42; double x0 = dot(base, foot);
                size_t i = std::lower_bound(l.begin(), l.end(), x0 - 3, [](const Fabric::Sheet& q, double v) { return q.at < v; }) - l.begin();
                for (; i < l.size() && l[i].at < x0 + 3; i++) { const auto f = fabric.plane(set - 1, i, foot); double e = std::fabs(dot(f.first, foot) - f.second) - 0.28 * l[i].strength + 0.9 * max(0.0, -dot(f.first, V3{0, 1, 0}) * (dot(f.first, g) < 0 ? -1.0 : 1.0)); if (e < near) { near = e; n = f.first; d = f.second; } }
                if (big < 5 && r.u() < 0.56) { n = unit((g + V3{0, r.range(0.05, 0.75), 0} + r.sphere() * 0.34) * (dot(g, base) < 0 ? -1.0 : 1.0)); d = dot(n, foot); set = 3; }
                k = {n, d, set};
                Poly in = body, out = body; bool x = in.clip(k), y = out.clip({k.n * -1, -k.d, k.set});
                if (x && y) {
                    bool flip = dot(n, g) < 0; double t = 0.9;
                    if (r.u() < 0.35) js.push_back({k, body.planes, a, b, r.logn(0.014, 0.6), r.range(0.10, 0.30), r.range(-0.4, 0.2), set, (uint32_t)r.s});
                    split(in, level + 1, stir(id, 11), bs, js, flip ? t : -t); split(out, level + 1, stir(id, 12), bs, js, flip ? -t : t); return;
                }
                face = false;
            }
        }
        if (!leaf) {
            Plane k; int set; double odd = clampd(0.5 + 1.6 * noise(c * (1 / 5.0), (uint32_t)seed + 37), 0, 1);
            if (big > 0.8 && big < 5.5 && m > -1.6 && r.u() < 0.05 + 0.26 * odd) {
                double turn = r.u() < 0.6 ? 0.62 : -0.85; V3 side_ = r.u() < 0.55 ? fabric.one : fabric.two, n = unit(side_ * r.range(0.55, 1.0) + fabric.bed * turn + (side_.x == fabric.one.x ? fabric.two : fabric.one) * r.range(-0.5, 0.5)); double s0, s1; body.span(n, s0, s1); k = {n, mix(s0, s1, r.range(0.22, 0.78)), 3}; Poly in = body, out = body;
                if (in.clip(k) && out.clip({n * -1, -k.d, 3})) { if (m < radius + 0.2 && r.u() < 0.55) js.push_back({k, body.planes, a, b, r.logn(0.012, 0.5), r.range(0.15, 0.4), r.range(-0.3, 0.35), 3, (uint32_t)r.s}); split(in, level + 1, stir(id, 21), bs, js, lean); split(out, level + 1, stir(id, 22), bs, js, lean); return; }
            }
            if (top == q3) { k = {fabric.bed, level_(bedPick), 0}; set = 0; }
            else {
                set = top == q1 ? 1 : 2; int id = set == 1 ? one : two;
                if (id >= 0) { const auto t = fabric.plane(set - 1, id, c); k = {t.first, t.second, set}; }
                else { V3 n = unit((set == 1 ? fabric.one : fabric.two) + r.sphere() * ((r.u() < 0.2 ? 0.4 : 0.08) * std::fabs(r.gauss()))); double s0, s1; body.span(n, s0, s1); k = {n, mix(s0, s1, r.range(0.25, 0.75)), set}; }
            }
            Poly in = body, out = body; Plane back{k.n * -1, -k.d, k.set};
            bool x = in.clip(k), y = out.clip(back);
            for (int turn = 0; turn < 4 && !(x && y); turn++) {
                set = turn < 3 && big > 1.6 ? (turn == 0 ? (e1 >= e2 && e1 >= thick ? 1 : e2 >= thick ? 2 : 0) : turn == 1 ? (thick >= min(e1, e2) ? 0 : e1 >= e2 ? 2 : 1) : (set + 1) % 3) : -1; if (set < 0) break;
                V3 n = set == 0 ? fabric.bed : unit((set == 1 ? fabric.one : fabric.two) + r.sphere() * 0.13); double s0, s1; body.span(n, s0, s1); double d = mix(s0, s1, r.range(0.34, 0.66));
                if (set == 0) { size_t i = std::lower_bound(fabric.at.begin(), fabric.at.end(), d) - fabric.at.begin(); double near = 1e9, want = d; for (size_t q = i > 2 ? i - 2 : 0; q < min(fabric.at.size(), i + 3); q++) { double v = level_((int)q); if (v > s0 + 0.12 * (s1 - s0) && v < s1 - 0.12 * (s1 - s0) && std::fabs(v - want) < near) { near = std::fabs(v - want); d = v; } } }
                k = {n, d, set}; back = {n * -1, -d, set}; in = body; out = body; x = in.clip(k); y = out.clip(back); one = two = -1; if (set == 0) bedPick = max(0, fabric.bedAt(d));
            }
            if (x && y) {
                if (m < radius + 0.2) {
                    int id = set == 1 ? one : two; double major = set == 0 ? fabric.strength[bedPick] / 1.8 : id >= 0 ? fabric.sheet[set - 1][id].strength : 0.2; if (set == 0 ? fabric.strength[bedPick] > 0.5 : major > 0.79) major = 0;
                    double open = r.u() < 0.42 + 0.5 * major ? r.logn(0.017 + 0.014 * major, 0.6) : 0;
                    if (set && major > 0.5 && r.u() < 0.10) open += r.range(0.05, 0.16);
                    if (open > 0.004) js.push_back({k, body.planes, a, b, min(open, 0.26), r.range(0.09, 0.24) + open * 5, r.range(-0.35, 0.25) - 0.5 * major, set, (uint32_t)r.s});
                }
                split(in, level + 1, stir(id, 1), bs, js, lean); split(out, level + 1, stir(id, 2), bs, js, lean);
                return;
            }
        }
        double size = std::cbrt(vol);
        double edge = m + lean * 0.55; double hurt = smooth(0.10, 0.36, noise(c * (1 / 3.4), (uint32_t)seed + 35)); bool corner = lean < 0 && m > -0.35 - 0.3 * hurt && size < 1.0 && r.u() < 0.02 + 0.5 * hurt;
        if (thick < 0.45 && std::fabs(edge) < 0.6 * max(e1, e2) && noise(V3{c.x / 5.0, 3.7 * fabric.bedOf(c), c.z / 5.0}, (uint32_t)seed + 38) > -0.2) {
            g = unit({pressure(c + V3{h, 0, 0}) - pressure(c - V3{h, 0, 0}), 0, pressure(c + V3{0, 0, h}) - pressure(c - V3{0, 0, h}) + 1e-9}); V3 n = unit(g + fabric.bed * r.range(-0.12, 0.12) + r.sphere() * 0.07); double d = dot(n, c - g * edge); Poly in = body, out = body; bool x = in.clip({n, d, 3}), y = out.clip({n * -1, -d, 3});
            if (x && y) { V3 p, u, w; double v; in.measure(p, v); in.bounds(u, w); bs.push_back({in.planes, p, u, w, v, std::cbrt(v), 1, stir(id, 5), inset(std::cbrt(v))}); out.measure(p, v); out.bounds(u, w); bs.push_back({out.planes, p, u, w, v, std::cbrt(v), 0, stir(id, 6), 0}); return; }
        }
        if (std::fabs(edge) < 0.42 * size + 0.05 && size > 0.4 && r.u() < 0.30) {
            g = unit({pressure(c + V3{h, 0, 0}) - pressure(c - V3{h, 0, 0}), pressure(c + V3{0, h, 0}) - pressure(c - V3{0, h, 0}), pressure(c + V3{0, 0, h}) - pressure(c - V3{0, 0, h})});
            V3 n = unit(g + r.sphere() * 0.42); double d = dot(n, c - g * m);
            Poly in = body, out = body; bool x = in.clip({n, d, 3}), y = out.clip({n * -1, -d, 3});
            if (x && y) { V3 p, u, w; double v; finish(in, stir(id, 3), g, bs, r); out.measure(p, v); out.bounds(u, w); bs.push_back({out.planes, p, u, w, v, std::cbrt(v), 0, stir(id, 4), 0}); return; }
        }
        if (corner || edge + r.range(-0.05, 0.05) * size >= 0) { keep(0); return; }
        if (m < -1.4 * size - 0.4) { keep(1); return; }
        g = unit({pressure(c + V3{h, 0, 0}) - pressure(c - V3{h, 0, 0}), pressure(c + V3{0, h, 0}) - pressure(c - V3{0, h, 0}), pressure(c + V3{0, 0, h}) - pressure(c - V3{0, 0, h})});
        finish(body, id, g, bs, r);
    }

    int blockIndex(V3 q) const { auto k = blockAt.near(q); for (auto i = k.first; i != k.second; i++) if (inside(blocks[*i].planes, q) <= 1e-9) return *i; if (!late.empty()) { auto l = late.find(cellKey(q)); if (l != late.end()) for (uint32_t i : l->second) if (inside(blocks[i].planes, q) <= 1e-9) return i; } return -1; }
    static uint64_t cellKey(V3 q) { return ((uint64_t)(int64_t)(std::floor(q.x * 2) + 4096) << 40) ^ ((uint64_t)(int64_t)(std::floor(q.y * 2) + 4096) << 20) ^ (uint64_t)(int64_t)(std::floor(q.z * 2) + 4096); }
    void join(const Block& b) { uint32_t i = blocks.size(); blocks.push_back(b); for (double x = std::floor(b.lo.x * 2) / 2; x <= b.hi.x; x += 0.5) for (double y = std::floor(b.lo.y * 2) / 2; y <= b.hi.y; y += 0.5) for (double z = std::floor(b.lo.z * 2) / 2; z <= b.hi.z; z += 0.5) late[cellKey({x + 0.25, y + 0.25, z + 0.25})].push_back(i); }
    bool solidAt(V3 p) const { int j = blockIndex(p); return j < 0 ? pressure(p) < 0 : blocks[j].state != 0; }
    void index() { late.clear(); blockAt.build(lo - V3{1, 1, 1}, hi + V3{1, 1, 1}, 0.5, blocks.size(), [&](size_t i, V3& p, V3& q) { V3 e{reach, reach, reach}; p = blocks[i].lo - e; q = blocks[i].hi + e; }); }
    struct Spot { V3 p; double tall; bool on; V3 to; double far; };
    struct Stance { vector<Spot> spots; double tall = 0, far = 0; int on = 0; bool rests = false; };
    static bool around(const vector<V3>& hold, V3 c, double slack) { if (hold.size() < 3) return false; for (int k = 0; k < 16; k++) { double a = k * 0.392699, x = std::cos(a), z = std::sin(a), m = -1e9; for (auto& p : hold) m = max(m, (p.x - c.x) * x + (p.z - c.z) * z); if (m < slack) return false; } return true; }
    Stance stance(const Block& b, bool wide = true) const {
        Stance s; double w = max(b.hi.x - b.lo.x, b.hi.z - b.lo.z), step = clampd(w / 11, 0.07, 0.40); vector<V3> on;
        for (double x = b.lo.x + 0.5 * step; x < b.hi.x; x += step) for (double z = b.lo.z + 0.5 * step; z < b.hi.z; z += step) {
            double y0 = -1e9, y1 = 1e9; bool miss = false; for (auto& k : b.planes) { double r = k.d - k.n.x * x - k.n.z * z; if (std::fabs(k.n.y) < 1e-7) { if (r < 0) miss = true; } else if (k.n.y > 0) y1 = min(y1, r / k.n.y); else y0 = max(y0, r / k.n.y); }
            if (miss || y1 - y0 < 0.03) continue; V3 p{x, y0, z}; bool held = solidAt({x, y0 - 0.05, z}); s.spots.push_back({p, y1 - y0, held, p, 0}); s.tall = max(s.tall, y1 - y0); if (held) { s.on++; on.push_back(p); }
        }
        s.rests = s.on > 0 && (s.on == (int)s.spots.size() || around(on, b.c, 0.01)); if (s.on == (int)s.spots.size()) return s;
        for (auto& p : s.spots) if (!p.on) {
            p.far = 1e9; for (auto& q : on) { double d = std::hypot(q.x - p.p.x, q.z - p.p.z); if (d < p.far) { p.far = d; p.to = q; } }
            if (wide && p.far > 0.1) for (double r = 0.1; r < min(p.far, 0.9); r += 0.1) { bool hit = false; for (int k = 0; k < 12 && !hit; k++) { V3 q{p.p.x + r * std::cos(k * 0.5236), p.p.y, p.p.z + r * std::sin(k * 0.5236)}; if (solidAt(q - V3{0, 0.05, 0}) && solidAt(q + V3{0, 0.06, 0})) { p.far = r; p.to = q; hit = true; } } if (hit) break; }
            s.far = max(s.far, p.far);
        }
        return s;
    }
    int grip(const Block& b) const {
        V3 way[5] = {fabric.one, fabric.two, fabric.one * -1, fabric.two * -1, fabric.bed}; int sides = 0;
        for (int k = 0; k < 5; k++) { int hit = 0; for (int q = -1; q <= 1; q++) { V3 o = b.c + (k < 4 ? way[(k + 1) % 4] : way[0]) * (q * 0.2 * b.size); if (inside(b.planes, o) > 0) o = b.c; double t = 0; while (t < 6 && inside(b.planes, o + way[k] * t) <= 0) t += 0.04; hit += solidAt(o + way[k] * (t + 0.05)); } sides += hit >= 2; }
        return sides;
    }
    vector<uint32_t> face(double most) const { vector<uint32_t> order; for (size_t i = 0; i < blocks.size(); i++) if (blocks[i].state && blocks[i].size < most && pressure(blocks[i].c) > -2.8) order.push_back(i); std::sort(order.begin(), order.end(), [&](uint32_t a, uint32_t b) { return blocks[a].c.y != blocks[b].c.y ? blocks[a].c.y < blocks[b].c.y : blocks[a].id < blocks[b].id; }); return order; }
    static double free_(double tall) { return clampd(0.28 * tall, 0.06, 0.40); }
    size_t trim(int turn) {
        size_t cuts = 0; V3 way[4] = {fabric.one, fabric.two, fabric.one * -1, fabric.two * -1};
        for (uint32_t i : face(6.0)) {
            if (!blocks[i].state || firm(blocks[i].c)) continue; Stance s = stance(blocks[i]); double most = free_(s.tall); if (s.far <= most + 0.05) continue;
            Block b = blocks[i]; Rng r(stir(b.id, 2100 + turn)); bool gone = s.on == 0 && s.far > 1.2 * most + 0.1; cuts++;
            if (!gone) {
                Poly body = Poly::box(b.lo - V3{.05, .05, .05}, b.hi + V3{.05, .05, .05}); for (auto& k : b.planes) body.clip(k); if (body.empty()) continue; double spare = r.range(0.10, 0.95), had = b.vol; vector<Block> off;
                for (int k = 0; k < 4; k++) {
                    V3 w = unit(way[k] + way[(k + 1) % 4] * r.range(-0.22, 0.22) + fabric.bed * r.range(0.0, 0.34)); double d = 1e9; for (auto& p : s.spots) if (!p.on && p.far > most) { V3 o = p.p - p.to; o.y = 0; int pick = 0; double far = -1e9; for (int q = 0; q < 4; q++) if (dot(o, way[q]) > far) { far = dot(o, way[q]); pick = q; } if (pick == k) d = min(d, dot(w, p.to) + spare * most * 0.8); }
                    if (d > 1e8) continue; Poly in = body, out = body; bool x = in.clip({w, d, 3}), y = out.clip({w * -1, -d, 3}); if (!x) { gone = true; break; } if (!y) continue; V3 c, p, q; double v; out.measure(c, v); if (v > 1e-6) { out.bounds(p, q); off.push_back({out.planes, c, p, q, v, std::cbrt(v), 0, stir(b.id, 2200 + 8 * turn + k), 0}); } body = in;
                }
                if (!gone) { V3 c, p, q; double v; body.measure(c, v); body.bounds(p, q); if (v < 0.22 * had || v < 0.002) gone = true; else { b.planes = body.planes; b.c = c; b.lo = p; b.hi = q; b.vol = v; b.size = std::cbrt(v); b.id = stir(b.id, 2300 + turn); blocks[i] = b; for (auto& o : off) { fallen.push_back(blocks.size()); lips.push_back({o.c, o.size}); join(o); } } }
            }
            if (gone) { blocks[i].state = 0; fallen.push_back(i); lips.push_back({blocks[i].c, blocks[i].size}); }
        }
        return cuts;
    }
    size_t drop() {
        size_t gone = 0; for (uint32_t i : face(6.0)) { Block& b = blocks[i]; if (firm(b.c)) continue; Stance s = stance(b, false); if (s.rests || (s.on && grip(b) >= 3) || (s.on == 0 && b.size < 0.7 && grip(b) >= 4)) continue; b.state = 0; fallen.push_back(i); gone++; } return gone;
    }
    void account() const {
        size_t all = 0, rests = 0, held = 0, loose = 0, out = 0; double worst = 0, share = 0; V3 at{}; vector<V3> bad;
        for (uint32_t i : face(8.0)) { const Block& b = blocks[i]; if (b.size < 0.3) continue; all++; Stance s = stance(b); if (s.far > free_(s.tall) + 0.10) { out++; if (s.far > worst && s.far < 1e8) { worst = s.far; at = unfold(b.c); } } if (s.rests) { rests++; continue; } if (firm(b.c) || (s.on && grip(b) >= 3) || grip(b) >= 4) { held++; continue; } loose++; bad.push_back(unfold(b.c)); }
        fprintf(stderr, "blocks over 30 cm %zu: %zu rest on three points, %zu held by neighbours, %zu loose; %zu stick out by more than a third of their height, most %.2f m at (%.1f, %.1f, %.1f)\n", all, rests, held, loose, out, worst, at.x, at.y, at.z); for (size_t i = 0; i < bad.size() && i < 6; i++) fprintf(stderr, "  loose at (%.1f, %.1f, %.1f)\n", bad[i].x, bad[i].y, bad[i].z);
    }

    void build() {
        if (len(wideHi - wideLo) < 1) { wideLo = lo; wideHi = hi; } double a = 1e9, b = -1e9; for (int i = 0; i < 8; i++) { double v = dot(fabric.bed, V3{i & 1 ? wideHi.x : wideLo.x, i & 2 ? wideHi.y : wideLo.y, i & 4 ? wideHi.z : wideLo.z}); a = min(a, v); b = max(b, v); }
        fabric.seed = seed; fabric.stack(a - 3, b + 3); fabric.sheets(wideLo, wideHi);
        Poly root = Poly::box(wideLo - V3{1, 1, 1}, wideHi + V3{1, 1, 1});
        split(root, 0, stir(seed, 5), blocks, joints);
        blockAt.build(lo - V3{1, 1, 1}, hi + V3{1, 1, 1}, 0.5, blocks.size(), [&](size_t i, V3& p, V3& q) { V3 e{reach, reach, reach}; p = blocks[i].lo - e; q = blocks[i].hi + e; });
        jointAt.build(lo - V3{1, 1, 1}, hi + V3{1, 1, 1}, 0.5, joints.size(), [&](size_t i, V3& p, V3& q) {
            Joint& j = joints[i]; Poly t = Poly::box(j.lo - V3{.01, .01, .01}, j.hi + V3{.01, .01, .01}); for (auto& k : j.within) t.clip(k);
            double w = j.gap + 0.03; t.clip({j.k.n, j.k.d + w, 0}); t.clip({j.k.n * -1, -(j.k.d - w), 0});
            if (t.empty()) { p = {1, 1, 1}; q = {0, 0, 0}; return; } t.bounds(p, q); });
        size_t kept = 0; for (auto& b : blocks) if (!b.state && b.size < 1.6 && firm(b.c)) { b.state = 1; kept++; }
        hold(); chip(); index(); size_t cut = 0, gone = 0; int turn = 0; for (; turn < 9; turn++) { size_t a = trim(turn), b = drop(); index(); cut += a; gone += b; if (a + b < 3) break; }
        fprintf(stderr, "kept whole under walls %zu, long overhangs cut back %zu, loose blocks dropped %zu, turns %d\n", kept, cut, gone, turn + 1); size_t tall = stand(); if (tall) { index(); for (int k = 0; k < 3; k++) { size_t a = trim(turn + 1 + k), b = drop(); index(); if (a + b < 3) break; } stand(); index(); } account(); settle();
    }
    size_t stand() {
        const double cell = 0.14, wide = 1.15, high = 1.0; const int W = int((hi.x - lo.x + 2) / cell) + 1, H = int((hi.z - lo.z + 2) / cell) + 1, R = (int)std::lround(wide / cell / 2); const double x0 = lo.x - 1, z0 = lo.z - 1; size_t gone = 0, first = 0; double most = 0; V3 at{};
        for (int turn = 0; turn < 8; turn++) {
            vector<float> top((size_t)W * H, -99); vector<int> own(top.size(), -1);
            parallel(H, [&](size_t from, size_t to) { for (size_t i = 0; i < blocks.size(); i++) { const Block& b = blocks[i]; if (!b.state) continue; int i0 = max(0, (int)std::ceil((b.lo.x - x0) / cell - 0.5)), i1 = min(W - 1, (int)std::floor((b.hi.x - x0) / cell - 0.5)), j0 = max((int)from, (int)std::ceil((b.lo.z - z0) / cell - 0.5)), j1 = min((int)to - 1, (int)std::floor((b.hi.z - z0) / cell - 0.5));
                for (int j = j0; j <= j1; j++) for (int k = i0; k <= i1; k++) { size_t c = (size_t)j * W + k; if (b.hi.y <= top[c]) continue; double x = x0 + (k + 0.5) * cell, z = z0 + (j + 0.5) * cell, up = b.hi.y, down = b.lo.y; for (auto& f : b.planes) { double r = f.d - f.n.x * x - f.n.z * z; if (f.n.y > 1e-6) up = min(up, r / f.n.y); else if (f.n.y < -1e-6) down = max(down, r / f.n.y); else if (r < 0) { up = down - 1; break; } } while (up > down && up > top[c] && cutAway(unfold({x, up - 0.05, z})) > 0) up -= 0.25; if (up > down && up > top[c]) { top[c] = up; own[c] = (int)i; } } } });
            auto pass = [&](const vector<float>& v, int dx, int dz, bool low) { vector<float> w(v.size()); parallel(H, [&](size_t a, size_t e) { for (size_t j = a; j < e; j++) for (int i = 0; i < W; i++) { float b = v[j * W + i]; for (int q = -R; q <= R; q++) { int I = i + q * dx, J = (int)j + q * dz; if (I < 0 || J < 0 || I >= W || J >= H) continue; float t = v[(size_t)J * W + I]; if (t < -90) continue; b = low ? min(b, t) : max(b, t); } w[j * W + i] = b; } }); return w; };
            auto open = pass(pass(pass(pass(top, 1, 0, true), 0, 1, true), 1, 0, false), 0, 1, false); vector<uint8_t> seen(top.size(), 0); std::map<int, std::pair<int, int>> count; for (size_t c = 0; c < own.size(); c++) if (own[c] >= 0) { auto& q = count[own[c]]; q.second++; q.first += top[c] - open[c] > high; }
            std::map<int, uint8_t> out; for (size_t b = 0; b < top.size(); b++) { if (seen[b] || own[b] < 0 || !(top[b] - open[b] > high)) continue; vector<size_t> q{b}; seen[b] = 1; double most_ = 0; for (size_t i = 0; i < q.size(); i++) { int x = q[i] % W, z = q[i] / W; most_ = max(most_, (double)top[q[i]] - open[q[i]]); for (int dz = -1; dz <= 1; dz++) for (int dx = -1; dx <= 1; dx++) { int X = x + dx, Z = z + dz; if (X < 0 || Z < 0 || X >= W || Z >= H) continue; size_t c = (size_t)Z * W + X; if (!seen[c] && own[c] >= 0 && top[c] - open[c] > high) { seen[c] = 1; q.push_back(c); } } }
                if (q.size() * cell * cell < 0.16) continue; for (size_t c : q) { const Block& k = blocks[own[c]]; auto n = count[own[c]]; if (k.size < 3 && !firm(k.c) && n.first * 2 > n.second && k.c.y > open[c] - 0.1) out[own[c]] = 1; } if (turn == 0) { first++; if (most_ > most) { most = most_; at = unfold({x0 + (b % W + 0.5) * cell, top[b], z0 + (b / W + 0.5) * cell}); } } }
            if (out.empty()) break; for (auto& q : out) { blocks[q.first].state = 0; fallen.push_back(q.first); gone++; }
        }
        fprintf(stderr, "standing pieces narrower than %.2f m and over %.1f m tall %zu, tallest %.1f m at (%.1f, %.1f, %.1f); blocks taken down %zu\n", wide, high, first, most, at.x, at.y, at.z, gone); return gone;
    }
    V3 back(V3 q) const { V3 p = unfold(q); for (int i = 0; i < 4; i++) p = p - (warp(p) - q); return p; }
    int bond(const Block& b) const {
        Poly body = Poly::box(b.lo - V3{.05, .05, .05}, b.hi + V3{.05, .05, .05}); for (auto& k : b.planes) body.clip(k); if (body.empty()) return 2;
        const double step = clampd(b.size / 7, 0.06, 0.12); double all = 0; vector<V3> on;
        for (auto& f : body.faces) {
            if (f.size() < 3) continue; V3 n{0, 0, 0}; for (size_t i = 1; i + 1 < f.size(); i++) n = n + cross(f[i] - f[0], f[i + 1] - f[0]); double big = len(n); if (big < 1e-6) continue; n = n * (1 / big); if (dot(n, f[0] - b.c) < 0) n = n * -1; V3 u = unit(f[1] - f[0]), w = cross(n, u);
            double u0 = 1e9, u1 = -1e9, w0 = 1e9, w1 = -1e9; for (auto& p : f) { double a = dot(p - f[0], u), c = dot(p - f[0], w); u0 = min(u0, a); u1 = max(u1, a); w0 = min(w0, c); w1 = max(w1, c); } double sum = 0;
            for (double a = u0 + 0.5 * step; a < u1; a += step) for (double c = w0 + 0.5 * step; c < w1; c += step) { V3 q = f[0] + u * a + w * c; if (inside(b.planes, q - n * 0.004) > 1e-6 || !solidAt(q + n * 0.05)) continue; if (field(q, back(q)) > -0.012) continue; sum += step * step; if (n.y < -0.25) on.push_back(q); }
            if (sum > 0.06) return 2; all += sum;
        }
        return all > 0.11 ? 2 : around(on, b.c, 0.01) ? 1 : 0;
    }
    void settle() {
        size_t first = 0, last = 0; for (int turn = 0; turn < 3; turn++) {
            auto order = face(1.8); vector<uint8_t> bad(order.size(), 0); parallel(order.size(), [&](size_t a, size_t e) { for (; a < e; a++) { const Block& b = blocks[order[a]]; if (b.size < 0.16 || firm(b.c)) continue; bad[a] = bond(b) == 0; } });
            size_t n = 0; for (size_t a = 0; a < order.size(); a++) if (bad[a]) { n++; Block& b = blocks[order[a]]; if (turn == 0 && b.size > 0.3) { uint32_t id = calm.size(); double r = 0.5 * len(b.hi - b.lo) + 0.08; calm.push_back({b.c, r}); for (double x = std::floor((b.c.x - r) * 2) / 2; x <= b.c.x + r; x += 0.5) for (double y = std::floor((b.c.y - r) * 2) / 2; y <= b.c.y + r; y += 0.5) for (double z = std::floor((b.c.z - r) * 2) / 2; z <= b.c.z + r; z += 0.5) still[cellKey({x + 0.25, y + 0.25, z + 0.25})].push_back(id); } else { b.state = 0; fallen.push_back(order[a]); last++; } }
            if (turn == 0) first = n; if (!n) break;
        }
        fprintf(stderr, "held only by thin necks %zu: cracks closed round %zu, taken out %zu\n", first, calm.size(), last);
    }

    void chip() {
        size_t count = blocks.size(); V3 way[5] = {fabric.one, fabric.two, fabric.one * -1, fabric.two * -1, fabric.bed}; vector<Block> more; vector<uint8_t> drop(count, 0); std::mutex lock;
        vector<std::pair<uint32_t, Block>> new_; parallel(count, [&](size_t from, size_t to) { vector<Block> mine; vector<std::pair<uint32_t, Block>> own; for (size_t i = from; i < to; i++) {
            const Block& b = blocks[i]; if (!b.state || b.size < 0.28 || std::fabs(pressure(b.c)) > 2.0 || firm(b.c)) continue; bool open[5]; int bare = 0;
            for (int k = 0; k < 5; k++) { double t = 0; while (t < 6 && inside(b.planes, b.c + way[k] * t) <= 0) t += 0.04; int hit = 0; for (int q = 0; q < 3; q++) { V3 w = b.c + way[k] * (t + 0.07) + way[(k + 1) % 4] * ((q - 1) * 0.22 * b.size); int j = blockIndex(w); hit += j < 0 ? pressure(w) > 0 : !blocks[j].state; } open[k] = hit >= 2; bare += k < 4 && open[k]; }
            Rng r(stir(b.id, 1300)); double close = foot(b.c); if (bare >= 3 && b.size < 2.0 + close && r.u() < mix(bare == 4 ? 0.8 : 0.45, 0.98, close)) { drop[i] = 1; continue; }
            Poly body = Poly::box(b.lo - V3{.05, .05, .05}, b.hi + V3{.05, .05, .05}); for (auto& k : b.planes) body.clip(k); if (body.empty()) continue; double much = clampd(0.74 + 0.9 * noise(b.c * (1 / 3.7), (uint32_t)seed + 81), 0.2, 0.97); int n = 0;
            auto cut = [&](V3 dir, double depth) { double s0, s1; V3 w = unit(dir + r.sphere() * 0.22); body.span(w, s0, s1); depth = min(depth, 0.3 * (s1 - s0)); Plane k{w, s1 - depth, 3}; Poly in = body, out = body; if (!in.clip(k) || !out.clip({w * -1, -k.d, 3})) return; V3 c, p, q; double v; out.measure(c, v); if (v < 1e-6) return; out.bounds(p, q); mine.push_back({out.planes, c, p, q, v, std::cbrt(v), 0, stir(b.id, 1400 + n++), 0}); body = in; };
            for (int k = 0; k < 4; k++) if (open[k] && open[(k + 1) % 4] && r.u() < much) { double tall = clampd(r.logn(0.19, 0.75), 0.05, 0.75) * clampd(b.size / 0.8, 0.5, 1.5); cut(way[k] * r.range(0.35, 1) + way[(k + 1) % 4] * r.range(0.35, 1) + fabric.bed * r.range(-0.35, 0.55), tall); }
            if (open[4]) for (int k = 0; k < 4; k++) if (open[k] && r.u() < 0.6 * much) cut(way[k] * r.range(0.4, 1) + fabric.bed * r.range(0.4, 1), clampd(r.logn(0.10, 0.6), 0.04, 0.3));
            if (n) { Block c = b; c.planes = body.planes; body.measure(c.c, c.vol); body.bounds(c.lo, c.hi); own.push_back({(uint32_t)i, c}); }
        } std::lock_guard<std::mutex> g(lock); more.insert(more.end(), mine.begin(), mine.end()); new_.insert(new_.end(), own.begin(), own.end()); });
        for (auto& q : new_) blocks[q.first] = q.second;
        for (size_t i = 0; i < count; i++) if (drop[i]) { blocks[i].state = 0; fallen.push_back(i); }
        std::sort(more.begin(), more.end(), [](const Block& a, const Block& b) { return a.id < b.id; }); blocks.insert(blocks.end(), more.begin(), more.end());
    }

    void hold() {
        vector<uint32_t> order; for (size_t i = 0; i < blocks.size(); i++) if (blocks[i].state && blocks[i].size < 4.5 && pressure(blocks[i].c) > -2.6) order.push_back(i);
        std::sort(order.begin(), order.end(), [&](uint32_t a, uint32_t b) { return blocks[a].c.y < blocks[b].c.y; });
        for (int turn = 0; turn < 8; turn++) {
            size_t gone = 0;
            for (uint32_t i : order) {
                Block& b = blocks[i]; if (!b.state || firm(b.c)) continue;
                Rng r(stir(b.id, 900)); int under = 0, sides = 0, n = 14, solidSide = 0; bool heart = false;
                for (int k = 0; k < n; k++) {
                    V3 p = k == 0 ? b.c : V3{r.range(b.lo.x, b.hi.x), b.c.y, r.range(b.lo.z, b.hi.z)};
                    if (inside(b.planes, p) > 0) { n--; k--; if (n < 4) break; continue; }
                    double t = 0; while (t < 4 && inside(b.planes, p - V3{0, t, 0}) <= 0) t += 0.04;
                    int j = blockIndex(p - V3{0, t + 0.05, 0}); bool s = j < 0 ? pressure(p - V3{0, t + 0.05, 0}) < 0 : blocks[j].state; under += s; if (k == 0) heart = s;
                }
                for (int k = 0; k < 16; k++) { double g = k * 0.3927; V3 d{std::cos(g), k % 3 ? 0.0 : 0.35, std::sin(g)}; double t = 0; while (t < 4 && inside(b.planes, b.c + d * t) <= 0) t += 0.05; V3 w = b.c + d * (t + 0.05); int j = blockIndex(w); sides++; solidSide += j < 0 ? pressure(w) < 0 : blocks[j].state; }
                double f = n > 0 ? double(under) / n : 1, grip = double(solidSide) / sides;
                double bond = r.u();
                bool loose = (!heart && f < 0.55 && grip < 0.45 + 0.4 * bond) || (f < 0.2 && grip < 0.85 && bond < 0.85) || (b.size > 0.9 && f < 0.5 && !heart && grip < 0.75) || (grip < 0.22 && b.size < 0.9) || (grip < 0.35 && b.size < 0.35);
                if (loose) { b.state = 0; fallen.push_back(i); gone++; }
            }
            if (!gone) break;
        }
    }

    double solid(V3 q) const {
        auto k = blockAt.near(q); int home = -1; double open = reach, full = reach;
        for (auto i = k.first; i != k.second; i++) {
            const Block& b = blocks[*i]; double& best = b.state ? full : open; double add = b.state ? b.inset : 0;
            double far = max(max(max(b.lo.x - q.x, q.x - b.hi.x), max(b.lo.y - q.y, q.y - b.hi.y)), max(b.lo.z - q.z, q.z - b.hi.z));
            if (far > max(best, 0.0)) continue;
            double s = inside(b.planes, q, max(best, 0.0));
            if (s <= 0 && home < 0) home = *i;
            best = min(best, s + add);
        }
        if (home < 0 ? pressure(q) > 0 : !blocks[home].state) return max(0.0, full);
        return -max(0.0, open) + (home < 0 ? 0 : blocks[home].inset);
    }
    double groove(double w, double s, double depth, double deep) const { if (w < 0.42 * fine) return -1; w = max(w, 1.45 * fine); return 0.5 * w * clampd(1.15 - depth / deep, 0, 1) - s; }
    double cracks(V3 q, V3 p, double depth) const {
        auto k = jointAt.near(q); double best = -1; uint32_t u = (uint32_t)seed;
        for (auto i = k.first; i != k.second; i++) {
            const Joint& j = joints[*i]; double s = side(j.k, q); if (std::fabs(s) > max(j.gap, fine) + 0.03 || inside(j.within, q) > 0.004) continue;
            double along = 0.3 * noise(p * (1 / (0.35 + 3 * j.gap)), j.seed) + noise(p * (1 / 2.6), j.seed + 5);
            best = max(best, groove(j.gap * clampd(1.0 + 1.5 * (along - j.fade - 0.15), 0, 1.9), std::fabs(s), depth, j.depth));
        }
        double v = dot(fabric.bed, q) - fabric.slip(q); int b = fabric.bedAt(v);
        for (int i = max(0, b); i <= b + 1 && i < (int)fabric.at.size(); i++) if (fabric.strength[i] > 0.5 && fabric.local(i, q) > 0.5) { double s = std::fabs(v - fabric.at[i]); if (s > 0.12) continue; double g = 0.014 + 0.034 * min(1.0, fabric.strength[i] - 0.5), along = (fabric.strength[i] > 0.85 ? -0.08 + noise(p * (1 / 5.0), u + 700 + i) : -0.34 + noise(p * (1 / 2.6), u + 700 + i)) + 0.25 * noise(p * (1 / 0.7), u + 900 + i); best = max(best, groove(g * clampd(1.0 + 2.2 * along, 0, 2.3), s, depth, 0.09 + 3.6 * g)); }
        for (int t = 0; t < 2; t++) { const auto& all = fabric.strong[t]; double here = dot(t ? fabric.two : fabric.one, q); for (size_t z = std::lower_bound(all.begin(), all.end(), here - 3, [&](int a, double v) { return fabric.sheet[t][a].at < v; }) - all.begin(); z < all.size() && fabric.sheet[t][all[z]].at < here + 3; z++) { int i = all[z]; const Fabric::Sheet& l = fabric.sheet[t][i]; const auto f = fabric.plane(t, i, q); double s = std::fabs(dot(f.first, q) - f.second); if (s > 0.14 || !fabric.exists(t, i, q)) continue; double g = 0.020 + 0.18 * (l.strength - 0.79), along = noise(p * (1 / 5.0), u + 1100 + 50 * t + i) + 0.25 * noise(p * (1 / 0.6), u + 1300 + 50 * t + i); best = max(best, groove(g * clampd(1.05 + 2.0 * along, 0, 2.3), s, depth, 0.13 + 3.6 * g)); } }
        if (best > -0.3 && !calm.empty()) { auto l = still.find(cellKey(q)); if (l != still.end()) for (uint32_t i : l->second) best = min(best, 0.10 - 0.5 * smooth(1.0, 0.8, len(q - calm[i].first) / calm[i].second)); }
        return best;
    }
    double rough(V3 p, V3 q) const {
        uint32_t s = (uint32_t)seed; double close = beside(p), patch = max(max(0.22, 0.8 * close), smooth(-0.25, 0.35, noise(p * (1 / 2.1), s + 51)));
        V3 f{dot(fabric.one, q), dot(fabric.bed, q), dot(fabric.two, q)};
        double a = flakes(V3{f.x / 0.95, f.y / 0.62, f.z / 0.95}, s + 53) * 0.10 * (0.25 + 0.75 * patch) + flakes(V3{f.x / 0.42, f.y / 0.33, f.z / 0.42}, s + 56) * (0.026 + 0.034 * close) * patch;
        double b = patch > 0.3 ? flakes(V3{f.x / 0.27, f.y / 0.19, f.z / 0.27}, s + 54) * 0.014 * patch : 0;
        double c = fbm(V3{f.x / 0.8, f.y / 0.45, f.z / 0.8}, 3, s + 55, 0.5) * 0.009;
        int bedNow = fabric.bedOf(q); double soft = bedNow >= 0 ? fabric.soft[bedNow] : 0;
        double etch = soft * 0.07 * clampd(0.6 + noise(p * (1 / 0.9), s + 58), 0, 1.4);
        double keep = 1 - 0.75 * close, set = noise(V3{q.x / 4.7, 5.3 * bedNow, q.z / 4.7}, s + 63) + 0.35 * noise(V3{q.x / 1.3, 5.3 * bedNow, q.z / 1.3}, s + 64); etch += keep * (0.17 * smooth(0.05, 0.75, set) + 0.17 * smooth(0.25, 0.7, soft) * smooth(-0.3, 0.3, noise(V3{q.x / 3.3, 2.9 * bedNow, q.z / 3.3}, s + 65)));
        double seam = noise(V3{f.x * 0.4, f.y / 0.17, f.z * 0.4}, s + 59); etch += 0.014 * max(0.0, seam) * (0.4 + soft);
        double broken = max(0.9 * close, smooth(-0.12, 0.30, noise(p * (1 / 1.7), s + 60))), e = broken > 0.02 ? max(0.0, 0.32 + facets(V3{f.x / 0.58, f.y / 0.42, f.z / 0.58}, s + 61, 0.9)) * 0.062 * broken : 0;
        double worn = smooth(-0.30, 0.10, noise(p * (1 / 5.5), s + 71)), far = getenv("CRAG_OLDFOOT") ? (firm(p) ? 0 : 1 - 0.8 * close) : open(p) * (1 - 0.8 * close), lean = 0.35 * noise(p * (1 / 1.1), s + 72);
        double scar = worn * far > 0.02 ? (min(1.0, flakes(V3{f.x / 1.9 + lean, f.y / 1.15 + 0.4 * lean, f.z / 1.7 - lean}, s + 73)) * 0.24 + min(1.0, flakes(V3{f.x / 0.8 - lean, f.y / 0.36, f.z / 0.7 + lean}, s + 74)) * 0.11) * worn * far : 0;
        return a + b + c + etch + e + scar;
    }
    double at(V3 p) const { return field(warp(p), p); }
    double field(V3 q, V3 p) const {
        double d = solid(q);
        if (d > 0.27 || d < -0.42) return d;
        double depth = max(0.0, -d); if (d > -0.41) d += rough(p, q) * smooth(-0.41, -0.30, d);
        return max(d, cracks(q, p, depth));
    }
};

struct Volume {
    V3 lo; double s = 0.08; int nx = 0, ny = 0, nz = 0; vector<float> f;
    void fill(V3 a, V3 b, double step, const std::function<double(V3)>& field) {
        lo = a; s = step; nx = (int)std::ceil((b.x - a.x) / s) + 1; ny = (int)std::ceil((b.y - a.y) / s) + 1; nz = (int)std::ceil((b.z - a.z) / s) + 1; f.resize((size_t)nx * ny * nz);
        parallel(f.size(), [&](size_t i, size_t e) { for (; i < e; i++) f[i] = (float)field(lo + V3{double(i % nx), double(i / nx % ny), double(i / nx / ny)} * s); });
    }
    double at(V3 p, V3* g = nullptr) const {
        double x = clampd((p.x - lo.x) / s, 0, nx - 1.001), y = clampd((p.y - lo.y) / s, 0, ny - 1.001), z = clampd((p.z - lo.z) / s, 0, nz - 1.001); int i = (int)x, j = (int)y, k = (int)z; x -= i; y -= j; z -= k;
        const float* q = &f[((size_t)k * ny + j) * nx + i]; size_t u = nx, w = (size_t)nx * ny;
        double a = mix(q[0], q[1], x), b = mix(q[u], q[u + 1], x), c = mix(q[w], q[w + 1], x), d = mix(q[w + u], q[w + u + 1], x);
        if (g) { *g = V3{mix(mix(q[1] - q[0], q[u + 1] - q[u], y), mix(q[w + 1] - q[w], q[w + u + 1] - q[w + u], y), z), mix(b - a, d - c, z), mix(c - a, d - b, y)} * (1 / s); }
        return mix(mix(a, b, y), mix(c, d, y), z);
    }
};

struct Cover {
    double x0, z0, s, cap = 0.6; int nx, nz; vector<float> top, soil, gap, peak;
    void spread() {
        peak.assign(soil.size(), -1e9f); { vector<float> a(soil.size()); for (size_t i = 0; i < a.size(); i++) a[i] = top[i] + soil[i]; for (int j = 0; j < nz; j++) for (int i = 0; i < nx; i++) { float t = -1e9f; for (int o = max(0, i - 6); o <= min(nx - 1, i + 6); o++) t = max(t, a[(size_t)j * nx + o]); peak[(size_t)j * nx + i] = t; } a = peak; for (int j = 0; j < nz; j++) for (int i = 0; i < nx; i++) { float t = -1e9f; for (int o = max(0, j - 6); o <= min(nz - 1, j + 6); o++) t = max(t, a[(size_t)o * nx + i]); peak[(size_t)j * nx + i] = t; } }
        gap.assign(soil.size(), 9.f); for (size_t i = 0; i < soil.size(); i++) if (soil[i] > 0.015f) gap[i] = 0;
        auto pull = [&](size_t i, size_t n, float d) { if (gap[n] + d < gap[i]) gap[i] = gap[n] + d; }; float a = 1.f, b = 1.4142f;
        for (int j = 0; j < nz; j++) for (int i = 0; i < nx; i++) { size_t k = (size_t)j * nx + i; if (i) pull(k, k - 1, a); if (j) { pull(k, k - nx, a); if (i) pull(k, k - nx - 1, b); if (i + 1 < nx) pull(k, k - nx + 1, b); } }
        for (int j = nz - 1; j >= 0; j--) for (int i = nx - 1; i >= 0; i--) { size_t k = (size_t)j * nx + i; if (i + 1 < nx) pull(k, k + 1, a); if (j + 1 < nz) { pull(k, k + nx, a); if (i) pull(k, k + nx - 1, b); if (i + 1 < nx) pull(k, k + nx + 1, b); } }
    }
    void drop(V3 lo, V3 hi, double step, const std::function<double(V3)>& field, const std::function<double(double, double)>& high = nullptr) {
        x0 = lo.x; z0 = lo.z; s = step; nx = (int)((hi.x - lo.x) / s) + 1; nz = (int)((hi.z - lo.z) / s) + 1; top.assign((size_t)nx * nz, 0); if (soil.size() != top.size()) soil.assign(top.size(), 0);
        parallel(top.size(), [&](size_t i, size_t e) { for (; i < e; i++) { double x = x0 + s * (i % nx), z = z0 + s * (i / nx), y = high ? high(x, z) : hi.y; while (y > lo.y) { double d = field({x, y, z}); if (d < 0.006) break; y -= max(0.02, d * 0.7); } top[i] = (float)y; } });
    }
    void settle(int turns, double tangent) {
        static const int dx[8] = {1, -1, 0, 0, 1, 1, -1, -1}, dz[8] = {0, 0, 1, -1, 1, -1, 1, -1}, back[8] = {1, 0, 3, 2, 7, 6, 5, 4}; vector<std::array<float, 8>> gives(soil.size()); vector<float> rest(soil.size()), slack(soil.size()); vector<uint8_t> busy(nz, 1), next(nz, 0);
        for (size_t k = 0; k < slack.size(); k++) { slack[k] = (float)(tangent * (0.85 + 0.3 * unitOf(stir(k)))); gives[k].fill(0.f); }
        for (int t = 0; t < turns; t++) {
            parallel(nz, [&](size_t from, size_t to) { for (int j = (int)from; j < (int)to; j++) { next[j] = 0; if (!busy[j]) { for (int i = 0; i < nx; i++) gives[(size_t)j * nx + i].fill(0.f); continue; } for (int i = 0; i < nx; i++) {
                size_t k = (size_t)j * nx + i; auto& out = gives[k]; out.fill(0.f); if (soil[k] <= 1e-4f) continue; double h = top[k] + soil[k], total = 0;
                for (int q = 0; q < 8; q++) { int a = i + dx[q], b = j + dz[q]; if (a < 0 || b < 0 || a >= nx || b >= nz) continue; size_t n = (size_t)b * nx + a; double e = h - top[n] - soil[n] - slack[k] * s * (q < 4 ? 1 : 1.4142); if (e > 0) { out[q] = (float)(e * 0.12); total += out[q]; } }
                if (total <= 0) continue; float f = (float)min(1.0, soil[k] / total); if (total * f > 2e-5) next[j] = 1; for (auto& g : out) g *= f;
            } } });
            parallel(nz, [&](size_t from, size_t to) { for (int j = (int)from; j < (int)to; j++) for (int i = 0; i < nx; i++) {
                size_t k = (size_t)j * nx + i; float v = soil[k]; for (int q = 0; q < 8; q++) { v -= gives[k][q]; int a = i + dx[q], b = j + dz[q]; if (a >= 0 && b >= 0 && a < nx && b < nz) v += gives[(size_t)b * nx + a][back[q]]; } rest[k] = max(0.f, v);
            } });
            soil.swap(rest); bool any = false; for (int j = 0; j < nz; j++) { busy[j] = next[j] || (j && next[j - 1]) || (j + 1 < nz && next[j + 1]); any |= busy[j]; } if (!any) break;
        }
    }
    size_t level(const std::function<double(double, double)>& roof, const std::function<bool(double, double)>& let) {
        size_t n = soil.size(), done = 0; vector<float> h(n), w(n, 1e9f); vector<uint8_t> free(n); parallel(n, [&](size_t a, size_t b) { for (size_t k = a; k < b; k++) { double x = x0 + s * (k % nx), z = z0 + s * (k / nx); h[k] = top[k] + soil[k]; free[k] = let(x, z); } });
        std::priority_queue<std::pair<float, uint32_t>, vector<std::pair<float, uint32_t>>, std::greater<>> q; for (size_t k = 0; k < n; k++) { int i = k % nx, j = k / nx; if (free[k] || !i || !j || i == nx - 1 || j == nz - 1) { w[k] = h[k]; q.push({h[k], (uint32_t)k}); } }
        while (!q.empty()) { auto [y, k] = q.top(); q.pop(); if (y > w[k]) continue; int i = k % nx, j = k / nx; for (int b = -1; b <= 1; b++) for (int a = -1; a <= 1; a++) { if ((!a && !b) || i + a < 0 || j + b < 0 || i + a >= nx || j + b >= nz) continue; size_t m = (size_t)(j + b) * nx + i + a; double x = x0 + s * (i + a), z = z0 + s * (j + b), tilt = 0.055 + 0.05 * noise(V3{x / 1.4, 5, z / 1.4}, 141); float up = max(h[m], (float)(y + max(0.004, tilt) * s * (a && b ? 1.414 : 1))); if (up < w[m] - 1e-5f) { w[m] = up; q.push({up, (uint32_t)m}); } } }
        vector<uint8_t> seen(n, 0); vector<uint32_t> set; for (size_t k = 0; k < n; k++) { if (seen[k] || w[k] - h[k] < 0.02) continue; set.assign(1, (uint32_t)k); seen[k] = 1; float deep = 0; for (size_t a = 0; a < set.size(); a++) { uint32_t c = set[a]; deep = max(deep, w[c] - h[c]); int i = c % nx, j = c / nx; for (int d : {-1, 1, -nx, nx}) { if ((d == -1 && !i) || (d == 1 && i == nx - 1) || (d == -nx && !j) || (d == nx && j == nz - 1)) continue; uint32_t m = c + d; if (!seen[m] && w[m] - h[m] >= 0.02) { seen[m] = 1; set.push_back(m); } } }
            if (deep < 0.10 || set.size() * s * s < 1.5) continue; done++; for (uint32_t c : set) { double g = roof(x0 + s * (c % nx), z0 + s * (c / nx)); soil[c] += (float)max(0.0, min((double)w[c], g) - h[c]); } }
        return done;
    }
    void hem(double drop, double rate) {
        vector<float> d(soil.size(), 99.f); for (int j = 0; j < nz; j++) for (int i = 0; i < nx; i++) { size_t k = (size_t)j * nx + i; for (int b = max(0, j - 1); b <= min(nz - 1, j + 1); b++) for (int a = max(0, i - 1); a <= min(nx - 1, i + 1); a++) { size_t n = (size_t)b * nx + a; if (top[n] + soil[n] < top[k] - drop) d[k] = 0; } }
        auto pull = [&](size_t i, size_t n, float w) { if (d[n] + w < d[i]) d[i] = d[n] + w; };
        for (int j = 1; j < nz; j++) for (int i = 1; i + 1 < nx; i++) { size_t k = (size_t)j * nx + i; pull(k, k - 1, 1); pull(k, k - nx, 1); pull(k, k - nx - 1, 1.4142f); pull(k, k - nx + 1, 1.4142f); }
        for (int j = nz - 2; j >= 0; j--) for (int i = nx - 2; i > 0; i--) { size_t k = (size_t)j * nx + i; pull(k, k + 1, 1); pull(k, k + nx, 1); pull(k, k + nx + 1, 1.4142f); pull(k, k + nx - 1, 1.4142f); }
        for (size_t k = 0; k < soil.size(); k++) soil[k] = min(soil[k], (float)(d[k] * s * rate));
    }
    double field(V3 p, bool* real = nullptr) const {
        if (real) *real = false;
        double u = (p.x - x0) / s, v = (p.z - z0) / s; int i = (int)std::floor(u), j = (int)std::floor(v); if (i < 0 || j < 0 || i >= nx - 1 || j >= nz - 1) return 1; u -= i; v -= j;
        double w[4] = {(1 - u) * (1 - v), u * (1 - v), (1 - u) * v, u * v}, sum = 0, y = 0, deep = 0, best = -1e9;
        size_t k[4] = {(size_t)j * nx + i, (size_t)j * nx + i + 1, (size_t)(j + 1) * nx + i, (size_t)(j + 1) * nx + i + 1};
        float near = min(min(gap[k[0]], gap[k[1]]), min(gap[k[2]], gap[k[3]])); if (near > 0.5f) { double gap_ = 1e9; int r = (int)std::ceil(near) + 1; if (r > 4) return max(0.03, (near - 1.0) * s * 0.9); for (int b = max(0, j - r); b <= min(nz - 1, j + 1 + r); b++) for (int a = max(0, i - r); a <= min(nx - 1, i + 1 + r); a++) { size_t n = (size_t)b * nx + a; if (soil[n] > 0.015f) { double y0 = top[n] - 0.05, y1 = top[n] + soil[n]; gap_ = min(gap_, max(p.y - y1, y0 - p.y)); } } return max(max(0.03, (near - 1.0) * s * 0.9), min(cap, 0.7 * gap_)); }
        for (int q = 0; q < 4; q++) if (soil[k[q]] > 0.045f) { double h = top[k[q]] + soil[k[q]]; if (std::fabs(h - p.y) < std::fabs(best - p.y)) best = h; }
        for (int q = 0; q < 4; q++) if (soil[k[q]] > 0.045f) { double h = top[k[q]] + soil[k[q]]; if (std::fabs(h - best) > 0.35) continue; sum += w[q]; y += w[q] * h; deep += w[q] * soil[k[q]]; }
        if (sum < 0.02) { double gap_ = 1e9; for (int q = 0; q < 4; q++) gap_ = min(gap_, std::fabs(p.y - top[k[q]] - soil[k[q]])); return min(cap, max(0.03, 0.7 * gap_)); } y /= sum; deep /= sum; y -= (1 - sum) * 0.12;
        if (real) *real = sum > 0.5;
        double d = max(max((p.y - y) * 0.82, y - deep - 0.05 - p.y), (0.55 - sum) * s * 1.1); return p.y < peak[k[0]] + 0.6 ? min(d, cap) : d;
    }
};

struct Body { vector<Plane> k; vector<V3> v; V3 at; double m[9]; double size, reach, wear; uint32_t seed; bool sure = false;
    V3 out(V3 q) const { return {m[0] * q.x + m[1] * q.y + m[2] * q.z, m[3] * q.x + m[4] * q.y + m[5] * q.z, m[6] * q.x + m[7] * q.y + m[8] * q.z}; }
    V3 in(V3 p) const { p = p - at; return {m[0] * p.x + m[3] * p.y + m[6] * p.z, m[1] * p.x + m[4] * p.y + m[7] * p.z, m[2] * p.x + m[5] * p.y + m[8] * p.z}; }
    void spin(V3 w) { double a = len(w); if (a < 1e-9) return; V3 u = w * (1 / a); double c = std::cos(a), s = std::sin(a), t = 1 - c; double r[9] = {t * u.x * u.x + c, t * u.x * u.y - s * u.z, t * u.x * u.z + s * u.y, t * u.x * u.y + s * u.z, t * u.y * u.y + c, t * u.y * u.z - s * u.x, t * u.x * u.z - s * u.y, t * u.y * u.z + s * u.x, t * u.z * u.z + c}, n[9]; for (int i = 0; i < 3; i++) for (int j = 0; j < 3; j++) n[3 * i + j] = r[3 * i] * m[j] + r[3 * i + 1] * m[3 + j] + r[3 * i + 2] * m[6 + j]; for (int i = 0; i < 9; i++) m[i] = n[i]; }
    double field(V3 p) const {
        if (len(p - at) > reach + 0.5) return len(p - at) - reach; V3 q = in(p); double d = inside(k, q); if (d > 0.3) return d; double z = clampd(size, 0.1, 1.2);
        return d + facets(q * (1 / (0.42 * z)), seed, 0.6) * 0.045 * z + fbm(q * (1 / (0.35 * z)), 3, seed + 9) * 0.05 * z;
    }
};

struct Pile {
    vector<Body> bodies; std::unordered_map<uint64_t, vector<uint32_t>> cells; double cell = 0.5, slackness = 0.12; V3 gravity{0, -9.8, 0};
    static uint64_t key(int x, int y, int z) { return ((uint64_t)(x + 100000) << 42) ^ ((uint64_t)(y + 100000) << 21) ^ (uint64_t)(z + 100000); }
    void index(uint32_t i) { const Body& b = bodies[i]; double r = b.reach + slackness; for (int x = (int)std::floor((b.at.x - r) / cell); x <= (int)std::floor((b.at.x + r) / cell); x++) for (int y = (int)std::floor((b.at.y - r) / cell); y <= (int)std::floor((b.at.y + r) / cell); y++) for (int z = (int)std::floor((b.at.z - r) / cell); z <= (int)std::floor((b.at.z + r) / cell); z++) cells[key(x, y, z)].push_back(i); }
    const vector<uint32_t>* near(V3 p) const { auto i = cells.find(key((int)std::floor(p.x / cell), (int)std::floor(p.y / cell), (int)std::floor(p.z / cell))); return i == cells.end() ? nullptr : &i->second; }
    double field(V3 p) const { double d = max(0.12, slackness); if (auto l = near(p)) for (uint32_t i : *l) d = min(d, bodies[i].field(p)); return d; }
    void reindex() { cells.clear(); for (size_t i = 0; i < bodies.size(); i++) index(i); }
    static Body make(const Poly& poly, V3 at, uint32_t seed, double wear) {
        Body b; V3 c; double v; poly.measure(c, v); b.at = at; b.size = std::cbrt(v); b.seed = seed; b.wear = wear; b.reach = 0; for (int i = 0; i < 9; i++) b.m[i] = i % 4 == 0;
        for (auto k : poly.planes) { k.d -= dot(k.n, c); b.k.push_back(k); }
        for (auto& f : poly.faces) { V3 m{}; for (auto& q : f) { V3 w = q - c; m = m + w; bool seen = false; for (auto& o : b.v) if (len(o - w) < 1e-4) seen = true; if (!seen) b.v.push_back(w); b.reach = max(b.reach, len(w)); } b.v.push_back(m * (1.0 / f.size())); }
        return b;
    }
    bool drop(Body b, V3 speed, V3 turn, const Volume& land, double time, double grip = 0.75) {
        double dt = 1 / 240.0, inertia = 0.36 * b.reach * b.reach, stiff = 2600; int quiet = 0; double lowY = land.lo.y + 0.3;
        for (int t = 0; t < time / dt; t++) {
            V3 force = gravity, twist{}; int touch = 0;
            auto push = [&](V3 p, V3 n, double deep) {
                V3 arm = p - b.at, vel = speed + cross(turn, arm); double vn = dot(vel, n), f = max(0.0, stiff * min(deep, 0.10) - 55 * vn); V3 vt = vel - n * vn; double l = len(vt); V3 total = n * f; if (l > 1e-6) total = total - vt * (min(grip * f, 45 * l) / l);
                total = total * (1.0 / 3); force = force + total; twist = twist + cross(arm, total) * (1 / inertia); touch++;
            };
            for (auto& q : b.v) {
                V3 p = b.at + b.out(q), n; double d = land.at(p, &n); if (d < 0) push(p, unit(n), -d);
                if (auto l = near(p)) for (uint32_t i : *l) { const Body& o = bodies[i]; V3 w = o.in(p); double m = -1e9; int pick = 0; for (size_t k = 0; k < o.k.size(); k++) { double e = side(o.k[k], w); if (e > m) { m = e; pick = k; } } if (m < 0) push(p, o.out(o.k[pick].n), -m); }
            }
            if (auto l = near(b.at)) for (uint32_t i : *l) { const Body& o = bodies[i]; if (len(o.at - b.at) > o.reach + b.reach) continue; for (auto& q : o.v) { V3 p = o.at + o.out(q), w = b.in(p); double m = -1e9; int pick = 0; for (size_t k = 0; k < b.k.size(); k++) { double e = side(b.k[k], w); if (e > m) { m = e; pick = k; } } if (m < 0) push(p, b.out(b.k[pick].n) * -1, -m); } }
            speed = speed + force * dt; turn = turn + twist * dt; if (touch) { speed = speed * 0.996; turn = turn * 0.985; }
            double sp = len(speed), tn = len(turn); if (sp > 14) speed = speed * (14 / sp); if (tn > 14) turn = turn * (14 / tn);
            b.at = b.at + speed * dt; b.spin(turn * dt);
            if (b.at.y < lowY || b.at.x < land.lo.x + 0.2 || b.at.z < land.lo.z + 0.2 || b.at.x > land.lo.x + (land.nx - 1) * land.s - 0.2 || b.at.z > land.lo.z + (land.nz - 1) * land.s - 0.2) return false;
            quiet = touch && sp < 0.05 && tn * b.reach < 0.06 ? quiet + 1 : 0; if (quiet > 40) break;
        }
        if (quiet <= 5) return false;
        bodies.push_back(b); index(bodies.size() - 1); return true;
    }
};

inline Poly shard(double size, const Fabric& f, Rng& r) {
    double a = size * r.logn(1.25, 0.28), b = size * r.logn(0.95, 0.25), c = size * r.logn(0.62, 0.35); Poly p = Poly::box({-2 * size - a, -2 * size - a, -2 * size - a}, {2 * size + a, 2 * size + a, 2 * size + a});
    V3 n[3] = {f.one, f.two, f.bed}; double e[3] = {a, b, c}; for (int i = 0; i < 3; i++) for (int s = -1; s <= 1; s += 2) { V3 w = unit(n[i] * s + r.sphere() * (0.16 * std::fabs(r.gauss()))); p.clip({w, 0.5 * e[i] * r.range(0.8, 1.15), i}); }
    int cuts = 1 + (int)(r.u() * 4); for (int i = 0; i < cuts; i++) { V3 w = r.sphere(); double s0, s1; p.span(w, s0, s1); p.clip({w, s1 - (s1 - s0) * r.range(0.05, 0.3), 3}); }
    return p;
}

struct Shell { vector<V3> p; vector<uint32_t> t; };

struct Skinner {
    std::function<double(V3)> field;
    std::function<double(V3)> blunt = [](V3) { return 0.40; };
    std::function<bool(V3, double)> busy;
    double h = 0.03; int core = 160, rim = 18, brick = 4, blur = 3; double bound = 0.33;

    void cube(V3 base, int gx, int gy, int gz, vector<float>& f) const {
        V3 origin = base + V3{(double)gx, (double)gy, (double)gz} * h; auto spotAt = [&](int a, int b, int c) { return base + V3{gx + a - rim + 1e-4, gy + b - rim + 1e-4, gz + c - rim + 1e-4} * h; };
        int n = core + 2 * rim; f.assign((size_t)n * n * n, 1);
        auto id = [n](int x, int y, int z) { return ((size_t)z * n + y) * n + x; };
        vector<uint8_t> live; int m = (n + brick - 1) / brick; live.assign((size_t)m * m * m, 0); bool any = false;
        if (busy && !busy(origin + V3{1, 1, 1} * (0.5 * core * h), 0.5 * core * h)) { f.clear(); return; }
        double half = 0.5 * brick * h, reachOut = half * 1.7320508 + 0.10;
        vector<float> mid((size_t)m * m * m), knot((size_t)(m + 1) * (m + 1) * (m + 1)); const double nearby = half * 1.2 + 0.10;
        for (int z = 0; z <= m; z++) for (int y = 0; y <= m; y++) for (int x = 0; x <= m; x++) knot[((size_t)z * (m + 1) + y) * (m + 1) + x] = field(spotAt(x * brick, y * brick, z * brick));
        for (int z = 0; z < m; z++) for (int y = 0; y < m; y++) for (int x = 0; x < m; x++) {
            V3 c = spotAt(x * brick + brick / 2, y * brick + brick / 2, z * brick + brick / 2);
            double v = field(c); size_t k = ((size_t)z * m + y) * m + x; mid[k] = v; bool on = std::fabs(v) < reachOut; for (int q = 0; q < 8 && !on; q++) { double w = knot[((size_t)(z + (q >> 2)) * (m + 1) + y + ((q >> 1) & 1)) * (m + 1) + x + (q & 1)]; on = (w < 0) != (v < 0) || std::fabs(w) < nearby; } if (on) { live[k] = 1; any = true; }
        }
        if (!any) { f.clear(); return; }
        for (int z = 0; z < m; z++) for (int y = 0; y < m; y++) for (int x = 0; x < m; x++) {
            size_t k = ((size_t)z * m + y) * m + x; bool on = live[k];
            for (int c = z * brick; c < min(n, (z + 1) * brick); c++) for (int b = y * brick; b < min(n, (y + 1) * brick); b++) for (int a = x * brick; a < min(n, (x + 1) * brick); a++)
                f[id(a, b, c)] = on ? (float)field(spotAt(a, b, c)) : mid[k];
        }
        vector<int> o(f.size()), t(f.size()); double whole = 1024 * std::pow(2 * blur + 1, 6);
        for (size_t i = 0; i < f.size(); i++) o[i] = (int)std::lround(1024 * clampd(0.5 - f[i] / (1.6 * h), 0, 1));
        int step[3] = {1, n, n * n};
        for (int turn = 0; turn < 2; turn++) for (int axis = 0; axis < 3; axis++) {
            int s = step[axis], u = step[(axis + 1) % 3], w = step[(axis + 2) % 3];
            for (int a = 0; a < n; a++) for (int b = 0; b < n; b++) {
                size_t base = (size_t)a * u + (size_t)b * w; int run = 0;
                for (int i = -blur; i <= blur; i++) run += o[base + (size_t)max(0, i) * s];
                for (int i = 0; i < n; i++) { t[base + (size_t)i * s] = run; run += o[base + (size_t)min(n - 1, i + blur + 1) * s] - o[base + (size_t)max(0, i - blur) * s]; }
            }
            o.swap(t);
        }
        double scale = 2.2 * blur * h;
        for (int z = 0; z < n; z++) for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) {
            size_t i = id(x, y, z); double part = o[i] / whole; if (std::fabs(f[i]) > 6 * h || part > 0.49) continue;
            V3 p = spotAt(x, y, z);
            f[i] = max(f[i], (float)((blunt(p) - part) * scale));
        }
        vector<size_t> flip, look; vector<uint8_t> seen(f.size(), 0);
        auto check = [&](size_t i) {
            bool c[8]; size_t w[8]; int sum = 0; for (int q = 0; q < 8; q++) { w[q] = i + (q & 1) + (size_t)((q >> 1) & 1) * n + (size_t)(q >> 2) * n * n; c[q] = f[w[q]] < 0; sum += c[q]; }
            if (!sum || sum == 8) return;
            static const int side[6][4] = {{0,1,3,2},{0,1,5,4},{0,2,6,4},{4,5,7,6},{2,3,7,6},{1,3,7,5}};
            for (auto& d : side) if (c[d[0]] == c[d[2]] && c[d[1]] == c[d[3]] && c[d[0]] != c[d[1]]) for (int e : d) if (!c[e]) flip.push_back(w[e]);
            if (sum == 2 || sum == 6) for (int q = 0; q < 4; q++) if (c[q] == c[7 - q] && c[q] == (sum == 2)) { if (sum == 2) { for (int e = 0; e < 8; e++) if (!c[e]) flip.push_back(w[e]); } else { flip.push_back(w[q]); flip.push_back(w[7 - q]); } }
        };
        for (int z = 1; z < n - 2; z++) for (int y = 1; y < n - 2; y++) for (int x = 1; x < n - 2; x++) check(id(x, y, z));
        for (int pass = 0; pass < 40 && !flip.empty(); pass++) {
            look.clear(); for (size_t i : flip) { if (f[i] < 0) continue; f[i] = (float)(-0.08 * h); int x = i % n, y = i / n % n, z = i / n / n; for (int c = max(1, z - 1); c <= min(n - 3, z); c++) for (int b = max(1, y - 1); b <= min(n - 3, y); b++) for (int a = max(1, x - 1); a <= min(n - 3, x); a++) { size_t k = id(a, b, c); if (!seen[k]) { seen[k] = 1; look.push_back(k); } } }
            flip.clear(); for (size_t k : look) { seen[k] = 0; check(k); }
        }
    }

    Shell run(V3 lo, V3 hi) const {
        double side = core * h; int nx = (int)std::ceil((hi.x - lo.x) / side), ny = (int)std::ceil((hi.y - lo.y) / side), nz = (int)std::ceil((hi.z - lo.z) / side);
        struct Piece { vector<uint64_t> key; vector<V3> p; vector<uint64_t> quad; };
        vector<Piece> piece((size_t)nx * ny * nz); std::atomic<int> next{0}; vector<std::thread> pool;
        auto work = [&]() {
            vector<float> f; int n = core + 2 * rim;
            for (int job; (job = next++) < nx * ny * nz;) {
                int bx = job % nx, by = job / nx % ny, bz = job / nx / ny; V3 o = lo + V3{bx * side, by * side, bz * side};
                cube(lo, bx * core, by * core, bz * core, f); if (f.empty()) continue;
                Piece& out = piece[job];
                auto at = [&](int x, int y, int z) { return (double)f[((size_t)(z + rim) * n + y + rim) * n + x + rim]; };
                auto key = [&](int x, int y, int z) { return ((uint64_t)(bx * core + x + 8) << 42) | ((uint64_t)(by * core + y + 8) << 21) | (uint64_t)(bz * core + z + 8); };
                auto tri = [&](V3 p, V3* g) {
                    double fx = p.x, fy = p.y, fz = p.z; int x = (int)std::floor(fx), y = (int)std::floor(fy), z = (int)std::floor(fz); fx -= x; fy -= y; fz -= z; double c[8]; for (int q = 0; q < 8; q++) c[q] = at(x + (q & 1), y + ((q >> 1) & 1), z + (q >> 2));
                    double v = mix(mix(mix(c[0], c[1], fx), mix(c[2], c[3], fx), fy), mix(mix(c[4], c[5], fx), mix(c[6], c[7], fx), fy), fz);
                    if (g) *g = {mix(mix(c[1] - c[0], c[3] - c[2], fy), mix(c[5] - c[4], c[7] - c[6], fy), fz), mix(mix(c[2] - c[0], c[3] - c[1], fx), mix(c[6] - c[4], c[7] - c[5], fx), fz), mix(mix(c[4] - c[0], c[5] - c[1], fx), mix(c[6] - c[2], c[7] - c[3], fx), fy)};
                    return v;
                };
                for (int z = -1; z < core; z++) for (int y = -1; y < core; y++) for (int x = -1; x < core; x++) {
                    double c[8]; int sign = 0; for (int q = 0; q < 8; q++) { c[q] = at(x + (q & 1), y + ((q >> 1) & 1), z + (q >> 2)); sign |= (c[q] < 0) << q; }
                    if (!sign || sign == 255) continue;
                    if (x >= 0 && y >= 0 && z >= 0) {
                        V3 s{}; int k = 0; double A[6] = {0, 0, 0, 0, 0, 0}, B[3] = {0, 0, 0};
                        static const int e[12][2] = {{0,1},{2,3},{4,5},{6,7},{0,2},{1,3},{4,6},{5,7},{0,4},{1,5},{2,6},{3,7}};
                        V3 hit[12];
                        for (auto& d : e) if ((c[d[0]] < 0) != (c[d[1]] < 0)) {
                            double t = c[d[0]] / (c[d[0]] - c[d[1]]); V3 a{double(d[0] & 1), double((d[0] >> 1) & 1), double(d[0] >> 2)}, b{double(d[1] & 1), double((d[1] >> 1) & 1), double(d[1] >> 2)};
                            hit[k] = a + (b - a) * t; s = s + hit[k]; k++;
                        }
                        s = s * (1.0 / k);
                        for (int i = 0; i < k; i++) {
                            V3 w = V3{x + hit[i].x, y + hit[i].y, z + hit[i].z}, g; w = {clampd(w.x, x + 1e-4, x + 1 - 1e-4), clampd(w.y, y + 1e-4, y + 1 - 1e-4), clampd(w.z, z + 1e-4, z + 1 - 1e-4)};
                            tri(w, &g); g = unit(g); double d = dot(g, hit[i] - s);
                            A[0] += g.x * g.x; A[1] += g.x * g.y; A[2] += g.x * g.z; A[3] += g.y * g.y; A[4] += g.y * g.z; A[5] += g.z * g.z; B[0] += g.x * d; B[1] += g.y * d; B[2] += g.z * d;
                        }
                        double l = 0.12 * k; A[0] += l; A[3] += l; A[5] += l;
                        double det = A[0] * (A[3] * A[5] - A[4] * A[4]) - A[1] * (A[1] * A[5] - A[4] * A[2]) + A[2] * (A[1] * A[4] - A[3] * A[2]);
                        V3 v{(B[0] * (A[3] * A[5] - A[4] * A[4]) - A[1] * (B[1] * A[5] - A[4] * B[2]) + A[2] * (B[1] * A[4] - A[3] * B[2])) / det,
                             (A[0] * (B[1] * A[5] - A[4] * B[2]) - B[0] * (A[1] * A[5] - A[4] * A[2]) + A[2] * (A[1] * B[2] - B[1] * A[2])) / det,
                             (A[0] * (A[3] * B[2] - B[1] * A[4]) - A[1] * (A[1] * B[2] - B[1] * A[2]) + B[0] * (A[1] * A[4] - A[3] * A[2])) / det};
                        s = s + v; s = {clampd(s.x, 0.02, 0.98), clampd(s.y, 0.02, 0.98), clampd(s.z, 0.02, 0.98)};
                        out.key.push_back(key(x, y, z)); out.p.push_back(o + V3{x + s.x, y + s.y, z + s.z} * h);
                    }
                    bool s0 = sign & 1;
                    auto quad = [&](uint64_t a, uint64_t b, uint64_t c2, uint64_t d, bool turn) { if (turn) { out.quad.insert(out.quad.end(), {a, d, c2, b}); } else out.quad.insert(out.quad.end(), {a, b, c2, d}); };
                    if (y >= 0 && z >= 0 && x >= 0) {
                        if (s0 != bool(sign & 2)) quad(key(x, y - 1, z - 1), key(x, y, z - 1), key(x, y, z), key(x, y - 1, z), !s0);
                        if (s0 != bool(sign & 4)) quad(key(x - 1, y, z - 1), key(x - 1, y, z), key(x, y, z), key(x, y, z - 1), !s0);
                        if (s0 != bool(sign & 16)) quad(key(x - 1, y - 1, z), key(x, y - 1, z), key(x, y, z), key(x - 1, y, z), !s0);
                    }
                }
            }
        };
        int k = threadsWanted(); for (int i = 0; i < k; i++) pool.emplace_back(work); for (auto& t : pool) t.join();
        Shell s; vector<std::pair<uint64_t, uint32_t>> all;
        for (auto& q : piece) { for (size_t i = 0; i < q.key.size(); i++) { all.push_back({q.key[i], (uint32_t)s.p.size()}); s.p.push_back(q.p[i]); } vector<V3>().swap(q.p); vector<uint64_t>().swap(q.key); }
        std::sort(all.begin(), all.end());
        auto find = [&](uint64_t key) { auto i = std::lower_bound(all.begin(), all.end(), std::make_pair(key, 0u)); return i != all.end() && i->first == key ? (int64_t)i->second : -1; };
        for (auto& q : piece) for (size_t i = 0; i + 3 < q.quad.size(); i += 4) {
            int64_t a = find(q.quad[i]), b = find(q.quad[i + 1]), c = find(q.quad[i + 2]), d = find(q.quad[i + 3]);
            if (a < 0 || b < 0 || c < 0 || d < 0) continue;
            if (len(s.p[a] - s.p[c]) < len(s.p[b] - s.p[d])) { for (int64_t v : {a, b, c, a, c, d}) s.t.push_back(v); } else for (int64_t v : {a, b, d, b, c, d}) s.t.push_back(v);
        }
        return s;
    }
};

struct Quadric {
    double a = 0, b = 0, c = 0, d = 0, e = 0, f = 0, g = 0, h = 0, i = 0, j = 0;
    void plane(V3 n, double w, double k) { a += k * n.x * n.x; b += k * n.x * n.y; c += k * n.x * n.z; d += k * n.x * w; e += k * n.y * n.y; f += k * n.y * n.z; g += k * n.y * w; h += k * n.z * n.z; i += k * n.z * w; j += k * w * w; }
    void add(const Quadric& q) { a += q.a; b += q.b; c += q.c; d += q.d; e += q.e; f += q.f; g += q.g; h += q.h; i += q.i; j += q.j; }
    double at(V3 p) const { return a * p.x * p.x + 2 * b * p.x * p.y + 2 * c * p.x * p.z + 2 * d * p.x + e * p.y * p.y + 2 * f * p.y * p.z + 2 * g * p.y + h * p.z * p.z + 2 * i * p.z + j; }
    bool best(V3& p) const {
        double m = a * (e * h - f * f) - b * (b * h - f * c) + c * (b * f - e * c), s = a + e + h; if (std::fabs(m) < 1e-4 * s * s * s) return false;
        double x = -d, y = -g, z = -i;
        p = {(x * (e * h - f * f) - b * (y * h - f * z) + c * (y * f - e * z)) / m, (a * (y * h - f * z) - x * (b * h - f * c) + c * (b * z - y * c)) / m, (a * (e * z - y * f) - b * (b * z - y * c) + x * (b * f - e * c)) / m};
        return true;
    }
};

inline void thin(Shell& s, size_t want, double error, const std::function<double(V3)>& ease = nullptr) {
    size_t nv = s.p.size(), nt = s.t.size() / 3; vector<Quadric> q(nv); vector<uint8_t> rim(nv, 0), gone(nt, 0); vector<vector<uint32_t>> fan(nv); vector<uint32_t> stamp(nv, 0); vector<float> area(nv, 0), room(nv, 1.f); if (ease) for (size_t v = 0; v < nv; v++) room[v] = (float)(1 / (ease(s.p[v]) * ease(s.p[v])));
    for (size_t t = 0; t < nt; t++) {
        V3 a = s.p[s.t[3 * t]], b = s.p[s.t[3 * t + 1]], c = s.p[s.t[3 * t + 2]], n = cross(b - a, c - a); double w = len(n); if (w > 1e-14) { n = n * (1 / w); } double d = -dot(n, a);
        for (int k = 0; k < 3; k++) { uint32_t v = s.t[3 * t + k]; q[v].plane(n, d, w); area[v] += w; fan[v].push_back(t); }
    }
    {
        vector<std::pair<uint64_t, uint32_t>> e; e.reserve(nt * 3);
        for (size_t t = 0; t < nt; t++) for (int k = 0; k < 3; k++) { uint64_t a = s.t[3 * t + k], b = s.t[3 * t + (k + 1) % 3]; e.push_back({min(a, b) << 32 | max(a, b), 0}); }
        std::sort(e.begin(), e.end());
        for (size_t i = 0; i < e.size();) { size_t j = i; while (j < e.size() && e[j].first == e[i].first) j++; if (j - i != 2) { rim[e[i].first >> 32] = 1; rim[(uint32_t)e[i].first] = 1; } i = j; }
    }
    struct Item { float cost; uint32_t a, b, sa, sb; bool operator<(const Item& o) const { return cost > o.cost; } };
    std::priority_queue<Item> heap;
    auto spot = [&](uint32_t a, uint32_t b, V3& p) {
        Quadric k = q[a]; k.add(q[b]); double w = area[a] + area[b] + 1e-12;
        if (rim[a] && rim[b]) return 1e9;
        if (rim[a]) p = s.p[a]; else if (rim[b]) p = s.p[b];
        else { V3 m = (s.p[a] + s.p[b]) * 0.5; double l = len(s.p[a] - s.p[b]); if (!k.best(p) || len(p - m) > 1.5 * l) p = m; }
        double l = len(s.p[a] - s.p[b]);
        return (max(0.0, k.at(p)) / w + 1e-7 * l * l) * max(room[a], room[b]);
    };
    auto push = [&](uint32_t a, uint32_t b) { V3 p; double c = spot(a, b, p); if (c < 1e8) heap.push({(float)c, a, b, stamp[a], stamp[b]}); };
    for (size_t t = 0; t < nt; t++) for (int k = 0; k < 3; k++) { uint32_t a = s.t[3 * t + k], b = s.t[3 * t + (k + 1) % 3]; if (a < b) push(a, b); }
    size_t live = nt; vector<uint32_t> ring;
    while (live > want && !heap.empty()) {
        Item it = heap.top(); heap.pop(); uint32_t a = it.a, b = it.b; if (stamp[a] != it.sa || stamp[b] != it.sb) continue;
        if (it.cost > error * error) break;
        V3 p; spot(a, b, p); if (rim[b] && !rim[a]) std::swap(a, b);
        ring.clear(); int shared = 0; for (uint32_t t : fan[a]) for (int k = 0; k < 3; k++) { uint32_t v = s.t[3 * t + k]; if (v != a) ring.push_back(v); }
        std::sort(ring.begin(), ring.end()); ring.erase(std::unique(ring.begin(), ring.end()), ring.end());
        vector<uint32_t> other; for (uint32_t t : fan[b]) for (int k = 0; k < 3; k++) { uint32_t v = s.t[3 * t + k]; if (v != b) other.push_back(v); }
        std::sort(other.begin(), other.end()); other.erase(std::unique(other.begin(), other.end()), other.end());
        for (uint32_t v : other) shared += std::binary_search(ring.begin(), ring.end(), v);
        if (shared != 2) continue;
        bool ok = true;
        for (int pass = 0; pass < 2 && ok; pass++) for (uint32_t t : fan[pass ? b : a]) {
            uint32_t* v = &s.t[3 * t]; bool ha = v[0] == a || v[1] == a || v[2] == a, hb = v[0] == b || v[1] == b || v[2] == b; if (ha && hb) continue;
            V3 o[3], w[3]; for (int k = 0; k < 3; k++) { o[k] = s.p[v[k]]; w[k] = v[k] == a || v[k] == b ? p : o[k]; }
            V3 n0 = cross(o[1] - o[0], o[2] - o[0]), n1 = cross(w[1] - w[0], w[2] - w[0]); double l0 = len(n0), l1 = len(n1);
            double big = max(len(w[1] - w[0]), max(len(w[2] - w[1]), len(w[0] - w[2])));
            double was = max(len(o[1] - o[0]), max(len(o[2] - o[1]), len(o[0] - o[2]))); if (l1 < 0.05 * big * big || (l1 < 0.20 * big * big && l1 * was * was < l0 * big * big) || (l0 > 1e-12 && dot(n0, n1) < 0.25 * l0 * l1)) { ok = false; break; }
        }
        if (!ok) continue;
        s.p[a] = p; q[a].add(q[b]); area[a] += area[b]; stamp[a]++; stamp[b]++;
        vector<uint32_t> f; for (uint32_t t : fan[a]) { uint32_t* v = &s.t[3 * t]; if (v[0] == b || v[1] == b || v[2] == b) { gone[t] = 1; live--; } else f.push_back(t); }
        for (uint32_t t : fan[b]) if (!gone[t]) { for (int k = 0; k < 3; k++) if (s.t[3 * t + k] == b) s.t[3 * t + k] = a; f.push_back(t); }
        for (uint32_t v : ring) if (v != b) { auto& w = fan[v]; w.erase(std::remove_if(w.begin(), w.end(), [&](uint32_t t) { return gone[t]; }), w.end()); }
        for (uint32_t v : other) if (v != a) { auto& w = fan[v]; w.erase(std::remove_if(w.begin(), w.end(), [&](uint32_t t) { return gone[t]; }), w.end()); }
        fan[a].swap(f); vector<uint32_t>().swap(fan[b]);
        ring.clear(); for (uint32_t t : fan[a]) for (int k = 0; k < 3; k++) { uint32_t v = s.t[3 * t + k]; if (v != a) ring.push_back(v); }
        std::sort(ring.begin(), ring.end()); ring.erase(std::unique(ring.begin(), ring.end()), ring.end());
        for (uint32_t v : ring) push(a, v);
    }
    vector<int> map(nv, -1); vector<V3> np; vector<uint32_t> nt2;
    for (size_t t = 0; t < nt; t++) if (!gone[t]) for (int k = 0; k < 3; k++) { uint32_t v = s.t[3 * t + k]; if (map[v] < 0) { map[v] = np.size(); np.push_back(s.p[v]); } nt2.push_back(map[v]); }
    s.p.swap(np); s.t.swap(nt2);
}

inline void thinAll(Shell& s, double tile, double error, const std::function<double(V3)>& ease) {
    std::map<std::pair<int, int>, vector<uint32_t>> part;
    for (size_t t = 0; t < s.t.size(); t += 3) { V3 c = (s.p[s.t[t]] + s.p[s.t[t + 1]] + s.p[s.t[t + 2]]) * (1.0 / 3); part[{(int)std::floor(c.x / tile), (int)std::floor(c.z / tile)}].push_back(t); }
    vector<vector<uint32_t>*> job; for (auto& p : part) job.push_back(&p.second); vector<Shell> out(job.size()); std::atomic<size_t> next{0}; vector<std::thread> pool;
    vector<vector<uint32_t>> origin(job.size());
    auto work = [&]() { for (size_t j; (j = next++) < job.size();) { Shell& o = out[j]; std::unordered_map<uint32_t, uint32_t> map; for (uint32_t t : *job[j]) for (int k = 0; k < 3; k++) { uint32_t v = s.t[t + k]; auto i = map.find(v); if (i == map.end()) { i = map.insert({v, (uint32_t)o.p.size()}).first; o.p.push_back(s.p[v]); } o.t.push_back(i->second); } vector<uint32_t>().swap(*job[j]); thin(o, 0, error, ease); } };
    for (int i = 0; i < threadsWanted(); i++) pool.emplace_back(work); for (auto& t : pool) t.join();
    Shell all; std::map<std::array<double, 3>, uint32_t> weld;
    for (auto& o : out) { vector<int> use(o.p.size(), 0); vector<uint32_t> id(o.p.size()); std::map<std::pair<uint32_t, uint32_t>, int> edge; for (size_t t = 0; t < o.t.size(); t += 3) for (int k = 0; k < 3; k++) { uint32_t a = o.t[t + k], b = o.t[t + (k + 1) % 3]; edge[{min(a, b), max(a, b)}]++; } for (auto& e : edge) if (e.second == 1) use[e.first.first] = use[e.first.second] = 1;
        for (size_t v = 0; v < o.p.size(); v++) { if (use[v]) { auto i = weld.insert({{o.p[v].x, o.p[v].y, o.p[v].z}, (uint32_t)all.p.size()}); if (i.second) all.p.push_back(o.p[v]); id[v] = i.first->second; } else { id[v] = all.p.size(); all.p.push_back(o.p[v]); } } for (uint32_t v : o.t) all.t.push_back(id[v]); }
    s = std::move(all); thin(s, 0, error, ease);
}

inline double shape(V3 a, V3 b, V3 c) { double l = max(dot(b - a, b - a), max(dot(c - b, c - b), dot(a - c, a - c))); return l > 0 ? len(cross(b - a, c - a)) / l : 0; }
inline size_t flip(Shell& s, double error, const std::function<double(V3)>& ease) {
    size_t nt = s.t.size() / 3, done = 0; std::unordered_map<uint64_t, std::pair<uint32_t, uint32_t>> edge; auto key = [](uint64_t a, uint64_t b) { return min(a, b) << 32 | max(a, b); }; const uint32_t none = UINT32_MAX; edge.reserve(nt * 2);
    for (uint32_t t = 0; t < nt; t++) for (int k = 0; k < 3; k++) { auto i = edge.insert({key(s.t[3 * t + k], s.t[3 * t + (k + 1) % 3]), {none, none}}).first; if (i->second.first == none) i->second.first = t; else if (i->second.second == none) i->second.second = t; else i->second = {none - 1, none - 1}; }
    for (int turn = 0; turn < 5; turn++) {
        size_t now = 0; vector<uint64_t> list; list.reserve(edge.size()); for (auto& e : edge) list.push_back(e.first); std::sort(list.begin(), list.end());
        for (uint64_t e : list) {
            auto i = edge.find(e); if (i == edge.end()) continue; auto [t, u] = i->second; if (t >= none - 1 || u >= none - 1 || t == u) continue; uint32_t a = e >> 32, b = (uint32_t)e, c = none, d = none; bool ahead = false;
            for (int k = 0; k < 3; k++) { uint32_t v = s.t[3 * t + k], w = s.t[3 * u + k]; if (v != a && v != b) c = v; if (w != a && w != b) d = w; if (v == a && s.t[3 * t + (k + 1) % 3] == b) ahead = true; } if (c == none || d == none || c == d) continue; if (!ahead) std::swap(a, b);
            V3 A = s.p[a], B = s.p[b], C = s.p[c], D = s.p[d]; double had = min(shape(A, B, C), shape(B, A, D)); if (had > 0.45) continue; double got = min(shape(C, D, B), shape(D, C, A)); if (got < had * 1.15 + 0.01) continue;
            V3 across = cross(B - A, D - C); double l = len(across); if (l < 1e-9) continue; double off = std::fabs(dot(across, C - A)) / l; if (off > error * ease((A + B) * 0.5)) continue; V3 n = cross(B - A, C - A) + cross(A - B, D - B), p = cross(D - C, B - C), q = cross(C - D, A - D); double ln = len(n); if (dot(n, p) < 0.8 * ln * len(p) || dot(n, q) < 0.8 * ln * len(q)) continue; if (edge.count(key(c, d))) continue;
            s.t[3 * t] = c; s.t[3 * t + 1] = d; s.t[3 * t + 2] = b; s.t[3 * u] = d; s.t[3 * u + 1] = c; s.t[3 * u + 2] = a; edge.erase(i); edge[key(c, d)] = {t, u}; auto move = [&](uint32_t x, uint32_t y, uint32_t from, uint32_t to) { auto& w = edge[key(x, y)]; if (w.first == from) w.first = to; else if (w.second == from) w.second = to; }; move(a, c, t, u); move(b, d, u, t); now++;
        }
        done += now; if (now < nt / 500) break;
    }
    return done;
}

inline std::pair<size_t, size_t> purge(Shell& s, double small) {
    vector<uint32_t> up(s.p.size()); for (size_t i = 0; i < up.size(); i++) up[i] = (uint32_t)i;
    auto root = [&](uint32_t i) { while (up[i] != i) { up[i] = up[up[i]]; i = up[i]; } return i; };
    for (size_t t = 0; t < s.t.size(); t += 3) for (int k = 1; k < 3; k++) { uint32_t a = root(s.t[t]), b = root(s.t[t + k]); if (a != b) up[max(a, b)] = min(a, b); }
    vector<double> vol(s.p.size(), 0); vector<V3> low(s.p.size(), V3{1e9, 1e9, 1e9}); for (size_t i = 0; i < up.size(); i++) { uint32_t r = root(i); low[r] = {min(low[r].x, s.p[i].x), min(low[r].y, s.p[i].y), min(low[r].z, s.p[i].z)}; }
    for (size_t t = 0; t < s.t.size(); t += 3) { uint32_t r = root(s.t[t]); vol[r] += dot(s.p[s.t[t]] - low[r], cross(s.p[s.t[t + 1]] - low[r], s.p[s.t[t + 2]] - low[r])) / 6; }
    size_t hollow = 0, crumb = 0; for (size_t i = 0; i < up.size(); i++) if (up[i] == i && vol[i] != 0) { hollow += vol[i] < 0; crumb += vol[i] > 0 && vol[i] < small; }
    vector<uint32_t> keep; keep.reserve(s.t.size()); for (size_t t = 0; t < s.t.size(); t += 3) if (vol[root(s.t[t])] >= small) for (int k = 0; k < 3; k++) keep.push_back(s.t[t + k]);
    vector<uint32_t> id(s.p.size(), UINT32_MAX); vector<V3> p; for (auto& i : keep) { if (id[i] == UINT32_MAX) { id[i] = (uint32_t)p.size(); p.push_back(s.p[i]); } i = id[i]; } s.p.swap(p); s.t.swap(keep); return {hollow, crumb};
}

struct Check { size_t open = 0, odd = 0, fan = 0; };
inline Check inspect(const Shell& s) {
    Check c; vector<std::array<uint32_t, 2>> e; for (size_t t = 0; t < s.t.size(); t += 3) for (int k = 0; k < 3; k++) e.push_back({s.t[t + k], s.t[t + (k + 1) % 3]});
    std::sort(e.begin(), e.end()); for (size_t i = 0; i + 1 < e.size(); i++) if (e[i] == e[i + 1]) c.odd++;
    for (auto& q : e) if (!std::binary_search(e.begin(), e.end(), std::array<uint32_t, 2>{q[1], q[0]})) c.open++;
    return c;
}

inline void save(const Shell& s, const string& path) {
    std::ofstream o(path, std::ios::binary); uint32_t nv = s.p.size(), nt = s.t.size() / 3;
    o.write("VMSH", 4); o.write((char*)&nv, 4); o.write((char*)&nt, 4); o.write((char*)s.p.data(), nv * sizeof(V3)); o.write((char*)s.t.data(), s.t.size() * 4);
    vector<uint8_t> k(nt, 0); vector<int> g(nt, 0); o.write((char*)k.data(), nt); o.write((char*)g.data(), nt * 4ull);
}

}
