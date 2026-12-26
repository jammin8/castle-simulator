#pragma once
#include "break.hpp"

namespace brk {
struct StraightPlate { V at, n; double rms = 0, area = 0, tilt = 0, side = 2; int face = -1; bool ok = false; };
struct StraightEdge { int a, b, f, g; float turn; bool out, built; };
struct StraightRow { int grade; V at; double size; string text; int face; };
struct StraightRun { V a, b, mid; double length = 0, wander = 0, limit = 0, drop = 0, turn = 0; int face = -1, tag = 0; bool built = false, out = false, curved = false; };

inline void straightEigen(double m[3][3], double val[3], V vec[3]) {
    double q[3][3] = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}};
    for (int turn = 0; turn < 24; turn++) {
        double off = m[0][1] * m[0][1] + m[0][2] * m[0][2] + m[1][2] * m[1][2], on = m[0][0] * m[0][0] + m[1][1] * m[1][1] + m[2][2] * m[2][2];
        if (off <= 1e-30 * on || off == 0) break;
        for (int a = 0; a < 2; a++) for (int b = a + 1; b < 3; b++) {
            if (m[a][b] == 0) continue;
            double t = (m[b][b] - m[a][a]) / (2 * m[a][b]); t = (t >= 0 ? 1 : -1) / (std::fabs(t) + std::sqrt(t * t + 1)); double c = 1 / std::sqrt(t * t + 1), s = t * c;
            for (int k = 0; k < 3; k++) { double x = m[k][a], y = m[k][b]; m[k][a] = c * x - s * y; m[k][b] = s * x + c * y; }
            for (int k = 0; k < 3; k++) { double x = m[a][k], y = m[b][k]; m[a][k] = c * x - s * y; m[b][k] = s * x + c * y; }
            for (int k = 0; k < 3; k++) { double x = q[k][a], y = q[k][b]; q[k][a] = c * x - s * y; q[k][b] = s * x + c * y; }
        }
    }
    int o[3] = {0, 1, 2}; std::sort(o, o + 3, [&](int a, int b) { return m[a][a] < m[b][b]; });
    for (int k = 0; k < 3; k++) { val[k] = max(0.0, m[o[k]][o[k]]); vec[k] = unit(V{q[0][o[k]], q[1][o[k]], q[2][o[k]]}); }
}
struct StraightSum {
    double w = 0, m[3][3] = {}; V s;
    void add(V p, double k) { w += k; s = s + p * k; for (int a = 0; a < 3; a++) for (int b = 0; b < 3; b++) m[a][b] += k * p[a] * p[b]; }
    void solve(double val[3], V vec[3], V& mid) const { mid = s * (1 / max(1e-300, w)); double c[3][3]; for (int a = 0; a < 3; a++) for (int b = 0; b < 3; b++) c[a][b] = m[a][b] / max(1e-300, w) - mid[a] * mid[b]; for (int a = 0; a < 3; a++) for (int b = 0; b < a; b++) c[a][b] = c[b][a] = (c[a][b] + c[b][a]) / 2; straightEigen(c, val, vec); }
};
inline double straightAt(vector<double> v, double q) { if (v.empty()) return 0; size_t k = min(v.size() - 1, (size_t)(q * v.size())); std::nth_element(v.begin(), v.begin() + k, v.end()); return v[k]; }
inline void straightFrame(V n, V& u, V& v) { V up = std::fabs(n.y) > 0.985 ? V{0, 0, -1} : V{0, 1, 0}; v = unit(up - n * dot(up, n)); u = cross(v, n); }

struct Straight {
    Job& j; World& w; vector<int> weld, side; vector<uint8_t> off, sort; vector<StraightEdge> edge; vector<StraightPlate> plates; vector<StraightRun> lines, levels, keen, shelves; Box home, near; bool anon = false;
    double finest = 0;
    explicit Straight(Job& job) : j(job), w(job.w) {}

    Stuff stuff(int f) const { return (Stuff)sort[f]; }
    bool built(int f) const { Stuff s = stuff(f); return made(s) || s == Stuff::unknown; }
    bool wild(int f) const { Stuff s = stuff(f); return natural(s) || s == Stuff::road || s == Stuff::unknown; }
    int piece(int f) const { if (!built(f) || w.tag[f] <= 0) return 0; auto t = w.tagName.find(w.tag[f]); return t == w.tagName.end() || t->second == "none" ? 0 : w.tag[f]; }

    void prepare() {
        size_t nf = w.f.size(), np = w.p.size(); off.assign(nf, 0); sort.assign(nf, 0); weld.resize(np); side.assign(3 * nf, -1);
        Stuff by[256]; for (int k = 0; k < 256; k++) { auto i = w.kindStuff.find(k); by[k] = i == w.kindStuff.end() ? Stuff::unknown : i->second; }
        anon = true; for (size_t i = 0; i < nf; i++) { sort[i] = (uint8_t)by[w.kind[i]]; anon &= by[w.kind[i]] == Stuff::unknown || by[w.kind[i]] == Stuff::skirt; }
        size_t room = 16; while (room < 2 * np) room *= 2; vector<int> slot(room, -1);
        for (size_t i = 0; i < np; i++) { uint64_t h[3]; V q = w.p[i] + V{0, 0, 0}; memcpy(h, &q, 24); uint64_t k = (h[0] * 0x9E3779B97F4A7C15ull) ^ (h[1] * 0xC2B2AE3D27D4EB4Full) ^ (h[2] * 0x165667B19E3779F9ull); k ^= k >> 29; k *= 0xBF58476D1CE4E5B9ull; k ^= k >> 32; for (size_t s = k & (room - 1);; s = (s + 1) & (room - 1)) { if (slot[s] < 0) { slot[s] = weld[i] = (int)i; break; } V o = w.p[slot[s]]; if (o.x == q.x && o.y == q.y && o.z == q.z) { weld[i] = slot[s]; break; } } }
        vector<int>().swap(slot);
        double tall = max(0.02, 0.002 * w.box.span().y);
        each(nf, [&](size_t i) {
            const Face& q = w.f[i]; bool rim = false; for (int k = 0; k < 3; k += 2) for (double e : {w.box.lo[k], w.box.hi[k]}) rim |= std::fabs(w.p[q.a][k] - e) < 1e-3 && std::fabs(w.p[q.b][k] - e) < 1e-3 && std::fabs(w.p[q.c][k] - e) < 1e-3;
            bool base = w.n[i].y < -0.9 && max(w.p[q.a].y, max(w.p[q.b].y, w.p[q.c].y)) < w.box.lo[1] + tall; off[i] = by[w.kind[i]] == Stuff::skirt || rim || base || w.area[i] < 1e-10;
        }, 8192);
        vector<int> start(np + 1, 0), ring(3 * nf);
        auto low = [&](size_t h) { const Face& q = w.f[h / 3]; int a = weld[q[h % 3]], b = weld[q[(h + 1) % 3]]; return min(a, b); };
        auto high = [&](size_t h) { const Face& q = w.f[h / 3]; int a = weld[q[h % 3]], b = weld[q[(h + 1) % 3]]; return max(a, b); };
        for (size_t h = 0; h < 3 * nf; h++) start[low(h) + 1]++; for (size_t i = 0; i < np; i++) start[i + 1] += start[i];
        { vector<int> at(start.begin(), start.end() - 1); for (size_t h = 0; h < 3 * nf; h++) ring[at[low(h)]++] = (int)h; }
        each(np, [&](size_t v) { for (int a = start[v]; a < start[v + 1]; a++) { int same = 0, mate = -1, h = ring[a]; for (int b = start[v]; b < start[v + 1]; b++) if (b != a && high(ring[b]) == high(h)) { same++; mate = ring[b]; } if (same == 1) side[h] = mate / 3; } }, 4096);
        Box all, stone; double e = 0, k = 0; for (size_t i = 0; i < nf; i++) { if (off[i] || w.area[i] > 400) continue; V m = w.mid((int)i); if (made(stuff((int)i))) stone.add(m); all.add(m); double a = w.area[i]; e += a * std::sqrt(a * 2); k += a; }
        finest = k > 0 ? e / k : 1; home = j.plan["ring"].size() > 2 ? j.castle() : stone.lo[0] < stone.hi[0] ? stone : all; near = home; if (j.plan["ring"].size() > 2 || stone.lo[0] < stone.hi[0]) near.grow(j.get("around", 80));
        for (int c = 0; c < 3; c++) { near.lo[c] = max(near.lo[c], w.box.lo[c]); near.hi[c] = min(near.hi[c], w.box.hi[c]); }
    }
    bool inNear(V q, double less = 0) const { return q.x >= near.lo[0] + less && q.x <= near.hi[0] - less && q.z >= near.lo[2] + less && q.z <= near.hi[2] - less; }
    double fromHome(V q) const { double x = max(0.0, max(home.lo[0] - q.x, q.x - home.hi[0])), z = max(0.0, max(home.lo[2] - q.z, q.z - home.hi[2])); return std::hypot(x, z); }

