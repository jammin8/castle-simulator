import sys, json, struct, hashlib
def read(p):
    f = open(p, "rb").read(); n = struct.unpack("<I", f[8:12])[0]; j = json.loads(f[12:12 + n]); return f, n, j, (12 + n + 15) // 16 * 16
a, b = read(sys.argv[1]), read(sys.argv[2]); qa, qb = a[2].pop("query"), b[2].pop("query"); A, B = a[0][a[3]:], b[0][b[3]:]; n = qa["points"][1]
print("index without query equal:", a[2] == b[2]); print("query starts at the same byte:", n == qb["points"][1], n); print(f"all {n} bytes before the query equal:", A[:n] == B[:n], hashlib.md5(A[:n]).hexdigest()); print("index length", a[1], b[1]); print("bytes after the query:", len(A) - qa["list"][1] - 4 * qa["list"][0], len(B) - qb["list"][1] - 4 * qb["list"][0]); print("file size", len(a[0]), len(b[0]), hashlib.md5(b[0]).hexdigest()); print("site", b[2].get("site"))
