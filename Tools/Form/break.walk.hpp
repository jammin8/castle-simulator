#pragma once
#include <atomic>
#include <cmath>
#include <memory>
#include <queue>
#include <unordered_set>
#include "break.hpp"
#include "break.look.hpp"

namespace brk {
constexpr uint32_t walkNone = 0xFFFFFFFFu, walkVoid = 0xFFFFFFFEu;
enum WalkMark : uint8_t { walkStand = 1, walkPass = 2, walkHold = 4, walkMade = 8, walkGot = 16, walkWay = 32, walkWild = 64, walkLone = 128 };
constexpr int walkDx[8] = {1, 1, 0, -1, -1, -1, 0, 1}, walkDz[8] = {0, 1, 1, 1, 0, -1, -1, -1};

struct WalkGrid {
    double x0 = 0, z0 = 0, step = 0.1; int nx = 0, nz = 0; uint32_t base = 0; vector<uint32_t> start; Box box;
    double x(int i) const { return x0 + (i + 0.5003717) * step; }
    double z(int j) const { return z0 + (j + 0.4996173) * step; }
    int col(double v) const { return (int)std::floor((v - x0) / step); }
    int row(double v) const { return (int)std::floor((v - z0) / step); }
    bool in(int i, int j) const { return i >= 0 && j >= 0 && i < nx && j < nz; }
    bool fine() const { return step < 0.2; }
};
struct WalkSpot { double y = 0, head = 99; int face = -1; };

struct WalkMap {
    const World& w; vector<WalkGrid> grid; Stuff stuff[256]; bool carved[256] = {}, tread[256] = {}, treads = false;
    vector<float> y, head, time; vector<int> face; vector<uint8_t> tilt, clear, mark; vector<uint32_t> cell, from, bars;
    std::unordered_map<uint32_t, vector<pair<uint32_t, float>>> jump;
    vector<array<int, 3>> ringFine, ringBroad;

    explicit WalkMap(const World& world) : w(world) {
        for (int k = 0; k < 256; k++) { auto i = w.kindStuff.find(k); stuff[k] = i == w.kindStuff.end() ? Stuff::unknown : i->second; auto n = w.kindName.find(k); carved[k] = n != w.kindName.end() && n->second == "cut"; tread[k] = n != w.kindName.end() && n->second == "step"; treads |= tread[k]; }
        for (int r : {7, 2}) { auto& o = r == 7 ? ringFine : ringBroad; for (int a = -r; a <= r; a++) for (int b = -r; b <= r; b++) if ((a || b) && a * a + b * b <= r * r) o.push_back({a, b, a * a + b * b}); std::sort(o.begin(), o.end(), [](auto& p, auto& q) { return p[2] < q[2]; }); }
    }
    size_t size() const { return y.size(); }
    int home(uint32_t n) const { int k = (int)grid.size() - 1; while (k > 0 && n < grid[k].base) k--; return k; }
    V pos(uint32_t n) const { const WalkGrid& g = grid[home(n)]; return {g.x(cell[n] % g.nx), y[n], g.z(cell[n] / g.nx)}; }
    bool has(uint32_t n, int bits) const { return (mark[n] & bits) == bits; }
    bool ok(uint32_t n) const { return has(n, walkStand | walkPass); }
    double gridArea(uint32_t n) const { double s = grid[home(n)].step; return s * s; }

    void lay(const Box& b, double s, const vector<Box>& holes) {
        WalkGrid g; Columns c; c.build(w, b.lo[0], b.lo[2], b.hi[0], b.hi[2], s, [&](int id) { return stuff[w.kind[id]] != Stuff::skirt; });
        g.x0 = c.x0; g.z0 = c.z0; g.step = s; g.nx = c.nx; g.nz = c.nz; g.base = (uint32_t)y.size(); g.box = b; size_t cells = (size_t)g.nx * g.nz;
        auto scan = [&](size_t q, auto put) {
            if (!holes.empty()) { double x = g.x((int)(q % g.nx)), z = g.z((int)(q / g.nx)); for (auto& h : holes) if (x > h.lo[0] && x < h.hi[0] && z > h.lo[2] && z < h.hi[2]) return; }
            int deep = 0; double roof = 1e9;
            for (const Cross* h = c.begin((int)q); h != c.end((int)q); h++) { if (h->top()) { if (deep <= 0) { deep = 0; double air = min(99.0, roof - h->y); if (air >= 0.4) put(h->y, (float)air, h->id()); } deep++; } else { deep = max(0, deep - 1); if (!deep) roof = h->y; } }
        };
        vector<uint32_t> count(cells, 0); each(cells, [&](size_t q) { scan(q, [&](float, float, int) { count[q]++; }); }, 2048);
        g.start.resize(cells + 1); uint32_t n = g.base; for (size_t q = 0; q < cells; q++) { g.start[q] = n; n += count[q]; } g.start[cells] = n;
        y.resize(n); head.resize(n); face.resize(n); cell.resize(n);
        each(cells, [&](size_t q) { uint32_t at = g.start[q]; scan(q, [&](float a, float h, int id) { y[at] = a; head[at] = h; face[at] = id; cell[at] = (uint32_t)q; at++; }); }, 2048);
        grid.push_back(std::move(g));
    }
    uint32_t gap(int k, int c, double h) const {
        uint32_t a = grid[k].start[c], b = grid[k].start[c + 1]; if (a == b) return walkVoid;
        for (uint32_t n = a; n < b; n++) if (y[n] <= h) return y[n] + head[n] >= h ? n : walkNone;
        return walkNone;
    }
    bool barred(uint32_t n, double lo, double hi) const {
        uint32_t q = bars[n]; if (!q) return false;
        int a = max(0, (int)std::ceil((lo - y[n]) / 0.2 - 1e-6)), b = min(31, (int)std::floor((hi - y[n]) / 0.2)); if (b < a) return false;
        return (q >> a) & (b - a >= 31 ? 0xFFFFFFFFu : (1u << (b - a + 1)) - 1);
    }
    bool walled(uint32_t n) const { return __builtin_popcount((bars[n] >> 1) & 0x7F) >= 5; }
    bool blocked(int k, int c, double lo, double hi) const {
        uint32_t a = grid[k].start[c], b = grid[k].start[c + 1]; if (a == b) return false;
        for (uint32_t n = a; n < b; n++) if (y[n] <= lo) return y[n] + head[n] < hi || barred(n, lo, hi);
        return true;
    }
    int gridAt(double x, double z) const { for (int k = (int)grid.size() - 1; k >= 0; k--) { int i = grid[k].col(x), j = grid[k].row(z); if (grid[k].in(i, j) && (k || grid[k].fine() || grid[k].start[(size_t)j * grid[k].nx + i] != grid[k].start[(size_t)j * grid[k].nx + i + 1])) return k; } return -1; }

    void fence() {
        bars.assign(size(), 0);
        each(w.f.size(), [&](size_t id) {
            Stuff s = stuff[w.kind[id]]; if (!(made(s) || s == Stuff::unknown || s == Stuff::block) || std::fabs(w.n[id].y) > 0.8) return;
            V p[3] = {w.p[w.f[id].a], w.p[w.f[id].b], w.p[w.f[id].c]}; std::sort(p, p + 3, [](V a, V b) { return a.y < b.y; });
            double tall = p[2].y - p[0].y; if (tall < 1e-6) return;
            Box b; for (V q : p) b.add(q); bool near = false; for (auto& g : grid) near |= b.lo[0] <= g.box.hi[0] && b.hi[0] >= g.box.lo[0] && b.lo[2] <= g.box.hi[2] && b.hi[2] >= g.box.lo[2]; if (!near) return;
            int rows = max(1, (int)std::ceil(tall / 0.15));
            for (int r = 0; r < rows; r++) {
                double h = p[0].y + (r + 0.5) * tall / rows; auto cut = [&](V a, V c) { return a + (c - a) * clamp((h - a.y) / max(1e-9, c.y - a.y), 0, 1); };
                V u = cut(p[0], p[2]), v = h < p[1].y ? cut(p[0], p[1]) : cut(p[1], p[2]); double long_ = flatLen(v - u); int n = max(1, (int)std::ceil(long_ / 0.07));
                for (int i = 0; i <= n; i++) {
                    V q = u + (v - u) * ((double)i / n); int k = gridAt(q.x, q.z); if (k < 0) continue; const WalkGrid& g = grid[k]; uint32_t at = gap(k, g.row(q.z) * g.nx + g.col(q.x), h); if (at >= walkVoid) continue;
                    int slot = (int)((h - y[at]) / 0.2); if (slot < 32) __atomic_fetch_or(&bars[at], 1u << slot, __ATOMIC_RELAXED);
                }
            }
        }, 1024);
    }
    double chord(V p, int turns, double far, double low = 0.5, double high = 1.5, V* way = nullptr, double enough = 0) const {
        double best = 1e9; const double hs[4] = {low, low + (high - low) / 3, low + (high - low) * 2 / 3, high};
        for (int a = 0; a < turns; a++) {
            double t = pi * a / turns + 0.0137, side[2] = {far, far};
            for (int s = 0; s < 2; s++) { V d{std::cos(t) * (s ? -1 : 1), 0, std::sin(t) * (s ? -1 : 1)}; for (double h : hs) { Hit q; if (w.tree.first(p + V{0, h, 0}, d, 1e-6, side[s], q)) side[s] = q.t; } }
            if (side[0] + side[1] < best) { best = side[0] + side[1]; if (way) *way = {std::cos(t), 0, std::sin(t)}; if (best < enough) return best; }
        }
        return best;
    }
    void judge() {
        size_t n = size(); tilt.resize(n); clear.assign(n, 0); mark.assign(n, 0);
        each(n, [&](size_t a) {
            Stuff s = stuff[w.kind[face[a]]]; int t = (int)std::lround(degrees(std::acos(clamp(w.n[face[a]].y, -1, 1)))), m = 0; int k = home((uint32_t)a); const WalkGrid& g = grid[k];
            bool man = made(s) || s == Stuff::unknown || carved[w.kind[face[a]]]; if (man) m |= walkMade; if (natural(s) || s == Stuff::road) m |= walkWild;
            int i = cell[a] % g.nx, j = cell[a] / g.nx, held = 0, round = 0; double sx = 0, sz = 0, sy = y[a], sxx = 0, szz = 0, sxz = 0, sxy = 0, szy = 0; int c = 1;
            if (g.fine()) for (int q = 0; q < 8; q++) {
                int u = i + walkDx[q], v = j + walkDz[q]; if (!g.in(u, v)) continue; round++; float best = 0.36f, yy = 0;
                for (uint32_t b = g.start[v * g.nx + u]; b < g.start[v * g.nx + u + 1]; b++) { float d = std::fabs(y[b] - y[a]); if (d < best) { best = d; yy = y[b]; } }
                if (best > 0.35f) continue; held += best <= 0.10f; double x = walkDx[q], z = walkDz[q]; sx += x; sz += z; sy += yy; sxx += x * x; szz += z * z; sxz += x * z; sxy += x * yy; szy += z * yy; c++;
            }
            if (c >= 7 && t > 14) { double mx = sx / c, mz = sz / c, my = sy / c, A = sxx - c * mx * mx, B = szz - c * mz * mz, C = sxz - c * mx * mz, D = sxy - c * mx * my, E = szy - c * mz * my, det = A * B - C * C; if (det > 1e-6) { double gx = (D * B - E * C) / det, gz = (E * A - D * C) / det; t = min(t, (int)std::lround(degrees(std::atan(std::hypot(gx, gz) / g.step)))); } }
            if (!g.fine() || held >= 4) m |= walkHold;
            if (t <= (man && s != Stuff::unknown && s != Stuff::rubble && s != Stuff::block ? 42 : 50) && !(round == 8 && c < 6)) m |= walkStand;
            tilt[a] = (uint8_t)t; mark[a] = (uint8_t)m;
        }, 4096);
        each(n, [&](size_t a) {
            if (!(mark[a] & walkStand) || head[a] < 1.4) return;
            int k = home((uint32_t)a); const WalkGrid& g = grid[k]; auto& ring = g.fine() ? ringFine : ringBroad; double stoop = clamp(head[a] - 0.3, 1.1, 1.55), lo = y[a] + 0.45, hi = y[a] + stoop; int i = cell[a] % g.nx, j = cell[a] / g.nx, c = ring.back()[2] + 1;
            if (barred((uint32_t)a, lo, hi)) return;
            for (auto& o : ring) if (g.in(i + o[0], j + o[1]) && blocked(k, (j + o[1]) * g.nx + i + o[0], lo, hi)) { c = o[2]; break; }
            clear[a] = (uint8_t)c;
            if (!g.fine() || c >= 5 || (c >= 2 && chord(pos((uint32_t)a), 8, 0.45, 0.5, stoop - 0.05, nullptr, 0.42) >= 0.42)) mark[a] |= walkPass;
            if (!g.fine() || !(mark[a] & walkMade) || c < 8) return; auto falls = [&](int q, int way) { int u = i + way * walkDx[q] * 3, v = j + way * walkDz[q] * 3; if (!g.in(u, v)) return false; uint32_t b = gap(k, v * g.nx + u, y[a] + 0.5); return b < walkVoid && y[b] < y[a] - 0.45f; };
            for (int q = 0; q < 4; q++) if (falls(q, 1) && falls(q, -1)) { clear[a] = 7; break; }
        }, 1024);
    }
    bool link(uint32_t a, uint32_t b, double d) const {
        float dy = std::fabs(y[a] - y[b]); if (dy > 0.42f) return false;
        if (min(y[a] + head[a], y[b] + head[b]) - max(y[a], y[b]) < 1.36f) return false;
        return !(dy > 0.28f && dy > 1.25 * d && !(mark[a] & mark[b] & walkHold));
    }
    template <class Fn> void beside(uint32_t a, int k, int q, Fn fn) const {
        const WalkGrid& g = grid[k]; int i = cell[a] % g.nx + walkDx[q], j = cell[a] / g.nx + walkDz[q]; double d = g.step * (q & 1 ? 1.41421356 : 1);
        if (g.in(i, j)) {
            int c = j * g.nx + i; if (g.start[c] != g.start[c + 1]) { fn(k, c, d); return; } if (g.fine()) return;
            for (int f = 1; f < (int)grid.size(); f++) { int u = grid[f].col(g.x(i)), v = grid[f].row(g.z(j)); if (grid[f].in(u, v)) { fn(f, v * grid[f].nx + u, d); return; } }
            return;
        }
        if (!g.fine() || grid[0].fine()) return;
        const WalkGrid& o = grid[0]; double x = g.x(cell[a] % g.nx), z = g.z(cell[a] / g.nx);
        for (double r : {0.17, 0.32}) { int u = o.col(x + walkDx[q] * r), v = o.row(z + walkDz[q] * r); if (!o.in(u, v)) return; int c = v * o.nx + u; if (o.start[c] != o.start[c + 1]) { fn(0, c, max(0.1, std::hypot(o.x(u) - x, o.z(v) - z))); return; } }
    }
    template <class Fn> void next(uint32_t a, Fn fn) const {
        int k = home(a); const WalkGrid& g = grid[k]; int i = cell[a] % g.nx, j = cell[a] / g.nx;
        for (int q = 0; q < 8; q++) {
            bool got = false; beside(a, k, q, [&](int f, int c, double d) { for (uint32_t b = grid[f].start[c]; b < grid[f].start[c + 1]; b++) if (ok(b) && link(a, b, d)) { fn(b, d); got = true; } });
            if (got || !g.fine()) continue;
            for (int s = 2; s <= (q & 1 ? 2 : 3) && !got; s++) {
                int u = i + walkDx[q] * s, v = j + walkDz[q] * s; if (!g.in(u, v)) break; double d = s * g.step * (q & 1 ? 1.41421356 : 1);
                for (uint32_t b = g.start[v * g.nx + u]; b < g.start[v * g.nx + u + 1]; b++) {
                    if (!ok(b) || !link(a, b, d)) continue; bool free = true; double top = max(y[a], y[b]);
                    for (int m = 1; m < s; m++) free &= !blocked(k, (j + walkDz[q] * m) * g.nx + i + walkDx[q] * m, top + 0.3, top + 1.45);
                    if (free) { fn(b, d); got = true; }
                }
            }
        }
        if (!jump.empty()) { auto it = jump.find(a); if (it != jump.end()) for (auto& [b, t] : it->second) fn(b, t); }
    }
    double pace(uint32_t a, uint32_t b, double d) const { double dy = y[b] - y[a], t = d / 1.25 + (dy > 0 ? 1.7 * dy : -0.8 * dy); if (tilt[b] > 30) t *= 1 + (tilt[b] - 30) / 10.0; return t; }
    double price(uint32_t a, uint32_t b, double d) const {
        double t = pace(a, b, d), dy = std::fabs(y[b] - y[a]); if (grid[home(b)].fine()) { int c = clear[b]; if (c < 16) t *= 1 + (16 - c) / 8.0; if (c < 8) t += 3; }
        if (head[b] < 1.95) t += 4 + 10 * (1.95 - head[b]); if (dy > 0.28 && dy > 1.1 * d) t += 4; return t;
    }
    template <class Stop> uint32_t go(const vector<uint32_t>& seeds, vector<float>& T, vector<uint32_t>& F, Stop stop) const {
        T.assign(size(), 1e30f); F.assign(size(), walkNone); using Q = pair<float, uint32_t>; std::priority_queue<Q, vector<Q>, std::greater<Q>> q;
        for (uint32_t s : seeds) { T[s] = 0; q.push({0, s}); }
        while (!q.empty()) { auto [t, a] = q.top(); q.pop(); if (t > T[a]) continue; if (stop(a)) return a; next(a, [&](uint32_t b, double d) { float v = t + (float)price(a, b, d); if (v < T[b]) { T[b] = v; F[b] = a; q.push({v, b}); } }); }
        return walkNone;
    }
    template <class Fn> void around(double x, double z, double r, Fn fn) const {
        for (auto& g : grid) {
            int i0 = max(0, g.col(x - r)), i1 = min(g.nx - 1, g.col(x + r)), j0 = max(0, g.row(z - r)), j1 = min(g.nz - 1, g.row(z + r));
            for (int j = j0; j <= j1; j++) for (int i = i0; i <= i1; i++) { double d = std::hypot(g.x(i) - x, g.z(j) - z); if (d <= r) for (uint32_t b = g.start[(size_t)j * g.nx + i]; b < g.start[(size_t)j * g.nx + i + 1]; b++) fn(b, d); }
        }
    }
    uint32_t nearest(V at, double r, double down, double up, int bits = walkStand | walkPass) const { uint32_t best = walkNone; double score = 1e9; around(at.x, at.z, r, [&](uint32_t b, double d) { double dy = y[b] - at.y; if (dy < -down || dy > up || !has(b, bits)) return; double s = d + 0.7 * std::fabs(dy); if (s < score) { score = s; best = b; } }); return best; }
    void spots(double x, double z, vector<WalkSpot>& out) const {
        static thread_local vector<Hit> h; out.clear(); double top = w.box.hi[1] + 2; w.tree.all({x + 1.31e-5, top, z - 1.73e-5}, {0, -1, 0}, 0, 1e9, h); int deep = 0; double roof = 1e9;
        for (auto& q : h) { if (stuff[w.kind[q.face]] == Stuff::skirt) continue; double yy = top - q.t; if (q.front) { if (deep <= 0) { deep = 0; if (roof - yy > 0.05) out.push_back({yy, min(99.0, roof - yy), q.face}); } deep++; } else { deep = max(0, deep - 1); if (!deep) roof = yy; } }
    }
    bool spot(double x, double z, double want, WalkSpot& s, double room = 0.5) const { static thread_local vector<WalkSpot> all; spots(x, z, all); double best = 1e9; for (auto& q : all) if (q.head >= room && std::fabs(q.y - want) < best) { best = std::fabs(q.y - want); s = q; } return best < 1e9; }
    bool under(V from, double reach, double& at, int* id = nullptr) const { Hit h; if (!w.tree.first(from + V{1.31e-5, 0, -1.73e-5}, {0, -1, 0}, 1e-6, reach, h)) return false; at = from.y - h.t; if (id) *id = h.face; return true; }
};

struct WalkStop { bool found = false; V at; string why; double size = 0; int face = -1; bool grave = true; };
struct WalkGoal { string what, name, owner; V at; int grade = blocks; double reach = 0.8, up = 0.6, down = 0.6; int list = -1; bool got = false, door = false; uint32_t best = walkNone; };
struct WalkGauge { bool air = false, frame = false, leaf = false; double wide = 0, tall = 99, sill = 0, behind = 9, front = 9, step = 0, trip = 0, slab = 0; V stepAt, tripAt, slabAt, mid, n; double ends[2] = {-1, -1}; int face = -1; bool through = false; };
struct WalkFlat { uint32_t count = 0; double x = 0, z = 0, y = 0, topY = -1e9; vector<uint32_t> nodes; int up = -1, down = -1; double upY = 0, downY = 0; V upAt, downAt; };
struct WalkFlight { vector<int> step; int low = -1, top = -1; vector<double> rise, going; vector<V> mid; double wide = 0; bool straight = false; uint32_t node = walkNone; string name; bool listed = false, used = false; };
struct WalkLoose { size_t from; string name, part; };
struct WalkRoad { string name; double width = 2; vector<V> line; bool track = false; };

inline vector<V> walkCurve(vector<V> p, int rounds = 3) {
    for (int r = 0; r < rounds && p.size() > 2; r++) { vector<V> o{p[0]}; for (size_t i = 0; i + 1 < p.size(); i++) { o.push_back(p[i] * 0.75 + p[i + 1] * 0.25); o.push_back(p[i] * 0.25 + p[i + 1] * 0.75); } o.push_back(p.back()); p = o; }
    return p;
}
inline vector<V> walkPaced(const vector<V>& p, double step) {
    vector<V> out; double left = 0; if (p.empty()) return out;
    for (size_t i = 0; i + 1 < p.size(); i++) { double l = flatLen(p[i + 1] - p[i]); while (left < l) { out.push_back(p[i] + (p[i + 1] - p[i]) * (left / l)); left += step; } left -= l; }
    out.push_back(p.back()); return out;
}
inline double walkMedian(vector<double> v) { if (v.empty()) return 0; std::nth_element(v.begin(), v.begin() + v.size() / 2, v.end()); return v[v.size() / 2]; }
inline string walkPlain(string s) { for (auto& c : s) if (c == '_') c = ' '; return s; }
inline bool walkInside(const Json& ring, double x, double z) { const auto& r = ring.items; bool in = false; for (size_t i = 0, j = r.size() - 1; i < r.size(); j = i++) { double xi = r[i][(size_t)0].num, zi = r[i][(size_t)1].num, xj = r[j][(size_t)0].num, zj = r[j][(size_t)1].num; if ((zi > z) != (zj > z) && x < (xj - xi) * (z - zi) / (zj - zi) + xi) in = !in; } return in; }

struct WalkWork {
    Job& j; World& w; WalkMap m; Json plan; map<string, vector<Fault>> pile; vector<WalkRoad> roads; Box castle, rim; bool ringed = false, cropped = false, bare = false; int keep = -1; vector<int> inland; int inlandWide = 1; Box inlandBox; size_t solid = SIZE_MAX; vector<string> lineOwner; vector<WalkLoose> loose;
    vector<uint32_t> ways, walks, exitTo; vector<float> exitCost; vector<int> part; vector<double> partArea; vector<WalkStop> partStop; vector<WalkGoal> goals; vector<WalkGauge> gauges; vector<WalkFlat> flats; vector<int> flat; vector<WalkFlight> flights; vector<char> stair; vector<pair<V, double>> told; vector<vector<V>> lines; vector<string> lineName; vector<vector<pair<double, double>>> lineSize; double began = clockNow();

