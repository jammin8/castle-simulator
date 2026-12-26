#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <functional>
#include <map>
#include <memory>
#include <numeric>
#include <sstream>
#include <string>
#include <thread>
#include <unordered_map>
#include <vector>
#if defined(__SSE2__)
#include <immintrin.h>
#elif defined(__ARM_NEON)
#include <arm_neon.h>
#endif

using std::string;
using std::vector;
using u8 = uint8_t;
using u16 = uint16_t;
using u32 = uint32_t;
using u64 = uint64_t;

[[noreturn]] static void die(const string& why) {
    fprintf(stderr, "view: %s\n", why.c_str());
    exit(1);
}

static double now() {
    return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
}

struct V {
    float x = 0, y = 0, z = 0;
    float operator[](int i) const { return i == 0 ? x : i == 1 ? y : z; }
};
static inline V operator+(V a, V b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
static inline V operator-(V a, V b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
static inline V operator*(V a, float s) { return {a.x * s, a.y * s, a.z * s}; }
static inline V operator-(V a) { return {-a.x, -a.y, -a.z}; }
static inline float dot(V a, V b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static inline V cross(V a, V b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
static inline float len(V a) { return std::sqrt(dot(a, a)); }
static inline V unit(V a) {
    float l = len(a);
    return l > 0 ? a * (1 / l) : V{0, 1, 0};
}
static inline V low(V a, V b) { return {std::min(a.x, b.x), std::min(a.y, b.y), std::min(a.z, b.z)}; }
static inline V high(V a, V b) { return {std::max(a.x, b.x), std::max(a.y, b.y), std::max(a.z, b.z)}; }
static inline float clamp(float v, float a, float b) { return v < a ? a : v > b ? b : v; }
static inline float ramp(float a, float b, float v) {
    float t = clamp((v - a) / (b - a), 0, 1);
    return t * t * (3 - 2 * t);
}

struct Box {
    V a{1e30f, 1e30f, 1e30f}, b{-1e30f, -1e30f, -1e30f};
    void add(V p) { a = low(a, p), b = high(b, p); }
    V size() const { return b - a; }
    V mid() const { return (a + b) * 0.5f; }
};

static int workers = 4;

template <class F>
static void spread(size_t n, size_t grain, F work) {
    if (n <= grain || workers < 2) {
        if (n) work(size_t(0), n, 0);
        return;
    }
    std::atomic<size_t> next{0};
    vector<std::thread> crew;
    auto run = [&](int who) {
        for (;;) {
            size_t from = next.fetch_add(grain);
            if (from >= n) return;
            work(from, std::min(n, from + grain), who);
        }
    };
    for (int i = 1; i < workers; i++) crew.emplace_back(run, i);
    run(0);
    for (auto& t : crew) t.join();
}

typedef float f4 __attribute__((vector_size(16)));
typedef int i4 __attribute__((vector_size(16)));
static inline f4 all(float v) { return f4{v, v, v, v}; }
#if defined(__SSE2__)
static inline f4 vmin(f4 a, f4 b) { return _mm_min_ps(a, b); }
static inline f4 vmax(f4 a, f4 b) { return _mm_max_ps(a, b); }
static inline int bits(i4 m) { return _mm_movemask_ps((__m128)m); }
static inline f4 load(const V* p) { return _mm_loadu_ps(&p->x); }
#elif defined(__ARM_NEON)
static inline f4 vmin(f4 a, f4 b) { return (f4)vminq_f32((float32x4_t)a, (float32x4_t)b); }
static inline f4 vmax(f4 a, f4 b) { return (f4)vmaxq_f32((float32x4_t)a, (float32x4_t)b); }
static inline int bits(i4 m) {
    static const uint32x4_t w = {1, 2, 4, 8};
    return int(vaddvq_u32(vandq_u32((uint32x4_t)m, w)));
}
static inline f4 load(const V* p) { return (f4)vld1q_f32(&p->x); }
#else
static inline f4 vmin(f4 a, f4 b) { return a < b ? a : b; }
static inline f4 vmax(f4 a, f4 b) { return a > b ? a : b; }
static inline int bits(i4 m) { return (m[0] & 1) | (m[1] & 2) | (m[2] & 4) | (m[3] & 8); }
static inline f4 load(const V* p) { return f4{p->x, p->y, p->z, 0}; }
#endif

struct Part {
    char piece[60], part[32], kind[24];
    u32 color, land, spare, tag;
};
static_assert(sizeof(Part) == 132);

struct Mesh {
    vector<V> p;
    vector<u32> t;
    vector<u16> owner;
    vector<Part> parts;
    size_t faces() const { return t.size() / 3; }
};

static Part part(const string& piece, const string& name, const string& kind, bool land = true) {
    Part q{};
    snprintf(q.piece, sizeof q.piece, "%s", piece.c_str());
    snprintf(q.part, sizeof q.part, "%s", name.c_str());
    snprintf(q.kind, sizeof q.kind, "%s", kind.c_str());
    q.land = land;
    return q;
}

static string slurp(const string& path) {
    FILE* f = fopen(path.c_str(), "rb");
    if (!f) die("cannot open " + path);
    fseeko(f, 0, SEEK_END);
    string s(size_t(ftello(f)), 0);
    fseeko(f, 0, SEEK_SET);
    if (!s.empty() && fread(s.data(), 1, s.size(), f) != s.size()) die("cannot read " + path);
    fclose(f);
    return s;
}

static bool ends(const string& s, const string& e) {
    return s.size() >= e.size() && s.compare(s.size() - e.size(), e.size(), e) == 0;
}

static Mesh readWorld(const string& path) {
    FILE* f = fopen(path.c_str(), "rb");
    if (!f) die("cannot open " + path);
    char magic[4];
    u32 n[2];
    if (fread(magic, 1, 4, f) != 4 || memcmp(magic, "VMSH", 4) || fread(n, 4, 2, f) != 2) die(path + " is not a VMSH file");
    fseeko(f, 0, SEEK_END);
    if (u64(ftello(f)) < 12 + 24ull * n[0] + 17ull * n[1]) die(path + " is cut short");
    fseeko(f, 12, SEEK_SET);
    Mesh m;
    m.p.resize(n[0]), m.t.resize(size_t(n[1]) * 3);
    vector<double> row(3 << 16);
    for (size_t i = 0; i < n[0];) {
        size_t k = std::min<size_t>(1 << 16, n[0] - i);
        if (fread(row.data(), 24, k, f) != k) die(path + " is cut short");
        for (size_t j = 0; j < k; j++) m.p[i + j] = {float(row[j * 3]), float(row[j * 3 + 1]), float(row[j * 3 + 2])};
        i += k;
    }
    vector<u8> kind(n[1]);
    vector<int> tag(n[1]);
    if (fread(m.t.data(), 12, n[1], f) != n[1] || fread(kind.data(), 1, n[1], f) != n[1] || fread(tag.data(), 4, n[1], f) != n[1]) die(path + " is cut short");
    fclose(f);
    std::map<int, std::pair<string, bool>> kinds;
    std::map<int, std::pair<string, string>> tags;
    std::ifstream names(path.substr(0, path.find_last_of('.')) + ".names");
    string line;
    while (std::getline(names, line)) {
        std::istringstream q(line);
        string w, a, b;
        int k;
        if (!(q >> w >> k >> a >> b)) continue;
        if (w == "kind") kinds[k] = {a, b == "land"};
        if (w == "tag") tags[k] = {a, b};
    }
    std::map<std::pair<int, int>, u16> seen;
    size_t kept = 0;
    m.owner.resize(n[1]);
    for (size_t i = 0; i < n[1]; i++) {
        if (kind[i] == 255) continue;
        auto [at, fresh] = seen.insert({{tag[i], kind[i]}, u16(m.parts.size())});
        if (fresh) {
            if (m.parts.size() > 65000) die(path + ": too many pieces");
            auto t = tags.find(tag[i]);
            auto k = kinds.find(kind[i]);
            Part q = part(t == tags.end() ? "tag" + std::to_string(tag[i]) : t->second.first, t == tags.end() ? "?" : t->second.second, k == kinds.end() ? "kind" + std::to_string(kind[i]) : k->second.first, k != kinds.end() && k->second.second);
            q.tag = u32(tag[i]);
            m.parts.push_back(q);
        }
        m.owner[kept] = at->second;
        for (int j = 0; j < 3; j++) m.t[kept * 3 + j] = m.t[i * 3 + j];
        kept++;
    }
    m.t.resize(kept * 3), m.owner.resize(kept);
    return m;
}

static void writeWorld(const Mesh& m, const string& path) {
    FILE* f = fopen(path.c_str(), "wb");
    if (!f) die("cannot write " + path);
    u32 n[2] = {u32(m.p.size()), u32(m.faces())};
    fwrite("VMSH", 1, 4, f), fwrite(n, 4, 2, f);
    for (V p : m.p) {
        double q[3] = {p.x, p.y, p.z};
        fwrite(q, 24, 1, f);
    }
    fwrite(m.t.data(), 4, m.t.size(), f);
    vector<u8> kind(m.faces());
    vector<int> tag(m.faces());
    for (size_t i = 0; i < m.faces(); i++) kind[i] = u8(m.owner[i]), tag[i] = m.owner[i];
    fwrite(kind.data(), 1, kind.size(), f), fwrite(tag.data(), 4, tag.size(), f);
    if (fclose(f)) die("cannot write " + path);
    std::ofstream names(path.substr(0, path.find_last_of('.')) + ".names");
    for (size_t i = 0; i < m.parts.size(); i++) names << "kind " << i << " " << m.parts[i].kind << (m.parts[i].land ? " land" : " built") << "\n";
    for (size_t i = 0; i < m.parts.size(); i++) names << "tag " << i << " " << m.parts[i].piece << " " << m.parts[i].part << "\n";
}

static Mesh readObj(const string& path) {
    string s = slurp(path);
    Mesh m;
    const char *c = s.data(), *end = c + s.size();
    vector<u32> face;
    string name = "scan";
    u32 first = 0;
    auto close = [&] {
        u32 n = u32(m.faces());
        if (n > first) m.parts.push_back(part(name, "scan", "scan")), m.owner.resize(n, u16(m.parts.size() - 1));
        first = n;
    };
    while (c < end) {
        while (c < end && (*c == ' ' || *c == '\t')) c++;
        if (c + 1 < end && c[0] == 'v' && (c[1] == ' ' || c[1] == '\t')) {
            char* e;
            V p;
            p.x = strtof(c + 1, &e), p.y = strtof(e, &e), p.z = strtof(e, &e);
            m.p.push_back(p), c = e;
        } else if (c + 1 < end && c[0] == 'f' && (c[1] == ' ' || c[1] == '\t')) {
            face.clear(), c++;
            for (;;) {
                while (c < end && (*c == ' ' || *c == '\t')) c++;
                if (c >= end || !(isdigit(*c) || *c == '-')) break;
                char* e;
                long k = strtol(c, &e, 10);
                face.push_back(u32(k < 0 ? long(m.p.size()) + k : k - 1));
                c = e;
                while (c < end && !isspace(*c)) c++;
            }
            for (size_t i = 2; i < face.size(); i++) m.t.insert(m.t.end(), {face[0], face[i - 1], face[i]});
        } else if (c + 1 < end && (c[0] == 'o' || c[0] == 'g') && c[1] == ' ') {
            close();
            const char* e = c + 2;
            while (e < end && *e != '\n' && *e != '\r') e++;
            name = string(c + 2, e);
        }
        while (c < end && *c != '\n') c++;
        c++;
    }
    close();
    for (u32 k : m.t)
        if (k >= m.p.size()) die(path + ": a face names a missing vertex");
    return m;
}

static Mesh readPly(const string& path) {
    string s = slurp(path);
    struct Prop {
        int kind, count;
        string name;
    };
    struct Element {
        string name;
        size_t n;
        vector<Prop> props;
    };
    static const std::map<string, int> kinds = {{"char", 1}, {"int8", 1}, {"uchar", 2}, {"uint8", 2}, {"short", 3}, {"int16", 3}, {"ushort", 4}, {"uint16", 4}, {"int", 5}, {"int32", 5}, {"uint", 6}, {"uint32", 6}, {"float", 7}, {"float32", 7}, {"double", 8}, {"float64", 8}};
    static const int wide[] = {0, 1, 1, 2, 2, 4, 4, 4, 8};
    vector<Element> list;
    int form = 0;
    size_t at = 0;
    for (;;) {
        size_t e = s.find('\n', at);
        if (e == string::npos) die(path + ": bad header");
        std::istringstream line(s.substr(at, e - at));
        at = e + 1;
        string w;
        line >> w;
        if (w == "format") {
            line >> w;
            form = w == "ascii" ? 0 : w == "binary_little_endian" ? 1 : 2;
        } else if (w == "element") {
            Element q;
            line >> q.name >> q.n;
            list.push_back(q);
        } else if (w == "property") {
            string a, b, c;
            line >> a;
            if (list.empty()) die(path + ": bad header");
            if (a == "list") {
                line >> a >> b >> c;
                if (!kinds.count(a) || !kinds.count(b)) die(path + ": bad property");
                list.back().props.push_back({kinds.at(b), kinds.at(a), c});
            } else {
                line >> c;
                if (!kinds.count(a)) die(path + ": bad property");
                list.back().props.push_back({kinds.at(a), 0, c});
            }
        } else if (w == "end_header")
            break;
    }
    const char *c = s.data() + at, *end = s.data() + s.size();
    auto get = [&](int kind) -> double {
        if (form == 0) {
            char* e;
            double v = strtod(c, &e);
            if (e == c) die(path + " is cut short");
            c = e;
            return v;
        }
        int w = wide[kind];
        if (c + w > end) die(path + " is cut short");
        u8 b[8];
        for (int i = 0; i < w; i++) b[i] = u8(c[form == 2 ? w - 1 - i : i]);
        c += w;
        switch (kind) {
            case 1: return int8_t(b[0]);
            case 2: return b[0];
            case 3: { int16_t v; memcpy(&v, b, 2); return v; }
            case 4: { u16 v; memcpy(&v, b, 2); return v; }
            case 5: { int v; memcpy(&v, b, 4); return v; }
            case 6: { u32 v; memcpy(&v, b, 4); return v; }
            case 7: { float v; memcpy(&v, b, 4); return v; }
            default: { double v; memcpy(&v, b, 8); return v; }
        }
    };
    Mesh m;
    double base[3] = {0, 0, 0};
    for (auto& e : list)
        for (size_t i = 0; i < e.n; i++) {
            double p[3] = {0, 0, 0};
            for (auto& q : e.props) {
                if (q.count) {
                    int n = int(get(q.count));
                    u32 a = 0, b = 0;
                    bool face = e.name == "face" && q.name.rfind("vertex_ind", 0) == 0;
                    for (int k = 0; k < n; k++) {
                        u32 v = u32(int64_t(get(q.kind)));
                        if (!face) continue;
                        if (k == 0) a = v;
                        if (k >= 2) m.t.insert(m.t.end(), {a, b, v});
                        b = v;
                    }
                } else {
                    double v = get(q.kind);
                    if (q.name == "x") p[0] = v;
                    if (q.name == "y") p[1] = v;
                    if (q.name == "z") p[2] = v;
                }
            }
            if (e.name == "vertex") {
                if (i == 0)
                    for (int k = 0; k < 3; k++) base[k] = std::abs(p[k]) > 20000 ? std::floor(p[k]) : 0;
                m.p.push_back({float(p[0] - base[0]), float(p[1] - base[1]), float(p[2] - base[2])});
            }
        }
    if (m.t.empty()) die(path + " has points but no faces");
    for (u32 k : m.t)
        if (k >= m.p.size()) die(path + ": a face names a missing vertex");
    m.parts.push_back(part("scan", "scan", "scan")), m.owner.assign(m.faces(), 0);
    return m;
}

static Mesh readMesh(const string& path) {
    Mesh m = ends(path, ".ply") ? readPly(path) : ends(path, ".obj") ? readObj(path) : readWorld(path);
    if (m.parts.empty()) m.parts.push_back(part("all", "all", "all"));
    m.owner.resize(m.faces(), 0);
    std::map<string, u32> group;
    for (auto& q : m.parts) q.color = group.insert({q.part, u32(group.size())}).first->second;
    for (u32 k : m.t)
        if (k >= m.p.size()) die(path + ": a face names a missing vertex");
    for (auto& v : m.p)
        if (!std::isfinite(v.x + v.y + v.z)) die(path + ": a vertex is not a number");
    return m;
}

static size_t weld(Mesh& m) {
    size_t n = m.p.size(), cap = 16;
    while (cap < n * 2) cap *= 2;
    vector<u32> slot(cap, ~0u), to(n);
    u32 kept = 0;
    for (size_t i = 0; i < n; i++) {
        V q = m.p[i];
        q.x += 0.0f, q.y += 0.0f, q.z += 0.0f;
        u32 b[3];
        memcpy(b, &q, 12);
        u64 h = (b[0] * 0x9E3779B97F4A7C15ull) ^ (b[1] * 0xC2B2AE3D27D4EB4Full) ^ (b[2] * 0x165667B19E3779F9ull);
        h ^= h >> 29, h *= 0xBF58476D1CE4E5B9ull, h ^= h >> 32;
        for (size_t k = h & (cap - 1);; k = (k + 1) & (cap - 1)) {
            if (slot[k] == ~0u) {
                m.p[kept] = q, slot[k] = kept, to[i] = kept++;
                break;
            }
            V& o = m.p[slot[k]];
            if (o.x == q.x && o.y == q.y && o.z == q.z) {
                to[i] = slot[k];
                break;
            }
        }
    }
    m.p.resize(kept);
    for (u32& k : m.t) k = to[k];
    return n - kept;
}

struct Node {
    f4 b[2][3];
    u32 c[4];
    u32 pad[4];
};
static_assert(sizeof(Node) == 128);
constexpr u32 leaf = 0x80000000u, none = 0xFFFFFFFFu;

struct Ray {
    V o, d;
    float t0 = 0, t1 = 1e30f;
};
struct Hit {
    float t = 1e30f, u = 0, v = 0;
    u32 tri = none;
    bool back = false;
};

struct Head {
    char magic[8];
    u64 key;
    u32 points, faces, parts, nodes, root, welded;
    Box box;
    u64 at[8];
};

struct Tree {
    Head h{};
    const V* p = nullptr;
    const u32* t = nullptr;
    const Part* parts = nullptr;
    const Node* nodes = nullptr;
    const int16_t* soft = nullptr;
    const u8* crease = nullptr;
    const u16* owner = nullptr;
    std::shared_ptr<void> hold;

    V normal(u32 f) const {
        const u32* q = t + size_t(f) * 3;
        return unit(cross(p[q[1]] - p[q[0]], p[q[2]] - p[q[0]]));
    }

    template <bool any>
    bool trace(const Ray& r, Hit& hit, const u32* skip = nullptr) const {
        if (h.root == none) return false;
        auto turn = [](float d) { return 1 / (std::abs(d) < 1e-12f ? (d < 0 ? -1e-12f : 1e-12f) : d); };
        const float ix = turn(r.d.x), iy = turn(r.d.y), iz = turn(r.d.z);
        const int sx = ix < 0, sy = iy < 0, sz = iz < 0;
        const f4 ox = all(r.o.x), oy = all(r.o.y), oz = all(r.o.z), jx = all(ix), jy = all(iy), jz = all(iz);
        const f4 dx = all(r.d.x), dy = all(r.d.y), dz = all(r.d.z), t0 = all(r.t0);
        const f4 wide = all(1.0000005f);
        u32 stack[128];
        float reach[128];
        int top = 0;
        u32 cur = h.root;
        float best = std::min(r.t1, hit.t);
        bool found = false;
        for (;;) {
            while (!(cur & leaf)) {
                const Node& n = nodes[cur];
                f4 near = vmax(vmax((n.b[sx][0] - ox) * jx, (n.b[sy][1] - oy) * jy), vmax((n.b[sz][2] - oz) * jz, t0));
                f4 far = vmin(vmin((n.b[!sx][0] - ox) * jx, (n.b[!sy][1] - oy) * jy), vmin((n.b[!sz][2] - oz) * jz, all(best)));
                int m = bits(near <= far * wide);
                if (!m) goto next;
                int a = __builtin_ctz(m);
                m &= m - 1;
                if (!m) {
                    cur = n.c[a];
                    continue;
                }
                if constexpr (any) {
                    do {
                        int b = __builtin_ctz(m);
                        m &= m - 1;
                        reach[top] = 0, stack[top++] = n.c[b];
                    } while (m);
                    cur = n.c[a];
                } else {
                    int order[4], count = 1;
                    order[0] = a;
                    do {
                        int b = __builtin_ctz(m), k = count++;
                        m &= m - 1;
                        while (k > 0 && near[order[k - 1]] < near[b]) order[k] = order[k - 1], k--;
                        order[k] = b;
                    } while (m);
                    for (int k = 0; k < count - 1; k++) reach[top] = near[order[k]], stack[top++] = n.c[order[k]];
                    cur = n.c[order[count - 1]];
                }
            }
            if (cur != none) {
                u32 first = (cur & ~leaf) >> 2, count = (cur & 3) + 1;
                f4 a[3], b[3], c[3];
                auto fetch = [&](int corner, f4* out) {
                    f4 q[4];
                    for (u32 k = 0; k < 4; k++) q[k] = load(p + t[size_t(first + (k < count ? k : 0)) * 3 + corner]);
                    f4 l0 = __builtin_shufflevector(q[0], q[1], 0, 4, 1, 5), l1 = __builtin_shufflevector(q[2], q[3], 0, 4, 1, 5);
                    f4 h0 = __builtin_shufflevector(q[0], q[1], 2, 6, 3, 7), h1 = __builtin_shufflevector(q[2], q[3], 2, 6, 3, 7);
                    out[0] = __builtin_shufflevector(l0, l1, 0, 1, 4, 5);
                    out[1] = __builtin_shufflevector(l0, l1, 2, 3, 6, 7);
                    out[2] = __builtin_shufflevector(h0, h1, 0, 1, 4, 5);
                };
                fetch(0, a), fetch(1, b), fetch(2, c);
                f4 e1x = b[0] - a[0], e1y = b[1] - a[1], e1z = b[2] - a[2], e2x = c[0] - a[0], e2y = c[1] - a[1], e2z = c[2] - a[2];
                f4 px = dy * e2z - dz * e2y, py = dz * e2x - dx * e2z, pz = dx * e2y - dy * e2x;
                f4 det = e1x * px + e1y * py + e1z * pz, inv = 1.0f / det;
                f4 sxv = ox - a[0], syv = oy - a[1], szv = oz - a[2];
                f4 u = (sxv * px + syv * py + szv * pz) * inv;
                f4 qx = syv * e1z - szv * e1y, qy = szv * e1x - sxv * e1z, qz = sxv * e1y - syv * e1x;
                f4 v = (dx * qx + dy * qy + dz * qz) * inv, w = (e2x * qx + e2y * qy + e2z * qz) * inv;
                const f4 slack = all(-1e-6f);
                int m = bits((det != 0.0f) & (u >= slack) & (v >= slack) & (u + v <= 1.000001f) & (w > t0) & (w < all(best)));
                while (m) {
                    int k = __builtin_ctz(m);
                    m &= m - 1;
                    if (u32(k) >= count || !(w[k] < best)) continue;
                    if (skip) {
                        const u32* q = t + size_t(first + k) * 3;
                        bool shared = false;
                        for (int i = 0; i < 3; i++)
                            for (int j = 0; j < 3; j++) shared |= q[i] == skip[j];
                        if (shared) continue;
                    }
                    best = w[k], found = true;
                    hit.t = best, hit.u = u[k], hit.v = v[k], hit.tri = first + k, hit.back = det[k] < 0;
                    if constexpr (any) return true;
                }
            }
        next:
            do {
                if (!top) return found;
                top--;
            } while (reach[top] > best);
            cur = stack[top];
        }
    }
};

struct Ref {
    f4 lo, hi;
};

struct Builder {
    vector<Ref> refs;
    Node* nodes = nullptr;
    size_t room = 0;
    std::atomic<u32> used{0};

    struct Span {
        u32 a, b;
        f4 lo, hi;
        u32 n() const { return b - a; }
    };
    static float area(f4 lo, f4 hi) {
        f4 d = hi - lo;
        return d[0] < 0 ? 0 : d[0] * d[1] + d[1] * d[2] + d[2] * d[0];
    }
    void bound(Span& s) {
        s.lo = all(1e30f), s.hi = all(-1e30f);
        for (u32 i = s.a; i < s.b; i++) s.lo = vmin(s.lo, refs[i].lo), s.hi = vmax(s.hi, refs[i].hi);
    }
    bool split(const Span& s, Span& l, Span& r, bool wide) {
        constexpr int bins = 16;
        struct Bins {
            f4 lo[3][bins], hi[3][bins];
            u32 n[3][bins];
            f4 a, b;
        };
        auto clear = [](Bins& q) {
            for (int k = 0; k < 3; k++)
                for (int i = 0; i < bins; i++) q.lo[k][i] = all(1e30f), q.hi[k][i] = all(-1e30f), q.n[k][i] = 0;
        };
        f4 ca = all(1e30f), cb = all(-1e30f);
        vector<Bins> crew(wide ? workers : 1);
        for (auto& q : crew) q.a = ca, q.b = cb;
        size_t grain = wide ? 65536 : s.n();
        auto each = [&](auto f) {
            if (wide)
                spread(s.n(), grain, f);
            else
                f(size_t(0), size_t(s.n()), 0);
        };
        each([&](size_t from, size_t to, int who) {
            f4 a = crew[who].a, b = crew[who].b;
            for (size_t i = s.a + from; i < s.a + to; i++) {
                f4 c = refs[i].lo + refs[i].hi;
                a = vmin(a, c), b = vmax(b, c);
            }
            crew[who].a = a, crew[who].b = b;
        });
        for (auto& q : crew) ca = vmin(ca, q.a), cb = vmax(cb, q.b);
        f4 span = cb - ca;
        float scale[3];
        for (int k = 0; k < 3; k++) scale[k] = span[k] > 0 ? bins * 0.99999f / span[k] : 0;
        for (auto& q : crew) clear(q);
        auto bin = [&](const Ref& r, int k) { return std::min(bins - 1, std::max(0, int((r.lo[k] + r.hi[k] - ca[k]) * scale[k]))); };
        each([&](size_t from, size_t to, int who) {
            Bins& q = crew[who];
            for (size_t i = s.a + from; i < s.a + to; i++)
                for (int k = 0; k < 3; k++) {
                    if (scale[k] == 0) continue;
                    int b = bin(refs[i], k);
                    q.lo[k][b] = vmin(q.lo[k][b], refs[i].lo), q.hi[k][b] = vmax(q.hi[k][b], refs[i].hi), q.n[k][b]++;
                }
        });
        Bins& q = crew[0];
        for (size_t w = 1; w < crew.size(); w++)
            for (int k = 0; k < 3; k++)
                for (int i = 0; i < bins; i++) q.lo[k][i] = vmin(q.lo[k][i], crew[w].lo[k][i]), q.hi[k][i] = vmax(q.hi[k][i], crew[w].hi[k][i]), q.n[k][i] += crew[w].n[k][i];
        float least = 1e38f;
        int axis = -1, cut = 0;
        for (int k = 0; k < 3; k++) {
            if (scale[k] == 0) continue;
            float right[bins];
            f4 a = all(1e30f), b = all(-1e30f);
            u32 n = 0;
            for (int i = bins - 1; i > 0; i--) {
                a = vmin(a, q.lo[k][i]), b = vmax(b, q.hi[k][i]), n += q.n[k][i];
                right[i] = n ? area(a, b) * float((n + 3) / 4) : 1e38f;
            }
            a = all(1e30f), b = all(-1e30f), n = 0;
            for (int i = 0; i < bins - 1; i++) {
                a = vmin(a, q.lo[k][i]), b = vmax(b, q.hi[k][i]), n += q.n[k][i];
                if (!n || n == s.n()) continue;
                float cost = area(a, b) * float((n + 3) / 4) + right[i + 1];
                if (cost < least) least = cost, axis = k, cut = i;
            }
        }
        u32 mid;
        if (axis < 0)
            mid = s.a + s.n() / 2;
        else {
            Ref* m = std::partition(refs.data() + s.a, refs.data() + s.b, [&](const Ref& r) { return bin(r, axis) <= cut; });
            mid = u32(m - refs.data());
            if (mid == s.a || mid == s.b) mid = s.a + s.n() / 2;
        }
        l.a = s.a, l.b = mid, r.a = mid, r.b = s.b;
        bound(l), bound(r);
        return true;
    }
    struct Task {
        Span s;
        u32 node;
        int slot;
    };
    static u32 code(const Span& s) { return leaf | (s.a << 2) | (s.n() - 1); }
    u32 grow(const Span& s, vector<Task>* later, u32 limit) {
        u32 me = used.fetch_add(1);
        if (me >= room) die("tree is too big");
        Span kid[4];
        int n = 1;
        kid[0] = s;
        while (n < 4) {
            int pick = -1;
            float most = -1;
            for (int i = 0; i < n; i++)
                if (kid[i].n() > 4) {
                    float w = area(kid[i].lo, kid[i].hi) * std::log2(float(kid[i].n()));
                    if (w > most) most = w, pick = i;
                }
            if (pick < 0) break;
            Span l, r;
            split(kid[pick], l, r, later && kid[pick].n() > 400000);
            kid[pick] = l, kid[n++] = r;
        }
        Node& q = nodes[me];
        for (int i = 0; i < 4; i++) {
            for (int k = 0; k < 3; k++) q.b[0][k][i] = i < n ? kid[i].lo[k] : 1e30f, q.b[1][k][i] = i < n ? kid[i].hi[k] : -1e30f;
            q.c[i] = none, q.pad[i] = 0;
        }
        for (int i = 0; i < n; i++) {
            if (kid[i].n() <= 4)
                q.c[i] = code(kid[i]);
            else if (later && kid[i].n() <= limit)
                later->push_back({kid[i], me, i});
            else {
                u32 c = grow(kid[i], later, limit);
                nodes[me].c[i] = c;
            }
        }
        return me;
    }
};

struct Faults {
    size_t open = 0, crowded = 0, flipped = 0, flat = 0;
};

static V loose(const int16_t* s) {
    float x = s[0] / 32767.0f, y = s[1] / 32767.0f, z = 1 - std::abs(x) - std::abs(y);
    if (z < 0) {
        float a = x;
        x = (1 - std::abs(y)) * (a < 0 ? -1 : 1);
        y = (1 - std::abs(a)) * (y < 0 ? -1 : 1);
    }
    return unit({x, y, z});
}
static void tight(V n, int16_t* s) {
    float d = std::abs(n.x) + std::abs(n.y) + std::abs(n.z);
    float x = n.x / d, y = n.y / d;
    if (n.z < 0) {
        float a = x;
        x = (1 - std::abs(y)) * (a < 0 ? -1 : 1);
        y = (1 - std::abs(a)) * (y < 0 ? -1 : 1);
    }
    s[0] = int16_t(std::lround(clamp(x, -1, 1) * 32767)), s[1] = int16_t(std::lround(clamp(y, -1, 1) * 32767));
}

template <class F>
static void edges(const u32* t, size_t faces, size_t points, F group) {
    vector<u32> start(points + 1, 0);
    size_t half = faces * 3;
    auto ends = [&](size_t e, u32& a, u32& b) {
        size_t f = e / 3 * 3;
        a = t[e], b = t[f + (e - f + 1) % 3];
    };
    for (size_t e = 0; e < half; e++) {
        u32 a, b;
        ends(e, a, b);
        start[std::min(a, b) + 1]++;
    }
    for (size_t i = 0; i < points; i++) start[i + 1] += start[i];
    vector<u32> list(half), at(start.begin(), start.end() - 1);
    for (size_t e = 0; e < half; e++) {
        u32 a, b;
        ends(e, a, b);
        list[at[std::min(a, b)]++] = u32(e);
    }
    spread(points, 20000, [&](size_t from, size_t to, int who) {
        vector<std::pair<u32, u32>> row;
        vector<u32> same;
        for (size_t v = from; v < to; v++) {
            row.clear();
            for (u32 i = start[v]; i < start[v + 1]; i++) {
                u32 a, b;
                ends(list[i], a, b);
                row.push_back({std::max(a, b), list[i]});
            }
            std::sort(row.begin(), row.end());
            for (size_t i = 0; i < row.size();) {
                size_t j = i;
                same.clear();
                while (j < row.size() && row[j].first == row[i].first) same.push_back(row[j++].second);
                group(same, who);
                i = j;
            }
        }
    });
}

static Tree plant(Mesh&& m, u64 key, const string& cache) {
    double start = now();
    size_t before = m.p.size();
    size_t welded = weld(m);
    size_t faces = m.faces();
    if (faces >= (1u << 29)) die("too many triangles");
    if (!faces) die("no triangles");
    Builder b;
    b.refs.resize(faces);
    spread(faces, 100000, [&](size_t from, size_t to, int) {
        for (size_t i = from; i < to; i++) {
            V p = m.p[m.t[i * 3]], q = m.p[m.t[i * 3 + 1]], r = m.p[m.t[i * 3 + 2]];
            V lo = low(p, low(q, r)), hi = high(p, high(q, r));
            float id;
            u32 n = u32(i);
            memcpy(&id, &n, 4);
            b.refs[i].lo = f4{lo.x, lo.y, lo.z, 0}, b.refs[i].hi = f4{hi.x, hi.y, hi.z, id};
        }
    });
    b.room = faces + 16;
    b.nodes = static_cast<Node*>(mmap(nullptr, b.room * sizeof(Node), PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0));
    if (b.nodes == MAP_FAILED) die("out of memory");
    Builder::Span whole{0, u32(faces), {}, {}};
    b.bound(whole);
    u32 root;
    if (faces <= 4)
        root = Builder::code(whole);
    else {
        vector<Builder::Task> later;
        root = b.grow(whole, &later, std::max<u32>(2000, u32(faces / (size_t(workers) * 16))));
        std::sort(later.begin(), later.end(), [](auto& x, auto& y) { return x.s.n() > y.s.n(); });
        spread(later.size(), 1, [&](size_t from, size_t to, int) {
            for (size_t i = from; i < to; i++) {
                u32 c = b.grow(later[i].s, nullptr, 0);
                b.nodes[later[i].node].c[later[i].slot] = c;
            }
        });
    }
    double grown = now();
    Head h{};
    memcpy(h.magic, "VTREE05", 8);
    h.key = key, h.faces = u32(faces), h.parts = u32(m.parts.size()), h.nodes = b.used.load(), h.root = root, h.welded = u32(welded);
    size_t points = m.p.size();
    vector<u32> to(points, none);
    vector<u32> tris(faces * 3);
    u32 count = 0;
    vector<u16> owner(faces);
    for (size_t i = 0; i < faces; i++) {
        u32 id;
        memcpy(&id, reinterpret_cast<char*>(&b.refs[i].hi) + 12, 4);
        owner[i] = m.owner[id];
        for (int k = 0; k < 3; k++) {
            u32 v = m.t[size_t(id) * 3 + k];
            if (to[v] == none) to[v] = count++;
            tris[i * 3 + k] = to[v];
        }
    }
    vector<V> pts(size_t(count) + 1);
    for (size_t i = 0; i < points; i++)
        if (to[i] != none) pts[to[i]] = m.p[i], h.box.add(m.p[i]);
    vector<Ref>().swap(b.refs);
    vector<V>().swap(m.p);
    vector<u32>().swap(m.t);
    h.points = count;
    vector<V> face(faces);
    vector<float> angle(faces * 3);
    spread(faces, 50000, [&](size_t from, size_t to, int) {
        for (size_t i = from; i < to; i++) {
            V q[3] = {pts[tris[i * 3]], pts[tris[i * 3 + 1]], pts[tris[i * 3 + 2]]};
            V c = cross(q[1] - q[0], q[2] - q[0]);
            face[i] = len(c) < 1e-12f ? V{0, 0, 0} : unit(c);
            for (int k = 0; k < 3; k++) angle[i * 3 + size_t(k)] = std::acos(clamp(dot(unit(q[(k + 1) % 3] - q[k]), unit(q[(k + 2) % 3] - q[k])), -1, 1));
        }
    });
    vector<u32> fan(size_t(count) + 1, 0), corner(faces * 3);
    for (u32 v : tris) fan[v + 1]++;
    for (size_t i = 0; i < count; i++) fan[i + 1] += fan[i];
    {
        vector<u32> at(fan.begin(), fan.end() - 1);
        for (size_t e = 0; e < faces * 3; e++) corner[at[tris[e]]++] = u32(e);
    }
    vector<int16_t> soft(faces * 6);
    spread(count, 20000, [&](size_t from, size_t to, int) {
        for (size_t v = from; v < to; v++)
            for (u32 i = fan[v]; i < fan[v + 1]; i++) {
                V mine = face[corner[i] / 3], sum;
                for (u32 j = fan[v]; j < fan[v + 1]; j++) {
                    V n = face[corner[j] / 3];
                    float near = ramp(0.80f, 0.92f, dot(n, mine));
                    if (near > 0) sum = sum + n * (angle[corner[j]] * near);
                }
                tight(len(sum) > 0 ? unit(sum) : len(mine) > 0 ? mine : V{0, 1, 0}, &soft[size_t(corner[i]) * 2]);
            }
    });
    vector<u32>().swap(fan), vector<u32>().swap(corner), vector<float>().swap(angle);
    vector<u8> crease(faces * 3);
    edges(tris.data(), faces, count, [&](vector<u32>& g, int) {
        u8 v = 255;
        if (g.size() == 2) {
            V a = face[g[0] / 3], c = face[g[1] / 3];
            bool same = tris[g[0]] == tris[g[1]];
            float d = clamp(dot(a, c) * (same ? -1 : 1), -1, 1);
            float turn = std::atan2(len(cross(a, c)), d) * 57.29578f;
            v = u8(turn < 0.05f ? 0 : clamp(1 + turn * 253 / 180, 1, 254));
        } else if (g.size() > 2)
            v = 254;
        for (u32 e : g) crease[e] = v;
    });
    size_t sizes[8] = {pts.size() * 12, tris.size() * 4, m.parts.size() * sizeof(Part), size_t(h.nodes) * sizeof(Node), soft.size() * 2, crease.size(), owner.size() * 2, 0};
    const void* from[8] = {pts.data(), tris.data(), m.parts.data(), b.nodes, soft.data(), crease.data(), owner.data(), nullptr};
    size_t at = 4096;
    for (int i = 0; i < 7; i++) h.at[i] = at, at += (sizes[i] + 4095) / 4096 * 4096;
    h.at[7] = at;
    char* mem = nullptr;
    bool filed = false;
    string temp = cache + "." + std::to_string(getpid());
    if (!cache.empty()) {
        int f = open(temp.c_str(), O_RDWR | O_CREAT | O_TRUNC, 0644);
        if (f >= 0) {
            bool good = pwrite(f, &h, sizeof h, 0) == ssize_t(sizeof h);
            for (int i = 0; i < 7 && good; i++)
                for (size_t done = 0; done < sizes[i] && good;) {
                    ssize_t w = pwrite(f, static_cast<const char*>(from[i]) + done, std::min<size_t>(sizes[i] - done, 1 << 28), off_t(h.at[i] + done));
                    good = w > 0;
                    done += size_t(std::max<ssize_t>(w, 0));
                }
            good = good && ftruncate(f, off_t(at)) == 0;
            if (good) mem = static_cast<char*>(mmap(nullptr, at, PROT_READ, MAP_SHARED, f, 0));
            if (mem == MAP_FAILED) mem = nullptr;
            close(f);
            if (mem && rename(temp.c_str(), cache.c_str()) == 0)
                filed = true;
            else
                unlink(temp.c_str());
        }
    }
    if (!mem) {
        mem = static_cast<char*>(mmap(nullptr, at, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0));
        if (mem == MAP_FAILED) die("out of memory");
        memcpy(mem, &h, sizeof h);
        for (int i = 0; i < 7; i++) memcpy(mem + h.at[i], from[i], sizes[i]);
    }
    munmap(b.nodes, b.room * sizeof(Node));
    Tree r;
    r.h = h;
    r.hold = std::shared_ptr<void>(mem, [at](void* q) { munmap(q, at); });
    r.p = reinterpret_cast<V*>(mem + h.at[0]), r.t = reinterpret_cast<u32*>(mem + h.at[1]), r.parts = reinterpret_cast<Part*>(mem + h.at[2]);
    r.nodes = reinterpret_cast<Node*>(mem + h.at[3]), r.soft = reinterpret_cast<int16_t*>(mem + h.at[4]), r.crease = reinterpret_cast<u8*>(mem + h.at[5]), r.owner = reinterpret_cast<u16*>(mem + h.at[6]);
    if (faces > 1000) fprintf(stderr, "tree: %zu triangles, %zu points (%zu welded), %u nodes, grown %.2f s, all %.2f s%s\n", faces, before, welded, h.nodes, grown - start, now() - start, filed ? ", kept beside the mesh" : "");
    return r;
}

static Tree openTree(const string& path) {
    struct stat s;
    if (stat(path.c_str(), &s)) die("cannot open " + path);
#if defined(__APPLE__)
    u64 stamp = u64(s.st_mtimespec.tv_sec) * 1000000000ull + u64(s.st_mtimespec.tv_nsec);
#else
    u64 stamp = u64(s.st_mtim.tv_sec) * 1000000000ull + u64(s.st_mtim.tv_nsec);
#endif
    u64 key = stamp * 31 + u64(s.st_size);
    string cache = path + ".tree";
    int f = open(cache.c_str(), O_RDONLY);
    if (f >= 0) {
        Head h;
        struct stat q;
        if (read(f, &h, sizeof h) == ssize_t(sizeof h) && !memcmp(h.magic, "VTREE05", 8) && h.key == key && fstat(f, &q) == 0 && u64(q.st_size) == h.at[7]) {
            size_t size = h.at[7];
            char* mem = static_cast<char*>(mmap(nullptr, size, PROT_READ, MAP_SHARED, f, 0));
            close(f);
            if (mem != MAP_FAILED) {
                Tree r;
                r.h = h;
                r.hold = std::shared_ptr<void>(mem, [size](void* p) { munmap(p, size); });
                r.p = reinterpret_cast<V*>(mem + h.at[0]), r.t = reinterpret_cast<u32*>(mem + h.at[1]), r.parts = reinterpret_cast<Part*>(mem + h.at[2]);
                r.nodes = reinterpret_cast<Node*>(mem + h.at[3]), r.soft = reinterpret_cast<int16_t*>(mem + h.at[4]), r.crease = reinterpret_cast<u8*>(mem + h.at[5]), r.owner = reinterpret_cast<u16*>(mem + h.at[6]);
                return r;
            }
        } else
            close(f);
    }
    double start = now();
    Mesh m = readMesh(path);
    fprintf(stderr, "read %s in %.2f s\n", path.c_str(), now() - start);
    return plant(std::move(m), key, cache);
}

struct Plane {
    V n;
    float d;
};

struct View {
    string name = "view", kind = "fly";
    V eye, look{0, 0, -1};
    float lens = 40, wide = 0;
    float sunSide = 0;
    int man = -1;
    V manAt;
    bool level = false, manSet = false;
    vector<Plane> cuts;
};

struct Style {
    string mode = "clay";
    int w = 1920, h = 1200, spp = 6, sky = 2;
    int man = -1;
    float side = -1, rise = 35, bearing = NAN;
    float lens = 0;
    bool facets = false, label = true, plain = false;
};

struct Picture {
    int w = 0, h = 0;
    vector<u8> c;
    Picture() = default;
    Picture(int w, int h, u8 v = 255) : w(w), h(h), c(size_t(w) * h * 3, v) {}
    u8* at(int x, int y) { return &c[(size_t(y) * w + x) * 3]; }
    void put(const Picture& q, int x0, int y0) {
        for (int y = 0; y < q.h; y++)
            if (y + y0 >= 0 && y + y0 < h) {
                int n = std::min(q.w, w - x0);
                if (n > 0) memcpy(at(x0, y + y0), &q.c[size_t(y) * q.w * 3], size_t(n) * 3);
            }
    }
};

static const std::map<char, std::array<u8, 7>> glyphs = {
    {'A', {14, 17, 17, 31, 17, 17, 17}}, {'B', {30, 17, 17, 30, 17, 17, 30}}, {'C', {14, 17, 16, 16, 16, 17, 14}}, {'D', {30, 17, 17, 17, 17, 17, 30}}, {'E', {31, 16, 16, 30, 16, 16, 31}}, {'F', {31, 16, 16, 30, 16, 16, 16}},
    {'G', {14, 17, 16, 23, 17, 17, 15}}, {'H', {17, 17, 17, 31, 17, 17, 17}}, {'I', {14, 4, 4, 4, 4, 4, 14}}, {'J', {7, 2, 2, 2, 2, 18, 12}}, {'K', {17, 18, 20, 24, 20, 18, 17}}, {'L', {16, 16, 16, 16, 16, 16, 31}},
    {'M', {17, 27, 21, 21, 17, 17, 17}}, {'N', {17, 25, 21, 19, 17, 17, 17}}, {'O', {14, 17, 17, 17, 17, 17, 14}}, {'P', {30, 17, 17, 30, 16, 16, 16}}, {'Q', {14, 17, 17, 17, 21, 18, 13}}, {'R', {30, 17, 17, 30, 20, 18, 17}},
    {'S', {15, 16, 16, 14, 1, 1, 30}}, {'T', {31, 4, 4, 4, 4, 4, 4}}, {'U', {17, 17, 17, 17, 17, 17, 14}}, {'V', {17, 17, 17, 17, 17, 10, 4}}, {'W', {17, 17, 17, 21, 21, 27, 17}}, {'X', {17, 17, 10, 4, 10, 17, 17}},
    {'Y', {17, 17, 10, 4, 4, 4, 4}}, {'Z', {31, 1, 2, 4, 8, 16, 31}}, {'0', {14, 17, 19, 21, 25, 17, 14}}, {'1', {4, 12, 4, 4, 4, 4, 14}}, {'2', {14, 17, 1, 6, 8, 16, 31}}, {'3', {30, 1, 1, 14, 1, 1, 30}},
    {'4', {2, 6, 10, 18, 31, 2, 2}}, {'5', {31, 16, 30, 1, 1, 17, 14}}, {'6', {6, 8, 16, 30, 17, 17, 14}}, {'7', {31, 1, 2, 4, 8, 8, 8}}, {'8', {14, 17, 17, 14, 17, 17, 14}}, {'9', {14, 17, 17, 15, 1, 2, 12}},
    {'.', {0, 0, 0, 0, 0, 12, 12}}, {',', {0, 0, 0, 0, 12, 4, 8}}, {'-', {0, 0, 0, 14, 0, 0, 0}}, {'+', {0, 4, 4, 31, 4, 4, 0}}, {':', {0, 12, 12, 0, 12, 12, 0}}, {'/', {1, 1, 2, 4, 8, 16, 16}},
    {'(', {2, 4, 8, 8, 8, 4, 2}}, {')', {8, 4, 2, 2, 2, 4, 8}}, {'%', {24, 25, 2, 4, 8, 19, 3}}, {'_', {0, 0, 0, 0, 0, 0, 31}}, {'=', {0, 0, 31, 0, 31, 0, 0}}, {'\'', {4, 4, 8, 0, 0, 0, 0}}, {'>', {8, 4, 2, 1, 2, 4, 8}}, {'#', {10, 10, 31, 10, 31, 10, 10}}};

static void write(Picture& q, int x, int y, const string& s, int size, u8 ink) {
    for (char c : s) {
        auto g = glyphs.find(char(toupper(c)));
        if (g != glyphs.end())
            for (int r = 0; r < 7; r++)
                for (int k = 0; k < 5; k++)
                    if (g->second[r] >> (4 - k) & 1)
                        for (int a = 0; a < size; a++)
                            for (int b = 0; b < size; b++) {
                                int px = x + k * size + a, py = y + r * size + b;
                                if (px >= 0 && py >= 0 && px < q.w && py < q.h) memset(q.at(px, py), ink, 3);
                            }
        x += 6 * size;
    }
}

struct Bits {
    vector<u8> out;
    u64 hold = 0;
    int n = 0;
    void put(u32 v, int count) {
        hold |= u64(v) << n, n += count;
        while (n >= 8) out.push_back(u8(hold)), hold >>= 8, n -= 8;
    }
    void end() {
        if (n) out.push_back(u8(hold));
        hold = 0, n = 0;
    }
};

static vector<u8> lengths(const vector<u32>& freq, int limit) {
    int n = int(freq.size());
    vector<u8> size(n, 0);
    vector<u32> f = freq;
    for (;;) {
        struct Q {
            u64 w;
            int l, r;
        };
        vector<Q> q;
        vector<std::pair<u64, int>> heap;
        for (int i = 0; i < n; i++)
            if (f[i]) q.push_back({f[i], -1, i}), heap.push_back({f[i], int(q.size()) - 1});
        if (heap.empty()) return size;
        if (heap.size() == 1) {
            size[q[0].r] = 1;
            return size;
        }
        auto later = [](auto& a, auto& b) { return a > b; };
        std::make_heap(heap.begin(), heap.end(), later);
        while (heap.size() > 1) {
            std::pop_heap(heap.begin(), heap.end(), later);
            auto a = heap.back();
            heap.pop_back();
            std::pop_heap(heap.begin(), heap.end(), later);
            auto b = heap.back();
            heap.pop_back();
            q.push_back({a.first + b.first, a.second, b.second});
            heap.push_back({a.first + b.first, int(q.size()) - 1});
            std::push_heap(heap.begin(), heap.end(), later);
        }
        int most = 0;
        vector<std::pair<int, int>> walk{{heap[0].second, 0}};
        while (!walk.empty()) {
            auto [i, d] = walk.back();
            walk.pop_back();
            if (q[i].l < 0)
                size[q[i].r] = u8(std::min(d, 255)), most = std::max(most, d);
            else
                walk.push_back({q[i].l, d + 1}), walk.push_back({q[i].r, d + 1});
        }
        if (most <= limit) return size;
        for (auto& v : f)
            if (v) v = (v >> 2) + 1;
    }
}

static vector<u32> codes(const vector<u8>& size) {
    vector<u32> count(16, 0), next(16, 0), out(size.size(), 0);
    for (u8 s : size) count[s]++;
    count[0] = 0;
    u32 c = 0;
    for (int i = 1; i < 16; i++) c = (c + count[i - 1]) << 1, next[i] = c;
    for (size_t i = 0; i < size.size(); i++)
        if (size[i]) {
            u32 v = next[size[i]]++, r = 0;
            for (int k = 0; k < size[i]; k++) r |= (v >> k & 1) << (size[i] - 1 - k);
            out[i] = r;
        }
    return out;
}

static vector<u8> squeeze(const vector<u8>& in) {
    static const int lb[] = {3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258};
    static const int le[] = {0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0};
    static const int db[] = {1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577};
    static const int de[] = {0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13};
    Bits o;
    o.put(0x78, 8), o.put(0x01, 8);
    vector<int> last(1 << 16, -1);
    size_t at = 0;
    const size_t block = 1 << 18;
    do {
        size_t end = std::min(in.size(), at + block);
        bool final = end == in.size();
        struct Item {
            u16 len, value;
        };
        vector<Item> items;
        vector<u32> lf(286, 0), df(30, 0);
        while (at < end) {
            size_t n = 0, d = 0;
            if (at + 3 < in.size()) {
                u32 key = (u32(in[at]) | u32(in[at + 1]) << 8 | u32(in[at + 2]) << 16) * 2654435761u >> 16;
                int k = last[key];
                last[key] = int(at);
                if (k >= 0 && at - size_t(k) <= 32768) {
                    size_t most = std::min<size_t>(258, end - at);
                    while (n < most && in[size_t(k) + n] == in[at + n]) n++;
                    d = at - size_t(k);
                }
            }
            if (n >= 4) {
                int a = int(std::upper_bound(lb, lb + 29, int(n)) - lb) - 1, b = int(std::upper_bound(db, db + 30, int(d)) - db) - 1;
                lf[size_t(257 + a)]++, df[size_t(b)]++;
                items.push_back({u16(n), u16(d - 1)});
                at += n;
            } else
                lf[in[at]]++, items.push_back({0, in[at++]});
        }
        lf[256] = 1;
        if (std::accumulate(df.begin(), df.end(), 0u) == 0) df[0] = 1;
        auto ls = lengths(lf, 15), ds = lengths(df, 15);
        auto lc = codes(ls), dc = codes(ds);
        o.put(final, 1), o.put(2, 2), o.put(286 - 257, 5), o.put(30 - 1, 5), o.put(19 - 4, 4);
        static const int order[] = {16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15};
        vector<u32> cf(19, 0);
        for (u8 s : ls) cf[s]++;
        for (u8 s : ds) cf[s]++;
        auto cs = lengths(cf, 7);
        auto cc = codes(cs);
        for (int k : order) o.put(cs[size_t(k)], 3);
        for (u8 s : ls) o.put(cc[s], cs[s]);
        for (u8 s : ds) o.put(cc[s], cs[s]);
        for (auto& i : items) {
            if (!i.len)
                o.put(lc[i.value], ls[i.value]);
            else {
                int n = i.len, d = i.value + 1;
                int a = int(std::upper_bound(lb, lb + 29, n) - lb) - 1, b = int(std::upper_bound(db, db + 30, d) - db) - 1;
                o.put(lc[size_t(257 + a)], ls[size_t(257 + a)]), o.put(u32(n - lb[a]), le[a]);
                o.put(dc[size_t(b)], ds[size_t(b)]), o.put(u32(d - db[b]), de[b]);
            }
        }
        o.put(lc[256], ls[256]);
    } while (at < in.size());
    o.end();
    u32 a = 1, b = 0;
    for (u8 v : in) a = (a + v) % 65521, b = (b + a) % 65521;
    for (u32 v : {b >> 8, b & 255, a >> 8, a & 255}) o.out.push_back(u8(v));
    return o.out;
}

static void save(const Picture& q, const string& path) {
    bool grey = true;
    for (size_t i = 0; i < q.c.size() && grey; i += 3) grey = q.c[i] == q.c[i + 1] && q.c[i] == q.c[i + 2];
    int deep = grey ? 1 : 3;
    size_t row = size_t(q.w) * deep;
    vector<u8> flat(row * q.h), raw;
    for (size_t i = 0; i < size_t(q.w) * q.h; i++)
        for (int k = 0; k < deep; k++) flat[i * deep + k] = q.c[i * 3 + k];
    raw.reserve((row + 1) * q.h);
    vector<u8> line[5];
    for (auto& l : line) l.resize(row);
    for (int y = 0; y < q.h; y++) {
        const u8* c = &flat[row * y];
        const u8* up = y ? c - row : nullptr;
        u64 cost[5] = {};
        for (size_t i = 0; i < row; i++) {
            int a = i >= size_t(deep) ? c[i - deep] : 0, b = up ? up[i] : 0, d = up && i >= size_t(deep) ? up[i - deep] : 0;
            int e = a + b - d, pa = std::abs(e - a), pb = std::abs(e - b), pc = std::abs(e - d);
            int guess[5] = {0, a, b, (a + b) / 2, pa <= pb && pa <= pc ? a : pb <= pc ? b : d};
            for (int k = 0; k < 5; k++) line[k][i] = u8(c[i] - guess[k]), cost[k] += u64(std::abs(int8_t(line[k][i])));
        }
        int best = int(std::min_element(cost, cost + 5) - cost);
        raw.push_back(u8(best));
        raw.insert(raw.end(), line[best].begin(), line[best].end());
    }
    vector<u8> body = squeeze(raw);
    static u32 table[256];
    if (!table[1])
        for (u32 i = 0; i < 256; i++) {
            u32 c = i;
            for (int k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
            table[i] = c;
        }
    FILE* f = fopen(path.c_str(), "wb");
    if (!f) die("cannot write " + path);
    auto big = [](u32 v) { return std::array<u8, 4>{u8(v >> 24), u8(v >> 16), u8(v >> 8), u8(v)}; };
    auto chunk = [&](const char* kind, const vector<u8>& d) {
        u32 c = ~0u;
        for (int i = 0; i < 4; i++) c = table[(c ^ u8(kind[i])) & 255] ^ (c >> 8);
        for (u8 v : d) c = table[(c ^ v) & 255] ^ (c >> 8);
        auto n = big(u32(d.size())), e = big(~c);
        fwrite(n.data(), 1, 4, f), fwrite(kind, 1, 4, f), fwrite(d.data(), 1, d.size(), f), fwrite(e.data(), 1, 4, f);
    };
    fwrite("\x89PNG\r\n\x1a\n", 1, 8, f);
    vector<u8> head;
    for (u8 v : big(u32(q.w))) head.push_back(v);
    for (u8 v : big(u32(q.h))) head.push_back(v);
    head.insert(head.end(), {8, u8(grey ? 0 : 2), 0, 0, 0});
    chunk("IHDR", head), chunk("IDAT", body), chunk("IEND", {});
    if (fclose(f)) die("cannot write " + path);
}

static inline u32 mix(u32 a) {
    a ^= a >> 16, a *= 0x7feb352du, a ^= a >> 15, a *= 0x846ca68bu, a ^= a >> 16;
    return a;
}
static inline float part1(float v) { return v - std::floor(v); }

struct Dice {
    u64 s;
    explicit Dice(u64 seed) : s(seed * 0x9E3779B97F4A7C15ull + 0x1234567) {}
    float next() {
        s += 0x9E3779B97F4A7C15ull;
        u64 z = s;
        z = (z ^ z >> 30) * 0xBF58476D1CE4E5B9ull, z = (z ^ z >> 27) * 0x94D049BB133111EBull, z ^= z >> 31;
        return float(z >> 40) / 16777216.0f;
    }
    float in(float a, float b) { return a + (b - a) * next(); }
};

static Tree makeMan(V at, float face) {
    Mesh m;
    auto limb = [&](V a, V b, float ra, float rb) {
        V w = unit(b - a), u = unit(cross(w, std::abs(w.y) < 0.9f ? V{0, 1, 0} : V{1, 0, 0})), v = cross(w, u);
        const int n = 14, caps = 4;
        u32 base = u32(m.p.size());
        int rows = 0;
        auto ring = [&](V c, float r) {
            for (int i = 0; i < n; i++) {
                float k = float(i) * 6.2831853f / n;
                m.p.push_back(c + u * (std::cos(k) * r) + v * (std::sin(k) * r));
            }
            rows++;
        };
        for (int i = 0; i <= caps; i++) {
            float k = float(i) / caps * 1.5707963f;
            ring(a - w * (ra * std::cos(k)), std::max(0.0005f, ra * std::sin(k)));
        }
        for (int i = 0; i <= caps; i++) {
            float k = float(i) / caps * 1.5707963f;
            ring(b + w * (rb * std::sin(k)), std::max(0.0005f, rb * std::cos(k)));
        }
        for (int r = 0; r + 1 < rows; r++)
            for (int i = 0; i < n; i++) {
                u32 a0 = base + u32(r * n + i), a1 = base + u32(r * n + (i + 1) % n), b0 = a0 + n, b1 = a1 + n;
                m.t.insert(m.t.end(), {a0, a1, b1, a0, b1, b0});
            }
    };
    for (float s : {-1.0f, 1.0f}) {
        limb({s * 0.11f, 0.07f, 0.02f}, {s * 0.10f, 0.50f, 0}, 0.055f, 0.065f);
        limb({s * 0.10f, 0.50f, 0}, {s * 0.09f, 0.92f, 0}, 0.068f, 0.095f);
        limb({s * 0.11f, 0.045f, -0.02f}, {s * 0.13f, 0.045f, 0.17f}, 0.045f, 0.04f);
        limb({s * 0.20f, 1.44f, 0}, {s * 0.27f, 1.14f, -0.02f}, 0.055f, 0.045f);
        limb({s * 0.27f, 1.14f, -0.02f}, {s * 0.27f, 0.86f, 0.06f}, 0.042f, 0.034f);
        limb({s * 0.05f, 1.42f, 0}, {s * 0.17f, 1.44f, 0}, 0.075f, 0.065f);
        limb({s * 0.06f, 1.00f, 0}, {s * 0.08f, 1.36f, 0}, 0.115f, 0.13f);
    }
    limb({0, 0.95f, 0}, {0, 1.38f, 0}, 0.13f, 0.12f);
    limb({0, 1.46f, 0}, {0, 1.58f, 0.01f}, 0.06f, 0.055f);
    limb({0, 1.64f, 0.02f}, {0, 1.70f, 0.01f}, 0.088f, 0.10f);
    float c = std::cos(face), s = std::sin(face);
    for (V& p : m.p) p = V{p.x * c + p.z * s, p.y, -p.x * s + p.z * c} + at;
    m.parts.push_back(part("man", "man", "man"));
    m.owner.assign(m.faces(), 0);
    return plant(std::move(m), 0, "");
}

struct Scene {
    Tree world;
    std::unique_ptr<Tree> man;
    vector<Plane> cuts;

    bool clip(Ray& r) const {
        for (auto& c : cuts) {
            float a = dot(c.n, r.o) - c.d, b = dot(c.n, r.d);
            if (std::abs(b) < 1e-9f) {
                if (a > 0) return false;
                continue;
            }
            float t = -a / b;
            if (b < 0)
                r.t0 = std::max(r.t0, t);
            else
                r.t1 = std::min(r.t1, t);
        }
        return r.t0 < r.t1;
    }
    bool nearest(Ray r, Hit& h, bool& man_) const {
        man_ = false;
        if (!clip(r)) return false;
        bool a = world.trace<false>(r, h);
        if (man && man->trace<false>(r, h)) return man_ = true;
        return a;
    }
    bool blocked(Ray r) const {
        if (!clip(r)) return false;
        Hit h;
        if (man && man->trace<true>(r, h)) return true;
        return world.trace<true>(r, h);
    }
    bool solid(V p) const {
        Hit h;
        Ray r{p, {0.0131f, 1, 0.0173f}, 1e-4f, 1e30f};
        return world.trace<false>(r, h) && h.back;
    }
};

static bool floorAt(const Tree& t, float x, float y, float z, float& out) {
    for (float top : {y + 2.5f, t.h.box.b.y + 10}) {
        if (!std::isfinite(top)) continue;
        Hit h;
        if (t.trace<false>({{x, top, z}, {0, -1, 0}}, h) && !h.back) {
            out = top - h.t;
            return true;
        }
    }
    return false;
}

static void settle(const Tree& t, View& v) {
    if (v.kind == "stand") {
        float y;
        if (floorAt(t, v.eye.x, v.eye.y, v.eye.z, y))
            v.eye.y = y + 1.65f;
        else
            v.eye.y = std::isfinite(v.eye.y) ? v.eye.y + 1.65f : t.h.box.b.y + 2;
        v.kind = "set-stand";
    }
    if (!std::isfinite(v.look.y)) v.look.y = v.eye.y;
    if (!std::isfinite(v.eye.y)) v.eye.y = t.h.box.b.y + 20;
    if (v.kind == "cut" && v.cuts.empty()) {
        V n = unit(v.eye - v.look);
        if (std::abs(n.y) < 0.75f) n = unit({n.x, 0, n.z});
        v.cuts.push_back({n, dot(n, v.look)});
    }
}

struct Lens {
    V eye, corner, dx, dy, look;
    float wide = 0;
    int w, h;
    float focal;
    Lens(const View& v, int w, int h, float zoom = 0) : eye(v.eye), wide(v.wide), w(w), h(h) {
        look = unit(v.look - v.eye);
        V up = std::abs(look.y) > 0.9995f ? V{0, 0, -1} : V{0, 1, 0};
        V right = unit(cross(look, up));
        up = cross(right, look);
        float tall = 2 * std::tan((zoom > 0 ? zoom : v.lens) * 0.5f * 0.01745329f);
        if (wide > 0) tall = wide * h / w;
        focal = h / tall;
        dx = right * (tall / h), dy = up * (-tall / h);
        corner = (wide > 0 ? V{} : look) - dx * (w * 0.5f) - dy * (h * 0.5f);
    }
    Ray at(float x, float y) const {
        V q = corner + dx * x + dy * y;
        if (wide > 0) return {eye + q, look, 0, 1e30f};
        return {eye, q, 0, 1e30f};
    }
    bool where(V p, float& x, float& y) const {
        V q = p - eye;
        V ux = unit(dx), uy = unit(dy);
        float d = dot(q, look);
        if (wide <= 0) {
            if (d <= 0.01f) return false;
            q = q * (1 / d);
        }
        x = dot(q, ux) * focal + w * 0.5f, y = dot(q, uy) * focal + h * 0.5f;
        return true;
    }
    float pixel(float t) const { return wide > 0 ? len(dx) : len(dx) * t; }
};

static bool placeMan(const Tree& t, const View& v, const Lens& lens, V& at, float& face) {
    V look = unit(V{lens.look.x, 0, lens.look.z}), right = unit(cross(look, {0, 1, 0}));
    float half = std::atan(lens.w * 0.5f / lens.focal);
    float ground = v.eye.y - 1.65f;
    for (float d : {6.0f, 5.0f, 8.0f, 4.0f, 10.0f, 13.0f, 3.2f, 17.0f, 24.0f})
        for (float s : {-0.62f, 0.62f, -0.45f, 0.45f, -0.78f, 0.78f, -0.3f, 0.3f}) {
            float a = s * half;
            V p = v.eye + (look * std::cos(a) + right * std::sin(a)) * d;
            float y;
            if (!floorAt(t, p.x, ground + d * 0.1f, p.z, y) || std::abs(y - ground) > 0.6f + d * 0.35f) continue;
            Hit h;
            if (!t.trace<false>({{p.x, y + 1, p.z}, {0, -1, 0}}, h) || std::abs(t.normal(h.tri).y) < 0.75f) continue;
            bool fine = true;
            for (int i = 0; i < 8 && fine; i++) {
                float k = float(i) * 0.785398f;
                Hit g;
                fine = !t.trace<true>({{p.x, y + 1.1f, p.z}, {std::cos(k), 0, std::sin(k)}, 0, 0.42f}, g);
            }
            for (float e : {0.35f, 1.0f, 1.75f}) {
                V q{p.x, y + e, p.z};
                Hit g;
                V dir = q - v.eye;
                fine = fine && !t.trace<true>({v.eye, dir, 0, 0.98f}, g);
                float sx, sy;
                fine = fine && lens.where(q, sx, sy) && sx > lens.w * 0.03f && sx < lens.w * 0.97f && sy > 0 && sy < lens.h * 0.99f;
            }
            if (!fine) continue;
            at = {p.x, y - 0.02f, p.z};
            face = std::atan2(v.eye.x - p.x, v.eye.z - p.z) + (s < 0 ? 0.5f : -0.5f);
            return true;
        }
    return false;
}

struct Film {
    int w, h;
    vector<float> sun, sky, cover, inverse, line, flat;
    vector<V> n, p;
    vector<u16> owner;
    Film(int w, int h) : w(w), h(h) {
        size_t c = size_t(w) * h;
        sun.assign(c, 0), sky.assign(c, 0), cover.assign(c, 0), inverse.assign(c, 0), line.assign(c, 0), flat.assign(c, 0), n.assign(c, {}), p.assign(c, {}), owner.assign(c, 0xFFFF);
    }
};

static V sunOf(const View& v, const Style& s) {
    V look = v.look - v.eye;
    float heading = std::hypot(look.x, look.z) > 1e-3f * len(look) ? std::atan2(look.x, -look.z) : 0;
    float side = v.sunSide != 0 ? v.sunSide : s.side;
    float a = std::isfinite(s.bearing) ? s.bearing * 0.01745329f : heading + side * 1.95f;
    float e = s.rise * 0.01745329f;
    return {std::sin(a) * std::cos(e), std::sin(e), -std::cos(a) * std::cos(e)};
}

static Picture render(const Tree& tree, View v, const Style& s, string* note = nullptr) {
    Scene scene;
    scene.world = tree;
    settle(tree, v);
    scene.cuts = v.cuts;
    const int w = s.w, h = s.h;
    Lens lens(v, w, h, s.lens);
    int wantMan = v.man >= 0 ? v.man : s.man;
    if (wantMan != 0 && (v.kind == "set-stand" || v.manSet || wantMan == 1)) {
        V at;
        float face = 0;
        bool ok = false;
        if (v.manSet) {
            float y;
            ok = floorAt(tree, v.manAt.x, v.manAt.y, v.manAt.z, y);
            at = {v.manAt.x, y - 0.02f, v.manAt.z};
            face = std::atan2(v.eye.x - at.x, v.eye.z - at.z) + 0.5f;
        } else
            ok = placeMan(tree, v, lens, at, face);
        if (ok) scene.man = std::make_unique<Tree>(makeMan(at, face));
    }
    const V sun = sunOf(v, s), sunU = unit(cross(sun, {0, 1, 0})), sunV = cross(sun, sunU);
    const bool wire = s.mode == "wire", parts = s.mode == "parts", both = s.mode == "both";
    const bool lit = !wire;
    const bool lines = wire || both;
    const int spp = std::max(1, wire ? s.spp : s.spp), skies = lit ? s.sky : 0;
    const int quick = lines ? spp : std::max(2, spp / 3);
    Film film(w, h);
    spread(size_t(h), 8, [&](size_t from, size_t to, int) {
        for (size_t y = from; y < to; y++)
            for (int x = 0; x < w; x++) {
                size_t i = y * w + x;
                u32 seed = mix(u32(x) + mix(u32(y) + 0x51ed27u));
                float j1 = float(seed & 0xffff) / 65536, j2 = float(seed >> 16) / 65536;
                u32 seed2 = mix(seed);
                float k1 = float(seed2 & 0xffff) / 65536, k2 = float(seed2 >> 16) / 65536;
                float sumSun = 0, sumSky = 0, cover = 0, inverse = 0, ink = 0, flat = 0;
                V sumN, sumP;
                int done = 0;
                V firstN;
                float firstT = 0, sunSpan[2] = {2, -1};
                bool steady = true;
                for (int a = 0; a < spp; a++) {
                    if (a == quick && steady && (cover == 0 || cover == a) && sunSpan[1] - sunSpan[0] < 0.08f) break;
                    done++;
                    float px = x + part1(j1 + float(a + 1) * 0.7548776662f), py = y + part1(j2 + float(a + 1) * 0.5698402910f);
                    Ray r = lens.at(px, py);
                    float cutAt = 0;
                    bool capped = false;
                    if (!scene.cuts.empty()) {
                        Ray q = r;
                        if (!scene.clip(q)) continue;
                        cutAt = q.t0;
                        if (cutAt > 0) capped = scene.solid(r.o + r.d * (cutAt + 1e-4f));
                    }
                    Hit hit;
                    bool man = false;
                    V n, g, p, bowed; float bow = -1;
                    float gain = 1;
                    if (capped) {
                        hit.t = cutAt;
                        p = r.o + r.d * cutAt;
                        n = g = scene.cuts[0].n;
                        for (auto& c : scene.cuts)
                            if (std::abs(dot(c.n, p) - c.d) < 1e-3f * (1 + cutAt)) n = g = c.n;
                        flat += 1;
                    } else {
                        if (!scene.nearest(r, hit, man)) continue;
                        const Tree& t = man ? *scene.man : tree;
                        p = r.o + r.d * hit.t;
                        const u32* q = t.t + size_t(hit.tri) * 3;
                        g = t.normal(hit.tri);
                        n = g;
                        if (!s.facets) {
                            float b[3] = {1 - hit.u - hit.v, hit.u, hit.v};
                            V sum;
                            for (int k = 0; k < 3; k++) sum = sum + loose(t.soft + (size_t(hit.tri) * 3 + size_t(k)) * 2) * b[k];
                            n = unit(sum);
                            if (!hit.back) {
                                float most = 0;
                                for (int k = 0; k < 3; k++) {
                                    V m = loose(t.soft + (size_t(hit.tri) * 3 + size_t(k)) * 2);
                                    float under = std::min(0.0f, dot(p - t.p[q[k]], m));
                                    bowed = bowed - m * (under * b[k]), most = std::max(most, -under);
                                }
                                bow = 1, bowed = bowed + n * (0.002f + most * 0.5f);
                            }
                        }
                        if (hit.back) n = -n, g = -g;
                        if (man) gain = 0.62f;
                        if (lines && !man) {
                            float distance = hit.t * (lens.wide > 0 ? 1 : 1);
                            float clear = 1;
                            float fade = 0.42f + 0.58f / (1 + distance / 120);
                            for (int k = 0; k < 3; k++) {
                                V a0 = t.p[q[k]], a1 = t.p[q[(k + 1) % 3]];
                                float f, gx, gy;
                                if (lens.wide > 0) {
                                    V c = cross(a1 - a0, r.d);
                                    f = dot(c, r.o - a0), gx = dot(c, lens.dx), gy = dot(c, lens.dy);
                                } else {
                                    V c = cross(a0 - r.o, a1 - r.o);
                                    f = dot(c, r.d), gx = dot(c, lens.dx), gy = dot(c, lens.dy);
                                }
                                float grade = std::sqrt(gx * gx + gy * gy);
                                float d = grade > 0 ? std::abs(f) / grade : 1e3f;
                                float bary = k == 0 ? hit.v : k == 1 ? 1 - hit.u - hit.v : hit.u;
                                float tall = d / std::max(bary, 1e-4f);
                                u8 c = t.crease[size_t(hit.tri) * 3 + k];
                                float turn = c == 255 ? 90 : (c - 1) * 180.0f / 253;
                                float edge = c == 255 ? 1 : ramp(24, 55, turn);
                                float half = 0.32f + 0.30f * edge * clamp(tall / 14, 0, 1);
                                float strong = (c == 0 ? 0.30f : 0.62f + 0.38f * edge) * clamp(tall / (7.5f - 2.5f * edge), 0.035f, 1) * fade;
                                clear *= 1 - strong * clamp(half + 0.5f - d, 0, 1);
                            }
                            ink += 1 - clear;
                        } else if (lines)
                            ink += 0.45f;
                        if (a == 0) film.owner[i] = man ? 0xFFFE : t.owner[hit.tri];
                    }
                    if (dot(g, r.d) > 0) g = -g;
                    if (dot(n, r.d) > 0) n = unit(n - r.d * (dot(n, r.d) / dot(r.d, r.d) * 1.01f));
                    if (cover == 0)
                        firstN = n, firstT = hit.t;
                    else
                        steady = steady && dot(firstN, n) > 0.985f && std::abs(hit.t - firstT) < 0.03f * firstT;
                    cover += 1, inverse += 1 / std::max(hit.t, 1e-4f);
                    sumN = sumN + n, sumP = sumP + p;
                    if (!lit) continue;
                    float lift = 2e-4f + 3e-6f * (std::abs(p.x) + std::abs(p.y) + std::abs(p.z)) + lens.pixel(hit.t) * 0.02f;
                    V o = p + g * lift, os = o;
                    float c = dot(n, sun), got = 0;
                    if (bow >= 0) os = p + n * lift + bowed;
                    if (c > 0 && (bow > 0 || dot(g, sun) > 0)) {
                        float r1 = part1(k1 + float(a) * 0.7548776662f), r2 = part1(k2 + float(a) * 0.5698402910f) * 6.2831853f;
                        float e = std::sqrt(r1) * 0.006f;
                        V d = unit(sun + sunU * (e * std::cos(r2)) + sunV * (e * std::sin(r2)));
                        if (!scene.blocked({bow > 0 ? os : o, d, 0, 1e30f})) got = c * gain;
                    }
                    sumSun += got, sunSpan[0] = std::min(sunSpan[0], got), sunSpan[1] = std::max(sunSpan[1], got);
                    V tu = unit(cross(std::abs(n.y) < 0.95f ? V{0, 1, 0} : V{1, 0, 0}, n)), tv = cross(n, tu);
                    float gather = 0;
                    for (int b = 0; b < skies; b++) {
                        int k = a * skies + b;
                        float r1 = part1(k2 + float(k) * 0.7548776662f), r2 = part1(j1 + float(k) * 0.5698402910f) * 6.2831853f;
                        float e = std::sqrt(r1), z = std::sqrt(std::max(0.0f, 1 - r1));
                        V d = tu * (e * std::cos(r2)) + tv * (e * std::sin(r2)) + n * z;
                        if (dot(d, g) <= 0) d = d - g * (2 * dot(d, g));
                        Hit far;
                        bool m2;
                        if (scene.nearest({o, d, 0, 1e30f}, far, m2))
                            gather += 0.34f * far.t / (far.t + 1.6f);
                        else
                            gather += d.y > 0 ? 0.62f + 0.55f * d.y : 0.30f;
                    }
                    if (skies) sumSky += gather / skies * gain;
                }
                if (cover > 0) {
                    float q = 1 / cover;
                    film.sun[i] = sumSun * q, film.sky[i] = sumSky * q, film.inverse[i] = inverse * q, film.n[i] = unit(sumN), film.p[i] = sumP * q;
                    film.line[i] = ink * q, film.flat[i] = flat * q;
                }
                film.cover[i] = cover / float(std::max(done, 1));
            }
    });
    if (lit)
        for (int step : {1, 2, 4}) {
            vector<float> out(film.sky.size());
            spread(size_t(h), 16, [&](size_t from, size_t to, int) {
                for (int y = int(from); y < int(to); y++)
                    for (int x = 0; x < w; x++) {
                        size_t i = size_t(y) * w + x;
                        if (film.cover[i] <= 0) continue;
                        V n = film.n[i], p = film.p[i];
                        float size = lens.pixel(1 / std::max(film.inverse[i], 1e-9f)) * step * 0.7f + 1e-4f;
                        float sum = film.sky[i] * 2, weight = 2;
                        for (int b = -1; b <= 1; b++)
                            for (int a = -1; a <= 1; a++) {
                                if (!a && !b) continue;
                                int u = x + a * step, t = y + b * step;
                                if (u < 0 || t < 0 || u >= w || t >= h) continue;
                                size_t j = size_t(t) * w + u;
                                if (film.cover[j] <= 0) continue;
                                float k = std::max(0.0f, dot(n, film.n[j]));
                                k *= k, k *= k, k *= k, k *= k, k *= k;
                                V away = film.p[j] - p;
                                float off = std::abs(dot(n, away)) / size, gap = len(away) / (size * 6);
                                k *= std::exp(-off * off - gap * gap) * (a && b ? 0.75f : 1.0f);
                                sum += film.sky[j] * k, weight += k;
                            }
                        out[i] = sum / weight;
                    }
            });
            film.sky.swap(out);
        }
    float expose = 1;
    if (lit) {
        double sum = 0, n = 0;
        for (size_t i = 0; i < film.sun.size(); i += 7)
            if (film.cover[i] > 0) sum += std::log(0.01 + film.sun[i] * 1.25 + film.sky[i] * 0.42), n++;
        if (n > 0) expose = clamp(0.50f / float(std::exp(sum / n)), 0.62f, 4.5f);
    }
    auto tone = [](float l) {
        l = 1 - std::exp(-l * 1.18f);
        return 255 * std::pow(clamp(l, 0, 1), 1 / 2.2f);
    };
    static const u8 paint[][3] = {{230, 159, 0}, {86, 180, 233}, {0, 158, 115}, {240, 228, 66}, {0, 114, 178}, {213, 94, 0}, {204, 121, 167}, {150, 150, 150}, {120, 94, 240}, {170, 220, 120}, {255, 176, 160}, {100, 60, 30}};
    Picture out(w, h);
    std::map<u16, size_t> seen;
    std::map<u16, string> title;
    for (int y = 0; y < h; y++)
        for (int x = 0; x < w; x++) {
            size_t i = size_t(y) * w + x;
            float back = wire ? 252 : 236;
            float value = back;
            float c = film.cover[i];
            if (c > 0) {
                float body;
                if (wire)
                    body = 252 - 62 * film.flat[i];
                else
                    body = tone((film.sun[i] * 1.25f + film.sky[i] * 0.42f) * expose * 0.74f * (1 - 0.35f * film.flat[i]));
                value = back * (1 - c) + body * c;
                if (lines) value *= 1 - film.line[i] * c * (both ? 0.75f : 0.93f);
            }
            if (lines && x > 0 && y > 0 && x + 1 < w && y + 1 < h) {
                auto z = [&](size_t j) { return film.cover[j] > 0.5f ? film.inverse[j] : 0.0f; };
                float m = z(i), bend = std::max(std::abs(z(i - 1) + z(i + 1) - 2 * m), std::abs(z(i - size_t(w)) + z(i + size_t(w)) - 2 * m));
                float most = std::max({m, z(i - 1), z(i + 1), z(i - size_t(w)), z(i + size_t(w))});
                if (most > 0) value *= 1 - 0.62f * ramp(0.035f, 0.16f, bend / most);
            }
            u8* o = out.at(x, y);
            u8 g = u8(clamp(value + 0.5f, 0, 255));
            o[0] = o[1] = o[2] = g;
            if (parts && film.owner[i] < 0xFFFE) {
                u16 group = u16(tree.parts[film.owner[i]].color);
                if (!seen.count(group)) title[group] = tree.parts[film.owner[i]].part;
                seen[group]++;
                const u8* q = paint[group % 12];
                for (int k = 0; k < 3; k++) o[k] = u8(clamp(g / 170.0f * (q[k] * 0.75f + 40), 0, 255));
            }
        }
    if (parts) {
        vector<std::pair<size_t, u16>> top;
        for (auto& [k, n] : seen) top.push_back({n, k});
        std::sort(top.rbegin(), top.rend());
        int size = std::max(1, h / 500), y = 10 * size;
        for (size_t k = 0; k < top.size() && k < 24; k++, y += 10 * size) {
            const u8* q = paint[top[k].second % 12];
            for (int b = 0; b < 7 * size; b++)
                for (int a = 0; a < 12 * size; a++) memcpy(out.at(10 * size + a, y + b), q, 3);
            write(out, 26 * size, y, title[top[k].second], size, 0);
        }
    }
    if (note) {
        char b[200];
        snprintf(b, sizeof b, "%s  %.0f,%.1f,%.0f > %.0f,%.0f  %.0f deg  %s", v.name.c_str(), v.eye.x, v.eye.y, v.eye.z, v.look.x, v.look.z, s.lens > 0 ? s.lens : v.lens, (v.sunSide != 0 ? v.sunSide : s.side) < 0 ? "sun left" : "sun right");
        *note = b;
    }
    return out;
}

struct Look {
    float sky = 0, hole = 0, back = 0, near = 0, middle = 0, far = 0, steep = 0;
};

static Look probe(const Tree& t, const View& v, int w = 48, int h = 30, float edge = 0) {
    Look q;
    Lens lens(v, w, h);
    vector<float> d;
    Box box = t.h.box;
    for (int y = 0; y < h; y++)
        for (int x = 0; x < w; x++) {
            Ray r = lens.at(x + 0.5f, y + 0.5f);
            float scale = len(r.d);
            Hit hit;
            if (!t.trace<false>(r, hit)) {
                (r.d.y >= 0 ? q.sky : q.hole) += 1;
                continue;
            }
            if (hit.back) q.back += 1;
            V p = r.o + r.d * hit.t;
            if (edge > 0 && (p.x < box.a.x + edge || p.z < box.a.z + edge || p.x > box.b.x - edge || p.z > box.b.z - edge)) q.hole += 0.5f;
            d.push_back(hit.t * scale);
            if (std::abs(t.normal(hit.tri).y) < 0.5f) q.steep += 1;
        }
    float n = float(w * h);
    q.sky /= n, q.hole /= n, q.back /= n, q.steep /= std::max<float>(1, float(d.size()));
    if (!d.empty()) {
        std::sort(d.begin(), d.end());
        q.near = d[d.size() / 50], q.middle = d[d.size() / 2], q.far = d[d.size() * 95 / 100];
    }
    return q;
}

struct Area {
    float x, z, r, weight;
};
struct Views {
    vector<View> list;
    vector<Area> areas;
};

static float number(const string& s) {
    if (s == "-") return NAN;
    char* e;
    float v = strtof(s.c_str(), &e);
    if (e == s.c_str() || *e) die("not a number: " + s);
    return v;
}
static vector<float> numbers(const string& s) {
    vector<float> out;
    std::istringstream q(s);
    string w;
    while (std::getline(q, w, ',')) out.push_back(number(w));
    return out;
}

static View readView(const string& line) {
    std::istringstream q(line);
    View v;
    string a[7];
    q >> v.name >> v.kind;
    for (auto& s : a) q >> s;
    if (!q) die("bad view: " + line);
    if (v.kind != "stand" && v.kind != "fly" && v.kind != "cut") die("view kind must be stand, fly or cut: " + line);
    v.eye = {number(a[0]), number(a[1]), number(a[2])};
    v.look = {number(a[3]), number(a[4]), number(a[5])};
    v.lens = number(a[6]);
    string w;
    while (q >> w) {
        size_t e = w.find('=');
        if (e == string::npos) die("bad view option: " + w);
        string k = w.substr(0, e), t = w.substr(e + 1);
        if (k == "sun")
            v.sunSide = t == "left" ? -1 : 1;
        else if (k == "wide")
            v.wide = number(t);
        else if (k == "man") {
            if (t == "no" || t == "yes")
                v.man = t == "yes";
            else {
                auto n = numbers(t);
                if (n.size() < 2) die("bad man: " + t);
                v.manSet = true, v.man = 1, v.manAt = n.size() > 2 ? V{n[0], n[1], n[2]} : V{n[0], NAN, n[1]};
            }
        } else if (k == "cut") {
            auto n = numbers(t);
            if (n.size() != 6) die("cut=px,py,pz,nx,ny,nz takes a point and the direction that is removed");
            V d = unit({n[3], n[4], n[5]});
            v.cuts.push_back({d, dot(d, V{n[0], n[1], n[2]})});
        } else
            die("bad view option: " + w);
    }
    return v;
}

static Views readViews(const string& path) {
    Views out;
    std::ifstream f(path);
    if (!f) die("cannot open " + path);
    string line;
    while (std::getline(f, line)) {
        std::istringstream q(line);
        string w;
        if (!(q >> w) || w[0] == '#') continue;
        if (w == "area") {
            Area a{0, 0, 50, 1};
            q >> a.x >> a.z >> a.r;
            float k;
            if (q >> k) a.weight = k;
            out.areas.push_back(a);
        } else
            out.list.push_back(readView(line));
    }
    return out;
}

static vector<View> chance(const Tree& t, vector<Area> areas, u64 seed, int count, const string& only, float want) {
    vector<View> out;
    Box box = t.h.box;
    if (areas.empty()) areas.push_back({box.mid().x, box.mid().z, 0.32f * std::min(box.size().x, box.size().z), 1});
    float total = 0;
    for (auto& a : areas) total += a.weight;
    Dice dice(seed);
    static const char* kinds[] = {"ground", "near", "ground", "high", "ground", "near", "ground", "far"};
    for (int i = 0; i < count; i++) {
        string kind = only.empty() ? kinds[(i + int(seed % 8)) % 8] : only;
        bool done = false;
        View v;
        for (int tries = 0; tries < 4000 && !done; tries++) {
            float pick = dice.next() * total;
            size_t k = 0;
            while (k + 1 < areas.size() && pick > areas[k].weight) pick -= areas[k++].weight;
            Area a = areas[k];
            float turn = dice.in(0, 6.2831853f), away = a.r * std::sqrt(dice.next());
            float x = a.x + std::cos(turn) * away, z = a.z + std::sin(turn) * away;
            v = View();
            v.lens = std::floor(dice.in(24, 48.99f));
            Hit h;
            if (!t.trace<false>({{x, box.b.y + 10, z}, {0, -1, 0}}, h) || h.back) continue;
            float ground = box.b.y + 10 - h.t;
            V up = t.normal(h.tri);
            float goal = want;
            if (kind == "ground") {
                if (up.y < 0.82f) continue;
                v.kind = "set-stand", v.eye = {x, ground + 1.65f, z};
                float heading = dice.in(0, 6.2831853f), pitch = dice.in(-0.12f, 0.20f);
                v.look = v.eye + V{std::cos(heading), pitch, std::sin(heading)} * 10;
            } else if (kind == "near") {
                float heading = dice.in(0, 6.2831853f), d = goal > 0 ? goal : dice.in(1.2f, 9);
                V from{x, ground + dice.in(0.5f, 6), z}, dir = unit({std::cos(heading), dice.in(-0.25f, 0.25f), std::sin(heading)});
                Hit g;
                if (!t.trace<false>({from, dir, 0, 60}, g) || g.back) continue;
                V n = t.normal(g.tri);
                if (std::abs(n.y) > 0.6f) continue;
                V p = from + dir * g.t;
                V side = unit(cross({0, 1, 0}, n));
                V eye = p + unit(n + side * dice.in(-0.9f, 0.9f) + V{0, dice.in(-0.2f, 0.35f), 0}) * d;
                Hit b;
                V see = p - eye;
                if (t.trace<true>({eye, see, 0, 0.97f}, b)) continue;
                v.kind = "fly", v.eye = eye, v.look = p;
            } else if (kind == "high") {
                float rise = dice.in(12, 45), d = goal > 0 ? goal : dice.in(35, 110), heading = dice.in(0, 6.2831853f);
                V p{x, ground, z};
                v.kind = "fly", v.look = p, v.eye = p + V{std::cos(heading) * d, rise * d / 60, std::sin(heading) * d};
            } else {
                float d = goal > 0 ? goal : dice.in(130, 260), heading = dice.in(0, 6.2831853f);
                V p{x, ground, z};
                v.kind = "fly", v.look = p, v.eye = p + V{std::cos(heading) * d, d * dice.in(0.10f, 0.55f), std::sin(heading) * d};
            }
            if (v.kind == "fly") {
                Hit g;
                if (t.trace<false>({v.eye, {0.01f, 1, 0.01f}}, g) && g.back) continue;
                if (kind != "near" && t.trace<true>({v.eye, {0, -1, 0}, 0, 3}, g)) continue;
            }
            Look q = probe(t, v, 48, 30, 2);
            if (q.hole > 0.004f || q.back > 0.004f || q.middle <= 0) continue;
            if (kind == "ground" && (q.sky > 0.55f || q.near < 1.0f || q.middle < 4 || (want > 0 && (q.middle < want * 0.7f || q.middle > want * 1.4f)))) continue;
            if (kind == "near" && (q.near < 0.35f || q.sky > 0.45f)) continue;
            if ((kind == "high" || kind == "far") && (q.sky > 0.45f || q.near < 6 || (want > 0 && (q.middle < want * 0.6f || q.middle > want * 1.6f)))) continue;
            v.sunSide = dice.next() < 0.5f ? -1 : 1;
            char name[80];
            snprintf(name, sizeof name, "random-%llu-%d-%s", (unsigned long long)seed, i + 1, kind.c_str());
            v.name = name;
            done = true;
        }
        if (done)
            out.push_back(v);
        else
            fprintf(stderr, "no %s view found for number %d\n", kind.c_str(), i + 1);
    }
    return out;
}

static void check(const Tree& t, bool cross_) {
    const size_t faces = t.h.faces, points = t.h.points;
    size_t parts = 0;
    vector<string> title;
    for (u32 i = 0; i < t.h.parts; i++) {
        parts = std::max<size_t>(parts, t.parts[i].color + 1);
        if (title.size() < parts) title.resize(parts);
        title[t.parts[i].color] = t.parts[i].part;
    }
    auto side = [&](size_t f) { return size_t(t.parts[t.owner[f]].color); };
    auto piece = [&](u16 o) { return string(t.parts[o].piece) + " " + t.parts[o].kind; };
    struct Tally {
        size_t faces = 0, open = 0, crowded = 0, flipped = 0, thin = 0;
        double area = 0, edge = 0;
        V first{NAN, 0, 0};
    };
    vector<Tally> sum(parts);
    vector<u32> root(points);
    std::iota(root.begin(), root.end(), 0u);
    std::function<u32(u32)> find = [&](u32 a) {
        while (root[a] != a) a = root[a] = root[root[a]];
        return a;
    };
    for (size_t f = 0; f < faces; f++) {
        const u32* q = t.t + f * 3;
        Tally& s = sum[side(f)];
        V a = t.p[q[0]], b = t.p[q[1]], c = t.p[q[2]];
        float area = 0.5f * len(cross(b - a, c - a));
        s.faces++, s.area += area, s.edge += (len(b - a) + len(c - b) + len(a - c)) / 3;
        if (area < 1e-9f) s.thin++;
        root[find(q[1])] = find(q[0]), root[find(q[2])] = find(q[0]);
    }
    vector<vector<Tally>> crew(static_cast<size_t>(workers), vector<Tally>(parts));
    edges(t.t, faces, points, [&](vector<u32>& g, int who) {
        Tally& s = crew[size_t(who)][side(g[0] / 3)];
        if (g.size() == 1) {
            s.open++;
            if (!std::isfinite(s.first.x)) s.first = t.p[t.t[g[0]]];
        } else if (g.size() > 2)
            s.crowded++;
        else if (t.t[g[0]] == t.t[g[1]])
            s.flipped++;
    });
    Tally whole;
    printf("%-36s %10s %12s %9s %9s %9s %9s %9s  %s\n", "part", "triangles", "area m2", "edge m", "open", "crowded", "flipped", "needle", "an open edge at");
    for (size_t k = 0; k < parts; k++) {
        Tally& s = sum[k];
        for (auto& c : crew) {
            s.open += c[k].open, s.crowded += c[k].crowded, s.flipped += c[k].flipped;
            if (std::isfinite(c[k].first.x)) s.first = c[k].first;
        }
        char where[80] = "";
        if (std::isfinite(s.first.x)) snprintf(where, sizeof where, "%.2f %.2f %.2f", s.first.x, s.first.y, s.first.z);
        if (s.faces) printf("%-36s %10zu %12.1f %9.3f %9zu %9zu %9zu %9zu  %s\n", title[k].c_str(), s.faces, s.area, s.edge / double(s.faces), s.open, s.crowded, s.flipped, s.thin, where);
        whole.faces += s.faces, whole.open += s.open, whole.crowded += s.crowded, whole.flipped += s.flipped, whole.thin += s.thin, whole.area += s.area, whole.edge += s.edge;
    }
    printf("%-36s %10zu %12.1f %9.3f %9zu %9zu %9zu %9zu\n", "total", whole.faces, whole.area, whole.edge / double(whole.faces), whole.open, whole.crowded, whole.flipped, whole.thin);
    Box b = t.h.box;
    printf("box %.2f %.2f %.2f to %.2f %.2f %.2f, %zu points, %u welded\n", b.a.x, b.a.y, b.a.z, b.b.x, b.b.y, b.b.z, points, t.h.welded);
    std::unordered_map<u32, std::pair<size_t, Box>> pieces;
    std::unordered_map<u32, u16> whose;
    for (size_t f = 0; f < faces; f++) {
        u32 r = find(t.t[f * 3]);
        auto& q = pieces[r];
        q.first++;
        for (int k = 0; k < 3; k++) q.second.add(t.p[t.t[f * 3 + size_t(k)]]);
        whose[r] = t.owner[f];
    }
    vector<std::pair<size_t, u32>> order;
    for (auto& [r, q] : pieces) order.push_back({q.first, r});
    std::sort(order.rbegin(), order.rend());
    printf("%zu separate pieces\n", order.size());
    for (size_t i = 0; i < order.size() && i < 30; i++) {
        auto& q = pieces[order[i].second];
        V m = q.second.mid(), s = q.second.size();
        printf("  %9zu triangles  at %8.2f %8.2f %8.2f  size %7.2f %7.2f %7.2f  %s\n", q.first, m.x, m.y, m.z, s.x, s.y, s.z, piece(whose[order[i].second]).c_str());
    }
    if (!cross_) return;
    struct Meet {
        size_t n = 0;
        V at;
        float deep = 0;
    };
    vector<std::map<std::array<int, 5>, Meet>> found(static_cast<size_t>(workers));
    std::atomic<size_t> total{0};
    spread(faces, 20000, [&](size_t from, size_t to, int who) {
        for (size_t f = from; f < to; f++) {
            const u32* q = t.t + f * 3;
            for (int k = 0; k < 3; k++) {
                u32 i = q[k], j = q[(k + 1) % 3];
                if (i > j && t.crease[f * 3 + size_t(k)] != 255) continue;
                V a = t.p[i], b = t.p[j];
                Hit h;
                if (!t.trace<true>({a, b - a, 1e-4f, 1 - 1e-4f}, h, q)) continue;
                V p = a + (b - a) * h.t;
                int x = int(side(f)), y = int(side(h.tri));
                Meet& m = found[size_t(who)][{std::min(x, y), std::max(x, y), int(std::floor(p.x / 4)), int(std::floor(p.y / 4)), int(std::floor(p.z / 4))}];
                m.n++, m.at = p;
                total++;
            }
        }
    });
    std::map<std::array<int, 5>, Meet> all_;
    for (auto& f : found)
        for (auto& [k, m] : f) all_[k].n += m.n, all_[k].at = m.at;
    vector<std::pair<size_t, std::array<int, 5>>> rank;
    std::map<std::pair<int, int>, size_t> pairs;
    for (auto& [k, m] : all_) rank.push_back({m.n, k}), pairs[{k[0], k[1]}] += m.n;
    std::sort(rank.rbegin(), rank.rend());
    printf("%zu edges cross another triangle, in %zu places of 4 m\n", total.load(), rank.size());
    for (auto& [k, n] : pairs) printf("  %9zu  %s through %s\n", n, title[size_t(k.first)].c_str(), title[size_t(k.second)].c_str());
    for (size_t i = 0; i < rank.size() && i < 40; i++) {
        auto& m = all_[rank[i].second];
        printf("  %7zu at %8.2f %8.2f %8.2f  %s / %s\n", m.n, m.at.x, m.at.y, m.at.z, title[size_t(rank[i].second[0])].c_str(), title[size_t(rank[i].second[1])].c_str());
    }
}

static Picture grid(vector<std::pair<string, Picture>>& cells, int columns, int margin = 10) {
    if (cells.empty()) die("nothing to show");
    int w = cells[0].second.w, h = cells[0].second.h, text = 22;
    int rows = (int(cells.size()) + columns - 1) / columns;
    Picture out(columns * (w + margin) + margin, rows * (h + text + margin) + margin);
    for (size_t i = 0; i < cells.size(); i++) {
        int x = margin + int(i) % columns * (w + margin), y = margin + int(i) / columns * (h + text + margin);
        out.put(cells[i].second, x, y + text);
        int size = int(cells[i].first.size()) * 12 <= w ? 2 : 1;
        write(out, x, y + (size == 2 ? 3 : 8), cells[i].first, size, 30);
    }
    return out;
}

static const char* help = R"(view shot  <mesh> <view>... -o out.png        one picture per view (out-<view>.png when several)
view sheet <mesh> -o out.png                  every named view, and --random seed:count more, on one sheet
view pair  <mesh A> <mesh B> [<view>...] -o out.png   two rounds side by side, with what moved
view grid  <list> [<mesh>] -o out.png         lines of: label | mesh | view | options; @ stands for <mesh>; --each dir writes each alone
view pick  <mesh> <view> x y                  what is at that pixel: place, part, distance
view probe <mesh> <view>...                   distances, sky and holes of a view
view random <mesh> seed:count[:ground|near|high|far[:metres]]   print random views as lines for a views file
view rays  <mesh> <in.f32> <out.f32>          rays in (origin, direction), hits out (distance or -1, normal, part, back)
view owners <mesh>                            the parts, numbered as rays gives them
view check <mesh> [--cross]                   counts, open edges, loose pieces, pieces that cut through each other
view convert <in> <out.vmsh> [--scale s] [--zup] [--shift x,y,z] [--turn degrees] [--part name]

<view> is a name from the views file, random:seed:count[:kind[:metres]], all, or a quoted line
  "name kind x y z lookx looky lookz lens [sun=left|right] [man=yes|no|x,z] [cut=px,py,pz,nx,ny,nz] [wide=metres]"
  kind stand: y is the rough floor height (or - for the open ground), the eye goes 1.65 m above it
  kind fly:   the eye is exactly there
  kind cut:   everything between the eye and the look point is cut away; solid stone shows dark
options: --clay --wire --both --parts --facets --sun left|right --bearing deg --rise deg --lens deg --size WxH
  --spp n --sky n --threads n --views file --random seed:count --man yes|no --columns n --fast --fine
)";

int main(int argc, char** argv) {
    vector<string> word;
    Style s;
    string out, viewsFile, random, each, name;
    int columns = 0;
    float scale = 1, turn = 0;
    bool zup = false, deep = false, sized = false;
    V shift;
    workers = std::min(4, std::max(1, int(std::thread::hardware_concurrency())));
    for (int i = 1; i < argc; i++) {
        string a = argv[i];
        auto next = [&]() -> string {
            if (i + 1 >= argc) die(a + " needs a value");
            return argv[++i];
        };
        if (a == "-o" || a == "--out") out = next();
        else if (a == "--clay" || a == "--wire" || a == "--both" || a == "--parts") s.mode = a.substr(2);
        else if (a == "--facets") s.facets = true;
        else if (a == "--sun") s.side = next() == "left" ? -1 : 1;
        else if (a == "--bearing") s.bearing = number(next());
        else if (a == "--rise") s.rise = number(next());
        else if (a == "--lens") s.lens = number(next());
        else if (a == "--size") {
            if (sscanf(next().c_str(), "%dx%d", &s.w, &s.h) != 2 || s.w < 16 || s.h < 16 || s.w > 8192 || s.h > 8192) die("bad size");
            sized = true;
        } else if (a == "--spp") s.spp = std::clamp(int(number(next())), 1, 256);
        else if (a == "--sky") s.sky = std::clamp(int(number(next())), 1, 64);
        else if (a == "--threads") workers = std::clamp(int(number(next())), 1, 64);
        else if (a == "--views") viewsFile = next();
        else if (a == "--random") random = next();
        else if (a == "--man") s.man = next() == "yes";
        else if (a == "--columns") columns = int(number(next()));
        else if (a == "--each") each = next();
        else if (a == "--fast") s.spp = 1, s.sky = 2;
        else if (a == "--fine") s.spp = 24, s.sky = 2;
        else if (a == "--scale") scale = number(next());
        else if (a == "--turn") turn = number(next());
        else if (a == "--zup") zup = true;
        else if (a == "--part") name = next();
        else if (a == "--cross") deep = true;
        else if (a == "--shift") {
            auto n = numbers(next());
            if (n.size() != 3) die("--shift x,y,z");
            shift = {n[0], n[1], n[2]};
        } else if (a.size() > 2 && a[0] == '-' && a[1] == '-') die("unknown option " + a + "\n\n" + help);
        else word.push_back(a);
    }
    if (word.size() < 2) {
        fputs(help, stdout);
        return word.empty() || word[0] == "help" ? 0 : 64;
    }
    string command = word[0], mesh = word[1];
    double start = now();

    auto findViews = [&](const string& m) {
        Views q;
        string path = viewsFile;
        if (path.empty())
            for (string p : {m + ".views", m.substr(0, m.find_last_of('/') + 1) + "views.txt", string("Build/Form/views.txt"), string("views.txt")})
                if (access(p.c_str(), R_OK) == 0) {
                    path = p;
                    break;
                }
        if (!path.empty()) q = readViews(path);
        return q;
    };
    auto resolve = [&](const Tree& t, const Views& known, const string& w) {
        vector<View> r;
        if (w == "all") return known.list;
        if (w.rfind("random:", 0) == 0) {
            vector<string> bit;
            std::istringstream q(w.substr(7));
            string b;
            while (std::getline(q, b, ':')) bit.push_back(b);
            if (bit.empty()) die("random:seed:count");
            return chance(t, known.areas, strtoull(bit[0].c_str(), nullptr, 10), bit.size() > 1 ? atoi(bit[1].c_str()) : 1, bit.size() > 2 ? bit[2] : "", bit.size() > 3 ? number(bit[3]) : 0);
        }
        if (w.find(' ') != string::npos) return vector<View>{readView(w)};
        for (auto& v : known.list)
            if (v.name == w) return vector<View>{v};
        string have;
        for (auto& v : known.list) have += " " + v.name;
        die("no view called " + w + "; there are:" + have);
    };

    if (command == "convert") {
        if (word.size() < 3) die("convert <in> <out.vmsh>");
        Mesh m = readMesh(mesh);
        float c = std::cos(turn * 0.01745329f), k = std::sin(turn * 0.01745329f);
        for (V& p : m.p) {
            if (zup) p = {p.x, p.z, -p.y};
            p = p * scale;
            p = V{p.x * c + p.z * k, p.y, -p.x * k + p.z * c} + shift;
        }
        if (!name.empty()) m.parts = {part(name, "scan", "scan")}, m.owner.assign(m.faces(), 0);
        weld(m);
        writeWorld(m, word[2]);
        return 0;
    }
    if (command == "grid") {
        if (out.empty()) die("-o out.png is missing");
        std::ifstream f(mesh);
        if (!f) die("cannot open " + mesh);
        std::map<string, Tree> trees;
        vector<std::pair<string, Picture>> cells;
        string line;
        while (std::getline(f, line)) {
            vector<string> bit;
            std::istringstream q(line);
            string b;
            while (std::getline(q, b, '|')) {
                size_t a = b.find_first_not_of(" \t"), e = b.find_last_not_of(" \t\r");
                bit.push_back(a == string::npos ? "" : b.substr(a, e - a + 1));
            }
            if (bit.size() < 3) continue;
            if (bit[1] == "@") {
                if (word.size() < 3) die("grid <list> <mesh>: the list has @ for the mesh");
                bit[1] = word[2];
            }
            if (!trees.count(bit[1])) trees[bit[1]] = openTree(bit[1]);
            const Tree& t = trees[bit[1]];
            Style c = s;
            if (!sized) c.w = 640, c.h = 400;
            if (bit.size() > 3) {
                std::istringstream o(bit[3]);
                string k;
                while (o >> k) {
                    if (k == "clay" || k == "wire" || k == "both" || k == "parts") c.mode = k;
                    else if (k == "left") c.side = -1;
                    else if (k == "right") c.side = 1;
                    else if (k == "noman") c.man = 0;
                    else if (k == "facets") c.facets = true;
                    else if (k.rfind("lens=", 0) == 0) c.lens = number(k.substr(5));
                    else die("bad grid option " + k);
                }
            }
            auto v = resolve(t, findViews(bit[1]), bit[2]);
            for (auto& q2 : v) {
                Picture p = render(t, q2, c);
                if (!each.empty()) save(p, each + "/" + bit[0] + ".png");
                cells.push_back({bit[0], std::move(p)});
            }
        }
        save(grid(cells, columns ? columns : 3), out);
        return 0;
    }

    Tree tree = openTree(mesh);
    Views known = findViews(mesh);
    if (command == "check") {
        check(tree, deep);
        return 0;
    }
    if (command == "random") {
        if (word.size() < 3) die("random <mesh> seed:count");
        for (auto& v : resolve(tree, known, "random:" + word[2])) printf("%s fly %.3f %.3f %.3f %.3f %.3f %.3f %.0f sun=%s%s\n", v.name.c_str(), v.eye.x, v.eye.y, v.eye.z, v.look.x, v.look.y, v.look.z, v.lens, v.sunSide < 0 ? "left" : "right", v.kind == "set-stand" ? " man=yes" : "");
        return 0;
    }
    if (command == "rays") {
        if (word.size() < 4) die("rays <mesh> <in.f32> <out.f32>");
        FILE* f = fopen(word[2].c_str(), "rb");
        if (!f) die("cannot open " + word[2]);
        fseek(f, 0, SEEK_END);
        size_t n = size_t(ftell(f)) / 24;
        fseek(f, 0, SEEK_SET);
        vector<float> in(n * 6), back(n * 6, 0);
        if (fread(in.data(), 24, n, f) != n) die("short file");
        fclose(f);
        spread(n, 4096, [&](size_t i, size_t e, int) {
            for (; i < e; i++) {
                const float* q = &in[i * 6];
                float* r = &back[i * 6];
                Hit h;
                r[0] = -1;
                if (!tree.trace<false>({{q[0], q[1], q[2]}, {q[3], q[4], q[5]}}, h)) continue;
                V m = tree.normal(h.tri);
                r[0] = h.t, r[1] = m.x, r[2] = m.y, r[3] = m.z, r[4] = float(tree.owner[h.tri]), r[5] = h.back;
            }
        });
        f = fopen(word[3].c_str(), "wb");
        if (!f || fwrite(back.data(), 24, n, f) != n || fclose(f)) die("cannot write " + word[3]);
        return 0;
    }
    if (command == "owners") {
        for (u32 i = 0; i < tree.h.parts; i++) printf("%u\t%s\t%s\t%s\n", i, tree.parts[i].kind, tree.parts[i].piece, tree.parts[i].part);
        return 0;
    }
    if (command == "probe") {
        for (size_t i = 2; i < word.size(); i++)
            for (auto v : resolve(tree, known, word[i])) {
                settle(tree, v);
                Look q = probe(tree, v);
                printf("%-28s eye %.2f %.2f %.2f  near %.1f middle %.1f far %.1f m  sky %.2f holes %.3f backs %.3f steep %.2f\n", v.name.c_str(), v.eye.x, v.eye.y, v.eye.z, q.near, q.middle, q.far, q.sky, q.hole, q.back, q.steep);
            }
        return 0;
    }
    if (command == "pick") {
        if (word.size() < 5) die("pick <mesh> <view> x y");
        for (auto v : resolve(tree, known, word[2])) {
            settle(tree, v);
            Scene scene;
            scene.world = tree, scene.cuts = v.cuts;
            Lens lens(v, s.w, s.h, s.lens);
            Ray r = lens.at(number(word[3]) + 0.5f, number(word[4]) + 0.5f);
            Hit h;
            bool man;
            if (!scene.nearest(r, h, man)) {
                printf("sky\n");
                continue;
            }
            V p = r.o + r.d * h.t, n = tree.normal(h.tri);
            printf("x %.3f y %.3f z %.3f  %s (%s, %s)  distance %.2f m  slope %.0f deg%s\n", p.x, p.y, p.z, tree.parts[tree.owner[h.tri]].piece, tree.parts[tree.owner[h.tri]].part, tree.parts[tree.owner[h.tri]].kind, h.t * len(r.d), std::acos(clamp(n.y, -1, 1)) * 57.29578f, h.back ? "  seen from behind" : "");
        }
        return 0;
    }
    if (out.empty()) die("-o out.png is missing");
    if (command == "shot") {
        vector<View> list;
        for (size_t i = 2; i < word.size(); i++)
            for (auto& v : resolve(tree, known, word[i])) list.push_back(v);
        if (list.empty()) die("name a view");
        for (auto& v : list) {
            double a = now();
            string note;
            Picture p = render(tree, v, s, &note);
            string path = out;
            if (list.size() > 1) path = (ends(out, ".png") ? out.substr(0, out.size() - 4) : out) + "-" + v.name + ".png";
            save(p, path);
            printf("%s  %s  %.2f s\n", path.c_str(), note.c_str(), now() - a);
        }
    } else if (command == "sheet") {
        vector<View> list;
        for (size_t i = 2; i < word.size(); i++)
            for (auto& v : resolve(tree, known, word[i])) list.push_back(v);
        if (list.empty()) list = known.list;
        if (!random.empty())
            for (auto& v : resolve(tree, known, "random:" + random)) list.push_back(v);
        if (!sized) s.w = 640, s.h = 400;
        vector<std::pair<string, Picture>> cells;
        for (auto& v : list) {
            string note;
            Picture p = render(tree, v, s, &note);
            cells.push_back({note, std::move(p)});
        }
        save(grid(cells, columns ? columns : 3), out);
    } else if (command == "pair") {
        if (word.size() < 3) die("pair <mesh A> <mesh B>");
        Tree other = openTree(word[2]);
        vector<View> list;
        for (size_t i = 3; i < word.size(); i++)
            for (auto& v : resolve(tree, known, word[i])) list.push_back(v);
        if (list.empty()) list = known.list;
        if (!random.empty())
            for (auto& v : resolve(tree, known, "random:" + random)) list.push_back(v);
        if (!sized) s.w = 960, s.h = 600;
        vector<std::pair<string, Picture>> cells;
        auto tail = [](const string& p) {
            size_t e = p.find_last_of('/');
            size_t d = e == string::npos ? string::npos : p.find_last_of('/', e - 1);
            return p.substr(d == string::npos ? 0 : d + 1);
        };
        for (auto v : list) {
            settle(tree, v);
            Style c = s;
            c.man = c.man < 0 ? 0 : c.man;
            Picture a = render(tree, v, c), b = render(other, v, c), m(s.w, s.h);
            Lens lens(v, s.w, s.h, s.lens);
            Scene sa, sb;
            sa.world = tree, sb.world = other, sa.cuts = sb.cuts = v.cuts;
            double moved = 0, seen = 0;
            for (int y = 0; y < s.h; y++)
                for (int x = 0; x < s.w; x++) {
                    Ray r = lens.at(x + 0.5f, y + 0.5f);
                    Hit p, q;
                    bool man;
                    bool ha = sa.nearest(r, p, man), hb = sb.nearest(r, q, man);
                    float off = ha && hb ? std::abs(p.t - q.t) * len(r.d) * std::abs(dot(unit(r.d), other.normal(q.tri))) : ha != hb ? 10 : 0;
                    if (ha || hb) seen++, moved += off > 0.02f;
                    float k = clamp(std::log10(std::max(off, 0.002f) / 0.002f) / 3, 0, 1);
                    u8 g = b.at(x, y)[0];
                    u8* o = m.at(x, y);
                    float base = 150 + g * 0.4f;
                    o[0] = u8(clamp(base * (1 - k) + 200 * k, 0, 255)), o[1] = u8(clamp(base * (1 - k) + 40 * k, 0, 255)), o[2] = u8(clamp(base * (1 - k) + 30 * k, 0, 255));
                }
            char t[160];
            snprintf(t, sizeof t, "%.0f%% moved more than 2 cm (red: 2 m)", 100 * moved / std::max(1.0, seen));
            cells.push_back({v.name + "  " + tail(mesh), std::move(a)});
            cells.push_back({v.name + "  " + tail(word[2]), std::move(b)});
            cells.push_back({t, std::move(m)});
        }
        save(grid(cells, columns ? columns : 3), out);
    } else
        die("unknown command " + command + "\n\n" + help);
    if (command != "shot") printf("%s  %.2f s\n", out.c_str(), now() - start);
    return 0;
}
