#include "break.hpp"
using namespace brk;
int main(int c, char** v) {
    if (c < 8) return 2;
    World w; w.read(v[1]); w.ready(); double x0 = atof(v[2]), x1 = atof(v[3]), z0 = atof(v[4]), z1 = atof(v[5]), s = atof(v[6]), top = atof(v[7]);
    for (int pass = 0; pass < 2; pass++) { printf(pass ? "kind\n        " : "height from %.1f\n        ", top); for (double x = x0; x <= x1 + 1e-6; x += s) printf("%6.2f", x); printf("\n");
        for (double z = z0; z <= z1 + 1e-6; z += s) { printf("%7.2f ", z); for (double x = x0; x <= x1 + 1e-6; x += s) { Hit h; if (!w.tree.first({x + 1e-4, top, z + 1e-4}, {0, -1, 0}, 0, 500, h)) { printf("     -"); continue; } if (pass) printf("%6d", int(w.kind[h.face])); else printf("%6.2f", top - h.t); } printf("\n"); } }
}
