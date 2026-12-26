#pragma once
#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <functional>
#include <map>
#include <mutex>
#include <numeric>
#include <set>
#include <sstream>
#include <string>
#include <sys/stat.h>
#include <thread>
#include <unordered_map>
#include <vector>

namespace brk {
using std::array; using std::function; using std::map; using std::max; using std::min; using std::pair; using std::string; using std::vector;

struct V {
    double x = 0, y = 0, z = 0;
    double& operator[](int i) { return i == 0 ? x : i == 1 ? y : z; }
    double operator[](int i) const { return i == 0 ? x : i == 1 ? y : z; }
};
inline V operator+(V a, V b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
inline V operator-(V a, V b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
inline V operator-(V a) { return {-a.x, -a.y, -a.z}; }
inline V operator*(V a, double s) { return {a.x * s, a.y * s, a.z * s}; }
inline double dot(V a, V b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
inline V cross(V a, V b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
inline double len(V a) { return std::sqrt(dot(a, a)); }
inline V unit(V a) { double l = len(a); return l > 1e-30 ? a * (1 / l) : V{0, 1, 0}; }
inline double flatLen(V a) { return std::hypot(a.x, a.z); }
inline double clamp(double v, double a, double b) { return v < a ? a : v > b ? b : v; }
constexpr double pi = 3.14159265358979323846;
inline double degrees(double r) { return r * 180 / pi; }

struct Random {
    uint64_t s;
    explicit Random(uint64_t seed = 1) : s(seed * 0x9E3779B97F4A7C15ull + 0x1234567) { next(); }
    uint64_t next() { s += 0x9E3779B97F4A7C15ull; uint64_t z = s; z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull; z = (z ^ (z >> 27)) * 0x94D049BB133111EBull; return z ^ (z >> 31); }
    double unit() { return (next() >> 11) * (1.0 / 9007199254740992.0); }
    double in(double a, double b) { return a + (b - a) * unit(); }
    size_t below(size_t n) { return n ? next() % n : 0; }
    V sphere() { double z = in(-1, 1), a = in(0, 2 * pi), r = std::sqrt(max(0.0, 1 - z * z)); return {r * std::cos(a), z, r * std::sin(a)}; }
    V hemisphere(V n) { V d = brk::unit(sphere() + n * 1.0001); return dot(d, n) > 0 ? d : -d; }
};

inline int hands() { static int k = [] { const char* t = getenv("BREAK_THREADS"); return t ? max(1, atoi(t)) : 4; }(); return k; }
inline void each(size_t n, const function<void(size_t)>& body, size_t chunk = 256) {
    int k = hands();
    if (k < 2 || n <= chunk) { for (size_t i = 0; i < n; i++) body(i); return; }
    std::atomic<size_t> at{0}; vector<std::thread> pool;
    for (int t = 0; t < k; t++) pool.emplace_back([&] { for (;;) { size_t a = at.fetch_add(chunk); if (a >= n) return; for (size_t i = a, b = min(n, a + chunk); i < b; i++) body(i); } });
    for (auto& t : pool) t.join();
}
inline string say(const char* f, ...) { char b[2048]; va_list a; va_start(a, f); vsnprintf(b, sizeof b, f, a); va_end(a); return b; }
inline double clockNow() { return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count(); }
inline void folder(const string& path) { string s; for (size_t i = 0; i <= path.size(); i++) { if (i == path.size() || path[i] == '/') { if (!s.empty()) mkdir(s.c_str(), 0775); } if (i < path.size()) s += path[i]; } }
inline bool there(const string& path) { struct stat s; return stat(path.c_str(), &s) == 0; }

struct Face { int a = 0, b = 0, c = 0; int operator[](int i) const { return i == 0 ? a : i == 1 ? b : c; } };
struct Box {
    double lo[3] = {1e30, 1e30, 1e30}, hi[3] = {-1e30, -1e30, -1e30};
    void add(V p) { for (int i = 0; i < 3; i++) { lo[i] = min(lo[i], p[i]); hi[i] = max(hi[i], p[i]); } }
    void add(const Box& b) { for (int i = 0; i < 3; i++) { lo[i] = min(lo[i], b.lo[i]); hi[i] = max(hi[i], b.hi[i]); } }
    void grow(double r) { for (int i = 0; i < 3; i++) { lo[i] -= r; hi[i] += r; } }
    V mid() const { return {(lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, (lo[2] + hi[2]) / 2}; }
    V span() const { return {hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]}; }
    double half() const { V s = span(); return s.x < 0 ? 0 : s.x * s.y + s.y * s.z + s.z * s.x; }
    bool meets(const Box& b) const { for (int i = 0; i < 3; i++) if (lo[i] > b.hi[i] || hi[i] < b.lo[i]) return false; return true; }
    bool holds(V p) const { for (int i = 0; i < 3; i++) if (p[i] < lo[i] || p[i] > hi[i]) return false; return true; }
};

struct Hit { double t = 1e30; int face = -1; double u = 0, v = 0; bool front = true; };

struct Tree {
    struct Node { float lo[3]; int32_t first; float hi[3]; int32_t count; };
    const vector<V>* p = nullptr; const vector<Face>* f = nullptr;
    vector<Node> node; vector<int> order;
    static float down(double v) { return std::nextafterf((float)v, -1e30f); }
    static float up(double v) { return std::nextafterf((float)v, 1e30f); }

    void build(const vector<V>& pts, const vector<Face>& fcs) {
        p = &pts; f = &fcs; size_t n = fcs.size(); order.resize(n); std::iota(order.begin(), order.end(), 0);
        node.clear(); if (!n) return;
        node.resize(2 * n + 2); std::atomic<int> used{1};
        struct Ref { float lo[3], hi[3]; int id; };
        vector<Ref> ref(n);
        each(n, [&](size_t i) { Box b; for (int k = 0; k < 3; k++) b.add(pts[fcs[i][k]]); for (int k = 0; k < 3; k++) { ref[i].lo[k] = down(b.lo[k]); ref[i].hi[k] = up(b.hi[k]); } ref[i].id = i; }, 8192);
        function<void(int, size_t, size_t, int)> grow = [&](int at, size_t a, size_t b, int deep) {
            float lo[3] = {1e30f, 1e30f, 1e30f}, hi[3] = {-1e30f, -1e30f, -1e30f}, cl[3] = {1e30f, 1e30f, 1e30f}, ch[3] = {-1e30f, -1e30f, -1e30f};
            for (size_t i = a; i < b; i++) for (int k = 0; k < 3; k++) { lo[k] = min(lo[k], ref[i].lo[k]); hi[k] = max(hi[k], ref[i].hi[k]); float c = 0.5f * (ref[i].lo[k] + ref[i].hi[k]); cl[k] = min(cl[k], c); ch[k] = max(ch[k], c); }
            Node& me = node[at]; for (int k = 0; k < 3; k++) { me.lo[k] = lo[k]; me.hi[k] = hi[k]; }
            auto leaf = [&] { me.first = (int)a; me.count = (int)(b - a); };
            if (b - a <= 4) { leaf(); return; }
            constexpr int bins = 16; int axis = -1, cut = 0; double best = 1e300;
            for (int k = 0; k < 3; k++) {
                double w = (double)ch[k] - cl[k]; if (w < 1e-9) continue;
                Box bb[bins]; size_t c[bins] = {};
                double s = bins * (1 - 1e-6) / w;
                for (size_t i = a; i < b; i++) { int q = (int)clamp((0.5 * ((double)ref[i].lo[k] + ref[i].hi[k]) - cl[k]) * s, 0, bins - 1); c[q]++; for (int j = 0; j < 3; j++) { bb[q].lo[j] = min(bb[q].lo[j], (double)ref[i].lo[j]); bb[q].hi[j] = max(bb[q].hi[j], (double)ref[i].hi[j]); } }
                double right[bins]; Box r; size_t rc = 0; for (int q = bins - 1; q > 0; q--) { r.add(bb[q]); rc += c[q]; right[q] = r.half() * rc; }
                Box l; size_t lc = 0; for (int q = 0; q < bins - 1; q++) { l.add(bb[q]); lc += c[q]; if (!lc || lc == b - a) continue; double cost = l.half() * lc + right[q + 1]; if (cost < best) { best = cost; axis = k; cut = q; } }
            }
            size_t m;
            if (axis < 0) m = (a + b) / 2;
            else {
                double w = (double)ch[axis] - cl[axis], s = bins * (1 - 1e-6) / w;
                auto it = std::partition(ref.begin() + a, ref.begin() + b, [&](const Ref& r) { return (int)clamp((0.5 * ((double)r.lo[axis] + r.hi[axis]) - cl[axis]) * s, 0, bins - 1) <= cut; });
                m = it - ref.begin(); if (m == a || m == b) m = (a + b) / 2;
            }
            int l = used.fetch_add(2); me.first = l; me.count = 0;
            if (deep < 5 && b - a > 20000 && hands() > 1) { std::thread t([&] { grow(l, a, m, deep + 1); }); grow(l + 1, m, b, deep + 1); t.join(); }
            else { grow(l, a, m, deep + 1); grow(l + 1, m, b, deep + 1); }
        };
        grow(0, 0, n, 0);
        for (size_t i = 0; i < n; i++) order[i] = ref[i].id;
        node.resize(used);
    }
    static bool slab(const Node& n, V o, V inv, double t0, double t1, double& in) {
        for (int k = 0; k < 3; k++) { double a = (n.lo[k] - o[k]) * inv[k], b = (n.hi[k] - o[k]) * inv[k]; if (a > b) std::swap(a, b); t0 = max(t0, a); t1 = min(t1, b); }
        in = t0; return t0 <= t1 * (1 + 1e-12);
    }
    bool strike(int id, V o, V d, double t0, double t1, Hit& h) const {
        const Face& q = (*f)[id]; V a = (*p)[q.a], e1 = (*p)[q.b] - a, e2 = (*p)[q.c] - a, s = cross(d, e2); double det = dot(e1, s);
        if (std::fabs(det) < 1e-300) return false;
        double iv = 1 / det; V w = o - a; double u = dot(w, s) * iv; if (u < 0 || u > 1) return false;
        V r = cross(w, e1); double v = dot(d, r) * iv; if (v < 0 || u + v > 1) return false;
        double t = dot(e2, r) * iv; if (t <= t0 || t >= t1) return false;
        h = {t, id, u, v, det > 0}; return true;
    }
    static V inverse(V d) { auto g = [](double v) { return 1 / (std::fabs(v) < 1e-300 ? (v < 0 ? -1e-300 : 1e-300) : v); }; return {g(d.x), g(d.y), g(d.z)}; }
    bool first(V o, V d, double t0, double t1, Hit& h, int skip = -1) const {
        if (node.empty()) return false;
        V inv = inverse(d); int stack[128], top = 0; stack[top++] = 0; bool got = false; double in;
        if (!slab(node[0], o, inv, t0, t1, in)) return false;
        while (top) {
            const Node& n = node[stack[--top]];
            if (!slab(n, o, inv, t0, t1, in)) continue;
            if (n.count) { for (int i = 0; i < n.count; i++) { int id = order[n.first + i]; Hit q; if (id != skip && strike(id, o, d, t0, t1, q)) { h = q; t1 = q.t; got = true; } } continue; }
            double a, b; bool l = slab(node[n.first], o, inv, t0, t1, a), r = slab(node[n.first + 1], o, inv, t0, t1, b);
            if (l && r) { stack[top++] = a < b ? n.first + 1 : n.first; stack[top++] = a < b ? n.first : n.first + 1; }
            else if (l) stack[top++] = n.first; else if (r) stack[top++] = n.first + 1;
        }
        return got;
    }
    bool blocked(V o, V d, double t0, double t1, int skip = -1) const {
        if (node.empty()) return false;
        V inv = inverse(d); int stack[128], top = 0; stack[top++] = 0; double in;
        while (top) {
            const Node& n = node[stack[--top]];
            if (!slab(n, o, inv, t0, t1, in)) continue;
            if (n.count) { for (int i = 0; i < n.count; i++) { int id = order[n.first + i]; Hit q; if (id != skip && strike(id, o, d, t0, t1, q)) return true; } continue; }
            stack[top++] = n.first; stack[top++] = n.first + 1;
        }
        return false;
    }
    void all(V o, V d, double t0, double t1, vector<Hit>& out) const {
        out.clear(); if (node.empty()) return;
        V inv = inverse(d); int stack[128], top = 0; stack[top++] = 0; double in;
        while (top) {
            const Node& n = node[stack[--top]];
            if (!slab(n, o, inv, t0, t1, in)) continue;
            if (n.count) { for (int i = 0; i < n.count; i++) { Hit q; if (strike(order[n.first + i], o, d, t0, t1, q)) out.push_back(q); } continue; }
            stack[top++] = n.first; stack[top++] = n.first + 1;
        }
        std::sort(out.begin(), out.end(), [](const Hit& a, const Hit& b) { return a.t < b.t; });
    }
    template <class Fn> void touching(const Box& b, Fn fn) const {
        if (node.empty()) return;
        int stack[128], top = 0; stack[top++] = 0;
        auto meets = [&](const Node& n) { for (int k = 0; k < 3; k++) if (n.lo[k] > b.hi[k] || n.hi[k] < b.lo[k]) return false; return true; };
        while (top) {
            const Node& n = node[stack[--top]]; if (!meets(n)) continue;
            if (n.count) { for (int i = 0; i < n.count; i++) fn(order[n.first + i]); continue; }
            stack[top++] = n.first; stack[top++] = n.first + 1;
        }
    }
    static V onFace(V q, V a, V b, V c) {
        V ab = b - a, ac = c - a, ap = q - a; double d1 = dot(ab, ap), d2 = dot(ac, ap); if (d1 <= 0 && d2 <= 0) return a;
        V bp = q - b; double d3 = dot(ab, bp), d4 = dot(ac, bp); if (d3 >= 0 && d4 <= d3) return b;
        double vc = d1 * d4 - d3 * d2; if (vc <= 0 && d1 >= 0 && d3 <= 0) return a + ab * (d1 / max(1e-300, d1 - d3));
        V cp = q - c; double d5 = dot(ab, cp), d6 = dot(ac, cp); if (d6 >= 0 && d5 <= d6) return c;
        double vb = d5 * d2 - d1 * d6; if (vb <= 0 && d2 >= 0 && d6 <= 0) return a + ac * (d2 / max(1e-300, d2 - d6));
        double va = d3 * d6 - d5 * d4; if (va <= 0 && d4 - d3 >= 0 && d5 - d6 >= 0) return b + (c - b) * ((d4 - d3) / max(1e-300, (d4 - d3) + (d5 - d6)));
        double k = 1 / max(1e-300, va + vb + vc); return a + ab * (vb * k) + ac * (vc * k);
    }
    template <class Ok> int closest(V q, double reach, V& at, Ok ok) const {
        if (node.empty()) return -1;
        int stack[128], top = 0; stack[top++] = 0; double best = reach * reach; int id = -1;
        auto gap = [&](const Node& n) { double s = 0; for (int k = 0; k < 3; k++) { double d = max(0.0, max((double)n.lo[k] - q[k], q[k] - (double)n.hi[k])); s += d * d; } return s; };
        while (top) {
            const Node& n = node[stack[--top]]; if (gap(n) > best) continue;
            if (n.count) { for (int i = 0; i < n.count; i++) { int w = order[n.first + i]; if (!ok(w)) continue; const Face& t = (*f)[w]; V c = onFace(q, (*p)[t.a], (*p)[t.b], (*p)[t.c]); double d = dot(c - q, c - q); if (d < best) { best = d; id = w; at = c; } } continue; }
            double a = gap(node[n.first]), b = gap(node[n.first + 1]);
            stack[top++] = a < b ? n.first + 1 : n.first; stack[top++] = a < b ? n.first : n.first + 1;
        }
        return id;
    }
    int closest(V q, double reach, V& at) const { return closest(q, reach, at, [](int) { return true; }); }
};

struct Json {
    enum Kind { none, number, text, list, dict } kind = none;
    double num = 0; string str; vector<Json> items; map<string, Json> keys;
    const Json& operator[](const string& k) const { static Json empty; auto i = keys.find(k); return i == keys.end() ? empty : i->second; }
    const Json& operator[](size_t i) const { static Json empty; return i < items.size() ? items[i] : empty; }
    size_t size() const { return kind == dict ? keys.size() : items.size(); }
    explicit operator bool() const { return kind != none; }
    static Json parse(const string& s) { size_t i = 0; return value(s, i); }
    static void gap(const string& s, size_t& i) { while (i < s.size() && isspace((unsigned char)s[i])) i++; }
    static Json value(const string& s, size_t& i) {
        Json j; gap(s, i); if (i >= s.size()) return j;
        if (s[i] == '{') { j.kind = dict; i++; for (;;) { gap(s, i); if (i >= s.size() || s[i] == '}') { i++; break; } if (s[i] == ',') { i++; continue; } Json k = value(s, i); gap(s, i); if (i < s.size() && s[i] == ':') i++; j.keys[k.str] = value(s, i); } }
        else if (s[i] == '[') { j.kind = list; i++; for (;;) { gap(s, i); if (i >= s.size() || s[i] == ']') { i++; break; } if (s[i] == ',') { i++; continue; } j.items.push_back(value(s, i)); } }
        else if (s[i] == '"') { j.kind = text; i++; while (i < s.size() && s[i] != '"') { if (s[i] == '\\' && i + 1 < s.size()) i++; j.str += s[i++]; } i++; }
        else if (isdigit((unsigned char)s[i]) || s[i] == '-') { j.kind = number; char* e; j.num = strtod(s.c_str() + i, &e); i = e - s.c_str(); }
        else { while (i < s.size() && isalpha((unsigned char)s[i])) j.str += s[i++]; if (j.str.empty()) i++; if (j.str == "true") { j.kind = number; j.num = 1; } if (j.str == "false") j.kind = number; }
        return j;
    }
    static Json file(const string& path) { std::ifstream f(path); std::stringstream b; b << f.rdbuf(); return parse(b.str()); }
};

struct Place { string what, name; V at; double nx = 0, nz = 0, width = 0, height = 0; string owner; };
enum class Stuff { unknown, rock, scree, block, earth, road, dressed, rubble, paving, timber, roof, water, plaster, metal, skirt };
inline Stuff stuffNamed(string s) {
    for (auto& c : s) c = tolower(c);
    static const map<string, Stuff> exact = {{"cliff", Stuff::rock}, {"broken", Stuff::rock}, {"cut", Stuff::rock}, {"scree", Stuff::scree}, {"soil", Stuff::earth}, {"turf", Stuff::earth}, {"road", Stuff::road}, {"bed", Stuff::water}, {"wall_face", Stuff::rubble}, {"lower_course", Stuff::rubble}, {"wall_top", Stuff::paving}, {"paving", Stuff::paving}, {"step", Stuff::paving}, {"roof", Stuff::roof}, {"timber", Stuff::timber}, {"opening", Stuff::dressed}, {"block", Stuff::block}, {"dressed", Stuff::dressed}, {"rubble", Stuff::rubble}, {"lead", Stuff::roof}, {"underside", Stuff::skirt}, {"slab", Stuff::rock}, {"boulders", Stuff::scree}, {"coarse_scree", Stuff::scree}, {"fine_scree", Stuff::scree}, {"gravel", Stuff::scree}, {"brush", Stuff::earth}, {"forest", Stuff::earth}, {"mud", Stuff::earth}, {"bog", Stuff::earth}, {"snow", Stuff::earth}, {"bed_shallow", Stuff::water}, {"bed_deep", Stuff::water}, {"thatch", Stuff::roof}};
    auto known = exact.find(s); if (known != exact.end()) return known->second;
    auto has = [&](const char* w) { return s.find(w) != string::npos; };
    if (has("skirt") || has("border") || has("frozen")) return Stuff::skirt;
    if (has("scree") || has("talus") || has("gravel")) return Stuff::scree;
    if (has("loose") || has("boulder") || has("fallen")) return Stuff::block;
    if (has("water") || has("stream") || has("bed")) return Stuff::water;
    if (has("roof") || has("slate") || has("shingle") || has("thatch") || has("lead")) return Stuff::roof;
    if (has("timber") || has("wood") || has("beam") || has("plank") || has("door")) return Stuff::timber;
    if (has("pav") || has("cobble") || has("floor") || has("flag") || has("stair") || has("step")) return Stuff::paving;
    if (has("dressed") || has("ashlar") || has("quoin")) return Stuff::dressed;
    if (has("rubble") || has("wall") || has("mason") || has("stone")) return Stuff::rubble;
    if (has("plaster") || has("render")) return Stuff::plaster;
    if (has("iron") || has("metal") || has("chain")) return Stuff::metal;
    if (has("road") || has("track") || has("path")) return Stuff::road;
    if (has("earth") || has("soil") || has("ground") || has("grass") || has("turf") || has("field")) return Stuff::earth;
    if (has("rock") || has("crag") || has("cliff")) return Stuff::rock;
    return Stuff::unknown;
}
inline const char* stuffName(Stuff s) { static const char* n[] = {"unknown", "rock", "scree", "loose block", "earth", "road", "dressed stone", "rubble stone", "paving", "timber", "roof", "water bed", "plaster", "metal", "skirt"}; return n[(int)s]; }
inline bool made(Stuff s) { return s == Stuff::dressed || s == Stuff::rubble || s == Stuff::paving || s == Stuff::timber || s == Stuff::roof || s == Stuff::plaster || s == Stuff::metal; }
inline bool natural(Stuff s) { return s == Stuff::rock || s == Stuff::scree || s == Stuff::block || s == Stuff::earth || s == Stuff::water; }
inline bool judged(Stuff s) { return s != Stuff::skirt; }

struct Bend { V at; double width = 0, height = 0; };
struct Way { string name, part; vector<Bend> line; };
struct Frame { V at; double turn = 0, tilt = 0, size = 1; };
struct Copies { string name, part, kind; vector<V> p; vector<Face> f; vector<Frame> frames; };
inline V placed(const Frame& m, V q) { q = q * m.size; double c = std::cos(m.tilt), s = std::sin(m.tilt); V a{q.x, q.y * c - q.z * s, q.y * s + q.z * c}; c = std::cos(m.turn); s = std::sin(m.turn); return V{a.x * c + a.z * s, a.y, a.z * c - a.x * s} + m.at; }

struct World {
    string path; vector<Copies> copies; vector<Way> ways;
    vector<V> p; vector<Face> f; vector<uint8_t> kind; vector<int> tag;
    map<int, string> kindName, tagName, kindOwner, tagOwner; map<int, Stuff> kindStuff;
    vector<Place> places;
    vector<V> n; vector<double> area; Tree tree; Box box;

    V at(int face, double u, double v) const { const Face& q = f[face]; return p[q.a] + (p[q.b] - p[q.a]) * u + (p[q.c] - p[q.a]) * v; }
    V mid(int face) const { const Face& q = f[face]; return (p[q.a] + p[q.b] + p[q.c]) * (1.0 / 3); }
    Stuff stuff(int face) const { auto i = kindStuff.find(kind[face]); return i == kindStuff.end() ? Stuff::unknown : i->second; }
    bool named() const { return !kindName.empty(); }
    string owner(int face) const {
        if (face < 0 || face >= (int)f.size()) return "?";
        auto t = tagOwner.find(tag[face]); if (tag[face] > 0 && t != tagOwner.end() && !t->second.empty()) return t->second;
        switch (stuff(face)) { case Stuff::rock: case Stuff::scree: return "rock"; case Stuff::earth: case Stuff::road: return "terrain"; case Stuff::water: return "wild"; case Stuff::block: return "blocks"; case Stuff::skirt: return "lead"; default: break; }
        auto k = kindOwner.find(kind[face]); if (k != kindOwner.end() && !k->second.empty()) return k->second;
        return "?";
    }
    string name(int face) const {
        if (face < 0 || face >= (int)f.size()) return "?";
        auto k = kindName.find(kind[face]); auto t = tagName.find(tag[face]);
        string a = k == kindName.end() ? say("kind %d", kind[face]) : k->second, b = t == tagName.end() ? say("tag %d", tag[face]) : t->second;
        return a + "/" + b;
    }
    int addPoint(V q) { p.push_back(q); return (int)p.size() - 1; }
    int addFace(int a, int b, int c, int k = 0, int t = 0) { f.push_back({a, b, c}); kind.push_back((uint8_t)k); tag.push_back(t); return (int)f.size() - 1; }

    void ready(bool withTree = true) {
        n.resize(f.size()); area.resize(f.size()); box = Box();
        for (auto& q : p) box.add(q);
        each(f.size(), [&](size_t i) { V c = cross(p[f[i].b] - p[f[i].a], p[f[i].c] - p[f[i].a]); double l = len(c); area[i] = l / 2; n[i] = l > 1e-30 ? c * (1 / l) : V{0, 0, 0}; }, 8192);
        if (withTree) tree.build(p, f);
    }
    void read(const string& where) {
        path = where; std::ifstream i(where, std::ios::binary); char m[4] = {};
        if (i) i.read(m, 4);
        if (i && !memcmp(m, "VMSH", 4)) {
            uint32_t nv = 0, nf = 0; i.read((char*)&nv, 4); i.read((char*)&nf, 4);
            p.resize(nv); f.resize(nf); kind.resize(nf); tag.resize(nf);
            i.read((char*)p.data(), 24ull * nv); i.read((char*)f.data(), 12ull * nf); i.read((char*)kind.data(), nf); i.read((char*)tag.data(), 4ull * nf);
            if (!i) { fprintf(stderr, "%s is cut short\n", where.c_str()); exit(1); }
        } else {
            std::ifstream a(where + ".points", std::ios::binary | std::ios::ate), b(where + ".faces", std::ios::binary | std::ios::ate), c(where + ".parts");
            if (!a || !b) { fprintf(stderr, "cannot read %s\n", where.c_str()); exit(1); }
            vector<float> q((size_t)a.tellg() / 4); a.seekg(0); a.read((char*)q.data(), q.size() * 4); p.resize(q.size() / 3); for (size_t k = 0; k < p.size(); k++) p[k] = {q[3 * k], q[3 * k + 1], q[3 * k + 2]};
            f.resize((size_t)b.tellg() / 12); b.seekg(0); b.read((char*)f.data(), f.size() * 12); kind.assign(f.size(), 0); tag.assign(f.size(), 0);
            string line; int id = 0; while (std::getline(c, line)) { std::istringstream s(line); size_t x, y; string nm; s >> x >> y; std::getline(s, nm); id++; tagName[id] = nm.empty() ? "?" : nm.substr(1); for (size_t k = x; k < y && k < f.size(); k++) tag[k] = id; }
        }
        for (auto& t : f) for (int k = 0; k < 3; k++) if (t[k] < 0 || t[k] >= (int)p.size()) { fprintf(stderr, "%s: face points outside the vertex list\n", where.c_str()); exit(1); }
        string stem = where; size_t dir = stem.find_last_of('/'), dot = stem.find_last_of('.'); if (dot != string::npos && (dir == string::npos || dot > dir)) stem = stem.substr(0, dot);
        string home = dir == string::npos ? "." : where.substr(0, dir);
        for (auto& g : {stem + ".names", home + "/world.names"}) if (there(g)) { readNames(g); break; }
        for (auto& g : {stem + ".places", home + "/world.places"}) if (there(g)) { readPlaces(g); break; }
        for (auto& g : {stem + ".copies", home + "/world.copies"}) if (there(g)) { readCopies(g); break; }
        for (auto& g : {stem + ".ways", home + "/world.ways"}) if (there(g)) { readWays(g); break; }
    }
    void readNames(const string& where) {
        std::ifstream i(where); string line;
        while (std::getline(i, line)) { std::istringstream s(line); string w, nm, own; int id; if (!(s >> w >> id >> nm)) continue; std::getline(s, own); size_t k = own.find_first_not_of(' '); own = k == string::npos ? "" : own.substr(k); if (w == "kind") { kindName[id] = nm; kindOwner[id] = own; kindStuff[id] = stuffNamed(nm); } else if (w == "tag") { tagName[id] = nm; tagOwner[id] = own; } }
        if (!kindName.count(255)) { kindName[255] = "underside"; kindStuff[255] = Stuff::skirt; kindOwner[255] = "lead"; }
    }
    void readWays(const string& where) {
        std::ifstream i(where); string line;
        while (std::getline(i, line)) { std::istringstream s(line); Way y; if (!(s >> y.name >> y.part)) continue; string q; while (s >> q) { Bend b; if (sscanf(q.c_str(), "%lf,%lf,%lf,%lf,%lf", &b.at.x, &b.at.y, &b.at.z, &b.width, &b.height) >= 3) y.line.push_back(b); } if (!y.line.empty()) ways.push_back(y); }
    }
    void readCopies(const string& where) {
        Json j = Json::file(where);
        for (auto& c : j.items) {
            Copies k; k.name = c["name"].str; k.part = c["part"].str; k.kind = c["kind"].str;
            for (auto& q : c["points"].items) k.p.push_back({q[(size_t)0].num, q[(size_t)1].num, q[(size_t)2].num});
            for (auto& q : c["faces"].items) k.f.push_back({(int)q[(size_t)0].num, (int)q[(size_t)1].num, (int)q[(size_t)2].num});
            for (auto& q : c["frames"].items) k.frames.push_back({{q[(size_t)0].num, q[(size_t)1].num, q[(size_t)2].num}, q[(size_t)3].num, q[(size_t)4].num, q.size() > 5 ? q[(size_t)5].num : 1});
            copies.push_back(std::move(k));
        }
    }
    void readPlaces(const string& where) {
        std::ifstream i(where); string line;
        while (std::getline(i, line)) { std::istringstream s(line); Place q; if (!(s >> q.what >> q.name >> q.at.x >> q.at.y >> q.at.z)) continue; s >> q.nx >> q.nz >> q.width >> q.height; std::getline(s, q.owner); size_t k = q.owner.find_first_not_of(' '); q.owner = k == string::npos ? "" : q.owner.substr(k); places.push_back(q); }
    }
    void save(const string& where) const {
        std::ofstream o(where, std::ios::binary); uint32_t nv = p.size(), nf = f.size();
        o.write("VMSH", 4); o.write((char*)&nv, 4); o.write((char*)&nf, 4); o.write((char*)p.data(), 24ull * nv); o.write((char*)f.data(), 12ull * nf); o.write((char*)kind.data(), nf); o.write((char*)tag.data(), 4ull * nf);
    }
    void addBox(V lo, V hi, int k = 0, int t = 0, double turn = 0) {
        V c = (lo + hi) * 0.5; int b = p.size();
        for (int i = 0; i < 8; i++) { V q{i & 1 ? hi.x : lo.x, i & 2 ? hi.y : lo.y, i & 4 ? hi.z : lo.z}; double x = q.x - c.x, z = q.z - c.z; q.x = c.x + x * std::cos(turn) - z * std::sin(turn); q.z = c.z + x * std::sin(turn) + z * std::cos(turn); p.push_back(q); }
        static const int s[6][4] = {{0, 2, 3, 1}, {4, 5, 7, 6}, {0, 1, 5, 4}, {2, 6, 7, 3}, {0, 4, 6, 2}, {1, 3, 7, 5}};
        for (auto& q : s) { addFace(b + q[0], b + q[1], b + q[2], k, t); addFace(b + q[0], b + q[2], b + q[3], k, t); }
    }
    void addGround(double x0, double z0, double x1, double z1, double step, const function<double(double, double)>& h, int k = 0, int t = 0) {
        int nx = max(1, (int)std::lround((x1 - x0) / step)), nz = max(1, (int)std::lround((z1 - z0) / step)), b = p.size();
        for (int j = 0; j <= nz; j++) for (int i = 0; i <= nx; i++) { double x = x0 + (x1 - x0) * i / nx, z = z0 + (z1 - z0) * j / nz; p.push_back({x, h(x, z), z}); }
        for (int j = 0; j < nz; j++) for (int i = 0; i < nx; i++) { int a = b + j * (nx + 1) + i, c = a + nx + 1; addFace(a, c, a + 1, k, t); addFace(a + 1, c, c + 1, k, t); }
    }
    bool inAir(V q, uint64_t seed = 7) const {
        Random r(seed); int air = 0, solid = 0;
        for (int i = 0; i < 9 && air < 5 && solid < 5; i++) { V d = r.sphere(); if (i == 0) d = unit(V{0.013, 1, 0.021}); Hit h; if (!tree.first(q, d, 1e-9, 1e9, h) || h.front) air++; else solid++; }
        return air > solid;
    }
};

struct Cross { float y; int32_t face; bool top() const { return face >= 0; } int id() const { return face >= 0 ? face : ~face; } };
struct Columns {
    double x0 = 0, z0 = 0, step = 0.25; int nx = 0, nz = 0; vector<uint32_t> start; vector<Cross> hit;
    double x(int i) const { return x0 + (i + 0.5003717) * step; }
    double z(int j) const { return z0 + (j + 0.4996173) * step; }
    int cell(int i, int j) const { return j * nx + i; }
    const Cross* begin(int c) const { return hit.data() + start[c]; }
    const Cross* end(int c) const { return hit.data() + start[c + 1]; }
    int size(int c) const { return start[c + 1] - start[c]; }
    void build(const World& w, double ax, double az, double bx, double bz, double s, const function<bool(int)>& take = nullptr) {
        x0 = ax; z0 = az; step = s; nx = max(1, (int)std::ceil((bx - ax) / s)); nz = max(1, (int)std::ceil((bz - az) / s));
        vector<std::atomic<uint32_t>> count((size_t)nx * nz + 1); for (auto& c : count) c = 0;
        auto sweep = [&](size_t id, auto put) {
            if (take && !take((int)id)) return;
            const Face& q = w.f[id]; V a = w.p[q.a], b = w.p[q.b], c = w.p[q.c];
            double lx = min(a.x, min(b.x, c.x)), hx = max(a.x, max(b.x, c.x)), lz = min(a.z, min(b.z, c.z)), hz = max(a.z, max(b.z, c.z));
            int i0 = max(0, (int)std::floor((lx - x0) / step) - 1), i1 = min(nx - 1, (int)std::floor((hx - x0) / step) + 1), j0 = max(0, (int)std::floor((lz - z0) / step) - 1), j1 = min(nz - 1, (int)std::floor((hz - z0) / step) + 1);
            if (i0 > i1 || j0 > j1) return;
            double turn = (b.z - a.z) * (c.x - a.x) - (b.x - a.x) * (c.z - a.z); if (turn == 0) return;
            auto side = [](const V& s, const V& t, double x, double z) { bool swap = t.x < s.x || (t.x == s.x && t.z < s.z); const V &u = swap ? t : s, &v = swap ? s : t; double e = (v.z - u.z) * (x - u.x) - (v.x - u.x) * (z - u.z); return swap ? -e : e; };
            double sg = turn > 0 ? 1 : -1;
            for (int j = j0; j <= j1; j++) for (int i = i0; i <= i1; i++) {
                double px = x(i), pz = z(j), wc = sg * side(a, b, px, pz), wa = sg * side(b, c, px, pz), wb = sg * side(c, a, px, pz);
                if (wa < 0 || wb < 0 || wc < 0) continue;
                double y = (wa * a.y + wb * b.y + wc * c.y) / max(1e-300, wa + wb + wc);
                put(cell(i, j), (float)y, turn > 0 ? (int)id : ~(int)id);
            }
        };
        each(w.f.size(), [&](size_t id) { sweep(id, [&](int c, float, int) { count[c]++; }); }, 4096);
        start.assign((size_t)nx * nz + 1, 0); uint64_t total = 0; for (size_t c = 0; c < (size_t)nx * nz; c++) { start[c] = (uint32_t)total; total += count[c]; } start[(size_t)nx * nz] = (uint32_t)total;
        hit.resize(total); for (size_t c = 0; c < (size_t)nx * nz; c++) count[c] = start[c];
        each(w.f.size(), [&](size_t id) { sweep(id, [&](int c, float y, int fc) { hit[count[c]++] = {y, fc}; }); }, 4096);
        each((size_t)nx * nz, [&](size_t c) { std::sort(hit.begin() + start[c], hit.begin() + start[c + 1], [](const Cross& a, const Cross& b) { return a.y > b.y; }); }, 4096);
    }
};

struct Cluster { V mid; Box box; double weight = 0; vector<int> members; };
inline vector<Cluster> clusters(const vector<V>& at, const vector<double>& weight, double gap) {
    size_t n = at.size(); vector<int> up(n); std::iota(up.begin(), up.end(), 0);
    function<int(int)> top = [&](int i) { while (up[i] != i) { up[i] = up[up[i]]; i = up[i]; } return i; };
    struct Key { int64_t x, y, z; bool operator==(const Key& o) const { return x == o.x && y == o.y && z == o.z; } };
    struct Mix { size_t operator()(const Key& k) const { return (size_t)(k.x * 73856093) ^ (size_t)(k.y * 19349663) ^ (size_t)(k.z * 83492791); } };
    std::unordered_map<Key, vector<int>, Mix> cell; auto key = [&](V q) { return Key{(int64_t)std::floor(q.x / gap), (int64_t)std::floor(q.y / gap), (int64_t)std::floor(q.z / gap)}; };
    for (size_t i = 0; i < n; i++) { auto& c = cell[key(at[i])]; if (!c.empty()) up[top((int)i)] = top(c[0]); if (c.size() < 64) c.push_back((int)i); }
    for (auto& [k, c] : cell) for (int a = -1; a <= 1; a++) for (int b = -1; b <= 1; b++) for (int d = -1; d <= 1; d++) { if (!a && !b && !d) continue; auto it = cell.find({k.x + a, k.y + b, k.z + d}); if (it == cell.end()) continue; for (int i : c) { bool done = false; for (int j : it->second) if (len(at[i] - at[j]) <= gap) { up[top(i)] = top(j); done = true; break; } if (done) break; } }
    map<int, Cluster> g; for (size_t i = 0; i < n; i++) { auto& c = g[top((int)i)]; double w = weight.empty() ? 1 : weight[i]; c.mid = c.mid + at[i] * w; c.weight += w; c.box.add(at[i]); c.members.push_back((int)i); }
    vector<Cluster> out; for (auto& [k, c] : g) { c.mid = c.weight > 0 ? c.mid * (1 / c.weight) : c.box.mid(); out.push_back(std::move(c)); }
    std::sort(out.begin(), out.end(), [](const Cluster& a, const Cluster& b) { return a.weight > b.weight; });
    return out;
}

enum Grade { small = 1, bad = 2, blocks = 3 };
struct Fault { string check; int grade = small; V at; double size = 0; string what, owner; int face = -1; V eye; bool seen = false; };
struct Report {
    vector<Fault> list; vector<pair<string, string>> numbers; std::mutex lock;
    void fault(const string& check, int grade, V at, double size, const string& what, const string& owner = "?", int face = -1) { std::lock_guard<std::mutex> g(lock); Fault q; q.check = check; q.grade = grade; q.at = at; q.size = size; q.what = what; q.owner = owner; q.face = face; list.push_back(q); }
    void number(const string& name, double value, const char* f = "%.4g") { std::lock_guard<std::mutex> g(lock); numbers.push_back({name, say(f, value)}); }
    void text(const string& name, const string& value) { std::lock_guard<std::mutex> g(lock); numbers.push_back({name, value}); }
    size_t count(const string& check) const { size_t k = 0; for (auto& q : list) k += q.check.rfind(check, 0) == 0; return k; }
    bool found(const string& check, V at, double reach) const { for (auto& q : list) if (q.check.rfind(check, 0) == 0 && len(q.at - at) <= reach) return true; return false; }
};

struct Job {
    World& w; Report& r; Json plan; map<string, string> opt; string out;
    double get(const string& k, double d) const { auto i = opt.find(k); return i == opt.end() ? d : atof(i->second.c_str()); }
    string get(const string& k, const string& d) const { auto i = opt.find(k); return i == opt.end() ? d : i->second; }
    Box castle() const { Box b; const Json& ring = plan["ring"]; for (auto& q : ring.items) b.add(V{q[(size_t)0].num, 0, q[(size_t)1].num}); if (b.lo[0] > b.hi[0]) b = w.box; b.lo[1] = w.box.lo[1]; b.hi[1] = w.box.hi[1]; return b; }
    bool insideRing(double x, double z) const { const auto& r = plan["ring"].items; bool in = false; for (size_t i = 0, j = r.size() - 1; i < r.size(); j = i++) { double xi = r[i][(size_t)0].num, zi = r[i][(size_t)1].num, xj = r[j][(size_t)0].num, zj = r[j][(size_t)1].num; if ((zi > z) != (zj > z) && x < (xj - xi) * (z - zi) / (zj - zi) + xi) in = !in; } return in; }
};

inline bool viewOf(const World& w, V at, V facing, double far, V& eye) {
    Random r(11); V best = at; double score = -1; V n = len(facing) > 0.1 ? unit(facing) : V{0, 0.4, 1};
    for (int i = 0; i < 160; i++) {
        V d = i == 0 ? n : unit(n * (i < 80 ? 1.0 : 0.2) + r.sphere() * (i < 80 ? 0.9 : 1.0)); if (d.y < -0.5) d.y = -d.y;
        double reach = far; Hit h; V from = at + n * 0.02; if (w.tree.first(from, d, 0.01, far + 0.3, h)) reach = h.t - 0.3; if (reach < 0.4) continue;
        double s = min(1.0, reach / far) + 0.45 * max(0.0, dot(d, n)) - 0.3 * std::fabs(d.y - 0.15); if (s > score) { score = s; best = from + d * reach; }
    }
    eye = best; return score > 0;
}

struct Check { string name, says; function<void(Job&)> run; function<bool()> test; };
inline vector<Check>& checks() { static vector<Check> c; return c; }
struct Enlist { Enlist(string n, string s, function<void(Job&)> r, function<bool()> t) { checks().push_back({n, s, r, t}); } };
struct Exam {
    string name; int bad = 0; explicit Exam(string n) : name(n) {}
    void expect(bool ok, const string& what) { fprintf(stderr, "  %s %s: %s\n", ok ? "ok  " : "FAIL", name.c_str(), what.c_str()); if (!ok) bad++; }
    bool done() const { return bad == 0; }
};
}