    StraightPlate plate(int seed, V at, V n, double r, double hold, int most = 60000) const {
        thread_local vector<int> mark; thread_local int stamp = 0; thread_local vector<int> todo; if (mark.size() != w.f.size()) { mark.assign(w.f.size(), 0); stamp = 0; } stamp++;
        V u, v; straightFrame(n, u, v); bool stone = built(seed); StraightSum sum; todo.assign(1, seed); mark[seed] = stamp; double slack = r * 1.25;
        for (size_t k = 0; k < todo.size() && (int)k < most; k++) {
            int f = todo[k]; const Face& q = w.f[f]; V c[12], d[12]; int m = 3; for (int i = 0; i < 3; i++) { V o = w.p[q[i]] - at; c[i] = {dot(o, u), dot(o, v), dot(o, n)}; }
            double lo[3], hi[3]; for (int i = 0; i < 3; i++) { lo[i] = min(c[0][i], min(c[1][i], c[2][i])); hi[i] = max(c[0][i], max(c[1][i], c[2][i])); }
            if (lo[0] > slack || hi[0] < -slack || lo[1] > slack || hi[1] < -slack || lo[2] > slack || hi[2] < -slack) continue;
            for (int i = 0; i < 3; i++) { int g = side[3 * f + i]; if (g >= 0 && mark[g] != stamp && !off[g] && built(g) == stone && dot(w.n[g], n) > hold) { mark[g] = stamp; todo.push_back(g); } }
            for (int a = 0; a < 3 && m; a++) for (int s = -1; s <= 1; s += 2) {
                if (s < 0 ? lo[a] >= -r : hi[a] <= r) continue;
                int o = 0; for (int i = 0; i < m; i++) { V x = c[i], y = c[(i + 1) % m]; double p = r - s * x[a], t = r - s * y[a]; if (p >= 0) d[o++] = x; if ((p >= 0) != (t >= 0)) d[o++] = x + (y - x) * (p / (p - t)); }
                m = o; for (int i = 0; i < m; i++) c[i] = d[i];
            }
            for (int i = 1; i + 1 < m; i++) { double a = len(cross(c[i] - c[0], c[i + 1] - c[0])) / 24; V s = c[0] + c[i] + c[i + 1]; sum.add(c[0], a); sum.add(c[i], a); sum.add(c[i + 1], a); double keep = sum.w; V first = sum.s; sum.add(s, a); sum.w = keep + 9 * a; sum.s = first + s * (3 * a); }
        }
        StraightPlate out; out.face = seed; out.at = at; out.side = 2 * r; out.area = sum.w; out.n = n; if (sum.w < 1e-12) return out;
        double val[3]; V vec[3], mid; sum.solve(val, vec, mid); V z = vec[0].z < 0 ? -vec[0] : vec[0]; out.n = unit(u * z.x + v * z.y + n * z.z); out.rms = std::sqrt(val[0]); out.tilt = std::sqrt(max(0.0, 1 - out.n.y * out.n.y)); out.ok = true; return out;
    }

    static double flatLimit(Stuff s, double side) {
        double k = side / 2;
        switch (s) { case Stuff::rubble: return 0.0025 * k; case Stuff::dressed: return 0.0008 * k; case Stuff::paving: return 0.002 * k; case Stuff::roof: return 0.0015 * k; case Stuff::plaster: return 0.001 * k; case Stuff::rock: case Stuff::block: return 0.006 * k; case Stuff::scree: return 0.006 * k; case Stuff::earth: return 0.005 * k; case Stuff::road: return 0.004 * k; case Stuff::unknown: return 0.0008 * k; default: return -1; }
    }
    static double lineLimit(Stuff s) { switch (s) { case Stuff::rubble: return 0.0015; case Stuff::dressed: return 0.0005; case Stuff::paving: return 0.0012; case Stuff::roof: return 0.0008; case Stuff::timber: return 0.0002; case Stuff::unknown: return 0.0005; case Stuff::metal: return -1; default: return 0.006; } }

    void emit(const string& kind, vector<StraightRow>& rows, const string& unitName, double total) {
        std::stable_sort(rows.begin(), rows.end(), [](const StraightRow& a, const StraightRow& b) { return a.grade != b.grade ? a.grade > b.grade : a.size > b.size; });
        for (size_t i = 0; i < rows.size() && i < 40; i++) j.r.fault(kind, rows[i].grade, rows[i].at, rows[i].size, rows[i].text, "?", rows[i].face);
        j.r.number(kind + " places in all", (double)rows.size()); if (!unitName.empty()) j.r.number(kind + " " + unitName, total);
    }
    vector<vector<int>> gather(const vector<V>& at, const vector<int>& key, double gap) const {
        map<int, vector<int>> by; for (size_t i = 0; i < at.size(); i++) by[key[i]].push_back((int)i); vector<vector<int>> out;
        for (auto& [k, v] : by) { if (k) { out.push_back(v); continue; } vector<V> q; for (int i : v) q.push_back(at[i]); for (auto& c : clusters(q, {}, gap)) { vector<int> g; for (int i : c.members) g.push_back(v[i]); out.push_back(g); } }
        return out;
    }
    static int middle(const vector<int>& g, const function<V(int)>& at) { V m; for (int i : g) m = m + at(i); m = m * (1.0 / g.size()); int best = g[0]; for (int i : g) if (len(at(i) - m) < len(at(best) - m)) best = i; return best; }

    void flat() {
        struct Seed { int f; V at; double side; }; vector<Seed> seeds; double due = 0; Random r(41);
        for (size_t i = 0; i < w.f.size(); i++) {
            if (off[i]) continue; Stuff s = stuff((int)i); if (flatLimit(s, 2) < 0) continue; double sz = 2; V m = w.mid((int)i);
            if (!built((int)i)) { if (!inNear(m)) continue; double own = std::sqrt(2 * w.area[i]); sz = clamp(4 * min(finest, own), 2, 8); if (finest > 1.4 && own > 0.6 * sz) continue; }
            due += w.area[i] / (sz * sz / 4); int guard = 0; while (due > 1 && guard++ < 200000) { due -= 1; double a = r.unit(), b = r.unit(); if (a + b > 1) { a = 1 - a; b = 1 - b; } seeds.push_back({(int)i, w.at((int)i, a, b), sz}); } if (due > 1) due = 0;
        }
        plates.resize(seeds.size());
        each(seeds.size(), [&](size_t i) { auto& s = seeds[i]; StraightPlate a = plate(s.f, s.at, w.n[s.f], s.side / 4, 0.2); plates[i] = plate(s.f, s.at, a.ok ? a.n : w.n[s.f], s.side / 2, 0.5); if (plates[i].area < 0.55 * s.side * s.side) plates[i].ok = false; }, 64);
        map<Stuff, array<double, 2>> share; map<Stuff, vector<double>> rough; vector<int> hit; vector<V> at; vector<int> key;
        for (size_t i = 0; i < plates.size(); i++) { auto& q = plates[i]; if (!q.ok) continue; Stuff s = stuff(q.face); double a = q.side * q.side / 4; share[s][0] += a; rough[s].push_back(q.rms / q.side * 2000); if (q.rms < flatLimit(s, q.side) * (natural(s) && s != Stuff::rock && q.tilt < 0.2 ? 0.3 : 1)) { share[s][1] += a; hit.push_back((int)i); at.push_back(q.at); key.push_back(piece(q.face)); } }
        for (auto& [s, v] : share) { string k = string("straight.flat ") + stuffName(s); j.r.number(k + ", % of area too flat", 100 * v[1] / v[0], "%.2f"); j.r.text(k + ", mm off plane over 2 m, low 2 %, middle, high 10 %", say("%.2f  %.2f  %.1f", straightAt(rough[s], 0.02), straightAt(rough[s], 0.5), straightAt(rough[s], 0.9))); }
        vector<StraightRow> rows; double total = 0;
        for (auto& g : gather(at, key, 2.2)) {
            double a = 0; vector<double> ms; Box b; map<Stuff, int> votes; for (int i : g) { auto& q = plates[hit[i]]; a += q.side * q.side / 4; ms.push_back(q.rms * 1000); b.add(q.at); votes[stuff(q.face)]++; }
            Stuff s = stuff(plates[hit[g[0]]].face); for (auto& [k, v] : votes) if (v > votes[s]) s = k; total += a; bool stone = made(s); if (a < (stone ? 4 : 12)) continue;
            int m = middle(g, [&](int i) { return at[i]; }); auto& q = plates[hit[m]]; double mm = straightAt(ms, 0.5), lim = 1000 * flatLimit(s, q.side); bool clean = mm < lim * 0.4;
            static const map<Stuff, const char*> real = {{Stuff::rubble, "old rubble walls leave it by 6 to 12 mm"}, {Stuff::dressed, "cut stone leaves it by 3 to 6 mm"}, {Stuff::paving, "old paving and wall tops leave it by about 10 mm"}, {Stuff::roof, "old roofs sag and lift by 10 mm or more"}, {Stuff::rock, "bare rock leaves it by 20 mm and far more"}, {Stuff::earth, "real ground leaves it by 20 mm or more"}, {Stuff::road, "trodden ways leave it by 10 mm or more"}}; auto t = real.find(s);
            V sp = b.span(); rows.push_back({clean && a >= (stone ? 8 : 40) ? bad : small, q.at, std::sqrt(a), say("%.0f m2 of %s is too flat (spread over %.0f x %.0f x %.0f m): within any %.1f m it leaves its plane by only %.1f mm; %s", a, stuffName(s), sp.x + 1, sp.y, sp.z + 1, q.side, mm, t == real.end() ? "a real surface is rougher than that" : t->second), q.face});
        }
        emit("straight.flat", rows, "m2 in all", total);
    }

