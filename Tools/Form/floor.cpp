#include "break.hpp"
using namespace brk;

int main(int c, char** v) {
    if (c < 5) return 2;
    World w; w.read(v[1]); w.ready();
    const int NX = 1025, NZ = 1153; vector<float> base(size_t(NX) * NZ), out; { std::ifstream f(v[2], std::ios::binary); f.read((char*)base.data(), base.size() * 4); if (!f) return 3; } out = base;
    struct Q { double d = 1e9, y = -1e9; }; vector<Q> near(base.size()); std::ifstream in(v[3]); string line; V last{}; bool has = false;
    const double reach = 2.5;
    while (getline(in, line)) {
        std::istringstream s(line); V p; if (!(s >> p.x >> p.z >> p.y)) { has = false; continue; }
        if (has) { double l = std::hypot(p.x - last.x, p.z - last.z); int m = std::max(1, int(l / 0.5));
            for (int e = 0; e <= m; e++) { double t = double(e) / m, x = last.x + (p.x - last.x) * t, z = last.z + (p.z - last.z) * t, y = last.y + (p.y - last.y) * t;
                for (int j = std::max(0, int((z + 312 - reach) * 2)); j <= std::min(NZ - 1, int((z + 312 + reach) * 2 + 1)); j++) for (int i = std::max(0, int((x + 256 - reach) * 2)); i <= std::min(NX - 1, int((x + 256 + reach) * 2 + 1)); i++) {
                    double d = std::hypot(i * 0.5 - 256 - x, j * 0.5 - 312 - z); Q& q = near[size_t(j) * NX + i]; if (d <= reach) q = {std::min(d, q.d), std::max(y, q.y)}; } } }
        last = p; has = true;
    }
    std::atomic<size_t> none{0}, roofed{0};
    each(size_t(NZ), [&](size_t j) { for (int i = 0; i < NX; i++) {
        size_t k = j * NX + i; double x = i * 0.5 - 256 + 1e-4, z = double(j) * 0.5 - 312 + 1e-4; Hit h;
        if (!w.tree.first({x, 400, z}, {0, -1, 0}, 0, 800, h)) { none++; continue; }
        double y = 400 - h.t;
        if (near[k].d < 1e8 && y > near[k].y + 2.2) { Hit g; double from = near[k].y + 1.5; if (w.tree.first({x, from, z}, {0, -1, 0}, 0, 60, g) && g.front) { y = from - g.t; roofed++; } }
        out[k] = float(y);
    } }, 4);
    std::ofstream f(v[4], std::ios::binary); f.write((char*)out.data(), out.size() * 4);
    size_t far = 0; double most = 0; for (size_t k = 0; k < out.size(); k++) { double d = std::abs(out[k] - base[k]); if (d > 0.5) far++; most = std::max(most, d); }
    printf("%zu nodes, %zu without a hit, %zu under a roof on a way, %.1f%% differ by more than 0.5 m, most %.1f m\n", out.size(), none.load(), roofed.load(), 100.0 * far / out.size(), most);
}
