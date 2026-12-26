#pragma once
#include "mesh.hpp"

enum PlantKind : uint8_t { Spruce, Pine, Larch, Birch, Rowan, Alder, Beech, Oak, Ash, Apple, Willow, Hazel, Thorn, Gorse, Juniper, DwarfPine, Bramble, Heath, Reed, Snag, Stump, Fallen, PlantKinds };
static const char* const plantNames[] = {"spruce", "pine", "larch", "birch", "rowan", "alder", "beech", "oak", "ash", "apple", "willow", "hazel", "thorn", "gorse", "juniper", "dwarfpine", "bramble", "heath", "reed", "snag", "stump", "fallen"};

struct Plant {
    float x, y, z, height, spread, lean, toward, age, girth, bare, flag, flagTo, slope, slopeTo;
    uint32_t seed;
    uint8_t kind, was, state, thicket;
};
static_assert(sizeof(Plant) == 64);
enum PlantState : uint8_t { Cut = 1, Burnt = 2, Uprooted = 4, Coppice = 8, Veteran = 16, Ledge = 32, Planted = 64, Pollard = 128 };

struct Dice {
    uint64_t s;
    explicit Dice(uint64_t a) : s(a * 0x9E3779B97F4A7C15ull + 0x632BE59BD9B4E019ull) {}
    uint64_t next() { uint64_t z = (s += 0x9E3779B97F4A7C15ull); z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull; z = (z ^ (z >> 27)) * 0x94D049BB133111EBull; return z ^ (z >> 31); }
    double operator()() { return (next() >> 11) * 0x1.0p-53; }
    double in(double a, double b) { return a + (b - a) * (*this)(); }
    double bell() { return (*this)() + (*this)() + (*this)() + (*this)() - 2; }
};

struct Shape {
    vector<V3> p, n; vector<int> t;
    int add(V3 v, V3 soft = {}) { p.push_back(v); n.push_back(soft); return p.size() - 1; }
    void tri(int a, int b, int c) { t.push_back(a); t.push_back(b); t.push_back(c); }
};

inline V3 bearing(double deg) { double a = deg * M_PI / 180; return {std::cos(a), 0, std::sin(a)}; }
inline void frameOf(V3 d, V3& u, V3& v) { u = unit(cross(d, std::fabs(d.y) < 0.9 ? V3{0, 1, 0} : V3{1, 0, 0})); v = cross(d, u); }

struct Grower {
    const Plant& q; int level; Shape& s; Dice r;
    Grower(const Plant& a, int l, Shape& o) : q(a), level(l), s(o), r(a.seed) {}

    void tube(const vector<V3>& c, const vector<double>& rad, int sides, double rough = 0, bool jag = false) {
        int n = c.size(), base = s.p.size(); V3 u, v; frameOf(unit(c[1] - c[0]), u, v);
        double ph = r() * 6.28;
        vector<double> lump(sides); for (auto& l : lump) l = 1 + rough * r.in(-1, 1);
        for (int i = 0; i < n; i++) {
            V3 d = unit(c[min(i + 1, n - 1)] - c[max(i - 1, 0)]);
            u = unit(u - d * dot(u, d)); v = cross(d, u);
            for (int k = 0; k < sides; k++) {
                double a = ph + k * 2 * M_PI / sides, w = rad[i] * lump[k];
                V3 e = c[i] + (u * std::cos(a) + v * std::sin(a)) * w;
                if (jag && i == n - 1) e = e + d * (rad[i] * r.in(-0.6, 2.2));
                s.add(e);
            }
        }
        for (int i = 0; i + 1 < n; i++) for (int k = 0; k < sides; k++) {
            int a = base + i * sides + k, b = base + i * sides + (k + 1) % sides, e = a + sides, f = b + sides;
            s.tri(a, b, f); s.tri(a, f, e);
        }
        int lo = s.add(c[0]), hi = s.add(c[n - 1] - (jag ? unit(c[n - 1] - c[n - 2]) * (rad[n - 1] * 0.5) : V3{}));
        for (int k = 0; k < sides; k++) { int l = (k + 1) % sides; s.tri(lo, base + l, base + k); s.tri(hi, base + (n - 1) * sides + k, base + (n - 1) * sides + l); }
    }