    void edges() {
        const double cb = std::cos(18 * pi / 180), cw = std::cos(30 * pi / 180);
        for (size_t i = 0; i < w.f.size(); i++) for (int k = 0; k < 3; k++) {
            int g = side[3 * i + k]; if (g < 0 || (int)i > g || off[i] || off[g]) continue; bool b = built((int)i) || built(g); double c = dot(w.n[i], w.n[g]); if (c > (b ? cb : cw)) continue; if (!b && !inNear(w.p[w.f[i][k]], -120)) continue;
            int p = weld[w.f[i][k]], q = weld[w.f[i][(k + 1) % 3]], o = 0; const Face& t = w.f[g]; double far = -1; for (int m = 0; m < 3; m++) { double d = len(cross(w.p[t[m]] - w.p[p], w.p[q] - w.p[p])); if (d > far) { far = d; o = t[m]; } }
            edge.push_back({p, q, (int)i, g, (float)degrees(std::acos(clamp(c, -1, 1))), dot(w.n[i], w.p[o] - w.p[p]) < 0, b});
        }
        size_t ne = edge.size(); vector<int> next(2 * ne, -1), ends(2 * ne); vector<pair<int, int>> tip(2 * ne); for (size_t i = 0; i < ne; i++) { tip[2 * i] = {edge[i].a, (int)(2 * i)}; tip[2 * i + 1] = {edge[i].b, (int)(2 * i + 1)}; } std::sort(tip.begin(), tip.end());
        auto along = [&](int t) { auto& e = edge[t / 2]; V d = unit(w.p[e.b] - w.p[e.a]); return t & 1 ? -d : d; };
        for (size_t a = 0; a < tip.size();) {
            size_t b = a; while (b < tip.size() && tip[b].first == tip[a].first) b++; struct Pair { double c; int s, t; }; vector<Pair> ps; if (b - a <= 40) for (size_t x = a; x < b; x++) for (size_t y = x + 1; y < b; y++) { int s = tip[x].second, t = tip[y].second; if (edge[s / 2].built != edge[t / 2].built) continue; double c = -dot(along(s), along(t)); if (c > 0.82) ps.push_back({c - 0.02 * std::fabs(edge[s / 2].turn - edge[t / 2].turn) / 90, s, t}); }
            std::sort(ps.begin(), ps.end(), [](const Pair& x, const Pair& y) { return x.c != y.c ? x.c > y.c : x.s != y.s ? x.s < y.s : x.t < y.t; }); for (auto& q : ps) if (next[q.s] < 0 && next[q.t] < 0) { next[q.s] = q.t; next[q.t] = q.s; } a = b;
        }
        vector<uint8_t> used(ne, 0); vector<vector<int>> chain;
        for (int loop = 0; loop < 2; loop++) for (size_t t = 0; t < 2 * ne; t++) { if (used[t / 2] || (!loop && next[t] >= 0)) continue; vector<int> c; int at = (int)t; while (at >= 0 && !used[at / 2]) { used[at / 2] = 1; c.push_back(at); at = next[at ^ 1]; } double l = 0; for (int q : c) l += len(w.p[edge[q / 2].a] - w.p[edge[q / 2].b]); if (l > 1) chain.push_back(std::move(c)); }
        std::mutex lock; each(chain.size(), [&](size_t i) { vector<StraightRun> a, b, c, d; follow(chain[i], a, b, c, d); std::lock_guard<std::mutex> g(lock); auto put = [](vector<StraightRun>& to, vector<StraightRun>& from) { to.insert(to.end(), from.begin(), from.end()); }; put(lines, a); put(levels, b); put(keen, c); put(shelves, d); }, 16);
        auto order = [](vector<StraightRun>& v) { std::sort(v.begin(), v.end(), [](const StraightRun& a, const StraightRun& b) { return a.length != b.length ? a.length > b.length : a.face < b.face; }); }; order(lines); order(levels); order(keen); order(shelves);
    }

    void follow(const vector<int>& c, vector<StraightRun>& straightOnes, vector<StraightRun>& levelOnes, vector<StraightRun>& keenOnes, vector<StraightRun>& shelfOnes) const {
        size_t n = c.size(); vector<V> p(n + 1); vector<double> way(n + 1, 0), lim(n + 1, 0), turn(n + 1, 0); vector<int> keenTo(n + 1, 0);
        for (size_t i = 0; i < n; i++) {
            auto& e = edge[c[i] / 2]; int a = c[i] & 1 ? e.b : e.a, b = c[i] & 1 ? e.a : e.b; if (!i) p[0] = w.p[a]; p[i + 1] = w.p[b]; double l = len(p[i + 1] - p[i]); way[i + 1] = way[i] + l; turn[i + 1] = turn[i] + l * e.turn;
            Stuff s = stuff(e.f), t = stuff(e.g); double q; if (e.built && !built(e.f)) q = lineLimit(t); else if (e.built && !built(e.g)) q = lineLimit(s); else q = min(lineLimit(s), lineLimit(t)); lim[i + 1] = lim[i] + l * q; bool k = e.built && e.out && e.turn > 72 && e.turn < 108 && s != Stuff::timber && t != Stuff::timber && s != Stuff::roof && t != Stuff::roof && built(e.f) && built(e.g); keenTo[i + 1] = keenTo[i] + k;
        }
        bool stone = edge[c[0] / 2].built;
        auto fit = [&](size_t a, size_t b, StraightRun& r) {
            StraightSum s; for (size_t i = a; i < b; i++) { double l = way[i + 1] - way[i]; V x = p[i] - p[a], y = p[i + 1] - p[a]; s.add(x, l / 6); s.add((x + y) * 0.5, l * 4 / 6); s.add(y, l / 6); } double val[3]; V vec[3], mid; s.solve(val, vec, mid);
            r.length = len(p[b] - p[a]); r.wander = 0; for (size_t i = a; i <= b; i++) { V d = p[i] - p[a] - mid; r.wander = max(r.wander, len(d - vec[2] * dot(d, vec[2]))); } r.limit = (lim[b] - lim[a]) / max(1e-9, way[b] - way[a]); return way[b] - way[a] < 1.05 * r.length;
        };
        auto flatRun = [&](size_t a, size_t b, StraightRun& r) { double lo = 1e30, hi = -1e30; for (size_t i = a; i <= b; i++) { lo = min(lo, p[i].y); hi = max(hi, p[i].y); } r.length = way[b] - way[a]; r.drop = hi - lo; return true; };
        auto scan = [&](double least, const function<bool(size_t, size_t, StraightRun&)>& good, vector<StraightRun>& out) {
            if (way[n] < least) return; size_t a = 0;
            while (a < n && way[n] - way[a] >= least) {
                size_t b = std::lower_bound(way.begin() + a, way.end(), way[a] + least) - way.begin(); if (b > n) break; StraightRun r, t; if (b <= a || !good(a, b, r)) { double to = way[a] + max(0.05, least * 0.04); a++; while (a < n && way[a] < to) a++; continue; }
                double step = max(0.3, least * 0.1); while (b < n) { size_t x = min(n, (size_t)(std::lower_bound(way.begin() + b, way.end(), way[b] + step) - way.begin())); if (x <= b) x = b + 1; if (!good(a, x, t)) { if (x == b + 1) break; x = b + 1; if (!good(a, x, t)) break; } b = x; r = t; }
                size_t m = std::lower_bound(way.begin() + a, way.begin() + b, (way[a] + way[b]) / 2) - way.begin(); m = min(max(m, a + 1), b); auto& e = edge[c[m - 1] / 2]; double k = clamp(((way[a] + way[b]) / 2 - way[m - 1]) / max(1e-12, way[m] - way[m - 1]), 0, 1);
                r.a = p[a]; r.b = p[b]; r.mid = p[m - 1] + (p[m] - p[m - 1]) * k; r.face = built(e.f) || !e.built ? e.f : e.g; r.built = stone; r.out = e.out; r.turn = (turn[b] - turn[a]) / max(1e-9, way[b] - way[a]); r.tag = piece(r.face); out.push_back(r); a = b;
            }
        };
        double coarse = way[n] / n;
        scan(stone ? 3 : max(4.0, 16 * coarse), [&](size_t a, size_t b, StraightRun& r) { bool ok = fit(a, b, r); return ok && r.limit > 0 && r.wander < r.limit * r.length; }, straightOnes);
        if (stone) {
            scan(3, [&](size_t a, size_t b, StraightRun& r) { flatRun(a, b, r); return r.drop < min(0.008, 0.002 * r.length); }, levelOnes);
            scan(1.2, [&](size_t a, size_t b, StraightRun& r) { return keenTo[b] - keenTo[a] == (int)(b - a) && fit(a, b, r) && r.wander < 0.002; }, keenOnes);
        } else scan(max(12.0, 8 * coarse), [&](size_t a, size_t b, StraightRun& r) { flatRun(a, b, r); return r.drop < 0.006 * r.length; }, shelfOnes);
    }

    void line() {
        vector<StraightRow> rows; double total = 0; vector<V> at; vector<int> key;
        for (auto& r : lines) { V d = unit(r.b - r.a); int way = std::fabs(d.y) > 0.8 ? 0 : std::fabs(d.y) < 0.2 ? 1 : 2; at.push_back(r.mid); key.push_back(r.tag ? r.tag * 4 + way : 0); total += r.length; }
        for (auto& g : gather(at, key, 3)) {
            auto worst = [&](int i) { return lines[i].length * (1 - lines[i].wander / max(1e-9, lines[i].limit * lines[i].length)); }; int m = g[0]; double sum = 0; for (int i : g) { sum += lines[i].length; if (worst(i) > worst(m)) m = i; } auto& r = lines[m]; double mm = r.wander * 1000, per = r.length; V d = unit(r.b - r.a); Stuff s = stuff(r.face);
            string many = g.size() > 1 ? say(" (%zu such lines here, %.0f m together)", g.size(), sum) : "", way = std::fabs(d.y) > 0.8 ? "upright" : std::fabs(d.y) < 0.2 ? "level" : "sloping"; bool clean = mm < 400 * r.limit * per;
            string real = !r.built ? say("a rock edge that long wanders by %.0f mm or more", per * 30) : s == Stuff::timber ? "hewn timber bends by 1 mm a metre or more" : s == Stuff::dressed ? say("old cut stone wanders by about %.0f mm", per * 1.5) : s == Stuff::roof ? say("an old roof edge wanders by %.0f mm or more", per * 3) : say("an old wall edge wanders by %.0f mm or more", per * 3.2);
            rows.push_back({clean && per >= 5 && s != Stuff::timber ? bad : small, r.mid, r.length, say("%s %s edge of %s runs dead straight for %.1f m, off the line by only %.1f mm%s; %s", way.c_str(), r.out ? "outer" : "inner", stuffName(s), per, mm, many.c_str(), real.c_str()), r.face});
        }
        emit("straight.line", rows, "m in all", total);
    }

