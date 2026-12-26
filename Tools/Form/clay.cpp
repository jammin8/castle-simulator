#include <cstdio>
#include <cstdlib>
#include <cmath>
#include <vector>
#include <cstring>
#include <algorithm>
#include <cstdint>
using namespace std; struct V{double x,y,z;}; V operator-(V a,V b){return{a.x-b.x,a.y-b.y,a.z-b.z};} V cr(V a,V b){return{a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x};} double dt(V a,V b){return a.x*b.x+a.y*b.y+a.z*b.z;} V nm(V a){double l=sqrt(dt(a,a))+1e-12;return{a.x/l,a.y/l,a.z/l};}
int main(int c,char**v){FILE*f=fopen(v[1],"rb");char m[4];uint32_t n[2];fread(m,1,4,f);fread(n,4,2,f);vector<V>p(n[0]);fread(p.data(),24,n[0],f);vector<int>t(n[1]*3);fread(t.data(),12,n[1],f);vector<uint8_t>k(n[1]);fread(k.data(),1,n[1],f);fclose(f);
 bool wire=atoi(v[3]);int land=18;
 for(int a=4;a+7<c;a+=8){V e{atof(v[a+1]),atof(v[a+2]),atof(v[a+3])},q{atof(v[a+4]),atof(v[a+5]),atof(v[a+6])};double fov=atof(v[a+7]);const int S=2,W=1200*S,H=750*S;V F=nm(q-e),R=nm(cr(F,{0,1,0})),U=cr(R,F);double g=W/2/tan(fov*M_PI/360);vector<float>z(W*H,1e9);vector<float>col(W*H,0.86f);vector<uint8_t>tint(W*H,2);V L=nm({-0.55,0.75,0.45});
 for(uint32_t i=0;i<n[1];i++){if(k[i]==255)continue;V A[3];double X[4],Y[4],Z[4];for(int j=0;j<3;j++)A[j]=p[t[i*3+j]];V N=nm(cr(A[1]-A[0],A[2]-A[0]));vector<V>s;for(int j=0;j<3;j++){V d=A[j]-e;s.push_back({dt(d,R),dt(d,U),dt(d,F)});}
  vector<V>o;for(int j=0;j<3;j++){V a1=s[j],b1=s[(j+1)%3];if(a1.z>.1)o.push_back(a1);if((a1.z>.1)!=(b1.z>.1)){double u=(.1-a1.z)/(b1.z-a1.z);o.push_back({a1.x+(b1.x-a1.x)*u,a1.y+(b1.y-a1.y)*u,.1});}}
  double sh=0.32+0.62*max(0.0,dt(N,L))+0.10*max(0.0,N.y);if(dt(N,A[0]-e)>0)sh=0.05;
  for(size_t w=1;w+1<o.size();w++){V T[3]={o[0],o[w],o[w+1]};for(int j=0;j<3;j++){X[j]=W/2+T[j].x*g/T[j].z;Y[j]=H/2-T[j].y*g/T[j].z;Z[j]=1/T[j].z;}
   double ar=(X[1]-X[0])*(Y[2]-Y[0])-(X[2]-X[0])*(Y[1]-Y[0]);if(fabs(ar)<1e-9)continue;int x0=max(0.0,floor(min({X[0],X[1],X[2]}))),x1=min(W-1.0,ceil(max({X[0],X[1],X[2]}))),y0=max(0.0,floor(min({Y[0],Y[1],Y[2]}))),y1=min(H-1.0,ceil(max({Y[0],Y[1],Y[2]})));
   double l0=hypot(X[2]-X[1],Y[2]-Y[1]),l1=hypot(X[0]-X[2],Y[0]-Y[2]),l2=hypot(X[1]-X[0],Y[1]-Y[0]);
   for(int y=y0;y<=y1;y++)for(int x=x0;x<=x1;x++){double px=x+.5,py=y+.5;double a0=((X[1]-px)*(Y[2]-py)-(X[2]-px)*(Y[1]-py))/ar,a1=((X[2]-px)*(Y[0]-py)-(X[0]-px)*(Y[2]-py))/ar,a2=1-a0-a1;if(a0<0||a1<0||a2<0)continue;double d=1/(a0*Z[0]+a1*Z[1]+a2*Z[2]);if(d<z[y*W+x]){z[y*W+x]=d;double s2=sh;if(wire){double A2=fabs(ar);if(min({a0*A2/l0,a1*A2/l1,a2*A2/l2})<1.1)s2*=0.35;}col[y*W+x]=s2;tint[y*W+x]=k[i]<land;}}}}
 char nme[300];snprintf(nme,300,"%s-%s.ppm",v[2],v[a]);FILE*g2=fopen(nme,"wb");fprintf(g2,"P6\n%d %d\n255\n",W/S,H/S);for(int y=0;y<H/S;y++)for(int x=0;x<W/S;x++){double r=0,gg=0,b=0;for(int j=0;j<S;j++)for(int i=0;i<S;i++){int o=(y*S+j)*W+x*S+i;double q2=col[o];r+=q2*(tint[o]==1?.82:1);gg+=q2*(tint[o]==1?.86:.98);b+=q2*(tint[o]==1?.76:.94);}uint8_t u[3]={(uint8_t)min(255.0,r*255/S/S),(uint8_t)min(255.0,gg*255/S/S),(uint8_t)min(255.0,b*255/S/S)};fwrite(u,1,3,g2);}fclose(g2);}}