    vector<V3> axis; vector<double> thick;
    V3 along(double h) const {
        double f = clampd(h / max(1e-6, (double)q.height), 0, 1) * (axis.size() - 1); int i = min((int)f, (int)axis.size() - 2); return axis[i] + (axis[i + 1] - axis[i]) * (f - i);
    }
    double radius(double h) const {
        double f = clampd(h / q.height, 0, 1) * (thick.size() - 1); int i = min((int)f, (int)thick.size() - 2); return thick[i] + (thick[i + 1] - thick[i]) * (f - i);
    }
    void stem(double crook, double sweep, double tip) {
        int n = level == 0 ? 10 : level == 1 ? 5 : 3; axis.clear(); thick.clear();
        V3 to = bearing(q.toward), down = bearing(q.slopeTo); double lean = std::tan(min(1.2, q.lean * M_PI / 180.0));
        double a1 = r() * 6.28, a2 = r() * 6.28, f1 = r.in(0.6, 1.3), f2 = r.in(1.6, 3.1);
        for (int i = 0; i < n; i++) {
            double t = double(i) / (n - 1), h = t * q.height;
            V3 b = V3{0, h, 0} + to * (lean * h);
            double bow = sweep * q.height * (std::exp(-t * 6) - 1) * -1;
            b = b + down * bow;
            double w = crook * q.height * t * (1.2 - t);
            b = b + V3{std::cos(a1) * std::sin(t * 6.28 * f1) + 0.5 * std::cos(a2) * std::sin(t * 6.28 * f2), 0, std::sin(a1) * std::sin(t * 6.28 * f1) + 0.5 * std::sin(a2) * std::sin(t * 6.28 * f2)} * w;
            axis.push_back(b);
            double R = q.girth * 0.5;
            thick.push_back(max(0.012, R * mix(1, tip, std::pow(t, 0.8))));
        }
    }
    void trunk(double upTo = 1, bool jag = false) {
        if (level >= 3 && q.kind != Snag) { if (closure() < 0.7 || deadTop()) prop(deadTop() ? q.height : q.height * q.bare + 0.3); return; } int sides = level == 0 ? (q.girth > 0.5 ? 13 : q.girth > 0.18 ? 10 : 7) : level == 1 ? 6 : 3; int n = axis.size();
        vector<V3> c; vector<double> w; double R = q.girth * 0.5, sink = min(3.0, 0.25 + R * (1 + 2 * std::tan(min(1.25, q.slope * M_PI / 180.0))));
        c.push_back(axis[0] - V3{0, sink, 0}); w.push_back(R * 1.9);
        if (level < 2) { c.push_back(axis[0] + V3{0, 0.02, 0}); w.push_back(R * 1.55); c.push_back(along(R * 2.2)); w.push_back(R * 1.12); }
        for (int i = 1; i < n; i++) { double h = q.height * i / (n - 1); if (h > R * 3 && h < q.height * upTo - 0.05) { c.push_back(axis[i]); w.push_back(thick[i]); } }
        c.push_back(along(q.height * upTo)); w.push_back(radius(q.height * upTo));
        tube(c, w, sides, level == 0 ? 0.13 : 0, jag && level < 2);
        if (level == 0 && R > 0.06) {
            int k = 4 + r.next() % 4; double a0 = r() * 360;
            for (int i = 0; i < k; i++) {
                double a = a0 + 360.0 * i / k + r.in(-24, 24); V3 d = bearing(a); double fall = -std::tan(q.slope * M_PI / 180.0) * -std::cos((a - q.slopeTo) * M_PI / 180), l = R * r.in(3.0, 6.2);
                V3 g = d * l + V3{0, -fall * l - R * 0.5, 0};
                tube({V3{0, R * 1.3, 0} + d * (R * 0.45), d * (l * 0.5) + V3{0, -fall * l * 0.5 + R * 0.22, 0}, g}, {R * 0.62, R * 0.36, R * 0.1}, 5);
            }
        }
    }

