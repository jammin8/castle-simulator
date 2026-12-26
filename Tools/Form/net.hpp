#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <functional>
#include <vector>
#include "clipper2/clipper.h"

namespace stone {
using std::vector;
using Pt = Clipper2Lib::Point64;
using Path = Clipper2Lib::Path64;
using Paths = Clipper2Lib::Paths64;
constexpr double grain = 65536.0;

inline int64_t turn(const Pt& a, const Pt& b, const Pt& c) { return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x); }
inline bool within(const Pt& a, const Pt& b, const Pt& c, const Pt& d) {
    __int128 ax = a.x - d.x, ay = a.y - d.y, bx = b.x - d.x, by = b.y - d.y, cx = c.x - d.x, cy = c.y - d.y;
    __int128 aa = ax * ax + ay * ay, bb = bx * bx + by * by, cc = cx * cx + cy * cy;
    return aa * (bx * cy - by * cx) - bb * (ax * cy - ay * cx) + cc * (ax * by - ay * bx) > 0;
}

struct Net {
    struct Tri { int v[3]; int n[3]; uint8_t mark[3]; };
    vector<Pt> p;
    vector<Tri> t;
    vector<int> home;
    int last = 0; bool sealed = false;
    std::function<void(int, int, int, double)> crossed;

    explicit Net(int64_t reach = int64_t(1) << 25) {
        p = {Pt(-3 * reach, -reach), Pt(3 * reach, -reach), Pt(int64_t(0), 3 * reach)};
        t.push_back({{0, 1, 2}, {-1, -1, -1}, {0, 0, 0}});
        home = {0, 0, 0};
    }
    static int up(int i) { return i == 2 ? 0 : i + 1; }
    static int down(int i) { return i == 0 ? 2 : i - 1; }
    int slot(int f, int v) const { return t[f].v[0] == v ? 0 : t[f].v[1] == v ? 1 : 2; }
    int across(int f, int g) const { return t[f].n[0] == g ? 0 : t[f].n[1] == g ? 1 : 2; }
    void retarget(int f, int from, int to) { if (f >= 0) t[f].n[across(f, from)] = to; }

