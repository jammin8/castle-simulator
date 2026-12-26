#include "mesh.hpp"
#include <array>
#include <unistd.h>
#include <atomic>
#include <chrono>
#include <set>

using Tri = std::array<int, 3>;
static double clockNow() { return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count(); }

static const vector<double> ERRORS = [] { vector<double> e = {0, 0.025, 0.053, 0.107, 0.215, 0.43, 1.0, 2.5, 6.5}; if (getenv("FORM_FINE")) e.insert(e.begin() + 1, atof(getenv("FORM_FINE"))); return e; }();
static const int DEPTH = (int)ERRORS.size(), MORE = DEPTH - 9;
struct Size { int metres, finest, bits; };
static const vector<Size> SIZES = {{960, 6 + MORE, 5}, {240, 4 + MORE, 7}, {60, 2 + MORE, 9}, {30, 1 + MORE, 10}, {15, 0, 11}};

static double apart(V3 p, V3 a, V3 b, V3 c) {
    V3 ab = b - a, ac = c - a, ap = p - a; double d1 = dot(ab, ap), d2 = dot(ac, ap); if (d1 <= 0 && d2 <= 0) return dot(ap, ap);
    V3 bp = p - b; double d3 = dot(ab, bp), d4 = dot(ac, bp); if (d3 >= 0 && d4 <= d3) return dot(bp, bp);
    double vc = d1 * d4 - d3 * d2; if (vc <= 0 && d1 >= 0 && d3 <= 0) { V3 q = ap - ab * (d1 / (d1 - d3)); return dot(q, q); }
    V3 cp = p - c; double d5 = dot(ab, cp), d6 = dot(ac, cp); if (d6 >= 0 && d5 <= d6) return dot(cp, cp);
    double vb = d5 * d2 - d1 * d6; if (vb <= 0 && d2 >= 0 && d6 <= 0) { V3 q = ap - ac * (d2 / (d2 - d6)); return dot(q, q); }
    double va = d3 * d6 - d5 * d4; if (va <= 0 && d4 - d3 >= 0 && d5 - d6 >= 0) { V3 q = bp - (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6))); return dot(q, q); }
    double k = 1 / (va + vb + vc); V3 q = ap - ab * (vb * k) - ac * (vc * k); return dot(q, q);
}

struct Tile { int size, x, y, z; int finest; };

struct Shape {
    vector<V3> p; vector<Tri> f; vector<uint8_t> kind, dead, inside; vector<int> tag, tile, was;
    vector<vector<int>> at, load; vector<int> to, need; vector<uint8_t> lock; vector<Tile> tiles; vector<string> names, parts;

    void read(const string& path) {
        std::ifstream s(path, std::ios::binary); char m[4]; uint32_t n[2]; s.read(m, 4); s.read((char*)n, 8);
        if (!s || memcmp(m, "VMSH", 4)) { fprintf(stderr, "cannot read %s\n", path.c_str()); exit(1); }
        p.resize(n[0]); f.resize(n[1]); kind.resize(n[1]); tag.resize(n[1]);
        s.read((char*)p.data(), 24ull * n[0]); s.read((char*)f.data(), 12ull * n[1]); s.read((char*)kind.data(), n[1]); s.read((char*)tag.data(), 4ull * n[1]);
        inside.assign(n[1], 0); was.resize(n[1]); { std::ifstream q(path.substr(0, path.size() - 5) + ".inside", std::ios::binary | std::ios::ate); if (q && size_t(q.tellg()) == n[1]) { q.seekg(0); q.read((char*)inside.data(), n[1]); } else printf("no list of inner faces beside the mesh\n"); }
        size_t k = 0; for (size_t i = 0; i < f.size(); i++) if (kind[i] != 255) { f[k] = f[i]; kind[k] = kind[i]; tag[k] = tag[i]; inside[k] = inside[i]; was[k] = i; k++; }
        f.resize(k); kind.resize(k); tag.resize(k); inside.resize(k); vector<int> id(p.size(), -1); size_t v = 0;
        for (auto& t : f) for (int& i : t) { if (id[i] < 0) { id[i] = v++; } }
        vector<V3> q(v); for (size_t i = 0; i < p.size(); i++) if (id[i] >= 0) q[id[i]] = p[i];
        p.swap(q); for (auto& t : f) for (int& i : t) i = id[i];
        eachName(path.substr(0, path.size() - 5) + ".names", [&](const string& w, int i, const string& a, const string& b) { if (w == "tag") { if ((int)names.size() <= i) names.resize(i + 1), parts.resize(i + 1); names[i] = a; parts[i] = b; } });
        if (names.empty()) names = {"none"}, parts = {"none"};
        size_t lost = 0; for (int& t : tag) if (t < 0 || t >= (int)names.size() || (t && names[t].empty())) { t = 0; lost++; }
        printf("%zu pieces with a name, %zu triangles without a piece\n", names.size(), lost); if (lost) { fprintf(stderr, "piece names and triangles do not fit\n"); exit(1); }
    }

    V3 area(int i) const { return cross(p[f[i][1]] - p[f[i][0]], p[f[i][2]] - p[f[i][0]]); }

