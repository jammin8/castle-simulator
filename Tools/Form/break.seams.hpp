#pragma once
#include "break.hpp"
#include <memory>

namespace brk {
template <class T> inline vector<T> seamsGather(size_t n, const function<void(size_t, vector<T>&)>& body, size_t block = 4096) {
    size_t m = (n + block - 1) / block; vector<vector<T>> part(m);
    each(m, [&](size_t b) { for (size_t i = b * block, e = min(n, i + block); i < e; i++) body(i, part[b]); }, 1);
    size_t total = 0; for (auto& q : part) total += q.size();
    vector<T> out; out.reserve(total); for (auto& q : part) { out.insert(out.end(), q.begin(), q.end()); vector<T>().swap(q); } return out;
}
inline array<Stuff, 256> seamsTable(const World& w) {
    array<Stuff, 256> t; t.fill(Stuff::unknown); for (auto& [k, s] : w.kindStuff) if (k >= 0 && k < 256) t[k] = s;
    if (!w.kindStuff.count(255)) t[255] = Stuff::skirt;
    return t;
}
inline double seamsOff(V q, V a, V b, double* where = nullptr) { V d = b - a; double l = dot(d, d), t = l > 0 ? clamp(dot(q - a, d) / l, 0, 1) : 0; if (where) *where = t; return len(q - (a + d * t)); }
inline int seamsTop(vector<int>& up, int i) { while (up[i] != i) { up[i] = up[up[i]]; i = up[i]; } return i; }
inline void seamsJoin(vector<int>& up, int a, int b) { a = seamsTop(up, a); b = seamsTop(up, b); if (a != b) { if (a < b) up[b] = a; else up[a] = b; } }

inline vector<int> seamsWeld(const vector<V>& p, double reach, int& count) {
    const V d = unit(V{0.537713, 0.631177, 0.559249}); size_t n = p.size(); vector<pair<double, int>> order(n);
    each(n, [&](size_t i) { order[i] = {dot(p[i], d), (int)i}; }, 65536); std::sort(order.begin(), order.end());
    vector<int> id(n, -1); count = 0;
    for (size_t i = 0; i < n; i++) {
        int a = order[i].second; if (id[a] < 0) id[a] = count++;
        for (size_t k = i + 1; k < n && order[k].first - order[i].first <= reach; k++) { int b = order[k].second; if (id[b] < 0 && len(p[a] - p[b]) <= reach) id[b] = id[a]; }
    }
    return id;
}

struct SeamsSkin {
    struct Edge { int he, count, lean; };
    struct Twice { int face, lead, same, against; bool keep; };
    struct Side { int other, he; };
    const World& w; array<Stuff, 256> table; vector<int> id; int points = 0; size_t edges = 0; Box box; bool sheet = false;
    vector<Face> g; vector<int> twin, comp; vector<uint8_t> off, skirt; vector<Edge> open, many, turned; vector<Twice> twice;
    explicit SeamsSkin(const World& world) : w(world), table(seamsTable(world)) {}
    int from(int he) const { return g[he / 3][he % 3]; }
    int to(int he) const { return g[he / 3][(he % 3 + 1) % 3]; }
    int third(int he) const { return g[he / 3][(he % 3 + 2) % 3]; }
    V a(int he) const { return w.p[w.f[he / 3][he % 3]]; }
    V b(int he) const { return w.p[w.f[he / 3][(he % 3 + 1) % 3]]; }
    V mid(int he) const { return (a(he) + b(he)) * 0.5; }

