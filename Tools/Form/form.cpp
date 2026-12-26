#include "mesh.hpp"
#include "rock0.hpp"
#include "press.hpp"
#include "mend.hpp"
#include "wall.hpp"

struct Grid {
    int w = 0, h = 0; double x0 = 0, z0 = 0, s = 1; vector<float> v;
    double at(double x, double z) const {
        double u = clampd((x - x0) / s, 0, w - 1.0001), t = clampd((z - z0) / s, 0, h - 1.0001); int i = u, j = t; u -= i; t -= j;
        auto g = [&](int a, int b) { return (double)v[size_t(clampd(j + b, 0, h - 1)) * w + size_t(clampd(i + a, 0, w - 1))]; };
        auto c = [](double t, double* k) { double q = 1 - t; k[0] = q * q * q / 6; k[1] = (3 * t * t * t - 6 * t * t + 4) / 6; k[2] = (3 * q * q * q - 6 * q * q + 4) / 6; k[3] = t * t * t / 6; };
        double a[4], b[4], r = 0; c(u, a); c(t, b);
        for (int y = 0; y < 4; y++) { double q = 0; for (int x = 0; x < 4; x++) q += a[x] * g(x - 1, y - 1); r += q * b[y]; }
        return r;
    }
    double linear(double x, double z) const {
        double u = clampd((x - x0) / s, 0, w - 1.0001), t = clampd((z - z0) / s, 0, h - 1.0001); int i = u, j = t; u -= i; t -= j; size_t k = size_t(j) * w + i;
        return mix(mix(v[k], v[k + 1], u), mix(v[k + w], v[k + w + 1], u), t);
    }
    bool holds(double x, double z) const { return x >= x0 && z >= z0 && x <= x0 + s * (w - 1) && z <= z0 + s * (h - 1); }
};
static Grid grid(int w, int h, double x0, double z0, double s) { Grid g; g.w = w; g.h = h; g.x0 = x0; g.z0 = z0; g.s = s; return g; }
static void blur(Grid& g, double sigma) {
    int r = std::ceil(sigma * 2.5); vector<float> k(2 * r + 1); double t = 0; for (int i = -r; i <= r; i++) t += k[i + r] = std::exp(-0.5 * i * i / (sigma * sigma)); for (auto& q : k) q /= t;
    vector<float> o(g.v.size());
    parallel(g.h, [&](size_t a, size_t b) { for (size_t j = a; j < b; j++) for (int i = 0; i < g.w; i++) { float q = 0; for (int n = -r; n <= r; n++) q += k[n + r] * g.v[j * g.w + min(g.w - 1, max(0, i + n))]; o[j * g.w + i] = q; } });
    parallel(g.h, [&](size_t a, size_t b) { for (size_t j = a; j < b; j++) for (int i = 0; i < g.w; i++) { float q = 0; for (int n = -r; n <= r; n++) q += k[n + r] * o[size_t(min(g.h - 1, max(0, int(j) + n))) * g.w + i]; g.v[j * g.w + i] = q; } });
}

struct World {
    Grid inner = grid(1025, 1153, -256, -312, 0.5), middle = grid(1025, 1025, -1024, -1024, 2), far = grid(513, 513, -4096, -4096, 16), hard = inner, kind = inner, soft = inner, softMiddle = middle, wide = inner;
    vector<std::pair<double, double>> ring;
    vector<Grid> innerSoft, middleSoft, farSoft;
    double growth = 1, fine = 0.5, press = 1; Relief relief; Grid wanted, wantedMiddle = middle, wantedFar = far, calm; bool reach = false;