    int locate(const Pt& q) {
        int f = last, guard = 0;
        while (true) {
            const Tri& a = t[f]; int next = -1, first = guard % 3;
            for (int k = 0; k < 3; k++) { int i = (first + k) % 3; if (turn(p[a.v[up(i)]], p[a.v[down(i)]], q) < 0) { next = a.n[i]; break; } }
            if (next < 0) return last = f;
            f = next;
            if (++guard > 4000000) return last = f;
        }
    }
    void settle(vector<std::pair<int, int>>& work) {
        while (!work.empty()) {
            auto [f, v] = work.back(); work.pop_back();
            int i = slot(f, v); if (t[f].v[i] != v) continue;
            int g = t[f].n[i]; if (g < 0 || t[f].mark[i]) continue;
            int j = across(g, f), w = t[g].v[j];
            if (!within(p[t[f].v[0]], p[t[f].v[1]], p[t[f].v[2]], p[w])) continue;
            flip(f, i); work.push_back({f, v}); work.push_back({g, v});
        }
    }
    void flip(int f, int i) {
        int g = t[f].n[i], j = across(g, f);
        Tri a = t[f], b = t[g];
        int v = a.v[i], l = a.v[up(i)], r = a.v[down(i)], w = b.v[j];
        int fr = a.n[up(i)], fl = a.n[down(i)], gl = b.n[up(j)], gr = b.n[down(j)];
        uint8_t mfr = a.mark[up(i)], mfl = a.mark[down(i)], mgl = b.mark[up(j)], mgr = b.mark[down(j)];
        t[f] = {{v, l, w}, {gl, g, fl}, {mgl, 0, mfl}};
        t[g] = {{v, w, r}, {gr, fr, f}, {mgr, mfr, 0}};
        retarget(gl, g, f); retarget(fr, f, g);
        home[v] = f; home[l] = f; home[w] = f; home[r] = g;
    }
    int add(const Pt& q) {
        int f = locate(q);
        int zero = -1, zeros = 0;
        for (int i = 0; i < 3; i++) { if (p[t[f].v[i]] == q) return t[f].v[i]; if (turn(p[t[f].v[up(i)]], p[t[f].v[down(i)]], q) == 0) { zero = i; zeros++; } }
        if (sealed && zeros) for (int i = 0; i < 3; i++) if ((t[f].mark[i] & 1) && turn(p[t[f].v[up(i)]], p[t[f].v[down(i)]], q) == 0) { int l = t[f].v[up(i)], r = t[f].v[down(i)]; auto far = [&](int v) { double x = p[v].x - q.x, y = p[v].y - q.y; return x * x + y * y; }; return far(l) < far(r) ? l : r; }
        int v = p.size(); p.push_back(q); home.push_back(f);
        vector<std::pair<int, int>> work;
        if (zeros == 0) {
            Tri a = t[f]; int g = t.size(), h = g + 1;
            t.push_back({{a.v[1], a.v[2], v}, {h, f, a.n[0]}, {0, 0, a.mark[0]}});
            t.push_back({{a.v[2], a.v[0], v}, {f, g, a.n[1]}, {0, 0, a.mark[1]}});
            t[f] = {{a.v[0], a.v[1], v}, {g, h, a.n[2]}, {0, 0, a.mark[2]}};
            retarget(a.n[0], f, g); retarget(a.n[1], f, h);
            home[a.v[0]] = f; home[a.v[1]] = f; home[a.v[2]] = g; home[v] = f;
            work = {{f, v}, {g, v}, {h, v}};
        } else {
            int i = zero, g = t[f].n[i];
            Tri a = t[f]; int x = a.v[i], l = a.v[up(i)], r = a.v[down(i)]; uint8_t m = a.mark[i];
            int f2 = t.size(); t.push_back({});
            int g2 = -1, w = -1, j = -1; Tri b{};
            if (g >= 0) { j = across(g, f); b = t[g]; w = b.v[j]; g2 = t.size(); t.push_back({}); }
            t[f] = {{x, l, v}, {g, f2, a.n[down(i)]}, {m, 0, a.mark[down(i)]}};
            t[f2] = {{x, v, r}, {g2, a.n[up(i)], f}, {m, a.mark[up(i)], 0}};
            retarget(a.n[up(i)], f, f2);
            home[x] = f; home[l] = f; home[v] = f; home[r] = f2;
            work = {{f, v}, {f2, v}};
            if (g >= 0) {
                t[g] = {{w, v, l}, {f, b.n[up(j)], g2}, {m, b.mark[up(j)], 0}};
                t[g2] = {{w, r, v}, {f2, g, b.n[down(j)]}, {m, 0, b.mark[down(j)]}};
                retarget(b.n[down(j)], g, g2);
                home[w] = g;
                work.push_back({g, v}); work.push_back({g2, v});
            }
        }
        settle(work); last = home[v];
        return v;
    }
    bool edge(int a, int b, int& f, int& i) const {
        int s = home[a], g = s, guard = 0;
        do { int k = slot(g, a); if (t[g].v[up(k)] == b) { f = g; i = down(k); return true; } if (t[g].v[down(k)] == b) { f = g; i = up(k); return true; } g = t[g].n[up(k)]; } while (g >= 0 && g != s && ++guard < 100000);
        if (g < 0) { g = s; guard = 0; do { int k = slot(g, a); if (t[g].v[up(k)] == b) { f = g; i = down(k); return true; } if (t[g].v[down(k)] == b) { f = g; i = up(k); return true; } g = t[g].n[down(k)]; } while (g >= 0 && ++guard < 100000); }
        return false;
    }
    void brand(int f, int i, uint8_t m) { t[f].mark[i] |= m; int g = t[f].n[i]; if (g >= 0) t[g].mark[across(g, f)] |= m; }
    void wipe(int f, int i) { t[f].mark[i] = 0; int g = t[f].n[i]; if (g >= 0) t[g].mark[across(g, f)] = 0; }
    int spent = 0, dropped = 0;
    void constrain(int a, int b, uint8_t m, int depth = 0) {
        if (depth == 0) spent = 0;
        if (a == b || depth > 60) return;
        if (++spent > 4000) { if (spent == 4001) dropped++; return; }
        int f, i;
        if (edge(a, b, f, i)) { brand(f, i, m); return; }
        int s = home[a], g = s, start = -1, k0 = 0, guard = 0;
        do {
            int k = slot(g, a), v1 = t[g].v[up(k)], v2 = t[g].v[down(k)];
            int64_t o1 = turn(p[a], p[b], p[v1]), o2 = turn(p[a], p[b], p[v2]);
            auto ahead = [&](int v) { return (p[v].x - p[a].x) * (p[b].x - p[a].x) + (p[v].y - p[a].y) * (p[b].y - p[a].y) > 0; };
            if (o1 == 0 && ahead(v1)) { constrain(a, v1, m, depth + 1); constrain(v1, b, m, depth + 1); return; }
            if (o2 == 0 && ahead(v2)) { constrain(a, v2, m, depth + 1); constrain(v2, b, m, depth + 1); return; }
            if (o1 < 0 && o2 > 0) { start = g; k0 = k; break; }
            g = t[g].n[up(k)];
        } while (g >= 0 && g != s && ++guard < 100000);
        if (start < 0) return;
        vector<std::pair<int, int>> cross;
        g = start; int e = k0;
        while (true) {
            int l = t[g].v[up(e)], r = t[g].v[down(e)];
            if (t[g].mark[e] & 1) return;
            if (t[g].mark[e]) {
                uint8_t old = t[g].mark[e];
                double x1 = p[a].x, y1 = p[a].y, dx = p[b].x - x1, dy = p[b].y - y1, ux = p[r].x - p[l].x, uy = p[r].y - p[l].y, den = dx * uy - dy * ux;
                double q = den == 0 ? 0.5 : ((p[l].x - x1) * uy - (p[l].y - y1) * ux) / den, along = den == 0 ? 0.5 : ((p[l].x - x1) * dy - (p[l].y - y1) * dx) / den;
                Pt x((int64_t)std::llround(x1 + dx * q), (int64_t)std::llround(y1 + dy * q));
                if (x == p[l] || x == p[r] || x == p[a] || x == p[b]) {
                    int c = x == p[l] ? l : x == p[r] ? r : -1;
                    if (c < 0) { c = x == p[a] ? a : b; wipe(g, e); constrain(l, c, old, depth + 1); constrain(c, r, old, depth + 1); if (c == a || c == b) { constrain(a, b, m, depth + 1); } return; }
                    constrain(a, c, m, depth + 1); constrain(c, b, m, depth + 1); return;
                }
                wipe(g, e); size_t before = p.size(); int v = add(x);
                if (p.size() > before && crossed) crossed(v, l, r, along);
                constrain(l, v, old, depth + 1); constrain(v, r, old, depth + 1);
                constrain(a, v, m, depth + 1); constrain(v, b, m, depth + 1); return;
            }
            cross.push_back({l, r});
            int h = t[g].n[e]; if (h < 0) return;
            int j = across(h, g), w = t[h].v[j];
            if (w == b) break;
            int64_t o = turn(p[a], p[b], p[w]);
            if (o == 0) { constrain(a, w, m, depth + 1); constrain(w, b, m, depth + 1); return; }
            if (cross.size() > t.size()) { dropped++; return; }
            g = h; e = slot(h, o > 0 ? r : l);
        }
        vector<std::pair<int, int>> fresh; size_t rounds = 0, limit = 200 + cross.size() * cross.size() * 4;
        for (size_t q = 0; q < cross.size() && rounds < limit; q++, rounds++) {
            auto [l, r] = cross[q]; if (!edge(l, r, f, i)) continue;
            int h = t[f].n[i], j = across(h, f), v = t[f].v[i], w = t[h].v[j], x = t[f].v[up(i)], y = t[f].v[down(i)];
            if (turn(p[v], p[w], p[x]) < 0 && turn(p[v], p[w], p[y]) > 0) {
                flip(f, i);
                if (v == a || v == b || w == a || w == b) { fresh.push_back({v, w}); continue; }
                int64_t o1 = turn(p[a], p[b], p[v]), o2 = turn(p[a], p[b], p[w]);
                if ((o1 > 0) != (o2 > 0)) cross.push_back({v, w}); else fresh.push_back({v, w});
            } else cross.push_back({l, r});
        }
        if (edge(a, b, f, i)) brand(f, i, m);
        for (int pass = 0; pass < 6; pass++) {
            bool any = false;
            for (auto& q : fresh) {
                if (!edge(q.first, q.second, f, i) || t[f].mark[i]) continue;
                int h = t[f].n[i]; if (h < 0) continue; int j = across(h, f), w = t[h].v[j], v = t[f].v[i], x = t[f].v[up(i)], y = t[f].v[down(i)];
                if (within(p[t[f].v[0]], p[t[f].v[1]], p[t[f].v[2]], p[w]) && turn(p[v], p[w], p[x]) < 0 && turn(p[v], p[w], p[y]) > 0) { flip(f, i); q = {v, w}; any = true; }
            }
            if (!any) break;
        }
    }
};
}
