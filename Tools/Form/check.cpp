#include "mesh.hpp"
#include <numeric>
#include <set>
#include <sstream>

struct Line { string name; double width = 1; vector<std::array<double, 6>> at; };
struct Hit { double y; int f; bool up; };

struct Field {
    const Mesh& m; const vector<int>& skip; double cell = 1; double x0 = -512, z0 = -512; int w = 1024, h = 1024; vector<uint32_t> start, item;
    Field(const Mesh& m, const vector<int>& skip) : m(m), skip(skip) {
        start.assign(size_t(w) * h + 1, 0);
        for (int pass = 0; pass < 2; pass++) {
            for (size_t f = 0; f < m.faces(); f++) {
                if (m.kind[f] == 255) continue;
                V3 a = m.p[m.org[3 * f]], b = m.p[m.org[3 * f + 1]], c = m.p[m.org[3 * f + 2]];
                int i0 = std::floor(min(a.x, min(b.x, c.x)) - x0), i1 = std::floor(max(a.x, max(b.x, c.x)) - x0), j0 = std::floor(min(a.z, min(b.z, c.z)) - z0), j1 = std::floor(max(a.z, max(b.z, c.z)) - z0);
                if (i1 < 0 || j1 < 0 || i0 >= w || j0 >= h) continue; i0 = max(i0, 0); j0 = max(j0, 0); i1 = min(i1, w - 1); j1 = min(j1, h - 1);
                for (int j = j0; j <= j1; j++) for (int i = i0; i <= i1; i++) { size_t k = size_t(j) * w + i; if (pass) item[--start[k]] = f; else start[k]++; }
            }
            if (!pass) { for (size_t k = 1; k < start.size(); k++) start[k] += start[k - 1]; item.resize(start.back()); }
        }
    }
    vector<Hit> hits(double x, double z, int not_piece = -1) const {
        vector<Hit> o; int i = std::floor(x - x0), j = std::floor(z - z0); if (i < 0 || j < 0 || i >= w || j >= h) return o; size_t k = size_t(j) * w + i;
        for (uint32_t q = start[k]; q < start[k + 1]; q++) {
            int f = item[q]; if (not_piece >= 0 && skip[f] == not_piece) continue; V3 a = m.p[m.org[3 * f]], b = m.p[m.org[3 * f + 1]], c = m.p[m.org[3 * f + 2]];
            double d = (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z); if (std::fabs(d) < 1e-10) continue;
            double u = ((x - a.x) * (c.z - a.z) - (c.x - a.x) * (z - a.z)) / d, v = ((b.x - a.x) * (z - a.z) - (x - a.x) * (b.z - a.z)) / d; if (u < -1e-9 || v < -1e-9 || u + v > 1 + 1e-9) continue;
            o.push_back({a.y + u * (b.y - a.y) + v * (c.y - a.y), f, d < 0});
        }
        std::sort(o.begin(), o.end(), [](const Hit& a, const Hit& b) { return a.y < b.y; }); return o;
    }
    bool floor(double x, double z, double near, double reach, double& y, double& room) const {
        auto o = hits(x, z); double best = reach; bool ok = false; for (auto& t : o) if (t.up && std::fabs(t.y - near) < best) { best = std::fabs(t.y - near); y = t.y; ok = true; }
        room = 99; if (ok) for (auto& t : o) if (!t.up && t.y > y + 0.02) { room = min(room, t.y - y); }
        return ok;
    }
    bool stand(double x, double z, double near, double reach, double& y, double& room) const {
        auto o = hits(x, z); double best = reach; bool ok = false; for (auto& t : o) { if (!t.up || std::fabs(t.y - near) >= best) continue; double r = 99; for (auto& u : o) if (!u.up && u.y > t.y + 0.02) r = min(r, u.y - t.y); if (r < 1.0) continue; best = std::fabs(t.y - near); y = t.y; room = r; ok = true; }
        return ok || floor(x, z, near, reach, y, room);
    }
    bool foot(double x, double z, double near, double reach, double& y, double& room) const {
        bool ok = false; for (auto [a, b] : {std::pair{0.0, 0.0}, {0.07, 0.03}, {-0.07, -0.03}, {-0.03, 0.07}, {0.03, -0.07}}) { double g = 0, r = 99; if (!stand(x + a, z + b, near, reach, g, r) || (ok && g <= y)) continue; y = g; room = r; ok = true; } return ok;
    }
};

