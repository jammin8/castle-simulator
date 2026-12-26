#pragma once
#include "crag.hpp"
namespace rock {
struct Fold { V3 at; double deep; };
inline vector<Fold> folds(const Shell& s, double least = 1e-4) {
    const double C = 0.5; size_t nt = s.t.size() / 3; auto low = [&](double v) { return (long)std::floor(v / C); }; auto key = [](long x, long y, long z) { return ((uint64_t)(x + (1 << 20)) << 42) | ((uint64_t)(y + (1 << 20)) << 21) | (uint64_t)(z + (1 << 20)); };
    vector<std::pair<uint64_t, uint32_t>> cell; cell.reserve(nt * 3);
    auto box = [&](std::initializer_list<V3> l, long* b) { V3 a{1e9, 1e9, 1e9}, c{-1e9, -1e9, -1e9}; for (V3 p : l) { a = {min(a.x, p.x), min(a.y, p.y), min(a.z, p.z)}; c = {max(c.x, p.x), max(c.y, p.y), max(c.z, p.z)}; } b[0] = low(a.x); b[1] = low(a.y); b[2] = low(a.z); b[3] = low(c.x); b[4] = low(c.y); b[5] = low(c.z); };
    for (size_t t = 0; t < nt; t++) { long b[6]; box({s.p[s.t[3 * t]], s.p[s.t[3 * t + 1]], s.p[s.t[3 * t + 2]]}, b); for (long x = b[0]; x <= b[3]; x++) for (long y = b[1]; y <= b[4]; y++) for (long z = b[2]; z <= b[5]; z++) cell.push_back({key(x, y, z), (uint32_t)t}); }
    std::sort(cell.begin(), cell.end()); std::unordered_map<uint64_t, std::pair<size_t, size_t>> at; at.reserve(cell.size() / 4); for (size_t i = 0; i < cell.size();) { size_t j = i; while (j < cell.size() && cell[j].first == cell[i].first) j++; at[cell[i].first] = {i, j}; i = j; }
    vector<Fold> all; std::mutex lock; parallel(nt, [&](size_t from, size_t to) { vector<Fold> out; vector<uint32_t> seen; for (size_t t = from; t < to; t++) for (int e = 0; e < 3; e++) {
        uint32_t i = s.t[3 * t + e], j = s.t[3 * t + (e + 1) % 3]; if (i > j) continue; V3 a = s.p[i], b = s.p[j]; long q[6]; box({a, b}, q); seen.clear();
        for (long x = q[0]; x <= q[3]; x++) for (long y = q[1]; y <= q[4]; y++) for (long z = q[2]; z <= q[5]; z++) { auto g = at.find(key(x, y, z)); if (g == at.end()) continue; for (size_t h = g->second.first; h < g->second.second; h++) {
            uint32_t o = cell[h].second, A = s.t[3 * o], B = s.t[3 * o + 1], D = s.t[3 * o + 2]; if (A == i || B == i || D == i || A == j || B == j || D == j) continue; V3 u = s.p[A], v = s.p[B], w = s.p[D], n = cross(v - u, w - u); double l = len(n); if (l < 1e-12) continue; double da = dot(a - u, n) / l, db = dot(b - u, n) / l; if (da * db >= 0 || min(std::fabs(da), std::fabs(db)) < least) continue;
            V3 m = a + (b - a) * (da / (da - db)); if (dot(cross(v - u, m - u), n) < 0 || dot(cross(w - v, m - v), n) < 0 || dot(cross(u - w, m - w), n) < 0) continue; if (std::find(seen.begin(), seen.end(), o) != seen.end()) continue; seen.push_back(o); out.push_back({m, min(std::fabs(da), std::fabs(db))}); } }
    } std::lock_guard<std::mutex> g(lock); all.insert(all.end(), out.begin(), out.end()); });
    std::sort(all.begin(), all.end(), [](const Fold& a, const Fold& b) { return a.deep > b.deep; }); return all;
}
inline size_t deep(const vector<Fold>& f, double d = 0.01) { size_t n = 0; for (auto& q : f) n += q.deep > d; return n; }
inline Shell readShell(const string& in, vector<uint8_t>* kind = nullptr) { std::ifstream f(in, std::ios::binary); char w[4]; uint32_t nv = 0, nt = 0; f.read(w, 4); f.read((char*)&nv, 4); f.read((char*)&nt, 4); Shell s; s.p.resize(nv); s.t.resize(3ull * nt); f.read((char*)s.p.data(), nv * sizeof(V3)); f.read((char*)s.t.data(), s.t.size() * 4); if (kind) { kind->resize(nt); f.read((char*)kind->data(), nt); } return s; }
inline void thinClean(Shell& s, double tile, double error, double turnError, const std::function<double(V3)>& ease, int turns = 4) {
    const Shell whole = s; vector<std::pair<V3, double>> spots; std::unordered_map<uint64_t, vector<uint32_t>> cell; const double C = 1.0; auto key = [&](V3 p) { return ((uint64_t)((long)std::floor(p.x / C) + (1 << 20)) << 42) | ((uint64_t)((long)std::floor(p.y / C) + (1 << 20)) << 21) | (uint64_t)((long)std::floor(p.z / C) + (1 << 20)); };
    auto easy = [&](V3 p) { double e = ease(p); auto i = cell.find(key(p)); if (i != cell.end()) for (uint32_t k : i->second) if (len(p - spots[k].first) < spots[k].second) return min(e, 0.02); return e; };
    Shell best; size_t least = SIZE_MAX; auto first = folds(whole); fprintf(stderr, "crossings before thinning %zu, over 1 cm %zu", first.size(), deep(first));
    for (int t = 0; t < turns; t++) { s = whole; thinAll(s, tile, error, easy); flip(s, turnError, easy); auto f = folds(s); size_t n = deep(f); fprintf(stderr, "; turn %d: %zu, over 1 cm %zu, %zu triangles", t, f.size(), n, s.t.size() / 3); if (n < least) { least = n; best = s; } if (f.empty()) break;
        for (auto& q : f) { uint32_t k = spots.size(); double r = 0.22 + 0.12 * t + q.deep; spots.push_back({q.at, r}); for (int a = -1; a <= 1; a++) for (int b = -1; b <= 1; b++) for (int c = -1; c <= 1; c++) cell[key(q.at + V3{a * C, b * C, c * C})].push_back(k); } }
    fprintf(stderr, "\n"); s = std::move(best);
}
}