    V3 heart{}, core{}; double fir = 0;
    V3 outward(V3 v) const {
        if (fir > 0) { V3 a = along(clampd(v.y, 0, q.height)); V3 o{v.x - a.x, 0, v.z - a.z}; return unit(unit(o + V3{1e-6, 0, 0}) * 0.85 + V3{0, 0.55, 0}); }
        return unit(unit(v - core) * 0.62 + unit(v - heart) * 0.5 + V3{0, 0.12, 0});
    }
    void leaf(V3 a, V3 b, V3 c) { int k = s.p.size(); V3 f = unit(cross(b - a, c - a)), m = outward((a + b + c) * (1.0 / 3)); if (dot(f, m) < 0) { std::swap(b, c); f = f * -1; } for (V3 v : {a, b, c}) s.add(v, unit(outward(v) + f * 0.35)); s.tri(k, k + 1, k + 2); }
    void spray(V3 root, V3 dir, double length, double width, double droop, double lift, int parts) {
        V3 side = unit(cross(dir, V3{0, 1, 0})); double skew = r.in(-0.12, 0.12) * length;
        auto spine = [&](double t) { return root + dir * (length * t) + V3{0, -droop * length * t * t + lift * length * t * t * t, 0} + side * (skew * t * t); };
        if (parts <= 1) { V3 m = spine(0.62), n = spine(1); double w = width * r.in(0.8, 1.25), h = width * r.in(0.2, 0.5); leaf(root, n, m + side * w - V3{0, h, 0}); leaf(root, m - side * w - V3{0, h, 0}, n); if (level == 2) leaf(root, m - V3{0, width * 0.9, 0}, n); return; }
        for (int i = 0; i < parts; i++) {
            double t = 0.16 + 0.70 * i / max(1, parts - 1), w = width * std::pow(std::sin(M_PI * std::pow(clampd(t, 0.05, 0.96), 0.7)), 0.75); double g = 0.44 / parts;
            for (int e = -1; e <= 1; e += 2) { if (r() < 0.05) continue; double k = w * r.in(0.65, 1.3); V3 q = spine(min(1.0, t + g * r.in(0.6, 1.3))) + side * (e * k) - V3{0, k * r.in(0.25, 1.0), 0}; V3 a = spine(t - g), b = spine(t + g * 1.2); if (e > 0) leaf(a, b, q); else leaf(b, a, q); }
        }
        V3 e = spine(1), a = spine(0.72); double w = width * 0.36; leaf(a + side * w - V3{0, w * 0.3, 0}, a - side * w - V3{0, w * 0.3, 0}, e); leaf(root + V3{0, 0.02, 0} + side * 0.03, root - side * 0.03, a);
    }
    void puff(V3 c, V3 size, int n, double cover = 1.0, double up = 0.35) {
        core = c; double area = 4 * M_PI * std::pow((std::pow(size.x * size.y, 1.6) + std::pow(size.x * size.z, 1.6) + std::pow(size.y * size.z, 1.6)) / 3, 1 / 1.6); double cap = level == 0 ? clampd(0.08 + 0.05 * q.height, 0.13, 0.5) : level == 1 ? clampd(0.16 + 0.09 * q.height, 0.28, 0.95) : clampd(0.3 + 0.14 * q.height, 0.5, 2.0); if (level < 2) n = clampd(area * cover / (0.42 * cap * cap * 0.6), n * 0.7, n * (q.height < 6 ? 2.8 : 2.2) / (level ? 1.3 : 1)); double l = std::sqrt(area * cover / (0.42 * n)), ph = r() * 6.28; double lumpA = r() * 6.28, lumpB = r() * 6.28;
        for (int i = 0; i < n; i++) {
            double y = 1 - 2 * (i + r.in(0.1, 0.9)) / n, q = std::sqrt(max(0.0, 1 - y * y)), a = ph + i * 2.39996 + r.in(-0.4, 0.4); V3 d{std::cos(a) * q, y, std::sin(a) * q};
            double k = (0.80 + 0.13 * std::sin(a * 2 + lumpA) + 0.10 * std::sin(y * 5 + lumpB)) * r.in(0.80, 1.1); V3 m = c + V3{d.x * size.x * k, d.y * size.y * k * (d.y < 0 ? 0.75 : 1), d.z * size.z * k};
            V3 nrm = unit(d + V3{r.in(-0.55, 0.55), up + r.in(-0.3, 0.4), r.in(-0.55, 0.55)}), u, v; frameOf(nrm, u, v); double b = r() * 6.28; V3 x = u * std::cos(b) + v * std::sin(b), z = cross(nrm, x); double g = min(l, cap * 1.35) * r.in(0.7, 1.3);
            leaf(m + x * (g * 0.66), m - x * (g * 0.4) + z * (g * r.in(0.36, 0.62)), m - x * (g * 0.4) - z * (g * r.in(0.36, 0.62)));
        }
    }
    void clump(V3 c, V3 size, double rough, int fine, double turn = 0) {
        static const auto balls = [] {
            vector<Shape> o; double g = 1.6180339887;
            Shape b; for (V3 v : {V3{-1, g, 0}, {1, g, 0}, {-1, -g, 0}, {1, -g, 0}, {0, -1, g}, {0, 1, g}, {0, -1, -g}, {0, 1, -g}, {g, 0, -1}, {g, 0, 1}, {-g, 0, -1}, {-g, 0, 1}}) b.add(unit(v));
            for (int k : {0,11,5,0,5,1,0,1,7,0,7,10,0,10,11,1,5,9,5,11,4,11,10,2,10,7,6,7,1,8,3,9,4,3,4,2,3,2,6,3,6,8,3,8,9,4,9,5,2,4,11,6,2,10,8,6,7,9,8,1}) b.t.push_back(k);
            Shape oct; for (V3 v : {V3{1,0,0},{-1,0,0},{0,1,0},{0,-1,0},{0,0,1},{0,0,-1}}) oct.add(v);
            for (int k : {2,4,0,2,0,5,2,5,1,2,1,4,3,0,4,3,5,0,3,1,5,3,4,1}) oct.t.push_back(k);
            o.push_back(oct); o.push_back(b);
            Shape d = b; d.t.clear(); std::map<std::pair<int, int>, int> m;
            auto half = [&](int x, int y) { auto k = std::make_pair(min(x, y), max(x, y)); auto i = m.find(k); if (i != m.end()) return i->second; return m[k] = d.add(unit(d.p[x] + d.p[y])); };
            for (size_t i = 0; i < b.t.size(); i += 3) { int x = b.t[i], y = b.t[i+1], z = b.t[i+2], u = half(x, y), v = half(y, z), w = half(z, x); for (int k : {x,u,w,y,v,u,z,w,v,u,v,w}) d.t.push_back(k); }
            o.push_back(d); return o;
        }();
        const Shape& b = balls[fine]; int base = s.p.size(); double ca = std::cos(turn), sa = std::sin(turn);
        for (V3 v : b.p) { double k = 1 + rough * r.in(-1, 1); V3 w{v.x * size.x * k, v.y * size.y * k, v.z * size.z * k}; if (w.y < 0) w.y *= 0.72; V3 g{w.x * ca - w.z * sa, w.y, w.x * sa + w.z * ca}; double j = level >= 2 ? 0.6 : 0.15; s.add(c + g, unit(unit(g) + V3{r.in(-j, j), r.in(-j, j) + 0.1, r.in(-j, j)})); }
        for (int k : b.t) s.t.push_back(base + k);
    }
    double side(double deg) const { return 1 - q.flag * (0.5 - 0.5 * std::cos((deg - q.flagTo) * M_PI / 180)); }

