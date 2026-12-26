#pragma once
#include "mesh.hpp"

struct Guard {
    struct Tri { int v[3]; V3 p[3]; int face; bool built; };
    const Mesh& m; int from; double cell = 0.5, noise = 1e-4; bool whole = false;
    vector<int> heads[2], next, item; vector<uint8_t> near; uint32_t mask = 0; size_t refused = 0;
    Guard(const Mesh& mesh, int built) : m(mesh), from(built) {}

    bool ours(int f) const { return m.kind[f] >= from && m.kind[f] != 255; }
    static uint32_t mix(int x, int y, int z) { uint32_t h = uint32_t(x) * 73856093u ^ uint32_t(y) * 19349663u ^ uint32_t(z) * 83492791u; h ^= h >> 15; h *= 0x2c1b3c6du; return h ^ (h >> 13); }
    int low(double v) const { return (int)std::floor(v / cell); }
    template <class Fn> void cells(const V3* q, Fn fn) const {
        int a[3], b[3]; const double lo[3] = {min(q[0].x, min(q[1].x, q[2].x)), min(q[0].y, min(q[1].y, q[2].y)), min(q[0].z, min(q[1].z, q[2].z))}, hi[3] = {max(q[0].x, max(q[1].x, q[2].x)), max(q[0].y, max(q[1].y, q[2].y)), max(q[0].z, max(q[1].z, q[2].z))};
        for (int i = 0; i < 3; i++) { a[i] = low(lo[i]); b[i] = low(hi[i]); }
        if (int64_t(b[0] - a[0] + 1) * (b[1] - a[1] + 1) * (b[2] - a[2] + 1) <= 8) { for (int x = a[0]; x <= b[0]; x++) for (int y = a[1]; y <= b[1]; y++) for (int z = a[2]; z <= b[2]; z++) fn(mix(x, y, z) & mask); return; }
        V3 n = cross(q[1] - q[0], q[2] - q[0]); double room = (std::fabs(n.x) + std::fabs(n.y) + std::fabs(n.z)) * cell * 0.5 + len(n) * 1e-3 + 1e-12, base = dot(q[0], n);
        for (int x = a[0]; x <= b[0]; x++) for (int y = a[1]; y <= b[1]; y++) for (int z = a[2]; z <= b[2]; z++) if (std::fabs(((x + 0.5) * n.x + (y + 0.5) * n.y + (z + 0.5) * n.z) * cell - base) <= room) fn(mix(x, y, z) & mask);
    }
    Tri tri(int f) const { Tri t; t.face = f; t.built = ours(f); for (int k = 0; k < 3; k++) { t.v[k] = m.org[3 * f + k]; t.p[k] = m.p[t.v[k]]; } return t; }
    void add(int f) { if (m.dead[f] || m.kind[f] == 255) return; Tri t = tri(f); if ((whole || !t.built) && wide(t)) return; vector<int>& head = heads[t.built]; cells(t.p, [&](uint32_t c) { item.push_back(f); next.push_back(head[c]); head[c] = item.size() - 1; }); }
    bool wide(const Tri& t) const { return len(t.p[1] - t.p[0]) > 12 || len(t.p[2] - t.p[0]) > 12; }
    void fill() { size_t n = 1; while (n < m.faces()) n *= 2; mask = n - 1; for (auto& h : heads) h.assign(n, -1); next.clear(); item.clear(); next.reserve(3 * m.faces()); item.reserve(3 * m.faces());
        near.assign(1u << 22, 0); auto spots = [&](size_t f, int more, auto fn) { V3 lo = m.p[m.org[3 * f]], hi = lo; for (int k = 1; k < 3; k++) { V3 q = m.p[m.org[3 * f + k]]; lo = {min(lo.x, q.x), min(lo.y, q.y), min(lo.z, q.z)}; hi = {max(hi.x, q.x), max(hi.y, q.y), max(hi.z, q.z)}; } auto at = [](double v) { return int(std::floor(v * 0.25)); };
            for (int x = at(lo.x) - more; x <= at(hi.x) + more; x++) for (int y = at(lo.y) - more; y <= at(hi.y) + more; y++) for (int z = at(lo.z) - more; z <= at(hi.z) + more; z++) if (fn(mix(x, y, z) & (near.size() - 1))) return; };
        vector<uint8_t> want(m.faces(), 0); parallel(m.faces(), [&](size_t s, size_t e) { for (size_t f = s; f < e; f++) if (!m.dead[f] && ours(f)) { want[f] = 1; spots(f, 1, [&](uint32_t c) { if (!near[c]) __atomic_store_n(&near[c], 1, __ATOMIC_RELAXED); return false; }); } });
        parallel(m.faces(), [&](size_t s, size_t e) { for (size_t f = s; f < e; f++) if (!m.dead[f] && !want[f] && m.kind[f] != 255) spots(f, 0, [&](uint32_t c) { return near[c] ? want[f] = 1, true : false; }); });
        for (size_t f = 0; f < m.faces(); f++) if (want[f]) add(f); }

