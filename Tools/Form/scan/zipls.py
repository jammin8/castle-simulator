import sys, io, urllib.request, zipfile
class R(io.RawIOBase):
    def __init__(s,u):
        s.u=u; s.p=0
        r=urllib.request.urlopen(urllib.request.Request(u,headers={"User-Agent":"scan-fetch/1.0","Range":"bytes=0-0"}),timeout=60); s.n=int(r.headers["Content-Range"].split("/")[1])
    def seekable(s): return True
    def readable(s): return True
    def seek(s,o,w=0): s.p=o if w==0 else s.p+o if w==1 else s.n+o; return s.p
    def tell(s): return s.p
    def readinto(s,b):
        if s.p>=s.n: return 0
        e=min(s.n,s.p+len(b))-1
        d=urllib.request.urlopen(urllib.request.Request(s.u,headers={"User-Agent":"scan-fetch/1.0","Range":f"bytes={s.p}-{e}"}),timeout=120).read()
        b[:len(d)]=d; s.p+=len(d); return len(d)
z=zipfile.ZipFile(io.BufferedReader(R(sys.argv[1]),1<<22))
if len(sys.argv)<3:
    for i in z.infolist(): print(i.filename, i.file_size, i.compress_size, i.compress_type)
else:
    import os,shutil
    for n in sys.argv[3:]:
        with z.open(n) as f, open(os.path.join(sys.argv[2],os.path.basename(n)),"wb") as w: shutil.copyfileobj(f,w,1<<22)
        print("got",n)