    bool deadTop() const { return (q.kind == Spruce || q.kind == Larch) && q.height > 9 && q.seed % (q.age > 110 ? 7 : 19) == 0; }
    void spire(bool airy) {
        double H = q.height, R = q.spread, low = H * q.bare; double burnt = q.state & Burnt ? 0.35 : 1, end = deadTop() ? 0.84 + (q.seed >> 8) % 9 * 0.01 : 0.97;
        fir = 1; if (level >= 3) { if (level == 3) cone(low, 6, 3); else if (H < 3) tent(H, R); else cone(low, 5, 1); return; }
        int tiers = level == 0 ? (int)clampd((H - low) / (airy ? 0.55 : 0.40), 8, airy ? 27 : 34) : level == 1 ? (int)clampd((H - low) / 0.6, 7, 26) : (int)clampd((H - low) / 1.2, 6, 14);
        double turn = r() * 360, full = r.in(0.62, 1.0), gapA = r() * 360, gapH = r.in(0.2, 0.7);
        for (int i = 0; i < tiers; i++) {
            double t = (i + r.in(0.1, 0.9)) / tiers, h = low + (H * end - low) * t;
            double shape = std::pow(1 - t, full) * (0.55 + 0.45 * smooth(0, 0.16, t)) + 0.05;
            int k = level == 0 ? (t < 0.75 ? 5 : 4) + (int)(r.next() % 2) : 4; turn += 137.5;
            for (int j = 0; j < k; j++) {
                double a = turn + 360.0 * j / k + r.in(-22, 22), f = side(a);
                if (r() > burnt || (level == 0 && r() < 0.07)) continue;
                if (level == 0 && std::cos((a - gapA) * M_PI / 180) > 0.75 && std::fabs(t - gapH) < 0.12) continue;
                double l = R * shape * f * r.in(0.68, 1.16); if (l < 0.12) l = 0.12;
                double up = mix(-0.22, 0.55, t) + r.in(-0.08, 0.08); V3 d = unit(bearing(a) + V3{0, up, 0});
                double hh = h + r.in(-0.25, 0.25) * (H - low) / tiers;
                spray(along(hh), d, l, l * (airy ? 0.22 : level == 0 ? 0.36 : level == 1 ? 0.4 : 0.7) + 0.05, mix(airy ? 0.2 : 0.42, 0.05, t), airy ? 0.12 : 0.24, level == 0 ? (l > 1.7 ? 4 : l > 0.9 ? 3 : 2) : 1);
            }
        }
        if (level < 2 && end > 0.96) for (int i = 0; i < (level == 0 ? 7 : 3); i++) { double t = r.in(0.9, 0.99); V3 o = along(H * t), d = unit(bearing(r() * 360) + V3{0, 0.9, 0}); spray(o, d, 0.12 + (1 - t) * H * 0.3, 0.06, 0.1, 0, 1); }
        if (level == 0 && low > 1.2) {
            int n = 3 + r.next() % 6;
            for (int i = 0; i < n; i++) { double h = low * r.in(0.35, 1), a = r() * 360, l = R * r.in(0.15, 0.5); V3 o = along(h), d = bearing(a); double w = radius(h) * 0.22; tube({o, o + d * l * 0.55 - V3{0, l * 0.1, 0}, o + d * l - V3{0, l * 0.3, 0}}, {w, w * 0.6, 0.01}, 3); }
        }
    }
    void cone(double low, int sides, int rings) {
        Dice m(q.seed ^ 0x33); double H = q.height * (deadTop() ? 0.88 : 1), full = m.in(0.62, 1.15), gapT = m.in(0.15, 0.75), gapA = m() * 360; int base = s.p.size(), under = s.add(along(low + (H - low) * 0.05)); double ph = r() * 360;
        for (int i = 0; i < rings; i++) { double t = double(i) / rings; for (int k = 0; k < sides; k++) { double a = ph + 360.0 * k / sides + i * 23, w = q.spread * std::pow(1 - t, full) * side(a) * (std::fabs(t - gapT) < 0.2 && std::cos((a - gapA) * M_PI / 180) > 0.3 ? 0.5 : 1) * (k & 1 ? r.in(0.42, 0.8) : r.in(0.75, 1.15)); s.add(along(low + (H - low) * max(0.0, t + r.in(-0.07, 0.07) - (k & 1 ? 0.0 : 0.05))) + bearing(a) * w, unit(bearing(a) * 0.85 + V3{0, 0.5, 0})); } }
        int top = s.add(along(H), {0, 1, 0}); auto id = [&](int i, int k) { return base + 1 + i * sides + k % sides; }; (void)under;
        for (int k = 0; k < sides; k++) { s.tri(base, id(0, k), id(0, k + 1)); s.tri(top, id(rings - 1, k + 1), id(rings - 1, k)); for (int i = 0; i + 1 < rings; i++) { s.tri(id(i, k), id(i + 1, k), id(i + 1, k + 1)); s.tri(id(i, k), id(i + 1, k + 1), id(i, k + 1)); } }
    }

