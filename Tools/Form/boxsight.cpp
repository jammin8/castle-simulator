#include "break.hpp"
using namespace brk;
int main(int c, char** v) {
    World w; w.read(v[1]); w.ready(); Hit h;
    double face = -99; for (double y : {17.2, 17.9, 18.6}) if (w.tree.first({-62, y, -33}, {1, 0, 0}, 0, 20, h)) { double x = -62 + h.t; printf("wall face at y %.1f: x %.2f\n", y, x); face = max(face, -x); }
    for (double floor : {15.5, 17.0}) {
        printf("floor %.1f\n", floor);
        for (double off : {0.4, 0.8, 1.4, 2.0, 3.0}) {
            string r; double lo = 99, hi = -99;
            for (double z = -45; z <= -20; z += 1) {
                if (!w.tree.first({-61, 15.2, z}, {1, 0, 0}, 0, 60, h)) { r += '?'; continue; }
                double x = -61 + h.t - off; if (!w.tree.first({x, 15.0, z}, {0, -1, 0}, 0, 60, h) || !h.front) { r += '#'; continue; }
                double g = 15.0 - h.t; int seen = 0; lo = min(lo, g); hi = max(hi, g);
                for (double lift : {0.5, 1.0, 1.5}) for (double u : {-0.45, 0.0, 0.45}) for (double d : {0.15, 0.6, 1.0}) {
                    V hole{-face - d, floor - 0.35, -33 + u}, p{x, g + lift, z}, q = hole - p; if (q.y <= 0) continue; V eye = hole + q * (1.2 / q.y);
                    if (std::fabs(eye.z + 33) > 0.75 || eye.x < -face - 1.25 || eye.x > -face + 0.6) continue;
                    double l = len(q); if (!w.tree.first(p, q * (1 / l), 0.02, l - 0.02, h)) seen |= lift < 0.7 ? 1 : lift < 1.2 ? 2 : 4;
                }
                r += seen & 2 ? 'X' : seen ? 'x' : '.';
            }
            printf("  %.1f m out, z -45 to -20: %s  foot y %.1f to %.1f\n", off, r.c_str(), lo, hi);
        }
    }
}