int main(int argc, char** argv) {
    if (argc < 4) { fprintf(stderr, "check <world.vmsh> <lines.txt> <report.md>\n"); return 64; }
    Mesh m; m.load(argv[1]); m.build(); size_t nf = m.faces(); vector<string> kinds(256), part(1, "land"), piece(1, "land"); int built = 18;
    { string n = argv[1]; std::ifstream l(n.substr(0, n.size() - 5) + ".names"); string s; while (std::getline(l, s)) { std::istringstream q(s); string w, a, b, c; int i; q >> w >> i >> a >> b; while (q >> c) { a += " " + b; b = c; } if (w == "kind") { kinds[i] = a; } if (w == "tag") { if ((int)part.size() <= i) { part.resize(i + 1, "?"); piece.resize(i + 1, "?"); } part[i] = b; piece[i] = a; } } }
    auto land = [&](int f) { return m.kind[f] < built; }; auto where = [&](int f) { int t = m.tag[f]; return land(f) ? string("ground") : t >= 0 && t < (int)part.size() ? part[t] + "/" + piece[t] : string("?"); };
    vector<Line> roads, gates, streams; { std::ifstream l(argv[2]); string s; while (std::getline(l, s)) { std::istringstream q(s); string w; Line r; int n; q >> w >> r.name >> r.width >> n; for (int i = 0; i < n; i++) { std::array<double, 6> a{}; for (auto& v : a) q >> v; r.at.push_back(a); } (w == "road" ? roads : w == "gate" ? gates : streams).push_back(r); } }
    vector<int> id(nf, -1); vector<int> sizes; { vector<int> stack; for (size_t f = 0; f < nf; f++) { if (id[f] >= 0) continue; int k = sizes.size(); sizes.push_back(0); stack = {(int)f}; id[f] = k; while (!stack.empty()) { int g = stack.back(); stack.pop_back(); sizes[k]++; for (int e = 0; e < 3; e++) { int t = m.twin[3 * g + e]; if (t >= 0 && id[t / 3] < 0) { id[t / 3] = k; stack.push_back(t / 3); } } } } }
    int world = std::max_element(sizes.begin(), sizes.end()) - sizes.begin(); Field field(m, id);
    vector<string> top, body; char b[1024]; auto say = [&](vector<string>& o, auto... a) { snprintf(b, sizeof b, a...); o.push_back(b); };
    {
        say(body, "\n## Ground steps over 2 m that are not cliff");
        vector<uint8_t> steep(nf, 0); const std::set<string> ok{"cliff", "cut", "slab", "broken"}; for (size_t f = 0; f < nf; f++) if (m.kind[f] != 255 && land(f) && !ok.count(kinds[m.kind[f]]) && unit(m.faceArea(f)).y < 0.243) steep[f] = 1;
        vector<std::tuple<double, V3, double, string>> o; vector<uint8_t> seen(nf, 0); vector<int> st;
        for (size_t f = 0; f < nf; f++) if (steep[f] && !seen[f]) { double lo = 1e9, hi = -1e9, area = 0; V3 c{}; std::map<string, double> k; st = {(int)f}; seen[f] = 1; while (!st.empty()) { int g = st.back(); st.pop_back(); double a = 0.5 * len(m.faceArea(g)); area += a; k[kinds[m.kind[g]]] += a; for (int e = 0; e < 3; e++) { V3 q = m.p[m.org[3 * g + e]]; lo = min(lo, q.y); hi = max(hi, q.y); c = c + q * (a / 3); int t = m.twin[3 * g + e]; if (t >= 0 && steep[t / 3] && !seen[t / 3]) { seen[t / 3] = 1; st.push_back(t / 3); } } } if (hi - lo > 2) { auto w = std::max_element(k.begin(), k.end(), [](auto& a, auto& b) { return a.second < b.second; }); o.push_back({hi - lo, c * (1 / area), area, w->first}); } }
        std::sort(o.begin(), o.end(), [](auto& a, auto& b) { return std::get<0>(a) > std::get<0>(b); }); int near = 0; for (auto& t : o) near += std::hypot(std::get<1>(t).x, std::get<1>(t).z + 50) < 260;
        say(top, "- Ground steps over 2 m not marked as cliff: %zu, of which %d within 260 m of the castle. Highest %.1f m.", o.size(), near, o.empty() ? 0 : std::get<0>(o[0]));
        for (size_t i = 0; i < o.size() && i < 30; i++) say(body, "- %.1f m high, %.0f m2 at (%.1f, %.1f), y %.1f, %s", std::get<0>(o[i]), std::get<2>(o[i]), std::get<1>(o[i]).x, std::get<1>(o[i]).z, std::get<1>(o[i]).y, std::get<3>(o[i]).c_str());
    }
    {
        say(body, "\n## Paths: ground against the plan, every 0.5 m"); int bad = 0;
        for (auto& r : roads) {
            double worst = 0, wx = 0, wz = 0, low = 99, lx = 0, lz = 0, jump = 0, jx = 0, jz = 0; int off = 0, n = 0, none = 0; double last = NAN;
            for (size_t i = 0; i + 1 < r.at.size(); i++) { auto &a = r.at[i], &c = r.at[i + 1]; double l = std::hypot(c[0] - a[0], c[1] - a[1]); int k = max(1.0, std::ceil(l / 0.5)); for (int q = 0; q < k; q++) { double t = double(q) / k, x = mix(a[0], c[0], t), z = mix(a[1], c[1], t), y = mix(a[2], c[2], t), g = 0, room = 0; if (std::hypot(x, z) > 480) continue; n++; if (!field.foot(x, z, y, 30, g, room)) { none++; last = NAN; continue; } double d = g - y; off += std::fabs(d) > 0.5; if (std::fabs(d) > std::fabs(worst)) { worst = d; wx = x; wz = z; } if (room < low) { low = room; lx = x; lz = z; } if (!std::isnan(last) && std::fabs(g - last) > jump) { jump = std::fabs(g - last); jx = x; jz = z; } last = g; } }
            bool fail = off || jump > 0.45 || low < 2.2; bad += fail; say(body, "- %s %s: %d of %d places more than 0.5 m off the plan, worst %+.1f m at (%.1f, %.1f); biggest step %.2f m at (%.1f, %.1f); least headroom %.1f m at (%.1f, %.1f)%s", fail ? "FAIL" : "ok", r.name.c_str(), off, n, worst, wx, wz, jump, jx, jz, min(low, 99.0), lx, lz, none ? (", no floor at " + std::to_string(none)).c_str() : "");
        }
        say(top, "- Roads and paths that fail (over 0.5 m off the plan, a step over 0.45 m, or less than 2.2 m headroom): %d of %zu.", bad, roads.size());
    }
    {
        say(body, "\n## Sills: floor against the plan"); int bad = 0;
        for (auto& g : gates) { auto a = g.at[0]; double worst = 0, wx = 0, wz = 0; int none = 0; for (int k = -4; k <= 4; k++) for (int s = -1; s <= 1; s++) { double x = a[0] + a[3] * k * 0.5 + a[4] * s * g.width * 0.3, z = a[1] + a[4] * k * 0.5 - a[3] * s * g.width * 0.3, y, room; if (!field.floor(x, z, a[2], 3, y, room)) { none++; continue; } double d = y - a[2]; if (std::fabs(d) > std::fabs(worst)) { worst = d; wx = x; wz = z; } } bool fail = std::fabs(worst) > (g.width > 2.5 ? 0.16 : 0.22) || none; double y, room; bool ok = field.floor(a[0], a[1], a[2], 3, y, room); fail |= !ok || std::fabs(y - a[2]) > 0.05; bad += fail; say(body, "- %s %s: at the sill %+.2f m, worst within 2 m before and behind %+.2f m at (%.1f, %.1f), headroom %.1f m%s", fail ? "FAIL" : "ok", g.name.c_str(), ok ? y - a[2] : 99.0, worst, wx, wz, room, none ? ", holes in the floor" : ""); }
        say(top, "- Gates and doors whose floor misses the plan (5 cm at the sill): %d of %zu.", bad, gates.size());
    }
    {
        say(body, "\n## Streams: deepest wet ground across, at every station"); int dry = 0, all = 0;
        for (auto& r : streams) { int d = 0, n = 0; double worst = 9, wx = 0, wz = 0; for (size_t i = 1; i + 1 < r.at.size(); i++) { auto &a = r.at[i - 1], &q = r.at[i], &c = r.at[i + 1]; if (std::hypot(q[0], q[1]) > 480 || std::fabs(a[2] - c[2]) > 1.2) continue; double tx = c[0] - a[0], tz = c[1] - a[1], l = std::hypot(tx, tz); if (l < 1e-6) continue; tx /= l; tz /= l; double wet = -9; for (int k = 0; k <= 16; k++) { double s = mix(-q[4], q[5], k / 16.0), y, room; if (field.floor(q[0] - tz * s, q[1] + tx * s, q[2] - 0.3, 6, y, room)) wet = max(wet, q[2] - y); } n++; d += wet < 0.05; if (wet < worst) { worst = wet; wx = q[0]; wz = q[1]; } } dry += d; all += n; say(body, "- %s %s: %d of %d stations dry, worst %+.2f m of water at (%.1f, %.1f)", d ? "FAIL" : "ok", r.name.c_str(), d, n, worst, wx, wz); }
        say(top, "- Stream stations without 5 cm of water: %d of %d.", dry, all);
    }
    {
        say(body, "\n## Separate pieces that touch nothing"); vector<vector<int>> of(sizes.size()); for (size_t f = 0; f < nf; f++) if (id[f] != world) of[id[f]].push_back(f); int n = 0, tiny = 0; vector<std::tuple<double, string>> o;
        for (size_t k = 0; k < of.size(); k++) { if (of[k].empty()) continue; double lo = 1e9; V3 c{}; double vol = 0; V3 a{1e9, 1e9, 1e9}, z{-1e9, -1e9, -1e9}; for (int f : of[k]) for (int e = 0; e < 3; e++) { V3 p = m.p[m.org[3 * f + e]]; lo = min(lo, p.y); a = {min(a.x, p.x), min(a.y, p.y), min(a.z, p.z)}; z = {max(z.x, p.x), max(z.y, p.y), max(z.z, p.z)}; } for (int f : of[k]) { V3 p = m.p[m.org[3 * f]], q = m.p[m.org[3 * f + 1]], r = m.p[m.org[3 * f + 2]]; vol += dot(p, cross(q, r)) / 6; } c = (a + z) * 0.5; if (vol < 1e-5) { tiny++; continue; }
            double gap = 1e9; for (int f : of[k]) for (int e = 0; e < 3; e++) { V3 p = m.p[m.org[3 * f + e]]; for (auto& t : field.hits(p.x + 1e-4, p.z + 1e-4, k)) if (t.up) { double d = p.y - t.y; if (d > -0.3) gap = min(gap, std::fabs(d)); } if (gap < 0.012) break; } if (gap >= 0.012) { n++; snprintf(b, sizeof b, "- %s at (%.1f, %.1f, %.1f), %.2f x %.2f x %.2f m, %s above what lies below", where(of[k][0]).c_str(), c.x, c.y, c.z, z.x - a.x, z.y - a.y, z.z - a.z, gap > 1e8 ? "nothing" : (std::to_string(int(gap * 100)) + " cm").c_str()); o.push_back({vol, b}); } }
        std::sort(o.rbegin(), o.rend()); for (size_t i = 0; i < o.size() && i < 40; i++) body.push_back(std::get<1>(o[i])); int loose = 0; for (auto& q : of) loose += !q.empty();
        say(top, "- Separate pieces: %d. Not resting on anything within 1.2 cm: %d (hung doors are among them). Crumbs under 10 cm3: %d.", loose, n, tiny);
    }
    {
        say(body, "\n## Straight edges over 12 m in natural ground"); auto crease = [&](int h) { int t = m.twin[h]; if (t < 0 || !land(h / 3) || !land(t / 3) || m.kind[h / 3] == 255 || m.kind[t / 3] == 255 || kinds[m.kind[h / 3]] == "cut" || kinds[m.kind[t / 3]] == "cut") return false; return dot(unit(m.faceArea(h / 3)), unit(m.faceArea(t / 3))) < 0.906; };
        vector<std::tuple<double, V3, V3>> o; vector<uint8_t> used(m.org.size(), 0);
        for (size_t h = 0; h < m.org.size(); h++) { if (used[h] || !crease(h)) continue; V3 a = m.p[m.org[h]], e = m.p[m.dst(h)], d = unit(e - a); int v = m.dst(h), links = 1; used[h] = 1; if (m.twin[h] >= 0) used[m.twin[h]] = 1; for (int side = 0; side < 2; side++) { v = side ? m.org[h] : m.dst(h); for (int n = 0; n < 4000; n++) { int go = -1; double best = 0.985; V3 dir = side ? d * -1 : d; m.around(v, [&](int g) { if (!crease(g)) return; double c = dot(unit(m.p[m.dst(g)] - m.p[v]), dir); if (c > best) { best = c; go = g; } }); if (go < 0) break; V3 q = m.p[m.dst(go)]; if (len(cross(q - a, d)) > 0.06 * max(1.0, 0.04 * len(q - a) + 1)) break; used[go] = 1; if (m.twin[go] >= 0) used[m.twin[go]] = 1; links++; v = m.dst(go); if (side) a = q; else e = q; } } double l = len(e - a); if (l > 12 && links > 3) o.push_back({l, a, e}); }
        std::sort(o.begin(), o.end(), [](auto& a, auto& b) { return std::get<0>(a) > std::get<0>(b); }); int near = 0; for (auto& t : o) near += std::hypot(std::get<1>(t).x, std::get<1>(t).z + 50) < 260; say(top, "- Straight edges over 12 m in natural ground: %zu, within 260 m of the castle %d. Longest %.1f m.", o.size(), near, o.empty() ? 0 : std::get<0>(o[0]));
        for (size_t i = 0; i < o.size() && i < 20; i++) { V3 a = std::get<1>(o[i]), e = std::get<2>(o[i]); say(body, "- %.1f m from (%.1f, %.1f, %.1f) to (%.1f, %.1f, %.1f)", std::get<0>(o[i]), a.x, a.y, a.z, e.x, e.y, e.z); }
    }
    std::ofstream r(argv[3]); r << "# Join checks\n" << argv[1] << ", " << nf << " triangles\n\n"; for (auto& s : top) { r << s << "\n"; puts(s.c_str()); } for (auto& s : body) r << s << "\n";
}
