#pragma once
#include "break.hpp"

namespace brk {
template <class T> inline vector<T> throughGather(size_t n, const function<void(size_t, vector<T>&)>& body, size_t block = 2048) {
    size_t m = (n + block - 1) / block; vector<vector<T>> part(m);
    each(m, [&](size_t b) { for (size_t i = b * block, e = min(n, i + block); i < e; i++) body(i, part[b]); }, 1);
    size_t total = 0; for (auto& q : part) total += q.size();
    vector<T> out; out.reserve(total); for (auto& q : part) { out.insert(out.end(), q.begin(), q.end()); vector<T>().swap(q); } return out;
}
inline int throughTop(vector<int>& up, int i) { while (up[i] != i) { up[i] = up[up[i]]; i = up[i]; } return i; }
inline void throughJoin(vector<int>& up, int a, int b) { a = throughTop(up, a); b = throughTop(up, b); if (a < b) up[b] = a; else up[a] = b; }
inline string throughAt(V q) { return say("(%.1f, %.1f, %.1f)", q.x, q.y, q.z); }
inline string throughSize(double m) { return m < 0.0095 ? say("%.1f mm", m * 1000) : m < 0.995 ? say("%.0f cm", m * 100) : say("%.1f m", m); }
inline string throughArea(double a) { return a < 0.0995 ? say("%.0f cm2", max(1.0, a * 1e4)) : say("%.2f m2", a); }
inline string throughWho(const World& w, int f) { if (f < 0) return "?"; return w.named() && w.kind.size() ? w.name(f) + " of " + w.owner(f) : say("face %d", f); }

struct ThroughSpot { V at; double weight = 1, deep = 0; int face = -1, other = -1, mark = 0; V dir; V eye; vector<int> tie; };
struct ThroughWord { int grade = 0; double size = 0; string text; int face = -1; V at; };
inline vector<Cluster> throughGroups(const vector<ThroughSpot>& s, double gap, double most) {
    vector<V> at; vector<double> weight; for (auto& q : s) { at.push_back(q.at); weight.push_back(q.weight); }
    auto g = clusters(at, weight, gap); vector<int> up(g.size()); std::iota(up.begin(), up.end(), 0); std::unordered_map<int, int> first;
    for (size_t i = 0; i < g.size(); i++) for (int m : g[i].members) for (int t : s[m].tie) { auto f = first.emplace(t, (int)i); if (f.second) continue; int a = throughTop(up, (int)i), b = throughTop(up, f.first->second); if (a == b) continue; Box both = g[a].box; both.add(g[b].box); if (len(both.span()) > most) continue; throughJoin(up, a, b); g[throughTop(up, a)].box = both; }
    vector<Cluster> out; vector<int> id(g.size(), -1);
    for (size_t i = 0; i < g.size(); i++) { int t = throughTop(up, (int)i); if (id[t] < 0) { id[t] = (int)out.size(); out.push_back({}); } auto& o = out[id[t]]; o.mid = o.mid + g[i].mid * g[i].weight; o.weight += g[i].weight; o.box.add(g[i].box); o.members.insert(o.members.end(), g[i].members.begin(), g[i].members.end()); }
    for (auto& o : out) o.mid = o.weight > 0 ? o.mid * (1 / o.weight) : o.box.mid();
    return out;
}
inline size_t throughTell(Report& r, const string& kind, const vector<ThroughSpot>& s, double gap, const function<ThroughWord(const Cluster&)>& word, size_t most = 40, double wide = 15) {
    auto g = throughGroups(s, gap, wide); vector<ThroughWord> said(g.size());
    each(g.size(), [&](size_t i) { int near = g[i].members[0]; for (int m : g[i].members) if (len(s[m].at - g[i].mid) < len(s[near].at - g[i].mid)) near = m; said[i] = word(g[i]); if (said[i].face < 0) { said[i].face = s[near].face; said[i].at = s[near].at; } }, 1);
    vector<ThroughWord> keep; int grade[4] = {}; for (auto& q : said) { grade[q.grade]++; if (q.grade > 0) keep.push_back(std::move(q)); }
    std::stable_sort(keep.begin(), keep.end(), [](const ThroughWord& a, const ThroughWord& b) { return a.grade != b.grade ? a.grade > b.grade : a.size > b.size; });
    for (size_t i = 0; i < keep.size() && i < most; i++) r.fault(kind, keep[i].grade, keep[i].at, keep[i].size, keep[i].text, "?", keep[i].face);
    r.text(kind + " places", say("%zu (blocks %d, bad %d, small %d), listed %zu, too small to list %d", keep.size(), grade[3], grade[2], grade[1], min(most, keep.size()), grade[0]));
    return keep.size();
}

struct ThroughSkin {
    struct Edge { int a, b, face, other, loop; };
    struct Fold { int a, b; V at; float turn, area; bool blade; };
    struct Loop { Box box; double length = 0, wide = 0; V turn; int face = -1; bool outer = false; };
    const World& w; vector<uint8_t> off; vector<int> weld, body; vector<uint32_t> start; vector<int> fan;
    vector<double> bodyArea; vector<Box> bodyBox; vector<int> bodyCount; vector<uint8_t> bodyTurned;
    vector<Edge> open, turned; vector<Fold> fold; vector<Loop> loop; bool under = false, sheet = false; double whole = 0;
    explicit ThroughSkin(const World& world) : w(world) {}
    bool rim(V q) const { return (under || sheet) && min(min(q.x - w.box.lo[0], w.box.hi[0] - q.x), min(q.z - w.box.lo[2], w.box.hi[2] - q.z)) < 0.3; }
    ThroughSpot spot(V at, double weight, double deep, int a, int b) const { ThroughSpot t; t.at = at; t.weight = max(1e-9, weight); t.deep = deep; t.face = a; t.other = b; V u = b < 0 ? w.n[a] : w.n[a] + w.n[b]; t.dir = len(u) > 0.05 ? unit(u) : w.n[a]; for (int f : {a, b}) if (f >= 0) for (int i = 0; i < 3; i++) t.tie.push_back(weld[w.f[f][i]]); return t; }
    double height(int f) const { const Face& q = w.f[f]; double l = max(len(w.p[q.a] - w.p[q.b]), max(len(w.p[q.b] - w.p[q.c]), len(w.p[q.c] - w.p[q.a]))); return l > 0 ? 2 * w.area[f] / l : 0; }