    void cut() {
        std::set<std::pair<int, int>> built; auto key = [](double v, int s) { return (int)std::floor(v / s); };
        for (size_t i = 0; i < f.size(); i++) if (kind[i] >= 18) { V3 c = (p[f[i][0]] + p[f[i][1]] + p[f[i][2]]) * (1 / 3.0); if (std::fabs(c.x) < 300 && std::fabs(c.z) < 340) built.insert({key(c.x, 15), key(c.z, 15)}); }
        auto close = [&](int x, int z) { for (int a = -2; a <= 3; a++) for (int b = -2; b <= 3; b++) if (built.count({2 * x + a, 2 * z + b})) return true; return false; };
        std::set<std::array<int, 3>> wider; if (const char* w = getenv("FORM_WIDER")) { std::array<int, 3> q; int used = 0; while (sscanf(w, "%d,%d,%d;%n", &q[0], &q[1], &q[2], &used) == 3) { wider.insert(q); w += used; } printf("tiles made larger for their long glides: %zu\n", wider.size()); }
        int stretched = 0; std::map<std::array<int, 5>, int> known; tile.resize(f.size()); vector<std::map<std::pair<int, int>, bool>> memo(1);
        for (size_t i = 0; i < f.size(); i++) {
            V3 c = (p[f[i][0]] + p[f[i][1]] + p[f[i][2]]) * (1 / 3.0); int s = 0;
            auto hits = [&](int m, double x0, double x1, double z0, double z1) { double a = key(c.x, m) * m, b = key(c.z, m) * m; return a < x1 && a + m > x0 && b < z1 && b + m > z0; };
            if (hits(960, -960, 960, -960, 1920)) s = 1;
            if (s == 1 && hits(240, -320, 320, -376, 328)) s = 2;
            if (s == 2 && hits(60, -256, 256, -312, 264)) s = 3;
            if (s == 3) { std::pair<int, int> k{key(c.x, 30), key(c.z, 30)}; auto m = memo[0].find(k); if (m == memo[0].end()) m = memo[0].insert({k, close(k.first, k.second)}).first; if (m->second) s = 4; }
            if (s == 4) { double most = 0; for (int e = 0; e < 3; e++) most = max(most, len(p[f[i][e]] - p[f[i][(e + 1) % 3]])); if (most > 9) { s = 3; stretched++; } else if (wider.count({key(c.x, 15), key(c.y, 15), key(c.z, 15)})) s = 3; }
            int m = SIZES[s].metres; std::array<int, 5> k{s, key(c.x, m), key(c.y, m), key(c.z, m), s >= 3 ? inside[i] : 0};
            auto q = known.find(k); if (q == known.end()) { q = known.insert({k, (int)tiles.size()}).first; tiles.push_back({s, k[1], k[2], k[3], SIZES[s].finest}); }
            tile[i] = q->second;
        }
        printf("faces over 9 m long, in larger tiles: %d\n", stretched);
        const size_t MOST = 48000; vector<vector<int>> own(tiles.size()); for (size_t i = 0; i < f.size(); i++) own[tile[i]].push_back(i);
        size_t before = tiles.size(); auto height = [&](int i) { return p[f[i][0]].y + p[f[i][1]].y + p[f[i][2]].y; };
        for (size_t t = 0; t < tiles.size(); t++) while (tiles[t].size == 4 && own[t].size() > MOST) {
            auto l = own[t]; std::nth_element(l.begin(), l.begin() + l.size() / 2, l.end(), [&](int a, int b) { return height(a) < height(b); }); double h = height(l[l.size() / 2]); vector<int> low, high;
            for (int i : own[t]) (height(i) < h ? low : high).push_back(i); if (low.empty() || high.empty()) break;
            for (int i : high) tile[i] = tiles.size(); tiles.push_back(tiles[t]); own.push_back(high); own[t] = low;
        }
        if (tiles.size() > before) printf("crowded tiles cut again: %zu more\n", tiles.size() - before);
    }

    void ready() {
        at.assign(p.size(), {}); for (size_t i = 0; i < f.size(); i++) for (int v : f[i]) at[v].push_back(i);
        load.assign(f.size(), {}); dead.assign(f.size(), 0); to.resize(p.size()); for (size_t v = 0; v < p.size(); v++) to[v] = v;
        lock.assign(p.size(), 0); std::atomic<size_t> rim{0};
        parallel(p.size(), [&](size_t a, size_t b) {
            for (size_t v = a; v < b; v++) { vector<int> n; for (int i : at[v]) for (int w : f[i]) if (w != (int)v) n.push_back(w); std::sort(n.begin(), n.end()); for (size_t i = 0; i < n.size();) { size_t j = i; while (j < n.size() && n[j] == n[i]) j++; if (j - i != 2) { lock[v] = 1; } i = j; } rim += lock[v]; }
        });
        printf("points on an open or crowded edge, held: %zu\n", rim.load());
    }

    void snap() {
        need.assign(p.size(), 11); double worst = 0; for (size_t v = 0; v < p.size(); v++) { int& bits = need[v]; for (int i : at[v]) bits = min(bits, SIZES[tiles[tile[i]].size].bits); double k = double(1 << bits); V3 q{std::round(p[v].x * k) / k, std::round(p[v].y * k) / k, std::round(p[v].z * k) / k}; worst = max(worst, len(q - p[v])); p[v] = q; }
        printf("points set on the file's grid, moved at most %.4f m\n", worst);
    }

    struct Pick { int to = -1; double cost = 1e30; };

    uint64_t label(int i, double e) const { bool wide = e >= 0.09; uint64_t k = kind[i] >= 18 ? (wide ? 200 : kind[i]) : (e <= 0.03 ? kind[i] : 100); return (uint64_t(tile[i]) << 40) | (uint64_t(tag[i]) << 8) | k; }

    Pick best(int v, double e) const {
        Pick out; const auto& S = at[v]; if (lock[v] || S.size() < 3 || S.size() > 40) return out;
        struct Side { int w; int a = -1, b = -1; }; static thread_local vector<Side> ring; ring.clear();
        for (int i : S) for (int w : f[i]) if (w != v) { auto r = std::find_if(ring.begin(), ring.end(), [&](const Side& s) { return s.w == w; }); if (r == ring.end()) ring.push_back({w, i, -1}); else if (r->b < 0) r->b = i; else return out; }
        if (ring.size() != S.size()) return out;
        static thread_local vector<uint64_t> tags; tags.clear(); int borders = 0;
        for (int i : S) { uint64_t l = label(i, e); if (std::find(tags.begin(), tags.end(), l) == tags.end()) tags.push_back(l); }
        for (auto& r : ring) { if (r.b < 0) return out; borders += label(r.a, e) != label(r.b, e); }
        if (tags.size() > 2 || (tags.size() == 2 && borders != 2)) return out;
        double ease = 1; if (e > 0.03) { bool soft = true; for (int i : S) soft &= (kind[i] >= 6 && kind[i] <= 12) || kind[i] == 16; if (soft) ease = 4; } double limit = e * e * ease; const double grid = double(1 << need[v]); auto whole = [&](double w) { return std::round(w * grid) == w * grid; };
        for (auto& r : ring) {
            int u = r.w; bool edge = tags.size() == 2; if (edge && label(r.a, e) == label(r.b, e)) continue;
            if (!whole(p[u].x) || !whole(p[u].y) || !whole(p[u].z)) continue;
            int shared = 0; for (auto& q : ring) if (q.w != u) for (int i : at[u]) if (f[i][0] == q.w || f[i][1] == q.w || f[i][2] == q.w) { shared++; break; }
            if (shared != 2 || at[u].size() + S.size() > 28) continue;
            static thread_local vector<std::array<V3, 3>> now; now.clear(); bool ok = true; double shapeWas = 1, shapeNow = 1;
            for (int i : S) {
                if (i == r.a || i == r.b) continue; V3 a[3], b[3]; for (int k = 0; k < 3; k++) { a[k] = p[f[i][k]]; b[k] = f[i][k] == v ? p[u] : a[k]; }
                V3 x = cross(a[1] - a[0], a[2] - a[0]), y = cross(b[1] - b[0], b[2] - b[0]); double lx = len(x), ly = len(y), big = 0, was = 0;
                for (int k = 0; k < 3; k++) { V3 d = b[(k + 1) % 3] - b[k], c = a[(k + 1) % 3] - a[k]; big = max(big, dot(d, d)); was = max(was, dot(c, c)); }
                if (ly < 1e-9 || (lx > 1e-9 && dot(x, y) < (e < 0.1 ? 0.5 : 0.25) * lx * ly)) { ok = false; break; }
                shapeWas = min(shapeWas, lx / max(was, 1e-18)); shapeNow = min(shapeNow, ly / big); now.push_back({b[0], b[1], b[2]});
            }
            if (!ok || now.empty() || (shapeNow < 0.04 && shapeNow < shapeWas * 0.9)) continue;
            double worst = 0, stop = min(limit, out.cost); auto test = [&](V3 q) { double least = 1e30; for (auto& t : now) { least = min(least, apart(q, t[0], t[1], t[2])); if (least <= worst) return; } worst = max(worst, least); };
            test(p[v]); if (worst > stop) continue;
            for (int i : S) { for (int q : load[i]) { test(p[q]); if (worst > stop) break; } if (worst > stop) break; }
            double cost = worst + 1e-4 * limit * (1 - min(1.0, shapeNow)); if (worst <= limit && cost < out.cost) out = {u, cost};
        }
        if (out.to >= 0) out.cost /= ease;
        return out;
    }