    bool pierce(const Tri& a, const Tri& b) const {
        V3 n = cross(b.p[1] - b.p[0], b.p[2] - b.p[0]); double size = len(n); if (size < 1e-12) return false; n = n * (1 / size); double d[3]; for (int i = 0; i < 3; i++) d[i] = dot(a.p[i] - b.p[0], n);
        for (int i = 0; i < 3; i++) {
            int j = (i + 1) % 3; if (d[i] * d[j] >= 0 || min(std::fabs(d[i]), std::fabs(d[j])) < noise) continue;
            bool share = false; for (int k = 0; k < 3; k++) share |= b.v[k] == a.v[i] || b.v[k] == a.v[j]; if (share) continue;
            V3 q = a.p[i] + (a.p[j] - a.p[i]) * (d[i] / (d[i] - d[j])); bool in = true; for (int k = 0; k < 3 && in; k++) in = dot(cross(b.p[(k + 1) % 3] - b.p[k], q - b.p[k]), n) >= 0; if (in) return true;
        }
        return false;
    }
    bool meet(const Tri& a, const Tri& b) const {
        if (!a.built && !b.built) return false;
        if (max(a.p[0].x, max(a.p[1].x, a.p[2].x)) < min(b.p[0].x, min(b.p[1].x, b.p[2].x)) || max(b.p[0].x, max(b.p[1].x, b.p[2].x)) < min(a.p[0].x, min(a.p[1].x, a.p[2].x)) || max(a.p[0].y, max(a.p[1].y, a.p[2].y)) < min(b.p[0].y, min(b.p[1].y, b.p[2].y)) || max(b.p[0].y, max(b.p[1].y, b.p[2].y)) < min(a.p[0].y, min(a.p[1].y, a.p[2].y)) || max(a.p[0].z, max(a.p[1].z, a.p[2].z)) < min(b.p[0].z, min(b.p[1].z, b.p[2].z)) || max(b.p[0].z, max(b.p[1].z, b.p[2].z)) < min(a.p[0].z, min(a.p[1].z, a.p[2].z))) return false;
        return pierce(a, b) || pierce(b, a);
    }
    size_t count(const vector<Tri>& set, const vector<int>& gone, size_t enough) const {
        static thread_local vector<int> hits; hits.clear(); size_t n = 0;
        for (size_t i = 0; i < set.size(); i++) {
            for (size_t j = i + 1; j < set.size(); j++) n += meet(set[i], set[j]);
            size_t first = hits.size();
            for (int side = set[i].built ? 0 : 1; side < 2; side++) cells(set[i].p, [&](uint32_t c) { for (int k = heads[side][c]; k >= 0; k = next[k]) { int f = item[k]; if (m.dead[f] || std::find(gone.begin(), gone.end(), f) != gone.end() || std::find(hits.begin() + first, hits.end(), f) != hits.end()) continue; if (meet(set[i], tri(f))) { hits.push_back(f); n++; } } });
            if (n > enough) return n;
        }
        return n;
    }
    bool fits(const vector<Tri>& now, const vector<int>& gone) {
        size_t n = count(now, gone, 1u << 30); if (!n) return true;
        vector<Tri> was; for (int f : gone) was.push_back(tri(f)); if (n <= count(was, gone, n)) return true;
        refused++; return false;
    }
    bool flips(int h) {
        int t = m.twin[h], a = m.org[h], b = m.org[t], c = m.org[Mesh::pv(h)], d = m.org[Mesh::pv(t)]; bool f = ours(h / 3), g = ours(t / 3);
        return fits({Tri{{c, d, b}, {m.p[c], m.p[d], m.p[b]}, -1, f}, Tri{{d, c, a}, {m.p[d], m.p[c], m.p[a]}, -1, g}}, {h / 3, t / 3});
    }
    bool melts(int h, V3 q) {
        int a = m.org[h], b = m.dst(h); vector<int> gone; vector<Tri> now;
        for (int v : {a, b}) m.around(v, [&](int e) { int f = e / 3; if (std::find(gone.begin(), gone.end(), f) != gone.end()) return; gone.push_back(f); if (f == h / 3 || f == m.twin[h] / 3 || m.kind[f] == 255) return; Tri t = tri(f); for (int k = 0; k < 3; k++) if (t.v[k] == a || t.v[k] == b) { t.v[k] = b; t.p[k] = q; } now.push_back(t); });
        return fits(now, gone);
    }
    void again(int v) { m.around(v, [&](int e) { add(e / 3); }); }