    explicit WalkWork(Job& job) : j(job), w(job.w), m(job.w) {}
    void add(const string& kind, int grade, V at, double size, const string& text, int face = -1, const string& owner = "?") { Fault f; f.check = "walk." + kind; f.grade = grade; f.at = at; f.size = size; f.what = text; f.owner = owner.empty() ? "?" : owner; f.face = face; pile[f.check].push_back(f); }
    void clockMark(const char* what) { if (j.get("time", 0)) fprintf(stderr, "    walk %-10s %.1f s\n", what, clockNow() - began); }
    bool toldNear(V at, double r) const { for (auto& [p, q] : told) if (flatLen(p - at) < r && std::fabs(p.y - at.y) < 2.5) return true; return false; }
    static bool has(string n, std::initializer_list<const char*> words) { for (char& c : n) c = tolower(c); for (auto q : words) if (n.find(q) != string::npos) return true; return false; }
    static bool hatch(const Place& p) { return (p.height > 0 && p.height < 1.6) || has(p.name, {"loft", "hoist", "slot", "loading", "trap", "hatch", "lid"}); }
    const WalkLoose* looseAt(int face) const { if (face < 0 || (size_t)face < solid || loose.empty()) return nullptr; auto i = std::upper_bound(loose.begin(), loose.end(), (size_t)face, [](size_t f, const WalkLoose& l) { return f < l.from; }); return i == loose.begin() ? nullptr : &*(i - 1); }
    string piece(int face) const { if (face < 0) return ""; if (auto l = looseAt(face)) return l->name; auto t = w.tagName.find(w.tag[face]); return t == w.tagName.end() ? "" : t->second; }
    int faceNear(V at, double r = 1.5) const { V q; return w.tree.closest(at, r, q, [&](int id) { return m.stuff[w.kind[id]] != Stuff::skirt; }); }
    V turned(double a) const { return {std::cos(a), 0, std::sin(a)}; }
    bool inMesh(double x, double z, double by) const {
        if (!(x > rim.lo[0] + by && x < rim.hi[0] - by && z > rim.lo[2] + by && z < rim.hi[2] - by)) return false; if (inland.empty()) return true;
        int i = (int)std::floor(x - inlandBox.lo[0]), k = (int)std::floor(z - inlandBox.lo[2]); return i >= 0 && k >= 0 && i < inlandWide && k < (int)inland.size() / inlandWide && inland[k * inlandWide + i] > by;
    }
    void findOutline() {
        Box b; for (auto& g : m.grid) b.add(g.box); inlandBox = b; int nx = max(1, (int)std::ceil(b.hi[0] - b.lo[0])), nz = max(1, (int)std::ceil(b.hi[2] - b.lo[2])); vector<char> full((size_t)nx * nz, 0); vector<int> far((size_t)nx * nz, -1), at, then;
        for (auto& g : m.grid) for (int k = 0; k < g.nz; k++) for (int i = 0; i < g.nx; i++) if (g.start[(size_t)k * g.nx + i] != g.start[(size_t)k * g.nx + i + 1]) { int u = (int)(g.x(i) - b.lo[0]), v = (int)(g.z(k) - b.lo[2]); if (u >= 0 && v >= 0 && u < nx && v < nz) full[v * nx + u] = 1; }
        Columns under; bool skirt = false; for (int k = 0; k < 256; k++) skirt |= m.stuff[k] == Stuff::skirt && w.kindName.count(k); if (skirt) { under.build(w, b.lo[0], b.lo[2], b.lo[0] + nx, b.lo[2] + nz, 1.0, [&](int id) { return m.stuff[w.kind[id]] == Stuff::skirt; }); if (!under.hit.empty()) for (int c = 0; c < nx * nz && c < under.nx * under.nz; c++) if (!under.size(c)) full[c] = 0; }
        auto beside = [&](int c, auto fn) { int i = c % nx, k = c / nx; if (i) fn(c - 1); if (i + 1 < nx) fn(c + 1); if (k) fn(c - nx); if (k + 1 < nz) fn(c + nx); };
        for (int c = 0; c < nx * nz; c++) if (!full[c] && (c % nx == 0 || c % nx == nx - 1 || c / nx == 0 || c / nx == nz - 1)) far[c] = 0, at.push_back(c);
        for (size_t k = 0; k < at.size(); k++) beside(at[k], [&](int c) { if (!full[c] && far[c] < 0) far[c] = 0, at.push_back(c); });
        for (int c = 0; c < nx * nz; c++) if (far[c] < 0 && (c % nx == 0 || c % nx == nx - 1 || c / nx == 0 || c / nx == nz - 1)) { double x = b.lo[0] + c % nx, z = b.lo[2] + c / nx; if (x < rim.lo[0] + 1.5 || x > rim.hi[0] - 2.5 || z < rim.lo[2] + 1.5 || z > rim.hi[2] - 2.5) far[c] = 1, then.push_back(c); }
        for (int d = 1; d < 40; d++) { vector<int> next; for (int c : at) beside(c, [&](int e) { if (far[e] < 0) far[e] = d, next.push_back(e); }); if (d == 1) next.insert(next.end(), then.begin(), then.end()); at = next; }
        for (int& v : far) if (v < 0) v = 40; inland = far; inlandWide = nx;
    }

    void readPlan() {
        for (size_t f = 0; f < w.f.size(); f++) if (m.stuff[w.kind[f]] != Stuff::skirt) for (int k = 0; k < 3; k++) rim.add(w.p[w.f[f][k]]);
        if (rim.lo[0] > rim.hi[0]) rim = w.box;
        double land = 0; for (size_t f = 0; f < w.f.size(); f++) if (natural(m.stuff[w.kind[f]]) && w.n[f].y > 0.5) land += w.area[f]; bare = !w.tagName.empty() && land < 3000; if (bare) j.r.text("walk note", say("only %.0f square metres of ground in this file: ways and stairs that run on into other parts end here, so judge reach on the joined world", land));
        plan = j.plan; for (auto& r : plan["roads"].items) { WalkRoad q; q.name = r["name"].str; q.width = r["width"].num; for (auto& p : r["points"].items) q.line.push_back({p[(size_t)0].num, p[(size_t)2].num, p[(size_t)1].num}); q.line = walkCurve(q.line); roads.push_back(q); }
        string laid = j.get("tracks", string()); if (laid.empty() && !roads.empty() && !w.path.empty()) { size_t cut = w.path.rfind('/'); string home = cut == string::npos ? "" : w.path.substr(0, cut + 1), base = cut == string::npos ? w.path : w.path.substr(cut + 1); if (there(home + "cuts.json")) laid = home + "cuts.json"; else if (base == "world.vmsh" && there("Build/Form/cuts.json")) laid = "Build/Form/cuts.json"; }
        if (!laid.empty() && there(laid)) { j.r.text("walk true lines of the roads from", laid); Json real = Json::file(laid); for (auto& r : roads) { const auto& line = real[r.name].items; if (line.size() < 2 || r.line.empty()) continue; vector<V> l; for (auto& p : line) { size_t c = p.items.size(); if (c > 1) l.push_back({p[(size_t)0].num, 0, p[c - 1].num}); } l = walkPaced(l, 0.5); double y = r.line.front().y, all = flatLen(l.back() - l.front()); int lost = 99; WalkSpot at; for (V& q : l) {
                double hope = r.line.front().y + (r.line.back().y - r.line.front().y) * min(1.0, flatLen(q - l.front()) / max(1.0, all)), best = 1e9, to = y; if (lost > 6) { if (m.spot(q.x, q.z, hope, at, 1.0)) to = at.y, lost = 0; }
                else { for (double o : {0.0, 0.5, 1.0}) for (int k = 0; k < (o > 0 ? 8 : 1); k++) if (m.spot(q.x + o * std::cos(k * pi / 4), q.z + o * std::sin(k * pi / 4), y, at, 1.0) && std::fabs(at.y - y) + o < best) best = std::fabs(at.y - y) + o, to = at.y; if (best < 1.6) lost = 0; else lost++, to = y; }
                q.y = y = to; } r.line = l; r.track = true; } }
        vector<double> off; for (auto& r : roads) for (V p : walkPaced(r.line, 3)) { WalkSpot s; if (inMesh(p.x, p.z, 1) && m.spot(p.x, p.z, p.y, s)) off.push_back(std::fabs(s.y - p.y)); }
        if (off.size() > 8 && walkMedian(off) > 4) { add("road", small, w.box.mid(), 1, say("the plan does not belong to this mesh: the ground is %.0f m from the planned road heights in the middle case, so roads, gates and wards of the plan were not judged", walkMedian(off))); plan = Json(); roads.clear(); }
        ringed = plan["ring"].size() > 2; if (ringed) for (auto& q : plan["ring"].items) castle.add(V{q[(size_t)0].num, 0, q[(size_t)1].num});
        for (auto& r : roads) for (V p : r.line) cropped |= !inMesh(p.x, p.z, 0);
        for (auto& q : w.ways) if (q.line.size() > 1) { vector<V> l; vector<pair<double, double>> z; for (auto& b : q.line) { l.push_back(b.at); z.push_back({b.width, b.height}); } lines.push_back(l); lineSize.push_back(z); lineName.push_back(q.name); lineOwner.push_back(q.part); }
    }
    static Box flatBox(double x0, double z0, double x1, double z1) { Box b; b.lo[0] = x0; b.lo[2] = z0; b.hi[0] = x1; b.hi[2] = z1; b.lo[1] = -1e9; b.hi[1] = 1e9; return b; }
    Box cutTo(Box b) const { for (int k : {0, 2}) { b.lo[k] = max(b.lo[k], rim.lo[k]); b.hi[k] = min(b.hi[k], rim.hi[k]); } b.lo[1] = -1e9; b.hi[1] = 1e9; return b; }
    static bool real(const Box& b) { return b.hi[0] - b.lo[0] > 1 && b.hi[2] - b.lo[2] > 1; }
    void layGrids() {
        vector<Box> fine; Box wide = rim; double fs = j.get("fine", 0.1), bs = j.get("broad", 0.25);
        if (ringed) { Box c = castle; c.grow(15); if (real(cutTo(c))) { fine.push_back(cutTo(c)); keep = 0; } }
        else if ((rim.hi[0] - rim.lo[0]) * (rim.hi[2] - rim.lo[2]) <= 130.0 * 130.0) { fine.push_back(cutTo(rim)); keep = 0; }
        else if (w.named()) { Box b; for (size_t f = 0; f < w.f.size(); f++) if (made(m.stuff[w.kind[f]])) b.add(w.mid((int)f)); if (b.lo[0] < b.hi[0]) { b.grow(8); b = cutTo(b); if (real(b) && (b.hi[0] - b.lo[0]) * (b.hi[2] - b.lo[2]) < 220.0 * 220.0) { fine.push_back(b); keep = 0; } } }
        for (auto& [id, b] : plan["buildings"].keys) { double r = std::hypot(b["size"][(size_t)0].num, b["size"][(size_t)1].num) / 2 + 3, x = b["at"][(size_t)0].num, z = b["at"][(size_t)1].num; Box q = cutTo(flatBox(x - r, z - r, x + r, z + r)); if (real(q)) fine.push_back(q); }
        for (auto& p : w.places) { if (p.what != "door" && p.what != "room" && p.what != "stair") continue; bool in = false; for (auto& b : fine) in |= p.at.x > b.lo[0] + 1 && p.at.x < b.hi[0] - 1 && p.at.z > b.lo[2] + 1 && p.at.z < b.hi[2] - 1; if (!in) { Box q = cutTo(flatBox(p.at.x - 7, p.at.z - 7, p.at.x + 7, p.at.z + 7)); if (real(q)) fine.push_back(q); } }
        for (bool again = true; again;) { again = false; for (size_t a = 0; a < fine.size() && !again; a++) for (size_t b = a + 1; b < fine.size() && !again; b++) { Box q = fine[b]; q.grow(0.6); if (fine[a].lo[0] < q.hi[0] && fine[a].hi[0] > q.lo[0] && fine[a].lo[2] < q.hi[2] && fine[a].hi[2] > q.lo[2]) { fine[a].add(fine[b]); fine.erase(fine.begin() + b); again = true; } } }
        bool whole = false; for (auto& b : fine) whole |= b.lo[0] <= rim.lo[0] + 0.3 && b.lo[2] <= rim.lo[2] + 0.3 && b.hi[0] >= rim.hi[0] - 0.3 && b.hi[2] >= rim.hi[2] - 0.3;
        if (!roads.empty()) { Box b; for (auto& r : roads) for (V p : r.line) b.add(p); for (auto& q : fine) b.add(q); b.grow(6); wide = cutTo(b); }
        double area = (wide.hi[0] - wide.lo[0]) * (wide.hi[2] - wide.lo[2]); bs = max(bs, std::sqrt(area / 6e6));
        if (!whole) m.lay(wide, bs, fine); for (auto& b : fine) m.lay(b, fs, {}); if (!whole && keep == 0) keep = 1;
        findOutline(); m.fence(); clockMark("grids"); m.judge(); clockMark("judged"); part.assign(m.size(), -1); stair.assign(m.size(), 0);
    }
    void ladders() {
        for (auto& p : w.places) if (p.what == "ladder") {
            double foot = p.at.y, top = foot + max(1.5, p.height); uint32_t low = m.nearest(p.at, 1.1, 0.5, 0.5); if (low == walkNone) continue;
            V hole; double best = 1e9; m.around(p.at.x, p.at.z, 0.9 + 0.45 * p.height, [&](uint32_t n, double d) { if (m.y[n] < foot + 0.8 && m.y[n] > foot - 0.6 && m.y[n] + m.head[n] > top - 0.2 + 0.6 && d < best) { best = d; hole = m.pos(n); } }); if (best > 1e8) continue;
            uint32_t up = walkNone; double score = 1e9; m.around(hole.x, hole.z, 1.6, [&](uint32_t n, double d) { if (!m.ok(n) || m.y[n] < foot + 1.4 || m.y[n] > top + 0.35) return; double s = d + 1.5 * std::fabs(m.y[n] - (top - 0.4)); if (s < score) { score = s; up = n; } });
            if (up == walkNone) continue; float t = (float)(2.5 * (m.y[up] - m.y[low])); m.jump[low].push_back({up, t}); m.jump[up].push_back({low, t});
        }
    }
    void reach() {
        vector<uint32_t> seeds; auto seed = [&](V p) { uint32_t n = m.nearest(p, 2.5, 1.6, 1.6); if (n != walkNone) seeds.push_back(n); return n != walkNone; };
        for (auto& r : roads) { vector<V> l = walkPaced(r.line, 0.5); if (l.empty()) continue; if (r.width < 2 && roads.size() > 1) continue; for (int way = 0; way < 2; way++) { V a = way ? l.back() : l.front(); if (ringed && walkInside(plan["ring"], a.x, a.z)) continue; if (inMesh(a.x, a.z, 1.0)) continue; for (size_t i = 0; i < l.size(); i++) { V p = way ? l[l.size() - 1 - i] : l[i]; if (ringed && walkInside(plan["ring"], p.x, p.z)) break; if (inMesh(p.x, p.z, 0.8)) { if (seed(p)) break; if (i > 40) break; } } } }
        if (seeds.empty() && !roads.empty()) for (V p : walkPaced(roads[0].line, 0.5)) if (inMesh(p.x, p.z, 0.5) && !(ringed && walkInside(plan["ring"], p.x, p.z)) && seed(p)) break;
        bool cut = false; if (ringed) for (auto& q : plan["ring"].items) cut |= !inMesh(q[(size_t)0].num, q[(size_t)1].num, 1);
        if (cut) for (uint32_t n = 0; n < m.size(); n++) if (m.ok(n) && m.head[n] > 90 && (m.mark[n] & walkWild)) { V p = m.pos(n); if (inMesh(p.x, p.z, 1) && !inMesh(p.x, p.z, 2)) seeds.push_back(n); }
        if (seeds.empty()) {
            vector<uint32_t> st, best; double most = 0; vector<char> seen(m.size(), 0);
            for (uint32_t n = 0; n < m.size(); n++) { if (seen[n] || !m.ok(n) || m.head[n] < 90) continue; double area = 0; st = {n}; seen[n] = 1; while (!st.empty()) { uint32_t a = st.back(); st.pop_back(); area += m.head[a] > 90 ? m.gridArea(a) : 0; m.next(a, [&](uint32_t b, double) { if (!seen[b]) { seen[b] = 1; st.push_back(b); } }); } if (area > most) { most = area; best = {n}; } }
            seeds = best;
        }
        m.go(seeds, m.time, m.from, [](uint32_t) { return false; });
        for (uint32_t n = 0; n < m.size(); n++) if (m.time[n] < 1e29f) m.mark[n] |= walkGot;
    }
    void trace(uint32_t n) { while (n != walkNone && !(m.mark[n] & walkWay)) { m.mark[n] |= walkWay; ways.push_back(n); n = m.from[n]; } }

    int partOf(uint32_t n) {
        if (part[n] >= 0) return part[n]; int id = (int)partArea.size(); double area = 0; vector<uint32_t> st{n}; part[n] = id;
        while (!st.empty()) { uint32_t a = st.back(); st.pop_back(); area += m.gridArea(a); m.next(a, [&](uint32_t b, double) { if (part[b] < 0) { part[b] = id; st.push_back(b); } }); }
        partArea.push_back(area); partStop.push_back({}); return id;
    }
    void findEscapes() {
        const float never = 1e30f; exitCost.assign(m.size(), never); exitTo.assign(m.size(), walkNone); using Q = pair<float, uint32_t>; std::priority_queue<Q, vector<Q>, std::greater<Q>> q;
        auto spread = [&](uint32_t b, float t) {
            uint32_t past = exitTo[b]; bool shut = past != walkNone && m.walled(b) && std::fabs(m.y[past] - m.y[b]) <= 0.8f; int k = m.home(b); double land = (m.mark[b] & walkStand ? 0 : 3) + (m.has(b, walkPass) && m.head[b] >= 1.5 ? 0 : 6) + (m.walled(b) ? 4 : 0);
            auto offer = [&](uint32_t a, float v) { if (!(m.mark[a] & walkGot) && v < exitCost[a]) { exitCost[a] = v; exitTo[a] = b; q.push({v, a}); } };
            for (int d8 = 0; d8 < 8; d8++) m.beside(b, k, d8, [&](int f, int c, double d) {
                for (uint32_t a = m.grid[f].start[c]; a < m.grid[f].start[c + 1]; a++) {
                    if (m.mark[a] & walkGot) continue; double dy = std::fabs(m.y[a] - m.y[b]); if (dy > 30 || (shut && dy <= 0.8) || min(m.y[a] + m.head[a], m.y[b] + m.head[b]) - max(m.y[a], m.y[b]) < 0.5) continue;
                    offer(a, (float)(t + d + land + (dy > 0.42 ? 25 + 25 * (dy - 0.42) : m.link(a, b, d) ? 0 : 4)));
                }
            });
            if (!m.jump.empty()) { auto it = m.jump.find(b); if (it != m.jump.end()) for (auto& [a, v] : it->second) offer(a, t + v); }
        };
        for (uint32_t n = 0; n < m.size(); n++) if (m.mark[n] & walkGot) spread(n, 0);
        while (!q.empty()) { auto [t, a] = q.top(); q.pop(); if (t <= exitCost[a]) spread(a, t); }
    }
    bool escape(uint32_t s, vector<uint32_t>& path) const { path.clear(); for (uint32_t n = s; n != walkNone && path.size() < 2000000; n = exitTo[n]) path.push_back(n); return m.mark[path.back()] & walkGot; }
    WalkStop explain(const vector<uint32_t>& p) const {
        WalkStop s; size_t n = p.size(); auto wrong = [&](size_t i, int& type, double& size) {
            uint32_t a = p[i], b = p[i + 1]; double d = flatLen(m.pos(b) - m.pos(a)), dy = m.y[b] - m.y[a]; if (m.ok(b) && (d > 0.6 || m.link(a, b, d))) return 0.0;
            if (std::fabs(dy) > 0.42) { type = 1; size = dy; return 25 + 25 * std::fabs(dy); } if (m.head[b] < 1.4) { type = 3; size = m.head[b]; return 6 + 6 * (1.4 - m.head[b]); }
            if (!(m.mark[b] & walkStand)) { type = 2; size = m.tilt[b]; return 5.0; } if (!(m.mark[b] & walkPass)) { type = 4; return 4.0; } type = 5; size = dy; return 3.0; };
        for (size_t i = 0; i + 1 < n; i++) {
            int type = 0; double size = 0, cost = wrong(i, type, size); if (cost <= 0) continue; size_t at = i, end = i; double gone = 0;
            for (size_t k = i + 1; k + 1 < n && gone < 1.6; k++) { gone += flatLen(m.pos(p[k + 1]) - m.pos(p[k])); int t2 = 0; double s2 = 0, c2 = wrong(k, t2, s2); if (c2 > 0) end = k; if (c2 > cost) { cost = c2; type = t2; size = s2; at = k; } }
            V q = m.pos(p[at]); s.found = true; s.at = q; s.face = m.face[p[at + 1]]; s.size = std::fabs(size);
            if (type == 2 || type == 1) { size_t a = at, b = at + 1; auto rough = [&](size_t k) { int t2 = 0; double s2 = 0; wrong(k, t2, s2); return t2 == 1 || t2 == 2; }; while (a > 0 && rough(a - 1)) a--; while (b + 1 < n && rough(b)) b++; double rise = m.y[p[b]] - m.y[p[a]], run = 0; for (size_t k = a; k < b; k++) run += flatLen(m.pos(p[k + 1]) - m.pos(p[k])); s.at = m.pos(p[a]); s.size = std::fabs(rise);
                if (type == 1 && b - a <= 3) s.why = say("a step %s of %.2f m, and a man climbs 0.40 m at most", rise > 0 ? "up" : "down", std::fabs(rise)); else if (std::fabs(rise) < 0.2) s.why = say("%.1f m with nothing level enough to stand on, up to %.0f degrees", max(0.1, run), size); else s.why = say("a face %.1f m %s at about %.0f degrees, too steep to walk", std::fabs(rise), rise > 0 ? "up" : "down", degrees(std::atan2(std::fabs(rise), max(0.1, run)))); s.grave = true; }
            else if (type == 3) { double low = 9; size_t b = at + 1; for (size_t k = at + 1; k <= end + 1 && k < n; k++) if (m.head[p[k]] < low) { low = m.head[p[k]]; b = k; } s.at = m.pos(p[b]); s.size = low; s.why = say("only %.2f m of head room, and he must have 1.4 m even when stooping", low); }
            else if (type == 4) { double wide = 9; size_t b = at + 1; for (size_t k = at + 1; k <= end + 1 && k < n; k++) { double c = m.chord(m.pos(p[k]), 24, 1.0, 0.5, clamp(m.head[p[k]] - 0.35, 1.05, 1.5)); if (c < wide) { wide = c; b = k; } } s.at = m.pos(p[b]); s.size = wide; s.why = wide < 0.62 ? say("a gap only %.2f m wide, and a man in armour needs 0.62 m", wide) : string("something at knee to chest height that fills the way"); }
            else s.why = say("a rough step of %.2f m with no foothold", std::fabs(size));
            return s;
        }
        return s;
    }