    void tent(double H, double R) {
        int base = s.p.size(); double a = r() * 360; for (int k = 0; k < 4; k++) { V3 d = bearing(a + k * 90 + r.in(-25, 25)); s.add(d * (R * r.in(0.75, 1.15)) + V3{0, -0.05 - R * std::tan(q.slope * M_PI / 180.0) * dot(d, bearing(q.slopeTo)), 0}, unit(d + V3{0, 0.7, 0})); }
V3 ridge = bearing(a + 45) * (R * r.in(0.3, 0.55)); int t0 = s.add(ridge + V3{0, H * r.in(0.72, 0.95), 0}, unit(ridge * (0.5 / max(R, 0.1)) + V3{0, 1, 0})), t1 = s.add(ridge * -1 + V3{0, H * r.in(0.72, 0.95), 0}, unit(ridge * (-0.5 / max(R, 0.1)) + V3{0, 1, 0}));
        s.tri(t0, base + 1, base); s.tri(t1, base + 3, base + 2); s.tri(t0, t1, base + 1); s.tri(t1, base + 2, base + 1); s.tri(t1, t0, base + 3); s.tri(t0, base, base + 3);
    }
    void body(V3 c, V3 z, int sides, int rings) {
        int base = s.p.size(); double ph = r() * 360; s.add(c - V3{0, z.y * 0.72, 0}, {0, -1, 0});
        for (int i = 0; i < rings; i++) for (int k = 0; k < sides; k++) {
            double y = rings == 1 ? r.in(-0.25, 0.2) : (i ? 0.5 : -0.35) + r.in(-0.15, 0.15), a = ph + 360.0 * (k + 0.5 * (i & 1)) / sides + r.in(-12, 12), w = std::sqrt(1 - y * y) * r.in(0.82, 1.14); V3 d = bearing(a);
            V3 o{d.x * z.x * w, y * z.y * (y < 0 ? 0.72 : 1), d.z * z.z * w}; s.add(c + o, unit(unit(V3{o.x / z.x, o.y / z.y, o.z / z.z}) + V3{r.in(-0.35, 0.35), 0.12 + r.in(-0.3, 0.3), r.in(-0.35, 0.35)}));
        }
        int top = s.add(c + V3{r.in(-0.25, 0.25) * z.x, z.y, r.in(-0.25, 0.25) * z.z}, {0, 1, 0}); auto id = [&](int i, int k) { return base + 1 + i * sides + k % sides; };
        for (int k = 0; k < sides; k++) { s.tri(base, id(0, k), id(0, k + 1)); s.tri(top, id(rings - 1, k + 1), id(rings - 1, k)); if (rings > 1) { s.tri(id(0, k), id(1, k), id(0, k + 1)); s.tri(id(0, k + 1), id(1, k), id(1, k + 1)); } }
    }
    struct Mass { V3 c, z; };
    vector<Mass> gather(int n, double tips, double peak) const {
        Dice m(q.seed ^ 0x77); vector<Mass> o; double H = q.height, R = q.spread, low = H * q.bare, D = H - low; if (H < 3.5) n = min(n, 2); else if (H < 7) n = min(n, 3);
        double turn = m() * 360; for (int i = 0; i < n; i++) {
            turn += 137.5 + m.in(-28, 28); double t = i == 0 ? peak : n < 3 ? 0.36 : mix(0.2, peak - 0.06, (i - 1 + m.in(0.1, 0.9)) / (n - 1)), f = side(turn);
            double wide = R * (i == 0 ? m.in(0.56, 0.74) : m.in(0.44, 0.64)) * std::sqrt(f), off = i == 0 ? R * m.in(0.05, 0.25) : max(0.0, R * f * m.in(0.86, 1.12) - wide * 0.9);
            double tall = D * (i == 0 ? (1 - peak) * m.in(1.0, 1.15) : m.in(0.21, 0.32)); tall = min(tall, max(wide * tips * 1.5, D * 0.1)); if (i == 0) t = 1 - tall / D;
            o.push_back({along(low + D * t) + bearing(turn) * off, {wide * m.in(0.9, 1.15), tall, wide * m.in(0.88, 1.12)}});
        }
        return o;
    }
    void prop(double upTo) { if (q.girth < 0.05) return; V3 a = axis[0], b = along(upTo); double w = max(0.05, q.girth * 0.6); int k = s.p.size(); for (int i = 0; i < 3; i++) s.add(a + bearing(i * 120 + 20) * w - V3{0, 0.4 + w * std::tan(min(1.2, q.slope * M_PI / 180.0)), 0}); for (int i = 0; i < 3; i++) s.add(b + bearing(i * 120 + 20) * (w * 0.55)); for (int i = 0; i < 3; i++) { int j = (i + 1) % 3; s.tri(k + i, k + i + 3, k + j + 3); s.tri(k + i, k + j + 3, k + j); } }
    void crown(bool leader, int n, double tips, double peak, double rise) {
        double H = q.height, low = H * q.bare; bool burnt = q.state & Burnt; heart = along((H + low) * 0.5);
        if (level == 4) { if (H < 4.2) { tent(H, q.spread); return; } auto ms = gather(n, tips, peak); if (closure() < 0.6) prop(low + (H - low) * 0.35); if (burnt) return; Mass a = ms[0], b = a; if (ms.size() > 1) { V3 c{}, z{}; int k = 0; for (size_t i = 1; i < ms.size(); i++) { c = c + ms[i].c; z = z + ms[i].z; k++; } b = {c * (1.0 / k), z * (1.0 / k)}; b.z = {max(b.z.x * 1.3, q.spread * 0.82), b.z.y * 1.5, max(b.z.z * 1.3, q.spread * 0.74)}; } body(a.c, a.z * 1.05, 4, 1); if (ms.size() > 1) body(b.c, b.z, 5, 1); return; }
        auto ms = gather(n, tips, peak);
        if (level == 3) { if (closure() < 0.85) prop(low + (H - low) * 0.4); if (burnt) return; int k = min((int)ms.size(), 3); for (int i = 0; i < k; i++) { Mass g = ms[i]; double up = ms.size() > 3 && i ? 1.18 : 1.04; heart = g.c; body(g.c, g.z * up, 5, 1); puff(g.c, g.z * (up * 1.05), 4, 0.45); } return; }
        double fork = leader ? H * 0.93 : clampd(low * 1.05, H * 0.28, H * 0.55); trunk(leader ? 0.93 : fork / H);
        if (level == 2) { for (auto& g : ms) { heart = g.c; V3 o = along(leader ? min(g.c.y, H * 0.85) : fork * 0.96); double w = radius(fork) * 0.45; if (len(g.c - o) > 0.4) tube({o, g.c}, {w, w * 0.5}, 3); if (burnt) continue; body(g.c, g.z * 0.8, 5, 2); puff(g.c, g.z * 1.04, 15, 0.75); } return; }
        int parts = level == 0 ? (int)clampd(44.0 / ms.size(), 5, 11) : 4;
        for (size_t i = 0; i < ms.size(); i++) {
            Mass g = ms[i]; double hd = std::hypot(g.c.x, g.c.z); V3 o = along(leader ? clampd(g.c.y - rise * hd, low * 0.8, H * 0.88) : fork * (i == 0 ? 0.985 : r.in(0.84, 0.985))); double L = len(g.c - o), w = min(radius(o.y) * (i == 0 && !leader ? 0.80 : leader ? 0.45 : r.in(0.5, 0.68)), 0.03 + L * 0.05);
            V3 k1 = o + (g.c - o) * 0.36 + V3{r.bell(), 0, r.bell()} * (L * 0.07) + V3{0, L * (leader ? -0.03 : 0.07), 0}, k2 = o + (g.c - o) * 0.72 + V3{r.bell(), 0, r.bell()} * (L * 0.06) + V3{0, L * (leader ? 0 : 0.05), 0}; V3 tip = g.c + V3{0, g.z.y * 0.45, 0};
            if (L > 0.25) tube({o - unit(g.c - o) * w * 0.4, k1, k2, tip}, {w * 1.15, w * 0.8, w * 0.55, w * 0.2}, level == 0 ? (w > 0.08 ? 7 : 5) : 3);
            heart = g.c; double ph = r() * 360;
            for (int j = 0; j < parts; j++) {
                double y = 1 - 1.55 * (j + r.in(0.2, 0.8)) / parts, qh = std::sqrt(max(0.0, 1 - y * y)); V3 d = bearing(ph + j * 137.5 + r.in(-18, 18)) * qh; double k = r.in(0.5, 0.78); V3 e = g.c + V3{d.x * g.z.x * k, y * g.z.y * k, d.z * g.z.z * k};
                if (level == 0) { double u = r.in(0.1, 0.95); V3 b = k1 + (k2 - k1) * u; double bw = w * mix(0.42, 0.26, u); tube({b, (b + e) * 0.5 + V3{0, len(e - b) * 0.07, 0}, e}, {bw, bw * 0.7, 0.01}, 3); }
                if (burnt && r() < 0.85) continue; double z = std::pow(g.z.x * g.z.z, 0.5) * (level == 0 ? 0.44 : 0.56) * r.in(0.8, 1.25); puff(e, {z, min(z * r.in(0.6, 0.9), g.z.y * 0.62), z * r.in(0.85, 1.15)}, level == 0 ? 19 : 12, 0.95);
            }
        }
        if (level == 0 && H > 6) { int stubs = r.next() % 4; for (int i = 0; i < stubs; i++) { double h = fork * r.in(0.45, 0.95), l = r.in(0.15, 0.7); V3 o = along(h), d = bearing(r() * 360); double w = radius(h) * r.in(0.12, 0.25); tube({o, o + d * l + V3{0, l * 0.2, 0}}, {w, w * 0.6}, 4); } }
    }
    double closure() const { return (q.thicket >> 4) / 15.0; }

