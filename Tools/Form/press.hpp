#pragma once
#include "mesh.hpp"
#include "road.hpp"
#include "foot.hpp"
#include <map>
#include <sstream>

struct Tile {
    double step = 0.04; vector<vector<float>> level; vector<int> size;
    bool load(const string& path, int n, double s) {
        std::ifstream f(path, std::ios::binary); if (!f) return false;
        vector<float> v(size_t(n) * n); f.read((char*)v.data(), v.size() * 4); if (!f) return false;
        step = s; level = {v}; size = {n};
        while (size.back() > 16) {
            int k = size.back(), q = k / 2; const auto& a = level.back(); vector<float> b(size_t(q) * q);
            static const double c[4] = {0.125, 0.375, 0.375, 0.125};
            for (int j = 0; j < q; j++) for (int i = 0; i < q; i++) { double t = 0; for (int y = 0; y < 4; y++) for (int x = 0; x < 4; x++) t += c[x] * c[y] * a[size_t((2 * j + y - 1 + k) % k) * k + (2 * i + x - 1 + k) % k]; b[size_t(j) * q + i] = t; }
            level.push_back(b); size.push_back(q);
        }
        return true;
    }
    double bi(int l, double u, double v) const {
        int n = size[l]; double k = 1.0 / (step * (1 << l)); u = u * k - 0.5 * (1 - 1.0 / (1 << l)); v = v * k - 0.5 * (1 - 1.0 / (1 << l)); double fu = std::floor(u), fv = std::floor(v); int i = ((int)fu % n + n) % n, j = ((int)fv % n + n) % n, a = (i + 1) % n, b = (j + 1) % n; u -= fu; v -= fv;
        const auto& g = level[l]; return mix(mix(g[size_t(j) * n + i], g[size_t(j) * n + a], u), mix(g[size_t(b) * n + i], g[size_t(b) * n + a], u), v);
    }
    double curve(int l, double u, double v) const {
        int n = size[l]; double k = 1.0 / (step * (1 << l)), o = 0.5 * (1 - 1.0 / (1 << l)); u = u * k - o; v = v * k - o; double fu = std::floor(u + 0.5), fv = std::floor(v + 0.5); u -= fu; v -= fv; int i = ((int)fu % n + n) % n, j = ((int)fv % n + n) % n;
        const double a[3] = {0.5 * (0.5 - u) * (0.5 - u), 0.75 - u * u, 0.5 * (0.5 + u) * (0.5 + u)}, b[3] = {0.5 * (0.5 - v) * (0.5 - v), 0.75 - v * v, 0.5 * (0.5 + v) * (0.5 + v)}; const auto& g = level[l]; double r = 0;
        for (int q = 0; q < 3; q++) { size_t row = size_t((j + q - 1 + n) % n) * n; r += b[q] * (a[0] * g[row + (i - 1 + n) % n] + a[1] * g[row + i] + a[2] * g[row + (i + 1) % n]); } return r;
    }
    double read(int l, double u, double v) const { return step > 0.03 ? curve(l, u, v) : bi(l, u, v); }
    double at(double u, double v, double lod) const { lod = clampd(lod, 0, level.size() - 1.001); int l = lod; double t = lod - l; return t < 0.02 ? read(l, u, v) : mix(read(l, u, v), read(l + 1, u, v), t); }
    double wide() const { return step * size[0]; }
};