    vector<uint32_t> nodesAt(const WalkGoal& g) const {
        vector<pair<double, uint32_t>> all; m.around(g.at.x, g.at.z, g.reach, [&](uint32_t n, double d) { double dy = m.y[n] - g.at.y; if (m.ok(n) && dy >= -g.down && dy <= g.up) all.push_back({d + 0.5 * std::fabs(dy), n}); });
        std::sort(all.begin(), all.end()); vector<uint32_t> out, seen; V eye = g.at + V{0, 1.0, 0}; bool air = w.inAir(eye);
        for (auto& [d, n] : all) { out.push_back(n); if (seen.size() > 1600) break; if (!air) continue; V to = m.pos(n) + V{0, 1.0, 0} - eye; double l = len(to); if (l < 0.12 || !w.tree.blocked(eye, to * (1 / l), 1e-4, l)) seen.push_back(n); }
        return seen.empty() ? out : seen;
    }
    bool partHere(const string& owner) const { if (w.tagOwner.empty()) return true; for (auto& [k, o] : w.tagOwner) if (o == owner) return true; return false; }
    bool pieceHere(const string& piece) const { for (auto& [k, n] : w.tagName) if (n.rfind(piece, 0) == 0) return true; return false; }
    void setGoals() {
        static const map<string, array<double, 3>> known = {{"gate", {1.2, 0.6, 0.6}}, {"door", {0.8, 0.6, 0.6}}, {"stair", {1.0, 0.6, 0.6}}, {"room", {2.5, 0.5, 0.5}}, {"floor", {2.5, 0.5, 0.5}}, {"hall", {2.5, 0.5, 0.5}}, {"walk", {1.2, 0.5, 0.5}}, {"ramp", {1.5, 0.6, 0.6}}, {"ladder", {1.0, 0.5, 0.5}}, {"cave", {2.0, 1.2, 1.2}}, {"well", {2.2, 0.6, 2.2}}, {"hearth", {1.8, 0.5, 1.6}}, {"bridge", {1.5, 0.8, 0.8}}, {"steps", {1.2, 0.6, 0.6}}};
        for (size_t i = 0; i < w.places.size(); i++) { auto& p = w.places[i]; auto k = known.find(p.what); if (k == known.end() || !inMesh(p.at.x, p.at.z, 0.4)) continue; WalkGoal g; g.what = p.what; g.name = walkPlain(p.name); g.owner = p.owner; g.at = p.at; g.reach = k->second[0]; g.up = k->second[1]; g.down = k->second[2]; g.list = (int)i; g.door = p.what == "door" || p.what == "gate"; g.grade = p.what == "well" || p.what == "hearth" || p.what == "ladder" || p.what == "cave" ? bad : blocks; if (p.what == "cave") { bool climb = false; for (size_t c = 0; c < lines.size(); c++) climb |= lineName[c] == p.name && climbing(c); if (climb) continue; } if (g.door && has(p.name, {"wicket", "creep", "dog"})) continue; if (g.door && hatch(p)) g.grade = p.height < 1.6 ? small : bad; goals.push_back(g); }
        auto near = [&](V at, const char* a, const char* b, double r) { for (auto& p : w.places) if ((p.what == a || p.what == b) && flatLen(p.at - at) < r && std::fabs(p.at.y - at.y) < 2) return true; return false; };
        for (auto& [id, g] : plan["gates"].keys) { V at{g["at"][(size_t)0].num, g["sill"].num, g["at"][(size_t)1].num}; if (!inMesh(at.x, at.z, 1) || near(at, "gate", "door", 3) || (!w.tagName.empty() && !pieceHere("gate/" + id))) continue; WalkGoal q; q.what = "gate"; q.name = g["name"].str; q.at = at; q.reach = max(1.5, g["width"].num / 2); q.up = q.down = 1.0; q.owner = g["owner"].str; goals.push_back(q); }
        for (auto& [id, t] : plan["towers"].keys) { V at{t["at"][(size_t)0].num, t["top"].num, t["at"][(size_t)1].num}; if (!inMesh(at.x, at.z, 1) || (!w.tagName.empty() && !pieceHere("tower/" + id))) continue; WalkGoal q; q.what = "tower top"; q.name = t["name"].str; q.at = at; q.reach = max(1.0, t["radius"].num - 0.9); q.up = q.down = 0.8; q.owner = "towers"; if (m.nearest(at, q.reach, 1, 1, 0) == walkNone && w.tagName.empty()) continue; goals.push_back(q); }
        const Json& big = plan["great_tower"]; if (big["top"]) { V at{big["at"][(size_t)0].num, big["top"].num, big["at"][(size_t)1].num}; if (inMesh(at.x, at.z, 1) && m.nearest(at, 4, 1, 1, 0) != walkNone) { WalkGoal q; q.what = "tower top"; q.name = big["name"].str; q.at = at; q.reach = 5; q.up = q.down = 0.9; q.owner = "keep"; goals.push_back(q); } }
    }
    void judgeGoals() {
        for (auto& g : goals) { auto n = nodesAt(g); if (n.empty()) { WalkGoal h = g; h.reach *= 1.6; n = nodesAt(h); } if (n.empty()) continue; g.best = n[0]; for (uint32_t b : n) if (m.mark[b] & walkGot) { g.best = b; g.got = true; break; } if (!g.got || g.what == "hearth") continue; uint32_t from = g.best; if (!g.door) for (V p = m.pos(from); from != walkNone && flatLen(m.pos(from) - p) < 0.6;) from = m.from[from]; trace(from); }
    }
    bool alsoHere(const WalkStop& s, const string& text) { if (!s.found) return false; for (const char* kind : {"walk.cannot", "walk.door"}) for (auto& f : pile[kind]) if (f.grade == blocks && flatLen(f.at - s.at) < 1.6 && std::fabs(f.at.y - s.at.y) < 2.5) { f.what += "; also cut off by this: " + text; return true; } return false; }
    void judgeCannot() {
        struct Group { WalkStop stop; vector<int> who; int grade = small; bool door = false; }; vector<Group> group; map<int, int> of; size_t all = 0, got = 0;
        for (size_t i = 0; i < goals.size(); i++) {
            auto& g = goals[i]; if (g.what == "road" || g.what == "ward") continue; all++; if (g.got) { got++; continue; }
            if (g.best == walkNone) {
                uint32_t n = m.nearest(g.at, 1.2, 40, 40, 0); string where = "nothing to stand on is near"; if (n != walkNone) { double dy = m.y[n] - g.at.y; where = std::fabs(dy) > 0.6 ? say("the next surface is %.1f m %s", std::fabs(dy), dy > 0 ? "higher" : "lower") : m.head[n] < 1.5 ? say("the head room is only %.2f m", m.head[n]) : m.tilt[n] > 42 ? say("the surface lies at %d degrees", m.tilt[n]) : "there is no space to stand between the things around it"; }
                if (g.door && toldNear(g.at, 1.5)) continue; add("cannot", g.grade, g.at, 1, say("%s %s: no floor a man can stand on at the listed place; %s", g.what.c_str(), g.name.c_str(), where.c_str()), faceNear(g.at), g.owner); continue;
            }
            int id = partOf(g.best); if (!of.count(id)) { vector<uint32_t> p; WalkStop s; if (escape(g.best, p)) s = explain(p); if (!s.found) { s.at = m.pos(g.best); s.face = m.face[g.best]; } partStop[id] = s; int same = -1; for (size_t k = 0; k < group.size() && s.found; k++) if (group[k].stop.found && len(group[k].stop.at - s.at) < 1.2) same = (int)k; if (same < 0) { group.push_back({}); group.back().stop = s; same = (int)group.size() - 1; } of[id] = same; }
            group[of[id]].who.push_back((int)i); group[of[id]].grade = max(group[of[id]].grade, g.grade);
        }
        for (auto& g : group) {
            string who; for (size_t k = 0; k < g.who.size() && k < 5; k++) who += (k ? ", " : "") + goals[g.who[k]].what + " " + goals[g.who[k]].name; if (g.who.size() > 5) who += say(" and %zu more", g.who.size() - 5);
            auto& first = goals[g.who[0]]; bool covered = g.stop.found && toldNear(g.stop.at, 2.0); if (covered) { for (auto& f : pile["walk.door"]) if (f.grade == blocks && flatLen(f.at - g.stop.at) < 2.6 && std::fabs(f.at.y - g.stop.at.y) < 3) { f.what += "; cut off by this: " + who; f.size = max(f.size, (double)g.who.size()); covered = true; break; } continue; }
            if (g.stop.found) add("cannot", g.grade, g.stop.at, (double)g.who.size(), say("cannot be reached from the road: %s. The way stops here: %s", who.c_str(), g.stop.why.c_str()), g.stop.face, first.owner);
            else { bool room = false; for (int k : g.who) room |= goals[k].what == "room" || goals[k].what == "floor"; add(room ? "room" : "cannot", g.grade, first.at, (double)g.who.size(), say("closed in on all sides, no door or opening at all: %s. A real room has a way in", who.c_str()), g.stop.face, first.owner); }
        }
        j.r.number("walk places that must be reached", (double)all, "%.0f"); if (all) j.r.number("walk places reached, share", (double)got / all, "%.3f");
        size_t many = 0; for (auto& g : group) many += g.who.size(); j.r.number("walk places that cannot be reached", (double)(all - got), "%.0f"); (void)many;
    }

    WalkGauge gauge(const Place& p) const {
        WalkGauge g; double H = p.height > 0.5 ? p.height : 2, lift = min(1.0, 0.5 * H), far = p.what == "gate" || p.width > 2.6 ? 6 : 3; V n{p.nx, 0, p.nz};
        if (len(n) < 0.1) { V side; m.chord(p.at, 24, 4, 0.4, min(1.5, H - 0.3), &side); n = {side.z, 0, -side.x}; } n = unit(n); g.n = n; V s{n.z, 0, -n.x}, base = p.at + V{0, lift, 0}; double shift = 9;
        for (double e : {0.0, 0.2, -0.2, 0.45, -0.45, 0.8, -0.8, 1.2, -1.2}) if (w.inAir(base + n * e, 7 + (int)(e * 10 + 20))) { shift = e; break; }
        if (shift > 8) { g.face = faceNear(p.at); g.mid = p.at; return g; } g.air = true; base = base + n * shift; double t[2] = {far, far}; int hitFace[2] = {-1, -1};
        for (int k = 0; k < 2; k++) for (double h : {-0.45 * lift, 0.0, min(0.5, H - lift - 0.25)}) for (double o : {-0.12, 0.0, 0.12}) { Hit q; if (w.tree.first(base + V{0, h, 0} + s * o, n * (k ? -1 : 1), 1e-5, t[k], q)) { t[k] = q.t; hitFace[k] = q.face; } }
        int cut = max(1, (int)std::floor((t[0] + t[1]) / 0.1)); vector<double> at, wide; double best = 1e9; int low = 0;
        for (int i = 0; i <= cut; i++) { double d = -t[1] + 0.02 + (t[0] + t[1] - 0.04) * i / cut, side[2] = {9, 9}; for (int k = 0; k < 2; k++) for (double h : {-0.5 * lift, 0.0, min(0.5, H - lift - 0.45)}) { Hit q; if (w.tree.first(base + n * d + V{0, h, 0}, s * (k ? -1 : 1), 1e-5, side[k], q)) side[k] = q.t; } at.push_back(d); wide.push_back(side[0] + side[1]); }
        double most = max(2.2 * max(0.6, p.width), p.width + 1.5); for (double reach : {0.45, 0.9, 9.0}) { best = 1e9; for (int i = 0; i <= cut; i++) if (std::fabs(at[i] + shift) <= reach && wide[i] < best - 0.02) best = wide[i], low = i; if (best < most) break; }
        g.wide = wide[low]; int a = low, b = low; while (a > 0 && wide[a - 1] <= g.wide * 1.35 + 0.15) a--; while (b < cut && wide[b + 1] <= g.wide * 1.35 + 0.15) b++;
        V mid = base + n * at[low]; g.frame = g.wide < most; if (!g.frame && min(t[0], t[1]) < 0.6) { int k = t[0] < t[1] ? 0 : 1; g.face = hitFace[k]; g.mid = p.at; if (g.face >= 0 && m.stuff[w.kind[g.face]] == Stuff::timber) g.leaf = true; g.air = false; return g; } g.front = t[0] - at[b]; g.behind = t[1] + at[a]; g.ends[0] = b == cut ? t[0] + shift : -1; g.ends[1] = a == 0 ? t[1] - shift : -1; if (t[0] >= far - 1e-9) g.front = 9; if (t[1] >= far - 1e-9) g.behind = 9;
        int near = g.front < g.behind ? 0 : 1; if (min(g.front, g.behind) < 0.6 && hitFace[near] >= 0) { g.leaf = m.stuff[w.kind[hitFace[near]]] == Stuff::timber; g.face = hitFace[near]; }
        double floor = p.at.y; int id = -1; m.under(mid, 12, floor, &id); if (g.face < 0) g.face = id; g.sill = floor; g.mid = {mid.x, floor, mid.z}; for (int i = a; i <= b; i++) { V q = base + n * at[i]; double f; Hit h; if (!m.under(q, 12, f)) continue; if (w.tree.first(q, {0, 1, 0}, 1e-5, 12, h)) g.tall = min(g.tall, q.y + h.t - f); }
        vector<pair<double, double>> run; for (double d = max(-t[1] + 0.03, at[a] - 1.0); d <= min(t[0] - 0.03, at[b] + 1.0) + 1e-9; d += 0.05) { V q = base + n * d; double f = q.y - 12; if (!m.under(q, 12, f) && !inMesh(q.x, q.z, 0.5)) break; run.push_back({d, f}); }
        for (size_t i = 1; i + 1 < run.size(); i++) for (size_t e = i + 1; e < run.size() && e <= i + 4; e++) { double lip = min(run[i - 1].second, run[e].second); if (lip > run[i].second + 0.12 && std::fabs(run[i - 1].second - run[e].second) < 0.3) { run[i].second = lip; break; } }
        for (size_t i = 1; i + 1 < run.size(); i++) if (run[i].first > at[a] - 0.35 && run[i].first < at[b] + 0.35) { double side[2] = {1e9, 1e9}; for (size_t e = i > 9 ? i - 9 : 0; e < min(run.size(), i + 10); e++) if (e != i) side[e > i] = min(side[e > i], run[e].second); double up = run[i].second - max(side[0], side[1]); if (up > g.slab) g.slab = up, g.slabAt = {(base + n * run[i].first).x, run[i].second, (base + n * run[i].first).z}; }
        for (size_t i = 1; i < run.size(); i++) { auto [d, f] = run[i]; double low_ = run[i > 1 ? i - 2 : 0].second, up = f - low_; V q = base + n * d; q.y = max(f, low_); if (std::fabs(up) > std::fabs(g.step) + 1e-6) g.step = up, g.stepAt = q; if (d > at[a] - 0.35 && d < at[b] + 0.35 && std::fabs(up) > std::fabs(g.trip) + 1e-6) g.trip = up, g.tripAt = q; }
        uint32_t s0 = m.nearest(g.mid, 0.45, 0.5, 0.5); if (s0 != walkNone) { double to[2] = {0, 0}, turn[2] = {0, 0}, deep[2] = {at[b] - at[low] + 0.55, at[low] - at[a] + 0.55}; std::set<uint32_t> seen{s0}; vector<uint32_t> st{s0}; while (!st.empty() && seen.size() < 4000) { uint32_t e = st.back(); st.pop_back(); double on = dot(m.pos(e) - g.mid, n); to[0] = max(to[0], on); to[1] = max(to[1], -on); if (std::fabs(on) > 0.15) { int k = on > 0 ? 0 : 1; turn[k] = max(turn[k], std::fabs(dot(m.pos(e) - g.mid, s))); } m.next(e, [&](uint32_t c, double) { V q = m.pos(c) - g.mid; if (flatLen(q) < max(deep[0], deep[1]) + 0.9 && std::fabs(q.y) < 1.7 && seen.insert(c).second) st.push_back(c); }); } g.through = true; for (int k = 0; k < 2; k++) g.through &= to[k] > deep[k] || turn[k] > g.wide / 2 + 0.35; }
        return g;
    }
    static string blind(const WalkGauge& q) { bool out = q.front < q.behind; double run = q.ends[out ? 0 : 1]; if (run > 0) return say("the way %s it ends in solid stone after %.1f m and a man cannot turn off", out ? "in front of" : "behind", run); return say("a wall stands %.2f m straight %s it; a man needs 0.7 m to turn", min(q.front, q.behind), out ? "in front of" : "behind"); }
    void judgeDoors() {
        for (auto& g : goals) {
            if (!g.door || g.list < 0) continue; const Place& p = w.places[g.list]; WalkGauge q = gauge(p); vector<string> why; int grade = 0; double size = 0; auto note = [&](int gr, double s, const string& t) { why.push_back(t); grade = max(grade, gr); size = max(size, s); }; bool drop = hatch(p);
            if (!q.air) note(blocks, 2, q.leaf ? "shut by timber that is part of the solid mesh; a door leaf must be a copy that can swing" : "there is no opening here, only solid wall"); else {
                if (!q.frame) { if (g.what == "door" && !drop) note(bad, 1, say("no wall or frame stands round it: the free width is %.1f m and the list says %.2f", min(9.9, q.wide), p.width)); }
                else {
                    double by = q.wide - p.width; bool less = p.width > 0 && by < -max(0.10, 0.12 * p.width); int how = q.wide < 0.58 ? (q.through ? bad : blocks) : less && (q.wide < 0.62 || q.wide < 0.70 * p.width) ? bad : small;
                    if (less) note(how, 1, say("the opening is %.2f m wide, the list says %.2f", q.wide, p.width)); else if (q.wide < 0.58) note(how, 1, say("only %.2f m wide; a man in armour needs 0.62", q.wide)); else if (q.wide < 0.83) note(small, 0.4, say("%.2f m wide; the contract asks for 0.85 m free at least", q.wide)); else if (p.width > 0 && by > max(0.18, 0.18 * p.width)) note(small, 0.5, say("the opening is %.2f m wide, the list says %.2f", q.wide, p.width));
                    if (q.slab > 0.4) note(q.slab > 0.55 ? blocks : bad, q.slab, say("something %.2f m high stands across the doorway and must be climbed over", q.slab)); else if (q.tall < 9 && !(p.height > 0 && p.height < 1.6)) { if (q.tall < 1.86) note(q.tall < 1.65 ? bad : small, 0.8, say("%.2f m high; a man in a helmet is 1.95 m and the contract asks for that much free", q.tall)); else if (p.height > 0 && std::fabs(q.tall - p.height) > max(0.2, 0.12 * p.height)) note(small, 0.4, say("%.2f m high, the list says %.2f", q.tall, p.height)); }
                    if (min(q.front, q.behind) < 0.6 && !q.through) note(q.ends[q.front < q.behind ? 0 : 1] > 1.5 ? small : blocks, 1, q.leaf ? say("shut by timber %.2f m from the frame that is part of the solid mesh; a door leaf must be a copy that can swing", min(q.front, q.behind)) : blind(q));
                }
                if (q.through) q.step = q.trip, q.stepAt = q.tripAt; double st = std::fabs(q.step); bool out = dot(q.stepAt - q.mid, q.n) > 0;
                if (st > 0.42 && q.through) st = 0; if (st > 0.42) note(drop ? small : blocks, st, say("cannot be entered: the ground %s is %s%.2f m %s the sill; a real door has steps or a threshold level with the ground", out ? "outside" : "inside", st > 11 ? "more than " : "", st, (out ? q.step < 0 : q.step > 0) ? "below" : "above")); else if (st > 0.245) note(bad, st, say("a sill or step of %.2f m to trip on %s; real thresholds stand 0.05 to 0.2 m up", st, out ? "outside" : "inside"));
            }
            if (why.empty()) continue; string text = g.what + " " + g.name + ": "; for (size_t k = 0; k < why.size(); k++) text += (k ? "; " : "") + why[k]; V at = q.air && q.slab > 0.4 ? q.slabAt : q.air && std::fabs(q.step) > 0.245 && std::fabs(q.step) < 5 ? q.stepAt : q.air ? q.mid : p.at; add("door", grade, at, size, text, q.face, p.owner); if (grade >= small) told.push_back({at, grade}), told.push_back({p.at, grade});
        }
    }

