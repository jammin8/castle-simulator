import json,sys
a,b,out=sys.argv[1:4]; T={k:[[round(v[0],2),round(v[-1],2)] for v in q] for k,q in json.load(open(a)).items()}
T.update({k:[[round(v[0],2),round(v[2],2)] for v in q] for k,q in json.load(open(b)).items()})
json.dump(T,open(out,'w')); print(len(T),'treads:',', '.join(T))
