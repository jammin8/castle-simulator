#pragma once
#include "break.hpp"

namespace brk {
struct Image {
    int w = 0, h = 0; vector<uint8_t> px;
    Image(int a = 0, int b = 0) : w(a), h(b), px((size_t)a * b * 3, 0) {}
    void set(int x, int y, double r, double g, double b) { uint8_t* q = &px[3 * ((size_t)y * w + x)]; q[0] = (uint8_t)clamp(r * 255 + 0.5, 0, 255); q[1] = (uint8_t)clamp(g * 255 + 0.5, 0, 255); q[2] = (uint8_t)clamp(b * 255 + 0.5, 0, 255); }
    static uint32_t crc(const uint8_t* d, size_t n, uint32_t c) { static uint32_t t[256]; static bool made = [] { for (uint32_t i = 0; i < 256; i++) { uint32_t v = i; for (int k = 0; k < 8; k++) v = v & 1 ? 0xEDB88320u ^ (v >> 1) : v >> 1; t[i] = v; } return true; }(); (void)made; c = ~c; for (size_t i = 0; i < n; i++) c = t[(c ^ d[i]) & 255] ^ (c >> 8); return ~c; }
    static vector<uint8_t> squeeze(const vector<uint8_t>& in) {
        vector<uint8_t> out = {0x78, 0x5E}; uint64_t bits = 0; int nb = 0;
        auto put = [&](uint32_t v, int n) { bits |= (uint64_t)v << nb; nb += n; while (nb >= 8) { out.push_back(bits & 255); bits >>= 8; nb -= 8; } };
        auto flip = [](uint32_t v, int n) { uint32_t r = 0; for (int i = 0; i < n; i++) if (v >> i & 1) r |= 1u << (n - 1 - i); return r; };
        auto symbol = [&](int s) { if (s < 144) put(flip(0x30 + s, 8), 8); else if (s < 256) put(flip(0x190 + s - 144, 9), 9); else if (s < 280) put(flip(s - 256, 7), 7); else put(flip(0xC0 + s - 280, 8), 8); };
        static const int lb[] = {3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258}, lx[] = {0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0};
        static const int db[] = {1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577}, dx[] = {0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13};
        vector<int> head(1 << 15, -1); size_t n = in.size(); put(1, 1); put(1, 2);
        for (size_t i = 0; i < n;) {
            int best = 0, far = 0;
            if (i + 4 < n) {
                uint32_t h = (in[i] | in[i + 1] << 8 | in[i + 2] << 16 | (uint32_t)in[i + 3] << 24) * 2654435761u >> 17; int c = head[h]; head[h] = (int)i;
                if (c >= 0 && i - c <= 32768) { int m = 0; while (m < 258 && i + m < n && in[c + m] == in[i + m]) m++; if (m >= 4) { best = m; far = (int)(i - c); } }
            }
            if (best) { int a = 28; while (lb[a] > best) a--; symbol(257 + a); if (lx[a]) put(best - lb[a], lx[a]); int b = 29; while (db[b] > far) b--; put(flip(b, 5), 5); if (dx[b]) put(far - db[b], dx[b]); i += best; }
            else symbol(in[i++]);
        }
        symbol(256); if (nb) put(0, 8 - nb);
        uint32_t a = 1, b = 0; for (uint8_t v : in) { a = (a + v) % 65521; b = (b + a) % 65521; }
        uint32_t s = b << 16 | a; for (int k = 3; k >= 0; k--) out.push_back(s >> (8 * k)); return out;
    }
    void save(const string& path) const {
        vector<uint8_t> raw; raw.reserve((size_t)h * (3 * w + 1));
        for (int y = 0; y < h; y++) { raw.push_back(1); const uint8_t* q = &px[3 * (size_t)y * w]; for (int x = 0; x < 3 * w; x++) raw.push_back(q[x] - (x >= 3 ? q[x - 3] : 0)); }
        vector<uint8_t> z = squeeze(raw); std::ofstream o(path, std::ios::binary); const uint8_t sig[8] = {137, 80, 78, 71, 13, 10, 26, 10}; o.write((char*)sig, 8);
        auto chunk = [&](const char* id, const vector<uint8_t>& d) { vector<uint8_t> b(id, id + 4); b.insert(b.end(), d.begin(), d.end()); uint32_t n = d.size(), c = crc(b.data(), b.size(), 0); uint8_t q[4] = {(uint8_t)(n >> 24), (uint8_t)(n >> 16), (uint8_t)(n >> 8), (uint8_t)n}; o.write((char*)q, 4); o.write((char*)b.data(), b.size()); uint8_t r[4] = {(uint8_t)(c >> 24), (uint8_t)(c >> 16), (uint8_t)(c >> 8), (uint8_t)c}; o.write((char*)r, 4); };
        vector<uint8_t> hd(13, 0); for (int k = 0; k < 4; k++) { hd[k] = w >> (24 - 8 * k); hd[4 + k] = h >> (24 - 8 * k); } hd[8] = 8; hd[9] = 2; chunk("IHDR", hd); chunk("IDAT", z); chunk("IEND", {});
    }
};

struct Camera { string name; V eye, look; double fov = 38; vector<V> men; vector<V> marks; };
struct Lens { int w = 1280, h = 800; int soft = 6; bool wire = false; double sun = 1; int fold = 1; };

inline bool manHit(V foot, V o, V d, double& t, V& n) {
    bool got = false;
    auto ball = [&](V c, double r) { V q = o - c; double b = dot(q, d), k = dot(q, q) - r * r, s = b * b - k; if (s < 0) return; double a = -b - std::sqrt(s); if (a > 0.05 && a < t) { t = a; n = unit(o + d * a - c); got = true; } };
    auto tube = [&](V a, double hgt, double r) { double A = d.x * d.x + d.z * d.z; if (A > 1e-12) { double ox = o.x - a.x, oz = o.z - a.z, B = ox * d.x + oz * d.z, C = ox * ox + oz * oz - r * r, s = B * B - A * C; if (s >= 0) { double k = (-B - std::sqrt(s)) / A, y = o.y + d.y * k; if (k > 0.05 && k < t && y > a.y && y < a.y + hgt) { t = k; n = unit(V{ox + d.x * k, 0, oz + d.z * k}); got = true; } } } ball(a + V{0, hgt, 0}, r); };
    tube(foot, 1.34, 0.2); ball(foot + V{0, 1.68, 0}, 0.12); return got;
}

inline Image picture(const World& w, const Camera& c, const Lens& l) {
    Image im(l.w, l.h); V f = unit(c.look - c.eye), r = unit(cross(f, V{0, 1, 0})), u = cross(r, f);
    double k = std::tan(c.fov * pi / 360), px = 2 * k / l.h; V sun = unit(V{0.62 * l.sun, 0.70, 0.55});
    each(l.h, [&](size_t y) {
        Random rnd(y * 7919 + 13);
        for (int x = 0; x < l.w; x++) {
            double R = 0, G = 0, B = 0;
            for (int s = 0; s < l.fold; s++) {
                double jx = l.fold > 1 ? rnd.unit() : 0.5, jy = l.fold > 1 ? rnd.unit() : 0.5;
                V d = unit(f + r * ((x + jx - l.w / 2.0) * px) - u * ((y + jy - l.h / 2.0) * px));
                Hit h; h.t = 1e30; bool got = w.tree.first(c.eye, d, 0.02, 1e9, h); if (got && w.stuff(h.face) == Stuff::skirt) got = false; double t = got ? h.t : 1e30; V n; bool man = false;
                for (V m : c.men) man |= manHit(m, c.eye, d, t, n);
                if (!got && !man) { double g = 0.80 + 0.12 * clamp(d.y * 2, 0, 1); R += g; G += g + 0.01; B += g + 0.03; continue; }
                V at = c.eye + d * t; if (!man) { n = w.n[h.face]; if (!h.front) n = -n; }
                double open = 0; for (int i = 0; i < l.soft; i++) { V q = rnd.hemisphere(n); if (!w.tree.blocked(at + n * 1e-3 * max(1.0, t * 0.05), q, 1e-3, 30)) open++; } open = l.soft ? open / l.soft : 1;
                double lit = max(0.0, dot(n, sun)); if (lit > 0 && w.tree.blocked(at + n * 1e-3 * max(1.0, t * 0.05), sun, 1e-3, 600)) lit = 0;
                double g = 0.30 * open * (0.8 + 0.2 * n.y) + 0.10 + 0.52 * lit, haze = 1 - std::exp(-t / 2600); double cr = g, cg = g, cb = g;
                if (man) { cr = 0.75 * g; cg = 0.42 * g; cb = 0.25 * g; }
                else if (!h.front) { cr = 0.95; cg = 0.1 + 0.3 * g; cb = 0.65; }
                if (l.wire && !man) {
                    const Face& q = w.f[h.face]; double wc = h.v, wb = h.u, wa = 1 - wb - wc, a2 = 2 * w.area[h.face];
                    double ha = a2 / max(1e-12, len(w.p[q.b] - w.p[q.c])), hb = a2 / max(1e-12, len(w.p[q.a] - w.p[q.c])), hc = a2 / max(1e-12, len(w.p[q.a] - w.p[q.b])), pix = t * px / max(0.12, std::fabs(dot(n, d)));
                    double e = min(wa * ha, min(wb * hb, wc * hc)) / pix, big = max(ha, max(hb, hc)) / pix, ink = clamp(1.25 - e, 0, 1) * clamp((big - 1.5) / 5, 0.12, 1);
                    double base = 0.62 + 0.38 * g; cr = base * (1 - ink) + 0.05 * ink; cg = base * (1 - ink) + 0.10 * ink; cb = base * (1 - ink) + 0.18 * ink;
                }
                for (V m : c.marks) { V q = m - c.eye; double z = dot(q, f); if (z > 0) { double sx = dot(q, r) / z / px + l.w / 2.0, sy = -dot(q, u) / z / px + l.h / 2.0, e = std::hypot(x - sx, y - sy); if (std::fabs(e - 26) < 1.6) { cr = 0.95; cg = 0.15; cb = 0.1; } } }
                R += cr * (1 - haze) + 0.84 * haze; G += cg * (1 - haze) + 0.85 * haze; B += cb * (1 - haze) + 0.87 * haze;
            }
            im.set(x, y, R / l.fold, G / l.fold, B / l.fold);
        }
    }, 4);
    return im;
}

inline vector<Camera> readViews(const string& path) {
    vector<Camera> out; std::ifstream i(path); string line;
    while (std::getline(i, line)) { std::istringstream s(line); Camera c; if (!(s >> c.name >> c.eye.x >> c.eye.y >> c.eye.z >> c.look.x >> c.look.y >> c.look.z)) continue; double a; if (s >> a) c.fov = a; V m; while (s >> m.x >> m.y >> m.z) c.men.push_back(m); out.push_back(c); }
    return out;
}
inline bool floorUnder(const World& w, V from, V& foot, double reach = 60) { Hit h; if (!w.tree.first(from, V{0, -1, 0}, 1e-6, reach, h) || !h.front) return false; foot = from - V{0, h.t, 0}; return true; }

inline void look(Job& j) {
    World& w = j.w; Lens l; l.w = (int)j.get("w", 1280); l.h = (int)j.get("h", 800); l.soft = (int)j.get("soft", 6); l.fold = (int)j.get("fold", 1);
    vector<Camera> list; string file = j.get("views", string()); if (!file.empty()) list = readViews(file);
    Random r((uint64_t)j.get("seed", 1)); Box c = j.castle(); c.grow(j.get("around", 60)); int near = (int)j.get("near", 0), walk = (int)j.get("walk", 0), far = (int)j.get("far", 0);
    if (near) {
        vector<double> sum; vector<int> id; double s = 0; for (size_t k = 0; k < w.f.size(); k++) { V m = w.mid(k); if (m.x < c.lo[0] || m.x > c.hi[0] || m.z < c.lo[2] || m.z > c.hi[2]) continue; Stuff q = w.stuff(k); if (q == Stuff::skirt) continue; s += w.area[k] * (made(q) ? 2.5 : 1); sum.push_back(s); id.push_back(k); }
        double away = j.get("away", 5);
        for (int tries = 0, got = 0; got < near && tries < near * 60 && !id.empty(); tries++) {
            int k = id[min(id.size() - 1, (size_t)(std::lower_bound(sum.begin(), sum.end(), r.unit() * s) - sum.begin()))]; V m = w.mid(k), eye;
            if (!w.inAir(m + w.n[k] * 0.05)) continue; if (!viewOf(w, m, w.n[k], away, eye) || len(eye - m) < away * 0.7) continue;
            Camera v; v.name = say("near-%02d", ++got); v.eye = eye; v.look = m; v.fov = 45; V foot; if (floorUnder(w, m + w.n[k] * 0.6 + V{0, 0.5, 0}, foot, 4)) v.men.push_back(foot); list.push_back(v);
        }
    }
    for (int k = 0, tries = 0; k < walk && tries < walk * 200; tries++) {
        V top{r.in(c.lo[0], c.hi[0]), w.box.hi[1] + 5, r.in(c.lo[2], c.hi[2])}; vector<Hit> h; w.tree.all(top, V{0, -1, 0}, 0, 1e9, h); vector<double> ok; double ceiling = 1e30;
        for (auto& q : h) { double y = top.y - q.t; if (q.front && w.n[q.face].y > 0.75 && ceiling - y > 2) ok.push_back(y); ceiling = y; } if (ok.empty()) continue;
        Camera v; v.eye = {top.x, ok[r.below(ok.size())] + 1.65, top.z}; double best = 0; V to; for (int a = 0; a < 12; a++) { double b = r.in(0, 2 * pi); V d = unit(V{std::cos(b), r.in(-0.12, 0.25), std::sin(b)}); Hit q; double t = w.tree.first(v.eye, d, 0.01, 1e9, q) ? q.t : 0; double s = t > 4 ? min(t, 60.0) * r.in(0.4, 1) : 0; if (s > best) { best = s; to = d; } }
        if (best < 3) continue; v.look = v.eye + to * 10; v.name = say("walk-%02d", ++k); v.fov = 45; V foot; for (double d : {7.0, 11.0, 5.0}) if (floorUnder(w, v.eye + V{to.x, 0, to.z} * d + V{0, 1.5, 0}, foot, 8)) { v.men.push_back(foot); break; } list.push_back(v);
    }
    for (int k = 0; k < far; k++) { double a = r.in(0, 2 * pi), d = r.in(120, 420); V m = c.mid(), eye{m.x + d * std::cos(a), 0, m.z + d * std::sin(a)}, foot; if (!floorUnder(w, eye + V{0, w.box.hi[1] + 5, 0}, foot, 1e9)) continue; Camera v; v.eye = foot + V{0, r.unit() < 0.5 ? 1.65 : r.in(8, 90), 0}; Box q = j.castle(); V aim{r.in(q.lo[0], q.hi[0]), 0, r.in(q.lo[2], q.hi[2])}; if (floorUnder(w, aim + V{0, w.box.hi[1] + 5, 0}, foot, 1e9)) aim = foot; v.look = aim; v.fov = r.in(24, 48); v.name = say("far-%02d", k + 1); list.push_back(v); }
    string to = j.out + "/" + j.get("into", "look"); folder(to); string modes = j.get("modes", "clay,wire"); std::ofstream log(to + "/views.txt");
    for (auto& v : list) {
        log << v.name << " " << v.eye.x << " " << v.eye.y << " " << v.eye.z << " " << v.look.x << " " << v.look.y << " " << v.look.z << " " << v.fov; for (V m : v.men) log << " " << m.x << " " << m.y << " " << m.z; log << "\n";
        if (modes.find("clay") != string::npos) { l.wire = false; l.sun = 1; picture(w, v, l).save(to + "/" + v.name + "-clay.png"); }
        if (modes.find("back") != string::npos) { l.wire = false; l.sun = -1; picture(w, v, l).save(to + "/" + v.name + "-back.png"); l.sun = 1; }
        if (modes.find("wire") != string::npos) { l.wire = true; picture(w, v, l).save(to + "/" + v.name + "-wire.png"); }
    }
    j.r.number("pictures", (double)list.size());
}

inline bool lookTest() {
    World w; w.addGround(-20, -20, 20, 20, 2, [](double x, double z) { return 0.3 * std::sin(x * 0.4) + 0.2 * std::cos(z * 0.3); }); w.addBox({-3, -1, -3}, {3, 6, 3}, 1); w.ready();
    Exam e("look"); Hit h; e.expect(w.tree.first({0, 50, 0}, {0, -1, 0}, 0, 100, h) && std::fabs(h.t - 44) < 1e-9 && h.front, "ray lands on the roof of the box");
    vector<Hit> all; w.tree.all({0.01, 50, 0.02}, {0, -1, 0}, 0, 100, all); e.expect(all.size() == 3 && all[0].front && all[1].front && !all[2].front, say("vertical ray meets roof, ground, underside, got %zu", all.size()));
    Columns c; c.build(w, -20, -20, 20, 20, 0.25); size_t odd = 0; for (int k = 0; k < c.nx * c.nz; k++) { int s = c.size(k); odd += s != 1 && s != 3; } e.expect(odd == 0, say("every column has 1 or 3 crossings, %zu do not", odd));
    e.expect(!w.inAir({0, 2, 0}) && w.inAir({0, 8, 0}) && !w.inAir({10, -3, 10}), "inside of the box and under the ground are solid");
    Image im(32, 32); for (int y = 0; y < 32; y++) for (int x = 0; x < 32; x++) im.set(x, y, x / 31.0, y / 31.0, 0.5); im.save("/tmp/break-look.png"); e.expect(there("/tmp/break-look.png"), "picture saved");
    return e.done();
}
static Enlist lookEntry("look", "clay and wire pictures: views=<file> near=<n> walk=<n> far=<n> seed= modes=clay,back,wire w= h=", look, lookTest);
inline void pick(Job& j) {
    map<string, Camera> by; for (auto& v : readViews(j.get("views", string()))) by[v.name] = v;
    std::ifstream i(j.get("points", string())); string line; folder(j.out); std::ofstream o(j.out + "/picked.tsv"); double wide = j.get("w", 1280) / j.get("h", 800);
    while (std::getline(i, line)) {
        std::istringstream s(line); string name; double u, v; if (!(s >> name >> u >> v)) continue; auto c = by.find(name); if (c == by.end()) { o << line << "\tno such view\n"; continue; }
        V f = unit(c->second.look - c->second.eye), r = unit(cross(f, V{0, 1, 0})), up = cross(r, f); double k = std::tan(c->second.fov * pi / 360); V d = unit(f + r * ((2 * u - 1) * k * wide) - up * ((2 * v - 1) * k)); Hit h;
        string row; if (!j.w.tree.first(c->second.eye, d, 0.02, 1e9, h)) row = say("%s\t%.3f\t%.3f\tsky", name.c_str(), u, v);
        else { V q = c->second.eye + d * h.t; row = say("%s\t%.3f\t%.3f\t%.2f\t%.2f\t%.2f\t%.1f m away\t%s\t%s", name.c_str(), u, v, q.x, q.y, q.z, h.t, j.w.owner(h.face).c_str(), j.w.name(h.face).c_str()); }
        o << row << "\n"; printf("%s\n", row.c_str());
    }
}
static Enlist pickEntry("pick", "world place and owner under a picture point: views=<file> points=<file with: view u v, 0 to 1>", pick, [] { return true; });
}
