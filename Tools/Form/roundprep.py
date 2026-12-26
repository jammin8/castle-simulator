import json,sys,os,shutil,numpy as np
what,n=sys.argv[1:3]; D=f'/tmp/r{n}m/'; T='Build/Form/try/'; L=lambda p,t='<f4':np.fromfile(p,t).reshape(1153,1025)
if what=='lines':
    p=json.load(open(D+'plan.json')); t=json.load(open(D+'river-trods.json')); c=json.load(open(D+'cuts.json')); H=L(D+'inner.f32').astype(float)
    def h(x,z):
        u=min(1023.9,max(0,(x+256)*2)); v=min(1151.9,max(0,(z+312)*2)); i=int(u); j=int(v); a=u-i; e=v-j
        return float((H[j,i]*(1-a)+H[j,i+1]*a)*(1-e)+(H[j+1,i]*(1-a)+H[j+1,i+1]*a)*e)
    R={r['name']:[tuple(q[:3]) for q in r['points']] for r in p['roads']}
    for k,v in t.items(): R[k]=[(q[0],q[2],q[1]) for q in v]
    tr=json.load(open(D+'tracks.json'))
    for k in ('lane','mine','shelf'):
        if k in tr: R[k]=[(q[0],q[-1],h(q[0],q[-1])) for q in tr[k]]
    print('in cuts, not in lines:',[k for k in c if k not in R])
    for e in ('lines','trods'):
        with open(f'{D}r{n}.{e}','w') as f:
            for k,v in R.items():
                f.write('# '+k+'\n'); f.writelines('%.3f %.3f %.3f\n'%q for q in v)
else:
    from scipy import ndimage as nd
    a,b=L(D+'floor.f32'),L(D+'deck.f32').copy(); K=L(D+'inner-kind.u8','u1').copy(); m=(b-a)>.1
    for x0,x1,z0,z1,s in ((-4,6,8,15,3),(28,34,6,14,3),(5,10,-112,-105,5)):
        q=np.s_[int((z0+312)*2):int((z1+312)*2)+1,int((x0+256)*2):int((x1+256)*2)+1]; near=nd.binary_dilation(m,iterations=1)[q]; c=nd.grey_closing(b,size=(s,3))[q]
        b[q]=np.where(near,np.maximum(b[q],np.minimum(c,nd.maximum_filter(b,3)[q])),b[q]); K[q]=np.where(near,13,K[q])
    for g,v in ((f'r{n}out',a),(f'r{n}in',b),(f'r{n}land',L(D+'land.f32')),(f'r{n}base',L(D+'inner.f32'))):
        os.makedirs(T+g,exist_ok=True); os.makedirs('/tmp/'+g,exist_ok=True); v.astype('<f4').tofile(f'{T}{g}/inner.f32')
        for f in ('inner-kind.u8','inner-hard.u8','inner-depth.u8','water.json'): shutil.copy(D+f,T+g+'/')
    K.tofile(f'{T}r{n}in/inner-kind.u8')
    J=lambda x,z:(int(round((z+312)*2)),int(round((x+256)*2)))
    for z in range(6,17): print(z,'Crown',' '.join('%5.1f'%b[J(x,z)] for x in range(-4,7)),'  East',' '.join('%5.1f'%b[J(x,z)] for x in range(27,36)))
    for z in range(-113,-104): print(z,'Pass',' '.join('%5.1f'%b[J(x/2,z)] for x in range(10,21)))