    void build() {
        size_t n = w.f.size(); id = seamsWeld(w.p, 1e-6, points); g.resize(n); off.assign(n, 0); skirt.assign(n, 0); twin.assign(3 * n, -3);
        each(n, [&](size_t i) { const Face& q = w.f[i]; g[i] = {id[q.a], id[q.b], id[q.c]}; off[i] = g[i].a == g[i].b || g[i].b == g[i].c || g[i].a == g[i].c; skirt[i] = table[w.kind[i]] == Stuff::skirt; }, 65536);
        for (auto& q : w.f) for (int k = 0; k < 3; k++) box.add(w.p[q[k]]);
        double under = 0, whole = 0; for (size_t i = 0; i < n; i++) if (!skirt[i]) { whole += w.area[i]; if (w.n[i].y < -0.1) under += w.area[i]; }
        sheet = under < min(0.5, 0.002 * whole);
        vector<uint32_t> start((size_t)points + 2, 0);
        for (size_t i = 0; i < n; i++) if (!off[i]) for (int k = 0; k < 3; k++) start[min(g[i][k], g[i][(k + 1) % 3]) + 1]++;
        for (int v = 0; v < points; v++) start[v + 1] += start[v];
        vector<Side> side(start[points]); { vector<uint32_t> at(start.begin(), start.end()); for (size_t i = 0; i < n; i++) if (!off[i]) for (int k = 0; k < 3; k++) { int u = g[i][k], v = g[i][(k + 1) % 3]; side[at[min(u, v)]++] = {max(u, v), (int)(3 * i + k)}; } }
        each(points, [&](size_t v) { std::sort(side.begin() + start[v], side.begin() + start[v + 1], [](const Side& x, const Side& y) { return x.other != y.other ? x.other < y.other : x.he < y.he; }); }, 16384);
        auto groups = [&](size_t v, auto fn) { const Side *x = side.data() + start[v], *e = side.data() + start[v + 1]; while (x < e) { const Side* y = x; while (y < e && y->other == x->other) y++; fn(x, y); x = y; } };
        twice = seamsGather<Twice>(points, [&](size_t v, vector<Twice>& out) {
            groups(v, [&](const Side* x, const Side* y) {
                if (y - x < 2) return;
                for (const Side* s = x; s < y; s++) {
                    int t = third(s->he); if (t < (int)v || t < s->other) continue;
                    bool before = false; for (const Side* q = x; q < s; q++) before |= third(q->he) == t;
                    if (before) continue;
                    int plus = 0, minus = 0; for (const Side* q = s; q < y; q++) if (third(q->he) == t) (from(q->he) == (int)v ? plus : minus)++;
                    if (plus + minus < 2) continue;
                    bool left = plus != minus;
                    for (const Side* q = s; q < y; q++) if (third(q->he) == t) { bool keep = left && (from(q->he) == (int)v) == (plus > minus); if (keep) left = false; out.push_back({q->he / 3, s->he / 3, max(plus, minus), min(plus, minus), keep}); }
                }
            });
        });
        for (auto& t : twice) if (!t.keep) off[t.face] = 2;
        std::atomic<size_t> total{0}; struct Found { Edge e; int what; };
        vector<Found> found = seamsGather<Found>(points, [&](size_t v, vector<Found>& out) {
            groups(v, [&](const Side* x, const Side* y) {
                int count = 0, lean = 0, he[2] = {-1, -1}; bool seen = false;
                for (const Side* s = x; s < y; s++) { if (off[s->he / 3]) continue; if (count < 2) he[count] = s->he; count++; lean += from(s->he) == (int)v ? 1 : -1; if (!skirt[s->he / 3]) { seen = true; if (skirt[he[0] / 3]) std::swap(he[0], count > 1 ? he[1] : he[0]); } }
                if (!count) return;
                total.fetch_add(1, std::memory_order_relaxed);
                if (count == 1) { twin[he[0]] = -1; if (seen) out.push_back({{he[0], 1, lean}, 0}); return; }
                if (count == 2) { twin[he[0]] = he[1]; twin[he[1]] = he[0]; if (lean && seen) out.push_back({{he[0], 2, lean}, 2}); return; }
                int first = -1; for (const Side* s = x; s < y; s++) if (!off[s->he / 3]) { twin[s->he] = -2; if (first < 0 && !skirt[s->he / 3]) first = s->he; }
                if (seen) out.push_back({{first, count, lean}, 1});
                for (const Side* s = x; s < y; s++) if (!off[s->he / 3]) out.push_back({{s->he, count, (int)(x - side.data())}, 3});
            });
        });
        edges = total; vector<Edge> spokes; for (auto& q : found) (q.what == 0 ? open : q.what == 1 ? many : q.what == 2 ? turned : spokes).push_back(q.e);
        comp.resize(n); std::iota(comp.begin(), comp.end(), 0);
        for (size_t h = 0; h < 3 * n; h++) if (twin[h] > (int)h) seamsJoin(comp, h / 3, twin[h] / 3);
        for (size_t i = 0; i < spokes.size();) {
            size_t e = i; while (e < spokes.size() && spokes[e].lean == spokes[i].lean) e++;
            V o = w.p[w.f[spokes[i].he / 3][spokes[i].he % 3]], axis = unit(b(spokes[i].he) - a(spokes[i].he)), u{}, v{}; struct Spoke { double angle; bool ahead; int face; }; vector<Spoke> fan;
            for (size_t q = i; q < e; q++) { int he = spokes[q].he, f = he / 3; V d = w.p[w.f[f][(he % 3 + 2) % 3]] - o; d = unit(d - axis * dot(d, axis)); if (fan.empty()) { u = d; v = cross(axis, u); } double t = std::atan2(dot(d, v), dot(d, u)); if (t < -1e-9) t += 2 * pi; V side = cross(axis, d), m = cross(b(he) - a(he), w.p[w.f[f][(he % 3 + 2) % 3]] - a(he)); fan.push_back({t, dot(m, side) > 0, f}); }
            std::sort(fan.begin(), fan.end(), [](const Spoke& x, const Spoke& y) { return x.angle != y.angle ? x.angle < y.angle : x.ahead < y.ahead; });
            for (size_t q = 0; q < fan.size(); q++) { const Spoke &x = fan[q], &y = fan[(q + 1) % fan.size()]; if (x.ahead && !y.ahead) seamsJoin(comp, x.face, y.face); }
            i = e;
        }
        for (size_t i = 0; i < n; i++) comp[i] = seamsTop(comp, i);
    }
};

struct SeamsSpot { V at; double weight = 1, width = 0; int face = -1, mark = 0; };
struct SeamsWord { int grade = 0; double size = 0; string text; };
inline double seamsWide(const Cluster& c) { V s = c.box.span(); return len(s); }
inline vector<Cluster> seamsGroups(const vector<V>& at, const vector<double>& weight, double gap) {
    vector<Cluster> out; for (auto& c : clusters(at, weight, gap)) {
        if (seamsWide(c) < 30) { out.push_back(std::move(c)); continue; }
        map<array<int, 3>, Cluster> part; for (int i : c.members) { V q = at[i] * 0.05; Cluster& d = part[{(int)std::floor(q.x), (int)std::floor(q.y), (int)std::floor(q.z)}]; d.mid = d.mid + at[i] * weight[i]; d.weight += weight[i]; d.box.add(at[i]); d.members.push_back(i); }
        for (auto& [k, d] : part) { d.mid = d.mid * (1 / d.weight); out.push_back(std::move(d)); }
    }
    return out;
}
inline size_t seamsTell(Report& r, const string& kind, const vector<SeamsSpot>& s, double gap, const function<SeamsWord(const Cluster&)>& word, size_t most = 40, const string& owner = "?") {
    if (s.empty()) return 0;
    vector<V> at(s.size()); vector<double> weight(s.size()); for (size_t i = 0; i < s.size(); i++) { at[i] = s[i].at; weight[i] = max(1e-12, s[i].weight); }
    struct Row { SeamsWord q; V at; int face; }; vector<Row> row;
    for (auto& c : seamsGroups(at, weight, gap)) { SeamsWord q = word(c); if (!q.grade) continue; int best = c.members[0]; double d = 1e300; for (int i : c.members) { double e = len(s[i].at - c.mid); if (e < d) { d = e; best = i; } } row.push_back({q, s[best].at, s[best].face}); }
    std::stable_sort(row.begin(), row.end(), [](const Row& a, const Row& b) { return a.q.grade != b.q.grade ? a.q.grade > b.q.grade : a.q.size > b.q.size; });
    for (size_t i = 0; i < row.size() && i < most; i++) r.fault(kind, row[i].q.grade, row[i].at, row[i].q.size, row[i].q.text, owner, row[i].face);
    r.number(kind + " places", (double)row.size(), "%.0f"); if (row.size() > most) r.number(kind + " places not listed", (double)(row.size() - most), "%.0f");
    return row.size();
}
inline void seamsAlong(vector<SeamsSpot>& out, V a, V b, double gap, double width, int face, int mark = 0) { double l = len(b - a); int n = max(1, (int)std::ceil(l / (0.7 * gap))); for (int i = 0; i < n; i++) out.push_back({a + (b - a) * ((i + 0.5) / n), l / n, width, face, mark}); }

inline vector<uint8_t> seamsRim(const SeamsSkin& k) {
    const World& w = k.w; size_t m = k.open.size(); vector<uint8_t> rim(m, 0); if (!m) return rim;
    vector<uint8_t> low(k.points, 0); bool any = false; for (size_t i = 0; i < k.g.size(); i++) if (k.skirt[i]) { any = true; for (int q = 0; q < 3; q++) low[k.g[i][q]] = 1; }
    if (any) for (size_t i = 0; i < m; i++) rim[i] = low[k.from(k.open[i].he)] && low[k.to(k.open[i].he)];
    const Box& b = k.box; double sx = b.hi[0] - b.lo[0], sz = b.hi[2] - b.lo[2], cover[4] = {}; vector<int8_t> plane(m, -1);
    for (size_t i = 0; i < m; i++) {
        V p = k.a(k.open[i].he), q = k.b(k.open[i].he); auto on = [&](int axis, double v) { return std::fabs(p[axis] - v) < 2e-3 && std::fabs(q[axis] - v) < 2e-3; };
        for (int s = 0; s < 4; s++) if (on(s < 2 ? 0 : 2, s % 2 ? b.hi[s < 2 ? 0 : 2] : b.lo[s < 2 ? 0 : 2])) { plane[i] = s; cover[s] += s < 2 ? std::fabs(p.z - q.z) : std::fabs(p.x - q.x); }
    }
    if (cover[0] > 0.6 * sz && cover[1] > 0.6 * sz && cover[2] > 0.6 * sx && cover[3] > 0.6 * sx) { for (size_t i = 0; i < m; i++) if (plane[i] >= 0) rim[i] = 1; return rim; }
    std::unordered_map<int, int> name; vector<int> up; auto node = [&](int v) { auto it = name.find(v); if (it != name.end()) return it->second; int id = up.size(); name[v] = id; up.push_back(id); return id; };
    for (auto& e : k.open) { int x = node(k.from(e.he)), y = node(k.to(e.he)); seamsJoin(up, x, y); }
    map<int, Box> span; for (auto& e : k.open) { Box& q = span[seamsTop(up, node(k.from(e.he)))]; q.add(k.a(e.he)); q.add(k.b(e.he)); }
    std::set<int> wide; for (auto& [c, q] : span) if (q.hi[0] - q.lo[0] > 0.9 * sx && q.hi[2] - q.lo[2] > 0.9 * sz) wide.insert(c);
    if (wide.empty()) return rim;
    double cell = max(0.05, max(sx, sz) / 512); int nx = (int)std::ceil(sx / cell) + 4, nz = (int)std::ceil(sz / cell) + 4; vector<uint8_t> full((size_t)nx * nz, 0);
    auto spot = [&](V q) { return (size_t)clamp(std::floor((q.z - b.lo[2]) / cell) + 2, 0, nz - 1) * nx + (size_t)clamp(std::floor((q.x - b.lo[0]) / cell) + 2, 0, nx - 1); };
    for (auto& f : w.f) { V p = w.p[f.a], e = w.p[f.b] - p, d = w.p[f.c] - p; int n = clamp(std::ceil(max(flatLen(e), max(flatLen(d), flatLen(e - d))) / cell * 2), 1, 2048); for (int i = 0; i <= n; i++) for (int j = 0; i + j <= n; j++) full[spot(p + e * ((double)i / n) + d * ((double)j / n))] = 1; }
    vector<size_t> flow = {0}; full[0] = 2; while (!flow.empty()) { size_t c = flow.back(); flow.pop_back(); int x = c % nx, z = c / nx; auto go = [&](int a, int d) { if (a < 0 || d < 0 || a >= nx || d >= nz) return; size_t q = (size_t)d * nx + a; if (!full[q]) { full[q] = 2; flow.push_back(q); } }; go(x - 1, z); go(x + 1, z); go(x, z - 1); go(x, z + 1); }
    for (size_t i = 0; i < m; i++) { if (!wide.count(seamsTop(up, node(k.from(k.open[i].he))))) continue; size_t c = spot(k.mid(k.open[i].he)); int x = c % nx, z = c / nx; for (int d = -2; d <= 2 && !rim[i]; d++) for (int a = -2; a <= 2; a++) { int u = x + a, v = z + d; if (u >= 0 && v >= 0 && u < nx && v < nz && full[(size_t)v * nx + u] == 2) { rim[i] = 1; break; } } }
    return rim;
}

inline void seamsEdges(Report& r, const SeamsSkin& k) {
    const World& w = k.w; vector<uint8_t> rim = seamsRim(k); vector<int> open; double length = 0; size_t edge = 0;
    for (size_t i = 0; i < k.open.size(); i++) { if (rim[i]) { edge++; continue; } open.push_back(k.open[i].he); length += len(k.a(k.open[i].he) - k.b(k.open[i].he)); }
    r.number("seams.open edges", (double)open.size(), "%.0f"); r.number("seams.open length m", length); r.number("seams rim edges left out", (double)edge, "%.0f");
    vector<SeamsSpot> hole, crack, tee; double tees = 0, cracks = 0;
    if (!open.empty()) {
        vector<Face> seg(open.size()); for (size_t i = 0; i < open.size(); i++) { int f = open[i] / 3, c = open[i] % 3; seg[i] = {w.f[f][c], w.f[f][(c + 1) % 3], w.f[f][(c + 1) % 3]}; }
        Tree tree; tree.build(w.p, seg); vector<uint8_t> kind(open.size(), 0); std::mutex lock;
        struct Tee { int point; V at; double off; int face; }; vector<Tee> on;
        each(open.size(), [&](size_t i) {
            int he = open[i]; V a = k.a(he), b = k.b(he); Box q; q.add(a); q.add(b); q.grow(1.001e-3);
            tree.touching(q, [&](int s) {
                if (s == (int)i) return;
                V c = k.a(open[s]), d = k.b(open[s]); if (seamsOff(a, c, d) > 1e-3 || seamsOff(b, c, d) > 1e-3) return;
                for (int e = 0; e < 2; e++) { V p = e ? b : a; int v = e ? k.to(he) : k.from(he); if (v == k.from(open[s]) || v == k.to(open[s]) || len(p - c) <= 1e-3 || len(p - d) <= 1e-3) continue; std::lock_guard<std::mutex> g(lock); kind[i] = kind[s] = 1; on.push_back({v, p, seamsOff(p, c, d), open[s] / 3}); }
            });
        });
        std::sort(on.begin(), on.end(), [](const Tee& x, const Tee& y) { return x.point != y.point ? x.point < y.point : x.off != y.off ? x.off < y.off : x.face < y.face; });
        for (size_t i = 0; i < on.size(); i++) if (!i || on[i].point != on[i - 1].point) { tee.push_back({on[i].at, 1, on[i].off, on[i].face}); tees++; }
        vector<SeamsSpot> more = seamsGather<SeamsSpot>(open.size(), [&](size_t i, vector<SeamsSpot>& out) {
            if (kind[i]) return;
            int he = open[i], hits = 0; V a = k.a(he), b = k.b(he); double width = 0;
            for (double t : {0.25, 0.5, 0.75}) {
                V m = a + (b - a) * t; Box q; q.add(m); q.grow(0.03); double best = 1e30;
                tree.touching(q, [&](int s) {
                    if (s == (int)i) return;
                    int o = open[s]; V c = k.a(o), d = k.b(o); double off = seamsOff(m, c, d); if (off > 0.03 || off >= best) return;
                    bool ca = k.from(o) == k.from(he) || k.to(o) == k.from(he), cb = k.from(o) == k.to(he) || k.to(o) == k.to(he);
                    if ((ca && off > 0.3 * len(m - a)) || (cb && off > 0.3 * len(m - b))) return;
                    best = off;
                });
                if (best < 1e29) { hits++; width = max(width, best); }
            }
            if (hits >= 2) seamsAlong(out, a, b, 1.0, width, he / 3, 1); else seamsAlong(out, a, b, 1.0, 0, he / 3, 0);
        }, 256);
        for (auto& q : more) { if (q.mark) { crack.push_back(q); cracks += q.weight; } else hole.push_back(q); }
    }
    r.number("seams.crack length m", cracks / 2); r.number("seams.tee points", tees, "%.0f");
    seamsTell(r, "seams.open", hole, 1.0, [&](const Cluster& c) { std::set<int> f; for (int i : c.members) f.insert(hole[i].face); double l = c.weight, d = max(seamsWide(c), l / 4); return SeamsWord{l >= 0.3 ? blocks : l >= 0.05 ? bad : small, d, say("hole in the skin: %.2f m of open edge on %zu faces, about %.2f m across. A scanned wall or rock has no holes; here the sky or the inside shows through", l, f.size(), d)}; });
    seamsTell(r, "seams.crack", crack, 1.0, [&](const Cluster& c) { double wide = 0; for (int i : c.members) wide = max(wide, crack[i].width); double l = max(c.weight / 2, seamsWide(c)); return SeamsWord{wide >= 0.01 && l >= 0.5 ? blocks : l >= 0.1 ? bad : small, l, say("crack between two parts of the skin, %.2f m long and up to %.1f mm wide, with no wall behind it. Real parts meet on the same line; this lets light through", l, wide * 1000)}; });
    seamsTell(r, "seams.tee", tee, 1.0, [&](const Cluster& c) { double off = 0; for (int i : c.members) off = max(off, tee[i].width); size_t n = c.members.size(); return SeamsWord{n >= 4 ? bad : small, max(0.1, seamsWide(c)), say("%zu point%s on the inside of a neighbour's edge (up to %.2f mm off it): the edge is not divided there, so bright specks show along it. In one skin both sides share every point", n, n == 1 ? " lies" : "s lie", off * 1000)}; });

    vector<SeamsSpot> many; double manyLength = 0; for (auto& e : k.many) { double l = len(k.a(e.he) - k.b(e.he)); manyLength += l; seamsAlong(many, k.a(e.he), k.b(e.he), 1.0, e.count, e.he / 3, e.lean != 0); }
    r.number("seams.many edges", (double)k.many.size(), "%.0f"); r.number("seams.many length m", manyLength);
    seamsTell(r, "seams.many", many, 1.0, [&](const Cluster& c) { double most = 0; bool odd = false; for (int i : c.members) { most = max(most, many[i].width); odd |= many[i].mark; } if (!odd && c.weight < 0.05) return SeamsWord{}; return SeamsWord{odd && c.weight >= 0.1 ? bad : small, max(c.weight, seamsWide(c)), odd ? say("%.2f m of edge carries up to %.0f faces: an inner wall or a loose fin hangs on the skin. A real body has one outside and nothing inside", c.weight, most) : say("two bodies touch along a line only, %.2f m long, %.0f faces on one edge. Real stones share a face or stay apart", c.weight, most)}; });

    vector<int> up(w.f.size()); std::iota(up.begin(), up.end(), 0); vector<SeamsSpot> turned;
    if (!k.turned.empty()) {
        for (size_t h = 0; h < k.twin.size(); h++) if (k.twin[h] > (int)h && k.from(h) != k.from(k.twin[h])) seamsJoin(up, h / 3, k.twin[h] / 3);
        vector<double> size(w.f.size(), 0); for (size_t i = 0; i < w.f.size(); i++) size[seamsTop(up, i)] += w.area[i];
        std::set<int> wrong; for (auto& e : k.turned) { int a = seamsTop(up, e.he / 3), b = seamsTop(up, k.twin[e.he] / 3); if (a == b) { wrong.insert(-1 - e.he / 3); continue; } wrong.insert(size[a] < size[b] || (size[a] == size[b] && a > b) ? a : b); }
        map<int, double> top; for (size_t i = 0; i < w.f.size(); i++) if (!k.skirt[i] && wrong.count(seamsTop(up, i))) { turned.push_back({w.mid(i), w.area[i], 0, (int)i, seamsTop(up, i)}); top[seamsTop(up, i)]++; }
        for (int q : wrong) if (q < 0 && !k.skirt[-1 - q]) turned.push_back({w.mid(-1 - q), w.area[-1 - q], 0, -1 - q, q});
    }
    r.number("seams.turned edges", (double)k.turned.size(), "%.0f"); r.number("seams.turned faces", (double)turned.size(), "%.0f");
    double reach = 1; for (auto& q : turned) if (q.face >= 0) for (int c = 0; c < 3; c++) reach = max(reach, 0.7 * len(w.p[w.f[q.face][c]] - w.p[w.f[q.face][(c + 1) % 3]]));
    seamsTell(r, "seams.turned", turned, min(reach, 8.0), [&](const Cluster& c) { double d = max(seamsWide(c), std::sqrt(c.weight)); return SeamsWord{c.weight >= 0.05 ? blocks : c.weight >= 0.005 ? bad : small, d, say("%zu face%s wound against the skin round %s, %.2f m2: from outside this is a hole that shows the far side. A real surface has its outside outside", c.members.size(), c.members.size() == 1 ? " is" : "s are", c.members.size() == 1 ? "it" : "them", c.weight)}; });

    vector<SeamsSpot> twice; size_t cards = 0; for (auto& t : k.twice) if (!k.skirt[t.face] && t.face == t.lead) { twice.push_back({w.mid(t.face), w.area[t.face], 0, t.face, t.against ? 1 : 0}); cards += t.against > 0; }
    r.number("seams.double faces", (double)twice.size(), "%.0f"); r.number("seams.double back to back", (double)cards, "%.0f");
    seamsTell(r, "seams.double", twice, 1.0, [&](const Cluster& c) { size_t back = 0; for (int i : c.members) back += twice[i].mark; if (c.weight < 0.002) return SeamsWord{}; double d = max(seamsWide(c), std::sqrt(c.weight)); return SeamsWord{back && c.weight > 0.1 ? bad : small, d, back ? say("%zu face%s back to back in the same place, %.2f m2: a sheet with no thickness, or an inner wall left where two solids touch. Real things have an inside", back, back == 1 ? " pair stands" : " pairs stand", c.weight) : say("%zu face%s there twice in the same place, %.2f m2: a part was added two times. The skin should have each face once", c.members.size(), c.members.size() == 1 ? " is" : "s are", c.weight)}; });

    vector<uint8_t> skip(k.points, 0); auto mark = [&](const vector<SeamsSkin::Edge>& e) { for (auto& q : e) skip[k.from(q.he)] = skip[k.to(q.he)] = 1; }; mark(k.open); mark(k.many); mark(k.turned);
    vector<int> degree(k.points, 0), one(k.points, -1); for (size_t i = 0; i < k.g.size(); i++) if (!k.off[i]) for (int c = 0; c < 3; c++) { int v = k.g[i][c]; degree[v]++; if (one[v] < 0 || (k.skirt[one[v] / 3] && !k.skirt[i])) one[v] = 3 * i + c; }
    for (auto& t : k.twice) for (int c = 0; c < 3; c++) if (t.against) skip[k.g[t.face][c]] = 1;
    vector<SeamsSpot> pinch = seamsGather<SeamsSpot>(k.points, [&](size_t v, vector<SeamsSpot>& out) {
        if (degree[v] < 2 || skip[v] || k.skirt[one[v] / 3]) return;
        int s = one[v], h = s, n = 0; do { int back = h % 3 ? h - 1 : h + 2; h = k.twin[back]; n++; } while (h >= 0 && h != s && n <= degree[v]);
        if (h < 0 || n >= degree[v]) return;
        out.push_back({k.a(s), 1, (double)min(n, degree[v] - n), s / 3, max(n, degree[v] - n)});
    });
    r.number("seams.pinch points", (double)pinch.size(), "%.0f");
    seamsTell(r, "seams.pinch", pinch, 4.0, [&](const Cluster& c) { const SeamsSpot& q = pinch[c.members[0]]; return SeamsWord{small, max(0.05, seamsWide(c)), c.members.size() == 1 ? say("two bodies touch at one single point (%.0f faces on one side, %d on the other). Real stone rests on a face, not on a point", q.width, q.mark) : say("%zu points where two bodies touch only at a corner. Real stone rests on a face, not on a point", c.members.size())}; });
}

inline vector<uint8_t> seamsBodies(Report& r, const SeamsSkin& k) {
    const World& w = k.w; size_t n = w.f.size(); vector<uint8_t> hollow(n, 0); struct Body { double volume = 0, area = 0; int faces = 0, big = -1; bool open = false, skirt = false; Box box; }; std::unordered_map<int, Body> body; V o = k.box.mid();
    for (size_t i = 0; i < n; i++) { if (k.off[i]) continue; Body& b = body[k.comp[i]]; V p = w.p[w.f[i].a] - o, q = w.p[w.f[i].b] - o, s = w.p[w.f[i].c] - o; b.volume += dot(p, cross(q, s)) / 6; b.area += w.area[i]; b.faces++; b.skirt |= k.skirt[i]; if (b.big < 0 || w.area[i] > w.area[b.big]) b.big = i; for (int c = 0; c < 3; c++) { b.box.add(w.p[w.f[i][c]]); if (k.twin[3 * i + c] == -1) b.open = true; } }
    vector<pair<int, Body>> list(body.begin(), body.end()); std::sort(list.begin(), list.end(), [](auto& a, auto& b) { return a.first < b.first; });
    r.number("seams bodies", (double)list.size(), "%.0f"); vector<int8_t> state(list.size(), 0);
    each(list.size(), [&](size_t i) {
        const Body& b = list[i].second; if (b.open || b.skirt || b.volume > -1e-6 || b.big < 0) return;
        Random rnd(list[i].first + 5); int solid = 0, air = 0; vector<Hit> hit; V from = w.mid(b.big) - w.n[b.big] * 1e-5;
        for (int q = 0; q < 9; q++) { V d = rnd.sphere(); d.y = std::fabs(d.y) + 0.15; d = unit(d); w.tree.all(from, d, 0, 1e9, hit); int s = 0; for (auto& h : hit) if (k.comp[h.face] != list[i].first && w.area[h.face] > 0) { s = h.front ? 1 : 2; break; } (s == 2 ? solid : air)++; }
        state[i] = solid > air ? 1 : 2;
    }, 1);
    vector<SeamsSpot> pocket, wrong; size_t tiny = 0; double sum = 0;
    for (size_t i = 0; i < list.size(); i++) {
        const Body& b = list[i].second; if (!state[i]) continue;
        if (state[i] == 2) { if (b.area > 0.01) wrong.push_back({w.mid(b.big), b.area, -b.volume, b.big, b.faces}); continue; }
        if (-b.volume < 0.02) { tiny++; continue; }
        V m = b.box.mid(), at = w.mid(b.big); double best = 1e300; int f = b.big; for (size_t q = list[i].first; q < n; q++) if (k.comp[q] == list[i].first) { hollow[q] = 1; if (b.faces < 200000) { double d = len(w.mid(q) - m); if (d < best) { best = d; f = q; at = w.mid(q); } } }
        pocket.push_back({at, -b.volume, seamsWide(Cluster{{}, b.box, 0, {}}), f, b.faces}); sum -= b.volume;
    }
    r.number("seams.void pockets", (double)pocket.size(), "%.0f"); r.number("seams.void volume m3", sum); r.number("seams.void under 0.02 m3", (double)tiny, "%.0f");
    seamsTell(r, "seams.void", pocket, 0.05, [&](const Cluster& c) { double big = 0; for (int i : c.members) big = max(big, pocket[i].width); return SeamsWord{c.weight >= 0.5 ? bad : small, big, say("closed pocket of air inside the solid, %.2f m3, %.2f m long, with no way in. A real wall or rock is full there, or the room has a door; when the wall breaks open this shows", c.weight, big)}; });
    if (!wrong.empty()) seamsTell(r, "seams.turned", wrong, 0.05, [&](const Cluster& c) { double v = 0; int f = 0; for (int i : c.members) { v += wrong[i].width; f += wrong[i].mark; } return SeamsWord{c.weight >= 0.05 ? blocks : bad, std::cbrt(max(1e-9, v)), say("a whole closed body of %d faces, %.3f m3, is inside out: from outside only its far inner side shows. Turn its faces round", f, v)}; });
    return hollow;
}

inline void seamsNeedles(Report& r, const SeamsSkin& k) {
    const World& w = k.w; std::atomic<size_t> zero{0}, thin{0};
    vector<SeamsSpot> s = seamsGather<SeamsSpot>(w.f.size(), [&](size_t i, vector<SeamsSpot>& out) {
        if (k.skirt[i]) return;
        const Face& q = w.f[i]; double l[3]; for (int c = 0; c < 3; c++) l[c] = len(w.p[q[c]] - w.p[q[(c + 1) % 3]]); int m = l[0] >= l[1] && l[0] >= l[2] ? 0 : l[1] >= l[2] ? 1 : 2; double big = l[m], high = big > 0 ? 2 * w.area[i] / big : 0;
        bool none = k.off[i] == 1 || high < 1e-7; if (!none && !(high < 2e-3 && big > 0.1)) return;
        (none ? zero : thin)++; double worst = 180;
        if (none) worst = 0; else for (int c = 0; c < 3; c++) { if (l[c] < 0.3 * big) continue; int t = k.twin[3 * i + c]; if (t < 0 || k.off[t / 3] || w.area[t / 3] < w.area[i]) { worst = 0; continue; } worst = min(worst, degrees(std::acos(clamp(dot(w.n[i], w.n[t / 3]), -1, 1)))); }
        out.push_back({w.mid(i), max(1e-6, big), high, (int)i, (none ? 1 : 0) + (worst > 25 ? 2 : 0)});
    });
    r.number("seams.needle zero-area faces", (double)zero, "%.0f"); r.number("seams.needle slivers", (double)thin, "%.0f");
    seamsTell(r, "seams.needle", s, 0.5, [&](const Cluster& c) {
        size_t none = 0, lit = 0; double wrong = 0, l = 0; for (int i : c.members) { none += s[i].mark & 1; if (s[i].mark & 2) { lit++; wrong += s[i].weight; } l = max(l, s[i].weight); }
        size_t n = c.members.size(); if (n < 30 && none < 12 && wrong < 0.5) return SeamsWord{};
        return SeamsWord{wrong >= 5 && n >= 40 ? bad : small, max(l, seamsWide(c)), say("%zu needle face%s%s (%zu with no area, the rest under 2 mm wide and up to %.2f m long)%s. A clean skin has even faces; these flicker and break the shading", n, n == 1 ? "" : "s", n == 1 ? "" : " together", none, l, lit ? say(", %zu of them face another way than both neighbours", lit).c_str() : "")};
    });
}

template <class Fn> inline void seamsSprinkle(V a, V b, V c, double s, Fn fn) {
    double ab = len(b - a), bc = len(c - b), ca = len(a - c); if (bc >= ab && bc >= ca) { V t = a; a = b; b = c; c = t; ab = bc; } else if (ca >= ab && ca >= bc) { V t = a; a = c; c = b; b = t; ab = ca; }
    double area = len(cross(b - a, c - a)) / 2; if (!(area > 0)) return;
    int rows = (int)clamp(std::ceil(2 * area / ab / s), 1, 4000);
    for (int r = 0; r < rows; r++) { double v = (r + 0.5) / rows; int cols = (int)clamp(std::ceil(ab * (1 - v) / s), 1, 4000); for (int i = 0; i < cols; i++) fn(a + (c - a) * v + (b - a) * ((1 - v) * (i + 0.5) / cols), area * 2 * (1 - v) / rows / cols); }
}

template <class Fn> inline void seamsBeside(const Tree& t, const Box& b, V on, V n, double reach, Fn fn) {
    if (t.node.empty()) return; int stack[128], top = 0; stack[top++] = 0;
    auto meets = [&](const Tree::Node& q) { double s = 0, r = reach; for (int k = 0; k < 3; k++) { if (q.lo[k] > b.hi[k] || q.hi[k] < b.lo[k]) return false; s += (0.5 * ((double)q.lo[k] + q.hi[k]) - on[k]) * n[k]; r += 0.5 * ((double)q.hi[k] - q.lo[k]) * std::fabs(n[k]); } return std::fabs(s) <= r; };
    while (top) { const Tree::Node& q = t.node[stack[--top]]; if (!meets(q)) continue; if (q.count) { for (int i = 0; i < q.count; i++) fn(t.order[q.first + i]); continue; } stack[top++] = q.first; stack[top++] = q.first + 1; }
}

inline void seamsNear(Report& r, const SeamsSkin& k, const vector<uint8_t>& hollow) {
    const World& w = k.w; auto soft = [](Stuff s) { return s == Stuff::timber || s == Stuff::roof || s == Stuff::metal; };
    vector<SeamsSpot> all = seamsGather<SeamsSpot>(w.f.size(), [&](size_t slot, vector<SeamsSpot>& out) {
        const size_t i = w.tree.order[slot]; if (k.skirt[i] || k.off[i] || w.area[i] < 1e-7) return;
        V a = w.p[w.f[i].a], b = w.p[w.f[i].b], c = w.p[w.f[i].c], n = w.n[i]; Box box; box.add(a); box.add(b); box.add(c); box.grow(0.061); bool front = false, back = false, big = w.area[i] > 0.5, tiny = max(len(b - a), max(len(c - b), len(a - c))) < 0.07; static thread_local vector<int> facing; facing.clear();
        if (tiny) front = back = true; else seamsBeside(w.tree, box, a, n, 0.061, [&](int j) {
            if (j == (int)i || (front && back && !big) || k.skirt[j] || k.off[j] || dot(n, w.n[j]) > -0.9) return;
            double lo = 1e30, hi = -1e30; for (int c = 0; c < 3; c++) { double d = dot(w.p[w.f[j][c]] - a, n); lo = min(lo, d); hi = max(hi, d); }
            bool ahead = hi > -1e-4 && lo < 0.05, behind = lo < -1e-5 && hi > -0.06; front |= ahead; back |= behind; if (big && (ahead || behind)) facing.push_back(j);
        });
        if (!front && !back) return;
        V u = unit(b - a), t = cross(n, u); Stuff mine = k.table[w.kind[i]]; bool wild = natural(mine);
        auto lasts = [&](V m, double limit, bool air) {
            static thread_local vector<Hit> hit; int held = 0;
            auto there = [&](V q, V d) { w.tree.all(q, d, -1e-3, limit, hit); for (auto& h : hit) if (h.front == air && dot(w.n[h.face], d) * (air ? -1 : 1) > 0.8) return true; return false; };
            for (int q = 0; q < 8 && held < 3 && held + 8 - q >= 3; q++) { V at = m + (u * std::cos(q * pi / 4) + t * std::sin(q * pi / 4)) * 0.1; held += there(at, n) && there(at, -n); }
            return held >= 3;
        };
        auto probe = [&](V p, double share) {
            Hit h;
            if (front && !hollow[i] && w.tree.first(p, n, -1e-4, 0.0495, h, (int)i) && h.front && !k.skirt[h.face]) {
                double face = dot(n, w.n[h.face]); bool both = wild && natural(k.table[w.kind[h.face]]);
                if (face < (both || wild || natural(k.table[w.kind[h.face]]) ? -0.985 : -0.95) && lasts(p + n * (h.t / 2), 0.05, true)) out.push_back({p, share, max(0.0, h.t), (int)i, both ? 1 : soft(mine) || soft(k.table[w.kind[h.face]]) ? 2 : 0});
            }
            if (back && w.tree.first(p, -n, 1e-5, 0.0585, h, (int)i) && !h.front && !k.skirt[h.face]) {
                Stuff other = k.table[w.kind[h.face]]; bool light = soft(mine) || soft(other); if (light && h.t > 0.0285) return;
                if (dot(n, w.n[h.face]) < -0.9 && lasts(p - n * (h.t / 2), 0.06, false)) out.push_back({p, share, h.t, (int)i, 4 + (wild && natural(other) ? 1 : light ? 2 : 0)});
            }
        };
        if (!big) { seamsSprinkle(a, b, c, 0.07, probe); return; }
        using Flat = array<double, 2>; auto flat = [&](V q) { return Flat{dot(q - a, u), dot(q - a, t)}; };
        auto row = [](const array<Flat, 3>& q, double y, double& from, double& to) { for (int k = 0; k < 3; k++) { Flat m = q[k], o = q[(k + 1) % 3]; if (m[1] > o[1]) std::swap(m, o); if (y < m[1] || y > o[1] || o[1] - m[1] < 1e-12) continue; double x = m[0] + (o[0] - m[0]) * (y - m[1]) / (o[1] - m[1]); from = min(from, x); to = max(to, x); } };
        array<Flat, 3> mine3 = {flat(a), flat(b), flat(c)}; double x0 = 1e30, y0 = 1e30, x1 = -1e30, y1 = -1e30; for (auto& q : mine3) { x0 = min(x0, q[0]); x1 = max(x1, q[0]); y0 = min(y0, q[1]); y1 = max(y1, q[1]); }
        const double e = max(0.07, std::sqrt((x1 - x0) * (y1 - y0) / 4e6)); vector<array<int, 2>> cell;
        for (int j : facing) {
            const Face& o = w.f[j]; array<Flat, 3> other = {flat(w.p[o.a]), flat(w.p[o.b]), flat(w.p[o.c])}; double low = min(other[0][1], min(other[1][1], other[2][1])), high = max(other[0][1], max(other[1][1], other[2][1])), turn = 1 / dot(n, w.n[j]);
            double h = dot(w.p[o.a] - a, w.n[j]) * turn, hx = dot(u, w.n[j]) * turn, hy = dot(t, w.n[j]) * turn;
            for (int g = (int)std::ceil((max(y0, low) - y0) / e - 0.5), last = (int)std::floor((min(y1, high) - y0) / e - 0.5); g <= last; g++) {
                double y = y0 + (g + 0.5) * e, f0 = 1e30, f1 = -1e30, g0 = 1e30, g1 = -1e30; row(mine3, y, f0, f1); row(other, y, g0, g1); f0 = max(f0, g0); f1 = min(f1, g1); double at = h - hy * y;
                if (std::fabs(hx) > 1e-9) { double q = (at + 0.06) / hx, z = (at - 0.05) / hx; f0 = max(f0, min(q, z)); f1 = min(f1, max(q, z)); } else if (at < -0.06 || at > 0.05) continue;
                if (f0 <= f1) for (int f = (int)std::ceil((f0 - x0) / e - 0.5), stop = (int)std::floor((f1 - x0) / e - 0.5); f <= stop; f++) cell.push_back({f, g});
            }
        }
        std::sort(cell.begin(), cell.end()); cell.erase(std::unique(cell.begin(), cell.end()), cell.end());
        for (auto& q : cell) probe(a + u * (x0 + (q[0] + 0.5) * e) + t * (y0 + (q[1] + 0.5) * e), e * e);
    }, 256);
    vector<SeamsSpot> gap, thin; double ga = 0, ta = 0; for (auto& q : all) { if (q.mark >= 4 && q.width < 1e-3) q.mark -= 4; if (q.mark < 4) { gap.push_back(q); ga += q.weight / 2; } else { thin.push_back(q); ta += q.weight / 2; } }
    r.number("seams.gap area m2", ga); r.number("seams.thin area m2", ta);
    if (k.sheet) { if (ga + ta > 0.05) r.text("seams.gap", "the mesh is one sheet of heights with nothing hanging over; its narrow folds are counted, not listed"); return; }
    auto middle = [](const vector<SeamsSpot>& s, const Cluster& c) { vector<double> t; for (int i : c.members) t.push_back(s[i].width); std::nth_element(t.begin(), t.begin() + t.size() / 2, t.end()); return t[t.size() / 2]; };
    seamsTell(r, "seams.gap", gap, 0.25, [&](const Cluster& c) {
        size_t wild = 0, light = 0; for (int i : c.members) { wild += gap[i].mark == 1; light += gap[i].mark == 2; } size_t n = c.members.size(); double area = c.weight / 2, t = middle(gap, c); bool nature = 2 * wild > n;
        if (area < (nature ? 0.2 : 0.05)) return SeamsWord{};
        return SeamsWord{!nature && 2 * light < n && area >= 0.5 ? bad : small, max(seamsWide(c), std::sqrt(area)), t < 1e-3 ? say("two faces lie on each other over %.2f m2 and are not joined: the solids touch but the skin runs between them. Real masonry is one body there", area) : say("two faces look at each other across %.1f cm of air over %.2f m2: two parts nearly meet. Real parts touch, or stand clear by a hand", t * 100, area)};
    });
    seamsTell(r, "seams.thin", thin, 0.25, [&](const Cluster& c) {
        size_t wild = 0, light = 0; for (int i : c.members) { wild += thin[i].mark == 5; light += thin[i].mark == 6; } size_t n = c.members.size(); double area = c.weight / 2, t = middle(thin, c); if (area < 0.1) return SeamsWord{};
        return SeamsWord{2 * wild <= n && area >= 2 ? bad : small, max(seamsWide(c), std::sqrt(area)), say("solid only %.1f cm thick over %.2f m2, %s", t * 100, area, 2 * light > n ? "thinner than any real board, slate or sheet of 3 cm" : 2 * wild > n ? "a paper-thin flake; real rock this thin has broken off" : "real stone or plaster work is at least 6 cm, most walls half a metre")};
    });
}

struct SeamsZone {
    vector<V> ring; double x0 = 0, z0 = 0; int nx = 0, nz = 0; vector<uint8_t> near; bool any = false, built = false;
    SeamsZone(const Job& j, const SeamsSkin& k, double reach) {
        const World& w = j.w; for (auto& q : j.plan["ring"].items) ring.push_back({q[(size_t)0].num, 0, q[(size_t)1].num});
        for (size_t i = 0; i < w.f.size() && !built; i++) built = made(k.table[w.kind[i]]);
        if (ring.size() < 3 && !built) return;
        const double cell = 5; x0 = k.box.lo[0]; z0 = k.box.lo[2]; nx = (int)((k.box.hi[0] - x0) / cell) + 1; nz = (int)((k.box.hi[2] - z0) / cell) + 1; if ((double)nx * nz > 4e7) return;
        near.assign((size_t)nx * nz, 0);
        if (ring.size() >= 3) { for (int b = 0; b < nz; b++) for (int a = 0; a < nx; a++) if (away({x0 + (a + 0.5) * cell, 0, z0 + (b + 0.5) * cell}) <= reach) near[(size_t)b * nx + a] = any = 1; return; }
        vector<uint8_t> seed(near.size(), 0); for (size_t i = 0; i < w.f.size(); i++) if (made(k.table[w.kind[i]])) seed[at(w.mid(i))] = 1;
        int n = (int)(reach / cell);
        for (int b = 0; b < nz; b++) for (int a = 0; a < nx; a++) { if (!seed[(size_t)b * nx + a]) continue; bool inside = a && b && a + 1 < nx && b + 1 < nz && seed[(size_t)b * nx + a - 1] && seed[(size_t)b * nx + a + 1] && seed[(size_t)(b - 1) * nx + a] && seed[(size_t)(b + 1) * nx + a]; near[(size_t)b * nx + a] = 1; if (inside) continue; for (int d = max(0, b - n); d <= min(nz - 1, b + n); d++) for (int c = max(0, a - n); c <= min(nx - 1, a + n); c++) if ((c - a) * (c - a) + (d - b) * (d - b) <= n * n) near[(size_t)d * nx + c] = 1; }
        any = true;
    }
    size_t at(V q) const { return (size_t)clamp((q.z - z0) / 5, 0, nz - 1) * nx + (size_t)clamp((q.x - x0) / 5, 0, nx - 1); }
    double away(V q) const { double best = 1e30; bool in = false; for (size_t i = 0, j = ring.size() - 1; i < ring.size(); j = i++) { best = min(best, seamsOff(q, ring[j], ring[i])); if ((ring[i].z > q.z) != (ring[j].z > q.z) && q.x < (ring[j].x - ring[i].x) * (q.z - ring[i].z) / (ring[j].z - ring[i].z) + ring[i].x) in = !in; } return in ? 0 : best; }
    bool holds(V q) const { return any && near[at(q)]; }
};

inline void seamsSizes(Job& j, const SeamsSkin& k) {
    const World& w = k.w; Report& r = j.r; size_t n = w.f.size(); vector<float> longest(n);
    each(n, [&](size_t i) { const Face& q = w.f[i]; longest[i] = (float)max(len(w.p[q.a] - w.p[q.b]), max(len(w.p[q.b] - w.p[q.c]), len(w.p[q.c] - w.p[q.a]))); }, 65536);
    array<vector<float>, 256> side; array<double, 256> area{}; array<float, 256> top{};
    for (size_t i = 0; i < n; i++) { int q = w.kind[i]; if (k.skirt[i]) continue; side[q].push_back((float)std::sqrt(w.area[i] * 2.3094)); area[q] += w.area[i]; top[q] = max(top[q], longest[i]); }
    for (int q = 0; q < 256; q++) if (!side[q].empty()) { auto& s = side[q]; auto part = [&](double t) { size_t m = min(s.size() - 1, (size_t)(t * s.size())); std::nth_element(s.begin(), s.begin() + m, s.end()); return (double)s[m]; }; double a = part(0.05), b = part(0.5), c = part(0.95); auto nm = w.kindName.find(q); r.text("seams.size " + (nm == w.kindName.end() ? say("kind %d", q) : nm->second), say("%zu faces, %.0f m2, side of an even face 5%% %.2f, half %.2f, 95%% %.2f m, longest edge %.1f m", s.size(), area[q], a, b, c, top[q])); }

    SeamsZone zone(j, k, 60); vector<uint8_t> in(n, 0); const double limit = 1.5; const size_t most = j.get("raw", 0) ? 0 : k.sheet ? 3 : 40; if (!most) r.text("seams.size", "raw parts, before the even division: sizes are counted, not listed"); else if (k.sheet) r.text("seams.size", "the mesh is one sheet of heights with nothing hanging over; stretched faces on its steep parts are all counted, the worst 3 listed as small");
    auto hard = [&](size_t i) { Stuff s = k.table[w.kind[i]]; return s == Stuff::rock || s == Stuff::block || s == Stuff::dressed || s == Stuff::rubble || s == Stuff::paving; };
    if (zone.any) {
        each(n, [&](size_t i) { in[i] = !k.skirt[i] && zone.holds(w.mid(i)); }, 65536);
        vector<float> near; for (size_t i = 0; i < n; i++) if (in[i]) near.push_back(longest[i]);
        double half = 0; if (!near.empty()) { std::nth_element(near.begin(), near.begin() + near.size() / 2, near.end()); half = near[near.size() / 2]; } r.number("seams.size half of edges within 60 m under m", half);
        vector<SeamsSpot> big; double wrong = 0, all = 0; size_t count = 0;
        for (size_t i = 0; i < n; i++) if (in[i] && hard(i)) { all += w.area[i]; if (longest[i] > limit) { wrong += w.area[i]; count++; int m = (int)clamp(std::ceil(longest[i] / 2.8), 1, 40); if (m == 1) big.push_back({w.mid(i), w.area[i], longest[i], (int)i}); else { const Face& f = w.f[i]; seamsSprinkle(w.p[f.a], w.p[f.b], w.p[f.c], longest[i] / m, [&](V p, double share) { big.push_back({p, share, longest[i], (int)i}); }); } } }
        r.number("seams.size long faces near the castle", (double)count, "%.0f"); r.number("seams.size share of rock and stone in long faces %", all > 0 ? 100 * wrong / all : 0);
        seamsTell(r, "seams.size", big, 3.0, [&](const Cluster& c) { double longest = 0; std::set<int> f; for (int i : c.members) { longest = max(longest, big[i].width); f.insert(big[i].face); } if (c.weight < 3 && f.size() < 4) return SeamsWord{}; return SeamsWord{c.weight >= 40 && !k.sheet ? bad : small, max(longest, seamsWide(c)), say("%zu faces with edges over %.1f m (longest %.1f m) cover %.1f m2 of rock or stone near the castle: %s. A scan at arm's length shows shape every few centimetres", f.size(), limit, longest, c.weight, c.weight < 0.05 * f.size() ? "long thin strips that streak the shading" : "no detail there")}; }, most);
    }
    vector<SeamsSpot> jump = seamsGather<SeamsSpot>(3 * n, [&](size_t h, vector<SeamsSpot>& out) {
        int t = k.twin[h]; if (t < (int)h) return; int a = h / 3, b = t / 3; if (k.skirt[a] || k.skirt[b]) return;
        double s = min(w.area[a], w.area[b]), l = max(w.area[a], w.area[b]); if (l < 0.06 || l < 6 * s) return;
        int f = w.area[a] > w.area[b] ? a : b; out.push_back({k.mid(h), len(k.a(h) - k.b(h)), l / max(1e-9, s), f, 0});
    });
    r.number("seams.size jumps over 6", (double)jump.size(), "%.0f"); r.number("seams.size jumps, share of edges %", 100.0 * jump.size() / max<size_t>(1, k.edges));
    double pitch = 2, worst = 0; if (!jump.empty()) {
        vector<double> l; for (auto& q : jump) l.push_back(std::sqrt(w.area[q.face] * 2.3094)); std::nth_element(l.begin(), l.begin() + l.size() / 2, l.end()); pitch = max(2.0, 4 * l[l.size() / 2]);
        std::unordered_map<int64_t, array<int, 2>> cell; const double c = pitch; auto key = [&](V q) { return ((int64_t)std::floor(q.x / c) + (1 << 20)) << 42 | ((int64_t)std::floor(q.y / c) + (1 << 20)) << 21 | ((int64_t)std::floor(q.z / c) + (1 << 20)); };
        for (auto& q : jump) cell[key(q.at)][0]++;
        for (size_t h = 0; h < 3 * n; h++) if (k.twin[h] > (int)h && !k.skirt[h / 3]) { auto it = cell.find(key(k.mid(h))); if (it != cell.end()) it->second[1]++; }
        vector<SeamsSpot> dense; for (auto& q : jump) { auto& e = cell[key(q.at)]; if (e[0] < 6) continue; double part = (double)e[0] / max(1, e[1]); worst = max(worst, part); if (part >= 0.02) dense.push_back(q); }
        jump.swap(dense);
    }
    r.number("seams.size jumps, cell size m", pitch); r.number("seams.size jumps, worst share in a cell %", 100 * worst);
    r.number("seams.size jumps that crowd", (double)jump.size(), "%.0f");
    seamsTell(r, "seams.size.jump", jump, 0.75 * pitch, [&](const Cluster& c) { if (c.members.size() < 24 || seamsWide(c) < 2) return SeamsWord{}; vector<double> t; for (int i : c.members) t.push_back(jump[i].width); std::nth_element(t.begin(), t.begin() + t.size() / 2, t.end()); return SeamsWord{c.members.size() >= 200 && !k.sheet ? bad : small, seamsWide(c), say("%zu neighbours differ more than 6 times in size (half of them over %.0f times): coarse faces stand straight beside fine ones. Real detail does not stop at a line", c.members.size(), t[t.size() / 2])}; }, most);
}

struct SeamsPitch {
    struct Grid { double cell; int nx, nz; vector<float> half; }; double x0 = 0, z0 = 0, all = 0; vector<Grid> grid;
    explicit SeamsPitch(const World& w) {
        array<Stuff, 256> table = seamsTable(w); Box b; for (auto& f : w.f) b.add(w.p[f.a]); if (w.f.empty()) return; x0 = b.lo[0]; z0 = b.lo[2]; const double wide = max(b.hi[0] - x0, b.hi[2] - z0);
        vector<pair<V, float>> every; for (size_t i = 0; i < w.f.size(); i++) { if (table[w.kind[i]] == Stuff::skirt) continue; const Face& f = w.f[i]; int c = i % 3; every.push_back({w.mid(i), (float)len(w.p[f[c]] - w.p[f[(c + 1) % 3]])}); }
        auto mid = [](vector<float>& v) { std::nth_element(v.begin(), v.begin() + v.size() / 2, v.end()); return v[v.size() / 2]; };
        if (every.empty()) return; { vector<float> l; for (auto& q : every) l.push_back(q.second); all = mid(l); }
        for (double cell = 32; cell < wide * 2; cell *= 4) {
            Grid g{cell, (int)(wide / cell) + 1, (int)(wide / cell) + 1, {}}; vector<vector<float>> s((size_t)g.nx * g.nz); for (auto& q : every) s[at(g, q.first)].push_back(q.second);
            g.half.assign(s.size(), 0); for (size_t i = 0; i < s.size(); i++) if (s[i].size() >= 40) g.half[i] = mid(s[i]); grid.push_back(std::move(g));
        }
    }
    size_t at(const Grid& g, V q) const { return (size_t)clamp((q.z - z0) / g.cell, 0, g.nz - 1) * g.nx + (size_t)clamp((q.x - x0) / g.cell, 0, g.nx - 1); }
    double of(V q) const { for (auto& g : grid) if (float h = g.half[at(g, q)]) return h; return all; }
};

inline double seamsLeave(Report& r, const World& fine, const World& coarse, const string& name, const vector<float>& claims = {}) {
    SeamsPitch pitch(coarse); array<Stuff, 256> ft = seamsTable(fine), ct = seamsTable(coarse); const bool told = !claims.empty(); const double close = told ? *std::min_element(claims.begin(), claims.end()) : 0; r.number("seams.level " + name + " edge, half under m", pitch.all);
    auto side = [&](int i) { const Face& f = coarse.f[i]; return (len(coarse.p[f.b] - coarse.p[f.a]) + len(coarse.p[f.c] - coarse.p[f.b]) + len(coarse.p[f.a] - coarse.p[f.c])) / 3; };
    auto allowed = [&](V p, int face) { double e = pitch.of(p); return told ? 3 * (face < 0 ? close : claims[face]) + 0.05 : max(0.01, 0.5 * max(e, min(4 * e, face < 0 ? 0 : side(face)))); };
    auto test = [&](const World& from, const array<Stuff, 256>& a, const World& to, const array<Stuff, 256>& b, bool coarser) {
        double count = 0; for (size_t i = 0; i < from.f.size(); i++) if (a[from.kind[i]] != Stuff::skirt) { double e = max(0.05, pitch.of(from.mid(i)) * 0.5); count += 1 + from.area[i] / (e * e); } const double wider = max(1.0, std::sqrt(count / 4e6));
        return seamsGather<SeamsSpot>(from.f.size(), [&](size_t i, vector<SeamsSpot>& out) {
            if (a[from.kind[i]] == Stuff::skirt || !(from.area[i] > 1e-9)) return; const Face& f = from.f[i];
            seamsSprinkle(from.p[f.a], from.p[f.b], from.p[f.c], max(0.05, pitch.of(from.mid(i)) * 0.5) * wider, [&](V p, double share) {
                const double least = allowed(p, coarser ? (int)i : -1), reach = max(2.0, least * 8); V at; int hit = to.tree.closest(p, reach, at, [&](int q) { return b[to.kind[q]] != Stuff::skirt; }); double d = hit < 0 ? reach : len(at - p);
                if (d > 0.3 * least) out.push_back({p, share, d, coarser ? hit : (int)i, d > (coarser ? least : allowed(p, hit)) ? (coarser ? 1 : 2) : 0});
            });
        }, 1024);
    };
    vector<SeamsSpot> s = test(coarse, ct, fine, ft, true), t = test(fine, ft, coarse, ct, false); s.insert(s.end(), t.begin(), t.end()); double most = 0; for (auto& q : s) most = max(most, q.width);
    vector<SeamsSpot> far; double area = 0; for (auto& q : s) if (q.mark) { far.push_back(q); area += q.weight; if (told) far.back().face = -1; }
    r.number("seams.level " + name + " farthest m", most); r.number("seams.level " + name + " area too far off m2", area);
    auto seen = [&](const Cluster& c, double away) {
        int all = 0, open = 0; const size_t n = c.members.size(), stride = max<size_t>(1, n / 48);
        for (size_t m = 0; m < n; m += stride) { const SeamsSpot& q = far[c.members[m]]; const Tree& t = q.mark == 1 ? coarse.tree : fine.tree; bool free = false; for (int i = 0; i < 24 && !free; i++) { double y = 1 - (i + 0.5) / 12, w = std::sqrt(1 - y * y), a = 2.399963 * i; free = !t.blocked(q.at, {w * std::cos(a), y, w * std::sin(a)}, 0.02, away); } all++; open += free; }
        return open >= 0.1 * all;
    };
    seamsTell(r, "seams.level", far, max(1.0, 2 * pitch.all), [&](const Cluster& c) {
        double d = 0, extra = 0, gone = 0; for (int i : c.members) { d = max(d, far[i].width); (far[i].mark == 1 ? extra : gone) += far[i].weight; } V on; double limit = allowed(c.mid, coarse.tree.closest(far[c.members[0]].at, 50, on)), size = max(extra, gone);  if ((c.members.size() < 3 || size < 0.05) && d < 2 * limit) return SeamsWord{};
        string text = extra > gone ? say("%s has faces up to %.2f m off the fine surface, %.1f m2 of them, where the fine one has nothing", name.c_str(), d, extra) : say("%s has lost a part of the fine surface: %.1f m2 of it stands up to %.2f m clear", name.c_str(), gone, d);
        const double away = max(5.0, 1000 * (limit - 0.05) / 3); const bool hidden = told && !seen(c, away);
        return SeamsWord{hidden ? small : told && d > 3 * limit + 0.1 && size > 5 ? blocks : (d > 2 * limit && size > 0.5) || (size > 40 && !told) ? bad : small, max(d, seamsWide(c)), text + say(told ? " (allowed %.2f m, three times what the file claims when it picks the distance)" : " (allowed %.2f m, half an edge)", limit) + (hidden ? say("; it lies indoors or covered, hardly seen from the %.0f m where this level begins", away) : string(": the shape jumps as the view comes near. A real thing keeps its outline at every distance"))};
    }, 40, told ? "lead" : "?");
    return most;
}
inline void seamsInner(Report& r, const World& w, const string& name, int most = 40) {
    SeamsSkin k(w); k.build(); Report own; seamsEdges(own, k); std::stable_sort(own.list.begin(), own.list.end(), [](const Fault& a, const Fault& b) { return a.grade != b.grade ? a.grade > b.grade : a.size > b.size; }); int n = 0, all = 0;
    for (auto& f : own.list) { bool grave = f.check == "seams.open" || f.check == "seams.crack" || f.check == "seams.tee" || f.check == "seams.turned"; if (!grave) continue; all++; if (n++ < most) r.fault("seams.level", f.grade, f.at, f.size, name + ": " + f.what, "lead"); }
    r.number("seams.level " + name + " faults in its skin", all, "%.0f");
}

inline void seamsLevels(Job& j) {
    std::istringstream list(j.get("levels", string())); string path; int n = 0;
    while (std::getline(list, path, ',')) { if (path.empty()) continue; n++; World c; c.read(path); c.ready(); string name = say("level %d", n); if (c.f.empty()) { j.r.fault("seams.level", blocks, j.w.box.mid(), 0, name + " has no faces", "lead"); continue; } seamsInner(j.r, c, name); seamsLeave(j.r, j.w, c, name); }
}

struct SeamsTiles {
    struct Level { bool there = false; int points = 0, corners = 0; size_t vertices = 0, attributes = 0, indices = 0; int64_t glide = -1; vector<array<int, 3>> ranges; vector<pair<int, int>> rim; };
    struct Tile { V lo, hi; double step = 1; int64_t origin[3] = {}; int group = 0; vector<Level> level; };
    using Key = array<int64_t, 3>; using Pair = array<int64_t, 6>; using Name = array<int64_t, 12>;
    struct Edge { Name key; int sign, mark; V a, b, ga, gb; };
    string bytes, wrong; size_t base = 0; int version = 0, depth = 0; vector<Tile> tile; vector<double> errors; vector<string> kinds, pieces; Box box;