    static size_t settle(Mesh& m, const vector<V3>& was, int built) {
        vector<uint8_t> back(m.p.size(), 0), hot(m.faces(), 0); size_t all = 0; bool any = false; for (size_t v = 0; v < m.p.size(); v++) if (m.vhe[v] >= 0 && len(m.p[v] - was[v]) > 0) { any = true; m.around(v, [&](int h) { hot[h / 3] = 1; }); } if (!any) return 0;
        for (int turn = 0; turn < 12; turn++) {
            Guard g(m, built); g.fill(); vector<uint8_t> hit(m.p.size(), 0); 
            parallel(m.faces(), [&](size_t s, size_t e) {
                for (size_t f = s; f < e; f++) {
                    if (!hot[f] || m.dead[f] || m.kind[f] == 255) continue; Tri a = g.tri(f); if (!a.built && g.wide(a)) continue;
                    for (int side = a.built ? 0 : 1; side < 2; side++) g.cells(a.p, [&](uint32_t c) { for (int k = g.heads[side][c]; k >= 0; k = g.next[k]) { int o = g.item[k]; if (o == (int)f || (hot[o] && o < (int)f)) continue; Tri b = g.tri(o); if (!g.meet(a, b)) continue; for (int i = 0; i < 3; i++) { __atomic_store_n(&hit[a.v[i]], 1, __ATOMIC_RELAXED); __atomic_store_n(&hit[b.v[i]], 1, __ATOMIC_RELAXED); } } });
                }
            });
            size_t n = 0; std::fill(hot.begin(), hot.end(), 0);
            for (size_t v = 0; v < m.p.size(); v++) {
                if (!hit[v] || back[v] > 2 || m.vhe[v] < 0 || len(m.p[v] - was[v]) == 0) continue;
                m.p[v] = back[v] == 0 ? (m.p[v] + was[v]) * 0.5 : was[v]; back[v] = back[v] == 0 ? 1 : 3; n++; m.around(v, [&](int h) { hot[h / 3] = 1; });
            }
            all += n; if (!n) break;
        }
        return all;
    }
};
