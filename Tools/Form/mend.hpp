#pragma once
#include "guard.hpp"

struct Mender {
    Mesh& m;
    double shortest = 0.004, thin = 0.0025; std::function<bool(int)> only; int slim = 0; Guard* guard = nullptr;
    bool left(int h) const { return only && (!only(h / 3) || !only(m.twin[h] / 3) || (m.pin[m.org[h]] == 3 && m.pin[m.dst(h)] == 3)); }
    static double altitude(V3 a, V3 b, V3 c) { double big = max(len(b - a), max(len(c - b), len(a - c))); return big > 0 ? len(cross(b - a, c - a)) / big : 0; }

    void orbits() {
        vector<int> seen(m.org.size(), -1); vector<V3> p; vector<uint8_t> pin;
        for (size_t s = 0; s < m.org.size(); s++) {
            if (m.dead[s / 3] || seen[s] >= 0) continue;
            int v = p.size(), h = s; p.push_back(m.p[m.org[s]]); pin.push_back(m.pin[m.org[s]]);
            do { seen[h] = v; h = m.twin[Mesh::pv(h)]; } while (h != (int)s && h >= 0 && seen[h] < 0);
        }
        m.vhe.assign(p.size(), -1);
        for (size_t h = 0; h < m.org.size(); h++) if (!m.dead[h / 3]) { m.org[h] = seen[h]; m.vhe[seen[h]] = h; }
        m.p.swap(p); m.pin.swap(pin); m.compact();
    }

    void join(int x, int y) { m.twin[x] = y; m.twin[y] = x; uint8_t f = m.feat[x] | m.feat[y]; m.feat[x] = m.feat[y] = f; }
    size_t clean() {
        size_t all = 0;
        for (int turn = 0; turn < 12; turn++) {
            size_t n = 0;
            for (size_t f = 0; f < m.faces(); f++) {
                if (m.dead[f]) continue;
                for (int k = 0; k < 3; k++) {
                    int h = 3 * f + k, t = m.twin[h], g = t / 3; if (g == (int)f) continue;
                    if (m.org[h] == m.dst(h)) {
                        for (int e : {h, t}) { int x = m.twin[Mesh::nx(e)], y = m.twin[Mesh::pv(e)]; if (x != Mesh::pv(e)) join(x, y); m.dead[e / 3] = 1; }
                        n++; break;
                    }
                    int h2 = Mesh::nx(h); if (m.twin[h2] / 3 != g) continue;
                    int r = Mesh::pv(h), q = -1; for (int i = 0; i < 3; i++) if (3 * g + i != t && 3 * g + i != m.twin[h2]) q = 3 * g + i;
                    if (q < 0) continue; int x = m.twin[r], y = m.twin[q]; if (x != q && x / 3 != (int)f && y / 3 != g) join(x, y);
                    m.dead[f] = m.dead[g] = 1; n++; break;
                }
            }
            if (n) orbits();
            size_t d = 0; vector<uint8_t> used(m.p.size(), 0); vector<std::pair<int, int>> ring;
            for (size_t v = 0; v < m.p.size(); v++) {
                if (m.vhe[v] < 0 || used[v]) continue; ring.clear(); m.around(v, [&](int h) { ring.push_back({m.dst(h), h}); }); std::sort(ring.begin(), ring.end());
                for (size_t i = 0; i + 1 < ring.size();) {
                    size_t j = i; while (j < ring.size() && ring[j].first == ring[i].first) j++;
                    if (j - i > 1 && !used[ring[i].first] && ring[i].first != (int)v) { int t0 = m.twin[ring[i].second]; for (size_t k = i; k + 1 < j; k++) join(ring[k].second, m.twin[ring[k + 1].second]); join(ring[j - 1].second, t0); used[v] = used[ring[i].first] = 1; d++; break; }
                    i = j;
                }
            }
            if (d) orbits();
            all += n + d; if (n + d == 0) break;
        }
        return all;
    }