    void findFlights() {
        flat.assign(m.size(), -1); vector<uint32_t> st;
        auto fit = [&](uint32_t n) { return (m.mark[n] & walkMade) && m.tilt[n] <= 22 && m.head[n] >= 1.0 && m.stuff[w.kind[m.face[n]]] != Stuff::roof; };
        for (auto& g : m.grid) { if (!g.fine()) continue; uint32_t end = g.start.back();
            for (uint32_t s = g.base; s < end; s++) { if (flat[s] >= 0 || !fit(s)) continue; int id = (int)flats.size(); flats.push_back({}); WalkFlat q; st = {s}; flat[s] = id;
                while (!st.empty()) { uint32_t a = st.back(); st.pop_back(); q.count++; if (q.count <= 520) q.nodes.push_back(a); int i = m.cell[a] % g.nx, k = m.cell[a] / g.nx; for (int d = 0; d < 8; d++) { int u = i + walkDx[d], v = k + walkDz[d]; if (!g.in(u, v)) continue; for (uint32_t b = g.start[v * g.nx + u]; b < g.start[v * g.nx + u + 1]; b++) if (flat[b] < 0 && fit(b) && std::fabs(m.y[b] - m.y[a]) <= 0.04f) { flat[b] = id; st.push_back(b); } } }
                if (q.count > 520) { q.nodes.clear(); q.nodes.shrink_to_fit(); } else { vector<double> ys; for (uint32_t a : q.nodes) { V p = m.pos(a); q.x += p.x / q.count; q.z += p.z / q.count; ys.push_back(p.y); } q.y = walkMedian(ys); } flats[id] = std::move(q); } }
        struct Touch { int other, count; double y, x, z; }; each(flats.size(), [&](size_t id) {
            auto& f = flats[id]; if (f.nodes.size() < 4) return; vector<Touch> up, down;
            for (uint32_t a : f.nodes) { const WalkGrid& g = m.grid[m.home(a)]; int i = m.cell[a] % g.nx, k = m.cell[a] / g.nx;
                for (int d = 0; d < 8; d++) for (int s = 1; s <= 3; s++) { int u = i + walkDx[d] * s, v = k + walkDz[d] * s; if (!g.in(u, v)) break; bool stop = false;
                    for (uint32_t b = g.start[v * g.nx + u]; b < g.start[v * g.nx + u + 1] && !stop; b++) { if (flat[b] == (int)id) { stop = true; break; } double dy = m.y[b] - m.y[a]; bool ground = flat[b] < 0; if (std::fabs(dy) < 0.08 || std::fabs(dy) > 0.55 || (ground && !(m.mark[b] & walkWild)) || min(m.y[a] + m.head[a], m.y[b] + m.head[b]) - max(m.y[a], m.y[b]) < 1.0) continue; stop = true; auto& l = dy > 0 ? up : down; int who = ground ? -2 : flat[b]; auto it = std::find_if(l.begin(), l.end(), [&](const Touch& t) { return t.other == who; }); if (it == l.end()) { l.push_back({who, 0, 0, 0, 0}); it = l.end() - 1; } V p = m.pos(b); it->count++; it->y += p.y; it->x += p.x; it->z += p.z; }
                    if (stop) break; } }
            auto pick = [&](vector<Touch>& l, int& to, double& yy, V& at) { const Touch* best = nullptr; for (auto& t : l) if (!best || t.count > best->count) best = &t; if (!best || best->count < 3) return; to = best->other; yy = best->y / best->count; at = {best->x / best->count, yy, best->z / best->count}; };
            pick(up, f.up, f.upY, f.upAt); pick(down, f.down, f.downY, f.downAt);
        }, 64);
        vector<char> used(flats.size(), 0); auto small_ = [&](int k) { return k >= 0 && flats[k].nodes.size() >= 4; };
        for (size_t s = 0; s < flats.size(); s++) {
            if (used[s] || !small_((int)s)) continue; int a = (int)s; std::set<int> been{a}; while (small_(flats[a].down) && flats[flats[a].down].up == a && !been.count(flats[a].down)) { a = flats[a].down; been.insert(a); }
            vector<int> chain; for (int k = a; small_(k) && !used[k];) { used[k] = 1; chain.push_back(k); int u = flats[k].up; if (!small_(u) || flats[u].down != k) break; k = u; }
            if (chain.size() < 2) continue; vector<double> area; for (int k : chain) area.push_back(flats[k].count); double mid = walkMedian(area); vector<int> run;
            auto close = [&](int low, int top) { if (run.size() >= 2) build(run, low, top); run.clear(); };
            int low = flats[chain[0]].down; for (size_t i = 0; i < chain.size(); i++) { int k = chain[i]; if (flats[k].count > 2.1 * mid && flats[k].count > 35) { close(low, k); low = k; } else run.push_back(k); } close(low, flats[chain.back()].up);
        }
    }
    double edge(V a, V b, double ya, double yb) const { double lo = 0, hi = 1, cut = (ya + yb) / 2, top = max(ya, yb) + 0.9; for (int k = 0; k < 11; k++) { double t = (lo + hi) / 2, f; V q = a + (b - a) * t; q.y = top; if (!m.under(q, 4, f)) f = min(ya, yb); ((f > cut) == (yb > ya) ? hi : lo) = t; } return (lo + hi) / 2; }
    void build(const vector<int>& run, int low, int top) {
        WalkFlight f; f.step = run; f.low = low; f.top = top; for (int k : run) f.mid.push_back({flats[k].x, flats[k].y, flats[k].z}); size_t n = run.size(); auto& a = flats[run[0]]; auto& z = flats[run[n - 1]]; bool lowOn = a.down != -1, topOn = z.up != -1;
        if (n - 1 + lowOn + topOn < 3) return; V u = unit(V{f.mid[n - 1].x - f.mid[0].x, 0, f.mid[n - 1].z - f.mid[0].z}); f.straight = n > 1; for (V p : f.mid) { V d = p - f.mid[0]; f.straight &= std::fabs(d.x * u.z - d.z * u.x) < 0.14; }
        for (size_t i = 0; i + 1 < n; i++) if (dot(unit(V{f.mid[i + 1].x - f.mid[i].x, 0, f.mid[i + 1].z - f.mid[i].z}), i ? unit(V{f.mid[i].x - f.mid[i - 1].x, 0, f.mid[i].z - f.mid[i - 1].z}) : unit(V{f.mid[1].x - f.mid[0].x, 0, f.mid[1].z - f.mid[0].z})) < 0.3) return;
        vector<V> cut; V centre; for (V p : f.mid) centre = centre + p * (1.0 / n); auto on = [&](V p) { if (!f.straight) return p; double t = dot(V{p.x - centre.x, 0, p.z - centre.z}, u); return V{centre.x + u.x * t, p.y, centre.z + u.z * t}; };
        auto put = [&](V p, V q) { p = on(p); q = on(q); double t = edge(p, q, p.y, q.y); V c = p + (q - p) * t; c.y = 0; cut.push_back(c); f.rise.push_back(q.y - p.y); };
        if (lowOn) put(a.downAt, f.mid[0]); for (size_t i = 0; i + 1 < n; i++) put(f.mid[i], f.mid[i + 1]); if (topOn) put(f.mid[n - 1], z.upAt); for (size_t i = 0; i + 1 < cut.size(); i++) f.going.push_back(len(cut[i + 1] - cut[i]));
        double g = walkMedian(f.going); if (g > 0.62 || g < 0.07) return; for (auto& p : w.places) if (p.what == "ladder" && flatLen(p.at - f.mid[n / 2]) < 1.5 && f.mid[n / 2].y > p.at.y - 0.5 && f.mid[n / 2].y < p.at.y + p.height + 0.6 && g < 0.2) return; vector<double> wide; size_t pass = 0; for (int k : run) { wide.push_back(flats[k].count * 0.01 / max(0.1, g)); bool p = false; for (uint32_t b : flats[k].nodes) { p |= m.ok(b); f.used |= (m.mark[b] & walkGot) != 0; } pass += p; } f.wide = walkMedian(wide); if (f.wide < 0.33 || pass * 2 < n || (f.wide < 0.62 && g < 0.16)) return;
        size_t cut_ = 0, laid = 0; vector<double> lean; for (int k : run) { auto& q = flats[k]; int kind = w.kind[m.face[q.nodes[q.nodes.size() / 2]]]; cut_ += m.tread[kind]; laid += m.tread[kind] || m.stuff[kind] == Stuff::paving || m.stuff[kind] == Stuff::timber; double lo = 1e9, hi = -1e9; for (uint32_t b : q.nodes) lo = min(lo, (double)m.y[b]), hi = max(hi, (double)m.y[b]); lean.push_back(hi - lo); } if (walkMedian(lean) > 0.6 * walkMedian(f.rise)) return;
        f.node = flats[run[n / 2]].nodes[flats[run[n / 2]].nodes.size() / 2]; double best = !m.treads || laid * 2 >= n ? 3.2 : 1.0; for (auto& p : w.places) if (p.what == "stair" || p.what == "steps" || p.what == "ramp") for (V q : f.mid) if (flatLen(p.at - q) < best && p.at.y > f.mid[0].y - 1.6 && p.at.y < f.mid[n - 1].y + 1.2) { best = flatLen(p.at - q); f.name = walkPlain(p.name); f.listed = true; }
        bool drawn = false, along = false; for (size_t i = 0; i < lines.size() && f.listed; i++) if (walkPlain(lineName[i]) == f.name) { drawn = true; for (V p : walkPaced(lines[i], 0.4)) for (V q : f.mid) along |= flatLen(p - q) < 1 && std::fabs(p.y - q.y) < 1.5; } if (drawn && !along) f.listed = false, f.name.clear();
        for (size_t i = 0; i < lines.size() && !f.listed; i++) for (V p : walkPaced(lines[i], 0.4)) for (V q : f.mid) if (flatLen(p - q) < 1.2 && std::fabs(p.y - q.y) < 1.5) { f.listed = true; f.name = walkPlain(lineName[i]); }
        if (has(f.name, {"ladder", "flue", "chimney", "drain", "chute", "shaft"})) return; if (!f.listed && m.treads && cut_ * 2 < n && !(n >= 5 && f.used && laid * 2 >= n)) return; if (!f.listed && f.rise.size() < 4 && !w.places.empty()) return;
        for (int k : run) for (uint32_t b : flats[k].nodes) stair[b] = 1; flights.push_back(f);
    }
    size_t beyond(const WalkFlight& f, bool up) const {
        std::set<uint32_t> own, seen; int skip = up ? f.step[0] : f.step.back(); for (int k : f.step) if (k != (up ? f.step.back() : f.step[0])) for (uint32_t n : flats[k].nodes) own.insert(n); (void)skip; vector<uint32_t> st; for (uint32_t n : flats[up ? f.step.back() : f.step[0]].nodes) if (m.ok(n)) st.push_back(n); if (st.empty()) return 9999;
        size_t start = st.size(); for (uint32_t n : st) seen.insert(n); while (!st.empty() && seen.size() < start + 160) { uint32_t a = st.back(); st.pop_back(); m.next(a, [&](uint32_t b, double) { if (!own.count(b) && seen.insert(b).second) st.push_back(b); }); } return seen.size() - start;
    }
    bool eased(int id, double usual, bool up) const {
        for (uint32_t n : flats[id].nodes) { V p = m.pos(n); bool near = false; m.around(p.x, p.z, 0.36, [&](uint32_t b, double d) { double dy = (m.y[b] - p.y) * (up ? 1 : -1); if (flat[b] == id || !(m.mark[b] & walkStand)) return; near |= dy > 0.08 && dy < usual + 0.05; near |= !up && d < 0.31 && flat[b] < 0 && (m.mark[b] & walkWild) && dy > -0.12 && dy < 0.30; }); if (near) return true; }
        return false;
    }
    void judgeFlights() {
        size_t steps = 0, even = 0; bool blind = w.places.empty(); auto add = [&](const char* kind, int grade, V at, double size, const string& text, int face) { this->add(kind, blind ? small : grade, at, size, text, face); }; for (auto& f : flights) {
            size_t n = f.rise.size(); steps += n; if ((blind && n < 6) || has(f.name, {"mounting"})) continue; double r = walkMedian(f.rise), g = walkMedian(f.going); V at = f.mid[f.mid.size() / 2]; string who = f.name.empty() ? say("a flight of %zu steps", n) : say("%s (%zu steps)", f.name.c_str(), n); int face = m.face[f.node]; auto& z = flats[f.step.back()]; auto& a = flats[f.step[0]]; bool soft = a.down != -1 && ((a.down == -2 && f.rise[0] < 0.30) || (std::fabs(f.rise[0] - r) > 0.08 && eased(f.step[0], r, false))), softTop = z.up != -1 && std::fabs(f.rise.back() - r) > 0.08 && eased(f.step.back(), r, true);
            size_t out = 0, rough = 0; double worst = r; size_t where = 0; for (size_t i = 0; i < n; i++) { double v = f.rise[i]; if ((i == 0 && soft) || (i + 1 == n && softTop)) continue; if (v < 0.13 || v > 0.248) out++; if (std::fabs(v - r) > 0.04 && i > 0 && i + 1 < n) rough++; if (std::fabs(v - 0.19) > std::fabs(worst - 0.19)) { worst = v; where = i; } } auto stepAt = [&](size_t i) { bool low = a.down != -1; size_t k = low ? i : i + 1; return f.mid[min(k, f.mid.size() - 1)]; };
            if (worst > 0.30) add("step", worst > 0.42 ? blocks : bad, stepAt(where), worst, std::fabs(worst - r) < 0.05 ? say("%s: its steps are %.2f m high; a man climbs 0.25 with ease and 0.40 at most", who.c_str(), r) : say("%s: one riser is %.2f m where the others are %.2f; a man climbs 0.25 with ease and 0.40 at most", who.c_str(), worst, r), face);
            else if (n >= 5 ? out * 5 > n || out > 3 : out > 1 && (worst > 0.27 || worst < 0.10)) add("step", n >= 5 ? bad : small, at, std::fabs(worst - r) + 0.1, say("%s: %zu of %zu risers are outside 0.14 to 0.24 m, the worst %.2f m; usual castle steps are 0.17 to 0.21", who.c_str(), out, n, worst), face);
            if (rough >= 2 && rough * 100 > 18 * n) add("step", bad, at, 0.2, say("%s: %zu of %zu risers differ by more than 4 cm from the usual %.2f m; even worn old stairs keep 9 in 10 within that", who.c_str(), rough, n, r), face);
            size_t shallow = 0, deep = 0; double least = 9, most = 0; for (double v : f.going) { shallow += v < (f.straight ? 0.215 : 0.17); deep += v > 0.40; most = max(most, v); } for (size_t i = 1; i + 1 < f.going.size(); i++) least = min(least, f.going[i]); if (least > 8) least = g;
            if (!f.going.empty()) { if (least < 0.12 || g < 0.17) add("step", bad, at, 0.4, say("%s: %s%.2f m deep on the walking line, no foothold; a boot is 0.3 m long and old winders keep 0.2 there", who.c_str(), f.straight ? "treads down to " : "winders down to ", least), face); else if (n >= 5 && (shallow * 4 > f.going.size() || deep * 3 > f.going.size())) add("step", small, at, 0.2, say("%s: %zu of %zu treads are outside %s to 0.36 m, from %.2f to %.2f m", who.c_str(), shallow + deep, f.going.size(), f.straight ? "0.22" : "0.18", least, most), face); }
            if (n >= 4) for (int end = 0; end < 2; end++) { double v = end ? f.rise.back() : f.rise[0]; int to = end ? z.up : a.down; if (to == -1 || worst > 0.30 || (end ? softTop : soft)) continue; double tol = to == -2 || !end ? 0.10 : 0.06; if (std::fabs(v - r) > tol) add("step", std::fabs(v - r) > 0.1 ? bad : small, end ? z.upAt : a.downAt, std::fabs(v - r), say("%s: the %s step is %.2f m and the others %.2f, so it does not meet the %s; masons set the landing to the steps", who.c_str(), end ? "last" : "first", v, r, end ? "landing" : "floor"), face); }
            if (n >= 6 && f.rise.size() >= 6) { size_t lo = a.down == -2 ? 1 : 0; vector<double> v(f.rise.begin() + lo, f.rise.end()); double x = *std::max_element(v.begin(), v.end()) - *std::min_element(v.begin(), v.end()), gx = f.going.empty() ? 9 : *std::max_element(f.going.begin(), f.going.end()) - *std::min_element(f.going.begin(), f.going.end()); if (x < 0.002 && gx < (f.straight ? 0.003 : 0.03)) { even++; add("step", n >= 10 ? bad : small, at, 0.1 + 0.001 * n, say("%s: all risers are %.3f m to within %.1f mm; no hand-cut stair is so even, real ones vary by 5 to 20 mm and are worn in the middle", who.c_str(), r, x * 1000), face); } }
            size_t on = beyond(f, true); if (on < 60) {
                V p = f.mid.back(), go = unit(V{p.x - f.mid[f.mid.size() - 2].x, 0, p.z - f.mid[f.mid.size() - 2].z}); double gap = 9; m.around(p.x, p.z, 0.9, [&](uint32_t b, double) { double dy = m.y[b] - z.y; V to = m.pos(b) - p; if (dot(to, go) < 0.1 || std::fabs(to.x * go.z - to.z * go.x) > max(0.15, f.wide / 2 - 0.08)) return; if (m.has(b, walkStand) && m.head[b] > 1.5 && dy > 0.42 && dy < 2.0) gap = min(gap, dy); });
                bool seat = false; for (auto& q : w.places) seat |= (q.what == "slit" || q.what == "window" || q.what == "loop") && flatLen(q.at - p) < 2 && q.at.y > p.y - 0.4 && q.at.y < p.y + 2.4;
                if (gap < 9 && z.up == -1) add("step", blocks, p, gap, say("%s: the last step ends %.2f m below the floor above it; the last riser must meet the landing", who.c_str(), gap), face);
                else if (gap < 9 && on < 40) add("step", bad, p, gap, say("%s: the last step with room to stand is %.2f m below the floor above it, which covers the rest of the stair; the opening must reach over the last steps", who.c_str(), gap), face);
                else if (z.up == -1) add("stray", bare ? small : bad, p, 1, say("%s leads up to nothing: there is no floor beyond its last step", who.c_str()), face);
                else if (on < 40 && !seat) add("stray", bare ? small : bad, p, 1, say("%s leads up to a spot of less than half a square metre with no way on", who.c_str()), face);
            }
            bool known = false; for (auto& q : pile["walk.cannot"]) known |= flatLen(q.at - f.mid[0]) < 1.6 && std::fabs(q.at.y - f.mid[0].y) < 1.5; for (auto& [q, how] : told) known |= how >= bad && flatLen(q - f.mid[0]) < 1.6 && std::fabs(q.y - f.mid[0].y) < 1.5; if (!known && beyond(f, false) < 40) add("stray", bare ? small : bad, f.mid[0], 1, say("%s starts from nothing: there is no floor at its foot", who.c_str()), face);
            if (!f.listed && !w.places.empty() && n >= 5) add("unlisted", small, at, 0.1 * n, say("a stair of %zu steps, %.1f m wide, stands here but no stair is listed within 3 m of it", n, f.wide), face);
        }
        j.r.number("walk flights of steps", (double)flights.size(), "%.0f"); j.r.number("walk steps measured", (double)steps, "%.0f"); if (!flights.empty()) j.r.number("walk flights with identical steps", (double)even, "%.0f");
    }

    struct Tight { uint32_t n; double wide, floor; V way; };
    double ledge(V p, V d, double far) const { double good = 0, f; for (double t = 0.05; t <= far + 1e-9; t += 0.05) { if (m.under(p + d * t + V{0, 0.5, 0}, 1.15, f)) good = t; else if (t - good > 0.155) return good; } return far - good > 0.055 ? good : far; }
    void judgeWays() {
        vector<uint32_t> tight, low; auto dodge = [&](uint32_t n) { uint32_t f = n; for (int k = 0; k < 7 && m.from[f] != walkNone; k++) f = m.from[f]; if (f == n) return true; V p = m.pos(n), u = p - m.pos(f), s = unit(V{u.z, 0, -u.x}); for (int side = -1; side <= 1; side += 2) for (double o = 0.15; o < 0.75; o += 0.1) { uint32_t b = m.nearest(p + s * (o * side), 0.08, 0.25, 0.25); if (b == walkNone) break; if (m.head[b] >= 1.95f) return true; } return false; };
        auto climb = [&](V p) { for (auto& q : w.places) if (q.what == "ladder" && flatLen(q.at - p) < 1.3 && p.y > q.at.y - 0.5 && p.y < q.at.y + q.height + 0.6) return true; return false; };
        for (uint32_t n : ways) { if (!m.grid[m.home(n)].fine() || climb(m.pos(n))) continue; if (m.head[n] < 1.93f && !dodge(n)) low.push_back(n); bool drop = false; if (m.mark[n] & walkMade) { const WalkGrid& g = m.grid[m.home(n)]; int k = m.home(n), i = m.cell[n] % g.nx, c = m.cell[n] / g.nx; for (int d = 0; d < 8 && !drop; d++) for (int s = 2; s <= 4; s += 2) if (g.in(i + walkDx[d] * s, c + walkDz[d] * s)) { uint32_t b = m.gap(k, (c + walkDz[d] * s) * g.nx + i + walkDx[d] * s, m.y[n] + 0.5); drop |= b < walkVoid && m.y[b] < m.y[n] - 0.65; } } if (m.clear[n] < 16 || drop) tight.push_back(n); }
        vector<Tight> got(tight.size()); each(tight.size(), [&](size_t i) {
            V p = m.pos(tight[i]); Tight t{tight[i], 9, 9, {}}; for (int a = 0; a < 12; a++) { double q = pi * a / 12 + 0.011, side[2] = {0.8, 0.8}, drop[2] = {0.8, 0.8}; for (int s = 0; s < 2; s++) { V d = turned(q) * (s ? -1 : 1); for (double h : {0.5, 0.8, 1.1, 1.45}) { Hit u; if (w.tree.first(p + V{0, h, 0}, d, 1e-6, side[s], u)) side[s] = u.t; } if (m.mark[tight[i]] & walkMade) drop[s] = ledge(p, d, side[s]); else drop[s] = side[s]; } double wide = side[0] + side[1], floor = drop[0] + drop[1]; if (wide < t.wide) { t.wide = wide; if (wide <= floor + 1e-6) t.way = turned(q); } if (floor < t.floor) { t.floor = floor; t.way = turned(q); } } got[i] = t;
        }, 16);
        vector<V> at; vector<double> weight; vector<int> id; for (size_t i = 0; i < got.size(); i++) if (min(got[i].wide, got[i].floor) < 0.585) { at.push_back(m.pos(got[i].n)); weight.push_back(0.62 - min(got[i].wide, got[i].floor)); id.push_back((int)i); }
        for (auto& c : clusters(at, weight, 0.45)) { int best = c.members[0]; for (int k : c.members) if (weight[k] > weight[best]) best = k; auto& t = got[id[best]]; double wide = min(t.wide, t.floor), run = max(0.1, len(c.box.span())); if (toldNear(at[best], 0.9)) continue; bool gapped = t.wide <= t.floor + 0.02; if (run < 0.25 && wide > 0.5) continue; add("narrow", wide < 0.45 && gapped ? blocks : m.mark[t.n] & walkMade ? bad : small, at[best], run, say("the way is only %.2f m wide for %.1f m %s; a man in armour needs 0.62 m", wide, run, gapped ? "between the walls" : "between wall and drop"), m.face[t.n]); }
        at.clear(); weight.clear(); id.clear(); for (uint32_t n : low) { at.push_back(m.pos(n)); weight.push_back(1.96 - m.head[n]); }
        for (auto& c : clusters(at, weight, 0.45)) { int best = c.members[0]; for (int k : c.members) if (weight[k] > weight[best]) best = k; double head = 1.96 - weight[best]; if (toldNear(at[best], 0.9)) continue; add("head", head < (m.carved[w.kind[m.face[low[best]]]] ? 1.45 : 1.8) ? bad : small, at[best], max(0.1, len(c.box.span())), say("only %.2f m of head room for %.1f m on a way people must use; a man in a helmet is 1.95 m tall", head, max(0.1, len(c.box.span()))), m.face[low[best]]); }
    }
    bool climbing(size_t i) const { double steep = 0, all = 0; for (size_t k = 0; k + 1 < lines[i].size(); k++) { V d = lines[i][k + 1] - lines[i][k]; all += len(d); if (std::fabs(d.y) > 0.85 * flatLen(d)) steep += len(d); } return steep > 0.35 * all; }
    void judgeLines() {
        for (size_t i = 0; i < lines.size(); i++) {
            string name = walkPlain(lineName[i]); if (climbing(i)) continue; double worstH = 9, worstW = 9; V atH, atW; double askH = 0, askW = 0; size_t none = 0, all = 0, run = 0, gone = 0; V first, start; uint32_t before = walkNone, mark = walkNone, after = walkNone, last = walkNone;
            for (size_t k = 0; k + 1 < lines[i].size(); k++) { V a = lines[i][k], b = lines[i][k + 1]; double l = flatLen(b - a); if (l < 0.3 || std::fabs(b.y - a.y) > 1.2 * l) continue; auto [w0, h0] = lineSize[i][k]; auto [w1, h1] = lineSize[i][k + 1]; double wide = min(w0, w1), tall = min(h0, h1); if (tall < 1.5 || wide < 0.6) continue; V side = unit(V{b.z - a.z, 0, a.x - b.x});
                for (double t = 0.3; t < l - 0.25; t += 0.3) { V p = a + (b - a) * (t / l); if (!inMesh(p.x, p.z, 0.5)) continue; all++; WalkSpot s; if (!m.spot(p.x, p.z, p.y, s) || std::fabs(s.y - p.y) > 0.75) { none++; if (!run++) start = p, mark = before; if (run > gone) gone = run, first = start, last = mark, after = walkNone; continue; } if (run && run == gone && after == walkNone) after = m.nearest({p.x, s.y, p.z}, 0.8, 0.6, 0.6); run = 0; before = m.nearest({p.x, s.y, p.z}, 0.8, 0.6, 0.6); if (s.head < worstH) { worstH = s.head; atH = {p.x, s.y, p.z}; askH = tall; } double lr[2] = {3, 3}; for (int q = 0; q < 2; q++) for (double h : {0.6, 1.0, 1.35}) { Hit u; if (w.tree.first({p.x, s.y + h, p.z}, side * (q ? -1 : 1), 1e-6, lr[q], u)) lr[q] = u.t; } if (lr[0] + lr[1] < worstW) { worstW = lr[0] + lr[1]; atW = {p.x, s.y, p.z}; askW = wide; } } }
            auto gets = [&](uint32_t n) { return n != walkNone && (m.mark[n] & walkGot); }; if (gone > 1 && none * 20 > all) add("cannot", gets(last) && gets(after) ? small : gone > 3 || none * 3 > all ? blocks : bad, first, none * 0.3, say("the listed way %s has no floor within 0.75 m of its line for %.1f of %.1f m, first here", name.c_str(), none * 0.3, all * 0.3), faceNear(first, 3), lineOwner[i]); else { if (worstH < min(1.9, askH - 0.12) && !toldNear(atH, 1)) add("head", worstH < (askH < 1.75 ? 1.25 : 1.75) ? bad : small, atH, 0.5, say("the listed way %s is %.2f m high here, the list says %.2f", name.c_str(), worstH, askH), faceNear(atH)); if (worstW < min(0.7, askW - 0.12) && !toldNear(atW, 1)) add("narrow", worstW < 0.6 ? bad : small, atW, 0.5, say("the listed way %s is %.2f m wide here, the list says %.2f", name.c_str(), worstW, askW), faceNear(atW)); }
        }
    }

    bool wardSide(V p, V dir) const {
        for (auto& [id, q] : plan["walls"].keys) { const auto& line = q["line"].items; const auto& walk = q["walk"].items; string side = q["side"].str; V face = side == "south" ? V{0, 0, 1} : side == "north" ? V{0, 0, -1} : side == "west" ? V{-1, 0, 0} : V{1, 0, 0}; double thick = q["thick"].num;
            for (size_t k = 0; k + 1 < line.size() && k < walk.size(); k++) { V a{line[k][(size_t)0].num, 0, line[k][(size_t)1].num}, b{line[k + 1][(size_t)0].num, 0, line[k + 1][(size_t)1].num}, u = unit(b - a), out{-u.z, 0, u.x}; if (dot(out, face) < 0) out = -out; V d{p.x - a.x, 0, p.z - a.z}; double on = dot(d, u); if (on > -0.5 && on < len(b - a) + 0.5 && std::fabs(dot(d, out)) < thick / 2 + 1.5 && std::fabs(p.y - walk[k].num) < 1.2 && dot(d, out) < 0.4 && dot(dir, out) < 0.3) return true; } }
        return false;
    }
    bool openWalk(V p, V dir) const {
        V s{dir.z, 0, -dir.x}; for (double o : {0.0, 0.9, -0.9}) { V q = p + s * o; Hit h; double t = 4; if (o != 0 && w.tree.blocked(p + V{0, 0.8, 0}, s * (o < 0 ? -1 : 1), 1e-4, 0.92)) continue; bool low = false; for (double e : {0.6, 0.8}) if (w.tree.first(q + V{0, e, 0}, -dir, 1e-4, t, h)) t = h.t, low = true; if (low && !w.tree.blocked(q + V{0, 2.15, 0}, -dir, 1e-4, t + 0.8)) return true; }
        return false;
    }
    void judgeFalls() {
        if (keep < 0 || keep >= (int)m.grid.size() || !m.grid[keep].fine()) return; const WalkGrid& g = m.grid[keep]; uint32_t end = g.start.back(); struct Edge { uint32_t n; float drop, lip; int dir; }; vector<Edge> edges; std::mutex lock;
        vector<const Json*> yards; for (auto& [id, y] : plan["yards"].keys) yards.push_back(&y["ring"]); size_t span = end - g.base, chunk = 20000;
        each(span / chunk + 1, [&](size_t part_) { vector<Edge> mine; for (size_t q = part_ * chunk; q < min(span, (part_ + 1) * chunk); q++) {
            uint32_t n = g.base + (uint32_t)q; if (!(m.mark[n] & walkGot) || m.head[n] < 1.7f || m.tilt[n] > 25) continue; int i = m.cell[n] % g.nx, c = m.cell[n] / g.nx; Stuff s = m.stuff[w.kind[m.face[n]]]; bool man = (m.mark[n] & walkMade) && s != Stuff::roof; if (man && ringed) { double x = g.x(i), z = g.z(c); man = x > castle.lo[0] - 8 && x < castle.hi[0] + 8 && z > castle.lo[2] - 8 && z < castle.hi[2] + 8; } if (!man) { if (yards.empty()) continue; bool in = false; for (auto y : yards) in |= walkInside(*y, g.x(i), g.z(c)); if (!in) continue; }
            for (int d = 0; d < 8; d += 2) { double lip = 0; int since = -1; bool first = true, fall = false; float drop = 0;
                for (int k = 1; k <= 10; k++) { int u = i + walkDx[d] * k, v = c + walkDz[d] * k; if (!g.in(u, v)) break; uint32_t b = m.gap(keep, v * g.nx + u, m.y[n] + 1.2); if (b == walkVoid || b == walkNone) break; double rel = m.y[b] - m.y[n]; if (m.barred(b, m.y[n] + 0.62, m.y[n] + 1.25)) break; if (first && std::fabs(rel) < 0.12) { if (k > 1) break; if (m.ok(b)) break; } first = false; if (rel > 0.66) break; lip = max(lip, rel); if (rel < -0.3 && since < 0) since = k; if (since > 0 && k - since > 4) break; if (rel < -1.2) { fall = true; drop = (float)-rel; for (int f = k + 1; f <= k + 3; f++) { int u2 = i + walkDx[d] * f, v2 = c + walkDz[d] * f; if (!g.in(u2, v2)) break; uint32_t b2 = m.gap(keep, v2 * g.nx + u2, m.y[n] + 1.2); if (b2 >= walkVoid) break; drop = max(drop, m.y[n] - m.y[b2]); } for (int f = k + 1; f <= since + 5 && fall; f++) { int u2 = i + walkDx[d] * f, v2 = c + walkDz[d] * f; if (!g.in(u2, v2)) break; uint32_t b2 = m.gap(keep, v2 * g.nx + u2, m.y[n] + 0.5); if (b2 == walkNone || (b2 < walkVoid && m.y[b2] > m.y[n] - 0.35)) fall = false; } break; } }
                if (!fall) continue; V p = m.pos(n), dir{(double)walkDx[d], 0, (double)walkDz[d]}; bool rail = false; for (double h : {0.72, 0.85, 1.0}) for (double o : {-0.03, 0.04}) rail |= w.tree.blocked(p + V{o, h, o}, dir, 1e-4, 1.1); if (!rail) mine.push_back({n, drop, (float)lip, d}); } }
            if (!mine.empty()) { std::lock_guard<std::mutex> k(lock); edges.insert(edges.end(), mine.begin(), mine.end()); } }, 1);
        std::sort(edges.begin(), edges.end(), [](const Edge& a, const Edge& b) { return a.n != b.n ? a.n < b.n : a.drop > b.drop; }); edges.erase(std::unique(edges.begin(), edges.end(), [](const Edge& a, const Edge& b) { return a.n == b.n; }), edges.end()); double total = 0, inner = 0, aside = 0; std::unordered_set<int64_t> trod; auto key = [](double x, double y, double z) { return ((int64_t)std::floor(x / 2) + 100000) * 1000003 * 4099 + ((int64_t)std::floor(z / 2) + 100000) * 4099 + (int64_t)std::floor(y / 1.5) + 1000; }; for (auto l : {&ways, &walks}) for (uint32_t n : *l) { V p = m.pos(n); trod.insert(key(p.x, p.y, p.z)); }
        auto beside = [&](V p, int face) { Stuff s = m.stuff[w.kind[face]]; if (s == Stuff::paving || s == Stuff::timber || s == Stuff::road || natural(s) || m.tread[w.kind[face]]) { for (int a = -1; a <= 1; a++) for (int b = -1; b <= 1; b++) for (int c = -1; c <= 1; c++) if (trod.count(key(p.x + 2 * a, p.y + 1.5 * c, p.z + 2 * b))) return true; return false; } bool near = false; m.around(p.x, p.z, 0.45, [&](uint32_t b, double) { near |= (m.mark[b] & walkWay) && std::fabs(m.y[b] - p.y) < 0.6; }); return near; };
        for (int kind = 0; kind < 2; kind++) { vector<V> at; vector<double> one; vector<int> id; for (size_t i = 0; i < edges.size(); i++) if ((stair[edges[i].n] || m.tread[w.kind[m.face[edges[i].n]]] || has(piece(m.face[edges[i].n]), {"stair", "step"})) == (kind == 1)) { bool hatch = false; V p = m.pos(edges[i].n); for (auto& q : w.places) if ((q.what == "ladder" || q.what == "well") && flatLen(q.at - p) < 1.0 + 0.4 * min(5.0, q.height) && p.y > q.at.y - 0.5 && p.y < q.at.y + q.height + 0.5) hatch = true; if (hatch) continue; at.push_back(p); one.push_back(1); id.push_back((int)i); }
            for (auto& c : clusters(at, one, 0.32)) { double run = c.members.size() * 0.1; if (run < 0.7) continue; double drop = 0, lip = 0; for (int k : c.members) { drop = max(drop, (double)edges[id[k]].drop); lip += edges[id[k]].lip / c.members.size(); } int mid = c.members[0]; size_t back = 0; for (int k : c.members) { if (len(at[k] - c.mid) < len(at[mid] - c.mid)) mid = k; int d = edges[id[k]].dir; V dir{(double)walkDx[d], 0, (double)walkDz[d]}; back += wardSide(at[k], dir) || (!kind && m.stuff[w.kind[m.face[edges[id[k]].n]]] != Stuff::timber && openWalk(at[k], dir)); } bool used = false; for (size_t k = 0; k < c.members.size() && !used; k += 3) used = beside(at[c.members[k]], m.face[edges[id[c.members[k]]].n]); if (!used || has(piece(m.face[edges[id[mid]].n]), {"roof", "chimney", "machicol", "murder"})) { aside += run; continue; } total += run; bool ward = back * 3 > c.members.size() * 2; if (ward) inner += run;
                if (ward) { add("fall", small, at[mid], 0.01 * run, say("the ward side of the wall walk is open for %.1f m with a drop of %.1f m and %s; many real walks were left so, but a rail or low wall was usual at stairs, corners and narrow places", run, drop, lip > 0.12 ? say("only a kerb of %.2f m", lip).c_str() : "no kerb or rail"), m.face[edges[id[mid]].n]); continue; }
                string side = kind ? "the open side of the stair" : "the edge of the floor"; add("fall", kind || lip > 0.38 || drop < 2 || has(piece(m.face[edges[id[mid]].n]), {"cistern", "tank", "pool", "pond", "pit", "plank"}) ? small : bad, at[mid], run, say("%s is open for %.1f m with a drop of %.1f m and %s; a parapet, wall or rail of 0.7 m or more belongs there", side.c_str(), run, drop, lip > 0.12 ? say("only a kerb of %.2f m", lip).c_str() : "nothing to stop a man"), m.face[edges[id[mid]].n]); } }
        j.r.number("walk open edges, metres", total, "%.0f"); j.r.number("walk open edges away from used ways, not judged, metres", aside, "%.0f"); j.r.number("walk open edges on the ward side of wall walks, metres", inner, "%.0f"); if (w.places.empty()) pile.erase("walk.fall");
    }