    template <class T> T get(size_t at) const { T v; memcpy(&v, bytes.data() + base + at, sizeof v); return v; }
    V spot(int t, size_t at) const { const Tile& q = tile[t]; return {(double)(get<int16_t>(at) + q.origin[0]) * q.step, (double)(get<int16_t>(at + 2) + q.origin[1]) * q.step, (double)(get<int16_t>(at + 4) + q.origin[2]) * q.step}; }
    V point(int t, int k, int v) const { return spot(t, tile[t].level[k].vertices + 8ull * v); }
    int near(int t, int k) const { for (int q = min(k, depth - 1); q >= 0; q--) if (tile[t].level[q].there) return q; for (int q = 0; q < depth; q++) if (tile[t].level[q].there) return q; return 0; }
    V goal(int t, int k, int v) const { const int q = near(t, k); const Level& l = tile[t].level[q]; return l.glide < 0 || near(t, k + 1) == q ? point(t, q, v) : spot(t, (size_t)l.glide + 8ull * v); }
    int corner(const Level& l, size_t i) const { return get<uint16_t>(l.indices + 2 * i); }
    int kind(const Level& l, int v) const { return get<uint8_t>((version == 2 ? l.vertices : l.attributes) + 8ull * v + 6); }
    static Key name(V q) { return {(int64_t)std::llround(q.x * 65536), (int64_t)std::llround(q.y * 65536), (int64_t)std::llround(q.z * 65536)}; }
    static Pair both(V at, V to) { Key a = name(at), b = name(to); return {a[0], a[1], a[2], b[0], b[1], b[2]}; }
    static Edge edge(V a, V b, V ga, V gb, int mark) { Pair x = both(a, ga), y = both(b, gb); const bool swap = y < x; Edge r{{}, x == y ? 0 : swap ? -1 : 1, mark, swap ? b : a, swap ? a : b, swap ? gb : ga, swap ? ga : gb}; for (int i = 0; i < 6; i++) { r.key[i] = swap ? y[i] : x[i]; r.key[6 + i] = swap ? x[i] : y[i]; } return r; }