    void level() {
        vector<StraightRow> rows; vector<V> at; vector<int> key; double total = 0;
        for (auto& r : levels) { at.push_back(r.mid); key.push_back(r.tag); total += r.length; }
        for (auto& g : gather(at, key, 3)) { int m = g[0]; double sum = 0; for (int i : g) { sum += levels[i].length; if (levels[i].length > levels[m].length) m = i; } auto& r = levels[m]; if (stuff(r.face) == Stuff::timber) continue; rows.push_back({r.length > 6 && r.drop < 0.003 ? bad : small, r.mid, r.length, say("an edge of %s stays level within %.1f mm for %.1f m (%.0f m of such edges in this piece); old tops and courses rise and fall by 8 to 60 mm", stuffName(stuff(r.face)), r.drop * 1000, r.length, sum), r.face}); }
        vector<int> hit; at.clear(); key.clear(); vector<int> wide; Random rnd(5); vector<int> want; double due = 0;
        for (size_t i = 0; i < plates.size(); i++) { auto& q = plates[i]; if (!q.ok || q.n.y < 0.9) continue; Stuff s = stuff(q.face); if (built(q.face) && s != Stuff::timber && q.tilt < 0.002 && q.rms < 0.002) { hit.push_back((int)i); at.push_back(q.at); key.push_back(piece(q.face)); } bool ward = (s == Stuff::earth || s == Stuff::road || s == Stuff::paving || s == Stuff::scree) && (j.plan["ring"].size() > 2 ? j.insideRing(q.at.x, q.at.z) : fromHome(q.at) < 5); if (ward && q.rms < 0.004 && q.side <= 5) { due += q.side * q.side / 4; if (due >= 3) { due = 0; want.push_back((int)i); } } }
        for (auto& g : gather(at, key, 2.2)) { Box b; for (int i : g) b.add(at[i]); V sp = b.span(); double l = std::hypot(sp.x, sp.z) + 1; if (l < 3.2) continue; int m = middle(g, [&](int i) { return at[i]; }); auto& q = plates[hit[m]]; rows.push_back({g.size() > 12 ? bad : small, q.at, l, say("a floor or top of %s is level to %.1f mm a metre and flat to %.1f mm over %.1f m (%zu m2); old ones fall 5 to 20 mm a metre and dip", stuffName(stuff(q.face)), q.tilt * 1000, q.rms * 1000, l, g.size()), q.face}); }
        vector<StraightPlate> big(want.size()); each(want.size(), [&](size_t i) { auto& q = plates[want[i]]; big[i] = plate(q.face, q.at, q.n, 2.5, 0.5); big[i].ok = big[i].area > 14 && big[i].rms < 0.0029; }, 16);
        at.clear(); hit.clear(); for (size_t i = 0; i < big.size(); i++) if (big[i].ok) { at.push_back(big[i].at); hit.push_back((int)i); }
        for (auto& c : clusters(at, {}, 5)) { int m = middle(c.members, [&](int i) { return at[i]; }); auto& q = big[hit[m]]; double a = 3.0 * c.members.size(); rows.push_back({a > 25 ? bad : small, q.at, std::sqrt(a) + 5, say("yard ground is flatter than 1 cm over 5 m on about %.0f m2 (off its plane by %.1f mm); trodden yards have hollows of 2 to 10 cm", a, q.rms * 1000), q.face}); }
        same(rows); emit("straight.level", rows, "m of level edges", total);
    }

    void same(vector<StraightRow>& rows) {
        map<int, map<int64_t, pair<double, int>>> tops; map<int, Box> room; std::set<pair<int, int>> touch;
        for (size_t i = 0; i < w.f.size(); i++) { if (off[i]) continue; int t = piece((int)i); if (!t) continue; const Face& q = w.f[i]; for (int k = 0; k < 3; k++) { room[t].add(w.p[q[k]]); int g = side[3 * i + k]; if (g >= 0) { int o = piece(g); if (o && o > t) touch.insert({t, o}); } } if (w.n[i].y > 0.999999 && stuff((int)i) != Stuff::timber) { auto& c = tops[t][(int64_t)std::llround(w.p[q.a].y * 1000)]; if (w.area[i] > 0 && (c.first == 0 || w.area[i] > w.area[c.second])) c.second = (int)i; c.first += w.area[i]; } }
        map<int64_t, vector<pair<int, int>>> at; for (auto& [t, v] : tops) for (auto& [y, c] : v) if (c.first > 0.4) at[y].push_back({t, c.second});
        size_t groups = 0; for (auto& [y, v] : at) {
            if (v.size() < 3) continue; vector<int> up(v.size()); std::iota(up.begin(), up.end(), 0); function<int(int)> top = [&](int i) { return up[i] == i ? i : up[i] = top(up[i]); };
            for (size_t a = 0; a < v.size(); a++) for (size_t b = a + 1; b < v.size(); b++) { Box x = room[v[a].first]; x.grow(0.3); if (touch.count({min(v[a].first, v[b].first), max(v[a].first, v[b].first)}) || x.meets(room[v[b].first])) up[top((int)a)] = top((int)b); }
            std::set<int> apart; for (size_t a = 0; a < v.size(); a++) apart.insert(top((int)a)); if (apart.size() < 3) continue; groups++; string who; int k = 0; for (int a : apart) if (k++ < 4) who += (who.empty() ? "" : ", ") + w.tagName[w.tag[v[a].second]]; int f = v[*apart.begin()].second;
            rows.push_back({apart.size() > 5 ? bad : small, w.mid(f), (double)apart.size(), say("%zu parts that do not touch have tops at exactly the same height %.3f m (%s%s); builders on a hillside never hit the same millimetre", apart.size(), y / 1000.0, who.c_str(), apart.size() > 4 ? ", ..." : ""), f});
        }
        j.r.number("straight.level heights shared by 3 or more parts", (double)groups);
    }

    void square() {
        struct Corner { V at; int face; double angle, plan; bool ok; }; vector<Corner> co; vector<pair<int, double>> want; double due = 0;
        for (size_t i = 0; i < edge.size(); i++) { auto& e = edge[i]; if (!e.built || !built(e.f) || !built(e.g) || e.turn < 50 || e.turn > 130 || stuff(e.f) == Stuff::timber || stuff(e.g) == Stuff::timber) continue; V d = w.p[e.b] - w.p[e.a]; double l = len(d); if (std::fabs(d.y) < 0.85 * l) continue; due += l * 4; int k = 0, m = (int)due; for (; k < m && k < 4000; k++) want.push_back({(int)i, (k + 0.5) / m}); due -= m; }
        co.resize(want.size());
        each(want.size(), [&](size_t i) {
            auto& e = edge[want[i].first]; V a = w.p[e.a], d = w.p[e.b] - a, p = a + d * want[i].second; d = unit(d); auto lay = [&](int f, double sg) { V in = unit(cross(w.n[f], d)) * sg; return plate(f, p + in * 0.25, w.n[f], 0.25, 0.8); };
            StraightPlate x = lay(e.f, 1), y = lay(e.g, -1); Corner c{p, e.f, 0, 0, x.ok && y.ok && x.area > 0.12 && y.area > 0.12}; if (c.ok) { V s{x.n.x, 0, x.n.z}, t{y.n.x, 0, y.n.z}; c.angle = degrees(std::acos(clamp(dot(x.n, y.n), -1, 1))); c.plan = degrees(std::acos(clamp(dot(unit(s), unit(t)), -1, 1))); } co[i] = c;
        }, 64);
        vector<V> at; vector<int> key, hit; double all = 0, sq = 0, wall = 0, plumb = 0, axis = 0; vector<double> miss, lean;
        for (size_t i = 0; i < co.size(); i++) if (co[i].ok) { all += 0.25; miss.push_back(std::fabs(co[i].plan - 90)); sq += miss.back() < 0.3 ? 0.25 : 0; at.push_back(co[i].at); key.push_back(piece(co[i].face)); hit.push_back((int)i); }
        vector<StraightRow> rows; std::set<int> told;
        for (auto& g : gather(at, key, 5)) { double l = 0.25 * g.size(), s = 0; for (int i : g) s += std::fabs(co[hit[i]].plan - 90) < 0.3 ? 0.25 : 0; if (l < 3 || s < 0.85 * l) continue; int m = g[0]; for (int i : g) if (len(at[i] - at[g[g.size() / 2]]) < len(at[m] - at[g[g.size() / 2]])) m = i; auto& c = co[hit[m]]; told.insert(piece(c.face)); rows.push_back({l > 12 ? bad : small, c.at, l, say("all corners here are square: %.1f of %.1f m of wall corner lie within 0.3 degrees of 90 (this one %.2f); real castle corners are off by 1 to 4 degrees", s, l, c.plan), c.face}); }
        vector<V> pa, xa; vector<int> pk, xk; vector<int> ph, xh; map<int, double> of;
        for (size_t i = 0; i < plates.size(); i++) {
            auto& q = plates[i]; if (!q.ok || !built(q.face) || std::fabs(q.n.y) > 0.35 || stuff(q.face) == Stuff::timber || stuff(q.face) == Stuff::roof) continue; wall++; int t = piece(q.face); of[t]++; double l = std::fabs(degrees(std::asin(clamp(q.n.y, -1, 1)))), a = degrees(std::atan2(q.n.z, q.n.x)); lean.push_back(l); a = std::fabs(a - 90 * std::round(a / 90));
            if (l < 0.05) { plumb++; pa.push_back(q.at); pk.push_back(t); ph.push_back((int)i); } if (a < 0.1) { axis++; xa.push_back(q.at); xk.push_back(t); xh.push_back((int)i); }
        }
        for (auto& g : gather(pa, pk, 2.5)) { int t = pk[g[0]]; double sh = t ? g.size() / of[t] : g.size() / max(1.0, wall); if (g.size() < 12 || sh < (t ? 0.8 : 0.3)) continue; int m = middle(g, [&](int i) { return pa[i]; }); rows.push_back({g.size() > 60 ? bad : small, pa[m], std::sqrt((double)g.size()), say("%zu m2 of wall here (%.0f %% of it) stand exactly upright, within 0.05 degrees; real walls lean or slope back by 0.3 to 4 degrees and differ from face to face", g.size(), 100 * sh), plates[ph[m]].face}); }
        double part = wall ? axis / wall : 0; bool grid = part > 0.02 && axis > 12; vector<StraightRow> ax;
        for (auto& g : gather(xa, xk, 2.5)) { int t = xk[g[0]]; double sh = t ? g.size() / of[t] : 1; if (g.size() < (grid ? 6 : 12) || sh < (grid ? 0.25 : 0.5) || (!grid && !t)) continue; int m = middle(g, [&](int i) { return xa[i]; }); ax.push_back({g.size() > 60 ? bad : small, xa[m], std::sqrt((double)g.size()), say("%zu m2 of wall face exactly along the x or z axis of the model (within 0.1 degrees); %.1f %% of all walls do, chance gives 0.2 %%: the grid of the drawing shows", g.size(), 100 * part), plates[xh[m]].face}); }
        j.r.number("straight.square, m of wall corner measured", all); j.r.number("straight.square, % of corner length within 0.3 degrees of 90", all ? 100 * sq / all : 0, "%.1f"); j.r.number("straight.square, middle miss from 90 in degrees", straightAt(miss, 0.5), "%.2f"); j.r.number("straight.square, % of wall exactly upright", wall ? 100 * plumb / wall : 0, "%.1f"); j.r.number("straight.square, middle lean in degrees", straightAt(lean, 0.5), "%.2f"); j.r.number("straight.axis, % of wall along the axes (chance 0.2)", 100 * part, "%.2f");
        emit("straight.square", rows, "", 0); ground(ax); emit("straight.axis", ax, "", 0);
    }