    size_t zip(double grain = 2e-5) {
        std::unordered_map<uint64_t, vector<int>> near; near.reserve(m.faces()); size_t n = 0;
        auto cell = [&](V3 q) { return std::array<int64_t, 3>{std::llround(q.x / grain), std::llround(q.y / grain), std::llround(q.z / grain)}; };
        auto same = [&](int a, int b) { return len(m.p[a] - m.p[b]) < 2 * grain; };
        for (size_t f = 0; f < m.faces(); f++) {
            if (m.dead[f] || m.kind[f] == 255) continue;
            std::array<std::array<int64_t, 3>, 3> c{cell(m.p[m.org[3 * f]]), cell(m.p[m.org[3 * f + 1]]), cell(m.p[m.org[3 * f + 2]])}; std::sort(c.begin(), c.end());
            uint64_t k = 1469598103934665603ull; for (auto& q : c) for (int64_t v : q) k = (k ^ uint64_t(v)) * 1099511628211ull;
            auto& l = near[k]; bool done = false;
            for (int g : l) {
                if (m.dead[g]) continue;
                int with[3]; bool fits = false;
                for (int s = 0; s < 3 && !fits; s++) { fits = true; for (int i = 0; i < 3; i++) { with[i] = 3 * g + (s + 3 - i) % 3; int a = 3 * f + i; fits &= same(m.org[a], m.dst(with[i])) && same(m.dst(a), m.org[with[i]]); } }
                if (!fits) continue;
                bool ok = true; for (int i = 0; i < 3; i++) { int a = 3 * f + i, b = with[i], x = m.twin[a], y = m.twin[b]; if (x == b) continue; if (x / 3 == y / 3 || x / 3 == (int)f || y / 3 == (int)f || x / 3 == g || y / 3 == g) ok = false; }
                if (!ok) continue;
                for (int i = 0; i < 3; i++) { int a = 3 * f + i, b = with[i], x = m.twin[a], y = m.twin[b]; if (x == b) continue; m.twin[x] = y; m.twin[y] = x; }
                m.dead[f] = m.dead[g] = 1; n++; done = true; break;
            }
            if (!done) l.push_back(f);
        }
        if (n) orbits();
        return n;
    }