    bool read(const string& path) {
        std::ifstream f(path, std::ios::binary | std::ios::ate); if (f) { bytes.resize((size_t)f.tellg()); f.seekg(0); f.read(&bytes[0], bytes.size()); }
        if (bytes.size() < 16 || bytes.compare(0, 7, "VFORM00") || (bytes[7] != '2' && bytes[7] != '3')) { wrong = "it does not start with VFORM002 or VFORM003"; return false; } version = bytes[7] - '0';
        uint32_t length; memcpy(&length, bytes.data() + 8, 4); base = (12ull + length + 15) / 16 * 16; if (base > bytes.size()) { wrong = "its index runs past the end"; return false; }
        Json i = Json::parse(bytes.substr(12, length)); const size_t room = bytes.size() - base; for (auto& e : i["errors"].items) errors.push_back(e.num); for (auto& e : i["kinds"].items) kinds.push_back(e.str); for (auto& e : i["pieces"].items) pieces.push_back(e.str); depth = (int)errors.size(); int group = 0;
        for (auto& g : i["groups"].items) { for (auto& q : g["tiles"].items) {
            Tile t; t.group = group; t.step = g["step"].num; for (int a = 0; a < 3; a++) { t.lo[a] = q["min"][(size_t)a].num; t.hi[a] = q["max"][(size_t)a].num; t.origin[a] = (int64_t)std::llround(q["origin"][(size_t)a].num); }
            box.add(t.lo); box.add(t.hi); int n = tile.size(); bool any = false;
            for (int k = 0; k < depth; k++) {
                const Json& l = q["levels"][(size_t)k]; Level v; if (l.kind == Json::dict) {
                    v.there = any = true; double points = l["vertexCount"].num, corners = l["indexCount"].num, vertices = l["vertices"].num, attributes = l["attributes"].num, indices = l["indices"].num; if (l["glide"]) v.glide = (int64_t)l["glide"].num;
                    if (points < 0 || corners < 0 || vertices < 0 || attributes < 0 || indices < 0 || vertices + 8 * points > room || attributes + 8 * points > room || indices + 2 * corners > room || (v.glide >= 0 && v.glide + 8 * points > room)) { wrong = say("tile %d level %d runs past the end of the file", n, k); return false; }
                    v.points = (int)points; v.corners = (int)corners; v.vertices = (size_t)vertices; v.attributes = (size_t)attributes; v.indices = (size_t)indices; for (auto& s : l["ranges"].items) v.ranges.push_back({(int)s[(size_t)0].num, (int)s[(size_t)1].num, (int)s[(size_t)2].num});
                    for (int c = 0; c < v.corners; c++) if (corner(v, c) >= v.points) { wrong = say("tile %d level %d names a missing point", n, k); return false; }
                }
                t.level.push_back(v);
            }
            if (!any) { wrong = say("tile %d has no level", n); return false; }
            tile.push_back(t);
        } group++; }
        if (tile.empty() || !depth) { wrong = "it holds no tiles"; return false; }
        each(tile.size(), [&](size_t t) { for (int k = 0; k < depth; k++) if (tile[t].level[k].there) rims((int)t, k); }, 1);
        return true;
    }
    void rims(int t, int k) {
        Level& l = tile[t].level[k]; vector<pair<Pair, int>> s(l.points); vector<int> one(l.points); for (int v = 0; v < l.points; v++) s[v] = {both(point(t, k, v), goal(t, k, v)), v}; std::sort(s.begin(), s.end());
        for (size_t i = 0; i < s.size(); i++) one[s[i].second] = i && s[i].first == s[i - 1].first ? one[s[i - 1].second] : s[i].second;
        struct E { int a, b, s; }; vector<E> e; e.reserve(l.corners); for (int i = 0; i + 2 < l.corners; i += 3) for (int q = 0; q < 3; q++) { int a = one[corner(l, i + q)], b = one[corner(l, i + (q + 1) % 3)]; if (a != b) e.push_back(a < b ? E{a, b, 1} : E{b, a, -1}); }
        std::sort(e.begin(), e.end(), [](const E& x, const E& y) { return x.a != y.a ? x.a < y.a : x.b < y.b; });
        for (size_t i = 0; i < e.size();) { size_t q = i; int sum = 0; while (q < e.size() && e[q].a == e[i].a && e[q].b == e[i].b) sum += e[q++].s; for (int c = 0; c < std::abs(sum); c++) l.rim.push_back(sum > 0 ? pair<int, int>{e[i].a, e[i].b} : pair<int, int>{e[i].b, e[i].a}); i = q; }
    }
    vector<Edge> rim(int t, int k, bool still) const { vector<Edge> out; const int q = near(t, k); for (auto& e : tile[t].level[q].rim) { V a = point(t, q, e.first), b = point(t, q, e.second); out.push_back(edge(a, b, still ? a : goal(t, k, e.first), still ? b : goal(t, k, e.second), t)); } return out; }
    vector<Edge> rim(int k, bool still) const { vector<Edge> out; for (int t = 0; t < (int)tile.size(); t++) { vector<Edge> v = rim(t, k, still); out.insert(out.end(), v.begin(), v.end()); } return out; }
    static void order(vector<Edge>& s) { std::sort(s.begin(), s.end(), [](const Edge& x, const Edge& y) { return x.key != y.key ? x.key < y.key : x.mark < y.mark; }); }
    static vector<Edge> left(vector<Edge>& s) { order(s); vector<Edge> out; for (size_t i = 0; i < s.size();) { size_t k = i; int sum = 0; while (k < s.size() && s[k].key == s[i].key) sum += s[k++].sign; for (size_t q = i; q < k && sum; q++) if ((s[q].sign > 0) == (sum > 0)) { out.push_back(s[q]); sum += sum > 0 ? -1 : 1; } i = k; } return out; }
    static double step(const vector<Edge>& s) { double most = 0; for (size_t i = 0; i < s.size() && i < 400; i++) for (V p : {s[i].a, s[i].b}) { double best = 1e30; for (size_t k = 0; k < s.size() && k < 400; k++) if (s[k].mark != s[i].mark) best = min(best, seamsOff(p, s[k].a, s[k].b)); if (best < 1e29) most = max(most, best); } return most; }
    double needs() const { double out = 1; for (auto& t : tile) for (int k = 0; k + 2 < depth; k++) if (t.level[k].there && t.level[k].glide >= 0 && errors[k + 1] > 0) { double room = 0.85 * errors[k + 2] / errors[k + 1] - 1.1; out = max(out, room > 0 ? len(t.hi - t.lo) / room / errors[k + 1] : 1e9); } return out; }
    vector<float> claims(int k) const { vector<float> out; for (int t = 0; t < (int)tile.size(); t++) { const int q = near(t, k); const Level& l = tile[t].level[q]; for (auto& g : l.ranges) for (int i = max(0, g[1]); i + 2 < g[1] + g[2] && i + 2 < l.corners; i += 3) out.push_back((float)errors[q]); } return out; }
    World world(int k) const {
        World w; for (size_t i = 0; i < kinds.size(); i++) { w.kindName[i] = kinds[i]; w.kindStuff[i] = stuffNamed(kinds[i]); } for (size_t i = 0; i < pieces.size(); i++) w.tagName[i] = pieces[i];
        for (int t = 0; t < (int)tile.size(); t++) { int q = near(t, k); const Level& l = tile[t].level[q]; int b = w.p.size(); for (int v = 0; v < l.points; v++) w.p.push_back(point(t, q, v)); for (auto& g : l.ranges) for (int i = max(0, g[1]); i + 2 < g[1] + g[2] && i + 2 < l.corners; i += 3) w.addFace(b + corner(l, i), b + corner(l, i + 1), b + corner(l, i + 2), kind(l, corner(l, i)), g[0]); }
        w.ready(); return w;
    }
};

inline void seamsStrays(Report& r, const SeamsTiles& f) {
    vector<SeamsSpot> outside; vector<int> first(f.depth + 1, 0); map<int, int> finest; for (int t = 0; t < (int)f.tile.size(); t++) { auto g = finest.insert({f.tile[t].group, f.near(t, 0)}).first; g->second = min(g->second, f.near(t, 0)); }
    int gaps = 0, numbered = 0; for (int t = 0; t < (int)f.tile.size(); t++) {
        const auto& q = f.tile[t]; const V mid = (q.lo + q.hi) * 0.5; for (int k = finest[q.group]; k < f.depth; k++) if (!q.level[k].there) { gaps++; r.fault("seams.level", blocks, mid, len(q.hi - q.lo), say("tile %d has no level %d in the file, but tiles of its size have it: the coarser level stands in, so its borders open and the place stays coarse however near the view comes", t, k), "lead"); }
        for (int k = 0; k < f.depth; k++) { const auto& l = q.level[k]; int odd = 0; for (int v = 0; v < l.points; v++) { V p = f.point(t, k, v), a = q.lo - p, b = p - q.hi; double d = max(max(a.x, max(a.y, a.z)), max(b.x, max(b.y, b.z))); if (d > 2e-3) outside.push_back({p, 1, d, -1, t}); odd += f.version == 3 && f.get<uint16_t>(l.vertices + 8ull * v + 6) != t * f.depth + k; } if (odd && numbered++ < 5) r.fault("seams.level", blocks, mid, len(q.hi - q.lo), say("%d of %d points of tile %d level %d carry the number of another tile: they will be drawn in a wrong place", odd, l.points, t, k), "lead"); }
    }
    r.number("seams.level tiles with a level missing", gaps, "%.0f"); r.number("seams.level tiles with wrong numbers", numbered, "%.0f");
    seamsTell(r, "seams.level", outside, 4.0, [&](const Cluster& c) { double d = 0; for (int i : c.members) d = max(d, outside[i].width); return SeamsWord{bad, max(d, seamsWide(c)), say("%zu points stand up to %.2f m outside the box of tile %d: the game picks its level by that box, so it can open a crack", c.members.size(), d, outside[c.members[0]].mark)}; }, 40, "lead");
}

struct SeamsBorders {
    using Edge = SeamsTiles::Edge; using Name = SeamsTiles::Name; struct Border { V at; double length = 0, step = 0; int tile = 0, level = 0, edges = 0; };
    const SeamsTiles& f; vector<Border> broken; std::set<pair<int, int>> met; size_t tried = 0; vector<Name> open; vector<SeamsSpot> torn;
    explicit SeamsBorders(const SeamsTiles& t) : f(t) { open = rest(0); }
    static bool in(const vector<Name>& s, const Name& n) { return std::binary_search(s.begin(), s.end(), n); }
    vector<Name> rest(int k) {
        vector<Edge> s = f.rim(k, true); vector<Name> out; for (auto& e : SeamsTiles::left(s)) out.push_back(e.key);
        for (size_t i = 0, e; i < s.size(); i = e) for (e = i + 1; e < s.size() && s[e].key == s[i].key; e++) if (s[e].mark != s[e - 1].mark) met.insert({s[e - 1].mark, s[e].mark});
        return out;
    }
    void pass(int k) {
        vector<Name> after = rest(k + 1), gone; vector<Edge> s = f.rim(k, false), apart; torn.clear();
        for (auto& e : SeamsTiles::left(s)) if (in(open, SeamsTiles::edge(e.a, e.b, e.a, e.b, 0).key)) gone.push_back(SeamsTiles::edge(e.ga, e.gb, e.ga, e.gb, 0).key); else apart.push_back(e);
        std::sort(gone.begin(), gone.end()); auto home = [](const Edge& e) { auto a = SeamsTiles::name(e.a), b = SeamsTiles::name(e.b); return array<int64_t, 6>{a[0], a[1], a[2], b[0], b[1], b[2]}; }; std::sort(apart.begin(), apart.end(), [&](const Edge& x, const Edge& y) { return home(x) < home(y); });
        for (size_t i = 0, e; i < apart.size(); i = e) { double d = 0; for (e = i; e < apart.size() && home(apart[e]) == home(apart[i]); e++) d = max(d, max(len(apart[e].ga - apart[i].ga), len(apart[e].gb - apart[i].gb))); torn.push_back({(apart[i].a + apart[i].b) * 0.5, max(1e-6, len(apart[i].a - apart[i].b)), d, -1, k}); }
        std::mutex door; for (auto& m : met) tried += (f.near(m.first, k) != f.near(m.first, k + 1)) + (f.near(m.second, k) != f.near(m.second, k + 1));
        each(f.tile.size(), [&](size_t t) {
            if (f.near(t, k) == f.near(t, k + 1)) return; vector<Edge> mix; for (auto& e : f.rim(t, k, false)) mix.push_back(e.sign > 0 ? SeamsTiles::edge(e.ga, e.gb, e.ga, e.gb, 0) : SeamsTiles::edge(e.gb, e.ga, e.gb, e.ga, 0)); for (auto& e : f.rim(t, k + 1, true)) mix.push_back(e.sign > 0 ? SeamsTiles::edge(e.b, e.a, e.b, e.a, 1) : SeamsTiles::edge(e.a, e.b, e.a, e.b, 1));
            vector<Edge> bare; for (auto& e : SeamsTiles::left(mix)) if (!in(after, e.key) && !in(gone, e.key)) bare.push_back(e); if (bare.empty()) return;
            Border w; w.tile = t; w.level = k; w.edges = bare.size(); w.step = SeamsTiles::step(bare); double top = -1; for (auto& e : bare) { double l = len(e.a - e.b); w.length += l; if (l > top) { top = l; w.at = (e.a + e.b) * 0.5; } } std::lock_guard<std::mutex> hold(door); broken.push_back(w);
        }, 1);
        open.swap(after);
    }
    void tell(Report& r, int k) const {
        double sum = 0; for (auto& t : torn) sum += t.weight; r.number(say("seams.level %d edges that glide apart", k), (double)torn.size(), "%.0f"); r.number(say("seams.level %d length that glides apart m", k), sum);
        seamsTell(r, "seams.level", torn, 2.0, [&](const Cluster& c) { double d = 0; for (int i : c.members) d = max(d, torn[i].width); return SeamsWord{d >= 0.05 && c.weight >= 0.3 ? blocks : d >= 0.01 ? bad : small, max(d, seamsWide(c)), say("%zu shared edge%s, %.1f m, glide to different places on the way from level %d to %d, up to %.2f m apart: a crack opens there as the view moves away. Both sides must name the same place", c.members.size(), c.members.size() == 1 ? "" : "s", c.weight, k, k + 1, d)}; }, 40, "lead");
    }
    void end(Report& r) {
        std::stable_sort(broken.begin(), broken.end(), [](const Border& x, const Border& y) { return x.step * x.length != y.step * y.length ? x.step * x.length > y.step * y.length : x.tile != y.tile ? x.tile < y.tile : x.level < y.level; });
        for (size_t i = 0; i < broken.size() && i < 40; i++) { auto& w = broken[i]; r.fault("seams.level", w.step >= 0.05 && w.length > 1 ? blocks : w.step >= 0.01 ? bad : small, w.at, max(0.1, w.length / 2), say("tile %d at level %d does not meet its neighbours at level %d: %d open edges, %.1f m long, with a step up to %.2f m. The ground must be one skin at every distance", w.tile, w.level, w.level + 1, w.edges, w.length / 2, w.step), "lead"); }
        r.number("seams.level borders", (double)met.size(), "%.0f"); r.number("seams.level borders tried at mixed levels", (double)tried, "%.0f"); r.number("seams.level tiles that open beside a coarser one", (double)broken.size(), "%.0f");
    }
};

inline void seamsLost(Report& r, const SeamsTiles& f, int k, const World& next) {
    vector<SeamsTiles::Key> known; known.reserve(next.p.size()); for (V q : next.p) known.push_back(SeamsTiles::name(q)); std::sort(known.begin(), known.end());
    vector<SeamsSpot> lost = seamsGather<SeamsSpot>(f.tile.size(), [&](size_t t, vector<SeamsSpot>& out) { int m = f.near(t, k); if (f.near(t, k + 1) == m) return; for (int v = 0; v < f.tile[t].level[m].points; v++) { V to = f.goal(t, k, v), q; if (!std::binary_search(known.begin(), known.end(), SeamsTiles::name(to))) out.push_back({f.point(t, m, v), 1, next.tree.closest(to, 5, q) < 0 ? 5 : len(q - to), -1, (int)t}); } }, 1);
    r.number(say("seams.level %d points that glide past the next level", k), (double)lost.size(), "%.0f");
    seamsTell(r, "seams.level", lost, 2.0, [&](const Cluster& c) { double d = 0; for (int i : c.members) d = max(d, lost[i].width); return SeamsWord{d > 0.5 * f.errors[k + 1] ? bad : small, max(d, seamsWide(c)), say("%zu point%s of level %d glide to a place that is no point of level %d, up to %.2f m off its surface: the shape jumps when the tile changes level", c.members.size(), c.members.size() == 1 ? "" : "s", k, k + 1, d)}; }, 40, "lead");
}

inline void seamsForm(Job& j) {
    string path = j.get("form", string()), dump = j.get("dump", string()); if (path.empty()) return;
    Report& r = j.r; SeamsTiles f; if (!f.read(path)) { r.fault("seams.level", blocks, j.w.box.mid(), 0, "the tile file cannot be used: " + f.wrong, "lead"); return; }
    const double needs = f.needs(); r.number("seams.level tiles", (double)f.tile.size(), "%.0f"); r.number("seams.level depth", f.depth, "%.0f"); r.number("seams.level scale the tiles need", needs);
    if (needs > 1180) r.fault("seams.level", needs > 1900 ? blocks : bad, f.box.mid(), needs, say("the tiles are too large for their errors: borders only fit from a picture scale of %.0f up, and the game goes down to 1180 when it is short of time. Make tiles smaller or let the errors grow faster", needs), "lead");
    seamsStrays(r, f); SeamsBorders borders(f); World fine = f.world(0); if (!dump.empty()) fine.save(dump + "/level-0.vmsh"); seamsInner(r, fine, "tiles at level 0", 20);
    V a = fine.box.span(), b = j.w.box.span(); if (len(fine.box.mid() - j.w.box.mid()) < 0.05 * len(b) && len(a - b) < 0.1 * len(b)) seamsLeave(r, j.w, fine, "tiles at level 0", f.claims(0));
    for (int k = 1; k < f.depth; k++) { World c = f.world(k); if (!dump.empty()) c.save(dump + say("/level-%d.vmsh", k)); string name = say("tiles at level %d", k); borders.pass(k - 1); borders.tell(r, k - 1); seamsLost(r, f, k - 1, c); seamsInner(r, c, name, 20); seamsLeave(r, fine, c, name, f.claims(k)); r.number("seams.level " + name + " farthest m the file claims", f.errors[k]); }
    borders.end(r);
}

inline void seamsRun(Job& j) {
    World& w = j.w; Report& r = j.r; if (w.f.empty()) { r.text("seams", "the mesh has no faces"); return; }
    double t = clockNow(); auto lap = [&](const char* what) { double now = clockNow(); if (j.get("time", 0)) r.number(string("seams time ") + what, now - t, "%.1f"); t = now; };
    SeamsSkin k(w); k.build(); r.number("seams faces", (double)w.f.size(), "%.0f"); r.number("seams points", k.points, "%.0f"); r.number("seams points kept more than once", (double)(w.p.size() - k.points), "%.0f"); r.number("seams edges", (double)k.edges, "%.0f"); lap("join");
    seamsEdges(r, k); lap("edges"); vector<uint8_t> hollow = seamsBodies(r, k); lap("bodies"); seamsNeedles(r, k); lap("needles"); seamsNear(r, k, hollow); lap("near"); seamsSizes(j, k); lap("sizes");
    seamsLevels(j); lap("levels"); seamsForm(j); lap("tiles");
}

inline int seamsMark() { static const int m = (int)((uint64_t)(clockNow() * 1e6) % 1000000007); return m; }
inline void seamsNames(World& w) { static const char* n[] = {"turf", "cliff", "wall_face", "timber"}; for (int i = 0; i < 4; i++) { w.kindName[i] = n[i]; w.kindStuff[i] = stuffNamed(n[i]); } w.kindName[255] = "underside"; w.kindStuff[255] = Stuff::skirt; }
struct SeamsFrame { V at; double turn = 0, tilt = 0, size = 1; bool mirror = false; V operator()(V q) const { q = placed(Frame{{0, 0, 0}, turn, tilt, size}, q); if (mirror) q.x = -q.x; return q + at; } };
inline vector<double> seamsLine(double a, double b, double step) { int n = max(1, (int)std::lround((b - a) / step)); vector<double> v; for (int i = 0; i <= n; i++) v.push_back(a + (b - a) * i / n); return v; }
inline void seamsCarve(World& w, const vector<double>& x, const vector<double>& y, const vector<double>& z, const SeamsFrame& f, int kind, const function<bool(V)>& solid) {
    int nx = x.size() - 1, ny = y.size() - 1, nz = z.size() - 1; map<array<int, 3>, int> name; auto full = [&](int i, int j, int k) { return i >= 0 && j >= 0 && k >= 0 && i < nx && j < ny && k < nz && solid(V{(x[i] + x[i + 1]) / 2, (y[j] + y[j + 1]) / 2, (z[k] + z[k + 1]) / 2}); };
    auto point = [&](int i, int j, int k) { auto [it, fresh] = name.insert({{i, j, k}, 0}); if (fresh) it->second = w.addPoint(f(V{x[i], y[j], z[k]})); return it->second; };
    auto quad = [&](int a, int b, int c, int d, bool turn) { if (turn != f.mirror) { w.addFace(a, c, b, kind, 1); w.addFace(a, d, c, kind, 1); } else { w.addFace(a, b, c, kind, 1); w.addFace(a, c, d, kind, 1); } };
    for (int k = 0; k < nz; k++) for (int j = 0; j < ny; j++) for (int i = 0; i < nx; i++) {
        if (!full(i, j, k)) continue;
        for (int s = 0; s < 2; s++) {
            if (!full(i + (s ? 1 : -1), j, k)) quad(point(i + s, j, k), point(i + s, j + 1, k), point(i + s, j + 1, k + 1), point(i + s, j, k + 1), !s);
            if (!full(i, j + (s ? 1 : -1), k)) quad(point(i, j + s, k), point(i, j + s, k + 1), point(i + 1, j + s, k + 1), point(i + 1, j + s, k), !s);
            if (!full(i, j, k + (s ? 1 : -1))) quad(point(i, j, k + s), point(i + 1, j, k + s), point(i + 1, j + 1, k + s), point(i, j + 1, k + s), !s);
        }
    }
}
inline void seamsBlock(World& w, const SeamsFrame& f, V size, double step, int kind = 2, const function<bool(V)>& solid = [](V) { return true; }) { seamsCarve(w, seamsLine(0, size.x, step), seamsLine(0, size.y, step), seamsLine(0, size.z, step), f, kind, solid); }
inline void seamsUnder(World& w) {
    std::set<pair<int, int>> e; for (auto& f : w.f) for (int k = 0; k < 3; k++) e.insert({f[k], f[(k + 1) % 3]}); Box b; for (auto& q : w.p) b.add(q); int low = w.addPoint({b.mid().x, b.lo[1] - 40, b.mid().z});
    for (auto& [a, c] : e) if (!e.count({c, a})) w.addFace(c, a, low, 255, 0);
}
inline int seamsNearest(const World& w, V q) { int best = 0; double d = 1e30; for (size_t i = 0; i < w.f.size(); i++) { double e = len(w.mid(i) - q); if (e < d) { d = e; best = i; } } return best; }
inline void seamsDrop(World& w, int f) { w.f.erase(w.f.begin() + f); w.kind.erase(w.kind.begin() + f); w.tag.erase(w.tag.begin() + f); }
struct SeamsTrial {
    World w; Report r; map<string, string> opt; void run() { w.ready(); Job j{w, r, {}, opt, "/tmp"}; seamsRun(j); }
    bool only(const vector<string>& kinds) const { bool ok = true; for (auto& f : r.list) { bool known = false; for (auto& k : kinds) known |= f.check.rfind(k, 0) == 0; if (!known) { fprintf(stderr, "       not wanted: %s (%.2f %.2f %.2f) %s\n", f.check.c_str(), f.at.x, f.at.y, f.at.z, f.what.c_str()); ok = false; } } return ok; }
    double number(const string& n) const { for (auto& [k, v] : r.numbers) if (k == n) return atof(v.c_str()); return -1; }
};

struct SeamsPack {
    int grid = 2, version = 2; vector<int> steps = {16, 8, 4}; double span = 32, unit = 1.0 / 256; function<double(double, double)> ground; string plant;
    void write(const string& path) const {
        string block, tiles; auto pad = [&] { while (block.size() % 16) block.push_back(0); }; auto put = [&](auto v) { block.append((const char*)&v, sizeof v); }; int number = 0;
        for (int tz = 0; tz < grid; tz++) for (int tx = 0; tx < grid; tx++, number++) {
            double ox = tx * span - span, oz = tz * span - span; int64_t o[3] = {(int64_t)((ox + span / 2) / unit), 0, (int64_t)((oz + span / 2) / unit)}; const bool here = tx == 1 && tz == 0, body = plant == "touch" && here;
            auto place = [&](V q, uint16_t last) { for (int a = 0; a < 3; a++) put((int16_t)(std::llround(q[a] / unit) - o[a])); put(last); };
            auto at = [&](int k, int i, int j) { double x = ox + span * i / steps[k], z = oz + span * j / steps[k]; return V{x, ground(x, z) + k * 0.21 + (plant == "hump" && here && k == 1 && i == 4 && j == 4 ? 9 : 0), z}; };
            auto loose = [&](int k, int i) { const double side = i < 4 ? 1 : -1; V q[4] = {{8, 25, -20}, {8, 25, -18}, {8 + side, 24.5, -19}, {8 + side, 25.5, -19}}; return q[i % 4] + V{side * 0.5 * k, 0, 0}; };
            string levels;
            for (int k = 0; k < (int)steps.size(); k++) {
                if (plant == "lone" && here && k < 1) { levels += "null"; continue; }
                int n = steps[k], w = n + 1, points = w * w + (body ? 8 : 0); uint16_t last = version == 2 ? 4 : number * steps.size() + k + (plant == "number" && here && k == 1); pad(); size_t vertices = block.size(); for (int j = 0; j <= n; j++) for (int i = 0; i <= n; i++) place(at(k, i, j), last); for (int i = 0; i < points - w * w; i++) place(loose(k, i), last);
                pad(); size_t attributes = block.size(); for (int i = 0; i < points; i++) put((uint64_t)(version == 2 ? 0x7F00ull : 0x0004000000007F00ull));
                pad(); size_t indices = block.size(); int count = 0; auto face = [&](int a, int b, int c) { for (int v : {a, b, c}) { put((uint16_t)v); count++; } }; for (int j = 0; j < n; j++) for (int i = 0; i < n; i++) { if (plant == "hole" && here && k == 1 && i == 3 && j == 3) continue; int a = j * w + i; face(a, a + w, a + w + 1); face(a, a + w + 1, a + 1); }
                if (body) for (int one : {0, 4}) for (auto q : {array<int, 3>{0, 1, 2}, {1, 0, 3}, {0, 2, 3}, {2, 1, 3}}) face(w * w + one + q[0], w * w + one + q[one ? 2 : 1], w * w + one + q[one ? 1 : 2]);
                pad(); size_t glide = block.size(); const bool end = k + 1 == (int)steps.size();
                if (!end) { for (int j = 0; j <= n; j++) for (int i = 0; i <= n; i++) { V to = at(k + 1, (i + 1) / 2, (j + 1) / 2); if (here && k == 0) { if (plant == "step" && i == 0 && j == 8) to.y += 0.6; if (plant == "still" && i == 0 && j == 5) to = at(k, i, j); if (plant == "corner" && i == 0 && j == n) to.y += 0.4; if (plant == "lost" && i == 6 && j == 6) to.y += 1.5; } if (plant == "both" && k == 0 && ox + span * i / n == 0 && oz + span * j / n == -16) to.y += 0.6; place(to, 0); } for (int i = 0; i < points - w * w; i++) place(loose(k + 1, i), 0); }
                levels += say("%s{\"level\":%d,\"vertexCount\":%d,\"indexCount\":%d,\"vertices\":%zu,\"attributes\":%zu,\"indices\":%zu,\"ranges\":[[0,0,%d]]", k ? "," : "", k, points, count, vertices, attributes, indices, count) + (end ? "}" : say(",\"glide\":%zu}", glide));
            }
            tiles += say("%s{\"min\":[%g,-30,%g],\"max\":[%g,30,%g],\"origin\":[%lld,0,%lld],\"levels\":[", tiles.empty() ? "" : ",", ox, oz, ox + span, oz + span, (long long)o[0], (long long)o[2]) + levels + "]}";
        }
        string index = "{\"kinds\":[\"cliff\",\"broken\",\"scree\",\"soil\",\"turf\"],\"pieces\":[\"\"],\"errors\":[0.05,1.2,2.6],\"groups\":[{\"step\":0.00390625,\"tiles\":[" + tiles + "]}]}"; uint32_t length = index.size(); std::ofstream f(path, std::ios::binary); string head = version == 2 ? "VFORM002" : "VFORM003"; head.append((const char*)&length, 4); head += index; while (head.size() % 16) head.push_back(0); if (plant == "cut") block.resize(block.size() / 2); f << head << block;
    }
};

inline bool seamsTest() {
    Exam e("seams"); const vector<pair<string, SeamsFrame>> frames = {{"plain", {{0, 0, 0}}}, {"tilted far out", {{243.7, 31.2, -251.9}, 0.7, 0.5, 1}}, {"mirrored", {{-249.3, 12.8, 247.1}, 2.1, -0.3, 1, true}}};
    auto spot = [](const SeamsFrame& f, V q) { return f(q); }; const V size{4, 3, 2};
    for (auto& [name, f] : frames) {
        const char* n = name.c_str(); auto trial = [&](const function<void(World&)>& make) { auto t = std::make_unique<SeamsTrial>(); seamsNames(t->w); make(t->w); t->run(); return t; };
        auto expect = [&](const SeamsTrial& t, const string& kind, V q, double reach, const vector<string>& with, const string& what) { bool there = t.r.found(kind, q, reach), alone = t.only(with); if (!there) for (auto& g : t.r.list) fprintf(stderr, "       has: %s (%.2f %.2f %.2f) %s\n", g.check.c_str(), g.at.x, g.at.y, g.at.z, g.what.c_str()); e.expect(there && alone, say("%s: %s", n, what.c_str())); };
        auto clean = [&](const SeamsTrial& t, const string& what) { e.expect(t.only({}), say("%s: clean, %s", n, what.c_str())); };
        clean(*trial([&](World& w) { seamsBlock(w, f, size, 0.5); seamsBlock(w, SeamsFrame{f.at + V{9, 0, 0}, f.turn, f.tilt, 1, f.mirror}, {3, 3, 3}, 0.5, 2, [](V q) { return !(q.y > 0.5 && q.y < 2.5 && q.x > 0.5 && q.x < 2.5 && q.z > 0.5); }); }), "a block, and a room with an open side");
        expect(*trial([&](World& w) { seamsBlock(w, f, size, 0.5); seamsDrop(w, seamsNearest(w, f({2.1, 3, 1.1}))); }), "seams.open", spot(f, {2.1, 3, 1.1}), 0.5, {"seams.open"}, "one face missing");
        expect(*trial([&](World& w) { SeamsFrame g = f; g.size = 0.05; seamsBlock(w, g, size, 0.5); seamsDrop(w, seamsNearest(w, g({2.1, 3, 1.1}))); seamsBlock(w, SeamsFrame{f.at + V{9, 0, 0}, f.turn, f.tilt, 1, f.mirror}, size, 0.5); }), "seams.open", f({0.105, 0.15, 0.055}), 0.05, {"seams.open", "seams.crack", "seams.thin"}, "a tiny body with a hole of 2 cm");
        expect(*trial([&](World& w) { seamsBlock(w, f, size, 0.5); int q = seamsNearest(w, f({2.1, 3, 1.1})); std::swap(w.f[q].b, w.f[q].c); q = seamsNearest(w, f({2.4, 3, 1.4})); std::swap(w.f[q].b, w.f[q].c); }), "seams.turned", spot(f, {2.2, 3, 1.2}), 0.6, {"seams.turned"}, "two faces turned round");
        expect(*trial([&](World& w) { seamsBlock(w, f, size, 0.5); for (auto& q : w.f) std::swap(q.b, q.c); seamsBlock(w, SeamsFrame{f.at + V{9, 0, 0}, f.turn, f.tilt, 1, f.mirror}, size, 0.5); }), "seams.turned", spot(f, {2, 1.5, 1}), 3, {"seams.turned"}, "a whole block inside out");
        expect(*trial([&](World& w) { seamsBlock(w, f, size, 0.5); Face q = w.f[seamsNearest(w, f({2.1, 3, 1.1}))]; w.addFace(q.b, q.c, q.a, 2, 1); }), "seams.double", spot(f, {2.1, 3, 1.1}), 0.5, {"seams.double"}, "one face there twice");
        expect(*trial([&](World& w) { seamsBlock(w, f, size, 0.5); int a = w.addPoint(f({6, 0, 0})), b = w.addPoint(f({7, 0, 0})), c = w.addPoint(f({7, 1, 0})), d = w.addPoint(f({6, 1, 0})); w.addFace(a, b, c, 2); w.addFace(a, c, d, 2); w.addFace(a, c, b, 2); w.addFace(a, d, c, 2); }), "seams.double", spot(f, {6.5, 0.5, 0}), 0.5, {"seams.double"}, "a card with two faces and no thickness");
        expect(*trial([&](World& w) { seamsBlock(w, f, {1, 1, 1}, 0.5); SeamsFrame g = f; g.at = f({1, 0, 0}); seamsBlock(w, g, {1, 1, 1}, 0.5); }), "seams.double", spot(f, {1, 0.5, 0.5}), 0.5, {"seams.double"}, "two blocks with the wall between them left in");
        clean(*trial([&](World& w) { seamsBlock(w, f, {3, 3, 3}, 0.5, 2, [](V) { return true; }); World c; seamsNames(c); seamsBlock(c, f, {3, 3, 3}, 0.5, 2, [](V q) { return q.x < 1.5 || q.y > 1; }); w = c; }), "a block with an overhang");
        expect(*trial([&](World& w) { seamsBlock(w, f, {3, 3, 3}, 0.5, 2, [](V q) { bool a = q.x > 0.5 && q.x < 1.5 && q.y > 0.5 && q.y < 1.5 && q.z > 0.5 && q.z < 2.5, b = q.x > 1.5 && q.x < 2.5 && q.y > 1.5 && q.y < 2.5 && q.z > 0.5 && q.z < 2.5; return !a && !b; }); }), "seams.void", f({1, 1, 1.5}), 1.2, {"seams.void", "seams.many"}, "two hollows that share one edge");
        expect(*trial([&](World& w) { seamsBlock(w, f, {1, 1, 1}, 0.25); SeamsFrame g = f; g.at = f({1, 0, 0}); seamsBlock(w, g, {1, 1, 1}, 0.2); }), "seams.gap", spot(f, {1, 0.5, 0.5}), 0.5, {"seams.gap", "seams.many", "seams.pinch"}, "two blocks that touch but are not joined");
        expect(*trial([&](World& w) { seamsBlock(w, f, {2, 2, 2}, 0.5, 2, [](V q) { return (q.x < 1) == (q.y < 1) && q.z < 1.5; }); }), "seams.many", spot(f, {1, 1, 0.75}), 0.6, {"seams.many"}, "two bodies on one edge");
        expect(*trial([&](World& w) { seamsBlock(w, f, size, 0.5); Face q = w.f[seamsNearest(w, f({2.1, 3, 1.1}))]; w.addFace(q.a, q.b, w.addPoint(f({2.1, 3.8, 1.1})), 2, 1); }), "seams.many", spot(f, {2.1, 3, 1.1}), 0.6, {"seams.many", "seams.open"}, "a fin on the skin");
        expect(*trial([&](World& w) { seamsBlock(w, f, {2, 2, 2}, 0.5, 2, [](V q) { return (q.x < 1) == (q.y < 1) && (q.x < 1) == (q.z < 1); }); }), "seams.pinch", spot(f, {1, 1, 1}), 0.1, {"seams.pinch"}, "two blocks touching at a corner");
        expect(*trial([&](World& w) { vector<double> x = seamsLine(0, 4, 0.5); x.insert(x.begin() + 4, 1.501); seamsCarve(w, x, seamsLine(0, 3, 0.5), seamsLine(0, 2, 0.5), f, 2, [](V) { return true; }); }), "seams.needle", spot(f, {1.5, 1.5, 1}), 2, {"seams.needle", "seams.size"}, "a ring of slivers 1 mm wide");
        expect(*trial([&](World& w) { seamsBlock(w, f, size, 0.5); int q = seamsNearest(w, f({2.1, 3, 1.1})); for (int i = 0; i < 14; i++) w.addFace(w.f[q].a, w.f[q].b, w.f[q].b, 2, 1); }), "seams.needle", spot(f, {2.1, 3, 1.1}), 0.6, {"seams.needle"}, "faces with no area");
        auto hollow = [&](double a, double b, double door) { return [=](World& w) { seamsBlock(w, f, {3, 3, 3}, 0.25, 2, [=](V q) { return !(q.x > a && q.x < b && q.y > a && q.y < b && q.z > a && q.z < (door > 0 ? 9 : b)); }); }; };
        expect(*trial(hollow(1, 2, 0)), "seams.void", spot(f, {1.5, 1.5, 1.5}), 0.9, {"seams.void"}, "a hollow of 1 m3 in a wall");
        clean(*trial(hollow(1, 2, 1)), "the same hollow with a way in"); { auto t = trial(hollow(1, 1.25, 0)); e.expect(t->only({}) && t->number("seams.void under 0.02 m3") == 1, say("%s: a hollow of 0.016 m3 is counted, not reported", n)); }
        auto pair = [&](double apart, int kind, double thick) { return [=](World& w) { seamsBlock(w, f, {2, 2, thick}, 0.25, kind); SeamsFrame g = f; g.at = f({0.1, 0.1, thick + apart}); seamsBlock(w, g, {2, 2, thick}, 0.2, kind); }; };
        expect(*trial(pair(0.03, 2, 0.5)), "seams.gap", spot(f, {1, 1, 0.5}), 0.6, {"seams.gap"}, "two walls 3 cm apart"); clean(*trial(pair(0.055, 2, 0.5)), "two walls 5.5 cm apart");
        { auto t = trial([&](World& w) { seamsCarve(w, {0, 0.5, 1, 1.02, 1.5, 2}, {0, 0.5, 1, 1.02, 1.5, 2}, {0, 0.5, 0.96, 1}, f, 2, [](V q) { return !(q.z > 0.96 && ((q.x > 1 && q.x < 1.02) || (q.y > 1 && q.y < 1.02))); }); }); e.expect(!t->r.count("seams.gap") && !t->r.count("seams.thin"), say("%s: clean, mortar joints 2 cm wide and 4 cm deep", n)); }
        expect(*trial([&](World& w) { seamsBlock(w, f, {6, 6, 1}, 6); SeamsFrame g = f; g.at = f({4, 4, 1.03}); seamsBlock(w, g, {1, 1, 1}, 1); }), "seams.gap", spot(f, {4.5, 4.5, 1}), 0.6, {"seams.gap", "seams.size"}, "a small block 3 cm off a wall of two large faces");
        expect(*trial([&](World& w) { seamsBlock(w, f, {2, 1, 2}, 0.5); SeamsFrame g = f; g.at = f({0.1, 1, 1}); g.tilt += 2e-4; seamsCarve(w, seamsLine(0, 1.8, 0.45), seamsLine(0, 1, 0.5), seamsLine(-0.9, 0.9, 0.45), g, 2, [](V) { return true; }); }), "seams.gap", spot(f, {1, 1, 1}), 0.6, {"seams.gap", "seams.pinch"}, "two blocks whose touching faces cross by a hair");
        auto plate = [&](double thick, int kind) { return [=](World& w) { seamsBlock(w, f, {2, 2, thick}, 0.25, kind); }; };
        expect(*trial(plate(0.04, 2)), "seams.thin", spot(f, {1, 1, 0}), 0.6, {"seams.thin"}, "stone 4 cm thick"); expect(*trial(plate(0.02, 3)), "seams.thin", spot(f, {1, 1, 0}), 0.6, {"seams.thin"}, "timber 2 cm thick");
        clean(*trial(plate(0.04, 3)), "timber 4 cm thick"); clean(*trial(plate(0.07, 2)), "stone 7 cm thick");
        expect(*trial([&](World& w) { seamsBlock(w, f, {12, 6, 3}, 3); }), "seams.size", spot(f, {6, 3, 1.5}), 7, {"seams.size"}, "a wall of 3 m faces");
        expect(*trial([&](World& w) { vector<double> x = seamsLine(0, 4, 0.2); for (double q : {5.4, 6.8, 8.2}) x.push_back(q); seamsCarve(w, x, seamsLine(0, 4, 0.2), seamsLine(0, 2, 0.2), f, 2, [](V) { return true; }); }), "seams.size.jump", spot(f, {4, 2, 1}), 3, {"seams.size.jump"}, "fine faces that end at a line");
    }
    { SeamsTrial t; seamsNames(t.w); seamsBlock(t.w, SeamsFrame{{-30, 0, 200}}, {60, 6, 3}, 3); t.run(); e.expect(t.r.count("seams.size") >= 3 && t.r.found("seams.size", {-24, 3, 201}, 9) && t.r.found("seams.size", {24, 3, 201}, 9) && t.only({"seams.size"}), "a wall of 60 m is told in several places, each within 20 m"); }
    { SeamsTrial t; seamsNames(t.w); t.opt["raw"] = "1"; seamsBlock(t.w, SeamsFrame{{0, 0, 0}}, {60, 6, 3}, 3); t.run(); e.expect(t.only({}) && t.number("seams.size long faces near the castle") > 0, "raw=1 counts large faces and lists none"); }
    { SeamsTrial t; seamsNames(t.w); vector<double> x = seamsLine(-4, 4, 0.5); for (double q : {0.03, 0.05, 0.09}) x.push_back(q); std::sort(x.begin(), x.end()); for (int k = 0; k <= 16; k++) for (double q : x) t.w.addPoint({q, q > 0.04 && q < 0.06 ? 3.0 : 0.1 * q, -4 + k * 0.5}); int n = x.size(); for (int k = 0; k < 16; k++) for (int i = 0; i + 1 < n; i++) { int a = k * n + i; t.w.addFace(a, a + n, a + 1, 1); t.w.addFace(a + 1, a + n, a + n + 1, 1); } t.run(); e.expect(!t.r.count("seams.gap") && !t.r.count("seams.thin") && t.number("seams.thin area m2") + t.number("seams.gap area m2") > 1, "clean, a height sheet with one narrow upright fold: counted, not listed"); }
    auto wavy = [](double x, double z) { return 0.6 * std::sin(x * 0.3) + 0.4 * std::cos(z * 0.23 + x * 0.1); };
    for (V o : {V{0, 0, 0}, V{236.4, 0, -248.7}}) {
        auto trial = [&](const function<void(World&)>& make, bool names = true) { auto t = std::make_unique<SeamsTrial>(); if (names) seamsNames(t->w); make(t->w); t->run(); return t; }; string n = o.x > 0 ? "far out" : "near";
        auto sheet = [&](World& w, double x0, double x1, double step, const function<double(double, double)>& h) { w.addGround(o.x + x0, o.z - 10, o.x + x1, o.z + 10, step, h, 0, 0); };
        e.expect(trial([&](World& w) { sheet(w, -10, 10, 0.5, wavy); })->only({}), n + ": clean, an open patch of ground, its rim is no hole");
        e.expect(trial([&](World& w) { sheet(w, -10, 10, 0.5, wavy); }, false)->only({}), n + ": clean, the same without a names file");
        e.expect(trial([&](World& w) { sheet(w, -10, 10, 0.5, wavy); seamsUnder(w); })->only({}), n + ": clean, ground with a closed underside");
        e.expect(trial([&](World& w) { sheet(w, -10, 10, 0.5, wavy); World c; for (size_t i = 0; i < w.f.size(); i++) if (flatLen(w.mid(i) - o) < 9.5) { c.f.push_back(w.f[i]); c.kind.push_back(0); c.tag.push_back(0); } w.f = c.f; w.kind = c.kind; w.tag = c.tag; })->only({}), n + ": clean, a round cut-out, its rim is no hole");
        { auto t = trial([&](World& w) { sheet(w, -10, 10, 0.5, wavy); seamsUnder(w); for (V q : {V{3, 0, 4}, V{-6, 0, 2}, V{0, 0, -7}}) seamsDrop(w, seamsNearest(w, {o.x + q.x, wavy(o.x + q.x, o.z + q.z), o.z + q.z})); }); bool all = true; for (V q : {V{3, 0, 4}, V{-6, 0, 2}, V{0, 0, -7}}) all &= t->r.found("seams.open", {o.x + q.x, wavy(o.x + q.x, o.z + q.z), o.z + q.z}, 0.5); e.expect(all && t->r.list.size() == 3, n + ": three holes in the ground, three faults"); }
        { auto t = trial([&](World& w) { sheet(w, -10, 1, 0.5, wavy); sheet(w, 1.01, 10, 0.4, wavy); }); e.expect(t->r.found("seams.crack", {o.x + 1, wavy(o.x + 1, o.z), o.z}, 1) && t->only({"seams.crack"}), n + ": a crack of 1 cm between two sheets"); }
        auto flat = [&](double x, double z) { return 0.1 * (x - o.x) + 0.05 * (z - o.z); };
        { auto t = trial([&](World& w) { sheet(w, -10, 1, 1, flat); sheet(w, 1, 10, 0.5, flat); }); e.expect(t->r.found("seams.tee", {o.x + 1, flat(o.x + 1, o.z), o.z}, 1) && t->only({"seams.tee"}) && t->number("seams.tee points") == 20, n + ": twenty points on their neighbours' edges"); }
        { auto t = trial([&](World& w) { sheet(w, -10, 10, 0.25, wavy); seamsUnder(w); Random r(3); std::set<int> gone; while (gone.size() < 100) { int q = r.below(w.f.size()); V m = w.mid(q) - o; if (w.kind[q] != 255 && std::fabs(m.x) < 9 && std::fabs(m.z) < 9) gone.insert(q); } for (auto it = gone.rbegin(); it != gone.rend(); ++it) seamsDrop(w, *it); }); size_t c = t->r.count("seams.open"); e.expect(c > 5 && c <= 40 && t->number("seams.open edges") > 250, say("%s: a hundred holes at once, %zu faults listed, %.0f open edges counted", n.c_str(), c, t->number("seams.open edges"))); }
        { auto t = trial([&](World& w) { sheet(w, -10, 10, 0.5, wavy); World c; c.p = w.p; sheet(w, -10, 10, 1, wavy); (void)c; int m = 0; for (auto& f : w.f) m = max(m, f.a); w.f.erase(w.f.begin() + 3200, w.f.end()); w.kind.resize(w.f.size()); w.tag.resize(w.f.size()); for (int i = 0; i < 6; i++) w.f[1600 + i] = {w.f[1600 + i].a, w.f[1600 + i].c, w.f[1600 + i].b}; }); e.expect(t->r.count("seams.turned") == 1 && t->only({"seams.turned"}), n + ": six faces of open ground turned round"); }
        string stem = say("/tmp/break-seams-%d", seamsMark());
        for (int broken = 0; broken < 2; broken++) {
            World far; seamsNames(far); auto lump = [&](double x, double z) { double d = std::hypot(x - o.x - 4, z - o.z - 3); return wavy(x, z) + 1.6 * std::exp(-d * d / 1.5); }; far.addGround(o.x - 10, o.z - 10, o.x + 10, o.z + 10, 1, broken ? function<double(double, double)>(wavy) : function<double(double, double)>(lump)); seamsUnder(far); far.save(stem + ".vmsh");
            { std::ofstream g(stem + ".names"); g << "kind 0 turf land\nkind 255 underside land\n"; }
            SeamsTrial t; seamsNames(t.w); sheet(t.w, -10, 10, 0.5, lump); seamsUnder(t.w); t.opt["levels"] = stem + ".vmsh"; t.run();
            e.expect(broken ? t.r.found("seams.level", {o.x + 4, lump(o.x + 4, o.z + 3), o.z + 3}, 2) && t.only({"seams.level"}) : t.only({}), n + (broken ? ": a coarse level that lost a lump" : ": clean, a coarse level close to the fine one"));
        }
        remove((stem + ".vmsh").c_str()); remove((stem + ".names").c_str());
    }
    for (int inside = 0; inside < 2; inside++) {
        auto room = [&](bool pillar) { World w; seamsNames(w); w.addBox({-10, 0, -10}, {10, 9, 10}, 2, 1); size_t n = w.f.size(); w.addBox({-9, 1, -9}, {9, 8, 9}, 2, 1); for (size_t i = n; i < w.f.size(); i++) std::swap(w.f[i].b, w.f[i].c); V at = inside ? V{2, 3, 2} : V{2, 13, 2}; if (pillar) w.addBox(at, at + V{0.4, 3.2, 0.4}, 2, 2); w.ready(); return w; };
        World fine = room(true), coarse = room(false); Report r; seamsLeave(r, fine, coarse, "level", vector<float>(coarse.f.size(), 0.025f)); bool ok = r.list.size() == 1 && len(r.list[0].at - V{2.2, inside ? 4.6 : 14.6, 2.2}) < 1.7 && r.list[0].grade == (inside ? small : blocks) && (r.list[0].what.find("indoors") != string::npos) == (inside == 1);
        if (!ok) for (auto& g : r.list) fprintf(stderr, "       has: %d %s (%.2f %.2f %.2f) %s\n", g.grade, g.check.c_str(), g.at.x, g.at.y, g.at.z, g.what.c_str());
        e.expect(ok, inside ? "a level that lost a pillar shut in a room: small" : "a level that lost a pillar in the open");
    }
    for (int version : {2, 3}) for (string plant : {"", "touch", "step", "still", "both", "corner", "lost", "hump", "hole", "lone", "number", "cut"}) {
        if (version == 2 && plant == "number") continue;
        SeamsPack p; p.version = version; p.ground = [](double x, double z) { return std::sin(x * 0.07) * 2 + std::cos(z * 0.09 + x * 0.02) * 1.5; }; p.plant = plant; string path = say("/tmp/break-seams-%d.form", seamsMark()); p.write(path);
        SeamsTrial t; seamsNames(t.w); t.w.addGround(-32, -32, 32, 32, 2, p.ground, 0, 0); t.opt["form"] = path; t.run(); remove(path.c_str()); auto h = [&](double x, double z) { return V{x, p.ground(x, z), z}; }; auto found = [&](V q, double reach, const char* text) { for (auto& g : t.r.list) if (g.check == "seams.level" && len(g.at - q) <= reach && g.what.find(text) != string::npos) return true; return false; };
        const char *apart = "glide to different", *open = "does not meet its neighbours"; auto none = [&](const char* text) { for (auto& g : t.r.list) if (g.what.find(text) != string::npos) return false; return true; };
        bool ok = plant.empty() || plant == "touch" ? t.only({}) && t.number("seams.level borders") == 4 && t.number("seams.level borders tried at mixed levels") == 16 : plant == "step" ? found(h(0, -16), 1.6, apart) && found(h(0, -16), 4, open) : plant == "still" ? found(h(0, -22), 1.6, apart) && found(h(0, -22), 4, open) : plant == "both" ? none(apart) && found(h(0, -16), 4, open) : plant == "corner" ? found(h(0, 0), 1.6, apart) : plant == "lost" ? found(h(12, -20), 1, "no point of level") && none(apart) && none(open) : plant == "hump" ? found(h(16, -16) + V{0, 6, 0}, 4, "where the fine one has nothing") && none(apart) && none(open) && none("no point of level") : plant == "hole" ? found(h(14, -18), 3, "hole in the skin") && none(apart) && none(open) : plant == "lone" ? found(h(0, -16), 14, "hole in the skin") && found({16, 0, -16}, 1, "has no level 0") : plant == "number" ? found({16, 0, -16}, 1, "number of another tile") : t.r.count("seams.level") == 1 && t.r.list[0].grade == blocks;
        if (!ok) for (auto& g : t.r.list) fprintf(stderr, "       has: %s (%.2f %.2f %.2f) %s\n", g.check.c_str(), g.at.x, g.at.y, g.at.z, g.what.c_str());
        e.expect(ok, say("tile file %d: ", version) + (plant.empty() ? "clean, every border fits at every pair of levels" : plant == "touch" ? "clean, two bodies that touch and glide apart" : "planted " + plant));
    }
    return e.done();
}
static Enlist seamsEntry("seams", "one clean closed skin: holes, cracks, needles, pockets, thin and near faces, sizes; levels=<mesh>,.. form=<world.form> dump=<folder for its levels> raw=1 (parts before the even division: no size faults) time=1", seamsRun, seamsTest);
}