    void sharp() {
        static const std::set<string> spots = {"door", "gate", "stair", "stairs", "steps", "arch", "room", "opening", "ramp"}; vector<V> doors; for (auto& q : w.places) { bool on = false; for (auto& s : spots) on |= q.what.rfind(s, 0) == 0; if (on) doors.push_back(q.at); }
        vector<V> at; vector<int> key, hit;
        for (size_t i = 0; i < keen.size(); i++) {
            auto& r = keen[i]; if (!doors.empty()) { bool by = false; for (V d : doors) by |= len(d - r.mid) < 3.5; if (!by) continue; } else if (r.length < 1.5) continue;
            V n = w.n[r.face]; V o; for (int k = 0; k < 3; k++) { int g = side[3 * r.face + k]; if (g >= 0 && dot(w.n[g], n) < 0.4) o = w.n[g]; } bool low = false; double high = 0; for (V h : {V{n.x + o.x, 0, n.z + o.z}, n, o}) { h.y = 0; if (len(h) < 0.3) continue; Hit q; V from = r.mid + unit(h) * 0.35 + V{0, 0.1, 0}; if (w.tree.first(from, V{0, -1, 0}, 1e-4, 2.3, q) && q.front && w.n[q.face].y > 0.8) { low = true; high = q.t - 0.1; break; } }
            if (!low || high < 0.05) continue; at.push_back(r.mid); key.push_back(r.tag); hit.push_back((int)i);
        }
        vector<StraightRow> rows; double total = 0; for (auto& g : gather(at, key, 3)) { int m = g[0]; double s = 0; for (int i : g) { s += keen[hit[i]].length; if (keen[hit[i]].length > keen[hit[m]].length) m = i; } total += s; auto& r = keen[hit[m]]; rows.push_back({small, r.mid, r.length, say("%zu knife-sharp stone edges at hand height, %.1f m together, the longest %.1f m without a chip (turns %.0f degrees at once); hands, carts and frost round such edges by 5 to 30 mm", g.size(), s, r.length, r.turn), r.face}); }
        map<int, vector<array<double, 2>>> wear; map<int, int> where; vector<int> keyed(w.p.size(), 0); for (auto& e : edge) if (e.built && e.out && e.turn > 20 && e.turn < 70) keyed[e.a] = keyed[e.b] = 1;
        for (auto& e : edge) if (e.built && e.out && e.turn > 20 && e.turn < 70) for (int f : {e.f, e.g}) { const Face& q = w.f[f]; double l = len(w.p[e.b] - w.p[e.a]), d = 2 * w.area[f] / max(1e-9, l); int o = -1; for (int k = 0; k < 3; k++) if (weld[q[k]] != e.a && weld[q[k]] != e.b) o = weld[q[k]]; if (o >= 0 && keyed[o] && d > 0.003 && d < 0.06 && l > 3 * d && made(stuff(f)) && stuff(f) != Stuff::timber && stuff(f) != Stuff::roof) { int t = piece(f); wear[t].push_back({d, l}); if (!where.count(t)) where[t] = f; } }
        for (auto& [t, v] : wear) { double s = 0, m = 0, d = 0; for (auto& q : v) { s += q[1]; m += q[0] * q[1]; } m /= s; for (auto& q : v) d += q[1] * (q[0] - m) * (q[0] - m); d = std::sqrt(d / s); if (s < 12 || v.size() < 6 || d > 0.08 * m) continue; int f = where[t]; rows.push_back({small, w.mid(f), s, say("the edges are worn by the same %.0f mm everywhere (%.0f m of edge, spread only %.1f mm); real wear is deep at doors and stairs and slight elsewhere", m * 1000, s, d * 1000), f}); }
        emit("straight.sharp", rows, "m of knife-sharp edge", total);
    }

    double x0 = 0, z0 = 0, g = 0.5; int nx = 0, nz = 0; vector<float> high; vector<int> under;
    bool on(int i, int k) const { return i >= 0 && k >= 0 && i < nx && k < nz && under[(size_t)k * nx + i] >= 0; }
    double y(int i, int k) const { return high[(size_t)k * nx + i]; }
    void field() {
        double wide = 0, k = 0; vector<double> e; for (size_t i = 0; i < w.f.size(); i += 7) if (!off[i] && wild((int)i) && w.area[i] < 400 && inNear(w.mid((int)i))) e.push_back(std::sqrt(2 * w.area[i])); (void)k; wide = straightAt(e, 0.5);
        if (e.empty()) return; g = wide > 1.4 ? 2 : 0.5; Columns c; c.build(w, near.lo[0] - g / 2, near.lo[2] - g / 2, near.hi[0] + g / 2, near.hi[2] + g / 2, g, [&](int f) { return !off[f] && wild(f); });
        x0 = c.x0 + g / 2; z0 = c.z0 + g / 2; nx = c.nx; nz = c.nz; high.assign((size_t)nx * nz, 0); under.assign((size_t)nx * nz, -1); for (size_t i = 0; i < high.size(); i++) for (auto q = c.begin((int)i); q != c.end((int)i); q++) if (q->top()) { high[i] = q->y; under[i] = q->id(); break; }
    }
    static int slopeClass(double deg) { return deg < 15 ? 0 : deg < 35 ? 1 : deg < 50 ? 2 : 3; }

    void ground(vector<StraightRow>& rows) {
        if (!nx) return; int far = g < 1 ? 2 : 1; vector<double> asp(360, 0), rid(180, 0); struct Mark { V at; int f; }; vector<Mark> pull; vector<array<float, 2>> sharpest; vector<double> bow;
        vector<float> kap(high.size(), 0), dir(high.size(), 0);
        for (int k = far; k < nz - far; k++) for (int i = far; i < nx - far; i++) {
            bool all = true; for (int a = -1; a <= 1; a++) for (int b = -1; b <= 1; b++) all &= on(i + a * far, k + b * far); if (!all || stuff(under[(size_t)k * nx + i]) == Stuff::road) continue;
            double d = far * g, gx = (y(i + far, k) - y(i - far, k)) / (2 * d), gz = (y(i, k + far) - y(i, k - far)) / (2 * d), s = degrees(std::atan(std::hypot(gx, gz))); if (s > 12 && s < 75) { double a = degrees(std::atan2(gz, gx)) + 180; asp[min(359, (int)a)]++; }
            double xx = (y(i + far, k) - 2 * y(i, k) + y(i - far, k)) / (d * d), zz = (y(i, k + far) - 2 * y(i, k) + y(i, k - far)) / (d * d), xz = (y(i + far, k + far) - y(i - far, k + far) - y(i + far, k - far) + y(i - far, k - far)) / (4 * d * d), m = std::hypot((xx - zz) / 2, xz), h = (xx + zz) / 2; if (m < 0.6 * std::fabs(h)) continue;
            double a = 0.5 * degrees(std::atan2(2 * xz, xx - zz)); if (h < 0) a += 90; size_t c = (size_t)k * nx + i; kap[c] = (float)(std::fabs(h) + m); dir[c] = (float)(a - 180 * std::floor(a / 180)); bow.push_back(kap[c]);
        }
        double cut = straightAt(bow, 0.8); auto pullOf = [](const vector<double>& h, double& share) { int n = (int)h.size(); double in = 0, out = 0; for (int i = 0; i < n; i++) { double a = i + 0.5, m = std::fabs(a - 90 * std::round(a / 90)); (m < 2 ? in : m > 4 && m < 14 ? out : share) += h[i]; } double t = 0; for (double v : h) t += v; share = t ? in / t : 0; return out > 20 ? (in / 4) / (out / 20) : 1.0; };
        double sa = 0, sr = 0; for (size_t c = 0; c < kap.size(); c++) if (kap[c] > cut) rid[min(179, (int)dir[c])]++; double pa = pullOf(asp, sa), pr = pullOf(rid, sr);
        j.r.number("straight.axis, ground slopes facing along the grid, times chance", pa, "%.2f"); j.r.number("straight.axis, creases and ridges along the grid, times chance", pr, "%.2f");
        {
            double tiles = 0; vector<V> at; vector<double> wt; vector<int> fc; int t = max(8, (int)std::lround(16 / g)); for (int k = 0; k + t <= nz; k += t) for (int i = 0; i + t <= nx; i += t) { double in = 0, all = 0; int f = -1; for (int b = 0; b < t; b++) for (int a = 0; a < t; a++) { size_t c = (size_t)(k + b) * nx + i + a; if (kap[c] <= cut) continue; all++; double m = std::fabs(dir[c] - 90 * std::round(dir[c] / 90)); if (m < 2) { in++; f = under[c]; } } tiles += all > 0.1 * t * t; if (all > 0.1 * t * t && in > 0.4 * all) { at.push_back(w.mid(f)); wt.push_back(in); fc.push_back(f); } }
            j.r.number("straight.axis, % of 16 m tiles with creases along the grid", tiles ? 100 * at.size() / tiles : 0, "%.2f"); for (auto& c : clusters(at, wt, 24)) { if (c.members.size() < 3 && pr < 1.8) continue; int m = middle(c.members, [&](int q) { return at[q]; }); rows.push_back({c.members.size() > 3 ? bad : small, at[m], std::sqrt(256.0 * c.members.size()), say("creases and ridges of the ground follow the model grid on about %zu m2: over the whole ground %.1f times more run along x or z than chance gives; real gullies take every direction", c.members.size() * 256, pr), fc[m]}); }
            if (at.empty() && (pa > 1.8 || pr > 1.8)) rows.push_back({small, near.mid(), 1, say("slopes face along the model grid %.1f times and creases run along it %.1f times more often than chance; real ground shows no such pull", pa, pr), -1});
        }
    }