    bool calm(int v, int skip, V3 q, double turn) const {
        bool ok = true;
        m.around(v, [&](int e) {
            if (!ok) return;
            int x = m.dst(e), y = m.org[Mesh::pv(e)]; if (x == skip || y == skip) return;
            V3 was = cross(m.p[x] - m.p[v], m.p[y] - m.p[v]), now = cross(m.p[x] - q, m.p[y] - q);
            double before = altitude(m.p[v], m.p[x], m.p[y]), after = altitude(q, m.p[x], m.p[y]);
            if (after < 1e-5 && before > after) { ok = false; return; }
            if (before < 2 * thin) return;
            if (dot(was, now) < turn * len(was) * len(now)) ok = false;
        });
        return ok;
    }
    int valence(int v) const { int n = 0; m.around(v, [&](int) { n++; }); return n; }
    int across(int h, vector<int>& extra) const {
        int a = m.org[h], b = m.dst(h), c = m.org[Mesh::pv(h)], d = m.org[Mesh::pv(m.twin[h])], n = 0; static thread_local vector<int> ring; ring.clear(); extra.clear();
        m.around(a, [&](int e) { ring.push_back(m.dst(e)); }); m.around(b, [&](int e) { int w = m.dst(e); if (std::find(ring.begin(), ring.end(), w) != ring.end()) { n++; if (w != c && w != d) extra.push_back(w); } });
        return n;
    }
    bool open(int h) const {
        int a = m.org[h], b = m.dst(h), c = m.org[Mesh::pv(h)], d = m.org[Mesh::pv(m.twin[h])]; if (c == d || a == b) return false; vector<int> extra;
        if (across(h, extra) != 2 || !extra.empty()) return false; return valence(c) > 3 && valence(d) > 3 && valence(a) + valence(b) > 6;
    }
    bool melt(int h, double turn) {
        int a = m.org[h], b = m.dst(h); if (!open(h)) return false;
        V3 pa = m.p[a], pb = m.p[b]; int na = m.pin[a], nb = m.pin[b];
        vector<V3> to; if (na > nb) to = {pa, pb}; else if (nb > na) to = {pb, pa}; else to = {(pa + pb) * 0.5, pb, pa};
        bool same = len(pa - pb) < 2e-5;
        for (V3 q : to) if (same || (calm(a, b, q, turn) && calm(b, a, q, turn) && (!guard || guard->melts(h, q)))) { m.collapse(h, q); if (guard) guard->again(b); return true; }
        return false;
    }
    size_t necks(double limit) {
        size_t n = 0, end = m.org.size(); vector<uint8_t> used(m.p.size(), 0); vector<int> extra;
        for (size_t h = 0; h < end; h++) {
            if (m.dead[h / 3] || m.twin[h] < (int)h || m.kind[h / 3] == 255 || m.kind[m.twin[h] / 3] == 255) continue;
            int a = m.org[h], b = m.dst(h); if (a == b || used[a] || used[b] || len(m.p[a] - m.p[b]) >= limit) continue;
            across(h, extra); if (extra.empty()) continue;
            int w = extra[0]; if (used[w]) continue; int e1 = -1, e2 = -1; m.around(b, [&](int e) { if (m.dst(e) == w) e1 = e; }); m.around(w, [&](int e) { if (m.dst(e) == a) e2 = e; }); if (e1 < 0 || e2 < 0) continue;
            int x[3] = {m.twin[h], m.twin[e1], m.twin[e2]}, y[3] = {(int)h, e2, e1}, f = m.faces(); if (x[0] == e1 || x[0] == e2 || x[1] == e2) continue;
            for (int v : {a, b, w, b, a, w}) m.org.push_back(v);
            m.twin.resize(m.org.size()); m.feat.resize(m.org.size(), 0); m.dead.resize(f + 2, 0); m.kind.push_back(m.kind[h / 3]); m.kind.push_back(m.kind[h / 3]); m.tag.push_back(m.tag[h / 3]); m.tag.push_back(m.tag[h / 3]);
            for (int k = 0; k < 3; k++) { int g = 3 * f + k, q = 3 * f + 3 + k; m.twin[g] = x[k]; m.twin[x[k]] = g; m.twin[q] = y[k]; m.twin[y[k]] = q; }
            used[a] = used[b] = used[w] = 1; n++;
        }
        if (n) orbits(); return n;
    }
    size_t shorts(double limit, double turn) {
        size_t n = 0; if (guard) guard->fill();
        for (size_t h = 0; h < m.org.size(); h++) { if (m.dead[h / 3] || m.twin[h] < 0 || m.kind[h / 3] == 255 || left(h)) continue; if (len(m.p[m.org[h]] - m.p[m.dst(h)]) < limit && melt(h, turn)) n++; }
        return n;
    }
    size_t caps(double limit, double turn) {
        size_t n = 0, end = m.faces(); if (guard) guard->fill();
        for (size_t f = 0; f < end; f++) {
            if (m.dead[f] || m.kind[f] == 255) continue;
            int h = 3 * f; double big = 0; for (int k = 0; k < 3; k++) { double l = len(m.p[m.dst(3 * f + k)] - m.p[m.org[3 * f + k]]); if (l > big) { big = l; h = 3 * f + k; } }
            V3 a = m.p[m.org[h]], b = m.p[m.dst(h)], c = m.p[m.org[Mesh::pv(h)]]; if (altitude(a, b, c) >= limit) continue;
            if (left(h) || (only && m.pin[m.org[Mesh::pv(h)]] == 3)) continue; double t = dot(c - a, b - a) / max(1e-30, dot(b - a, b - a)); if (t * big < limit || (1 - t) * big < limit) continue;
            int d = m.org[Mesh::pv(m.twin[h])], apex = m.org[Mesh::pv(h)]; if (d == apex || m.kind[m.twin[h] / 3] == 255 || (guard && !guard->flips(h))) continue;
            int v = m.split(h, a + (b - a) * t), go = -1; m.around(v, [&](int e) { if (m.dst(e) == apex) go = e; });
            if (go >= 0) { uint8_t was = m.pin[apex]; V3 q = c; if (open(go) && calm(v, apex, q, turn)) { m.collapse(go, q); m.pin[apex] = max(was, m.pin[apex]); n++; } }
            if (guard) { guard->again(m.vhe[v] >= 0 ? v : apex); }
        }
        return n;
    }
    static double least(V3 a, V3 b, V3 c) { double x = len(b - a), y = len(c - b), z = len(a - c), area = len(cross(b - a, c - a)), small = min(x, min(y, z)); return area * small / max(1e-30, x * y * z); }
    size_t swap(double bend, double off) {
        size_t n = 0; if (guard) guard->fill();
        for (size_t h = 0; h < m.org.size(); h++) {
            int t = m.twin[h]; if (m.dead[h / 3] || t < (int)h || left(h) || m.kind[h / 3] != m.kind[t / 3] || m.tag[h / 3] != m.tag[t / 3]) continue;
            V3 a = m.p[m.org[h]], b = m.p[m.dst(h)], c = m.p[m.org[Mesh::pv(h)]], d = m.p[m.org[Mesh::pv(t)]]; double was = min(least(a, b, c), least(b, a, d)), now = min(least(d, c, a), least(c, d, b)); if (now < was * 1.15) continue;
            V3 n0 = cross(b - a, c - a), n1 = cross(a - b, d - b), m0 = cross(d - c, b - c), m1 = cross(c - d, a - d), avg = unit(n0 + n1); double deep = std::fabs(dot(d - a, unit(n0)));
            if (deep > off && dot(n0, n1) < bend * len(n0) * len(n1)) continue; if (deep > 3 * off || dot(m0, avg) < 0.9 * len(m0) || dot(m1, avg) < 0.9 * len(m1) || !m.canFlip(h) || (guard && !guard->flips(h))) continue;
            m.flip(h); n++; if (guard) guard->add(h / 3), guard->add(t / 3);
        }
        return n;
    }
    size_t crumbs(double least = 1e-5) {
        vector<int> of(m.faces(), -1), stack; size_t n = 0;
        for (size_t s = 0; s < m.faces(); s++) {
            if (m.dead[s] || of[s] >= 0) continue; stack = {(int)s}; vector<int> all; of[s] = s; double v = 0;
            while (!stack.empty()) { int f = stack.back(); stack.pop_back(); all.push_back(f); v += dot(m.p[m.org[3 * f]] - m.p[m.org[3 * s]], m.faceArea(f)) / 6; for (int k = 0; k < 3; k++) { int g = m.twin[3 * f + k] / 3; if (of[g] < 0 && !m.dead[g]) { of[g] = s; stack.push_back(g); } } }
            if (std::fabs(v) < least) { for (int f : all) m.dead[f] = 1; n++; }
        }
        if (n) orbits(); return n;
    }
    size_t weak(double limit) const { size_t n = 0; for (size_t f = 0; f < m.faces(); f++) if (!m.dead[f] && m.kind[f] != 255 && altitude(m.p[m.org[3 * f]], m.p[m.org[3 * f + 1]], m.p[m.org[3 * f + 2]]) < limit) n++; return n; }
    size_t lost() const { size_t n = 0; for (size_t f = 0; f < m.faces(); f++) if (!m.dead[f]) { float q[3][3]; for (int k = 0; k < 3; k++) { V3 v = m.p[m.org[3 * f + k]]; q[k][0] = v.x; q[k][1] = v.y; q[k][2] = v.z; } auto e = [&](int a, int b) { return q[a][0] == q[b][0] && q[a][1] == q[b][1] && q[a][2] == q[b][2]; }; n += e(0, 1) || e(1, 2) || e(0, 2); } return n; }
    void why() const {
        std::map<string, int> n; vector<int> extra; int shown = 0;
        for (size_t h = 0; h < m.org.size(); h++) {
            if (m.dead[h / 3] || m.twin[h] < (int)h || m.kind[h / 3] == 255) continue; int a = m.org[h], b = m.dst(h); double l = len(m.p[a] - m.p[b]); if (l > 1e-5) continue;
            int c = m.org[Mesh::pv(h)], d = m.org[Mesh::pv(m.twin[h])], k = a == b ? -1 : across(h, extra); string s = a == b ? "loop" : c == d ? "same apex" : !extra.empty() ? "neck" : k != 2 ? "odd ring" : valence(c) <= 3 ? "apex three" : valence(d) <= 3 ? "apex three" : valence(a) + valence(b) <= 6 ? "tetra" : "free";
            n[s]++; if (shown++ < 12) printf("%s (%.3f %.3f %.3f) length %.2e valences %d %d %d %d tags %d %d\n", s.c_str(), m.p[a].x, m.p[a].y, m.p[a].z, l, valence(a), valence(b), valence(c), valence(d), m.tag[h / 3], m.tag[m.twin[h] / 3]);
        }
        for (auto& [k, v] : n) printf("%s %d\n", k.c_str(), v);
    }
    void run(const char* when, int turns = 6) {
        size_t w = clean(), before = m.faces(), w0 = weak(thin), l0 = lost(), z = 0, s = 0, c = 0, k = 0;
        for (int i = 0; i < turns; i++) {
            double turn = i < 3 ? 0.8 : i < 4 ? 0.5 : 0.1; bool last = i == turns - 1; z += zip(); w += clean();
            size_t a = shorts(shortest, turn), b = last ? 0 : caps(thin, turn); m.compact(); size_t d = last ? 0 : necks(shortest); w += clean(); s += a; c += b; k += d;
            if (getenv("FORM_TALK")) fprintf(stderr, "turn %d: short %zu caps %zu necks %zu cleaned %zu faces %zu\n", i, a, b, d, w, m.faces()); if (a + b + d == 0) break;
        }
        for (int i = 0; i < 6; i++) { size_t d = necks(shortest); w += clean(); size_t a = shorts(shortest, 0.1); s += a; k += d; if (a + d == 0) break; }
        z += zip(); w += clean() + crumbs();
        printf("%s: %zu faces, thinner than %.1f mm %zu, lost in single precision %zu -> %zu faces, thin %zu, lost %zu (zipped %zu, short edges %zu, caps %zu, necks %zu, cleaned %zu)\n", when, before, thin * 1000, w0, l0, m.faces(), weak(thin), lost(), z, s, c, k, w); fflush(stdout);
    }
};