    void merge(int v, int u) {
        static vector<int> points; points.assign(1, v); vector<int> stay;
        for (int i : at[v]) { points.insert(points.end(), load[i].begin(), load[i].end()); load[i].clear(); bool gone = f[i][0] == u || f[i][1] == u || f[i][2] == u; if (gone) dead[i] = 1; else stay.push_back(i); }
        for (int i : at[v]) if (dead[i]) for (int w : f[i]) if (w != v) at[w].erase(std::remove(at[w].begin(), at[w].end(), i), at[w].end());
        for (int i : stay) { for (int& w : f[i]) if (w == v) w = u; at[u].push_back(i); }
        for (int q : points) { double least = 1e30; int home = stay[0]; for (int i : stay) { double d = apart(p[q], p[f[i][0]], p[f[i][1]], p[f[i][2]]); if (d < least) { least = d; home = i; } } load[home].push_back(q); }
        at[v].clear(); at[v].shrink_to_fit(); to[v] = u;
    }

    size_t stage(double e, const std::function<bool(int)>& may) {
        size_t total = 0; vector<Pick> pick(p.size()); vector<uint8_t> stale(p.size(), 0), touched(p.size(), 0), open(p.size(), 0);
        parallel(p.size(), [&](size_t a, size_t b) { for (size_t v = a; v < b; v++) stale[v] = open[v] = !at[v].empty() && may(v); });
        const double steps[] = {0.05, 0.2, 0.45, 0.75, 1, 1, 1}; vector<int> list, order;
        for (double s : steps) for (int turn = 0; turn < 14; turn++) {
            list.clear(); for (size_t v = 0; v < p.size(); v++) if (stale[v]) { stale[v] = 0; if (open[v] && !at[v].empty()) list.push_back(v); else pick[v] = {}; }
            parallel(list.size(), [&](size_t a, size_t b) { for (size_t i = a; i < b; i++) pick[list[i]] = best(list[i], e); });
            order.clear(); double most = e * e * s * s * 1.0002; for (size_t v = 0; v < p.size(); v++) if (pick[v].to >= 0 && pick[v].cost <= most && !at[v].empty()) order.push_back(v);
            std::sort(order.begin(), order.end(), [&](int a, int b) { return pick[a].cost != pick[b].cost ? pick[a].cost < pick[b].cost : a < b; });
            std::fill(touched.begin(), touched.end(), 0); size_t done = 0;
            for (int v : order) {
                int u = pick[v].to; if (touched[v] || touched[u]) continue; bool free = true;
                for (int i : at[v]) for (int w : f[i]) free &= !touched[w];
                if (!free) continue;
                vector<int> near; for (int i : at[v]) for (int w : f[i]) near.push_back(w); for (int i : at[u]) for (int w : f[i]) near.push_back(w);
                merge(v, u); need[u] = min(need[u], need[v]); pick[v] = {}; done++; for (int w : near) { touched[w] = 1; stale[w] = 1; }
            }
            total += done; if (done * 400 < order.size() + 1 || done < 20) break;
        }
        return total;
    }

    int root(int v) const { while (to[v] != v) v = to[v]; return v; }
};

struct Level { vector<Tri> f; vector<int> face; };

struct Out {
    vector<uint8_t> block;
    size_t pad(size_t n) { while (block.size() % n) block.push_back(0); return block.size(); }
    template <class T> void put(T v) { size_t k = block.size(); block.resize(k + sizeof(T)); memcpy(&block[k], &v, sizeof(T)); }
};

struct Corner { int v; uint8_t kind; int piece; std::array<int8_t, 3> n, goal; };
struct Cluster { float x, y, z, r; int8_t axis[3], cut; uint32_t first; uint16_t corners, piece; uint32_t point; };
static_assert(sizeof(Cluster) == 32);

struct Faces {
    vector<Tri> f; vector<int> id; vector<V3> n; vector<vector<int>> at; vector<std::array<std::array<int8_t, 3>, 3>> normal; std::unordered_map<int, vector<std::array<int8_t, 3>>> kinds; vector<vector<std::array<int8_t, 3>>> list; vector<int> where;
    static std::array<int8_t, 3> pack(V3 n) { n = unit(n); auto q = [](double v) { return int8_t(clampd(std::round(v * 127), -127, 127)); }; return {q(n.x), q(n.y), q(n.z)}; }
    void build(const Shape& s, const vector<Tri>& now, const vector<int>& face) {
        f = now; id = face; where.assign(s.f.size(), -1); for (size_t i = 0; i < id.size(); i++) where[id[i]] = i; n.resize(f.size()); at.assign(s.p.size(), {}); normal.resize(f.size()); list.assign(s.p.size(), {});
        for (size_t i = 0; i < f.size(); i++) { n[i] = cross(s.p[f[i][1]] - s.p[f[i][0]], s.p[f[i][2]] - s.p[f[i][0]]); for (int v : f[i]) at[v].push_back(i); }
        parallel(s.p.size(), [&](size_t a, size_t b) {
            for (size_t v = a; v < b; v++) {
                auto& S = at[v]; int k = S.size(); if (!k) continue; vector<int> g(k); for (int i = 0; i < k; i++) g[i] = i; auto top = [&](int i) { while (g[i] != i) i = g[i]; return i; };
                for (int i = 0; i < k; i++) for (int j = i + 1; j < k; j++) {
                    int c = 0; for (int x : f[S[i]]) for (int y : f[S[j]]) c += x == y; if (c < 2) continue;
                    bool land = s.kind[id[S[i]]] < 18, other = s.kind[id[S[j]]] < 18; double lim = land && other ? 0.55 : 0.80;
                    if (land == other && dot(unit(n[S[i]]), unit(n[S[j]])) > lim) g[top(i)] = top(j);
                }
                vector<V3> sum(k, V3{0, 0, 0});
                for (int i = 0; i < k; i++) { const Tri& t = f[S[i]]; int c = t[0] == (int)v ? 0 : t[1] == (int)v ? 1 : 2; V3 x = s.p[t[(c + 1) % 3]] - s.p[v], y = s.p[t[(c + 2) % 3]] - s.p[v]; double w = std::atan2(len(cross(x, y)), dot(x, y)); sum[top(i)] = sum[top(i)] + unit(n[S[i]]) * w; }
                for (int i = 0; i < k; i++) { const Tri& t = f[S[i]]; int c = t[0] == (int)v ? 0 : t[1] == (int)v ? 1 : 2; auto q = pack(sum[top(i)]); normal[S[i]][c] = q; if (std::find(list[v].begin(), list[v].end(), q) == list[v].end()) list[v].push_back(q); }
            }
        });
    }
};