    struct Pattern { V at, n; double size, step, share, even, lag, turn; int waves, face; bool ok; };
    Pattern pattern(int seed, V at, double size) const {
        constexpr int N = 48; double step = size / N; Pattern out{at, {}, size, step, 0, 0, 0, 0, 0, seed, false}; StraightPlate a = plate(seed, at, w.n[seed], size / 8, 0.2, 20000); if (!a.ok) return out; if (size < 20) a = plate(seed, at, a.n, size / 2.5, 0.0, 30000); if (!a.ok) return out;
        V n = a.n, u, v; straightFrame(n, u, v); vector<double> d(N * N), b(N * N); vector<uint8_t> has(N * N, 0); int got = 0; double up = size * 0.35;
        for (int k = 0; k < N; k++) for (int i = 0; i < N; i++) { Hit h; V o = at + u * ((i - N / 2 + 0.5) * step) + v * ((k - N / 2 + 0.5) * step) + n * up; if (w.tree.first(o, -n, 0, 2 * up, h) && h.front && !off[h.face] && wild(h.face)) { d[k * N + i] = up - h.t; has[k * N + i] = 1; got++; } }
        if (got < 0.75 * N * N) return out;
        double m[6][7] = {}; auto base = [&](int i, int k, double* q) { double x = (i - N / 2 + 0.5) / N * 2, z = (k - N / 2 + 0.5) / N * 2; q[0] = 1; q[1] = x; q[2] = z; q[3] = x * x; q[4] = x * z; q[5] = z * z; };
        for (int k = 0; k < N; k++) for (int i = 0; i < N; i++) if (has[k * N + i]) { double q[6]; base(i, k, q); for (int r = 0; r < 6; r++) { for (int c = 0; c < 6; c++) m[r][c] += q[r] * q[c]; m[r][6] += q[r] * d[k * N + i]; } }
        for (int c = 0; c < 6; c++) { int p = c; for (int r = c + 1; r < 6; r++) if (std::fabs(m[r][c]) > std::fabs(m[p][c])) p = r; if (std::fabs(m[p][c]) < 1e-9) return out; for (int q = 0; q < 7; q++) std::swap(m[c][q], m[p][q]); for (int r = 0; r < 6; r++) if (r != c) { double t = m[r][c] / m[c][c]; for (int q = c; q < 7; q++) m[r][q] -= t * m[c][q]; } }
        for (int k = 0; k < N; k++) for (int i = 0; i < N; i++) { double q[6]; base(i, k, q); double s = 0; for (int r = 0; r < 6; r++) s += q[r] * m[r][6] / m[r][r]; d[k * N + i] = has[k * N + i] ? d[k * N + i] - s : 0; }
        vector<double> sum((N + 1) * (N + 1), 0), cnt((N + 1) * (N + 1), 0); for (int k = 0; k < N; k++) for (int i = 0; i < N; i++) { size_t c = (k + 1) * (N + 1) + i + 1; sum[c] = d[k * N + i] + sum[c - 1] + sum[c - N - 1] - sum[c - N - 2]; cnt[c] = has[k * N + i] + cnt[c - 1] + cnt[c - N - 1] - cnt[c - N - 2]; }
        double pow = 0; constexpr int R = 7; for (int k = 0; k < N; k++) for (int i = 0; i < N; i++) { int i0 = max(0, i - R), i1 = min(N, i + R + 1), k0 = max(0, k - R), k1 = min(N, k + R + 1); auto box = [&](const vector<double>& q) { return q[k1 * (N + 1) + i1] - q[k0 * (N + 1) + i1] - q[k1 * (N + 1) + i0] + q[k0 * (N + 1) + i0]; }; b[k * N + i] = has[k * N + i] ? d[k * N + i] - box(sum) / max(1.0, box(cnt)) : 0; pow += b[k * N + i] * b[k * N + i]; }
        double sd = std::sqrt(pow / got); if (sd < step * 0.02) return out; pow = 0; for (auto& q : b) { q = clamp(q, -3 * sd, 3 * sd); pow += q * q; }
        double best = 0; vector<double> keep; for (int t = 0; t < 60; t++) {
            double an = t * pi / 60, c = std::cos(an), s = std::sin(an); vector<double> p(2 * N, 0), q(2 * N, 0); for (int k = 0; k < N; k++) for (int i = 0; i < N; i++) if (has[k * N + i]) { double x = (i - N / 2 + 0.5) * c + (k - N / 2 + 0.5) * s + N; int f = (int)x; p[f] += b[k * N + i]; q[f]++; }
            double e = 0; for (int f = 0; f < 2 * N; f++) if (q[f] > 11) e += p[f] * p[f] / q[f]; e /= pow; if (e > best) { best = e; out.turn = an; keep.clear(); for (int f = 0; f < 2 * N; f++) if (q[f] > 11) keep.push_back(p[f] / q[f]); }
        }
        int L = (int)keep.size(); double mean = 0, var = 0; for (double q : keep) mean += q / L; for (double q : keep) var += (q - mean) * (q - mean); auto cor = [&](int lag) { double s = 0; for (int i = 0; i + lag < L; i++) s += (keep[i] - mean) * (keep[i + lag] - mean); return s / var * L / (L - lag); }; bool low = false; for (int lag = 2; lag < L / 3; lag++) { double c = cor(lag); if (c < 0) low = true; if (low && lag > 2 && c > out.even && 2 * lag < L) { double again = min(c, cor(2 * lag)); if (again > out.even) { out.even = again; out.lag = lag * step; } } }
        double peak = 0; for (double q : keep) peak = max(peak, std::fabs(q)); int sign = 0; for (double q : keep) if (std::fabs(q) > 0.4 * peak && (q > 0 ? 1 : -1) != sign) { sign = q > 0 ? 1 : -1; out.waves++; } out.share = best; out.n = n; out.ok = true; return out;
    }
    void ruled() {
        vector<StraightRow> rows; double tested = 0, struck = 0;
        for (double size : {6.0, 16.0, 48.0}) {
            struct Seed { int f; V at; }; vector<Seed> seeds; Random r(77); double pitch = size * 0.7, due = 0, most = size / 48 * 3.2;
            for (size_t i = 0; i < w.f.size(); i++) { if (off[i] || !wild((int)i) || stuff((int)i) == Stuff::road) continue; if (std::sqrt(2 * w.area[i]) > most) continue; V m = w.mid((int)i); if (!inNear(m, -120) || (size < 8 && fromHome(m) > 40)) continue; due += w.area[i] / (pitch * pitch); if (due >= 1) { due = 0; seeds.push_back({(int)i, m}); } }
            vector<Pattern> ps(seeds.size()); each(seeds.size(), [&](size_t i) { ps[i] = pattern(seeds[i].f, seeds[i].at, size); }, 8);
            vector<double> s, e, many; vector<V> at[2]; vector<int> id[2]; for (size_t i = 0; i < ps.size(); i++) { auto& q = ps[i]; if (!q.ok) continue; tested++; s.push_back(q.share); e.push_back(q.even); if (q.share > 0.6) many.push_back(q.waves); bool even = q.share > 0.5 && q.even > 0.5, one = q.share > 0.72 && q.waves > 5; if (!even && !one) continue; struck++; int k = std::fabs(std::sin(q.turn)) > 0.7; at[k].push_back(q.at); id[k].push_back((int)i); }
            if (!s.empty()) j.r.text(say("straight.ruled %g m squares: one-way share, evenness at middle, 95 %%, 99 %%, most", size), say("%.2f %.2f %.2f %.2f, %.2f %.2f %.2f %.2f of %zu", straightAt(s, 0.5), straightAt(s, 0.95), straightAt(s, 0.99), straightAt(s, 1), straightAt(e, 0.5), straightAt(e, 0.95), straightAt(e, 0.99), straightAt(e, 1), s.size()) + say("; waves in the %zu one-way ones %.0f %.0f %.0f", many.size(), straightAt(many, 0.5), straightAt(many, 0.9), straightAt(many, 1)));
            for (int k = 0; k < 2; k++) for (auto& c : clusters(at[k], {}, size * 1.1)) {
                int m = c.members[0]; for (int q : c.members) if (ps[id[k][q]].share + ps[id[k][q]].even > ps[id[k][m]].share + ps[id[k][m]].even) m = q; auto& p = ps[id[k][m]]; bool steep = p.n.y < 0.8; double a = pitch * pitch * c.members.size(); string look = !steep ? "stripes" : k ? "level ledges or steps" : "upright flutes";
                string gap = p.even > 0.3 ? say(" every %.1f m", p.lag) : ""; rows.push_back({c.members.size() > 2 || (p.share > 0.75 && p.even > 0.6) ? bad : small, p.at, std::sqrt(a), say("%s side by side%s over about %.0f m2: %.0f %% of the relief in a %.0f m square runs one way (real rock and ground 10 to 45 %%), evenness %.2f (real under 0.4)", look.c_str(), gap.c_str(), a, 100 * p.share, size, p.even), p.face});
            }
        }
        vector<V> at; for (auto& r : shelves) at.push_back(r.mid); double total = 0; for (auto& r : shelves) total += r.length;
        for (auto& c : clusters(at, {}, 6)) { int m = c.members[0]; for (int i : c.members) if (shelves[i].length > shelves[m].length) m = i; auto& r = shelves[m]; rows.push_back({r.length > 25 ? bad : small, r.mid, r.length, say("a rock ledge keeps one height within %.2f m for %.0f m (%zu such here); real beds dip and break off every few metres", r.drop, r.length, c.members.size()), r.face}); }
        j.r.number("straight.ruled squares tested", tested); j.r.number("straight.ruled, % of squares struck", tested ? 100 * struck / tested : 0, "%.2f"); emit("straight.ruled", rows, "m of level rock ledge", total);
    }

