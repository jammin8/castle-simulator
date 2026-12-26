#include "break.hpp"
using namespace brk;

int main(int argc, char** argv) {
    if (argc < 4) { fprintf(stderr, "hit <world.vmsh> <rays.f32, six numbers each> <out.i32, triangle or -1>\n"); return 64; }
    std::ifstream s(argv[1], std::ios::binary); char m[4]; uint32_t n[2]; s.read(m, 4); s.read((char*)n, 8); if (!s || memcmp(m, "VMSH", 4)) { fprintf(stderr, "cannot read\n"); return 1; }
    vector<V> p(n[0]); vector<Face> f(n[1]); s.read((char*)p.data(), 24ull * n[0]); s.read((char*)f.data(), 12ull * n[1]); Tree tree; tree.build(p, f);
    std::ifstream r(argv[2], std::ios::binary | std::ios::ate); size_t k = size_t(r.tellg()) / 24; r.seekg(0); vector<float> in(k * 6); r.read((char*)in.data(), 24 * k); vector<int32_t> out(k, -1);
    each(k, [&](size_t i) { const float* q = &in[6 * i]; Hit h; if (tree.first({q[0], q[1], q[2]}, {q[3], q[4], q[5]}, 0, 1e5, h)) out[i] = h.face; }, 2048);
    std::ofstream o(argv[3], std::ios::binary); o.write((char*)out.data(), 4 * k);
}
