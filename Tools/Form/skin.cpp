#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <functional>
#include <string>
#include <thread>
#include <vector>

using std::string;
using std::vector;

struct V {
    float x = 0, y = 0, z = 0;
};
static V operator+(V a, V b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
static V operator-(V a, V b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
static V operator*(V a, float k) { return {a.x * k, a.y * k, a.z * k}; }
static float dot(V a, V b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static V cross(V a, V b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
static float len(V a) { return std::sqrt(dot(a, a)); }
static V unit(V a) {
    float l = len(a);
    return l > 0 ? a * (1 / l) : V{0, 1, 0};
}

static int workers = 4;
static double now() { return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count(); }
[[noreturn]] static void die(const string& s) {
    fprintf(stderr, "skin: %s\n", s.c_str());
    exit(1);
}

static void spread(size_t n, size_t chunk, const std::function<void(size_t, size_t, int)>& f) {
    std::atomic<size_t> next{0};
    vector<std::thread> crew;
    for (int w = 0; w < workers; w++)
        crew.emplace_back([&, w] {
            for (;;) {
                size_t a = next.fetch_add(chunk);
                if (a >= n) return;
                f(a, std::min(n, a + chunk), w);
            }
        });
    for (auto& t : crew) t.join();
}

static uint64_t pack(int x, int y, int z) { return (uint64_t(uint32_t(x + (1 << 20)) & 0x1fffff) << 42) | (uint64_t(uint32_t(y + (1 << 20)) & 0x1fffff) << 21) | (uint32_t(z + (1 << 20)) & 0x1fffff); }
static uint64_t keyOf(V p, float cell) { return pack(int(std::floor(p.x / cell)), int(std::floor(p.y / cell)), int(std::floor(p.z / cell))); }
static uint64_t mix(uint64_t k) {
    k ^= k >> 31;
    k *= 0x9e3779b97f4a7c15ull;
    return k ^ (k >> 29);
}

struct Lookup {
    vector<uint64_t> key;
    vector<uint32_t> value;
    uint64_t mask = 0;
    void open(size_t n) {
        size_t s = 16;
        while (s < n * 2) s *= 2;
        key.assign(s, ~0ull);
        value.assign(s, 0);
        mask = s - 1;
    }
    void put(uint64_t k, uint32_t v) {
        size_t i = mix(k) & mask;
        while (key[i] != ~0ull) i = (i + 1) & mask;
        key[i] = k;
        value[i] = v;
    }
    uint32_t get(uint64_t k) const {
        size_t i = mix(k) & mask;
        while (key[i] != ~0ull) {
            if (key[i] == k) return value[i];
            i = (i + 1) & mask;
        }
        return ~0u;
    }
};

static void sortKeys(vector<std::pair<uint64_t, uint32_t>>& a) {
    size_t n = a.size();
    size_t parts = size_t(workers);
    vector<size_t> cut;
    for (size_t i = 0; i <= parts; i++) cut.push_back(n * i / parts);
    spread(parts, 1, [&](size_t i, size_t, int) { std::sort(a.begin() + long(cut[i]), a.begin() + long(cut[i + 1])); });
    while (cut.size() > 2) {
        vector<size_t> next;
        size_t pairs = (cut.size() - 1) / 2;
        spread(pairs, 1, [&](size_t i, size_t, int) { std::inplace_merge(a.begin() + long(cut[2 * i]), a.begin() + long(cut[2 * i + 1]), a.begin() + long(cut[2 * i + 2])); });
        for (size_t i = 0; i < cut.size(); i += 2) next.push_back(cut[i]);
        if (next.back() != n) next.push_back(n);
        cut = next;
    }
}

struct Cells {
    float size = 1;
    vector<uint32_t> start;
    vector<uint64_t> key;
    Lookup look;
};

static Cells gather(vector<V>& p, float size) {
    vector<std::pair<uint64_t, uint32_t>> a(p.size());
    spread(p.size(), 1 << 16, [&](size_t i, size_t e, int) {
        for (; i < e; i++) a[i] = {keyOf(p[i], size), uint32_t(i)};
    });
    sortKeys(a);
    vector<V> q(p.size());
    Cells c;
    c.size = size;
    for (size_t i = 0; i < a.size(); i++) {
        q[i] = p[a[i].second];
        if (!i || a[i].first != a[i - 1].first) c.start.push_back(uint32_t(i)), c.key.push_back(a[i].first);
    }
    c.start.push_back(uint32_t(p.size()));
    p.swap(q);
    c.look.open(c.key.size());
    for (size_t i = 0; i < c.key.size(); i++) c.look.put(c.key[i], uint32_t(i));
    return c;
}

template <class F> static void around(const Cells& c, const vector<V>& p, V at, float r, F f) {
    int x0 = int(std::floor((at.x - r) / c.size)), x1 = int(std::floor((at.x + r) / c.size));
    int y0 = int(std::floor((at.y - r) / c.size)), y1 = int(std::floor((at.y + r) / c.size));
    int z0 = int(std::floor((at.z - r) / c.size)), z1 = int(std::floor((at.z + r) / c.size));
    for (int x = x0; x <= x1; x++)
        for (int y = y0; y <= y1; y++)
            for (int z = z0; z <= z1; z++) {
                uint32_t q = c.look.get(pack(x, y, z));
                if (q == ~0u) continue;
                for (uint32_t i = c.start[q]; i < c.start[q + 1]; i++) {
                    V d = p[i] - at;
                    float s = dot(d, d);
                    if (s <= r * r) f(i, d, s);
                }
            }
}

static vector<V> thin(vector<V> p, float cell) {
    Cells c = gather(p, cell);
    vector<V> q(c.key.size());
    spread(q.size(), 4096, [&](size_t i, size_t e, int) {
        for (; i < e; i++) {
            double x = 0, y = 0, z = 0;
            for (uint32_t k = c.start[i]; k < c.start[i + 1]; k++) x += p[k].x, y += p[k].y, z += p[k].z;
            double n = c.start[i + 1] - c.start[i];
            q[i] = {float(x / n), float(y / n), float(z / n)};
        }
    });
    return q;
}

static V smallest(const double m[6], double& flat) {
    double a[3][3] = {{m[0], m[1], m[2]}, {m[1], m[3], m[4]}, {m[2], m[4], m[5]}}, v[3][3] = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}};
    for (int s = 0; s < 12; s++) {
        double off = a[0][1] * a[0][1] + a[0][2] * a[0][2] + a[1][2] * a[1][2];
        if (off < 1e-24) break;
        for (int i = 0; i < 2; i++)
            for (int j = i + 1; j < 3; j++) {
                if (std::fabs(a[i][j]) < 1e-30) continue;
                double t = (a[j][j] - a[i][i]) / (2 * a[i][j]);
                t = (t >= 0 ? 1 : -1) / (std::fabs(t) + std::sqrt(t * t + 1));
                double c = 1 / std::sqrt(t * t + 1), q = t * c;
                for (int k = 0; k < 3; k++) {
                    double x = a[k][i], y = a[k][j];
                    a[k][i] = c * x - q * y, a[k][j] = q * x + c * y;
                }
                for (int k = 0; k < 3; k++) {
                    double x = a[i][k], y = a[j][k];
                    a[i][k] = c * x - q * y, a[j][k] = q * x + c * y;
                }
                for (int k = 0; k < 3; k++) {
                    double x = v[k][i], y = v[k][j];
                    v[k][i] = c * x - q * y, v[k][j] = q * x + c * y;
                }
            }
    }
    int b = 0;
    for (int i = 1; i < 3; i++)
        if (a[i][i] < a[b][b]) b = i;
    double sum = a[0][0] + a[1][1] + a[2][2];
    flat = sum > 0 ? a[b][b] / sum : 0;
    return unit({float(v[0][b]), float(v[1][b]), float(v[2][b])});
}

struct Union {
    vector<uint32_t> up;
    vector<uint8_t> sign;
    vector<uint32_t> size;
    explicit Union(size_t n) : up(n), sign(n, 0), size(n, 1) {
        for (size_t i = 0; i < n; i++) up[i] = uint32_t(i);
    }
    std::pair<uint32_t, uint8_t> find(uint32_t a) {
        uint32_t r = a;
        uint8_t s = 0;
        while (up[r] != r) s ^= sign[r], r = up[r];
        uint8_t left = s;
        while (up[a] != a) {
            uint32_t n = up[a];
            uint8_t q = sign[a];
            up[a] = r, sign[a] = left;
            left ^= q;
            a = n;
        }
        return {r, s};
    }
    bool join(uint32_t a, uint32_t b, uint8_t flip) {
        auto [ra, sa] = find(a);
        auto [rb, sb] = find(b);
        if (ra == rb) return false;
        if (size[ra] < size[rb]) std::swap(ra, rb);
        up[rb] = ra;
        sign[rb] = sa ^ sb ^ flip;
        size[ra] += size[rb];
        return true;
    }
};

int main(int argc, char** argv) {
    string in, out;
    float h = 0.1f, step = 0, reach = 2, keep = 0.01f;
    V outward{0, 1, 0};
    int land = 1;
    for (int i = 1; i < argc; i++) {
        string a = argv[i];
        auto val = [&] {
            if (++i >= argc) die(a + " needs a value");
            return string(argv[i]);
        };
        if (a == "--cell") h = strtof(val().c_str(), nullptr);
        else if (a == "--thin") step = strtof(val().c_str(), nullptr);
        else if (a == "--reach") reach = strtof(val().c_str(), nullptr);
        else if (a == "--keep") keep = strtof(val().c_str(), nullptr);
        else if (a == "--threads") workers = atoi(val().c_str());
        else if (a == "--built") land = 0;
        else if (a == "--out") {
            if (sscanf(val().c_str(), "%f,%f,%f", &outward.x, &outward.y, &outward.z) != 3) die("--out x,y,z");
        } else if (in.empty()) in = a;
        else out = a;
    }
    if (out.empty()) die("skin <points.f32> <out.vmsh> --cell 0.1 [--thin 0.07] [--reach 2] [--out x,y,z] [--keep 0.01] [--built]");
    if (step <= 0) step = h * 0.7f;
    double t0 = now();
    FILE* f = fopen(in.c_str(), "rb");
    if (!f) die("cannot open " + in);
    fseek(f, 0, SEEK_END);
    size_t n = size_t(ftell(f)) / 12;
    fseek(f, 0, SEEK_SET);
    vector<V> p(n);
    if (fread(p.data(), 12, n, f) != n) die("short file");
    fclose(f);
    size_t before = n;
    p = thin(std::move(p), step);

    float rn = 3.2f * step;
    Cells c = gather(p, rn);
    n = p.size();
    vector<V> normal(n);
    vector<float> wide(n, 0);
    vector<std::array<uint32_t, 8>> beside(n);
    spread(n, 2048, [&](size_t i, size_t e, int) {
        vector<std::pair<float, uint32_t>> near;
        for (; i < e; i++) {
            float r = rn;
            for (int go = 0; go < 4; go++, r *= 1.7f) {
                near.clear();
                around(c, p, p[i], r, [&](uint32_t k, V, float s) {
                    if (k != i) near.push_back({s, k});
                });
                if (near.size() >= 12) break;
            }
            beside[i].fill(~0u);
            if (near.size() < 6) continue;
            size_t k = std::min<size_t>(near.size(), 24);
            std::nth_element(near.begin(), near.begin() + long(k - 1), near.end());
            near.resize(k);
            std::sort(near.begin(), near.end());
            wide[i] = std::sqrt(near[std::min<size_t>(k - 1, 7)].first);
            double mx = 0, my = 0, mz = 0;
            for (auto& q : near) mx += p[q.second].x - p[i].x, my += p[q.second].y - p[i].y, mz += p[q.second].z - p[i].z;
            mx /= double(k), my /= double(k), mz /= double(k);
            double m[6] = {};
            for (auto& q : near) {
                double x = p[q.second].x - p[i].x - mx, y = p[q.second].y - p[i].y - my, z = p[q.second].z - p[i].z - mz;
                m[0] += x * x, m[1] += x * y, m[2] += x * z, m[3] += y * y, m[4] += y * z, m[5] += z * z;
            }
            double flat;
            normal[i] = smallest(m, flat);
            for (size_t q = 0; q < 8 && q < k; q++) beside[i][q] = near[q].second;
        }
    });
    double t1 = now();

    struct Edge {
        float w;
        uint32_t a, b;
    };
    vector<Edge> edges;
    edges.reserve(n * 5);
    for (size_t i = 0; i < n; i++)
        for (uint32_t k : beside[i])
            if (k != ~0u && (i < k || std::find(beside[k].begin(), beside[k].end(), uint32_t(i)) == beside[k].end())) edges.push_back({1 - std::fabs(dot(normal[i], normal[k])), uint32_t(i), k});
    vector<uint32_t> bucket(1025, 0);
    for (auto& e : edges) bucket[size_t(std::min(1023.f, std::max(0.f, std::sqrt(e.w) * 1023))) + 1]++;
    for (size_t i = 1; i < bucket.size(); i++) bucket[i] += bucket[i - 1];
    vector<uint32_t> order(edges.size());
    for (size_t i = 0; i < edges.size(); i++) order[bucket[size_t(std::min(1023.f, std::max(0.f, std::sqrt(edges[i].w) * 1023)))]++] = uint32_t(i);
    Union group(n);
    for (uint32_t i : order) group.join(edges[i].a, edges[i].b, dot(normal[edges[i].a], normal[edges[i].b]) < 0);
    vector<double> vote(n, 0);
    V up = unit(outward);
    vector<uint32_t> root(n);
    for (size_t i = 0; i < n; i++) {
        auto [r, s] = group.find(uint32_t(i));
        root[i] = r;
        if (s) normal[i] = normal[i] * -1;
        vote[r] += dot(normal[i], up);
    }
    size_t biggest = 0;
    for (size_t i = 0; i < n; i++) biggest = std::max<size_t>(biggest, group.size[i] * size_t(group.up[i] == i));
    size_t lost = 0;
    vector<uint8_t> used(n, 1);
    for (size_t i = 0; i < n; i++) {
        if (vote[root[i]] < 0) normal[i] = normal[i] * -1;
        if (wide[i] == 0 || group.size[root[i]] < size_t(double(biggest) * keep * 0.1) || group.size[root[i]] < 60) used[i] = 0, lost++;
    }
    double t2 = now();

    float block = h * 8, far = std::min(reach * h * 2, block);
    vector<V> q, m;
    vector<float> r;
    for (size_t i = 0; i < n; i++)
        if (used[i]) q.push_back(p[i]), m.push_back(normal[i]), r.push_back(std::min(far, std::max(1.8f * h, wide[i] * 1.5f)));
    vector<std::pair<uint64_t, uint32_t>> want;
    for (size_t i = 0; i < q.size(); i++) {
        int a[3] = {int(std::floor((q[i].x - r[i]) / block)), int(std::floor((q[i].y - r[i]) / block)), int(std::floor((q[i].z - r[i]) / block))};
        int b[3] = {int(std::floor((q[i].x + r[i]) / block)), int(std::floor((q[i].y + r[i]) / block)), int(std::floor((q[i].z + r[i]) / block))};
        for (int x = a[0]; x <= b[0]; x++)
            for (int y = a[1]; y <= b[1]; y++)
                for (int z = a[2]; z <= b[2]; z++) want.push_back({pack(x, y, z), uint32_t(i)});
    }
    sortKeys(want);
    vector<uint64_t> blockKey;
    vector<uint32_t> blockStart;
    for (size_t i = 0; i < want.size(); i++)
        if (!i || want[i].first != want[i - 1].first) blockKey.push_back(want[i].first), blockStart.push_back(uint32_t(i));
    blockStart.push_back(uint32_t(want.size()));
    size_t bs = blockKey.size();
    Lookup blocks;
    blocks.open(bs);
    for (size_t i = 0; i < bs; i++) blocks.put(blockKey[i], uint32_t(i));
    auto corner = [&](uint64_t k, int& x, int& y, int& z) {
        x = int((k >> 42) & 0x1fffff) - (1 << 20), y = int((k >> 21) & 0x1fffff) - (1 << 20), z = int(k & 0x1fffff) - (1 << 20);
    };
    const float none = 1e9f;
    vector<float> field(bs * 512, none);
    spread(bs, 64, [&](size_t b, size_t e, int) {
        float w[512], d[512];
        for (; b < e; b++) {
            std::fill(w, w + 512, 0.f);
            std::fill(d, d + 512, 0.f);
            int bx, by, bz;
            corner(blockKey[b], bx, by, bz);
            for (uint32_t i = blockStart[b]; i < blockStart[b + 1]; i++) {
                uint32_t k = want[i].second;
                float g = r[k];
                V at = q[k] - V{float(bx) * block, float(by) * block, float(bz) * block};
                int x0 = std::max(0, int(std::ceil((at.x - g) / h))), x1 = std::min(7, int(std::floor((at.x + g) / h)));
                int y0 = std::max(0, int(std::ceil((at.y - g) / h))), y1 = std::min(7, int(std::floor((at.y + g) / h)));
                int z0 = std::max(0, int(std::ceil((at.z - g) / h))), z1 = std::min(7, int(std::floor((at.z + g) / h)));
                for (int x = x0; x <= x1; x++)
                    for (int y = y0; y <= y1; y++)
                        for (int z = z0; z <= z1; z++) {
                            V o = V{float(x) * h, float(y) * h, float(z) * h} - at;
                            float s = dot(o, o) / (g * g);
                            if (s >= 1) continue;
                            float t = 1 - s;
                            t = t * t * t * t * (1.8f * h * 1.8f * h) / (g * g);
                            size_t c2 = size_t(x * 64 + y * 8 + z);
                            w[c2] += t;
                            d[c2] += t * dot(o, m[k]);
                        }
            }
            for (size_t i = 0; i < 512; i++)
                if (w[i] > 1e-4f) field[b * 512 + i] = d[i] / w[i];
        }
    });
    double t3 = now();

    vector<uint32_t> cellVertex(bs * 512, ~0u);
    vector<V> verts;
    vector<vector<std::pair<uint32_t, V>>> made(static_cast<size_t>(workers));
    auto sample = [&](size_t b, const uint32_t near[8], int x, int y, int z) {
        int k = (x > 7) * 4 + (y > 7) * 2 + (z > 7);
        size_t at = k ? near[k] : b;
        if (at == ~0u) return none;
        return field[at * 512 + size_t((x & 7) * 64 + (y & 7) * 8 + (z & 7))];
    };
    spread(bs, 256, [&](size_t b, size_t e, int who) {
        for (; b < e; b++) {
            int bx, by, bz;
            corner(blockKey[b], bx, by, bz);
            uint32_t near[8];
            for (int k = 0; k < 8; k++) near[k] = blocks.get(pack(bx + (k >> 2), by + ((k >> 1) & 1), bz + (k & 1)));
            for (int x = 0; x < 8; x++)
                for (int y = 0; y < 8; y++)
                    for (int z = 0; z < 8; z++) {
                        float v[8];
                        int in2 = 0;
                        bool whole = true;
                        for (int k = 0; k < 8 && whole; k++) {
                            v[k] = sample(b, near, x + (k >> 2), y + ((k >> 1) & 1), z + (k & 1));
                            whole = v[k] < none * 0.5f;
                            in2 += v[k] < 0;
                        }
                        if (!whole || in2 == 0 || in2 == 8) continue;
                        V sum;
                        float count = 0;
                        for (int k = 0; k < 8; k++)
                            for (int axis = 4; axis; axis >>= 1) {
                                if (k & axis) continue;
                                int o = k | axis;
                                if ((v[k] < 0) == (v[o] < 0)) continue;
                                float t = v[k] / (v[k] - v[o]);
                                V at{float(k >> 2), float((k >> 1) & 1), float(k & 1)};
                                if (axis == 4) at.x = t;
                                else if (axis == 2) at.y = t;
                                else at.z = t;
                                sum = sum + at;
                                count++;
                            }
                        sum = sum * (1 / count);
                        V at{(float(bx * 8 + x) + sum.x) * h, (float(by * 8 + y) + sum.y) * h, (float(bz * 8 + z) + sum.z) * h};
                        made[size_t(who)].push_back({uint32_t(b * 512 + size_t(x * 64 + y * 8 + z)), at});
                    }
        }
    });
    for (auto& a : made)
        for (auto& v : a) cellVertex[v.first] = uint32_t(verts.size()), verts.push_back(v.second);
    vector<vector<std::array<uint32_t, 3>>> faces(static_cast<size_t>(workers));
    spread(bs, 256, [&](size_t b, size_t e, int who) {
        auto& list = faces[size_t(who)];
        for (; b < e; b++) {
            int bx, by, bz;
            corner(blockKey[b], bx, by, bz);
            uint32_t near[8], back[8];
            for (int k = 0; k < 8; k++) {
                near[k] = blocks.get(pack(bx + (k >> 2), by + ((k >> 1) & 1), bz + (k & 1)));
                back[k] = blocks.get(pack(bx - (k >> 2), by - ((k >> 1) & 1), bz - (k & 1)));
            }
            auto cell = [&](int x, int y, int z) {
                int k = (x < 0) * 4 + (y < 0) * 2 + (z < 0);
                size_t at = k ? back[k] : b;
                if (at == ~0u) return ~0u;
                return cellVertex[at * 512 + size_t((x & 7) * 64 + (y & 7) * 8 + (z & 7))];
            };
            for (int x = 0; x < 8; x++)
                for (int y = 0; y < 8; y++)
                    for (int z = 0; z < 8; z++) {
                        float a = sample(b, near, x, y, z);
                        if (a > none * 0.5f) continue;
                        for (int axis = 0; axis < 3; axis++) {
                            float o = sample(b, near, x + (axis == 0), y + (axis == 1), z + (axis == 2));
                            if (o > none * 0.5f || (a < 0) == (o < 0)) continue;
                            uint32_t v[4];
                            if (axis == 0) v[0] = cell(x, y - 1, z - 1), v[1] = cell(x, y, z - 1), v[2] = cell(x, y, z), v[3] = cell(x, y - 1, z);
                            else if (axis == 1) v[0] = cell(x - 1, y, z - 1), v[1] = cell(x - 1, y, z), v[2] = cell(x, y, z), v[3] = cell(x, y, z - 1);
                            else v[0] = cell(x - 1, y - 1, z), v[1] = cell(x, y - 1, z), v[2] = cell(x, y, z), v[3] = cell(x - 1, y, z);
                            if (v[0] == ~0u || v[1] == ~0u || v[2] == ~0u || v[3] == ~0u) continue;
                            if (a >= 0) std::swap(v[1], v[3]);
                            V d1 = verts[v[2]] - verts[v[0]], d2 = verts[v[3]] - verts[v[1]];
                            if (dot(d1, d1) <= dot(d2, d2)) list.push_back({v[0], v[1], v[2]}), list.push_back({v[0], v[2], v[3]});
                            else list.push_back({v[0], v[1], v[3]}), list.push_back({v[1], v[2], v[3]});
                        }
                    }
        }
    });
    vector<std::array<uint32_t, 3>> tri;
    for (auto& a : faces) tri.insert(tri.end(), a.begin(), a.end());

    Union piece(verts.size());
    for (auto& t : tri) piece.join(t[0], t[1], 0), piece.join(t[1], t[2], 0);
    size_t most = 0;
    for (size_t i = 0; i < verts.size(); i++) most = std::max<size_t>(most, piece.size[piece.find(uint32_t(i)).first]);
    vector<uint32_t> fresh(verts.size(), ~0u);
    vector<V> kept;
    vector<std::array<uint32_t, 3>> last;
    for (auto& t : tri) {
        if (double(piece.size[piece.find(t[0]).first]) < double(most) * keep) continue;
        for (auto& v : t) {
            if (fresh[v] == ~0u) fresh[v] = uint32_t(kept.size()), kept.push_back(verts[v]);
            v = fresh[v];
        }
        last.push_back(t);
    }
    double t4 = now();
    f = fopen(out.c_str(), "wb");
    if (!f) die("cannot write " + out);
    uint32_t head[2] = {uint32_t(kept.size()), uint32_t(last.size())};
    fwrite("VMSH", 1, 4, f);
    fwrite(head, 4, 2, f);
    vector<double> dp(kept.size() * 3);
    V low{1e9f, 1e9f, 1e9f}, high{-1e9f, -1e9f, -1e9f};
    for (size_t i = 0; i < kept.size(); i++) {
        V v = kept[i];
        dp[i * 3] = v.x, dp[i * 3 + 1] = v.y, dp[i * 3 + 2] = v.z;
        low = {std::min(low.x, v.x), std::min(low.y, v.y), std::min(low.z, v.z)};
        high = {std::max(high.x, v.x), std::max(high.y, v.y), std::max(high.z, v.z)};
    }
    fwrite(dp.data(), 8, dp.size(), f);
    fwrite(last.data(), 12, last.size(), f);
    vector<uint8_t> kinds(last.size(), 0);
    vector<int32_t> tags(last.size(), 0);
    fwrite(kinds.data(), 1, kinds.size(), f);
    fwrite(tags.data(), 4, tags.size(), f);
    fclose(f);
    string stem = out.substr(0, out.size() - 5), name = stem.substr(stem.find_last_of('/') + 1);
    f = fopen((stem + ".names").c_str(), "w");
    if (f) fprintf(f, land ? "kind 0 cliff land\ntag 0 %s scan\n" : "kind 0 wall_face built\ntag 0 %s scan\n", name.c_str()), fclose(f);
    double area = 0;
    for (auto& t : last) area += 0.5 * double(len(cross(kept[t[1]] - kept[t[0]], kept[t[2]] - kept[t[0]])));
    printf("%s  %zu points, %zu kept, %zu loose, %zu blocks, %zu triangles, %.0f m2  box %.1f %.1f %.1f to %.1f %.1f %.1f  normals %.1f turn %.1f field %.1f mesh %.1f s\n", out.c_str(), before, n, lost, bs, last.size(), area, low.x, low.y, low.z, high.x, high.y, high.z, t1 - t0, t2 - t1, t3 - t2, t4 - t3);
}