static std::array<int8_t, 2> octa(std::array<int8_t, 3> n) {
    double x = n[0], y = n[1], z = n[2], s = std::fabs(x) + std::fabs(y) + std::fabs(z); if (s < 1) return {0, 0}; x /= s; y /= s; z /= s;
    double u = x, v = z; if (y < 0) { u = (1 - std::fabs(z)) * (x < 0 ? -1 : 1); v = (1 - std::fabs(x)) * (z < 0 ? -1 : 1); }
    return {int8_t(std::round(u * 127)), int8_t(std::round(v * 127))};
}

static string quote(const string& s) { string o = "\""; for (char c : s) { if (c == '"' || c == '\\') o += '\\'; o += c; } return o + "\""; }

struct Ground { double x0, z0, step; int columns, rows; vector<float> h; vector<uint8_t> kind, deep; vector<uint8_t> relief, masks; };

static string put(Out& o, const Ground& g) {
    size_t a = o.pad(4); for (float v : g.h) o.put(v); size_t b = o.pad(4); o.block.insert(o.block.end(), g.kind.begin(), g.kind.end()); size_t c = o.pad(4);
    auto at = [&](int i, int j) { return double(g.h[size_t(clampd(j, 0, g.rows - 1)) * g.columns + size_t(clampd(i, 0, g.columns - 1))]); };
    for (int j = 0; j < g.rows; j++) for (int i = 0; i < g.columns; i++) { auto n = Faces::pack({at(i - 1, j) - at(i + 1, j), 2 * g.step, at(i, j - 1) - at(i, j + 1)}); for (int8_t q : n) o.put(q); }
    char s[300]; snprintf(s, 300, "{\"x0\":%g,\"z0\":%g,\"step\":%g,\"columns\":%d,\"rows\":%d,\"heights\":%zu,\"kinds\":%zu,\"normals\":%zu", g.x0, g.z0, g.step, g.columns, g.rows, a, b, c); string r = s; if (g.deep.size() == g.h.size()) { size_t d = o.pad(4); o.block.insert(o.block.end(), g.deep.begin(), g.deep.end()); r += ",\"depth\":" + std::to_string(d); } auto four = [&](const vector<uint8_t>& q, const char* name) { if (q.size() != 4 * g.h.size()) return; size_t d = o.pad(4); o.block.insert(o.block.end(), q.begin(), q.end()); r += string(",\"") + name + "\":" + std::to_string(d); }; four(g.relief, "relief"); four(g.masks, "masks"); return r + "}";
}

