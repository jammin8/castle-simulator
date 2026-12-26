#include "break.hpp"
using namespace brk;
int main(int c, char** v) {
    World w; w.read(v[1]); w.ready();
    struct Q { const char* name; double x, y, z, reach; V to; double r, h; };
    vector<Q> qs; for (int i = 2; i + 8 < c; i += 9) qs.push_back({v[i], atof(v[i+1]), atof(v[i+2]), atof(v[i+3]), atof(v[i+4]), {atof(v[i+5]), atof(v[i+6]), atof(v[i+7])}, atof(v[i+8]), 0});
    for (auto& q : qs) {
        vector<array<double, 5>> out; Hit h;
        for (double a = -q.reach; a <= q.reach; a += 1) for (double b = -q.reach; b <= q.reach; b += 1) {
            if (std::hypot(a, b) > q.reach) continue; double x = q.x + a, z = q.z + b; if (!w.tree.first({x, q.y + 4, z}, {0, -1, 0}, 0, 12, h) || !h.front) continue;
            double y = q.y + 4 - h.t; Hit e; bool level = true; for (auto [u, s] : {pair<double,double>{.7, 0}, {-.7, 0}, {0, .7}, {0, -.7}}) level = level && w.tree.first({x + u, y + 1.2, z + s}, {0, -1, 0}, 0, 2.0, e) && std::fabs(1.2 - e.t) < 0.45; if (!level) continue;
            int n = 0; for (double dy : {-3.0, -1.5, 0.0}) for (double t : {-1.0, 0.0, 1.0}) { V p{x, y + 1.6, z}, d = V{q.to.x + t * q.r, q.to.y + dy, q.to.z} - p; double l = len(d); n += !w.tree.first(p, d * (1 / l), .05, l - q.r - 1.0, h); }
            if (n >= 5) out.push_back({std::hypot(a, b), x, y, z, (double)n});
        }
        std::sort(out.begin(), out.end()); printf("%s: %zu level spots with a view\n", q.name, out.size()); for (size_t i = 0; i < out.size() && i < 6; i++) printf("   %.0f m away: (%.0f, %.1f, %.0f), %d of 9 lines\n", out[i][0], out[i][1], out[i][2], out[i][3], (int)out[i][4]);
    }
}
