#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <map>
#include <string>
#include <thread>
#include <unordered_map>
#include <unordered_set>
#include <vector>
using namespace std;
struct V { float x, y, z; };
static V operator-(V a, V b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
static V operator+(V a, V b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
static V operator*(V a, float s) { return {a.x * s, a.y * s, a.z * s}; }
static float dot(V a, V b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static V cross(V a, V b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
static float nearest(V p, V a, V b, V c) {
    V ab = b - a, ac = c - a, ap = p - a; float d1 = dot(ab, ap), d2 = dot(ac, ap);
    auto far = [&](V q) { V d = p - q; return sqrtf(dot(d, d)); };
    if (d1 <= 0 && d2 <= 0) return far(a);
    V bp = p - b; float d3 = dot(ab, bp), d4 = dot(ac, bp); if (d3 >= 0 && d4 <= d3) return far(b);
    float vc = d1 * d4 - d3 * d2; if (vc <= 0 && d1 >= 0 && d3 <= 0) return far(a + ab * (d1 / (d1 - d3)));
    V cp = p - c; float d5 = dot(ab, cp), d6 = dot(ac, cp); if (d6 >= 0 && d5 <= d6) return far(c);
    float vb = d5 * d2 - d1 * d6; if (vb <= 0 && d2 >= 0 && d6 <= 0) return far(a + ac * (d2 / (d2 - d6)));
    float va = d3 * d6 - d5 * d4; if (va <= 0 && d4 - d3 >= 0 && d5 - d6 >= 0) return far(b + (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6))));
    float s = va + vb + vc; if (s == 0) return far(a);
    return far(a + ab * (vb / s) + ac * (vc / s));
}
static float hit(V o, V d, V a, V b, V c) {
    V e1 = b - a, e2 = c - a, h = cross(d, e2); float det = dot(e1, h); if (fabsf(det) < 1e-12f) return -1;
    V k = o - a; float u = dot(k, h) / det; if (u < 0 || u > 1) return -1;
    V l = cross(k, e1); float v = dot(d, l) / det; if (v < 0 || u + v > 1) return -1;
    return dot(e2, l) / det;
}
struct T { V p[3]; int who; };
static vector<int> up;
static int root(int i) { while (up[i] != i) i = up[i] = up[up[i]]; return i; }
int main(int n, char **v) {
    if (n < 3) return 64;
    float slack = n > 3 ? atof(v[3]) : 0.03f;
    vector<T> all; vector<string> names; struct Part { int name; V lo, hi; int from, count; }; vector<Part> parts;
    FILE *f = fopen(v[2], "rb"); char m[4]; if (!f || fread(m, 1, 4, f) != 4 || memcmp(m, "THNG", 4)) return 1;
    uint32_t len;
    while (fread(&len, 4, 1, f) == 1) {
        string s(len, ' '); uint32_t c; if (fread(s.data(), 1, len, f) != len || fread(&c, 4, 1, f) != 1) return 1;
        vector<array<V, 3>> t(c); if (fread(t.data(), 36, c, f) != c) return 1;
        map<array<int, 3>, int> weld; vector<int> tie; vector<array<int, 3>> ids(c);
        auto find = [&](int i) { while (tie[i] != i) i = tie[i] = tie[tie[i]]; return i; };
        for (uint32_t i = 0; i < c; i++) for (int k = 0; k < 3; k++) {
            array<int, 3> q{(int)lroundf(t[i][k].x * 500), (int)lroundf(t[i][k].y * 500), (int)lroundf(t[i][k].z * 500)};
            auto [at, fresh] = weld.try_emplace(q, (int)tie.size()); if (fresh) tie.push_back(at->second); ids[i][k] = at->second;
        }
        for (auto &q : ids) { tie[find(q[0])] = find(q[1]); tie[find(q[1])] = find(q[2]); }
        map<int, vector<uint32_t>> groups; for (uint32_t i = 0; i < c; i++) groups[find(ids[i][0])].push_back(i);
        names.push_back(s);
        for (auto &[_, g] : groups) {
            Part p{(int)names.size() - 1, {1e9, 1e9, 1e9}, {-1e9, -1e9, -1e9}, (int)all.size(), (int)g.size()};
            for (auto i : g) { all.push_back({{t[i][0], t[i][1], t[i][2]}, (int)parts.size()}); for (auto q : t[i]) { p.lo = {min(p.lo.x, q.x), min(p.lo.y, q.y), min(p.lo.z, q.z)}; p.hi = {max(p.hi.x, q.x), max(p.hi.y, q.y), max(p.hi.z, q.z)}; } }
            parts.push_back(p);
        }
    }
    fclose(f);
    int world = parts.size(); size_t own = all.size();
    const float cell = 0.5f; auto key = [&](int x, int y, int z) { return (int64_t(x + 100000) << 40) ^ (int64_t(y + 100000) << 20) ^ int64_t(z + 100000); };
    unordered_map<int64_t, vector<int>> grid; grid.reserve(own * 2);
    auto each = [&](V lo, V hi, float e, auto body) { for (int x = floorf((lo.x - e) / cell); x <= floorf((hi.x + e) / cell); x++) for (int y = floorf((lo.y - e) / cell); y <= floorf((hi.y + e) / cell); y++) for (int z = floorf((lo.z - e) / cell); z <= floorf((hi.z + e) / cell); z++) body(key(x, y, z)); };
    auto box = [](const T &t, V &lo, V &hi) { lo = hi = t.p[0]; for (int k = 1; k < 3; k++) { lo = {min(lo.x, t.p[k].x), min(lo.y, t.p[k].y), min(lo.z, t.p[k].z)}; hi = {max(hi.x, t.p[k].x), max(hi.y, t.p[k].y), max(hi.z, t.p[k].z)}; } };
    unordered_set<int64_t> close, done;
    for (size_t i = 0; i < own; i++) { V lo, hi; box(all[i], lo, hi); V c = (lo + hi) * 0.5f; int64_t at = key(floorf(c.x), floorf(c.y), floorf(c.z));
        if (done.insert(at).second || hi.x - lo.x > 1 || hi.y - lo.y > 1 || hi.z - lo.z > 1) for (int x = floorf((lo.x - 2.4f) / 2); x <= floorf((hi.x + 2.4f) / 2); x++) for (int y = floorf((lo.y - 2.4f) / 2); y <= floorf((hi.y + 2.4f) / 2); y++) for (int z = floorf((lo.z - 2.4f) / 2); z <= floorf((hi.z + 2.4f) / 2); z++) close.insert(key(x, y, z));
        each(lo, hi, 0, [&](int64_t k) { grid[k].push_back(i); }); }
    f = fopen(v[1], "rb"); uint32_t c[2]; if (!f || fread(m, 1, 4, f) != 4 || fread(c, 4, 2, f) != 2) return 1;
    vector<array<double, 3>> wp(c[0]); vector<int32_t> wt(3 * size_t(c[1])); if (fread(wp.data(), 24, c[0], f) != c[0] || fread(wt.data(), 12, c[1], f) != c[1]) return 1; fclose(f);
    for (uint32_t i = 0; i < c[1]; i++) {
        T t; t.who = world; for (int k = 0; k < 3; k++) { auto &q = wp[wt[3 * i + k]]; t.p[k] = {(float)q[0], (float)q[1], (float)q[2]}; }
        V lo, hi; box(t, lo, hi); bool any = false; int at = all.size();
        if (hi.x - lo.x > 60 || hi.z - lo.z > 60) continue;
        for (int x = floorf(lo.x / 2); x <= floorf(hi.x / 2) && !any; x++) for (int y = floorf(lo.y / 2); y <= floorf(hi.y / 2) && !any; y++) for (int z = floorf(lo.z / 2); z <= floorf(hi.z / 2); z++) if (close.count(key(x, y, z))) { any = true; break; }
        if (any) each(lo, hi, 0, [&](int64_t k) { grid[k].push_back(at); });
        if (any) all.push_back(t);
    }
    const int crewSize = 4;
    vector<vector<pair<int, int>>> links(crewSize); vector<float> sunk(world, 0), under(world, 0);
    auto look = [&](V lo, V hi, float e, auto body) { each(lo, hi, e, [&](int64_t q) { auto g = grid.find(q); if (g != grid.end()) for (int t : g->second) body(t); }); };
    auto sample = [&](Part &p, int most, auto body) { int step = max(1, p.count / most); for (int j = p.from; j < p.from + p.count; j += step) for (int k = 0; k < 3; k++) body(all[j].p[k], all[j].p[(k + 1) % 3]); };
    const V five[5] = {{0, 1, 0}, {1, 0.02f, 0}, {-1, 0.02f, 0}, {0, 0.02f, 1}, {0, 0.02f, -1}};
    auto work = [&](int me) {
        vector<int> mark(world + 1, -1);
        for (int i = me; i < world; i += crewSize) {
            Part &p = parts[i]; auto meet = [&](int w) { if (mark[w] != i) { mark[w] = i; links[me].push_back({i, w}); } };
            mark[i] = i;
            sample(p, 700, [&](V a, V b) {
                look(a, a, slack, [&](int t) { if (mark[all[t].who] != i && nearest(a, all[t].p[0], all[t].p[1], all[t].p[2]) <= slack) meet(all[t].who); });
                V d = b - a, lo{min(a.x, b.x), min(a.y, b.y), min(a.z, b.z)}, hi{max(a.x, b.x), max(a.y, b.y), max(a.z, b.z)};
                look(lo, hi, 0, [&](int t) { if (mark[all[t].who] == i) return; float r = hit(a, d, all[t].p[0], all[t].p[1], all[t].p[2]); if (r >= 0 && r <= 1) meet(all[t].who); });
            });
            int looks = 0, wet = 0;
            sample(p, 8, [&](V a, V) {
                looks++; int in = 0; float least = 9;
                for (V d : five) {
                    float best = 9; bool out = false; V e = a + d * 1.4f, lo{min(a.x, e.x), min(a.y, e.y), min(a.z, e.z)}, hi{max(a.x, e.x), max(a.y, e.y), max(a.z, e.z)};
                    look(lo, hi, 0, [&](int t) { if (all[t].who != world) return; float r = hit(a, d, all[t].p[0], all[t].p[1], all[t].p[2]); if (r > 0 && r < best && r < 1.4f) { best = r; out = dot(cross(all[t].p[1] - all[t].p[0], all[t].p[2] - all[t].p[0]), d) > 0; } });
                    if (best < 9 && out) { in++; least = min(least, best); }
                }
                if (in >= 4) { wet++; sunk[i] = max(sunk[i], least); }
            });
            under[i] = looks ? float(wet) / looks : 0;
        }
    };
    vector<thread> crew; for (int k = 0; k < crewSize; k++) crew.emplace_back(work, k); for (auto &t : crew) t.join();
    up.resize(world + 1); for (int i = 0; i <= world; i++) up[i] = i;
    for (auto &l : links) for (auto [a, b] : l) up[root(a)] = root(b);
    vector<int> home(world + 1); for (int i = 0; i <= world; i++) home[i] = root(i);
    map<int, vector<int>> loose; for (int i = 0; i < world; i++) if (home[i] != home[world]) loose[home[i]].push_back(i);
    int deep = 0; printf("%d\t%zu\n", world, loose.size());
    for (auto &[_, g] : loose) {
        V lo{1e9, 1e9, 1e9}, hi{-1e9, -1e9, -1e9}; float near = 9; int turn = 0, every = max(1, int(g.size()) / 40); for (int i : g) { if (turn++ % every == 0) sample(parts[i], max(1, 60 / int(g.size())), [&](V a, V) { look(a, a, min(near, 0.5f), [&](int t) { if (home[all[t].who] != home[i]) near = min(near, nearest(a, all[t].p[0], all[t].p[1], all[t].p[2])); }); }); lo = {min(lo.x, parts[i].lo.x), min(lo.y, parts[i].lo.y), min(lo.z, parts[i].lo.z)}; hi = {max(hi.x, parts[i].hi.x), max(hi.y, parts[i].hi.y), max(hi.z, parts[i].hi.z)}; }
        printf("floats\t%s\t%.2f\t%.2f\t%.2f\t%.2f x %.2f x %.2f\t%zu\t%.3f\n", names[parts[g[0]].name].c_str(), (lo.x + hi.x) / 2, lo.y, (lo.z + hi.z) / 2, hi.x - lo.x, hi.y - lo.y, hi.z - lo.z, g.size(), near);
    }
    for (int i = 0; i < world; i++) if (sunk[i] > 0.1f && under[i] > 0.6f) { deep++; Part &p = parts[i]; printf("sunk\t%s\t%.2f\t%.2f\t%.2f\t%.2f x %.2f x %.2f\t1\t%.3f\n", names[p.name].c_str(), (p.lo.x + p.hi.x) / 2, p.lo.y, (p.lo.z + p.hi.z) / 2, p.hi.x - p.lo.x, p.hi.y - p.lo.y, p.hi.z - p.lo.z, sunk[i]); }
}
