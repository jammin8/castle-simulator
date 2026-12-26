#pragma once
#include <chrono>
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <functional>
#include <map>
#include <string>
#include <thread>
#include <unordered_map>
#include <vector>
using std::max; using std::min; using std::vector; using std::string;

struct Clock { std::chrono::steady_clock::time_point at = std::chrono::steady_clock::now(); void operator()(const char* what) { auto now = std::chrono::steady_clock::now(); if (getenv("FORM_TIME")) printf("time %s %.1f s\n", what, std::chrono::duration<double>(now - at).count()), fflush(stdout); at = now; } };
struct V3 { double x = 0, y = 0, z = 0; };
inline V3 operator+(V3 a, V3 b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
inline V3 operator-(V3 a, V3 b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
inline V3 operator*(V3 a, double s) { return {a.x * s, a.y * s, a.z * s}; }
inline double dot(V3 a, V3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
inline V3 cross(V3 a, V3 b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
inline double len(V3 a) { return std::sqrt(dot(a, a)); }
inline V3 unit(V3 a) { double l = len(a); return l > 1e-30 ? a * (1 / l) : V3{0, 1, 0}; }
inline double clampd(double v, double a, double b) { return max(a, min(b, v)); }
inline double smooth(double a, double b, double x) { double t = clampd((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); }
inline double mix(double a, double b, double t) { return a + (b - a) * t; }

template <class T> void slurp(const string& path, vector<T>& out, bool must = true) {
    std::ifstream f(path, std::ios::binary | std::ios::ate);
    if (!f) { if (must) { fprintf(stderr, "missing %s\n", path.c_str()); exit(1); } return; }
    size_t n = f.tellg(); f.seekg(0); out.resize(n / sizeof(T)); f.read((char*)out.data(), n);
}
inline void eachName(const string& path, const std::function<void(const string&, int, const string&, const string&)>& tell) {
    std::ifstream s(path); string row; while (std::getline(s, row)) { size_t a = row.find(' '); if (a == string::npos) continue; size_t b = row.find(' ', a + 1), c = row.rfind(' '); if (b == string::npos || c <= b) continue; tell(row.substr(0, a), atoi(row.c_str() + a + 1), row.substr(b + 1, c - b - 1), row.substr(c + 1)); }
}
template <class T> void spill(const string& path, const vector<T>& v) { std::ofstream f(path, std::ios::binary); f.write((const char*)v.data(), v.size() * sizeof(T)); }

inline int threadsWanted() { const char* t = getenv("FORM_THREADS"); return t ? atoi(t) : 6; }
inline void parallel(size_t n, const std::function<void(size_t, size_t)>& body) {
    int k = threadsWanted();
    if (n < 2000) { body(0, n); return; }
    vector<std::thread> pool; size_t step = (n + k - 1) / k;
    for (int i = 0; i < k; i++) { size_t a = min(n, i * step), b = min(n, a + step); if (a < b) pool.emplace_back(body, a, b); }
    for (auto& t : pool) t.join();
}

struct Mesh {
    vector<V3> p, base;
    vector<int> org, twin, vhe;
    vector<uint8_t> feat, dead, pin;
    vector<uint8_t> kind;
    vector<int> tag;
    static int nx(int h) { return h % 3 == 2 ? h - 2 : h + 1; }
    static int pv(int h) { return h % 3 == 0 ? h + 2 : h - 1; }
    int dst(int h) const { return org[nx(h)]; }
    size_t faces() const { return org.size() / 3; }
    V3 faceArea(int f) const { return cross(p[org[3 * f + 1]] - p[org[3 * f]], p[org[3 * f + 2]] - p[org[3 * f]]); }

    void build() {
        size_t n = org.size();
        twin.assign(n, -1); feat.resize(n, 0); dead.assign(n / 3, 0); vhe.assign(p.size(), -1); pin.resize(p.size(), 0);
        vector<std::pair<uint64_t, int>> e(n);
        for (size_t h = 0; h < n; h++) { uint64_t a = org[h], b = dst(h); e[h] = {(min(a, b) << 32) | max(a, b), (int)h}; vhe[org[h]] = h; }
        std::sort(e.begin(), e.end());
        size_t odd = 0;
        for (size_t i = 0; i < n;) {
            size_t j = i; while (j < n && e[j].first == e[i].first) j++;
            if (j - i == 2 && org[e[i].second] != org[e[i + 1].second]) { twin[e[i].second] = e[i + 1].second; twin[e[i + 1].second] = e[i].second; }
            else {
                odd++;
                vector<int> f, g;
                for (size_t k = i; k < j; k++) (org[e[k].second] < dst(e[k].second) ? f : g).push_back(e[k].second);
                for (size_t k = 0; k < min(f.size(), g.size()); k++) { twin[f[k]] = g[k]; twin[g[k]] = f[k]; }
            }
            i = j;
        }
        size_t open = 0; for (int t : twin) open += t < 0;
        if (odd || open) fprintf(stderr, "odd edges %zu, open %zu\n", odd, open);
    }

    template <class Fn> void around(int v, Fn fn) const {
        int h = vhe[v], s = h, guard = 0;
        if (h < 0) return;
        do { fn(h); h = twin[pv(h)]; } while (h != s && h >= 0 && ++guard < 4000);
    }
    int addVertex(V3 q, uint8_t pinned) { p.push_back(q); if (!base.empty()) base.push_back(q); vhe.push_back(-1); pin.push_back(pinned); return p.size() - 1; }

    int split(int h, V3 q) {
        int t = twin[h], h1 = nx(h), h2 = pv(h), t1 = nx(t), t2 = pv(t);
        int b = org[h1], c = org[h2], d = org[t2];
        uint8_t f = feat[h];
        int m = addVertex(q, f ? 1 : 0); if (!base.empty()) base[m] = (base[org[h]] + base[b]) * 0.5;
        int f0 = h / 3, f1 = t / 3, f2 = faces(), f3 = f2 + 1;
        org.resize(org.size() + 6); twin.resize(org.size()); feat.resize(org.size(), 0); dead.resize(f3 + 1, 0); kind.resize(f3 + 1); tag.resize(f3 + 1);
        kind[f2] = kind[f0]; tag[f2] = tag[f0]; kind[f3] = kind[f1]; tag[f3] = tag[f1];
        int e0 = 3 * f2, e1 = e0 + 1, e2 = e0 + 2, g0 = 3 * f3, g1 = g0 + 1, g2 = g0 + 2;
        int xb = twin[h1], xd = twin[t2];
        uint8_t fb = feat[h1], fd = feat[t2];
        org[e0] = m; org[e1] = b; org[e2] = c;
        org[g0] = b; org[g1] = m; org[g2] = d;
        org[h1] = m; org[t] = m;
        auto pair = [&](int a, int z, uint8_t w) { twin[a] = z; twin[z] = a; feat[a] = feat[z] = w; };
        pair(h, t, f); pair(e0, g0, f); pair(h1, e2, 0); pair(t2, g1, 0); pair(e1, xb, fb); pair(g2, xd, fd);
        vhe[m] = e0; vhe[b] = e1; vhe[c] = h2; vhe[d] = t2; vhe[org[h]] = h;
        return m;
    }

    bool canCollapse(int h) const {
        int a = org[h], b = dst(h), c = org[pv(h)], d = org[pv(twin[h])];
        if (c == d) return false;
        int shared = 0, na = 0, nb = 0; bool bad = false;
        static thread_local vector<int> ring; ring.clear();
        around(a, [&](int e) { ring.push_back(dst(e)); na++; });
        around(b, [&](int e) { int w = dst(e); nb++; if (std::find(ring.begin(), ring.end(), w) != ring.end()) { shared++; if (w != c && w != d) bad = true; } });
        return !bad && shared == 2 && na > 3 && nb > 3;
    }
    bool staysFlat(int v, int skip, V3 q, double limit) const {
        bool ok = true;
        around(v, [&](int e) {
            if (!ok) return;
            int x = dst(e), y = org[pv(e)];
            if (x == skip || y == skip) return;
            V3 was = cross(p[x] - p[v], p[y] - p[v]), now = cross(p[x] - q, p[y] - q);
            double lw = len(was), ln = len(now);
            if (ln < 1e-9) { ok = false; return; }
            if (lw > 1e-9 && dot(was, now) < limit * lw * ln) ok = false;
            double e1 = len(p[x] - q), e2 = len(p[y] - q), e3 = len(p[x] - p[y]), big = max(e1, max(e2, e3));
            if (ln < 0.06 * big * big) ok = false;
        });
        return ok;
    }
    static double plan(V3 a, V3 b, V3 c) { return (b.z - a.z) * (c.x - a.x) - (b.x - a.x) * (c.z - a.z); }
    static double& least() { static double v = 0.003; return v; }
    static bool fair(V3 a, V3 b, V3 c) { double x = len(b - a), y = len(c - b), z = len(a - c), big = max(x, max(y, z)); return plan(a, b, c) > least() * big * big; }
    bool staysFair(int v, int skip, V3 q) const {
        bool ok = true;
        around(v, [&](int e) { if (!ok || kind[e / 3] == 255) return; int x = dst(e), y = org[pv(e)]; if (x == skip || y == skip) return; if (!fair(q, base[x], base[y])) ok = plan(q, base[x], base[y]) > plan(base[v], base[x], base[y]) && plan(q, base[x], base[y]) > 0; });
        return ok;
    }
    void collapse(int h, V3 q) {
        int t = twin[h], a = org[h], b = dst(h);
        static thread_local vector<int> out; out.clear();
        around(a, [&](int e) { out.push_back(e); });
        for (int e : out) org[e] = b;
        auto weld = [&](int e) {
            int x = twin[nx(e)], y = twin[pv(e)]; uint8_t f = feat[nx(e)] | feat[pv(e)];
            twin[x] = y; twin[y] = x; feat[x] = feat[y] = f;
            int c = org[pv(e)];
            vhe[c] = org[x] == c ? x : y; vhe[b] = org[x] == b ? x : y;
            dead[e / 3] = 1;
        };
        weld(h); weld(t);
        p[b] = q; vhe[a] = -1; pin[b] = max(pin[a], pin[b]);
    }
    bool canFlip(int h) const {
        int t = twin[h];
        if (feat[h] || kind[h / 3] != kind[t / 3] || tag[h / 3] != tag[t / 3]) return false;
        int c = org[pv(h)], d = org[pv(t)], n = 0; bool there = false;
        if (c == d) return false;
        around(c, [&](int e) { there |= dst(e) == d; });
        around(org[h], [&](int) { n++; }); if (n <= 3) return false;
        n = 0; around(dst(h), [&](int) { n++; });
        return !there && n > 3;
    }
    void flip(int h) {
        int t = twin[h], h1 = nx(h), h2 = pv(h), t1 = nx(t), t2 = pv(t);
        int a = org[h], b = org[t], c = org[h2], d = org[t2];
        int xbc = twin[h1], xca = twin[h2], xad = twin[t1], xdb = twin[t2];
        uint8_t fbc = feat[h1], fca = feat[h2], fad = feat[t1], fdb = feat[t2];
        org[h] = c; org[h1] = d; org[h2] = b;
        org[t] = d; org[t1] = c; org[t2] = a;
        auto pair = [&](int x, int y, uint8_t f) { twin[x] = y; twin[y] = x; feat[x] = feat[y] = f; };
        pair(h, t, 0); pair(h1, xdb, fdb); pair(h2, xbc, fbc); pair(t1, xca, fca); pair(t2, xad, fad);
        vhe[a] = t2; vhe[b] = h2; vhe[c] = h; vhe[d] = t;
    }
    void compact() {
        vector<int> fm(faces(), -1), vm(p.size(), -1); int nf = 0, nv = 0;
        for (size_t f = 0; f < faces(); f++) if (!dead[f]) fm[f] = nf++;
        for (size_t f = 0; f < faces(); f++) if (!dead[f]) for (int k = 0; k < 3; k++) { int& v = vm[org[3 * f + k]]; if (v < 0) v = nv++; }
        vector<V3> np(nv), nb(base.empty() ? 0 : nv); vector<uint8_t> npin(nv); vector<int> norg(3 * nf), ntwin(3 * nf), nvhe(nv), ntag(nf); vector<uint8_t> nfeat(3 * nf), nkind(nf);
        for (size_t v = 0; v < p.size(); v++) if (vm[v] >= 0) { np[vm[v]] = p[v]; npin[vm[v]] = pin[v]; if (!base.empty()) nb[vm[v]] = base[v]; }
        for (size_t f = 0; f < faces(); f++) if (!dead[f]) {
            int g = fm[f]; nkind[g] = kind[f]; ntag[g] = tag[f];
            for (int k = 0; k < 3; k++) { int h = 3 * f + k, m = 3 * g + k; norg[m] = vm[org[h]]; ntwin[m] = 3 * fm[twin[h] / 3] + twin[h] % 3; nfeat[m] = feat[h]; nvhe[norg[m]] = m; }
        }
        p.swap(np); base.swap(nb); pin.swap(npin); org.swap(norg); twin.swap(ntwin); vhe.swap(nvhe); feat.swap(nfeat); kind.swap(nkind); tag.swap(ntag); dead.assign(nf, 0);
    }
    vector<V3> normals() const {
        vector<V3> n(p.size());
        for (size_t f = 0; f < faces(); f++) if (!dead[f] && kind[f] != 255) { V3 a = faceArea(f); for (int k = 0; k < 3; k++) n[org[3 * f + k]] = n[org[3 * f + k]] + a; }
        for (auto& v : n) v = unit(v);
        return n;
    }
    void save(const string& path) const {
        std::ofstream o(path, std::ios::binary);
        uint32_t nv = p.size(), nf = 0; for (size_t f = 0; f < faces(); f++) nf += !dead[f];
        o.write("VMSH", 4); o.write((char*)&nv, 4); o.write((char*)&nf, 4);
        o.write((char*)p.data(), nv * sizeof(V3));
        vector<int> t; vector<uint8_t> k; vector<int> g;
        for (size_t f = 0; f < faces(); f++) if (!dead[f]) { for (int i = 0; i < 3; i++) t.push_back(org[3 * f + i]); k.push_back(kind[f]); g.push_back(tag[f]); }
        o.write((char*)t.data(), t.size() * 4); o.write((char*)k.data(), k.size()); o.write((char*)g.data(), g.size() * 4);
    }
    void load(const string& path) {
        std::ifstream i(path, std::ios::binary); char m[4]; uint32_t nv, nf;
        if (!i) { fprintf(stderr, "missing %s\n", path.c_str()); exit(1); }
        i.read(m, 4); i.read((char*)&nv, 4); i.read((char*)&nf, 4);
        p.resize(nv); org.resize(3 * nf); kind.resize(nf); tag.resize(nf);
        i.read((char*)p.data(), nv * sizeof(V3)); i.read((char*)org.data(), 12ull * nf); i.read((char*)kind.data(), nf); i.read((char*)tag.data(), 4ull * nf);
        feat.assign(3 * nf, 0); pin.assign(nv, 0);
    }
};

struct Remesher {
    Mesh& m;
    std::function<double(V3)> size;
    std::function<bool(int, V3&, V3&, double)> settle;
    std::function<bool(int)> frozen;
    std::function<bool(int)> keep;
    std::function<double(int)> sizeAt = nullptr;
    struct Watch { std::function<void()> fill; std::function<bool(int, V3)> melts; std::function<bool(int)> flips; std::function<void(int)> face, around; std::function<void(const vector<V3>&)> moved; };
    Watch* watch = nullptr;
    vector<double> room;
    double grip = 0.55, lean = 0.12;

    void sizes() { room.resize(m.p.size()); parallel(m.p.size(), [&](size_t a, size_t b) { for (size_t v = a; v < b; v++) room[v] = sizeAt ? sizeAt(v) : size(m.p[v]); }); }
    bool still(int h) const { int a = h / 3, b = m.twin[h] / 3; return (m.kind[a] == 255 && m.kind[b] == 255) || (keep && keep(a) && keep(b)); }

    size_t splits(size_t cap) {
        size_t n = 0, end = m.org.size();
        for (size_t h = 0; h < end && m.faces() < cap; h++) {
            if (m.dead[h / 3] || m.twin[h] < (int)h || still(h)) continue;
            int a = m.org[h], b = m.dst(h); double l = len(m.p[a] - m.p[b]), r = 0.5 * (room[a] + room[b]);
            if (!m.base.empty() && std::hypot(m.base[a].x - m.base[b].x, m.base[a].z - m.base[b].z) < lean * r) continue;
            if (max(len(m.faceArea(h / 3)), len(m.faceArea(m.twin[h] / 3))) < 0.004 * l * l) continue;
            if (l > 1.38 * r) { m.split(h, (m.p[a] + m.p[b]) * 0.5); room.push_back(r); n++; }
        }
        return n;
    }
    bool shrink(int h, double ratio) {
        int a = m.org[h], b = m.dst(h);
        double l = len(m.p[a] - m.p[b]), r = 0.5 * (room[a] + room[b]);
        if (l > ratio * r) return false;
        int pa = m.pin[a], pb = m.pin[b]; bool line = m.feat[h];
        if (pa == 2 && pb == 2) return false;
        if (pa == 1 && !line && l > 0.02) return false;
        if (pa == 2 || (pa == 1 && pb == 0)) return false;
        if (!m.canCollapse(h)) return false;
        V3 q = pa == pb && !line ? (m.p[a] + m.p[b]) * 0.5 : m.p[b];
        bool slim = l < 0.25 * r;
        double longest = 0; m.around(a, [&](int e) { longest = max(longest, len(m.p[m.dst(e)] - q)); });
        if (longest > 1.38 * r && !slim) return false;
        if (line) {
            V3 before{}; int others = 0; m.around(a, [&](int e) { if (m.feat[e] && m.dst(e) != b) { before = m.p[m.dst(e)]; others++; } });
            if (others != 1) return false;
            V3 u = m.p[a] - before, w = q - before; double off = len(cross(u, unit(w)));
            if (off > (grip < 0.2 ? 0.004 : 0.02)) return false;
        }
        V3 under{}; if (!m.base.empty()) { under = pa == pb && !line ? (m.base[a] + m.base[b]) * 0.5 : m.base[b]; if (!m.staysFair(a, b, under) || (pa == pb && !line && !m.staysFair(b, a, under))) return false; }
        if (!m.staysFlat(a, b, q, 0.35) || (pa == pb && !line && !m.staysFlat(b, a, q, 0.35))) return false;
        if (watch && !watch->melts(h, q)) return false;
        m.collapse(h, q); if (!m.base.empty()) m.base[b] = under;
        if (watch) watch->around(b);
        return true;
    }
    size_t collapses(double ratio = 0.72) {
        size_t n = 0; if (watch) watch->fill();
        for (size_t h = 0; h < m.org.size(); h++) { if (m.dead[h / 3] || still(h)) continue; if (m.kind[h / 3] == 255 && !m.feat[h]) continue; if (shrink(h, ratio)) n++; }
        return n;
    }
    static double angle(V3 a, V3 b, V3 c) { V3 u = a - c, v = b - c; return std::atan2(len(cross(u, v)), dot(u, v)); }
    size_t flips() {
        size_t n = 0; if (watch) watch->fill();
        for (size_t h = 0; h < m.org.size(); h++) {
            int t = m.twin[h];
            if (m.dead[h / 3] || t < (int)h || m.feat[h] || m.kind[h / 3] == 255 || m.kind[t / 3] == 255 || still(h)) continue;
            V3 a = m.p[m.org[h]], b = m.p[m.dst(h)], c = m.p[m.org[Mesh::pv(h)]], d = m.p[m.org[Mesh::pv(t)]];
            if (angle(a, b, c) + angle(a, b, d) <= 3.1416 + 0.02) continue;
            V3 n0 = cross(b - a, c - a), n1 = cross(a - b, d - b), m0 = cross(d - c, b - c), m1 = cross(c - d, a - d), avg = unit(n0 + n1);
            if (dot(n0, n1) < 0.5 * len(n0) * len(n1)) continue;
            if (dot(m0, avg) < 0.55 * len(m0) || dot(m1, avg) < 0.55 * len(m1) || !m.canFlip(h)) continue;
            if (!m.base.empty()) { const V3 &A = m.base[m.org[h]], &B = m.base[m.dst(h)], &C = m.base[m.org[Mesh::pv(h)]], &D = m.base[m.org[Mesh::pv(t)]]; if (!Mesh::fair(C, D, B) || !Mesh::fair(D, C, A)) continue; }
            if (watch && !watch->flips(h)) continue;
            m.flip(h); n++; if (watch) watch->face(h / 3), watch->face(t / 3);
        }
        return n;
    }
    void relax(double pull) {
        vector<V3> nrm = m.normals(), next = m.p, low = m.base;
        parallel(m.p.size(), [&](size_t s, size_t e) {
            for (size_t v = s; v < e; v++) {
                if (m.vhe[v] < 0 || m.pin[v] == 2) continue;
                if (frozen && frozen(v)) continue;
                if (m.pin[v] == 1) {
                    V3 ends[2]; int k = 0; m.around(v, [&](int h) { if (m.feat[h] && k < 2) ends[k++] = m.p[m.dst(h)]; else if (m.feat[h]) k++; });
                    if (k != 2) continue;
                    V3 u = unit(ends[0] - ends[1]); V3 mid = (ends[0] + ends[1]) * 0.5 - m.p[v];
                    if (len(cross(m.p[v] - ends[1], u)) < 0.003) next[v] = m.p[v] + u * (dot(mid, u) * pull);
                    else if (settle) { V3 q = m.p[v], u = q; if (settle(v, q, u, room[v])) { next[v] = q; if (!low.empty()) low[v] = u; } }
                    continue;
                }
                V3 c{}; double w = 0; bool rim = false;
                m.around(v, [&](int h) {
                    int f = h / 3; if (m.kind[f] == 255) { rim = true; return; }
                    V3 g = (m.p[m.org[3 * f]] + m.p[m.org[3 * f + 1]] + m.p[m.org[3 * f + 2]]) * (1.0 / 3);
                    double r = (room[m.org[3 * f]] + room[m.org[3 * f + 1]] + room[m.org[3 * f + 2]]) / 3, a = len(m.faceArea(f)) / (r * r);
                    c = c + g * a; w += a;
                });
                if (rim) continue;
                if (w < 0.02 && settle && !low.empty()) {
                    V3 g{}; int k = 0; m.around(v, [&](int h) { g = g + m.base[m.dst(h)]; k++; }); V3 q = g * (1.0 / max(1, k)), u = q; settle(v, q, u, room[v]); next[v] = q; low[v] = u; continue;
                }
                if (w <= 0) continue;
                V3 move = c * (1 / w) - m.p[v]; move = move - nrm[v] * dot(move, nrm[v]);
                V3 q = m.p[v] + move * pull;
                V3 u = q; if (settle) settle(v, q, u, room[v]);
                next[v] = q; if (!low.empty()) low[v] = u;
            }
        });
        size_t held = 0;
        for (size_t v = 0; v < m.p.size(); v++) {
            if (m.vhe[v] < 0) continue;
            V3 q = next[v]; bool ok = false;
            if (!m.base.empty() && !m.pin[v]) {
                V3 u = low[v];
                for (int tries = 0; tries < 4 && !ok; tries++) { ok = m.staysFair(v, -1, u) && (tries || m.staysFlat(v, -1, q, 0.05)); if (!ok) { q = (q + m.p[v]) * 0.5; u = (u + m.base[v]) * 0.5; } }
                if (ok) { m.p[v] = q; m.base[v] = u; } else held++;
                continue;
            }
            for (int tries = 0; tries < 3; tries++) { ok = m.staysFlat(v, -1, q, 0.1); if (ok) break; q = (q + m.p[v]) * 0.5; }
            if (ok) m.p[v] = q; else held++;
        }
        if (getenv("FORM_TALK")) fprintf(stderr, "held %zu ", held);
    }
    void pass(size_t cap, double pull = 0.7) {
        Clock clock; sizes(); size_t s = splits(cap); clock("  split"); sizes(); size_t c = collapses(); clock("  collapse"); size_t f = flips(); f += flips(); clock("  flip"); vector<V3> was; if (watch) was = m.p; relax(pull); clock("  relax"); if (watch) watch->moved(was), clock("  draw back");
        m.compact();
        if (getenv("FORM_TALK")) fprintf(stderr, "split %zu collapse %zu flip %zu faces %zu\n", s, c, f, m.faces());
    }
};
