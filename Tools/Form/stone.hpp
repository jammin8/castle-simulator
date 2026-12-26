#pragma once
#include <atomic>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <map>
#include <set>
#include <mutex>
#include <sstream>
#include <string>
#include <thread>
#include <unordered_map>
#include "net.hpp"

namespace stone {
using std::array; using std::map; using std::max; using std::min; using std::pair; using std::string;

struct V3 { double x = 0, y = 0, z = 0; };
inline V3 operator+(V3 a, V3 b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
inline V3 operator-(V3 a, V3 b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
inline V3 operator*(V3 a, double s) { return {a.x * s, a.y * s, a.z * s}; }
inline double dot(V3 a, V3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
inline V3 cross(V3 a, V3 b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
inline double len(V3 a) { return std::sqrt(dot(a, a)); }
inline V3 unit(V3 a) { double l = len(a); return l > 1e-30 ? a * (1 / l) : V3{0, 1, 0}; }
struct V2 { double x = 0, y = 0; };
inline V2 operator+(V2 a, V2 b) { return {a.x + b.x, a.y + b.y}; }
inline V2 operator-(V2 a, V2 b) { return {a.x - b.x, a.y - b.y}; }
inline V2 operator*(V2 a, double s) { return {a.x * s, a.y * s}; }
inline double dot(V2 a, V2 b) { return a.x * b.x + a.y * b.y; }
inline double cross(V2 a, V2 b) { return a.x * b.y - a.y * b.x; }
inline double len(V2 a) { return std::hypot(a.x, a.y); }
inline V2 unit(V2 a) { double l = len(a); return l > 1e-30 ? a * (1 / l) : V2{1, 0}; }
inline double mix(double a, double b, double t) { return a + (b - a) * t; }
inline double clamp(double v, double a, double b) { return v < a ? a : v > b ? b : v; }
inline double smooth(double a, double b, double x) { double t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); }
inline Pt fix(V2 a) { return Pt((int64_t)std::llround(a.x * grain), (int64_t)std::llround(a.y * grain)); }
inline V2 real(const Pt& a) { return {a.x / grain, a.y / grain}; }

inline uint32_t scramble(uint32_t v) { v = (v ^ (v >> 15)) * 0x2c1b3c6du; v = (v ^ (v >> 12)) * 0x297a2d39u; return v ^ (v >> 15); }
inline uint32_t hashed(int a, int b, int c, int s) { return scramble(uint32_t(a) * 73856093u ^ uint32_t(b) * 19349663u ^ uint32_t(c) * 83492791u ^ uint32_t(s) * 2654435761u); }
inline uint32_t hashed(const string& s) { uint32_t h = 2166136261u; for (char c : s) h = (h ^ (uint8_t)c) * 16777619u; return scramble(h); }
struct Rand {
    uint64_t s;
    explicit Rand(uint64_t seed) : s(seed * 0x9E3779B97F4A7C15ull + 0x1234567) { next(); }
    uint64_t next() { s += 0x9E3779B97F4A7C15ull; uint64_t z = s; z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull; z = (z ^ (z >> 27)) * 0x94D049BB133111EBull; return z ^ (z >> 31); }
    double unit() { return (next() >> 11) * (1.0 / 9007199254740992.0); }
    double in(double a, double b) { return a + (b - a) * unit(); }
    double bell() { return (unit() + unit() + unit()) / 1.5 - 1; }
};
inline double noise(V3 p, int s) {
    double fx = std::floor(p.x), fy = std::floor(p.y), fz = std::floor(p.z); int i = fx, j = fy, k = fz; double u = p.x - fx, v = p.y - fy, w = p.z - fz;
    u = u * u * (3 - 2 * u); v = v * v * (3 - 2 * v); w = w * w * (3 - 2 * w);
    auto r = [&](int a, int b, int c) { return (hashed(i + a, j + b, k + c, s) >> 8) / 16777216.0; };
    return mix(mix(mix(r(0, 0, 0), r(1, 0, 0), u), mix(r(0, 1, 0), r(1, 1, 0), u), v), mix(mix(r(0, 0, 1), r(1, 0, 1), u), mix(r(0, 1, 1), r(1, 1, 1), u), v), w) * 2 - 1;
}

struct Js {
    int type = 0; double num = 0; string str; vector<Js> arr; vector<pair<string, Js>> obj;
    const Js* get(const string& k) const { for (auto& q : obj) if (q.first == k) return &q.second; return nullptr; }
    static Js parse(const char*& c) {
        auto skip = [&] { while (*c && (*c == ' ' || *c == '\n' || *c == '\t' || *c == '\r' || *c == ',' || *c == ':')) c++; };
        Js j; skip();
        if (*c == '{') { j.type = 4; c++; for (skip(); *c && *c != '}'; skip()) { Js k = parse(c); skip(); j.obj.push_back({k.str, parse(c)}); } if (*c) c++; }
        else if (*c == '[') { j.type = 3; c++; for (skip(); *c && *c != ']'; skip()) j.arr.push_back(parse(c)); if (*c) c++; }
        else if (*c == '"') { j.type = 2; c++; while (*c && *c != '"') { if (*c == '\\' && c[1]) c++; j.str += *c++; } if (*c) c++; }
        else if (!strncmp(c, "true", 4)) { j.type = 1; j.num = 1; c += 4; }
        else if (!strncmp(c, "false", 5)) { j.type = 1; c += 5; }
        else if (!strncmp(c, "null", 4)) c += 4;
        else { char* e; j.type = 1; j.num = strtod(c, &e); if (e == c) { fprintf(stderr, "stone.json is broken near: %.40s\n", c); exit(1); } c = e; }
        return j;
    }
};

struct Style {
    string name, lay = "rubble";
    double course = 0.30, vary = 0.2, wide0 = 0.28, wide1 = 0.75, high0 = 0.12, high1 = 0.34, joint = 0.016, sink = 0.014, edge = 0.018, wear = 0.010, chip = 0.12, proud = 0.008, lean = 0.012,
        belly = 0.004, rough = 0.0035, wave = 0.012, round = 0.012, quoin0 = 0.34, quoin1 = 0.62, ring = 0.45, ring2 = 0, wedge = 0.27, step = 0.17, lost = 0, pins = 0, warp = 0.012, tread = 0, ruts = 0, thick = 0,
        shake = 0.004, reach = 0.14, limit = 17, big = 1, foot = -1000, gauge = 1.44,
        hole = 1, slip = 0, heave = 0.05, skew = 0.02, patch = 4, mixed = 1, tall = 0.09, corner = 0.3, age = 0, worn = 0.55, nick = 0, tight = 0, spall = 0, bare = 0.5, gone = 1.7, lap = 0, fine = 1, bald = 0, way = 0, sag = 0, drop = 0, crack = 0, mend = 0;
    void read(const Js& j) {
        static const vector<pair<const char*, double Style::*>> keys = {
            {"course", &Style::course}, {"vary", &Style::vary}, {"wide0", &Style::wide0}, {"wide1", &Style::wide1}, {"high0", &Style::high0}, {"high1", &Style::high1}, {"joint", &Style::joint}, {"sink", &Style::sink}, {"edge", &Style::edge},
            {"wear", &Style::wear}, {"chip", &Style::chip}, {"proud", &Style::proud}, {"lean", &Style::lean}, {"belly", &Style::belly}, {"rough", &Style::rough}, {"wave", &Style::wave}, {"round", &Style::round}, {"quoin0", &Style::quoin0},
            {"quoin1", &Style::quoin1}, {"ring", &Style::ring}, {"ring2", &Style::ring2}, {"wedge", &Style::wedge}, {"step", &Style::step}, {"lost", &Style::lost}, {"pins", &Style::pins}, {"warp", &Style::warp}, {"tread", &Style::tread},
            {"ruts", &Style::ruts}, {"thick", &Style::thick}, {"shake", &Style::shake}, {"reach", &Style::reach}, {"limit", &Style::limit}, {"big", &Style::big}, {"foot", &Style::foot}, {"gauge", &Style::gauge},
            {"hole", &Style::hole}, {"slip", &Style::slip}, {"heave", &Style::heave}, {"skew", &Style::skew}, {"patch", &Style::patch}, {"mixed", &Style::mixed}, {"tall", &Style::tall}, {"corner", &Style::corner}, {"age", &Style::age}, {"worn", &Style::worn}, {"nick", &Style::nick}, {"tight", &Style::tight}, {"spall", &Style::spall}, {"bare", &Style::bare}, {"gone", &Style::gone}, {"lap", &Style::lap}, {"fine", &Style::fine}, {"bald", &Style::bald}, {"way", &Style::way}, {"sag", &Style::sag}, {"drop", &Style::drop}, {"crack", &Style::crack}, {"mend", &Style::mend}};
        for (auto& q : j.obj) {
            if (q.first == "lay") { lay = q.second.str; continue; }
            if (q.first == "like") continue;
            bool known = false; for (auto& k : keys) if (q.first == k.first) { this->*(k.second) = q.second.num; known = true; }
            if (!known) { fprintf(stderr, "stone.json: style %s has an unknown word %s\n", name.c_str(), q.first.c_str()); exit(1); }
        }
    }
};
struct Rule { string piece, kind; int style; };
struct Book {
    vector<Style> styles; vector<Rule> rules;
    int find(const string& n) const { for (size_t i = 0; i < styles.size(); i++) if (styles[i].name == n) return i; return -1; }
    void grow(double k) { for (auto& s : styles) for (double* v : {&s.wide0, &s.wide1, &s.high0, &s.high1, &s.course, &s.quoin0, &s.quoin1, &s.wedge}) *v *= k; }
    void read(const string& where) {
        std::ifstream f(where); if (!f) { fprintf(stderr, "cannot read %s\n", where.c_str()); exit(1); }
        std::stringstream s; s << f.rdbuf(); string all = s.str(); const char* c = all.c_str(); Js j = Js::parse(c);
        if (auto* st = j.get("styles")) for (auto& q : st->obj) {
            Style k; if (auto* l = q.second.get("like")) { int b = find(l->str); if (b < 0) { fprintf(stderr, "stone.json: %s is like %s, which is not above it\n", q.first.c_str(), l->str.c_str()); exit(1); } k = styles[b]; }
            k.name = q.first; k.read(q.second); styles.push_back(k);
        }
        if (auto* r = j.get("pieces")) for (auto& q : r->arr) {
            if (q.arr.size() != 3) { fprintf(stderr, "stone.json: a piece line needs piece, kind, style\n"); exit(1); }
            int k = q.arr[2].str == "none" ? -1 : find(q.arr[2].str); if (k < 0 && q.arr[2].str != "none") { fprintf(stderr, "stone.json: no style %s\n", q.arr[2].str.c_str()); exit(1); }
            rules.push_back({q.arr[0].str, q.arr[1].str, k});
        }
    }
    static bool fits(const char* p, const char* s) {
        if (!*p) return !*s;
        if (*p == '*') { for (;; s++) { if (fits(p + 1, s)) return true; if (!*s) return false; } }
        return *s && *p == *s && fits(p + 1, s + 1);
    }
    int choose(const string& piece, const string& kind) const { const char* bare = piece.c_str() + piece.find(':') + 1; for (auto& r : rules) if (fits(r.kind.c_str(), kind.c_str()) && fits(r.piece.c_str(), r.piece.find(':') == string::npos ? bare : piece.c_str())) return r.style; return -1; }
};

struct Tri { int v[3]; };
struct Solid {
    vector<V3> p; vector<Tri> t; vector<uint8_t> kind; vector<int> tag; vector<uint32_t> rock; vector<uint8_t> joint;
    void load(const string& where) {
        std::ifstream i(where, std::ios::binary); char m[4]; uint32_t np, nt; i.read(m, 4); i.read((char*)&np, 4); i.read((char*)&nt, 4);
        if (!i || memcmp(m, "VMSH", 4)) { fprintf(stderr, "cannot read %s\n", where.c_str()); exit(1); }
        p.resize(np); t.resize(nt); kind.resize(nt); tag.resize(nt);
        i.read((char*)p.data(), 24ull * np); i.read((char*)t.data(), 12ull * nt); i.read((char*)kind.data(), nt); i.read((char*)tag.data(), 4ull * nt);
        if (!i) { fprintf(stderr, "%s is cut short\n", where.c_str()); exit(1); }
    }
    void save(const string& where) const {
        std::ofstream o(where, std::ios::binary); uint32_t np = p.size(), nt = t.size(); o.write("VMSH", 4); o.write((char*)&np, 4); o.write((char*)&nt, 4);
        o.write((char*)p.data(), 24ull * np); o.write((char*)t.data(), 12ull * nt); o.write((char*)kind.data(), nt); o.write((char*)tag.data(), 4ull * nt);
    }
};

struct Division { double at, half; bool wedge = false; };
struct SeamPoint { double at = 0; int out = -1; bool lip = false; };
struct Seam {
    vector<int> half;
    vector<double> run;
    int left = -1, right = -1, turn = 0;
    bool keep = false, loose = false;
    int owner = -1; uint32_t seed = 0;
    double length = 0;
    vector<Division> cuts;
    vector<SeamPoint> points;
};
struct Line { double at; bool level; int no = 0; };
struct Style;
struct Mood { double lift = 0, coarse = 1; const Style* st = nullptr; };
enum class Shape { wall, arch, floor };

struct Face {
    int id = 0, style = 0; uint32_t seed = 0; Shape shape = Shape::wall; double slim = 1;
    vector<int> tri; vector<array<V2, 3>> uv; vector<array<V3, 3>> nrm;
    double rise = 1; V3 normal, axis, along; bool flat = true, round = false, mixed = false; double period = 0;
    V2 lo{1e30, 1e30}, hi{-1e30, -1e30}; double area = 0;
    V3 o, du, dv;
    vector<Line> lines;
    vector<pair<double, double>> level;
    int gw = 0, gh = 0; double cell = 1; vector<vector<int>> bin;
};

struct Border { Pt q; V2 at; int out = -1; bool sharp = false, lip = false, nook = false; double run = 0; };
struct Cell { Path shape; double joint; int rank; bool loose; };

struct Mason {
    Solid in, out; Book book; map<int, string> kindName, tagName, tagPart; map<int, bool> land;
    vector<int> twin, faceOf, styleOf, slotOf; vector<Face> faces; vector<Seam> seams; vector<int> seamOf, seatOf;
    vector<int> outOf; vector<char> held;
    map<string, vector<double>> tables; std::mutex tableLock;
    std::unordered_map<uint64_t, vector<int>> heldBin;
    double detail = 1; int hands = 4; bool talk = false; size_t laid = 0, plain = 0; double plainArea = 0;
    vector<uint8_t> strict; vector<char> lock; vector<int> zone; int zones = 0;

    static int nx(int h) { return h % 3 == 2 ? h - 2 : h + 1; }
    static int pv(int h) { return h % 3 == 0 ? h + 2 : h - 1; }
    int org(int h) const { return in.t[h / 3].v[h % 3]; }
    int dst(int h) const { return org(nx(h)); }
    V3 flat(int f) const { auto& a = in.t[f]; return cross(in.p[a.v[1]] - in.p[a.v[0]], in.p[a.v[2]] - in.p[a.v[0]]); }

    void each(size_t n, const std::function<void(size_t)>& body) {
        std::atomic<size_t> at{0}; vector<std::thread> pool; int k = max(1, hands);
        for (int i = 0; i < k; i++) pool.emplace_back([&] { for (;;) { size_t a = at.fetch_add(1); if (a >= n) return; body(a); } });
        for (auto& t : pool) t.join();
    }
    void names(const string& where) {
        std::ifstream i(where); string line; if (!i) { fprintf(stderr, "cannot read %s\n", where.c_str()); exit(1); }
        while (std::getline(i, line)) { std::istringstream s(line); string w, n, own; int id; if (!(s >> w >> id) || !std::getline(s >> std::ws, n)) continue; size_t gap = n.rfind(' '); if (gap != string::npos) { own = n.substr(gap + 1); n.resize(gap); } if (w == "kind") { kindName[id] = n; land[id] = own == "land"; } else { tagName[id] = n; tagPart[id] = own; } }
        kindName[255] = "under"; land[255] = true;
    }
    string group(int tag) const { string n = family(tag); size_t a = n.find('.'); if (a != string::npos) n = n.substr(0, a); if (!n.compare(0, 3, "in-") && tagPart.count(tag) && tagPart.at(tag) == "towers") n = "tower/" + n.substr(3, n.find('/') - 3); return n; }
    string family(int tag) const { auto i = tagName.find(tag); if (i == tagName.end()) return ""; string n = i->second; size_t a = n.find('/'); if (a == string::npos) return n; size_t b = n.find('/', a + 1); return b == string::npos ? n : n.substr(0, b); }

    vector<char> deep; size_t sunk = 0; double sunkArea = 0;
    struct Drip { V3 at; double fx, fz; }; vector<Drip> drips; std::unordered_map<uint64_t, float> earth;
    double weather(V3 p, V3 n) const {
        double x = 1.9 * noise(p * (1 / 2.7), 71) + 1.0 * noise(p * (1 / 1.1), 72) + 0.35 * max(0.0, n.z * 0.8 - n.x * 0.6);
        auto e = earth.find(((uint64_t)((int64_t)std::floor(p.x / 0.5) + (1 << 24)) << 32) | (uint32_t)((int64_t)std::floor(p.z / 0.5) + (1 << 24))); if (e != earth.end()) x += 0.9 * (1 - smooth(0.3, 1.6, p.y - e->second));
        for (auto& d : drips) { double down = d.at.y - p.y; if (down < -0.1 || down > 2.6) continue; double ox = p.x - d.at.x, oz = p.z - d.at.z, off = std::fabs(ox * d.fz - oz * d.fx), out = std::fabs(ox * d.fx + oz * d.fz); if (off < 0.6 && out < 1.0) x += 1.3 * (1 - off / 0.6) * (1 - max(0.0, down) / 2.6); }
        return x;
    }
    double loss(const Style& s, V3 p, V3 n) const {
        if (s.age <= 0) return 1; double x = weather(p, n), fine = noise(p * (1 / 0.37), 74); const double more = s.worn == 0.55 ? 0 : std::log(max(0.05, s.worn) / 0.55); return mix(clamp(0.27 + 0.35 * more + 0.3 * noise(p * (1 / 0.95), 75) + 0.1 * fine, 0.05, 0.46 + 0.35 * max(0.0, more)), s.gone * (1 + 0.3 * fine), smooth(s.bare, s.bare + 0.42, x * s.age + more));
    }
    static double stripped(const Style& s, V3 p) {
        if (s.bald <= 0) return 0; double x = noise(p * (1 / 1.9), 91) + 0.22 * noise(p * (1 / 0.45), 92) - s.bald; return x <= 0 ? 0 : 0.05 + 0.3 * min(x, 0.25);
    }
    double sink(const Style& s, V3 p, V3 n) const { return s.sink * loss(s, p, n); }
    const Solid* ground = nullptr; bool boxed = false; double box[4] = {0, 0, 0, 0};
    bool inBox(V3 c) const { return !boxed || (c.x > box[0] && c.x < box[1] && c.z > box[2] && c.z < box[3]); }
    void take(const Solid& all, const vector<uint32_t>& pick) {
        vector<int> name(all.p.size(), -1); vector<uint32_t> back; in = Solid();
        for (uint32_t f : pick) { Tri t = all.t[f]; for (int& v : t.v) { if (name[v] < 0) { name[v] = in.p.size(); in.p.push_back(all.p[v]); } v = name[v]; } in.t.push_back(t); in.kind.push_back(all.kind[f]); in.tag.push_back(all.tag[f]); }
        lock.assign(in.p.size(), 0); size_t at = 0; for (uint32_t f = 0; f < all.t.size(); f++) { if (at < pick.size() && pick[at] == f) { at++; continue; } for (int v : all.t[f].v) if (name[v] >= 0) lock[name[v]] = 1; } ground = &all;
    }
    void bury(const string& stem) {
        const Solid& soil = ground ? *ground : in; double x0 = 1e30, x1 = -1e30, z0 = 1e30, z1 = -1e30; for (auto& q : in.p) { x0 = min(x0, q.x - 1.5); x1 = max(x1, q.x + 1.5); z0 = min(z0, q.z - 1.5); z1 = max(z1, q.z + 1.5); }
        const double g = 0.5; std::unordered_map<uint64_t, float> low; auto key = [](int64_t x, int64_t y) { return ((uint64_t)(x + (1 << 24)) << 32) | (uint32_t)(y + (1 << 24)); }; deep.assign(in.t.size(), 0);
        std::unordered_map<uint64_t, char> near; const int64_t wide = 16; const double block = g * wide;
        for (size_t f = 0; f < in.t.size(); f++) {
            if (land[in.kind[f]] && in.kind[f] != 255) continue; V3 a = in.p[in.t[f].v[0]], b = in.p[in.t[f].v[1]], c = in.p[in.t[f].v[2]];
            for (int64_t x = (int64_t)std::floor(min(a.x, min(b.x, c.x)) / block) - 1; x <= (int64_t)std::floor(max(a.x, max(b.x, c.x)) / block) + 1; x++) for (int64_t z = (int64_t)std::floor(min(a.z, min(b.z, c.z)) / block) - 1; z <= (int64_t)std::floor(max(a.z, max(b.z, c.z)) / block) + 1; z++) near.emplace(key(x, z), 1);
        }
        for (size_t f = 0; f < soil.t.size(); f++) {
            if (!land[soil.kind[f]] || soil.kind[f] == 255) continue; V3 a = soil.p[soil.t[f].v[0]], b = soil.p[soil.t[f].v[1]], c = soil.p[soil.t[f].v[2]]; if (max(a.x, max(b.x, c.x)) < x0 || min(a.x, min(b.x, c.x)) > x1 || max(a.z, max(b.z, c.z)) < z0 || min(a.z, min(b.z, c.z)) > z1) continue; V3 n = unit(cross(b - a, c - a)); if (n.y < 0.05) continue;
            const int64_t xa = std::floor(max(x0, min(a.x, min(b.x, c.x))) / g), xb = std::floor(min(x1, max(a.x, max(b.x, c.x))) / g), za = std::floor(max(z0, min(a.z, min(b.z, c.z))) / g), zb = std::floor(min(z1, max(a.z, max(b.z, c.z))) / g);
            for (int64_t bx = (int64_t)std::floor((double)xa / wide); bx * wide <= xb; bx++) for (int64_t bz = (int64_t)std::floor((double)za / wide); bz * wide <= zb; bz++) if (near.count(key(bx, bz))) for (int64_t x = max(xa, bx * wide); x <= min(xb, bx * wide + wide - 1); x++) for (int64_t z = max(za, bz * wide); z <= min(zb, bz * wide + wide - 1); z++) {
                double top = max(a.y, max(b.y, c.y)), least = min(a.y, min(b.y, c.y)), y = clamp(a.y - (n.x * ((x + 0.5) * g - a.x) + n.z * ((z + 0.5) * g - a.z)) / n.y, least, top); auto [i, fresh] = low.emplace(key(x, z), (float)y); if (!fresh) i->second = min(i->second, (float)y);
            }
        }
        if (low.empty()) return; earth = low; struct Spot { V3 at; double x, z, down, up; }; vector<Spot> open; string line, word;
        if (std::ifstream i(stem + ".places"); i) while (std::getline(i, line)) { std::istringstream s(line); string what, name; double x, y, z, fx, fz, w, h; if (!(s >> what >> name >> x >> y >> z >> fx >> fz >> w >> h)) continue; if (x < x0 - 3 || x > x1 + 3 || z < z0 - 3 || z > z1 + 3) continue; if (what == "slit" || what == "spout" || what == "window") drips.push_back({{x, y, z}, fx, fz}); if (what == "room") open.push_back({{x, y, z}, w / 2 + 1.2, h / 2 + 1.2, 1, 7}); else open.push_back({{x, y, z}, 2.2, 2.2, 1.5, 4}); }
        if (std::ifstream i(stem + ".ways"); i) while (std::getline(i, line)) { std::istringstream s(line); s >> word >> word; while (s >> word) { double x, y, z; if (sscanf(word.c_str(), "%lf,%lf,%lf", &x, &y, &z) == 3) open.push_back({{x, y, z}, 2, 2, 1, 4}); } }
        for (size_t f = 0; f < in.t.size(); f++) {
            if (land[in.kind[f]]) continue; bool under = true; V3 c{};
            for (int v : in.t[f].v) { V3 q = in.p[v]; c = c + q * (1.0 / 3); double y = 1e30; int64_t x = std::floor(q.x / g), z = std::floor(q.z / g); for (int a = -1; a <= 1; a++) for (int b = -1; b <= 1; b++) { auto i = low.find(key(x + a, z + b)); if (i != low.end()) y = min(y, (double)i->second); } if (y > 1e29 || q.y > y - 0.3) { under = false; break; } }
            if (under) for (auto& s : open) if (std::fabs(c.x - s.at.x) < s.x && std::fabs(c.z - s.at.z) < s.z && c.y > s.at.y - s.down && c.y < s.at.y + s.up) { under = false; break; }
            if (under) { deep[f] = 1; sunk++; sunkArea += len(flat(f)) / 2; }
        }
        if (talk) fprintf(stderr, "stone: %zu triangles (%.0f m2) lie under the ground and stay plain\n", sunk, sunkArea);
    }
    void pairUp() {
        size_t n = in.t.size() * 3; twin.assign(n, -1); vector<pair<uint64_t, int>> e(n);
        for (size_t h = 0; h < n; h++) { uint64_t a = org(h), b = dst(h); e[h] = {(min(a, b) << 32) | max(a, b), (int)h}; }
        std::sort(e.begin(), e.end()); size_t odd = 0;
        for (size_t i = 0; i < n;) {
            size_t j = i; while (j < n && e[j].first == e[i].first) j++;
            vector<int> f, g; for (size_t k = i; k < j; k++) (org(e[k].second) < dst(e[k].second) ? f : g).push_back(e[k].second);
            if (f.size() == 1 && g.size() == 1) { twin[f[0]] = g[0]; twin[g[0]] = f[0]; }
            else {
                odd++;
                if (f.size() == g.size() && f.size() == 2) {
                    auto same = [&](int a, int b) { return dot(unit(flat(a / 3)), unit(flat(b / 3))) + (in.tag[a / 3] == in.tag[b / 3] ? 0.1 : 0); };
                    if (same(f[0], g[0]) + same(f[1], g[1]) < same(f[0], g[1]) + same(f[1], g[0])) std::swap(g[0], g[1]);
                }
                for (size_t k = 0; k < min(f.size(), g.size()); k++) { twin[f[k]] = g[k]; twin[g[k]] = f[k]; }
            }
            i = j;
        }
        size_t open = 0; for (int q : twin) open += q < 0;
        if (open || talk) fprintf(stderr, "stone: %zu edges with more than two faces, %zu open\n", odd, open);
    }

    void group() {
        size_t n = in.t.size(); if (zone.size() != n) zone.assign(n, 0); vector<int> root(n); for (size_t i = 0; i < n; i++) root[i] = i;
        std::function<int(int)> find = [&](int a) { while (root[a] != a) a = root[a] = root[root[a]]; return a; };
        map<pair<int, int>, int> chosen; map<string, int> clan; vector<int> kin(n, -1); styleOf.assign(n, -1);
        for (size_t f = 0; f < n; f++) {
            pair<int, int> key{in.tag[f], in.kind[f]}; auto it = chosen.find(key);
            if (it == chosen.end()) { string k = kindName.count(in.kind[f]) ? kindName[in.kind[f]] : "?"; int s = land[in.kind[f]] ? -1 : book.choose((tagPart.count(in.tag[f]) ? tagPart[in.tag[f]] : "") + ":" + (tagName.count(in.tag[f]) ? tagName[in.tag[f]] : ""), k); it = chosen.emplace(key, s).first; }
            styleOf[f] = !deep.empty() && deep[f] ? -1 : it->second; if (it->second >= 0) { string c = family(in.tag[f]); kin[f] = clan.emplace(c, (int)clan.size()).first->second; }
        }
        vector<V3> nm(n); vector<char> thin(n);
        for (size_t f = 0; f < n; f++) { V3 a = flat(f); double l = 0; for (int k = 0; k < 3; k++) l = max(l, len(in.p[in.t[f].v[(k + 1) % 3]] - in.p[in.t[f].v[k]])); nm[f] = unit(a); if (styleOf[f] >= 0 && book.styles[styleOf[f]].lap > 0 && nm[f].y < 0.25) styleOf[f] = -1; thin[f] = len(a) < 1.2e-3 * l || len(a) < 1e-9; }
        for (size_t h = 0; h < 3 * n; h++) {
            int w = twin[h]; if (w < (int)h) continue; int a = h / 3, b = w / 3;
            if (styleOf[a] < 0 || styleOf[b] < 0 || kin[a] != kin[b] || thin[a] || thin[b] || zone[a] != zone[b]) continue; if (styleOf[a] != styleOf[b] && (book.styles[styleOf[a]].lay != "wild" || book.styles[styleOf[b]].lay != "wild" || std::fabs(nm[a].y) > 0.72 || dot(nm[a], nm[b]) < 0.94)) continue;
            if (book.styles[styleOf[a]].lay == "whole" && in.tag[a] != in.tag[b]) continue;
            if (book.styles[styleOf[a]].lay == "wild" && (std::fabs(nm[a].y) > 0.72) != (std::fabs(nm[b].y) > 0.72)) continue;
            if (dot(nm[a], nm[b]) > std::cos(book.styles[styleOf[a]].limit * M_PI / 180)) root[find(a)] = find(b);
        }
        for (int pass = 0; pass < 4; pass++) for (size_t f = 0; f < n; f++) {
            if (!thin[f] || styleOf[f] < 0) continue; double best = -1; int to = -1;
            for (int k = 0; k < 3; k++) { int w = twin[3 * f + k]; if (w < 0) continue; double l = len(in.p[dst(3 * f + k)] - in.p[org(3 * f + k)]); int g = w / 3; if (l > best && styleOf[g] == styleOf[f] && kin[g] == kin[f] && zone[g] == zone[f] && (!thin[g] || pass)) { best = l; to = g; } }
            if (to >= 0 && find(f) != find(to)) root[find(f)] = find(to);
        }
        if (strict.size() != n) strict.assign(n, 0);
        vector<int> order; for (size_t f = 0; f < n; f++) if (strict[f] && styleOf[f] >= 0) order.push_back(f);
        if (!order.empty()) {
            vector<double> size(n); for (int f : order) size[f] = len(flat(f)); std::stable_sort(order.begin(), order.end(), [&](int a, int b) { return size[a] > size[b]; });
            static const double reach[] = {180, 32, 9, 1.2}; vector<int> whole(n); for (size_t f = 0; f < n; f++) whole[f] = find(f); vector<char> done(n, 0);
            for (int f : order) if (strict[f] > 3) { styleOf[f] = -1; done[f] = 1; plain++; plainArea += size[f] / 2; }
            for (int f : order) root[f] = f;
            for (int f : order) {
                if (done[f]) continue; done[f] = 1; double c = std::cos(reach[strict[f]] * M_PI / 180); vector<int> queue = {f};
                for (size_t q = 0; q < queue.size(); q++) for (int k = 0; k < 3; k++) { int w = twin[3 * queue[q] + k]; if (w < 0) continue; int g = w / 3; if (done[g] || !strict[g] || whole[g] != whole[f] || (!thin[g] && dot(nm[g], nm[f]) < c)) continue; done[g] = 1; root[g] = f; queue.push_back(g); }
            }
            for (size_t f = 0; f < n; f++) if (styleOf[f] >= 0 && !strict[f]) { int r = whole[f]; if (strict[r]) { int old = r; for (size_t g = f; g < n; g++) if (styleOf[g] >= 0 && !strict[g] && whole[g] == old) { whole[g] = f; root[g] = f; } } else root[f] = r; }
        }
        faceOf.assign(n, -1); map<int, int> number;
        for (size_t f = 0; f < n; f++) { if (styleOf[f] < 0) continue; int r = find(f); auto it = number.emplace(r, (int)number.size()).first; faceOf[f] = it->second; }
        faces.resize(number.size()); slotOf.assign(n, -1);
        for (size_t f = 0; f < n; f++) if (faceOf[f] >= 0) { Face& g = faces[faceOf[f]]; g.id = faceOf[f]; g.style = styleOf[f]; slotOf[f] = g.tri.size(); g.tri.push_back(f); }
        if (boxed) {
            vector<char> stay(faces.size(), 0); for (auto& g : faces) for (int f : g.tri) if (inBox((in.p[in.t[f].v[0]] + in.p[in.t[f].v[1]] + in.p[in.t[f].v[2]]) * (1.0 / 3))) { stay[g.id] = 1; break; }
            vector<int> to(faces.size(), -1); vector<Face> few; for (size_t i = 0; i < faces.size(); i++) if (stay[i]) { to[i] = few.size(); few.push_back(std::move(faces[i])); few.back().id = to[i]; }
            for (size_t f = 0; f < n; f++) if (faceOf[f] >= 0) { faceOf[f] = to[faceOf[f]]; if (faceOf[f] < 0) styleOf[f] = slotOf[f] = -1; } faces.swap(few);
        }
        for (auto& g : faces) { map<int, double> by; for (int f : g.tri) by[styleOf[f]] += len(flat(f)); double best = -1; for (auto& q : by) if (q.second > best) { best = q.second; g.style = q.first; } g.mixed = by.size() > 1; }
    }

    static V3 least(double m[3][3]) {
        double a[3][3], v[3][3] = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}; memcpy(a, m, sizeof a);
        for (int it = 0; it < 40; it++) {
            int p = 0, q = 1; if (std::fabs(a[0][2]) > std::fabs(a[p][q])) q = 2; if (std::fabs(a[1][2]) > std::fabs(a[p][q])) { p = 1; q = 2; }
            if (std::fabs(a[p][q]) < 1e-14) break;
            double th = 0.5 * std::atan2(2 * a[p][q], a[q][q] - a[p][p]), c = std::cos(th), s = std::sin(th);
            for (int k = 0; k < 3; k++) { double x = a[k][p], y = a[k][q]; a[k][p] = c * x - s * y; a[k][q] = s * x + c * y; }
            for (int k = 0; k < 3; k++) { double x = a[p][k], y = a[q][k]; a[p][k] = c * x - s * y; a[q][k] = s * x + c * y; }
            for (int k = 0; k < 3; k++) { double x = v[k][p], y = v[k][q]; v[k][p] = c * x - s * y; v[k][q] = s * x + c * y; }
        }
        int b = 0; if (a[1][1] < a[b][b]) b = 1; if (a[2][2] < a[b][b]) b = 2; return unit({v[0][b], v[1][b], v[2][b]});
    }

    void unfold(Face& f, const vector<int>& back, std::unordered_map<int, int>& local) const {
        const double least = 0.0004, most = 0.04; size_t n = f.tri.size(); vector<array<int, 3>> v(n); for (size_t i = 0; i < n; i++) for (int k = 0; k < 3; k++) v[i][k] = local[in.t[f.tri[i]].v[k]];
        vector<V2> shift(back.size()); vector<char> stir(back.size(), 1); bool any = false;
        for (int pass = 0; pass < 300; pass++) {
            bool moved = false; vector<char> next(back.size(), 0);
            for (size_t i = 0; i < n; i++) {
                if (!stir[v[i][0]] && !stir[v[i][1]] && !stir[v[i][2]]) continue; V2 q[3]; for (int k = 0; k < 3; k++) q[k] = f.uv[i][k] + shift[v[i][k]];
                double a = cross(q[1] - q[0], q[2] - q[0]); int e = 0; double l = 0; for (int k = 0; k < 3; k++) { double w = len(q[(k + 2) % 3] - q[(k + 1) % 3]); if (w > l) { l = w; e = k; } }
                if (l < 1e-9) { shift[v[i][0]].x += 1e-4; shift[v[i][1]].y += 1e-4; next[v[i][0]] = next[v[i][1]] = next[v[i][2]] = 1; moved = true; continue; }
                double h = a / l; if (h >= least * 0.9 || h < -most) continue; int b = (e + 1) % 3, c = (e + 2) % 3; V2 d = (q[c] - q[b]) * (1 / l), o{-d.y, d.x}; double t = clamp(dot(q[e] - q[b], d) / l, 0, 1), need = 1.05 * (least - h) / (1 + t * t + (1 - t) * (1 - t));
                shift[v[i][e]] = shift[v[i][e]] + o * need; shift[v[i][b]] = shift[v[i][b]] - o * (need * (1 - t)); shift[v[i][c]] = shift[v[i][c]] - o * (need * t); for (int k = 0; k < 3; k++) next[v[i][k]] = 1; moved = any = true;
            }
            if (!moved) break; stir = next;
        }
        if (any) for (size_t i = 0; i < n; i++) for (int k = 0; k < 3; k++) f.uv[i][k] = f.uv[i][k] + shift[v[i][k]];
    }
    void measure(Face& f) {
        V3 sum{}; double top = 0; double m[3][3] = {}; vector<V3> nm(f.tri.size());
        for (size_t i = 0; i < f.tri.size(); i++) { V3 a = flat(f.tri[i]); double w = len(a) / 2; nm[i] = unit(a); f.area += w; sum = sum + a; }
        f.normal = unit(sum); double widest = 1; { double way = 0; for (int t : f.tri) for (int k = 0; k < 3; k++) { int w = twin[3 * t + k]; if (w < 0 || faceOf[w / 3] != f.id) way += len(in.p[dst(3 * t + k)] - in.p[org(3 * t + k)]); } f.slim = way > 0 ? 2 * f.area / way : 1; }
        for (size_t i = 0; i < f.tri.size(); i++) {
            double w = len(flat(f.tri[i])) / 2; V3 n = nm[i]; if (std::fabs(n.y) >= 0.55) top += w / f.area; if (w < 1e-4 * f.area) continue; widest = min(widest, dot(n, f.normal));
            double q[3] = {n.x, n.y, n.z}; for (int a = 0; a < 3; a++) for (int b = 0; b < 3; b++) m[a][b] += w / f.area * q[a] * q[b];
        }
        f.flat = widest > 0.9994; V3 up{0, 1, 0}; string clan = family(in.tag[f.tri[0]]);
        V3 key = in.p[in.t[f.tri[0]].v[0]]; f.seed = hashed((int)std::floor(key.x * 100), (int)std::floor(key.y * 100), (int)std::floor(key.z * 100), hashed(clan));
        const bool cone = style(f).lap > 0 && !f.flat && widest < 0.9985; f.rise = 0; double lean = 0; for (size_t i = 0; i < f.tri.size(); i++) { double w = len(flat(f.tri[i])) / 2; f.rise += w * std::sqrt(max(0.0, 1 - nm[i].y * nm[i].y)); lean += w; } f.rise = lean > 0 ? f.rise / lean : 1;
        if (top < 0.2 || (cone && f.rise > 0.35)) f.shape = Shape::wall;
        else if (!f.flat && !(style(f).way > 0 && f.normal.y > 0.7) && std::fabs((f.axis = least(m)).y) < 0.5 && widest < 0.985) { f.shape = Shape::arch; if (f.axis.x + f.axis.z * 1.01 < 0) f.axis = f.axis * -1; }
        else f.shape = Shape::floor;
        const Style& st = style(f);
        if (f.shape == Shape::floor) {
            double c = 0, s = 0; V3 e1 = unit(cross(std::fabs(f.normal.y) > 0.9 ? V3{0, 0, 1} : up, f.normal)), e2 = cross(f.normal, e1);
            for (int t : f.tri) for (int k = 0; k < 3; k++) { int w = twin[3 * t + k]; if (w >= 0 && faceOf[w / 3] == f.id) continue; V3 d = in.p[dst(3 * t + k)] - in.p[org(3 * t + k)]; double x = dot(d, e1), y = dot(d, e2), l = std::hypot(x, y), a = std::atan2(y, x) * 4; c += l * std::cos(a); s += l * std::sin(a); }
            double a = std::atan2(s, c) / 4; V3 d1 = e1 * std::cos(a) + e2 * std::sin(a), d2 = cross(f.normal, d1); double l1 = 1e30, h1 = -1e30, l2 = 1e30, h2 = -1e30;
            for (int t : f.tri) for (int k = 0; k < 3; k++) { V3 q = in.p[in.t[t].v[k]]; l1 = min(l1, dot(q, d1)); h1 = max(h1, dot(q, d1)); l2 = min(l2, dot(q, d2)); h2 = max(h2, dot(q, d2)); }
            f.along = h1 - l1 > h2 - l2 ? d1 : d2; if (st.lay == "rows") f.along = h1 - l1 > h2 - l2 ? d2 : d1; if (st.way > 0) { V3 w = st.way < 1.5 ? V3{0, 0, 1} : V3{1, 0, 0}; f.along = std::fabs(dot(d1, w)) > std::fabs(dot(d2, w)) ? d1 : d2; } if (st.lap > 0 && std::fabs(f.normal.y) < 0.99) f.along = unit(up - f.normal * f.normal.y);
        }
        f.uv.resize(f.tri.size()); f.nrm.resize(f.tri.size());
        auto grade = [&](V3 n, V3& gu, V3& gv) {
            if (f.shape == Shape::wall) { gu = unit(cross(up, n)); gv = up; }
            else if (f.shape == Shape::arch) { gu = f.axis; gv = unit(cross(n, f.axis)); }
            else { gv = f.along; gu = cross(f.along, f.normal); }
        };
        std::unordered_map<int, int> local; vector<int> back; vector<V3> soft; vector<vector<pair<int, int>>> fan;
        for (size_t i = 0; i < f.tri.size(); i++) for (int k = 0; k < 3; k++) { int v = in.t[f.tri[i]].v[k]; auto it = local.emplace(v, (int)back.size()); if (it.second) { back.push_back(v); soft.push_back({}); fan.push_back({}); } int q = it.first->second; soft[q] = soft[q] + flat(f.tri[i]); fan[q].push_back({(int)i, k}); }
        if (f.flat) {
            V3 gu, gv; grade(f.normal, gu, gv);
            for (size_t i = 0; i < f.tri.size(); i++) for (int k = 0; k < 3; k++) { V3 q = in.p[in.t[f.tri[i]].v[k]]; f.uv[i][k] = {dot(q, gu), dot(q, gv)}; f.nrm[i][k] = f.normal; }
            if (f.shape == Shape::wall) { double hy = std::sqrt(max(1e-9, 1 - f.normal.y * f.normal.y)); V3 slope = unit(up - f.normal * f.normal.y); f.dv = slope * (1 / hy); f.du = gu; }
            else { f.du = gu; f.dv = gv; }
            V3 q = in.p[in.t[f.tri[0]].v[0]]; V2 a = f.uv[0][0]; f.o = q - f.du * a.x - f.dv * a.y;
        } else {
            V3 ahead = unit({f.normal.x, 0, f.normal.z}); bool open = f.shape == Shape::wall; for (size_t i = 0; i < f.tri.size() && open; i++) if (len(flat(f.tri[i])) > 1e-5 && dot(nm[i], ahead) < 0.8) open = false;
            bool onU = f.shape == Shape::wall; vector<double> s(back.size(), 0); vector<char> seen(back.size(), 0), done(f.tri.size(), 0);
            vector<V3> dir(f.tri.size()); for (size_t i = 0; i < f.tri.size(); i++) { V3 gu, gv; grade(nm[i], gu, gv); dir[i] = onU ? gu : gv; }
            if (open) { V3 gu = unit(cross(up, ahead)); for (size_t q = 0; q < back.size(); q++) s[q] = dot(in.p[back[q]], gu); }
            else if (f.shape != Shape::floor) {
                vector<int> queue = {0}; done[0] = 1; int v0 = local[in.t[f.tri[0]].v[0]]; seen[v0] = 1;
                for (size_t h = 0; h < queue.size(); h++) {
                    int i = queue[h]; auto& t = in.t[f.tri[i]]; int from = -1; for (int k = 0; k < 3; k++) if (seen[local[t.v[k]]]) { from = k; break; }
                    if (from < 0) from = 0;
                    for (int k = 0; k < 3; k++) { int q = local[t.v[k]]; if (seen[q]) continue; seen[q] = 1; s[q] = s[local[t.v[from]]] + dot(in.p[t.v[k]] - in.p[t.v[from]], dir[i]); }
                    for (int k = 0; k < 3; k++) { int w = twin[3 * f.tri[i] + k]; if (w < 0 || faceOf[w / 3] != f.id) continue; int j = slotOf[w / 3]; if (!done[j]) { done[j] = 1; queue.push_back(j); } }
                }
                double tear = 0; for (size_t i = 0; i < f.tri.size(); i++) for (int k = 0; k < 3; k++) { auto& t = in.t[f.tri[i]]; double e = std::fabs(s[local[t.v[(k + 1) % 3]]] - s[local[t.v[k]]] - dot(in.p[t.v[(k + 1) % 3]] - in.p[t.v[k]], dir[i])); tear = max(tear, e); }
                if (tear > 1.5 && onU) { f.round = true; f.period = tear; }
                else for (int pass = 0; pass < 40; pass++) for (size_t q = 0; q < back.size(); q++) {
                    double a = 0; int n = 0; for (auto [i, k] : fan[q]) { auto& t = in.t[f.tri[i]]; for (int e = 1; e < 3; e++) { int o = t.v[(k + e) % 3]; a += s[local[o]] + dot(in.p[t.v[k]] - in.p[o], dir[i]); n++; } }
                    s[q] = a / n;
                }
            }
            for (size_t i = 0; i < f.tri.size(); i++) {
                auto& t = in.t[f.tri[i]]; double base = s[local[t.v[0]]];
                for (int k = 0; k < 3; k++) {
                    V3 q = in.p[t.v[k]]; double c = f.round ? (k ? base + dot(q - in.p[t.v[0]], dir[i]) : base) : s[local[t.v[k]]];
                    if (f.round && k) { double w = s[local[t.v[k]]]; w += std::round((c - w) / f.period) * f.period; c = w; }
                    if (f.shape == Shape::wall) f.uv[i][k] = {c, q.y}; else if (f.shape == Shape::arch) f.uv[i][k] = {dot(q, f.axis), c}; else f.uv[i][k] = {dot(q, cross(f.along, f.normal)), dot(q, f.along)};
                    f.nrm[i][k] = unit(soft[local[t.v[k]]]);
                }
            }
        }
        if (!f.flat) unfold(f, back, local);
        for (auto& t : f.uv) for (auto& q : t) { f.lo.x = min(f.lo.x, q.x); f.lo.y = min(f.lo.y, q.y); f.hi.x = max(f.hi.x, q.x); f.hi.y = max(f.hi.y, q.y); }
        if (!f.flat) {
            double w = max(f.hi.x - f.lo.x, 1e-3), h = max(f.hi.y - f.lo.y, 1e-3); f.cell = max(0.05, std::sqrt(w * h / max<size_t>(1, f.tri.size())) * 1.3); f.gw = min(4000.0, w / f.cell + 1); f.gh = min(4000.0, h / f.cell + 1); f.bin.resize(size_t(f.gw) * f.gh);
            for (size_t i = 0; i < f.uv.size(); i++) {
                auto& t = f.uv[i]; if (cross(t[1] - t[0], t[2] - t[0]) < 1e-9) continue; double a = 1e30, b = -1e30, c = 1e30, d = -1e30; for (auto& q : t) { a = min(a, q.x); b = max(b, q.x); c = min(c, q.y); d = max(d, q.y); }
                for (int y = clamp((c - f.lo.y) / f.cell, 0, f.gh - 1); y <= clamp((d - f.lo.y) / f.cell, 0, f.gh - 1); y++) for (int x = clamp((a - f.lo.x) / f.cell, 0, f.gw - 1); x <= clamp((b - f.lo.x) / f.cell, 0, f.gw - 1); x++) f.bin[size_t(y) * f.gw + x].push_back(i);
            }
        }
    }
    const Style& style(const Face& f) const { return book.styles[f.style]; }

    int seat(const Face& f, V2 q, double w[3]) const {
        auto test = [&](V2 q, int& best, double& miss) {
            int cx = clamp((q.x - f.lo.x) / f.cell, 0, f.gw - 1), cy = clamp((q.y - f.lo.y) / f.cell, 0, f.gh - 1);
            for (int r = 0; r < 4; r++) {
                for (int y = max(0, cy - r); y <= min(f.gh - 1, cy + r); y++) for (int x = max(0, cx - r); x <= min(f.gw - 1, cx + r); x++) {
                    if (max(std::abs(x - cx), std::abs(y - cy)) != r) continue;
                    for (int i : f.bin[size_t(y) * f.gw + x]) {
                        auto& t = f.uv[i]; double a = cross(t[1] - t[0], t[2] - t[0]), u = cross(t[1] - q, t[2] - q) / a, v = cross(t[2] - q, t[0] - q) / a, k = 1 - u - v, bad = max(0.0, -min(u, min(v, k))) * std::sqrt(a);
                        if (bad < miss) { miss = bad; best = i; w[0] = u; w[1] = v; w[2] = k; if (bad <= 1e-12) return; }
                    }
                }
                if (best >= 0 && miss < 1e-3) return;
            }
        };
        int best = -1; double miss = 1e30; test(q, best, miss);
        if (f.round && miss > 1e-6) for (double k : {1.0, -1.0, 2.0, -2.0}) { double old = miss; double keep[3] = {w[0], w[1], w[2]}; int was = best; test({q.x + k * f.period, q.y}, best, miss); if (miss >= old) { memcpy(w, keep, sizeof keep); best = was; miss = old; } if (miss <= 1e-6) break; }
        return best;
    }
    V3 place(const Face& f, V2 q, V3& n) const {
        if (f.flat) { n = f.normal; return f.o + f.du * q.x + f.dv * q.y; }
        double w[3] = {1, 0, 0}; int i = seat(f, q, w); if (i < 0) { n = f.normal; return in.p[in.t[f.tri[0]].v[0]]; }
        double s = 0; for (double& k : w) { k = clamp(k, -0.6, 1.6); s += k; } for (double& k : w) k /= s;
        auto& t = in.t[f.tri[i]]; n = unit(f.nrm[i][0] * w[0] + f.nrm[i][1] * w[1] + f.nrm[i][2] * w[2]);
        return in.p[t.v[0]] * w[0] + in.p[t.v[1]] * w[1] + in.p[t.v[2]] * w[2];
    }
    int sourceTri(const Face& f, V2 q) const {
        if (f.tri.size() == 1) return f.tri[0];
        if (!f.flat) { double w[3]; int i = seat(f, q, w); return f.tri[max(0, i)]; }
        double best = 1e30; int at = f.tri[0];
        for (size_t i = 0; i < f.uv.size(); i++) { auto& t = f.uv[i]; double a = cross(t[1] - t[0], t[2] - t[0]); if (a < 1e-10) continue; double u = cross(t[1] - q, t[2] - q), v = cross(t[2] - q, t[0] - q), k = a - u - v, bad = max(0.0, -min(u, min(v, k))) / std::sqrt(a); if (bad < best) { best = bad; at = f.tri[i]; if (bad == 0) break; } }
        return at;
    }
    double field(const Face& f, V2 q) const {
        const Style& s = style(f); double h = 0; if (f.shape != Shape::floor || f.normal.y < 0.5) return 0;
        double um = (f.lo.x + f.hi.x) / 2, vm = (f.lo.y + f.hi.y) / 2, L = f.hi.y - f.lo.y;
        if (s.tread > 0) { double c = (q.y - vm - 0.06 * L * noise({f.seed * 0.0137, 0.5, 0.5}, 5)) / (0.27 * L); h -= s.tread * std::exp(-c * c) * (0.75 + 0.5 * noise({q.x * 3, q.y * 1.7, f.seed * 0.0011}, 9)); }
        if (s.sag > 0) h -= s.sag * smooth(0.05, 0.75, noise({q.x * 0.62, q.y * 0.5, f.seed * 0.0017}, 27));
        if (s.ruts > 0) { double d = q.x - um - 0.10 * noise({q.y * 0.31, 0.2, 7.7}, 21); for (double g : {-s.gauge / 2, s.gauge / 2}) { double c = (d - g) / (s.way > 0 ? 0.12 : 0.085); h -= s.ruts * std::exp(-c * c) * (0.8 + 0.5 * noise({q.y * 0.9, g, 1.1}, 23)); } h -= s.ruts * 0.35 * std::exp(-d * d / 1.4) * (s.way > 0 ? 0 : 1); }
        return h;
    }
    double wave(const Style& s, V3 p) const { return s.wave * noise(p * (1 / 2.6), 31) + 0.45 * s.wave * noise(p * (1 / 0.8), 33); }

    const vector<double>& table(const Face& f) {
        const Style& s = style(f); string key = family(in.tag[f.tri[0]]) + "|" + std::to_string(int(s.course * 1000)) + "|" + std::to_string(int(s.big * 100));
        std::lock_guard<std::mutex> hold(tableLock); auto it = tables.find(key); if (it != tables.end()) return it->second;
        vector<double> t; Rand r(hashed(key)); double y = -70 - r.unit() * s.course; double lastly = 1;
        while (y < 90) { t.push_back(y); double k = 1 + s.vary * r.in(-1, 1); if (std::fabs(k - lastly) < 0.04) k += 0.06; lastly = k; double grow = y < s.foot ? s.big : mix(s.big, 1, smooth(s.foot, s.foot + 1.5, y)); y += s.course * k * grow; }
        return tables[key] = t;
    }
    void rule(Face& f) {
        const Style& s = style(f); Rand r(f.seed + 7);
        if (s.lay == "whole") return;
        if (f.shape == Shape::wall && s.lap <= 0) { int no = 0; for (double y : table(f)) { no++; if (y > f.lo.y - 1.5 && y < f.hi.y + 1.5) f.lines.push_back({y, true, no}); } return; }
        if (f.shape == Shape::arch) {
            vector<pair<double, double>> q; for (size_t i = 0; i < f.tri.size(); i++) for (int k = 0; k < 3; k++) q.push_back({f.uv[i][k].y, in.p[in.t[f.tri[i]].v[k]].y});
            std::sort(q.begin(), q.end()); for (size_t i = 0; i < q.size();) { size_t j = i; double a = 0, b = 0; while (j < q.size() && q[j].first - q[i].first < 0.004) { a += q[j].first; b += q[j].second; j++; } f.level.push_back({a / (j - i), b / (j - i)}); i = j; }
            const vector<double>& t = table(f); auto& l = f.level; vector<char> steep(l.size(), 0);
            for (size_t i = 0; i + 1 < l.size(); i++) { double d = (l[i + 1].second - l[i].second) / max(1e-9, l[i + 1].first - l[i].first); steep[i] = std::fabs(d) > 0.975; }
            size_t a = 0, b = l.size() - 1; while (a + 1 < l.size() && steep[a]) a++; while (b > a && steep[b - 1]) b--;
            double va = l[a].first, vb = l[b].first, first = va, second = vb; vector<double> low, high;
            for (double y : t) {
                for (size_t i = 0; i < a; i++) if ((l[i].second - y) * (l[i + 1].second - y) <= 0 && l[i].second != l[i + 1].second) { double v = mix(l[i].first, l[i + 1].first, (y - l[i].second) / (l[i + 1].second - l[i].second)); if (v < va - 0.02) low.push_back(v); }
                for (size_t i = b; i + 1 < l.size(); i++) if ((l[i].second - y) * (l[i + 1].second - y) <= 0 && l[i].second != l[i + 1].second) { double v = mix(l[i].first, l[i + 1].first, (y - l[i].second) / (l[i + 1].second - l[i].second)); if (v > vb + 0.02) high.push_back(v); }
            }
            std::sort(low.begin(), low.end()); std::sort(high.begin(), high.end());
            if (!low.empty() && va - low.back() < 0.45 * s.course) low.back() = va; else if (a > 0) low.push_back(va);
            if (!high.empty() && high.front() - vb < 0.45 * s.course) high.front() = vb; else if (b + 1 < l.size()) high.insert(high.begin(), vb);
            if (a > 0 && !low.empty()) first = low.back(); if (b + 1 < l.size() && !high.empty()) second = high.front();
            if (a == 0) f.lines.push_back({va - 1, false}); for (double v : low) f.lines.push_back({v, v < va - 1e-6});
            int n = max(1, (int)std::lround((second - first) / s.wedge)); if (a > 0 && b + 1 < l.size()) n |= 1;
            vector<double> w(n); double sum = 0; for (int i = 0; i < n; i++) sum += w[i] = 1 + 0.13 * r.in(-1, 1); double v = first;
            if (a == 0) f.lines.push_back({first, false});
            for (int i = 0; i + 1 < n; i++) { v += w[i] / sum * (second - first); f.lines.push_back({v, false}); }
            if (b + 1 >= l.size()) { f.lines.push_back({second, false}); f.lines.push_back({second + 1, false}); }
            for (double v : high) f.lines.push_back({v, v > vb + 1e-6});
            if (a > 0) f.lines.insert(f.lines.begin(), {f.lines.front().at - 1, false}); if (b + 1 < l.size()) f.lines.push_back({f.lines.back().at + 1, false});
            std::sort(f.lines.begin(), f.lines.end(), [](const Line& a, const Line& b) { return a.at < b.at; });
            vector<Line> u; for (auto& q : f.lines) if (u.empty() || q.at - u.back().at > 0.01) u.push_back(q); f.lines = u; return;
        }
        const bool cone = f.shape == Shape::wall && !f.flat; if (cone) r = Rand(hashed((int)std::lround(f.lo.y * 8), (int)std::lround(f.hi.y * 8), 5, 11)); double L = f.hi.y - f.lo.y, size = (cone ? max(0.35, f.rise) : 1) * (s.lay == "slab" ? (s.wide0 + s.wide1) / 2 : s.course * (1 + s.fine) / 2); int n = max(1, (int)std::lround(L / size)); vector<double> w(n); double sum = 0, spread = s.lay == "slab" ? (s.wide1 - s.wide0) / (s.wide1 + s.wide0) : s.vary;
        for (int i = 0; i < n; i++) sum += w[i] = (1 + spread * r.in(-1, 1)) * mix(1, s.fine, (i + 0.5) / n); double v = f.lo.y; f.lines.push_back({f.lo.y - 0.6, false}); f.lines.push_back({f.lo.y, false});
        for (int i = 0; i < n; i++) { v += w[i] / sum * L; f.lines.push_back({v, false}); } f.lines.push_back({f.hi.y + 0.6, false});
    }
    double line(const Face& f, int k, double u) const {
        const Line& l = f.lines[k]; const Style& s = style(f); if (f.shape == Shape::floor) { if (k <= 1 || k + 2 >= (int)f.lines.size()) return l.at; return l.at + s.wave * noise({u * 0.9, k * 3.7, f.seed * 0.0013}, 35) + 0.5 * s.wave * noise({u * 3.1, k * 3.7, f.seed * 0.0013}, 36); }
        V3 n, p = place(f, {u, l.at}, n);
        if (f.shape == Shape::wall) return l.at + wave(s, p);
        if (!l.level) return l.at + 0.35 * s.wave * noise({u * 1.3, k * 2.3, f.seed * 0.0017}, 37);
        double up = l.at < (f.lo.y + f.hi.y) / 2 ? 1 : -1; if (!f.level.empty() && f.level.front().second > f.level[f.level.size() / 2].second) up = -up; return l.at + up * wave(s, p);
    }
    int band(const Face& f, V2 q) const { int a = 0, b = (int)f.lines.size() - 1; while (a < b) { int m = (a + b + 1) / 2; if (line(f, m, q.x) <= q.y) a = m; else b = m - 1; } return a; }

    void chain() {
        size_t n = in.t.size() * 3; auto rim = [&](int h) { int w = twin[h]; int a = faceOf[h / 3], b = w < 0 ? -1 : faceOf[w / 3]; return a != b; };
        struct End { int edge; pair<int, int> sides; bool out; }; std::unordered_map<int, vector<End>> at; vector<int> lead;
        for (size_t h = 0; h < n; h++) {
            if (!rim(h)) continue; int a = faceOf[h / 3], b = twin[h] < 0 ? -1 : faceOf[twin[h] / 3]; if (a < 0 || (b >= 0 && b < a)) continue;
            lead.push_back(h); at[org(h)].push_back({(int)h, {a, b}, true}); at[dst(h)].push_back({(int)h, {a, b}, false});
        }
        auto node = [&](int v) {
            auto& e = at[v]; if (e.size() != 2 || e[0].sides != e[1].sides || e[0].out == e[1].out) return true;
            int i = e[0].out ? e[1].edge : e[0].edge, o = e[0].out ? e[0].edge : e[1].edge; V3 a = unit(in.p[dst(i)] - in.p[org(i)]), b = unit(in.p[dst(o)] - in.p[org(o)]); return dot(a, b) < 0.85;
        };
        std::unordered_map<int, int> after; for (auto& q : at) if (!node(q.first)) { auto& e = q.second; after[e[0].out ? e[1].edge : e[0].edge] = e[0].out ? e[0].edge : e[1].edge; }
        seamOf.assign(n, -1); seatOf.assign(n, -1);
        auto grow = [&](int h) {
            Seam s; s.left = faceOf[h / 3]; s.right = twin[h] < 0 ? -1 : faceOf[twin[h] / 3]; s.keep = s.right < 0; int id = seams.size();
            while (h >= 0 && seamOf[h] < 0) { seamOf[h] = id; seatOf[h] = s.half.size(); if (twin[h] >= 0) { seamOf[twin[h]] = id; seatOf[twin[h]] = s.half.size(); } s.half.push_back(h); auto i = after.find(h); h = i == after.end() ? -1 : i->second; }
            s.run.push_back(0); for (int e : s.half) s.run.push_back(s.run.back() + len(in.p[dst(e)] - in.p[org(e)])); s.length = s.run.back(); V3 a = in.p[org(s.half.front())], b = in.p[dst(s.half.back())], c = in.p[org(s.half[s.half.size() / 2])]; auto mm = [](double v) { return (int)std::lround(v * 1000); }; s.seed = hashed(mm(a.x + 3 * b.x), mm(a.y + 3 * b.y + c.y), mm(a.z + 3 * b.z), mm(c.x + 7 * c.z)); seams.push_back(s);
        };
        for (int h : lead) if (node(org(h))) grow(h);
        for (int h : lead) if (seamOf[h] < 0) grow(h);
    }
    int piece(const Seam& s, double at, double& t) const { int i = std::upper_bound(s.run.begin(), s.run.end(), at) - s.run.begin() - 1; i = min(max(i, 0), (int)s.half.size() - 1); t = clamp((at - s.run[i]) / max(1e-12, s.run[i + 1] - s.run[i]), 0, 1); return i; }
    V3 spot(const Seam& s, double at) const { double t; int h = s.half[piece(s, at, t)]; return in.p[org(h)] * (1 - t) + in.p[dst(h)] * t; }
    V2 spot(const Seam& s, double at, bool left, V3* normal = nullptr) const {
        double t; int h = s.half[piece(s, at, t)]; int f, a, b;
        if (left) { f = h / 3; a = h % 3; b = nx(h) % 3; } else { int w = twin[h]; f = w / 3; a = nx(w) % 3; b = w % 3; }
        const Face& g = faces[faceOf[f]]; int i = slotOf[f]; if (normal) *normal = unit(g.nrm[i][a] * (1 - t) + g.nrm[i][b] * t); return g.uv[i][a] * (1 - t) + g.uv[i][b] * t;
    }

    void divide(Seam& s) {
        if (s.keep) return; Face &a = faces[s.left], &b = faces[s.right]; Rand r(hashed(s.seed & 0xffffff, a.seed & 0xffff, b.seed & 0xffff, 3));
        double conv = 0; for (int h : s.half) { V3 d = unit(in.p[dst(h)] - in.p[org(h)]); V3 nl, nr; nl = unit(flat(h / 3)); nr = unit(flat(twin[h] / 3)); double l = len(in.p[dst(h)] - in.p[org(h)]); double sn = dot(cross(nl, d), nr), cs = dot(nl, nr); conv += l * (cs > 0.99 ? 0 : sn < 0 ? 1 : -1); }
        conv /= max(1e-9, s.length); s.turn = conv > 0.5 ? 1 : conv < -0.5 ? -1 : 0; if (s.turn <= 0) return;
        const Style &sa = style(a), &sb = style(b);
        auto climbs = [&](bool left) { double q = 0; int n = max(4.0, s.length / 0.1); V2 p = spot(s, 0, left); for (int i = 1; i <= n; i++) { V2 w = spot(s, s.length * i / n, left); q += std::fabs(w.y - p.y); p = w; } return q / max(1e-9, s.length); };
        auto rank = [&](const Face& f, bool left) { const Style& t = style(f); if (t.lay == "whole" || f.lines.empty()) return -1.0; if (climbs(left) < 0.72) return -1.0; if (f.shape == Shape::arch) return 3.0; if (f.shape == Shape::floor) return t.lay == "slab" ? 2.6 : 1.0; return 2.0; };
        double ra = rank(a, true), rb = rank(b, false); s.owner = ra < 0 && rb < 0 ? -1 : ra >= rb ? s.left : s.right;
        if (sa.lay == "whole" || sb.lay == "whole") { const Style& t = sa.lay == "whole" ? sb : sa; const Face& f = sa.lay == "whole" ? b : a; if (t.lay == "whole" || (s.owner < 0 && f.shape != Shape::floor)) { s.owner = -1; return; } }
        if (s.owner >= 0) {
            bool left = s.owner == s.left; const Face& f = faces[s.owner]; const Style& t = style(f); int n = max(2.0, std::ceil(s.length / 0.03)); double was = 0; int k0 = band(f, spot(s, 0, left));
            for (int i = 1; i <= n; i++) {
                double at = s.length * i / n; int k1 = band(f, spot(s, at, left));
                if (k1 != k0) { double x = was, y = at; for (int q = 0; q < 18; q++) { double m = (x + y) / 2; if (band(f, spot(s, m, left)) == k0) x = m; else y = m; } int k = max(k0, k1); s.cuts.push_back({(x + y) / 2, t.joint * (0.42 + 0.16 * r.unit()), f.shape == Shape::arch && !(f.lines[k].level)}); }
                k0 = k1; was = at;
            }
            vector<Division> c; for (auto& d : s.cuts) if (d.at > 2.2 * d.half + 0.03 && d.at < s.length - 2.2 * d.half - 0.03 && (c.empty() || d.at - c.back().at > 0.05)) c.push_back(d); s.cuts = c;
        } else {
            s.loose = true; const Style& t = a.shape == Shape::wall || b.shape != Shape::wall ? sa : sb; double w0 = max(0.3, t.wide0 * 1.15), w1 = max(w0 + 0.1, t.wide1 * 1.25);
            if (s.length > 1.45 * w1) { vector<double> w; double sum = 0; while (sum < s.length && w.size() < 4000) { w.push_back(r.in(w0, w1)); sum += w.back(); } if (sum - s.length > 0.5 * w.back() && w.size() > 1) { sum -= w.back(); w.pop_back(); } double at = 0; for (size_t i = 0; i + 1 < w.size(); i++) { at += w[i] * s.length / sum; s.cuts.push_back({at, t.joint * (0.42 + 0.16 * r.unit())}); } }
        }
    }

    static V3 lift(const vector<pair<V3, double>>& q) {
        double m[3][3] = {{2e-3, 0, 0}, {0, 2e-3, 0}, {0, 0, 2e-3}}, b[3] = {};
        for (auto& [n, h] : q) { double v[3] = {n.x, n.y, n.z}; for (int i = 0; i < 3; i++) { b[i] += v[i] * h; for (int j = 0; j < 3; j++) m[i][j] += v[i] * v[j]; } }
        double d = m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1]) - m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0]) + m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0]);
        auto col = [&](int c) { double a[3][3]; memcpy(a, m, sizeof a); for (int i = 0; i < 3; i++) a[i][c] = b[i]; return (a[0][0] * (a[1][1] * a[2][2] - a[1][2] * a[2][1]) - a[0][1] * (a[1][0] * a[2][2] - a[1][2] * a[2][0]) + a[0][2] * (a[1][0] * a[2][1] - a[1][1] * a[2][0])) / d; };
        return {col(0), col(1), col(2)};
    }
    static uint64_t cube(V3 p, int a = 0, int b = 0, int c = 0) { uint64_t i = (int64_t)std::floor(p.x / 0.7) + a + (1 << 20), j = (int64_t)std::floor(p.y / 0.7) + b + (1 << 20), k = (int64_t)std::floor(p.z / 0.7) + c + (1 << 20); return (i << 42) | (j << 21) | k; }
    V3 drift(const Style& s, V3 p) const {
        if (s.warp <= 0) return {}; double d = 0.7; for (int a = -1; a <= 1; a++) for (int b = -1; b <= 1; b++) for (int c = -1; c <= 1; c++) { auto i = heldBin.find(cube(p, a, b, c)); if (i != heldBin.end()) for (int v : i->second) d = min(d, len(in.p[v] - p)); }
        double k = s.warp * smooth(0.02, 0.6, d); if (k <= 0) return {}; V3 q = p * (1 / 2.3), w = p * (1 / 0.75);
        return V3{noise(q, 41) + 0.35 * noise(w, 44), 0.6 * noise(q, 42) + 0.2 * noise(w, 45), noise(q, 43) + 0.35 * noise(w, 46)} * k;
    }

    void stitch() {
        size_t n = in.p.size(); outOf.assign(n, -1); held.assign(n, 0); vector<char> used(n, 0);
        for (size_t f = 0; f < in.t.size(); f++) if (faceOf[f] < 0) for (int v : in.t[f].v) held[v] = 1;
        for (auto& s : seams) if (s.keep) for (int h : s.half) held[org(h)] = held[dst(h)] = 1;
        for (size_t v = 0; v < n; v++) if (held[v]) { outOf[v] = out.p.size(); out.p.push_back(in.p[v]); out.joint.push_back(0); }
        for (auto& s : seams) if (s.keep) for (int h : s.half) for (int v : {org(h), dst(h)}) if (!used[v]) { used[v] = 1; heldBin[cube(in.p[v])].push_back(v); }
        std::unordered_map<int, vector<pair<int, V3>>> ends; std::unordered_map<int, bool> pit;
        for (auto& s : seams) for (int v : {org(s.half.front()), dst(s.half.back())}) { ends[v]; if (s.turn <= 0) pit[v] = true; }
        for (size_t h = 0; h < in.t.size() * 3; h++) { int f = faceOf[h / 3]; if (f < 0) continue; auto i = ends.find(org(h)); if (i == ends.end()) continue; V3 nm = faces[f].nrm[slotOf[h / 3]][h % 3]; bool have = false; for (auto& q : i->second) if (q.first == f) have = true; if (!have) i->second.push_back({f, nm}); }
        for (auto& [v, list] : ends) {
            if (outOf[v] >= 0) continue; vector<pair<V3, double>> q; V3 p = in.p[v]; bool deep = pit.count(v); double warp = 0; const Style* st = nullptr;
            for (auto& [f, nm] : list) { const Style& s = style(faces[f]); if (!st || s.warp > warp) { st = &s; warp = s.warp; } double e = deep ? sink(s, p, nm) * 0.8 : s.wear * (1.1 + 0.8 * noise(p * 5.0, 51)); for (auto& [g, unused] : list) e = min(e, 0.35 * faces[g].slim); q.push_back({nm, -e}); }
            outOf[v] = out.p.size(); out.p.push_back(p + lift(q) + (st ? drift(*st, p) : V3{})); out.joint.push_back(deep);
        }
        for (Seam& s : seams) {
            int va = org(s.half.front()), vb = dst(s.half.back());
            if (s.keep) { for (size_t i = 0; i < s.half.size(); i++) s.points.push_back({s.run[i], outOf[org(s.half[i])], false}); s.points.push_back({s.length, outOf[vb], false}); continue; }
            const Face &a = faces[s.left], &b = faces[s.right]; const Style &sa = style(a), &sb = style(b); Rand r(hashed(s.seed & 0xffffff, 5, a.seed & 0xffff, 11));
            struct Mark { double at; int kind; }; vector<Mark> m; double edge = min(sa.edge, sb.edge); const double room = 0.35 * min(a.slim, b.slim);
            for (auto& c : s.cuts) { m.push_back({c.at - c.half - edge * 0.8, 0}); m.push_back({c.at - c.half, 1}); m.push_back({c.at + c.half, 2}); m.push_back({c.at + c.half + edge * 0.8, 0}); }
            vector<Mark> q; for (auto& k : m) if (k.at > 0.004 && k.at < s.length - 0.004) { if (!q.empty() && k.at - q.back().at < 0.0035) { if (k.kind && !q.back().kind) q.back() = k; continue; } q.push_back(k); }
            double gap = (s.turn > 0 ? min(sa.reach, sb.reach) : 1.6 * min(sa.reach, sb.reach)) / detail; vector<Mark> all; double from = 0; int kindBefore = 0;
            auto fill = [&](double x, double y, int ka, int kb) { if (ka == 1 && kb == 2) return; double l = y - x; int k = std::floor(l / gap); if (k < 1) return; for (int i = 1; i <= k; i++) all.push_back({x + l * (i + 0.28 * r.in(-1, 1)) / (k + 1), 0}); };
            for (auto& k : q) { fill(from, k.at, kindBefore, k.kind); all.push_back(k); from = k.at; kindBefore = k.kind; } fill(from, s.length, kindBefore, 0);
            s.points.push_back({0, outOf[va], false}); size_t c = 0; double chip = 0;
            for (auto& k : all) {
                while (c < s.cuts.size() && k.at > s.cuts[c].at) { c++; chip = 0; } V3 nl, nr, p = spot(s, k.at); V2 ul = spot(s, k.at, true, &nl), ur = spot(s, k.at, false, &nr);
                double hl, hr; if (s.turn > 0 && !k.kind) { double e = noise({c * 7.7 + (s.seed & 4095) * 0.31, 0.5, 0.5}, 53) * 0.4 + 0.9 + 0.5 * noise(p * 9.0, 55); if (r.unit() < 0.10 * sa.chip * 4) e *= 2.6; hl = -sa.wear * e; hr = -sb.wear * e; } else { hl = -sink(sa, p, nl) * (s.turn > 0 ? 1.15 : 0.8); hr = -sink(sb, p, nr) * (s.turn > 0 ? 1.15 : 0.8); if (s.turn > 0) { hl = max(hl, -0.012); hr = max(hr, -0.012); } } hl = max(hl, -room); hr = max(hr, -room);
                hl += field(a, ul); hr += field(b, ur); const Style& w = sa.warp >= sb.warp ? sa : sb;
                s.points.push_back({k.at, (int)out.p.size(), k.kind > 0}); out.p.push_back(p + lift({{nl, hl}, {nr, hr}}) + drift(w, p)); out.joint.push_back(k.kind > 0 || s.turn <= 0);
            }
            s.points.push_back({s.length, outOf[vb], false}); (void)chip;
        }
    }

    struct Yard {
        Face* f; const Style* st; vector<vector<Border>> loops; Paths land, inner, wide; Paths taken; vector<Cell> cells;
        std::unordered_map<uint64_t, vector<pair<int, int>>> near, nook;
        Net net; vector<double> h; vector<int> out, rock; vector<V3> p; vector<int> index;
        vector<uint8_t> joint; vector<Tri> t; vector<int> source; vector<uint32_t> rocks; Rand r{1}; int count = 0;
        vector<Path> set; vector<Mood> mood; vector<V3> sore;
        static uint64_t key(int64_t x, int64_t y) { return ((uint64_t)(x + (1 << 24)) << 32) | (uint32_t)(y + (1 << 24)); }
    };
    static Paths thick(const Paths& lines, double r, bool square) { using namespace Clipper2Lib; return InflatePaths(lines, r * grain, JoinType::Miter, square ? EndType::Square : EndType::Butt, 2.0, 0.0); }

    void untangle(Yard& y) const {
        const double g = 0.25, one = 1 / grain, gap = 10 * one, far = 0.004; struct Edge { int l, i; }; size_t many = 0; for (auto& l : y.loops) many += l.size(); if (many < 3) return;
        vector<vector<V2>> p; for (auto& l : y.loops) { vector<V2> q; for (auto& b : l) q.push_back(b.at); p.push_back(q); }
        for (auto& q : p) { int n = q.size(); for (int i = 1; i <= n; i++) { V2 &a = q[i % n], b = q[(i - 1) % n]; if (len(a - b) > 2 * one) continue; int k = i + 1; while (k < i + n && len(q[k % n] - b) < 0.0005) k++; V2 d = unit(q[k % n] - b); a = b + d * gap; } }
        auto side = [&](V2 a, V2 b, V2 c) { double l = len(b - a); return l > 0 ? cross(b - a, c - a) / l : 0; };
        auto area = [&](const vector<V2>& q, int from, int to) { int n = q.size(); double s = 0; int c = from; while (c != to) { int e = (c + 1) % n; s += cross(q[c] - q[from], q[e] - q[from]); c = e; } return s; };
        int outer = 0; { double most = -1; for (size_t l = 0; l < p.size(); l++) { V2 lo{1e30, 1e30}, hi{-1e30, -1e30}; for (auto& q : p[l]) { lo = {min(lo.x, q.x), min(lo.y, q.y)}; hi = {max(hi.x, q.x), max(hi.y, q.y)}; } double size = len(hi - lo); if (size > most) { most = size; outer = l; } } }
        auto tongue = [&](const vector<V2>& q, int from, int to) { int n = q.size(), k = from; double sum = 0; for (int i = 0; i < 6; i++) { V2 a = q[k], b = q[(k + 1) % n], c = q[(k + 2) % n]; sum += std::atan2(cross(b - a, c - b), dot(b - a, c - b)); k = (k + 1) % n; if (k == to) return sum > 1.5; } return false; };
        for (int again = 0; again < 8; again++) {
            const double touch = 3e-4, step = 2.2e-4; std::unordered_map<uint64_t, vector<Edge>> bin; vector<vector<double>> close; for (auto& q : p) close.emplace_back(q.size(), 0.0);
            for (size_t l = 0; l < p.size(); l++) for (size_t i = 0; i < p[l].size(); i++) { V2 a = p[l][i], b = p[l][(i + 1) % p[l].size()]; for (int64_t u = std::floor((min(a.x, b.x) - far) / g); u <= std::floor((max(a.x, b.x) + far) / g); u++) for (int64_t v = std::floor((min(a.y, b.y) - far) / g); v <= std::floor((max(a.y, b.y) + far) / g); v++) bin[Yard::key(u, v)].push_back({(int)l, (int)i}); }
            for (size_t l = 0; l < p.size(); l++) for (size_t i = 0; i < p[l].size(); i++) {
                V2 c = p[l][i]; auto it = bin.find(Yard::key(std::floor(c.x / g), std::floor(c.y / g))); if (it == bin.end()) continue; int m = p[l].size();
                for (auto& e : it->second) { int n = p[e.l].size(); if (e.l == (int)l && (e.i == (int)i || (e.i + 1) % n == (int)i || (e.i + n - 1) % n == (int)i || (e.i + 2) % n == (int)i)) continue; V2 a = p[e.l][e.i], b = p[e.l][(e.i + 1) % n], d = b - a; double w = dot(d, d), t = w > 0 ? clamp(dot(c - a, d) / w, 0, 1) : 0; if (len(c - a - d * t) > touch || side(a, b, c) > 2e-5) continue; close[l][i] = max(close[l][i], step); close[e.l][e.i] = max(close[e.l][e.i], step); close[e.l][(e.i + 1) % n] = max(close[e.l][(e.i + 1) % n], step); (void)m; }
            }
            for (auto& [key, list] : bin) for (size_t x = 0; x < list.size(); x++) for (size_t z = x + 1; z < list.size(); z++) {
                Edge e = list[x], f = list[z]; int ne = p[e.l].size(), nf = p[f.l].size(); if (e.l == f.l && ((e.i + 1) % ne == f.i || (f.i + 1) % nf == e.i || e.i == f.i)) continue; V2 a = p[e.l][e.i], b = p[e.l][(e.i + 1) % ne], c = p[f.l][f.i], d = p[f.l][(f.i + 1) % nf];
                double sc = side(a, b, c), sd = side(a, b, d), sa = side(c, d, a), sb = side(c, d, b); if ((sc > 0) == (sd > 0) || (sa > 0) == (sb > 0)) continue; double least = min(min(std::fabs(sc), std::fabs(sd)), min(std::fabs(sa), std::fabs(sb))); if (least > 0.0015 || (e.l == f.l && e.l == outer && dot(b - a, d - c) < 0 && (tongue(p[e.l], e.i, f.i) || tongue(p[e.l], f.i, e.i)))) continue; double by = step + 0.6 * least; for (double* q : {&close[e.l][e.i], &close[e.l][(e.i + 1) % ne], &close[f.l][f.i], &close[f.l][(f.i + 1) % nf]}) *q = max(*q, by);
            }
            bool some = false; for (auto& q : close) for (double v : q) some = some || v > 0; if (!some) break; vector<vector<V2>> old = p;
            for (size_t l = 0; l < p.size(); l++) { int n = p[l].size(); for (int i = 0; i < n; i++) { if (close[l][i] <= 0) continue; V2 c = old[l][i], a = old[l][(i + n - 1) % n], b = old[l][(i + 1) % n]; double la = len(c - a), lb = len(b - c); if (la < 1e-9 || lb < 1e-9) continue; V2 u = (c - a) * (1 / la), w = (b - c) * (1 / lb), o{-u.y - w.y, u.x + w.x}; double m = len(o); if (m < 0.2) { o = u * (cross(u, w) > 0 ? -1.0 : 1.0); m = 1; } double grow = min(1.6, 2 / max(0.5, m)); p[l][i] = c + o * (1 / len(o) * min(close[l][i] * grow, 0.45 * max(la, lb))); } }
        }
        for (int round = 0; round < 40; round++) {
            std::unordered_map<uint64_t, vector<Edge>> bin;
            for (size_t l = 0; l < p.size(); l++) for (size_t i = 0; i < p[l].size(); i++) { V2 a = p[l][i], b = p[l][(i + 1) % p[l].size()]; for (int64_t u = std::floor((min(a.x, b.x) - far) / g); u <= std::floor((max(a.x, b.x) + far) / g); u++) for (int64_t v = std::floor((min(a.y, b.y) - far) / g); v <= std::floor((max(a.y, b.y) + far) / g); v++) bin[Yard::key(u, v)].push_back({(int)l, (int)i}); }
            auto wide = [&](int l, int i) -> V2& { return p[l][(i + p[l].size()) % p[l].size()]; };
            size_t moved = 0;
            auto shove = [&](int vl, int vi, int el, int ei, double want) {
                V2 &a = wide(el, ei), &b = wide(el, ei + 1), &c = wide(vl, vi); V2 d = b - a; double m = dot(d, d); if (m <= 0) return; V2 o = V2{-d.y, d.x} * (1 / std::sqrt(m)); double t = clamp(dot(c - a, d) / m, 0, 1), need = want - dot(c - a, o); if (want > 0 ? need <= 0 : need >= 0) return;
                double wa = 1 - t, wb = t, sum = 1 + wa * wa + wb * wb; double k = 1.02 * need / sum; c = c + o * k; a = a - o * (k * wa); b = b - o * (k * wb); moved++;
            };
            for (auto& [key, list] : bin) for (size_t x = 0; x < list.size(); x++) for (size_t z = x + 1; z < list.size(); z++) {
                Edge e = list[x], f = list[z]; if (e.l == f.l && e.i == f.i) continue; int ne = p[e.l].size(), nf = p[f.l].size();
                bool after = e.l == f.l && (e.i + 1) % ne == f.i, before = e.l == f.l && (f.i + 1) % nf == e.i;
                V2 a = wide(e.l, e.i), b = wide(e.l, e.i + 1), c = wide(f.l, f.i), d = wide(f.l, f.i + 1);
                if (max(a.x, b.x) + far < min(c.x, d.x) || max(c.x, d.x) + far < min(a.x, b.x) || max(a.y, b.y) + far < min(c.y, d.y) || max(c.y, d.y) + far < min(a.y, b.y)) continue;
                double sc = side(a, b, c), sd = side(a, b, d), sa = side(c, d, a), sb = side(c, d, b);
                auto on = [&](V2 q, V2 u, V2 w) { V2 h = w - u; double m = dot(h, h), t = m > 0 ? dot(q - u, h) / m : 0; return t > -1e-9 && t < 1 + 1e-9; };
                if (after || before) {
                    Edge s = after ? e : f, t = after ? f : e; V2 u = wide(s.l, s.i), v = wide(s.l, s.i + 1), w = wide(t.l, t.i + 1); if (dot(v - u, w - v) >= 0) continue;
                    double q = side(u, v, w), r = side(v, w, u); if (len(w - v) < len(v - u)) { if (std::fabs(q) < gap * 0.8) shove(t.l, t.i + 1, s.l, s.i, q < 0 ? -gap : gap); } else if (std::fabs(r) < gap * 0.8) shove(s.l, s.i, t.l, t.i, r < 0 ? -gap : gap); continue;
                }
                bool crossed = ((sc > 0) != (sd > 0)) && ((sa > 0) != (sb > 0));
                struct Hit { double depth; int vl, vi, el, ei; double now; }; Hit h[4] = {{std::fabs(sc), f.l, f.i, e.l, e.i, sc}, {std::fabs(sd), f.l, f.i + 1, e.l, e.i, sd}, {std::fabs(sa), e.l, e.i, f.l, f.i, sa}, {std::fabs(sb), e.l, e.i + 1, f.l, f.i, sb}}; bool near[4] = {on(c, a, b), on(d, a, b), on(a, c, d), on(b, c, d)};
                if (crossed && std::min({h[0].depth, h[1].depth, h[2].depth, h[3].depth}) > gap * 0.8) { int k = -1; for (int i = 0; i < 4; i++) if (near[i] && h[i].depth < far && (k < 0 || h[i].depth < h[k].depth)) k = i; if (k >= 0) shove(h[k].vl, h[k].vi, h[k].el, h[k].ei, h[k].now > 0 ? -gap : gap); continue; }
                for (int k = 0; k < 4; k++) {
                    if (!near[k] || h[k].depth >= gap * 0.8) continue; double want = h[k].now > 0 ? 1 : -1;
                    if (dot(b - a, d - c) < 0 && h[k].depth < 1e-7) { bool land = true; if (e.l == f.l) { double u = area(p[e.l], (e.i + 1) % ne, f.i), v = area(p[e.l], (f.i + 1) % nf, e.i); land = (u > 0) == (v > 0) || std::fabs(u) < 1e-7 || std::fabs(v) < 1e-7 ? (std::fabs(u) < 1e-7 || std::fabs(v) < 1e-7 ? h[k].now >= 0 : true) : false; } want = land ? 1 : -1; }
                    shove(h[k].vl, h[k].vi, h[k].el, h[k].ei, want * gap);
                }
            }
            if (!moved) break;
        }
        for (size_t l = 0; l < p.size(); l++) for (size_t i = 0; i < p[l].size(); i++) y.loops[l][i].q = fix(p[l][i]);
    }

    void outline(Yard& y) {
        Face& f = *y.f; std::unordered_map<int, char> seen; vector<vector<Border>> open; vector<double> drift;
        for (int t : f.tri) for (int k = 0; k < 3; k++) {
            int h0 = 3 * t + k, w = twin[h0]; if (w >= 0 && faceOf[w / 3] == f.id) continue; if (seen.count(h0)) continue;
            vector<Border> loop; int h = h0; double shift = 0; V2 last{}; bool any = false; vector<int> ring;
            do { seen[h] = 1; ring.push_back(h); int g = nx(h); int guard = 0; while (twin[g] >= 0 && faceOf[twin[g] / 3] == f.id && ++guard < 100000) g = nx(twin[g]); h = g; } while (h != h0 && !seen[h]);
            size_t start = 0; for (size_t i = 0; i < ring.size(); i++) { size_t j = (i + ring.size() - 1) % ring.size(); if (seamOf[ring[i]] != seamOf[ring[j]]) { start = i; break; } int s = seamOf[ring[i]]; bool left = seams[s].left == f.id && seams[s].half[seatOf[ring[i]]] == ring[i]; if (left ? seatOf[ring[i]] == 0 : seatOf[ring[i]] == (int)seams[s].half.size() - 1) { start = i; break; } }
            for (size_t c = 0; c < ring.size();) {
                int e = ring[(start + c) % ring.size()], sid = seamOf[e]; const Seam& s = seams[sid]; bool left = s.half[seatOf[e]] == e; c += s.half.size(); int n = s.points.size();
                for (int i = 0; i + 1 < n; i++) {
                    const SeamPoint& q = s.points[left ? i : n - 1 - i]; V2 u = spot(s, q.at, left); if (f.round) { u.x += shift; if (any) { double j = std::round((last.x - u.x) / f.period) * f.period; if (std::fabs(j) > 1e-6) { u.x += j; shift += j; } } } last = u; any = true;
                    Border b; b.q = fix(u); b.at = u; b.out = q.out; b.sharp = s.turn > 0; b.nook = s.turn < 0; b.lip = q.lip; if (!loop.empty() && loop.back().q == b.q && loop.back().out == b.out) continue; loop.push_back(b);
                }
            }
            while (loop.size() > 1 && loop.back().q == loop.front().q && loop.back().out == loop.front().out) loop.pop_back();
            if (loop.size() < 3) continue;
            if (f.round) { V2 a = real(loop.front().q); double back = std::round((last.x - a.x) / f.period); if (std::fabs(back) > 0.5) { open.push_back(loop); drift.push_back(back); continue; } }
            y.loops.push_back(loop);
        }
        if (f.round && open.size() == 2) {
            int up = drift[0] > 0 ? 0 : 1; auto &low = open[up], &high = open[1 - up]; double best = 1e30, at = 0; Rand r(f.seed + 91);
            for (int tries = 0; tries < 24; tries++) { double c = f.lo.x + f.period * (tries + r.unit()) / 24, bad = 0; for (auto& l : y.loops) { double a = 1e30, b = -1e30; for (auto& q : l) { double x = real(q.q).x; a = min(a, x); b = max(b, x); } double x = c + std::ceil((a - 0.45 - c) / f.period) * f.period; if (x < b + 0.45) bad += 1 + b - a; } if (bad < best) { best = bad; at = c; if (bad == 0) break; } }
            auto pick = [&](vector<Border>& l) { size_t b = 0; double d = 1e30; for (size_t i = 0; i < l.size(); i++) { double x = real(l[i].q).x - at; x -= std::round(x / f.period) * f.period; if (std::fabs(x) + (l[i].lip ? 0.1 : 0) < d) { d = std::fabs(x) + (l[i].lip ? 0.1 : 0); b = i; } } std::rotate(l.begin(), l.begin() + b, l.end()); };
            pick(low); pick(high); auto level = [&](vector<Border>& l, double first, double dir) { double prev = first; for (size_t i = 0; i < l.size(); i++) { V2 u = l[i].at; u.x -= std::round((u.x - prev) / f.period) * f.period; if (i && dir * (u.x - prev) < -f.period * 0.4) u.x += dir * f.period; l[i].at = u; l[i].q = fix(u); prev = u.x; } };
            level(low, at, 1); double base = real(low.front().q).x; level(high, base + f.period, -1);
            vector<Border> cut; V2 a = real(low.front().q), b = real(high.front().q); b.x -= f.period; int ka = band(f, a) + 1; vector<V2> way = {a}; double u = a.x;
            for (int k = ka; k < (int)f.lines.size(); k++) { double v = line(f, k, u); if (v > b.y - 0.1) break; if (v < a.y + 0.08) continue; way.push_back({u, v}); double t = clamp((v - a.y) / max(0.1, b.y - a.y), 0, 1), next = mix(a.x, b.x, t) + (k % 2 ? 0.17 : -0.17) + r.in(-0.05, 0.05); way.push_back({next, line(f, k, next)}); u = next; }
            way.push_back(b); vector<V2> fine; for (size_t i = 0; i + 1 < way.size(); i++) { int n = max(1.0, std::ceil(len(way[i + 1] - way[i]) / 0.2)); for (int k = 0; k < n; k++) if (i || k) fine.push_back(way[i] + (way[i + 1] - way[i]) * (double(k) / n)); }
            for (auto& q : fine) { V3 nm, p = place(f, q, nm); Border c; c.q = fix(q); c.at = q; c.out = -2 - (int)y.p.size(); y.p.push_back(p + nm * (-sink(*y.st, p, nm)) + this->drift(*y.st, p)); y.joint.push_back(1); cut.push_back(c); }
            vector<Border> whole = low; Border end = low.front(); end.at.x += f.period; end.q = fix(end.at); end.sharp = false; whole.push_back(end);
            for (auto c : cut) { c.at.x += f.period; c.q = fix(c.at); whole.push_back(c); }
            for (auto& q : high) whole.push_back(q); Border tail = high.front(); tail.at.x -= f.period; tail.q = fix(tail.at); tail.sharp = false; whole.push_back(tail);
            for (size_t i = cut.size(); i-- > 0;) whole.push_back(cut[i]);
            for (auto& l : y.loops) { double m = 0, v = 0; for (auto& q : l) { m += real(q.q).x / l.size(); v += real(q.q).y / l.size(); } double c = mix(a.x, b.x, clamp((v - a.y) / max(0.1, b.y - a.y), 0, 1)); double k = std::floor((m - c) / f.period); for (auto& q : l) { q.at.x -= k * f.period; q.q = fix(q.at); } }
            y.loops.insert(y.loops.begin(), whole);
        } else for (auto& l : open) y.loops.push_back(l);
        untangle(y);
        for (auto& l : y.loops) { double run = 0; for (size_t i = 0; i < l.size(); i++) { l[i].run = run; run += len(real(l[(i + 1) % l.size()].q) - real(l[i].q)); } }
    }

    double loose() const { return detail < 1 ? 1 / (detail * detail) : 1; }
    static double areaOf(const Path& p) { return Clipper2Lib::Area(p) / (grain * grain); }
    static double girth(const Path& p) { double g = 0; for (size_t i = 0; i < p.size(); i++) g += len(real(p[(i + 1) % p.size()]) - real(p[i])); return g; }

    void survey(Yard& y) {
        using namespace Clipper2Lib; const double j = y.st->joint / 2; Paths soft, sharp;
        for (size_t l = 0; l < y.loops.size(); l++) {
            auto& loop = y.loops[l]; Path p; for (auto& b : loop) p.push_back(b.q); y.land.push_back(p); size_t n = loop.size();
            size_t s0 = 0; for (size_t i = 0; i < n; i++) if (loop[i].sharp != loop[(i + n - 1) % n].sharp) { s0 = i; break; }
            Path run; bool kind = loop[s0].sharp;
            for (size_t c = 0; c <= n; c++) { auto& b = loop[(s0 + c) % n]; run.push_back(b.q); if (c == n || b.sharp != kind) { if (run.size() > 1) (kind ? sharp : soft).push_back(run); run = {b.q}; kind = b.sharp; } }
            for (size_t i = 0; i < n; i++) {
                if (!loop[i].sharp && !loop[i].nook) continue; auto& bins = loop[i].sharp ? y.near : y.nook; Pt a = loop[i].q, b = loop[(i + 1) % n].q; double g = 0.25 * grain; int64_t x0 = std::floor(min(a.x, b.x) / g), x1 = std::floor(max(a.x, b.x) / g), y0 = std::floor(min(a.y, b.y) / g), y1 = std::floor(max(a.y, b.y) / g);
                for (int64_t u = x0; u <= x1; u++) for (int64_t v = y0; v <= y1; v++) bins[Yard::key(u, v)].push_back({(int)l, (int)i});
            }
        }
        Paths strips = thick(soft, j, false), outer = thick(sharp, 0.09, true);
        y.inner = Difference(y.land, strips, FillRule::NonZero); y.wide = Union(y.land, outer, FillRule::NonZero);
    }
    bool rimAt(const Yard& y, const Pt& q, int& loop, double& run, double tol = 3e-4) const {
        double g = 0.25 * grain, best = tol; bool hit = false; int64_t cx = std::floor(q.x / g), cy = std::floor(q.y / g); V2 p = real(q);
        for (int64_t u = cx - 1; u <= cx + 1; u++) for (int64_t v = cy - 1; v <= cy + 1; v++) { auto it = y.near.find(Yard::key(u, v)); if (it == y.near.end()) continue; for (auto [l, i] : it->second) { auto& L = y.loops[l]; V2 a = real(L[i].q), b = real(L[(i + 1) % L.size()].q), d = b - a; double m = dot(d, d), t = m > 0 ? clamp(dot(p - a, d) / m, 0, 1) : 0, e = len(p - a - d * t); if (e < best) { best = e; loop = l; run = L[i].run + t * std::sqrt(m); hit = true; } } }
        return hit;
    }

    double shy(const Yard& y, const Pt& q, double h) const {
        auto& bins = h < 0 ? y.near : y.nook; if (bins.empty() || std::fabs(h) < 0.003) return h; double g = 0.25 * grain, best = 0.07, free = 0.003; int64_t cx = std::floor(q.x / g), cy = std::floor(q.y / g); V2 p = real(q);
        for (int64_t u = cx - 1; u <= cx + 1; u++) for (int64_t v = cy - 1; v <= cy + 1; v++) { auto it = bins.find(Yard::key(u, v)); if (it == bins.end()) continue; for (auto [l, i] : it->second) { auto &a = y.loops[l][i], &b = y.loops[l][(i + 1) % y.loops[l].size()]; V2 s = real(a.q), d = real(b.q) - s; double m = dot(d, d), w = m > 0 ? clamp(dot(p - s, d) / m, 0, 1) : 0, e = len(p - s - d * w); if (e < best) { best = e; free = h < 0 && (a.lip || b.lip) ? 0.012 : 0.003; } } }
        if (best >= 0.07) return h; double most = free + 0.75 * best; return clamp(h, -most, most);
    }
    int put(Yard& y, const Pt& q, double h, int out, int rock) {
        size_t n = y.net.p.size(); int v = y.net.add(q); if (y.net.p.size() > n) { y.h.push_back(h); y.out.push_back(out); y.rock.push_back(rock); } return v;
    }

    void setStone(Yard& y, const Path& raw, Mood mood, Rand r) {
        using namespace Clipper2Lib; const Style& s = mood.st ? *mood.st : *y.st; Face& f = *y.f; double joint = s.joint;
        struct Dot { Pt q; int loop = -1; double run = 0; bool rim = false; int out = -1; };
        double A = areaOf(raw); if (A < 0.0009) return; double wideness = 2 * A / girth(raw); if (wideness < 0.012) return;
        vector<Dot> d; for (auto& q : raw) { Dot k; k.q = q; k.rim = rimAt(y, q, k.loop, k.run); if (!d.empty() && len(real(q) - real(d.back().q)) < 0.0025 && (d.back().rim || !k.rim)) continue; d.push_back(k); }
        size_t n = d.size(); if (n < 3) return; vector<char> along(n, 0);
        auto total = [&](int l) { auto& L = y.loops[l]; return L.back().run + len(real(L.front().q) - real(L.back().q)); };
        for (size_t i = 0; i < n; i++) { Dot &a = d[i], &b = d[(i + 1) % n]; if (!a.rim || !b.rim || a.loop != b.loop) continue; double c = len(real(b.q) - real(a.q)), g = b.run - a.run, T = total(a.loop); if (g < -1e-6) g += T; if (std::fabs(g - c) > 0.004 + 0.02 * c) continue; int l; double w; V2 m = (real(a.q) + real(b.q)) * 0.5; if (rimAt(y, fix(m), l, w, 1.5e-3)) along[i] = 1; }
        vector<Dot> ring; bool all = true; for (char c : along) all = all && c;
        if (all) { auto& L = y.loops[d[0].loop]; for (auto& b : L) { Dot k; k.q = b.q; k.rim = true; k.out = b.out; ring.push_back(k); } along.assign(ring.size(), 1); }
        else {
            size_t s0 = 0; for (size_t i = 0; i < n; i++) if (!along[(i + n - 1) % n]) { s0 = i; if (along[i]) break; }
            vector<char> mark;
            for (size_t c = 0; c < n;) {
                size_t i = (s0 + c) % n; if (!along[i]) { Dot k = d[i]; if (!(c && mark.size() && mark.back() == 2 && ring.back().q == k.q)) { bool lone = k.rim && !along[(i + n - 1) % n]; if (!k.rim) { ring.push_back(k); mark.push_back(0); } else if (lone) { } } c++; continue; }
                size_t e = c; while (e < n && along[(s0 + e) % n]) e++; Dot &a = d[i], &b = d[(s0 + e) % n]; auto& L = y.loops[a.loop]; double T = total(a.loop); int m = L.size(), ia = -1, ib = -1; double da = 0.034, db = 0.034;
                auto gap = [&](double x, double w) { double q = x - w; q -= std::round(q / T) * T; return q; };
                for (int k = 0; k < m; k++) { double ga = std::fabs(gap(L[k].run, a.run)), gb = std::fabs(gap(L[k].run, b.run)); if (L[k].lip) { ga *= 0.25; gb *= 0.25; } if (ga < da) { da = ga; ia = k; } if (gb < db) { db = gb; ib = k; } }
                double span = b.run - a.run; if (span < 0) span += T;
                if (ia < 0) { double q = 1e30; for (int k = 0; k < m; k++) { double g = gap(L[k].run, a.run); if (g < -1e-9) g += T; if (g < q && g < span) { q = g; ia = k; } } }
                if (ib < 0) { double q = 1e30; for (int k = 0; k < m; k++) { double g = gap(b.run, L[k].run); if (g < -1e-9) g += T; if (g < q && g < span) { q = g; ib = k; } } }
                double got = ia >= 0 && ib >= 0 ? L[ib].run - L[ia].run : -1; if (got < 0 && ia >= 0 && ib >= 0) got += T;
                if (ia >= 0 && ib >= 0 && ia != ib && got < span + 0.09) { for (int k = ia;; k = (k + 1) % m) { Dot q; q.q = L[k].q; q.rim = true; q.out = L[k].out; q.loop = a.loop; ring.push_back(q); mark.push_back(k == ib ? 2 : 1); if (k == ib) break; } }
                c = e; if (c < n && !along[(s0 + c) % n]) { c++; }
            }
            along.clear(); for (char k : mark) along.push_back(k == 1);
        }
        n = ring.size(); if (n < 3) return;
        vector<Dot> a; vector<char> rimEdge; double shake = min(s.shake, 0.38 * joint), reach = s.reach / detail;
        for (size_t i = 0; i < n; i++) {
            Dot k = ring[i], w = ring[(i + 1) % n]; V2 p = real(k.q), q = real(w.q); double L = len(q - p); if (L < 0.0016 && !(k.rim && along[i])) { if (!k.rim) continue; }
            if (!k.rim) { V2 b = p + V2{r.bell(), r.bell()} * shake; k.q = fix(b); } a.push_back(k); rimEdge.push_back(along[i]);
            if (!along[i] && L > reach * 1.3) { int m = std::ceil(L / reach); V2 o = unit(V2{-(q - p).y, (q - p).x}); double bow = r.bell() * shake * 1.2; for (int c = 1; c < m; c++) { double t = (c + 0.3 * r.in(-1, 1)) / m; Dot e; V2 x = p + (q - p) * t + o * (bow * 4 * t * (1 - t) + shake * r.bell()); e.q = fix(x); a.push_back(e); rimEdge.push_back(0); } }
        }
        n = a.size(); if (n < 3) return; Path shape; for (auto& k : a) shape.push_back(k.q); double area = areaOf(shape); if (area < 0.0006) return; wideness = 2 * area / girth(shape);
        double old = 1; if (s.age > 0) { V2 z{}; for (auto& k : a) z = z + real(k.q) * (1.0 / n); V3 nm, p = place(f, z, nm); old = loss(s, p, nm); } const double open = s.age > 0 ? smooth(0.35, 1.0, old) : 1;
        int id = ++y.count; double edge = min(s.edge * r.in(0.8, 1.35) * mix(0.62, 1, open), 0.42 * wideness), arris = min(s.edge * 0.7 + s.wear * 2.2, 0.42 * wideness);
        vector<double> ease(n, 1), shut(n, 1); if (s.nick > 0 || s.tight > 0) for (size_t i = 0; i < n; i++) { V3 nm, p = place(f, real(a[i].q), nm); ease[i] = s.nick > 0 ? clamp(std::exp(s.nick * (2.6 * noise(p * 3.7, 95) + 1.5 * noise(p * 9.0, 96))), 0.25, 2.4) : 1; if (s.tight > 0) { double q = smooth(0.30 - 0.6 * s.tight, 0.42 - 0.6 * s.tight, noise(p * 1.9, 97)); shut[i] = 1 - 0.85 * q; ease[i] *= 1 - 0.7 * q; } }
        Path c; for (size_t i = 0; i < n; i++) {
            V2 p = real(a[i].q), u = unit(p - real(a[(i + n - 1) % n].q)), w = unit(real(a[(i + 1) % n].q) - p), n0{-u.y, u.x}, n1{-w.y, w.x}; double d0 = rimEdge[(i + n - 1) % n] ? arris : min(edge * ease[i], 0.42 * wideness), d1 = rimEdge[i] ? arris : min(edge * ease[i], 0.42 * wideness), det = cross(n0, n1); V2 x;
            if (std::fabs(det) > 0.25) x = V2{(d0 * n1.y - d1 * n0.y) / det, (n0.x * d1 - n1.x * d0) / det}; else x = (n0 * d0 + n1 * d1) * (1 / max(0.4, 1 + dot(n0, n1))); double l = len(x), cap = 2.2 * max(d0, d1); if (l > cap) x = x * (cap / l); x = x * r.in(0.88, 1.16); c.push_back(fix(p + x));
        }
        Paths top = Union(Paths{c}, FillRule::Positive); Paths keep; for (auto& q : top) if (areaOf(q) > 0.0003) keep.push_back(SimplifyPath(q, mix(0.0032, 0.0016, open) * loose() * grain)); for (auto it = keep.begin(); it != keep.end();) it = it->size() < 3 ? keep.erase(it) : it + 1;
        double onRim = 0, round = 0; for (size_t i = 0; i < n; i++) { double l = len(real(a[(i + 1) % n].q) - real(a[i].q)); round += l; if (rimEdge[i]) onRim += l; } const bool slim = wideness < 0.042 && onRim > 0.55 * round; if (slim) keep.clear();
        V2 mid{}; { double sx = 0, sy = 0, sw = 0; for (size_t i = 0; i < n; i++) { V2 p = real(a[i].q), q = real(a[(i + 1) % n].q); double k = cross(p, q); sx += (p.x + q.x) * k; sy += (p.y + q.y) * k; sw += k; } if (std::fabs(sw) > 1e-12) mid = {sx / (3 * sw), sy / (3 * sw)}; }
        double calm = s.age > 0 ? mix(0.6, 1.15, smooth(0.3, 1.2, old)) : 1;
        if (s.age > 0 && s.sink * old < 0.0095 && onRim < 0.02 * round && (area < 0.0045 || wideness < 0.02)) return;
        double size = std::sqrt(area), proud = s.proud * r.bell() * 1.4 * mood.coarse * calm + max(mood.lift, -0.5 * s.sink), belly = s.belly * r.in(0.3, 1.5) * min(1.0, size / 0.35); const bool large = s.bald > 0 && size > 0.3; if (large) belly = (r.unit() < 0.36 ? -1 : 1) * r.in(0.010, 0.028); V2 lean{s.lean * r.bell(), s.lean * r.bell()}; double flock = 1; if (s.lap > 0) { V3 fn, fp = place(f, mid, fn); double q = noise(fp * (1 / 1.1), 93) + 0.35 * noise(fp * (1 / 0.45), 94); flock = 0.12 + 5.5 * smooth(0.08, 0.36, q); lean = lean * (0.55 + 0.42 * flock); } bool lost = r.unit() < s.lost * flock && wideness > 0.05 && std::none_of(rimEdge.begin(), rimEdge.end(), [](char k) { return k; }); double hole = lost ? min(r.in(0.07, 0.16) * s.hole, 0.9 * wideness) : 0; const double lap = s.lap > 0 ? s.lap * r.in(0.6, 1.4) : 0, lapSide = f.dv.y < 0 ? -1 : 1; if (s.slip > 0 && r.unit() < s.slip * flock) { lean.x += (r.unit() < 0.5 ? -1 : 1) * r.in(0.05, 0.09); proud += r.in(0.008, 0.02); } if (s.drop > 0 && r.unit() < s.drop) { proud -= r.in(0.010, 0.032); lean = lean * 2.6; }
        if (s.bald > 0 && !lost && std::none_of(rimEdge.begin(), rimEdge.end(), [](char k) { return k; })) { V3 nm, p = place(f, mid, nm); double b = stripped(s, p); if (b > 0) for (auto& k : ring) { int l; double w; if (rimAt(y, k.q, l, w, 0.24)) { b = 0; break; } } if (b > 0) { hole = b * r.in(0.75, 1.3); lean = lean * 2.5; } }
        double sx = 1e-6, sy = 1e-6; for (auto& k : a) { V2 q = real(k.q) - mid; sx = max(sx, std::fabs(q.x)); sy = max(sy, std::fabs(q.y)); }
        double scar = 0, scarAt = 0; V2 scarWay{}; bool struck = false; if (s.spall > 0 && size > 0.22 && r.unit() < s.spall) { if (r.unit() < 0.5) struck = true; else { double t = r.in(0, 6.2832); scarWay = {std::cos(t), std::sin(t)}; scarAt = r.in(-0.15, 0.45) * (std::fabs(scarWay.x) * sx + std::fabs(scarWay.y) * sy); scar = r.in(0.018, 0.038); } }
        auto relief = [&](V2 q) { V2 e = q - mid; V3 m = V3{q.x * 6.1, q.y * 6.1, id * 3.17}; double k = 1 - 0.8 * (e.x * e.x / (sx * sx) + e.y * e.y / (sy * sy)); return proud + lap * (0.5 - 0.5 * lapSide * clamp(e.y / sy, -1, 1)) + clamp(dot(lean, e), s.bald > 0 ? -0.03 : -0.02, s.bald > 0 ? 0.03 : 0.02) + belly * max(-0.6, k) - (scar > 0 ? scar * smooth(0, 0.028, dot(scarWay, e) - scarAt + 0.09 * noise(m * 1.3, 98)) : 0) + s.rough * mood.coarse * (noise(m, 61) + 0.5 * noise(m * 2.7, 62)) - hole; };
        const bool flush = open < 0.05 && !slim && !lost;
        vector<int> vid(n, -1); auto here = [&](const Pt& q) { V3 nm, p = place(f, real(q), nm); return sink(s, p, nm) / s.sink; };
        for (size_t i = 0; i < n; i++) { int o = a[i].out; vid[i] = put(y, a[i].q, a[i].rim ? 0 : -(s.age > 0 ? s.sink * mix(old, here(a[i].q), 0.5) : s.sink) * shut[i] * r.in(0.75, 1.35) + field(f, real(a[i].q)) - hole * 0.85, a[i].rim ? o : -1, -1); }
        for (size_t i = 0; i < n; i++) if (!rimEdge[i]) y.net.constrain(vid[i], vid[(i + 1) % n], 2);
        const bool snapped = struck || (large && r.unit() < 0.17); int chipped = (snapped || r.unit() < s.chip) && keep.size() ? int(r.unit() * keep[0].size()) : -1;
        for (size_t k = 0; k < keep.size(); k++) {
            Path& q = keep[k]; if (areaOf(q) < 0) continue; vector<int> w; for (size_t i = 0; i < q.size(); i++) { V2 p = real(q[i]); double h = relief(p); if ((int)i == chipped && k == 0) { p = p + (mid - p) * clamp((struck ? r.in(0.10, 0.18) : snapped ? r.in(0.07, 0.13) : r.in(0.03, 0.06)) / max(0.05, len(mid - p)), 0, 0.5); h = max(h - r.in(0.004, 0.012) * (struck ? 2.5 : 1) * mix(0.3, 1, open), min(h, -0.7 * s.sink * (s.age > 0 ? mix(old, here(q[i]), 0.5) : 1.0))); q[i] = fix(p); } w.push_back(put(y, q[i], h + field(f, p), -1, id)); }
            for (size_t i = 0; i < w.size(); i++) y.net.constrain(w[i], w[(i + 1) % w.size()], 4);
        }
        if (keep.empty()) { put(y, fix(mid), (slim ? 0.0 : relief(mid) - 0.3 * s.sink * old) + field(f, mid), -1, id); }
        else {
            double g = s.step / detail * (large || scar > 0 || struck ? 0.75 : mix(1.5, 1, open)); Paths core = InflatePaths(keep, -0.5 * g * grain, JoinType::Miter, EndType::Polygon); bool some = false;
            for (auto& q : core) { if (areaOf(q) < 0.0004) continue; Rect64 b = GetBounds(q); V2 lo = real(Pt(b.left, b.top)), hi = real(Pt(b.right, b.bottom)); int nx = max(1.0, std::round((hi.x - lo.x) / g)), ny = max(1.0, std::round((hi.y - lo.y) / g));
                for (int i = 0; i < nx; i++) for (int j = 0; j < ny; j++) { V2 p{lo.x + (hi.x - lo.x) * (i + 0.5 + 0.3 * r.in(-1, 1)) / nx, lo.y + (hi.y - lo.y) * (j + 0.5 + 0.3 * r.in(-1, 1)) / ny}; Pt z = fix(p); if (PointInPolygon(z, q) == PointInPolygonResult::IsOutside) continue; put(y, z, relief(p) + field(f, p), -1, id); some = true; } }
            if (!some && (flush || area > 0.008) && PointInPolygon(fix(mid), keep[0]) == PointInPolygonResult::IsInside) put(y, fix(mid), relief(mid) + field(f, mid), -1, id);
        }
    }

    void cut(Yard& y, const Paths& cells, double joint, double round, vector<Path>& got, const Paths* inner = nullptr) {
        using namespace Clipper2Lib; double j = joint / 2;
        Paths a = round > 0.002 ? InflatePaths(InflatePaths(cells, -(j + round) * grain, JoinType::Miter, EndType::Polygon, 3.0), round * grain, JoinType::Round, EndType::Polygon, 2.0, 0.0035 * loose() * grain) : InflatePaths(cells, -j * grain, JoinType::Miter, EndType::Polygon, 3.0);
        a = Intersect(a, inner ? *inner : y.inner, FillRule::NonZero); for (auto& q : a) if (areaOf(q) > 0.0009) got.push_back(SimplifyPath(q, 0.0012 * loose() * grain));
    }

    void edges(Yard& y) {
        using namespace Clipper2Lib; Face& f = *y.f; const Style& s = *y.st; std::unordered_map<int, char> seen;
        for (int t : f.tri) for (int k = 0; k < 3; k++) {
            int h = 3 * t + k; if (twin[h] >= 0 && faceOf[twin[h] / 3] == f.id) continue; int id = seamOf[h]; const Seam& m = seams[id]; if (seen.count(id)) continue; seen[id] = 1; if (m.turn <= 0 || m.keep || f.round) continue;
            bool left = m.left == f.id; const Face& g = faces[left ? m.right : m.left]; const Style& o = style(g);
            if (m.owner == f.id) continue; if (m.owner < 0 && !m.loose && s.lay != "whole" && o.lay != "whole") continue; if (s.lay == "whole") continue;
            vector<Division> c = {{0, 0}}; for (auto& q : m.cuts) c.push_back(q); c.push_back({m.length, 0}); Rand r(hashed(id, f.seed & 0xffff, 77, 1));
            auto at = [&](double q) { return spot(m, clamp(q, 0, m.length), left); };
            auto away = [&](double q) { double e = min(0.04, m.length * 0.2); V2 d = unit(at(q + e) - at(q - e)); if (!left) d = d * -1; return V2{-d.y, d.x}; };
            V3 on; spot(m, m.length / 2, !left, &on); bool head = on.y < -0.7, arch = g.shape == Shape::arch && m.owner == g.id; V2 far = away(m.length / 2);
            auto reflex = [&](bool atEnd) { V2 e = at(atEnd ? m.length : 0), d = unit(e - at(atEnd ? m.length - 0.05 : 0.05)); V2 q = e + d * 0.05 + far * 0.02; return PointInPolygon(fix(q), y.land[0]) == PointInPolygonResult::IsInside && std::none_of(y.land.begin() + 1, y.land.end(), [&](const Path& p) { return PointInPolygon(fix(q), p) == PointInPolygonResult::IsInside; }); };
            double bearA = 0, bearB = 0; if (!arch && m.length < 6) { if (reflex(false)) bearA = head ? r.in(0.18, 0.32) : r.in(0.05, 0.2); if (reflex(true)) bearB = head ? r.in(0.18, 0.32) : r.in(0.05, 0.2); }
            double deep = arch ? o.ring : o.thick > 0 && !head ? o.thick : f.shape == Shape::wall ? s.course * (head ? min(1.5, 0.9 + 0.35 * m.length) : 0.95) : min(0.5, 0.5 * (s.wide0 + s.wide1)); vector<Path> second; double reachOf = 0;
            for (size_t i = 0; i + 1 < c.size(); i++) {
                double a = c[i].at, b = c[i + 1].at; V2 ta = at(a), tb = at(b), dir = unit(tb - ta);
                if (m.owner >= 0 && f.shape == Shape::wall && !arch && std::fabs(dir.y) > 0.9) continue; if (f.shape == Shape::wall && !arch && std::fabs(dir.y) > 0.35 && b - a < 0.3) continue;
                if (arch) { bool steep = std::fabs(dir.y) > 0.975; bool w = (i > 0 && c[i].wedge) || (i + 2 < c.size() && c[i + 1].wedge); if (steep && !w) continue; if (std::fabs(dir.y) > 0.995) continue; }
                double q = deep * (arch ? (o.ring2 > 0 ? 1 : r.in(0.88, 1.14)) : r.in(0.93, 1.07)); if (!arch && !head && f.shape == Shape::floor) q *= r.in(0.8, 1.25);
                Path p; int n = max(2.0, std::ceil((b - a) / 0.12)); vector<V2> near, farther;
                for (int e = 0; e <= n; e++) { double w = mix(a, b, double(e) / n); V2 z = at(w), o2 = away(clamp(w, 0.001, m.length - 0.001)); near.push_back(z - o2 * 0.05); farther.push_back(z + o2 * q); }
                if (i == 0) { double e = bearA > 0 ? bearA : arch ? 0 : 0.08; near.front() = near.front() - dir * e; farther.front() = farther.front() - dir * e; } if (i + 2 == c.size()) { double e = bearB > 0 ? bearB : arch ? 0 : 0.08; near.back() = near.back() + dir * e; farther.back() = farther.back() + dir * e; }
                for (auto& z : near) p.push_back(fix(z)); for (size_t e = farther.size(); e-- > 0;) p.push_back(fix(farther[e])); if (Area(p) < 0) std::reverse(p.begin(), p.end());
                y.cells.push_back({p, s.joint, arch ? 0 : head ? 1 : 2, false}); reachOf = max(reachOf, b);
            }
            if (arch && o.ring2 > 0) {
                double a0 = -1, a1 = -1; for (size_t i = 0; i + 1 < c.size(); i++) { V2 dir = unit(at(c[i + 1].at) - at(c[i].at)); bool w = std::fabs(dir.y) < 0.975; if (w) { if (a0 < 0) a0 = c[i].at; a1 = c[i + 1].at; } }
                if (a1 > a0) { int n = max(3.0, std::round((a1 - a0) * (1 + o.ring / max(1.0, 0.32 * (a1 - a0))) / (o.wedge * 0.8))); double w = a0; vector<double> e = {a0}; for (int i = 1; i < n; i++) e.push_back(a0 + (a1 - a0) * (i + 0.22 * r.in(-1, 1)) / n); e.push_back(a1); (void)w;
                    for (int i = 0; i < n; i++) { Path p; vector<V2> x, z; for (int q = 0; q <= 3; q++) { double v = mix(e[i], e[i + 1], q / 3.0); V2 u = at(v), d = away(clamp(v, 0.001, m.length - 0.001)); x.push_back(u + d * deep); z.push_back(u + d * (deep + o.ring2)); } for (auto& q : x) p.push_back(fix(q)); for (size_t q = z.size(); q-- > 0;) p.push_back(fix(z[q])); if (Area(p) < 0) std::reverse(p.begin(), p.end()); y.cells.push_back({p, s.joint, 0, false}); } }
            }
        }
        std::stable_sort(y.cells.begin(), y.cells.end(), [](const Cell& a, const Cell& b) { return a.rank < b.rank; }); Paths taken;
        for (auto& c : y.cells) { Paths q = Intersect({c.shape}, y.wide, FillRule::NonZero); if (!taken.empty()) q = Difference(q, taken, FillRule::NonZero); vector<Path> got; cut(y, q, c.joint, min(0.006, s.round), got); for (auto& g : got) y.set.push_back(g); for (auto& z : q) taken.push_back(z); if (taken.size() > 24) taken = Union(taken, FillRule::NonZero); }
        y.taken = Union(taken, FillRule::NonZero);
    }

    bool sharpNear(const Yard& y, V2 q, double r) const { int l; double w; return rimAt(y, fix(q), l, w, r); }

    struct Kind { double h0, h1, w0, w1, joint, lift, coarse; };
    Kind kindAt(const Style& s, V3 p, uint32_t clan, uint32_t& patch) const {
        static const double share[] = {0.44, 0.70, 0.90, 1.0}; static const Kind all[] = {{1, 1, 1, 1, 1, 0, 1}, {1.45, 1.35, 1.35, 1.2, 0.85, 0.006, 0.9}, {0.62, 0.62, 0.9, 0.85, 1.0, -0.004, 1.1}, {0.72, 0.85, 0.62, 0.62, 1.35, -0.012, 1.5}};
        Kind k = all[0]; patch = 0; if (s.patch > 0 && s.mixed > 0) {
            V3 q{p.x / s.patch + 0.22 * noise(p * 0.9, 71), p.y / (0.72 * s.patch) + 0.25 * noise(p * 0.8, 72), p.z / s.patch + 0.22 * noise(p * 0.9, 73)}; int a = std::floor(q.x), b = std::floor(q.y), c = std::floor(q.z); double best = 1e9;
            for (int i = -1; i <= 1; i++) for (int j = -1; j <= 1; j++) for (int l = -1; l <= 1; l++) { uint32_t h = hashed(a + i, b + j, c + l, clan & 0xffff); V3 e{a + i + (h & 255) / 255.0 - q.x, b + j + (h >> 8 & 255) / 255.0 - q.y, c + l + (h >> 16 & 255) / 255.0 - q.z}; double d = dot(e, e); if (d < best) { best = d; patch = scramble(h) | 1; } }
            double u = (patch >> 8 & 0xffff) / 65536.0; int n = 0; while (u > share[n]) n++; k = all[n]; auto to = [&](double& v) { v = 1 + (v - 1) * s.mixed; }; to(k.h0); to(k.h1); to(k.w0); to(k.w1); to(k.joint); to(k.coarse); k.lift = s.mixed * (k.lift + 0.008 * ((patch >> 4 & 255) / 127.5 - 1));
        }
        k.h0 *= s.high0; k.h1 *= s.high1; k.w0 *= s.wide0; k.w1 *= s.wide1; k.joint *= s.joint; return k;
    }
    struct Comb {
        double from = 0, step = 0.03; vector<vector<double>> at;
        void fill(const Paths& room, double lo, double hi, bool rows) {
            from = lo; at.assign(size_t(max(1.0, std::ceil((hi - lo) / step))) + 1, {});
            for (auto& p : room) for (size_t i = 0; i < p.size(); i++) { V2 a = real(p[i]), b = real(p[(i + 1) % p.size()]); if (rows) { std::swap(a.x, a.y); std::swap(b.x, b.y); } if (a.x == b.x) continue; if (a.x > b.x) std::swap(a, b); int k0 = max(0.0, std::ceil((a.x - from) / step)), k1 = min(double(at.size()) - 1, std::ceil((b.x - from) / step) - 1); for (int k = k0; k <= k1; k++) at[k].push_back(mix(a.y, b.y, (from + k * step - a.x) / (b.x - a.x))); }
            for (auto& l : at) std::sort(l.begin(), l.end());
        }
        const vector<double>& near(double q) const { return at[(size_t)clamp(std::round((q - from) / step), 0, double(at.size()) - 1)]; }
    };
    void wild(Yard& y, const Paths& room) {
        using namespace Clipper2Lib; if (room.empty()) return; Face& f = *y.f; Rand r(f.seed + 1931); Rect64 b = GetBounds(room); double u0 = b.left / grain - 0.1, u1 = b.right / grain + 0.1, v0 = b.top / grain - 0.15, v1 = b.bottom / grain + 0.15; uint32_t clan = hashed(family(in.tag[f.tri[0]])); double sd = (f.seed & 0xffff) * 0.0173; const Style& main = *y.st;
        struct Seg { double a, b, ha, hb, la, lb; bool out = false, ok = false; double mean() const { return (ha + hb) / 2; } double at(double x) const { return b > a ? ha + (hb - ha) * (x - a) / (b - a) : ha; } }; vector<Seg> sky; for (double x = u0; x < u1;) { double e = min(u1, x + r.in(0.25, 0.8)); if (u1 - e < 0.15) e = u1; sky.push_back({x, e, v0, v0, v0, v0}); x = e; }
        auto bend = [&](V2 q) { V3 a{q.x / 2.3, q.y / 2.3, sd}, c{q.x / 0.85, q.y / 0.85, sd}, e{q.x / 0.24, q.y / 0.24, sd}; return V2{q.x + main.skew * noise(e, 81), q.y + main.heave * noise(a, 83) + 0.4 * main.heave * noise(c, 84) + 0.8 * main.skew * noise(e, 82)}; };
        const double tile = 2.4, margin = 1.3, thin = 0.055, none = 1e8; struct Tile { Paths room, inner; }; std::unordered_map<uint64_t, Tile> tiles; auto near = [&](V2 m) -> Tile& { int64_t i = std::floor(m.x / tile), j = std::floor(m.y / tile); auto [it, fresh] = tiles.emplace(Yard::key(i, j), Tile{}); if (fresh) { Rect64 w(int64_t((i * tile - margin) * grain), int64_t((j * tile - margin) * grain), int64_t(((i + 1) * tile + margin) * grain), int64_t(((j + 1) * tile + margin) * grain)); Paths box{w.AsPath()}; it->second.room = Intersect(room, box, FillRule::NonZero); it->second.inner = Intersect(y.inner, box, FillRule::NonZero); } return it->second; };
        Comb rows, cols; rows.fill(room, v0, v1, true); cols.fill(room, u0, u1, false); auto entry = [&](double x, double h) { auto& l = cols.near(x); for (size_t i = 0; i + 1 < l.size(); i += 2) if (l[i + 1] > h + 0.03) return max(l[i], h); return none; }; auto roof = [&](double x, double h) { auto& l = cols.near(x); for (size_t i = 0; i + 1 < l.size(); i += 2) if (l[i + 1] > h) return l[i] > h + 0.05 ? none : l[i + 1]; return none; };
        auto test = [&](size_t i) {
            Seg& s = sky[i]; double h = s.mean(), mid = (s.a + s.b) / 2; V2 c = bend({mid, h}); double dx = c.x - mid, dy = c.y - h, a = s.a + dx, e = s.b + dx, from = none, to = none; auto& l = rows.near(c.y + 0.045); for (size_t k = 0; k + 1 < l.size(); k += 2) if (min(l[k + 1], e) - max(l[k], a) > min(0.02, 0.4 * (e - a))) { from = l[k]; to = l[k + 1]; break; }
            auto lift = [&](Seg& q) { double up = none; for (int k = 0; k < 5; k++) up = min(up, entry(mix(q.a, q.b, (k + 0.5) / 5) + dx, c.y + 0.045)); double t = up >= none ? none : max(h + 0.05, up - dy - 0.03); q.ha = q.hb = q.la = q.lb = t; q.out = true; q.ok = false; };
            if (from >= none) { lift(s); return false; } vector<Seg> parts; Seg rest = s; bool cut = false;
            if (from - a > 0.03) { double x = from - dx - 0.012; Seg q = rest; q.b = x; q.hb = q.lb = rest.at(x); lift(q); rest.ha = rest.la = rest.at(x); rest.a = x; parts.push_back(q); cut = true; }
            Seg tail = rest; bool more = e - to > 0.03; if (more) { double x = to - dx + 0.012; tail.ha = tail.la = rest.at(x); tail.a = x; rest.hb = rest.lb = rest.at(x); rest.b = x; lift(tail); cut = true; } rest.ok = true; rest.out = false; parts.push_back(rest); if (more) parts.push_back(tail);
            if (!cut) { s = rest; return true; } sky.erase(sky.begin() + i); sky.insert(sky.begin() + i, parts.begin(), parts.end()); return false;
        };
        size_t guard = 0, most = 8000 + size_t((u1 - u0) * (v1 - v0) * 500);
        while (guard++ < most) {
            size_t i = 0; for (size_t k = 1; k < sky.size(); k++) if (sky[k].mean() < sky[i].mean() - 1e-9) i = k; if (sky[i].mean() > v1) break; if (!sky[i].ok && !test(i)) continue;
            V3 nm, mid = place(f, {clamp((sky[i].a + min(sky[i].b, sky[i].a + 0.3)) / 2, f.lo.x, f.hi.x), clamp(sky[i].mean() + 0.1, f.lo.y, f.hi.y)}, nm); const Style* st = y.st; if (f.mixed) { int t = sourceTri(f, {clamp((sky[i].a + sky[i].b) / 2, f.lo.x, f.hi.x), clamp(sky[i].mean() + 0.08, f.lo.y, f.hi.y)}); if (t >= 0 && styleOf[t] >= 0) st = &book.styles[styleOf[t]]; } const Style& s = *st; uint32_t patch; Kind k = kindAt(s, mid, clan, patch); const double even = clamp(0.28 * k.h0, 0.014, 0.034);
            size_t j0 = i, j1 = i; double base = sky[i].mean(); bool redo = false; auto joins = [&](const Seg& p, const Seg& q) { return std::fabs(p.hb - q.ha) < even; };
            while (j0 > 0 && !redo && joins(sky[j0 - 1], sky[j0]) && std::fabs(sky[j0 - 1].mean() - base) < 2.2 * even) { if (!sky[j0 - 1].ok && !test(j0 - 1)) redo = true; else j0--; } if (redo) continue;
            while (j1 + 1 < sky.size() && !redo && joins(sky[j1], sky[j1 + 1]) && std::fabs(sky[j1 + 1].mean() - base) < 2.2 * even) { if (!sky[j1 + 1].ok && !test(j1 + 1)) redo = true; else j1++; } if (redo) continue;
            double L = sky[j0].a, R = sky[j1].b, W = R - L; bool wallL = j0 > 0 && !sky[j0 - 1].out, wallR = j1 + 1 < sky.size() && !sky[j1 + 1].out; double hl = wallL ? sky[j0 - 1].hb : none, hr = wallR ? sky[j1 + 1].ha : none; auto ground = [&](double x) { for (size_t q = j0; q <= j1; q++) if (x <= sky[q].b + 1e-9) return sky[q].at(clamp(x, sky[q].a, sky[q].b)); return sky[j1].hb; };
            double H = mix(k.h0, k.h1, std::pow(r.unit(), 0.85)); bool tall = r.unit() < s.tall; if (tall) H = min(H * r.in(1.5, 1.95), 0.46); const double least = max(0.09, 0.62 * k.w0), limit = clamp(1.6 * k.h1, 0.24, 0.52);
            double w = W; bool left = true;
            if (W > 1.9 * least) {
                double cost = 1e30; for (int tries = 0; tries < 14; tries++) {
                    double t = tries ? clamp(mix(k.w0, k.w1, r.unit()), 0.75 * H, 3.2 * H + 0.12) : W; bool side = r.unit() < 0.5; if (tries && W - t < least) continue; if (!tries && W > 1.35 * k.w1) continue;
                    double e = side ? L + t : R - t, a = side ? L : e, z = side ? e : R, bad = 0.55 * r.unit(); if (t >= W - 1e-9) { a = L; z = R; bad += t > k.w1 ? 0.5 : t > 3.4 * H ? 0.3 : 0; } else { double reach = min(0.12, 0.4 * t); for (size_t q = j0; q < j1; q++) { double run = sky[q].hb - min(sky[q].lb, sky[q + 1].la); if (run < 0.02) continue; double d = std::fabs(sky[q].b - e); if (d < reach) bad += (1 + 2 * run / limit) * (1 - d / reach); } if (W - t < 1.4 * least) bad += 0.3; }
                    for (size_t q = j0; q < j1; q++) { double run = sky[q].hb - min(sky[q].lb, sky[q + 1].la); if (run > 0.02 && sky[q].b > a + 0.05 && sky[q].b < z - 0.05) bad -= 0.5 * min(1.5, run / limit); }
                    if (wallL && wallR && t < W - 1e-9 && ((hl < hr) == side)) bad -= 0.15; if (bad < cost) { cost = bad; w = t; left = side; }
                }
            }
            bool onL = left || w >= W - 1e-9, onR = !left || w >= W - 1e-9; double x0 = onL ? L : R - w, x1 = onR ? R : L + w, g0 = ground(x0 + 1e-6), g1 = ground(x1 - 1e-6), floor = (g0 + g1) / 2, big = min(1.3 * max(H, k.h1), 1.9 * w + 0.03); H = min(H, 1.7 * w); double top = floor + H, tilt = r.bell() * 0.035 * w, tl = top - tilt, tr = top + tilt;
            bool real0 = onL && wallL && hl - g0 > 0, real1 = onR && wallR && hr - g1 > 0; double s0 = real0 ? min(sky[j0 - 1].lb, g0) : g0, s1 = real1 ? min(sky[j1 + 1].la, g1) : g1; if (!onL) for (size_t q = j0; q < j1; q++) if (std::fabs(sky[q].b - x0) < 0.04) s0 = min(s0, min(sky[q].lb, sky[q + 1].la)); if (!onR) for (size_t q = j0; q < j1; q++) if (std::fabs(sky[q].b - x1) < 0.04) s1 = min(s1, min(sky[q].lb, sky[q + 1].la));
            bool can0 = real0 && hl - g0 >= thin && hl - g0 <= big, can1 = real1 && hr - g1 >= thin && hr - g1 <= big; auto wants = [&](bool can, double wall, double t, double start) { return can && ((onL && onR) || std::fabs(t - wall) < 0.075 || (t > wall && t - start > limit)); }; bool to0 = wants(can0, hl, tl, s0), to1 = wants(can1, hr, tr, s1);
            if (to0 && to1) { if (std::fabs(hl - hr) < min(0.08, 0.22 * w)) { tl = hl; tr = hr; } else if (hl < hr) to1 = false; else to0 = false; }
            if (to0 && !to1) { tl = hl; tr = hl + tilt; if (real1 && std::fabs(tr - hr) < 0.07) tr = hr; } else if (to1 && !to0) { tr = hr; tl = hr - tilt; if (real0 && std::fabs(tl - hl) < 0.07) tl = hl; }
            if (real0 && !can0 && hl - g0 > big && hl - tl < 0.08) { tl = tr = min(tl, hl - 0.1); } if (real1 && !can1 && hr - g1 > big && hr - tr < 0.08) tl = tr = min(tr, hr - 0.1);
            { double up = none, off = bend({(x0 + x1) / 2, floor}).y - floor; for (int q = 0; q < 5; q++) { double x = mix(x0, x1, 0.06 + 0.22 * q); up = min(up, roof(bend({x, floor}).x, floor + off + 0.03) - off); } if (up < none / 2 && min(tl, tr) > up - 0.085) { if (up - floor <= 1.45 * big || up - floor < 0.17) tl = tr = max(max(tl, tr), up + 0.07); else tl = tr = floor + (up - floor) * r.in(0.44, 0.56); } }
            tl = max(tl, g0 + 0.03); tr = max(tr, g1 + 0.03); double h = floor, high = (tl + tr) / 2; vector<V2> way; way.push_back({x0, g0}); for (size_t q = j0; q < j1; q++) if (sky[q].b > x0 + 0.004 && sky[q].b < x1 - 0.004) { way.push_back({sky[q].b, sky[q].hb}); if (std::fabs(sky[q].hb - sky[q + 1].ha) > 1e-4) way.push_back({sky[q].b, sky[q + 1].ha}); } way.push_back({x1, g1}); size_t bottom = way.size();
            double c0 = 0, c1 = 0, d0 = 0, d1 = 0; if (w > 0.17 && high - h > 0.1) { if (!to0 && r.unit() < 0.5 * s.corner) { c0 = r.in(0.03, 0.3 * w); d0 = r.in(0.012, min(0.05, 0.28 * (high - h))); } if (!to1 && r.unit() < 0.5 * s.corner) { c1 = r.in(0.03, 0.3 * w); d1 = r.in(0.012, min(0.05, 0.28 * (high - h))); } }
            vector<V2> crown = {{x0, tl - d0}}; if (c0 > 0) crown.push_back({x0 + c0, mix(tl, tr, c0 / w)}); if (c1 > 0) crown.push_back({x1 - c1, mix(tl, tr, 1 - c1 / w)}); crown.push_back({x1, tr - d1}); for (size_t q = crown.size(); q-- > 0;) way.push_back(crown[q]);
            vector<Seg> now(sky.begin(), sky.begin() + j0); for (size_t q = j0; q <= j1; q++) if (sky[q].a < x0 - 1e-6) { Seg e = sky[q]; if (e.b > x0) { e.hb = e.lb = e.at(x0); e.b = x0; } now.push_back(e); }
            for (size_t q = 0; q + 1 < crown.size(); q++) { Seg e{crown[q].x, crown[q + 1].x, crown[q].y, crown[q + 1].y, q ? crown[q].y : s0, q + 2 < crown.size() ? crown[q + 1].y : s1}; now.push_back(e); }
            for (size_t q = j0; q <= j1; q++) if (sky[q].b > x1 + 1e-6) { Seg e = sky[q]; if (e.a < x1) { e.ha = e.la = e.at(x1); e.a = x1; } now.push_back(e); } now.insert(now.end(), sky.begin() + j1 + 1, sky.end()); sky.swap(now);
            Path p; double pace = 0.11 * max(1.0, 1 / detail); int lop = r.unit() < 0.3 * s.corner && w > 0.2 && high - h > 0.12 ? (r.unit() < 0.5 ? 0 : (int)bottom - 1) : -1; int n = way.size();
            for (int q = 0; q < n; q++) { V2 a = way[q], z = way[(q + 1) % n]; double l = len(z - a); if (l < 1e-6) continue; V2 d = (z - a) * (1 / l); double cutA = q == lop ? min(0.4 * l, r.in(0.03, 0.08)) : 0, cutZ = (q + 1) % n == lop ? min(0.4 * l, r.in(0.03, 0.08)) : 0; int m = max(1.0, std::ceil(l / pace)); for (int e = 0; e < m; e++) p.push_back(fix(bend(a + d * mix(cutA, l - cutZ, double(e) / m)))); if (cutZ > 0) p.push_back(fix(bend(z - d * cutZ))); }
            V2 m = bend({(x0 + x1) / 2, (h + high) / 2}); if (m.x < u0 - 0.5 || m.x > u1 + 0.5) continue; Tile& t = near(m); if (t.room.empty()) continue; Paths z = Intersect({p}, t.room, FillRule::NonZero); if (z.empty()) continue; size_t was = y.set.size(); y.mood.resize(was); cut(y, z, k.joint * mix(0.45, 1.9, std::pow(r.unit(), 1.3)), min(s.round, 0.2 * min(w, high - h)), y.set, &t.inner); Mood mood; mood.lift = k.lift; mood.coarse = k.coarse; mood.st = st; y.mood.resize(y.set.size(), mood);
        }
    }

    bool split(Yard& y, const Path& g, Rand& r) {
        using namespace Clipper2Lib; Rect64 b = GetBounds(g); V2 lo = real(Pt(b.left, b.top)), hi = real(Pt(b.right, b.bottom)), c = lo + (hi - lo) * 0.5; c = c + (hi - lo) * (0.16 * r.bell()); double a = (hi.x - lo.x > hi.y - lo.y ? 1.5708 : 0) + 0.55 * r.bell(), R = 2; V2 d{std::cos(a), std::sin(a)}, n{-d.y, d.x}; const double half = r.in(0.0018, 0.0035); Paths two; double kink = 0.03 * r.bell();
        for (double side : {1.0, -1.0}) { Path p; for (V2 q : {c - d * R + n * (side * half), c + n * (side * half + kink), c + d * R + n * (side * half), c + d * R + n * (side * R), c - d * R + n * (side * R)}) p.push_back(fix(q)); if (Area(p) < 0) std::reverse(p.begin(), p.end()); Paths z = Intersect({g}, {p}, FillRule::NonZero); if (z.size() != 1 || areaOf(z[0]) < 0.012) return false; two.push_back(z[0]); }
        for (auto& q : two) y.set.push_back(q); return true;
    }

    void courses(Yard& y) {
        using namespace Clipper2Lib; Face& f = *y.f; const Style& s = *y.st; Rand& r = y.r;
        if (s.lay == "whole") { vector<Path> got; cut(y, y.wide, s.joint, 0, got); for (auto& g : got) y.set.push_back(g); return; }
        Paths room = y.taken.empty() ? y.wide : Difference(y.wide, y.taken, FillRule::NonZero); vector<double> before; double u0 = f.lo.x - 0.2, u1 = f.hi.x + 0.2; if (f.round) { Rect64 b = GetBounds(y.land); u0 = b.left / grain - 0.2; u1 = b.right / grain + 0.2; }
        bool loose = s.lay == "wild" && f.shape == Shape::wall, rubble = s.lay == "rubble" || s.lay == "wild", slab = s.lay == "slab"; Paths corners;
        for (int k = 0; k + 1 < (int)f.lines.size(); k++) {
            if (f.lines[k + 1].at < f.lo.y - 0.12 || f.lines[k].at > f.hi.y + 0.12) continue; int n = max(1.0, std::ceil((u1 - u0) / 0.28)); vector<V2> low, high;
            for (int i = 0; i <= n; i++) { double u = mix(u0, u1, double(i) / n); low.push_back({u, line(f, k, u)}); high.push_back({u, line(f, k + 1, u)}); }
            Path strip; for (auto& q : low) strip.push_back(fix(q)); for (size_t i = high.size(); i-- > 0;) strip.push_back(fix(high[i])); Paths part = Intersect({strip}, room, FillRule::NonZero); vector<double> now;
            auto lower = [&](double u) { return mix(low[0].y, low[0].y, 0) * 0 + interp(low, u); }; auto upper = [&](double u) { return interp(high, u); };
            for (auto& q : part) {
                if (areaOf(q) < 0) continue; if (areaOf(q) < 0.0012) continue; Paths body = {q}; for (auto& w : part) if (areaOf(w) < 0) body.push_back(w); Rect64 b = GetBounds(q); double a = b.left / grain, c = b.right / grain, h = lower((a + c) / 2), H = upper((a + c) / 2) - h, vm = h + H / 2;
                bool qa = sharpNear(y, {a + 0.09, vm}, 0.05), qc = sharpNear(y, {c - 0.09, vm}, 0.05); if (qa) a += 0.09; if (qc) c -= 0.09;
                auto stone = [&](const Path& cell, double joint) { vector<Path> got; Paths z = Intersect({cell}, body, FillRule::NonZero); cut(y, z, joint, s.round, got); for (auto& g : got) { if (s.crack > 0 && areaOf(g) > 0.07 && r.unit() < s.crack && split(y, g, r)) continue; y.set.push_back(g); } };
                auto quad = [&](V2 p0, V2 p1, V2 p2, V2 p3) { Path p; auto side = [&](V2 a, V2 b) { int m = max(1.0, std::ceil(len(b - a) / 0.3)); for (int i = 0; i < m; i++) p.push_back(fix(a + (b - a) * (double(i) / m))); }; side(p0, p1); side(p1, p2); side(p2, p3); side(p3, p0); return p; };
                double want = c - a, ends0 = -1, ends1 = -1; int flip = f.shape == Shape::wall ? (f.lines[k].no & 1) ^ (hashed(f.lines[k].no, 3, 7, 1) % 7 == 0) : (k + (f.seed & 1)) & 1;
                if (!slab && f.shape != Shape::floor && want > s.quoin0 + 0.12) { if (qa) ends0 = (flip ? s.quoin1 : s.quoin0) * r.in(0.88, 1.14); if (qc) ends1 = (flip ? s.quoin0 : s.quoin1) * r.in(0.88, 1.14); if (ends0 > 0 && ends1 > 0 && ends0 + ends1 > want - 0.12) { double z = want / (ends0 + ends1); ends0 *= z; ends1 = want - ends0; } }
                double x0 = ends0 > 0 ? min(a + ends0, c) : a, x1 = ends1 > 0 ? max(c - ends1, a) : c; vector<double> cutAt; if (ends0 > 0 && x0 < c - 0.05) cutAt.push_back(x0); if (ends1 > 0 && x1 > x0 + 0.05) cutAt.push_back(x1);
                if (loose) {
                    if (hashed(f.lines[k].no, 5, 9, 1) % 6 == 0) continue; if (ends0 > 0) x0 = min(a + ends0 * r.in(0.78, 1.16), c); if (ends1 > 0) x1 = max(c - ends1 * r.in(0.78, 1.16), x0 + 0.02);
                    auto last = [&](double x0, double x1) { Path q = quad({x0, h - H}, {x1, h - H}, {x1, h + 2 * H}, {x0, h + 2 * H}); stone(q, s.joint); for (auto& w : Intersect({q}, body, FillRule::NonZero)) corners.push_back(w); };
                    double c0 = b.left / grain - 0.02, c1 = b.right / grain + 0.02; if (want <= s.quoin0 + 0.12) { if (qa || qc) last(c0, c1); } else { if (ends0 > 0) last(c0, x0); if (ends1 > 0 && x1 > x0 + 0.02) last(x1, c1); } continue;
                }
                double w0 = s.wide0, w1 = s.wide1; if (slab) { w0 = 0.55; w1 = 1.15; }
                auto free = [&](double from, double to) {
                    double x = from; while (to - x > 1.5 * w1 || (to - x > w1 && to - x > 2 * w0)) { double w = 0; const double small = s.mend > 0 ? mix(1, s.mend, smooth(0.12, 0.3, noise({x * 0.55, vm * 0.55, f.seed * 0.0019}, 29))) : 1; for (int tries = 0; tries < 9; tries++) { w = (s.lap > 0 ? w0 * std::pow(w1 / w0, r.unit()) * clamp(0.5 + 0.55 * H / s.course, 0.74, 1.08) : r.in(w0, w1)) * small; if (to - x - w < w0) w = (to - x) * r.in(0.42, 0.58); bool clash = false; for (double z : before) if (std::fabs(z - x - w) < 0.075) clash = true; if (!clash) break; } x += w; cutAt.push_back(x); if (to - x < w0 * 1.02) break; }
                };
                if (x1 - x0 > 0.03) { if (!rubble) free(x0, x1); }
                std::sort(cutAt.begin(), cutAt.end()); vector<double> e = {b.left / grain - 0.02}; for (double z : cutAt) e.push_back(z); e.push_back(b.right / grain + 0.02);
                if (!rubble || x1 - x0 < 0.12) {
                    vector<double> skew(e.size()); for (size_t i = 0; i < e.size(); i++) skew[i] = i == 0 || i + 1 == e.size() ? 0 : r.bell() * 0.012 * min(1.0, H / 0.3);
                    for (size_t i = 0; i + 1 < e.size(); i++) stone(quad({e[i] - skew[i], h - H}, {e[i + 1] - skew[i + 1], h - H}, {e[i + 1] + skew[i + 1], h + 2 * H}, {e[i] + skew[i], h + 2 * H}), s.joint);
                } else {
                    if (ends0 > 0) stone(quad({e[0], h - H}, {x0, h - H}, {x0, h + 2 * H}, {e[0], h + 2 * H}), s.joint); if (ends1 > 0) stone(quad({x1, h - H}, {e.back(), h - H}, {e.back(), h + 2 * H}, {x1, h + 2 * H}), s.joint);
                    double from = ends0 > 0 ? x0 : e[0], to = ends1 > 0 ? x1 : e.back(); struct Q { double a, b, c, d, lo0, lo1, hi0, hi1; }; vector<double> bays = {from}; double z = from; while (to - z > 1.7 && bays.size() < 4000) { z += r.in(0.7, 1.35); bays.push_back(z); } bays.push_back(to);
                    for (size_t i = 0; i + 1 < bays.size(); i++) {
                        double l0 = i ? r.bell() * 0.02 : 0, l1 = 0; (void)l0; (void)l1; vector<Q> work = {{bays[i], bays[i + 1], bays[i + 1], bays[i], 0, 0, 1, 1}};
                        while (!work.empty() && work.size() < 4000) {
                            Q g = work.back(); work.pop_back(); double w = ((g.b - g.a) + (g.c - g.d)) / 2, t = ((g.hi0 - g.lo0) + (g.hi1 - g.lo1)) / 2 * H, maxH = mix(s.high0, s.high1, 0.35 + 0.65 * r.unit()), maxW = mix(s.wide0, s.wide1, 0.25 + 0.75 * r.unit());
                            maxW = max(maxW, min(s.wide1 * 1.2, t * 0.8)); if (t > maxH * 1.35 && t > 2 * s.high0) { double m0 = r.in(0.32, 0.68), m1 = clamp(m0 + r.bell() * 0.12, 0.28, 0.72); double y0 = mix(g.lo0, g.hi0, m0), y1 = mix(g.lo1, g.hi1, m1); double xl = mix(g.a, g.d, m0), xr = mix(g.b, g.c, m1); work.push_back({g.a, g.b, xr, xl, g.lo0, g.lo1, y0, y1}); work.push_back({xl, xr, g.c, g.d, y0, y1, g.hi0, g.hi1}); continue; }
                            if (w > maxW * 1.3 && w > 2 * s.wide0) { double m = clamp(r.in(0.3, 0.7), s.wide0 / w, 1 - s.wide0 / w), tl = r.bell() * 0.035; double xb = mix(g.a, g.b, m) - tl, xt = mix(g.d, g.c, m) + tl; double lb = mix(g.lo0, g.lo1, m), ub = mix(g.hi0, g.hi1, m); work.push_back({g.a, xb, xt, g.d, g.lo0, lb, g.hi0, ub}); work.push_back({xb, g.b, g.c, xt, lb, g.lo1, ub, g.hi1}); continue; }
                            auto at = [&](double u, double k2) { double lo = lower(u), hi = upper(u); return V2{u, k2 <= 0 ? lo - 0.4 * H : k2 >= 1 ? hi + 0.4 * H : mix(lo, hi, k2)}; };
                            stone(quad(at(g.a, g.lo0), at(g.b, g.lo1), at(g.c, g.hi1), at(g.d, g.hi0)), s.joint * r.in(0.75, 1.6));
                        }
                    }
                }
                for (double z : cutAt) now.push_back(z);
            }
            before = now;
        }
        if (loose) wild(y, corners.empty() ? room : Difference(room, Union(corners, FillRule::NonZero), FillRule::NonZero));
        if (s.pins > 0) {
            Paths grown = InflatePaths(y.set, 0.5 * s.joint * grain, JoinType::Miter, EndType::Polygon), gap = Difference(y.inner, Union(grown, FillRule::NonZero), FillRule::NonZero); gap = InflatePaths(InflatePaths(gap, -0.007 * grain, JoinType::Miter, EndType::Polygon), 0.004 * grain, JoinType::Miter, EndType::Polygon);
            for (auto& q : gap) { double a = areaOf(q); if (a > 0.0010 && a < 0.03 && 2 * a / girth(q) > 0.011 && r.unit() < s.pins) y.set.push_back(SimplifyPath(q, 0.002 * grain)); }
        }
    }
    static double interp(const vector<V2>& l, double u) { if (u <= l.front().x) return l.front().y; if (u >= l.back().x) return l.back().y; double t = (u - l.front().x) / (l.back().x - l.front().x) * (l.size() - 1); size_t i = min((size_t)t, l.size() - 2); return mix(l[i].y, l[i + 1].y, t - i); }

    void finish(Yard& y) {
        Face& f = *y.f; Net& n = y.net; size_t nt = n.t.size(); vector<int8_t> in2(nt, -1); vector<int> comp(nt, -1); vector<int> queue; int s0 = n.home[0]; in2[s0] = 0; queue.push_back(s0);
        for (size_t h = 0; h < queue.size(); h++) { int g = queue[h]; for (int k = 0; k < 3; k++) { int w = n.t[g].n[k]; if (w < 0 || in2[w] >= 0) continue; in2[w] = in2[g] ^ (n.t[g].mark[k] & 1); queue.push_back(w); } }
        vector<int> rockAt; for (size_t g = 0; g < nt; g++) {
            if (in2[g] != 1 || comp[g] >= 0) continue; int id = rockAt.size(); rockAt.push_back(0); queue = {(int)g}; comp[g] = id;
            for (size_t h = 0; h < queue.size(); h++) { int a = queue[h]; for (int v : n.t[a].v) if (y.rock[v] > 0) rockAt[id] = y.rock[v]; for (int k = 0; k < 3; k++) { int w = n.t[a].n[k]; if (w < 0 || in2[w] != 1 || comp[w] >= 0 || (n.t[a].mark[k] & 3)) continue; comp[w] = id; queue.push_back(w); } }
        }
        y.index.assign(n.p.size(), -1);
        auto vertex = [&](int v) {
            if (y.out[v] != -1) return y.out[v]; if (y.index[v] < 0) { V2 q = real(n.p[v]); V3 nm, p = place(f, q, nm); y.index[v] = y.p.size(); y.p.push_back(p + nm * shy(y, n.p[v], y.h[v]) + drift(*y.st, p)); y.joint.push_back(y.rock[v] <= 0); } return -2 - y.index[v];
        };
        std::unordered_map<int, int> sourceOf; bool one = true; for (int t : f.tri) one = one && in.tag[t] == in.tag[f.tri[0]] && in.kind[t] == in.kind[f.tri[0]];
        for (size_t g = 0; g < nt; g++) {
            if (in2[g] != 1) continue; Tri t; for (int k = 0; k < 3; k++) t.v[k] = vertex(n.t[g].v[k]); if (t.v[0] == t.v[1] || t.v[1] == t.v[2] || t.v[2] == t.v[0]) continue; int rk = rockAt[comp[g]], src = f.tri[0];
            if (!one) { auto centre = [&] { V2 c{}; for (int v : n.t[g].v) c = c + real(n.p[v]) * (1.0 / 3); return sourceTri(f, c); }; if (rk) { auto it = sourceOf.find(rk); if (it == sourceOf.end()) it = sourceOf.emplace(rk, centre()).first; src = it->second; } else src = centre(); }
            y.t.push_back(t); y.source.push_back(src); y.rocks.push_back(rk);
        }
    }

    void build(Yard& y) {
        y.st = &style(*y.f); y.r = Rand(y.f->seed); y.h.assign(3, 0); y.out.assign(3, -1); y.rock.assign(3, -1); outline(y); if (y.loops.empty()) return; survey(y); edges(y); courses(y);
        y.net.crossed = [&](int, int a, int b, double t) { y.h.push_back(mix(y.h[a], y.h[b], clamp(t, 0, 1))); y.out.push_back(-1); y.rock.push_back(-1); };
        vector<vector<int>> ids; for (auto& l : y.loops) { vector<int> v; for (auto& b : l) v.push_back(put(y, b.q, 0, b.out, -1)); ids.push_back(v); }
        for (auto& v : ids) for (size_t i = 0; i < v.size(); i++) y.net.constrain(v[i], v[(i + 1) % v.size()], 1);
        y.net.sealed = true;
        for (size_t l = 0; l < ids.size(); l++) { auto& v = ids[l]; for (size_t i = 0; i < v.size(); i++) { int a = v[i], b = v[(i + 1) % v.size()], g, k; if (a == b ? y.loops[l][i].out == y.loops[l][(i + 1) % v.size()].out : y.net.edge(a, b, g, k) && (y.net.t[g].mark[k] & 1)) continue; V2 p = y.loops[l][i].at, q = y.loops[l][(i + 1) % v.size()].at; V3 n, P = place(*y.f, p, n), Q = place(*y.f, q, n); y.sore.push_back((P + Q) * 0.5); if (getenv("STONE_RIM") && y.sore.size() < 5) fprintf(stderr, "    rim lost %.5f %.5f to %.5f %.5f loop %zu at %zu of %zu  out %d %d  3d %.3f %.3f %.3f\n", p.x, p.y, q.x, q.y, l, i, v.size(), y.loops[l][i].out, y.loops[l][(i + 1) % v.size()].out, P.x, P.y, P.z); } }
        for (size_t i = 0; i < y.set.size(); i++) { Path p = y.set[i]; if (areaOf(p) < 0) continue; setStone(y, p, i < y.mood.size() ? y.mood[i] : Mood{}, Rand(hashed(i, y.f->seed & 0xffff, y.f->seed >> 16, 5))); }
        finish(y);
    }

    int mate(int t) const { int e = 0; double l = 0; for (int k = 0; k < 3; k++) { double w = len(in.p[dst(3 * t + k)] - in.p[org(3 * t + k)]); if (w > l) { l = w; e = k; } } int w = twin[3 * t + e]; if (w < 0 || faceOf[w / 3] != faceOf[t] || std::fabs(in.p[dst(3 * t + e)].y - in.p[org(3 * t + e)].y) < 0.12 * l || std::fabs(in.p[dst(3 * t + e)].y - in.p[org(3 * t + e)].y) > 0.98 * l) return -1; return w / 3; }
    bool folded(const Face& f, vector<int>& few, vector<int>& flatOnes) const {
        using namespace Clipper2Lib; if (f.flat) return false; double sum = 0, lost = 0;
        if (f.shape == Shape::wall) { for (int t : f.tri) { V3 n = flat(t); if (len(n) > 2e-4 && std::fabs(n.y) > 0.8 * len(n)) flatOnes.push_back(t); } if (!flatOnes.empty()) return false; }
        if (f.round) return false;
        for (size_t i = 0; i < f.uv.size(); i++) { auto& t = f.uv[i]; double a = cross(t[1] - t[0], t[2] - t[0]) / 2; if (a < 1e-9) { few.push_back(f.tri[i]); lost += len(flat(f.tri[i])) / 2; } sum += a; }
        if (!few.empty()) { if (lost < 0.01 * f.area + 0.0005) return false; few.clear(); return true; }
        Paths loops; std::unordered_map<int, char> seen;
        for (int t : f.tri) for (int k = 0; k < 3; k++) {
            int h0 = 3 * t + k, w = twin[h0]; if ((w >= 0 && faceOf[w / 3] == f.id) || seen.count(h0)) continue; Path p; int h = h0;
            do { seen[h] = 1; p.push_back(fix(f.uv[slotOf[h / 3]][h % 3])); int g = nx(h), guard = 0; while (twin[g] >= 0 && faceOf[twin[g] / 3] == f.id && ++guard < 100000) g = nx(twin[g]); h = g; } while (h != h0 && !seen[h]);
            loops.push_back(p);
        }
        double one = 0; double way = 0; for (auto& q : loops) way += girth(q); for (auto& q : Union(loops, FillRule::NonZero)) one += areaOf(q); if (std::fabs(one - sum) <= 1e-5 + 2e-5 * way) return false;
        std::unordered_map<int, char> hit; if (!f.bin.empty()) for (auto& cell : f.bin) for (size_t x = 0; x < cell.size(); x++) for (size_t z = x + 1; z < cell.size(); z++) {
            int i = cell[x], k = cell[z]; if (hit.count(i) && hit.count(k)) continue; auto &a = f.uv[i], &b = f.uv[k]; bool apart = false; for (int side = 0; side < 2 && !apart; side++) { auto &p = side ? b : a, &q = side ? a : b; for (int e = 0; e < 3 && !apart; e++) { V2 u = p[e], d = unit(p[(e + 1) % 3] - u); double most = -1e30; for (auto& c : q) most = max(most, cross(d, c - u)); apart = most < 2e-4; } } if (apart) continue;
            hit[a[0].x + a[1].x + a[2].x < b[0].x + b[1].x + b[2].x ? i : k] = 1;
        }
        if (hit.empty() || hit.size() > 0.15 * f.tri.size()) return true; for (auto& q : hit) { flatOnes.push_back(f.tri[q.first]); int m = mate(f.tri[q.first]); if (m >= 0 && !hit.count(slotOf[m])) flatOnes.push_back(m); } std::sort(flatOnes.begin(), flatOnes.end()); flatOnes.erase(std::unique(flatOnes.begin(), flatOnes.end()), flatOnes.end()); return false;
    }
    bool leaks(Yard& y) const {
        const Face& f = *y.f; std::unordered_map<uint64_t, int> e, uses; auto note = [&](int a, int b, int s) { uint64_t u = uint32_t(min(a, b)), v = uint32_t(max(a, b)); e[(u << 32) | v] += a < b ? s : -s; uses[(u << 32) | v]++; };
        for (auto& t : y.t) for (int k = 0; k < 3; k++) note(t.v[k], t.v[(k + 1) % 3], 1);
        std::unordered_map<int, char> seen;
        for (int t : f.tri) for (int k = 0; k < 3; k++) {
            int h = 3 * t + k, w = twin[h]; if (w >= 0 && faceOf[w / 3] == f.id) continue; int id = seamOf[h]; if (seen.count(id)) continue; seen[id] = 1; const Seam& s = seams[id]; bool left = s.left == f.id;
            for (size_t i = 0; i + 1 < s.points.size(); i++) note(s.points[i].out, s.points[i + 1].out, left ? -1 : 1);
        }
        for (auto& q : uses) if (q.second > 2) e[q.first] = 1;
        size_t wrong = 0; int va = 0, vb = 0; for (auto& q : e) if (q.second) { wrong++; va = int32_t(uint32_t(q.first >> 32)); vb = int32_t(uint32_t(q.first)); }
        if (wrong && talk) { V3 c = in.p[in.t[f.tri[0]].v[0]]; auto at = [&](int v) { return v < 0 ? y.p[-2 - v] : out.p[v]; }; V3 p = at(va), q = at(vb); size_t rim = 0; for (auto& l : y.loops) rim += l.size(); fprintf(stderr, "  leak: %zu edges, face %.2f m2 %zu tris %s%s style %s, %zu loops %zu rim, near %.2f %.2f %.2f, edge %d %d  %.3f %.3f %.3f to %.3f %.3f %.3f\n", wrong, f.area, f.tri.size(), f.flat ? "flat" : "bent", f.round ? " round" : "", style(f).name.c_str(), y.loops.size(), rim, c.x, c.y, c.z, va, vb, p.x, p.y, p.z, q.x, q.y, q.z); }
        if (wrong && y.sore.empty()) for (auto& q : e) if (q.second) { int a = int32_t(uint32_t(q.first >> 32)), b = int32_t(uint32_t(q.first)); auto at = [&](int v) { return v < 0 ? y.p[-2 - v] : out.p[v]; }; y.sore.push_back((at(a) + at(b)) * 0.5); }
        if (!wrong) y.sore.clear(); return wrong > 0;
    }
    void start() { faces.clear(); seams.clear(); tables.clear(); heldBin.clear(); out = Solid(); laid = plain = 0; plainArea = 0; group(); each(faces.size(), [&](size_t i) { measure(faces[i]); }); }
    double off(int t, V3 q) const {
        V3 a = in.p[in.t[t].v[0]], b = in.p[in.t[t].v[1]], c = in.p[in.t[t].v[2]], n = unit(flat(t)); bool inside = true; double d = 1e30;
        for (auto [u, w] : {pair<V3, V3>{a, b}, {b, c}, {c, a}}) { V3 e = w - u; double m = dot(e, e), k = m > 0 ? clamp(dot(q - u, e) / m, 0, 1) : 0; d = min(d, len(q - u - e * k)); if (dot(cross(e, q - u), n) < 0) inside = false; }
        return inside ? std::fabs(dot(q - a, n)) : d;
    }
    int late = 0;
    void nurse(const Face& f, const vector<V3>& sore) {
        vector<int> hit; double sum = 0; for (int t : f.tri) { bool near = false; for (auto& q : sore) if (off(t, q) < 0.05) { near = true; break; } if (near) { hit.push_back(t); sum += len(flat(t)) / 2; } }
        if (!hit.empty()) { size_t n = hit.size(); for (size_t i = 0; i < n; i++) { int m = mate(hit[i]); if (m >= 0 && std::find(hit.begin(), hit.end(), m) == hit.end()) hit.push_back(m); } } if (hit.empty() || f.area < 0.3 || sum > 0.4 * f.area || late > 6) hit = f.tri; bool small = f.area < 0.02 || late > 4; for (int t : hit) strict[t] = small ? 4 : min(4, strict[t] + 1);
    }
    void slice(vector<char>& pick, V3 way, double c) {
        const double near = 0.012; std::unordered_map<uint64_t, int> mid; auto key = [](int a, int b) { return ((uint64_t)min(a, b) << 32) | (uint32_t)max(a, b); }; auto side = [&](int v) { double d = dot(in.p[v], way) - c; return d > near ? 1 : d < -near ? -1 : 0; }; size_t n = in.t.size();
        for (size_t t = 0; t < n; t++) if (pick[t]) for (int k = 0; k < 3; k++) { int h = 3 * t + k, a = org(h), b = dst(h); if (side(a) * side(b) >= 0 || twin[h] < 0 || mid.count(key(a, b))) continue; double x = dot(in.p[a], way) - c, y = dot(in.p[b], way) - c; mid[key(a, b)] = in.p.size(); in.p.push_back(in.p[a] + (in.p[b] - in.p[a]) * (x / (x - y))); if (!lock.empty()) lock.push_back(0); }
        if (mid.empty()) return;
        for (size_t t = 0; t < n; t++) {
            Tri q = in.t[t]; int m[3], count = 0, k0 = -1; for (int k = 0; k < 3; k++) { auto i = mid.find(key(q.v[k], q.v[(k + 1) % 3])); m[k] = i == mid.end() ? -1 : i->second; if (m[k] >= 0) count++; } if (!count) continue; vector<Tri> fresh;
            if (count == 1) { for (int k = 0; k < 3; k++) if (m[k] >= 0) k0 = k; int a = q.v[k0], b = q.v[(k0 + 1) % 3], d = q.v[(k0 + 2) % 3]; fresh = {{{a, m[k0], d}}, {{m[k0], b, d}}}; }
            else { for (int k = 0; k < 3; k++) if (m[k] >= 0 && m[(k + 1) % 3] >= 0) k0 = k; int a = q.v[k0], b = q.v[(k0 + 1) % 3], d = q.v[(k0 + 2) % 3], x = m[k0], y = m[(k0 + 1) % 3]; fresh = {{{x, b, y}}, {{a, x, y}}, {{a, y, d}}}; }
            in.t[t] = fresh[0]; for (size_t i = 1; i < fresh.size(); i++) { in.t.push_back(fresh[i]); in.kind.push_back(in.kind[t]); in.tag.push_back(in.tag[t]); strict.push_back(strict[t]); zone.push_back(zone[t]); faceOf.push_back(faceOf[t]); pick.push_back(pick[t]); if (!deep.empty()) deep.push_back(deep[t]); }
        }
        pairUp();
    }
    size_t mended = 0;
    bool mend(int id, const vector<V3>& sore) {
        const Shape shape = faces[id].shape; const double area = faces[id].area; if (sore.empty() || shape != Shape::wall || area < 1.2 || late > 6) return false; vector<vector<V3>> sets;
        for (auto& q : sore) { bool have = false; for (auto& s : sets) { for (auto& w : s) if (len(w - q) < 0.8) { have = true; break; } if (have) { s.push_back(q); break; } } if (!have) sets.push_back({q}); } if (sets.size() > 8) return false; bool any = false;
        for (auto& s : sets) {
            V3 c{}; for (auto& q : s) c = c + q * (1.0 / s.size()); int best = -1; double miss = 1e30; for (size_t t = 0; t < in.t.size(); t++) if (faceOf[t] == id && len(flat(t)) > 1e-5) { double d = off(t, c); if (d < miss) { miss = d; best = t; } } if (best < 0 || zone[best]) continue;
            V3 nm = flat(best), out = unit({nm.x, 0, nm.z}), along = unit(cross({0, 1, 0}, out)); if (len(out) < 0.5) continue; double u0 = 1e30, u1 = -1e30, y0 = 1e30, y1 = -1e30; for (auto& q : s) { u0 = min(u0, dot(q, along)); u1 = max(u1, dot(q, along)); y0 = min(y0, q.y); y1 = max(y1, q.y); }
            Rand r(hashed((int)std::floor(c.x * 50), (int)std::floor(c.y * 50), (int)std::floor(c.z * 50), 7)); double wide = max(u1 - u0 + 0.5, r.in(0.9, 1.4)), high = max(y1 - y0 + 0.36, r.in(0.62, 0.86)), um = (u0 + u1) / 2 + r.in(-0.1, 0.1), ym = (y0 + y1) / 2 + r.in(-0.06, 0.06), z = dot(c, out); u0 = um - wide / 2; u1 = um + wide / 2; y0 = ym - high / 2; y1 = ym + high / 2; if (wide * high > 0.5 * area) continue;
            vector<char> pick(in.t.size(), 0); for (size_t t = 0; t < in.t.size(); t++) if (faceOf[t] == id) { double a = 1e30, b = -1e30, l = 1e30, h = -1e30, n0 = 1e30, n1 = -1e30; for (int v : in.t[t].v) { V3 q = in.p[v]; double u = dot(q, along), w = dot(q, out) - z; a = min(a, u); b = max(b, u); l = min(l, q.y); h = max(h, q.y); n0 = min(n0, w); n1 = max(n1, w); } pick[t] = b > u0 && a < u1 && h > y0 && l < y1 && n1 > -0.9 && n0 < 0.9; }
            slice(pick, {0, 1, 0}, y0); slice(pick, {0, 1, 0}, y1); slice(pick, along, u0); slice(pick, along, u1); zones++;
            for (size_t t = 0; t < in.t.size(); t++) if (pick[t] && faceOf[t] == id && !zone[t]) { V3 q = (in.p[in.t[t].v[0]] + in.p[in.t[t].v[1]] + in.p[in.t[t].v[2]]) * (1.0 / 3); double u = dot(q, along); if (u > u0 && u < u1 && q.y > y0 && q.y < y1) { zone[t] = zones; any = true; } } mended++;
        }
        return any;
    }
    bool tighten(const vector<char>& bad) { bool any = false; for (size_t i = 0; i < faces.size(); i++) if (bad[i]) { any = true; bool small = faces[i].area < 0.02; for (int t : faces[i].tri) strict[t] = small ? 4 : min(4, strict[t] + 1); } return any; }

    void tidy() {
        const double shortest = 0.004, thin = 0.0015; size_t all = 0; vector<int> to(in.p.size()); for (size_t i = 0; i < to.size(); i++) to[i] = i; std::function<int(int)> root = [&](int v) { while (to[v] != v) v = to[v] = to[to[v]]; return v; }; auto rim = [&](int v) { return !lock.empty() && lock[v]; };
        for (int turn = 0; turn < 6; turn++) {
            vector<vector<int>> fan(in.p.size()); for (size_t f = 0; f < in.t.size(); f++) for (int v : in.t[f].v) fan[v].push_back(f); vector<char> stir(in.p.size(), 0); vector<char> gone(in.t.size(), 0); size_t n = 0;
            for (size_t f = 0; f < in.t.size(); f++) {
                if (gone[f]) continue; auto t = in.t[f]; double l[3]; int e = 0, big = 0; for (int k = 0; k < 3; k++) { l[k] = len(in.p[t.v[(k + 1) % 3]] - in.p[t.v[k]]); if (l[k] < l[e]) e = k; if (l[k] > l[big]) big = k; }
                double high = l[big] > 0 ? len(flat(f)) / l[big] : 0; if (l[e] >= shortest && (high >= thin || l[e] > 0.03)) continue; int a = t.v[e], b = t.v[(e + 1) % 3]; if (a == b || stir[a] || stir[b] || (rim(a) && rim(b))) continue;
                auto free = [&](int v) { map<pair<int, int>, char> sort; for (int g : fan[v]) sort[{in.tag[g], in.kind[g]}] = 1; vector<V3> way; for (int g : fan[v]) { V3 q = unit(flat(g)); bool have = false; for (auto& w : way) have = have || dot(w, q) > 0.9997; if (!have) way.push_back(q); } return (int)sort.size() * 10 + (int)way.size(); };
                int fa = free(a) + (rim(a) ? 1000000 : 0), fb = free(b) + (rim(b) ? 1000000 : 0); if (fa > fb) std::swap(a, b); std::set<int> na, nb; for (int g : fan[a]) for (int v : in.t[g].v) if (v != a) na.insert(v); for (int g : fan[b]) for (int v : in.t[g].v) if (v != b) nb.insert(v); int both = 0, share = 0; for (int v : na) if (nb.count(v)) both++; for (int g : fan[a]) for (int v : in.t[g].v) if (v == b) share++; if (share != 2 || both != 2) continue;
                bool good = true; for (int g : fan[a]) { bool dies = false; for (int v : in.t[g].v) if (v == b) dies = true; if (dies) continue; V3 q[3]; for (int k = 0; k < 3; k++) q[k] = in.p[in.t[g].v[k] == a ? b : in.t[g].v[k]]; V3 was = flat(g), now = cross(q[1] - q[0], q[2] - q[0]); double w = 0; for (int k = 0; k < 3; k++) w = max(w, len(q[(k + 1) % 3] - q[k])); if (len(now) < 1e-10 || (len(was) > 2 * thin * w && dot(unit(was), unit(now)) < 0.985) || (len(was) <= 2 * thin * w && len(now) > 2 * thin * w && dot(unit(was), unit(now)) < 0.5)) { good = false; break; } } if (!good) continue;
                for (int v : na) stir[v] = 1; for (int v : nb) stir[v] = 1; stir[a] = stir[b] = 1; for (int g : fan[a]) { for (int& v : in.t[g].v) if (v == a) v = b; auto& q = in.t[g]; if (q.v[0] == q.v[1] || q.v[1] == q.v[2] || q.v[2] == q.v[0]) gone[g] = 1; } n++;
            }
            if (!n) break; all += n; size_t w = 0; for (size_t f = 0; f < in.t.size(); f++) if (!gone[f]) { in.t[w] = in.t[f]; in.kind[w] = in.kind[f]; in.tag[w] = in.tag[f]; w++; } in.t.resize(w); in.kind.resize(w); in.tag.resize(w);
        }
        vector<int> name(in.p.size(), -1); vector<V3> p; for (auto& t : in.t) for (int& v : t.v) { if (name[v] < 0) { name[v] = p.size(); p.push_back(in.p[v]); } v = name[v]; } in.p.swap(p); if (all && talk) fprintf(stderr, "stone: %zu short edges and thin slivers were closed first\n", all);
    }
    void run() {
        pairUp(); size_t folds = 0, leaky = 0;
        for (int pass = 0; pass < 11; pass++) { late = pass;
            for (int trial = 0; trial < 5; trial++) { start(); vector<char> bad(faces.size(), 0); vector<vector<int>> few(faces.size()), level(faces.size()); each(faces.size(), [&](size_t i) { bad[i] = folded(faces[i], few[i], level[i]); }); for (char b : bad) folds += b; if (talk) for (size_t i = 0; i < faces.size(); i++) if (bad[i] || !few[i].empty() || !level[i].empty()) { const Face& g = faces[i]; V3 c = in.p[in.t[g.tri[0]].v[0]]; fprintf(stderr, "  fold: pass %d trial %d, face %.2f m2 %zu tris%s%s%s style %s, bad %d few %zu level %zu, near %.2f %.2f %.2f\n", pass, trial, g.area, g.tri.size(), g.flat ? " flat" : " bent", g.round ? " round" : "", g.mixed ? " mixed" : "", style(g).name.c_str(), (int)bad[i], few[i].size(), level[i].size(), c.x, c.y, c.z); } bool any = tighten(bad); for (auto& l : few) for (int t : l) { strict[t] = 4; any = true; } for (size_t i = 0; i < faces.size(); i++) if (!level[i].empty()) { any = true; vector<V3> sore; for (int t : level[i]) { V3 n = flat(t); if (std::fabs(n.y) <= 0.8 * len(n)) sore.push_back((in.p[in.t[t].v[0]] + in.p[in.t[t].v[1]] + in.p[in.t[t].v[2]]) * (1.0 / 3)); } if (sore.size() < level[i].size() || !mend(i, sore)) for (int t : level[i]) strict[t] = min(4, strict[t] + 1); } if (!any) break; }
            if (slotOf.size() != in.t.size()) start();
            vector<char> bad = lay(); size_t now = 0; for (char b : bad) now += b; leaky += now; if (talk) fprintf(stderr, "stone: pass %d, %zu faces, %zu leak\n", pass, faces.size(), now);
            if (!now) break;
        }
        if (talk) { map<string, pair<int, double>> by; vector<pair<double, int>> big; for (size_t t = 0; t < in.t.size(); t++) if (strict[t] > 3) { double w = len(flat(t)) / 2; auto& q = by[tagName[in.tag[t]] + " " + kindName[in.kind[t]]]; q.first++; q.second += w; big.push_back({-w, (int)t}); } for (auto& q : by) if (q.second.second > 0.05) fprintf(stderr, "  plain %s: %d triangles %.2f m2\n", q.first.c_str(), q.second.first, q.second.second); std::sort(big.begin(), big.end()); for (size_t i = 0; i < min<size_t>(6, big.size()); i++) { V3 c = in.p[in.t[big[i].second].v[0]], n = unit(flat(big[i].second)); fprintf(stderr, "    %.2f m2 at %.2f %.2f %.2f facing %.2f %.2f %.2f\n", -big[i].first, c.x, c.y, c.z, n.x, n.y, n.z); } }
        if (folds || leaky || plain) fprintf(stderr, "stone: %zu folded and %zu leaking faces were cut smaller, %zu places were cut out square, %zu triangles (%.1f m2) stay plain\n", folds, leaky, mended, plain, plainArea);
    }
    vector<char> lay() {
        for (auto& f : faces) rule(f); chain(); each(seams.size(), [&](size_t i) { divide(seams[i]); }); stitch();
        vector<int> order(faces.size()); for (size_t i = 0; i < order.size(); i++) order[i] = i; std::sort(order.begin(), order.end(), [&](int a, int b) { return faces[a].area > faces[b].area; }); vector<vector<V3>> wounds(faces.size()); vector<Yard*> done(faces.size(), nullptr); vector<char> bad(faces.size(), 0);
        each(order.size(), [&](size_t i) { Yard* y = new Yard; y->f = &faces[order[i]]; build(*y); bad[order[i]] = leaks(*y); if (bad[order[i]]) wounds[order[i]] = y->sore; y->net = Net(); y->near.clear(); y->set.clear(); y->cells.clear(); { vector<double>().swap(y->h); vector<int>().swap(y->out); vector<int>().swap(y->rock); vector<int>().swap(y->index); y->loops.clear(); Paths().swap(y->land); Paths().swap(y->inner); Paths().swap(y->wide); Paths().swap(y->taken); } done[order[i]] = y; });
        for (size_t f = 0; f < in.t.size(); f++) if (faceOf[f] < 0) { out.t.push_back({{outOf[in.t[f].v[0]], outOf[in.t[f].v[1]], outOf[in.t[f].v[2]]}}); out.kind.push_back(in.kind[f]); out.tag.push_back(in.tag[f]); out.rock.push_back(0); }
        uint32_t base = 0;
        for (Yard* y : done) { int b = out.p.size(); out.p.insert(out.p.end(), y->p.begin(), y->p.end()); out.joint.insert(out.joint.end(), y->joint.begin(), y->joint.end());
            for (size_t i = 0; i < y->t.size(); i++) { Tri t = y->t[i]; for (int& v : t.v) if (v < 0) v = b + (-2 - v); out.t.push_back(t); out.kind.push_back(in.kind[y->source[i]]); out.tag.push_back(in.tag[y->source[i]]); out.rock.push_back(y->rocks[i] ? base + y->rocks[i] : 0); }
            base += y->count; delete y; }
        laid = base; for (size_t f = 0; f < faces.size(); f++) if (bad[f] && !mend(f, wounds[f])) nurse(faces[f], wounds[f]); return bad;
    }
};
}