    void welded() {
        size_t n = w.p.size(), size = 16; while (size < 2 * n) size *= 2; vector<int> slot(size, -1); weld.resize(n);
        for (size_t i = 0; i < n; i++) {
            int64_t k[3]; for (int d = 0; d < 3; d++) k[d] = std::llround(w.p[i][d] * 1e5);
            uint64_t h = (uint64_t)k[0] * 0x9E3779B97F4A7C15ull ^ (uint64_t)k[1] * 0xC2B2AE3D27D4EB4Full ^ (uint64_t)k[2] * 0x165667B19E3779F9ull; h ^= h >> 29; size_t at = h & (size - 1);
            for (;;) { int o = slot[at]; if (o < 0) { slot[at] = (int)i; weld[i] = (int)i; break; } bool same = true; for (int d = 0; d < 3; d++) same &= std::llround(w.p[o][d] * 1e5) == k[d]; if (same) { weld[i] = o; break; } at = (at + 1) & (size - 1); }
        }
    }
    void build() {
        size_t n = w.f.size(); welded(); off.assign(n, 0);
        for (size_t i = 0; i < n; i++) { int a = weld[w.f[i].a], b = weld[w.f[i].b], c = weld[w.f[i].c]; if (a == b || b == c || a == c) off[i] = 2; else if (w.kind[i] == 255 || w.stuff((int)i) == Stuff::skirt) { off[i] = 1; under = true; } else whole += w.area[i]; }
        start.assign(w.p.size() + 1, 0); for (size_t i = 0; i < n; i++) if (off[i] != 2) for (int k = 0; k < 3; k++) start[weld[w.f[i][k]] + 1]++;
        for (size_t i = 0; i < w.p.size(); i++) start[i + 1] += start[i];
        fan.resize(start.back()); { vector<uint32_t> at(start.begin(), start.end() - 1); for (size_t i = 0; i < n; i++) if (off[i] != 2) for (int k = 0; k < 3; k++) fan[at[weld[w.f[i][k]]]++] = (int)i; }
        struct Note { int f, g, a, b, what; float turn; };
        const double sharp = std::cos(165 * pi / 180);
        auto notes = throughGather<Note>(n, [&](size_t i, vector<Note>& out) {
            if (off[i] == 2) return; int f = (int)i;
            for (int k = 0; k < 3; k++) {
                int a = weld[w.f[f][k]], b = weld[w.f[f][(k + 1) % 3]], same = 0, against = 0, other = -1;
                for (uint32_t s = start[a]; s < start[a + 1]; s++) {
                    int g = fan[s]; if (g == f) continue; int way = 0; for (int q = 0; q < 3; q++) { int u = weld[w.f[g][q]], v = weld[w.f[g][(q + 1) % 3]]; if (u == a && v == b) way = 1; else if (u == b && v == a) way = -1; }
                    if (!way) continue; (way > 0 ? same : against)++; other = g;
                    if (g > f && !off[f] && !off[g]) { double c = dot(w.n[f], w.n[g]) * (way > 0 ? -1 : 1); if (c < sharp && min(height(f), height(g)) > 0.003) out.push_back({f, g, a, b, 3, (float)degrees(std::acos(clamp(c, -1, 1)))}); }
                }
                if (!same && !against) out.push_back({f, -1, a, b, 0, 0});
                else if (against == 1 && !same) { if (f < other) out.push_back({f, other, a, b, 1, 0}); }
                else if (!against && same) out.push_back({f, other, a, b, 2, 0});
            }
        });
        vector<int> up(n); std::iota(up.begin(), up.end(), 0);
        for (auto& q : notes) {
            if (q.what == 1) throughJoin(up, q.f, q.g);
            else if (q.what == 0) open.push_back({q.a, q.b, q.f, -1, -1}); else if (q.what == 2) turned.push_back({q.a, q.b, q.f, q.g, -1});
            else { V m = (w.p[q.a] + w.p[q.b]) * 0.5; auto lift = [&](int f, int g) { for (int k = 0; k < 3; k++) { int v = weld[w.f[g][k]]; if (v != q.a && v != q.b) return dot(w.n[f], w.p[v] - m); } return 1e9; }; double u = lift(q.f, q.g), v = lift(q.g, q.f); if (min(std::fabs(u), std::fabs(v)) < 0.05) fold.push_back({q.f, q.g, m, q.turn, (float)min(w.area[q.f], w.area[q.g]), u < 0}); }
        }
        vector<Note>().swap(notes);
        body.assign(n, -1); int bodies = 0; vector<int> id(n, -1);
        for (size_t i = 0; i < n; i++) { if (off[i] == 2) continue; int t = throughTop(up, (int)i); if (id[t] < 0) id[t] = bodies++; body[i] = id[t]; }
        bodyArea.assign(bodies, 0); bodyBox.resize(bodies); bodyCount.assign(bodies, 0); bodyTurned.assign(bodies, 0);
        for (size_t i = 0; i < n; i++) if (body[i] >= 0) { int b = body[i]; if (off[i] != 1) bodyArea[b] += w.area[i]; bodyCount[b]++; for (int k = 0; k < 3; k++) bodyBox[b].add(w.p[w.f[i][k]]); }
        for (auto& e : turned) bodyTurned[body[e.face]] = 1;
        loops();
    }
    void loops() {
        std::unordered_map<int, int> name; vector<int> up; auto of = [&](int v) { auto i = name.emplace(v, (int)up.size()); if (i.second) up.push_back((int)up.size()); return i.first->second; };
        for (auto& e : open) { int a = of(e.a), b = of(e.b); throughJoin(up, a, b); }
        std::unordered_map<int, int> number;
        for (auto& e : open) { int t = throughTop(up, name[e.a]); auto i = number.emplace(t, (int)loop.size()); if (i.second) loop.push_back({}); e.loop = i.first->second; Loop& l = loop[e.loop]; l.box.add(w.p[e.a]); l.box.add(w.p[e.b]); l.length += len(w.p[e.a] - w.p[e.b]); if (l.face < 0) l.face = e.face; V o = w.p[w.f[l.face].a]; l.turn = l.turn + cross(w.p[e.a] - o, w.p[e.b] - o); }
        for (auto& l : loop) { int b = body[l.face]; l.wide = l.length > 0 ? min(2 * len(l.turn) / l.length, len(l.box.span())) : 0; l.outer = !under && bodyArea[b] >= 0.1 * whole && len(l.box.span()) >= 0.5 * len(bodyBox[b].span()); sheet |= l.outer; }
    }
};

inline Box throughCastle(const Job& j) {
    const World& w = j.w; vector<float> x[2], all[2]; for (size_t i = 0; i < w.f.size(); i++) { V m = w.mid((int)i); bool built = w.kind.size() && made(w.stuff((int)i)); for (int d = 0; d < 2; d++) { all[d].push_back((float)m[2 * d]); if (built) x[d].push_back((float)m[2 * d]); } }
    Box b = w.box; if (!j.plan["ring"].items.empty()) return j.castle();
    for (int d = 0; d < 2; d++) { auto& q = x[0].size() * 50 > w.f.size() ? x[d] : all[d]; size_t n = q.size(), k = n / 100; if (n < 5000) continue; std::nth_element(q.begin(), q.begin() + k, q.end()); double lo = q[k]; std::nth_element(q.begin(), q.end() - 1 - k, q.end()); double hi = q[n - 1 - k], far = 0.1 * (hi - lo); b.lo[2 * d] = max(b.lo[2 * d], lo - far); b.hi[2 * d] = min(b.hi[2 * d], hi + far); } return b;
}
static const V throughWay[6] = {{0.013, 1, 0.021}, {0.83, 0.47, 0.11}, {-0.79, 0.52, 0.17}, {0.09, 0.44, 0.86}, {-0.13, 0.49, -0.84}, {0.021, -1, -0.017}};
inline int throughWind(const World& w, V q, V d) { static thread_local vector<Hit> h; w.tree.all(q, d, 1e-9, 1e9, h); int s = 0; for (auto& k : h) s += k.front ? -1 : 1; return s; }
inline int throughState(const World& w, V q) {
    int a = throughWind(w, q, throughWay[0]); if (!a) return 0; int in = a > 0, out = a < 0;
    for (int i = 1; i < 6; i++) { a = throughWind(w, q, throughWay[i]); in += a > 0; out += a < 0; if (i > in && i > out) return 0; }
    return in >= 5 ? 1 : out >= 5 ? -1 : 0;
}
inline double throughDepth(const World& w, V q, V n) {
    static thread_local vector<Hit> h; if (!throughState(w, q)) return 0; double best = 1e9;
    for (int i = 0; i < 8; i++) { V d = i < 6 ? unit(throughWay[i]) : i == 6 ? n : -n; w.tree.all(q, d, 1e-9, 1e9, h); int s = 0; for (auto& k : h) s += k.front ? -1 : 1; if (!s) continue; bool up = s > 0; for (auto& k : h) { s += k.front ? 1 : -1; if (up ? s <= 0 : s >= 0) { best = min(best, k.t); break; } } }
    return best > 1e8 ? 0 : best;
}
inline double throughShare(const Cluster& c, size_t most, const function<bool(int, size_t)>& see) { size_t step = max((size_t)1, c.members.size() / most), all = 0, got = 0; for (size_t i = 0; i < c.members.size(); i += step) { all++; got += see(c.members[i], i); } return got / (double)all; }
inline double throughShown(const World& w, V at, V n, uint64_t seed) {
    Random r(seed + 5); int good = 0, back = 0; const int k = 12; V from = at + n * 0.003; Hit h; if (throughState(w, from)) return 0;
    for (int i = 0; i < k; i++) { V d = i ? r.hemisphere(n) : n; bool got = w.tree.first(from, d, 1e-6, 60, h); good += !got || (h.front && h.t > 0.5); back += got && !h.front; }
    return back > 2 ? 0 : good / (double)k;
}

struct ThroughMeet { int a, b; V at; float length, past; };
struct ThroughTwin { int a, b; V at; float area, gap; bool same; };
struct ThroughPairs { vector<ThroughMeet> cut; vector<ThroughTwin> twin; };

inline bool throughCross(const World& w, int i, int j, const V* a, const V* b, const bool* onA, const bool* onB, V& p, V& q, double& past) {
    const double eps = 0.001; V na = w.n[i], nb = w.n[j]; double da[3], db[3];
    for (int k = 0; k < 3; k++) da[k] = onA[k] ? 0 : dot(nb, a[k] - b[0]);
    double la = min(da[0], min(da[1], da[2])), ha = max(da[0], max(da[1], da[2])); if (ha < eps || la > -eps) return false;
    for (int k = 0; k < 3; k++) db[k] = onB[k] ? 0 : dot(na, b[k] - a[0]);
    double lb = min(db[0], min(db[1], db[2])), hb = max(db[0], max(db[1], db[2])); if (hb < eps || lb > -eps) return false;
    V d = cross(na, nb); double l = len(d); if (l < 1e-6) return false; d = d * (1 / l);
    auto span = [&](const V* t, const double* s, double& lo, double& hi, V& at) { lo = 1e30; hi = -1e30; auto put = [&](V v) { double x = dot(d, v - a[0]); lo = min(lo, x); hi = max(hi, x); at = v; }; for (int k = 0; k < 3; k++) { int m = (k + 1) % 3; if (s[k] == 0) put(t[k]); if ((s[k] < 0 && s[m] > 0) || (s[k] > 0 && s[m] < 0)) put(t[k] + (t[m] - t[k]) * (s[k] / (s[k] - s[m]))); } };
    double a0, a1, b0, b1; V at, no; span(a, da, a0, a1, at); span(b, db, b0, b1, no); double lo = max(a0, b0), hi = min(a1, b1); if (hi - lo < 0.002) return false;
    V base = at - d * dot(d, at - a[0]); p = base + d * lo; q = base + d * hi; past = min(min(ha, -la), min(hb, -lb)); return true;
}
inline double throughOver(V na, const V* a, const V* b, double reach, V& mid, double& gap) {
    V poly[16], next[16]; int n = 3; for (int k = 0; k < 3; k++) poly[k] = b[k];
    auto cut = [&](auto side) { int m = 0; for (int k = 0; k < n; k++) { V u = poly[k], v = poly[(k + 1) % n]; double s = side(u), t = side(v); if (s >= 0) next[m++] = u; if ((s < 0) != (t < 0)) next[m++] = u + (v - u) * (s / (s - t)); } n = m; for (int k = 0; k < m; k++) poly[k] = next[k]; };
    for (int k = 0; k < 3 && n > 2; k++) { V o = a[k], e = cross(na, a[(k + 1) % 3] - o); cut([&](V v) { return dot(e, v - o); }); }
    if (n > 2) cut([&](V v) { return reach - dot(na, v - a[0]); });
    if (n > 2) cut([&](V v) { return reach + dot(na, v - a[0]); });
    if (n < 3) return 0;
    V s, c; for (int k = 0; k < n; k++) { c = c + poly[k]; if (k > 1) s = s + cross(poly[k - 1] - poly[0], poly[k] - poly[0]); } mid = c * (1.0 / n); double low = 1, high = -1; for (int k = 0; k < n; k++) { double d = dot(na, poly[k] - a[0]); low = min(low, d); high = max(high, d); } gap = max(-low, high); return low < -5e-4 && high > 5e-4 ? 0 : len(s) / 2;
}
inline ThroughPairs throughPairs(const ThroughSkin& k) {
    const World& w = k.w; size_t n = w.f.size(), block = 2048, m = (n + block - 1) / block; vector<ThroughPairs> part(m); const double near = 0.003, flat = std::cos(1.5 * pi / 180);
    each(m, [&](size_t s) {
        ThroughPairs& out = part[s];
        for (size_t i = s * block, e = min(n, i + block); i < e; i++) {
            if (k.off[i] || w.n[i].x + w.n[i].y + w.n[i].z == 0) continue; const Face& f = w.f[i]; V a[3] = {w.p[f.a], w.p[f.b], w.p[f.c]}; Box box; for (V v : a) box.add(v); box.grow(near); V na = w.n[i];
            w.tree.touching(box, [&](int j) {
                if (j <= (int)i || k.off[j]) return; const Face& g = w.f[j]; V b[3] = {w.p[g.a], w.p[g.b], w.p[g.c]};
                for (int d = 0; d < 3; d++) if (min(b[0][d], min(b[1][d], b[2][d])) > box.hi[d] || max(b[0][d], max(b[1][d], b[2][d])) < box.lo[d]) return;
                double s0 = dot(na, b[0] - a[0]), s1 = dot(na, b[1] - a[0]), s2 = dot(na, b[2] - a[0]); if ((s0 > near && s1 > near && s2 > near) || (s0 < -near && s1 < -near && s2 < -near)) return;
                bool onA[3], onB[3] = {}; int same = 0; for (int x = 0; x < 3; x++) { onA[x] = false; for (int y = 0; y < 3; y++) if (k.weld[f[x]] == k.weld[g[y]]) { onA[x] = onB[y] = true; same++; } }
                double c = dot(na, w.n[j]);
                if (std::fabs(c) > flat && same != 2) { V mid; double gap, area = throughOver(na, a, b, near, mid, gap); if (area > 2e-5) { out.twin.push_back({(int)i, j, mid, (float)area, (float)gap, c > 0}); return; } }
                if (same > 1) return; V p, q; double past; if (throughCross(w, (int)i, j, a, b, onA, onB, p, q, past)) out.cut.push_back({(int)i, j, (p + q) * 0.5, (float)len(q - p), (float)past});
            });
        }
    }, 1);
    ThroughPairs all; for (auto& q : part) { all.cut.insert(all.cut.end(), q.cut.begin(), q.cut.end()); all.twin.insert(all.twin.end(), q.twin.begin(), q.twin.end()); q = {}; } return all;
}
inline string throughBoth(const World& w, const vector<ThroughSpot>& s, const Cluster& c, const char* word) {
    map<pair<string, string>, double> sum; for (int m : c.members) { string a = throughWho(w, s[m].face), b = throughWho(w, s[m].other); if (b < a) std::swap(a, b); sum[{a, b}] += s[m].weight; }
    auto best = sum.begin(); for (auto i = sum.begin(); i != sum.end(); ++i) if (i->second > best->second) best = i;
    if (!w.named()) return ""; return best->first.first == best->first.second ? say(" (%s %s itself)", best->first.first.c_str(), word) : say(" (%s %s %s)", best->first.first.c_str(), word, best->first.second.c_str());
}
inline void throughCuts(Job& j, const ThroughSkin& k, const vector<ThroughMeet>& cut) {
    const World& w = j.w; vector<ThroughSpot> s; double total = 0; size_t deep = 0;
    for (auto& q : cut) { total += q.length; deep += q.past > 0.02; if (!k.rim(q.at)) s.push_back(k.spot(q.at, q.length, q.past, q.a, q.b)); }
    j.r.number("through.cut pairs of faces", (double)cut.size(), "%.0f"); j.r.number("through.cut pairs over 2 cm deep", (double)deep, "%.0f"); j.r.number("through.cut metres of line", total, "%.1f");
    throughTell(j.r, "through.cut", s, 0.6, [&](const Cluster& c) {
        ThroughWord o; double past = 0, clear = 0.05; for (int m : c.members) past = max(past, s[m].deep); if (past < 0.005) return o; vector<double> all;
        throughShare(c, 48, [&](int m, size_t) { for (int x = 0; x < 2; x++) { int f = x ? s[m].other : s[m].face, g = x ? s[m].face : s[m].other; V o = w.p[w.f[g].a], low; double far = 0; for (int i = 0; i < 3; i++) { V v = w.p[w.f[f][i]]; double d = dot(w.n[g], v - o); if (d < far) { far = d; low = v; } } if (far < 0) all.push_back(throughDepth(w, low + (w.mid(f) - low) * 0.02, w.n[g])); } return true; }); std::sort(all.begin(), all.end()); double deep = all.empty() ? 0 : all.back(), most = all.empty() ? 0 : all[all.size() * 3 / 4]; if (deep < 0.01 && c.weight < 1) return o;
        double part = throughShare(c, 24, [&](int m, size_t i) { double x = throughShown(w, s[m].at, s[m].dir, i); if (x > clear) { clear = x; o.at = s[m].at + s[m].dir * 0.015; o.face = s[m].face; } return x >= 0.25; }); o.grade = most >= 0.08 && c.weight * part >= 0.5 ? bad : small; o.size = c.weight;
        o.text = say("%s of line where %zu pairs of faces run through each other, one up to %s deep in the other%s%s. In a real one the surface ends where it meets the other.", throughSize(c.weight).c_str(), c.members.size(), throughSize(max(deep, 0.001)).c_str(), throughBoth(w, s, c, "through").c_str(), part < 0.1 ? "; hidden" : ""); return o;
    });
}
inline void throughTwins(Job& j, const ThroughSkin& k, const vector<ThroughTwin>& twin) {
    const World& w = j.w; vector<ThroughSpot> s[2]; double sum[2] = {};
    for (auto& q : twin) { sum[q.same] += q.area; if (!k.rim(q.at)) s[q.same].push_back(k.spot(q.at, q.area, q.gap, q.a, q.b)); }
    j.r.number("through.same m2, facing the same way", sum[1], "%.3f"); j.r.number("through.same m2, facing opposite ways", sum[0], "%.3f");
    for (int same = 1; same >= 0; same--) throughTell(j.r, "through.same", s[same], 0.4, [&, same](const Cluster& c) {
        ThroughWord o; if (c.weight < 4e-3) return o; const auto& q = s[same]; double gap = 0; for (int m : c.members) gap = max(gap, q[m].deep);
        double clear = 0.05; bool open = throughShare(c, 16, [&](int m, size_t i) { double best = 0; for (int f : {q[m].face, q[m].other}) { V n = w.n[f]; double x = throughShown(w, q[m].at + n * 0.004, n, i); best = max(best, x); if (x > clear) { clear = x; o.at = q[m].at + n * 0.01; o.face = f; } } return best >= 0.25; }) >= 0.25; o.grade = open && c.weight >= 0.2 ? bad : small; o.size = std::sqrt(c.weight);
        o.text = say("%s of two faces in one plane, %s apart or less, facing %s%s%s. %s", throughArea(c.weight).c_str(), throughSize(max(gap, 1e-4)).c_str(), same ? "the same way" : "opposite ways", throughBoth(w, q, c, "on").c_str(), open ? "" : "; hidden", same ? "It flickers when drawn; a real wall has one surface." : open ? "A sheet with no thickness; real stone and wood have some." : "Two parts laid against each other, not joined."); return o;
    }, 20);
}
inline void throughFolds(Job& j, const ThroughSkin& k) {
    const World& w = j.w; vector<ThroughSpot> s; double sum = 0; for (auto& q : k.fold) { sum += q.area; if (k.rim(q.at)) continue; s.push_back(k.spot(q.at, q.area, q.turn, q.a, q.b)); s.back().mark = q.blade; }
    j.r.number("through.fold pairs", (double)k.fold.size(), "%.0f"); j.r.number("through.fold m2", sum, "%.3f");
    throughTell(j.r, "through.fold", s, 0.5, [&](const Cluster& c) {
        ThroughWord o; if (c.weight < 0.0225) return o; double turn = 0, most = 0; int blade = 0; for (int m : c.members) { turn = max(turn, s[m].deep); most = max(most, s[m].weight); blade += s[m].mark; }
        double clear = 0.05; bool open = throughShare(c, 16, [&](int m, size_t i) { double best = 0; for (int f : {s[m].face, s[m].other}) { double x = throughShown(w, w.mid(f), w.n[f], i); best = max(best, x); if (x > clear) { clear = x; o.at = w.mid(f) + w.n[f] * 0.01; o.face = f; } } return best >= 0.25; }) >= 0.25; o.grade = open && c.members.size() > 1 && (c.weight >= 0.5 || most >= 0.1) ? bad : small; o.size = std::sqrt(c.weight);
        o.text = say("%zu pairs of neighbour faces bent back by up to %.0f degrees, %s lying on each other (%s)%s%s. Real stone and rock turn a corner, they do not fold flat like paper.", c.members.size(), turn, throughArea(c.weight).c_str(), blade * 2 > (int)c.members.size() ? "a blade with no thickness" : "a pleat pressed shut", throughBoth(w, s, c, "on").c_str(), open ? "" : "; hidden"); return o;
    });
}

struct ThroughBuried { int face, state; float area; V at; };
inline vector<uint8_t> throughInside(Job& j, const ThroughSkin& k, bool tellBuried, bool tellInside) {
    const World& w = j.w; Box fine = throughCastle(j); const double far = max(0.3, k.whole / 1e6), close = (fine.hi[0] - fine.lo[0]) * (fine.hi[2] - fine.lo[2]) < 1e6 ? 0.3 : far;
    auto lost = throughGather<ThroughBuried>(w.f.size(), [&](size_t i, vector<ThroughBuried>& out) {
        if (k.off[i] || w.area[i] < 1e-5) return; const Face& f = w.f[i]; int m = (int)clamp(std::ceil(std::sqrt(w.area[i] / (fine.holds(w.mid((int)i)) ? close : far))), 1, 8); double part = w.area[i] / (m * m);
        for (int x = 0; x < m; x++) for (int y = 0; y < m - x; y++) for (int up = 0; up < 2; up++) { if (up && x + y > m - 2) continue; double u = (x + (up ? 2.0 : 1.0) / 3) / m, v = (y + (up ? 2.0 : 1.0) / 3) / m; V q = w.p[f.a] + (w.p[f.b] - w.p[f.a]) * u + (w.p[f.c] - w.p[f.a]) * v; int s = throughState(w, q + w.n[i] * 0.002); if (s) out.push_back({(int)i, s, (float)part, q}); }
    });
    vector<double> wrong(k.bodyArea.size(), 0); for (auto& q : lost) if (q.state < 0) wrong[k.body[q.face]] += q.area;
    vector<uint8_t> turned(k.bodyArea.size(), 0); for (size_t b = 0; b < turned.size(); b++) turned[b] = wrong[b] > 0.3 * k.bodyArea[b] && k.bodyArea[b] > 1e-4 && (!k.bodyTurned[b] || k.bodyArea[b] > 0.5 * k.whole);
    double area = 0; vector<ThroughSpot> s; map<string, double> by; for (auto& q : lost) if (q.state > 0 && !k.rim(q.at)) { area += q.area; by[throughWho(w, q.face)] += q.area; s.push_back(k.spot(q.at, q.area, 0, q.face, -1)); }
    if (tellInside) {
        vector<int> face(turned.size(), -1); vector<V> mid(turned.size()); for (auto& q : lost) if (q.state < 0 && turned[k.body[q.face]]) { int b = k.body[q.face]; if (face[b] < 0) { face[b] = q.face; mid[b] = q.at; } }
        vector<int> list; for (size_t b = 0; b < turned.size(); b++) if (turned[b]) list.push_back((int)b); std::sort(list.begin(), list.end(), [&](int a, int b) { return k.bodyArea[a] > k.bodyArea[b]; });
        for (size_t i = 0; i < list.size() && i < 40; i++) { int b = list[i]; double size = len(k.bodyBox[b].span()); j.r.fault("through.inside", k.bodyArea[b] >= 1 ? blocks : k.bodyArea[b] >= 0.1 ? bad : small, face[b] >= 0 ? k.bodyBox[b].mid() : mid[b], size, say("a whole piece is turned inside out: %d faces, %s, %s across%s. You look through its near side and see the inner side of the far one; a real thing shows its outside.", k.bodyCount[b], throughArea(k.bodyArea[b]).c_str(), throughSize(size).c_str(), w.named() ? say(" (%s)", throughWho(w, face[b]).c_str()).c_str() : ""), "?", face[b]); }
        j.r.number("through.inside pieces", (double)list.size(), "%.0f");
    }
    if (tellBuried) {
        j.r.number("through.buried m2", area, "%.2f"); vector<pair<double, string>> rank; for (auto& [n, a] : by) rank.push_back({a, n}); std::sort(rank.rbegin(), rank.rend()); if (w.named()) for (size_t i = 0; i < rank.size() && i < 12; i++) j.r.number("through.buried m2, " + rank[i].second, rank[i].first, "%.2f");
        throughTell(j.r, "through.buried", s, 1.0, [&](const Cluster& c) {
            ThroughWord o; if (c.weight < 0.05) return o; double deep = 0; throughShare(c, 24, [&](int m, size_t) { deep = max(deep, throughDepth(w, s[m].at + s[m].dir * 0.002, s[m].dir)); return true; }); if (deep < 0.02) return o; string in; int hit = -1; Hit h; auto& q = s[c.members[0]]; if (w.tree.first(q.at + q.dir * 0.002, throughWay[0], 1e-9, 1e9, h)) hit = h.face; if (hit >= 0 && w.named()) in = say(" of %s inside %s", throughWho(w, q.face).c_str(), throughWho(w, hit).c_str());
            o.grade = c.weight >= 20 && deep >= 0.15 ? bad : small; o.size = std::sqrt(c.weight); o.text = say("%s%s, up to %s deep, that nobody can ever see: faces inside another solid. The parts were laid on top of each other, not joined; a real wall has no second skin inside.", throughArea(c.weight).c_str(), in.c_str(), throughSize(deep).c_str()); return o;
        });
    }
    return turned;
}

struct ThroughSight { V eye, at; int face, edge; float free; };
inline void throughHoles(Job& j, const ThroughSkin& k, vector<uint8_t> inside, const vector<int>& crossed) {
    const World& w = j.w; Random rnd(41); double budget = j.get("through.rays", w.f.size() > 1000000 ? 4e6 : clamp(4.0 * w.f.size(), 4e4, 4e6)); const int per = 40; vector<V> eye; vector<int> rays; if (w.f.empty()) return;
    Box all = w.box, near = throughCastle(j); near.grow(15); for (int d = 0; d < 3; d++) { near.lo[d] = max(near.lo[d], all.lo[d]); near.hi[d] = min(near.hi[d], all.hi[d]); } double wide = max(0.01, (near.hi[0] - near.lo[0]) * (near.hi[2] - near.lo[2])), whole = max(0.01, (all.hi[0] - all.lo[0]) * (all.hi[2] - all.lo[2])), top = all.hi[1] + 1, want = budget * 0.6 / per;
    struct Spot { double x, z; }; vector<Spot> grid; auto lay = [&](const Box& b, double step, bool skip) { for (double x = b.lo[0]; x < b.hi[0]; x += step) for (double z = b.lo[2]; z < b.hi[2]; z += step) { Spot q{x + step * rnd.unit(), z + step * rnd.unit()}; if (q.x > b.hi[0] || q.z > b.hi[2]) continue; if (skip && q.x > near.lo[0] && q.x < near.hi[0] && q.z > near.lo[2] && q.z < near.hi[2]) continue; grid.push_back(q); } };
    lay(near, max(0.1, std::sqrt(wide * 1.6 / (want * 0.75))), false); if (whole > wide * 1.01) lay(all, max(0.1, std::sqrt((whole - wide) / (want * 0.25))), true);
    eye = throughGather<V>(grid.size(), [&](size_t i, vector<V>& out) { static thread_local vector<Hit> h; w.tree.all({grid[i].x, top, grid[i].z}, {0, -1, 0}, 0, 1e9, h); double above = top + 100; for (auto& q : h) { double y = top - q.t, clear = above - y; above = y; if (q.front && w.n[q.face].y > 0.5 && !k.off[q.face] && clear > 0.5) out.push_back({grid[i].x, y + min(1.7, clear * 0.8), grid[i].z}); } });
    size_t walked = eye.size(); rays.assign(eye.size(), per);
    for (auto& p : w.places) if (p.what == "room" || p.what == "cave" || p.what == "gate" || p.what == "door") { double a = p.what == "room" ? max(0.0, p.width / 2 - 0.4) : 0, b = p.what == "room" ? max(0.0, p.height / 2 - 0.4) : 0; for (int x = -1; x <= 1; x++) for (int z = -1; z <= 1; z++) if (a > 0 || (!x && !z)) { eye.push_back(p.at + V{a * x, 1.5, b * z}); rays.push_back(160); } }
    for (auto& y : w.ways) for (size_t i = 0; i + 1 < y.line.size(); i++) { V a = y.line[i].at, b = y.line[i + 1].at; double tall = y.line[i].height > 0 ? y.line[i].height : 2; int n = max(1, (int)(len(b - a) / 0.5)); for (int q = 0; q < n; q++) { eye.push_back(a + (b - a) * ((q + 0.5) / n) + V{0, min(1.5, tall * 0.6), 0}); rays.push_back(96); } }
    vector<std::atomic<uint32_t>> front(k.bodyArea.size()), back(k.bodyArea.size()); for (auto& q : front) q = 0; for (auto& q : back) q = 0; std::atomic<size_t> shot{0};
    auto limit = [&](V o, V d) { double t = 1e9; if (k.under || !k.open.empty()) for (int a : {0, 2}) { if (d[a] > 1e-9) t = min(t, (all.hi[a] - o[a]) / d[a]); if (d[a] < -1e-9) t = min(t, (all.lo[a] - o[a]) / d[a]); } return max(0.0, t); };
    auto shoot = [&](V o, V d, int edge, float free, vector<ThroughSight>& out) {
        Hit h; if (!w.tree.first(o, d, 1e-6, limit(o, d), h)) return; int b = k.body[h.face]; if (b < 0) return; if (h.front) { front[b]++; return; } if (k.off[h.face] && std::fabs(w.n[h.face].y) < 0.5) return; Hit q; if (w.tree.first(o, d, h.t - 1e-4, h.t + 0.03, q, h.face) && q.front && std::fabs(q.t - h.t) * std::fabs(dot(d, w.n[h.face])) < 0.005) return;
        V u = unit(cross(d, std::fabs(d.y) < 0.9 ? V{0, 1, 0} : V{1, 0, 0})), v = cross(d, u); int good = 0; for (int i = 0; i < 4; i++) { V e = unit(d + (i & 1 ? u : v) * (i & 2 ? 2e-4 : -2e-4)); good += w.tree.first(o, e, 1e-6, limit(o, e), q) && !q.front; } if (good < 2) return;
        V at = o + d * h.t; if (k.rim(at)) return; back[b]++; out.push_back({o, at, h.face, edge, free});
    };
    auto solid = [&](V q) { return throughState(w, q) != 0; };
    auto sight = throughGather<ThroughSight>(eye.size(), [&](size_t i, vector<ThroughSight>& out) {
        Random r(i * 31 + 7); size_t was = out.size(); int n = rays[i]; double turn = r.in(0, 2 * pi), push = r.unit(); shot += n;
        for (int q = 0; q < n; q++) { double z = 1 - 2 * (q + push) / n, a = turn + q * 2.39996323, s = std::sqrt(max(0.0, 1 - z * z)); shoot(eye[i], {s * std::cos(a), z, s * std::sin(a)}, -1, 9, out); }
        if (out.size() > was && solid(eye[i])) out.resize(was);
    }, 64);
    size_t down = (size_t)(budget * 0.3); auto sky = throughGather<ThroughSight>(down, [&](size_t i, vector<ThroughSight>& out) { Random r(i * 17 + 3); const Box& b = i & 1 ? all : near; double a = r.in(0, 2 * pi), t = i % 4 < 2 ? r.in(0, 0.3) : r.in(0.3, 1.8); shot++; shoot({r.in(b.lo[0], b.hi[0]), top, r.in(b.lo[2], b.hi[2])}, unit(V{t * std::cos(a), -1, t * std::sin(a)}), -1, 9, out); }, 1024);
    sight.insert(sight.end(), sky.begin(), sky.end());
    vector<ThroughSkin::Edge> edge; for (auto& e : k.open) if (!k.loop[e.loop].outer && !k.off[e.face]) edge.push_back(e); size_t opens = edge.size(); for (auto& e : k.turned) if (!k.off[e.face]) edge.push_back(e);
    auto aimed = throughGather<ThroughSight>(edge.size(), [&](size_t i, vector<ThroughSight>& out) {
        auto& e = edge[i]; V a = w.p[e.a], b = w.p[e.b], n = w.n[e.face], m = (a + b) * 0.5; if (len(n) < 0.5 || k.rim(m)) return; double l = len(b - a); V side = unit(cross(b - a, n)); Random r(i + 99);
        size_t was = out.size(); for (int q = 0; q < 20; q++) { V d = q ? unit(r.hemisphere(n) + n * 0.4) : n, from = m + n * 0.004; Hit h; double free = w.tree.first(from, d, 1e-6, 3, h) ? h.t * 0.9 : 3; if (free < 0.1) continue; V o = from + d * free, aim = i >= opens ? w.mid(e.other) : a + (b - a) * r.in(0.1, 0.9) + side * std::exp(r.in(std::log(3e-4), std::log(max(1e-3, 0.4 * l)))); shot++; shoot(o, unit(aim - o), (int)i, (float)free, out); }
        if (out.size() > was && solid(m + n * 0.004)) out.resize(was);
    }, 64);
    sight.insert(sight.end(), aimed.begin(), aimed.end());
    auto lobe = throughGather<ThroughSight>(crossed.size(), [&](size_t i, vector<ThroughSight>& out) {
        const Face& f = w.f[crossed[i]]; V n = -w.n[crossed[i]]; Random r(i + 7);
        for (int s = 0; s < 4; s++) { double u = s ? r.unit() : 1.0 / 3, v = s ? r.unit() : 1.0 / 3; if (u + v > 1) { u = 1 - u; v = 1 - v; } V q = w.p[f.a] + (w.p[f.b] - w.p[f.a]) * u + (w.p[f.c] - w.p[f.a]) * v, from = q + n * 0.004; if (k.rim(q) || throughState(w, from)) continue; for (int t = 0; t < 6; t++) { V d = unit(r.hemisphere(n) + n * 0.3); Hit h; double free = w.tree.first(from, d, 1e-6, 3, h) ? h.t * 0.9 : 3; if (free < 0.1) continue; V o = from + d * free; shot++; shoot(o, unit(q - o), -1, (float)free, out); } }
    }, 64);
    sight.insert(sight.end(), lobe.begin(), lobe.end());
    for (size_t b = 0; b < inside.size(); b++) if (!inside[b] && k.bodyArea[b] >= 0.5 * k.whole && back[b] > 20 && back[b] > 4 * front[b]) { inside[b] = 1; int f = 0; for (size_t i = 0; i < w.f.size(); i++) if (k.body[i] == (int)b) { f = (int)i; break; } j.r.fault("through.inside", blocks, k.bodyBox[b].mid(), len(k.bodyBox[b].span()), say("the whole skin is turned inside out: %d faces, %s; %u of %u looks meet its back. Real ground shows its upper side.", k.bodyCount[b], throughArea(k.bodyArea[b]).c_str(), back[b].load(), back[b] + front[b]), "?", f); }
    j.r.number("through.hole looks", (double)shot, "%.0f"); j.r.number("through.hole eyes on floors", (double)walked, "%.0f"); j.r.number("through.hole looks that meet a back", (double)sight.size(), "%.0f"); j.r.text("through.hole open edges", say("%zu, in %zu loops; turned edges %zu", k.open.size(), k.loop.size(), k.turned.size()));

    vector<V> ends; vector<Face> thin; for (size_t i = 0; i < k.open.size(); i++) { int b = (int)ends.size(); ends.push_back(w.p[k.open[i].a]); ends.push_back(w.p[k.open[i].b]); thin.push_back({b, b + 1, b + 1}); } Tree doors; doors.build(ends, thin);
    std::unordered_map<int, pair<int, int>> best; for (size_t i = 0; i < sight.size(); i++) { auto& q = sight[i]; if (inside[k.body[q.face]]) continue; auto f = best.emplace(q.face, pair<int, int>{(int)i, 0}); f.first->second.second++; auto& o = sight[f.first->second.first]; if (q.free > o.free + 0.01f || (q.free > o.free - 0.01f && len(q.at - q.eye) < len(o.at - o.eye))) f.first->second.first = (int)i; }
    vector<pair<int, int>> pick; for (auto& [f, q] : best) pick.push_back(q); std::sort(pick.begin(), pick.end()); struct Door { int loop = -1; V at; double gap = 1e9; }; vector<Door> door(pick.size());
    each(pick.size(), [&](size_t i) {
        auto& s = sight[pick[i].first]; Door& o = door[i]; if (s.edge >= 0 && s.edge < (int)opens) { auto& e = edge[s.edge]; o.loop = e.loop; o.at = (w.p[e.a] + w.p[e.b]) * 0.5; o.gap = 0; return; } if (k.open.empty()) return;
        V d = s.at - s.eye; int n = (int)clamp(len(d) / 0.2, 8, 240); for (int q = 0; q <= n; q++) { V p = s.eye + d * (q / (double)n), at; int id = doors.closest(p, min(o.gap, 6.0), at); if (id >= 0 && len(p - at) < o.gap) { o.gap = len(p - at); o.loop = k.open[id].loop; o.at = at; } }
    }, 16);
    vector<ThroughSpot> spot; size_t past = 0, poke = 0; V heart = near.mid(); auto away = [&](V q) { return std::hypot(q.x - heart.x, q.z - heart.z); }; int first1 = -1; double span = 0;
    for (size_t i = 0; i < pick.size(); i++) {
        auto& s = sight[pick[i].first]; ThroughSpot t; t.weight = pick[i].second; t.face = s.face; t.eye = s.eye; t.deep = s.free; t.dir = s.at; int b = k.body[s.face]; bool flip = k.bodyTurned[b] && k.bodyArea[b] < 0.5 * k.whole && (door[i].loop < 0 || back[b] > 2 * front[b]);
        if (k.off[s.face] && door[i].loop < 0) { poke++; span += w.area[s.face]; if (first1 < 0 || away(s.at) < away(sight[first1].at)) first1 = pick[i].first; continue; }
        if (flip) { t.at = s.at; t.mark = -1; t.tie = {-2 - b}; } else if (door[i].loop >= 0) { if (k.loop[door[i].loop].outer) { past++; continue; } t.at = door[i].at; t.mark = 1 + door[i].loop; t.tie = {door[i].loop}; } else { t.at = s.at; t.mark = 0; }
        spot.push_back(t);
    }
    if (poke) { auto& q = sight[first1]; j.r.fault("through.hole", bad, q.at, std::sqrt(span), say("the closed underside of the world comes up through the land in %zu of its faces (%.0f m2), the nearest %.0f m from the middle of the castle: from %s you see its back. The ground should hide it everywhere.", poke, span, away(q.at), throughAt(q.eye).c_str()), "?", q.face); }
    if (past) j.r.number("through.hole backs seen past the edge of the open sheet, no fault", (double)past, "%.0f");
    throughTell(j.r, "through.hole", spot, 0.7, [&](const Cluster& c) {
        ThroughWord o; int lead = c.members[0]; int flip = 0; std::set<int> loops, bodies; for (int m : c.members) { flip += spot[m].mark < 0; if (spot[m].mark > 0) loops.insert(spot[m].mark - 1); if (spot[m].mark < 0) bodies.insert(k.body[spot[m].face]); auto &p = spot[m], &q = spot[lead]; if (p.deep > q.deep + 0.01 || (p.deep > q.deep - 0.01 && p.weight > q.weight)) lead = m; }
        auto& s = spot[lead]; double size = 0, edge = 0, wide = 0; int f = -1; for (int l : loops) { size = max(size, len(k.loop[l].box.span())); wide = max(wide, k.loop[l].wide); edge += k.loop[l].length; if (f < 0) f = k.loop[l].face; } double area = 0; int faces = 0; for (int b : bodies) { area += k.bodyArea[b]; faces += k.bodyCount[b]; size = max(size, min(20.0, len(k.bodyBox[b].span()))); wide = max(wide, std::sqrt(k.bodyArea[b])); }
        o.at = s.at; string from = say("from %s, %s away%s", throughAt(s.eye).c_str(), throughSize(len(s.at - s.eye)).c_str(), s.deep < 0.6 ? ", only close up" : "");
        if (flip * 2 > (int)c.members.size()) { o.face = s.face; o.text = say("%d faces (%s) are turned inside out: %s you look at their backs%s. Real stone shows its outside from every side.", faces, throughArea(area).c_str(), from.c_str(), w.named() ? say(" (%s)", throughWho(w, s.face).c_str()).c_str() : ""); }
        else if (!loops.empty()) { o.face = f; o.text = say("a hole %s long and about %s wide (%s of open edge) shows the inside: %s you see the back of %s, %zu backs in all. Real stone is solid; behind a gap there is more stone.", throughSize(size).c_str(), throughSize(wide).c_str(), throughSize(edge).c_str(), from.c_str(), throughWho(w, s.face).c_str(), c.members.size()); }
        else { for (int m : c.members) area += w.area[spot[m].face]; size = max(len(c.box.span()), std::sqrt(area)); wide = area >= 0.25 ? 1 : area >= 0.04 ? 0.05 : 0; o.face = s.face; o.at = s.at + unit(s.eye - s.at) * 0.04; o.text = say("%zu face%s (%s) seen from behind: %s, first met is %s. No open edge is near, so the skin runs through itself or is turned there. Real stone shows its outside from every side.", c.members.size(), c.members.size() > 1 ? "s" : "", throughArea(area).c_str(), from.c_str(), throughWho(w, s.face).c_str()); }
        o.size = max(size, 0.01); o.grade = wide >= 0.1 && s.deep >= 0.6 ? blocks : wide >= 0.02 && s.deep >= 0.3 ? bad : small; return o;
    }, 40, 1e9);
}

struct ThroughShape { vector<V> pt; vector<float> along; bool leafy = false, stone = false, door = false, built = false; double reach = 0; V foot; string home; Tree tree; };
inline V throughBack(const Frame& m, V q) { q = q - m.at; double c = std::cos(m.turn), s = std::sin(m.turn); V a{q.x * c - q.z * s, q.y, q.z * c + q.x * s}; c = std::cos(m.tilt); s = std::sin(m.tilt); return V{a.x, a.y * c + a.z * s, a.z * c - a.y * s} * (1 / max(1e-9, m.size)); }
inline ThroughShape throughShape(const Copies& c) {
    ThroughShape s; string all = c.name + " " + c.kind; for (auto& q : all) q = (char)tolower(q); auto has = [&](std::initializer_list<const char*> l) { for (auto q : l) if (all.find(q) != string::npos) return true; return false; };
    s.leafy = has({"forest", "brush", "tree", "bush", "shrub", "fern", "ivy", "hedge", "thicket", "grass", "branch", "oak", "pine", "spruce", "birch"}); s.stone = !s.leafy && (has({"boulder", "scree"}) || (c.name.rfind("stone", 0) == 0) || c.kind == "block"); s.door = has({"door", "leaf", "shutter", "hatch", "gate", "opening", "grille", "portcullis", "/bar", "-bar", "bar/", "bolt"});
    s.built = c.kind == "rubble" || c.kind == "dressed" || c.kind == "wall_face" || c.kind == "paving"; size_t a = c.name.find('/'), b = a == string::npos ? a : c.name.find('/', a + 1); s.home = s.stone ? "" : c.part + ":" + c.name.substr(0, b); if (c.f.empty() || c.p.empty()) return s;
    Box x; for (V q : c.p) { x.add(q); s.reach = max(s.reach, len(q)); } V span = x.span(); int axis = span.x > span.y ? (span.x > span.z ? 0 : 2) : span.y > span.z ? 1 : 2; int feet = 0; for (V q : c.p) if (q.y < x.lo[1] + 0.04 * span.y + 0.02) { s.foot = s.foot + q; feet++; } s.foot = s.foot * (1.0 / max(1, feet));
    if (s.leafy) { for (int i = 0; i < 12; i++) { s.pt.push_back({s.foot.x, x.lo[1] + span.y * (0.12 + 0.03 * i), s.foot.z}); s.along.push_back(i / 11.0f); } return s; }
    vector<double> sum; double t = 0; for (auto& f : c.f) { t += len(cross(c.p[f.b] - c.p[f.a], c.p[f.c] - c.p[f.a])); sum.push_back(t); } Random r(c.f.size() * 13 + 1); if (t <= 0) return s;
    for (int i = 0; i < 100; i++) { auto& f = c.f[min(sum.size() - 1, (size_t)(std::lower_bound(sum.begin(), sum.end(), (i + r.unit()) / 100 * t) - sum.begin()))]; double u = r.unit(), v = r.unit(); if (u + v > 1) { u = 1 - u; v = 1 - v; } V q = c.p[f.a] + (c.p[f.b] - c.p[f.a]) * u + (c.p[f.c] - c.p[f.a]) * v; s.pt.push_back(q); s.along.push_back((float)((q[axis] - x.lo[axis]) / max(1e-9, span[axis]))); }
    s.tree.build(c.p, c.f); return s;
}
inline void throughProps(Job& j) {
    World& w = j.w; if (w.copies.empty()) { j.r.number("through.prop copies", 0, "%.0f"); return; }
    vector<ThroughShape> shape(w.copies.size()); each(shape.size(), [&](size_t i) { shape[i] = throughShape(w.copies[i]); }, 1);
    struct Thing { int copy, at; Box box; }; vector<Thing> thing; for (size_t c = 0; c < w.copies.size(); c++) if (!shape[c].pt.empty()) for (size_t f = 0; f < w.copies[c].frames.size(); f++) { Thing t{(int)c, (int)f, {}}; const Frame& m = w.copies[c].frames[f]; if (w.copies[c].p.size() < 400) for (V q : w.copies[c].p) t.box.add(placed(m, q)); else { t.box.add(m.at); t.box.grow(shape[c].reach * m.size); } thing.push_back(t); }
    j.r.number("through.prop copies", (double)thing.size(), "%.0f"); struct Note { int thing, other, grade; double deep; V at; int face; string text; const char* what; };
    auto name = [&](int t) { auto& c = w.copies[thing[t].copy]; return c.name + " of " + c.part; }; struct Lane { V a, b; double wa, wb, tall; string name; bool road; }; vector<Lane> lane;
    auto spot3 = [](const Json& q) { return V{q[(size_t)0].num, q[(size_t)2].num, q[(size_t)1].num}; };
    for (auto& r : j.plan["roads"].items) { double wide = r["width"].num, tall = wide >= 4 ? 3.2 : 2.3; auto& q = r["points"].items; for (size_t i = 0; i + 1 < q.size(); i++) lane.push_back({spot3(q[i]), spot3(q[i + 1]), wide, wide, tall, "road " + r["name"].str, true}); }
    for (auto& y : w.ways) for (size_t i = 0; i + 1 < y.line.size(); i++) { auto &a = y.line[i], &b = y.line[i + 1]; if (min(a.height, b.height) >= 1.2 && min(a.width, b.width) >= 0.4) lane.push_back({a.at, b.at, a.width, b.width, min(a.height, b.height), "way " + y.name, false}); }
    for (auto& p : w.places) if ((p.what == "door" || p.what == "gate") && p.width > 0.4 && p.height > 1) { V n = unit(V{p.nx, 0, p.nz}); if (std::fabs(p.nx) + std::fabs(p.nz) > 0.1) lane.push_back({p.at - n * 0.7, p.at + n * 0.7, p.width, p.width, p.height, p.what + " " + p.name, false}); }
    auto notes = throughGather<Note>(thing.size(), [&](size_t t, vector<Note>& out) {
        auto& s = shape[thing[t].copy]; auto& c = w.copies[thing[t].copy]; const Frame& m = c.frames[thing[t].at]; int n = (int)s.pt.size(), wall = 0, ground = 0, face = -1; double deep = 0, sunk = 0; V where; int bin[8] = {}, full[8] = {}; vector<V> pt(n); for (int i = 0; i < n; i++) pt[i] = placed(m, s.pt[i]);
        for (int i = 0; i < n; i++) {
            int b = min(7, (int)(s.along[i] * 8)); full[b]++; if (throughState(w, pt[i]) <= 0) continue; V at; int f = w.tree.closest(pt[i], 1.5, at); double d = f < 0 ? 1.5 : len(at - pt[i]); if (d < 0.02) continue; bool land = f < 0 || w.n[f].y > 0.5 || (s.stone && (natural(w.stuff(f)) || !w.named()));
            if (land) { ground++; sunk = max(sunk, d); } else { wall++; bin[b]++; if (d > deep) { deep = d; face = f; where = at; } }
        }
        double in = wall / (double)n, low = ground / (double)n; auto part = [&](int b) { return full[b] ? bin[b] / (double)full[b] : -1; }; bool pass = false; for (int a = 0; a < 8; a++) for (int b = a + 1; b < 8; b++) for (int e = b + 1; e < 8; e++) pass |= part(a) >= 0 && part(a) < 0.1 && part(b) > 0.8 && part(e) >= 0 && part(e) < 0.1; string into = face >= 0 && w.named() ? throughWho(w, face) : "a wall";
        if (s.leafy) { if (in >= 0.25 && deep >= 0.15) out.push_back({(int)t, -1, bad, deep, where, face, say("the trunk of %s stands %s deep in %s. A real tree grows beside a wall, not through it.", name((int)t).c_str(), throughSize(deep).c_str(), into.c_str()), "trunk"}); }
        else if (s.stone) { if (in >= 0.15 && deep >= 0.12) out.push_back({(int)t, -1, deep >= 0.3 ? bad : small, deep, where, face, say("%.0f %% of loose %s lies up to %s inside %s. A real stone rests against a wall.", in * 100, name((int)t).c_str(), throughSize(deep).c_str(), into.c_str()), "stone"}); }
        else if ((pass && deep >= 0.04) || (in >= 0.5 && deep >= 0.1) || (deep >= 0.35 && in >= 0.2)) out.push_back({(int)t, -1, deep >= 0.1 && !s.built ? bad : small, deep, where, face, say("%s %s: %.0f %% of it lies inside, up to %s deep in %s. A real one stands clear or has a hole cut for it.", name((int)t).c_str(), pass ? "runs right through a wall" : "is stuck in a wall", in * 100, throughSize(deep).c_str(), into.c_str()), "wall"});
        else if (low >= 0.6 && sunk >= 0.15 && !s.built) out.push_back({(int)t, -1, small, sunk, m.at, -1, say("%s is sunk in the ground: %.0f %% of it lies below, up to %s. A real one stands on the ground; only posts and roots go in.", name((int)t).c_str(), low * 100, throughSize(sunk).c_str()), "sunk"});
        if (s.door) return; std::set<string> told;
        for (auto& l : lane) {
            V d{l.b.x - l.a.x, 0, l.b.z - l.a.z}; double q = max(1e-9, dot(d, d)), across = std::sqrt(q); if (thing[t].box.lo[0] > max(l.a.x, l.b.x) + l.wa || thing[t].box.hi[0] < min(l.a.x, l.b.x) - l.wa || thing[t].box.lo[2] > max(l.a.z, l.b.z) + l.wa || thing[t].box.hi[2] < min(l.a.z, l.b.z) - l.wa || told.count(l.name)) continue;
            int hits = 0; double left = 1e9, right = -1e9, half = max(l.wa, l.wb) / 2, high = 0; V spot; for (V p : pt) { double u = ((p.x - l.a.x) * d.x + (p.z - l.a.z) * d.z) / q; if (u < 0 || u > 1) continue; double side = ((p.x - l.a.x) * d.z - (p.z - l.a.z) * d.x) / across, floor = l.a.y + (l.b.y - l.a.y) * u; if (std::fabs(side) > half - 0.05) continue; if (l.road) { Hit h; if (!w.tree.first(p, {0, -1, 0}, 1e-6, 30, h) || !h.front || std::fabs(p.y - h.t - floor) > 3) continue; floor = p.y - h.t; } double up = p.y - floor; if (up < 0.25 || up > l.tall - 0.1) continue; hits++; left = min(left, side); right = max(right, side); high = max(high, up); spot = p; }
            if (hits < 3) continue; double free = max(left + half, half - right), need = l.road && half >= 2 ? 2.4 : 0.6; if (right - left < 0.05 && free > need) continue; told.insert(l.name);
            out.push_back({(int)t, -1, free < need ? blocks : bad, right - left, spot, -1, say("%s stands in %s: it takes %s of the %.1f m width up to %.1f m high and leaves %s. A real way in use is kept clear.", name((int)t).c_str(), l.name.c_str(), throughSize(right - left).c_str(), 2 * half, high, throughSize(max(0.0, free)).c_str()), "way"});
        }
    }, 8);
    std::unordered_map<int64_t, vector<int>> cell; const double size = 2; auto cells = [&](const Box& b, auto fn) { for (int64_t x = (int64_t)std::floor(b.lo[0] / size); x <= (int64_t)std::floor(b.hi[0] / size); x++) for (int64_t z = (int64_t)std::floor(b.lo[2] / size); z <= (int64_t)std::floor(b.hi[2] / size); z++) fn(x * 1000003 + z); };
    for (size_t t = 0; t < thing.size(); t++) cells(thing[t].box, [&](int64_t k) { cell[k].push_back((int)t); });
    auto pairs = throughGather<Note>(thing.size(), [&](size_t t, vector<Note>& out) {
        auto& s = shape[thing[t].copy]; const Frame& m = w.copies[thing[t].copy].frames[thing[t].at]; auto& b = thing[t].box; std::set<int> met; cells(b, [&](int64_t k) { for (int o : cell.at(k)) if (o != (int)t && thing[o].box.meets(b)) met.insert(o); });
        for (int o : met) {
            auto& q = shape[thing[o].copy]; if (q.leafy || (!s.home.empty() && s.home == q.home)) continue; auto& c = w.copies[thing[o].copy]; const Frame& f = c.frames[thing[o].at]; int in = 0; double deep = 0; V where;
            for (V p : s.pt) { p = placed(m, p); if (!thing[o].box.holds(p)) continue; V l = throughBack(f, p); static thread_local vector<Hit> h; q.tree.all(l, throughWay[0], 1e-9, 1e9, h); int wind = 0; for (auto& e : h) wind += e.front ? -1 : 1; if (wind <= 0) continue; V at; if (q.tree.closest(l, 1e9, at) < 0) continue; in++; double d = len(at - l) * f.size; if (d > deep) { deep = d; where = p; } }
            double part = in / (double)s.pt.size(); if (part < 0.12 || deep < (s.stone && q.stone ? 0.12 : 0.05)) continue; out.push_back({(int)t, o, part >= 0.25 && deep >= (s.stone && q.stone ? 0.25 : 0.1) && !s.built && !q.built ? bad : small, deep, where, -1, say("%.0f %% of %s lies up to %s inside %s. Real things rest against each other.", part * 100, name((int)t).c_str(), throughSize(deep).c_str(), name(o).c_str()), "copy"});
        }
    }, 8);
    std::set<pair<int, int>> told; for (auto& p : pairs) if (told.insert({min(p.thing, p.other), max(p.thing, p.other)}).second) notes.push_back(p);
    map<string, int> count; for (auto& q : notes) count[q.what]++; for (auto& [k, v] : count) j.r.number("through.prop, " + k, v, "%.0f");
    map<string, vector<int>> group; for (size_t i = 0; i < notes.size(); i++) { auto& h = shape[thing[notes[i].thing].copy].home; group[h.empty() ? "#" + std::to_string(i) : h + say("|%s|%.0f|%.0f", notes[i].what, notes[i].at.x / 6, notes[i].at.z / 6)].push_back((int)i); }
    vector<Fault> list; for (auto& [h, g] : group) { int lead = g[0]; for (int i : g) if (notes[i].grade > notes[lead].grade || (notes[i].grade == notes[lead].grade && notes[i].deep > notes[lead].deep)) lead = i; auto& q = notes[lead]; Fault f; f.check = "through.prop"; f.grade = q.grade; f.at = q.at; f.size = q.deep; f.what = q.text + (g.size() > 1 ? say(" %zu more of its pieces too.", g.size() - 1) : ""); f.owner = w.copies[thing[q.thing].copy].part; f.face = q.face; list.push_back(f); }
    std::stable_sort(list.begin(), list.end(), [](const Fault& a, const Fault& b) { return a.grade != b.grade ? a.grade > b.grade : a.size > b.size; }); for (size_t i = 0; i < list.size() && i < 40; i++) j.r.fault(list[i].check, list[i].grade, list[i].at, list[i].size, list[i].what, list[i].owner.empty() ? "?" : list[i].owner, list[i].face); j.r.text("through.prop places", say("%zu, listed %zu", list.size(), min((size_t)40, list.size())));
}

inline void throughRun(Job& j) {
    string only = j.get("through", string("cut,same,fold,hole,inside,buried,prop")); auto on = [&](const char* s) { return only.find(s) != string::npos; }; bool time = j.get("time", 0) > 0; double t = clockNow(); auto lap = [&](const char* s) { if (time) { std::printf("  through seconds, %-20s %.1f\n", s, clockNow() - t); std::fflush(stdout); } t = clockNow(); };
    ThroughSkin k(j.w); k.build(); lap("skin"); if (on("fold")) throughFolds(j, k); lap("fold");
    vector<int> crossed; if (on("cut") || on("same") || on("hole")) { ThroughPairs p = throughPairs(k); for (auto& q : p.cut) { crossed.push_back(q.a); crossed.push_back(q.b); } std::sort(crossed.begin(), crossed.end()); crossed.erase(std::unique(crossed.begin(), crossed.end()), crossed.end()); lap("pairs"); if (on("cut")) throughCuts(j, k, p.cut); if (on("same")) throughTwins(j, k, p.twin); lap("cut and same"); }
    vector<uint8_t> inside(k.bodyArea.size(), 0); if (on("inside") || on("buried") || on("hole")) inside = throughInside(j, k, on("buried"), on("inside")); lap("inside and buried");
    if (on("hole")) throughHoles(j, k, inside, crossed); lap("hole"); if (on("prop")) throughProps(j); lap("prop");
}

struct ThroughMove { V shift; double turn = 0, tilt = 0, size = 1; bool mirror = false; V operator()(V q) const { if (mirror) q.x = -q.x; return placed(Frame{shift, turn, tilt, size}, q); } };
struct ThroughYard {
    World w; ThroughMove m; map<pair<int, int>, int> low, high;
    static bool raised(int i, int j) { int d = max(std::abs(2 * i + 1), std::abs(2 * j + 1)); return d > 6 && d < 14 && !(j > 0 && (i == 0 || i == -1)); }
    static double tall(double x, double z) { return 0.3 * std::sin(x * 0.7) + 0.25 * std::cos(z * 0.6 + x * 0.2); }
    int point(int i, int j, bool up) { auto& m2 = up ? high : low; auto f = m2.find({i, j}); if (f != m2.end()) return f->second; return m2[{i, j}] = w.addPoint({(double)i, up ? 6 + 0.02 * i : tall(i, j), (double)j}); }
    explicit ThroughYard(bool names = true) {
        const int n = 12; if (names) { const char* k[] = {"cliff", "wall_face", "timber", "underside"}; const int id[] = {0, 1, 2, 255}; for (int i = 0; i < 4; i++) { w.kindName[id[i]] = k[i]; w.kindStuff[id[i]] = stuffNamed(k[i]); } w.tagName[1] = "wall/1"; w.tagOwner[1] = "curtain"; }
        for (int j = -n; j < n; j++) for (int i = -n; i < n; i++) {
            bool up = raised(i, j); int a = point(i, j, up), b = point(i + 1, j, up), c = point(i, j + 1, up), d = point(i + 1, j + 1, up), k = up ? 1 : 0; w.addFace(a, c, b, k, k); w.addFace(b, c, d, k, k); if (!up) continue;
            static const int side[4][6] = {{0, -1, 1, 0, 0, 0}, {0, 1, 0, 1, 1, 1}, {-1, 0, 0, 0, 0, 1}, {1, 0, 1, 1, 1, 0}};
            for (auto& t : side) { if (raised(i + t[0], j + t[1])) continue; int q = point(i + t[2], j + t[3], false), r = point(i + t[4], j + t[5], false), u = point(i + t[4], j + t[5], true), v = point(i + t[2], j + t[3], true); w.addFace(q, r, u, 1, 1); w.addFace(q, u, v, 1, 1); }
        }
        vector<pair<int, int>> rim; for (int i = -n; i < n; i++) rim.push_back({i, -n}); for (int j = -n; j < n; j++) rim.push_back({n, j}); for (int i = n; i > -n; i--) rim.push_back({i, n}); for (int j = n; j > -n; j--) rim.push_back({-n, j});
        int base = (int)w.p.size(), count = (int)rim.size(); for (auto& q : rim) w.addPoint({(double)q.first, -20, (double)q.second}); int mid = w.addPoint({0, -20, 0}); for (int i = 0; i < count; i++) { int k = (i + 1) % count, a = low[rim[i]], b = low[rim[k]]; w.addFace(a, b, base + i, 255); w.addFace(b, base + k, base + i, 255); w.addFace(base + i, base + k, mid, 255); }
    }
    void invert(int from, int to) { for (int f = from; f < to; f++) std::swap(w.f[f].b, w.f[f].c); }
    void drop(int f) { w.f.erase(w.f.begin() + f); w.kind.erase(w.kind.begin() + f); w.tag.erase(w.tag.begin() + f); }
    int nearest(V q) { int best = 0; for (int i = 0; i < (int)w.f.size(); i++) if (len(w.mid(i) - q) < len(w.mid(best) - q)) best = i; return best; }
    void go(Report& r, ThroughMove move = {}, const string& only = "", const Json& plan = Json()) { m = move; for (auto& q : w.p) q = m(q); if (m.mirror) invert(0, (int)w.f.size()); w.ready(); Job j{w, r, plan, {}, ""}; if (!only.empty()) j.opt["through"] = only; throughRun(j); }
};
inline string throughSum(const Report& r) { map<string, int> n; for (auto& q : r.list) n[q.check]++; string s; for (auto& [k, v] : n) s += say("%s%s %d", s.empty() ? "" : ", ", k.c_str(), v); if (!r.list.empty()) s += " | " + throughAt(r.list[0].at) + " " + r.list[0].what.substr(0, 90); return s.empty() ? "nothing" : s; }
inline bool throughTest() {
    Exam e("through"); const vector<pair<string, ThroughMove>> moves = {{"plain", {}}, {"far and tilted", {{231.7, 40.3, -243.1}, 0.7, 0.12, 1, false}}, {"mirrored", {{-187, 12, 201}, -1.1, 0, 1, true}}, {"small", {{250, 3, 250}, 0.3, 0.05, 0.4, false}}};
    auto run = [](World& w, Report& r, const string& only) { w.ready(); Job j{w, r, {}, {}, ""}; if (!only.empty()) j.opt["through"] = only; throughRun(j); };
    auto one = [&](const string& what, const string& kind, V at, double reach, const function<void(ThroughYard&)>& plant, bool alone = true) {
        for (auto& [name, m] : moves) { ThroughYard y(name != "far and tilted"); plant(y); Report r; y.go(r, m); size_t all = r.count("through"), mine = r.count(kind); e.expect(r.found(kind, m(at), reach * m.size) && (!alone || all == mine), what + ", " + name + ": " + throughSum(r)); }
    };
    for (auto& [name, m] : moves) { ThroughYard y; Report r; y.go(r, m); e.expect(r.list.empty(), "clean yard, " + name + ": " + throughSum(r)); }
    { ThroughYard y; int a = (int)y.w.f.size(); y.w.addBox({-4.5, 2, -6}, {4.5, 4.6, -4}, 1, 1); y.invert(a, (int)y.w.f.size()); y.w.places.push_back({"room", "store", {0, 2, -5}, 0, 0, 9, 2, "keep"}); Report r; y.go(r); e.expect(r.list.empty(), "sealed room in the wall is clean: " + throughSum(r)); }
    { ThroughYard y; y.w.addBox({-1, 1.2, -1}, {1, 2.2, 1}, 1, 1, 0.4); y.w.addBox({-1, 2.23, -1}, {1, 2.6, 1}, 1, 1, 0.4); Report r; y.go(r); e.expect(r.list.empty(), "two boxes 3 cm apart are clean: " + throughSum(r)); }
    { World w; w.addGround(-60, -60, 60, 60, 2, [](double x, double z) { return 14 * std::sin(x * 0.06) * std::cos(z * 0.05) + (x > 10 ? 9 : 0); }); Report r; run(w, r, ""); e.expect(r.list.empty(), "open sheet of land is clean: " + throughSum(r)); }
    { World w; for (int i = 0; i < 8; i++) { double z = i, s = std::tan(10 * pi / 180); w.addPoint({-3 * s, 0, z}); w.addPoint({0, 3, z}); w.addPoint({3 * s, 0, z}); } for (int i = 0; i < 7; i++) for (int k = 0; k < 2; k++) { int a = 3 * i + k; w.addFace(a, a + 3, a + 1); w.addFace(a + 1, a + 3, a + 4); } Report r; run(w, r, "fold,cut,same"); e.expect(r.list.empty(), "a ridge of 20 degrees is clean: " + throughSum(r)); }

    one("box sunk in the ground", "through.cut", {0, 0.3, 0}, 2.2, [](ThroughYard& y) { y.w.addBox({-1.2, -1, -1.2}, {1.2, 2, 1.2}, 1, 1, 0.3); }, false);
    one("beam end through a wall", "through.cut", {3, 3, -0.6}, 0.5, [](ThroughYard& y) { y.w.addBox({2, 2.9, -0.7}, {4, 3.1, -0.5}, 2, 1, 0.1); }, false);
    { World w; w.addPoint({200, 9, -240}); for (V q : {V{2, 0, -1}, V{2, 0, 1}, V{2, -1, 0.2}, V{2, 1, 0.2}, V{-2, 0, -1}, V{-2, 0, 1}}) w.addPoint(V{200, 9, -240} + q); w.addFace(0, 1, 2); w.addFace(0, 3, 4); w.addFace(0, 5, 6); Report r; run(w, r, "cut"); e.expect(r.count("through.cut") == 1 && r.found("through.cut", {201, 9, -239.9}, 0.3), "two faces with one common point cross away from it: " + throughSum(r)); }
    { World w; w.addPoint({0, 0, 0}); for (int i = 0; i < 9; i++) w.addPoint({std::cos(i * 0.7), 0.4 * (i % 2), std::sin(i * 0.7)}); for (int i = 1; i < 9; i++) w.addFace(0, i + 1, i); Report r; run(w, r, "cut,same,fold"); e.expect(r.list.empty(), "a jagged fan round one point is clean: " + throughSum(r)); }

    one("two slabs with their tops in one plane", "through.same", {0.5, 2, 0}, 0.8, [](ThroughYard& y) { y.w.addBox({-1, 1.4, -1}, {1, 2, 1}, 1, 1); y.w.addBox({0, 1.5, -0.9}, {2, 2.0005, 0.9}, 2, 1); }, false);
    one("box laid on a wall, not joined", "through.same", {5, 6.1, -5}, 0.9, [](ThroughYard& y) { int b = (int)y.w.p.size(); y.w.addBox({4.4, 6, -5.6}, {5.6, 7, -4.4}, 2, 1); for (int i = b; i < b + 8; i++) y.w.p[i].y += 0.02 * y.w.p[i].x; }, false);
    { ThroughYard y; y.w.addBox({-1, 1.4, -1}, {1, 1.401, 1}, 2, 1); Report r; y.go(r); e.expect(r.count("through.same") == 1 && r.list[0].grade == bad, "a sheet of 1 mm: " + throughSum(r)); }

    one("a pleat in the ground", "through.fold", {-7.7, 0.4, 0}, 4.2, [](ThroughYard& y) { for (int j = -3; j <= 3; j++) { for (int i = -10; i < -6; i++) y.w.p[y.low[{i, j}]].y = 0.4; y.w.p[y.low[{-9, j}]] = {-7.3, 0.41, (double)j}; } }, false);
    one("a pleat a hand wide on a wall top", "through.fold", {5.5, 6.1, -2.5}, 0.6, [](ThroughYard& y) { int a = y.high[{5, -3}], b = y.high[{5, -2}], c = y.high[{6, -3}], d = y.high[{6, -2}]; for (int i = (int)y.w.f.size() - 1; i >= 0; i--) { auto q = y.w.f[i]; int k = 0; for (int s = 0; s < 3; s++) k += q[s] == a || q[s] == b || q[s] == c || q[s] == d; if (k == 3) y.drop(i); } auto at = [&](double x, int z) { return y.w.addPoint({x, 6 + 0.02 * x, (double)z}); }; int p[4][2] = {{a, b}, {at(5.6, -3), at(5.6, -2)}, {at(5.4, -3), at(5.4, -2)}, {c, d}}; for (int k = 1; k < 3; k++) for (int s = 0; s < 2; s++) y.w.p[p[k][s]].y += k == 1 ? 0.03 : -0.0; for (int k = 0; k < 3; k++) { y.w.addFace(p[k][0], p[k][1], p[k + 1][0], 1, 1); y.w.addFace(p[k + 1][0], p[k][1], p[k + 1][1], 1, 1); } }, false);

    one("a missing face in a wall", "through.hole", {3, 3, -2.5}, 3.4, [](ThroughYard& y) { y.drop(y.nearest({3, 2, -2.3})); });
    one("a missing face in the ground", "through.hole", {0.5, 0, 9.5}, 1.2, [](ThroughYard& y) { y.drop(y.nearest({0.3, 0, 9.3})); });
    one("a face turned inside out", "through.hole", {-5.3, 6, 2.4}, 1, [](ThroughYard& y) { int f = y.nearest({-5.3, 5.9, 2.4}); y.invert(f, f + 1); });
    one("a skin that runs through itself", "through.hole", {1.1, 3.3, 0}, 1.2, [](ThroughYard& y) { const double p[4][2] = {{0, 2}, {2, 2}, {0.9, 3.3}, {1.3, 3.3}}; int b = (int)y.w.p.size(); for (auto& q : p) for (int z = -1; z < 2; z += 2) y.w.addPoint({q[0], q[1], (double)z}); for (int i = 0; i < 4; i++) { int k = (i + 1) % 4; y.w.addFace(b + 2 * i, b + 2 * k, b + 2 * k + 1, 1, 1); y.w.addFace(b + 2 * i, b + 2 * k + 1, b + 2 * i + 1, 1, 1); } y.w.addFace(b + 1, b + 3, b + 5, 1, 1); y.w.addFace(b + 1, b + 5, b + 7, 1, 1); y.w.addFace(b, b + 4, b + 2, 1, 1); y.w.addFace(b, b + 6, b + 4, 1, 1); }, false);
    one("a crack one centimetre wide", "through.hole", {5, 6.1, -4.7}, 0.8, [](ThroughYard& y) { int f = y.nearest({5.3, 6.1, -4.7}); int v = y.w.f[f].a; y.w.f[f].a = y.w.addPoint(y.w.p[v] + V{0.012, 0, 0.012}); });
    { ThroughYard y; int a = (int)y.w.f.size(); y.w.addBox({-4.5, 2, -6}, {4.5, 4.6, -4}, 1, 1); y.invert(a, (int)y.w.f.size()); int f = y.nearest({1.5, 4.6, -4.7}); y.drop(f); Report r; y.go(r); e.expect(r.found("through.hole", {0, 4.6, -5}, 5.2) && r.count("through") == r.count("through.hole"), "a hole in the ceiling of a room nobody sees from outside: " + throughSum(r)); }

    one("a block turned inside out", "through.inside", {0, 2, 0}, 0.4, [](ThroughYard& y) { int a = (int)y.w.f.size(); y.w.addBox({-0.7, 1.5, -0.5}, {0.7, 2.5, 0.5}, 1, 1, 0.3); y.invert(a, (int)y.w.f.size()); });
    { ThroughYard y; y.invert(0, (int)y.w.f.size()); Report r; y.go(r); e.expect(r.count("through.inside") >= 1 && r.count("through") == r.count("through.inside"), "the whole world turned inside out: " + throughSum(r)); }
    { World w; w.addGround(-30, -30, 30, 30, 1.5, [](double x, double z) { return std::sin(x * 0.2) + std::cos(z * 0.3); }); for (auto& f : w.f) std::swap(f.b, f.c); Report r; run(w, r, ""); e.expect(r.count("through.inside") == 1 && r.list.size() == 1, "a sheet of land upside down: " + throughSum(r)); }

    one("a block inside a wall", "through.buried", {5, 3, -5}, 0.7, [](ThroughYard& y) { y.w.addBox({4.5, 2.5, -5.5}, {5.5, 3.5, -4.5}, 1, 1, 0.2); });
    one("the foot of a post under the ground", "through.buried", {0, -1, 0}, 1.4, [](ThroughYard& y) { y.w.addBox({-0.5, -2, -0.5}, {0.5, 2, 0.5}, 2, 1); }, false);

    { ThroughYard y; vector<V> at; for (int i = 0; i < 24; i++) { V q{-11 + 2.0 * (i % 12), 0, i < 12 ? 8.5 : -9.5}; at.push_back(q); } for (V q : at) { int f = y.nearest({q.x, ThroughYard::tall(q.x, q.z), q.z}); y.invert(f, f + 1); } Report r; y.go(r); size_t got = 0; for (V q : at) got += r.found("through.hole", q, 1.2); e.expect(got == at.size(), say("24 turned faces at once, %zu found: ", got) + throughSum(r)); }

    auto crate = [](const string& name, const string& kind, V lo, V hi) { World b; b.addBox(lo, hi); Copies c; c.name = name; c.part = "wards"; c.kind = kind; c.p = b.p; c.f = b.f; return c; };
    struct Prop { const char *what, *name, *kind; V lo, hi; Frame at; int want; };
    const vector<Prop> props = {
        {"crate on the ground", "crate/1", "timber", {-0.4, 0, -0.4}, {0.4, 0.8, 0.4}, {{0, 0.27, 0}, 0.4, 0, 1}, 0}, {"crate half in a wall", "crate/2", "timber", {-0.4, 0, -0.4}, {0.4, 0.8, 0.4}, {{3.1, 1.5, -1}, 0, 0, 1}, 1}, {"post in the ground", "post/1", "timber", {-0.1, -0.7, -0.1}, {0.1, 1.9, 0.1}, {{1, 0.3, 1}, 0, 0, 1}, 0},
        {"beam with its end in a wall", "beam/1", "timber", {-1, -0.1, -0.1}, {1, 0.1, 0.1}, {{2.25, 3, -1}, 0, 0, 1}, 0}, {"pole through a wall", "pole/1", "timber", {-4, -0.05, -0.05}, {4, 0.05, 0.05}, {{5, 3, -1}, 0, 0, 1}, 1}, {"crown of a tree against a wall", "tree/1", "forest", {-2, 0, -2}, {2, 5, 2}, {{1.8, 0.2, -1}, 0, 0, 1}, 0},
        {"trunk of a tree in a wall", "tree/2", "forest", {-2, 0, -2}, {2, 5, 2}, {{4, 0.2, -1}, 0, 0, 1}, 1}, {"boulder a third sunk", "stone/1", "boulders", {-0.5, -0.3, -0.5}, {0.5, 0.6, 0.5}, {{9, 0, 9}, 0.5, 0.1, 1}, 0}, {"boulder in a wall", "stone/2", "boulders", {-0.5, -0.3, -0.5}, {0.5, 0.6, 0.5}, {{7, 0.6, 1}, 0, 0, 1}, 1}};
    for (auto& q : props) for (int far = 0; far < 2; far++) { ThroughYard y; ThroughMove m; if (far) m = {{210, 30, -190}, 0.8, 0, 1, false}; Copies c = crate(q.name, q.kind, q.lo, q.hi); Frame f = q.at; f.at = m(f.at); f.turn += m.turn; c.frames.push_back(f); y.w.copies.push_back(c); Report r; y.go(r, m, "prop"); e.expect((int)r.count("through.prop") == q.want && (!q.want || r.found("through.prop", f.at, 4.2)), string(q.what) + (far ? ", far" : "") + ": " + throughSum(r)); }
    { ThroughYard y; Copies a = crate("crate/3", "timber", {-0.4, 0, -0.4}, {0.4, 0.8, 0.4}), b = crate("cask/1", "timber", {-0.3, 0, -0.3}, {0.3, 0.9, 0.3}); a.frames = {{{0, 0.6, 0}, 0, 0, 1}, {{-2, 0.6, 0}, 0, 0, 1}}; b.frames = {{{0.35, 0.6, 0.1}, 0.3, 0, 1}, {{-2, 1.41, 0}, 0, 0, 1}}; y.w.copies = {a, b}; Report r; y.go(r, {}, "prop"); e.expect(r.count("through.prop") == 1 && r.found("through.prop", {0.2, 1, 0}, 0.7), "cask in a crate, the stacked one is clean: " + throughSum(r)); }
    { ThroughYard y; Copies a = crate("cart/1", "timber", {-0.8, 0, -1.4}, {0.8, 1.3, 1.4}); a.frames = {{{0.3, 0, 5}, 0, 0, 1}, {{-9, 0.2, -9}, 0, 0, 1}}; y.w.copies = {a}; Json plan = Json::parse("{\"roads\": [{\"name\": \"yard\", \"width\": 2.0, \"points\": [[0, 11, 0.2], [0, 2, 0.2]]}]}"); y.w.places.push_back({"door", "gap", {0, 0.2, 5}, 0, 1, 2, 2.2, "gates"}); y.w.ways.push_back({"passage", "gates", {{{0, 0.2, 9}, 1.4, 2}, {{0, 0.2, 3}, 1.4, 2}}}); Report r; y.go(r, {}, "prop", plan); e.expect(r.count("through.prop") == 1 && r.list[0].grade == blocks && r.found("through.prop", {0, 0.5, 5}, 2), "cart in a gate and on a road: " + throughSum(r)); }
    return e.done();
}
static Enlist throughEntry("through", "surfaces that cross, lie in one plane or fold flat, holes and faces seen from behind, pieces inside out, faces buried in other solids, copies stuck in walls or ways: through=cut,same,fold,hole,inside,buried,prop through.rays= time=1", throughRun, throughTest);
}