struct Relief {
    vector<vector<Tile>> tiles; vector<vector<float>> weight; bool ready = false, jointed = false; ways::Plan plan; vector<uint8_t> by; std::map<int, vector<uint8_t>> close; vector<ways::Road> lines, lanes; vector<uint8_t> laned; std::map<string, int> extra; foot::Edge edge; vector<vector<Tile>> under; vector<float> slope, tiltx, tiltz; vector<uint8_t> wet, cattle, high;
    static double chance(int a, int b, int c) { uint32_t v = uint32_t(a) * 73856093u ^ uint32_t(b) * 19349663u ^ uint32_t(c) * 83492791u; v = (v ^ (v >> 15)) * 0x2c1b3c6du; v = (v ^ (v >> 12)) * 0x297a2d39u; return ((v ^ (v >> 15)) >> 8) / 16777216.0; }
    void load(const string& now, const string& bank) {
        const char* names[] = {"foot", "turf", "trod", "scree", "rock"}; std::map<string, vector<Tile>> made, first;
        std::ifstream l(bank + "/list.txt"); string line; while (std::getline(l, line)) { std::istringstream s(line); string file, kind; int n; double step; if (!(s >> file >> kind >> n >> step)) continue; Tile t; if (t.load(bank + "/" + file, n, step)) made[kind].push_back(std::move(t)); }
        for (auto k : names) { if (made[k].empty()) { Tile t; if (t.load(bank + "/" + k + "-0.f32", 1024, 0.04)) made[k].push_back(std::move(t)); } tiles.push_back(made[k]); vector<uint8_t> b; std::ifstream f(now + "/relief-" + k + ".u8", std::ios::binary); if (!f) return; b.assign(std::istreambuf_iterator<char>(f), {}); vector<float> w(b.size()); for (size_t i = 0; i < b.size(); i++) w[i] = b[i] / 63.75f; weight.push_back(w); if (w.size() != 1025u * 1153u || tiles.back().empty()) return; printf("relief %s: %zu tiles\n", k, tiles.back().size()); }
        ready = true; roads(now + "/road-plan.txt", bank + "/fine"); layers(now, bank);
    }
    void layers(const string& now, const string& bank) {
        const char* names[] = {"foot", "turf", "trod", "scree", "rock"}; for (auto k : names) { vector<Tile> v; for (int n = 1; n < 5; n++) { Tile t; if (t.load(bank + "/mid/" + k + "-" + std::to_string(n) + ".f32", 1024, 0.04)) v.push_back(std::move(t)); } if (v.empty()) { under.clear(); printf("no middle tiles for %s, near layer off\n", k); return; } under.push_back(std::move(v)); }
        if (extra.empty() || !edge.load(now + "/foot.u8")) { under.clear(); puts("no foot.u8 or no road tiles, near layer off"); return; }
        vector<float> h(1025u * 1153u); vector<uint8_t> k(h.size()); { std::ifstream a(now + "/inner.f32", std::ios::binary), b(now + "/inner-kind.u8", std::ios::binary); a.read((char*)h.data(), h.size() * 4); b.read((char*)k.data(), k.size()); if (!a || !b) { under.clear(); puts("no ground, near layer off"); return; } }
        plan.ground = ways::Ground(h.data(), k.data(), 1025, 1153, 0.5, -256, -312); slope.assign(h.size(), 0); for (int j = 2; j < 1151; j++) for (int i = 2; i < 1023; i++) slope[size_t(j) * 1025 + i] = std::hypot(h[size_t(j) * 1025 + i + 2] - h[size_t(j) * 1025 + i - 2], h[size_t(j + 2) * 1025 + i] - h[size_t(j - 2) * 1025 + i]) / 2;
        { const int W = 1025, H = 1153, R = 5; auto wide = [&](vector<float>& q) { for (int turn = 0; turn < 2; turn++) { vector<float> t(q.size()); for (int j = 0; j < H; j++) for (int i = 0; i < W; i++) { double a = 0; int m = 0; for (int k = -R; k <= R; k++) if (i + k >= 0 && i + k < W) a += q[size_t(j) * W + i + k], m++; t[size_t(j) * W + i] = a / m; } for (int j = 0; j < H; j++) for (int i = 0; i < W; i++) { double a = 0; int m = 0; for (int k = -R; k <= R; k++) if (j + k >= 0 && j + k < H) a += t[size_t(j + k) * W + i], m++; q[size_t(j) * W + i] = a / m; } } }; vector<float> b = h; wide(b); tiltx.assign(b.size(), 0); tiltz.assign(b.size(), 0); for (int j = 1; j < H - 1; j++) for (int i = 1; i < W - 1; i++) { size_t o = size_t(j) * W + i; tiltx[o] = b[o + 1] - b[o - 1]; tiltz[o] = b[o + W] - b[o - W]; } }
        auto mask = [&](const char* name, vector<uint8_t>& q) { std::ifstream f(now + "/" + name, std::ios::binary); q.assign(h.size(), 0); f.read((char*)q.data(), q.size()); if (!f) q.clear(); }; mask("mask-wet.u8", wet); mask("mask-cattle.u8", cattle); mask("relief-scree-up.u8", high); if (high.empty()) puts("no relief-scree-up.u8, scree in one size"); puts("near layer on");
    }
    template <class T> double grid(const vector<T>& q, double x, double z) const { if (q.empty()) return 0; double u = clampd((x + 256) * 2, 0, 1023.99), v = clampd((z + 312) * 2, 0, 1151.99); int i = u, j = v; u -= i; v -= j; size_t o = size_t(j) * 1025 + i; return mix(mix(q[o], q[o + 1], u), mix(q[o + 1025], q[o + 1026], u), v); }
    double patch(const vector<Tile>& set, int kind, double x, double z, double room) const { return patch(set, kind, x, z, room, set[0].wide() > 20 ? 19 : 7.5); }
    double stones(double x, double z, double room) const {
        if (high.empty()) return patch(3, x, z, room); double u = grid(high, x, z) / 255, top = smooth(0.54, 0.80, u), low = 1 - smooth(0.20, 0.46, u), mid = 1 - top - low, h = 0;
        if (top > 0.01) h += top * patch(extra.at("chips"), x, z, room); if (mid > 0.01) h += mid * patch(3, x, z, room); if (low > 0.01) h += low * patch(extra.at("blocks"), x, z, room); return h;
    }
    double skin(double x, double z, double room) const {
        if (under.empty()) return 0; double w[5], all = 1e-9; for (int k = 0; k < 5; k++) all += w[k] = max(0.0, grid(weight[k], x, z)); for (auto& q : w) q /= all; w[4] = smooth(0.30, 0.62, w[4] + 0.16 * ways::cloud(x / 1.1, z / 1.1, 367)); all = 1e-9; for (int k = 0; k < 4; k++) all += w[k]; if (all < 0.02) w[1] += 0.02, all += 0.02; for (int k = 0; k < 4; k++) w[k] *= (1 - w[4]) / all;
        double share, road = used(x, z, room, share), open = 1 - share, h = 0, tame = open * (1 - 0.6 * share); if (open > 0.001) {
            if (w[1] > 0.01) { double lawn = edge.get(edge.lawn, x, z) / 255, tread = grid(cattle, x, z) / 255, soak = grid(wet, x, z) / 255, a = 0, mud = tread > 0.02 || soak > 0.5 ? clampd(1.6 * tread + 0.5 * max(0.0, soak - 0.5) + 0.9 * ways::cloud(x / 1.9, z / 1.9, 361) - 0.35, 0, 1) : 0; if (lawn < 0.99) a += (1 - lawn) * foot::soft(patch(1, x, z, room), 0.035, 0.05) * (0.62 + 0.55 * foot::calm(x, z, 351)); if (lawn > 0.01) a += lawn * patch(extra.at("lawn"), x, z, room); if (mud > 0.01) a = mix(a, 0.6 * patch(extra.at("mire"), x, z, room), mud); h += open * w[1] * a; h += tame * w[1] * (1 - 0.45 * lawn) * 0.9 * patch(under[1], 1, x, z, max(room, 0.10)); }
            if (w[4] > 0.01) { double wild = smooth(3, 9, edge.get(edge.road, x, z) * 0.1) * smooth(0.18, 0.42, grid(slope, x, z)) * smooth(-0.45, 0.05, ways::cloud(x / 8, z / 8, 363)), a = 0; if (wild < 0.99) a += (1 - wild) * patch(4, x, z, room); if (wild > 0.01) a += wild * patch(extra.at("crag"), x, z, room); h += open * w[4] * a + tame * w[4] * (1 - 0.7 * wild) * 0.6 * patch(under[4], 4, x, z, max(room, 0.10)); }
            for (int k : {0, 2, 3}) if (w[k] > 0.01) h += open * w[k] * (k == 3 ? stones(x, z, room) : patch(k, x, z, room)) * (k == 3 ? 0.4 * (0.35 + 0.65 * foot::calm(x, z, 371 + k)) : 0.7 * (0.7 + 0.3 * foot::calm(x, z, 371 + k))) + tame * w[k] * patch(under[k], k, x, z, max(room, k == 3 ? 0.10 : 0.24));
        }
        return h + road + foot::lay(edge, x, z, room, {w[1], w[2], w[3], w[0], w[4], share});
    }
    void roads(const string& path, const string& bank) {
        std::ifstream f(path); if (!f) { puts("no road plan"); return; }
        string line; while (std::getline(f, line)) { std::istringstream s(line); string what, name; s >> what >> name; double w = 0, x, z; if (what == "road") s >> w; vector<ways::At> q; while (s >> x >> z) q.push_back({x, z}); if (q.empty()) continue; if (what == "road") plan.roads.push_back(ways::road(name, w, q)); else if (what == "yard") plan.yards.push_back({name, q}); else if (what == "gate") plan.gates.push_back(q[0]); else plan.bridges.push_back(q[0]); }
        for (auto k : {"gravel", "cobble", "mire", "chips", "trod", "cart", "trail", "lawn", "crag", "blocks"}) { vector<Tile> v; for (int n = 1; n < 4; n++) { Tile t; if (t.load(bank + "/" + k + "-" + std::to_string(n) + ".f32", 1024, 0.0125)) v.push_back(std::move(t)); } if (v.size() != 3) { printf("no fine tile %s in %s\n", k, bank.c_str()); extra.clear(); return; } extra[k] = tiles.size(); tiles.push_back(std::move(v)); }
        by.assign(1025u * 1153u, 0); auto mark = [&](double x, double z, double r) { int i0 = max(0.0, (x - r + 256) * 2), i1 = min(1024.0, (x + r + 256) * 2 + 1), j0 = max(0.0, (z - r + 312) * 2), j1 = min(1152.0, (z + r + 312) * 2 + 1); for (int j = j0; j <= j1; j++) for (int i = i0; i <= i1; i++) by[size_t(j) * 1025 + i] = 1; };
        for (auto& r : plan.roads) for (auto q : r.p) mark(q.x, q.z, r.width / 2 + 3.5); for (auto q : plan.gates) mark(q.x, q.z, 8); for (auto q : plan.bridges) mark(q.x, q.z, 8);
        if (int n = ways::measured(path.substr(0, path.rfind('/')) + "/road-lines.txt", plan.roads)) printf("roads with measured edges and ruts: %d\n", n);
        lines = plan.roads; { std::ifstream t(path.substr(0, path.rfind('/')) + "/trod-plan.txt"); while (t && std::getline(t, line)) { std::istringstream s(line); string what, name; s >> what >> name; double w = 0, x, z; s >> w; vector<ways::At> q; while (s >> x >> z) q.push_back({x, z}); if (q.size() < 2) continue; if (what == "lane") lanes.push_back(ways::road(name, 2 * w, q)); else if (what == "trod" && lines.size() < 255) lines.push_back(ways::road(name, w, q)); } }
        plan.paths.assign(lines.begin() + plan.roads.size(), lines.end()); for (size_t k = plan.roads.size(); k < lines.size(); k++) for (auto q : lines[k].p) mark(q.x, q.z, lines[k].width / 2 + 1.8);
        for (size_t k = 0; k < lines.size(); k++) { vector<uint8_t> on(by.size(), 0); for (auto q : lines[k].p) { double w = ways::widest(lines[k]) + 3.9; int i0 = max(0.0, (q.x - w + 256) * 2), i1 = min(1024.0, (q.x + w + 256) * 2 + 1), j0 = max(0.0, (q.z - w + 312) * 2), j1 = min(1152.0, (q.z + w + 312) * 2 + 1); for (int j = j0; j <= j1; j++) for (int i = i0; i <= i1; i++) { size_t o = size_t(j) * 1025 + i; if (!on[o] && std::hypot(i * 0.5 - 256 - q.x, j * 0.5 - 312 - q.z) < w) on[o] = 1, close[o].push_back(k); } } }
        laned.assign(by.size(), 0); for (auto& r : lanes) for (auto q : r.p) { double w = r.width / 2 + 2.2; for (int j = max(0.0, (q.z - w + 312) * 2); j <= min(1152.0, (q.z + w + 312) * 2 + 1); j++) for (int i = max(0.0, (q.x - w + 256) * 2); i <= min(1024.0, (q.x + w + 256) * 2 + 1); i++) laned[size_t(j) * 1025 + i] = 1; }
        printf("trodden lines: %zu, paved lanes kept flat: %zu\n", lines.size() - plan.roads.size(), lanes.size());
        for (auto& y : plan.yards) for (int j = 0; j < 1153; j++) for (int i = 0; i < 1025; i++) { double x = i * 0.5 - 256, z = j * 0.5 - 312; if (std::fabs(x) < 70 && z < 12 && z > -112 && ways::inside(y, x, z) > -2.5) by[size_t(j) * 1025 + i] = 1; }
        printf("roads and yards: %zu roads, %zu yards, %zu gates\n", plan.roads.size(), plan.yards.size(), plan.gates.size());
    }
    double bed(double x, double z, double room = 0.02) const {
        using ways::drift; using ways::ease; using ways::cloud; if (plan.roads.empty()) return 0; int gi = (x + 256) * 2 + 0.5, gj = (z + 312) * 2 + 0.5; if (gi < 0 || gj < 0 || gi > 1024 || gj > 1152 || !by[size_t(gj) * 1025 + gi]) return 0;
        double calm = 1; for (const auto& q : plan.gates) calm = min(calm, ease(3.8, 7.0, std::hypot(x - q.x, z - q.z))); for (const auto& q : plan.bridges) calm = min(calm, ease(5.6, 8.5, std::hypot(x - q.x, z - q.z))); if (calm <= 0) return 0;
        if (laned[size_t(gj) * 1025 + gi]) for (const auto& r : lanes) { double s, d; if (ways::near(r, x, z, r.width / 2 + 1.2, s, d)) calm = min(calm, ease(0.25, 1.1, std::fabs(d) - r.width / 2)); } if (calm <= 0) return 0;
        double low = 0, high = 0, on = 0; static const vector<uint8_t> none; auto list = close.find(int(size_t(gj) * 1025 + gi));
        for (uint8_t k : list == close.end() ? none : list->second) {
            const auto& r = lines[k]; const int id = k + 1; double s = 0, d = 0; if (!ways::near(r, x, z, r.reach + 3, s, d)) continue; double half = ways::half(r, s, d); ways::Line mark{half, half, 0, 0, 0}; if (!r.line.empty()) mark = ways::line(r, s); double end = ease(0, 3, min(s, r.s.back() - s)), ragged = (r.line.empty() ? 1 : 0.4) * (0.35 * drift(s, 1.9, 40 + id) + 0.18 * drift(s, 0.6, 60 + id)), e = std::fabs(d) + ragged - half; bool cart = r.width >= 4.4; on = max(on, 1 - ease(-0.2, 0.5, e));
            double lump = clampd(0.75 + 1.1 * cloud(x / 1.3, z / 1.3, 31 + id) + 0.5 * drift(s, 2.7, 230 + id), 0, 1.7); high = max(high, end * lump * (cart ? 0.075 : 0.04) * (ease(-0.3, 0.2, e) - ease(0.5, cart ? 2.4 : 1.4, e)));
            if (cart) {
                double off = r.line.empty() ? d - 0.45 * drift(s, 17, 80 + id) * max(0.0, half - 2) : d - mark.main, sum = 0, life = clampd(0.5 + 0.9 * drift(s, 13, 200 + id), 0, 1), dip = 0.035 + 0.07 * life, t = ease(0.25, 0.8, drift(s, 6.5, 220 + id)), first = clampd(6 * drift(s, 9, 221 + id), -1, 1);
                for (int side = -1; side <= 1; side += 2) { double wide = max(0.23 + 0.08 * drift(s, 4.3, 212 + id + 7 * side), 1.5 * room), q = (off - side * (0.73 + 0.10 * drift(s, 3.1, 215 + id + 7 * side))) / wide; sum -= dip * (1 + 0.4 * drift(s, 5, 218 + id + 7 * side)) * std::exp(-q * q); double p = (off - side * 0.8) / 0.5; sum -= t * (0.0525 + 0.0225 * side * first) * std::exp(-p * p); }
                double swap = drift(s, 15, 241 + id), other = ease(0.1, 0.7, drift(s, 23, 240 + id)) * ease(0.02, 0.25, std::fabs(swap)), away = swap > 0 ? 1.25 : -1.25; if (!r.line.empty()) { other = mark.strength; away = mark.second - mark.main; } for (int side = -1; side <= 1; side += 2) { double q = (off - away - side * 0.72) / max(0.22, 1.5 * room); sum -= 0.04 * other * std::exp(-q * q); }
                double c = off / 0.36; sum += 0.3 * dip * std::exp(-c * c); if (sum < -0.10) sum = -0.10 - 0.06 * std::tanh((-0.10 - sum) / 0.06); if (!r.line.empty()) sum *= 0.35; low = min(low, end * sum); if (sum > 0) high = max(high, end * sum);
            } else low = min(low, -end * (r.line.empty() ? 1 : 0.35) * (0.055 + 0.03 * drift(s, 4, 250 + id)) * (1 - ease(-0.7 * half, 0.15, e)));
        }
        double yard = 0; for (const auto& y : plan.yards) if (y.name != "unloading" && y.name != "keep" && std::fabs(x) < 70 && z < 12) yard = max(yard, ease(0, 2.5, ways::inside(y, x, z)));
        double worn = 0.05 * cloud(x / 3.3, z / 3.3, 71) + 0.025 * cloud(x / 1.2, z / 1.2, 73); return calm * (low + high * (1 - 0.8 * on) + worn * max(0.5 * on, 0.8 * yard));
    }
    double used(double x, double z, double room, double& share) const {
        share = 0; if (extra.empty()) return 0; int i = (x + 256) * 2 + 0.5, j = (z + 312) * 2 + 0.5; if (i < 0 || j < 0 || i > 1024 || j > 1152 || !by[size_t(j) * 1025 + i]) return 0;
        double r = 0; for (const auto& l : plan.at(x, z)) { int k = extra.at(l.kind); const Tile& g = tiles[k][l.version ? l.version - 1 : 0]; r += l.weight * (l.version ? g.at(l.x, l.z, std::log2(max(1e-3, 0.55 * room / g.step))) : patch(k, x, z, room)); share += l.weight; }
        share = min(1.0, share); return r;
    }
    double patch(int kind, double x, double z, double room, bool lies = true) const { return patch(tiles[kind], kind, x, z, room, 7.5, lies); }
    double patch(const vector<Tile>& set, int kind, double x, double z, double room, double cell, bool lies = true) const {
        const bool stone = kind == 4 || (extra.count("crag") && kind == extra.at("crag")); double u = x / cell, v = (z * 1.1547) / cell, s = u + 0.5 * v * 0.8660 * 0, a = u - v * 0.5, b = v; (void)s;
        double fa = std::floor(a), fb = std::floor(b); int i = fa, j = fb; double p = a - fa, q = b - fb; int c[3][2]; double w[3];
        if (p + q < 1) { c[0][0] = i; c[0][1] = j; w[0] = 1 - p - q; c[1][0] = i + 1; c[1][1] = j; w[1] = p; c[2][0] = i; c[2][1] = j + 1; w[2] = q; }
        else { c[0][0] = i + 1; c[0][1] = j + 1; w[0] = p + q - 1; c[1][0] = i; c[1][1] = j + 1; w[1] = 1 - p; c[2][0] = i + 1; c[2][1] = j; w[2] = 1 - q; }
        double t = 0, m = 0, r = 0;
        for (int k = 0; k < 3; k++) w[k] = std::pow(w[k], 7);
        t = w[0] + w[1] + w[2];
        for (int k = 0; k < 3; k++) {
            double o = w[k] / t; if (o < 0.004) continue;
            const Tile& g = set[std::min<size_t>(set.size() - 1, set.size() * chance(c[k][0], c[k][1], 91 + kind))]; double turn = 6.2831853 * chance(c[k][0], c[k][1], 17 + kind), cs = std::cos(turn), sn = std::sin(turn), h = g.wide(), dx = h * chance(c[k][0], c[k][1], 31 + kind), dz = h * chance(c[k][0], c[k][1], 47 + kind);
            if (stone) { cs = jointed ? 0.848 : 1; sn = jointed ? -0.530 : 0; }
            double px = x, pz = z; if (lies && !tiltx.empty()) { double mz = c[k][1] * cell / 1.1547, mx = (c[k][0] + 0.5 * c[k][1]) * cell, a1 = grid(tiltx, mx, mz), b1 = grid(tiltz, mx, mz), g2 = a1 * a1 + b1 * b1; if (g2 > 1e-4) { double more = (std::sqrt(1 + min(g2, 3.0)) - 1) / g2 * (a1 * (x - mx) + b1 * (z - mz)); px += a1 * more; pz += b1 * more; } }
            r += o * g.at(cs * px - sn * pz + dx, sn * px + cs * pz + dz, std::log2(max(1e-3, 0.55 * room / g.step))); m += o * o;
        }
        return r / std::sqrt(m);
    }
    double power(double x, double z) const {
        double u = (x + 256) * 2, v = (z + 312) * 2; if (!ready || u < 0 || v < 0 || u >= 1024 || v >= 1152) return 0;
        int i = u, j = v; u -= i; v -= j; size_t o = size_t(j) * 1025 + i; double r = 0;
        for (const auto& w : weight) r += mix(mix(w[o], w[o + 1], u), mix(w[o + 1025], w[o + 1026], u), v);
        return r * smooth(0, 24, min(min(x + 256, 256 - x), min(z + 312, 264 - z)));
    }
    double face(V3 p, double gx, double gz, double room) const {
        double a = gx * gx * gx * gx, b = gz * gz * gz * gz, t = a + b + 1e-12; auto side = [&](double s) { return patch(4, 0.848 * s - 0.530 * p.y, 0.530 * s + 0.848 * p.y, room, false); };
        return (a > 0.02 * t ? a / t * side(p.z) : 0) + (b > 0.02 * t ? b / t * side(p.x + 57) : 0);
    }
    double lay(V3 p, double gx, double gz, double room) const {
        double k = smooth(0.6, 1.3, std::hypot(gx, gz)), r = k < 1 ? (1 - k) * at(p.x, p.z, room) : 0; if (k > 0) r += k * 0.8 * min(1.2, power(p.x, p.z)) * face(p, gx, gz, room);
        const double most = mix(0.42, 0.30, k); return most * std::tanh(r / most);
    }
    double at(double x, double z, double room) const {
        if (!ready) return 0;
        double u = (x + 256) * 2, v = (z + 312) * 2; if (u < 0 || v < 0 || u >= 1024 || v >= 1152) return 0;
        int i = u, j = v; u -= i; v -= j; size_t o = size_t(j) * 1025 + i; double r = 0;
        double share = 1, q = under.empty() ? used(x, z, room, share) : skin(x, z, room);
        if (under.empty() && share < 0.999) for (size_t k = 0; k < weight.size(); k++) { const auto& w = weight[k]; double a = mix(mix(w[o], w[o + 1], u), mix(w[o + 1025], w[o + 1026], u), v); if (a > 0.01) r += a * patch(k, x, z, room); }
        return ((under.empty() ? r * (1 - share) : 0) + q + bed(x, z, room)) * smooth(0, 24, min(min(x + 256, 256 - x), min(z + 312, 264 - z)));
    }
};
