#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <map>
#include <sstream>
#include <string>
#include <thread>
#include <atomic>
#include <unordered_map>
#include <vector>
using std::string; using std::vector;
struct V { float x = 0, y = 0, z = 0; };
static V operator+(V a, V b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
static V operator-(V a, V b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
static V operator*(V a, float s) { return {a.x * s, a.y * s, a.z * s}; }
static float dot(V a, V b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static V cross(V a, V b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
static V unit(V a) { float l = std::sqrt(dot(a, a)); return l > 0 ? a * (1 / l) : V{0, 1, 0}; }
static float at(const V& a, int k) { return k == 0 ? a.x : k == 1 ? a.y : a.z; }

struct Node { V lo, hi; int first = 0, count = 0, right = 0; };
struct Plane { V n; float c; };
struct Scene {
    vector<V> p; vector<int> t; vector<uint8_t> kind, sharp; vector<int> tag; vector<Node> nodes; vector<int> order; vector<V> normal;
    void figure(V foot) {
        auto lathe = [&](V base, vector<std::pair<float, float>> rings) {
            int n = 10, start = p.size();
            for (auto [y, r] : rings) for (int i = 0; i < n; i++) p.push_back(base + V{r * std::cos(i * 6.2831853f / n), y, r * 0.72f * std::sin(i * 6.2831853f / n)});
            for (size_t k = 0; k + 1 < rings.size(); k++) for (int i = 0; i < n; i++) {
                int a = start + k * n + i, b = start + k * n + (i + 1) % n, c = a + n, d = b + n;
                for (int v : {a, c, b, b, c, d}) t.push_back(v);
                kind.push_back(250); kind.push_back(250); tag.push_back(0); tag.push_back(0);
            }
        };
        lathe(foot + V{-0.1f, 0, 0}, {{0, 0.001f}, {0, 0.08f}, {0.5f, 0.07f}, {0.9f, 0.09f}, {0.92f, 0.001f}});
        lathe(foot + V{0.1f, 0, 0}, {{0, 0.001f}, {0, 0.08f}, {0.5f, 0.07f}, {0.9f, 0.09f}, {0.92f, 0.001f}});
        lathe(foot, {{0.85f, 0.001f}, {0.86f, 0.17f}, {1.1f, 0.16f}, {1.42f, 0.23f}, {1.5f, 0.12f}, {1.54f, 0.06f}, {1.56f, 0.09f}, {1.68f, 0.11f}, {1.77f, 0.07f}, {1.8f, 0.001f}});
    }
    void load(const string& path) {
        std::ifstream f(path, std::ios::binary); char m[4]; uint32_t nv, nf; f.read(m, 4); f.read((char*)&nv, 4); f.read((char*)&nf, 4);
        if (!f) { fprintf(stderr, "missing %s\n", path.c_str()); exit(1); }
        vector<double> q(3 * nv); f.read((char*)q.data(), 24ull * nv); p.resize(nv); for (uint32_t i = 0; i < nv; i++) p[i] = {(float)q[3 * i], (float)q[3 * i + 1], (float)q[3 * i + 2]};
        t.resize(3 * nf); f.read((char*)t.data(), 12ull * nf); kind.resize(nf); f.read((char*)kind.data(), nf); tag.resize(nf); f.read((char*)tag.data(), 4ull * nf);
    }
    void finish() {
        int n = t.size() / 3; normal.resize(n); sharp.assign(n, 0);
        for (int i = 0; i < n; i++) normal[i] = unit(cross(p[t[3 * i + 1]] - p[t[3 * i]], p[t[3 * i + 2]] - p[t[3 * i]]));
        std::unordered_map<uint64_t, int> seen; seen.reserve(t.size());
        for (int h = 0; h < 3 * n; h++) {
            uint64_t a = t[h], b = t[h % 3 == 2 ? h - 2 : h + 1], key = std::min(a, b) << 32 | std::max(a, b);
            auto it = seen.find(key); if (it == seen.end()) { seen[key] = h; continue; }
            int g = it->second; if (dot(normal[g / 3], normal[h / 3]) < 0.97f || kind[g / 3] != kind[h / 3]) { sharp[g / 3] |= 1 << (g % 3); sharp[h / 3] |= 1 << (h % 3); }
        }
        order.resize(n); for (int i = 0; i < n; i++) order[i] = i;
        vector<V> mid(n); for (int i = 0; i < n; i++) mid[i] = (p[t[3 * i]] + p[t[3 * i + 1]] + p[t[3 * i + 2]]) * (1 / 3.f);
        nodes.reserve(2 * n); split(0, n, mid);
    }
    int split(int a, int b, vector<V>& mid) {
        int id = nodes.size(); nodes.push_back({}); V lo{1e9f, 1e9f, 1e9f}, hi{-1e9f, -1e9f, -1e9f}, l2 = lo, h2 = hi;
        for (int i = a; i < b; i++) { for (int k = 0; k < 3; k++) { V q = p[t[3 * order[i] + k]]; lo = {std::min(lo.x, q.x), std::min(lo.y, q.y), std::min(lo.z, q.z)}; hi = {std::max(hi.x, q.x), std::max(hi.y, q.y), std::max(hi.z, q.z)}; }
            V q = mid[order[i]]; l2 = {std::min(l2.x, q.x), std::min(l2.y, q.y), std::min(l2.z, q.z)}; h2 = {std::max(h2.x, q.x), std::max(h2.y, q.y), std::max(h2.z, q.z)}; }
        nodes[id].lo = lo; nodes[id].hi = hi;
        if (b - a <= 4) { nodes[id].first = a; nodes[id].count = b - a; return id; }
        V d = h2 - l2; int ax = d.x > d.y ? (d.x > d.z ? 0 : 2) : (d.y > d.z ? 1 : 2); float half = (at(l2, ax) + at(h2, ax)) * 0.5f;
        int m = std::partition(order.begin() + a, order.begin() + b, [&](int i) { return at(mid[i], ax) < half; }) - order.begin();
        if (m == a || m == b) { m = (a + b) / 2; std::nth_element(order.begin() + a, order.begin() + m, order.begin() + b, [&](int i, int j) { return at(mid[i], ax) < at(mid[j], ax); }); }
        split(a, m, mid); int r = split(m, b, mid); nodes[id].right = r; return id;
    }
    bool hit(V o, V d, float far, float& best, int& face, float& bu, float& bv, const vector<Plane>& cut, bool any) const {
        V inv{1 / (d.x == 0 ? 1e-12f : d.x), 1 / (d.y == 0 ? 1e-12f : d.y), 1 / (d.z == 0 ? 1e-12f : d.z)}; int stack[96], n = 0; stack[n++] = 0; best = far; face = -1;
        while (n) {
            int id = stack[--n]; const Node& b = nodes[id];
            float x0 = (b.lo.x - o.x) * inv.x, x1 = (b.hi.x - o.x) * inv.x, y0 = (b.lo.y - o.y) * inv.y, y1 = (b.hi.y - o.y) * inv.y, z0 = (b.lo.z - o.z) * inv.z, z1 = (b.hi.z - o.z) * inv.z;
            float a = std::max({std::min(x0, x1), std::min(y0, y1), std::min(z0, z1), 0.f}), e = std::min({std::max(x0, x1), std::max(y0, y1), std::max(z0, z1), best});
            if (a > e) continue;
            if (!b.count) { stack[n++] = b.right; stack[n++] = id + 1; continue; }
            for (int i = b.first; i < b.first + b.count; i++) {
                int f = order[i]; V A = p[t[3 * f]], e1 = p[t[3 * f + 1]] - A, e2 = p[t[3 * f + 2]] - A, h = cross(d, e2); float det = dot(e1, h); if (std::fabs(det) < 1e-12f) continue;
                float iv = 1 / det; V s = o - A; float u = dot(s, h) * iv; if (u < 0 || u > 1) continue; V q = cross(s, e1); float v = dot(d, q) * iv; if (v < 0 || u + v > 1) continue;
                float w = dot(e2, q) * iv; if (w < 1e-4f || w >= best) continue;
                bool gone = false; V at = o + d * w; for (auto& c : cut) if (dot(at, c.n) > c.c) { gone = true; break; } if (gone) continue;
                best = w; face = f; bu = u; bv = v; if (any) return true;
            }
        }
        return face >= 0;
    }
};
static void png(const string& path, int w, int h, const vector<uint8_t>& rgb) {
    std::ofstream o(path, std::ios::binary); static uint32_t table[256]; if (!table[1]) for (uint32_t i = 0; i < 256; i++) { uint32_t c = i; for (int k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320u ^ (c >> 1) : c >> 1; table[i] = c; }
    auto be = [](uint32_t v) { return string{(char)(v >> 24), (char)(v >> 16), (char)(v >> 8), (char)v}; };
    auto chunk = [&](string type, const string& data) { string b = type + data; uint32_t c = ~0u; for (uint8_t q : b) c = table[(c ^ q) & 255] ^ (c >> 8); o << be(data.size()) << b << be(~c); };
    o << string("\x89PNG\r\n\x1a\n", 8); chunk("IHDR", be(w) + be(h) + string("\x08\x02\0\0\0", 5));
    string raw; for (int y = 0; y < h; y++) { raw += '\0'; raw.append((const char*)&rgb[3ull * w * y], 3 * w); }
    string z = "\x78\x01"; uint32_t a = 1, b = 0; for (uint8_t c : raw) { a = (a + c) % 65521; b = (b + a) % 65521; }
    for (size_t i = 0; i < raw.size(); i += 65535) { uint16_t n = std::min<size_t>(65535, raw.size() - i), m = ~n; z += i + n == raw.size() ? '\1' : '\0'; z += (char)n; z += (char)(n >> 8); z += (char)m; z += (char)(m >> 8); z.append(raw, i, n); }
    z += be(b << 16 | a); chunk("IDAT", z); chunk("IEND", "");
}
struct View { string name; V eye, look; float lens = 45; vector<Plane> cut; vector<V> men; float lamp = 0, ortho = 0; };
int main(int argc, char** argv) {
    if (argc < 4) { puts("look <mesh.vmsh> <views file> <out folder> [name,name|all] [clay|wire|both] [left|right] [width]"); return 64; }
    string want = argc > 4 ? argv[4] : "all", mode = argc > 5 ? argv[5] : "clay", side = argc > 6 ? argv[6] : "left"; int W = argc > 7 ? atoi(argv[7]) : 1400, H = W * 9 / 16;
    vector<View> views; std::ifstream vf(argv[2]); string line;
    while (std::getline(vf, line)) {
        std::istringstream s(line); View v; if (!(s >> v.name >> v.eye.x >> v.eye.y >> v.eye.z >> v.look.x >> v.look.y >> v.look.z >> v.lens)) continue; string w;
        while (s >> w) { if (w == "cut") { Plane c; s >> c.n.x >> c.n.y >> c.n.z >> c.c; v.cut.push_back(c); } else if (w == "man") { V m; s >> m.x >> m.y >> m.z; v.men.push_back(m); } else if (w == "lamp") s >> v.lamp; else if (w == "ortho") s >> v.ortho; }
        { float up = getenv("LIFT") ? atof(getenv("LIFT")) : 5; v.eye.y += up; v.look.y += up; for (auto& m : v.men) m.y += up; for (auto& c : v.cut) c.c += up * c.n.y; }
        if (want != "all") { string all = "," + want + ","; bool ok = all.find("," + v.name + ",") != string::npos; for (size_t i = 0; !ok && i < want.size();) { size_t j = want.find(',', i); if (j == string::npos) j = want.size(); string q = want.substr(i, j - i); if (!q.empty() && q.back() == '*' && v.name.rfind(q.substr(0, q.size() - 1), 0) == 0) ok = true; i = j + 1; } if (!ok) continue; }
        views.push_back(v);
    }
    Scene s; s.load(argv[1]); for (auto& v : views) for (V m : v.men) s.figure(m); s.finish();
    V sun = unit(side == "left" ? V{-0.62f, 0.62f, 0.55f} : V{0.7f, 0.6f, 0.35f}); if (side == "north") sun = unit(V{0.3f, 0.6f, -0.7f});
    bool fine = getenv("FINE") != nullptr;
    int threads = getenv("OMP_NUM_THREADS") ? atoi(getenv("OMP_NUM_THREADS")) : 4;
    for (auto& v : views) for (string kind : {string("clay"), string("wire")}) {
        if (mode != "both" && mode != kind) continue;
        V f = unit(v.look - v.eye), up = std::fabs(f.y) > 0.98f ? V{0, 0, -1} : V{0, 1, 0}, r = unit(cross(f, up)), u = cross(r, f); float k = std::tan(v.lens * 0.5f * 3.14159265f / 180);
        vector<uint8_t> img(3ull * W * H); std::atomic<int> next{0}; vector<std::thread> pool; bool wire = kind == "wire";
        for (int q = 0; q < threads; q++) pool.emplace_back([&] {
            for (int y; (y = next++) < H;) for (int x = 0; x < W; x++) {
                float shade = 0; int samples = fine ? 4 : 2; 
                for (int a = 0; a < samples; a++) {
                    float jx = fine ? (a % 2 + 0.5f) / 2 : (a + 0.5f) / 2, jy = fine ? (a / 2 + 0.5f) / 2 : (a + 0.5f) / 2, sx = ((x + jx) / W * 2 - 1) * W / H, sy = 1 - (y + jy) / H * 2;
                    V o = v.eye, d; if (v.ortho > 0) { o = v.eye + r * (sx * v.ortho / 2) + u * (sy * v.ortho / 2); d = f; } else d = unit(f + r * (sx * k) + u * (sy * k));
                    float t, bu, bv; int face; float c;
                    if (!s.hit(o, d, 1e6f, t, face, bu, bv, v.cut, false)) { shade += 0.93f; continue; }
                    V at = o + d * t, n = s.normal[face]; bool back = dot(n, d) > 0;
                    if (back && !v.cut.empty()) { shade += wire ? 0.45f : 0.24f; continue; }
                    if (back) n = n * -1;
                    if (wire) {
                        c = 0.97f; float per = v.ortho > 0 ? v.ortho / H : 2 * k * t / H; float bw = 1 - bu - bv, w3[3] = {bv, bw, bu};
                        for (int e = 0; e < 3; e++) { V A = s.p[s.t[3 * face + e]], B = s.p[s.t[3 * face + (e + 1) % 3]], C = s.p[s.t[3 * face + (e + 2) % 3]]; V ab = unit(B - A); V h = C - A; h = h - ab * dot(h, ab); float hl = std::sqrt(dot(h, h)); (void)w3;
                            float bary = e == 0 ? bv : e == 1 ? 1 - bu - bv : bu; float px = bary * hl / per; float strong = (s.sharp[face] >> e & 1) ? 0.12f : 0.72f; float wide = (s.sharp[face] >> e & 1) ? 0.8f : 0.5f; if (px < wide) c = std::min(c, strong); }
                        c *= 0.86f + 0.14f * std::fabs(dot(n, d));
                    } else {
                        float skyv = 0; uint32_t seed = (x * 73856093u) ^ (y * 19349663u) ^ (a * 83492791u); auto rnd = [&] { seed = seed * 1664525u + 1013904223u; return (seed >> 8) / 16777216.f; };
                        V tn = std::fabs(n.y) < 0.9f ? unit(cross(n, V{0, 1, 0})) : unit(cross(n, V{1, 0, 0})), bn = cross(n, tn); int rays = fine ? 6 : 3; float reach = v.lamp > 0 ? 2.2f : 14.f;
                        for (int i = 0; i < rays; i++) { float r1 = rnd() * 6.2831853f, r2 = rnd(), rr = std::sqrt(r2); V q = tn * (rr * std::cos(r1)) + bn * (rr * std::sin(r1)) + n * std::sqrt(1 - r2); float t2, b1, b2; int f2; bool blocked = s.hit(at + n * 0.004f, q, reach, t2, f2, b1, b2, v.cut, false); skyv += blocked ? 0.25f * std::min(1.f, t2 / reach) : (0.6f + 0.4f * q.y); }
                        skyv /= rays; c = 0.42f * skyv + 0.05f; float l = dot(n, sun);
                        if (l > 0) { float t2, b1, b2; int f2; if (!s.hit(at + n * 0.004f, sun, 1e5f, t2, f2, b1, b2, v.cut, true)) c += 0.5f * l; }
                        if (v.lamp > 0) { V lp = v.eye + V{0.3f, 0.6f, 0.2f} - at; float dl = std::sqrt(dot(lp, lp)); lp = lp * (1 / dl); float g = std::max(0.f, dot(n, lp)); float t2, b1, b2; int f2; if (g > 0 && !s.hit(at + n * 0.004f, lp, dl - 0.02f, t2, f2, b1, b2, v.cut, true)) c += v.lamp * g / (1 + dl * dl * 0.03f); }
                        if (s.kind[face] == 250) c = c * 0.55f; if (s.kind[face] < 18) c *= 0.86f;
                        c = std::pow(std::min(1.f, c), 0.8f);
                    }
                    shade += c;
                }
                shade /= samples; uint8_t g = std::min(255.f, shade * 255); img[3 * (y * W + x)] = g; img[3 * (y * W + x) + 1] = g; img[3 * (y * W + x) + 2] = g;
            }
        });
        for (auto& t : pool) t.join();
        string out = string(argv[3]) + "/" + v.name + (wire ? "-wire" : side == "left" ? "" : "-" + side) + ".png"; png(out, W, H, img); printf("%s\n", out.c_str());
    }
}
