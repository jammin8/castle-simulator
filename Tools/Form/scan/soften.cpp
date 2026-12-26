#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <thread>
#include <vector>
using std::vector;
int main(int argc, char** argv) {
    if (argc < 8) { puts("soften <in.f32> <out.f32> <nx> <ny> <sigma> <angle of one pixel> eyex,eyey,eyez [threads]"); return 64; }
    int nx = atoi(argv[3]), ny = atoi(argv[4]), rounds = 3; float s = atof(argv[5]) / std::sqrt(float(rounds)), step = atof(argv[6]), e[3]; sscanf(argv[7], "%f,%f,%f", e, e + 1, e + 2); int many = argc > 8 ? atoi(argv[8]) : 2;
    size_t n = size_t(nx) * ny; vector<float> a(3 * n), b(3 * n); FILE* f = fopen(argv[1], "rb"); if (!f || fread(a.data(), 4, 3 * n, f) != 3 * n) { puts("short input"); return 1; } fclose(f);
    const float wide = 6 * s * s;
    for (int turn = 0; turn < rounds; turn++) {
        vector<std::thread> crew;
        for (int t = 0; t < many; t++) crew.emplace_back([&, t] {
            for (int y = t; y < ny; y += many) for (int x = 0; x < nx; x++) {
                const float* p = &a[3 * (size_t(y) * nx + x)]; float* o = &b[3 * (size_t(y) * nx + x)]; if (!(p[0] == p[0])) { o[0] = o[1] = o[2] = NAN; continue; }
                float d = std::sqrt((p[0] - e[0]) * (p[0] - e[0]) + (p[1] - e[1]) * (p[1] - e[1]) + (p[2] - e[2]) * (p[2] - e[2])), r = std::sqrt(wide) / (d * step); int hop = std::max(1, int(r / 6)), reach = std::min(90, int(r / hop + 1));
                double w = 0, q[3] = {0, 0, 0};
                for (int j = -reach; j <= reach; j++) { int v = y + j * hop; if (v < 0 || v >= ny) continue; for (int i = -reach; i <= reach; i++) { int u = x + i * hop; if (u < 0 || u >= nx) continue; const float* c = &a[3 * (size_t(v) * nx + u)]; if (!(c[0] == c[0])) continue; float g = (c[0] - p[0]) * (c[0] - p[0]) + (c[1] - p[1]) * (c[1] - p[1]) + (c[2] - p[2]) * (c[2] - p[2]); if (g >= wide) continue; float k = 1 - g / wide; k *= k; w += k; q[0] += k * c[0]; q[1] += k * c[1]; q[2] += k * c[2]; } }
                for (int m = 0; m < 3; m++) o[m] = q[m] / w;
            }
        });
        for (auto& c : crew) c.join(); a.swap(b);
    }
    f = fopen(argv[2], "wb"); fwrite(a.data(), 4, 3 * n, f); fclose(f);
}