    struct Bore { bool air = false, open = false; double gap = 9; };
    Bore bore(V q, V d, double wide, double tall) const {
        Bore b; b.air = w.inAir(q, 11); if (!b.air) return b; Hit h; const double far = 6; double deep = w.tree.first(q, d, 1e-5, far, h) ? h.t : far; if (deep >= far) { b.open = true; return b; }
        V s{d.z, 0, -d.x}, up{0, 1, 0}; auto free = [&](V p, V e) { Hit k; return w.tree.first(p, e, 1e-5, 2, k) ? k.t : 2.0; }; auto broad = [&](V p) { return free(p, s) + free(p, -s) > wide + 0.7 || free(p, up) + free(p, -up) > tall + 0.7; };
        double t = deep - 0.04; for (; t > 0 && broad(q + d * t); t -= 0.06) b.open = true; b.gap = deep - max(0.0, t); return b;
    }
    void judgeSlits() {
        size_t all = 0, good = 0, lights = 0, lit = 0, low_ = 0, out_ = 0, cut_ = 0; struct Miss { V at; string why, name, owner; int face, grade; }; vector<Miss> miss;
        for (auto& p : w.places) {
            if ((p.what != "slit" && p.what != "window") || !inMesh(p.at.x, p.at.z, 1) || p.nx * p.nx + p.nz * p.nz < 0.1 || (p.what == "slit" && has(p.name, {"drop"}))) continue; V n = unit(V{p.nx, 0, p.nz}), s{n.z, 0, -n.x}; double H = p.height > 0.05 ? p.height : 0.7, W = p.width > 0.02 ? p.width : 0.1; auto tell = [&](int grade, const string& why) { miss.push_back({p.at, why, walkPlain(p.name), p.owner, faceNear(p.at, 1), grade}); };
            if (p.what == "window" || has(p.name, {"window", "light", "vent", "loft", "squint", "opening", "gallery"})) {
                lights++; bool done = false, hole = false, passes = false; double gap = 0; for (double o : {0.0, 0.25, -0.25, 0.4, -0.4}) for (double k : {0.5, 0.3, 0.7}) for (double in : {0.0, 0.12, -0.12}) { if (done) continue; V q = p.at + V{0, H * k, 0} + s * (o * W) - n * in; Bore a = bore(q, n, W, H); if (!a.air) continue; hole = true; Bore b = bore(q, -n, W, H); if (!a.open || !b.open) continue; passes = true; double room = min(a.gap, b.gap + 0.4); gap = max(gap, room); done = room >= 0.8; }
                lit += done; if (!done) tell(!passes ? bad : gap < 0.4 ? bad : small, !hole ? "it is filled: solid stone where the list has an opening" : passes ? say("something stands %.1f m in front of it and shuts out the light", gap) : string("it does not go through the wall: a blind recess; a real one is open to the air")); continue;
            }
            all++; uint32_t man = walkNone, lone = walkNone; double best = 1e9, bestLone = 1e9; vector<pair<double, uint32_t>> near;
            m.around(p.at.x, p.at.z, 4.4, [&](uint32_t b, double d) { V q = m.pos(b); double in = -dot(q - p.at, n), side = dot(q - p.at, s), up = p.at.y - q.y; if (!m.ok(b) || in < 0.15 || in > 4.3 || std::fabs(side) > 0.28 + 0.12 * in || up < -0.7 || up > 3.2) return; near.push_back({d + (up < 0.2 || up > 1.7 ? 0.6 : 0), b}); }); std::sort(near.begin(), near.end());
            size_t tries = 0; for (auto& [d, b] : near) { bool got = m.mark[b] & walkGot; if (got ? d >= best : d >= bestLone) continue; if (tries++ > 300) break; V eye = m.pos(b) + V{0, 1.5, 0}; bool see = false; for (double h : {0.5, 0.2, 0.8}) for (double in : {0.08, 0.3, 0.7}) { if (see) break; V to = p.at + V{0, H * h, 0} - n * in - eye; double l = len(to); see = l < 0.05 || !w.tree.blocked(eye, to * (1 / l), 1e-4, l); } if (!see) continue; if (got) best = d, man = b; else bestLone = d, lone = b; if (man != walkNone) break; }
            if (man == walkNone && lone == walkNone) { double dy = 9; m.around(p.at.x, p.at.z, 2.5, [&](uint32_t b, double) { V q = m.pos(b); if (dot(q - p.at, n) < -0.2 && m.head[b] > 1.5 && p.at.y > q.y) dy = min(dy, p.at.y - q.y); }); tell(small, dy < 8.9 ? say("no man can look out: the nearest floor behind it lies %.1f m below its sill", dy) : string("no floor behind it to stand on")); continue; }
            bool got = man != walkNone; if (!got) man = lone; V foot = m.pos(man); double in = -dot(foot - p.at, n); V axis = p.at - n * in; axis.y = foot.y; double low = 9, high = -1, sill = p.at.y - foot.y; for (double o0 : {0.0, 0.25, -0.25, 0.4, -0.4}) { V line = axis + s * (o0 * W); for (double h = 0.1; h < 2.45; h += 0.05) { V from = line + V{0, h, 0}; bool free = false; for (double o : {0.0, 0.03, -0.03}) free |= !w.tree.blocked(from + s * o, n, 1e-4, in + 1.3); if (free) { low = min(low, h); high = max(high, h); } } if (high >= 0) { axis = line; break; } }
            for (double yaw : {0.1, -0.1, 0.2, -0.2, 0.32, -0.32, 0.45, -0.45, 0.6, -0.6}) { if (high >= 0 || sill > 1.75) break; V n2 = n * std::cos(yaw) + s * std::sin(yaw), s2{n2.z, 0, -n2.x}; for (double o0 : {0.0, 0.25, -0.25}) { V line = p.at - n2 * in + s2 * (o0 * W); line.y = foot.y; if (w.tree.blocked(foot + V{0, 1.3, 0}, unit(line - foot), 1e-4, flatLen(line - foot))) continue; for (double h = 0.1; h < 2.45; h += 0.05) if (!w.tree.blocked(line + V{0, h, 0}, n2, 1e-4, in + 1.3)) { low = min(low, h); high = max(high, h); } if (high >= 0) { axis = line; n = n2; s = s2; break; } } }
            if (high < 0 && sill > 1.75) { tell(small, say("its sill is %.2f m above his floor; he needs 0.9 to 1.5 m", sill)); continue; }
            if (high < 0) { V q = p.at + V{0, H / 2, 0}; Bore a = bore(q, n, W, H), b = bore(q, -n, W, H); if (a.air && a.open && b.open && a.gap < 1.4) { tell(a.gap < 0.5 ? bad : small, say("something stands %.1f m in front of it, so nobody can see or shoot out", a.gap)); continue; } bool any = false; for (double h = 0.3; h < 2.2 && !any; h += 0.1) for (double pitch = -0.6; pitch <= 0.6 && !any; pitch += 0.15) any = !w.tree.blocked(axis + V{0, h, 0}, unit(n + V{0, pitch, 0}), 1e-4, in + 1.3); tell(any ? small : bad, any ? "no level line of sight goes out through it" : "it does not go through the wall: a blind slot; a real one is open to the air"); continue; }
            if (!got) { cut_++; if (!partStop[partOf(man)].found) tell(small, "no way for a man to get to it"); }
            if (low > 1.55) tell(small, say("its sill is %.2f m above his floor; he needs 0.9 to 1.5 m", low)); else if (high < 1.42) tell(small, say("it is open only from %.2f to %.2f m above his floor, below his eyes; a standing man needs the opening to reach 1.5 m", low, high)); else if (low < 0.85) low_++;
            vector<V> eyes; double top = min(1.68, high - 0.03), bot = max(low + 0.04, min(top, 1.2)); double lean = 0; for (double e = 0.05; e <= 0.45 && e < in; e += 0.1) if (!w.tree.blocked(axis + V{0, (top + bot) / 2, 0}, n, 1e-4, e + 0.08)) lean = e; for (double o : {0.0, -0.15, 0.15, -0.3, 0.3}) for (double h : {top, (top + bot) / 2, bot}) { V e = axis + n * lean + V{0, h, 0}; if (o == 0 || !w.tree.blocked(e, s * (o < 0 ? -1 : 1), 1e-4, std::fabs(o) + 0.05)) eyes.push_back(e + s * o); }
            int open = 0; for (int a = -80; a <= 80; a += 2) { V d = n * std::cos(a * pi / 180) + s * std::sin(a * pi / 180); bool free = false; for (V e : eyes) if ((free = !w.tree.blocked(e, d, 1e-4, in + 5))) break; open += free; } double field = max(0, open - 1) * 2;
            double ground = 1e9; bool lost = false; for (int down = 2; down <= 78 && ground > 25; down += 2) for (int a : {0, -8, 8}) for (V e : eyes) { double c = std::cos(down * pi / 180); V d = (n * std::cos(a * pi / 180) + s * std::sin(a * pi / 180)) * c - V{0, std::sin(down * pi / 180), 0}; Hit h; if (!w.tree.first(e, d, 1e-4, 400, h)) { V q = e + d * (25 / max(0.05, c)); if (!inMesh(q.x, q.z, 0)) lost = true; continue; } V q = e + d * h.t; double gone = dot(q - p.at, n); if (gone > 0.35 && w.n[h.face].y > 0.25 && h.front) ground = min(ground, flatLen(q - p.at)); }
            bool fine = got; if (field < 20) { tell(small, say("he sees out over only %.0f degrees sideways; 20 is the least, and real slits widen inward to give 40 or more", field)); fine = false; } if (ground > 25 && !lost) { tell(small, ground < 1e8 ? say("the nearest ground he can see outside is %.0f m away; within 25 m he is blind", ground) : string("he sees no ground outside at all")); fine = false; } if (lost && ground > 25) out_++; good += fine;
        }
        map<string, vector<int>> alike; for (size_t i = 0; i < miss.size(); i++) { string key = miss[i].why.substr(0, 12) + char('0' + miss[i].grade); alike[key].push_back((int)i); }
        for (auto& [key, list] : alike) { vector<V> at; for (int i : list) at.push_back(miss[i].at); for (auto& c : clusters(at, {}, 7)) { auto& q = miss[list[c.members[0]]]; add("slit", q.grade, q.at, (double)c.members.size(), c.members.size() > 1 ? say("%zu slits or windows near here (first: %s): %s", c.members.size(), q.name.c_str(), q.why.c_str()) : say("%s: %s", q.name.c_str(), q.why.c_str()), q.face, q.owner); } }
        if (all) { j.r.number("walk slits", (double)all, "%.0f"); j.r.number("walk slits a man can use, share", (double)good / all, "%.3f"); j.r.number("walk slits with a low sill but tall enough", (double)low_, "%.0f"); j.r.number("walk slits no man can get to", (double)cut_, "%.0f"); if (out_) j.r.number("walk slits whose view leaves the mesh", (double)out_, "%.0f"); } if (lights) { j.r.number("walk windows and vents", (double)lights, "%.0f"); j.r.number("walk windows and vents open to the air", (double)lit, "%.0f"); }
    }
    void judgeRooms() {
        size_t rooms = 0; for (auto& p : w.places) {
            if ((p.what != "room" && p.what != "hall") || !inMesh(p.at.x, p.at.z, 0.5)) continue; rooms++; uint32_t s = m.nearest(p.at, 1.8, 0.5, 0.5); if (s == walkNone) s = m.nearest(p.at, 1.8, 0.5, 0.5, 0); if (s == walkNone) continue; const WalkGrid& g = m.grid[m.home(s)]; std::set<uint32_t> in{s}; vector<uint32_t> st{s}; vector<double> head; double sky = 0;
            while (!st.empty() && in.size() < 60000) { uint32_t a = st.back(); st.pop_back(); head.push_back(m.head[a]); sky += m.head[a] > 15; for (int d = 0; d < 8; d += 2) { int i = m.cell[a] % g.nx + walkDx[d], c = m.cell[a] / g.nx + walkDz[d]; if (!g.in(i, c)) continue; for (uint32_t b = g.start[c * g.nx + i]; b < g.start[c * g.nx + i + 1]; b++) if (std::fabs(m.y[b] - m.y[a]) < 0.3 && std::fabs(m.y[b] - p.at.y) < 0.6 && m.head[b] > 0.5 && !m.walled(b) && flatLen(m.pos(b) - p.at) < 14 && (!g.fine() || m.clear[b] >= 40 || (m.clear[a] >= 40 && m.clear[b] > 0) || head.size() < 30) && in.insert(b).second) st.push_back(b); } }
            if (sky > 0.5 * head.size()) continue; double mid = walkMedian(head); string who = p.what + " " + walkPlain(p.name), plain = who; for (char& c : plain) c = tolower(c); bool store = false; for (const char* q : {"store", "cellar", "cistern", "latrine", "privy", "loft", "attic", "under", "pit", "prison", "tunnel", "vault", "cap", "casemate", "recess", "alcove", "embrasure"}) store |= plain.find(q) != string::npos; int face = m.face[s];
            if (mid < (store ? 1.75 : 2.08)) add("room", mid < 1.95 && !store ? bad : small, p.at, 1, say("%s: %.2f m high over most of its floor; a room needs 2.1 m, and 2.4 to 4.5 is usual", who.c_str(), mid), face, p.owner);
            vector<uint32_t> some(in.begin(), in.end()); double wide = 0; size_t take = max<size_t>(1, some.size() / 60); for (size_t i = 0; i < some.size(); i += take) wide = max(wide, m.chord(m.pos(some[i]), 18, 12, 0.9, 1.6)); wide = max(wide, m.chord({p.at.x, m.y[s], p.at.z}, 18, 12, 0.9, 1.6)); if (wide < (store ? 1.1 : 1.58)) add("room", wide < 1.2 && !store ? bad : small, p.at, 0.8, say("%s: only %.2f m across at its widest place; a room needs 1.6 m in every direction", who.c_str(), wide), face, p.owner);
            bool light = false; Box b; for (uint32_t q : some) b.add(m.pos(q)); b.grow(1.8); for (auto& q : w.places) if ((q.what == "window" || q.what == "slit" || q.what == "hearth" || q.what == "lamp" || q.what == "light") && q.at.x > b.lo[0] && q.at.x < b.hi[0] && q.at.z > b.lo[2] && q.at.z < b.hi[2] && q.at.y > p.at.y - 0.5 && q.at.y < p.at.y + max(3.0, mid + 0.5)) light = true;
            if (!light) { Random r(5); for (int i = 0; i < 500 && !light; i++) { V e = m.pos(some[r.below(some.size())]) + V{0, r.in(0.6, max(0.8, min(mid - 0.2, 2.2))), 0}; light = !w.tree.blocked(e, r.sphere(), 1e-3, 60); } if (!light && !store) add("room", small, p.at, 0.3, say("%s: no window, slit, hearth or lamp place, so it is pitch dark by day", who.c_str()), face, p.owner); }
        }
        if (rooms) j.r.number("walk rooms", (double)rooms, "%.0f");
    }

    bool rodFits(V centre, double yaw, double tilt_, double rod) const { V d{std::cos(yaw) * std::cos(tilt_), std::sin(tilt_), std::sin(yaw) * std::cos(tilt_)}; return !w.tree.blocked(centre, d, 1e-4, rod / 2) && !w.tree.blocked(centre, -d, 1e-4, rod / 2); }
    bool rodTurns(V foot, double from, double to, double rod, const vector<double>& tilts) const {
        double by = std::remainder(to - from, 2 * pi); int n = max(1, (int)std::ceil(std::fabs(by) / 0.2)); vector<V> hold; for (double h : {0.75, 1.05, 1.35}) for (double a = 0; a < 6.2; a += pi / 4) for (double r : {0.0, 0.18, 0.4}) { if (r == 0 && a > 0) continue; V c = foot + V{0, h, 0}, d = turned(a); if (r == 0 || !w.tree.blocked(c, d, 1e-4, r + 0.03)) hold.push_back(c + d * r); }
        for (int i = 0; i <= n; i++) { double yaw = from + by * i / n; bool ok = false; for (V c : hold) { for (double t : tilts) if (rodFits(c, yaw, t, rod)) { ok = true; break; } if (ok) break; } if (!ok) return false; } return true;
    }
    bool rodPasses(const vector<V>& path, double from, double to, double rod) const {
        const vector<double> tilt{-0.7, -0.35, 0, 0.35, 0.7, 0.85, 1.0, 1.2}; double by = std::remainder(to - from, 2 * pi), side = by < 0 ? -1 : 1; int P = (int)path.size(), Y = (int)std::ceil((std::fabs(by) + 0.9) / 0.12) + 1, T = (int)tilt.size(); auto yaw = [&](int k) { return from + side * (0.12 * k - 0.45); };
        auto fits = [&](int p, int y, int t) { V d = unit(path[min(P - 1, p + 2)] - path[max(0, p - 2)]); d.y = 0; d = unit(d); V s{-d.z, 0, d.x}; for (double h : {0.7, 0.95, 1.2, 1.45}) for (double off : {0.0, 0.2, -0.2, 0.4, -0.4}) { V c = path[p] + V{0, h, 0}; if (off != 0 && w.tree.blocked(c, s * (off < 0 ? -1.0 : 1.0), 1e-4, std::fabs(off) + 0.03)) continue; if (rodFits(c + s * off, yaw(y), tilt[t], rod)) return true; } return false; };
        vector<char> seen(P * Y * T, 0); vector<array<int, 3>> st; auto put = [&](int p, int y, int t) { if (p < 0 || y < 0 || t < 0 || p >= P || y >= Y || t >= T) return; char& q = seen[(p * Y + y) * T + t]; if (q) return; q = 1; if (fits(p, y, t)) st.push_back({p, y, t}); };
        for (int y = 0; y < Y && 0.12 * y <= 0.9; y++) for (int t = 0; t < T; t++) put(0, y, t); while (!st.empty()) { auto [p, y, t] = st.back(); st.pop_back(); if (p == P - 1 && std::fabs(yaw(y) - from - by) <= 0.46) return true; put(p, y - 1, t); put(p, y, t - 1); put(p, y, t + 1); put(p - 1, y, t); put(p, y + 1, t); put(p + 1, y, t); } return false;
    }
    void judgeTurns() {
        vector<uint32_t> corner, tip; vector<double> a0, a1; for (uint32_t n : ways) { if (m.clear[n] >= 36 || !m.grid[m.home(n)].fine() || stair[n]) continue; uint32_t b = n; int k = 0; for (; k < 8 && m.from[b] != walkNone; k++) b = m.from[b]; if (k < 8) continue; uint32_t c = b; for (k = 0; k < 8 && m.from[c] != walkNone; k++) c = m.from[c]; if (k < 8 || m.clear[b] >= 30) continue; V p = m.pos(b), u = p - m.pos(n), v = m.pos(c) - p; if (flatLen(u) < 0.4 || flatLen(v) < 0.4) continue; double t0 = std::atan2(u.z, u.x), t1 = std::atan2(v.z, v.x); if (std::fabs(std::remainder(t1 - t0, 2 * pi)) < 0.96) continue; corner.push_back(b); tip.push_back(n); a0.push_back(t0); a1.push_back(t1); }
        vector<V> at; for (uint32_t n : corner) at.push_back(m.pos(n)); auto groups = clusters(at, {}, 0.8); vector<char> stuck(groups.size(), 0); vector<double> tilts{0, 0.35, 0.7, 0.85, 1.0, -0.35, -0.7, 1.2};
        each(groups.size(), [&](size_t i) { auto& g = groups[i]; size_t tries = 0, take = max<size_t>(1, g.members.size() / 5); stuck[i] = 1; for (size_t k = 0; k < g.members.size() && tries < 6; k += take, tries++) { int q = g.members[k]; if (rodTurns(at[q], a0[q], a1[q], 2.4, tilts)) { stuck[i] = 0; break; } }
            for (size_t k = 0; k < g.members.size() && stuck[i]; k += max<size_t>(1, g.members.size() / 3)) { int q = g.members[k]; vector<V> path; for (uint32_t b = tip[q]; b != walkNone && path.size() < 17; b = m.from[b]) path.push_back(m.pos(b)); if (rodPasses(path, a0[q], a1[q], 2.4)) stuck[i] = 0; } }, 1);
        size_t shut = 0; for (size_t i = 0; i < groups.size(); i++) if (stuck[i]) { shut++; int q = groups[i].members[0]; bool winding = false; m.around(at[q].x, at[q].z, 1.4, [&](uint32_t b, double) { winding |= stair[b] && std::fabs(m.y[b] - at[q].y) < 1.2; }); if (!toldNear(at[q], 0.8)) add("turn", winding ? small : bad, at[q], 1, winding ? "a man with a 2.4 m spear cannot turn from this stair into the passage, however he tilts it; usual at tight winding stairs, but the door is better cut 0.2 m wider" : "a man with a 2.4 m spear cannot turn this corner, however he tilts it; old passages widen or cut the corner off", m.face[corner[q]]); }
        vector<double> lie{0, 0.3, 0.6, 0.85, -0.3, -0.6, -0.85, 1.1, -1.1}; for (auto& f : flights) { double climb = 0; for (double r : f.rise) climb += r; if (climb < 2.4 || f.wide < 0.95 || !f.used) continue; bool ok = true; V where; for (size_t i = 0; i + 1 < f.mid.size() && ok; i++) { V d = f.mid[i + 1] - f.mid[i]; double yaw = std::atan2(d.z, d.x); if (!rodTurns(f.mid[i], yaw - 0.12, yaw + 0.12, 2.5, lie)) { ok = false; where = f.mid[i]; } } if (!ok) add("turn", small, where, 0.5, say("%s: a stretcher or beam 2.5 m long cannot be carried past this step", f.name.empty() ? "a stair" : f.name.c_str()), m.face[f.node]); }
        j.r.number("walk corners where a spear sticks", (double)shut, "%.0f");
    }

