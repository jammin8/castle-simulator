#include "crag_cross.hpp"
using namespace rock;
int main(int n, char** v) { size_t all = 0; for (int i = 1; i < n; i++) { Shell s = readShell(v[i]); auto f = folds(s); all += deep(f); printf("%s: %zu triangles, crossings %zu, over 1 mm %zu, over 1 cm %zu", v[i], s.t.size() / 3, f.size(), deep(f, 0.001), deep(f)); for (size_t k = 0; k < f.size() && k < 4; k++) printf(" (%.1f, %.1f, %.1f) %.2f", f[k].at.x, f[k].at.y, f[k].at.z, f[k].deep); printf("\n"); } printf("over 1 cm in all: %zu\n", all); }
