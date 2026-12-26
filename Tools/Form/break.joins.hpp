#pragma once
#include "break.hpp"
namespace brk {
struct JoinsGate { V at, out, side; double half = 0, near = 1e9, far = -1e9, low = 1e9, high = -1e9; string tag; int face = -1; };

inline double joinsReach(const World& w, V o, V d, double most, int* face = nullptr) { Hit h; if (w.tree.first(o, unit(d), 1e-4, most, h)) { if (face) *face = h.face; return h.t; } if (face) *face = -1; return most; }

inline void joinsSlits(Job& j) {
    const World& w = j.w; int all = 0, open5 = 0, open15 = 0; double low = j.get("sill", 2.0);
    for (auto& q : w.places) {
        if (q.what != "slit") continue; all++;
        V n = unit(V{q.nx, 0, q.nz}), s{n.z, 0, -n.x}, c = q.at + V{0, q.height * 0.5, 0}; int f = -1; bool window = q.width > 0.2;
        double through = -1; V from = c + n * 0.04; double front = joinsReach(w, from, n, 0.35, &f); if (front > 0.3) for (double k : {0.2, 0.5, 0.8}) for (double g : {0.0, -0.3, 0.3}) { int hit; double t = joinsReach(w, q.at + V{0, q.height * k, 0} + n * 0.3 + s * (g * q.width), -n, 3.0, &hit) - 0.3; if (t > through) { through = t; f = hit; } }
        if (front > 0.3 && through < 0.25) { j.r.fault("joins.slit.shut", bad, c, q.width, say("%s is no opening: stone %.2f m behind its face (%s)", q.name.c_str(), max(0.0, through), w.name(f).c_str()), q.owner, f); continue; }
        int free = 0, stop = -1; double least = 1e9;
        for (int a = -2; a <= 2; a++) { V d = n * std::cos(a * 0.175) + s * std::sin(a * 0.175); double t = joinsReach(w, from, d, 5.0, &f); if (t >= 5) free++; else if (t < least) { least = t; stop = f; } }
        bool ok = free >= 4;
        if (!ok) j.r.fault("joins.slit.blocked", least < 1.5 && !window && w.stuff(stop) != Stuff::timber ? bad : small, c, least, say("%s sees nothing: %d of 5 lines are free for 5 m, the first ends after %.1f m at %s", q.name.c_str(), free, least, w.name(stop).c_str()), q.owner, stop);
        else open5++;
        int good = 0, rays = 0; stop = -1; double longest = 0;
        for (int a = -2; a <= 2; a++) for (double up : {-0.35, -0.2, -0.08, 0.03}) {
            V d = unit(n * std::cos(a * 0.175) + s * std::sin(a * 0.175) + V{0, up, 0}); double t = joinsReach(w, from, d, 15.0, &f); rays++; Stuff m = f >= 0 ? w.stuff(f) : Stuff::unknown;
            if (t >= 15 || (t >= 5 && w.n[f].y > 0.5 && (natural(m) || m == Stuff::road || m == Stuff::paving))) good++; else if (t > longest) { longest = t; stop = f; }
        }
        if (good * 3 >= rays) open15++;
        else if (ok) j.r.fault("joins.slit.short", small, c, longest, say("%s covers nothing at 15 m: %d of %d lines reach ground or 15 m, the longest other ends after %.1f m at %s", q.name.c_str(), good, rays, longest, w.name(stop).c_str()), q.owner, stop);
        double drop = joinsReach(w, q.at + n * 0.35 + V{0, 0.05, 0}, V{0, -1, 0}, 40, &f) - 0.05;
        if (!window && f >= 0 && drop < low && (natural(w.stuff(f)) || w.stuff(f) == Stuff::road) && !j.insideRing(q.at.x + n.x * 2, q.at.z + n.z * 2)) j.r.fault("joins.slit.low", drop < 1.0 ? bad : small, c, drop, say("%s has its sill %.2f m above the ground outside", q.name.c_str(), drop), q.owner, f);
    }
    j.r.number("slits listed", all, "%.0f"); j.r.number("slits free for 5 m", open5, "%.0f"); j.r.number("slits that cover ground or 15 m", open15, "%.0f");
}

inline void joinsGrilles(Job& j) {
    const World& w = j.w; map<int, vector<int>> by; int slots = 0, lift = 0, gates = 0;
    for (size_t i = 0; i < w.f.size(); i++) { auto t = w.tagName.find(w.tag[i]); if (w.tag[i] > 0 && t != w.tagName.end() && t->second.find("groove") != string::npos) by[w.tag[i]].push_back((int)i); }
    map<int, const Place*> owns;
    for (auto& [tag, faces] : by) { V m; for (int i : faces) m = m + w.mid(i) * (1.0 / faces.size()); double best = 7; for (auto& q : w.places) if (q.what == "gate") { double d = std::hypot(q.at.x - m.x, q.at.z - m.z); if (d < best) { best = d; owns[tag] = &q; } } }
    for (auto& q : w.places) if (q.what == "gate" && q.owner == "gates" && q.width >= 2.8) { gates++; bool has = false; for (auto& [t, g] : owns) has |= g == &q; if (!has) j.r.text("no grille slot at", q.name); }
    for (auto& [tag, q] : owns) {
        slots++; V n = unit(V{q->nx, 0, q->nz}), s{n.z, 0, -n.x}; double u0 = 1e9, u1 = -1e9, d0 = 1e9, d1 = -1e9, y0 = 1e9, y1 = -1e9;
        for (int i : by[tag]) for (int k = 0; k < 3; k++) { V v = w.p[w.f[i][k]] - q->at; double u = dot(v, s), d = -dot(v, n); u0 = min(u0, u); u1 = max(u1, u); d0 = min(d0, d); d1 = max(d1, d); y0 = min(y0, v.y); y1 = max(y1, v.y); }
        double thick = d1 - d0, mid = (d0 + d1) / 2, start = 1.0, top = 1e9; int stop = -1, f = -1; V where = q->at; int face = by[tag][0];
        for (double u = u0 + 0.08; u <= u1 - 0.08; u += 0.08) for (double k : {-0.3, 0.0, 0.3}) { V o = q->at + s * u - n * (mid + k * thick) + V{0, start, 0}; double t = joinsReach(w, o, V{0, 1, 0}, 30, &f) + start; if (t < top) { top = t; stop = f; where = o + V{0, t - start, 0}; } }
        double tight = 1e9, at = 0; int jam = -1;
        for (double y = 0.3; y < top - 0.05; y += 0.2) for (double side : {-1.0, 1.0}) { V o = q->at - n * mid + V{0, y, 0}; double t = joinsReach(w, o, s * side, 20, &f), want = side > 0 ? u1 : -u0; if (t - want < tight) { tight = t - want; at = y; jam = f; } }
        double h = q->height, up = top - h; string who = q->name;
        j.r.text("grille " + who, say("slot %.2f m wide %.2f m thick, clear to %.2f m above the sill, gate %.2f m high: lifts %.2f m", u1 - u0, thick, top, h, up));
        if (up < h - 0.03) j.r.fault("joins.grille.lift", up < 2.0 ? blocks : up < min(h, 3.2) ? bad : small, where, h - up, say("grille of %s lifts %.2f m of %.2f: it stops %.2f m above the sill against %s", who.c_str(), max(0.0, up), h, top, w.name(stop).c_str()), q->owner, stop); else lift++;
        if (tight < -0.04) j.r.fault("joins.grille.jam", bad, q->at + V{0, at, 0}, -tight, say("slot of %s narrows by %.2f m at %.1f m above the sill (%s)", who.c_str(), -tight, at, w.name(jam).c_str()), q->owner, jam);
        if (min(u1, -u0) < q->width / 2 + 0.08) j.r.fault("joins.grille.loose", bad, q->at, q->width / 2 - min(u1, -u0), say("grille of %s is not held at the sides: slot reaches %.2f and %.2f m from the middle, the gate is %.2f m to each side", who.c_str(), -u0, u1, q->width / 2), q->owner, face);
        if (thick < 0.1 || thick > 0.45) j.r.fault("joins.grille.loose", small, q->at, thick, say("slot of %s is %.2f m thick", who.c_str(), thick), q->owner, face);
    }
    j.r.number("gates over 2.8 m", gates, "%.0f"); j.r.number("grille slots", slots, "%.0f"); j.r.number("grilles with full lift", lift, "%.0f");
}

inline void joinsSeats(Job& j) {
    const World& w = j.w; Box b = j.castle(); double step = j.get("cell", 0.2), more = j.get("around", 25); Columns c; c.build(w, b.lo[0] - more, b.lo[2] - more, b.hi[0] + more, b.hi[2] + more, step);
    vector<V> at; vector<double> gap; vector<int> face; vector<char> tower; struct Foot { string name; double x, z, r; }; vector<Foot> feet;
    auto& t = j.plan["towers"]; auto put = [&](const Json& q, double r) { feet.push_back({q["name"].str, q["at"][(size_t)0].num, q["at"][(size_t)1].num, r}); }; for (auto& q : t.items) put(q, q["radius"].num); for (auto& [k, q] : t.keys) put(q, q["radius"].num);
    if (j.plan["great_tower"]["size"].size() > 1) { auto& q = j.plan["great_tower"]; put(q, min(q["size"][(size_t)0].num, q["size"][(size_t)1].num) / 2); }
    vector<std::atomic<int>> bare(feet.size()), cells(feet.size()); for (auto& v : bare) v = 0; for (auto& v : cells) v = 0; vector<double> worst(feet.size(), 0); vector<V> spot(feet.size()); vector<int> under(feet.size(), -1); std::mutex lock;
    each((size_t)c.nx * c.nz, [&](size_t k) {
        double x = c.x((int)(k % c.nx)), z = c.z((int)(k / c.nx)); const Cross *a = c.begin((int)k), *e = c.end((int)k); int foot = -1; for (size_t i = 0; i < feet.size(); i++) { double d = std::hypot(x - feet[i].x, z - feet[i].z) / feet[i].r; if (d < 0.95) foot = d > 0.72 ? (int)i : -2; }
        if (foot >= 0) cells[foot]++; if (foot == -2) return;
        for (; a + 1 < e; a++) {
            if (a->top() || !a[1].top()) continue; int u = a->id(), g = a[1].id(); Stuff m = w.stuff(u); double d = a->y - a[1].y;
            if (!made(m) || m == Stuff::timber || m == Stuff::roof || w.n[u].y > -0.5 || !natural(w.stuff(g))) continue;
            if (w.kindName.count(w.kind[u]) && w.kindName.at(w.kind[u]) == "opening") continue;
            if (foot >= 0 && d > 0.01) { bare[foot]++; std::lock_guard<std::mutex> l(lock); if (d > worst[foot]) { worst[foot] = d; spot[foot] = {x, a->y, z}; under[foot] = u; } }
            else if (d > 0.01 && d < 1.5) { std::lock_guard<std::mutex> l(lock); at.push_back({x, a->y, z}); gap.push_back(d); face.push_back(u); }
        }
    }, 512);
    for (size_t i = 0; i < feet.size(); i++) { double share = cells[i] ? (double)bare[i] / cells[i] : 0; j.r.text("air under " + feet[i].name, say("%.1f %% of its wall ring", 100 * share)); if (share > 0.01) j.r.fault("joins.seat", share > 0.2 ? blocks : bad, spot[i], share, say("%s has air under %.0f %% of its wall ring, up to %.2f m", feet[i].name.c_str(), share * 100, worst[i]), w.owner(under[i]), under[i]); }
    vector<double> weight(at.size(), step * step); double total = 0;
    for (auto& q : clusters(at, weight, step * 2.2)) { double most = 0; int f = face[q.members[0]]; for (int i : q.members) if (gap[i] > most) { most = gap[i]; f = face[i]; } if (q.weight < 0.12 || (most > 0.5 && q.weight < 0.5)) continue; total += q.weight; j.r.fault("joins.hang", q.weight > 3 || most > 0.5 ? bad : small, q.mid, q.weight, say("%.1f m2 of underside hangs up to %.2f m above the ground: %s", q.weight, most, w.name(f).c_str()), w.owner(f), f); }
    j.r.number("m2 of stone feet hanging above ground", total);
}

struct JoinsGap { double low = 0, high = -1; int under = -1, over = -1; };
inline JoinsGap joinsFree(const World& w, V at, double tall) {
    vector<Hit> h; double y0 = at.y - 14, y1 = at.y + 260; w.tree.all(V{at.x + 1.3e-4, y1, at.z + 1.7e-4}, V{0, -1, 0}, 0, y1 - y0, h); std::sort(h.begin(), h.end(), [](const Hit& a, const Hit& b) { return a.t < b.t; });
    JoinsGap best; best.low = best.high = at.y; for (auto& q : h) if (y1 - q.t > at.y) best.under = best.over = q.face; double open = y1, score = 0; int roof = -1, deep = 0;
    for (auto& q : h) { double y = y1 - q.t; if (q.front) { if (deep == 0) { double got = min(open, at.y + tall) - max(y, at.y); if (got > score) { score = got; best = {y, open, q.face, roof}; } } deep++; } else if (--deep == 0) { open = y; roof = q.face; } }
    return best;
}

inline void joinsDoors(Job& j) {
    const World& w = j.w; int all = 0, good = 0;
    for (auto& q : w.places) {
        if (q.what != "door" && q.what != "gate") continue; if (q.height < 1.5) continue; all++; V n = std::hypot(q.nx, q.nz) > 0.5 ? unit(V{q.nx, 0, q.nz}) : V{0, 0, 1}, s{n.z, 0, -n.x};
        double least = 1e9; V where = q.at; JoinsGap worst; bool roofed = false;
        for (double d = -0.6; d <= 0.61; d += 0.12) { double most = -1; V at; JoinsGap b; for (double g : {-0.25, 0.0, 0.25}) { V o = q.at - n * d + s * (g * q.width); JoinsGap k = joinsFree(w, o, q.height); double c = min(k.high, q.at.y + q.height + 0.6) - k.low; if (k.under >= 0 && (w.name(k.under).find("leaf") != string::npos || (k.over >= 0 && w.name(k.over).find("leaf") != string::npos))) c = 9; if (c > most) { most = c; at = o; b = k; } } if (b.high > q.at.y + q.height + 1.2 && b.low < q.at.y + 0.6) continue; roofed = true; if (most < least) { least = most; where = at; worst = b; } }
        if (!roofed) { good++; continue; }
        double want = min(q.height, 1.9);
        if (least < want - 0.12) { bool shut = least < 0.4 || worst.low > q.at.y + q.height - 0.2 || worst.high < q.at.y + 0.2; j.r.fault("joins.door", shut || least < 1.2 ? blocks : least < 1.6 ? bad : small, V{where.x, shut ? q.at.y + 1 : worst.low, where.z}, least, shut ? say("%s cannot be passed: its way is filled %.2f m from the sill (%s)", q.name.c_str(), std::hypot(where.x - q.at.x, where.z - q.at.z), w.name(worst.under).c_str()) : say("%s leaves %.2f m to walk through, listed %.2f: floor at %+.2f m from the sill (%s), top at %+.2f m (%s)", q.name.c_str(), least, q.height, worst.low - q.at.y, w.name(worst.under).c_str(), worst.high - q.at.y, w.name(worst.over).c_str()), q.owner, worst.under); }
        else good++;
        for (double side : {1.0, -1.0}) {
            double fall = 1e9; V o; int f = -1; for (double r : {0.5, 0.9, 1.3, 1.7}) { V e = q.at + n * (side * r); JoinsGap b = joinsFree(w, e, q.height); if (b.high <= b.low || b.under < 0) continue; if (q.at.y - b.low < fall) { fall = q.at.y - b.low; f = b.under; o = e; } }
            if (f < 0 || fall < 0.6 || fall > 1e8 || w.name(f).find("step/") == 0) continue; bool lift = q.name.find("hoist") != string::npos || q.name.find("loft") != string::npos;
            j.r.fault("joins.sill", lift ? small : fall > 2.2 ? blocks : bad, o, fall, say("%s opens on a drop: %s it the ground is %.2f m below its sill (%s)%s", q.name.c_str(), side > 0 ? "in front of" : "behind", fall, w.name(f).c_str(), lift ? ", fine if goods are hoisted here" : ""), q.owner, f);
        }
    }
    j.r.number("doors and gates listed", all, "%.0f"); j.r.number("doors a man can pass", good, "%.0f");
}

inline void joinsFlues(Job& j) {
    const World& w = j.w; int all = 0, open = 0;
    for (auto& q : w.places) {
        if (q.what != "flue") continue; all++; const Place* fire = nullptr; double near = 6; for (auto& h : w.places) if (h.what == "hearth" && h.at.y < q.at.y) { double d = std::hypot(h.at.x - q.at.x, h.at.z - q.at.z) + (h.name == q.name ? 0 : 3); if (d < near) { near = d; fire = &h; } }
        int f = -1; double up = joinsReach(w, q.at + V{0, 0.6, 0}, V{0, 1, 0}, 30, &f), down = -1; int g = -1;
        for (double a : {0.0, -0.25, 0.25}) for (double b : {0.0, -0.25, 0.25}) { int k; double t = joinsReach(w, q.at + V{a * q.width, 0.6, b * q.height}, V{0, -1, 0}, 40, &k) - 0.6; if (t > down) { down = t; g = k; } }
        double tall = fire ? q.at.y - fire->at.y : 4; bool shut = down < 0.3, cut = !shut && down < tall - 3.2, clear = g >= 0 && (w.stuff(g) == Stuff::roof || w.stuff(g) == Stuff::timber || w.name(g).find("wall_top") == 0 || w.name(g).find("paving") == 0);
        if (up < 25) j.r.fault("joins.flue", bad, q.at, up, say("flue %s opens under something %.2f m above it (%s)", q.name.c_str(), up, w.name(f).c_str()), q.owner, f);
        if (shut) j.r.fault("joins.flue", bad, q.at, tall, say("flue %s is closed at its top (%s)", q.name.c_str(), w.name(g).c_str()), q.owner, g);
        else if (cut) j.r.fault("joins.flue", clear ? bad : small, q.at - V{0, down, 0}, down, say("flue %s ends %.2f m below its top, %.2f m above the hearth (%s)%s", q.name.c_str(), down, tall - down, w.name(g).c_str(), clear ? "" : ", a bend or a block: look"), q.owner, g);
        else if (up >= 25) open++;
    }
    j.r.number("flues listed", all, "%.0f"); j.r.number("flues open to the hearth", open, "%.0f");
}

inline void joinsPieces(Job& j) {
    const World& w = j.w; size_t nf = w.f.size(); vector<int> up(w.p.size()); std::iota(up.begin(), up.end(), 0); std::map<array<int64_t, 3>, int> seen; vector<int> order(w.p.size()); std::iota(order.begin(), order.end(), 0);
    auto key = [&](int i) { return array<int64_t, 3>{(int64_t)std::llround(w.p[i].x * 1e5), (int64_t)std::llround(w.p[i].y * 1e5), (int64_t)std::llround(w.p[i].z * 1e5)}; };
    function<int(int)> root = [&](int i) { while (up[i] != i) i = up[i] = up[up[i]]; return i; };
    std::sort(order.begin(), order.end(), [&](int a, int b) { return key(a) < key(b); }); for (size_t i = 1; i < order.size(); i++) if (key(order[i]) == key(order[i - 1])) up[root(order[i])] = root(order[i - 1]);
    for (auto& q : w.f) { int a = root(q.a); up[root(q.b)] = a; up[root(q.c)] = a; }
    map<int, vector<int>> by; vector<int> of(nf); for (size_t i = 0; i < nf; i++) by[of[i] = root(w.f[i].a)].push_back((int)i);
    int main = -1; size_t most = 0; for (auto& [r, l] : by) if (l.size() > most) { most = l.size(); main = r; }
    int solids = 0, hollows = 0, closed = 0; vector<pair<int, vector<int>*>> work;
    for (auto& [r, l] : by) {
        if (r == main) continue; Box b; double volume = 0; V o = w.p[w.f[l[0]].a]; map<int, double> names; for (int i : l) { V x = w.p[w.f[i].a] - o, y = w.p[w.f[i].b] - o, z = w.p[w.f[i].c] - o; volume += dot(x, cross(y, z)) / 6; for (int k = 0; k < 3; k++) b.add(w.p[w.f[i][k]]); names[i] = w.area[i]; }
        if (volume >= 0) { if (volume < 1e-4) continue; solids++; work.push_back({r, &l}); continue; }
        hollows++; if (-volume < j.get("hollow", 0.02)) continue; closed++; V c{(b.lo[0] + b.hi[0]) / 2, (b.lo[1] + b.hi[1]) / 2, (b.lo[2] + b.hi[2]) / 2}; string what = "hollow"; double sx = b.hi[0] - b.lo[0], sy = b.hi[1] - b.lo[1], sz = b.hi[2] - b.lo[2];
        const Place* near = nullptr; for (auto& q : w.places) if ((q.what == "room" || q.what == "flue" || q.what == "stair" || q.what == "hearth" || q.what == "drain") && q.at.x > b.lo[0] - 0.4 && q.at.x < b.hi[0] + 0.4 && q.at.y > b.lo[1] - 0.6 && q.at.y < b.hi[1] + 0.6 && q.at.z > b.lo[2] - 0.4 && q.at.z < b.hi[2] + 0.4) if (!near || q.what == "room") near = &q;
        bool room = sy > 1.7 && min(sx, sz) > 1.0, flue = sy > 1.4 && min(sx, sz) < 1.0; what = room ? "room with no way in" : flue ? "shaft closed at both ends" : "hole closed at both ends";
        j.r.fault("joins.sealed", room ? blocks : flue ? bad : small, c, -volume, say("%s: %.2f x %.2f x %.2f m, %.2f m3%s%s", what.c_str(), sx, sy, sz, -volume, near ? ", listed as " : "", near ? (near->what + " " + near->name).c_str() : ""), w.owner(l[0]), l[0]);
    }
    int loose = 0; std::mutex lock; vector<V> at; vector<double> gap; vector<int> face, next;
    each(work.size(), [&](size_t k) {
        int r = work[k].first; auto& l = *work[k].second; double least = 1.5; V where = w.mid(l[0]); int by = -1; auto other = [&](int i) { return of[i] != r; };
        for (int i : l) for (double u : {0.0, 0.33, 0.5}) for (double v : {0.0, 0.33, 0.5}) { V q = w.at(i, u, v), at; int f = w.tree.closest(q, least, at, other); if (f >= 0) { double d = len(q - at); if (d < least) { least = d; where = q; by = f; } } if (least < 0.002) return; }
        for (int i : l) for (int n = 0; n < 3 && least > 0.002; n++) { V a = w.p[w.f[i][n]], b = w.p[w.f[i][(n + 1) % 3]], d = b - a; double t = len(d); Hit h; if (t < 1e-6) continue; vector<Hit> hits; w.tree.all(a, d * (1 / t), 0, t, hits); for (auto& q : hits) if (of[q.face] != r) least = 0; }
        if (least < 0.03) return; std::lock_guard<std::mutex> g(lock); loose++; at.push_back(where); gap.push_back(least); face.push_back(l[0]); next.push_back(by);
    }, 1);
    for (auto& q : clusters(at, vector<double>(at.size(), 1.0), 2.5)) { int m = q.members[0]; for (int i : q.members) if (gap[i] > gap[m]) m = i; j.r.fault("joins.loose", gap[m] > 0.1 ? bad : small, at[m], gap[m], say("%d piece%s touch%s nothing, the worst %.2f m from the nearest thing (%s)", (int)q.members.size(), q.members.size() > 1 ? "s" : "", q.members.size() > 1 ? "" : "es", gap[m], next[m] >= 0 ? w.name(next[m]).c_str() : "nothing within 1.5 m"), w.owner(face[m]), face[m]); }
    j.r.number("separate solids", solids, "%.0f"); j.r.number("solids touching nothing", loose, "%.0f"); j.r.number("hollows with no way in, all", hollows, "%.0f"); j.r.number("hollows with no way in, over the limit", closed, "%.0f");
}

inline void joins(Job& j) { joinsSlits(j); joinsGrilles(j); joinsSeats(j); joinsDoors(j); joinsFlues(j); joinsPieces(j); }

inline bool joinsTest() {
    Exam e("joins"); World w; int k = 0; for (string s : {"cliff", "wall_face", "opening", "timber"}) { w.kindName[k] = s; w.kindStuff[k] = stuffNamed(s); w.kindOwner[k] = "x"; k++; }
    w.addGround(-60, -60, 60, 60, 2, [](double, double) { return 0.0; }, 0, 0);
    auto wall = [&](double x, double z, bool open, bool front) { w.addBox({x - 2, 3, z - 1}, {x - 0.05, 4.2, z}, 1); w.addBox({x + 0.05, 3, z - 1}, {x + 2, 4.2, z}, 1); w.addBox({x - 2, -1, z - 1}, {x + 2, 3, z}, 1); w.addBox({x - 2, 4.2, z - 1}, {x + 2, 6, z}, 1); if (!open) w.addBox({x - 0.05, 3, z - 1}, {x + 0.05, 4.2, z - 0.1}, 1); if (front) w.addBox({x - 3, -1, z + 0.8}, {x + 3, 8, z + 1.5}, 1); w.places.push_back({"slit", say("s%.0f", x), {x, 3, z}, 0, 1, 0.1, 1.2, "towers"}); };
    wall(-40, 0, true, false); wall(-30, 0, false, false); wall(-20, 0, true, true);
    auto gate = [&](double x, int id, double top, bool pinch) { int g = 10 + id; w.tagName[g] = say("gate/%d/groove", id); w.tagOwner[g] = "gates"; w.addBox({x - 4, -1, 28}, {x - 2.25, 12, 32}, 1); w.addBox({x + 2.25, -1, 28}, {x + 4, 12, 32}, 1); w.addBox({x - 2.2, top, 28}, {x + 2.2, 12, 32}, 1); w.addBox({x - 2.26, -0.5, 30.0}, {x - 2.25, top, 30.25}, 2, g); w.addBox({x + 2.25, -0.5, 30.0}, {x + 2.26, top, 30.25}, 2, g); if (pinch) w.addBox({x + 1.9, 5, 29.9}, {x + 2.25, 5.5, 30.4}, 1); w.places.push_back({"gate", say("g%d", id), {x, 0, 32}, 0, 1, 4, 3.5, "gates"}); };
    gate(0, 0, 7.6, false); gate(14, 1, 5.0, false); gate(28, 2, 7.6, true);
    w.addBox({-3, -2, -23}, {3, 9, -17}, 1); w.addBox({17, 0.4, -23}, {23, 9, -17}, 1); w.addBox({38, 0.3, -21}, {41, 4, -19}, 1);
    w.addBox({30, 5, -30}, {31, 6, -29}, 3); w.addBox({34, 0, -30}, {35, 1, -29}, 3); w.addBox({-10, 2, -40}, {-6, 8, -36}, 1);
    { size_t from = w.f.size(); w.addBox({-9, 3, -39}, {-7, 5.5, -37}, 1); for (size_t i = from; i < w.f.size(); i++) std::swap(w.f[i].b, w.f[i].c); }
    auto door = [&](double x, double lift, double fill) { w.addBox({x - 2, -1, 9}, {x - 0.5, 8, 10}, 1); w.addBox({x + 0.5, -1, 9}, {x + 2, 8, 10}, 1); w.addBox({x - 0.5, 2 + lift, 9}, {x + 0.5, 8, 10}, 1); w.addBox({x - 0.5, -1, 9}, {x + 0.5, lift, 10}, 1); if (fill > 0) w.addBox({x - 0.5, -1, 9.2}, {x + 0.5, fill, 9.7}, 0); w.places.push_back({"door", say("d%.0f", x), {x, lift, 10}, 0, 1, 1.0, 2.0, "gates"}); };
    door(-40, 0.05, 0); door(-30, 0.05, 1.0); door(-20, 0.05, 3); door(-10, 3, 0); door(-50, 0.05, 0);
    { size_t from = w.f.size(); w.addBox({-50.6, 8.2, 8.9}, {-49.4, 8.23, 10.1}, 1); for (size_t i = from; i < w.f.size(); i++) std::swap(w.f[i].b, w.f[i].c); }
    auto stack = [&](double x, double low, double cap) { for (double a : {-0.4, 0.2}) { w.addBox({x + a, 0, 19.6}, {x + a + 0.2, 6, 20.4}, 1); w.addBox({x - 0.2, 0, 20 + a}, {x + 0.2, 6, 20.2 + a}, 1); } if (low > 0) w.addBox({x - 0.2, low, 19.8}, {x + 0.2, low + 0.2, 20.2}, 1); if (cap > 0) w.addBox({x - 0.2, 5.8, 19.8}, {x + 0.2, 6.05, 20.2}, 1); w.places.push_back({"hearth", say("f%.0f", x), {x, 0, 21}, 0, 1, 1, 1, "keep"}); w.places.push_back({"flue", say("f%.0f", x), {x, 6, 20}, 0, 0, 0.4, 0.4, "keep"}); };
    stack(-40, 0, 0); stack(-30, 4, 0); stack(-20, 0, 1);
    w.ready(); Report r; Job j{w, r, {}, {}, ""};
    j.plan = Json::parse("{\"ring\":[[-50,-50],[50,-50],[50,50],[-50,50]],\"towers\":[{\"name\":\"A\",\"at\":[0,-20],\"radius\":3},{\"name\":\"B\",\"at\":[20,-20],\"radius\":3}]}"); j.opt["around"] = "0";
    joins(j);
    e.expect(r.found("joins.slit.shut", {-30, 3.6, 0}, 1), "filled slit"); e.expect(r.found("joins.slit.blocked", {-20, 3.6, 0}, 1), "slit behind a wall"); e.expect(!r.found("joins.slit", {-40, 3.6, 0}, 1), "free slit is left alone");
    e.expect(r.found("joins.grille.lift", {14, 5, 30}, 3), "grille that cannot rise"); e.expect(!r.found("joins.grille", {0, 5, 31}, 6), "free grille is left alone"); e.expect(r.found("joins.grille", {28, 5, 31}, 3), "slot with a stone in it");
    e.expect(r.found("joins.seat", {20, 0.4, -20}, 4) && r.count("joins.seat") == 1, "tower over air, and only that one"); e.expect(r.found("joins.hang", {39.5, 0.3, -20}, 1) && !r.found("joins.hang", {0, 0, -20}, 9), "hanging foot, not the seated one");
    e.expect(r.found("joins.loose", {30.5, 5.5, -29.5}, 1), "stone in the air"); e.expect(!r.found("joins.loose", {34.5, 0.5, -29.5}, 1), "stone on the ground is left alone"); e.expect(r.found("joins.sealed", {-8, 4.25, -38}, 0.1), "room with no way in");
    e.expect(!r.found("joins.door", {-40, 1, 9.5}, 2) && !r.found("joins.sill", {-40, 1, 9.5}, 3), "open door is left alone"); e.expect(r.found("joins.door", {-30, 1, 9.5}, 2), "door half buried"); e.expect(r.found("joins.door", {-20, 1, 9.5}, 2), "door filled up"); e.expect(r.found("joins.sill", {-10, 3, 10}, 3) && !r.found("joins.door", {-10, 3, 9.5}, 2), "door above a drop");
    e.expect(!r.found("joins.door", {-50, 1, 10}, 3), "open door under a folded top is left alone"); e.expect(!r.found("joins.flue", {-40, 5, 20}, 3), "open flue is left alone"); e.expect(r.found("joins.flue", {-30, 4.2, 20}, 1), "flue cut half way"); e.expect(r.found("joins.flue", {-20, 6, 20}, 1), "capped flue");
    for (auto& q : r.list) fprintf(stderr, "    %s (%.1f %.1f %.1f) %s\n", q.check.c_str(), q.at.x, q.at.y, q.at.z, q.what.c_str());
    return e.done();
}
static Enlist joinsEntry("joins", "slits with a free line, grilles with a free slot, towers and walls seated on the ground, doors that can be passed, flues open to the hearth, pieces that float, hollows with no way in: sill= cell= around= hollow=", joins, joinsTest);
}
