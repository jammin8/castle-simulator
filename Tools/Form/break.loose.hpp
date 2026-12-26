#pragma once
#include "break.hpp"
#include <initializer_list>
#include <tuple>

namespace brk {
struct LooseItem { V at; double size = 0; int grade = small; string what; int face = -1; string owner = "?"; };
struct LooseTouch { V at; int mine = -1, other = -1; bool pierced = false; };
struct LoosePiece {
    int id = 0; vector<int> faces; Box box; double area = 0, volume = 0; V mass, low; bool open = false, cavity = false, inside = false, outside = false, held = false;
    vector<LooseTouch> touch; map<int, int> near;
};
struct LooseField {
    double x0 = 0, z0 = 0, step = 1; int nx = 0, nz = 0; vector<float> h; vector<uint8_t> steep, rim, scree;
    bool in(int i, int k) const { return i >= 0 && k >= 0 && i < nx && k < nz; }
    float at(int i, int k) const { return in(i, k) ? h[(size_t)k * nx + i] : NAN; }
    int col(double x) const { return (int)std::floor((x - x0) / step); }
    int row(double z) const { return (int)std::floor((z - z0) / step); }
};
struct LooseBlock { V at; double wide = 0, deep = 0, tall = 0, top = 0, low = 0, foot = 1, size = 0, slope = -1, even = 0, sunk = -1, away = -1; V fall; int face = -1; bool whole = false, wild = false, wedged = false, wet = false; string name, owner = "?"; vector<int> skip; int copy = -1; };
struct LooseState { vector<int> comp; vector<LoosePiece> piece; int main = -1; bool scan = false; LooseField field; vector<LooseBlock> block; };

inline bool looseSkirt(const World& w, int f) { return w.kind[f] == 255 || w.stuff(f) == Stuff::skirt; }
inline string looseTag(const World& w, int f) { auto i = w.tagName.find(w.tag[f]); return i == w.tagName.end() || i->second == "none" || i->second == "mixed" ? "" : i->second; }
inline string looseKey(const string& tag) {
    if (tag.rfind("in-", 0) == 0) return "tower/" + tag.substr(3, tag.find_first_of("/. ") == string::npos ? string::npos : tag.find_first_of("/. ") - 3);
    size_t cut = 0; int parts = tag.rfind("wall/", 0) == 0 ? 4 : 2; for (int k = 0; k < parts && cut != string::npos; k++) cut = tag.find('/', k ? cut + 1 : 0);
    string s = tag.substr(0, cut); size_t dot = s.find('.'); return dot == string::npos ? s : s.substr(0, dot);
}
inline bool looseHas(const string& s, std::initializer_list<const char*> words) { for (auto w : words) if (s.find(w) != string::npos) return true; return false; }
inline bool looseStone(Stuff s) { return s == Stuff::dressed || s == Stuff::rubble || s == Stuff::paving || s == Stuff::plaster; }

inline void looseEmit(Job& j, const string& kind, vector<LooseItem>& list, double gap, const string& unitName) {
    j.r.number(kind + " " + unitName, (double)list.size(), "%.0f"); if (list.empty()) return;
    vector<V> at; for (auto& i : list) at.push_back(i.at);
    vector<LooseItem> out;
    for (auto& c : clusters(at, {}, gap)) {
        int best = c.members[0]; for (int m : c.members) if (list[m].grade > list[best].grade || (list[m].grade == list[best].grade && list[m].size > list[best].size)) best = m;
        LooseItem q = list[best]; if (c.members.size() > 1) q.what += say(" [and %zu more like it within %.0f m]", c.members.size() - 1, max(1.0, len(c.box.span()))); if (c.members.size() >= 12 && q.grade == small) q.grade = bad; out.push_back(q);
    }
    std::stable_sort(out.begin(), out.end(), [](const LooseItem& a, const LooseItem& b) { return a.grade != b.grade ? a.grade > b.grade : a.size > b.size; });
    if (out.size() > 40) j.r.number(kind + " places not listed one by one", (double)out.size() - 40, "%.0f");
    for (size_t i = 0; i < out.size() && i < 40; i++) j.r.fault(kind, out[i].grade, out[i].at, out[i].size, out[i].what, out[i].owner, out[i].face);
}

inline double looseEdges(V a, V b, V c, V d, V& p, V& q) {
    V u = b - a, v = d - c, r = a - c; double A = dot(u, u), E = dot(v, v), F = dot(v, r), C = dot(u, r), B = dot(u, v), den = A * E - B * B, s = den > 1e-12 * A * E ? clamp((B * F - C * E) / den, 0, 1) : 0, t = E > 0 ? (B * s + F) / E : 0;
    if (t < 0) { t = 0; s = A > 0 ? clamp(-C / A, 0, 1) : 0; } else if (t > 1) { t = 1; s = A > 0 ? clamp((B - C) / A, 0, 1) : 0; }
    p = a + u * s; q = c + v * t; return len(p - q);
}
inline double looseMeet(const V* a, const V* b, double reach, vector<pair<V, bool>>* out = nullptr) {
    double best = 1e30; auto take = [&](double d, V at, bool in) { best = min(best, d); if (out && d <= reach) out->push_back({at, in}); };
    for (int s = 0; s < 2; s++) {
        const V *p = s ? b : a, *q = s ? a : b; V n = cross(q[1] - q[0], q[2] - q[0]); double l = len(n); if (l < 1e-14) continue; n = n * (1 / l);
        for (int k = 0; k < 3; k++) {
            V c = Tree::onFace(p[k], q[0], q[1], q[2]); take(len(c - p[k]), c, false);
            V e = p[(k + 1) % 3]; double d0 = dot(p[k] - q[0], n), d1 = dot(e - q[0], n); if ((d0 > 0) == (d1 > 0) || std::fabs(d0 - d1) < 1e-12) continue;
            V x = p[k] + (e - p[k]) * (d0 / (d0 - d1)); if (len(Tree::onFace(x, q[0], q[1], q[2]) - x) < 1e-9) { double rim = 1e30; for (int m = 0; m < 3; m++) { V u = q[(m + 1) % 3] - q[m]; rim = min(rim, len(cross(u, x - q[m])) / max(1e-12, len(u))); } take(0, x, min(rim, min(std::fabs(d0), std::fabs(d1))) > 0.002); }
        }
    }
    for (int i = 0; i < 3; i++) for (int k = 0; k < 3; k++) { V p, q; double d = looseEdges(a[i], a[(i + 1) % 3], b[k], b[(k + 1) % 3], p, q); take(d, (p + q) * 0.5, false); }
    return best;
}
inline Box looseBox(const V* t, double grow) { Box b; for (int k = 0; k < 3; k++) b.add(t[k]); b.grow(grow); return b; }
inline void looseCorners(const World& w, int f, V* t) { for (int k = 0; k < 3; k++) t[k] = w.p[w.f[f][k]]; }

inline double looseOutside(const vector<V>& pts, V m) {
    vector<pair<double, double>> p, h; for (auto& q : pts) p.push_back({q.x, q.z}); std::sort(p.begin(), p.end()); p.erase(std::unique(p.begin(), p.end()), p.end()); if (p.empty()) return 1e9;
    auto turn = [](pair<double, double> a, pair<double, double> b, pair<double, double> c) { return (b.first - a.first) * (c.second - a.second) - (b.second - a.second) * (c.first - a.first); };
    auto line = [&](pair<double, double> a, pair<double, double> b) { double x = b.first - a.first, y = b.second - a.second, l = x * x + y * y, t = l > 0 ? clamp(((m.x - a.first) * x + (m.z - a.second) * y) / l, 0, 1) : 0; return std::hypot(a.first + x * t - m.x, a.second + y * t - m.z); };
    if (p.size() < 3) return line(p[0], p.back());
    h.resize(2 * p.size()); size_t k = 0; for (size_t i = 0; i < p.size(); i++) { while (k >= 2 && turn(h[k - 2], h[k - 1], p[i]) <= 0) k--; h[k++] = p[i]; }
    for (size_t i = p.size() - 1, low = k + 1; i-- > 0;) { while (k >= low && turn(h[k - 2], h[k - 1], p[i]) <= 0) k--; h[k++] = p[i]; }
    k--; bool in = k >= 3; double d = 1e9; for (size_t i = 0; i < k; i++) { auto a = h[i], b = h[(i + 1) % k]; in &= turn(a, b, {m.x, m.z}) >= 0; d = min(d, line(a, b)); } return in ? 0 : d;
}

inline void looseParts(const World& w, LooseState& s) {
    size_t n = w.p.size(); vector<int> up(n); std::iota(up.begin(), up.end(), 0);
    auto top = [&](int i) { while (up[i] != i) { up[i] = up[up[i]]; i = up[i]; } return i; };
    size_t slots = 1; while (slots < n * 2 + 2) slots <<= 1;
    {
        vector<int> table(slots, -1), same(n); size_t twins = 0;
        for (size_t i = 0; i < n; i++) { uint64_t h = 0; for (int k = 0; k < 3; k++) { double v = w.p[i][k] + 0.0; uint64_t b; memcpy(&b, &v, 8); h = (h ^ b) * 0x9E3779B97F4A7C15ull; h ^= h >> 29; } size_t q = h & (slots - 1); while (table[q] >= 0 && len(w.p[table[q]] - w.p[i]) != 0) q = (q + 1) & (slots - 1); if (table[q] < 0) table[q] = (int)i; else twins++; same[i] = table[q]; }
        if (twins * 5 > n) for (size_t i = 0; i < n; i++) up[top((int)i)] = top(same[i]);
    }
    for (auto& f : w.f) { int a = top(f.a), b = top(f.b), c = top(f.c); int m = min(a, min(b, c)); up[a] = up[b] = up[c] = m; }
    vector<int> name(n, -1); s.comp.resize(w.f.size()); vector<double> area; vector<int> count;
    for (size_t i = 0; i < w.f.size(); i++) { int r = top(w.f[i].a); if (name[r] < 0) { name[r] = (int)area.size(); area.push_back(0); count.push_back(0); } s.comp[i] = name[r]; area[name[r]] += w.area[i]; count[name[r]]++; }
    for (size_t k = 0; k < area.size(); k++) if (s.main < 0 || area[k] > area[s.main]) s.main = (int)k;
    s.piece.resize(area.size()); for (size_t k = 0; k < area.size(); k++) { s.piece[k].id = (int)k; if ((int)k != s.main) s.piece[k].faces.reserve(count[k]); }
    for (size_t i = 0; i < w.f.size(); i++) if (s.comp[i] != s.main) s.piece[s.comp[i]].faces.push_back((int)i);
    Box land; for (size_t i = 0; i < w.f.size(); i++) if (s.comp[i] == s.main) land.add(w.mid((int)i));
    each(s.piece.size(), [&](size_t k) {
        LoosePiece& p = s.piece[k]; if ((int)k == s.main) { p.held = true; return; }
        for (int f : p.faces) for (int c = 0; c < 3; c++) p.box.add(w.p[w.f[f][c]]);
        V o = p.box.mid(), m; vector<array<double, 7>> e; e.reserve(p.faces.size() * 3); p.low = {0, 1e30, 0}; V slack;
        for (int f : p.faces) {
            V t[3]; looseCorners(w, f, t); p.area += w.area[f]; slack = slack + w.n[f] * w.area[f]; double v = dot(t[0] - o, cross(t[1] - o, t[2] - o)) / 6; p.volume += v; m = m + (t[0] + t[1] + t[2] - o * 3) * (v / 4); for (V q : t) if (q.y < p.low.y) p.low = q;
            for (int c = 0; c < 3; c++) { V a = t[c], b = t[(c + 1) % 3]; bool turn = std::tie(b.x, b.y, b.z) < std::tie(a.x, a.y, a.z); if (turn) std::swap(a, b); e.push_back({a.x, a.y, a.z, b.x, b.y, b.z, turn ? -1.0 : 1.0}); }
        }
        std::sort(e.begin(), e.end()); size_t rim = 0; for (size_t a = 0; a < e.size();) { size_t b = a; double sum = 0; while (b < e.size() && std::equal(e[a].begin(), e[a].begin() + 6, e[b].begin())) sum += e[b++][6]; rim += sum != 0; a = b; }
        p.open = rim > 0; p.mass = std::fabs(p.volume) > 1e-12 ? o + m * (1 / p.volume) : o; if (!p.box.holds(p.mass)) p.mass = o;
        V high = p.low; for (int f : p.faces) for (int c = 0; c < 3; c++) if (w.p[w.f[f][c]].y > high.y) high = w.p[w.f[f][c]];
        Hit h; bool under = w.tree.first(high, V{0.0007, 1, 0.0004}, 1e-5, 1e9, h) && !h.front && s.comp[h.face] != p.id;
        if (!p.open && p.volume < 0) { p.cavity = under; p.volume = -p.volume; }
        if (!p.cavity && under) { int in = 0, tried = 0; for (size_t q = 0; q < p.faces.size() && tried < 12; q += max<size_t>(1, p.faces.size() / 12)) { tried++; V c = w.mid(p.faces[q]); Hit g; V from = c + w.n[p.faces[q]] * 1e-4; while (w.tree.first(from, V{0.0007, 1, 0.0004}, 1e-6, 1e9, g) && s.comp[g.face] == p.id) from = from + V{0.0007, 1, 0.0004} * (g.t + 1e-6); if (g.face >= 0 && s.comp[g.face] != p.id && !g.front) in++; } p.inside = in == tried; }
        V c = p.box.mid(); p.outside = c.x < land.lo[0] + 1 || c.x > land.hi[0] - 1 || c.z < land.lo[2] + 1 || c.z > land.hi[2] - 1;
    }, 1);
    std::set<int> kinds; bool pieces = false; for (auto k : w.kind) if (kinds.size() < 4) kinds.insert(k); for (auto& [t, n] : w.tagName) pieces |= n.find('/') != string::npos;
    if (kinds.size() < 3 && !pieces) {
        vector<uint64_t> e; for (size_t i = 0; i < w.f.size(); i++) if (s.comp[i] == s.main) for (int k = 0; k < 3; k++) { uint64_t a = w.f[i][k], b = w.f[i][(k + 1) % 3]; e.push_back(min(a, b) << 32 | max(a, b)); } std::sort(e.begin(), e.end()); size_t torn = 0;
        for (size_t a = 0; a < e.size();) { size_t b = a; while (b < e.size() && e[b] == e[a]) b++; if (b - a == 1) { V q = w.p[e[a] >> 32]; torn += q.x > w.box.lo[0] + 1 && q.x < w.box.hi[0] - 1 && q.z > w.box.lo[2] + 1 && q.z < w.box.hi[2] - 1; } a = b; } s.scan = torn >= 20;
    }
    each(s.piece.size(), [&](size_t k) {
        LoosePiece& p = s.piece[k]; if (p.id == s.main || p.cavity || p.inside) return; vector<pair<V, bool>> at;
        for (int f : p.faces) {
            V a[3]; looseCorners(w, f, a);
            w.tree.touching(looseBox(a, 0.01), [&](int g) { if (s.comp[g] == p.id || s.piece[s.comp[g]].cavity) return; V b[3]; looseCorners(w, g, b); at.clear(); if (looseMeet(a, b, 0.01, &at) > 0.01) return; p.near.emplace(s.comp[g], g); if (p.touch.size() < 60000) for (auto& q : at) p.touch.push_back({q.first, f, g, q.second}); });
        }
    }, 1);
    vector<vector<int>> link(s.piece.size()); for (auto& p : s.piece) for (auto& [o, g] : p.near) { link[p.id].push_back(o); link[o].push_back(p.id); }
    vector<int> todo{s.main}; while (!todo.empty()) { int k = todo.back(); todo.pop_back(); for (int o : link[k]) if (!s.piece[o].held) { s.piece[o].held = true; todo.push_back(o); } }
}

inline double looseGap(const World& w, const LooseState& s, const LoosePiece& p, double reach, V& at, int& face) {
    double best = reach; face = -1; size_t step = max<size_t>(1, p.faces.size() / 3000);
    for (size_t i = 0; i < p.faces.size(); i += step) for (int c = 0; c < 3; c++) { V q = w.p[w.f[p.faces[i]][c]], a; int f = w.tree.closest(q, best, a, [&](int g) { return s.comp[g] != p.id && s.piece[s.comp[g]].held; }); if (f >= 0 && len(a - q) < best) { best = len(a - q); at = a; face = f; } }
    if (face >= 0) for (size_t i = 0; i < p.faces.size(); i += step) { V a[3]; looseCorners(w, p.faces[i], a); w.tree.touching(looseBox(a, best), [&](int g) { if (s.comp[g] == p.id || !s.piece[s.comp[g]].held) return; V b[3]; looseCorners(w, g, b); double d = looseMeet(a, b, 0); if (d < best) { best = d; face = g; } }); }
    return best;
}

inline void looseFloats(Job& j, LooseState& s) {
    const World& w = j.w; vector<LooseItem> hang, chip, tip; size_t cavities = 0, inside = 0, outside = 0, sheets = 0, scraps = 0, kept = 0, nailed = 0;
    map<int, pair<double, bool>> whole; for (auto& p : s.piece) if (p.id != s.main && !p.faces.empty()) for (int t : {w.tag[p.faces[0]]}) { auto& q = whole[t]; q.first = max(q.first, p.volume); q.second |= !p.held; }
    std::set<int> body; for (size_t i = 0; i < w.f.size(); i++) if (s.comp[i] == s.main && w.tag[i] > 0) body.insert(w.tag[i]);
    std::mutex lock;
    each(s.piece.size(), [&](size_t k) {
        LoosePiece& p = s.piece[k]; if (p.id == s.main) return; auto count = [&](size_t& n) { std::lock_guard<std::mutex> g(lock); n++; };
        if (p.cavity) return count(cavities); if (p.inside) return count(inside);
        if (s.scan) return count(p.held ? scraps : sheets);
        int big = p.faces[0]; for (int f : p.faces) if (w.area[f] > w.area[big]) big = f; if (looseSkirt(w, big)) return;
        double wide = len(p.box.span()); V at, m = p.box.mid(); int face = -1; string tag = looseTag(w, big);
        if (!p.open && p.volume < 0.002) {
            auto q = whole.find(w.tag[big]); if (p.held && !tag.empty() && !body.count(w.tag[big]) && q->second.first < 0.002 && !q->second.second) return count(kept);
            double thin = 2 * p.volume / max(1e-9, p.area); LooseItem i{m, p.volume * 1000, !p.held && thin < 0.004 && p.area > 1 ? bad : small, wide > 0.3 && thin < 0.004 ? say("skin %.1f mm thick and %.0f x %.0f x %.0f cm across, %s; stone and timber are never this thin, it is a leftover of joining solids that nearly share a face", thin * 1000, p.box.span().x * 100, p.box.span().y * 100, p.box.span().z * 100, p.held ? "lying against other faces" : "touching nothing") : say("chip of %.2f litres, %.0f x %.0f x %.0f cm, %s; real stone leaves no such crumb, it is a leftover of joining solids", p.volume * 1000, p.box.span().x * 100, p.box.span().y * 100, p.box.span().z * 100, p.held ? "lying against other faces" : "touching nothing"), big, "?"}; std::lock_guard<std::mutex> g(lock); chip.push_back(i); return;
        }
        if (!p.held) {
            double gap = looseGap(w, s, p, 6, at, face); if (p.outside && (face < 0 || gap > 0.5)) return count(outside);
            Hit h; double drop = 1e9; size_t step = max<size_t>(1, p.faces.size() / 400); for (size_t i = 0; i < p.faces.size(); i += step) for (int c = 0; c < 3; c++) { V q = w.p[w.f[p.faces[i]][c]]; if (w.tree.first(q, V{0, -1, 0}, 1e-6, 1e9, h) && s.comp[h.face] != p.id) drop = min(drop, h.t); }
            string below = drop < 1e8 ? say("%.2f m of air under it", drop) : string("nothing at all under it"), beside = face >= 0 ? say("nearest thing %.3f m away (%s)", gap, w.name(face).c_str()) : string("nothing within 6 m");
            double seen = min(gap, drop); int g = seen > 0.05 && wide > 0.5 ? blocks : seen > 0.02 || wide > 0.5 ? bad : small; if (p.open && g > bad) g = bad; if (gap < 0.05 && looseHas(tag, {"shutter", "leaf", "door", "hatch", "lid"})) g = small;
            LooseItem i{m, wide, g, say("%s %.2f x %.2f x %.2f m hangs in the air: %s, %s; a real one rests on or is built into something", p.open ? "open sheet" : "separate piece", p.box.span().x, p.box.span().y, p.box.span().z, below.c_str(), beside.c_str()), big, "?"}; std::lock_guard<std::mutex> l(lock); hang.push_back(i); return;
        }
        if (p.open || p.touch.empty()) return;
        Stuff st = w.stuff(big); bool fixed = st == Stuff::timber || st == Stuff::metal || st == Stuff::roof; vector<V> rest, under; bool built = false, side = false; double lo = 1e30, hi = -1e30; Box spot;
        for (auto& t : p.touch) {
            double o = w.n[t.other].y, e = w.n[t.mine].y; rest.push_back(t.at); spot.add(t.at); lo = min(lo, t.at.y); hi = max(hi, t.at.y);
            if (t.pierced && std::fabs(o) < 0.5) built = true;
            if (o > 0.2 && e < 0.3) under.push_back(t.at);
            else if (e < -0.2 && o > 0.05) under.push_back(t.at);
            if (o < -0.2 && e > 0.2) built = true; if (std::fabs(o) < 0.3 && std::fabs(e) < 0.3 && t.at.y > p.low.y + 0.1 * p.box.span().y) side = true;
        }
        if (built) return; if (fixed && (side || under.empty())) return count(nailed);
        double tall = p.box.span().y, out = looseOutside(rest, p.mass), foot = std::hypot(spot.span().x, spot.span().z); string on = w.name(p.touch[0].other); LooseItem i{p.mass, wide, small, "", big, "?"};
        if (under.empty()) { i.grade = wide > 0.5 ? bad : small; i.what = say("piece of %.0f litres only leans flat against %s, nothing carries it from below; a real stone would slide down", p.volume * 1000, on.c_str()); }
        else if (foot < 0.02 && wide > 0.25) { i.grade = wide > 0.6 ? bad : small; i.at = spot.mid(); i.what = say("piece %.2f m long and %.2f m high stands on one point %.0f mm wide on %s; a real one lies on at least three spread points", wide, tall, foot * 1000, on.c_str()); }
        else if (out > max(fixed ? 0.10 : 0.02, 0.02 * wide)) { i.grade = out > 0.1 * wide && wide > 0.5 ? bad : small; i.what = say("piece of %.0f litres is out of balance: its middle lies %.2f m outside what it rests on (%s); a real one would tip over", p.volume * 1000, out, on.c_str()); }
        else return;
        std::lock_guard<std::mutex> g(lock); tip.push_back(i);
    }, 1);
    j.r.number("loose separate pieces", (double)s.piece.size() - 1, "%.0f"); j.r.number("loose closed hollows inside solids, not judged", (double)cavities, "%.0f"); j.r.number("loose pieces buried in solids", (double)inside, "%.0f"); j.r.number("loose pieces past the edge of the ground, not judged", (double)outside, "%.0f"); j.r.number("loose tiny named pieces that rest", (double)kept, "%.0f"); j.r.number("loose nailed or hung timber and metal, balance not judged", (double)nailed, "%.0f");
    if (s.scan) { j.r.text("loose kind of mesh", "open scan with ragged holes: its loose bits are noise of the scan and are only counted"); j.r.number("loose scan bits touching nothing", (double)sheets, "%.0f"); j.r.number("loose scan bits touching something", (double)scraps, "%.0f"); }
    looseEmit(j, "loose.float", hang, 1.5, "pieces"); looseEmit(j, "loose.balance", tip, 1.5, "pieces"); looseEmit(j, "loose.speck", chip, 1.5, "pieces");
}

inline void looseLand(Job& j, LooseState& s) {
    const World& w = j.w; LooseField& g = s.field; bool named = w.named(); Box near; vector<double> xs, zs; for (size_t i = 0; i < w.f.size(); i += 7) if (w.area[i] < 4.5 && !looseSkirt(w, (int)i)) { V m = w.mid((int)i); xs.push_back(m.x); zs.push_back(m.z); }
    if (xs.empty() || max(w.box.span().x, w.box.span().z) < 1200) near = w.box; else { std::sort(xs.begin(), xs.end()); std::sort(zs.begin(), zs.end()); double x = xs[xs.size() / 2], z = zs[zs.size() / 2]; if (j.plan["ring"]) { V c = j.castle().mid(); x = c.x; z = c.z; } near.add(V{max(w.box.lo[0], x - 400), 0, max(w.box.lo[2], z - 400)}); near.add(V{min(w.box.hi[0], x + 400), 0, min(w.box.hi[2], z + 400)}); }
    g.x0 = near.lo[0]; g.z0 = near.lo[2]; g.step = max(1.0, max(near.span().x, near.span().z) / 1500);
    auto land = [&](int f) { if (looseSkirt(w, f) || w.n[f].y < 0.02) return false; Stuff q = w.stuff(f); return !named || q == Stuff::road || (natural(q) && q != Stuff::block); };
    Columns c; c.build(w, near.lo[0], near.lo[2], near.hi[0], near.hi[2], g.step, land); g.nx = c.nx; g.nz = c.nz; size_t n = (size_t)g.nx * g.nz; g.h.assign(n, NAN); g.steep.assign(n, 0); g.rim.assign(n, 0); g.scree.assign(n, 0);
    map<int, uint8_t> kinds; for (auto& [k, name] : w.kindName) if (looseHas(name, {"scree", "talus"})) kinds[k] = looseHas(name, {"coarse"}) ? 2 : looseHas(name, {"fine"}) ? 1 : 3;
    for (size_t k = 0; k < n; k++) if (c.size((int)k)) { auto* q = c.begin((int)k); g.h[k] = q->y; auto i = kinds.find(w.kind[q->id()]); if (i != kinds.end() && w.area[q->id()] < 4.5) g.scree[k] = i->second; }
    for (int k = 0; k < g.nz; k++) for (int i = 0; i < g.nx; i++) {
        size_t q = (size_t)k * g.nx + i; if (std::isnan(g.h[q])) continue; float a = g.at(i - 1, k), b = g.at(i + 1, k), u = g.at(i, k - 1), d = g.at(i, k + 1);
        if (std::isnan(a) || std::isnan(b) || std::isnan(u) || std::isnan(d)) { if (i < 3 || k < 3 || i >= g.nx - 3 || k >= g.nz - 3) { int ii = i < 3 ? i + 3 : i >= g.nx - 3 ? i - 3 : i, kk = k < 3 ? k + 3 : k >= g.nz - 3 ? k - 3 : k; g.rim[q] = g.h[q] - g.at(ii, kk) > 1.2 * g.step; } continue; } g.steep[q] = std::hypot(b - a, d - u) / (2 * g.step) > 1.0;
    }
}
inline int looseSource(const LooseField& g, V at, double& away, double& need) {
    int ci = g.col(at.x), ck = g.row(at.z), r = (int)(150 / g.step), got = 0; away = 1e9; need = 0; bool edge = false;
    for (int k = max(0, ck - r); k <= min(g.nz - 1, ck + r); k++) for (int i = max(0, ci - r); i <= min(g.nx - 1, ci + r); i++) {
        size_t q = (size_t)k * g.nx + i; if (!g.steep[q] && !g.rim[q]) continue; double d = std::hypot(i - ci, k - ck) * g.step, up = g.h[q] - at.y; if (d > 150 || up < 1.5) continue; double lean = up / max(g.step, d);
        if (g.steep[q]) { need = max(need, lean); if (lean > 0.36 && d < away) { away = d; got = 1; } } else if (lean > 0.25) edge = true;
    }
    if (got) return 1; if (edge || at.x - g.x0 < 6 || at.z - g.z0 < 6 || g.x0 + g.nx * g.step - at.x < 6 || g.z0 + g.nz * g.step - at.z < 6) return 2; return 0;
}

inline void looseMeasure(const World& w, LooseBlock& b) {
    double syy = 0, sx = 0, sz = 0, sxx = 0, szz = 0, sxz = 0, sy = 0, sxy = 0, szy = 0; int n = 0; std::set<int> own(b.skip.begin(), b.skip.end()); int wet = 0;
    for (int a = 0; a < 12; a++) {
        double t = a * pi / 6 + 0.1, dx = std::cos(t), dz = std::sin(t), r = 0.5 * (std::fabs(dx) * b.wide + std::fabs(dz) * b.deep) + 0.15; V from{b.at.x + dx * r, b.top + 0.3, b.at.z + dz * r}; Hit h; bool got = false;
        for (int k = 0; k < 6 && w.tree.first(from, V{0, -1, 0}, 1e-5, 60, h); k++) { from.y -= h.t; if (h.front && !own.count(h.face) && w.stuff(h.face) != Stuff::block) { got = true; break; } } if (!got) continue;
        wet += w.stuff(h.face) == Stuff::water; double x = dx * r, z = dz * r, y = from.y; n++; sx += x; sz += z; sy += y; syy += y * y; sxx += x * x; szz += z * z; sxz += x * z; sxy += x * y; szy += z * y;
    }
    if (n < 8) return; b.wet = wet >= 3; double mx = sx / n, mz = sz / n, my = sy / n, A = sxx - n * mx * mx, B = sxz - n * mx * mz, C = szz - n * mz * mz, D = sxy - n * mx * my, E = szy - n * mz * my, det = A * C - B * B; if (det < 1e-12) return;
    double gx = (D * C - E * B) / det, gz = (E * A - D * B) / det, base = my - gx * mx - gz * mz; b.slope = degrees(std::atan(std::hypot(gx, gz))); b.even = clamp((gx * D + gz * E) / max(1e-9, syy - n * my * my), 0, 1); b.fall = std::hypot(gx, gz) > 1e-6 ? unit(V{-gx, 0, -gz}) : V{1, 0, 0};
    if (b.whole) b.sunk = clamp((base - b.low) / max(1e-6, b.top - b.low), -1, 1); b.tall = b.whole ? b.top - b.low : max(0.05, b.top - base); if (!b.whole) b.low = base;
    double r = 0.5 * (std::fabs(b.fall.x) * b.wide + std::fabs(b.fall.z) * b.deep), show = max(0.02, b.top - base); V side{b.fall.z, 0, -b.fall.x};
    for (double k : {0.0, -0.4, 0.4}) for (double up : {0.2, 0.45}) { V o = V{b.at.x, base + show * up, b.at.z} + side * (k * r); Hit h; V from = o; double left = r * 1.5 + 0.15; for (int c = 0; c < 5 && left > 0 && w.tree.first(from, b.fall, 1e-5, left, h); c++) { if (h.front && !own.count(h.face)) { b.wedged = true; break; } from = from + b.fall * h.t; left -= h.t; } }
}

inline void looseGather(const World& w, LooseState& s) {
    vector<int> list; vector<int> slot(w.f.size(), -1); map<int, bool> tags; for (auto& [t, n] : w.tagName) tags[t] = n.rfind("block/", 0) == 0;
    for (size_t i = 0; i < w.f.size(); i++) { auto t = tags.find(w.tag[i]); if ((w.stuff((int)i) == Stuff::block || (t != tags.end() && t->second)) && !looseSkirt(w, (int)i)) { slot[i] = (int)list.size(); list.push_back((int)i); } }
    if (!list.empty()) {
        vector<int> up(list.size()); std::iota(up.begin(), up.end(), 0); auto top = [&](int i) { while (up[i] != i) { up[i] = up[up[i]]; i = up[i]; } return i; };
        vector<array<int, 3>> e; e.reserve(list.size() * 3); for (size_t i = 0; i < list.size(); i++) for (int k = 0; k < 3; k++) { int a = w.f[list[i]][k], b = w.f[list[i]][(k + 1) % 3]; e.push_back({min(a, b), max(a, b), (int)i}); } std::sort(e.begin(), e.end());
        for (size_t a = 0; a + 1 < e.size(); a++) if (e[a][0] == e[a + 1][0] && e[a][1] == e[a + 1][1] && w.tag[list[e[a][2]]] == w.tag[list[e[a + 1][2]]]) up[top(e[a][2])] = top(e[a + 1][2]);
        map<int, vector<int>> group; for (size_t i = 0; i < list.size(); i++) group[top((int)i)].push_back(list[i]);
        for (auto& [k, faces] : group) {
            LooseBlock b; Box q; double above = 0, below = 0; for (int f : faces) { for (int c = 0; c < 3; c++) q.add(w.p[w.f[f][c]]); double a = w.area[f] * w.n[f].y; (a > 0 ? above : below) += std::fabs(a); }
            V d = q.span(); b.name = looseTag(w, faces[0]); b.wild = b.name.empty() || b.name.rfind("block/", 0) == 0; if (max(d.x, max(d.y, d.z)) < 0.12 || above <= 0 || (!b.wild && !looseHas(b.name, {"/stone-", "/block-", "/spill", "/fallen", "/boulder", "loose stone"}))) continue; b.at = q.mid(); b.wide = d.x; b.deep = d.z; b.top = q.hi[1]; b.low = q.lo[1]; b.tall = d.y; b.foot = 1 - below / above; b.face = faces[0]; for (int f : faces) if (w.area[f] * w.n[f].y > w.area[b.face] * w.n[b.face].y) b.face = f;
            b.whole = s.comp[faces[0]] != s.main && faces.size() == s.piece[s.comp[faces[0]]].faces.size(); b.skip = std::move(faces); s.block.push_back(std::move(b));
        }
    }
    for (size_t c = 0; c < w.copies.size(); c++) {
        const Copies& k = w.copies[c]; if (k.name.rfind("stone/", 0) && k.name.rfind("block/", 0)) continue;
        for (auto& f : k.frames) { Box q; for (V p : k.p) q.add(placed(f, p)); if (k.p.empty()) continue; LooseBlock b; V d = q.span(); b.at = q.mid(); b.wide = d.x; b.deep = d.z; b.tall = d.y; b.top = q.hi[1]; b.low = q.lo[1]; b.whole = b.wild = true; b.name = k.name; b.owner = k.part.empty() ? "blocks" : k.part; b.copy = (int)c; s.block.push_back(std::move(b)); }
    }
    each(s.block.size(), [&](size_t i) { looseMeasure(w, s.block[i]); auto& b = s.block[i]; b.size = std::cbrt(max(1e-9, b.wide * b.deep * b.tall)); }, 16);
}

inline void looseBlocks(Job& j, LooseState& s) {
    const World& w = j.w; vector<LooseItem> steep, bare, orphan, large, field; size_t unknown = 0, sourced = 0, wild = 0; std::mutex lock; auto& all = s.block;
    vector<pair<double, int>> line; double widest = 0; for (size_t i = 0; i < all.size(); i++) { line.push_back({all[i].at.x, (int)i}); widest = max(widest, max(all[i].wide, all[i].deep)); } std::sort(line.begin(), line.end());
    each(all.size(), [&](size_t i) {
        LooseBlock& b = all[i]; auto put = [&](vector<LooseItem>& to, int grade, double size, const string& t) { std::lock_guard<std::mutex> g(lock); to.push_back({{b.at.x, (b.top + b.low) / 2, b.at.z}, size, grade, (b.name.empty() ? "" : b.name + ": ") + t, b.face, b.owner}); };
        double rx = max(b.wide, b.deep), show = b.top - b.low; bool held = b.wedged;
        if (b.slope > 33 && !held) for (auto q = std::lower_bound(line.begin(), line.end(), pair<double, int>{b.at.x - rx - widest, -1}); q != line.end() && q->first < b.at.x + rx + widest; ++q) { auto& o = all[q->second]; if (q->second == (int)i) continue; V d = o.at - b.at; d.y = 0; double l = len(d); if (l < 0.6 * (rx + max(o.wide, o.deep)) && dot(d, b.fall) > 0.5 * l && o.size > 0.4 * b.size) { held = true; break; } }
        bool deepSet = b.whole ? b.sunk > 0.4 : show < 0.5 * min(b.wide, b.deep) && b.foot > 0.6;
        if (b.slope > 33 && b.even > 0.9 && b.size > 0.25 && !held && !deepSet) put(steep, b.slope > 40 && b.size > 0.4 ? bad : small, b.size, say("block %.1f x %.1f x %.1f m lies on ground of %.0f degrees with nothing below to stop it; loose stone starts to slide at about 33", b.wide, b.tall, b.deep, b.slope));
        if (b.whole && b.sunk > -0.9 && b.slope >= 0 && b.slope < 40 && b.wild && b.size > 0.4 && b.sunk < 0.05) put(bare, small, b.size, say("block %.1f x %.1f x %.1f m only sits on the ground, %.0f%% of its height sunk in; old boulders are sunk 10 to 30%%", b.wide, b.tall, b.deep, max(0.0, b.sunk) * 100));
        if (!b.whole && b.wild && b.slope >= 0 && b.size > 0.4 && b.foot < 0.35 && b.foot > 0) put(bare, small, b.size, say("block %.1f x %.1f m seen from above stands on a foot of only %.0f%% of that; an old boulder is sunk to near its widest girth", b.wide, b.deep, b.foot * 100));
        if (!b.wild) return; { std::lock_guard<std::mutex> g(lock); wild++; }
        if (b.size > 3.3 || rx > 5.5) put(large, b.size > 5 ? bad : small, b.size, say("block %.1f x %.1f x %.1f m; the joints of this rock let go of pieces of about 3 m at most", b.wide, b.tall, b.deep));
        if (b.wet || b.size < 0.5) return; double away, need; int from = looseSource(s.field, b.at, away, need); bool ruin = false;
        if (!from) { Box q; q.add(b.at); q.lo[0] -= 15; q.hi[0] += 15; q.lo[2] -= 15; q.hi[2] += 15; q.hi[1] += 40; w.tree.touching(q, [&](int f) { if (ruin) return; Stuff m = w.stuff(f); if (!looseStone(m)) return; V c = w.mid(f); double up = c.y - b.low; if (up > 0.8 && flatLen(c - b.at) < 2 * up + 1) ruin = true; }); }
        if (from == 1) b.away = away; std::lock_guard<std::mutex> g(lock); if (from == 1 || ruin) sourced++; else if (from == 2) unknown++;
        else orphan.push_back({{b.at.x, (b.top + b.low) / 2, b.at.z}, b.size, small, (b.name.empty() ? "" : b.name + ": ") + say("block of %.1f m has no source: no rock face steeper than 45 degrees within 150 m stands high enough above it (best line %.0f degrees, a falling block needs 20), no ruined wall, no stream", b.size, degrees(std::atan(need))), b.face, b.owner});
    }, 16);
    vector<V> at; vector<int> id; for (size_t i = 0; i < all.size(); i++) if (all[i].wild) { at.push_back(all[i].at); id.push_back((int)i); }
    int fields = 0; for (auto& c : clusters(at, {}, 12)) {
        if (c.members.size() < 20) continue; fields++; vector<double> d; for (int m : c.members) d.push_back(all[id[m]].size); std::sort(d.begin(), d.end()); size_t from = d.size() / 5; double sum = 0; for (size_t i = from; i < d.size(); i++) sum += std::log(d[i] / d[from]); double n = (double)(d.size() - from), e = sum > 1e-9 ? n / sum : 99, off = 2 * e / std::sqrt(n); V m = c.box.mid(); int f = all[id[c.members[0]]].face; string own = all[id[c.members[0]]].owner; double wide = len(c.box.span());
        int near = c.members[0]; for (int q : c.members) if (len(at[q] - c.box.mid()) < len(at[near] - c.box.mid())) near = q; m = at[near];
        if (e - off > 3.5) field.push_back({m, wide, e > 7 ? bad : small, say("field of %zu blocks nearly one size: eight in ten are %.2f to %.2f m, exponent of count over size %.1f; real falls have many small and few large, exponent 1.5 to 3", d.size(), d[d.size() / 10], d[d.size() * 9 / 10], e), f, own});
        else if (e + off < 0.9) field.push_back({m, wide, small, say("field of %zu blocks has too many large ones: exponent of count over size %.1f; real falls have 1.5 to 3", d.size(), e), f, own});
        vector<pair<double, double>> far; for (int q : c.members) if (all[id[q]].away >= 0) far.push_back({all[id[q]].away, all[id[q]].size}); if (far.size() < 25) continue; vector<double> a, b; for (auto& q : far) { a.push_back(q.first); b.push_back(q.second); } std::sort(a.begin(), a.end()); std::sort(b.begin(), b.end()); if (a[a.size() * 9 / 10] - a[a.size() / 10] < 15) continue;
        double k = (double)far.size(), mid = (k - 1) / 2, ab = 0, aa = 0, bb = 0; for (auto& q : far) { double x = std::lower_bound(a.begin(), a.end(), q.first) - a.begin() - mid, y = std::lower_bound(b.begin(), b.end(), q.second) - b.begin() - mid; ab += x * y; aa += x * x; bb += y * y; } double rho = ab / std::sqrt(max(1e-9, aa * bb));
        if (rho < -max(0.35, 3 / std::sqrt(k))) field.push_back({m, wide, small, say("in this field of %.0f blocks the small ones lie farthest from the cliff (rank correlation %.2f); in a real fall the large ones roll farthest", k, rho), f, own});
    }
    j.r.number("loose blocks", (double)all.size(), "%.0f"); j.r.number("loose blocks over 0.5 m with a source", (double)sourced, "%.0f"); j.r.number("loose blocks whose source may lie past the map edge", (double)unknown, "%.0f"); j.r.number("loose block fields of 20 or more", fields, "%.0f");
    looseEmit(j, "loose.block.steep", steep, 6, "blocks"); if (bare.size() >= 8 && bare.size() * 10 > wild * 3) for (auto& q : bare) q.grade = bad; looseEmit(j, "loose.block.unsunk", bare, 12, "blocks"); looseEmit(j, "loose.block.source", orphan, 15, "blocks"); looseEmit(j, "loose.block.large", large, 6, "blocks"); looseEmit(j, "loose.block.sizes", field, 1, "fields");
}

inline void looseScree(Job& j, LooseState& s) {
    LooseField& g = s.field; vector<LooseItem> source, angle, order; size_t n = g.scree.size(); vector<uint8_t> done(n, 0); int patches = 0; vector<int> todo, cell;
    for (size_t k = 0; k < n; k++) {
        if (!g.scree[k] || done[k]) continue; cell.clear(); todo.assign(1, (int)k); done[k] = 1;
        while (!todo.empty()) { int c = todo.back(); todo.pop_back(); cell.push_back(c); int i = c % g.nx, r = c / g.nx; for (int a = -1; a <= 1; a++) for (int b = -1; b <= 1; b++) if (g.in(i + a, r + b)) { int q = (r + b) * g.nx + i + a; if (g.scree[q] && !done[q]) { done[q] = 1; todo.push_back(q); } } }
        double area = cell.size() * g.step * g.step; if (area < 200) continue; patches++; vector<pair<float, int>> by; vector<double> lean; double hc = 0, hf = 0; int nc = 0, nf = 0;
        for (int c : cell) { by.push_back({g.h[c], c}); int i = c % g.nx, r = c / g.nx; float a = g.at(i - 2, r), b = g.at(i + 2, r), u = g.at(i, r - 2), d = g.at(i, r + 2); if (!std::isnan(a + b + u + d)) lean.push_back(degrees(std::atan(std::hypot(b - a, d - u) / (4 * g.step)))); if (g.scree[c] == 2) { hc += g.h[c]; nc++; } if (g.scree[c] == 1) { hf += g.h[c]; nf++; } }
        std::sort(by.begin(), by.end()); std::sort(lean.begin(), lean.end()); auto spot = [&](double q) { int c = by[(size_t)(q * (by.size() - 1))].second; return V{g.x0 + (c % g.nx + 0.5) * g.step, g.h[c], g.z0 + (c / g.nx + 0.5) * g.step}; };
        int from = 0; for (double q : {0.98, 0.8, 0.5, 0.2}) { double a, b; from = max(from, looseSource(g, spot(q), a, b)); } V m = spot(0.5), down{0, -1, 0}; Hit h; int face = j.w.tree.first(m + V{0, 0.5, 0}, down, 0, 5, h) ? h.face : -1; double wide = std::sqrt(area);
        if (!from) source.push_back({m, wide, area > 500 ? bad : small, say("scree of %.0f m2 with no cliff above it within 150 m; real scree is what fell from a rock face, so it always lies below one", area), face, "?"});
        if (lean.size() > 20) { double mid = lean[lean.size() / 2]; if (mid < 24 || mid > 43) angle.push_back({m, wide, (mid < 15 || mid > 50) && area > 500 ? bad : small, say("scree of %.0f m2 lies at %.0f degrees (middle value); loose scree settles at 30 to 38", area, mid), face, "?"}); }
        double rise = by.back().first - by[0].first; if (nc > 40 && nf > 40 && rise > 6 && hc / nc > hf / nf + 0.15 * rise) order.push_back({m, wide, small, say("coarse scree lies %.1f m higher than the fine in this slope; in a real one the big stones roll to the foot", hc / nc - hf / nf), face, "?"});
    }
    j.r.number("loose scree slopes over 200 m2", patches, "%.0f"); looseEmit(j, "loose.scree.source", source, 5, "slopes"); looseEmit(j, "loose.scree.angle", angle, 5, "slopes"); looseEmit(j, "loose.scree.order", order, 5, "slopes");
}

struct LooseProp { int copy = 0, frame = 0, kind = 0; Box box; V root, up; bool held = false; double low = 0, high = 0, sunk = 0; int face = -1; };
inline double looseClear(const World& w, V q, int& face) {
    Hit h; if (w.tree.first(q, V{0, 1, 0}, 0, 1e9, h) && !h.front && !looseSkirt(w, h.face)) { face = h.face; return -h.t; }
    if (w.tree.first(q + V{0, 1e-4, 0}, V{0, -1, 0}, 0, 1e9, h)) { face = h.face; return h.t - 1e-4; } return 1e9;
}
inline void looseProps(Job& j, LooseState& s) {
    const World& w = j.w; vector<LooseProp> all; vector<LooseItem> air, sunk, lean, twice, spot; enum { standing, tree, bush, hung, stone };
    for (size_t c = 0; c < w.copies.size(); c++) {
        auto& k = w.copies[c]; string t = k.name + " " + k.kind; for (auto& q : t) q = (char)tolower(q);
        int kind = k.name.rfind("stone/", 0) == 0 || k.name.rfind("block/", 0) == 0 || looseHas(t, {"loose stone", "boulder"}) ? stone : looseHas(t, {"leaf", "door", "shutter", "gate/", "opening/", "bell", "plank", "bridge", "chain", "rope", "hinge", "strap", "hatch", "winch", "grille", "banner", "flag", "lamp", "ladder", "flight", "beam", "wheel", "hook", "sign"}) && !looseHas(t, {"tree", "stool"}) ? hung : looseHas(t, {"bush", "brush", "shrub", "heather", "fern", "juniper", "bramble", "grass"}) ? bush : looseHas(t, {"tree", "pine", "spruce", "larch", "birch", "oak", "beech", "rowan", "alder", "ash/", "willow", "forest", "trunk"}) ? tree : standing;
        for (size_t f = 0; f < k.frames.size(); f++) if (!k.p.empty()) { LooseProp p; p.copy = (int)c; p.frame = (int)f; p.kind = kind; all.push_back(p); }
    }
    j.r.number("loose placed copies", (double)all.size(), "%.0f"); if (all.empty()) return; Box ground; for (size_t i = 0; i < w.f.size(); i++) if (s.comp[i] == s.main) ground.add(w.mid((int)i));
    vector<vector<int>> base(w.copies.size()); for (size_t c = 0; c < w.copies.size(); c++) { auto& k = w.copies[c]; double lo = 1e30, hi = -1e30; for (V q : k.p) { lo = min(lo, q.y); hi = max(hi, q.y); } vector<int> low; for (size_t i = 0; i < k.p.size(); i++) if (k.p[i].y < lo + min(0.05 * (hi - lo), 0.1)) low.push_back((int)i); size_t step = max<size_t>(1, low.size() / 24); for (size_t i = 0; i < low.size(); i += step) base[c].push_back(low[i]); }
    each(all.size(), [&](size_t i) {
        auto& p = all[i]; auto& k = w.copies[p.copy]; auto& f = k.frames[p.frame]; vector<V> q; q.reserve(k.p.size()); V bottom{0, 1e30, 0}; for (V v : k.p) { q.push_back(placed(f, v)); p.box.add(q.back()); if (q.back().y < bottom.y) bottom = q.back(); } V o = placed(f, {0, 0, 0}); p.up = unit(placed(f, {0, 1, 0}) - o); p.root = p.kind == tree || p.kind == bush ? o : V{p.box.mid().x, p.box.lo[1], p.box.mid().z};
        p.low = 1e9; p.high = -1e9; for (int b : base[p.copy]) { int g; double d = looseClear(w, q[b], g); if (d < p.low) p.low = d; p.high = max(p.high, d); } int g = -1; double deep = looseClear(w, bottom, g); p.low = min(p.low, deep); p.face = g; p.sunk = max(0.0, -deep);
        double reach = p.kind == tree || p.kind == bush ? 0.15 : p.kind == hung ? 0.08 : 0.02; p.held = p.low <= reach; if (p.held) return;
        for (size_t t = 0; t < k.f.size() && !p.held; t++) { V a[3] = {q[k.f[t].a], q[k.f[t].b], q[k.f[t].c]}; w.tree.touching(looseBox(a, reach), [&](int h) { if (p.held) return; V b[3]; looseCorners(w, h, b); if (looseMeet(a, b, 0) <= reach) p.held = true; }); }
    }, 8);
    double cell = 2; std::unordered_map<int64_t, vector<int>> grid; auto code = [&](int x, int z) { return ((int64_t)x << 32) ^ (uint32_t)z; }; auto span = [&](const Box& b, auto fn) { for (int x = (int)std::floor(b.lo[0] / cell); x <= (int)std::floor(b.hi[0] / cell); x++) for (int z = (int)std::floor(b.lo[2] / cell); z <= (int)std::floor(b.hi[2] / cell); z++) fn(code(x, z)); };
    for (size_t i = 0; i < all.size(); i++) if (all[i].kind != tree && all[i].kind != bush) span(all[i].box, [&](int64_t c) { grid[c].push_back((int)i); });
    auto touch = [&](const LooseProp& a, const LooseProp& b, double reach) {
        Box g = a.box; g.grow(reach); if (!g.meets(b.box)) return false; auto& ka = w.copies[a.copy]; auto& kb = w.copies[b.copy]; vector<array<V, 3>> t; Box m = b.box; m.grow(reach);
        for (auto& f : kb.f) { array<V, 3> q; for (int c = 0; c < 3; c++) q[c] = placed(kb.frames[b.frame], kb.p[f[c]]); if (looseBox(q.data(), 0).meets(g)) t.push_back(q); }
        for (auto& f : ka.f) { V q[3]; for (int c = 0; c < 3; c++) q[c] = placed(ka.frames[a.frame], ka.p[f[c]]); Box l = looseBox(q, reach); if (!l.meets(m)) continue; for (auto& o : t) if (l.meets(looseBox(o.data(), 0)) && looseMeet(q, o.data(), 0) <= reach) return true; } return false;
    };
    vector<vector<int>> link(all.size()); for (size_t i = 0; i < all.size(); i++) if (!all[i].held && all[i].kind != tree && all[i].kind != bush) { std::set<int> seen; Box g = all[i].box; g.grow(0.05); span(g, [&](int64_t c) { auto f = grid.find(c); if (f != grid.end()) for (int o : f->second) if (o != (int)i && seen.insert(o).second && touch(all[i], all[o], all[i].kind == hung ? 0.03 : 0.02)) { link[i].push_back(o); link[o].push_back((int)i); } }); }
    vector<int> todo; for (size_t i = 0; i < all.size(); i++) if (all[i].held) todo.push_back((int)i); while (!todo.empty()) { int k = todo.back(); todo.pop_back(); for (int o : link[k]) if (!all[o].held) { all[o].held = true; todo.push_back(o); } }
    std::set<int> used(w.tag.begin(), w.tag.end()); std::set<string> parts; for (auto& [t, n] : w.tagOwner) if (used.count(t)) { parts.insert(n); size_t b = n.find_last_of(' '); if (b != string::npos) parts.insert(n.substr(b + 1)); }
    size_t past = 0, alone = 0; map<string, vector<int>> same; static const char* called[] = {"prop", "tree", "bush", "hung piece", "stone"};
    for (size_t i = 0; i < all.size(); i++) {
        auto& p = all[i]; auto& k = w.copies[p.copy]; string who = k.name + ": " + called[p.kind], own = k.part.empty() ? "?" : k.part; V m = p.box.mid(); double tall = p.box.span().y; bool grown = p.kind == tree || p.kind == bush; if (m.x < ground.lo[0] || m.x > ground.hi[0] || m.z < ground.lo[2] || m.z > ground.hi[2]) { past++; continue; }
        if (p.kind == hung && !p.held && parts.size() > 1 && !k.part.empty() && !parts.count(k.part)) { alone++; continue; }
        if (!p.held) air.push_back({grown ? p.root : p.box.mid(), max(tall, 0.1), p.low > 0.3 && tall > 0.5 ? blocks : bad, who + (p.low < 1e8 ? say(" hangs %.2f m above what is under it", p.low) : string(" has nothing under it")) + (grown ? ", its roots stand in the air" : ", nothing carries it from the side either; a real one rests on something"), -1, own});
        else if (p.kind == tree && p.high > 0.25 && p.high < 1e8) air.push_back({p.root, tall, small, who + say(" stands %.2f m clear of the ground on its downhill side; real roots follow the slope down", p.high), -1, own});
        if (p.kind == tree && p.sunk > 0.6 + 0.02 * tall) sunk.push_back({p.root, p.sunk, p.sunk > 1.5 ? bad : small, who + say(" is sunk %.2f m into the ground; the flare of real roots shows at the surface", p.sunk), -1, own});
        if (p.kind == standing && p.sunk > 0.10 && p.sunk > 0.15 * tall) sunk.push_back({m, p.sunk, p.sunk > 0.5 * tall ? bad : small, who + say(" %.2f m high is sunk %.2f m into what it stands on; a real one stands on the surface", tall, p.sunk), -1, own});
        if (p.kind == stone && p.sunk > 1.05 * tall && tall > 0) sunk.push_back({m, tall, small, who + say(" %.2f m high lies wholly inside what is under it, its foot %.2f m down; nobody can see it", tall, p.sunk), -1, own});
        if (p.kind == tree) {
            double t = degrees(std::acos(clamp(p.up.y, -1, 1))); Hit h; V n{0, 1, 0}; if (p.face >= 0) n = w.n[p.face].y > 0 ? w.n[p.face] : V{0, 1, 0}; double off = degrees(std::acos(clamp(dot(p.up, n), -1, 1)));
            if (t > 12 && (off < 0.4 * t || t > 25)) lean.push_back({p.root, tall, off < 0.4 * t ? bad : small, who + (off < 0.4 * t ? say(" leans %.0f degrees, square to the slope; real trees grow straight up whatever the slope", t) : say(" leans %.0f degrees from upright; standing real trees lean less than about 12", t)), -1, own});
        }
        if (p.kind != hung && p.kind != stone) same[say("%d", p.kind)].push_back((int)i);
        if (p.kind == hung) continue; string where; int grade = small;
        if (p.face >= 0 && p.kind == tree) { Stuff q = w.stuff(p.face); if (made(q)) { where = string("grows on built ") + stuffName(q); grade = bad; } else if (q == Stuff::road) { where = "grows in the road"; grade = bad; } else if (q == Stuff::water) where = "grows in a stream bed"; else if (w.n[p.face].y < 0.30 && tall > 3) where = say("%.0f m high grows out of a rock face of %.0f degrees", tall, degrees(std::acos(clamp(w.n[p.face].y, -1, 1)))); }
        if (p.face >= 0 && p.kind == stone && w.stuff(p.face) == Stuff::road && tall > 0.35) where = "lies in the road";
        for (auto& q : w.places) if (q.what == "door" || q.what == "gate") { V d = p.box.mid() - q.at, o{q.nx, 0, q.nz}; double l = flatLen(o), r = 0.5 * min(p.box.span().x, p.box.span().z); if (grown) { d = p.root - q.at; r = 0.15; } if (l < 0.5 || std::fabs(p.box.lo[1] - q.at.y) > 1 || tall < 0.25) continue; o = o * (1 / l); double along = dot(d, o), side = std::fabs(d.x * o.z - d.z * o.x); if (std::fabs(along) < r + 0.4 && side < 0.5 * q.width - 0.1 + min(r, 0.2)) { where = "stands in the way of " + q.what + " " + q.name; grade = bad; break; } }
        if (!where.empty()) spot.push_back({grown ? p.root : m, tall, grade, who + " " + where + "; people keep such places clear", -1, own});
    }
    for (auto& [kind, list] : same) {
        std::sort(list.begin(), list.end(), [&](int a, int b) { return all[a].root.x < all[b].root.x; });
        for (size_t a = 0; a < list.size(); a++) for (size_t b = a + 1; b < list.size() && all[list[b]].root.x - all[list[a]].root.x < 0.2; b++) {
            auto &p = all[list[a]], &q = all[list[b]]; if (len(p.root - q.root) > 0.2) continue; auto &f = w.copies[p.copy].frames[p.frame], &g = w.copies[q.copy].frames[q.frame]; bool one = p.copy != q.copy && len(f.at - g.at) < 1e-3 && std::fabs(f.turn - g.turn) < 1e-3 && std::fabs(f.size - g.size) < 1e-3; if (one) continue; V u = p.box.span(), v = q.box.span(); double both = 1, less = min(u.x * u.y * u.z, v.x * v.y * v.z); for (int c = 0; c < 3; c++) both *= max(0.0, min(p.box.hi[c], q.box.hi[c]) - max(p.box.lo[c], q.box.lo[c])); if (both < 0.5 * less) continue;
            twice.push_back({p.root, u.y, bad, w.copies[p.copy].name + " and " + w.copies[q.copy].name + say(" stand in the same place, %.2f m apart; two real things cannot share one spot", len(p.root - q.root)), -1, w.copies[p.copy].part.empty() ? "?" : w.copies[p.copy].part});
        }
    }
    j.r.number("loose hung copies whose own part is not in this mesh", (double)alone, "%.0f"); j.r.number("loose placed copies past the ground, not judged", (double)past, "%.0f"); looseEmit(j, "loose.prop.air", air, 1.5, "copies"); looseEmit(j, "loose.prop.sunk", sunk, 3, "copies"); looseEmit(j, "loose.prop.lean", lean, 10, "trees"); looseEmit(j, "loose.prop.twice", twice, 3, "pairs"); looseEmit(j, "loose.prop.spot", spot, 3, "copies");
}

inline void looseBuilt(Job& j, LooseState& s) {
    const World& w = j.w; if (w.tagName.empty()) return; map<int, int> keyOfTag; vector<string> key{""}; map<string, int> known{{"", 0}};
    for (auto& [t, n] : w.tagName) { string k = n == "none" || n == "mixed" || t == 0 ? "" : looseKey(n); auto i = known.emplace(k, (int)key.size()); if (i.second) key.push_back(k); keyOfTag[t] = i.first->second; }
    vector<int> node(w.f.size(), 0); map<pair<int, int>, int> ids; vector<pair<int, int>> who{{0, 0}};
    for (size_t i = 0; i < w.f.size(); i++) { if (looseSkirt(w, (int)i)) continue; auto t = keyOfTag.find(w.tag[i]); if (t == keyOfTag.end() || !t->second || !made(w.stuff((int)i))) continue; auto q = ids.emplace(pair<int, int>{t->second, s.comp[i]}, (int)who.size()); if (q.second) who.push_back({t->second, s.comp[i]}); node[i] = q.first->second; }
    if (who.size() < 2) return; vector<int> first(w.p.size(), -1); vector<uint8_t> mixed(w.p.size(), 0); for (size_t i = 0; i < w.f.size(); i++) for (int k = 0; k < 3; k++) { int v = w.f[i][k]; if (first[v] < 0) first[v] = node[i]; else if (first[v] != node[i]) mixed[v] = 1; }
    vector<array<int, 3>> e; for (size_t i = 0; i < w.f.size(); i++) for (int k = 0; k < 3; k++) { int a = w.f[i][k], b = w.f[i][(k + 1) % 3]; if (mixed[a] && mixed[b]) e.push_back({min(a, b), max(a, b), node[i]}); } std::sort(e.begin(), e.end());
    map<pair<int, int>, double> seam; for (size_t a = 0; a + 1 < e.size(); a++) if (e[a][0] == e[a + 1][0] && e[a][1] == e[a + 1][1] && e[a][2] != e[a + 1][2]) seam[{e[a][2], e[a + 1][2]}] += len(w.p[e[a][0]] - w.p[e[a][1]]);
    vector<std::set<int>> link(who.size()); for (auto& [k, l] : seam) if (l > 0.3) { link[k.first].insert(k.second); link[k.second].insert(k.first); }
    for (auto& p : s.piece) for (auto& t : p.touch) { int a = node[t.mine], b = node[t.other]; if (a != b) { link[a].insert(b); link[b].insert(a); } }
    vector<vector<int>> of(key.size()); for (size_t i = 1; i < who.size(); i++) of[who[i].first].push_back((int)i);
    vector<V> mid(who.size()); vector<double> area(who.size(), 0), volume(who.size(), 0); vector<int> face(who.size(), -1); for (size_t i = 0; i < w.f.size(); i++) if (int k = node[i]) { mid[k] = mid[k] + w.mid((int)i) * w.area[i]; area[k] += w.area[i]; if (face[k] < 0 || w.area[i] > w.area[face[k]]) face[k] = (int)i; } for (size_t k = 1; k < who.size(); k++) mid[k] = mid[k] * (1 / max(1e-12, area[k])); for (size_t i = 0; i < w.f.size(); i++) if (int k = node[i]) volume[k] += w.area[i] * dot(w.mid((int)i) - mid[k], w.n[i]) / 3;
    auto reach = [&](int gone) { vector<uint8_t> on(who.size(), 0); vector<int> todo{0}; on[0] = 1; while (!todo.empty()) { int k = todo.back(); todo.pop_back(); for (int o : link[k]) if (!on[o] && (gone < 0 || who[o].first != gone)) { on[o] = 1; todo.push_back(o); } } return on; };
    vector<uint8_t> whole = reach(-1); vector<LooseItem> left; std::mutex lock;
    each(key.size(), [&](size_t g) {
        if (!g || of[g].empty()) return; auto on = reach((int)g); double sum = 0; int worst = -1; std::set<string> names;
        for (size_t k = 1; k < who.size(); k++) if (whole[k] && !on[k] && who[k].first != (int)g && std::fabs(volume[k]) > 1) { sum += std::fabs(volume[k]); names.insert(key[who[k].first]); if (worst < 0 || std::fabs(volume[k]) > std::fabs(volume[worst])) worst = (int)k; }
        if (worst < 0) return; string list; int n = 0; for (auto& q : names) if (n++ < 4) list += (list.empty() ? "" : ", ") + q; if (n > 4) list += say(" and %d more", n - 4);
        std::lock_guard<std::mutex> l(lock); left.push_back({mid[worst], std::cbrt(sum), small, say("if %s breaks away, about %.0f m3 of %s keeps hanging with nothing under it, and nothing marks them as one; it should fall with it or have its own footing", key[g].c_str(), sum, list.c_str()), face[worst], "?"});
    }, 8);
    j.r.number("loose breakable pieces", (double)key.size() - 1, "%.0f"); looseEmit(j, "loose.join", left, 0.01, "pieces");
    struct Slot { double open = 0, shut = 0, wide = 0; V at; int face = -1; double best = 0; }; map<pair<int, int>, Slot> slot; vector<pair<int, float>> hit(w.f.size(), {-1, 0.f});
    each(w.f.size(), [&](size_t i) { if (!node[i] || !looseStone(w.stuff((int)i)) || w.area[i] < 1e-6) return; int same = 0; float sum = 0; int f = -1; for (int k = 0; k < 3; k++) { double u = k == 0 ? 0.34 : k == 1 ? 0.62 : 0.17, v = k == 0 ? 0.32 : 0.19; if (k == 1 && !same) return; Hit h; if (!w.tree.first(w.at((int)i, u, v) - w.n[i] * 0.003, w.n[i], 0, 0.053, h, (int)i) || !h.front || !node[h.face] || who[node[h.face]].first == who[node[i]].first || !looseStone(w.stuff(h.face)) || dot(w.n[i], w.n[h.face]) > -0.8) continue; same++; f = h.face; sum += (float)h.t; } if (same >= 2) hit[i] = {f, max(0.f, sum / same - 0.003f)}; }, 1024);
    for (size_t i = 0; i < w.f.size(); i++) if (hit[i].first >= 0) { int a = who[node[i]].first, b = who[node[hit[i].first]].first; auto& q = slot[{min(a, b), max(a, b)}]; double m = w.area[i] / 2; if (hit[i].second < 0.002) q.shut += m; else { q.open += m; q.wide += m * hit[i].second; if (w.area[i] > q.best) { q.best = w.area[i]; q.at = w.mid((int)i); q.face = (int)i; } } }
    map<pair<int, int>, double> joined; for (auto& [k, l] : seam) { int a = who[k.first].first, b = who[k.second].first; if (a && b && a != b) joined[{min(a, b), max(a, b)}] += l; }
    vector<LooseItem> gap; for (auto& [k, q] : slot) { auto l = joined.find(k); double held = q.shut + (l == joined.end() ? 0 : l->second * l->second / 16); if (q.open < 0.4 || held > 0.1 * (held + q.open)) continue; double wide = q.wide / q.open; gap.push_back({q.at, q.open, q.open > 1.5 && wide > 0.004 ? bad : small, say("%s and %s face each other over %.1f m2 with an open slit of %.1f cm and touch over only %.0f%% of it; real masonry is bonded or butted tight with mortar", key[k.first].c_str(), key[k.second].c_str(), held + q.open, wide * 100, 100 * held / (held + q.open)), q.face, "?"}); }
    looseEmit(j, "loose.stack", gap, 0.01, "pairs");
}

inline void looseRun(Job& j) {
    LooseState s; if (j.w.f.empty()) return; double t = clockNow(); bool tell = j.get("times", 0) > 0; auto lap = [&](const char* n) { if (tell) printf("  loose %-8s %.1f s\n", n, clockNow() - t); t = clockNow(); };
    looseParts(j.w, s); lap("parts"); looseFloats(j, s); lap("floats"); looseLand(j, s); lap("land"); looseGather(j.w, s); lap("gather"); looseBlocks(j, s); lap("blocks"); looseProps(j, s); lap("props"); looseScree(j, s); lap("scree"); looseBuilt(j, s); lap("built");
}

struct LooseFound { vector<Fault> list; size_t count(const string& c) const { size_t k = 0; for (auto& q : list) k += q.check.rfind(c, 0) == 0; return k; } bool found(const string& c, V at, double reach) const { for (auto& q : list) if (q.check.rfind(c, 0) == 0 && len(q.at - at) <= reach) return true; return false; } };
struct LooseStage {
    World w; double off = 0; bool flip = false;
    enum { cliff, turf, road, bed, wall, timber, block, coarse, fine };
    LooseStage(double o, bool f) : off(o), flip(f) { int k = 0; for (auto n : {"cliff", "turf", "road", "bed_shallow", "wall_face", "timber", "block", "coarse_scree", "fine_scree"}) { w.kindName[k] = n; w.kindStuff[k] = stuffNamed(n); k++; } }
    V at(double x, double y, double z) const { return {flip ? -(x + off) : x + off, y, z + off}; }
    int tag(const string& n) { int t = (int)w.tagName.size() + 1; w.tagName[t] = n; w.tagOwner[t] = "test"; return t; }
    void ground(const function<double(double, double)>& h, const function<int(double, double)>& k, double r = 60, double step = 2) { size_t f = w.f.size(); w.addGround(-r, -r, r, r, step, h, turf); for (; f < w.f.size(); f++) { V m = w.mid((int)f); w.kind[f] = (uint8_t)k(m.x, m.z); } }
    void box(V lo, V hi, int k, int t = 0, double turn = 0, double tilt = 0) { size_t a = w.p.size(); w.addBox(lo, hi, k, t, turn); V c = (lo + hi) * 0.5; for (; a < w.p.size(); a++) { V q = w.p[a] - c; w.p[a] = V{q.x * std::cos(tilt) - q.y * std::sin(tilt), q.x * std::sin(tilt) + q.y * std::cos(tilt), q.z} + c; } }
    void cone(V tip, double r, double h, int k) { int a = w.addPoint(tip), c = w.addPoint(tip + V{0, h, 0}), n = 12; for (int i = 0; i < n; i++) w.addPoint(tip + V{r * std::cos(i * 2 * pi / n), h, r * std::sin(i * 2 * pi / n)}); for (int i = 0; i < n; i++) { int p = c + 1 + i, q = c + 1 + (i + 1) % n; w.addFace(a, p, q, k); w.addFace(c, q, p, k); } }
    Copies& copy(const string& n, const string& k, V lo, V hi) { World b; b.addBox(lo, hi); Copies c; c.name = n; c.kind = k; c.part = "test"; c.p = b.p; c.f = b.f; w.copies.push_back(c); return w.copies.back(); }
    LooseFound run() { for (auto& p : w.p) p = at(p.x, p.y, p.z); if (flip) for (auto& f : w.f) std::swap(f.b, f.c); for (auto& c : w.copies) for (auto& f : c.frames) { f.at = at(f.at.x, f.at.y, f.at.z); if (flip) f.turn = -f.turn; } for (auto& q : w.places) { q.at = at(q.at.x, q.at.y, q.at.z); if (flip) q.nx = -q.nx; } w.ready(); Report r; Job j{w, r, {}, {}, "/tmp"}; looseRun(j); return {r.list}; }
};
inline bool looseTest() {
    Exam e("loose"); auto flat = [](double, double) { return 0.0; }; auto grass = [](double, double) { return (int)LooseStage::turf; };
    auto check = [&](LooseStage& s, const string& name, const vector<pair<string, V>>& want) {
        LooseFound r = s.run(); size_t missed = 0, extra = 0; string text;
        for (auto& q : want) if (!r.found(q.first, s.at(q.second.x, q.second.y, q.second.z), 1.5)) { missed++; text += " missed " + q.first + say(" (%.0f %.0f %.0f)", q.second.x, q.second.y, q.second.z); }
        for (auto& f : r.list) { bool ok = false; for (auto& q : want) ok |= f.check.rfind(q.first, 0) == 0 && len(f.at - s.at(q.second.x, q.second.y, q.second.z)) <= 1.5; if (!ok) { extra++; if (extra < 6) text += " extra " + f.check + say(" (%.1f %.1f %.1f) ", f.at.x, f.at.y, f.at.z) + f.what; } }
        e.expect(!missed && !extra, name + say(", %s, offset %.0f: %zu planted, %zu missed, %zu false.", s.flip ? "mirrored" : "straight", s.off, want.size(), missed, extra) + text);
    };
    for (double off : {0.0, 245.0}) for (bool flip : {false, true}) {
        { LooseStage s(off, flip); s.ground(flat, grass); s.box({-1, 0.5, -1}, {1, 1.5, 1}, 4); s.box({9, 0.05, -1}, {11, 1, 1}, 4, 0, 0.4, 0); s.box({19, 1, -1}, {21, 2, 1}, 4, 0, 0.3, 0.5); s.box({29, 1, -1}, {31, 2, 1}, 4); s.box({29.2, 2, -0.8}, {30.8, 3, 0.8}, 4);
          s.box({-11, 0.005, -1}, {-9, 1, 1}, 4); s.box({-21, 0, -1}, {-19, 1, 1}, 4); s.box({-31, -0.5, -1}, {-29, 1, 1}, 4, 0, 0.2, 0.3); s.box({-31, 3, 9}, {-29, 4, 11}, 4); s.box({-32, -1, 9}, {-30.98, 6, 11}, 4); check(s, "float", {{"loose.float", {0, 1, 0}}, {"loose.float", {10, 0.5, 0}}, {"loose.float", {20, 1.5, 0}}, {"loose.float", {30, 2, 0}}}); }
        { LooseStage s(off, flip); s.ground(flat, grass); s.box({0, -1, -1}, {1, 2, 1}, 4); s.box({0.4, 2, -0.5}, {3.4, 2.4, 0.5}, 4); s.cone({12, 0, 0}, 0.8, 1.5, 4); s.box({20, -1, -1}, {21, 3, 1}, 4); s.box({21, 1, -0.5}, {22, 2, 0.5}, 4);
          s.box({-10, -1, -1}, {-9, 2, 1}, 4); s.box({-10.2, 2, -0.5}, {-8.9, 2.4, 0.5}, 4); s.box({-20, -1, -1}, {-19, 3, 1}, 4); s.box({-19.4, 1, -0.3}, {-16, 1.4, 0.3}, 4); s.box({-30, -1, -1}, {-29, 2, 1}, 4); s.box({-26, -1, -1}, {-25, 2, 1}, 4); s.box({-30, 2, -0.5}, {-25, 2.3, 0.5}, 4); check(s, "balance", {{"loose.balance", {1.9, 2.2, 0}}, {"loose.balance", {12, 0, 0}}, {"loose.balance", {21.5, 1.5, 0}}}); }
        { LooseStage s(off, flip); s.ground(flat, grass); int hook = s.tag("wall/1/2/iron"), wall = s.tag("wall/1/2/3"); s.box({0, 1, 0}, {0.1, 1.1, 0.1}, 4, wall); s.box({-5, 0, 0}, {-4.96, 0.03, 0.06}, 4, wall); s.box({-9, -2, -1}, {-7, 2, 1}, 4, wall); s.box({10, 0, 0}, {10.1, 0.1, 0.1}, 5, hook); s.box({20, 0, 0}, {20.2, 0.2, 0.2}, 4, wall); for (int i = 0; i < 30; i++) s.box({i * 0.3 - 4, 3, 20}, {i * 0.3 - 3.95, 3.05, 20.05}, 4, wall);
          LooseFound r = s.run(); size_t many = 0; for (auto& f : r.list) many += f.grade == bad; e.expect(r.count("loose.speck") == 3 && r.list.size() == 3 && many == 1, say("chips: 3 wanted, %zu found, %zu faults in all", r.count("loose.speck"), r.list.size())); }
        { LooseStage s(off, flip); auto hill = [](double x, double) { return x < -20 ? 40.0 + (-20 - x) * 0.2 : x < -10 ? 40 - (x + 20) * 2.5 : x < 10 ? 15 - (x + 10) * 0.75 : 0.0; }; s.ground(hill, [](double x, double) { return x < -10 ? (int)LooseStage::cliff : (int)LooseStage::turf; });
          auto stone = [&](double x, double z, double r, double sink) { double y = hill(x, z); s.box({x - r, y - 2 * r * sink, z - r}, {x + r, y + 2 * r * (1 - sink), z + r}, 6, s.tag(say("block/%d", (int)s.w.tagName.size()))); };
          stone(20, 0, 0.5, 0.2); stone(26, 10, 0.8, 0.25); stone(35, 20, 0.6, 0.01); stone(45, -20, 3, 0.3); s.box({-0.5, 7.2, -30.5}, {0.5, 8.2, -29.5}, 6); s.box({-0.5, 7.2, 29.5}, {0.5, 8.2, 30.5}, 6); s.box({0.7, 4, 29}, {1.4, 9, 31}, 4); s.box({-0.5, 7.2, 9.5}, {0.5, 8.2, 10.5}, 6, s.tag("wall/1/2/3"));
          check(s, "blocks", {{"loose.block.unsunk", {35, 0.6, 20}}, {"loose.block.large", {45, 1.2, -20}}, {"loose.block.steep", {0, 7.7, -30}}}); }
        { LooseStage s(off, flip); s.ground(flat, grass); s.box({-0.5, -0.2, -0.5}, {0.5, 0.8, 0.5}, 6); s.box({20, -1, -5}, {21, 3, 5}, 4); s.box({22.5, -0.2, -0.5}, {23.5, 0.8, 0.5}, 6); check(s, "block source", {{"loose.block.source", {0, 0.3, 0}}}); }
        for (int one = 0; one < 3; one++) { LooseStage s(off, flip); auto hill = [](double x, double) { return x < -20 ? 40.0 : x < -10 ? 40 - (x + 20) * 4 : 0.0; }; s.ground(hill, [](double x, double) { return x < -10 ? (int)LooseStage::cliff : (int)LooseStage::turf; }); Random r(5); for (int i = 0; i < 80; i++) { double x = (i % 10) * 5 - 5, z = (i / 10) * 5 - 20, d = one == 1 ? r.in(0.95, 1.05) : one == 2 ? 2 - x / 28 : min(3.0, 0.3 * std::pow(1 - r.unit(), -0.5)); d /= 2; s.box({x - d, -0.4 * d, z - d}, {x + d, 1.6 * d, z + d}, 6); } LooseFound q = s.run(); e.expect(q.list.size() == (one == 0 ? 0 : one == 1 ? 1 : q.count("loose.block.sizes")) && (one == 0) == (q.count("loose.block.sizes") == 0), say("field %d: %zu size faults, %zu in all ", one, q.count("loose.block.sizes"), q.list.size()) + (q.list.empty() ? "" : q.list[0].what)); }
        { LooseStage s(off, flip); s.ground([](double x, double) { return x > 0 ? 0.6 * x : 0.0; }, [](double, double z) { return z > 40 ? (int)LooseStage::road : (int)LooseStage::turf; }); s.box({-31, -1, -1}, {-29, 3, 1}, 4);
          double slope = std::atan(0.6), turn = flip ? -pi / 2 : pi / 2; auto& t = s.copy("tree/pine-1", "timber", {-0.15, -0.3, -0.15}, {0.15, 9, 0.15}); t.frames = {{{-10, 0, 0}, 0.3, 0, 1}, {{-10, 0.6, 10}, 0, 0, 1}, {{-10, -1, 20}, 0, 0, 1}, {{20, 12, 0}, (flip ? -1 : 1) * turn, -slope, 1}, {{20, 12, 10}, 0, 0, 1}, {{-30, 3, 0}, 0, 0, 1}, {{-20, 0, 45}, 0, 0, 1}, {{-10, 0, -20}, 0, 0, 1}, {{-9.9, 0, -20}, 1, 0, 1}};
          auto& b = s.copy("prop/barrel", "timber", {-0.4, 0, -0.4}, {0.4, 1, 0.4}); b.frames = {{{-40, 0, 0}, 0, 0, 1}, {{-40, 0.05, 10}, 0, 0, 1}, {{-40, -0.3, 20}, 0, 0, 1}, {{-40, 0, 30}, 0, 0, 1}, {{-40, 1, 30}, 0.4, 0, 1}, {{-40, 0, -20}, 0, 0, 1}}; s.copy("keep/leaf/hall", "timber", {-0.04, 0.5, -0.9}, {0.04, 2, 0.9}).frames = {{{-28.93, 0, 0}, 0, 0, 1}}; Place d; d.what = "door"; d.name = "hall"; d.at = {-40, 0, -20.1}; d.nz = 1; d.width = 1; d.height = 2; s.w.places.push_back(d);
          check(s, "props", {{"loose.prop.air", {-10, 0.6, 10}}, {"loose.prop.sunk", {-10, -1, 20}}, {"loose.prop.lean", {20, 12, 0}}, {"loose.prop.spot", {-30, 3, 0}}, {"loose.prop.spot", {-20, 0, 45}}, {"loose.prop.twice", {-10, 0, -20}}, {"loose.prop.air", {-40, 0.55, 10}}, {"loose.prop.sunk", {-40, 0.2, 20}}, {"loose.prop.spot", {-40, 0.5, -20}}}); }
        for (int k = 0; k < 4; k++) { LooseStage s(off, flip); auto hill = [k](double x, double) { double a = k == 1 ? 0.3 : 0.7; return x > 30 ? 0.0 : x > -10 ? (30 - x) * a : k == 2 ? 40 * a : 40 * a + min(20.0, (-10 - x) * 4); }; s.ground(hill, [k](double x, double z) { return x > -10 && x < 30 && std::fabs(z) < 30 ? (int)(((x > 10) != (k == 3)) ? LooseStage::coarse : LooseStage::fine) : x < -10 && k != 2 ? (int)LooseStage::cliff : (int)LooseStage::turf; }); LooseFound r = s.run(); string want = k == 1 ? "loose.scree.angle" : k == 2 ? "loose.scree.source" : "loose.scree.order"; e.expect(k == 0 ? r.list.empty() : r.count(want) == 1 && r.list.size() == 1, say("scree %d: %zu faults ", k, r.list.size()) + (r.list.empty() ? "" : r.list[0].what)); }
        { LooseStage s(off, flip); s.ground(flat, grass); auto wall = [&](double x0, double x1, double z, const string& n) { s.box({x0, -2, z}, {x1, 5, z + 2}, 4, s.tag(n)); }; wall(0, 6, 0, "wall/0/0/0"); wall(6.01, 12, 0, "tower/1"); wall(0, 6, 20, "wall/1/0/0"); wall(6, 12, 20, "tower/2"); wall(0, 6, -20, "wall/2/0/0"); wall(6.2, 12, -20, "tower/3"); wall(20, 26, 0, "gate/1/pier"); wall(26.01, 32, 0, "gate/1/jamb"); check(s, "stack", {{"loose.stack", {6, 1.5, 1}}}); }
        { LooseStage s(off, flip); s.ground(flat, grass); s.box({0, -2, 0}, {4, 6, 4}, 4, s.tag("tower/1")); s.box({0.5, 6, 0.5}, {3.5, 9, 3.5}, 4, s.tag("hall/upper")); s.box({20, -2, 0}, {24, 6, 4}, 4, s.tag("tower/2/body")); s.box({20.5, 6, 0.5}, {23.5, 9, 3.5}, 4, s.tag("tower/2/top")); check(s, "join", {{"loose.join", {2, 7.5, 2}}}); }
    }
    { LooseStage s(0, false); s.ground(flat, grass); s.box({-1, 0.5, -1}, {1, 1.5, 1}, 4); s.w.kindName.clear(); s.w.kindStuff.clear(); s.w.tagName.clear(); LooseFound r = s.run(); e.expect(r.list.size() == 1 && r.found("loose.float", {0, 1, 0}, 0.1), "works without names"); }
    { LooseStage s(0, false); s.ground(flat, grass); World g; for (size_t i = 0; i < s.w.f.size(); i++) if (std::fabs(s.w.mid((int)i).x) > 9 || std::fabs(s.w.mid((int)i).z) > 9) g.addFace(s.w.f[i].a, s.w.f[i].b, s.w.f[i].c); s.w.f = g.f; s.w.kind = g.kind; s.w.tag = g.tag; s.box({20, 0.5, -1}, {22, 1.5, 1}, 0); s.w.tagName.clear(); LooseFound r = s.run(); e.expect(r.list.empty(), say("noise of an open scan is only counted, %zu faults", r.list.size())); }
    return e.done();
}
static Enlist looseEntry("loose", "what hangs, tips, or lies where it could not have come from: pieces, chips, blocks, props, scree, breakable parts", looseRun, looseTest);
}
