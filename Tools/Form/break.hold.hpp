#pragma once
#include <queue>
#include <unordered_set>
#include "break.hpp"

namespace brk {
constexpr V holdUp{0, 1, 0}, holdDown{0, -1, 0};
struct HoldHit { V at; double weight = 1; int face = -1; double value = 0, extra = 0; V dir; int sort = 0; };
struct HoldFault { int grade = small; V at; double size = 0; string text; int face = -1; string owner = "?"; };
struct HoldPot {
    std::mutex lock; vector<HoldHit> list;
    void put(const HoldHit& h) { std::lock_guard<std::mutex> g(lock); list.push_back(h); }
    void settle() { std::sort(list.begin(), list.end(), [](const HoldHit& a, const HoldHit& b) { return a.at.x != b.at.x ? a.at.x < b.at.x : a.at.z != b.at.z ? a.at.z < b.at.z : a.at.y != b.at.y ? a.at.y < b.at.y : a.face < b.face; }); }
};
struct HoldGroup { vector<const HoldHit*> all; const HoldHit *worst = nullptr, *middle = nullptr; Box box; double weight = 0, wide = 0, tall = 0, lined = 1; V dir; };

inline vector<HoldGroup> holdGroups(HoldPot& pot, double gap) {
    vector<HoldGroup> out; pot.settle(); std::set<int> sorts; for (auto& h : pot.list) sorts.insert(h.sort);
    for (int s : sorts) {
        vector<V> at; vector<double> weight; vector<const HoldHit*> from;
        for (auto& h : pot.list) if (h.sort == s) { at.push_back(h.at); weight.push_back(h.weight); from.push_back(&h); }
        for (auto& c : clusters(at, weight, gap)) {
            HoldGroup g; g.box = c.box; g.weight = c.weight; double near = 1e30, total = 0; V sum;
            for (int i : c.members) { auto* h = from[i]; g.all.push_back(h); if (!g.worst || h->value > g.worst->value) g.worst = h; double d = len(h->at - c.mid); if (d < near) { near = d; g.middle = h; } sum = sum + h->dir * h->weight; total += h->weight; }
            g.dir = sum; g.lined = total > 0 ? len(sum) / total : 1; V q = c.box.span(); g.wide = std::hypot(q.x, q.z); g.tall = q.y; out.push_back(std::move(g));
        }
    }
    return out;
}
inline void holdGive(Job& j, const string& kind, vector<HoldFault>& f, size_t most = 40) {
    std::stable_sort(f.begin(), f.end(), [](const HoldFault& a, const HoldFault& b) { return a.grade != b.grade ? a.grade > b.grade : a.size > b.size; });
    j.r.number(kind + " found", (double)f.size()); for (size_t i = 0; i < f.size() && i < most; i++) j.r.fault(kind, f[i].grade, f[i].at, f[i].size, f[i].text, f[i].owner, f[i].face);
}

struct HoldSpan { float lo, hi; int top, bot; };
struct HoldLane { string name, ring; V a, along, out; double length = 0, thick = 0, level = 0; };
struct HoldSect { bool ok = false, open = false; double s = 0, floor = 0, width = 0, inner = 0, para = 0; V mid; int face = -1; };

struct HoldMap {
    Job& j; const World& w; Stuff stuff[256]; bool stone[256] = {}, made_[256] = {}, wild[256] = {}, lead[256] = {};
    double x0 = 0, z0 = 0, step = 0.25; int nx = 0, nz = 0; vector<uint32_t> start; vector<HoldSpan> span; HoldPot shallow;
    vector<HoldLane> lanes; vector<vector<HoldSect>> sect; bool any = false, scan = false;

    explicit HoldMap(Job& job) : j(job), w(job.w) {
        bool named = w.named();
        for (int k = 0; k < 256; k++) { auto i = w.kindStuff.find(k); Stuff s = i == w.kindStuff.end() ? Stuff::unknown : i->second; stuff[k] = s; auto n = w.kindName.find(k); lead[k] = n != w.kindName.end() && n->second == "lead"; bool loose = s == Stuff::unknown && (!named || (n != w.kindName.end() && n->second == "scan")); made_[k] = made(s) || loose; stone[k] = s == Stuff::dressed || s == Stuff::rubble || s == Stuff::paving || loose; wild[k] = natural(s) || s == Stuff::road; }
    }
    Stuff of(int f) const { return f < 0 ? Stuff::unknown : stuff[w.kind[f]]; }
    bool isStone(int f) const { return f >= 0 && stone[w.kind[f]]; }
    bool isMade(int f) const { return f >= 0 && made_[w.kind[f]]; }
    bool isWild(int f) const { return f >= 0 && wild[w.kind[f]]; }
    bool isRoof(int f) const { return of(f) == Stuff::roof; }
    bool isTimber(int f) const { return of(f) == Stuff::timber; }
    double x(int c) const { return x0 + (c % nx + 0.5003717) * step; }
    double z(int c) const { return z0 + (c / nx + 0.4996173) * step; }
    int cell(double px, double pz) const { int i = (int)std::floor((px - x0) / step), k = (int)std::floor((pz - z0) / step); return i < 0 || k < 0 || i >= nx || k >= nz ? -1 : k * nx + i; }
    int next(int c, int dx, int dz) const { int i = c % nx + dx, k = c / nx + dz; return i < 0 || k < 0 || i >= nx || k >= nz ? -1 : k * nx + i; }
    const HoldSpan* high(int c) const { return c < 0 || start[c] == start[c + 1] ? nullptr : &span[start[c]]; }
    const HoldSpan* below(int c, double y) const { if (c < 0) return nullptr; for (uint32_t s = start[c]; s < start[c + 1]; s++) if (span[s].hi <= y) return &span[s]; return nullptr; }

    void lay() {
        Box b; for (size_t f = 0; f < w.f.size(); f++) if (made_[w.kind[f]]) { any = true; for (int k = 0; k < 3; k++) b.add(w.p[w.f[f][k]]); }
        if (!any) return;
        b.grow(6); for (int k = 0; k < 3; k += 2) { b.lo[k] = max(b.lo[k], w.box.lo[k]); b.hi[k] = min(b.hi[k], w.box.hi[k]); }
        V s = b.span(); step = max(0.25, std::sqrt(s.x * s.z / 14e6)); Columns c; c.build(w, b.lo[0], b.lo[2], b.hi[0], b.hi[2], step);
        x0 = c.x0; z0 = c.z0; nx = c.nx; nz = c.nz; size_t n = (size_t)nx * nz; start.assign(n + 1, 0); span.reserve(c.hit.size() / 2 + 16);
        for (size_t q = 0; q < n; q++) {
            start[q] = (uint32_t)span.size(); int deep = 0; bool open = false; HoldSpan cur{}; double earth = 1e9;
            for (const Cross* h = c.begin((int)q); h != c.end((int)q); h++) {
                int id = h->id();
                if (h->top()) {
                    if (deep <= 0) { deep = 0; if (span.size() > start[q] && h->y > span.back().lo - 0.03f) { cur = span.back(); span.pop_back(); } else cur = {-1e9f, h->y, id, -1}; cur.lo = -1e9f; cur.bot = -1; open = true; }
                    if (isWild(id)) earth = h->y; deep++;
                } else {
                    if (deep >= 2 && isStone(id) && earth < 1e8 && earth - h->y < 0.4 && cur.hi - earth > 1) shallow.put({V{x((int)q), earth, z((int)q)}, step * step, id, 0.4 - (earth - h->y), earth - h->y, {}, 0});
                    if (--deep <= 0) { deep = 0; if (open) { cur.lo = h->y; cur.bot = id; span.push_back(cur); open = false; } }
                }
            }
            if (open) span.push_back(cur);
        }
        start[n] = (uint32_t)span.size(); size_t full = 0, hollow = 0; for (size_t q = 0; q < n; q++) if (start[q] < start[q + 1]) { full++; hollow += span[start[q + 1] - 1].bot < 0; } scan = hollow * 2 > full; for (size_t f = 0; f < w.f.size() && scan; f++) scan = !wild[w.kind[f]];
    }
    bool ray(V o, V d, double reach, Hit& h, double from = 1e-6) const { h = Hit(); return w.tree.first(o, d, from, reach, h); }
    bool free(V o, V d, double reach) const { return !w.tree.blocked(o, d, 1e-6, reach); }
    double drop(V o, double reach, int* face = nullptr) const { Hit h; if (!ray(o, holdDown, reach, h) || !h.front) return -1e9; if (face) *face = h.face; return o.y - h.t; }