    World(const string& f) {
        slurp(f + "/inner.f32", inner.v); slurp(f + "/middle.f32", middle.v); slurp(f + "/far.f32", far.v); wantedFar = far;
        if (std::ifstream(f + "/far8.f32")) { far = grid(1025, 1025, -4096, -4096, 8); slurp(f + "/far8.f32", far.v); }
        vector<uint8_t> b; slurp(f + "/inner-hard.u8", b); hard.v.resize(b.size()); for (size_t i = 0; i < b.size(); i++) hard.v[i] = b[i] / 255.f;
        slurp(f + "/inner-kind.u8", b); kind.v.assign(b.begin(), b.end()); for (size_t i = 0; i < b.size() && i < hard.v.size(); i++) if (b[i] == 13 || b[i] == 14 || b[i] == 15) hard.v[i] *= 0.1f;
        soft.v = inner.v; blur(soft, 4); wide.v = inner.v; blur(wide, 12); softMiddle.v = middle.v; blur(softMiddle, 5); blur(hard, 1.2);
        stack(inner, innerSoft, 7); stack(middle, middleSoft, 6); stack(far, farSoft, far.s < 10 ? 5 : 4);
        if (std::ifstream q(f + "/size.f32"); q) { slurp(f + "/size.f32", wanted.v); Grid g = grid(1025, 1153, -256, -312, 0.5); g.v = wanted.v; wanted = g; relief.load(f, f + "/../relief"); if (getenv("FORM_PRESS")) press = atof(getenv("FORM_PRESS")); }
        if (std::ifstream(f + "/size-middle.f32") && std::ifstream(f + "/size-far.f32")) { slurp(f + "/size-middle.f32", wantedMiddle.v); slurp(f + "/size-far.f32", wantedFar.v); reach = true; }
        if (std::ifstream t(f + "/footpaths.txt"); t) {
            calm = grid(1025, 1153, -256, -312, 0.5); calm.v.assign(size_t(1025) * 1153, 20.f); string line, word, name;
            while (getline(t, line)) {
                std::istringstream q(line); double wide, ax, az, bx, bz; if (!(q >> word >> name >> wide) || !(q >> ax >> az)) continue;
                while (q >> bx >> bz) {
                    double e = 20 + wide / 2; int i0 = max(0.0, (min(ax, bx) - e + 256) * 2), i1 = min(1024.0, (max(ax, bx) + e + 256) * 2), j0 = max(0.0, (min(az, bz) - e + 312) * 2), j1 = min(1152.0, (max(az, bz) + e + 312) * 2); double dx = bx - ax, dz = bz - az, l = max(1e-9, dx * dx + dz * dz);
                    for (int j = j0; j <= j1; j++) for (int i = i0; i <= i1; i++) { double x = i * 0.5 - 256, z = j * 0.5 - 312, t = clampd(((x - ax) * dx + (z - az) * dz) / l, 0, 1); float& c = calm.v[size_t(j) * 1025 + i]; c = min(c, float(max(0.0, std::hypot(x - ax - t * dx, z - az - t * dz) - wide / 2))); }
                    ax = bx; az = bz;
                }
            }
        }
        std::ifstream r(f + "/ring.txt"); double x, z; while (r >> x >> z) ring.push_back({x, z});
    }
    static void stack(const Grid& g, vector<Grid>& out, int n) { out = {g}; for (int k = 1; k < n; k++) { out.push_back(out.back()); double s = std::pow(2.0, k - 1) * 0.6; blur(out.back(), k == 1 ? s : s * 0.866); } }
    static double level(const vector<Grid>& g, double x, double z, double room) {
        double l = std::log2(max(1e-6, 0.8 * room / g[0].s)); if (l <= 0) return g[0].at(x, z);
        if (l >= g.size() - 1) return g.back().linear(x, z);
        int i = l; double t = l - i, a = i ? g[i].linear(x, z) : g[0].at(x, z); return mix(a, g[i + 1].linear(x, z), t);
    }
    double blend(double x, double z) const { double e = min(min(x + 256, 256 - x), min(z + 312, 264 - z)); return smooth(0, 28, e); }
    double height(double x, double z, double room = 0) const {
        double a = blend(x, z); if (a >= 1) return level(innerSoft, x, z, room);
        double e = min(min(x + 1024, 1024 - x), min(z + 1024, 1024 - z)), b = smooth(0, 180, e), o = b <= 0 ? level(farSoft, x, z, room) : b >= 1 ? level(middleSoft, x, z, room) : mix(level(farSoft, x, z, room), level(middleSoft, x, z, room), b);
        return a <= 0 ? o : mix(o, level(innerSoft, x, z, room), a);
    }
    void tilt(double x, double z, double& gx, double& gz) const {
        double a = blend(x, z);
        auto g = [&](const Grid& q, double e) { return std::pair{(q.linear(x + e, z) - q.linear(x - e, z)) / (2 * e), (q.linear(x, z + e) - q.linear(x, z - e)) / (2 * e)}; };
        auto i = g(soft, 1), m = softMiddle.holds(x, z) ? g(softMiddle, 4) : g(far, 16); gx = mix(m.first, i.first, a); gz = mix(m.second, i.second, a);
    }
    double wall(double x, double z) const {
        double best = 1e18; bool in = false; size_t n = ring.size();
        for (size_t i = 0, j = n - 1; i < n; j = i++) {
            auto [ax, az] = ring[j]; auto [bx, bz] = ring[i]; double dx = bx - ax, dz = bz - az, t = clampd(((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz), 0, 1), q = std::hypot(x - ax - t * dx, z - az - t * dz);
            best = min(best, q); if ((bz > z) != (az > z) && x < (ax - bx) * (z - bz) / (az - bz) + bx) in = !in;
        }
        return in ? -best : best;
    }
    double coarse(V3 p) const {
        double d = wall(p.x, p.z), r = fine;
        if (d < 0) r = fine * (1 + 0.9 * smooth(2, 9, -d));
        else r = fine + 0.012 * max(0.0, d - 14) + 0.018 * max(0.0, d - 260);
        double k = std::fabs(p.x) < 256 && p.z > -312 && p.z < 264 ? hard.linear(p.x, p.z) : 0.5;
        return min(r * (1.25 - 0.4 * k), 150.0);
    }
    double size(V3 p) const {
        double far = coarse(p); if (reach) { double e = min(min(p.x + 1024, 1024 - p.x), min(p.z + 1024, 1024 - p.z)), k = smooth(0, 180, e), a = wantedFar.linear(p.x, p.z); if (k > 0) a = mix(a, wantedMiddle.linear(p.x, p.z), k); far = min(far, max(0.5, fine / 0.5) * a); }
        if (wanted.v.empty()) return far;
        double b = blend(p.x, p.z); return b <= 0 ? far : mix(far, min(far, max(fine, 0.1) / 0.6 * wanted.linear(p.x, p.z)), b);
    }
    double clear(V3 p) const { return calm.v.empty() || !calm.holds(p.x, p.z) ? 20 : calm.linear(p.x, p.z); }
    double still(V3 p) const { return smooth(0.4, 3, clear(p)); }
    static double most(double off) { return off >= 19.9 ? 1e9 : off < 4 ? 0.9 : 0.9 + 0.6 * (off - 4); }
    V3 shift(V3 p, double room, double gx, double gz) const {
        double s = std::hypot(gx, gz); RockPoint r; r.at = p; r.slope = s; r.room = room; r.wall = wall(p.x, p.z);
        double a = blend(p.x, p.z), away = smooth(0.62, 1.15, s); r.hard = a <= 0 ? away : mix(away, hard.linear(p.x, p.z), a);
        r.out = unit({-gx, 1, -gz});
        if (r.wall < -1.5) return {0, 0, 0};
        V3 moved = rockShift(r, growth * (r.wall < 0 ? smooth(-1.5, 0, r.wall) : 1) * still(p));
        double far2 = len(moved), cap = min(4.0, min(most(clear(p)), most(max(0.0, r.wall - 1.3))));
        return far2 > cap ? moved * (cap / far2) : moved;
    }
    V3 foot(V3 p, V3 out, double room) const {
        auto f = [&](double t) { V3 b = p - out * t; return b.y - height(b.x, b.z, room); };
        double t = 0, v = f(0), e = 0.1 * room;
        for (int k = 0; k < 9 && std::fabs(v) > 0.003 * room; k++) {
            double g = -(f(t + e) - f(t - e)) / (2 * e); if (g < 0.2) g = 0.2 + std::fabs(g);
            double reach = max(0.6 * room, 0.5 * std::fabs(v)), step = clampd(v / g, -reach, reach), w = f(t + step);
            for (int n = 0; n < 3 && std::fabs(w) > std::fabs(v); n++) { step *= 0.4; w = f(t + step); }
            if (std::fabs(w) >= std::fabs(v)) break;
            t += step; v = w;
        }
        if (std::fabs(v) < 0.05 * room && std::fabs(t) < 3 * room) return p - out * t;
        auto F = [&](V3 q) { return q.y - height(q.x, q.z, room); }; v = F(p); e = 0.12 * room;
        for (int k = 0; k < 7 && std::fabs(v) > 0.004 * room; k++) {
            V3 g{(F({p.x + e, p.y, p.z}) - F({p.x - e, p.y, p.z})) / (2 * e), 1, (F({p.x, p.y, p.z + e}) - F({p.x, p.y, p.z - e})) / (2 * e)};
            double l = dot(g, g), step = clampd(-v / l, -0.5 * room / std::sqrt(l), 0.5 * room / std::sqrt(l)); V3 q = p + g * step; double w = F(q);
            for (int n = 0; n < 3 && std::fabs(w) > std::fabs(v); n++) { step *= 0.4; q = p + g * step; w = F(q); }
            if (std::fabs(w) >= std::fabs(v)) break;
            p = q; v = w;
        }
        return p;
    }
    bool settle(V3& p, V3& under, double room, double target) const {
        if (std::fabs(p.x) > 4095.999 || std::fabs(p.z) > 4095.999) { p.x = clampd(p.x, -4096, 4096); p.z = clampd(p.z, -4096, 4096); p.y = height(p.x, p.z, room); under = p; return true; }
        auto up = [&](V3 q) { double gx, gz; tilt(q.x, q.z, gx, gz); return unit({-gx, 1, -gz}); };
        V3 b = growth <= 0 ? V3{p.x, height(p.x, p.z, room), p.z} : foot(p, up(p), room); under = b; if (growth <= 0 || room > 1.6 * target) { p = b; return true; }
        b = foot(p, up(b), room); under = b; double gx, gz; tilt(b.x, b.z, gx, gz); p = b + shift(b, min(room, target), gx, gz);
        if (relief.ready && press > 0) p = p + unit({-gx, 1, -gz}) * (growth * press * (0.3 + 0.7 * still(b)) * relief.lay(b, gx, gz, min(room, target)));
        return true;
    }
};

static Mesh plate(const World& w) {
    Mesh m; int n = 64; double half = 4096, s = 2 * half / n;
    for (int j = 0; j <= n; j++) for (int i = 0; i <= n; i++) { double x = -half + i * s, z = -half + j * s; m.p.push_back({x, w.height(x, z), z}); m.pin.push_back(0); }
    auto id = [&](int i, int j) { return j * (n + 1) + i; };
    auto face = [&](int a, int b, int c, uint8_t k) { m.org.insert(m.org.end(), {a, b, c}); m.kind.push_back(k); m.tag.push_back(0); };
    for (int j = 0; j < n; j++) for (int i = 0; i < n; i++) {
        int a = id(i, j), b = id(i + 1, j), c = id(i, j + 1), d = id(i + 1, j + 1);
        if ((i + j) & 1) { face(a, c, b, 0); face(b, c, d, 0); } else { face(a, c, d, 0); face(a, d, b, 0); }
    }
    int apex = m.p.size(); m.p.push_back({0, -6000, 0}); m.pin.push_back(2);
    vector<int> rim; for (int i = 0; i < n; i++) rim.push_back(id(i, 0)); for (int j = 0; j < n; j++) rim.push_back(id(n, j)); for (int i = n; i > 0; i--) rim.push_back(id(i, n)); for (int j = n; j > 0; j--) rim.push_back(id(0, j));
    for (size_t i = 0; i < rim.size(); i++) { int a = rim[i], b = rim[(i + 1) % rim.size()]; face(a, b, apex, 255); m.pin[a] = 1; }
    m.pin[id(0, 0)] = m.pin[id(n, 0)] = m.pin[id(0, n)] = m.pin[id(n, n)] = 2;
    m.build();
    for (size_t h = 0; h < m.org.size(); h++) if ((m.kind[h / 3] == 255) != (m.kind[m.twin[h] / 3] == 255)) m.feat[h] = 1;
    return m;
}

static void kinds(Mesh& m, const World& w) {
    parallel(m.faces(), [&](size_t a, size_t b) {
        for (size_t f = a; f < b; f++) {
            if (m.kind[f] == 255) continue;
            V3 n = unit(m.faceArea(f)), c = (m.p[m.org[3 * f]] + m.p[m.org[3 * f + 1]] + m.p[m.org[3 * f + 2]]) * (1.0 / 3);
            bool in = w.inner.holds(c.x, c.z); int k = 255; double h = in ? w.hard.linear(c.x, c.z) : 0.5, gx, gz;
            if (in) k = w.kind.v[size_t(std::lround((c.z + 312) * 2)) * 1025 + size_t(std::lround((c.x + 256) * 2))];
            w.tilt(c.x, c.z, gx, gz); double s = std::hypot(gx, gz);
            if (k == 255) k = n.y < 0.62 ? (h > 0.35 || s > 0.9 ? 0 : 2) : h > 0.55 ? (s > 0.6 ? 2 : 1) : s > 0.62 ? 4 : s > 0.5 ? 5 : c.y > 210 ? 16 : 8;
            m.kind[f] = k;
        }
    });
}

static void surface(const Mesh& m, const string& path) {
    const int w = 2049, h = 2305; vector<float> top(size_t(w) * h, -1e9f);
    for (size_t f = 0; f < m.faces(); f++) {
        if (m.kind[f] == 255) continue;
        V3 a = m.p[m.org[3 * f]], b = m.p[m.org[3 * f + 1]], c = m.p[m.org[3 * f + 2]]; auto q = [](V3& v) { v.x = (v.x + 256) * 4; v.z = (v.z + 312) * 4; }; q(a); q(b); q(c);
        double d = (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z); if (std::fabs(d) < 1e-9) continue;
        int x0 = max(0.0, std::ceil(min(a.x, min(b.x, c.x)))), x1 = min(w - 1.0, std::floor(max(a.x, max(b.x, c.x)))), z0 = max(0.0, std::ceil(min(a.z, min(b.z, c.z)))), z1 = min(h - 1.0, std::floor(max(a.z, max(b.z, c.z))));
        for (int z = z0; z <= z1; z++) for (int x = x0; x <= x1; x++) {
            double u = ((x - a.x) * (c.z - a.z) - (c.x - a.x) * (z - a.z)) / d, v = ((b.x - a.x) * (z - a.z) - (x - a.x) * (b.z - a.z)) / d;
            if (u < -1e-6 || v < -1e-6 || u + v > 1 + 1e-6) continue;
            float& t = top[size_t(z) * w + x]; t = max<double>(t, a.y + u * (b.y - a.y) + v * (c.y - a.y));
        }
    }
    std::ofstream(path, std::ios::binary).write((char*)top.data(), top.size() * 4);
}

template <class Keep> static void fins(Mesh& m, int built, Keep keep) {
    vector<uint8_t> mark, own(m.p.size(), 1); vector<V3> n(m.faces()); size_t first = 0, last = 0, moved = 0; vector<uint8_t> ever(m.p.size(), 0);
    for (size_t f = 0; f < m.faces(); f++) if (m.kind[f] >= built || keep(f)) for (int i = 0; i < 3; i++) own[m.org[3 * f + i]] = 0;
    for (int turn = 0; turn < 40; turn++) {
        mark.assign(m.p.size(), 0); size_t sharp = 0;
        parallel(m.faces(), [&](size_t a, size_t b) { for (size_t f = a; f < b; f++) n[f] = unit(m.faceArea(f)); });
        for (size_t h = 0; h < m.org.size(); h++) {
            int f = h / 3, g = m.twin[h] / 3; if (f > g || m.kind[f] >= built || m.kind[g] >= built || dot(n[f], n[g]) > -0.34) continue;
            sharp++; mark[m.org[h]] = mark[m.dst(h)] = 1;
        }
        vector<double> sum(m.p.size(), 0);
        for (size_t f = 0; f < m.faces(); f++) if (m.kind[f] < built) for (int i = 0; i < 3; i++) sum[m.org[3 * f + i]] += Remesher::angle(m.p[m.org[3 * f + (i + 1) % 3]], m.p[m.org[3 * f + (i + 2) % 3]], m.p[m.org[3 * f + i]]);
        for (size_t v = 0; v < m.p.size(); v++) if (own[v] && m.vhe[v] >= 0 && sum[v] < 3.7) mark[v] = 1;
        if (!turn) first = sharp;
        last = sharp; size_t count = 0; vector<std::pair<int, V3>> next;
        for (size_t v = 0; v < m.p.size(); v++) if (mark[v] && own[v] && m.vhe[v] >= 0) { V3 c{0, 0, 0}; int k = 0; m.around(v, [&](int h) { c = c + m.p[m.dst(h)]; k++; }); if (k) { next.push_back({int(v), m.p[v] * 0.5 + c * (0.5 / k)}); count++; moved += !ever[v]; ever[v] = 1; } }
        for (auto& q : next) m.p[q.first] = q.second;
        if (!count) break;
    }
    printf("sharp folds in the ground %zu -> %zu, points drawn in %zu\n", first, last, moved);
}

static void report(const Mesh& m) {
    vector<double> q; double bad = 0; size_t n = 0;
    for (size_t f = 0; f < m.faces(); f++) if (m.kind[f] != 255) {
        V3 a = m.p[m.org[3 * f]], b = m.p[m.org[3 * f + 1]], c = m.p[m.org[3 * f + 2]]; double least = min(Remesher::angle(b, c, a), min(Remesher::angle(a, c, b), Remesher::angle(a, b, c))) * 57.2958;
        q.push_back(least); bad += least < 15; n++;
    }
    std::sort(q.begin(), q.end()); printf("%zu triangles, %zu points, least angle median %.1f, 5%% %.1f, under 15 degrees %.2f%%\n", n, m.p.size(), q[q.size() / 2], q[q.size() / 20], 100 * bad / n);
}

static void tidy(Mesh& m, const std::function<bool(int)>& rock) {
    Guard guard(m, 0); guard.whole = true; Mender mend{m}; if (!getenv("FORM_FREE")) mend.guard = &guard; mend.only = [&](int f) { return rock(f) && m.kind[f] != 255; }; double most = getenv("FORM_TIDY") ? atof(getenv("FORM_TIDY")) : 0.012; if (most <= 0) return;
    auto thin = [&] { size_t n = 0, all = 0; for (size_t f = 0; f < m.faces(); f++) if (!m.dead[f] && mend.only(f)) { all++; n += Mender::least(m.p[m.org[3 * f]], m.p[m.org[3 * f + 1]], m.p[m.org[3 * f + 2]]) < 0.2588; } printf("rock: %zu faces, %.1f %% thin\n", all, 100.0 * n / max<size_t>(1, all)); fflush(stdout); };
    thin(); size_t s = 0, c = 0, w = 0, z = 0;
    for (int turn = 0; turn < 5; turn++) {
        for (size_t v = 0; v < m.p.size(); v++) { bool edge = false; if (m.vhe[v] >= 0) m.around(v, [&](int h) { edge |= !mend.only(h / 3); }); m.pin[v] = edge ? 3 : 0; }
        double part = most * (turn + 1) / 5; size_t a = mend.shorts(1.4 * part, 0.8), b = turn < 4 ? mend.caps(part, 0.8) : 0; m.compact(); size_t d = 0; for (int k = 0; k < 3; k++) d += mend.swap(0.9986, 0.004); z += mend.clean(); s += a; c += b; w += d;
    }
    printf("rock tidied: short edges %zu, caps %zu, turned %zu, cleaned %zu, refused %zu\n", s, c, w, z, guard.refused); thin();
}

int main(int argc, char** argv) {
    string job = argc > 1 ? argv[1] : "";
    if (job == "land") {
        World w(argv[2]); w.fine = argc > 4 ? atof(argv[4]) : 0.5; int turns = argc > 5 ? atoi(argv[5]) : 14;
        Mesh m = plate(w); auto reach = [&](int v) { double s = 0; int n = 0; m.around(v, [&](int h) { if (m.kind[h / 3] == 255) return; s += len(m.p[m.dst(h)] - m.p[v]); n++; }); return n ? s / n : 0.0; };
        Remesher r{m, [&](V3 p) { return w.size(p); }, [&](int v, V3& q, V3& u, double room) { return w.settle(q, u, max(room, 0.9 * reach(v)), room); }};
        m.base = m.p; Mesh::least() = getenv("FORM_FAIR") ? atof(getenv("FORM_FAIR")) : 1e-5;
        for (int k = 0; k < 12; k++) { w.growth = 0; r.lean = 0.5; r.pass(6000000, 0.5); }
        r.lean = 0.2; for (int k = 0; k < turns; k++) { w.growth = (getenv("FORM_ROCK") ? atof(getenv("FORM_ROCK")) : 1.0) * min(1.0, (k + 1) / (0.55 * turns)); r.pass(6000000, 0.6); }
        r.sizes(); r.flips(); kinds(m, w); report(m); m.save(argv[3]); surface(m, string(argv[2]) + "/top.f32");
    } else if (job == "even") {
        Mesh m; m.load(argv[2]); World w(argv[4]); w.fine = argc > 5 ? atof(argv[5]) : 0.5; m.build();
        const int built = 18; vector<uint8_t> fine, held;
        { string n = argv[2]; eachName(n.substr(0, n.size() - 5) + ".names", [&](const string& w, int i, const string& name, const string& part) { if (w == "tag") { if ((int)held.size() <= i) held.resize(i + 1, 0); held[i] = part == "crag"; if ((int)fine.size() <= i) fine.resize(i + 1, 0); fine[i] = name.rfind("tower/", 0) == 0; } }); }
        auto keep = [&](int f) { return m.tag[f] >= 0 && m.tag[f] < (int)held.size() && held[m.tag[f]]; };
        auto lines = [&] {
            vector<V3> n(m.faces()); vector<uint8_t> weak(m.faces()); for (size_t f = 0; f < m.faces(); f++) { n[f] = unit(m.faceArea(f)); weak[f] = Mender::altitude(m.p[m.org[3 * f]], m.p[m.org[3 * f + 1]], m.p[m.org[3 * f + 2]]) < 0.002; }
            std::fill(m.feat.begin(), m.feat.end(), 0);
            for (size_t h = 0; h < m.org.size(); h++) {
                int f = h / 3, g = m.twin[h] / 3; bool a = m.kind[f] >= built && m.kind[f] != 255, b = m.kind[g] >= built && m.kind[g] != 255;
                if (m.kind[f] == 255 && m.kind[g] == 255) continue;
                if (a != b || keep(f) != keep(g) || m.kind[f] == 255 || m.kind[g] == 255 || (a && b && (m.kind[f] != m.kind[g] || m.tag[f] != m.tag[g] || (!weak[f] && !weak[g] && dot(n[f], n[g]) < 0.985)))) m.feat[h] = 1;
            }
            for (size_t v = 0; v < m.p.size(); v++) {
                int c = 0; V3 d[2]; m.around(v, [&](int h) { if (m.feat[h]) { if (c < 2) d[c] = unit(m.p[m.dst(h)] - m.p[v]); c++; } });
                bool fixed = false; m.around(v, [&](int h) { fixed |= keep(h / 3); });
                m.pin[v] = fixed ? 2 : c == 0 ? 0 : c == 2 && dot(d[0], d[1]) < -0.94 ? 1 : 2;
            }
        };
        Clock clock; auto stage = [&](const char* n) { clock(n); if (const char* at = getenv("FORM_STAGES")) { m.compact(); m.save(string(at) + "/" + n + ".vmsh"); } };
        Guard guard(m, built); Mender mend{m}; if (!getenv("FORM_FREE")) mend.guard = &guard; mend.orbits(); lines(); mend.run("mended"); stage("1-mended"); if (getenv("FORM_STAGES")) mend.orbits();
        Remesher r{m, [&](V3 p) { return w.size(p); }, nullptr};
        r.sizeAt = [&](int v) {
            V3 p = m.p[v]; double land = 1e9, wall = 1e9, a = p.y - w.height(p.x, p.z); if (m.vhe[v] < 0) return 1.0;
            m.around(v, [&](int h) {
                int k = m.kind[h / 3]; if (k == 255) return; if (k < built) { land = min(land, w.size(p)); return; }
                double s = k == 18 || k == 19 || k == 28 ? 0.23 + 0.2 * smooth(2.4, 4.5, a) + 0.22 * smooth(5, 11, a) : k == 20 || k == 27 ? 0.35 : k == 21 ? 0.5 : k == 25 ? 0.4 : k == 22 ? 0.6 : k == 23 || k == 30 ? 0.75 : k == 24 && m.tag[h / 3] >= 0 && m.tag[h / 3] < (int)fine.size() && fine[m.tag[h / 3]] ? 0.3 : 2.2; wall = min(wall, s);
            });
            return min(land, wall) < 1e8 ? min(land, wall) : 1.0;
        };
        r.keep = keep; r.grip = 0.1; r.frozen = [&](int v) { bool land = false; m.around(v, [&](int h) { land |= m.kind[h / 3] < built; }); return land; };
        Remesher::Watch watch{[&] { guard.fill(); }, [&](int h, V3 q) { return guard.melts(h, q); }, [&](int h) { return guard.flips(h); }, [&](int f) { guard.add(f); }, [&](int v) { guard.again(v); }, [&](const vector<V3>& was) { size_t n = Guard::settle(m, was, built); printf("points drawn back after evening %zu\n", n); fflush(stdout); }};
        if (mend.guard) r.watch = &watch;
        int turns = argc > 6 ? atoi(argv[6]) : 5;
        for (int k = 0; k < turns; k++) { lines(); r.pass(9000000, 0.5); if (!k) stage("2-first-pass"); }
        stage("3-passes"); lines(); mend.run("mended again"); stage("4-mended-again"); lines(); printf("wall points moved %zu\n", WallSkin::press(m, getenv("FORM_WALL") ? atof(getenv("FORM_WALL")) : 1.0, keep)); stage("5-walls"); fins(m, built, keep); mend.run("mended after the walls", 2); stage("6-fins"); tidy(m, keep); stage("7-tidy");
        { Mender u{m}; u.guard = mend.guard; u.orbits(); for (int i = 0; i < 8; i++) { size_t a = u.swap(0.9994, 0.004), c = i < 5 ? u.shorts(0.06, 0.9994) : 0; m.compact(); u.orbits(); printf("built turned %zu short %zu\n", a, c); if (a + c == 0) break; } }
        printf("changes refused, they would pass through another surface: %zu\n", guard.refused); report(m); m.save(argv[3]); clock("8-built");
    } else if (job == "fins") {
        Mesh m; m.load(argv[2]); m.build(); report(m); fins(m, 18, [](int) { return false; }); report(m); if (argc > 3) m.save(argv[3]);
    } else if (job == "tidy") {
        Mesh m; m.load(argv[2]); m.build(); Mender mend{m}; mend.orbits(); vector<uint8_t> held; string n = argv[2]; eachName(n.substr(0, n.size() - 5) + ".names", [&](const string& w, int i, const string&, const string& part) { if (w == "tag") { if ((int)held.size() <= i) held.resize(i + 1, 0); held[i] = part == "crag"; } });
        tidy(m, [&](int f) { return m.tag[f] >= 0 && m.tag[f] < (int)held.size() && held[m.tag[f]]; }); report(m); if (argc > 3) m.save(argv[3]);
    } else if (job == "mend") {
        Mesh m; m.load(argv[2]); m.build(); Mender mend{m}; mend.orbits(); mend.run("mended"); mend.why(); if (argc > 3) m.save(argv[3]);
    } else if (job == "probe") {
        World w(argv[2]); for (int k = 3; k + 1 < argc; k += 2) { double x = atof(argv[k]), z = atof(argv[k + 1]), s = 0, q = 0; for (int i = 0; i < 400; i++) { double r = w.relief.at(x + (i % 20) * 0.31, z + (i / 20) * 0.31, 0.25); s += r; q += r * r; } printf("height %.3f size %.3f relief mean %.3f spread %.3f\n", w.height(x, z), w.size({x, 0, z}), s / 400, std::sqrt(q / 400 - s * s / 160000)); }
    } else { fprintf(stderr, "form land <now> <out.vmsh> [fine] [turns] | even <in> <out> <now> [fine] [turns]\n"); return 64; }
}
