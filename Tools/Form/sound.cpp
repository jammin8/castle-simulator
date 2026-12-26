#include "break.hpp"
using namespace brk;
int main(int c, char** v) {
    World w; w.read(v[1]); w.ready(); double x0 = atof(v[2]), x1 = atof(v[3]), z0 = atof(v[4]), z1 = atof(v[5]), s = atof(v[6]), high = atof(v[7]); int nx = int((x1 - x0) / s) + 1, nz = int((z1 - z0) / s) + 1; vector<float> out(size_t(nx) * nz * 2);
    each(size_t(nx) * nz, [&](size_t i) {
        double x = x0 + (i % nx) * s + 1e-4, z = z0 + (i / nx) * s + 1e-4; Hit h; float y = -999, t = 99; if (w.tree.first({x, high, z}, {0, -1, 0}, 0, 200, h)) { y = float(high - h.t); Hit g; if (w.tree.first({x, y - 0.002, z}, {0, -1, 0}, 0, 6, g) && !g.front) t = float(g.t); } out[2 * i] = y; out[2 * i + 1] = t;
    }, 64);
    FILE* f = fopen(v[8], "wb"); fwrite(out.data(), 4, out.size(), f); fclose(f); printf("%d %d\n", nx, nz);
}