    static constexpr double scales[6] = {0.5, 1, 2, 4, 8, 16};
    static double real(int slope, int s, int which) {
        static const double t[4][6][3] = {{{4, 10, 45}, {7, 19, 100}, {6, 30, 130}, {14, 90, 390}, {28, 250, 1100}, {45, 500, 3400}}, {{6, 17, 110}, {12, 35, 330}, {12, 63, 216}, {27, 179, 750}, {70, 423, 1980}, {160, 1000, 6500}},
            {{10, 28, 110}, {20, 58, 280}, {25, 98, 276}, {55, 265, 809}, {95, 630, 2400}, {240, 1350, 6800}}, {{17, 50, 160}, {37, 110, 420}, {63, 163, 520}, {96, 456, 1454}, {212, 1090, 5000}, {600, 2240, 18000}}};
        return t[slope][s][which];
    }
    void smooth() {
        vector<StraightRow> rows; if (!nx) { emit("straight.smooth", rows, "", 0); return; }
        int t = max(4, (int)std::lround(16 / g)); struct Tile { V at; int f, slope; double b[6]; int bad; bool ok; }; int tx = nx / t, tz = nz / t; vector<Tile> tile((size_t)max(0, tx) * max(0, tz));
        each(tile.size(), [&](size_t id) {
            Tile& q = tile[id]; q = {{}, -1, 0, {}, 0, false}; int i0 = (int)(id % tx) * t, k0 = (int)(id / tx) * t, n = 0; vector<double> sl; vector<double> b[6];
            for (int k = k0; k < k0 + t; k++) for (int i = i0; i < i0 + t; i++) {
                if (!on(i, k)) continue; Stuff s = stuff(under[(size_t)k * nx + i]); if (s == Stuff::road || s == Stuff::water) continue; n++; int l = max(1, (int)std::lround(2 / g)); if (!on(i - l, k) || !on(i + l, k) || !on(i, k - l) || !on(i, k + l)) continue;
                double dip = std::atan(std::hypot(y(i + l, k) - y(i - l, k), y(i, k + l) - y(i, k - l)) / (2 * l * g)); sl.push_back(degrees(dip)); double c = std::cos(dip);
                for (int s2 = 0; s2 < 6; s2++) { double h = scales[s2] / g; if (h < 0.99) continue; int m = (int)std::lround(h); if (on(i - m, k) && on(i + m, k)) b[s2].push_back(std::fabs(y(i - m, k) + y(i + m, k) - 2 * y(i, k)) / 2 * c); if (on(i, k - m) && on(i, k + m)) b[s2].push_back(std::fabs(y(i, k - m) + y(i, k + m) - 2 * y(i, k)) / 2 * c); }
            }
            if (n < 0.6 * t * t || (int)sl.size() < t * t / 2) return; int ci = i0 + t / 2, ck = k0 + t / 2; for (int a = 0; a < t / 2 && !on(ci, ck); a++) ci++; if (!on(ci, ck)) return; q.at = {x0 + ci * g, y(ci, ck), z0 + ck * g}; q.f = under[(size_t)ck * nx + ci]; q.slope = slopeClass(straightAt(sl, 0.5)); for (int s = 0; s < 6; s++) q.b[s] = (int)b[s].size() > t * t / 2 ? straightAt(b[s], 0.5) : -1; q.ok = true;
        }, 4);
        for (int c = 0; c < 4; c++) { string say1; size_t n = 0; for (int s = 0; s < 6; s++) { vector<double> v; for (auto& q : tile) if (q.ok && q.slope == c && q.b[s] >= 0) v.push_back(q.b[s] * 1000); n = max(n, v.size()); if (!v.empty()) say1 += say("  %gm: %.0f %.0f %.0f", scales[s], straightAt(v, 0.01), straightAt(v, 0.5), straightAt(v, 0.99)); } static const char* nm[] = {"under 15", "15 to 35", "35 to 50", "over 50"}; if (n) j.r.text(say("straight.smooth %s degrees, bend mm low 1 %%, middle, high 1 %%", nm[c]), say1 + say("  (%zu tiles)", n)); }
        double count = 0, low = 0, rough = 0; vector<V> at[2]; vector<int> id[2];
        for (size_t i = 0; i < tile.size(); i++) { auto& q = tile[i]; if (!q.ok || fromHome(q.at) > 80) continue; count++; for (int s = 0; s < 6; s++) { if (q.b[s] < 0 || real(q.slope, s, 1) <= 0) continue; if (q.b[s] * 1000 < min(real(q.slope, s, 1) / 3, real(q.slope, s, 0))) q.bad |= 1 << s; if (q.b[s] * 1000 > max(real(q.slope, s, 1) * 3, real(q.slope, s, 2))) q.bad |= 64 << s; } for (int k = 0; k < 2; k++) if (q.bad >> (6 * k) & 63) { at[k].push_back(q.at); id[k].push_back((int)i); (k ? rough : low)++; } }
        for (int k = 0; k < 2; k++) for (auto& c : clusters(at[k], {}, 24)) {
            int votes[6] = {}, top = 0; for (int i : c.members) for (int s = 0; s < 6; s++) votes[s] += tile[id[k][i]].bad >> (6 * k + s) & 1; for (int s = 0; s < 6; s++) if (votes[s] > votes[top]) top = s; int m = -1; for (int i : c.members) if ((tile[id[k][i]].bad >> (6 * k + top) & 1) && (m < 0 || (k ? tile[id[k][i]].b[top] > tile[id[k][m]].b[top] : tile[id[k][i]].b[top] < tile[id[k][m]].b[top]))) m = i;
            auto& q = tile[id[k][m]]; string list; for (int s = 0; s < 6; s++) if (votes[s] * 3 > (int)c.members.size()) list += (list.empty() ? "" : ", ") + say("%g", scales[s]); double a = 256.0 * c.members.size();
            rows.push_back({c.members.size() > 3 ? bad : small, q.at, std::sqrt(a), say("%s on %.0f m2 at a scale of %s m: over %g m the ground bends %.0f mm, real land this steep about %.0f mm%s", k ? "too rough" : "smooth, no detail,", a, list.c_str(), scales[top], q.b[top] * 1000, real(q.slope, top, 1), scales[top] < 2 ? " (carried down from 2 m by the usual power law and checked with scans)" : ""), q.f});
        }
        j.r.number("straight.smooth tiles of 16 m within 80 m", count); j.r.number("straight.smooth, % of tiles too smooth", count ? 100 * low / count : 0, "%.1f"); j.r.number("straight.smooth, % of tiles too rough", count ? 100 * rough / count : 0, "%.1f"); emit("straight.smooth", rows, "", 0);
    }

    void all() {
        double t = clockNow(); auto lap = [&](const char* s) { double n = clockNow(); if (j.get("laps", 0)) j.r.number(string("straight lap ") + s, n - t, "%.1f s"); t = n; };
        prepare(); lap("prepare"); flat(); lap("flat"); edges(); lap("edges"); line(); level(); lap("level"); field(); lap("field"); square(); lap("square and axis"); sharp(); lap("sharp"); ruled(); lap("ruled"); smooth(); lap("smooth");
    }
};

inline void straightRun(Job& j) { double k = j.get("scale", 1); if (k != 1) { for (auto& p : j.w.p) p = p * k; j.w.ready(); } if (j.w.f.empty()) return; Straight s(j); s.all(); }

inline double straightNoise(V p, int seed) {
    auto h = [&](int64_t a, int64_t b, int64_t c) { uint64_t s = (uint64_t)a * 73856093ull ^ (uint64_t)b * 19349663ull ^ (uint64_t)c * 83492791ull ^ (uint64_t)seed * 2654435761ull; s = (s ^ (s >> 30)) * 0xBF58476D1CE4E5B9ull; s = (s ^ (s >> 27)) * 0x94D049BB133111EBull; return (double)((s ^ (s >> 31)) >> 11) / 4503599627370496.0 - 1; };
    double i[3], f[3], s = 0; for (int k = 0; k < 3; k++) { i[k] = std::floor(p[k]); f[k] = p[k] - i[k]; f[k] = f[k] * f[k] * (3 - 2 * f[k]); } for (int c = 0; c < 8; c++) s += h((int64_t)i[0] + (c & 1), (int64_t)i[1] + (c >> 1 & 1), (int64_t)i[2] + (c >> 2)) * (c & 1 ? f[0] : 1 - f[0]) * (c & 2 ? f[1] : 1 - f[1]) * (c & 4 ? f[2] : 1 - f[2]); return s;
}
inline double straightRough(V p, double top, double low, int seed) { double s = 0; for (double l = top; l > low; l /= 2) { double a = l * 1.7 + seed; s += l * straightNoise(V{(p.x * std::cos(a) - p.z * std::sin(a)) / l, p.y / l + a, (p.x * std::sin(a) + p.z * std::cos(a)) / l}, seed); } return s; }
struct StraightShape { V at, size; double step = 0.2, amp = 0, turn = 0, tip = 0, skew = 0; int kind = 2, tag = 0; };
inline void straightBlock(World& w, const StraightShape& s) {
    int n[3]; for (int k = 0; k < 3; k++) n[k] = max(1, (int)std::lround(s.size[k] / s.step)); map<array<int, 3>, int> id; bool flip = false;
    auto point = [&](array<int, 3> c) { auto it = id.find(c); if (it != id.end()) return it->second; V q; for (int k = 0; k < 3; k++) q[k] = s.size[k] * ((double)c[k] / n[k] - 0.5); V o = q + V{(double)s.tag * 13, 0, 7}; if (s.amp > 0) q = q + V{straightRough(o, 4, 0.2, 3), straightRough(o, 4, 0.2, 4), straightRough(o, 4, 0.2, 5)} * s.amp; q.x += s.skew * q.z; double a = q.y, b = q.z; q.y = a * std::cos(s.tip) - b * std::sin(s.tip); q.z = a * std::sin(s.tip) + b * std::cos(s.tip); a = q.x; b = q.z; q.x = a * std::cos(s.turn) - b * std::sin(s.turn); q.z = a * std::sin(s.turn) + b * std::cos(s.turn); return id[c] = w.addPoint(q + s.at); };
    for (int k = 0; k < 3; k++) for (int e = 0; e < 2; e++) { int a = (k + 1) % 3, b = (k + 2) % 3; for (int i = 0; i < n[a]; i++) for (int l = 0; l < n[b]; l++) { array<int, 3> c[4]; for (int m = 0; m < 4; m++) { c[m][k] = e * n[k]; c[m][a] = i + (m == 1 || m == 2); c[m][b] = l + (m >= 2); } int p[4]; for (int m = 0; m < 4; m++) p[m] = point(c[m]); bool out = (e == 1) != flip; for (int t = 1; t < 3; t++) out ? w.addFace(p[0], p[t], p[t + 1], s.kind, s.tag) : w.addFace(p[0], p[t + 1], p[t], s.kind, s.tag); } }
}
inline void straightNames(World& w) { int i = 0; for (const char* n : {"turf", "cliff", "wall_face", "paving", "dressed", "road", "timber"}) { w.kindName[i] = n; w.kindStuff[i++] = stuffNamed(n); } for (int t = 1; t < 90; t++) { w.tagName[t] = say("wall/%d", t); w.tagOwner[t] = "curtain"; } }
inline double straightLand(double x, double z) { return 0.13 * straightRough({x, 0, z}, 40, 0.4, 9) + 0.12 * x; }
struct StraightTold : Report { StraightTold() {} StraightTold(World& w, bool mirror = false) { run(w, mirror); } void run(World& w, bool mirror) { if (mirror) { for (auto& p : w.p) p.x = -p.x; for (auto& f : w.f) std::swap(f.b, f.c); } w.ready(); Job j{w, *this, {}, {}, ""}; straightRun(j); } };