    void judgeRoads() {
        bool roadKind = false; for (size_t f = 0; f < w.f.size() && !roadKind; f++) roadKind = m.stuff[w.kind[f]] == Stuff::road; double all = 0, got = 0; struct Tree_ { V at; double r; string name; }; vector<Tree_> props;
        for (auto& c : w.copies) { if (c.name.rfind("opening", 0) == 0 || has(c.name, {"door", "gate", "leaf", "shutter", "rail", "post", "kerb", "bridge", "deck", "plank", "rope", "lid"})) continue; for (auto& f : c.frames) { double r = -1; V mid; int k = 0; for (V q : c.p) { V p = placed(f, q); if (p.y > f.at.y + 0.3 && p.y < f.at.y + 1.9) { r = max(r, flatLen(p - f.at)); mid = mid + p; k++; } } if (k) props.push_back({f.at, min(r, 1.2), c.name}); } }
        for (auto& r : roads) {
            vector<V> l = walkPaced(r.line, 0.5); bool cart = r.width > 4; double half = r.width / 2, core = cart ? half - 0.35 : 0.6 * half, need = cart ? 3.2 : 2.3; vector<pair<V, double>> arch; for (auto& [id, g] : plan["gates"].keys) if (g["height"].num > 1) arch.push_back({{g["at"][(size_t)0].num, 0, g["at"][(size_t)1].num}, g["height"].num}); auto room = [&](V p) { double h = need; for (auto& [at, tall] : arch) if (flatLen(at - p) < 5) h = min(h, tall - 0.15); return h; }; size_t n = l.size(); struct At { bool in = false, floor = false, kind = false, got = false; double y = 0, wide = 0, head = 9, cross = 0, stands = 0; int face = -1; V block; }; vector<At> a(n); const double deep = r.track ? 2.5 : 6;
            auto tread = [&](double x, double z, double y, WalkSpot& s) { static thread_local vector<WalkSpot> all; m.spots(x, z, all); double best = 1e9; auto pole = [&](const WalkSpot& q) { return m.stuff[w.kind[q.face]] == Stuff::timber && has(piece(q.face), {"bar", "pole", "rail", "beam", "trestle"}); };
                for (auto& q : all) { double by = std::fabs(q.y - y) + (pole(q) ? 1.6 : 0), head = q.head; if (by >= best) continue; if (head < 4) for (auto& e : all) if (e.y > q.y + head && e.y < q.y + head + 0.5 && pole(e)) head = e.y - q.y + e.head; if (head >= 1) best = by, s = q, s.head = head; } return best < 1e9; };
            each(n, [&](size_t i) {
                V c = l[i]; At& q = a[i]; if (!inMesh(c.x, c.z, half + 1.0) || (!cart && ringed && walkInside(plan["ring"], c.x, c.z))) return; q.in = true; V d = unit(l[min(n - 1, i + 1)] - l[i ? i - 1 : 0]); d.y = 0; d = unit(d); V s{-d.z, 0, d.x}; WalkSpot o; int reach = (int)std::ceil((half + 1.0) / 0.25); vector<WalkSpot> row(2 * reach + 1); vector<char> have(row.size(), 0); vector<double> mid;
                for (int k = -reach; k <= reach; k++) if (tread(c.x + s.x * k * 0.25, c.z + s.z * k * 0.25, c.y, o) && std::fabs(o.y - c.y) < deep) { row[k + reach] = o; have[k + reach] = 1; if (std::fabs(k * 0.25) <= max(0.3, half * 0.5)) mid.push_back(o.y); }
                for (int k = 1; k < 2 * reach; k++) if (have[k - 1] && have[k + 1] && std::fabs(row[k - 1].y - row[k + 1].y) < 0.12 && (!have[k] || row[k].y < row[k - 1].y - 0.2)) row[k] = row[k - 1], have[k] = 1;
                if (mid.empty()) return; q.floor = true; q.y = walkMedian(mid); q.face = row[reach].face; double sx = 0, sy = 0, sxx = 0, sxy = 0; int cn = 0; size_t kinds = 0, of = 0;
                auto good = [&](int k) { double off = (k - reach) * 0.25; return have[k] && std::fabs(row[k].y - q.y) <= 0.27 + 0.27 * std::fabs(off); }; int best = 0, b0 = reach, b1 = reach; for (int k = 0; k <= 2 * reach;) { if (!good(k)) { k++; continue; } int e = k; while (e + 1 <= 2 * reach && good(e + 1) && std::fabs(row[e + 1].y - row[e].y) <= 0.24) e++; if (e - k + 1 > best && (k - reach) * 0.25 <= half * 0.6 && (e - reach) * 0.25 >= -half * 0.6) { best = e - k + 1; b0 = k; b1 = e; } k = e + 1; } q.wide = min(best * 0.25, r.width + 2);
                for (int k = b0; k <= b1; k++) { double off = (k - reach) * 0.25; if (std::fabs(off) > half) continue; sx += off; sy += row[k].y; sxx += off * off; sxy += off * row[k].y; cn++; Stuff t = m.stuff[w.kind[row[k].face]]; kinds += t == Stuff::road || made(t); of++; } if (cn > 2) q.cross = std::fabs((cn * sxy - sx * sy) / max(1e-9, cn * sxx - sx * sx)); q.kind = of && kinds * 2 >= of;
                double most = 0; int w2 = cart ? 4 : 1; for (int k = b0 + w2; k <= b1 - w2; k++) { double h = 99; for (int e = -w2; e <= w2; e++) h = min(h, row[k + e].head); most = max(most, h); } if (b1 - b0 < 2 * w2) for (int k = b0; k <= b1; k++) most = max(most, row[k].head); q.head = most;
                for (int k = 0; k <= 2 * reach; k++) { double off = (k - reach) * 0.25; if (!have[k] || std::fabs(off) > core) continue; Stuff t = m.stuff[w.kind[row[k].face]]; double up = row[k].y - q.y - q.cross * std::fabs(off); bool past = false; for (int e = k; e >= 0 && e <= 2 * reach && !past; e += off < 0 ? -1 : 1) past = good(e); if (past && up > 0.28 && up < 2.5 && (t == Stuff::block || t == Stuff::rubble || t == Stuff::dressed) && up > q.stands) { q.stands = up; q.block = {c.x + s.x * off, row[k].y, c.z + s.z * off}; } }
                uint32_t node = m.nearest({c.x, q.y, c.z}, max(0.5, half * 0.7), 0.6, 0.6); q.got = node != walkNone && (m.mark[node] & walkGot);
            }, 32);
            auto runs = [&](auto test, auto tell, int join = 3) { for (size_t i = 0; i < n;) { if (!a[i].in || !test(i)) { i++; continue; } size_t e = i, miss = 0; for (size_t k = i + 1; k < n && miss <= (size_t)join; k++) { if (a[k].in && test(k)) { e = k; miss = 0; } else miss++; } tell(i, e, (e - i + 1) * 0.5); i = e + 1; } }; auto passed = [&](size_t i, size_t e) { for (size_t k = i; k <= e; k++) if (a[k].floor && !a[k].got) return false; return !cart; }; auto spot = [&](size_t i) { return V{l[i].x, a[i].floor ? a[i].y : l[i].y, l[i].z}; }; const char* nm = r.name.c_str();
            for (auto& q : a) if (q.in) { all += 0.5; got += q.got ? 0.5 : 0; }
            runs([&](size_t i) { return !a[i].floor; }, [&](size_t i, size_t e, double run) { if (run <= 0.6) return; V p = l[(i + e) / 2]; bool wall = !w.inAir(p + V{0, 1.2, 0}); add("road", blocks, p, run, wall ? say("%s: solid stone stands across the road for %.1f m, with no gate or opening through it", nm, run) : say("%s: no ground within %.1f m of the height of the way for %.1f m", nm, deep, run), wall ? faceNear(p + V{0, 1.2, 0}, 4) : -1); });
            if (!r.track) runs([&](size_t i) { return a[i].floor && std::fabs(a[i].y - l[i].y) > 0.6; }, [&](size_t i, size_t e, double run) { size_t b = i; for (size_t k = i; k <= e; k++) if (a[k].floor && (!a[b].floor || std::fabs(a[k].y - l[k].y) > std::fabs(a[b].y - l[b].y))) b = k; double by = a[b].y - l[b].y; if (run < 1.5) return; add("road", std::fabs(by) > 2 ? blocks : std::fabs(by) > 1 || run > 12 ? bad : small, spot(b), run, say("%s: the surface lies up to %.1f m %s the planned height for %.0f m; the plan allows 0.6", nm, std::fabs(by), by > 0 ? "above" : "below", run), a[b].face); }, 6);
            if (roadKind) runs([&](size_t i) { return a[i].floor && !a[i].kind; }, [&](size_t i, size_t e, double run) { if (run >= (cart ? 2 : 4)) add("road", run > 12 && cart ? bad : small, spot((i + e) / 2), run, say("%s: %.0f m of its line are not road, paving or timber but %s; a used road is worn bare", nm, run, stuffName(m.stuff[w.kind[a[(i + e) / 2].face >= 0 ? a[(i + e) / 2].face : a[i].face]])), a[(i + e) / 2].face); }, 4);
            runs([&](size_t i) { return a[i].floor && a[i].wide < (cart ? 0.8 * r.width : max(0.6, 0.62 * r.width)); }, [&](size_t i, size_t e, double run) { size_t b = i; for (size_t k = i; k <= e; k++) if (a[k].floor && a[k].wide < a[b].wide) b = k; double wide = a[b].wide; if (run < 1 && wide > (cart ? 2.4 : 0.5)) return; int grade = (cart ? wide < 2.2 : wide < 0.45) && run >= 1 ? blocks : (cart && (wide < 0.5 * r.width || wide < 2.6)) || (!cart && run > 6) ? bad : small; if (passed(i, e)) grade = run > 6 && wide < 0.62 ? bad : small; add("road", grade, spot(b), run, say("%s: level ground only %.1f m wide for %.1f m where the plan has %.1f%s", nm, wide, run, r.width, cart ? "; a cart needs 2.4" : ""), a[b].face); });
            auto grade = [&](size_t i, size_t by) { size_t p = i >= by ? i - by : 0, q = min(n - 1, i + by); if (!a[p].floor || !a[q].floor || q == p) return 0.0; return std::fabs(a[q].y - a[p].y) / max(0.5, (q - p) * 0.5); };
            if (cart) { runs([&](size_t i) { return grade(i, 2) > 0.185; }, [&](size_t i, size_t e, double run) { double g = 0; size_t b = i; for (size_t k = i; k <= e; k++) if (grade(k, 2) > g) g = grade(k, 2), b = k; if (run >= 1.5) add("road", g > 0.30 ? blocks : bad, spot(b), run, say("%s: climbs at %.0f percent for %.0f m; a loaded cart manages 14, and 18 for a few metres", nm, g * 100, run), a[b].face); });
                runs([&](size_t i) { return grade(i, 6) > 0.15 && grade(i, 2) <= 0.185; }, [&](size_t i, size_t e, double run) { double g = 0; size_t b = i; for (size_t k = i; k <= e; k++) if (grade(k, 6) > g) g = grade(k, 6), b = k; if (run >= 6) add("road", small, spot(b), run, say("%s: climbs at %.0f percent for %.0f m; carts manage 14 percent on a long pull", nm, g * 100, run), a[b].face); }); }
            else runs([&](size_t i) { return grade(i, 2) > 0.80; }, [&](size_t i, size_t e, double run) { double g = 0; size_t b = i; for (size_t k = i; k <= e; k++) if (grade(k, 2) > g) g = grade(k, 2), b = k; { size_t p = i > 3 ? i - 3 : 0, q = min(n - 1, e + 3), least = p; for (size_t k = p; k <= q; k++) if (a[k].floor && a[k].y < a[least].y) least = k; if (a[p].floor && a[q].floor && min(a[p].y, a[q].y) - a[least].y > 1 && std::fabs(a[p].y - a[q].y) < 0.8 * (q - p) * 0.5) { add("road", passed(i, e) ? small : blocks, spot(least), run, say("%s: a cleft %.1f m deep crosses the path within %.1f m, with no bridge, plank or jammed stone to step on", nm, min(a[p].y, a[q].y) - a[least].y, (q - p) * 0.5), a[least].face); return; } } if (run >= 1) add("road", passed(i, e) ? (g > 1.15 ? bad : small) : g > 1.15 ? blocks : g > 0.95 ? bad : small, spot(b), run, say("%s: climbs at %.0f degrees for %.1f m; a man walks 38 slowly and must scramble above it, so real paths turn in hairpins or have steps here", nm, degrees(std::atan(g)), run), a[b].face); });
            runs([&](size_t i) { return a[i].floor && a[i].cross > (cart ? 0.14 : 0.36); }, [&](size_t i, size_t e, double run) { double g = 0; size_t b = i; for (size_t k = i; k <= e; k++) if (a[k].cross > g) g = a[k].cross, b = k; if (run >= 2) add("road", cart && g > 0.22 ? bad : small, spot(b), run, say("%s: leans sideways at %.0f degrees for %.1f m; %s", nm, degrees(std::atan(g)), run, cart ? "a loaded cart tips at about 14 and roads keep under 6" : "a trodden path wears a level tread"), a[b].face); });
            runs([&](size_t i) { return a[i].floor && a[i].stands > 0; }, [&](size_t i, size_t e, double run) { size_t b = i; for (size_t k = i; k <= e; k++) if (a[k].stands > a[b].stands) b = k; add("road", a[b].wide < (cart ? 2.4 : 0.62) ? blocks : cart ? bad : small, a[b].block, a[b].stands, say("%s: something %.2f m high stands in the road over %.1f m and leaves %.1f m free; people clear a road they use", nm, a[b].stands, run, a[b].wide), faceNear(a[b].block)); }, 2);
            runs([&](size_t i) { return a[i].floor && a[i].head < room(l[i]) - 0.03; }, [&](size_t i, size_t e, double run) { size_t b = i; for (size_t k = i; k <= e; k++) if (a[k].head < a[b].head) b = k; add("head", a[b].head < (cart ? 2.6 : 1.95) ? blocks : bad, spot(b), run, say("%s: %.2f m of head room for %.1f m; %s", nm, a[b].head, run, cart ? "a loaded cart needs 3.2 m" : "paths keep 2.3 m free"), a[b].face); });
            runs([&](size_t i) { return a[i].floor && !a[i].got; }, [&](size_t i, size_t e, double run) { if (run < 1) return; V p = spot((i + e) / 2); uint32_t node = m.nearest(p, half + 0.5, 1, 1); WalkStop s; if (node != walkNone && !(m.mark[node] & walkGot)) { vector<uint32_t> path; if (escape(node, path)) s = explain(path); } if (alsoHere(s, say("%.0f m of the road %s", run, nm)) || (s.found && toldNear(s.at, 2))) return; for (auto& f : pile["walk.road"]) if (f.grade == blocks && flatLen(f.at - p) < run / 2 + f.size / 2 + 3 && f.what.rfind(r.name, 0) == 0) return; bool aside = i && e + 1 < n && run <= 4 && a[i - 1].got && a[e + 1].got; add("cannot", !aside ? blocks : cart ? bad : small, s.found ? s.at : p, run, say("road %s: %.0f m of it cannot be walked to%s%s", nm, run, s.found ? ". The way stops here: " : node == walkNone ? ". Nothing within its width is level enough to stand on" : "", s.why.c_str()), s.found ? s.face : a[(i + e) / 2].face); }, 4);
            for (auto& t : props) { double best = 1e9; size_t b = 0; for (size_t i = 0; i < n; i++) if (a[i].floor && std::fabs(a[i].y - t.at.y) < 1.5) { double d = flatLen(t.at - l[i]); if (d < best) best = d, b = i; } if (best - 0.5 * t.r < half - 0.25) add("road", cart ? bad : small, t.at, 1, say("%s: a %s stands %.1f m from the middle of the road, inside its %.1f m width", nm, walkPlain(t.name).c_str(), best, r.width), a[b].face); }
        }
        if (all > 0) { j.r.number("walk road metres in the mesh", all, "%.0f"); j.r.number("walk road metres reached, share", got / all, "%.3f"); }
    }
    void judgeWards() {
        double all = 0, got = 0; for (auto& [id, y] : plan["yards"].keys) {
            Box b; for (auto& q : y["ring"].items) b.add(V{q[(size_t)0].num, 0, q[(size_t)1].num}); double level = y["level"].num, mine = 0, ok = 0; std::unordered_map<int, pair<double, uint32_t>> lost;
            for (auto& g : m.grid) { int i0 = max(0, g.col(b.lo[0])), i1 = min(g.nx - 1, g.col(b.hi[0])), j0 = max(0, g.row(b.lo[2])), j1 = min(g.nz - 1, g.row(b.hi[2])); for (int c = j0; c <= j1; c++) for (int i = i0; i <= i1; i++) { if (g.start[c * g.nx + i] == g.start[c * g.nx + i + 1] || !walkInside(y["ring"], g.x(i), g.z(c))) continue; for (uint32_t n = g.start[c * g.nx + i + 1]; n-- > g.start[c * g.nx + i];) if (m.ok(n) && m.y[n] > level - 2 && m.y[n] < level + 2.6 && m.clear[n] >= (g.fine() ? 9 : 1)) { double s = g.step * g.step; mine += s; if (m.mark[n] & walkGot) ok += s; else if (m.head[n] > 15) { auto& q = lost[partOf(n)]; q.first += s; q.second = n; } break; } } }
            all += mine; got += ok; if (mine < 20) continue; string name = walkPlain(id); V mid = b.mid(); mid.y = level; (void)mid;
            for (auto& [part_, q] : lost) if (q.first > 6) { V at = m.pos(q.second); vector<uint32_t> path; WalkStop s; if (escape(q.second, path)) s = explain(path); if (!partStop[part_].found) partStop[part_] = s; if (alsoHere(s, say("%.0f of the %.0f square metres of the %s ward", q.first, mine, name.c_str()))) continue; add("cannot", q.first > 0.3 * mine ? blocks : q.first < 30 && q.first < 0.06 * mine ? small : bad, s.found ? s.at : at, q.first, say("%s ward: %.0f of its %.0f square metres cannot be reached from the road%s%s", name.c_str(), q.first, mine, s.found ? ". The way stops here: " : "", s.why.c_str()), s.found ? s.face : m.face[q.second]); }
        }
        if (all > 0) { j.r.number("walk ward floor, square metres", all, "%.0f"); j.r.number("walk ward floor reached, share", got / all, "%.3f"); }
    }

