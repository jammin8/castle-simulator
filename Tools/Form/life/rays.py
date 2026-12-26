import hashlib, os, subprocess, tempfile
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))


class Rays:
    def __init__(s, mesh, around=None):
        s.mesh = mesh
        s.live = None
        s.around = [] if around is None else [str(float(v)) for v in around]
        code = os.path.join(HERE, "rays.cpp")
        s.tool = os.path.join(tempfile.gettempdir(), f"castle-rays-{os.getuid()}-{hashlib.sha256(open(code, 'rb').read()).hexdigest()[:10]}")
        if not os.path.exists(s.tool):
            part = f"{s.tool}.{os.getpid()}"
            subprocess.run(["g++" if os.uname().sysname == "Linux" else "clang++", "-O2", "-std=c++20", "-pthread", code, "-o", part], check=True)
            os.replace(part, s.tool)

    def __call__(s, o, d, most):
        o = np.atleast_2d(np.asarray(o, float))
        d = np.broadcast_to(np.asarray(d, float), o.shape)
        rows = np.c_[o, d, np.broadcast_to(np.asarray(most, float), len(o))]
        if not len(rows):
            return np.zeros((0, 5))
        if s.live is None:
            s.live = subprocess.Popen([s.tool, s.mesh] + s.around, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        with tempfile.TemporaryDirectory() as t:
            rows.astype("<f8").tofile(t + "/in")
            s.live.stdin.write(f"{t}/in {t}/out\n")
            s.live.stdin.flush()
            if s.live.stdout.readline().strip() != "0":
                raise RuntimeError(f"rays failed on {s.mesh}")
            return np.fromfile(t + "/out", "<f8").reshape(-1, 5)

    def near(s, p, most=1.0):
        return s(p, (0, 0, 0), most)[:, 0]