    void findLanes() {
        const Json& walls = j.plan["walls"];
        for (auto& [id, q] : walls.keys) {
            const auto& l = q["line"].items; string side = q["side"].str; V face = side == "south" ? V{0, 0, 1} : side == "north" ? V{0, 0, -1} : side == "west" ? V{-1, 0, 0} : V{1, 0, 0};
            for (size_t i = 0; i + 1 < l.size(); i++) {
                HoldLane k; k.name = "wall " + id + "/" + std::to_string(i); k.ring = q["ring"].str; k.a = {l[i][(size_t)0].num, 0, l[i][(size_t)1].num}; V b{l[i + 1][(size_t)0].num, 0, l[i + 1][(size_t)1].num};
                k.length = len(b - k.a); if (k.length < 1 || !q["walk"][i]) continue; k.along = unit(b - k.a); k.out = {-k.along.z, 0, k.along.x}; if (dot(k.out, face) < 0) k.out = -k.out; k.thick = q["thick"].num; k.level = q["walk"][i].num; lanes.push_back(k);
            }
        }
        if (!lanes.empty()) return;
        for (auto& p : w.places) {
            if (p.what != "walk" || std::hypot(p.nx, p.nz) < 0.5 || p.owner == "farm") continue; V d = unit(V{p.nx, 0, p.nz}), best; double lo = 0, hi = 0, edge[2] = {0, 0};
            auto reach = [&](V dir, double most) { double y = p.at.y, s = 0; for (; s < most; s += 0.25) { double q = drop(p.at + dir * (s + 0.25) + V{0, y - p.at.y + 1.2, 0}, 1.7); if (q < y - 0.45 || q > y + 0.45) break; y = q; } return s; };
            for (V a : {d, V{-d.z, 0, d.x}}) { double f = reach(a, 60), b = reach(-a, 60); if (f + b > lo + hi + 0.5) { hi = f; lo = b; best = a; } } if (hi + lo < 4) continue;
            HoldLane k; k.name = p.name; k.ring = "outer"; k.along = best; k.out = {-best.z, 0, best.x}; double away[2]; for (int s : {0, 1}) { V o = s ? -k.out : k.out; edge[s] = reach(o, 5); double g = drop(p.at + o * (edge[s] + 3.5) + V{0, 6, 0}, 200); away[s] = g < -1e8 ? p.at.y : g; }
            if (min(away[0], away[1]) > p.at.y - 2.5) continue; if (away[1] < away[0]) { k.out = -k.out; std::swap(edge[0], edge[1]); } k.a = p.at - best * lo; k.a = k.a + k.out * ((edge[0] - edge[1]) / 2); k.a.y = 0; k.length = lo + hi; k.thick = edge[0] + edge[1] + 1; k.level = p.at.y;
            bool twice = false; for (auto& o : lanes) { V q = p.at - o.a; q.y = 0; double s = dot(q, o.along); twice |= s > 0 && s < o.length && std::fabs(dot(q, o.out)) < 2; } if (!twice) lanes.push_back(k);
        }
    }
    HoldSect cut(const HoldLane& k, double s) const {
        HoldSect q; q.s = s; V c = k.a + k.along * s; double y = -1e9;
        for (double o : {0.0, -0.5, 0.4, -0.9}) { V t = c + k.out * o; t.y = k.level + 1.9; Hit h; if (!ray(t, holdDown, 3.2, h) || !h.front || w.n[h.face].y < 0.7 || !isMade(h.face)) continue; y = t.y - h.t; q.mid = V{t.x, y, t.z}; q.face = h.face; break; }
        if (y < -1e8) return q; q.floor = y; Hit h; if (!free(q.mid + V{0, 0.05, 0}, holdUp, 1.75)) return q; q.ok = true; q.open = free(q.mid + V{0, 0.05, 0}, holdUp, 5);
        auto side = [&](V d, double most) { double t = most; for (double up : {0.35, 0.6}) if (ray(q.mid + V{0, up, 0}, d, most, h) && h.front) t = min(t, h.t); for (double e = 0.1; e < t; e += 0.1) if (drop(q.mid + d * e + V{0, 0.4, 0}, 0.8) < -1e8) return e - 0.05; return t; };
        double out = side(k.out, 5), in = side(-k.out, 5); q.width = out + in; q.inner = out;
        double top = drop(q.mid + k.out * (out + 0.15) + V{0, q.open ? 4.8 : 2.2, 0}, 5.2); if (ray(q.mid + V{0, 0.35, 0}, k.out, out + 0.2, h) || ray(q.mid + V{0, 0.6, 0}, k.out, out + 0.2, h)) q.para = top < -1e8 ? 9 : top - y; return q;
    }
    void cutLanes() { sect.resize(lanes.size()); each(lanes.size(), [&](size_t i) { int n = (int)(lanes[i].length / 0.1); for (int k = 0; k <= n; k++) sect[i].push_back(cut(lanes[i], k * 0.1)); }, 1); }
    bool curtain(int f, V p) const {
        auto t = w.tagName.find(w.tag[f]); if (t != w.tagName.end()) return t->second.rfind("wall/", 0) == 0;
        for (auto& k : lanes) { V q = p - k.a; double s = dot(q, k.along), o = dot(q, k.out); if (s > 1 && s < k.length - 1 && std::fabs(o) < k.thick / 2 + 0.4) return true; } return false;
    }
};

inline void holdThin(Job& j, HoldMap& m) {
    const World& w = m.w; HoldPot thin, slim, foot, lean; constexpr double patch = 0.1;
    struct Fit { V axis; double w = 0, y = 0, s = 0, yy = 0, ys = 0, ss = 0, lo = 1e30, hi = -1e30; V at, n; int face = -1; double big = 0; };
    std::unordered_map<uint64_t, Fit> fit; vector<int> pick;
    for (int pass : {0, 1}) for (int f = 0; f < (int)w.f.size(); f++) {
        if (!m.isStone(f) || std::fabs(w.n[f].y) > 0.5) continue; V n = w.n[f], c = w.mid(f), h = unit(V{n.x, 0, n.z}); if (pass) pick.push_back(f);
        int turn = (int)std::floor((std::atan2(h.z, h.x) + pi) / (pi / 8)) & 15; auto key = [&](V q) { return ((uint64_t)(uint32_t)((int)std::floor(q.x / 2) + 100000) << 24 | (uint32_t)((int)std::floor(q.z / 2) + 100000)) * 1048576ull + (uint64_t)turn; };
        auto put = [&](V q, double area) { auto& t = fit[key(q)]; if (!pass) { t.axis = t.axis + h * area; t.at = q; return; } if (!t.w) t.axis = unit(t.axis); double y = q.y - t.at.y, s = dot(q - t.at, t.axis); t.w += area; t.y += y * area; t.s += s * area; t.yy += y * y * area; t.ys += y * s * area; t.ss += s * s * area; t.lo = min(t.lo, q.y); t.hi = max(t.hi, q.y); if (area > t.big) { t.big = area; t.face = f; t.n = h; } };
        int k = (int)min(400.0, std::ceil(w.area[f] / 0.5)); if (k == 1) put(c, w.area[f]); else { Random r(f + 1); for (int i = 0; i < k; i++) { double u = r.unit(), v = r.unit(); if (u + v > 1) { u = 1 - u; v = 1 - v; } put(w.at(f, u, v), w.area[f] / k); } }
    }
    std::atomic<size_t> tried{0}, seen{0};
    each(pick.size(), [&](size_t i) {
        int f = pick[i]; Random r(f + 77); V n = w.n[f]; double want = w.area[f] / patch; int k = (int)want + (r.unit() < want - std::floor(want)); k = min(k, 4000);
        for (int q = 0; q < k; q++) {
            double u = r.unit(), v = r.unit(); if (u + v > 1) { u = 1 - u; v = 1 - v; } V p = w.at(f, u, v); Hit h; tried++;
            if (!m.ray(p, -n, 2.6, h, 1e-4) || h.front || dot(w.n[h.face], n) > -0.85 || !m.isStone(h.face)) continue; double t = h.t; seen++;
            V back = p - n * t, side{n.x, 0, n.z}; side = unit(side); Hit g; V core = p - n * (t / 2), one = p + side * 0.3, two = back - side * 0.3;
            if (!m.free(p, side, 0.3) || !m.free(back, -side, 0.3)) continue;
            double top = m.ray(core, holdUp, 60, g) && !g.front ? core.y + g.t : p.y, a = m.drop(one, 80), b = m.drop(two, 80); if (a < -1e8 || b < -1e8) continue; double high = top - max(a, b), low = p.y - min(a, b);
            bool sky = m.free(p + side * 0.4, holdUp, 60) && m.free(back - side * 0.4, holdUp, 60);
            if (t < 0.45 && (high > 2.4 || t < 0.2)) { Hit c; bool flue = m.ray(back, -n, 1.2, c, 1e-4) || m.ray(p, n, 1.2, c, 1e-4); if (!flue) thin.put({p, patch / 2, f, 0.45 - t, t, side, 0}); }
            if (sky && high > 3 && high > 8 * t) slim.put({p, patch / 2, f, high / t, high, side, 0});
            if (t < 1.2 && low > 0.3 && low < 2.5 && top - min(a, b) > 4 && m.curtain(f, p)) foot.put({p, patch / 2, f, 1.2 - t, t, side, 0});
        }
    }, 64);
    vector<HoldFault> out;
    for (auto& g : holdGroups(thin, 0.7)) { if (g.weight < 1.2 || g.tall < 1.4 || g.wide < 1.0) continue; double t = 0; for (auto* h : g.all) t += h->extra / g.all.size(); out.push_back({t < 0.25 ? bad : small, g.middle->at, max(g.wide, g.tall), say("stone wall only %.2f m thick over %.1f m wide and %.1f m high; a mortared stone wall needs at least 0.45 m to hold two faces", t, g.wide, g.tall), g.middle->face}); }
    for (auto& g : holdGroups(slim, 1.2)) {
        double tall = 0, ratio = 0; for (auto* h : g.all) { tall += h->extra / g.all.size(); ratio += h->value / g.all.size(); }
        double turned = 0; for (auto* h : g.all) turned += std::fabs(std::fabs(dot(h->dir, g.middle->dir)) - 1) / g.all.size();
        if (g.wide < max(3.0, 1.2 * tall) || g.weight < 3 || turned > 0.06) continue; out.push_back({ratio > 14 ? blocks : bad, g.middle->at, g.wide, say("free-standing stone wall %.1f m high and %.2f m thick, %.1f times higher than thick over %.1f m; over 8 times it falls in the wind without buttress or cross wall", tall, tall / ratio, ratio, g.wide), g.middle->face});
    }
    for (auto& g : holdGroups(foot, 0.9)) { if (g.wide < 2.5 || g.weight < 1.5) continue; double t = 0; for (auto* h : g.all) t += h->extra / g.all.size(); out.push_back({bad, g.middle->at, g.wide, say("castle wall only %.2f m thick at the foot over %.1f m; curtain walls are 1.5 to 4 m thick so that a ram or pick does not go through", t, g.wide), g.middle->face}); }
    for (auto& [key, t] : fit) {
        if (t.hi - t.lo < 2.5 || t.w < 2.5) continue; double vy = t.yy / t.w - t.y * t.y / t.w / t.w, vs = t.ss / t.w - t.s * t.s / t.w / t.w, c = t.ys / t.w - t.y * t.s / t.w / t.w; if (vy < 0.3) continue; double slope = c / vy, off = std::sqrt(max(0.0, vs - slope * c)); if (slope < 0.045 || slope > 0.35 || off > 0.035) continue;
        double y = t.at.y + t.y / t.w; V p = w.mid(t.face), side = t.n; double tk[2] = {0, 0}; bool ok = true; double span = min(t.hi - y, y - t.lo) * 0.6;
        for (int s : {0, 1}) { V q = p; q.y = y + (s ? span : -span); q = q + side * (slope * (q.y - p.y) + 0.12); Hit h; if (!m.ray(q, -side, 6, h) || !h.front || h.t > 0.5) { ok = false; break; } V in = q - side * h.t; if (!m.ray(in, -side, 5, h, 1e-3) || h.front) { ok = false; break; } tk[s] = h.t; }
        if (!ok || tk[1] - tk[0] > 0.4 * slope * 2 * span) continue; V at = p; at.y = y; at = at + side * (slope * (y - p.y)); lean.put({at, t.w, t.face, slope, t.hi - t.lo, side, 0});
    }
    for (auto& g : holdGroups(lean, 3.2)) { if (g.all.size() < 2 && g.weight < 6) continue; double s = 0, tall = 0; for (auto* h : g.all) { s += h->value * h->weight / g.weight; tall = max(tall, h->extra); } out.push_back({s * tall > 0.6 ? blocks : bad, g.middle->at, max(g.wide, tall), say("wall leans outwards 1 in %.0f, %.2f m over its %.1f m height, with no prop; walls that have stood for centuries lean out less than 1 in 25", 1 / s, s * tall, tall), g.middle->face}); }
    holdGive(j, "hold.thin", out); j.r.number("hold.thin wall samples", (double)tried); j.r.number("hold.thin samples with a back within 2.6 m", (double)seen);
}

struct HoldCeil { int cell; float y, gap, thick; int face, floor; };
enum HoldEnd { holdOpen, holdSupport, holdArched };
inline V holdAxis(int i, int n) { double a = pi * i / n; return {std::cos(a), 0, std::sin(a)}; }
inline HoldEnd holdRun(const HoldMap& m, V p, V d, double most, double& far) {
    Hit h; bool got = m.ray(p, d, most, h); far = got ? h.t : most; if (!got || !h.front) return holdOpen;
    for (double s = 0.2; s < far - 0.02; s += 0.2) { Hit u; if (!m.ray(p + d * s, holdUp, 0.22, u) || !u.front) return holdOpen; }
    return m.w.n[h.face].y < -0.35 && !m.isTimber(h.face) ? holdArched : holdSupport;
}
inline vector<HoldCeil> holdCeilings(const HoldMap& m) {
    vector<HoldCeil> out;
    for (int c = 0; c < m.nx * m.nz; c++) for (uint32_t s = m.start[c]; s < m.start[c + 1]; s++) { auto& q = m.span[s]; if (!m.isMade(q.bot) || q.lo < -1e8) continue; bool last = s + 1 >= m.start[c + 1]; out.push_back({c, q.lo, last ? 1e9f : q.lo - m.span[s + 1].hi, q.hi - q.lo, q.bot, last ? -1 : m.span[s + 1].top}); }
    return out;
}
inline void holdSpans(Job& j, HoldMap& m, const vector<HoldCeil>& ceil) {
    const World& w = m.w; HoldPot flat, bare, beam, shallow, crown, spring;
    each(ceil.size(), [&](size_t i) {
        auto& c = ceil[i]; int col = c.cell % m.nx, row = c.cell / m.nx; bool timber = m.isTimber(c.face); if (c.gap < 1.0 || m.isRoof(c.face) || w.n[c.face].y > -0.8) return;
        V p{m.x(c.cell), c.y, m.z(c.cell)}, q = p - V{0, 0.06, 0}; bool level = w.n[c.face].y < -0.985;
        if (timber) {
            if (!level) return; double best = 1e9, far[8][2]; int free = 0; HoldEnd e[8][2];
            for (int a = 0; a < 8; a++) { V d = holdAxis(a, 8); for (int s : {0, 1}) e[a][s] = holdRun(m, q, s ? -d : d, 12, far[a][s]); if (e[a][0] && e[a][1]) best = min(best, far[a][0] + far[a][1]); else free++; if (best < 1.7) return; }
            if (!free && best > 1.7 && !((col | row) & 1)) { bare.put({p, m.step * m.step * 4, c.face, best, c.thick, {}, 0}); return; }
            if (c.thick > 0.12 && c.thick < 1.2 && (i % 3) == 0) {
                V in = p + V{0, min(0.08, c.thick * 0.4), 0}, axis; double longest = 0; for (int a = 0; a < 90; a++) { V d = holdAxis(a, 90); Hit u, v; if (!m.ray(in, d, 30, u) || !m.ray(in, -d, 30, v)) continue; if (u.t + v.t > longest) { longest = u.t + v.t; axis = d; } }
                if (longest > 6.4) { double a, b; if (holdRun(m, q, axis, 20, a) && holdRun(m, q, -axis, 20, b) && a + b > 6.7) beam.put({p, 1, c.face, a + b, c.thick, axis, 0}); }
            }
            return;
        }
        bool even = !((col | row) & 1); if (!even && level && w.n[c.face].y < -0.9995) return; double best = 1e9, near = 1e9; V axis; bool crowned = false;
        for (int a = 0; a < 8; a++) { V d = holdAxis(a, 8); double f, b; HoldEnd e = holdRun(m, q, d, 12, f); if (!e) continue; HoldEnd g = holdRun(m, q, -d, 12, b); if (!g) continue; if (f + b < near) { near = f + b; axis = d; crowned = e == holdArched && g == holdArched && std::fabs(f - b) < 0.35 * (f + b); best = e == holdSupport && g == holdSupport ? near : 1e9; } if (near < 0.4) return; }
        if (even && level && best > 1.95 && best < 1e8) flat.put({p, m.step * m.step * 4, c.face, best, c.thick, {}, 0}); if (!crowned) return;
        double end[2], low[2], back[2]; bool ok = true, sky[2] = {false, false};
        for (int s : {0, 1}) {
            V d = s ? -axis : axis; double u = 0, y = c.y; bool done = false;
            for (int k = 0; k < 120 && !done; k++) { V o = p + d * u; o.y = y - 0.25; Hit h; if (m.ray(o, d, 0.12, h)) { u += h.t; done = true; break; } u += 0.12; o = p + d * u; o.y = y - 0.25; if (!m.ray(o, holdUp, 1.0, h) || !h.front) break; y = o.y + h.t; }
            if (!done) { ok = false; break; } end[s] = u; low[s] = y; V o = p + d * (u - 0.05); Hit h; back[s] = 9;
            double most = 0; for (double down : {0.35, 0.7, 1.1}) { o.y = y - down; Hit g, n; if (m.ray(o, d, 0.6, h) && h.front && m.ray(o + d * h.t, d, 9, g, 1e-3) && !g.front) { most = max(most, m.ray(o + d * (h.t + g.t), d, 1.3, n, 1e-3) ? 9.0 : g.t); V e = o + d * (h.t + g.t + 0.3); if (m.free(e, holdUp, 40) && m.free(o + d * (h.t + g.t + 1e-3), d, 2)) sky[s] = true; } } if (most > 0) back[s] = most;
        }
        if (!ok) return; double across = end[0] + end[1], rise = c.y - (low[0] + low[1]) / 2; if (across < 1.0) return; if (rise < across / 30) { if (even && across > 1.95) flat.put({p, m.step * m.step * 4, c.face, across, c.thick, {}, 0}); return; }
        if (across > 1.9 && rise < across / 8 * 0.93) shallow.put({p, 1, c.face, across / max(0.02, rise), across, axis, 0});
        if (c.thick < across / 14 && across > 1.5) crown.put({p, 1, c.face, across / max(0.01, (double)c.thick), across, axis, 0});
        double t = min(back[0], back[1]); int s = back[1] < back[0]; if (t < 0.38 || (sky[s] && t < across / 9)) spring.put({p, 1, c.face, across / max(0.01, t), across, axis, 0});
    }, 32);
    vector<HoldFault> out, arch;
    for (auto& g : holdGroups(flat, 0.9)) { if (g.weight < 0.5) continue; double s = g.worst->value; out.push_back({s > 3 ? blocks : bad, g.worst->at, s, say("flat stone %.2f m thick over a clear span of %.1f m with no arch, beam or post; a stone lintel breaks beyond about 1.8 m", g.worst->extra, s), g.worst->face}); }
    for (auto& g : holdGroups(bare, 0.9)) { if (g.weight < 1) continue; double s = g.worst->value; out.push_back({s > 3.5 ? bad : small, g.worst->at, s, say("timber floor %.2f m thick spans %.1f m and shows no beams below, over %.1f m2; planks need a joist every 0.4 to 1 m", g.worst->extra, s, g.weight), g.worst->face}); }
    for (auto& g : holdGroups(beam, 1.8)) out.push_back({g.worst->value > 9 ? bad : small, g.worst->at, g.worst->value, say("timber beam %.2f m deep, or several side by side, runs %.1f m between supports; oak floor beams stop at about 6.5 m", g.worst->extra, g.worst->value), g.worst->face});
    holdGive(j, "hold.span", out);
    for (auto& g : holdGroups(shallow, 0.9)) { if (g.all.size() < 3) continue; double s = g.middle->extra; arch.push_back({s > 3.5 && g.middle->value > 12 ? bad : small, g.middle->at, s, say("arch %.1f m wide rises only %.2f m, 1 in %.0f; masonry arches rise at least 1 in 8 or they push their walls apart", s, s / g.middle->value, g.middle->value), g.middle->face}); }
    for (auto& g : holdGroups(crown, 0.9)) { if (g.all.size() < 3) continue; double s = g.middle->extra; arch.push_back({s > 3 && g.middle->value > 20 ? bad : small, g.middle->at, s, say("arch %.1f m wide has only %.2f m of stone over its crown; it needs a fourteenth of the span, %.2f m", s, s / g.middle->value, s / 14), g.middle->face}); }
    for (auto& g : holdGroups(spring, 0.9)) { if (g.all.size() < 3) continue; double s = g.middle->extra, t = s / g.middle->value; arch.push_back({t < 0.25 && s > 1.5 ? bad : small, g.middle->at, s, say("arch %.1f m wide springs from only %.2f m of wall; it needs 0.4 m to stand on and about a ninth of the span to take the push", s, t), g.middle->face}); }
    holdGive(j, "hold.arch", arch);
}

inline void holdHang(Job& j, HoldMap& m) {
    if (m.scan) { j.r.text("hold.hang", "not judged: an open scan with one kind does not show what carries what"); return; }
    const World& w = m.w; size_t n = m.span.size(); vector<float> far(n, 1e9f); vector<int> home(n), root(n, -1); for (int c = 0; c < m.nx * m.nz; c++) for (uint32_t s = m.start[c]; s < m.start[c + 1]; s++) home[s] = c;
    vector<vector<uint32_t>> ring(400); auto slot = [](float d) { return (size_t)(d / 0.04f + 0.5f); };
    vector<int> up(w.p.size()); std::iota(up.begin(), up.end(), 0); auto top = [&](int i) { while (up[i] != i) { up[i] = up[up[i]]; i = up[i]; } return i; }; for (auto& f : w.f) { int a = top(f.a); up[top(f.b)] = a; up[top(f.c)] = a; } for (size_t i = 0; i < up.size(); i++) up[i] = top((int)i);
    vector<uint8_t> held(w.p.size(), 0); for (size_t f = 0; f < w.f.size(); f++) if (m.isWild((int)f) || m.of((int)f) == Stuff::skirt) held[up[w.f[f].a]] = 1;
    for (size_t s = 0; s < n; s++) { auto& q = m.span[s]; bool ground = q.bot < 0 || !m.isMade(q.bot); if (!ground && s + 1 < m.start[home[s] + 1] && q.lo - m.span[s + 1].hi < 0.12f) { auto& u = m.span[s + 1]; ground = u.bot < 0 || !m.isMade(u.bot); } if (ground) { far[s] = 0; root[s] = home[s]; ring[0].push_back((uint32_t)s); held[up[w.f[q.top].a]] = 1; } }
    auto side = [&](uint32_t s, int dx, int dz, auto use) { int c = m.next(home[s], dx, dz); if (c < 0) return; auto& q = m.span[s]; for (uint32_t t = m.start[c]; t < m.start[c + 1]; t++) if (min(q.hi, m.span[t].hi) - max(q.lo, m.span[t].lo) > 0.06f) use(t); };
    auto wood = [&](uint32_t s) { return m.isTimber(m.span[s].bot) || m.isTimber(m.span[s].top); };
    for (size_t b = 0; b < ring.size(); b++) for (size_t k = 0; k < ring[b].size(); k++) { uint32_t s = ring[b][k]; if (slot(far[s]) < b) continue; for (int a = 0; a < 8; a++) { static const int dx[] = {1, -1, 0, 0, 1, 1, -1, -1}, dz[] = {0, 0, 1, -1, 1, -1, 1, -1}; side(s, dx[a], dz[a], [&](uint32_t t) { float d = far[s] + (float)m.step * (a < 4 ? 1.0f : 1.414f) * (wood(s) || wood(t) ? 0.12f : 1.0f); if (d < far[t] - 1e-4f) { far[t] = d; root[t] = root[s]; size_t q = slot(d); if (q < ring.size()) ring[q].push_back(t); } }); } }
    HoldPot pot, loose; std::atomic<size_t> apart{0};
    each(n, [&](size_t i) {
        uint32_t s = (uint32_t)i; auto& q = m.span[s]; if (far[s] < 0.8f || !m.isStone(q.bot)) return; int c = home[s]; V p{m.x(c), q.lo, m.z(c)};
        if (far[s] > 1e8f) { if (held[up[w.f[q.bot].a]]) apart++; else loose.put({p, m.step * m.step, q.bot, 1, q.hi - q.lo, {}, 0}); return; }
        uint32_t at = s; for (int k = 0; k < 80; k++) { uint32_t to = at; for (int a = -1; a <= 1; a++) for (int b = -1; b <= 1; b++) side(at, a, b, [&](uint32_t t) { if (far[t] < 1e8f && far[t] > far[to] + 1e-4f) to = t; }); if (to == at) break; at = to; }
        vector<V> from; V tip{m.x(home[at]), 0, m.z(home[at])}; for (int a = -3; a <= 3; a++) for (int b = -3; b <= 3; b++) side(at, a, b, [&](uint32_t t) { if (root[t] >= 0) { V g = V{m.x(root[t]), 0, m.z(root[t])} - tip; if (len(g) > 0.2) from.push_back(unit(g)); } });
        for (V a : from) for (V b : from) if (dot(a, b) < -0.4) return;
        bool corbel = false; for (int a = -3; a <= 3 && !corbel; a++) for (int b = -3; b <= 3 && !corbel; b++) side(s, a, b, [&](uint32_t t) { corbel |= far[t] < 1e8f && far[t] > 0.01f && m.span[t].lo < q.lo - 0.18f; });
        if (far[s] < (corbel ? 1.4f : 0.8f)) return; pot.put({p, m.step * m.step, q.bot, far[s], corbel ? 1.2 : 0.6, {}, 0});
    }, 512);
    vector<HoldFault> out;
    for (auto& g : holdGroups(pot, 0.6)) { if (g.weight < 0.3) continue; double d = g.worst->value; out.push_back({d > 2.2 ? blocks : d > 1.2 ? bad : small, g.worst->at, max(d, g.wide), say("built stone sticks out %.1f m from its support over %.1f m2 with nothing below; stone carries itself 0.6 m, on corbels 1.2 m", d, g.weight), g.worst->face}); }
    for (auto& g : holdGroups(loose, 0.6)) { if (g.weight < 0.25) continue; V p = g.middle->at; out.push_back({g.weight > 1 ? blocks : bad, p, max(0.5, g.wide), say("built stone %.1f m wide and %.1f m high touches nothing that stands on the ground; it floats", g.wide, g.middle->extra), g.middle->face}); }
    holdGive(j, "hold.hang", out); j.r.number("hold.hang columns held only by parts thinner than the grid", (double)apart);
}

inline void holdFoot(Job& j, HoldMap& m, const vector<HoldCeil>& ceil) {
    const World& w = m.w; HoldPot air, slope, edge; vector<HoldFault> out;
    each(ceil.size(), [&](size_t i) {
        auto& c = ceil[i]; if (c.gap < 0.04 || c.gap > 1.5 || c.thick < 1 || !m.isStone(c.face) || !m.isWild(c.floor) || w.n[c.face].y > -0.7) return; V p{m.x(c.cell), c.y - min(0.05, c.gap * 0.5), m.z(c.cell)}; double best = 1e9;
        for (int a = 0; a < 4; a++) { V d = holdAxis(a, 4); double f, b; HoldEnd e = holdRun(m, p, d, 6, f), g = holdRun(m, p, -d, 6, b); if (e == holdArched || g == holdArched) return; if (e && g) best = min(best, f + b); } if (best < 1.2) return; air.put({V{p.x, c.y, p.z}, m.step * m.step, c.face, c.gap, best, {}, 0});
    }, 64);
    each((size_t)m.nx * m.nz, [&](size_t q) {
        int c = (int)q; for (uint32_t s = m.start[c]; s < m.start[c + 1]; s++) {
            auto& a = m.span[s]; if (!m.isStone(a.top) || (a.bot >= 0 && m.isMade(a.bot))) continue;
            for (int k = 0; k < 4; k++) {
                static const int dx[] = {1, -1, 0, 0}, dz[] = {0, 0, 1, -1}; int o = m.next(c, dx[k], dz[k]); const HoldSpan* g = m.below(o, a.hi - 1.5); if (!g || !m.isWild(g->top)) continue; if (g != &m.span[m.start[o]] && (g - 1)->lo < a.hi) continue; V d{(double)dx[k], 0, (double)dz[k]}, f{m.x(o), g->hi, m.z(o)};
                double steep = 0; int kind = g->top; Stuff st = m.of(kind); if (st == Stuff::scree || st == Stuff::earth) for (int e = -1; e <= 1; e++) { V t = unit(d + V{d.z, 0, -d.x} * (double)e); const HoldSpan *u = m.below(m.cell(f.x + t.x * 0.9, f.z + t.z * 0.9), f.y + 1), *v = m.below(m.cell(f.x + t.x * 3.4, f.z + t.z * 3.4), f.y + 1); if (!u || !v) continue; Stuff us = m.of(u->top), vs = m.of(v->top); if ((us != Stuff::scree && us != Stuff::earth) || (vs != Stuff::scree && vs != Stuff::earth)) continue; steep = max(steep, degrees(std::atan2(u->hi - v->hi, 2.5))); }
                if (steep > (st == Stuff::scree ? 35 : 38)) slope.put({f, 1, a.top, steep, st == Stuff::scree ? 1.0 : 0.0, d, 0});
                if (a.hi - g->hi < 3.5) continue; double base = -1e9; V from = f - d * -0.1; Hit h; for (double y = g->hi + 0.3; y < a.hi - 0.2; y += 0.5) { from.y = y; if (m.ray(from, -d, 1.2, h) && h.front) { if (m.isMade(h.face)) { base = y; break; } } } if (base < g->hi + 2.2) continue;
                from.y = base + 0.3; if (!m.ray(from, -d, 1.2, h) || !m.isStone(h.face)) continue; double wall = h.t, in = 0; int under = 0; for (double y : {0.7, 1.2, 1.8}) { from.y = base - y; double t = m.ray(from, -d, 3, h) ? h.front ? h.t : 0 : 3; if (t > wall + 0.4) under++; in = max(in, t - wall); }
                if (under >= 2) edge.put({V{f.x, base, f.z}, 1, a.top, in, base - g->hi, d, 0});
            }
        }
    }, 1024);
    for (auto& g : holdGroups(air, 0.6)) { if (g.weight < 0.45 || g.wide < 1.2) continue; double gap = 0; for (auto* h : g.all) gap += h->value / g.all.size(); out.push_back({gap > 0.4 || g.wide > 3 ? blocks : bad, g.middle->at, g.wide, say("foot of the wall hangs %.2f m above the ground over %.1f m; a real wall is dug in or stands on rock", gap, g.wide), g.middle->face}); }
    for (auto& g : holdGroups(slope, 0.9)) { if (g.wide < 3 || g.all.size() < 8) continue; double s = 0, loose = 0; for (auto* h : g.all) { s += h->value / g.all.size(); loose += h->extra / g.all.size(); } out.push_back({loose > 0.5 && g.wide > 5 ? bad : small, g.middle->at, g.wide, say("wall foot stands on %s that falls away at %.0f degrees over %.1f m; loose ground slides beyond about 35, builders cut a step or go down to rock", loose > 0.5 ? "scree" : "soil", s, g.wide), g.middle->face}); }
    for (auto& g : holdGroups(edge, 0.9)) { if (g.wide < 1.4 || g.all.size() < 5) continue; out.push_back({g.worst->value > 1 ? bad : small, g.worst->at, g.wide, say("wall stands flush on a cliff edge and the rock below it is hollow by %.1f m over %.1f m; builders leave a shoulder of 0.3 m or fill the hollow", g.worst->value, g.wide), g.worst->face}); }
    for (auto& g : holdGroups(m.shallow, 0.6)) { if (g.weight < 0.5) continue; double e = 0; for (auto* h : g.all) e += h->extra / g.all.size(); out.push_back({small, g.middle->at, g.wide, say("wall goes only %.2f m into the ground over %.1f m; frost lifts a foot that is less than 0.4 m deep", e, g.wide), g.middle->face}); }
    holdGive(j, "hold.foot", out);
}

inline void holdTowers(Job& j, HoldMap& m) {
    const World& w = m.w; struct T { string id, name; V at; double r, top; bool roof; int face; }; vector<T> all; vector<HoldFault> out;
    for (auto& [id, t] : j.plan["towers"].keys) all.push_back({id, t["name"].str, V{t["at"][(size_t)0].num, 0, t["at"][(size_t)1].num}, t["radius"].num, t["top"].num, t["roof"].num > 0, -1});
    map<string, Box> tag; map<string, int> face; for (size_t f = 0; f < w.f.size(); f++) { auto t = w.tagName.find(w.tag[f]); if (t == w.tagName.end() || t->second.rfind("tower/", 0) != 0) continue; string id = t->second.substr(6); if (id.find('/') != string::npos) id = id.substr(0, id.find('/')); for (int k = 0; k < 3; k++) tag[id].add(w.p[w.f[f][k]]); if (!face.count(id) && std::fabs(w.n[f].y) < 0.3) face[id] = (int)f; }
    if (all.empty()) for (auto& [id, b] : tag) { V s = b.span(); all.push_back({id, "tower " + id, V{b.mid().x, 0, b.mid().z}, min(s.x, s.z) / 2, b.hi[1], false, -1}); }
    int judged = 0;
    for (auto& t : all) {
        if (!tag.empty() && !tag.count(t.id)) continue; if (tag.empty()) { int up = 0; for (int a = 0; a < 16; a++) { double y = -1e9; for (double u : {0.75, 0.9, 1.0}) { V q = t.at + holdAxis(a, 8) * (t.r * u); if (const HoldSpan* s = m.high(m.cell(q.x, q.z))) if (m.isMade(s->top)) y = max(y, (double)s->hi); } up += y > t.top - 2.5; } if (up < 10) continue; } if (face.count(t.id)) t.face = face[t.id]; V best; vector<pair<double, double>> room;
        for (V o : {V{}, V{0.3, 0, 0.1}, V{-0.3, 0, 0.1}, V{0.1, 0, 0.3}, V{0.1, 0, -0.3}}) { V q = t.at + o * t.r; int c = m.cell(q.x, q.z); if (c < 0) continue; vector<pair<double, double>> r; for (uint32_t s = m.start[c]; s + 1 < m.start[c + 1]; s++) if (m.span[s].lo - m.span[s + 1].hi > 1.8 && m.isMade(m.span[s].bot)) r.push_back({m.span[s + 1].hi, m.span[s].lo}); if (m.start[c] < m.start[c + 1]) { double y = m.span[m.start[c]].hi; if (y < t.top - 3) r.insert(r.begin(), {y, t.top}); } if (r.size() > room.size() || best.y == 0) { room = r; best = q; best.y = 1; } }
        if (best.y == 0) continue; judged++; double floor = room.empty() ? t.top : room.back().first; bool door = false, light = false, stair = false, listed = false, solid = room.empty(), open = !room.empty() && room[0].second >= t.top - 0.01;
        for (auto& r : room) for (int a = 0; a < 90; a++) { V d = holdAxis(a, 45); V q = best; bool low = false, high = false; q.y = r.first + 0.35; low = m.free(q, d, t.r + 1.2 + 0.3 * t.r); q.y = r.first + 1.4; high = m.free(q, d, t.r + 1.2 + 0.3 * t.r); door |= low && high; light |= high; for (double u : {0.8, 1.1, 1.8, 2.2}) if (!light) { q.y = r.first + u; light = m.free(q, d, t.r * 1.3 + 1.2); } }
        for (auto& p : w.places) {
            V q = p.at - t.at; q.y = 0; double d = len(q); if (d > t.r * 1.42 + 1.6 || p.at.y > t.top + 3 || p.at.y < floor - 6) continue; listed = true; door |= p.what == "door" || p.what == "gate"; light |= (p.what == "slit" || p.what == "window") && d > t.r * 0.5; if (p.what == "stair" || p.what == "ladder" || p.what == "hatch") stair |= p.at.y + max(p.height, 2.2) > t.top - 4.2;
        }
        for (auto& y : w.ways) for (auto& b : y.line) { V q = b.at - t.at; q.y = 0; if (len(q) < t.r * 1.42 + 0.8 && b.at.y < t.top + 1) { door |= len(q) > t.r * 0.8 && b.at.y > floor - 1; stair |= b.at.y > t.top - 2.6 && b.at.y > floor + 1; } }
        V at = t.at + V{t.r, (floor + t.top) / 2, 0}; string who = t.name.empty() ? "tower " + t.id : t.name; double tall = t.top - floor;
        auto tell = [&](int g, const string& s) { out.push_back({g, at, t.r * 2, who + " " + s, t.face, "?"}); };
        if (solid) { tell(bad, say("is solid right through: no room, no floor; real towers have a room on every floor, 3 to 4 m apart")); continue; }
        if (!door) tell(blocks, "has no way in: no door listed and no opening a man can pass on any floor; real ones have a door to the yard or the wall walk");
        double most = 0; for (auto& r : room) most = max(most, r.second - r.first); if (most > 6.8 && !(open && room.size() > 1)) tell(bad, say("is one hollow shaft %.1f m high with no floor; floors stand 3 to 4 m apart so that men can use the slits", most));
        if (tall > 4 && !stair) tell(listed ? blocks : bad, say("has no stair, ladder or hatch that comes within 4 m of its top at %.1f m; men must get up there to fight", t.top)); if (!light && !open) tell(small, "has no slit or window: dark inside and blind outside");
    }
    holdGive(j, "hold.tower", out); j.r.number("hold.tower towers judged", judged);
}

inline string holdStem(string s) { for (auto& c : s) { c = (char)tolower(c); if (c == '/') c = '_'; } for (const char* k : {"_flue", "_hearth", "_fire", "_chimney"}) { size_t i = s.find(k); if (i != string::npos) s.erase(i, strlen(k)); } return s; }
inline bool holdFollow(const HoldMap& m, V from, size_t most, V& last, const function<double(V)>& left, const function<bool(V)>& may) {
    constexpr double st = 0.1; struct N { double f; int64_t k; bool operator<(const N& o) const { return f > o.f; } }; auto key = [](int a, int b, int c) { return ((int64_t)(a + 4000) << 40) | ((int64_t)(b + 4000) << 20) | (int64_t)(c + 4000); };
    std::priority_queue<N> q; std::unordered_set<int64_t> seen; q.push({0, key(0, 0, 0)}); seen.insert(key(0, 0, 0)); size_t n = 0; double best = 1e9; last = from;
    while (!q.empty() && n++ < most) {
        int64_t k = q.top().k; q.pop(); int a = (int)(k >> 40) - 4000, b = (int)((k >> 20) & 1048575) - 4000, c = (int)(k & 1048575) - 4000; V p = from + V{a * st, b * st, c * st}; double g = left(p); if (g < best) { best = g; last = p; } if (g <= 0) return true;
        for (int i = 0; i < 6; i++) { static const int d[6][3] = {{0, -1, 0}, {1, 0, 0}, {-1, 0, 0}, {0, 0, 1}, {0, 0, -1}, {0, 1, 0}}; int e[3] = {a + d[i][0], b + d[i][1], c + d[i][2]}; int64_t t = key(e[0], e[1], e[2]); V r = from + V{e[0] * st, e[1] * st, e[2] * st}; if (seen.count(t) || !may(r) || !m.free(p, V{(double)d[i][0], (double)d[i][1], (double)d[i][2]}, st)) continue; seen.insert(t); q.push({left(r), t}); }
    }
    return false;
}
inline void holdFlues(Job& j, HoldMap& m) {
    const World& w = m.w; vector<const Place*> flue, hearth; for (auto& p : w.places) { if (p.what == "flue") flue.push_back(&p); if (p.what == "hearth") hearth.push_back(&p); }
    std::mutex lock; vector<HoldFault> out; std::set<const Place*> served; std::atomic<int> open{0}, down{0};
    each(flue.size(), [&](size_t i) {
        const Place& p = *flue[i]; vector<HoldFault> mine; V n{p.nx, 0, p.nz}; int face = -1; m.drop(p.at + V{0, 0.6, 0}, 40, &face); bool side = false; auto tell = [&](int g, double size, const string& s) { mine.push_back({g, p.at, size, "flue " + p.name + " " + s, face, p.owner}); };
        double depth = 0; V start; for (double u : {0.0, 0.1, -0.1}) for (double v : {0.0, 0.1, -0.1}) { V q = p.at + V{u, 0.6, v}; double y = m.drop(q, 60); double d = y < -1e8 ? 0 : p.at.y - y; if (d > depth) { depth = d; start = V{q.x, p.at.y - 0.2, q.z}; } }
        if (depth < 0.5 && len(n) > 0.5) for (double b : {0.0, 0.3, -0.3}) { Hit h; V q = p.at + n * 0.3 + V{0, b, 0}; double t = m.ray(q, -n, 6, h) ? h.t - 0.3 : 6; if (t > max(depth, 0.35)) { depth = t; side = true; start = p.at + V{0, b, 0} - n * min(0.25, t / 2); } }
        const Place* fire = nullptr; double near = 7; for (auto* h : hearth) { double d = flatLen(h->at - p.at); if (h->at.y < p.at.y && d < 7) { if (holdStem(h->name) == holdStem(p.name)) d -= 10; else d += 0.15 * (p.at.y - h->at.y); if (d < near) { near = d; fire = h; } } }
        if (depth < 0.35) tell(bad, 1, say("is closed: the top is solid %.2f m down; smoke needs an open hole", max(0.0, depth)));
        else {
            open++; double lo = 1e9; V q = start; if (!side) q.y = p.at.y - 0.35; for (int k = 0; k < 6; k++) { V d = holdAxis(k, 4); Hit f, b; if (m.ray(q, d, 2, f) && m.ray(q, -d, 2, b)) q = q + d * ((f.t - b.t) / 2); } if (!side && m.free(V{q.x, p.at.y + 0.3, q.z}, holdDown, 0.8)) start = V{q.x, start.y, q.z}; for (int a = 0; a < 16; a++) { V d = holdAxis(a, 16); Hit f, b; double s = (m.ray(q, d, 3, f) ? f.t : 3) + (m.ray(q, -d, 3, b) ? b.t : 3); lo = min(lo, s); }
            if (!side && lo < 0.18) tell(small, lo, say("is only %.2f m wide; under 0.2 m it clogs and cannot be swept", lo)); if (!side && lo > 1.1 && lo < 5) tell(small, lo, say("is %.1f m wide; over 1 m the smoke cools and falls back", lo));
            V last; if (!fire) tell(small, 1, "has no hearth listed under it within 7 m"); else { V to = fire->at + V{0, 0.4, 0}; if (holdFollow(m, start, 60000, last, [&](V r) { double u = std::fabs(r.y - to.y), v = flatLen(r - to); return u < 0.8 && v < 0.75 ? 0 : u + 1.2 * v; }, [&](V r) { return r.y <= start.y + 1e-6; })) down++; else tell(bad, p.at.y - last.y, say("does not reach its hearth %s: the shaft ends %.1f m below its top near (%.1f, %.1f, %.1f), the fire is %.1f m below", fire->name.c_str(), p.at.y - last.y, last.x, last.y, last.z, p.at.y - fire->at.y)); }
        }
        if (fire && !side) { double ridge = -1e9; for (double u = -3; u <= 3; u += 0.25) for (double v = -3; v <= 3; v += 0.25) if (u * u + v * v < 9) { const HoldSpan* s = m.high(m.cell(p.at.x + u, p.at.z + v)); if (s && m.isRoof(s->top)) ridge = max(ridge, (double)s->hi); } if (ridge > p.at.y + 0.35 && ridge < p.at.y + 3) tell(small, ridge - p.at.y, say("ends %.1f m below the roof within 3 m of it; wind pushes smoke down unless the stack stands above the ridge", ridge - p.at.y)); }
        std::lock_guard<std::mutex> g(lock); if (fire) served.insert(fire); out.insert(out.end(), mine.begin(), mine.end());
    }, 1);
    for (auto* h : hearth) {
        if (served.count(h)) continue; string s = h->name; for (auto& c : s) c = (char)tolower(c); bool outside = false; for (const char* k : {"beacon", "open", "camp", "kiln", "oven", "brazier", "lime", "hall_fire", "fire", "signal", "pit"}) outside |= s.find(k) != string::npos; V q = h->at + V{0, 0.5, 0} + V{h->nx, 0, h->nz} * 0.5; if (outside || m.free(q, holdUp, 60)) continue;
        double near = 1e9; for (auto* f : flue) if (f->at.y > h->at.y) near = min(near, flatLen(f->at - h->at)); if (near < 1.5 || m.free(h->at + V{0, 0.4, 0}, holdUp, 60)) continue; V o = h->at, n{h->nx, 0, h->nz}, last; if (len(n) > 0.5 && holdFollow(m, h->at + V{0, 0.4, 0}, 40000, last, [&](V r) { return m.free(r, holdUp, 60) ? 0 : max(0.1, 30 - r.y + o.y); }, [&](V r) { return dot(r - o, n) < 0.45 && r.y > o.y + 0.1; })) continue;
        Hit f; int face = m.ray(h->at + V{0, 0.4, 0}, holdDown, 2, f) ? f.face : -1; out.push_back({small, h->at, 1, "hearth " + h->name + " has no flue listed above it, and no open shaft leads up from it; under a roof its smoke has no way out", face, h->owner});
    }
    vector<uint8_t> done((size_t)m.nx * m.nz, 0); int stacks = 0; HoldPot blind;
    if (m.any) for (int c = 0; c < m.nx * m.nz; c++) {
        const HoldSpan* s = m.high(c); if (done[c] || !s || !m.isStone(s->top)) continue; bool by = false; for (int d : {1, -1}) for (int e : {0, 1}) { const HoldSpan* r = m.high(m.next(c, e ? d : 0, e ? 0 : d)); by |= r && m.isRoof(r->top) && r->hi < s->hi - 0.4; } if (!by) continue;
        vector<int> own{c}; done[c] = 1; int roof = 0, rim = 0; double high = -1e9, near = -1e9; Box b; for (size_t k = 0; k < own.size() && own.size() < 90; k++) { const HoldSpan* a = m.high(own[k]); if (a) high = max(high, (double)a->hi); b.add(V{m.x(own[k]), 0, m.z(own[k])}); for (int d : {1, -1}) for (int e : {0, 1}) { int o = m.next(own[k], e ? d : 0, e ? 0 : d); if (o < 0) continue; const HoldSpan* r = m.high(o); if (r && m.isRoof(r->top)) { roof++; rim++; near = max(near, (double)r->hi); } else if (!done[o]) { done[o] = 1; own.push_back(o); } } }
        V q = b.span(); double wide = max(q.x, q.z) + m.step, narrow = min(q.x, q.z) + m.step; if (own.size() >= 90 || own.size() < 4 || wide > 3.5 * narrow || roof < 8 || high < near + 0.5 || rim == 0) continue; V mid = b.mid(); bool listed = false; for (auto* f : flue) listed |= flatLen(f->at - V{mid.x, 0, mid.z}) < wide / 2 + 0.6; if (listed) continue; stacks++; bool hole = false;
        for (double u = b.lo[0]; u <= b.hi[0] && !hole; u += 0.06) for (double v = b.lo[2]; v <= b.hi[2] && !hole; v += 0.06) { double y = m.drop(V{u, high + 0.5, v}, 40); if (y > high - 0.8) continue; int shut = 0; for (int a = 0; a < 4; a++) { V d = holdAxis(a, 2); shut += !m.free(V{u, high - 0.4, v}, d, 1.3); } hole = shut == 4; }
        if (!hole) out.push_back({small, V{mid.x, high, mid.z}, wide, say("stack %.1f x %.1f m rises %.1f m over the roof and is solid on top; a chimney has an open flue 0.2 to 0.5 m wide", wide, narrow, high - near), s->top});
    }
    holdGive(j, "hold.flue", out); j.r.number("hold.flue flues listed", (double)flue.size()); j.r.number("hold.flue flues open", open); j.r.number("hold.flue flues that reach their hearth", down); j.r.number("hold.flue stacks without a listed flue", stacks);
}

inline void holdRoofs(Job& j, HoldMap& m) {
    const World& w = m.w; HoldPot pitch, thin, eave, valley, gable; struct S { V n; double area = 0, big = 0; int face = -1; V at; }; map<array<int, 4>, S> part;
    for (int f = 0; f < (int)w.f.size(); f++) { if (!m.isRoof(f) || w.n[f].y < 0.05) continue; V c = w.mid(f); int k = (int)clamp(std::ceil(w.area[f] / 0.5), 1, 900); Random r(f + 5); for (int i = 0; i < k; i++) { if (k > 1) { double u = r.unit(), v = r.unit(); if (u + v > 1) { u = 1 - u; v = 1 - v; } c = w.at(f, u, v); } auto& s = part[{(int)std::floor(c.x), (int)std::floor(c.y), (int)std::floor(c.z), m.lead[w.kind[f]]}]; double a = w.area[f] / k; s.n = s.n + w.n[f] * a; s.area += a; s.at = s.at + c * a; if (a > s.big) { s.big = a; s.face = f; } } }
    double area = 0; for (auto& [k, s] : part) { area += s.area; double l = len(s.n) / s.area; if (s.area < 0.15 || l < 0.97) continue; double p = degrees(std::acos(clamp(s.n.y / len(s.n), -1, 1))); V at = s.at * (1 / s.area); if (k[3]) { if (p < 0.6 || p > 18) pitch.put({at, s.area, s.face, p < 0.6 ? 1 : p, p, {}, p < 0.6 ? 0 : 1}); } else if (p < 27 || p > 74) pitch.put({at, s.area, s.face, p < 27 ? 90 - p : p, p, {}, p < 27 ? 2 : 3}); }
    vector<int> face; for (int f = 0; f < (int)w.f.size(); f++) if (m.isRoof(f) && w.n[f].y > 0.2) face.push_back(f);
    each(face.size(), [&](size_t i) { int f = face[i]; Random r(f + 9); double want = w.area[f] / 0.1; int k = min(3000, (int)want + (r.unit() < want - std::floor(want))); for (int q = 0; q < k; q++) { double u = r.unit(), v = r.unit(); if (u + v > 1) { u = 1 - u; v = 1 - v; } V p = w.at(f, u, v); Hit h; if (m.ray(p, -w.n[f], 0.05, h, 1e-5) && !h.front && dot(w.n[h.face], w.n[f]) < -0.8) thin.put({p, 0.1, f, 0.05 - h.t, h.t, {}, 0}); } }, 64);
    each((size_t)m.nx * m.nz, [&](size_t q) {
        int c = (int)q; const HoldSpan* s = m.high(c); if (!s || !m.isRoof(s->top)) return; V n = w.n[s->top]; double flat = std::hypot(n.x, n.z); if (n.y < 0.2 || flat < 0.3) return; V d{n.x / flat, 0, n.z / flat}, p{m.x(c), s->hi, m.z(c)}; auto at = [&](V o) { return m.high(m.cell(o.x, o.z)); };
        for (double e : {0.25, 0.5}) { const HoldSpan* a = at(p + d * e); if (!a) break; if (m.isRoof(a->top)) continue; double fall = s->hi - a->hi; const HoldSpan* b = at(p + d * (e + 1.0)); if (m.isStone(a->top) && w.n[a->top].y > 0.5 && fall > -0.05 && fall < 0.7 && b && !m.isRoof(b->top) && b->hi < a->hi - 1.5) eave.put({V{p.x + d.x * e, a->hi, p.z + d.z * e}, m.step * m.step, a->top, fall, fall, d, 0}); break; }
        const HoldSpan* v = at(p + d * 0.35); if (v && m.isRoof(v->top) && std::fabs(v->hi - s->hi) < 0.6) { V g = w.n[v->top]; double k = std::hypot(g.x, g.z); if (k > 0.3 && (g.x * d.x + g.z * d.z) / k < -0.8) valley.put({p, 1, s->top, 1, 0, d, 0}); }
        for (int g : {1, -1}) {
            V e = V{-d.z, 0, d.x} * (double)g; const HoldSpan* o = at(p + e * 0.3); if (!o || m.isRoof(o->top) || o->hi > s->hi - 1.5 || s->lo < -1e8) continue; V in = p - e * 1.2; const HoldSpan* r = at(in); if (!r || !m.isRoof(r->top) || r->lo < -1e8 || r + 1 >= &m.span[0] + m.start[m.cell(in.x, in.z) + 1]) continue;
            in.y = r->lo - 0.3; double floor = (r + 1)->hi; if (in.y - floor < 2) continue; if (!m.free(in, e, 6)) continue; V low = in; low.y = floor + 0.9; if (m.free(low, e, 1.9)) continue; low.y = floor + 1.5; if (m.free(low, e, 1.9)) continue; gable.put({V{in.x + e.x * 1.2, in.y, in.z + e.z * 1.2}, m.step, r->bot, 1, in.y - floor, e, 0});
        }
    }, 1024);
    vector<HoldFault> out;
    for (auto& g : holdGroups(pitch, 1.6)) { if (g.weight < 2) continue; int s = g.worst->sort; double p = 0; for (auto* h : g.all) p += h->extra * h->weight / g.weight; string t = s == 0 ? say("lead roof lies dead level (%.1f degrees) over %.0f m2; water stands on it, lead falls 1 to 15 degrees", p, g.weight) : s == 1 ? say("lead roof at %.0f degrees over %.0f m2; lead creeps down beyond 15", p, g.weight) : s == 2 ? say("roof at only %.0f degrees over %.0f m2; slate, shingle and thatch let rain in under 30", p, g.weight) : say("roof at %.0f degrees over %.0f m2; steeper than any slate or thatch roof but a spire", p, g.weight); out.push_back({s == 2 && p < 20 && g.weight > 6 ? bad : small, g.middle->at, std::sqrt(g.weight), t, g.middle->face}); }
    for (auto& g : holdGroups(thin, 0.6)) { if (g.weight < 0.6) continue; double t = 0; for (auto* h : g.all) t += h->extra / g.all.size(); out.push_back({g.weight > 4 ? bad : small, g.middle->at, std::sqrt(g.weight), say("roof only %.3f m thick over %.1f m2; boards and slates together are 5 to 10 cm, thatch 30", t, g.weight), g.middle->face}); }
    for (auto& g : holdGroups(eave, 0.6)) { if (g.wide < 1.5 || g.all.size() < 6) continue; out.push_back({g.wide > 4 ? bad : small, g.middle->at, g.wide, say("eave stops short of the wall face over %.1f m and leaves the wall head bare; real eaves pass the wall by 0.2 to 0.5 m so that rain drips clear", g.wide), g.middle->face}); }
    for (auto& g : holdGroups(valley, 0.6)) { if (g.wide < 2.5 || g.tall > 0.12 + 0.03 * g.wide || g.all.size() < 8) continue; out.push_back({small, g.middle->at, g.wide, say("two roofs meet in a level valley %.1f m long with no gutter; rain stands there, a lead gutter must fall to one end", g.wide), g.middle->face}); }
    for (auto& g : holdGroups(gable, 0.7)) { if (g.all.size() < 4 || g.wide < 0.9) continue; out.push_back({bad, g.middle->at, max(1.0, g.wide), say("roof end is open to the sky over %.1f m while the wall below is closed; a gable wall or boards should fill it", g.wide), g.middle->face}); }
    holdGive(j, "hold.roof", out); j.r.number("hold.roof m2 of roof", area, "%.0f");
}

inline void holdParapets(Job& j, HoldMap& m) {
    vector<HoldFault> out; double metres = 0; int merlons = 0;
    for (size_t i = 0; i < m.lanes.size(); i++) {
        auto& k = m.lanes[i]; auto& s = m.sect[i]; struct Sum { int n = 0; double worst = 0, size = 0; V at; int face = -1; string text; } gap, low, high, slim, tall, tight; auto edge = [&](const HoldSect& q, double up) { V p = q.mid + k.out * q.inner; p.y = q.floor + up; return p; }; auto add = [&](Sum& a, double worst, double size, V at, int face) { a.n++; if (worst > a.worst) { a.worst = worst; a.size = size; a.at = at; a.face = face; } };
        auto usable = [&](const HoldSect& q) { return q.ok && q.open && q.para < 3.2; };
        for (size_t a = 0; a < s.size();) {
            if (!usable(s[a])) { a++; continue; } size_t z = a; while (z < s.size() && usable(s[z]) && std::fabs(s[z].floor - s[max(a, z ? z - 1 : 0)].floor) < 0.6) z++; if (z == a) { a++; continue; } metres += (z - a) * 0.1;
            for (size_t b = a; b < z;) { bool up = s[b].para >= 1.5; size_t e = b; while (e < z && (s[e].para >= 1.5) == up) e++; double size = (e - b) * 0.1; vector<double> h; for (size_t q = b; q < e; q++) h.push_back(s[q].para); std::sort(h.begin(), h.end()); double mid = h[h.size() / 2]; auto& c = s[(b + e) / 2]; bool whole = b > a && e < z;
                if (up) { if (whole) merlons++; if (whole && size < 0.78) add(slim, 1 - size, size, edge(c, 1.6), c.face); if (size > 0.4 && mid < 1.6) add(tall, 1.6 - mid + 1, mid, edge(c, mid), c.face); if (size > 0.4 && mid > 2.65) add(tall, mid, mid, edge(c, mid), c.face); }
                else { if (size > 1.75) add(gap, size, size, edge(c, 1), c.face); if (size > 0.35 && mid < 0.8) add(low, size * (1 - mid), mid, edge(c, max(0.0, mid)), c.face); if (size > 0.35 && mid > 1.4) add(high, size, mid, edge(c, mid), c.face); }
                b = e; }
            for (size_t b = a; b < z;) { if (s[b].width >= 1.15) { b++; continue; } size_t e = b; double least = 9; while (e < z && s[e].width < 1.15) least = min(least, s[e++].width); if (e - b >= 10) add(tight, 2 - least, least, s[(b + e) / 2].mid, s[(b + e) / 2].face); b = e; }
            a = z;
        }
        string where = k.name + ": ";
        if (gap.n) out.push_back({gap.size > 4 && k.ring == "outer" ? bad : small, gap.at, gap.size, where + say("%d places where nothing covers a standing man, the longest %.1f m; gaps between merlons are 0.6 to 1.2 m", gap.n, gap.size), gap.face});
        if (low.n) out.push_back({low.size < 0.4 ? bad : small, low.at, 1, where + say("%d stretches of parapet under 0.8 m, worst %.2f m high; men fall over it, breast height is 0.9 to 1.3 m", low.n, low.size), low.face});
        if (high.n) out.push_back({small, high.at, 1, where + say("%d gaps where the sill is %.2f m high; a man cannot shoot over more than 1.3 m", high.n, high.size), high.face});
        if (slim.n) out.push_back({small, slim.at, slim.size, where + say("%d merlons narrower than 0.8 m, worst %.1f m; one must hide a man with his shield, 0.9 to 1.8 m", slim.n, slim.size), slim.face});
        if (tall.n) out.push_back({small, tall.at, tall.size, where + say("%d merlons of the wrong height, worst %.2f m above the walk; they stand 1.7 to 2.1 m", tall.n, tall.size), tall.face});
        if (tight.n) out.push_back({tight.size < 0.7 ? bad : small, tight.at, tight.size, where + say("walk narrows to %.2f m in %d places over 1 m long; two men pass on 1.2 m", tight.size, tight.n), tight.face});
    }
    holdGive(j, "hold.parapet", out); j.r.number("hold.parapet metres of open walk", metres, "%.0f"); j.r.number("hold.parapet merlons", merlons);
}

struct HoldEye { V at, dir; double side = -2, down = -1; };
inline bool holdSees(const HoldMap& m, const HoldEye& e, V t, double range) { V d = t - e.at; double l = len(d); if (l > range || l < 0.3) return l < 0.3; d = d * (1 / l); if (d.y < e.down) return false; if (e.side > -1) { double f = flatLen(d); if (f < 1e-6 || (d.x * e.dir.x + d.z * e.dir.z) / f < e.side) return false; } return !m.w.tree.blocked(e.at, d, 0.01, l - 0.06); }
inline void holdCover(Job& j, HoldMap& m) {
    const World& w = m.w; vector<HoldEye> eye; vector<HoldFault> out; int slits = 0, blind = 0;
    for (auto& p : w.places) {
        if (p.what == "stand" || p.what == "drop" || p.what == "slot" || p.what == "hole") { eye.push_back({p.at + V{0, p.what == "stand" ? 1.6 : -0.15, 0}, {}, -2, -1}); continue; } if (p.what != "slit" || std::hypot(p.nx, p.nz) < 0.5) continue;
        string nm = p.name; for (auto& c : nm) c = (char)tolower(c); bool plain = p.owner == "wards" || p.owner == "farm"; for (const char* k : {"window", "light", "vent", "blocked", "privy", "squint"}) plain |= nm.find(k) != string::npos; if (plain) continue; slits++; V n = unit(V{p.nx, 0, p.nz}), at; bool air = false; double best = -1; for (double o : {0.08, 0.25, 0.5}) for (double u : {0.25, 0.5, 0.75}) { V q = p.at + n * o + V{0, u * clamp(p.height, 0.4, 1.7), 0}; Hit h; double t = m.ray(q, n, 60, h) ? h.front ? h.t : -1 : 60; if (t > best) { best = t; at = q; air = true; } if (best > 20) break; }
        int seen = 0, all = 0, rock = 0; double far = 0; if (air && best >= 0) for (int a = -3; a <= 3; a++) for (double e : {0.02, -0.12, -0.3, -0.6}) { double r = a * pi / 18; V d = unit(V{n.x * std::cos(r) - n.z * std::sin(r), e, n.x * std::sin(r) + n.z * std::cos(r)}); Hit h; all++; double t = m.ray(at, d, 80, h) ? h.t : 80; far = max(far, t); if (t > 5) seen++; else rock += m.isWild(h.face); }
        if (best < 0 || seen * 12 < all || all == 0) { blind++; Hit h; int face = m.ray(p.at + n * 0.6 + V{0, 0.4, 0}, -n, 2, h) ? h.face : -1; out.push_back({best < 0 ? bad : small, p.at, 1, "slit " + p.name + (best < 0 ? string(" is buried: just outside it is solid stone or earth") : say(" looks at %s: only %d of %d lines from it go beyond 5 m, the longest %.1f m; a slit is cut where there is ground to shoot at", rock * 2 > all ? "rock" : "a wall", seen, all, far)), face, p.owner}); continue; }
        eye.push_back({at, n, 0.72, -0.75});
    }
    size_t fromSlits = eye.size(); double long_ = 0;
    for (size_t i = 0; i < m.lanes.size(); i++) { double last = -9; for (auto& q : m.sect[i]) if (q.ok && q.para < 1.45 && q.s - last > 0.75) { last = q.s; V p = q.mid + m.lanes[i].out * (q.inner + 0.25); p.y = q.floor + 1.6; if (m.free(q.mid + V{0, 1.6, 0}, m.lanes[i].out, q.inner + 0.3)) eye.push_back({p, m.lanes[i].out, -0.2, -1}); } }
    for (auto& [id, t] : j.plan["towers"].keys) { V c{t["at"][(size_t)0].num, t["top"].num + 1.7, t["at"][(size_t)1].num}; double r = t["radius"].num, y = m.drop(c, 3.5); if (y < -1e8) continue; int n = max(12, (int)(2 * pi * r)); for (int a = 0; a < 2 * n; a++) { V d = holdAxis(a, n), q = c; q.y = y + 0.5; Hit h; if (!m.ray(q, d, r + 2, h)) continue; q.y = y + 1.6; if (m.free(q, d, h.t + 0.9)) eye.push_back({q + d * (h.t + 0.25), d, -0.2, -1}); } }
    j.r.number("hold.cover slits listed", slits); j.r.number("hold.cover slits that see nothing", blind); j.r.number("hold.cover standing places on walks and towers", (double)(eye.size() - fromSlits));
    static const double away[5] = {0.5, 3, 10, 25, 60}; struct G { V p[5]; bool ok[5] = {}, seen[5] = {}; int face = -1; bool cliff = false; const HoldLane* k = nullptr; }; vector<G> ground;
    for (auto& k : m.lanes) { if (k.ring != "outer") continue; for (double s = 0.5; s < k.length; s += 1) { G g; g.k = &k; V c = k.a + k.along * s; double y0 = 0; for (int a = 0; a < 5; a++) { V p = c + k.out * (k.thick / 2 + 0.2 + away[a]); p.y = k.level + 4; int f = -1; double y = m.drop(p, 400, &f); if (y < -1e8) continue; if (y > k.level - 2.2 && a < 2) continue; if (a > 1 && m.isRoof(f)) continue; p.y = y + (a ? 1.2 : 0.9); g.p[a] = p; g.ok[a] = true; if (!a) { g.face = f; y0 = y; } if (a == 1 && g.ok[0] && y0 - y > 4) g.cliff = true; } ground.push_back(g); } }
    each(ground.size(), [&](size_t i) { auto& g = ground[i]; for (int a = 0; a < 5; a++) if (g.ok[a]) for (auto& e : eye) if (holdSees(m, e, g.p[a], a < 4 ? 90 : 130)) { g.seen[a] = true; break; } }, 8);
    for (int a = 0; a < 5; a++) { double ok = 0, got = 0; for (auto& g : ground) { ok += g.ok[a]; got += g.seen[a]; } if (ok) j.r.number(say("hold.cover share of ground seen at %.1f m", away[a]), got / ok, "%.2f"); }
    if (!eye.empty()) for (size_t i = 0; i < ground.size();) { auto dead = [&](size_t q) { auto& g = ground[q]; return g.ok[0] && !g.seen[0] && !g.cliff; }; if (!dead(i)) { i++; continue; } size_t e = i; int deep = 0; while (e < ground.size() && dead(e) && (e == i || len(ground[e].p[0] - ground[e - 1].p[0]) < 4)) { deep += ground[e].ok[1] && !ground[e].seen[1]; e++; } double size = (double)(e - i); if (size > 6) { auto& g = ground[(i + e) / 2]; long_ += size; out.push_back({deep > 3 ? bad : small, g.p[0], size, say("%.0f m of the foot of %s cannot be seen from any slit, gap, tower or drop; %d m of it also not at 3 m; towers stand so that each sees along the next wall", size, g.k->name.c_str(), deep), g.face}); } i = e; }
    j.r.number("hold.cover metres of wall foot nobody sees", long_);
    vector<pair<string, pair<V, V>>> gate; for (auto& [id, g] : j.plan["gates"].keys) { const Json& wall = j.plan["walls"][std::to_string((int)g["wall"].num)]; if (wall["ring"].str != "outer") continue; V at{g["at"][(size_t)0].num, g["sill"].num, g["at"][(size_t)1].num}; for (auto& k : m.lanes) if (k.name == say("wall %d/%d", (int)g["wall"].num, (int)g["leg"].num)) gate.push_back({g["name"].str, {at + k.out * (k.thick / 2), k.out}}); }
    if (gate.empty()) for (auto& p : w.places) if (p.what == "gate" && p.owner != "farm" && std::hypot(p.nx, p.nz) > 0.5) for (auto& k : m.lanes) { V q = p.at - k.a; double s = dot(q, k.along); if (s > -2 && s < k.length + 2 && std::fabs(dot(q, k.out)) < k.thick / 2 + 3 && p.nx * k.out.x + p.nz * k.out.z > 0.7) { gate.push_back({p.name, {p.at, k.out}}); break; } }
    for (auto& [name, g] : gate) { vector<V> from; for (auto& e : eye) { bool got = false; for (double d : {2.0, 4.0, 7.0}) { V t = g.first + g.second * d; double y = m.drop(t + V{0, 3, 0}, 12); if (y < -1e8) continue; t.y = y + 1.2; got |= holdSees(m, e, t, 60); } if (!got) continue; bool same = false; for (V f : from) same |= len(f - e.at) < 2.5; if (!same) from.push_back(e.at); } if (from.size() < 2) { Hit h; int face = m.ray(g.first + g.second + V{0, 4.5, 0}, -g.second, 6, h) ? h.face : -1; out.push_back({bad, g.first, 3, say("the ground before %s is covered from %zu place%s; a gate needs men above it and at least one more place at the side", name.c_str(), from.size(), from.size() == 1 ? "" : "s"), face}); } }
    holdGive(j, "hold.cover", out);
}

inline void holdRing(Job& j, HoldMap& m) {
    const World& w = m.w; vector<HoldFault> out; double metres = 0, least = 1e9;
    for (size_t i = 0; i < m.lanes.size(); i++) {
        auto& k = m.lanes[i]; auto& s = m.sect[i]; struct C { double y = -1e9, off = 0, floor = 0; int face = -1; V at; }; vector<C> c;
        for (size_t a = 0; a < s.size(); a += 5) {
            C b; if (s[a].ok) { metres += 0.5; b.floor = s[a].floor; int flat = 0; for (double o = 0.3; o < 2.6; o += 0.25) {
                V p = k.a + k.along * s[a].s + k.out * (k.thick / 2 + o); p.y = s[a].floor + 2.4; int f = -1; double y = m.drop(p, 60, &f); if (y < -1e8 || w.n[f].y < 0.5) continue; if (m.isMade(f)) { auto t = w.tagName.find(w.tag[f]); string n = t == w.tagName.end() ? "" : t->second; bool own = n.rfind("wall/", 0) == 0 || n.rfind("tower/", 0) == 0 || n.rfind("gate/", 0) == 0 || n.rfind("keep/", 0) == 0 || n.rfind("ramp/", 0) == 0; if (own || (!m.isRoof(f) && y > s[a].floor - 0.3)) continue; if (m.isTimber(f) && y > s[a].floor - 0.3) continue; }
                if (s[a].floor - y < 4) flat++; if (y > b.y) { b.y = y; b.off = o; b.face = f; b.at = V{p.x, y, p.z}; } } if (flat < 2 && b.y > b.floor - 4) b.y = b.floor - 4.01; if (b.face >= 0) least = min(least, b.floor - b.y); }
            c.push_back(b);
        }
        for (size_t a = 0; a < c.size();) { auto near = [&](const C& q) { return q.face >= 0 && q.floor - q.y < 3.95; }; if (!near(c[a])) { a++; continue; } size_t e = a, worst = a; while (e < c.size() && near(c[e])) { if (c[e].floor - c[e].y < c[worst].floor - c[worst].y) worst = e; e++; } double size = (e - a) * 0.5, h = c[worst].floor - c[worst].y; if (size >= 1) { bool main = k.ring == "outer"; string what = m.isRoof(c[worst].face) ? "a roof" : m.isMade(c[worst].face) ? "built work" : m.of(c[worst].face) == Stuff::rock ? "rock" : "ground"; out.push_back({main ? h < 2.6 ? blocks : bad : small, c[worst].at, size, say("%s outside %s comes within %.1f m of the walk over %.1f m of wall, %.1f m from the face; a man on another's shoulders is over it, real walls keep 6 m or cut the ledge away", what.c_str(), k.name.c_str(), h, size, c[worst].off), c[worst].face}); } a = e; }
    }
    holdGive(j, "hold.wall", out); j.r.number("hold.wall metres of ring walked", metres, "%.0f"); if (least < 1e8) j.r.number("hold.wall lowest climb in m", least, "%.1f");
}

inline void holdAll(Job& j) {
    HoldMap m(j); m.lay(); if (!m.any) { j.r.text("hold", "nothing built in this mesh"); return; }
    m.findLanes(); m.cutLanes(); j.r.number("hold wall lanes", (double)m.lanes.size()); double t = clockNow(); auto lap = [&](const char* n) { double u = clockNow(); j.r.number(string("hold seconds ") + n, u - t, "%.1f"); t = u; };
    { auto c = holdCeilings(m); holdSpans(j, m, c); lap("span, arch"); holdFoot(j, m, c); lap("foot"); } holdHang(j, m); lap("hang"); holdThin(j, m); lap("thin"); holdTowers(j, m); holdFlues(j, m); lap("tower, flue"); holdRoofs(j, m); lap("roof"); holdParapets(j, m); holdRing(j, m); holdCover(j, m); lap("parapet, wall, cover");
}

struct HoldKit {
    World w; string plan = "{}"; double turn = 0; V shift; bool flip = false;
    HoldKit(double t, V s, bool f) : turn(t), shift(s), flip(f) { static const char* n[] = {"turf", "scree", "rubble", "timber", "roof", "dressed", "cliff", "lead"}; for (int k = 0; k < 8; k++) { w.kindName[k] = n[k]; w.kindStuff[k] = stuffNamed(n[k]); w.kindOwner[k] = "x"; } }
    V to(V q) const { if (flip) q.x = -q.x; double c = std::cos(turn), s = std::sin(turn); return V{q.x * c + q.z * s, q.y, q.z * c - q.x * s} + shift; }
    void box(double x0, double x1, double y0, double y1, double z0, double z1, int k = 2, double lean = 0, int tag = 0) { size_t a = w.p.size(); w.addBox({x0, y0, z0}, {x1, y1, z1}, k, tag); for (size_t i = a; i < w.p.size(); i++) w.p[i].z += lean * w.p[i].y; }
    void strip(const vector<array<double, 3>>& s, double z0, double z1, int k = 2) {
        int b = (int)w.p.size(), n = (int)s.size(); for (auto& q : s) for (double z : {z0, z1}) for (double y : {q[1], q[2]}) w.p.push_back({q[0], y, z}); auto quad = [&](int a, int c, int d, int e) { for (auto t : {array<int, 3>{a, c, d}, array<int, 3>{a, d, e}}) { V q = cross(w.p[t[1]] - w.p[t[0]], w.p[t[2]] - w.p[t[0]]); if (len(q) > 1e-9) w.addFace(t[0], t[1], t[2], k); } };
        for (int i = 0; i + 1 < n; i++) { int p = b + 4 * i, q = p + 4; quad(p, p + 1, q + 1, q); quad(p + 2, q + 2, q + 3, p + 3); quad(p, q, q + 2, p + 2); quad(p + 1, p + 3, q + 3, q + 1); } quad(b, b + 2, b + 3, b + 1); int e = b + 4 * (n - 1); quad(e, e + 1, e + 3, e + 2);
    }
    void arch(double x, double wide, double rise, double base, double top, double pier, double z0, double z1) { vector<array<double, 3>> s{{x - wide / 2 - pier, -1, top}, {x - wide / 2, -1, top}}; double r = (wide * wide / 4 + rise * rise) / (2 * rise); for (int i = 0; i <= 32; i++) { double u = -wide / 2 + wide * i / 32; s.push_back({x + u, base + rise - r + std::sqrt(max(0.0, r * r - u * u)), top}); } s.push_back({x + wide / 2, -1, top}); s.push_back({x + wide / 2 + pier, -1, top}); strip(s, z0, z1); }
    void gable(double x0, double x1, double y, double pitch, double thick, double z0, double z1, int k = 4) { double m = (x0 + x1) / 2, h = (x1 - x0) / 2 * std::tan(pitch * pi / 180), t = thick / std::cos(pitch * pi / 180); strip({{x0, y - t, y}, {m, y + h - t, y + h}, {x1, y - t, y}}, z0, z1, k); }
    void room(double x0, double x1, double z0, double z1, double y0, double y1, double t) { box(x0, x1, y0, y1, z0, z0 + t); box(x0, x1, y0, y1, z1 - t, z1); box(x0, x0 + t, y0, y1, z0, z1); box(x1 - t, x1, y0, y1, z0, z1); }
    void place(const char* what, const char* name, V at, V n = {}, double a = 1, double b = 2) { V q = to(at), d = to(at + n) - q; w.places.push_back({what, name, q, d.x, d.z, a, b, "x"}); }
    void ground(double fall) { w.addGround(-60, -60, 60, 40, 2, [](double x, double z) { return 0.05 * std::sin(x * 0.4) * std::cos(z * 0.3); }, 0); w.addGround(-60, 40, 60, 60, 2, [=](double x, double z) { return 0.05 * std::sin(x * 0.4) * std::cos(12.0) - (z - 40) * fall; }, 1); }
    void done() { for (auto& q : w.p) q = to(q); if (flip) for (auto& f : w.f) std::swap(f.b, f.c); w.ready(); }
    void run(Report& r) { Job j{w, r, Json::parse(plan), {}, "/tmp"}; holdAll(j); }
};
inline void holdWorld(HoldKit& k, bool good) {
    k.ground(good ? 0.45 : 0.85); double g = good;
    k.box(-56, -48, -1, 3.5, -50, good ? -49.2 : -49.7); k.box(-40, -24, -1, 10, -50, good ? -48 : -49); k.box(-56, -48, -1, 4.5, -40, -39.2, 2, good ? 0.02 : 0.1);
    k.box(-40, -39, -1, 3, -40, -38); k.box(good ? -37.4 : -35.4, good ? -36.4 : -34.4, -1, 3, -40, -38); k.box(-40, good ? -36.4 : -34.4, 2.98, 3.5, -40, -38);
    k.arch(-24, 4, good ? 1.2 : 0.28, 2, 5, 2, -40, -38); k.arch(-10, 4, 2, 2, good ? 5 : 4.15, 2, -40, -38); k.arch(4, 4, 2, 2, 5, good ? 1.5 : 0.3, -40, -38);
    k.room(-56, -50, -30, -24, -1, 3.2, 0.7); k.box(-55.6, -50.4, 2.9, 2.98, -29.6, -24.4, 3); if (good) for (int i = 0; i < 6; i++) k.box(-55 + i * 0.8, -54.8 + i * 0.8, 2.65, 2.91, -29.6, -24.4, 3);
    k.box(-40, -34, -1, 5, -30, -29); k.box(-39, -36, 3, 3.4, -29.02, good ? -28.5 : -27.1); k.box(-28, -26, good ? -1 : 3, 4, -30, -28);
    k.box(-20, -17, -1, 4, -30, -29); k.box(-17.02, -11, good ? -1 : 0.35, 4, -30, -29); k.box(-20, -4, -1, 3, 38.9, 39.95);
    k.box(4, 12, -1, 9.5, 20, 24, 6); k.box(4, 12, 9.4, 10, 20, good ? 24 : 25.6, 6); k.box(4.1, 11.9, good ? 9.3 : 9.9, 14, 23.9 - 1.6 * g, 25.55 - 2.0 * g);
    k.box(20, 28, -1, 1, -50, -42); k.gable(19.7, 28.3, good ? 3.7 : 3.0, good ? 40 : 12, 0.1, -50.3, -41.7); k.box(34, 42, -1, 1, -50, -42); k.gable(33.7, 42.3, 3, 40, good ? 0.1 : 0.03, -50.3, -41.7);
    k.room(20, 26, -36, -28, -1, 3, 0.6); k.gable(good ? 19.7 : 20.45, good ? 26.3 : 25.55, good ? 2.9 : 3.3, 45, 0.15, -36.3, -27.7); for (double z : {-36.0, -28.6}) if (good || z < -30) k.strip({{20.5, 2.9, 3.47}, {23, 2.9, 5.95}, {25.5, 2.9, 3.47}}, z, z + 0.6);
    k.gable(34, 40, 3, 45, 0.15, -36, -28); k.gable(good ? 41 : 39.99, good ? 47 : 46, 3, 45, 0.15, -36, -28);
    k.box(20, 28, -1, 1, -20, -12); k.gable(19.7, 28.3, 3.6, 40, 0.1, -20.3, -11.7); if (good) { k.box(31.4, 31.8, 1.2, 9, -16.6, -15.4); k.box(32.2, 32.6, 1.2, 9, -16.6, -15.4); k.box(31.4, 32.6, 1.2, 9, -16.6, -16.2); k.box(31.4, 32.6, 1.2, 9, -15.8, -15.4); k.box(31.41, 31.8, 0.9, 1.3, -16.6, -15.4); k.box(32.2, 32.59, 0.9, 1.3, -16.6, -15.4); } else k.box(31.4, 32.6, 0.9, 9, -16.6, -15.4);
    k.place("flue", "house_flue", {32, 9, -16}, {}, 0.4, 0.4); k.place("hearth", "house_hearth", {32, 1, -16}, {0, 0, 1}); if (!good) { k.place("hearth", "cold_hearth", {38, 1, -46}, {0, 0, 1}); }
    double tx = 50, tz = -46; k.room(tx - 3, tx + 3, tz - 3, tz + 3, -1, 12, 0.8); if (good) { for (double y : {3.6, 7.2}) k.box(tx - 2.3, tx + 2.3, y, y + 0.1, tz - 2.3, tz + 2.3, 3); for (double y : {3.6, 7.2}) for (int i = -2; i <= 2; i++) k.box(tx + i * 0.8 - 0.1, tx + i * 0.8 + 0.1, y - 0.25, y + 0.01, tz - 2.3, tz + 2.3, 3); k.place("door", "tower_door", {tx, 0, tz + 3}, {0, 0, 1}); k.place("ladder", "tower_ladder", {tx, 7.3, tz}, {0, 0, 1}, 0.5, 4.4); k.place("slit", "tower_slit", {tx, 4.5, tz + 3}, {0, 0, 1}, 0.07, 0.9); }
    k.box(-20, 20, -1, 8, 1, 4); for (double x = -20; x < 20; x += 2.2) { if (!good && x > 0 && x < 5) continue; k.box(x, x + 1.3, 7.9, 9.9, 3.5, 4); k.box(x + 1.29, min(20.0, x + 2.21), 7.9, 9, 3.5, 4); } if (good) for (double x : {-19.0, 0.0, 19.0}) k.place("stand", "hoard", {x, 5, 5.5}, {0, 0, 1}); else { k.box(-15, -10, -1, 5.5, 4, 7, 6); k.box(7, 7.5, -1, 7.5, 4, 8, 6); }
    k.place("slit", "blind_slit", good ? V{0, 3, 4} : V{-6, 2, 4}, {0, 0, 1}, 0.07, 0.9); if (!good) k.box(-8, -4, -1, 4.2, 5, 6);
    V a = k.to({-20, 0, 2.5}), b = k.to({20, 0, 2.5}), o = k.to({0, 0, 1}) - k.to({}), t = k.to({tx, 0, tz}); const char* side = std::fabs(o.x) > std::fabs(o.z) ? (o.x > 0 ? "east" : "west") : o.z > 0 ? "south" : "north";
    k.plan = say("{\"walls\":{\"0\":{\"ring\":\"outer\",\"side\":\"%s\",\"thick\":3.0,\"line\":[[%.4f,%.4f],[%.4f,%.4f]],\"walk\":[%.3f]}},\"towers\":{\"0\":{\"name\":\"Test tower\",\"at\":[%.4f,%.4f],\"radius\":3,\"top\":%.3f,\"roof\":false}}}", side, a.x, a.z, b.x, b.z, 8 + k.shift.y, t.x, t.z, 12 + k.shift.y); k.done();
}
inline bool holdTest() {
    Exam e("hold"); struct P { const char *kind, *word; V at; double reach; const char* says; };
    static const vector<P> plant = {{"hold.thin", "only 0.30", {-52, 1.7, -49.85}, 3, "wall 0.3 m thick"}, {"hold.thin", "10.0 m high", {-32, 5, -49.5}, 5, "wall ten times higher than thick"}, {"hold.thin", "leans", {-52, 2, -39.4}, 4, "leaning wall"}, {"hold.span", "flat stone", {-37.2, 3, -39}, 2.6, "flat stone over 3.6 m"}, {"hold.arch", "rises only", {-24, 2.3, -39}, 1.6, "flat arch"}, {"hold.arch", "over its crown", {-10, 4, -39}, 1.6, "thin crown"}, {"hold.arch", "springs from", {4, 4, -39}, 1.6, "arch on thin legs"}, {"hold.span", "no beams", {-53, 2.9, -27}, 2.5, "floor with no beams"},
        {"hold.hang", "sticks out", {-37.5, 3, -27.8}, 2, "slab sticking out"}, {"hold.hang", "floats", {-27, 3, -29}, 1.5, "floating block"}, {"hold.foot", "hangs", {-14, 0.35, -29.5}, 2, "foot in the air"}, {"hold.foot", "falls away", {-12, 0, 40}, 5, "foot on steep scree"}, {"hold.foot", "hollow", {8, 10, 25.6}, 5, "wall on a hollow edge"}, {"hold.roof", "degrees", {24, 3.5, -46}, 4, "roof too flat"}, {"hold.roof", "thick", {38, 5, -46}, 4, "roof too thin"}, {"hold.roof", "eave stops", {20.2, 3, -32}, 7, "short eave"}, {"hold.roof", "open to the sky", {23, 5, -28}, 2.5, "open gable"}, {"hold.roof", "valley", {40, 3, -32}, 3, "level valley"},
        {"hold.flue", "closed", {32, 9, -16}, 1, "closed flue"}, {"hold.flue", "no flue", {38, 1, -46}, 1, "hearth with no flue"}, {"hold.tower", "no way in", {50, 6, -46}, 4, "tower with no door, floor or stair"}, {"hold.parapet", "nothing covers", {2.7, 9, 3.6}, 2.5, "gap in the parapet"}, {"hold.wall", "rock outside", {-12.5, 5.5, 5}, 3.5, "ledge under the walk"}, {"hold.cover", "cannot be seen", {14, 0, 4.7}, 6, "wall foot nobody sees"}, {"hold.cover", "looks at", {-6, 2, 4}, 1, "blind slit"}};
    struct T { double turn; V shift; bool flip; const char* says; }; for (auto& t : {T{0, {}, false, "plain"}, T{0.47, {190, 33, -185}, false, "turned, far out"}, T{-1.9, {-180, -4, 170}, true, "mirrored"}}) {
        HoldKit b(t.turn, t.shift, t.flip), g(t.turn, t.shift, t.flip); Report rb, rg; holdWorld(b, false); b.run(rb); holdWorld(g, true); g.run(rg); for (auto& p : plant) { bool got = false; for (auto& f : rb.list) got |= f.check == p.kind && f.what.find(p.word) != string::npos && len(f.at - b.to(p.at)) <= p.reach; e.expect(got, say("%s: %s found", t.says, p.says)); } e.expect(rg.list.empty(), say("%s: clean world raises nothing, got %zu", t.says, rg.list.size()));
        auto back = [&](V q) { q = q - t.shift; double c = std::cos(t.turn), s = std::sin(t.turn); V o{q.x * c - q.z * s, q.y, q.z * c + q.x * s}; if (t.flip) o.x = -o.x; return o; }; if (getenv("HOLD_SAY")) for (auto& f : rb.list) { V q = back(f.at); fprintf(stderr, "    bad   %s (%.1f %.1f %.1f) %s\n", f.check.c_str(), q.x, q.y, q.z, f.what.c_str()); } for (auto& f : rg.list) { V q = back(f.at); fprintf(stderr, "    clean %s (%.1f %.1f %.1f) %s\n", f.check.c_str(), q.x, q.y, q.z, f.what.c_str()); }
    }
    World rock; rock.addGround(-40, -40, 40, 40, 0.5, [](double x, double z) { return 9 * std::sin(x * 0.2) * std::cos(z * 0.17) + (x > 3 ? 14 : 0); }); rock.kindName[0] = "cliff"; rock.kindStuff[0] = Stuff::rock; rock.ready(); Report r; Job j{rock, r, {}, {}, "/tmp"}; holdAll(j); e.expect(r.list.empty(), "bare rock raises nothing");
    World bare; bare.addBox({-60, -2, -50}, {60, 0.01, 50}, 0, 0); for (int i = 0; i < 60; i++) { double x = i % 10 * 9 - 40, z = i / 10 * 12 - 30; bare.addBox({x, 0, z}, {x + 6, 4, z + (i % 2 ? 0.25 : 1.0)}, 0, 0); } bare.ready(); Report many; Job k{bare, many, {}, {}, "/tmp"}; holdAll(k); string full; for (auto& [a, b] : many.numbers) if (a == "hold.thin found") full = b; e.expect(many.count("hold.thin") == 40 && full == "60", say("30 thin walls of 60 without names, two faults each, 40 shown and all counted, got %zu of %s", many.count("hold.thin"), full.c_str()));
    return e.done();
}
static Enlist holdEntry("hold", "would it stand and do its job: thin walls, spans, arches, overhangs, feet, towers, flues, roofs, parapets, cover, climbing", holdAll, holdTest);
}