    bool joined(uint32_t a, uint32_t b, V mid, double r, double lo, double hi) const { std::set<uint32_t> seen{a}; std::queue<uint32_t> q; q.push(a); while (!q.empty() && seen.size() < 90000) { uint32_t n = q.front(); q.pop(); if (n == b) return true; m.next(n, [&](uint32_t c, double) { V p = m.pos(c); if (p.y >= lo && p.y <= hi && flatLen(p - mid) <= r && seen.insert(c).second) q.push(c); }); } return false; }
    void judgeWalls() {
        struct Post { V at; uint32_t node = walkNone; double wide = 0, walk = 0; int wall = 0, leg = 0; bool there = false, tower = false; string name; }; vector<Post> all; vector<vector<int>> legs; vector<pair<V, V>> ends;
        for (auto& [id, q] : plan["walls"].keys) { const auto& line = q["line"].items; const auto& walk = q["walk"].items; double thick = q["thick"].num; for (size_t k = 0; k + 1 < line.size() && k < walk.size(); k++) {
            V a{line[k][(size_t)0].num, 0, line[k][(size_t)1].num}, b{line[k + 1][(size_t)0].num, 0, line[k + 1][(size_t)1].num}, u = unit(b - a), s{-u.z, 0, u.x}; double l = len(b - a), h = walk[k].num; vector<int> mine;
            for (double t = 0.25; t < l; t += 0.5) { V c = a + u * t; if (!inMesh(c.x, c.z, 1)) continue; double lo = h - 0.4, hi = h + 0.4; if (k && t < 8) { lo = min(lo, walk[k - 1].num - 0.3); hi = max(hi, walk[k - 1].num + 0.3); } if (k + 1 < walk.size() && l - t < 8) { lo = min(lo, walk[k + 1].num - 0.3); hi = max(hi, walk[k + 1].num + 0.3); }
                Post p; p.at = {c.x, h, c.z}; for (auto& [tid, t] : plan["towers"].keys) p.tower |= flatLen(V{t["at"][(size_t)0].num, 0, t["at"][(size_t)1].num} - c) < t["radius"].num * (t["shape"].str == "square" ? 1.3 : 1) + 1.0; p.walk = h; p.wall = atoi(id.c_str()); p.leg = (int)k; p.name = id + "/" + std::to_string(k); double last = -1e9; vector<uint32_t> row; int miss = 0, slot = 0; auto close = [&] { double wide = (row.size() + slot) * 0.1; slot = miss = 0; if (wide > p.wide) { p.wide = wide; p.node = row[row.size() / 2]; int half = (int)row.size() / 2; for (int e = half; e >= 0; e--) for (int q : {half - e, half + e}) if (q < (int)row.size() && m.ok(row[q])) p.node = row[q]; } row.clear(); };
                for (double o = -thick / 2 - 0.5; o <= thick / 2 + 0.5; o += 0.1) { int g = m.gridAt(c.x + s.x * o, c.z + s.z * o); uint32_t n = walkNone; bool hollow = false; if (g >= 0) { int cell = m.grid[g].row(c.z + s.z * o) * m.grid[g].nx + m.grid[g].col(c.x + s.x * o); for (uint32_t e = m.grid[g].start[cell]; e < m.grid[g].start[cell + 1]; e++) if (m.y[e] >= lo && m.y[e] <= hi && (m.mark[e] & walkMade) && m.head[e] > 1.5 && (m.mark[e] & walkStand)) { n = e; break; } if (n == walkNone) { uint32_t e = m.gap(g, cell, h + 0.5); hollow = e < walkVoid && m.y[e] < lo; } } if (n == walkNone && hollow && !row.empty() && miss < 5) { miss++; continue; } if (!hollow) slot += miss, miss = 0; if (n == walkNone || (last > -1e8 && std::fabs(m.y[n] - last) > 0.24)) { if (!row.empty()) close(); last = -1e9; } if (n != walkNone) { row.push_back(n); last = m.y[n]; } } if (!row.empty()) close();
                p.there = p.wide >= 0.3 && p.node != walkNone; mine.push_back((int)all.size()); all.push_back(p); }
            if (!mine.empty()) { legs.push_back(mine); ends.push_back({a, b}); } } }
        size_t there_ = 0; for (auto& p : all) there_ += p.there; if (!there_) return; vector<int> up(all.size()); std::iota(up.begin(), up.end(), 0); function<int(int)> top = [&](int i) { while (up[i] != i) i = up[i] = up[up[i]]; return i; };
        auto tie = [&](int a, int b) { if (a < 0 || b < 0 || top(a) == top(b)) return; auto &p = all[a], &q = all[b]; double l = flatLen(p.at - q.at); if (l > 16 || !m.ok(p.node) || !m.ok(q.node)) return; V mid = (p.at + q.at) * 0.5; if (joined(p.node, q.node, mid, l / 2 + (l > 1 ? 6 : 2.5), min(p.walk, q.walk) - 4, max(p.walk, q.walk) + 4)) up[top(a)] = top(b); };
        auto last = [&](const vector<int>& l, bool end) { for (size_t i = 0; i < l.size(); i++) { int k = l[end ? l.size() - 1 - i : i]; if (all[k].there) return k; } return -1; };
        for (auto& l : legs) { int prev = -1; for (int k : l) if (all[k].there) { tie(prev, k); prev = k; } } for (size_t a = 0; a < legs.size(); a++) for (size_t b = a + 1; b < legs.size(); b++) for (int ea = 0; ea < 2; ea++) for (int eb = 0; eb < 2; eb++) if (flatLen((ea ? ends[a].second : ends[a].first) - (eb ? ends[b].second : ends[b].first)) < 1.5) tie(last(legs[a], ea), last(legs[b], eb));
        map<int, double> sum; double got = 0; for (size_t i = 0; i < all.size(); i++) if (all[i].there) { sum[top((int)i)] += 0.5; got += (m.mark[all[i].node] & walkGot) ? 0.5 : 0; } double most = 0; for (auto& [k, v] : sum) most = max(most, v); for (auto& p : all) if (p.there && (m.mark[p.node] & walkGot)) walks.push_back(p.node);
        j.r.number("walk wall walk, metres", there_ * 0.5, "%.0f"); j.r.number("walk wall walk in one go, metres", most, "%.0f"); j.r.number("walk wall walk reached, metres", got, "%.0f");
        for (auto& l : legs) for (size_t i = 0; i < l.size();) { auto& p = all[l[i]]; if (!p.there || p.tower || p.wide >= 1.32) { i++; continue; } size_t e = i; double least = p.wide; int at = l[i]; while (e + 1 < l.size() && all[l[e + 1]].there && !all[l[e + 1]].tower && all[l[e + 1]].wide < 1.32) { e++; if (all[l[e]].wide < least) least = all[l[e]].wide, at = l[e]; } double run = (e - i + 1) * 0.5; bool tip = i < 3 || e + 3 >= l.size(); if (run >= 1 && !has(piece(m.face[all[at].node]), {"door"})) add("narrow", least < 0.75 && !tip ? bad : small, m.pos(all[at].node), run, say("wall walk %s: %.1f m clear for %.1f m; the contract asks for 1.4 so that two men can pass", p.name.c_str(), least, run), m.face[all[at].node]); i = e + 1; }
        if (!partHere("towers") && !w.tagName.empty()) { j.r.text("walk wall walks", "no towers in this mesh, so walks without a way up are not faults here"); return; }
        map<int, vector<int>> lost; for (size_t i = 0; i < all.size(); i++) if (all[i].there && m.ok(all[i].node) && !(m.mark[all[i].node] & walkGot)) lost[partOf(all[i].node)].push_back((int)i);
        for (auto& [id, l] : lost) { if (l.size() < 5) continue; vector<uint32_t> path; WalkStop s; if (escape(all[l[l.size() / 2]].node, path)) s = explain(path); if (!partStop[id].found) partStop[id] = s; std::set<string> names; for (int k : l) names.insert(all[k].name); string who; size_t c = 0; for (auto& q : names) if (c++ < 6) who += (c > 1 ? ", " : "") + q; if (alsoHere(s, say("%.0f m of wall walk (%s)", l.size() * 0.5, who.c_str()))) continue; add("cannot", blocks, s.found ? s.at : m.pos(all[l[0]].node), l.size() * 0.5, say("%.0f m of wall walk (%s) cannot be reached%s%s", l.size() * 0.5, who.c_str(), s.found ? ". The easiest way stops here: " : ", there is no way up", s.why.c_str()), s.found ? s.face : m.face[all[l[0]].node]); }
    }
    void judgeOpenings() {
        if (w.places.empty()) return; vector<int> up(w.p.size(), -1); function<int(int)> top = [&](int i) { while (up[i] != i) i = up[i] = up[up[i]]; return i; }; map<array<int64_t, 3>, int> same; auto enter = [&](int v) { if (up[v] >= 0) return; V q = w.p[v]; auto it = same.insert({{std::llround(q.x * 500), std::llround(q.y * 500), std::llround(q.z * 500)}, v}).first; up[v] = it->second == v ? v : top(it->second); }; vector<int> mine; bool kinds[256] = {}; bool any = false; for (auto& [k, n] : w.kindName) if (k >= 0 && k < 256 && n.find("opening") != string::npos) kinds[k] = any = true; if (!any) return;
        for (size_t f = 0; f < w.f.size(); f++) if (kinds[w.kind[f]]) { mine.push_back((int)f); for (int k = 0; k < 3; k++) enter(w.f[f][k]); int a = top(w.f[f].a); up[top(w.f[f].b)] = a; up[top(w.f[f].c)] = a; }
        size_t tiny = 0; struct Hole { Box box; double area = 0; int face = -1; }; std::unordered_map<int, Hole> hole; for (int f : mine) { auto& h = hole[top(w.f[f].a)]; for (int k = 0; k < 3; k++) h.box.add(w.p[w.f[f][k]]); h.area += w.area[f]; h.face = f; } size_t lost = 0;
        for (auto& [k, h] : hole) { if (h.area < 0.12 || has(piece(h.face), {"chimney", "flue", "crack", "chamfer", "chase", "drain", "groove", "niche", "saint", "hinge", "socket"})) continue; Box b = h.box; b.grow(0.9); bool listed = false; for (auto& p : w.places) if (b.holds(p.at)) { listed = true; break; } for (size_t i = 0; i < lines.size() && !listed; i++) for (V p : walkPaced(lines[i], 0.5)) if (b.holds(p + V{0, 0.5, 0})) { listed = true; break; } if (listed || !inMesh(h.box.mid().x, h.box.mid().z, 0.5)) continue; V s = h.box.span(); if (s.y < 0.55 || max(s.x, s.z) < 0.35) { tiny++; continue; } lost++; add("unlisted", small, h.box.mid(), h.area, say("an opening of about %.1f x %.1f m is cut here but nothing is listed within a metre of it", max(s.x, s.z), s.y), h.face); }
        j.r.number("walk openings", (double)hole.size(), "%.0f"); j.r.number("walk openings not listed", (double)lost, "%.0f"); j.r.number("walk small holes not listed (beam holes, under 0.55 m)", (double)tiny, "%.0f");
    }
    void judgeTime() {
        const Json &a = plan["gates"]["1"], &b = plan["gates"]["8"]; if (!a || !b) return; V p{a["at"][(size_t)0].num, a["sill"].num, a["at"][(size_t)1].num}, q{b["at"][(size_t)0].num, b["sill"].num, b["at"][(size_t)1].num}; uint32_t s = m.nearest(p, 2.5, 1, 1), e = m.nearest(q, 2.5, 1, 1); if (s == walkNone || e == walkNone) return;
        vector<float> T; vector<uint32_t> F; if (m.go({s}, T, F, [&](uint32_t n) { return n == e; }) == walkNone) { j.r.text("walk seconds from the Crown gate to the keep door", "no way"); return; } double t = 0, far = 0; for (uint32_t n = e; F[n] != walkNone; n = F[n]) { double d = flatLen(m.pos(n) - m.pos(F[n])); t += m.pace(F[n], n, d); far += d; } j.r.number("walk seconds from the Crown gate to the keep door", t, "%.0f"); j.r.number("walk metres from the Crown gate to the keep door", far, "%.0f");
    }
    void loneFloors() {
        double area = 0; map<int, vector<uint32_t>> by; for (auto& g : m.grid) if (g.fine()) for (uint32_t n = g.base; n < g.start.back(); n++) if (m.ok(n) && !(m.mark[n] & walkGot)) { int id = partOf(n); if (partArea[id] < 1.6 || !(m.mark[n] & walkMade) || m.stuff[w.kind[m.face[n]]] == Stuff::roof) continue; m.mark[n] |= walkLone; area += g.step * g.step; }
        j.r.number("walk built floor nobody can reach, square metres", area, "%.0f"); double open = 0; for (uint32_t n = 0; n < m.size(); n++) if (m.mark[n] & walkGot) open += m.gridArea(n); j.r.number("walk ground a man can reach, square metres", open, "%.0f");
    }
    void picture() {
        if (m.grid.empty() || j.out.empty()) return; const WalkGrid& g = m.grid[keep >= 0 && keep < (int)m.grid.size() ? keep : 0]; int cut = max(1, (int)std::ceil(max(g.nx, g.nz) / 1600.0)), up = max(1, 700 / max(1, max(g.nx, g.nz))), W = g.nx / cut * up, H = g.nz / cut * up; if (W < 4 || H < 4) return; Image im(W, H); V sun = unit(V{-0.5, 0.75, -0.5});
        each(H, [&](size_t v) { for (int u = 0; u < W; u++) { int i = u / up * cut, c = (int)v / up * cut; uint32_t a = g.start[c * g.nx + i], b = g.start[c * g.nx + i + 1]; if (a == b) { im.set(u, (int)v, 0.05, 0.05, 0.08); continue; } uint32_t got = walkNone, lone = walkNone, way = walkNone; for (uint32_t n = a; n < b; n++) { if (got == walkNone && (m.mark[n] & walkGot)) got = n; if (way == walkNone && (m.mark[n] & walkWay)) way = n; if (lone == walkNone && (m.mark[n] & walkLone)) lone = n; } double s = 0.25 + 0.55 * max(0.0, dot(w.n[m.face[a]], sun)); if (way != walkNone) im.set(u, (int)v, 0.1, 0.35, 0.95); else if (lone != walkNone && (got == walkNone || lone < got)) im.set(u, (int)v, 0.55 + 0.45 * s, 0.12, 0.10); else if (got != walkNone) im.set(u, (int)v, 0.45 * s + 0.35, 0.55 * s + 0.42, 0.4 * s + 0.3); else im.set(u, (int)v, 0.6 * s, 0.6 * s, 0.62 * s); } }, 8);
        for (auto& [k, l] : pile) for (auto& f : l) { if (f.grade < bad) continue; int u = (int)((f.at.x - g.x0) / g.step) / cut * up, v = (int)((f.at.z - g.z0) / g.step) / cut * up; for (int a = 0; a < 48; a++) for (int r = 6; r < 8; r++) { int x = u + (int)std::lround(r * std::cos(a * pi / 24)), y = v + (int)std::lround(r * std::sin(a * pi / 24)); if (x >= 0 && y >= 0 && x < W && y < H) im.set(x, y, 1, f.grade == blocks ? 0.0 : 0.6, f.grade == blocks ? 0.9 : 0.0); } }
        folder(j.out); im.save(j.out + "/walk-map.png");
    }
    void standing() {
        if (j.out.empty()) return; const int W = 1025, H = 1153; const double x0 = -256, z0 = -312, s = 0.5, none = std::nan(""); vector<float> low((size_t)W * H, (float)none), next = low; std::atomic<size_t> more{0};
        each(H, [&](size_t v) { vector<array<double, 2>> q; for (int u = 0; u < W; u++) {
            double x = x0 + u * s, z = z0 + v * s; q.clear();
            for (auto& g : m.grid) { int a0 = max(0, g.col(x - 0.25)), a1 = min(g.nx - 1, g.col(x + 0.25)), b0 = max(0, g.row(z - 0.25)), b1 = min(g.nz - 1, g.row(z + 0.25)); for (int b = b0; b <= b1; b++) for (int a = a0; a <= a1; a++) { double dx = g.x(a) - x, dz = g.z(b) - z; if (std::fabs(dx) > 0.2501 || std::fabs(dz) > 0.2501) continue; size_t c = (size_t)b * g.nx + a; for (uint32_t n = g.start[c]; n < g.start[c + 1]; n++) if (m.mark[n] & walkGot) q.push_back({m.y[n], dx * dx + dz * dz}); } }
            std::sort(q.begin(), q.end()); int floors = 0;
            for (size_t i = 0; i < q.size();) { size_t e = i + 1, best = i; while (e < q.size() && q[e][0] - q[e - 1][0] < 1.0) { if (q[e][1] < q[best][1]) best = e; e++; } if (floors < 2) (floors ? next : low)[v * W + u] = (float)q[best][0]; floors++; i = e; }
            if (floors > 2) more++;
        } }, 4);
        folder(j.out); auto save = [&](const char* name, const vector<float>& f) { std::ofstream t(j.out + "/" + name, std::ios::binary); t.write((const char*)f.data(), (std::streamsize)(f.size() * 4)); return (double)std::count_if(f.begin(), f.end(), [](float a) { return a == a; }); };
        j.r.number("walk stand.f32, cells with a floor", save("stand.f32", low), "%.0f"); j.r.number("walk stand2.f32, cells with a second floor", save("stand2.f32", next), "%.0f"); j.r.number("walk cells with a third floor, not written", (double)more, "%.0f");
    }
    void flush() {
        int most = (int)j.get("most", 40); for (auto& [kind, l] : pile) { std::stable_sort(l.begin(), l.end(), [](const Fault& a, const Fault& b) { return a.grade != b.grade ? a.grade > b.grade : a.size > b.size; }); int g[4] = {}; for (auto& f : l) g[f.grade]++; for (size_t i = 0; i < l.size() && (int)i < most; i++) { auto free = looseAt(l[i].face); j.r.fault(l[i].check, l[i].grade, l[i].at, l[i].size, free ? l[i].what + " (loose piece " + free->name + ")" : l[i].what, free && l[i].owner == "?" ? free->part : l[i].owner, free ? -1 : l[i].face); } j.r.text(kind + " found (blocks, bad, small)", say("%zu (%d, %d, %d)%s", l.size(), g[3], g[2], g[1], (int)l.size() > most ? say(", the worst %d are listed", most).c_str() : "")); }
    }
    void run() {
        if (w.f.empty()) return; readPlan(); layGrids(); if (!m.size()) return; ladders(); reach(); clockMark("reached"); standing(); clockMark("stand"); if (j.get("stand", string()) == "only") return; findEscapes(); clockMark("escapes"); setGoals(); judgeGoals(); findFlights(); clockMark("flights"); judgeDoors(); clockMark("doors"); judgeCannot(); clockMark("cannot"); judgeFlights(); judgeWays(); judgeLines(); clockMark("ways"); judgeWalls(); clockMark("walls"); judgeWards(); judgeRoads(); clockMark("roads"); judgeFalls(); clockMark("falls"); judgeSlits(); clockMark("slits"); judgeRooms(); judgeTurns(); judgeOpenings(); clockMark("rooms"); judgeTime(); loneFloors(); clockMark("lone"); flush(); picture(); clockMark("map");
        j.r.number("walk cells", (double)m.size(), "%.0f"); string s; for (auto& g : m.grid) s += say("%s%.0f x %.0f m at %.2f", s.empty() ? "" : ", ", g.nx * g.step, g.nz * g.step, g.step); j.r.text("walk grids", s);
    }
};
inline bool walkDeck(string n) { for (auto& c : n) c = tolower(c); if (n.find("/rail/") != string::npos && n.find("leaf") == string::npos && n.find("grille") == string::npos) return true; for (const char* q : {"leaf", "shutter", "door", "bar", "lid", "grille"}) if (n.find(q) != string::npos) return false; for (const char* q : {"bridge", "plank", "deck", "stair", "step", "flight", "floor", "hoard", "walk", "landing", "guard", "handrail", "balust"}) if (n.find(q) != string::npos) return true; return false; }
inline void walk(Job& j) {
    World& w = j.w; size_t points = w.p.size(), faces = w.f.size(); int kind = -1; for (auto& [k, s] : w.kindStuff) if (s == Stuff::timber) kind = k; bool lent = kind < 0; if (lent) for (kind = 200; w.kindStuff.count(kind);) kind++;
    vector<WalkLoose> loose; for (auto& c : w.copies) if (walkDeck(c.name)) for (auto& m : c.frames) { loose.push_back({w.f.size(), c.name, c.part.empty() ? "?" : c.part}); int at = (int)w.p.size(); for (V q : c.p) w.p.push_back(placed(m, q)); for (auto& f : c.f) w.addFace(at + f.a, at + f.b, at + f.c, kind); }
    if (w.f.size() == faces) { WalkWork q(j); q.run(); return; }
    Tree tree = std::move(w.tree); w.tree = Tree(); if (lent) w.kindStuff[kind] = Stuff::timber; w.ready(); { WalkWork q(j); q.solid = faces; q.loose = loose; q.run(); }
    if (lent) w.kindStuff.erase(kind); w.p.resize(points); w.f.resize(faces); w.kind.resize(faces); w.tag.resize(faces); w.n.resize(faces); w.area.resize(faces); w.tree = std::move(tree); w.box = Box(); for (V q : w.p) w.box.add(q);
}

struct WalkSite {
    World w; double turn = 0, mirror = 1; V shift; int sheet = 0; string roads, yards, gates, walls; vector<array<double, 2>> ring;
    enum Kind { turf = 0, wall = 1, paving = 2, step = 3, road = 4, timber = 5, stone = 6, opening = 7, cliff = 8 };
    WalkSite(double t, double m, V s) : turn(t), mirror(m), shift(s) { static const char* n[] = {"turf", "wall_face", "paving", "step", "road", "timber", "block", "opening", "cliff"}; for (int k = 0; k < 9; k++) { w.kindName[k] = n[k]; w.kindStuff[k] = stuffNamed(n[k]); w.kindOwner[k] = "test"; } }
    V put(double x, double y, double z) const { x *= mirror; double c = std::cos(turn), s = std::sin(turn); return V{x * c + z * s, y, z * c - x * s} + shift; }
    static double ground(double x, double z) { return 0.008 * x + 0.012 * std::sin(x * 0.9) * std::cos(z * 0.7); }
    void face(V a, V b, V c, int k) { w.addFace(w.addPoint(a), w.addPoint(b), w.addPoint(c), k); }
    void prism(vector<array<double, 2>> q, double lo, double hi, int k, int topKind = -1) {
        vector<V> a; for (auto& p : q) a.push_back(put(p[0], lo, p[1])); double area = 0; for (size_t i = 0; i < a.size(); i++) { V u = a[i], v = a[(i + 1) % a.size()]; area += u.z * v.x - u.x * v.z; } if (area < 0) std::reverse(a.begin(), a.end()); size_t n = a.size(); V up{0, hi - lo, 0};
        for (size_t i = 1; i + 1 < n; i++) { face(a[0] + up, a[i] + up, a[i + 1] + up, topKind < 0 ? k : topKind); face(a[0], a[i + 1], a[i], k); } for (size_t i = 0; i < n; i++) { V u = a[i], v = a[(i + 1) % n]; face(u, v, v + up, k); face(u, v + up, u + up, k); }
    }
    void box(double x0, double x1, double lo, double hi, double z0, double z1, int k, int topKind = -1) { prism({{x0, z0}, {x1, z0}, {x1, z1}, {x0, z1}}, lo, hi, k, topKind); }
    void land(double x0, double z0, double x1, double z1, double cell, const function<double(double, double)>& h, const function<int(double, double)>& k) {
        int nx = (int)std::lround((x1 - x0) / cell), nz = (int)std::lround((z1 - z0) / cell), b = (int)w.p.size(); for (int j = 0; j <= nz; j++) for (int i = 0; i <= nx; i++) { double x = x0 + i * cell, z = z0 + j * cell; w.addPoint(put(x, h(x, z), z)); }
        for (int j = 0; j < nz; j++) for (int i = 0; i < nx; i++) { int a = b + j * (nx + 1) + i, c = a + nx + 1, q = k(x0 + (i + 0.5) * cell, z0 + (j + 0.5) * cell); if (mirror > 0) { w.addFace(a, c, a + 1, q); w.addFace(a + 1, c, c + 1, q); } else { w.addFace(a, a + 1, c, q); w.addFace(a + 1, c + 1, c, q); } }
    }
    void place(const string& what, const string& name, double x, double y, double z, double fx, double fz, double wide, double tall) { V a = put(x, y, z), f = put(fx, 0, fz) - put(0, 0, 0); w.places.push_back({what, name, a, f.x, f.z, wide, tall, "test"}); }
    void house(const string& name, double x, double z, double wide, double deep, double tall, double floor, double doorWide, double doorTall, double listWide = -1, double listTall = -1, double t = 0.5) {
        double x0 = x - wide / 2, x1 = x + wide / 2, z0 = z - deep / 2, z1 = z + deep / 2, d = doorWide / 2; box(x0 - t, x1 + t, floor - 2, floor, z0 - t, z1 + t, wall, paving); box(x0 - t, x1 + t, floor, floor + tall, z0 - t, z0, wall); box(x0 - t, x0, floor, floor + tall, z0, z1 + t, wall); box(x1, x1 + t, floor, floor + tall, z0, z1 + t, wall);
        if (doorWide > 0) { box(x0, x - d, floor, floor + tall, z1, z1 + t, wall); box(x + d, x1, floor, floor + tall, z1, z1 + t, wall); if (doorTall < tall) box(x - d, x + d, floor + doorTall, floor + tall, z1, z1 + t, wall); } else box(x0, x1, floor, floor + tall, z1, z1 + t, wall);
        box(x0 - t, x1 + t, floor + tall, floor + tall + 0.3, z0 - t, z1 + t, timber); if (listWide != 0) place("door", name + "_door", x, floor, z1 + t, 0, 1, listWide < 0 ? doorWide : listWide, listTall < 0 ? doorTall : listTall); place("room", name + "_room", x, floor, z, 0, 1, wide, tall);
    }
    double stair(const string& name, double x, double z, const vector<double>& rise, const vector<double>& run, double wide, bool deck, bool listed = true, double guard = 0.95) {
        double y = ground(x, z), at = z, y0 = y; double end = z, top = y; for (size_t i = 0; i < rise.size(); i++) { end -= i < run.size() ? run[i] : 0; top += rise[i]; }
        for (size_t i = 0; i < rise.size(); i++) { y += rise[i]; double back = i < run.size() ? at - run[i] : at; if (i + 1 < rise.size() || !deck) box(x - wide / 2, x + wide / 2, y0 - 1, y, back, at, wall, step); at = back; }
        if (deck) { box(x - wide / 2 - 0.5, x + wide / 2 + 0.5, y0 - 1, top, end - 2, end, wall, paving); if (guard > 0) { box(x - wide / 2 - 0.5, x - wide / 2 - 0.1, top, top + guard, end - 2, end, wall); box(x + wide / 2 + 0.1, x + wide / 2 + 0.5, top, top + guard, end - 2, end, wall); box(x - wide / 2 - 0.1, x + wide / 2 + 0.1, top, top + guard, end - 2, end - 1.6, wall); } place("walk", name + "_deck", x, top, end - 0.8, 0, 1, 1, 1); }
        box(x - wide / 2 - 0.35, x - wide / 2, y0 - 1, top + 0.95, end, z, wall); box(x + wide / 2, x + wide / 2 + 0.35, y0 - 1, top + 0.95, end, z, wall); if (listed) place("stair", name, x, y0, z - 0.1, 0, 1, wide, top - y0); return top;
    }
    void slit(const string& name, double x, double z, double thick, double low, double high, double inside, double outside, bool through = true, bool listed = true) {
        double y = ground(x, z), a = inside / 2, b = outside / 2, zi = z + thick / 2, zo = z - thick / 2, end = through ? zo : zo + 0.3; prism({{x - 1.5, zi}, {x - a, zi}, {x - b, end}, {x - 1.5, end}}, y + low, y + high, wall); prism({{x + a, zi}, {x + 1.5, zi}, {x + 1.5, end}, {x + b, end}}, y + low, y + high, wall); if (!through) box(x - 1.5, x + 1.5, y + low, y + high, zo, end, wall);
        box(x - 1.5, x + 1.5, y - 1, y + low, zo, zi, wall); box(x - 1.5, x + 1.5, y + high, y + 3.2, zo, zi, wall); if (listed) place("slit", name, x, y + low, zi, 0, -1, outside, high - low);
    }
    void yard(const string& name, double level, const vector<array<double, 2>>& r) { string q; for (auto& a : r) { V p = put(a[0], 0, a[1]); q += say("%s[%.5f,%.5f]", q.empty() ? "" : ",", p.x, p.z); } yards += say("%s\"%s\":{\"level\":%.3f,\"ring\":[", yards.empty() ? "" : ",", name.c_str(), level + shift.y) + q + "]}"; }
    void way(const string& name, const vector<V>& l, double wide, double tall) { Way y; y.name = name; y.part = "test"; for (V q : l) y.line.push_back({put(q.x, q.y, q.z), wide, tall}); w.ways.push_back(y); }
    void tunnel(double x, double z0, double z1, double wide, double tall) { double y = ground(x, (z0 + z1) / 2); box(x - wide / 2 - 0.5, x - wide / 2, -1, y + tall + 0.4, z0, z1, wall); box(x + wide / 2, x + wide / 2 + 0.5, -1, y + tall + 0.4, z0, z1, wall); box(x - wide / 2, x + wide / 2, y + tall, y + tall + 0.4, z0, z1, wall); }
    void addRoad(const string& name, double wide, const vector<V>& l) { string s; for (V q : l) { V p = put(q.x, q.y, q.z); s += say("%s[%.5f,%.5f,%.5f]", s.empty() ? "" : ",", p.x, p.z, p.y); } roads += say("%s{\"name\":\"%s\",\"width\":%.2f,\"points\":[", roads.empty() ? "" : ",", name.c_str(), wide) + s + "]}"; }
    Json plan() const { string r; for (auto& q : ring) { V p = put(q[0], 0, q[1]); r += say("%s[%.5f,%.5f]", r.empty() ? "" : ",", p.x, p.z); } return Json::parse("{\"ring\":[" + r + "],\"roads\":[" + roads + "],\"yards\":{" + yards + "},\"gates\":{" + gates + "},\"walls\":{" + walls + "}}"); }
    static vector<double> about(double v, int n, double by, uint64_t seed) { Random r(seed); vector<double> o; for (int i = 0; i < n; i++) o.push_back(v + r.in(-by, by)); return o; }
};
struct WalkPlant { string check; V at; double reach; string word; string what; };

inline void walkYard(WalkSite& s, bool bad_, vector<WalkPlant>& plants) {
    using S = WalkSite; auto g = S::ground; auto plant = [&](const string& c, double x, double y, double z, double r, const string& word, const string& what) { plants.push_back({c, s.put(x, y, z), r, word, what}); };
    auto rise = [](int n, int seed) { return S::about(0.19, n, 0.012, seed); }; auto run = [](int n, int seed) { return S::about(0.28, n, 0.012, seed); };
    double cartZ = 27; auto roadLift = [=](double x) { return bad_ && x > 14 && x < 24 ? 1.1 * min(1.0, min(x - 14, 24 - x) / 3.0) : 0.0; };
    auto goatLean = [=](double x, double z) { return bad_ && x > -12 && x < -6 && z > 30.6 ? 0.55 * (z - 32) : 0.0; };
    s.land(-34, -34, 34, 34, 0.5, [&](double x, double z) { return g(x, z) + (std::fabs(z - cartZ) < 3.4 ? roadLift(x) : 0) + goatLean(x, z); }, [&](double x, double z) { return std::fabs(z - cartZ) < 2.6 || z > 30.8 || (!bad_ && ((std::fabs(x + 26) < 1.6 && z > 16 && z < 27) || (std::fabs(z - 17.4) < 1.9 && x > -27 && x < -13))) ? (int)S::road : (int)S::turf; });
    s.addRoad("goat", 1.6, {{-40, g(-40, 32), 32}, {-20, g(-20, 32), 32}, {0, g(0, 32), 32}, {20, g(20, 32), 32}, {40, g(40, 32), 32}});
    s.addRoad("cart", 5.0, {{-40, g(-40, cartZ), cartZ}, {-20, g(-20, cartZ), cartZ}, {0, g(0, cartZ), cartZ}, {20, g(20, cartZ), cartZ}, {40, g(40, cartZ), cartZ}}); s.ring = {{-28, -31}, {28, -31}, {28, 22}, {-28, 22}};
    auto house = [&](const char* n, double x, double z) { s.house(n, x, z, 3, 3, 2.5, g(x, z + 2) + 0.12, 0.95, 2.0); };
    if (!bad_) {
        s.tunnel(-2, 5, 10, 1.0, 2.1); s.way("good_tunnel", {{-2, g(-2, 5), 5.2}, {-2, g(-2, 10), 9.8}}, 1.0, 2.1); s.yard("open", g(-10, 9), {{-13, 6}, {-5, 6}, {-5, 12}, {-13, 12}}); { Copies c; c.name = "barrel"; c.p = {{-0.3, 0, -0.3}, {0.3, 0, -0.3}, {0, 1, 0.3}, {0, 0.6, 0}}; c.f = {{0, 1, 2}}; c.frames = {{s.put(6, g(6, 23.4), 23.4), 0, 0, 1}}; s.w.copies.push_back(c); }
        house("good_a", -22, -22); house("good_b", 14, -10); s.stair("good_stair", -22, 4, rise(12, 3), run(11, 4), 1.1, true); s.slit("good_slit", 0, 14, 1.0, 1.0, 1.95, 0.95, 0.09); s.slit("good_slit_b", 10, 14, 0.8, 0.95, 1.8, 0.8, 0.08);
        s.land(-12, -14, -4, -6, 0.1, [&](double x, double z) { Random r((uint64_t)std::llround(x * 10 + 400) * 7919 + (uint64_t)std::llround(z * 10 + 400)); return g(x, z) + 0.05 + r.in(-0.018, 0.018); }, [](double, double) { return (int)S::paving; }); s.place("floor", "cobbles", -8, g(-8, -10) + 0.05, -10, 0, 0, 1, 1);
        double y = g(2, 4), top = s.stair("rail_stair", 2, 4, rise(8, 7), run(7, 8), 1.0, true, true, 0); (void)y; double e = 4; for (double v : run(7, 8)) e -= v; for (double x : {0.96, 3.04}) s.box(x - 0.03, x + 0.03, top + 0.92, top + 0.99, e - 2, e, S::timber); s.box(1.0, 3.0, top + 0.92, top + 0.99, e - 1.98, e - 1.92, S::timber); for (double x : {0.96, 3.04}) for (double z : {e - 0.05, e - 1.95}) s.box(x - 0.04, x + 0.04, top, top + 0.95, z - 0.04, z + 0.04, S::timber);
        { double cx = 20, cz = 2, r = 1.1, y0 = g(cx, cz) + 0.04; int n = 16; auto ang = [&](double a) { return array<double, 2>{std::cos(a), std::sin(a)}; }; for (int i = 0; i < 24; i++) { double a = 2 * pi * i / 24, b = 2 * pi * (i + 1) / 24; auto p = ang(a), q = ang(b); bool low = i >= 22 || i < 1, high = i >= 18 && i < 21; double lo = low ? y0 + 2.1 : y0 - 1, hi = y0 + 6.2; double deck = y0 + 0.19 * n; if (high) { s.prism({{cx + r * p[0], cz + r * p[1]}, {cx + r * q[0], cz + r * q[1]}, {cx + 1.5 * q[0], cz + 1.5 * q[1]}, {cx + 1.5 * p[0], cz + 1.5 * p[1]}}, lo, deck, S::wall, S::paving); lo = deck + 2.1; } s.prism({{cx + r * p[0], cz + r * p[1]}, {cx + r * q[0], cz + r * q[1]}, {cx + 1.5 * q[0], cz + 1.5 * q[1]}, {cx + 1.5 * p[0], cz + 1.5 * p[1]}}, lo, hi, S::wall); }
          s.prism([&] { vector<array<double, 2>> o; for (int k = 0; k < 24; k++) { auto a = ang(2 * pi * k / 24); o.push_back({cx + r * a[0], cz + r * a[1]}); } return o; }(), y0 - 1, y0, S::paving); s.prism([&] { vector<array<double, 2>> o; for (int k = 0; k < 10; k++) { auto a = ang(2 * pi * k / 10); o.push_back({cx + 0.12 * a[0], cz + 0.12 * a[1]}); } return o; }(), y0, y0 + 6, S::step);
          Random rr(5); double st = 2 * pi * (16.5 / 24) / n; for (int i = 0; i < n; i++) { double a = 0.35 + st * i, y1 = y0 + 0.19 * (i + 1) + (i + 1 < n ? rr.in(-0.008, 0.008) : 0), b = a + st * 1.03 + (i + 1 == n ? 0.92 : 0); vector<array<double, 2>> o{{cx, cz}}; for (int k = 0; k <= 4; k++) { auto q = ang(a + (b - a) * k / 4); o.push_back({cx + 1.14 * q[0], cz + 1.14 * q[1]}); } s.prism(o, max(y0 - 0.5, y1 - 0.35), y1, S::step); }
          double deck = y0 + 0.19 * n; s.box(cx - 0.6, cx + 1.4, y0 - 1, deck, cz - 3.4, cz - 1.42, S::wall, S::paving); s.box(cx - 0.9, cx - 0.6, y0 - 1, deck + 1, cz - 3.4, cz - 1.3, S::wall); s.box(cx + 1.1, cx + 1.4, deck, deck + 1, cz - 3.4, cz - 1.0, S::wall); s.box(cx - 0.6, cx + 1.1, deck, deck + 1, cz - 3.4, cz - 3.1, S::wall); { auto q = ang(5.56); double ux = q[0], uz = q[1]; s.prism({{cx + 0.1 * ux + 0.06 * uz, cz + 0.1 * uz - 0.06 * ux}, {cx + 1.12 * ux + 0.06 * uz, cz + 1.12 * uz - 0.06 * ux}, {cx + 1.12 * ux - 0.06 * uz, cz + 1.12 * uz + 0.06 * ux}, {cx + 0.1 * ux - 0.06 * uz, cz + 0.1 * uz + 0.06 * ux}}, deck - 0.35, deck + 1, S::wall); } s.place("stair", "spiral", cx + 0.7, y0, cz + 0.2, 1, 0, 1, 3); s.place("walk", "spiral_deck", cx + 0.3, deck, cz - 2.3, 0, 1, 1, 1); }
        s.addRoad("path", 1.6, {{-26, g(-26, 27), 27}, {-26, g(-26, 18), 18}, {-14, g(-14, 17), 17}});
        double wy = 4.0; s.box(-20, 20, -2, wy, -29.2, -26.8, S::wall, S::paving); s.box(-20, 20, wy, wy + 0.95, -29.2, -28.7, S::wall); s.box(-20, 2.0, wy, wy + 0.9, -27.05, -26.8, S::wall); s.box(3.4, 20, wy, wy + 0.9, -27.05, -26.8, S::wall); for (double x : {-20.0, 19.7}) s.box(x, x + 0.3, wy, wy + 0.95, -29.2, -26.8, S::wall);
        { double y1 = g(12, -26.2), n = 21, x = 2.0 + 21 * 0.28 + 1.2; Random r(9); for (int i = 0; i < n; i++) { double top_ = y1 + (wy - y1) * (i + 1) / n + (i + 1 < n ? r.in(-0.009, 0.009) : 0), back = i + 1 < n ? x - 0.28 + r.in(-0.01, 0.01) : 2.0; s.box(back, x, y1 - 1, top_, -26.8, -25.7, S::wall, S::step); x = back; } s.box(1.7, 2.0, y1 - 1, wy + 0.95, -26.8, -25.4, S::wall); vector<array<double, 2>> q{{2.0, -25.7}, {9.08, -25.7}, {9.08, -25.4}, {2.0, -25.4}}; s.prism(q, y1 - 1, wy + 0.95, S::wall); s.place("stair", "wall_stair", 8.9, y1, -26.2, 1, 0, 1.1, wy - y1); }
        V a = s.put(-20, 0, -28), b = s.put(20, 0, -28); s.walls = say("\"0\":{\"thick\":2.4,\"walk\":[%.3f],\"line\":[[%.5f,%.5f],[%.5f,%.5f]]}", wy + s.shift.y, a.x, a.z, b.x, b.z); return;
    }
    s.tunnel(-10, 6.5, 11, 1.0, 1.5); s.way("low_tunnel", {{-10, g(-10, 6.7), 6.7}, {-10, g(-10, 10.8), 10.8}}, 1.0, 2.0); plant("walk.head", -10, g(-10, 8), 8.7, 2.5, "1.50 m high here", "listed way 1.5 m high"); s.way("lost_way", {{-14, 3.2, 8}, {-14, 3.2, 12}}, 1, 2); plant("walk.cannot", -14, 3.2, 8.4, 1.5, "no floor within", "listed way that is not there");
    s.box(4, 8, -1, 2.6, 6, 6.4, S::wall); s.box(4, 8, -1, 2.6, 9.8, 10.2, S::wall); s.box(4, 4.4, -1, 2.6, 6.4, 9.8, S::wall); s.box(7.6, 8, -1, 2.6, 6.4, 9.8, S::wall); s.yard("shut", g(6, 8), {{3, 5}, {9, 5}, {9, 11}, {3, 11}}); plant("walk.cannot", 6, 0.1, 8, 3.2, "square metres cannot be reached", "part of a ward shut in by walls");
    plant("walk.road", -9, 0, 32, 4, "leans sideways", "path leaning at 29 degrees"); { Copies c; c.name = "barrel"; c.p = {{-0.3, 0, -0.3}, {0.3, 0, -0.3}, {0, 1, 0.3}, {0, 0.6, 0}}; c.f = {{0, 1, 2}}; c.frames = {{s.put(0, g(0, cartZ), cartZ + 0.5), 0, 0, 1}}; s.w.copies.push_back(c); plant("walk.road", 0, 0, cartZ + 0.5, 0.6, "barrel", "barrel in the road"); }
    double f = 0; s.house("high", -22, -22, 3, 3, 2.5, f = g(-22, -20) + 1.25, 0.95, 2.0); plant("walk.door", -22, f - 0.6, -20, 1.7, "1.2", "door 1.25 m above the ground"); s.house("shut", -10, -22, 3, 3, 2.5, f = g(-10, -20) + 0.1, 0, 0, 0); plant("walk.room", -10, f, -22, 1.5, "no door", "room with no door"); s.house("solid", 2, -22, 3, 3, 2.5, f = g(2, -20) + 0.1, 0, 0, 1.0, 2.0); plant("walk.door", 2, f, -20, 1.2, "no opening", "listed door with solid wall");
    s.house("small", 14, -22, 3, 3, 2.5, f = g(14, -20) + 0.1, 0.7, 2.0, 1.0, 2.0); plant("walk.door", 14, f, -20.2, 1.2, "0.70 m wide", "door 0.70 m wide, listed 1.0"); s.house("sill", 24, -22, 3, 3, 2.5, f = g(24, -20) + 0.05, 1.0, 2.3); s.box(23.5, 24.5, f - 0.2, f + 0.31, -20.4, -20.1, S::wall); plant("walk.door", 24, f, -20.2, 1.2, "trip", "sill of 0.31 m");
    s.house("wall_behind", -22, -10, 3, 3, 2.5, f = g(-22, -8) + 0.1, 1.0, 2.0); s.box(-23.2, -20.8, f, f + 2.5, -9.2, -8.9, S::wall); plant("walk.door", -22, f, -8.3, 1.3, "straight", "wall 0.4 m behind the door"); s.house("low_door", -10, -10, 3, 3, 2.5, f = g(-10, -8) + 0.1, 1.0, 1.6); plant("walk.door", -10, f, -8.2, 1.2, "1.60 m high", "door 1.6 m high"); s.house("low_room", 2, -10, 3, 3, 1.88, f = g(2, -8) + 0.1, 1.0, 1.88); plant("walk.room", 2, f, -10, 1.2, "1.88", "room 1.88 m high");
    s.box(13.2, 13.75, -1, 2.6, -13, -8, S::wall); s.box(14.25, 14.8, -1, 2.6, -13, -8, S::wall); s.box(13.2, 14.8, -1, 3, -17.5, -17, S::wall); s.box(12.4, 13.2, -1, 3, -17.5, -12.9, S::wall); s.box(14.8, 15.6, -1, 3, -17.5, -12.9, S::wall); s.place("floor", "end_of_lane", 14, g(14, -15), -15, 0, 1, 1, 1); plant("walk.narrow", 14, g(14, -10), -10.5, 3, "0.50", "lane 0.50 m wide");
    s.box(23.0, 23.5, -1, 2.6, -13, -8, S::wall); s.box(24.5, 25, -1, 2.6, -13, -8, S::wall); s.box(23.0, 25, g(24, -10) + 1.7, 2.8, -10.4, -10.1, S::timber); s.box(23.0, 25, -1, 3, -17.5, -17, S::wall); s.box(22.4, 23.0, -1, 3, -17.5, -12.9, S::wall); s.box(25, 25.6, -1, 3, -17.5, -12.9, S::wall); s.place("floor", "past_the_beam", 24, g(24, -15), -15, 0, 1, 1, 1); plant("walk.head", 24, g(24, -10), -10.3, 1.2, "1.7", "beam 1.70 m above the way");
    { auto r = S::about(0.19, 12, 0.01, 21); r[3] = 0.25; r[4] = 0.13; r[7] = 0.245; r[8] = 0.135; s.stair("uneven", -22, 4, r, run(11, 5), 1.1, true); plant("walk.step", -22, 1, 2.5, 2.2, "differ", "uneven risers"); } { auto r = S::about(0.19, 12, 0.01, 22); r[6] = 0.47; s.stair("jump", -16, 4, r, run(11, 6), 1.1, true); plant("walk.step", -16, 1.3, 2.4, 1.6, "0.47", "one riser of 0.47 m"); }
    { auto r = S::about(0.18, 10, 0.008, 23); r.back() = 0.27; s.stair("last", -10, 4, r, run(9, 7), 1.1, true); plant("walk.step", -10, 1.8, 1.4, 1.4, "last step", "last step of 0.27 m"); } s.stair("same", -4, 4, S::about(0.18, 12, 0, 1), S::about(0.28, 11, 0, 1), 1.1, true); plant("walk.step", -4, 1, 2.5, 2.2, "hand-cut", "identical steps");
    s.stair("steep", 2, 4, S::about(0.2, 12, 0.008, 24), S::about(0.14, 11, 0.008, 25), 1.1, true); plant("walk.step", 2, 1.2, 3.2, 1.6, "foothold", "treads 0.14 m deep"); s.stair("to_nothing", 8, 4, rise(9, 26), run(9, 27), 1.1, false); plant("walk.stray", 8, 1.7, 1.6, 1.5, "nothing", "stair that leads nowhere"); s.stair("hidden", 14, 4, rise(11, 28), run(10, 29), 1.1, true, false); plant("walk.unlisted", 14, 1, 2.6, 2.0, "no stair is listed", "stair missing from the list");
    { double top = s.stair("open", 21, 4, rise(10, 30), run(9, 31), 1.1, true, true, 0); plant("walk.fall", 21, top, 0.4, 2.2, "nothing to stop", "deck with no rail"); double t2 = s.stair("kerb", 26, 4, rise(10, 32), run(9, 33), 1.1, true, true, 0.45); plant("walk.fall", 26, t2, 0.4, 2.2, "kerb", "deck with a kerb of 0.45 m"); }
    s.slit("high_slit", -6, 14, 0.8, 1.95, 2.6, 0.9, 0.09); plant("walk.slit", -6, 1.95, 14.4, 1.2, "", "slit with its sill 1.95 m up"); s.slit("blind_slit", 2, 14, 0.9, 1.0, 1.9, 0.9, 0.09, false); plant("walk.slit", 2, 1, 14.4, 1.2, "blind", "slot that does not go through"); s.slit("tunnel_slit", 10, 14, 1.6, 1.0, 1.9, 0.1, 0.1); plant("walk.slit", 10, 1, 14.8, 1.2, "degrees", "slit with no splay in a thick wall");
    s.house("split", 20, 13, 5, 3, 2.6, f = g(20, 15) + 0.1, 1.0, 2.0); s.box(20.9, 20.95, f, f + 2.6, 11.5, 14.5, S::timber); s.place("room", "behind_boards", 21.8, f, 13, 0, 0, 1.5, 2.6); plant("walk.room", 21.8, f, 13, 1.2, "no door", "room behind a 0.05 m partition with no door");
    { double y = g(-18, 14); s.box(-20.8, -20, -1, 2.2, 10, 17, S::wall); s.box(-19.45, -14, -1, 2.2, 10.55, 17, S::wall); s.box(-20.8, -14, -1, 2.2, 9.2, 10, S::wall); s.box(-20.8, -14, y + 1.97, 2.6, 9.2, 17, S::timber); s.box(-14.5, -14, -1, 2.2, 10, 10.55, S::wall); s.place("floor", "round_the_corner", -15, g(-15, 10.3), 10.3, 0, 0, 1, 1); plant("walk.turn", -19.7, y, 10.3, 1.6, "spear", "corner too tight for a spear"); plant("walk.narrow", -18.5, y, 11.5, 5.5, "0.55 m wide", "passage 0.55 m wide"); }
    { vector<array<double, 2>> l{{26, 8}, {26, 12}, {29.2, 13.5}}; double y = g(26, 11), t = std::atan2(3.2, 1.5) / 2, k = std::tan(t); auto off = [&](double o) { double ux = 3.2 / std::hypot(3.2, 1.5), uz = 1.5 / std::hypot(3.2, 1.5); return vector<array<double, 2>>{{26 + o, 8}, {26 + o, 12 - o * k}, {29.2 + o * uz, 13.5 - o * ux}}; }; auto strip = [&](double a, double b, double lo, double hi) { auto p = off(a), q = off(b); for (int i = 0; i < 2; i++) s.prism({p[i], q[i], q[i + 1], p[i + 1]}, lo, hi, S::wall); };
      strip(-0.9, -0.5, -1, y + 2.2); strip(0.5, 0.9, -1, y + 2.2); strip(-0.5, 0.5, y + 1.68, y + 2.2); { auto p = off(-0.9)[2], q = off(0.9)[2]; s.prism({p, q, {q[0] + 0.36, q[1] + 0.17}, {p[0] + 0.36, p[1] + 0.17}}, -1, y + 2.2, S::wall); } s.place("floor", "end_of_bend", 28.6, g(28.6, 13.2), 13.2, 0, 0, 1, 1); plant("walk.head", 26.6, y, 11.6, 4.5, "1.6", "passage 1.68 m high"); plant("walk.turn", 26.2, y, 12, 1.8, "!", "a wide bend of 65 degrees under a low roof is no spear corner"); }
    s.box(5.5, 6.5, -0.5, 1.2, -4.5, -3.8, S::wall); s.box(5.8, 6.2, 0.2, 1.0, -4.52, -4.2, S::opening); plant("walk.unlisted", 6, 0.7, -4.3, 1.0, "opening", "opening missing from the list");
    s.box(-8.6, -7.5, -0.5, g(-8, cartZ) + 0.9, cartZ - 0.4, cartZ + 0.6, S::stone); plant("walk.road", -8, 0.8, cartZ, 1.2, "stands in the road", "boulder on the road"); plant("walk.road", 19, 1.2, cartZ, 4, "planned height", "road 1.1 m above the plan"); plant("walk.road", 15.5, 0.6, cartZ, 3, "percent", "road climbing at 37 percent");
    s.box(5, 6, -1, 4.2, cartZ + 2.9, cartZ + 3.6, S::wall); s.box(5, 6, -1, 4.2, cartZ - 3.6, cartZ - 2.9, S::wall); s.box(5, 6, g(5.5, cartZ) + 2.7, 4.2, cartZ - 3.6, cartZ + 3.6, S::wall); plant("walk.head", 5.5, 0, cartZ, 1.5, "2.7", "arch 2.7 m high over a cart road");
    double wy = 4.0; s.box(-20, 20, -2, wy, -29.2, -26.8, S::wall, S::paving); s.box(-20, 20, wy, wy + 0.95, -29.2, -28.0, S::wall); V a = s.put(-20, 0, -28), b = s.put(20, 0, -28); s.walls = say("\"0\":{\"thick\":2.4,\"walk\":[%.3f],\"line\":[[%.5f,%.5f],[%.5f,%.5f]]}", wy + s.shift.y, a.x, a.z, b.x, b.z); plant("walk.cannot", 0, 2, -26.8, 22, "wall walk", "wall walk with no way up"); plant("walk.narrow", 0, wy, -27.4, 21, "wall walk", "wall walk 1.2 m clear");
}
inline bool walkTest() {
    Exam e("walk"); struct Set { const char* name; double turn, mirror; V shift; }; vector<Set> sets{{"plain", 0, 1, {0, 0, 0}}, {"turned, near 250", 0.37, 1, {214, 38, -205}}, {"mirrored and turned", -0.93, -1, {-190, -7, 160}}}; const char* only = getenv("WALK_SET"); bool wordy = getenv("WALK_SHOW") != nullptr;
    for (auto& k : sets) { if (only && string(k.name).find(only) == string::npos) continue;
        for (bool planted : {false, true}) {
            WalkSite s(k.turn, k.mirror, k.shift); vector<WalkPlant> plants; walkYard(s, planted, plants); s.w.ready(); Report r; Job j{s.w, r, s.plan(), {}, wordy ? "Build/Form/try/break-walk/test" : ""}; j.opt["time"] = wordy ? "1" : "0"; walk(j);
            if (wordy) for (auto& f : r.list) fprintf(stderr, "      %d %-14s (%.1f, %.1f, %.1f) %s\n", f.grade, f.check.c_str(), f.at.x, f.at.y, f.at.z, f.what.c_str());
            if (!planted) { e.expect(r.list.empty(), say("%s: the clean yard raises nothing, got %zu%s", k.name, r.list.size(), r.list.empty() ? "" : (": " + r.list[0].check + " " + r.list[0].what).c_str())); double go = 0, share = 0; for (auto& [n, v] : r.numbers) { if (n == "walk wall walk in one go, metres") go = atof(v.c_str()); if (n == "walk places reached, share") share = atof(v.c_str()); } e.expect(go > 37 && share == 1, say("%s: 40 m of wall walk in one go, got %.0f; places reached %.2f", k.name, go, share)); continue; }
            size_t used = 0; for (auto& p : plants) { if (p.word == "!") { bool quiet = true; for (auto& f : r.list) quiet &= f.check != p.check || len(f.at - p.at) > p.reach; e.expect(quiet, say("%s: %s", k.name, p.what.c_str())); continue; } bool found = false; string near; for (auto& f : r.list) { double d = len(f.at - p.at); if (f.check != p.check || d > p.reach) continue; near = f.what; if (f.what.find(p.word) != string::npos) { found = true; break; } } used += found; e.expect(found, say("%s: %s is found as %s%s", k.name, p.what.c_str(), p.check.c_str(), found || near.empty() ? "" : (", but the text is: " + near).c_str())); }
            size_t loose = 0; string first; for (auto& f : r.list) { bool known = false; for (auto& p : plants) known |= len(f.at - p.at) <= p.reach + 2.5; if (!known) { loose++; if (first.empty()) first = f.check + " " + f.what; } } e.expect(loose == 0, say("%s: nothing is raised away from the plants, got %zu %s", k.name, loose, first.c_str()));
        }
    }
    { World w; Report r; Job j{w, r, {}, {}, ""}; w.ready(); walk(j); e.expect(r.list.empty(), "an empty mesh raises nothing"); }
    { World w; w.addGround(-250, -250, 250, 250, 4, [](double x, double z) { return 40 * std::sin(x * 0.02) + 25 * std::cos(z * 0.031) + 0.2 * x; }); w.ready(); Report r; Job j{w, r, {}, {}, ""}; walk(j); e.expect(r.list.empty(), say("a bare mountain with no names, places or plan raises nothing, got %zu", r.list.size())); }
    return e.done();
}
static Enlist walkEntry("walk", "can a man in armour use the place: reach, width, head room, steps, falls, doors, slits, rooms, roads; most=40 time=1 fine=0.1 broad=0.25 tracks=<cuts.json with the true road lines, found by itself for world.vmsh, none to leave out>", walk, walkTest);
}