    void bush(int stems, double flare, double top, double tips, bool hug) {
        double H = q.height, R = q.spread; V3 down = bearing(q.slopeTo); double tilt = std::tan(q.slope * M_PI / 180.0);
        auto land = [&](V3 v) { return -tilt * (v.x * down.x + v.z * down.z); };
        heart = {0, H * 0.25, 0}; if (level == 4) { tent(H, R); return; } if (level >= 2) { clump({0, H * 0.4, 0}, {R * 0.8, H * 0.5, R * 0.8}, 0.2, level == 2 ? 1 : 0, r() * 6); puff({0, H * 0.42, 0}, {R * 0.98, H * 0.62, R * 0.98}, level == 2 ? 34 : 6, 0.5); return; }
        if (level == 1) stems = max(3, stems / 2);
        double turn = r() * 360;
        for (int i = 0; i < stems; i++) {
            turn += 137.5 + r.in(-25, 25); double f = std::sqrt((i + 0.4) / stems) * flare, l = R * f * side(turn) * r.in(0.75, 1.1); V3 d = bearing(turn), e = d * l; double h = H * mix(1, top, f) * r.in(0.72, 1.02);
            V3 o = d * (0.05 + R * 0.07 * r()); o.y = land(o) - 0.15; e.y = (hug ? land(e) : land(e) * 0.5) + h * 0.8;
            V3 m = o + (e - o) * 0.5 + d * (hug ? -0.02 * l : -0.12 * l) + V3{0, h * (hug ? 0.24 : 0.12), 0}; double w = 0.012 + H * 0.0065;
            tube({o, m, e}, {w * r.in(1, 1.7), w, w * 0.45}, level == 0 ? 4 : 3);
            if (q.state & Burnt && r() < 0.85) continue;
            double z = R * tips * r.in(0.75, 1.25);
            puff(e, {z * 1.15, min(h * 0.45, z * 0.9), z * r.in(0.85, 1.25)}, level == 0 ? 24 : 12, 0.95, 0.5);
            if (level == 0) { V3 c = m + (e - m) * r.in(0.1, 0.6) + bearing(r() * 360) * (z * 0.7); puff(c, {z, min(h * 0.38, z * 0.8), z}, 20, 0.95, 0.4); }
        }
    }
    void mound() {
        double H = q.height, R = q.spread; V3 down = bearing(q.slopeTo); double tilt = std::tan(q.slope * M_PI / 180.0); int n = level == 0 ? 9 : level == 1 ? 5 : 1; double turn = r() * 360; heart = {0, -H * 0.4, 0};
        if (level == 4) { tent(H, R); return; } if (level >= 2) { clump({0, H * 0.3, 0}, {R * 0.8, H * 0.55, R * 0.7}, 0.22, level == 2 ? 1 : 0, turn); puff({0, H * 0.35, 0}, {R * 0.95, H * 0.7, R * 0.85}, level == 2 ? 26 : 5, 0.5, 0.6); return; }
        for (int i = 0; i < n; i++) { turn += 137.5; double f = std::sqrt((i + 0.2) / n) * R * 0.72 * side(turn); V3 c = bearing(turn) * f; c.y = -tilt * (c.x * down.x + c.z * down.z) + H * 0.22 * (1.2 - f / R); puff(c, {R * r.in(0.28, 0.46), H * r.in(0.4, 0.75) * (1.15 - 0.5 * f / R), R * r.in(0.26, 0.44)}, level == 0 ? 30 : 12, 0.9, 0.5); }
        if (level == 0) for (int i = 0; i < 9; i++) { double a = r() * 360, l = R * r.in(0.5, 0.95); V3 d = bearing(a), o = d * (l * 0.35), e = d * (l * 1.15); o.y = H * 0.4 - tilt * dot(o, down); e.y = -tilt * dot(e, down) + 0.03; V3 m = (o + e) * 0.5 + V3{0, H * r.in(0.35, 0.65), 0}; tube({o, m, e}, {0.014, 0.012, 0.008}, 3); }
    }
    void pollard() {
        double h = q.height * q.bare; V3 o = along(h); heart = o; double R = radius(h); if (level < 2) clump(o, {R * 1.7, R * 1.4, R * 1.7}, 0.2, level == 0 ? 1 : 0, r() * 6);
        int n = level == 0 ? 20 : level == 1 ? 7 : 1; if (level >= 2) { puff(along((h + q.height) / 2), {q.spread * 0.8, (q.height - h) * 0.55, q.spread * 0.8}, level == 2 ? 22 : 8); return; }
        double turn = r() * 360; for (int i = 0; i < n; i++) { turn += 137.5; double f = std::sqrt((i + 0.3) / n), l = (q.height - h) * r.in(0.7, 1.05) * (1.1 - 0.35 * f); V3 d = bearing(turn), a = o + d * (R * 1.2 * f) + V3{0, R * 0.7, 0}, e = a + d * (q.spread * f) + V3{0, l * 0.9, 0}; tube({a, (a + e) * 0.5 + V3{0, l * 0.08, 0}, e}, {R * 0.14, R * 0.09, 0.01}, 3); V3 dir = unit(e - a); spray(a + (e - a) * 0.35, dir, l * 0.72, l * 0.13 + 0.05, 0.1, 0, level == 0 ? 2 : 1); }
    }
    void reeds() {
        double H = q.height, R = q.spread; if (level == 4) { tent(H, R); return; } if (level >= 2) { clump({0, H * 0.35, 0}, {R * 0.8, H * 0.6, R * 0.8}, 0.3, 0, r() * 6); return; }
        int n = level == 0 ? 46 : 14; for (int i = 0; i < n; i++) { double a = r() * 360, f = R * std::sqrt(r()) * 0.85, h = H * r.in(0.55, 1); V3 o = bearing(a) * f - V3{0, 0.1, 0}, d = bearing(a + r.in(-60, 60) + q.toward * 0.2) * (h * r.in(0.05, 0.3)); double w = level == 0 ? 0.014 : 0.04; tube({o, o + d * 0.35 + V3{0, h * 0.6, 0}, o + d + V3{0, h, 0}}, {w, w * 0.8, w * 0.3}, 3); }
    }
    void dead() {
        double H = q.height, cut = q.age > 25 ? r.in(0.55, 0.9) : r.in(0.8, 1.0);
        trunk(cut, true); if (level >= 3) return;
        int n = level == 0 ? (int)clampd(H * 1.6 * (q.age < 15 ? 1.4 : 0.7), 5, 30) : level == 1 ? 8 : 5; double turn = r() * 360;
        for (int i = 0; i < n; i++) { turn += 137.5 + r.in(-30, 30); double t = r.in(0.16, cut * 0.95), h = H * t, l = q.spread * (1.05 - t) * r.in(0.2, 0.8); V3 o = along(h), d = bearing(turn); double w = min(radius(h) * 0.4, 0.015 + l * 0.022); V3 e = o + d * l + V3{0, -l * r.in(0.05, 0.4), 0}; tube({o, o + (e - o) * 0.5 + V3{0, l * 0.08, 0}, e}, {w, w * 0.65, 0.01}, 3); }
    }
    void stump() {
        double R = q.girth * 0.5, H = q.height; int sides = level == 0 ? 11 : level == 1 ? 6 : 4; axis = {{0, 0, 0}, {0, H, 0}}; thick = {R, R * 0.86};
        int base = s.p.size(); double ph = r() * 6.28, tip = r() * 360; bool cut = q.state & Cut; double sink = 0.3 + R * 2 * std::tan(min(1.2, q.slope * M_PI / 180.0));
        double hs[4] = {-sink, 0.03, H * 0.45, H}, ws[4] = {2.0, 1.55, 1.08, 0.95};
        vector<double> lump(sides); for (auto& l : lump) l = r.in(0.82, 1.2);
        for (int i = 0; i < 4; i++) for (int k = 0; k < sides; k++) { double a = ph + k * 2 * M_PI / sides, w = R * ws[i] * mix(lump[k], 1, i / 4.0); double y = hs[i]; if (i == 3) y += cut ? R * 0.5 * std::cos(a - tip * M_PI / 180) + (std::cos(a - tip * M_PI / 180) > 0 ? 0 : R * 0.22) : r.in(-0.3, 1.2) * R * 1.4; s.add({std::cos(a) * w, y, std::sin(a) * w}); }
        int top = s.add({0, H + (cut ? R * 0.1 : -R * 0.3), 0}), low = s.add({0, -sink, 0});
        for (int k = 0; k < sides; k++) { int l = (k + 1) % sides; for (int i = 0; i < 3; i++) { int a = base + i * sides + k, b = base + i * sides + l; s.tri(a, a + sides, b + sides); s.tri(a, b + sides, b); } s.tri(top, base + 3 * sides + l, base + 3 * sides + k); s.tri(low, base + k, base + l); }
        if (level == 0 && R > 0.12) { int n = 3 + r.next() % 3; for (int i = 0; i < n; i++) { double a = 360.0 * i / n + r.in(-30, 30), l = R * r.in(2.4, 4); V3 d = bearing(a); double g = -std::tan(q.slope * M_PI / 180.0) * std::cos((a - q.slopeTo) * M_PI / 180); tube({d * R * 0.4 + V3{0, R * 0.8, 0}, d * l * 0.55 + V3{0, g * l * 0.55 + R * 0.15, 0}, d * l + V3{0, g * l - R * 0.4, 0}}, {R * 0.45, R * 0.3, R * 0.1}, 4); } }
    }
    void fallen() {
        double L = q.height, R = q.girth * 0.5; V3 d = bearing(q.toward) * std::cos(q.lean * M_PI / 180) + V3{0, std::sin(q.lean * M_PI / 180), 0}; V3 sidev = unit(cross(d, {0, 1, 0}));
        int n = level == 0 ? 9 : 3, sides = level == 0 ? 8 : level == 1 ? 5 : 3; vector<V3> c; vector<double> w; double b = r.in(-0.02, 0.02);
        for (int i = 0; i < n; i++) { double t = double(i) / (n - 1); c.push_back(d * (L * t) + sidev * (b * L * std::sin(t * 3.14)) + V3{0, R * mix(0.9, 0.35, t), 0}); w.push_back(max(0.03, R * mix(1.08, 0.36, t))); }
        tube(c, w, sides, level == 0 ? 0.1 : 0, true);
        if (level < 2) {
            if (q.state & Uprooted) {
                double P = R * r.in(3.6, 5.4); int k = level == 0 ? 13 : 6; int base = s.p.size(); V3 up = unit(cross(sidev, d)), o = c[0] - d * (R * 0.4);
                int f = s.add(o + d * (R * 1.5)), bk = s.add(o - d * (R * 1.3)); (void)f;
                vector<double> lump(k); for (int i = 0; i < k; i++) { double a = i * 6.2832 / k, z = P * r.in(0.66, 1.16); if (std::sin(a) < 0) z = min(z, R * 1.3); lump[i] = z; s.add(o + (sidev * std::cos(a) + up * std::sin(a)) * z - d * (R * r.in(-0.1, 0.8))); }
                for (int i = 0; i < k; i++) { int a = base + 2 + i, e = base + 2 + (i + 1) % k; s.tri(base, e, a); s.tri(bk, a, e); }
                if (level == 0) for (int i = 0; i < 11; i++) { double a = r.in(-0.3, 3.44), l = P * r.in(1.0, 1.55); V3 v = sidev * std::cos(a) + up * std::sin(a), st = o + v * (P * 0.5) - d * (R * 0.4); tube({st, st + v * (l * 0.35) - d * (l * 0.12), st + v * (l * 0.62) - d * (l * r.in(0, 0.4))}, {R * 0.22, R * 0.15, R * 0.04}, 3); }
            }
            int m = level == 0 ? (q.age < 12 ? 22 : q.age < 30 ? 11 : 4) : 3;
            for (int i = 0; i < m; i++) { double t = r.in(0.3, 0.97), a = r.in(-0.5, 3.64), l = q.spread * (1.15 - t) * r.in(0.25, 0.9); V3 o = c[0] + (c[n - 1] - c[0]) * t, v = unit(sidev * std::cos(a) + V3{0, 1, 0} * std::sin(a) + d * 0.7); double z = min(R * 0.35, 0.014 + l * 0.02); tube({o, o + v * l * 0.55, o + v * l - V3{0, l * 0.12, 0}}, {z, z * 0.6, 0.009}, 3); }
        }
    }