inline bool straightTest() {
    Exam e("straight"); auto list = [](const Report& r, int n = 6) { for (auto& f : r.list) if (n-- > 0) fprintf(stderr, "       %s (%.1f %.1f %.1f) %s\n", f.check.c_str(), f.at.x, f.at.y, f.at.z, f.what.c_str()); };
    for (int m = 0; m < 2; m++) {
        V o = m ? V{238, 71, -241} : V{}; double s = m ? -1 : 1; string side = m ? " (far out, mirrored)" : ""; World w; straightNames(w); w.addGround(o.x - 50, o.z - 40, o.x + 50, o.z + 40, 0.5, [&](double x, double z) { return o.y + straightLand(x - o.x, z - o.z); });
        auto ground = [&](double x, double z) { return o + V{x, straightLand(x, z), z}; };
        straightBlock(w, {ground(-25, 0) + V{0, 1, 0}, {7, 8, 3}, 0.15, 0.03, 0.4, 0.02, 0.05, 2, 1}); straightBlock(w, {ground(-8, -20) + V{0, 1, 0}, {8, 7, 4}, 0.15, 0.03, 1.1, -0.03, -0.04, 2, 2}); { World c = w; StraightTold r(c, m); e.expect(r.list.empty(), say("rough walls on rough ground raise nothing, got %zu", r.list.size()) + side); list(r); }
        V a = ground(20, 5) + V{0, 2, 0}, b = ground(5, 22) + V{0, 2.5, 0}; straightBlock(w, {a, {8, 9, 4}, 0.25, 0, 0, 0, 0, 2, 3}); straightBlock(w, {b, {7, 3, 6}, 0.25, 0, 0.6, 0.35, 0, 4, 4}); StraightTold r(w, m); auto at = [&](V q) { return m ? V{-q.x, q.y, q.z} : q; }; (void)s;
        e.expect(r.found("straight.flat", at(a), 6) && r.found("straight.line", at(a), 7), "flat box: faces and edges found" + side); e.expect(r.found("straight.level", at(a), 7), "flat box: level top found" + side); e.expect(r.found("straight.square", at(a), 7), "flat box: square corners found" + side); e.expect(r.found("straight.axis", at(a), 7), "flat box: faces along the axes found" + side); e.expect(r.found("straight.sharp", at(a), 7), "flat box: sharp edge at hand height found" + side);
        e.expect(r.found("straight.flat", at(b), 6) && r.found("straight.line", at(b), 7), "tilted block: faces and edges found" + side); bool clean = true; for (auto& f : r.list) clean &= len(f.at - at(a)) < 9 || len(f.at - at(b)) < 9; e.expect(clean, "nothing told of the rough walls beside them" + side); if (!clean || r.list.empty()) list(r, 30);
    }
    {
        World w; straightNames(w); w.addGround(-60, -60, 60, 60, 1, straightLand); Random q(3); for (int i = 0; i < 64; i++) { double x = -50 + (i % 8) * 14, z = -50 + (i / 8) * 14; straightBlock(w, {{x, straightLand(x, z) + 1.5 + 0.0137 * i, z}, {4, 7, 3}, 0.5, 0, q.in(0, 3), q.in(0.01, 0.03), 0.06, 2, i + 1}); } StraightTold r(w); string n; for (auto& k : r.numbers) if (k.first == "straight.flat places in all") n = k.second;
        e.expect(r.count("straight.flat") == 40 && n == "64", say("64 flat blocks: 40 told, all counted (%zu, %s)", r.count("straight.flat"), n.c_str()));
    }
    {
        World w; straightNames(w); w.addGround(-60, -60, 60, 60, 1, straightLand); for (int i = 0; i < 5; i++) straightBlock(w, {{-40.0 + 20 * i, 6, 10.0 * (i % 2)}, {3, 30, 3}, 0.5, 0, 0.3 * i, 0, 0.05, 2, i + 1}); for (int i = 0; i < 4; i++) { static const double px[] = {1, 1, 0.98, -0.98, -1, -1, -0.98, 0.98}, pz[] = {-0.98, 0.98, 1, 1, 0.98, -0.98, -1, -1}; int b = (int)w.p.size(); for (int k = 0; k <= 24; k++) for (int q = 0; q < 8; q++) w.addPoint({-40.0 + 20 * i + px[q], k * 0.5 - 4 + 0.7 * i, -35 + pz[q]}); for (int k = 0; k < 24; k++) for (int q = 0; q < 8; q++) { int c = b + 8 * k + q, d = b + 8 * k + (q + 1) % 8; w.addFace(c, c + 8, d + 8, 2, 9); w.addFace(c, d + 8, d, 2, 9); } } StraightTold r(w); bool same = false, wear = false; for (auto& f : r.list) { same |= f.what.find("5 parts") != string::npos; wear |= f.what.find("worn by the same") != string::npos; }
        e.expect(same, "five towers with tops at one height found"); e.expect(wear, "edges worn by the same width everywhere found"); if (!wear || !same) list(r, 40);
    }
    {
        World w; straightNames(w); w.addGround(-60, -60, 60, 60, 0.5, [](double x, double z) { double k = clamp((std::hypot(x - 12, z) - 9) / 3, 0, 1); return k * straightLand(x, z) + (1 - k) * 0.03 * x + straightNoise({x, 0, z}, 2) * 0.001; }, 5); straightBlock(w, {{-12, 2, 0}, {6, 8, 5}, 0.15, 0.03, 0.4, 0.02, 0.05, 2, 1}); straightBlock(w, {{12, 0, 26}, {40, 12, 3}, 0.2, 0.03, 0.05, 0.02, 0.05, 2, 2}); StraightTold r(w); bool yard = false; for (auto& f : r.list) yard |= f.check == "straight.level" && f.what.find("yard") == 0 && len(f.at - V{12, 0.4, 0}) < 8; e.expect(yard, "level yard found"); if (!yard) list(r, 20);
    }
    for (int k = 0; k < 6; k++) {
        static const char* nm[] = {"natural slope raises nothing", "upright flutes 2 m wide on a cliff found", "level steps every 3 m found", "slanting stripes on a slope found", "ground with no detail found", "creases along the grid found"}; static const char* kd[] = {"straight", "straight.ruled", "straight.ruled", "straight.ruled", "straight.smooth", "straight.axis"};
        World w; straightNames(w); w.addGround(-64, -64, 64, 64, 0.5, [&](double x, double z) {
            double a = 0.3, c = std::cos(a), s = std::sin(a), u = x * c + z * s, v = -x * s + z * c, r = straightLand(x, z) - 0.12 * x; auto tri = [](double t) { return std::fabs(t - std::floor(t) - 0.5) * 4 - 1; }; bool in = std::fabs(x) < 26 && std::fabs(z) < 26;
            if (k == 0) return r + 0.5 * v; if (k == 1) return r * 0.6 + 1.6 * v + (in ? 0.9 * tri(u / 2) : 0); if (k == 2) { double t = (0.8 * v + 0.25 * r) / 3, f = t - std::floor(t); return in ? 3 * (std::floor(t) + clamp(f * 4 - 1.5, 0, 1)) + 0.1 * r : 3 * t + r; } if (k == 3) return r + 0.3 * v + (in ? 0.35 * tri((u + v) / 4) : 0); if (k == 4) return in ? 0.3 * v + 0.5 * std::sin(u / 15) : r + 0.3 * v; return r + 0.2 * v + (in ? 1.1 * tri(std::round(x) / 7) + 1.1 * tri(std::round(z) / 9) : 0); }, k == 1 ? 1 : 0);
        StraightTold r(w); bool ok = k ? r.found(kd[k], {0, 0, 0}, 45) : r.list.empty(); e.expect(ok, nm[k]); if (!ok) list(r, 8); if (!ok) for (auto& n : r.numbers) if (n.first.find("ruled") != string::npos || n.first.find("smooth") != string::npos || n.first.find("times") != string::npos) fprintf(stderr, "       %s: %s\n", n.first.c_str(), n.second.c_str());
    }
    { World w; w.addBox({-4, 0, -3}, {4, 6, 3}); w.addGround(-20, -20, 20, 20, 1, [](double x, double z) { return straightLand(x, z); }); StraightTold r(w); e.expect(r.found("straight.flat", {0, 3, 0}, 6), "a box without names, places or plan is still found"); World v; StraightTold q(v); e.expect(q.list.empty(), "an empty world is fine"); }
    return e.done();
}
static Enlist straightEntry("straight", "anything straighter, flatter, squarer, more level, more even or smoother than old masonry and real rock", straightRun, straightTest);
}
