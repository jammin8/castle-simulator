from PIL import Image
import numpy as np,glob,sys
for t in sys.argv[1:] or ['tour-33d']:
    for f in sorted(glob.glob(f'Build/Evidence/{t}/*.png')):
        a=np.asarray(Image.open(f).convert('RGB')).astype(int)
        m=(a[...,0]>a[...,1]*2+25)&(a[...,2]>a[...,1]*2+25)&(abs(a[...,0]-a[...,2])<40)
        n=m.sum()
        if n>30:
            y,x=np.where(m);print(t,f.split('/')[-1],n,'x',x.min(),x.max(),'y',y.min(),y.max(),'of',a.shape[1],a.shape[0])
print('done')