    void grow() {
        double S = q.slope > 12 ? min(0.05, q.slope * 0.0011) : 0;
        switch (q.kind) {
        case Spruce: stem(0.004, S * 0.6, 0.05); trunk(); spire(false); break;
        case Larch: stem(0.012, S * 1.6, 0.06); trunk(); spire(true); break;
        case Pine: stem(0.028, S, 0.2); q.age > 70 ? crown(true, 5, 0.42, 0.86, 0.25) : crown(true, 4, 0.75, 0.66, 0.2); break;
        case Birch: stem(0.026, S * 1.6, 0.12); crown(true, 5, 1.0, 0.68, 0.9); break;
        case Rowan: stem(0.035, S * 1.4, 0.2); crown(false, 4, 0.85, 0.64, 0.8); break;
        case Alder: stem(0.02, S, 0.14); crown(q.seed % 3 != 0, 5, 0.9, 0.62, 0.5); break;
        case Beech: stem(0.018, S, 0.3); crown(false, 6, 0.8, 0.68, 0.7); break;
        case Oak: stem(0.035, S, 0.35); crown(false, 6, 0.72, 0.70, 0.5); break;
        case Ash: stem(0.022, S, 0.25); crown(false, 5, 0.9, 0.68, 0.8); break;
        case Apple: stem(0.05, S, 0.4); crown(false, 4, 0.65, 0.66, 0.4); break;
        case Gorse: bush(10, 0.88, 0.7, 0.33, true); break;
        case Heath: mound(); break;
        case Reed: reeds(); break;
        case Willow: if (q.state & Pollard) { stem(0.05, 0, 0.75); trunk(q.bare); pollard(); break; } bush(level == 0 ? 11 : 9, 0.95, 0.66, 0.3, false); break;
        case Hazel: bush(12, 0.9, 0.7, 0.29, false); break;
        case Thorn: stem(0.05, S, 0.3); crown(false, 4, 0.6, 0.7, 0.3); break;
        case Juniper: bush(9, q.height > q.spread * 1.4 ? 0.62 : 0.9, 0.62, 0.32, true); break;
        case DwarfPine: bush(11, 0.95, 0.8, 0.27, true); break;
        case Bramble: mound(); break;
        case Snag: stem(0.012, S, 0.25); dead(); break;
        case Stump: stump(); break;
        case Fallen: fallen(); break;
        }
        V3 o{q.x, q.y, q.z}; (void)o;
    }
};
inline void growPlant(const Plant& p, int level, Shape& out) { if (level > 4) return; size_t a = out.p.size(); Grower g(p, level, out); g.grow(); for (size_t i = a; i < out.p.size(); i++) out.p[i] = out.p[i] + V3{p.x, p.y, p.z}; }
inline int plantLevel(const Plant& p, double distance, double near = 32) {
    if (p.height * 400 < distance) return 5;
    double d = distance * std::pow(13 / clampd(p.height, 1.0, 22), 0.7); int l = d < near ? 0 : d < near * 2.6 ? 1 : d < near * 5 ? 2 : d < near * 10 ? 3 : 4;
    return l >= 3 && p.kind < Snag && (p.thicket & 15) >= 12 ? 5 : l;
}
