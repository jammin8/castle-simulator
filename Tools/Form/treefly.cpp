#include "tree.hpp"
#include <memory>
struct Hit { float z = 1e30f; uint8_t c[3] = {0, 0, 0}, on = 0; int8_t n[3] = {0, 0, 0}, pad = 0; };
struct Mips {
    vector<vector<vector<float>>> a;
    Mips(const TwigPictures& t) { int S = TwigPictures::Side; for (auto& q : t.a) { vector<vector<float>> l{q}; for (int s = S; s > 3; s /= 2) { vector<float> p = l.back(); int h = s / 2; vector<float> o(h * h); for (int y = 0; y < h; y++) for (int x = 0; x < h; x++) o[y * h + x] = (p[y * 2 * s + x * 2] + p[y * 2 * s + x * 2 + 1] + p[(y * 2 + 1) * s + x * 2] + p[(y * 2 + 1) * s + x * 2 + 1]) / 4; l.push_back(o); } a.push_back(l); } }
    float at(int k, double u, double v, double lod) const { if (u > 1) u -= std::floor(u); int l = clampd(lod + 0.5, 0, a[k].size() - 1), s = TwigPictures::Side >> l; int x = clampd(u * s, 0, s - 1), y = clampd(v * s, 0, s - 1); return a[k][l][y * s + x]; }
};
static uint32_t scramble(uint32_t x) { x ^= x >> 16; x *= 0x45d9f3bu; x ^= x >> 16; x *= 0x45d9f3bu; x ^= x >> 16; return x; }
static const int U = 4;
static const int order16[16] = {0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5};
static double level(int X, int Y, uint32_t key) { uint32_t h = scramble((X / U) * 73856093u ^ (Y / U) * 19349663u ^ key * 83492791u); return (((order16[(Y % U) * U + X % U] + h) & 15) + 0.5) / 16; }
struct Look { V3 eye, r, u, f; double focal; bool flat = false; };
struct Paint {
    int kind; double H, R, low;
    V3 of(int part, double v, double y, double rad) const {
        if (part == 0) {
            if (kind == Birch) return mix3(V3{0.10, 0.08, 0.07}, V3{0.42, 0.40, 0.37}, smooth(0.014, 0.034, rad) * smooth(0.3, 1.0, y));
            if (kind == Pine) return mix3(V3{0.15, 0.11, 0.09}, V3{0.25, 0.14, 0.08}, smooth(0.32, 0.62, y / H));
            if (kind == Snag) return low > 0 ? V3{0.03, 0.028, 0.026} : V3{0.30, 0.28, 0.26};
            return kind == Oak ? V3{0.16, 0.135, 0.105} : V3{0.12, 0.10, 0.08};
        }
        int t = part - 1; if (t == OakLeafy) return {0.16, 0.09, 0.045};
        if ((kind == Spruce || kind == Pine || kind == Juniper) && t != OakTwig) return V3{0.060, 0.082, 0.032} * (0.55 + 0.75 * v);
        return kind == Birch ? V3{0.075, 0.05, 0.045} : V3{0.092, 0.076, 0.060};
    }
};
struct Frame {
    int W, H; vector<Hit> s; Frame(int w, int h) : W(w * U), H(h * U), s(size_t(w * U) * (h * U)) {}
    void clear() { std::fill(s.begin(), s.end(), Hit{}); }
    void put(Hit& q, double z, V3 c, V3 n) { q.z = z; q.on = 1; q.c[0] = clampd(c.x * 600, 0, 255); q.c[1] = clampd(c.y * 600, 0, 255); q.c[2] = clampd(c.z * 600, 0, 255); q.n[0] = n.x * 127; q.n[1] = n.y * 127; q.n[2] = n.z * 127; }
    void draw(TreeMesh m, const Mips& pic, const Paint& paint, const Look& l, double share) {
        m.face(l.eye); size_t n = m.p.size(); vector<double> X(n), Y(n), Z(n);
        for (size_t i = 0; i < n; i++) { V3 q = m.p[i] - l.eye; Z[i] = dot(q, l.f); double k = l.flat ? l.focal * U : l.focal * U / max(0.05, Z[i]); X[i] = W / 2.0 + dot(q, l.r) * k; Y[i] = H / 2.0 - dot(q, l.u) * k; }
        for (size_t i = 0; i < m.part.size(); i++) {
            int a = m.t[i * 3], b = m.t[i * 3 + 1], c = m.t[i * 3 + 2]; if (!l.flat && (Z[a] < 0.15 || Z[b] < 0.15 || Z[c] < 0.15)) continue;
            double A = (X[b] - X[a]) * (Y[c] - Y[a]) - (X[c] - X[a]) * (Y[b] - Y[a]); if (std::fabs(A) < 1e-9) continue;
            int x0 = max(0.0, std::floor(min(X[a], min(X[b], X[c])))), x1 = min(W - 1.0, std::ceil(max(X[a], max(X[b], X[c])))), y0 = max(0.0, std::floor(min(Y[a], min(Y[b], Y[c])))), y1 = min(H - 1.0, std::ceil(max(Y[a], max(Y[b], Y[c]))));
            if (x0 > x1 || y0 > y1) continue;
            int part = m.part[i]; double lod = 0; uint32_t key = m.key[a];
            if (part) { double tex = std::fabs((m.u[b] - m.u[a]) * (m.v[c] - m.v[a]) - (m.u[c] - m.u[a]) * (m.v[b] - m.v[a])) * TwigPictures::Side * TwigPictures::Side; lod = 0.5 * std::log2(max(1e-9, tex * U * U / std::fabs(A))) - 0.5; }
            for (int y = y0; y <= y1; y++) for (int x = x0; x <= x1; x++) {
                double px = x + .5, py = y + .5, w0 = ((X[b] - px) * (Y[c] - py) - (X[c] - px) * (Y[b] - py)) / A, w1 = ((X[c] - px) * (Y[a] - py) - (X[a] - px) * (Y[c] - py)) / A, w2 = 1 - w0 - w1; if (w0 < 0 || w1 < 0 || w2 < 0) continue;
                double z; if (l.flat) z = w0 * Z[a] + w1 * Z[b] + w2 * Z[c]; else { z = 1 / (w0 / Z[a] + w1 / Z[b] + w2 / Z[c]); w0 = w0 / Z[a] * z; w1 = w1 / Z[b] * z; w2 = 1 - w0 - w1; }
                Hit& q = s[size_t(y) * W + x]; if (z >= q.z) continue;
                double v = w0 * m.v[a] + w1 * m.v[b] + w2 * m.v[c], uu = w0 * m.u[a] + w1 * m.u[b] + w2 * m.u[c];
                if (part && pic.at(part - 1, uu, v, lod) < level(x, y, key)) continue; if (share < 1 && level(x, y, 77) > share) continue;
                put(q, z, paint.of(part, v, part ? 0 : v, uu), unit(m.n[a] * w0 + m.n[b] * w1 + m.n[c] * w2));
            }
        }
    }
    vector<float> shade(V3 sun, vector<uint8_t>* out = nullptr) const {
        int w = W / U, h = H / U; vector<float> o(size_t(w) * h * 3);
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
            V3 t{}; for (int j = 0; j < U; j++) for (int i = 0; i < U; i++) {
                const Hit& q = s[size_t(y * U + j) * W + x * U + i]; if (!q.on) { t = t + V3{0.50, 0.60, 0.74}; continue; }
                V3 n{q.n[0] / 127., q.n[1] / 127., q.n[2] / 127.}, c{q.c[0] / 600., q.c[1] / 600., q.c[2] / 600.}; double nd = 0.25 + 0.75 * max(0.0, dot(n, sun));
                V3 li = V3{1.0, 0.92, 0.80} * (2.4 * nd) + V3{0.42, 0.52, 0.70} * (0.5 + 0.3 * n.y); t = t + V3{c.x * li.x, c.y * li.y, c.z * li.z};
            }
            double k = 1.0 / (U * U); float* p = &o[(size_t(y) * w + x) * 3]; p[0] = 255 * std::pow(t.x * k, 1 / 2.2); p[1] = 255 * std::pow(t.y * k, 1 / 2.2); p[2] = 255 * std::pow(t.z * k, 1 / 2.2);
        }
        if (out) { out->resize(o.size()); for (size_t i = 0; i < o.size(); i++) (*out)[i] = clampd(o[i], 0, 255); }
        return o;
    }
};
struct Billboard {
    static const int Az = 16, El = 3; struct Tex { float a, z; V3 c, n; };
    int w, h; double wide, tall, mid; vector<vector<Tex>> v; const double rise[El] = {0, 18, 40};
    Look side(double az, double el) const { double A = az * 2 * M_PI / Az, E = el * M_PI / 180; V3 f = V3{std::cos(A) * std::cos(E), std::sin(E), std::sin(A) * std::cos(E)} * -1, r = unit(cross(f, {0, 1, 0})); return {V3{0, mid, 0} - f * 100, r, cross(r, f), f, h / tall, true}; }
    Billboard(const TreeMesh& m, const Mips& pic, const Paint& paint, int hh) : h(hh) {
        double lo = 1e9, hi = -1e9, out = 0; for (auto& p : m.p) { lo = min(lo, p.y); hi = max(hi, p.y); out = max(out, std::hypot(p.x, p.z)); }
        mid = (lo + hi) / 2; tall = max(hi - lo, 1.0) * 1.06 + 0.25 * out; w = int(h * 2.1 * out / tall) + 2; wide = w * tall / h; v.resize(Az * El);
        parallel(Az * El, [&](size_t a, size_t b) { for (size_t i = a; i < b; i++) {
            Frame fr(w, h); fr.draw(m, pic, paint, side(i % Az, rise[i / Az]), 1); auto& t = v[i]; t.resize(w * h);
            for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { Tex e{0, 0, {}, {}}; for (int k = 0; k < U * U; k++) { const Hit& q = fr.s[size_t(y * U + k / U) * fr.W + x * U + k % U]; if (!q.on) continue; e.a++; e.z += q.z - 100; e.c = e.c + V3{q.c[0] / 600., q.c[1] / 600., q.c[2] / 600.}; e.n = e.n + V3{q.n[0] / 127., q.n[1] / 127., q.n[2] / 127.}; } if (e.a) { e.z /= e.a; e.c = e.c * (1 / e.a); e.n = e.n * (1 / e.a); e.a /= U * U; } t[y * w + x] = e; }
        } });
    }
    Tex look(int i, double x, double y) const { x -= 0.5; y -= 0.5; int a = std::floor(x), b = std::floor(y); double fx = x - a, fy = y - b; Tex o{0, 0, {}, {}}; for (int j = 0; j < 2; j++) for (int k = 0; k < 2; k++) { int X = a + k, Y = b + j; if (X < 0 || Y < 0 || X >= w || Y >= h) continue; const Tex& t = v[i][Y * w + X]; double g = (k ? fx : 1 - fx) * (j ? fy : 1 - fy) * t.a; o.a += g; o.z += g * t.z; o.c = o.c + t.c * g; o.n = o.n + t.n * g; } if (o.a > 1e-6) { o.z /= o.a; o.c = o.c * (1 / o.a); o.n = o.n * (1 / o.a); } return o; }
    void draw(Frame& fr, const Look& l, double share) const {
        V3 c{0, mid, 0}, to = l.eye - c; double D = len(to), az = std::atan2(to.z, to.x) / (2 * M_PI) * Az, el = std::asin(to.y / D) * 180 / M_PI; if (az < 0) az += Az;
        int a0 = int(std::floor(az)) % Az, a1 = (a0 + 1) % Az, e0 = el <= rise[1] ? 0 : 1; double fa = az - std::floor(az), fe = clampd((el - rise[e0]) / (rise[e0 + 1] - rise[e0]), 0, 1);
        struct S { int i; double g; Look k; }; vector<S> use; for (int q = 0; q < 4; q++) { double g = (q & 1 ? fa : 1 - fa) * (q & 2 ? fe : 1 - fe); if (g > 1e-4) use.push_back({(e0 + (q >> 1)) * Az + (q & 1 ? a1 : a0), g, side(q & 1 ? a1 : a0, rise[e0 + (q >> 1)])}); }
        double F = l.focal * U, half = 0.55 * std::hypot(wide, tall) * F / D, deepness = dot(c - l.eye, l.f), cx = fr.W / 2.0 + dot(c - l.eye, l.r) / deepness * F, cy = fr.H / 2.0 - dot(c - l.eye, l.u) / deepness * F, sc = h / tall;
        for (int y = max(0.0, cy - half); y < min((double)fr.H, cy + half); y++) for (int x = max(0.0, cx - half); x < min((double)fr.W, cx + half); x++) {
            if (share < 1 && level(x, y, 77) <= 1 - share) continue; V3 ray = unit(l.f * F + l.r * (x + .5 - fr.W / 2.0) - l.u * (y + .5 - fr.H / 2.0)); double a = 0, z = 0; V3 col{}, no{};
            for (auto& q : use) { double den = dot(ray, q.k.f), t = dot(c - l.eye, q.k.f) / den, deep = 0; Tex e{0, 0, {}, {}}; for (int pass = 0; pass < 3; pass++) { V3 p = l.eye + ray * (t + deep / den) - c; e = look(q.i, w / 2.0 + dot(p, q.k.r) * sc, h / 2.0 - dot(p, q.k.u) * sc); if (e.a < 0.02) break; deep = e.z; } double g = q.g * e.a; a += g; z += g * (t + deep / den); col = col + e.c * g; no = no + e.n * g; }
            if (a < level(x, y, 5)) continue; Hit& h2 = fr.s[size_t(y) * fr.W + x]; double zz = z / a; if (zz < h2.z) fr.put(h2, zz, col * (1 / a), unit(no));
        }
    }
};
struct Tree {
    vector<double> at{5, 8, 12.5, 20, 32, 50, 80, 125}; vector<Morph> steps; TreeMesh last; std::unique_ptr<Billboard> card; Mips pic; Paint paint; double c0 = 150, c1 = 200;
    Tree(int k, uint32_t seed, double H, double R, double G, double low) : pic(TwigPictures()), paint{k, H, R, low} {
        Grown g = growTree((PlantKind)k, seed, H, R, G, low); vector<TreeMesh> m(at.size()); parallel(at.size(), [&](size_t a, size_t b) { for (size_t i = a; i < b; i++) m[i] = meshTree(g, 1100 / at[i]); });
        for (size_t i = 0; i + 1 < at.size(); i++) steps.emplace_back(m[i], m[i + 1], at[i], at[i + 1]);
        last = m.back(); card = std::make_unique<Billboard>(meshTree(g, 1100 / 90.), pic, paint, int(1.15 * 1100 / 150 * H));
    }
    void draw(Frame& f, const Look& l, double d) const {
        double share = smooth(c0, c1, d);
        if (share < 1) { if (d >= at.back()) f.draw(last, pic, paint, l, 1 - share); else { size_t i = 0; while (i + 1 < steps.size() && d >= at[i + 1]) i++; f.draw(steps[i].at(max(d, at[0])), pic, paint, l, 1); } }
        if (share > 0) card->draw(f, l, share);
    }
};
static Look eyeAt(double d, double H, double turn) { V3 e{std::cos(turn) * d, 1.7, std::sin(turn) * d}, f = unit(V3{0, min(H * 0.5, 1.7 + d * 0.28), 0} - e), r = unit(cross(f, {0, 1, 0})); return {e, r, cross(r, f), f, 1100, false}; }
struct Change { double worst = 0, mean = 0; };
static Change apart(const vector<float>& a, const vector<float>& b, int w, int h) {
    vector<double> s(size_t(w + 1) * (h + 1)); Change c; size_t on = 0; double sum = 0; const int Q = 5;
    for (int y = 0; y < h; y++) { double run = 0; for (int x = 0; x < w; x++) { size_t i = (size_t(y) * w + x) * 3; double d = 0.3 * (a[i] - b[i]) + 0.59 * (a[i + 1] - b[i + 1]) + 0.11 * (a[i + 2] - b[i + 2]); run += d; s[size_t(y + 1) * (w + 1) + x + 1] = s[size_t(y) * (w + 1) + x + 1] + run; if (d != 0) { on++; sum += std::fabs(d); } } }
    c.mean = on ? sum / on : 0; for (int y = 0; y + Q <= h; y++) for (int x = 0; x + Q <= w; x++) c.worst = max(c.worst, std::fabs(s[size_t(y + Q) * (w + 1) + x + Q] - s[size_t(y) * (w + 1) + x + Q] - s[size_t(y + Q) * (w + 1) + x] + s[size_t(y) * (w + 1) + x]) / (Q * Q)); return c;
}
#ifndef FLY_ONLY
int main(int c, char** a) {
    if (c < 9) { puts("treefly <kind> <seed> <height> <reach> <girth> <low> <out> <measure|film>"); return 64; }
    string kind = a[1], out = a[7], mode = a[8]; int k = 0; while (k < PlantKinds && kind != plantNames[k]) k++; double H = atof(a[3]); Tree t(k, atoi(a[2]), H, atof(a[4]), atof(a[5]), atof(a[6])); V3 sun = unit(V3{-0.5, 0.75, 0.6}); const int W = 560, Ht = 560;
    for (size_t i = 0; i < t.steps.size(); i++) printf("  %s %s: %5.1f to %5.1f m: whole %6zu then %6zu triangles, blend buffer %6zu, shared by both %zu\n", a[1], a[2], t.at[i], t.at[i + 1], t.steps[i].a.part.size(), t.steps[i].b.part.size(), t.steps[i].still + t.steps[i].moving, t.steps[i].still);
    printf("  picture card %d x %d, %d sides\n", t.card->w, t.card->h, Billboard::Az * Billboard::El);
    if (mode == "measure") {
        double grow = 1.01, hop = 1.02; int n = std::log(220 / 5.0) / std::log(hop); struct Row { double d; Change tile, walk, walkBare, fly, flyBare; }; vector<Row> rows(n);
        parallel(n, [&](size_t x, size_t y) { Frame f(W, Ht); auto shot = [&](double eye, double lev) { f.clear(); t.draw(f, eyeAt(eye, H, 0.5), lev); return f.shade(sun); };
            for (size_t i = x; i < y; i++) { double d = 5 * std::pow(hop, i); auto p = shot(d, d); Row& r = rows[i]; r.d = d; r.tile = apart(p, shot(d, d * grow), W, Ht); if (i % 6 == 0) { double s = 1.5 / 60, v = 15.0 / 60; r.walk = apart(p, shot(d + s, d + s), W, Ht); r.walkBare = apart(p, shot(d + s, d), W, Ht); r.fly = apart(p, shot(d + v, d + v), W, Ht); r.flyBare = apart(p, shot(d + v, d), W, Ht); } } });
        std::ofstream w(out); w << "distance,level_worst_per_1pct,level_mean,walk,walk_without_level,fly,fly_without_level\n"; for (auto& r : rows) w << r.d << ',' << r.tile.worst << ',' << r.tile.mean << ',' << r.walk.worst << ',' << r.walkBare.worst << ',' << r.fly.worst << ',' << r.flyBare.worst << '\n';
        double lo[] = {5, 12.5, 32, 80, 150}, hi[] = {12.5, 32, 80, 150, 220};
        for (int b = 0; b < 5; b++) { double m[5] = {0, 0, 0, 0, 0}, where = 0; for (auto& r : rows) if (r.d >= lo[b] && r.d < hi[b]) { double q[5] = {r.tile.worst, r.walk.worst, r.walkBare.worst, r.fly.worst, r.flyBare.worst}; if (q[0] > m[0]) where = r.d; for (int j = 0; j < 5; j++) m[j] = max(m[j], q[j]); } printf("  %s %3.0f-%3.0f m: standing still, level moved 1%%: worst %.1f of 255 (at %.0f m); picture to picture walking %.1f (level held %.1f), flying 15 m/s %.1f (level held %.1f)\n", a[1], lo[b], hi[b], m[0], where, m[1], m[2], m[3], m[4]); }
    }
    if (mode == "film") { int n = 120; parallel(n, [&](size_t x, size_t y) { Frame f(W, Ht); for (size_t i = x; i < y; i++) { double d = 200 * std::pow(5 / 200.0, double(i) / (n - 1)); f.clear(); t.draw(f, eyeAt(d, H, 0.5), d); vector<uint8_t> b; f.shade(sun, &b); char name[300]; snprintf(name, 300, "%s-%03zu.ppm", out.c_str(), i); std::ofstream w(name, std::ios::binary); w << "P6\n" << W << " " << Ht << "\n255\n"; w.write((char*)b.data(), b.size()); } }); }
}
#endif