int main(int argc, char** argv) {
    if (argc < 4) { fprintf(stderr, "levels <world.vmsh> <folder with heights> <out.form> [folder for the level meshes]\n"); return 64; }
    double t0 = clockNow(); auto said = [&](const char* what) { printf("%-28s %6.1f s\n", what, clockNow() - t0); fflush(stdout); };
    Shape s; s.read(argv[1]); s.cut(); said("read and cut into tiles"); s.ready(); s.snap();
    size_t flat = 0; for (size_t i = 0; i < s.f.size(); i++) flat += len(s.area(i)) < 1e-12; printf("%zu triangles, %zu points, %zu tiles, %zu flat on the grid\n", s.f.size(), s.p.size(), s.tiles.size(), flat);
    auto finest = [&](int v, bool most) { int q = most ? 0 : 99; for (int i : s.at[v]) { int k = s.tiles[s.tile[i]].finest; q = most ? max(q, k) : min(q, k); } return q; };
    for (int i = 1; i <= SIZES[0].finest; i++) { size_t n = s.stage(ERRORS[i], [&](int v) { return finest(v, true) >= i; }); printf("before the first level, %.3f m: %zu points merged\n", ERRORS[i], n); }
    for (size_t v = 0; v < s.p.size(); v++) s.to[v] = s.at[v].empty() ? s.to[v] : v;
    said("far tiles made coarse");
    vector<Level> level(DEPTH); vector<vector<int>> next(DEPTH);
    auto keep = [&](int k) { for (size_t i = 0; i < s.f.size(); i++) if (!s.dead[i]) { level[k].f.push_back(s.f[i]); level[k].face.push_back(i); } printf("level %d, %.3f m: %zu triangles\n", k, ERRORS[k], level[k].f.size());
        if (argc > 4) { string to = string(argv[4]) + "/level-" + std::to_string(k) + ".vmsh"; FILE* o = fopen(to.c_str(), "wb"); if (!o) { perror(to.c_str()); return; } uint32_t n[2] = {(uint32_t)s.p.size(), (uint32_t)level[k].f.size()}; fwrite("VMSH", 1, 4, o); fwrite(n, 4, 2, o); fwrite(s.p.data(), 24, n[0], o); for (auto& q : level[k].f) fwrite(q.data(), 4, 3, o); for (int i : level[k].face) fwrite(&s.kind[i], 1, 1, o); for (int i : level[k].face) fwrite(&s.tag[i], 4, 1, o); fclose(o); } };
    keep(0);
    for (int k = 1; k < DEPTH; k++) {
        s.stage(ERRORS[k], [&](int v) { return finest(v, true) < k; }); keep(k); next[k - 1].resize(s.p.size()); for (size_t v = 0; v < s.p.size(); v++) next[k - 1][v] = s.root(v); said("  done");
    }
    Out o; string blocks; size_t glideOut = 0; double glideMost = 0; int n = s.tiles.size(); vector<string> rows(n); vector<vector<string>> cells(n, vector<string>(DEPTH, "null")); vector<std::array<V3, 2>> box(n, {V3{1e30, 1e30, 1e30}, V3{-1e30, -1e30, -1e30}});
    vector<std::array<double, 3>> origin(n); for (int t = 0; t < n; t++) { auto& q = s.tiles[t]; double m = SIZES[q.size].metres, k = 1 << SIZES[q.size].bits; double lo = 1e30, hi = -1e30; origin[t] = {(q.x + 0.5) * m * k, 0, (q.z + 0.5) * m * k}; (void)lo; (void)hi; }
    { vector<double> lo(n, 1e30), hi(n, -1e30); for (size_t i = 0; i < level[0].f.size(); i++) for (int v : level[0].f[i]) { int t = s.tile[level[0].face[i]]; lo[t] = min(lo[t], s.p[v].y); hi[t] = max(hi[t], s.p[v].y); } for (int t = 0; t < n; t++) origin[t][1] = std::round((lo[t] + hi[t]) / 2 * (1 << SIZES[s.tiles[t].size].bits)); }
    { vector<std::array<V3, 2>> reach(n, {V3{1e30, 1e30, 1e30}, V3{-1e30, -1e30, -1e30}}); auto take = [](std::array<V3, 2>& r, V3 v) { r[0] = {min(r[0].x, v.x), min(r[0].y, v.y), min(r[0].z, v.z)}; r[1] = {max(r[1].x, v.x), max(r[1].y, v.y), max(r[1].z, v.z)}; };
      for (int k = 0; k < DEPTH; k++) for (size_t i = 0; i < level[k].f.size(); i++) { int t = s.tile[level[k].face[i]]; if (k < s.tiles[t].finest) continue; for (int v : level[k].f[i]) { take(reach[t], s.p[v]); if (k + 1 < DEPTH) take(reach[t], s.p[next[k][v]]); } }
      { string wide = getenv("FORM_WIDER") ? getenv("FORM_WIDER") : ""; bool more = false; for (int t = 0; t < n; t++) { auto& q = s.tiles[t]; auto& r = reach[t]; if (q.size != 4 || r[0].x > r[1].x) continue; double need = 0; for (int k = q.finest; k + 2 < DEPTH; k++) if (ERRORS[k + 1] > 0) need = max(need, len(r[1] - r[0]) / (0.85 * ERRORS[k + 2] / ERRORS[k + 1] - 1.1) / ERRORS[k + 1]); if (need > 1750) { wide += std::to_string(q.x) + "," + std::to_string(q.y) + "," + std::to_string(q.z) + ";"; more = true; printf("tile %d at (%d, %d) needs a scale of %.0f, once more with a larger tile\n", t, q.x * 15, q.z * 15, need); } }
        if (more && std::count(wide.begin(), wide.end(), ';') < 40 && !getenv("FORM_ONCE")) { setenv("FORM_WIDER", wide.c_str(), 1); if (getenv("FORM_WIDER_TURN")) setenv("FORM_ONCE", "1", 1); setenv("FORM_WIDER_TURN", "1", 1); fflush(stdout); execv("/proc/self/exe", argv); } }
      int moved = 0; for (int t = 0; t < n; t++) {
          double k = 1 << SIZES[s.tiles[t].size].bits; auto& r = reach[t]; if (r[0].x > r[1].x) continue; double lo[3] = {r[0].x * k, r[0].y * k, r[0].z * k}, hi[3] = {r[1].x * k, r[1].y * k, r[1].z * k}; bool far = false; for (int d = 0; d < 3; d++) far |= max(origin[t][d] - lo[d], hi[d] - origin[t][d]) > 32000; if (!far) continue;
          for (int d = 0; d < 3; d++) { origin[t][d] = std::round((lo[d] + hi[d]) / 2); if (hi[d] - lo[d] > 65500) printf("tile %d reaches over %.1f m, more than its grid holds\n", t, (hi[d] - lo[d]) / k); } moved++;
      } printf("tiles centred again for their long faces: %d\n", moved); }
    uint8_t CLASS[256]; for (int i = 0; i < 256; i++) CLASS[i] = i <= 4 || i == 17 ? 1 : i <= 16 ? 0 : i == 23 || i == 24 || i == 29 || i == 30 ? 3 : 2; const int classes = getenv("FORM_CLASSES") ? atoi(getenv("FORM_CLASSES")) : 2; vector<size_t> heaps(DEPTH, 0);
    struct Pack { bool there = false; vector<int16_t> at, goal; vector<uint8_t> extra; vector<uint16_t> order; vector<Cluster> clusters; string ranges; }; vector<vector<Pack>> pack(n, vector<Pack>(DEPTH));
    size_t wide = 0, many = 0, strange = 0, bunches = 0, facing = 0; Faces now, then; now.build(s, level[0].f, level[0].face); vector<size_t> made(DEPTH, 0), points(DEPTH, 0);
    for (int k = 0; k < DEPTH; k++) {
        if (k + 1 < DEPTH) then.build(s, level[k + 1].f, level[k + 1].face);
        vector<vector<int>> own(n); for (size_t i = 0; i < now.f.size(); i++) own[s.tile[now.id[i]]].push_back(i);
        for (int t = 0; t < n; t++) {
            if (k < s.tiles[t].finest) continue; auto& q = own[t]; double grid = 1 << SIZES[s.tiles[t].size].bits;
            auto grade = [&](int i) { int c = CLASS[s.kind[now.id[i]]]; if (c == 0 && classes > 1 && std::fabs(unit(now.n[i]).y) < 0.4138) c = 4; return classes ? c : 0; }; auto same = [&](int a, int b) { return s.tag[now.id[a]] == s.tag[now.id[b]] && grade(a) == grade(b); };
            std::stable_sort(q.begin(), q.end(), [&](int a, int b) { int x = s.tag[now.id[a]], y = s.tag[now.id[b]]; return x != y ? x < y : grade(a) < grade(b); });
            vector<std::pair<int, int>> group; bool last = k + 1 == DEPTH; double turn = 0.35 * SIZES[s.tiles[t].size].metres;
            auto six = [&](int i, int d) { if (d > 2) { V3 u = unit(now.n[i]); return turn * (d == 3 ? u.x : d == 4 ? u.y : u.z); } double sum = 0; for (int v : now.f[i]) sum += d == 0 ? s.p[v].x : d == 1 ? s.p[v].y : s.p[v].z; return sum / 3; };
            std::function<void(int, int)> split = [&](int a, int b) {
                if (b - a <= 224) { group.push_back({a, b}); return; }
                int axis = 0; double most = -1; for (int d = 0; d < 6; d++) { double lo = 1e30, hi = -1e30; for (int i = a; i < b; i++) { double w = six(q[i], d); lo = min(lo, w); hi = max(hi, w); } if (hi - lo > most) { most = hi - lo; axis = d; } }
                int parts = (b - a + 223) / 224, m = a + int(int64_t(b - a) * (parts / 2) / parts); std::nth_element(q.begin() + a, q.begin() + m, q.begin() + b, [&](int i, int j) { double x = six(i, axis), y = six(j, axis); return x != y ? x < y : now.id[i] < now.id[j]; }); split(a, m); split(m, b);
            };
            for (int a = 0, b; a < (int)q.size(); a = b) { b = a; while (b < (int)q.size() && same(q[b], q[a])) b++; split(a, b); }
            typedef std::array<int8_t, 3> Dir; std::map<std::tuple<int, int, int, Dir, Dir>, int> known; std::map<std::tuple<int, int, int, Dir>, int> any; vector<Corner> c; vector<uint32_t> idx(q.size() * 3); vector<std::array<int, 3>> ranges;
            for (int pass = 0; pass < 2; pass++) for (size_t z = 0; z < q.size(); z++) {
                int i = q[z], stays = last ? i : then.where[now.id[i]]; if ((stays >= 0) != (pass == 0)) continue;
                for (int e = 0; e < 3; e++) {
                    int v = now.f[i][e], kd = s.kind[now.id[i]], pc = s.tag[now.id[i]]; Dir nn = now.normal[i][e], to = nn; auto loose = std::make_tuple(v, kd, pc, nn);
                    if (!last) {
                        int u = next[k][v]; if (stays >= 0) { const Tri& r = then.f[stays]; int w = r[0] == u ? 0 : r[1] == u ? 1 : r[2] == u ? 2 : -1; if (w < 0) { strange++; } else to = then.normal[stays][w]; }
                        else { auto h = any.find(loose); if (h != any.end()) { idx[3 * z + e] = h->second; continue; } double most = -1e9; for (auto& r : then.list[u]) { double m = double(r[0]) * nn[0] + double(r[1]) * nn[1] + double(r[2]) * nn[2]; if (m > most) { most = m; to = r; } } }
                    }
                    auto key = std::make_tuple(v, kd, pc, nn, to); auto h = known.find(key); if (h == known.end()) { h = known.insert({key, (int)c.size()}).first; c.push_back({v, (uint8_t)kd, pc, nn, to}); any.insert({loose, h->second}); } idx[3 * z + e] = h->second;
                }
            }
            { vector<int> order(c.size(), -1); vector<Corner> d; d.reserve(c.size()); for (uint32_t& i : idx) { if (order[i] < 0) { order[i] = d.size(); d.push_back(c[i]); } i = order[i]; } c.swap(d); }
            for (size_t z = 0; z < q.size(); z++) { int pc = s.tag[now.id[q[z]]]; if (ranges.empty() || ranges.back()[0] != pc) ranges.push_back({pc, int(3 * z), 0}); ranges.back()[2] += 3; }
            if (c.size() > 65535) { many++; fprintf(stderr, "tile %d level %d has %zu points\n", t, k, c.size()); continue; }
            auto& pk = pack[t][k]; pk.there = true; auto place = [&](vector<int16_t>& to, V3 v) { double w[3] = {v.x * grid - origin[t][0], v.y * grid - origin[t][1], v.z * grid - origin[t][2]}; for (double z : w) { if (std::fabs(z) > 32767) { wide++; z = 0; } to.push_back(int16_t(clampd(std::round(z), -32767, 32767))); } };
            for (auto& w : c) { place(pk.at, s.p[w.v]); pk.at.push_back(0); auto& b = box[t]; auto take = [&](V3 v) { b[0] = {min(b[0].x, v.x), min(b[0].y, v.y), min(b[0].z, v.z)}; b[1] = {max(b[1].x, v.x), max(b[1].y, v.y), max(b[1].z, v.z)}; }; take(s.p[w.v]); if (!last) { V3 g = s.p[next[k][w.v]]; double d = max(0.0, max(b[0].y - g.y, g.y - b[1].y)); d = max(d, max(max(b[0].x - g.x, g.x - b[1].x), max(b[0].z - g.z, g.z - b[1].z))); if (d > 0.001) { glideOut++; glideMost = max(glideMost, d); } take(g); } }
            for (auto& w : c) { for (int8_t z : w.n) pk.extra.push_back(uint8_t(z)); pk.extra.push_back(0); pk.extra.push_back(w.piece & 255); pk.extra.push_back(w.piece >> 8); pk.extra.push_back(w.kind); pk.extra.push_back(0); }
            for (uint32_t i : idx) pk.order.push_back(uint16_t(i));
            auto pair = [&](std::array<int8_t, 3> m) { auto z = octa(m); pk.goal.push_back(int16_t(uint16_t(uint8_t(z[0])) | uint16_t(uint8_t(z[1])) << 8)); };
            for (auto& w : c) {
                if (k + 1 == DEPTH) { place(pk.goal, s.p[w.v]); pair(w.n); continue; }
                place(pk.goal, s.p[next[k][w.v]]); pair(w.goal);
            }
            for (auto [a, b] : group) {
                V3 lo{1e30, 1e30, 1e30}, hi{-1e30, -1e30, -1e30}, sum{0, 0, 0}; vector<V3> turned; auto goal = [&](int v) { return last ? s.p[v] : s.p[next[k][v]]; };
                for (int z = a; z < b; z++) { auto& f = now.f[q[z]]; V3 w[2][3]; for (int e = 0; e < 3; e++) { w[0][e] = s.p[f[e]]; w[1][e] = goal(f[e]); for (int m = 0; m < 2; m++) { lo = {min(lo.x, w[m][e].x), min(lo.y, w[m][e].y), min(lo.z, w[m][e].z)}; hi = {max(hi.x, w[m][e].x), max(hi.y, w[m][e].y), max(hi.z, w[m][e].z)}; } } for (int m = 0; m < (last ? 1 : 8); m++) { V3 x = w[m & 1][0], y = w[m >> 1 & 1][1], h = w[m >> 2][2], n = cross(y - x, h - x); if (len(n) < 1e-10) continue; n = unit(n); turned.push_back(n); if (!m) sum = sum + n; } }
                V3 mid = (lo + hi) * 0.5, axis = unit(sum); double r = 0, least = 1; for (int z = a; z < b; z++) for (int v : now.f[q[z]]) r = max(r, max(len(s.p[v] - mid), len(goal(v) - mid)));
                auto small = Faces::pack(axis); V3 real = unit(V3{double(small[0]), double(small[1]), double(small[2])}); for (V3 n : turned) least = min(least, dot(n, real)); double cut = least <= 0.02 || len(sum) < 1e-9 ? 2 : std::sqrt(max(0.0, 1 - least * least));
                pk.clusters.push_back({float(mid.x), float(mid.y), float(mid.z), float(r * 1.0001 + 1e-3), {small[0], small[1], small[2]}, int8_t(cut > 1 ? 127 : min(127.0, std::ceil(cut * 127 + 0.5))), uint32_t(3 * a), uint16_t(3 * (b - a)), uint16_t(s.tag[now.id[q[a]]]), 0});
            }
            string r; for (auto& z : ranges) { char m[64]; snprintf(m, 64, "%s[%d,%d,%d]", r.empty() ? "" : ",", z[0], z[1], z[2]); r += m; }
            pk.ranges = r; heaps[k] += group.size(); made[k] += idx.size() / 3; points[k] += c.size();
        }
        now = std::move(then); then = Faces();
    }
    for (int k = 0; k < DEPTH; k++) printf("level %d in the file: %zu triangles, %zu corners, %zu clusters\n", k, made[k], points[k], heaps[k]);
    { vector<std::pair<int, int>> row; int rank = 0; for (size_t z = 0; z < SIZES.size(); z++) for (int t = 0; t < n; t++) { if (s.tiles[t].size != (int)z || box[t][0].x > 1e29) continue; for (int k = 0; k < DEPTH; k++) if (pack[t][k].there) row.push_back({t, k}); for (int k = 0; k < DEPTH; k++) { size_t e = size_t(rank) * DEPTH + k; if (e > 65535) { many++; continue; } auto& q = pack[t][k].at; for (size_t i = 3; i < q.size(); i += 4) q[i] = int16_t(uint16_t(e)); } rank++; }
      const size_t PAGE = 16384; size_t from[5], count[2] = {0, 0}; vector<size_t> first(row.size()), corner(row.size()); for (size_t i = 0; i < row.size(); i++) { auto& q = pack[row[i].first][row[i].second]; first[i] = count[0]; corner[i] = count[1]; count[0] += q.at.size() / 4; count[1] += q.order.size(); }
      auto lay = [&](auto part) { size_t a = o.pad(PAGE); for (auto& r : row) for (auto z : part(pack[r.first][r.second])) o.put(z); return a; };
      from[0] = lay([](Pack& q) -> vector<int16_t>& { return q.at; }); from[1] = lay([](Pack& q) -> vector<uint8_t>& { return q.extra; }); from[2] = lay([](Pack& q) -> vector<int16_t>& { return q.goal; }); from[3] = lay([](Pack& q) -> vector<uint16_t>& { return q.order; }); from[4] = o.pad(PAGE);
      size_t heap = 0, clusterAt = o.pad(PAGE); for (size_t i = 0; i < row.size(); i++) { auto [t, k] = row[i]; auto& q = pack[t][k]; char head[400]; snprintf(head, 400, "{\"level\":%d,\"vertexCount\":%zu,\"indexCount\":%zu,\"vertices\":%zu,\"attributes\":%zu,\"indices\":%zu,\"clusters\":[%zu,%zu]", k, q.at.size() / 4, q.order.size(), from[0] + 8 * first[i], from[1] + 8 * first[i], from[3] + 2 * corner[i], heap, q.clusters.size()); heap += q.clusters.size(); for (auto w : q.clusters) { w.first += corner[i]; w.point = first[i]; facing += w.cut < 127; o.put(w); } cells[t][k] = string(head) + ",\"ranges\":[" + q.ranges + "]" + (k + 1 < DEPTH ? ",\"glide\":" + std::to_string(from[2] + 8 * first[i]) : string()) + "}"; }
      char m[400]; snprintf(m, 400, "{\"points\":%zu,\"corners\":%zu,\"vertices\":%zu,\"attributes\":%zu,\"glide\":%zu,\"indices\":%zu,\"end\":%zu,\"clusters\":%zu,\"clusterCount\":%zu}", count[0], count[1], from[0], from[1], from[2], from[3], from[4], clusterAt, heap); bunches = heap; blocks = m; vector<vector<Pack>>().swap(pack); { uint32_t all = 0; std::ifstream q(argv[1], std::ios::binary); q.seekg(8); q.read((char*)&all, 4); vector<int32_t> rankOf(n, -1), mine(all, -1); int z = -1, last = -1; for (auto& e : row) { if (e.first != last) { z++; last = e.first; } rankOf[e.first] = z; } for (size_t i = 0; i < s.tile.size(); i++) mine[s.was[i]] = rankOf[s.tile[i]]; spill(string(argv[3]) + ".tiles", mine); } printf("blocks: %zu points, %zu corners, %d tiles x %d levels\n", count[0], count[1], rank, DEPTH); }
    printf("glide targets outside their tile box, now inside: %zu, most %.2f m\n", glideOut, glideMost);
    printf("clusters: %zu, %zu of them with a usable cone; surviving faces without their point %zu\n", bunches, facing, strange); said("tiles written"); string dir = argv[2]; Ground in{-256, -312, 0.5, 1025, 1153, {}, {}, {}}, out{-4096, -4096, 8, 1025, 1025, {}, {}, {}};
    { vector<float> top, far, middle; slurp(dir + "/top.f32", top); slurp(dir + "/far.f32", far); slurp(dir + "/middle.f32", middle); slurp(dir + "/inner-kind.u8", in.kind); if (std::ifstream(dir + "/inner-depth.u8")) slurp(dir + "/inner-depth.u8", in.deep); auto four = [&](std::array<const char*, 4> names, vector<uint8_t>& to) { const size_t n = size_t(in.columns) * in.rows; vector<uint8_t> all(4 * n); for (int k = 0; k < 4; k++) { vector<uint8_t> q; string p = dir + "/" + names[k] + ".u8"; if (!std::ifstream(p)) { printf("no %s, its block is left out\n", names[k]); return; } slurp(p, q); if (q.size() != n) { fprintf(stderr, "%s has the wrong size\n", names[k]); exit(1); } for (size_t i = 0; i < n; i++) all[4 * i + k] = q[i]; } to.swap(all); }; four({"relief-rock", "relief-scree", "relief-turf", "relief-trod"}, in.relief); four({"relief-foot", "relief-scree-up", "mask-wet", "mask-cattle"}, in.masks); in.h.resize(size_t(in.columns) * in.rows); in.kind.resize(in.h.size(), 8);
      for (int j = 0; j < in.rows; j++) for (int i = 0; i < in.columns; i++) in.h[size_t(j) * in.columns + i] = top[size_t(2 * j) * 2049 + 2 * i];
      for (auto& k : in.kind) if (k > 17) k = 8;
      out.h.resize(size_t(out.columns) * out.rows); out.kind.assign(out.h.size(), 8);
      for (int j = 0; j < out.rows; j++) for (int i = 0; i < out.columns; i++) {
          double x = -4096 + 8.0 * i, z = -4096 + 8.0 * j, v; if (std::fabs(x) <= 1024 && std::fabs(z) <= 1024) v = middle[size_t((z + 1024) / 2) * 1025 + size_t((x + 1024) / 2)];
          else { double a = (x + 4096) / 16, b = (z + 4096) / 16; int p = min(511, int(a)), q = min(511, int(b)); double u = a - p, w = b - q; auto g = [&](int c, int d) { return double(far[size_t(d) * 513 + c]); }; v = mix(mix(g(p, q), g(p + 1, q), u), mix(g(p, q + 1), g(p + 1, q + 1), u), w); }
          out.h[size_t(j) * out.columns + i] = v;
      }
      for (int j = 1; j < out.rows - 1; j++) for (int i = 1; i < out.columns - 1; i++) { size_t c = size_t(j) * out.columns + i; double g = std::hypot(out.h[c + 1] - out.h[c - 1], out.h[c + out.columns] - out.h[c - out.columns]) / 16; out.kind[c] = g > 1 ? 0 : g > 0.62 ? 4 : out.h[c] > 210 ? 16 : 8; } }
    string g = put(o, in), h = put(o, out), q;
    { vector<int> id(s.p.size(), -1), used; vector<int> f; for (size_t i = 0; i < level[1].f.size(); i++) { auto& t = level[1].f[i]; V3 m = cross(s.p[t[1]] - s.p[t[0]], s.p[t[2]] - s.p[t[0]]); if (m.y <= 1e-9) continue; if (s.kind[level[1].face[i]] >= 18) { f.push_back(i); continue; }
        if (unit(m).y < 0.1) continue; V3 q[4] = {s.p[t[0]], s.p[t[1]], s.p[t[2]], (s.p[t[0]] + s.p[t[1]] + s.p[t[2]]) * (1.0 / 3)}; bool near = false, off = false;
        for (auto& v : q) { if (v.x > -160 && v.x < 160 && v.z > -240 && v.z < 144) near = true; double a = std::clamp((v.x - in.x0) / in.step, 0.0, in.columns - 1.001), b = std::clamp((v.z - in.z0) / in.step, 0.0, in.rows - 1.001); int c = a, d = b; double u = a - c, w = b - d; auto g = [&](int c, int d) { return double(in.h[size_t(d) * in.columns + c]); }; if (std::fabs((g(c, d) * (1 - u) + g(c + 1, d) * u) * (1 - w) + (g(c, d + 1) * (1 - u) + g(c + 1, d + 1) * u) * w - v.y) > 0.15) off = true; }
        if (near && off) f.push_back(i); }
      for (int i : f) for (int v : level[1].f[i]) if (id[v] < 0) { id[v] = used.size(); used.push_back(v); }
      size_t a = o.pad(4); for (int v : used) { o.put(float(s.p[v].x)); o.put(float(s.p[v].y)); o.put(float(s.p[v].z)); }
      size_t b = o.pad(4); for (int i : f) { auto& t = level[1].f[i]; for (int v : t) o.put(uint32_t(id[v])); V3 m = unit(cross(s.p[t[1]] - s.p[t[0]], s.p[t[2]] - s.p[t[0]])); o.put(uint8_t(s.kind[level[1].face[i]])); o.put(uint8_t(m.y > 0.7 ? 1 : 0)); o.put(uint16_t(s.tag[level[1].face[i]])); }
      const double cell = 2; const int nc = 160, nr = 192; const double x0 = -160, z0 = -240; vector<vector<uint32_t>> grid(size_t(nc) * nr);
      for (size_t i = 0; i < f.size(); i++) { auto& t = level[1].f[f[i]]; double lx = 1e30, hx = -1e30, lz = 1e30, hz = -1e30; for (int v : t) { lx = min(lx, s.p[v].x); hx = max(hx, s.p[v].x); lz = min(lz, s.p[v].z); hz = max(hz, s.p[v].z); } for (int j = max(0, int((lz - z0) / cell)); j <= min(nr - 1, int((hz - z0) / cell)); j++) for (int c = max(0, int((lx - x0) / cell)); c <= min(nc - 1, int((hx - x0) / cell)); c++) grid[size_t(j) * nc + c].push_back(i); }
      size_t c = o.pad(4), sum = 0; for (auto& l : grid) { o.put(uint32_t(sum)); sum += l.size(); } o.put(uint32_t(sum)); size_t d = o.pad(4); for (auto& l : grid) for (uint32_t i : l) o.put(i);
      char m[400]; snprintf(m, 400, "{\"x0\":%g,\"z0\":%g,\"cell\":%g,\"columns\":%d,\"rows\":%d,\"points\":[%zu,%zu],\"triangles\":[%zu,%zu],\"starts\":%zu,\"list\":[%zu,%zu]}", x0, z0, cell, nc, nr, used.size(), a, f.size(), b, c, sum, d); q = m; }
    vector<string> kinds; { string p = argv[1]; eachName(p.substr(0, p.size() - 5) + ".names", [&](const string& w, int, const string& a, const string&) { if (w == "kind") kinds.push_back(a); }); }
    string j = "{\"kinds\":["; for (size_t i = 0; i < kinds.size(); i++) j += (i ? "," : "") + quote(kinds[i]); j += "],\"pieces\":["; for (size_t i = 0; i < s.names.size(); i++) j += (i ? "," : "") + quote(i ? s.names[i] : "none");
    j += "],\"errors\":["; for (int k = 0; k < DEPTH; k++) { char m[20]; snprintf(m, 20, "%s%g", k ? "," : "", ERRORS[k]); j += m; } j += "],\"groups\":["; double tall = 0; bool firstGroup = true; size_t late = 0;
    for (size_t z = 0; z < SIZES.size(); z++) {
        string list; for (int t = 0; t < n; t++) {
            if (s.tiles[t].size != (int)z || box[t][0].x > 1e29) continue; auto& b = box[t]; double d = len(b[1] - b[0]); int f = s.tiles[t].finest; if (f + 1 < DEPTH && 1.07 * d / 1180 > ERRORS[f + 1] * 1.02) { late++; tall = max(tall, d); }
            char m[400]; snprintf(m, 400, "%s{\"min\":[%.5f,%.5f,%.5f],\"max\":[%.5f,%.5f,%.5f],\"origin\":[%.0f,%.0f,%.0f],\"levels\":[", list.empty() ? "" : ",", b[0].x, b[0].y, b[0].z, b[1].x, b[1].y, b[1].z, origin[t][0], origin[t][1], origin[t][2]); list += m;
            for (int k = 0; k < DEPTH; k++) list += (k ? "," : "") + cells[t][k]; list += "]}";
        }
        if (list.empty()) continue; char m[60]; snprintf(m, 60, "%s{\"step\":%.10g,\"tiles\":[", firstGroup ? "" : ",", 1.0 / (1 << SIZES[z].bits)); firstGroup = false; j += m + list + "]}";
    }
    j += "],\"ground\":" + g + ",\"outer\":" + h + ",\"query\":" + q + ",\"blocks\":" + blocks; { std::ifstream k(string(argv[2]) + "/site.txt"); string mark; if (k >> mark) { if (mark.size() > 16 || mark.find_first_not_of("0123456789abcdef") != string::npos) { fprintf(stderr, "site.txt does not hold a mark\n"); return 1; } j += ",\"site\":\"" + mark + "\""; printf("mark of the plan %s\n", mark.c_str()); } }
    j += "}"; while ((12 + j.size()) % 16384) j += ' ';
    std::ofstream w(argv[3], std::ios::binary); w.write("VFORM003", 8); uint32_t l = j.size(); w.write((char*)&l, 4); w.write(j.data(), l); size_t at = 12 + l; while (at % 16) { w.put(0); at++; } w.write((char*)o.block.data(), o.block.size()); w.close();
    printf("tiles too large for their first merge: %zu, largest %.1f m; places off the grid %zu; tiles with too many points %zu\n%s: %.1f MB, index %.1f MB\n", late, tall, wide, many, argv[3], (at + o.block.size()) / 1e6, l / 1e6); said("all");
    return many || wide ? 1 : 0;
}
