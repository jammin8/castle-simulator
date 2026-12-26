#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <functional>
#include <future>
#include <immintrin.h>
#include <string>
#include <thread>
#include <vector>

using std::max;
using std::min;
using std::string;
using std::vector;

struct V { float x = 0, y = 0, z = 0; float &operator[](int i) { return (&x)[i]; } float operator[](int i) const { return (&x)[i]; } };
static V operator+(V a, V b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
static V operator-(V a, V b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
static V operator*(V a, V b) { return {a.x * b.x, a.y * b.y, a.z * b.z}; }
static V operator*(V a, float k) { return {a.x * k, a.y * k, a.z * k}; }
static V &operator+=(V &a, V b) { return a = a + b; }
static float dot(V a, V b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static V cross(V a, V b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
static float length(V a) { return std::sqrt(dot(a, a)); }
static V unit(V a) { return a * (1 / max(length(a), 1e-20f)); }
static V low(V a, V b) { return {min(a.x, b.x), min(a.y, b.y), min(a.z, b.z)}; }
static V high(V a, V b) { return {max(a.x, b.x), max(a.y, b.y), max(a.z, b.z)}; }
static float light(V c) { return dot(c, {0.2126f, 0.7152f, 0.0722f}); }
static float clampf(float v, float a, float b) { return max(a, min(b, v)); }

struct Q { float v[4] = {0, 0, 0, 0}; };
static Q operator+(Q a, Q b) { for (int i = 0; i < 4; ++i) a.v[i] += b.v[i]; return a; }
static Q operator-(Q a, Q b) { for (int i = 0; i < 4; ++i) a.v[i] -= b.v[i]; return a; }
static Q operator*(Q a, float k) { for (float &c : a.v) c *= k; return a; }

struct Dice {
    uint32_t s;
    uint32_t next() { s = s * 747796405u + 2891336453u; uint32_t w = ((s >> ((s >> 28) + 4)) ^ s) * 277803737u; return (w >> 22) ^ w; }
    float roll() { return float(next() >> 8) / 16777216.0f; }
};
static uint32_t mixed(uint32_t a, uint32_t b) { uint32_t h = a * 0x9E3779B1u ^ (b + 0x7F4A7C15u) * 0x85EBCA77u; h ^= h >> 15; h *= 0xC2B2AE3Du; return h ^ (h >> 13); }

static void spread(int count, int grain, const std::function<void(int, int)> &body) {
    int n = max(1u, std::thread::hardware_concurrency());
    std::atomic<int> next{0};
    vector<std::thread> crew;
    for (int k = 0; k < n; ++k) crew.emplace_back([&] {
        for (int at; (at = next.fetch_add(grain)) < count;) body(at, min(count, at + grain));
    });
    for (auto &t : crew) t.join();
}

struct Grid { V origin, step; int n[3]; int cells() const { return n[0] * n[1] * n[2]; } };
struct Fire { V place; float power, end; };
struct Lens { string name; V eye, right, up, ahead; };
struct Hit { float t = 1e30f; int tri = -1; };

struct Node { __m128 lo[3], hi[3]; int32_t child[4]; int32_t count[4]; };
struct Tri { V a, e1, e2; int32_t id; };

struct World {
    vector<V> points;
    vector<uint8_t> tones, owner;
    vector<Fire> fires;
    vector<string> parts;
    vector<Lens> lenses;
    vector<V> sky, even;
    int skyW = 0, skyH = 0;
    V moon{0, 1, 0}, moonTint{1, 1, 1}, fireTint{1, 1, 1};
    float moonPower = 0, share = 0;
    float furnaceAlbedo = 0, furnaceSky = 1, furnaceGlow = 0;
    int bounces = 6;
    int absent = -1;
    Grid near, far;
    vector<Node> nodes;
    vector<Tri> tris;

    struct Prim { V lo, hi, mid; int id; };
    int build(vector<Prim> &p, int a, int b, int depth, vector<Node> &out) {
        struct Span { int a, b; };
        Span kids[4] = {{a, b}, {0, 0}, {0, 0}, {0, 0}};
        int n = 1;
        while (n < 4) {
            int pick = -1;
            for (int i = 0; i < n; ++i) if (kids[i].b - kids[i].a > 4 && (pick < 0 || kids[i].b - kids[i].a > kids[pick].b - kids[pick].a)) pick = i;
            if (pick < 0) break;
            int mid = split(p, kids[pick].a, kids[pick].b);
            kids[n] = {mid, kids[pick].b};
            kids[pick].b = mid;
            ++n;
        }
        int at = int(out.size());
        out.emplace_back();
        alignas(16) float lo[3][4], hi[3][4];
        Node node;
        std::future<vector<Node>> jobs[4];
        for (int i = 0; i < 4; ++i) {
            V l{1e30f, 1e30f, 1e30f}, h{-1e30f, -1e30f, -1e30f};
            for (int k = kids[i].a; i < n && k < kids[i].b; ++k) { l = low(l, p[k].lo); h = high(h, p[k].hi); }
            for (int c = 0; c < 3; ++c) { lo[c][i] = l[c]; hi[c][i] = h[c]; }
            node.child[i] = kids[i].a;
            node.count[i] = i < n ? kids[i].b - kids[i].a : 0;
            if (node.count[i] > 4 && depth < 3) {
                Span s = kids[i];
                jobs[i] = std::async(std::launch::async, [this, &p, s, depth] { vector<Node> sub; build(p, s.a, s.b, depth + 1, sub); return sub; });
            }
        }
        for (int i = 0; i < n; ++i) {
            if (node.count[i] <= 4) continue;
            if (jobs[i].valid()) {
                vector<Node> sub = jobs[i].get();
                int base = int(out.size());
                for (Node &s : sub) { for (int k = 0; k < 4; ++k) if (s.count[k] < 0) s.child[k] += base; out.push_back(s); }
                node.child[i] = base;
            } else node.child[i] = build(p, kids[i].a, kids[i].b, depth + 1, out);
            node.count[i] = -1;
        }
        for (int c = 0; c < 3; ++c) { node.lo[c] = _mm_load_ps(lo[c]); node.hi[c] = _mm_load_ps(hi[c]); }
        out[at] = node;
        return at;
    }
    static float area(V l, V h) { V d = h - l; return d.x * d.y + d.y * d.z + d.z * d.x; }
    static int split(vector<Prim> &p, int a, int b) {
        V l{1e30f, 1e30f, 1e30f}, h{-1e30f, -1e30f, -1e30f};
        for (int i = a; i < b; ++i) { l = low(l, p[i].mid); h = high(h, p[i].mid); }
        float best = 1e30f;
        int axis = -1, cut = 0;
        const int B = 16;
        for (int c = 0; c < 3; ++c) {
            float wide = h[c] - l[c];
            if (wide < 1e-6f) continue;
            V bl[B], bh[B];
            int bn[B] = {};
            for (int k = 0; k < B; ++k) { bl[k] = {1e30f, 1e30f, 1e30f}; bh[k] = {-1e30f, -1e30f, -1e30f}; }
            for (int i = a; i < b; ++i) {
                int k = min(B - 1, int((p[i].mid[c] - l[c]) / wide * B));
                bl[k] = low(bl[k], p[i].lo); bh[k] = high(bh[k], p[i].hi); ++bn[k];
            }
            float right[B];
            V rl{1e30f, 1e30f, 1e30f}, rh{-1e30f, -1e30f, -1e30f};
            int rn = 0;
            for (int k = B - 1; k > 0; --k) { rl = low(rl, bl[k]); rh = high(rh, bh[k]); rn += bn[k]; right[k] = rn ? area(rl, rh) * rn : 1e30f; }
            V ll{1e30f, 1e30f, 1e30f}, lh{-1e30f, -1e30f, -1e30f};
            int ln = 0;
            for (int k = 0; k < B - 1; ++k) {
                ll = low(ll, bl[k]); lh = high(lh, bh[k]); ln += bn[k];
                if (!ln || ln == b - a) continue;
                float cost = area(ll, lh) * ln + right[k + 1];
                if (cost < best) { best = cost; axis = c; cut = k; }
            }
        }
        if (axis < 0) return (a + b) / 2;
        float wide = h[axis] - l[axis];
        auto it = std::partition(p.begin() + a, p.begin() + b, [&](const Prim &q) { return min(B - 1, int((q.mid[axis] - l[axis]) / wide * B)) <= cut; });
        int mid = int(it - p.begin());
        return mid == a || mid == b ? (a + b) / 2 : mid;
    }
    void index() {
        int n = int(points.size() / 3);
        vector<Prim> p(n);
        for (int i = 0; i < n; ++i) {
            V a = points[i * 3], b = points[i * 3 + 1], c = points[i * 3 + 2];
            p[i] = {low(a, low(b, c)), high(a, high(b, c)), (a + b + c) * (1 / 3.0f), i};
        }
        nodes.clear();
        build(p, 0, n, 0, nodes);
        tris.resize(n);
        for (int i = 0; i < n; ++i) {
            int k = p[i].id;
            tris[i] = {points[k * 3], points[k * 3 + 1] - points[k * 3], points[k * 3 + 2] - points[k * 3], k};
        }
    }

    bool leafy(int tri) const { return tones[tri * 4 + 3] < 200; }

    template <bool any> Hit cast(V o, V d, float from, float far, Dice *dice) const {
        Hit hit;
        hit.t = far;
        __m128 ox[3], inv[3];
        for (int c = 0; c < 3; ++c) { ox[c] = _mm_set1_ps(o[c]); float v = std::fabs(d[c]) < 1e-12f ? (d[c] < 0 ? -1e-12f : 1e-12f) : d[c]; inv[c] = _mm_set1_ps(1 / v); }
        int stack[96], top = 0;
        stack[top++] = 0;
        while (top) {
            const Node &n = nodes[stack[--top]];
            __m128 near4 = _mm_set1_ps(from), far4 = _mm_set1_ps(hit.t);
            for (int c = 0; c < 3; ++c) {
                __m128 a = _mm_mul_ps(_mm_sub_ps(n.lo[c], ox[c]), inv[c]), b = _mm_mul_ps(_mm_sub_ps(n.hi[c], ox[c]), inv[c]);
                near4 = _mm_max_ps(near4, _mm_min_ps(a, b));
                far4 = _mm_min_ps(far4, _mm_max_ps(a, b));
            }
            int mask = _mm_movemask_ps(_mm_cmple_ps(near4, far4));
            alignas(16) float when[4];
            _mm_store_ps(when, near4);
            int order[4], m = 0;
            for (int i = 0; i < 4; ++i) if (mask >> i & 1 && n.count[i] != 0) {
                if (n.count[i] < 0) {
                    int j = m++;
                    while (j > 0 && when[order[j - 1]] < when[i]) { order[j] = order[j - 1]; --j; }
                    order[j] = i;
                    continue;
                }
                for (int k = n.child[i]; k < n.child[i] + n.count[i]; ++k) {
                    const Tri &t = tris[k];
                    V p = cross(d, t.e2);
                    float det = dot(t.e1, p);
                    if (std::fabs(det) < 1e-12f) continue;
                    float r = 1 / det;
                    V s = o - t.a;
                    float u = dot(s, p) * r;
                    if (u < 0 || u > 1) continue;
                    V q = cross(s, t.e1);
                    float v = dot(d, q) * r;
                    if (v < 0 || u + v > 1) continue;
                    float w = dot(t.e2, q) * r;
                    if (w <= from || w >= hit.t || owner[t.id] == absent) continue;
                    if (leafy(t.id) && dice->roll() < 0.45f) continue;
                    hit = {w, t.id};
                    if (any) return hit;
                }
            }
            for (int i = 0; i < m; ++i) stack[top++] = n.child[order[i]];
        }
        return hit;
    }

    static V look(const vector<V> &map, int w, int h, V d) {
        float u = (std::atan2(d.z, d.x) / 6.2831853f + 0.5f) * w - 0.5f, v = std::acos(clampf(d.y, -1, 1)) / 3.14159265f * h - 0.5f;
        int i = int(std::floor(u)), j = int(std::floor(v));
        float a = u - i, b = v - j;
        auto at = [&](int x, int y) { return map[size_t(clampf(y, 0, h - 1)) * w + ((x % w) + w) % w]; };
        return (at(i, j) * (1 - a) + at(i + 1, j) * a) * (1 - b) + (at(i, j + 1) * (1 - a) + at(i + 1, j + 1) * a) * b;
    }
    V above(V d) const {
        if (furnaceAlbedo > 0) return V{1, 1, 1} * furnaceSky;
        return skyW ? look(sky, skyW, skyH, d) : V{};
    }
    float halo(V d) const {
        const float e = 0.7660444f;
        float c = dot(d, moon);
        if (c <= e || share <= 0) return 0;
        float gain = moonPower * share * (1 - e) / (2 * (1 / 3.0f - e / 2 + e * e * e / 6));
        return gain * (c - e) / (1 - e);
    }
    static float decay(float d2, float end) { float q = d2 / (end * end), f = clampf(1 - q * q, 0, 1); return f * f / max(d2, 1e-4f); }
    float glow(const Fire &f, V p, V n) const {
        V d = f.place - p;
        float d2 = dot(d, d);
        return f.power * decay(d2, f.end) * max(dot(n, d) / std::sqrt(max(d2, 1e-6f)), 0.0f);
    }
    bool open(V p, V d, float far, Dice &dice) const { return cast<true>(p, d, 0, far, &dice).tri < 0; }
    float torch(V p, V n, Dice &dice) const {
        float total = 0;
        int pick = -1;
        for (size_t i = 0; i < fires.size(); ++i) {
            float e = glow(fires[i], p, n);
            if (e <= 0) continue;
            total += e;
            if (dice.roll() * total < e) pick = int(i);
        }
        if (pick < 0) return 0;
        V d = fires[pick].place - p;
        float l = length(d);
        return open(p, d * (1 / l), max(l - 0.05f, 0.001f), dice) ? total : 0;
    }
    struct Touch { V place, normal, albedo; bool hit = false, back = false; };
    Touch touch(V o, V d, Dice &dice) const {
        Touch t;
        Hit h = cast<false>(o, d, 0, 4000, &dice);
        if (h.tri < 0) return t;
        const V *p = &points[h.tri * 3];
        V n = unit(cross(p[1] - p[0], p[2] - p[0]));
        const uint8_t *c = &tones[h.tri * 4];
        t.hit = true;
        t.back = dot(n, d) > 0 && c[3] > 240;
        t.normal = dot(n, d) > 0 ? n * -1 : n;
        t.place = o + d * h.t + t.normal * 0.004f;
        V g{c[0] / 255.0f, c[1] / 255.0f, c[2] / 255.0f};
        t.albedo = g * g;
        return t;
    }
    static V cosine(V n, Dice &s) {
        float r = std::sqrt(s.roll()), t = s.roll() * 6.2831853f, x = r * std::cos(t), y = r * std::sin(t), z = std::sqrt(max(0.0f, 1 - r * r));
        float k = n.z >= 0 ? 1 : -1, a = -1 / (k + n.z), b = n.x * n.y * a;
        return unit(V{1 + k * n.x * n.x * a, k * b, -k * n.x} * x + V{b, k + n.y * n.y * a, -n.y} * y + n * z);
    }
    struct Path { V sky, moon, fire; bool open = false, back = false; };
    Path walk(V o, V d, Dice &s) const {
        Path r;
        V carry{1, 1, 1};
        for (int k = 0; k <= bounces; ++k) {
            Touch t = touch(o, d, s);
            if (!t.hit) {
                r.sky += carry * above(d);
                r.moon += carry * halo(d);
                if (k == 0) r.open = d.y > -0.03f;
                break;
            }
            if (k == 0) r.back = t.back;
            if (furnaceAlbedo > 0) {
                t.albedo = V{1, 1, 1} * furnaceAlbedo;
                r.sky += carry * furnaceGlow;
            } else if (t.back) break;
            carry = carry * t.albedo;
            float facing = dot(t.normal, moon);
            if (moonPower > 0 && facing > 0 && open(t.place, moon, 4000, s)) r.moon += carry * (moonPower * (1 - share) * facing);
            if (!fires.empty()) r.fire += carry * torch(t.place, t.normal, s);
            if (k > 1) {
                float live = clampf(max(carry.x, max(carry.y, carry.z)) * 3, 0.05f, 0.98f);
                if (s.roll() > live) break;
                carry = carry * (1 / live);
            }
            o = t.place;
            d = cosine(t.normal, s);
        }
        return r;
    }
};

struct Sum { Q layer[4]; V tint[3]; float rays = 0, back = 0; };

static vector<Sum> probes(const World &w, const Grid &g, const int *from, const int *size, int samples) {
    int count = size[0] * size[1] * size[2];
    vector<Sum> sums(count);
    spread(count, 64, [&](int a, int b) {
        for (int i = a; i < b; ++i) {
            int c[3] = {i % size[0] + from[0], i / size[0] % size[1] + from[1], i / (size[0] * size[1]) + from[2]};
            V p = g.origin + g.step * V{float(c[0]), float(c[1]), float(c[2])};
            uint32_t key = mixed(c[0] + c[1] * 1024u + c[2] * 1048576u, 7);
            Dice turn{key};
            float spin = turn.roll(), lift = turn.roll();
            Sum &sum = sums[i];
            for (int k = 0; k < samples; ++k) {
                if (k == 32 && sum.back > 0.4f * sum.rays) break;
                Dice s{mixed(key, k * 7919u + 13u)};
                double q = double(k) * 0.7548776662466927 + spin, r = double(k) * 0.5698402909980532 + lift;
                float y = 1 - 2 * float(q - std::floor(q)), t = float(r - std::floor(r)) * 6.2831853f, l = std::sqrt(max(0.0f, 1 - y * y));
                V d{l * std::cos(t), y, l * std::sin(t)};
                World::Path path = w.walk(p, d, s);
                float v[4] = {light(path.sky), light(path.moon), light(path.fire), path.open ? 1.0f : 0.0f};
                for (int n = 0; n < 4; ++n) {
                    sum.layer[n].v[0] += v[n];
                    for (int m = 0; m < 3; ++m) sum.layer[n].v[m + 1] += v[n] * d[m];
                }
                sum.tint[0] += path.sky; sum.tint[1] += path.moon; sum.tint[2] += path.fire;
                sum.rays += 1; sum.back += path.back;
            }
        }
    });
    return sums;
}

struct Volume { vector<Q> cell[4]; V tint[3]; int buried = 0; };

static Volume settle(const vector<Sum> &sums, const int *n) {
    Volume v;
    int count = int(sums.size());
    vector<uint8_t> valid(count);
    for (int l = 0; l < 4; ++l) v.cell[l].resize(count);
    for (int i = 0; i < count; ++i) {
        const Sum &s = sums[i];
        valid[i] = s.back < 0.25f * s.rays;
        v.buried += !valid[i];
        for (int l = 0; l < 4; ++l) v.cell[l][i] = s.layer[l] * (1 / max(s.rays, 1.0f));
        if (valid[i]) for (int l = 0; l < 3; ++l) v.tint[l] += s.tint[l] * (1 / s.rays);
    }
    for (int pass = 0; pass < 400; ++pass) {
        vector<uint8_t> grown = valid;
        std::atomic<int> holes{0}, gained{0};
        spread(n[2], 1, [&](int a, int b) {
            for (int z = a; z < b; ++z) for (int y = 0; y < n[1]; ++y) for (int x = 0; x < n[0]; ++x) {
                int i = (z * n[1] + y) * n[0] + x;
                if (valid[i]) continue;
                float w = 0;
                Q sum[4];
                for (int dz = -1; dz <= 1; ++dz) for (int dy = -1; dy <= 1; ++dy) for (int dx = -1; dx <= 1; ++dx) {
                    int p = x + dx, q = y + dy, r = z + dz;
                    if (p < 0 || q < 0 || r < 0 || p >= n[0] || q >= n[1] || r >= n[2]) continue;
                    int j = (r * n[1] + q) * n[0] + p;
                    if (!valid[j]) continue;
                    float k = 1.0f / (dx * dx + dy * dy + dz * dz);
                    w += k;
                    for (int l = 0; l < 4; ++l) sum[l] = sum[l] + v.cell[l][j] * k;
                }
                if (w > 0) { for (int l = 0; l < 4; ++l) v.cell[l][i] = sum[l] * (1 / w); grown[i] = 1; ++gained; } else ++holes;
            }
        });
        valid = grown;
        if (!holes || !gained) break;
    }
    return v;
}

static Q fetch(const Volume &v, const Grid &g, int l, V at) {
    int a[3];
    float f[3];
    for (int c = 0; c < 3; ++c) { float q = clampf(at[c], 0, g.n[c] - 1.0f); a[c] = min(int(q), max(0, g.n[c] - 2)); f[c] = q - a[c]; }
    Q out;
    for (int k = 0; k < 8; ++k) {
        int p[3];
        float w = 1;
        for (int c = 0; c < 3; ++c) { int b = k >> c & 1; p[c] = min(a[c] + b, g.n[c] - 1); w *= b ? f[c] : 1 - f[c]; }
        out = out + v.cell[l][(p[2] * g.n[1] + p[1]) * g.n[0] + p[0]] * w;
    }
    return out;
}
static float lobe(Q l, V n) {
    V d{l.v[1], l.v[2], l.v[3]};
    float size = length(d), ratio = min(size / max(l.v[0], 1e-5f), 0.98f), q = 0.5f + 0.5f * dot(d, n) / max(size, 1e-6f), a = (1 - ratio) / (1 + ratio);
    return l.v[0] * (a + (1 - a) * (2 + 2 * ratio) * std::pow(max(q, 1e-4f), 1 + 2 * ratio));
}

struct Bake {
    Volume near, far;
    V tint[3];
};
static V gather(const World &w, const Bake &b, V p, V n) {
    V in = p + n * 0.55f - w.near.origin;
    for (int c = 0; c < 3; ++c) in[c] /= w.near.step[c];
    float room = 1e9f;
    for (int c = 0; c < 3; c += 2) room = min(room, min(in[c] + 0.5f, w.near.n[c] - 0.5f - in[c]));
    float blend = clampf(min(room, w.near.n[1] - 1.0f - in.y) * 0.4f, 0, 1);
    V out = p + n * 1.5f - w.far.origin;
    for (int c = 0; c < 3; ++c) out[c] /= w.far.step[c];
    V e;
    for (int l = 0; l < 3; ++l) {
        Q q;
        if (blend > 0) q = q + fetch(b.near, w.near, l, in) * blend;
        if (blend < 1) q = q + fetch(b.far, w.far, l, out) * (1 - blend);
        e += b.tint[l] * lobe(q, n);
    }
    return e;
}

static uint16_t half(float f) { return uint16_t(_mm_extract_epi16(_mm_cvtps_ph(_mm_set_ss(f), 0), 0)); }

static void bmp(const string &path, const vector<V> &px, int w, int h, float gain) {
    int row = (w * 3 + 3) & ~3, size = 54 + row * h;
    vector<uint8_t> out(size);
    auto put = [&](int at, uint32_t v) { memcpy(&out[at], &v, 4); };
    out[0] = 'B'; out[1] = 'M'; put(2, size); put(10, 54); put(14, 40); put(18, w); put(22, h); out[26] = 1; out[28] = 24;
    for (int y = 0; y < h; ++y) for (int x = 0; x < w; ++x) for (int c = 0; c < 3; ++c) {
        float v = clampf(px[(h - 1 - y) * w + x][2 - c] * gain, 0, 1);
        out[54 + y * row + x * 3 + c] = uint8_t((v <= 0.0031308f ? v * 12.92f : 1.055f * std::pow(v, 1 / 2.4f) - 0.055f) * 255 + 0.5f);
    }
    if (FILE *f = fopen(path.c_str(), "wb")) { fwrite(out.data(), 1, size, f); fclose(f); }
}

static void judge(const char *name, vector<float> &truth, vector<float> &guess) {
    double n = max<size_t>(truth.size(), 1), mean = 0, bias = 0, square = 0;
    vector<float> stops;
    for (size_t i = 0; i < truth.size(); ++i) {
        double d = guess[i] - truth[i];
        mean += truth[i] / n; bias += d / n; square += d * d / n;
        stops.push_back(std::fabs(std::log2(max(guess[i], 1e-4f) / max(truth[i], 1e-4f))));
    }
    std::sort(stops.begin(), stops.end());
    printf("  %-26s mean %.4f  bias %+6.1f%%  rms %5.1f%%  median %.2f stops  p95 %.2f stops\n", name, mean, bias / mean * 100, std::sqrt(square) / mean * 100, stops[stops.size() / 2], stops[size_t(stops.size() * 0.95)]);
}

static void verify(const World &w, const Bake &b, int samples, const string &tag, FILE *points) {
    const int W = 504, H = 328;
    for (const Lens &lens : w.lenses) {
        vector<V> real(W * H), ours(W * H), flat(W * H);
        vector<float> truth(W * H, -1), probe(W * H), old(W * H), half1(W * H), half2(W * H);
        vector<float> record(W * H * 9);
        spread(H, 2, [&](int from, int to) {
            for (int y = from; y < to; ++y) for (int x = 0; x < W; ++x) {
                int i = y * W + x;
                Dice s{mixed(i, 99)};
                V d = unit(lens.ahead + lens.right * ((x + 0.5f) / W * 2 - 1) - lens.up * ((y + 0.5f) / H * 2 - 1));
                World::Touch t = w.touch(lens.eye, d, s);
                if (!t.hit || t.back) { real[i] = ours[i] = flat[i] = t.hit ? V{} : w.above(d); continue; }
                V direct;
                float facing = dot(t.normal, w.moon), shone = facing > 0 && w.open(t.place, w.moon, 4000, s) ? facing : 0;
                direct += w.moonTint * (w.moonPower * (1 - w.share) * shone);
                for (const Fire &f : w.fires) {
                    float e = w.glow(f, t.place, t.normal);
                    V to = f.place - t.place;
                    float l = length(to);
                    if (e > 0 && w.open(t.place, to * (1 / l), max(l - 0.05f, 0.001f), s)) direct += w.fireTint * e;
                }
                V e;
                float parts[2] = {0, 0};
                for (int k = 0; k < samples; ++k) {
                    World::Path q = w.walk(t.place, World::cosine(t.normal, s), s);
                    V c = q.sky + q.moon * w.moonTint + q.fire * w.fireTint;
                    e += c * (1.0f / samples);
                    parts[k & 1] += light(c) * 2 / samples;
                }
                V g = gather(w, b, t.place, t.normal);
                V f = (w.even.empty() ? V{} : World::look(w.even, w.skyW, w.skyH, t.normal)) + w.moonTint * (w.moonPower * w.share * max(facing, 0.0f));
                real[i] = t.albedo * (e + direct);
                ours[i] = t.albedo * (g + direct);
                flat[i] = t.albedo * (f + direct);
                if (light(t.albedo) < 0.001f) continue;
                truth[i] = light(e); probe[i] = light(g); old[i] = light(f); half1[i] = parts[0]; half2[i] = parts[1];
                float r[9] = {t.place.x, t.place.y, t.place.z, t.normal.x, t.normal.y, t.normal.z, g.x, g.y, g.z};
                memcpy(&record[i * 9], r, sizeof r);
            }
        });
        vector<float> a, p, o, h1, h2;
        for (int i = 0; i < W * H; ++i) if (truth[i] >= 0) {
            a.push_back(truth[i]); p.push_back(probe[i]); o.push_back(old[i]); h1.push_back(half1[i]); h2.push_back(half2[i]);
            if (points && i % 37 == 0) fwrite(&record[i * 9], 4, 9, points);
        }
        printf("%s%s\n", lens.name.c_str(), tag.c_str());
        judge("probes", a, p);
        judge("flat ambient", a, o);
        judge("reference noise (halves)", h1, h2);
        for (auto [name, image] : {std::pair<const char *, vector<V> *>{"reference", &real}, {"probes", &ours}, {"flat", &flat}}) bmp("out/" + lens.name + tag + "-" + name + ".bmp", *image, W, H, 4);
        fflush(stdout);
    }
}

static bool good = true;
static void expect(const char *name, float got, float want, float slack) {
    bool ok = std::fabs(got - want) <= slack;
    good = good && ok;
    printf("  %s %-38s got %.4f  want %.4f  slack %.4f\n", ok ? "ok  " : "FAIL", name, got, want, slack);
}
static void add(World &w, V a, V b, V c, float albedo) {
    w.points.insert(w.points.end(), {a, b, c});
    uint8_t t = uint8_t(std::sqrt(albedo) * 255 + 0.5f);
    w.tones.insert(w.tones.end(), {t, t, t, 255});
    w.owner.push_back(0);
}
static void box(World &w, V mid, V size, float albedo) {
    for (int axis = 0; axis < 3; ++axis) for (float side : {-1.0f, 1.0f}) {
        V n, u, v;
        n[axis] = side; u[(axis + 1) % 3] = 1; v[(axis + 2) % 3] = side;
        V h = size * 0.5f, o = mid + n * h, a = u * h, b = v * h;
        add(w, o - a - b, o + a - b, o + a + b, albedo);
        add(w, o - a - b, o + a + b, o - a + b, albedo);
    }
}
static vector<Sum> sample(World &w, Grid g, int samples) {
    int zero[3] = {0, 0, 0};
    w.index();
    return probes(w, g, zero, g.n, samples);
}
static int check() {
    Grid spot{{-3, 0.5f, -3}, {2, 2, 2}, {4, 2, 4}};
    World room;
    box(room, {0, -0.5f, 0}, {60, 1, 60}, 0.5f);
    box(room, {5, 3, 0}, {1, 6, 12}, 0.5f);
    room.furnaceAlbedo = 0.5f; room.furnaceSky = 1; room.furnaceGlow = 0.5f; room.bounces = 64;
    float lo = 9, hi = 0, lean = 0;
    for (Sum &s : sample(room, spot, 4096)) {
        float m = s.layer[0].v[0] / s.rays;
        lo = min(lo, m); hi = max(hi, m);
        lean = max(lean, length({s.layer[0].v[1], s.layer[0].v[2], s.layer[0].v[3]}) / s.rays);
    }
    expect("white furnace, darkest probe", lo, 1, 0.02f);
    expect("white furnace, brightest probe", hi, 1, 0.02f);
    expect("white furnace, false direction", lean, 0, 0.02f);

    World ball;
    const int N = 128, M = 64;
    auto at = [&](int i, int j) { float a = i * 6.2831853f / N, b = j * 3.14159265f / M; return V{std::sin(b) * std::cos(a), std::cos(b), std::sin(b) * std::sin(a)} * 10; };
    for (int j = 0; j < M; ++j) for (int i = 0; i < N; ++i) for (int k = 0; k < 2; ++k) {
        V a = at(i, j), b = k ? at(i + 1, j + 1) : at(i + 1, j), c = k ? at(i, j + 1) : at(i + 1, j + 1), n = cross(b - a, c - a);
        if (length(n) < 1e-7f) continue;
        if (dot(n, a + b + c) > 0) add(ball, a, c, b, 0.5f); else add(ball, a, b, c, 0.5f);
    }
    ball.fires = {{{0, 0, 0}, 100, 1e6f}};
    ball.bounces = 64;
    float albedo = std::pow(uint8_t(std::sqrt(0.5f) * 255 + 0.5f) / 255.0f, 2.0f), mean = 0;
    auto lit = sample(ball, {{-2, -2, -2}, {4, 4, 4}, {2, 2, 2}}, 16384);
    for (Sum &s : lit) mean += s.layer[2].v[0] / s.rays / lit.size();
    expect("one lamp in a closed sphere", mean, albedo / (1 - albedo), 0.02f);

    World plain;
    box(plain, {0, -0.5f, 0}, {4000, 1, 4000}, 0.4f);
    plain.moon = unit({0, 1, 1});
    plain.moonPower = 2;
    albedo = std::pow(uint8_t(std::sqrt(0.4f) * 255 + 0.5f) / 255.0f, 2.0f);
    mean = 0;
    auto lunar = sample(plain, spot, 4096);
    for (Sum &s : lunar) mean += s.layer[1].v[0] / s.rays / lunar.size();
    expect("moon bounced off a plain", mean, 0.5f * albedo * 2 * std::sqrt(0.5f), 0.005f);

    World halo;
    box(halo, {0, -500, 0}, {1, 1, 1}, 0);
    halo.moon = unit({0, 1, 1});
    halo.moonPower = 2;
    halo.share = 0.18f;
    float power = 0;
    auto soft = sample(halo, spot, 65536);
    for (Sum &s : soft) {
        V d{s.layer[1].v[1], s.layer[1].v[2], s.layer[1].v[3]};
        power += 4 * dot(d, halo.moon) / s.rays / soft.size();
    }
    expect("moon aureole keeps its energy", power, 2 * 0.18f, 0.005f);
    return good ? 0 : 1;
}

int main(int argc, char **argv) {
    auto begun = std::chrono::steady_clock::now();
    auto lap = [&](const string &what) { printf("%6.1f s  %s\n", std::chrono::duration<double>(std::chrono::steady_clock::now() - begun).count(), what.c_str()); fflush(stdout); };
    if (argc > 1 && string(argv[1]) == "check") return check();
    int samples = argc > 2 ? atoi(argv[2]) : 512, judged = argc > 3 ? atoi(argv[3]) : 512;
    FILE *f = fopen(argv[1], "rb");
    if (!f) { printf("no scene\n"); return 1; }
    auto read = [&](void *p, size_t n) { if (fread(p, 1, n, f) != n) { printf("short scene\n"); exit(1); } };
    World w;
    char magic[4];
    int32_t n[7];
    read(magic, 4);
    if (memcmp(magic, "VSCN", 4)) { printf("not a scene\n"); return 1; }
    read(n, sizeof n);
    float head[12];
    read(head, sizeof head);
    w.moon = {head[0], head[1], head[2]}; w.moonPower = head[3];
    w.moonTint = {head[4], head[5], head[6]}; w.share = head[7];
    w.fireTint = {head[8], head[9], head[10]};
    float level = head[11];
    for (Grid *g : {&w.near, &w.far}) { read(&g->origin, 12); read(&g->step, 12); read(g->n, 12); }
    for (int i = 0; i < n[4]; ++i) { int32_t size; read(&size, 4); string s(size, 0); read(s.data(), size); w.parts.push_back(s); }
    w.owner.resize(n[0]); read(w.owner.data(), n[0]);
    w.tones.resize(size_t(n[0]) * 4); read(w.tones.data(), w.tones.size());
    w.points.resize(size_t(n[0]) * 3); read(w.points.data(), w.points.size() * 12);
    for (int i = 0; i < n[1]; ++i) { float v[8]; read(v, sizeof v); w.fires.push_back({{v[0], v[1], v[2]}, v[4], v[5]}); }
    w.skyW = n[2]; w.skyH = n[3];
    w.sky.resize(size_t(n[2]) * n[3]); read(w.sky.data(), w.sky.size() * 12);
    vector<V> env(size_t(n[2]) * n[3]); read(env.data(), env.size() * 12);
    for (int i = 0; i < n[5]; ++i) { char name[32]; float v[12]; read(name, 32); read(v, sizeof v); w.lenses.push_back({string(name), {v[0], v[1], v[2]}, {v[3], v[4], v[5]}, {v[6], v[7], v[8]}, {v[9], v[10], v[11]}}); }
    fclose(f);
    w.even.resize(env.size());
    spread(w.skyH, 1, [&](int a, int b) {
        for (int j = a; j < b; ++j) for (int i = 0; i < w.skyW; ++i) {
            float t = (j + 0.5f) / w.skyH * 3.14159265f, u = ((i + 0.5f) / w.skyW - 0.5f) * 6.2831853f;
            V d{std::sin(t) * std::cos(u), std::cos(t), std::sin(t) * std::sin(u)}, sum;
            Dice s{mixed(j * w.skyW + i, 3)};
            for (int k = 0; k < 512; ++k) sum += World::look(env, w.skyW, w.skyH, World::cosine(d, s)) * (1 / 512.0f);
            w.even[j * w.skyW + i] = sum;
        }
    });
    w.index();
    lap(std::to_string(n[0]) + " triangles indexed");
    int zero[3] = {0, 0, 0};
    Bake b;
    b.near = settle(probes(w, w.near, zero, w.near.n, samples), w.near.n);
    lap(std::to_string(w.near.cells()) + " near probes, " + std::to_string(b.near.buried) + " buried");
    b.far = settle(probes(w, w.far, zero, w.far.n, samples), w.far.n);
    lap(std::to_string(w.far.cells()) + " far probes, " + std::to_string(b.far.buried) + " buried");
    for (int k = 0; k < 3; ++k) { float l = light(b.near.tint[k]); b.tint[k] = l > 1e-9f ? b.near.tint[k] * (1 / l) : V{1, 1, 1}; }
    b.tint[1] = b.tint[1] * w.moonTint;
    b.tint[2] = b.tint[2] * w.fireTint;
    vector<uint8_t> body;
    for (auto [v, g] : {std::pair<Volume *, Grid *>{&b.near, &w.near}, {&b.far, &w.far}}) {
        size_t base = body.size();
        body.resize(base + size_t(g->cells()) * 32);
        auto *out = reinterpret_cast<uint16_t *>(&body[base]);
        for (int z = 0; z < g->n[2]; ++z) for (int l = 0; l < 4; ++l) for (int y = 0; y < g->n[1]; ++y) for (int x = 0; x < g->n[0]; ++x)
            for (int c = 0; c < 4; ++c) *out++ = half(v->cell[l][(z * g->n[1] + y) * g->n[0] + x].v[c]);
    }
    auto text = [](V v) { char s[96]; snprintf(s, 96, "[%.7g,%.7g,%.7g]", v.x, v.y, v.z); return string(s); };
    auto grid = [&](const Grid &g) { char s[64]; snprintf(s, 64, "[%d,%d,%d]", g.n[0], g.n[1], g.n[2]); return "{\"origin\":" + text(g.origin) + ",\"step\":" + text(g.step) + ",\"count\":" + s + "}"; };
    string changes;
    FILE *points = fopen("out/points.bin", "wb");
    verify(w, b, judged, "", points);
    fclose(points);
    lap("verified");
    for (int part = 2; part < n[4]; ++part) {
        V lo{1e30f, 1e30f, 1e30f}, hi{-1e30f, -1e30f, -1e30f};
        for (int i = 0; i < n[0]; ++i) if (w.owner[i] == part) for (int k = 0; k < 3; ++k) { lo = low(lo, w.points[i * 3 + k]); hi = high(hi, w.points[i * 3 + k]); }
        if (lo.x > hi.x) continue;
        int from[3], size[3];
        float pad[3] = {9, 3, 9};
        bool thin = false;
        for (int c = 0; c < 3; ++c) {
            float a = clampf((lo[c] - pad[c] - w.near.origin[c]) / w.near.step[c], 0, w.near.n[c] - 1), z = clampf((hi[c] + pad[c] - w.near.origin[c]) / w.near.step[c], 0, w.near.n[c] - 1);
            from[c] = int(std::floor(a)); size[c] = int(std::ceil(z)) - from[c] + 1;
            thin = thin || size[c] < 3;
        }
        if (thin) continue;
        w.absent = part;
        Volume after = settle(probes(w, w.near, from, size, samples), size);
        float scale[4] = {1e-6f, 1e-6f, 1e-6f, 1e-6f};
        int count = size[0] * size[1] * size[2];
        vector<Q> delta[4];
        Bake fallen = b;
        for (int l = 0; l < 4; ++l) for (int i = 0; i < count; ++i) {
            int x = i % size[0], y = i / size[0] % size[1], z = i / (size[0] * size[1]);
            int j = ((z + from[2]) * w.near.n[1] + y + from[1]) * w.near.n[0] + x + from[0];
            float rim = 1e9f;
            for (auto [v, c] : {std::pair<int, int>{x, 0}, {z, 2}}) {
                if (from[c] > 0) rim = min(rim, float(v));
                if (from[c] + size[c] < w.near.n[c]) rim = min(rim, float(size[c] - 1 - v));
            }
            Q d = (after.cell[l][i] - b.near.cell[l][j]) * min(1.0f, rim / 3);
            for (float c : d.v) scale[l] = max(scale[l], std::fabs(c));
            delta[l].push_back(d);
            fallen.near.cell[l][j] = b.near.cell[l][j] + d;
        }
        char s[256];
        snprintf(s, 256, "%s{\"name\":\"%s\",\"low\":[%d,%d,%d],\"count\":[%d,%d,%d],\"scale\":[%.7g,%.7g,%.7g,%.7g],\"offset\":%zu}", changes.empty() ? "" : ",", w.parts[part].c_str(), from[0], from[1], from[2], size[0], size[1], size[2], scale[0], scale[1], scale[2], scale[3], body.size());
        changes += s;
        for (int l = 0; l < 4; ++l) for (Q &d : delta[l]) for (float c : d.v) body.push_back(uint8_t(int8_t(std::lround(c / scale[l] * 127))));
        if (part == 2) {
            auto lenses = w.lenses;
            if (!lenses.empty()) w.lenses = {lenses.back()};
            verify(w, b, judged, "-" + w.parts[part] + "-standing-light", nullptr);
            verify(w, fallen, judged, "-" + w.parts[part] + "-fallen-light", nullptr);
            w.lenses = lenses;
        }
        w.absent = -1;
    }
    lap(std::to_string(max(0, n[4] - 2)) + " falls");
    string fires;
    for (Fire &x : w.fires) { char s[160]; snprintf(s, 160, "%s{\"place\":%s,\"power\":%.7g}", fires.empty() ? "" : ",", text(x.place).c_str(), x.power); fires += s; }
    string header = "{\"near\":" + grid(w.near) + ",\"far\":" + grid(w.far) + ",\"tints\":[" + text(b.tint[0]) + "," + text(b.tint[1]) + "," + text(b.tint[2]) + "],\"skyLevel\":" + std::to_string(level) + ",\"fires\":[" + fires + "],\"changes\":[" + changes + "],\"samples\":" + std::to_string(samples) + "}";
    while ((header.size() + 8) % 16) header += ' ';
    uint32_t size = uint32_t(header.size());
    FILE *out = fopen("out/vesper.rad", "wb");
    fwrite("VRAD", 1, 4, out); fwrite(&size, 4, 1, out); fwrite(header.data(), 1, size, out); fwrite(body.data(), 1, body.size(), out);
    fclose(out);
    char s[64];
    snprintf(s, 64, "wrote %.2f MB", (body.size() + size + 8) / 1e6);
    lap(s);
}
