#include "press.hpp"
#include "pavefloor.hpp"

struct Raw { vector<V3> p; vector<int> t; vector<uint8_t> k; vector<int> g; };
static Raw read(const string& path) {
    std::ifstream f(path, std::ios::binary); char m[4]; uint32_t n[2]; f.read(m, 4); f.read((char*)n, 8); Raw r; vector<double> q(3 * size_t(n[0])); f.read((char*)q.data(), q.size() * 8); r.p.resize(n[0]);
    for (size_t i = 0; i < n[0]; i++) r.p[i] = {q[3 * i], q[3 * i + 1], q[3 * i + 2]};
    r.t.resize(3 * size_t(n[1])); f.read((char*)r.t.data(), r.t.size() * 4); r.k.resize(n[1]); f.read((char*)r.k.data(), n[1]); r.g.resize(n[1]); f.read((char*)r.g.data(), size_t(n[1]) * 4); return r;
}
static void write(const string& path, const Raw& r) {
    std::ofstream f(path, std::ios::binary); uint32_t n[2] = {uint32_t(r.p.size()), uint32_t(r.k.size())}; f.write("VMSH", 4); f.write((char*)n, 8); vector<double> q(3 * r.p.size());
    for (size_t i = 0; i < r.p.size(); i++) q[3 * i] = r.p[i].x, q[3 * i + 1] = r.p[i].y, q[3 * i + 2] = r.p[i].z;
    f.write((char*)q.data(), q.size() * 8); f.write((char*)r.t.data(), r.t.size() * 4); f.write((char*)r.k.data(), r.k.size()); f.write((char*)r.g.data(), r.g.size() * 4);
}
static vector<float> size_;
static double fine(const Relief& r, double x, double z, double room) {
    double u = (x + 256) * 2, v = (z + 312) * 2; if (u < 0 || v < 0 || u >= 1024 || v >= 1152) return 0;
    if (!r.under.empty()) { static const bool whole = getenv("NEAR_WHOLE"); double all = r.skin(x, z, room); return whole || size_.empty() ? all : all - r.skin(x, z, max(room, r.grid(size_, x, z))); }
    int i = u, j = v; u -= i; v -= j; size_t o = size_t(j) * 1025 + i; double a[8], s = 0, h = 0, share, q = r.used(x, z, room, share); if (share > 0 && !size_.empty()) { double other; q -= r.used(x, z, max(room, double(size_[size_t(j) * 1025 + i])), other); } if (share > 0.999) return q;
    for (size_t k = 0; k < r.weight.size(); k++) { const auto& w = r.weight[k]; a[k] = mix(mix(w[o], w[o + 1], u), mix(w[o + 1025], w[o + 1026], u), v); s += a[k]; }
    if (s < 1e-6) return q;
    for (size_t k = 0; k < r.weight.size(); k++) if (a[k] > 0.02 * s) h += a[k] / s * r.patch(k, x, z, room);
    return h * (1 - share) + q;
}
int main(int argc, char** argv) {
    if (argc < 7) { puts("near <in.vmsh> <now> <bank> <out.vmsh> x,y,z radius [cell=0.03] [gain=1]"); return 64; }
    Raw r = read(argv[1]); Relief bank; bank.jointed = true; bank.load(argv[2], argv[3]); if (!bank.ready) { puts("no bank"); return 1; }
    { std::ifstream f(string(argv[2]) + "/size.f32", std::ios::binary); size_.resize(1025u * 1153u); f.read((char*)size_.data(), size_.size() * 4); if (!f) size_.clear(); }
    V3 eye; sscanf(argv[5], "%lf,%lf,%lf", &eye.x, &eye.y, &eye.z); double far = atof(argv[6]), cell = argc > 7 ? atof(argv[7]) : 0.03, gain = argc > 8 ? atof(argv[8]) : 1; const double close = getenv("NEAR_CLOSE") ? atof(getenv("NEAR_CLOSE")) : 0.35; size_t F = r.k.size(), P = r.p.size();
    const bool bed = getenv("NEAR_BED");
    Paved paved; if (!getenv("NO_PAVE")) { string base = argv[1]; base = base.substr(0, base.rfind('.')); string doors = getenv("DOORS") ? getenv("DOORS") : string(argv[2]) + "/../doors.places"; auto load = [&] { paved.load(r.p, r.t, r.k, r.g, base + ".names", doors, string(argv[2]) + "/trod-plan.txt", eye, far); }; load(); if (paved.ready) { size_t more = Paved::split(r.p, r.t, r.k, r.g, paved.on, eye, far); if (more) { printf("long paving cut into %zu more triangles\n", more); F = r.k.size(); P = r.p.size(); load(); } } }
    auto stone = [&](size_t f) { return paved.ready && paved.on[f]; };
    auto land = [&](size_t f) { return r.k[f] < 18; };
    vector<uint8_t> in(F), rim(P); size_t count = 0;
    for (size_t f = 0; f < F; f++) { V3 c = (r.p[r.t[3 * f]] + r.p[r.t[3 * f + 1]] + r.p[r.t[3 * f + 2]]) * (1 / 3.0) - eye; in[f] = (land(f) || stone(f)) && len(c) < far; count += in[f]; }
    vector<V3> n(P); for (size_t f = 0; f < F; f++) if (land(f)) { V3 a = r.p[r.t[3 * f]], w = cross(r.p[r.t[3 * f + 1]] - a, r.p[r.t[3 * f + 2]] - a); for (int e = 0; e < 3; e++) n[r.t[3 * f + e]] = n[r.t[3 * f + e]] + w; }
    for (auto& q : n) { double l = len(q); q = l > 0 ? q * (1 / l) : V3{0, 1, 0}; }
    for (size_t f = 0; f < F; f++) if (!in[f]) for (int e = 0; e < 3; e++) rim[r.t[3 * f + e]] = 1;
    { vector<uint8_t> met(P); for (size_t f = 0; f < F; f++) if (in[f]) for (int e = 0; e < 3; e++) met[r.t[3 * f + e]] |= stone(f) ? 2 : 1; for (size_t i = 0; i < P; i++) if (met[i] == 3) rim[i] = 1; }
    vector<double> w(P); for (size_t i = 0; i < P; i++) w[i] = rim[i] ? 0 : 1 - smooth(0.7 * far, 0.98 * far, len(r.p[i] - eye));
    Raw o; o.p = r.p; std::unordered_map<uint64_t, int> on; size_t made = 0;
    auto key = [](int a, int b, int s) { return (uint64_t(a) << 36) ^ (uint64_t(b) << 8) ^ uint64_t(s); };
    std::unordered_map<uint64_t, int> border; for (size_t f = 0; f < F; f++) if (in[f] && stone(f)) for (int e = 0; e < 3; e++) { int a = r.t[3 * f + e], b = r.t[3 * f + (e + 1) % 3]; auto k = key(min(a, b), max(a, b), 0); if (!border.emplace(k, 1).second) border[k]++; }
    for (auto i = border.begin(); i != border.end();) if (i->second == 2) i = border.erase(i); else ++i;
    auto place = [&](const int* v, const double* b, int floor) {
        if (floor >= 0) { V3 q{0, 0, 0}; for (int e = 0; e < 3; e++) q = q + r.p[v[e]] * b[e]; double away = len(q - eye), room = max(0.005, 0.6 * cell * max(close, away / 6)); q.y += gain * (1 - smooth(0.7 * far, 0.98 * far, away)) * paved.height(floor, q, room); o.p.push_back(q); return int(o.p.size()) - 1; }
        V3 q{0, 0, 0}, m{0, 0, 0}; double s = 0; for (int e = 0; e < 3; e++) { q = q + r.p[v[e]] * b[e]; m = m + n[v[e]] * b[e]; s += w[v[e]] * b[e]; } m = unit(m);
        V3 bow{0, 0, 0}; for (int e = 0; e < 3; e++) bow = bow + (q - n[v[e]] * dot(q - r.p[v[e]], n[v[e]])) * b[e]; q = q + (bow - q) * (0.55 * min(1.0, 3 * s)); double room = max(0.005, 0.6 * cell * max(close, len(q - eye) / 6));
        double top = max(0.0, m.y), lay = smooth(0.45, 0.75, top), h = lay * fine(bank, q.x, q.z, room); if (lay < 1) h += (1 - lay) * bank.face(q, -m.x / max(top, 0.05), -m.z / max(top, 0.05), room);
        if (bed) h += lay * bank.bed(q.x, q.z);
        o.p.push_back(q + m * (h * s * gain)); return int(o.p.size()) - 1;
    };
    auto corner = [&](int a, int floor) { if (floor < 0 ? w[a] <= 0 : rim[a]) return a; auto g = on.find(key(a, a, 0)); if (g != on.end()) return g->second; int q[3] = {a, a, a}; double b[3] = {1, 0, 0}; int x = place(q, b, floor); on[key(a, a, 0)] = x; return x; };
    for (size_t f = 0; f < F; f++) {
        int v[3] = {r.t[3 * f], r.t[3 * f + 1], r.t[3 * f + 2]}; auto keep = [&](int a, int b, int c) { if (a == b || b == c || a == c) return; o.t.insert(o.t.end(), {a, b, c}); o.k.push_back(r.k[f]); o.g.push_back(r.g[f]); };
        if (!in[f]) { keep(v[0], v[1], v[2]); continue; }
        const int floor = stone(f) ? paved.floor[f] : -1; int m[3], top = 1; for (int e = 0; e < 3; e++) { V3 a = r.p[v[e]], b = r.p[v[(e + 1) % 3]]; double d = max(close, len((a + b) * 0.5 - eye) / 6); m[e] = clampd(std::ceil(len(b - a) / (cell * d)), 1, 128); if (rim[v[e]] && rim[v[(e + 1) % 3]] && (floor < 0 || border.count(key(min(v[e], v[(e + 1) % 3]), max(v[e], v[(e + 1) % 3]), 0)))) m[e] = 1; top = max(top, m[e]); }
        vector<int> id(size_t(top + 1) * (top + 2) / 2); auto at = [&](int i, int j) -> int& { return id[size_t(i) * (2 * top + 3 - i) / 2 + j]; };
        auto edge = [&](int e, int k) -> int { int s = (2 * k * m[e] + top) / (2 * top); int a = v[e], b = v[(e + 1) % 3]; if (s == 0) return corner(a, floor); if (s == m[e]) return corner(b, floor); bool turn = a > b; int c = turn ? b : a, d = turn ? a : b, u = turn ? m[e] - s : s; auto g = on.find(key(c, d, u)); if (g != on.end()) return g->second; int q[3] = {c, d, d}; double t = double(u) / m[e], w3[3] = {1 - t, t, 0}; int x = place(q, w3, floor); on[key(c, d, u)] = x; return x; };
        for (int i = 0; i <= top; i++) for (int j = 0; j <= top - i; j++) {
            int k = top - i - j;
            if (j == 0) at(i, j) = edge(0, i); else if (k == 0) at(i, j) = edge(1, j); else if (i == 0) at(i, j) = edge(2, top - j); else { double b[3] = {double(k) / top, double(i) / top, double(j) / top}; at(i, j) = place(v, b, floor); }
        }
        for (int i = 0; i < top; i++) for (int j = 0; j < top - i; j++) { keep(at(i, j), at(i + 1, j), at(i, j + 1)); made++; if (j < top - i - 1) { keep(at(i + 1, j), at(i + 1, j + 1), at(i, j + 1)); made++; } }
    }
    write(argv[4], o); printf("%zu ground triangles within %.0f m became %zu\n", count, far, made);
}
