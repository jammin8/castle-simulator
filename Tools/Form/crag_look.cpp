#include "mesh.hpp"
#include <atomic>
#include <sstream>
struct Tri { float a[3], e[3], f[3]; };
struct Node { float lo[3], hi[3]; uint32_t at, n; };
static vector<Tri> T; static vector<uint32_t> order_; static vector<Node> N; static vector<float> cen;
static void grow(uint32_t at, uint32_t a, uint32_t b) {
    Node k; for (int i = 0; i < 3; i++) { k.lo[i] = 1e30f; k.hi[i] = -1e30f; } float cl[3] = {1e30f, 1e30f, 1e30f}, ch[3] = {-1e30f, -1e30f, -1e30f};
    for (uint32_t q = a; q < b; q++) { Tri& t = T[order_[q]]; for (int i = 0; i < 3; i++) { float x = t.a[i], y = x + t.e[i], z = x + t.f[i]; k.lo[i] = min(k.lo[i], min(x, min(y, z))); k.hi[i] = max(k.hi[i], max(x, max(y, z))); float c = cen[3 * order_[q] + i]; cl[i] = min(cl[i], c); ch[i] = max(ch[i], c); } }
    k.at = a; k.n = b - a; N[at] = k; if (b - a <= 4) return;
    int ax = 0; for (int i = 1; i < 3; i++) if (ch[i] - cl[i] > ch[ax] - cl[ax]) ax = i;
    uint32_t m = (a + b) / 2; float w = ch[ax] - cl[ax];
    if (w > 0) {
        const int B = 12; struct { float lo[3], hi[3]; uint32_t n; } bin[B]; for (auto& x : bin) { for (int i = 0; i < 3; i++) { x.lo[i] = 1e30f; x.hi[i] = -1e30f; } x.n = 0; }
        auto which = [&](uint32_t t) { return min(B - 1, (int)((cen[3 * t + ax] - cl[ax]) / w * B)); };
        for (uint32_t q = a; q < b; q++) { Tri& t = T[order_[q]]; auto& x = bin[which(order_[q])]; x.n++; for (int i = 0; i < 3; i++) { float u = t.a[i], v = u + t.e[i], z = u + t.f[i]; x.lo[i] = min(x.lo[i], min(u, min(v, z))); x.hi[i] = max(x.hi[i], max(u, max(v, z))); } }
        float best = 1e30f; int cut = -1;
        for (int c = 1; c < B; c++) { float s = 0; for (int side = 0; side < 2; side++) { float lo[3] = {1e30f, 1e30f, 1e30f}, hi[3] = {-1e30f, -1e30f, -1e30f}; uint32_t n = 0; for (int i = side ? c : 0; i < (side ? B : c); i++) { n += bin[i].n; for (int j = 0; j < 3; j++) { lo[j] = min(lo[j], bin[i].lo[j]); hi[j] = max(hi[j], bin[i].hi[j]); } } if (!n) { s = 1e30f; break; } float x = hi[0] - lo[0], y = hi[1] - lo[1], z = hi[2] - lo[2]; s += n * (x * y + y * z + z * x); } if (s < best) { best = s; cut = c; } }
        if (cut > 0) m = std::partition(order_.begin() + a, order_.begin() + b, [&](uint32_t t) { return which(t) < cut; }) - order_.begin();
        if (m == a || m == b) m = (a + b) / 2;
    }
    uint32_t l = N.size(); N.resize(l + 2); N[at].at = l; N[at].n = 0; grow(l, a, m); grow(l + 1, m, b);
}
struct Hit { float t = 1e30f, u = 0, v = 0; int id = -1; };
static bool shoot(const float* o, const float* d, Hit& h, bool any) {
    float inv[3]; for (int i = 0; i < 3; i++) inv[i] = 1 / (std::fabs(d[i]) < 1e-12f ? 1e-12f : d[i]); uint32_t st[96]; int sp = 0; st[sp++] = 0;
    while (sp) {
        const Node& k = N[st[--sp]]; float t0 = 1e-4f, t1 = h.t; for (int i = 0; i < 3; i++) { float a = (k.lo[i] - o[i]) * inv[i], b = (k.hi[i] - o[i]) * inv[i]; if (a > b) std::swap(a, b); t0 = max(t0, a); t1 = min(t1, b); } if (t0 > t1) continue;
        if (!k.n) { int ax = 0; for (int i = 1; i < 3; i++) if (std::fabs(d[i]) > std::fabs(d[ax])) ax = i; const Node &l = N[k.at], &r = N[k.at + 1]; bool first = (l.lo[ax] + l.hi[ax] < r.lo[ax] + r.hi[ax]) == (d[ax] > 0); st[sp++] = first ? k.at + 1 : k.at; st[sp++] = first ? k.at : k.at + 1; continue; }
        for (uint32_t q = k.at; q < k.at + k.n; q++) {
            const Tri& t = T[order_[q]]; float p[3] = {d[1] * t.f[2] - d[2] * t.f[1], d[2] * t.f[0] - d[0] * t.f[2], d[0] * t.f[1] - d[1] * t.f[0]}; float det = t.e[0] * p[0] + t.e[1] * p[1] + t.e[2] * p[2]; if (std::fabs(det) < 1e-14f) continue; float id = 1 / det;
            float s[3] = {o[0] - t.a[0], o[1] - t.a[1], o[2] - t.a[2]}, u = (s[0] * p[0] + s[1] * p[1] + s[2] * p[2]) * id; if (u < 0 || u > 1) continue; float r[3] = {s[1] * t.e[2] - s[2] * t.e[1], s[2] * t.e[0] - s[0] * t.e[2], s[0] * t.e[1] - s[1] * t.e[0]}; float v = (d[0] * r[0] + d[1] * r[1] + d[2] * r[2]) * id; if (v < 0 || u + v > 1) continue;
            float w = (t.f[0] * r[0] + t.f[1] * r[1] + t.f[2] * r[2]) * id; if (w > 1e-4f && w < h.t) { h.t = w; h.u = u; h.v = v; h.id = order_[q]; if (any) return true; }
        }
    }
    return h.id >= 0;
}
static void png(const string& path, int w, int h, const vector<uint8_t>& px) {
    std::ofstream o(path, std::ios::binary); static uint32_t tab[256]; if (!tab[1]) for (uint32_t i = 0; i < 256; i++) { uint32_t c = i; for (int k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320u ^ (c >> 1) : c >> 1; tab[i] = c; }
    auto big = [](uint32_t v) { string s(4, 0); for (int i = 0; i < 4; i++) s[i] = (char)(v >> (24 - 8 * i)); return s; };
    auto chunk = [&](string kind, const string& d) { string b = kind + d; uint32_t c = ~0u; for (unsigned char x : b) c = tab[(c ^ x) & 255] ^ (c >> 8); o << big(d.size()) << b << big(~c); };
    o.write("\x89PNG\r\n\x1a\n", 8); chunk("IHDR", big(w) + big(h) + string("\x08\x00\x00\x00\x00", 5));
    string raw; for (int y = 0; y < h; y++) { raw.push_back(0); raw.append((const char*)&px[(size_t)y * w], w); }
    string z = "\x78\x01"; uint32_t a = 1, b = 0; for (unsigned char c : raw) { a = (a + c) % 65521; b = (b + a) % 65521; }
    for (size_t i = 0; i < raw.size(); i += 65535) { size_t n = min<size_t>(65535, raw.size() - i); z.push_back(i + n >= raw.size()); z.push_back(n & 255); z.push_back(n >> 8); z.push_back(~n & 255); z.push_back((~n >> 8) & 255); z.append(raw, i, n); }
    z += big(b << 16 | a); chunk("IDAT", z); chunk("IEND", "");
}
int main(int argc, char** argv) {
    vector<V3> P; vector<uint32_t> I;
    { std::ifstream i(argv[1], std::ios::binary); char m[4]; uint32_t nv, nt; i.read(m, 4); i.read((char*)&nv, 4); i.read((char*)&nt, 4); P.resize(nv); I.resize(3ull * nt); i.read((char*)P.data(), nv * sizeof(V3)); i.read((char*)I.data(), 12ull * nt); }
    size_t nt = I.size() / 3; T.resize(nt); cen.resize(3 * nt); order_.resize(nt); vector<V3> nrm(P.size());
    for (size_t t = 0; t < nt; t++) { V3 a = P[I[3 * t]], b = P[I[3 * t + 1]] - a, c = P[I[3 * t + 2]] - a; float* q = (float*)&T[t]; double v[9] = {a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z}; for (int i = 0; i < 9; i++) q[i] = v[i]; cen[3 * t] = a.x + (b.x + c.x) / 3; cen[3 * t + 1] = a.y + (b.y + c.y) / 3; cen[3 * t + 2] = a.z + (b.z + c.z) / 3; order_[t] = t; V3 n = cross(b, c); for (int k = 0; k < 3; k++) nrm[I[3 * t + k]] = nrm[I[3 * t + k]] + n; }
    N.reserve(2 * nt); N.resize(1); grow(0, 0, nt); fprintf(stderr, "%zu triangles\n", nt);
    auto floorAt = [&](double x, double z) { float o[3] = {(float)x, 300, (float)z}, d[3] = {1e-5f, -1, 1e-5f}; Hit h; return shoot(o, d, h, false) ? 300.0 - h.t : 0.0; };
    { vector<V3> feet; std::ifstream list(argv[2]); string line; while (std::getline(list, line)) { std::istringstream i(line); string w; double x, z; if (i >> w >> x >> z && w == "man") feet.push_back({x, floorAt(x, z), z}); }
        auto limb = [&](V3 a, V3 b, double ra, double rb) { V3 f = unit(b - a), u = unit(cross(f, std::fabs(f.y) < 0.9 ? V3{0, 1, 0} : V3{1, 0, 0})), w = cross(f, u); uint32_t base = P.size(); const int n = 10; double ts[4] = {0, 0.06, 0.94, 1}, rs[4] = {0.6, 1, 1, 0.6}; for (int j = 0; j < 4; j++) for (int i = 0; i < n; i++) { double g = 6.2831853 * i / n, r = mix(ra, rb, ts[j]) * rs[j]; P.push_back(a + (b - a) * ts[j] + (u * std::cos(g) + w * std::sin(g)) * r); } for (int j = 0; j < 3; j++) for (int i = 0; i < n; i++) { uint32_t p = base + j * n + i, q = base + j * n + (i + 1) % n; for (uint32_t v : {p, q, q + n, p, q + n, p + n}) I.push_back(v); } for (int i = 1; i + 1 < n; i++) { for (uint32_t v : {base, base + i + 1, base + i}) I.push_back(v); for (uint32_t v : {base + 3 * n, base + 3 * n + i, base + 3 * n + i + 1}) I.push_back(v); } };
        for (V3 o : feet) { for (int s = -1; s <= 1; s += 2) { limb(o + V3{0.10 * s, -0.05, 0}, o + V3{0.09 * s, 0.88, 0}, 0.06, 0.09); limb(o + V3{0.27 * s, 0.75, 0.05}, o + V3{0.20 * s, 1.45, 0}, 0.04, 0.055); } limb(o + V3{0, 0.82, 0}, o + V3{0, 1.50, 0}, 0.16, 0.19); limb(o + V3{0, 1.52, 0}, o + V3{0, 1.80, 0}, 0.085, 0.10); }
        if (feet.size()) { nt = I.size() / 3; T.resize(nt); cen.resize(3 * nt); order_.resize(nt); for (size_t t = 0; t < nt; t++) { V3 a = P[I[3 * t]], b = P[I[3 * t + 1]] - a, c = P[I[3 * t + 2]] - a; float* q = (float*)&T[t]; double v[9] = {a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z}; for (int i = 0; i < 9; i++) q[i] = v[i]; cen[3 * t] = a.x + (b.x + c.x) / 3; cen[3 * t + 1] = a.y + (b.y + c.y) / 3; cen[3 * t + 2] = a.z + (b.z + c.z) / 3; order_[t] = t; } N.clear(); N.reserve(2 * nt); N.resize(1); grow(0, 0, nt); } }
    vector<float> soft(9 * nt); { vector<uint32_t> start(P.size() + 1, 0), item(3 * nt); for (uint32_t v : I) start[v + 1]++; for (size_t v = 1; v < start.size(); v++) start[v] += start[v - 1]; vector<uint32_t> at = start; for (size_t t = 0; t < nt; t++) for (int k = 0; k < 3; k++) item[at[I[3 * t + k]]++] = t;
        vector<V3> fn(nt), un(nt); for (size_t t = 0; t < nt; t++) { V3 a = P[I[3 * t]]; fn[t] = cross(P[I[3 * t + 1]] - a, P[I[3 * t + 2]] - a); un[t] = unit(fn[t]); }
        double keep = std::cos((getenv("LOOK_KEEP") ? atof(getenv("LOOK_KEEP")) : 38) * M_PI / 180); for (size_t t = 0; t < nt; t++) for (int k = 0; k < 3; k++) { V3 m{}; uint32_t v = I[3 * t + k]; for (uint32_t i = start[v]; i < start[v + 1]; i++) if (dot(un[item[i]], un[t]) > keep) m = m + fn[item[i]]; m = unit(m); soft[9 * t + 3 * k] = m.x; soft[9 * t + 3 * k + 1] = m.y; soft[9 * t + 3 * k + 2] = m.z; } }
    std::ifstream list(argv[2]); string name, mode, line; double ex, ey, ez, tx, ty, tz, fov, az, el; vector<vector<uint8_t>> tiles; int W = argc > 4 ? atoi(argv[4]) : 1400, H = argc > 5 ? atoi(argv[5]) : 900;
    while (std::getline(list, line)) {
        if (line.rfind("probe ", 0) == 0) { std::istringstream i(line.substr(6)); double q[6]; for (double& v : q) i >> v; float o[3] = {(float)q[0], (float)q[1], (float)q[2]}, d[3] = {(float)q[3], (float)q[4], (float)q[5]}; Hit h; printf("%.3f\n", shoot(o, d, h, false) ? h.t : -1.f); continue; }
        std::istringstream in(line); string a, b; if (!(in >> name) || name == "man" || !(in >> mode >> ex >> a >> ez >> tx >> b >> tz >> fov >> az >> el)) continue;
        auto high = [&](const string& w, double x, double z) { return w[0] == 'g' ? floorAt(x, z) + atof(w.c_str() + 1) : atof(w.c_str()); }; ey = high(a, ex, ez); ty = high(b, tx, tz);
        V3 eye{ex, ey, ez}, f = unit(V3{tx, ty, tz} - eye), r = unit(cross(f, {0, 1, 0})), u = cross(r, f); double s = std::tan(fov * 0.5 * M_PI / 180); az *= M_PI / 180; el *= M_PI / 180; V3 sun{std::cos(el) * std::sin(az), std::sin(el), std::cos(el) * std::cos(az)};
        vector<uint8_t> px((size_t)W * H); std::atomic<int> row{0}; vector<std::thread> pool; bool wire = mode == "wire";
        auto work = [&]() { for (int y; (y = row++) < H;) for (int x = 0; x < W; x++) {
            double sum = 0; int ns = 4; uint32_t rs = (uint32_t)(y * 7919 + x) * 2654435761u + 1; auto rnd = [&]() { rs ^= rs << 13; rs ^= rs >> 17; rs ^= rs << 5; return (rs >> 8) / 16777216.0; };
            for (int k = 0; k < ns; k++) {
                double a = (x + (k % 2 + 0.5) / 2 - W * 0.5) / (H * 0.5) * s, b = (H * 0.5 - y - (k / 2 + 0.5) / 2) / (H * 0.5) * s; V3 d = unit(f + r * a + u * b); float o[3] = {(float)eye.x, (float)eye.y, (float)eye.z}, q[3] = {(float)d.x, (float)d.y, (float)d.z}; Hit h;
                if (!shoot(o, q, h, false)) { sum += wire ? 0.06 : 0.86 - 0.18 * max(0.0, d.y); continue; }
                V3 A = P[I[3 * h.id]], B = P[I[3 * h.id + 1]], C = P[I[3 * h.id + 2]], g = unit(cross(B - A, C - A)); if (dot(g, d) > 0) g = g * -1; V3 p = eye + d * h.t;
                if (wire) { double e0 = 1 - h.u - h.v, e1 = h.u, e2 = h.v, ar = len(cross(B - A, C - A)); double m = min(e0 * ar / len(C - B), min(e1 * ar / len(C - A), e2 * ar / len(B - A))), pix = h.t * s / (H * 0.5) * dot(d, f); double lit = 0.10 + 0.10 * max(0.0, dot(g, sun)); sum += m < 0.55 * pix ? 0.85 : lit; continue; }
                V3 w = p + g * (0.0005 + 1e-5 * h.t); float so[3] = {(float)w.x, (float)w.y, (float)w.z}, sd[3] = {(float)sun.x, (float)sun.y, (float)sun.z}; const float* sn = &soft[9 * (size_t)h.id]; double b0 = 1 - h.u - h.v; V3 gs = unit(V3{sn[0] * b0 + sn[3] * h.u + sn[6] * h.v, sn[1] * b0 + sn[4] * h.u + sn[7] * h.v, sn[2] * b0 + sn[5] * h.u + sn[8] * h.v}); if (dot(gs, d) > 0) gs = g; double lit = dot(g, sun) > 0 ? max(0.0, dot(gs, sun)) : 0; if (lit > 0) { Hit z; if (shoot(so, sd, z, true)) lit = 0; }
                double sky = 0; int na = 4; V3 t1 = unit(cross(g, std::fabs(g.y) < 0.9 ? V3{0, 1, 0} : V3{1, 0, 0})), t2 = cross(g, t1);
                for (int j = 0; j < na; j++) { double r1 = rnd(), r2 = rnd() * 6.2831853, rr = std::sqrt(r1); V3 e = t1 * (rr * std::cos(r2)) + t2 * (rr * std::sin(r2)) + g * std::sqrt(1 - r1); float ed[3] = {(float)e.x, (float)e.y, (float)e.z}; Hit z; z.t = 40; if (!shoot(so, ed, z, true)) sky += e.y > -0.05 ? 0.75 + 0.25 * e.y : 0.25; else sky += 0.10; }
                sum += 0.60 * lit + 0.42 * sky / na;
            }
            px[(size_t)y * W + x] = (uint8_t)clampd(255 * std::pow(clampd(sum / ns, 0, 1), 1 / 1.9), 0, 255);
        } };
        for (int i = 0; i < threadsWanted(); i++) pool.emplace_back(work); for (auto& t : pool) t.join();
        png(string(argv[3]) + "/" + name + ".png", W, H, px); tiles.push_back(px);
    }
    if (tiles.empty()) return 0;
    int cols = 2, rows = (tiles.size() + 1) / 2; vector<uint8_t> all((size_t)W * cols * H * rows, 255);
    for (size_t t = 0; t < tiles.size(); t++) for (int y = 0; y < H; y++) memcpy(&all[((t / 2) * H + y) * (size_t)W * cols + (t % 2) * W], &tiles[t][(size_t)y * W], W);
    png(string(argv[3]) + "/sheet.png", W * cols, H * rows, all);
}
