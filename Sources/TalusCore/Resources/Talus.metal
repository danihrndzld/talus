#include <metal_stdlib>
using namespace metal;
// Buffer layouts are written by GPUScene.swift; every record is an array of float4 so both sides agree on alignment.

#define NOINLINE __attribute__((noinline)) // keeps first-launch pipeline compilation short
struct U {                       // uniforms
    float4 camPos, camX, camY, camZ;          // camZ.w = tan(fov/2) or ortho half height
    uint4 size;                                // w,h,sample,projection(0 persp,1 ortho,2 pano)
    uint4 flags;                               // mode, bits, maxDepth, blockSize
    uint4 counts;                              // items, planes, lights, bvhRoot(unused)
    float4 sunDir, sunCol, moonDir;            // sunDir.w=sun enabled, sunCol.w=sun glow, moonDir.w=phase
    float4 skyCol, horizCol, haloCol, ambient; // skyCol.w=mode, horizCol.w=domeBlend, haloCol.w=halo, ambient.w=shadow
    float4 fog, fogCol, haze, hazeCol;         // amount,height,sunBlend,thickness | haze: amount,height,sunBlend,_
    float4 persp;                              // colour perspective rgb, distance unit
    float4 cloudA, cloudB, cloudColC, cloudColS; // cover,height,freq,amp | cumulus on, stratus on, turbulence, time
    float4 fx;                                 // rainbow, rainbow radius, stars, comets
    float4 fx2;                                // ring intensity, ring radius, secondary, horizon illusion
    float4 moon;                               // softness, earthshine, size, volumetric world density
    int4 cloudTex;                             // cumulus tex, stratus tex, -, link clouds to view
    float4 world;                              // top altitude, bottom altitude, time, seed
};
enum { F_AA=1, F_NOTEX=2, F_FAST=4, F_GAMMA=8, F_DITHER=16, F_SHADOWS=32, F_NOATMO=64 };
enum { K_SPHERE=0, K_TORUS, K_CYL, K_CUBE, K_PYRAMID, K_CONE, K_DISC, K_SQUARE, K_TERRAIN, K_MESH, K_PLANE, K_SLAB };
enum { O_NEG=1, O_SEL=2, O_SOLID=4, O_LATTICE=8, O_CLIP=16, O_SMOOTH=32, O_FLATTEX=64 };

struct Node { float4 lo, hi; };  // lo.w = left child or first item, hi.w = count (0 for inner)
struct S {                       // every buffer the tracer needs
    constant U& u;
    device const float4* obj; device const float4* mat; device const float4* tex; device const float4* light;
    device const uint4* item; device const Node* top; device const Node* bvh; device const float4* vert;
    device const uint4* tri; device const float* height; device const uint* plane;
    texture2d_array<float> pics;
};
struct Hit { float t; float3 n; float3 g; float2 uv; uint obj; uint matObj; bool front; };
constexpr constant int OBJ=10, MAT=30, TEXS=41, COMP=13, LIGHT=9;
constexpr constant float FAR=1e9;

static uint hash(uint x){ x^=x>>16; x*=0x7feb352du; x^=x>>15; x*=0x846ca68bu; return x^(x>>16); }
static float h3(int3 p, uint s=0u){ return hash(uint(p.x)*73856093u ^ hash(uint(p.y)*19349663u ^ hash(uint(p.z)*83492791u+s)))*(1.0/4294967296.0); }
static float3 h33(int3 p){ return float3(h3(p,1),h3(p,2),h3(p,3)); }

// ---------- noise basis, all in 0...1 ----------
static float vnoise(float3 p, int smooth_){
    int3 i=int3(floor(p)); float3 f=p-floor(p); if(smooth_) f=f*f*f*(f*(f*6-15)+10);
    return mix(mix(mix(h3(i),h3(i+int3(1,0,0)),f.x),mix(h3(i+int3(0,1,0)),h3(i+int3(1,1,0)),f.x),f.y),
               mix(mix(h3(i+int3(0,0,1)),h3(i+int3(1,0,1)),f.x),mix(h3(i+int3(0,1,1)),h3(i+int3(1,1,1)),f.x),f.y),f.z);
}
static float gnoise(float3 p){
    int3 i=int3(floor(p)); float3 f=p-floor(p); float3 w=f*f*f*(f*(f*6-15)+10); float r[8];
    for(int k=0;k<8;k++){ int3 c=int3(k&1,(k>>1)&1,k>>2); r[k]=dot(h33(i+c)*2-1, f-float3(c)); }
    return saturate(0.5+0.75*mix(mix(mix(r[0],r[1],w.x),mix(r[2],r[3],w.x),w.y),mix(mix(r[4],r[5],w.x),mix(r[6],r[7],w.x),w.y),w.z));
}
static float3 cells(float3 p, int metric){ // F1, F2, id
    int3 i=int3(floor(p)); float3 f=p-floor(p); float a=9,b=9,id=0;
    for(int z=-1;z<=1;z++)for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        int3 c=int3(x,y,z); float3 d=float3(c)+h33(i+c)-f; float3 q=abs(d);
        float r= metric==0? length(d) : metric==1? (q.x+q.y+q.z)*0.7 : max3(q.x,q.y,q.z)*1.2;
        if(r<a){ b=a; a=r; id=h3(i+c,9);} else if(r<b) b=r; }
    return float3(a,b,id);
}
static float triw(float x){ return abs(fract(x)*2-1); }
NOINLINE static float basis(uint type, float3 p){
    float3 f=fract(p); 
    switch(type){
    case 0: return vnoise(p,1);
    case 1: return gnoise(p);
    case 2: return vnoise(p,0);
    case 3: return h3(int3(floor(p)));
    case 4: return 1-abs(gnoise(p)*2-1);
    case 5: return saturate(cells(p,0).x);
    case 6: return saturate(cells(p,0).y*0.8);
    case 7: { float3 c=cells(p,0); return saturate((c.y-c.x)*1.6); }
    case 8: return saturate(cells(p,1).x);
    case 9: return saturate(cells(p,2).x);
    case 10: return cells(p,0).z;
    case 11: return 0.5+0.5*sin(p.x*M_PI_F*2);
    case 12: return triw(p.x);
    case 13: return f.x<0.5?0.0:1.0;
    case 14: return f.x;
    case 15: return 0.5+0.5*sin(p.x*2*M_PI_F)*cos(p.y*2*M_PI_F)*cos(p.z*2*M_PI_F);
    case 16: { int3 i=int3(floor(p)); return float((i.x+i.y+i.z)&1); }
    case 17: { float2 q=p.xy; q.x+=0.5*fmod(floor(q.y)+1000,2.0); float2 e=abs(fract(q)-0.5); return smoothstep(0.5,0.46,max(e.x,e.y)); }
    case 18: return smoothstep(0.42,0.32,length(f-0.5));
    case 19: { float3 c=abs(f-0.5); return smoothstep(0.42,0.48,max3(c.x,c.y,c.z)); }
    case 20: return fract(length(p.xz));
    case 21: return 0.5+0.5*sin(length(p)*2*M_PI_F);
    case 22: { float a=atan2(p.z,p.x)/(2*M_PI_F); return fract(a*3+length(p.xz)); }
    case 23: { float2 r=float2(1,1.7320508), h=r*0.5; float2 a=fract(p.xz/r)*r-h, b=fract((p.xz-h)/r)*r-h; float2 g=dot(a,a)<dot(b,b)?a:b; g=abs(g); return saturate(1-2*max(dot(g,normalize(r)),g.x)); }
    case 24: { float n=gnoise(p); return smoothstep(0.02,0.09,abs(n-0.5)); }
    case 25: { float s=0; for(int k=0;k<4;k++){ float a=k*2.399; s+=sin(dot(p,float3(cos(a),0.3*k,sin(a)))*2*M_PI_F);} return 0.5+0.125*s; }
    default: { int3 i=int3(floor(p*float3(1,2,1))); float a=h3(i); float3 q=fract(p*float3(1,2,1)); return a>0.5? q.x : (a>0.25? q.y : a); }
    }
}
static float3 rot3(float3 p){ return float3(0.36*p.x+0.48*p.y-0.8*p.z, -0.8*p.x+0.6*p.y, 0.48*p.x+0.64*p.y+0.6*p.z); }
NOINLINE static float octaves(uint type, float3 p, uint oct, uint mode){
    float s=0,a=1,w=0, r=basis(type,p); if(oct<=1) return r;
    if(mode==4||mode==9||mode==11){ for(uint i=1;i<oct;i++){ p=(mode==9?float3(-p.z,p.y,p.x):p)*2+1.7*i; float b=basis(type,p); if(mode==11) b=basis(type,p+r); r=max(r,b*(1-0.12*i)); } return r; }
    if(mode==6||mode==8){ for(uint i=1;i<oct;i++){ p=(mode==8?float3(-p.z,p.y,p.x):p)*2+1.7*i; r=min(r,basis(type,p)+0.1*i);} return r; }
    if(mode==7){ for(uint i=1;i<oct;i++){ p=p*2+1.7*i; r*=mix(1.0,basis(type,p)*1.6,0.7);} return saturate(r); }
    float prev=r;
    for(uint i=0;i<oct;i++){
        float b= i==0? r : basis(type, mode==10? p+prev*0.7 : p); float k=a;
        if(mode==1) k=a*(0.35+1.1*prev); else if(mode==2) k=a*(0.15+1.7*prev*prev); else if(mode==3) k=a*clamp(prev*2,0.0,1.3);
        if(mode==12) s=abs(s-b*a); else { s+=b*k; w+=k; }
        prev=b; a*=0.5; p= mode==5? rot3(p)*2+1.7 : p*2+1.7;
    }
    return saturate(mode==12? s : s/max(w,1e-4));
}

// ---------- layered textures ----------
struct TexCtx { float3 n; float alt; };
struct TexOut { float3 col; float a; float bump; };
static float3 hsv(float3 c){ float3 p=abs(fract(c.xxx+float3(1,2.0/3,1.0/3))*6-3); return c.z*mix(float3(1),saturate(p-1),c.y); }
static float3 rows(device const float4* m, float3 p){ return float3(dot(m[0],float4(p,1)),dot(m[1],float4(p,1)),dot(m[2],float4(p,1))); }
static float filt(uint f, float x, float a, float b, float c, TexCtx k){
    float slope=1-saturate(k.n.y);
    switch(f){
    case 1: { float l=max(c,1.0); return floor((a*x+b)*l+0.5)/l; }
    case 2: return fract(a*x+b);
    case 3: return 0.5*sin(a*x*2*M_PI_F)+0.5+b;
    case 4: return abs(a*x+b);
    case 5: return pow(max(x,0.0),max(abs(a),0.01))*(a<0?-1:1)+b;
    case 6: { float q=a*(x+b); return exp(-q*q); }
    case 7: return a*x+b;
    case 8: return x*b+a*(k.alt-slope);
    case 9: return x*(a*slope+b);
    case 10: return x*(a*k.alt+b);
    case 11: return x*(a*(0.5+0.5*k.n.x)+b);
    case 12: return smoothstep(0.0,1.0,saturate(a*x+b));
    case 13: return smoothstep(0.0,0.15, k.alt+b+a*(x-0.5)*0.5-c*slope);
    default: return x;
    }
}
static TexOut comp(device const float4* c, float3 p, TexCtx k, thread float& v, thread uint& outMask){
    uint4 i0=as_type<uint4>(c[0]); uint4 i4=as_type<uint4>(c[4]);
    float amp=c[4].w; 
    if(amp!=0){ float3 q=rows(c+5,p); float3 d=float3(octaves(i4.x,q,i4.y,i4.z),octaves(i4.x,q+17.3,i4.y,i4.z),octaves(i4.x,q+41.9,i4.y,i4.z))-0.5; p+=d*amp; }
    float x=octaves(i0.x,rows(c+1,p),i0.y,i0.z);
    v=saturate(filt(as_type<uint>(c[8].x),x,c[8].y,c[8].z,c[8].w,k));
    uint4 m=as_type<uint4>(c[12]); outMask=m.y; TexOut o; float3 c0=c[9].xyz,c1=c[10].xyz,c2=c[11].xyz;
    switch(m.x){
    case 0: o.col= v<0.5? mix(c0,c1,v*2) : mix(c1,c2,v*2-1); break;
    case 1: o.col= v<0.333? c0 : v<0.666? c1 : c2; break;
    case 2: o.col= mix(c0,c2,smoothstep(0.3,0.7,v)); break;
    case 3: o.col= hsv(float3(v,0.75,0.9)); break;
    case 4: { float w=saturate(v+0.25*(gnoise(p*9)-0.5)); o.col= w<0.5? mix(c0,c1,w*2) : mix(c1,c2,w*2-1); break; }
    default: { float w=triw(v*3); o.col=mix(mix(c0,c1,w),c2,v*v); } }
    o.a=v; o.bump=v*c[12].z; return o;
}
static float3 mix3(uint mode, float3 a, float3 b, float w){
    switch(mode){ case 2: return (a+b)*0.5; case 3: return a*b; case 4: return max(a,b); case 6: return min(a,b);
    case 5: { float3 h=saturate(0.5+0.5*(a-b)/0.25); return mix(b,a,h)+0.25*h*(1-h);} case 7: { float3 h=saturate(0.5+0.5*(b-a)/0.25); return mix(b,a,h)-0.25*h*(1-h);} 
    case 8: return a+b; case 9: return max(a-b,0.0); case 18: return abs(a-b); default: return mix(a,b,w);} }
NOINLINE static TexOut evalTex(S s, int ti, float3 p, float2 uv, TexCtx k, float3 dpdu){
    device const float4* t=s.tex+ti*TEXS; uint4 h=as_type<uint4>(t[0]); TexOut o;
    if(h.w==1){ // picture
        constexpr sampler sm(filter::linear,address::repeat); float4 q=s.pics.sample(sm,float2(uv.x,1-uv.y),uint(t[1].x),level(0));
        if(t[1].y>0) q.a=1-q.a; o.col=q.rgb; o.a=q.a; o.bump=dot(q.rgb,float3(0.3,0.6,0.1)); return o; }
    float v0,v1; uint m0,m1; o=comp(t+2,p,k,v0,m0); if(!(m0&1)) o.col=float3(0.5); if(!(m0&2)) o.a=1; if(!(m0&4)) o.bump=0;
    for(uint i=1;i<h.x;i++){
        TexOut b=comp(t+2+i*COMP,p,k,v1,m1); uint mode= i==1? h.y : h.z; float w=0.5, slope=1-saturate(k.n.y);
        if(mode==10) w=v0; else if(mode==11) w=v1; else if(mode==12) w=smoothstep(0.1,0.8,slope); else if(mode==13) w=smoothstep(0.35,0.5,slope);
        else if(mode==14) w=k.alt; else if(mode==15) w=0.5+0.5*k.n.x; else if(mode==16) w=h3(int3(floor(p*40))); else if(mode==17) w=smoothstep(0.35,0.65,gnoise(p*3));
        if(mode==0){ if(!(m0&1)&&(m1&1)) o.col=b.col; if(!(m0&2)&&(m1&2)) o.a=b.a; if(!(m0&4)&&(m1&4)) o.bump=b.bump; }
        else if(mode==1){ if(m1&1) o.col=mix(o.col,b.col,saturate(v1*1.5)); if(m1&2) o.a=max(o.a,b.a); if(m1&4) o.bump+=b.bump; }
        else { if((m0&1)&&(m1&1)) o.col=saturate(mix3(mode,o.col,b.col,w)); else if(m1&1) o.col=b.col;
               if((m0&2)&&(m1&2)) o.a=saturate(mix3(mode,float3(o.a),float3(b.a),w).x); else if(m1&2) o.a=b.a;
               if((m0&4)&&(m1&4)) o.bump=mix3(mode,float3(o.bump),float3(b.bump),w).x; else if(m1&4) o.bump=b.bump; }
        m0|=m1; v0=mix(v0,v1,0.5);
    }
    return o;
}

// ---------- intersection, local space, unit box -0.5...0.5 ----------
static bool box(float3 o, float3 inv, float3 lo, float3 hi, float tmin, float tmax, thread float& tn){
    float3 a=(lo-o)*inv,b=(hi-o)*inv; float3 mn=min(a,b),mx=max(a,b); tn=max(max3(mn.x,mn.y,mn.z),tmin); return tn<=min(min3(mx.x,mx.y,mx.z),tmax); }
static float3 safeInv(float3 d){ return 1/select(d,float3(1e-20),abs(d)<1e-20); }
static bool convex(float3 o, float3 d, constant float4* pl, int n, float tmin, float tmax, thread Hit& h){
    float t0=-FAR,t1=FAR; float3 n0=0,n1=0; for(int i=0;i<n;i++){ float dn=dot(pl[i].xyz,d), q=pl[i].w-dot(pl[i].xyz,o);
        if(abs(dn)<1e-12){ if(q<0) return false; continue; } float t=q/dn; if(dn<0){ if(t>t0){t0=t;n0=pl[i].xyz;} } else if(t<t1){t1=t;n1=pl[i].xyz;} }
    if(t0>t1) return false; if(t0>tmin&&t0<tmax){h.t=t0;h.n=n0;return true;} if(t1>tmin&&t1<tmax){h.t=t1;h.n=n1;return true;} return false; }
constant float4 CUBE[6]={float4(1,0,0,.5),float4(-1,0,0,.5),float4(0,1,0,.5),float4(0,-1,0,.5),float4(0,0,1,.5),float4(0,0,-1,.5)};
constant float4 PYR[5]={float4(0,-1,0,.5),float4(.894427,.447214,0,.223607),float4(-.894427,.447214,0,.223607),float4(0,.447214,.894427,.223607),float4(0,.447214,-.894427,.223607)};
static bool quadr(float a, float b, float c, thread float& x, thread float& y){ float D=b*b-a*c; if(D<0||a==0) return false; float s=sqrt(D); float q=-(b+(b<0?-s:s)); x=q/a; y= q!=0? c/q : x; if(x>y){float z=x;x=y;y=z;} return true; }
static float torusD(float3 p, float R, float r){ return length(float2(length(p.xz)-R,p.y))-r; }

NOINLINE static bool terrainHit(S s, device const float4* ob, float3 o, float3 d, float tmin, float tmax, thread Hit& h){
    uint4 q=as_type<uint4>(ob[6]); uint base=q.z, fl=q.w; float4 pr=ob[7]; int N=int(pr.w); float3 inv=safeInv(d); float tn; bool lat=fl&O_LATTICE;
    if(!box(o,inv,float3(-.5),float3(.5),tmin,tmax,tn)) return false;
    float best=tmax; bool found=false; float cell=1.0/(N-1); int L=int(ceil(log2(float(N-1))));
    // level offsets: heights N*N, then min/max pyramid levels 1...L as float pairs
    uint off[14]; uint o2=base+N*N; for(int l=1;l<=L;l++){ off[l]=o2; int w=((N-2)>>l)+1; o2+=w*w*2; }
    for(int side=0; side<(lat?2:1); side++){
        float sy= lat? 0.5 : 1.0, oy= lat? 0 : -0.5; if(side==1) sy=-0.5;
        int st[48]; int sp=0; st[sp++]=L<<26;
        while(sp>0){ int c=st[--sp]; int l=c>>26, x=c&8191, y=(c>>13)&8191; int span=1<<l; float a0,a1; int w=((N-2)>>l)+1;
            if(x>=w||y>=w) continue;
            if(l>0){ uint k=off[l]+(y*w+x)*2; a0=s.height[k]; a1=s.height[k+1]; }
            else { uint k=base+y*N+x; float4 z=float4(s.height[k],s.height[k+1],s.height[k+N],s.height[k+N+1]); a0=min(min(z.x,z.y),min(z.z,z.w)); a1=max(max(z.x,z.y),max(z.z,z.w)); }
            float ya=a0*sy+oy, yb=a1*sy+oy; 
            float3 lo=float3(x*span*cell-.5,min(ya,yb)-1e-6,y*span*cell-.5), hi=float3(min((x+1)*span*cell,1.0)-.5,max(ya,yb)+1e-6,min((y+1)*span*cell,1.0)-.5);
            if(!box(o,inv,lo,hi,tmin,best,tn)) continue;
            if(l>0){ int fx=d.x>0?1:0, fz=d.z>0?1:0; int b=(l-1)<<26; // push far children first
                st[sp++]=b|((y*2+fz)<<13)|(x*2+fx); 
                if(abs(d.x)>abs(d.z)){ st[sp++]=b|((y*2+1-fz)<<13)|(x*2+fx); st[sp++]=b|((y*2+fz)<<13)|(x*2+1-fx);} else { st[sp++]=b|((y*2+fz)<<13)|(x*2+1-fx); st[sp++]=b|((y*2+1-fz)<<13)|(x*2+fx);} 
                st[sp++]=b|((y*2+1-fz)<<13)|(x*2+1-fx);
            } else { uint k=base+y*N+x; float3 A=float3(lo.x,s.height[k]*sy+oy,lo.z),B=float3(hi.x,s.height[k+1]*sy+oy,lo.z),C=float3(lo.x,s.height[k+N]*sy+oy,hi.z),D=float3(hi.x,s.height[k+N+1]*sy+oy,hi.z);
                for(int tr=0;tr<2;tr++){ float3 v0=tr?D:A,v1=tr?C:B,v2=tr?B:C; float3 e1=v1-v0,e2=v2-v0,pv=cross(d,e2); float det=dot(e1,pv); if(det==0) continue; float id=1/det; float3 tv=o-v0; float u=dot(tv,pv)*id; if(u<0||u>1) continue; float3 qv=cross(tv,e1); float v=dot(d,qv)*id; if(v<0||u+v>1) continue; float t=dot(e2,qv)*id;
                    if(t<=tmin||t>=best) continue; float3 P=o+t*d; float hh=(P.y-oy)/sy; if((fl&O_CLIP)&&(hh<pr.y||hh>pr.z)) continue;
                    best=t; found=true; h.t=t; h.g=normalize(cross(v2-v0,v1-v0)); if((h.g.y<0)!=(side==1)) h.g=-h.g; h.n=h.g;
                    if(fl&O_SMOOTH){ float2 g=clamp((P.xz+.5)*(N-1),0.0,float(N-1)-1e-3); int2 i=int2(g); float2 f=g-float2(i); float2 gr=0; for(int c2=0;c2<4;c2++){ int2 j=i+int2(c2&1,c2>>1); int2 m=max(j-1,0),M=min(j+1,N-1); float2 e=float2((s.height[base+j.y*N+M.x]-s.height[base+j.y*N+m.x])/((M.x-m.x)*cell),(s.height[base+M.y*N+j.x]-s.height[base+m.y*N+j.x])/((M.y-m.y)*cell)); gr+=e*((c2&1)?f.x:1-f.x)*((c2>>1)?f.y:1-f.y);} h.n=normalize(float3(-gr.x*abs(sy),1,-gr.y*abs(sy))); if(side==1) h.n.y=-h.n.y; }
                    h.uv=P.xz+.5; } } } }
    if((fl&O_SOLID)&&!lat){ // floor and skirts close the volume so booleans and glass work
        float t=(-.5-o.y)*inv.y; float3 P=o+t*d; if(t>tmin&&t<best&&all(abs(P.xz)<=.5)){best=t;found=true;h.t=t;h.n=h.g=float3(0,-1,0);h.uv=P.xz+.5;}
        for(int ax=0;ax<4;ax++){ int c=ax&1?2:0; float sgn=ax&2?1:-1; float tt=(sgn*.5-o[c])*inv[c]; float3 Q=o+tt*d; float w=Q[2-c]+.5; if(tt<=tmin||tt>=best||w<0||w>1||Q.y<-.5) continue; float g=w*(N-1); int i=min(int(g),N-2); int e=sgn>0?N-1:0; uint k0= c==0? base+i*N+e : base+e*N+i, k1= c==0? k0+N : k0+1; if(Q.y>mix(s.height[k0],s.height[k1],g-i)-.5) continue; best=tt;found=true;h.t=tt;float3 n=0;n[c]=sgn;h.n=h.g=n;h.uv=float2(w,Q.y+.5); } }
    return found;
}
NOINLINE static bool meshHit(S s, uint root, uint fl, float3 o, float3 d, float tmin, float tmax, thread Hit& h){
    float3 inv=safeInv(d); int st[48],sp=0; st[sp++]=root; bool f=false; float best=tmax,tn;
    while(sp>0){ Node n=s.bvh[st[--sp]]; if(!box(o,inv,n.lo.xyz,n.hi.xyz,tmin,best,tn)) continue; uint l=as_type<uint>(n.lo.w),c=as_type<uint>(n.hi.w);
        if(c==0){ Node a=s.bvh[l],b=s.bvh[l+1]; float ta,tb; bool ha=box(o,inv,a.lo.xyz,a.hi.xyz,tmin,best,ta),hb=box(o,inv,b.lo.xyz,b.hi.xyz,tmin,best,tb); if(ha&&hb){ bool ord=ta<tb; st[sp++]=ord?l+1:l; st[sp++]=ord?l:l+1; } else if(ha) st[sp++]=l; else if(hb) st[sp++]=l+1; continue; }
        for(uint i=l;i<l+c;i++){ uint4 T=s.tri[i]; float3 v0=s.vert[T.x*2].xyz,e1=s.vert[T.y*2].xyz-v0,e2=s.vert[T.z*2].xyz-v0,pv=cross(d,e2); float det=dot(e1,pv); if(det==0) continue; float id=1/det; float3 tv=o-v0; float u=dot(tv,pv)*id; if(u<0||u>1) continue; float3 qv=cross(tv,e1); float v=dot(d,qv)*id; if(v<0||u+v>1) continue; float t=dot(e2,qv)*id; if(t<=tmin||t>=best) continue;
            best=t; f=true; h.t=t; h.g=normalize(cross(e1,e2)); float w=1-u-v; float4 a=s.vert[T.x*2+1],b=s.vert[T.y*2+1],c2=s.vert[T.z*2+1]; float3 sn=a.xyz*w+b.xyz*u+c2.xyz*v; h.n=(fl&O_SMOOTH)&&dot(sn,sn)>1e-6?normalize(sn):h.g; if(dot(h.n,h.g)<0) h.n=-h.n; h.uv=float2(s.vert[T.x*2].w*w+s.vert[T.y*2].w*u+s.vert[T.z*2].w*v, a.w*w+b.w*u+c2.w*v); } }
    return f;
}
NOINLINE static bool hitObj(S s, uint oi, float3 ro, float3 rd, float tmin, float tmax, thread Hit& h){
    device const float4* ob=s.obj+oi*OBJ; float3 o=rows(ob,ro), d=float3(dot(ob[0].xyz,rd),dot(ob[1].xyz,rd),dot(ob[2].xyz,rd)); uint4 q=as_type<uint4>(ob[6]);
    bool ok=false; h.uv=0; float a,b; 
    switch(q.x){
    case K_SPHERE: if(quadr(dot(d,d),dot(o,d),dot(o,o)-.25,a,b)){ h.t=a>tmin?a:b; ok=h.t>tmin&&h.t<tmax; h.n=normalize(o+h.t*d);} break;
    case K_CYL: { float t0=-FAR,t1=FAR; float3 n0=0,n1=0; float A=dot(d.xz,d.xz),C=dot(o.xz,o.xz)-.25; if(A>1e-14){ if(!quadr(A,dot(o.xz,d.xz),C,a,b)) break; t0=a;t1=b; n0=float3(o.x+a*d.x,0,o.z+a*d.z); n1=float3(o.x+b*d.x,0,o.z+b*d.z);} else if(C>0) break;
        if(d.y!=0){ float y0=(-.5-o.y)/d.y,y1=(.5-o.y)/d.y; float3 m0=float3(0,-1,0),m1=float3(0,1,0); if(y0>y1){float z=y0;y0=y1;y1=z;m0=-m0;m1=-m1;} if(y0>t0){t0=y0;n0=m0;} if(y1<t1){t1=y1;n1=m1;} } else if(abs(o.y)>.5) break;
        if(t0>t1) break; h.t=t0>tmin?t0:t1; h.n=normalize(t0>tmin?n0:n1); ok=h.t>tmin&&h.t<tmax; break; }
    case K_CONE: { float yo=.5-o.y; float A=dot(d.xz,d.xz)-.25*d.y*d.y,B=dot(o.xz,d.xz)+.25*yo*d.y,C=dot(o.xz,o.xz)-.25*yo*yo; float best=tmax; float r[2]; if(quadr(A,B,C,r[0],r[1])) for(int i=0;i<2;i++){ float3 P=o+r[i]*d; if(r[i]>tmin&&r[i]<best&&P.y>=-.5&&P.y<=.5){best=r[i];ok=true;h.t=best;h.n=normalize(float3(P.x,.25*(.5-P.y),P.z));} }
        float t=(-.5-o.y)/d.y; float3 P=o+t*d; if(t>tmin&&t<best&&dot(P.xz,P.xz)<=.25){ok=true;h.t=t;h.n=float3(0,-1,0);} break; }
    case K_CUBE: ok=convex(o,d,CUBE,6,tmin,tmax,h); break;
    case K_PYRAMID: ok=convex(o,d,PYR,5,tmin,tmax,h); break;
    case K_TORUS: { float r=ob[7].x*.5,R=.5-r; float tn; float3 e=float3(.5,r,.5); if(!box(o,safeInv(d),-e,e,tmin,tmax,tn)) break; float L=length(d); float t=tn+ (tn==tmin?2e-4/L:0); float s0=sign(torusD(o+t*d,R,r)); 
        for(int i=0;i<160&&t<tmax;i++){ float3 P=o+t*d; if(any(abs(P)>e+.01)) break; float D=torusD(P,R,r)*s0; if(D<1e-5){ ok=true; h.t=t; float2 c=normalize(P.xz)*R; h.n=normalize(P-float3(c.x,0,c.y)); break;} t+=max(D,4e-6)/L; } break; }
    case K_DISC: case K_SQUARE: { float t=-o.y/d.y; float3 P=o+t*d; if(t>tmin&&t<tmax&&(q.x==K_DISC?dot(P.xz,P.xz)<=.25:all(abs(P.xz)<=.5))){ok=true;h.t=t;h.n=float3(0,1,0);} break; }
    case K_TERRAIN: ok=terrainHit(s,ob,o,d,tmin,tmax,h); break;
    case K_MESH: ok=meshHit(s,q.z,q.w,o,d,tmin,tmax,h); break;
    case K_PLANE: { float t=-o.y/d.y; if(t>tmin&&t<tmax){ok=true;h.t=t;h.n=float3(0,1,0);} break; }
    case K_SLAB: { if(d.y==0) break; float y0=(-.5-o.y)/d.y,y1=(.5-o.y)/d.y; float lo=min(y0,y1),hi=max(y0,y1); h.t=lo>tmin?lo:hi; ok=h.t>tmin&&h.t<tmax; float up=(h.t==y1)?1:-1; h.n=float3(0,up,0); break; }
    }
    if(!ok) return false;
    if(q.x!=K_TERRAIN&&q.x!=K_MESH){ h.g=h.n; float3 P=o+h.t*d; float3 m=abs(h.n);
        if(q.x==K_SPHERE||q.x==K_TORUS) h.uv=float2(atan2(P.z,P.x)/(2*M_PI_F)+.5,q.x==K_SPHERE?asin(clamp(P.y*2,-1.0,1.0))/M_PI_F+.5:atan2(h.n.y,1-2*length(P.xz)*.5)/(2*M_PI_F)+.5);
        else if((q.x==K_CYL||q.x==K_CONE)&&m.y<.9) h.uv=float2(atan2(P.z,P.x)/(2*M_PI_F)+.5,P.y+.5);
        else h.uv= m.y>=max(m.x,m.z)? P.xz+.5 : m.x>m.z? float2(P.z+.5,P.y+.5) : float2(P.x+.5,P.y+.5); }
    h.front=dot(h.g,d)<0; // geometric side in local space, valid under any affine transform
    h.n=normalize(ob[0].xyz*h.n.x+ob[1].xyz*h.n.y+ob[2].xyz*h.n.z); h.g=normalize(ob[0].xyz*h.g.x+ob[1].xyz*h.g.y+ob[2].xyz*h.g.z);
    h.obj=oi; h.matObj=oi; return true;
}
// Boolean groups: walk surface crossings, tracking which solids contain the ray. Entries are in post-order: (object|~0, slot, op, parentSlot).
NOINLINE static bool csg(S s, uint first, uint n, float3 o, float3 d, float tmin, float tmax, thread Hit& h){
    float next[24]; bool in[24]; Hit hh; n=min(n,24u);
    for(uint i=0;i<n;i++){ uint4 e=s.item[first+i]; in[i]=false; next[i]=FAR; if(e.x!=~0u&&hitObj(s,e.x,o,d,tmin,FAR,hh)){ next[i]=hh.t; in[i]=!hh.front; } }
    bool was=false;
    for(int step=-1;step<96;step++){
        uint k=0; float t=FAR;
        if(step>=0){ for(uint i=0;i<n;i++) if(next[i]<t){t=next[i];k=i;} if(t>=tmax) return false;
            if(!hitObj(s,s.item[first+k].x,o,d,t-max(1e-5,t*2e-6),FAR,hh)){ next[k]=FAR; in[k]=false; } else { in[k]=hh.front; Hit h2; next[k]=hitObj(s,s.item[first+k].x,o,d,hh.t+max(2e-5,hh.t*4e-6),FAR,h2)?h2.t:FAR; } }
        uint pos=0,neg=0; // one bit per group slot
        for(uint i=0;i<n;i++){ uint4 e=s.item[first+i]; uint b=1u<<e.w; bool v= e.x!=~0u? in[i] : ((pos>>e.y)&1)&&!((neg>>e.y)&1);
            if(e.z==3){ if(!v) neg|=b; } else if(v){ if(e.z==2) neg|=b; else pos|=b; } } // missing an intersect solid removes the point
        bool now=(pos&1)&&!(neg&1);
        if(step<0){ was=now; continue; }
        if(now!=was){ h=hh; h.front=now; uint4 e=s.item[first+k]; if(e.z==2){ h.n=-h.n; h.g=-h.g; } h.obj=hh.obj; h.matObj=e.z==2? as_type<uint>(s.obj[e.x*OBJ+8].w) : e.x; return true; }
    }
    return false;
}
NOINLINE static bool closest(S s, float3 o, float3 d, float tmin, float tmax, thread Hit& h){
    bool f=false; h.t=tmax; Hit q;
    for(uint i=0;i<s.u.counts.y;i++) if(hitObj(s,s.plane[i],o,d,tmin,h.t,q)){h=q;f=true;}
    if(s.u.counts.x==0) return f; float3 inv=safeInv(d); int st[40],sp=0; st[sp++]=0; float tn;
    while(sp>0){ Node n=s.top[st[--sp]]; if(!box(o,inv,n.lo.xyz,n.hi.xyz,tmin,h.t,tn)) continue; uint l=as_type<uint>(n.lo.w),c=as_type<uint>(n.hi.w);
        if(c==0){ Node a=s.top[l],b=s.top[l+1]; float ta,tb; bool ha=box(o,inv,a.lo.xyz,a.hi.xyz,tmin,h.t,ta),hb=box(o,inv,b.lo.xyz,b.hi.xyz,tmin,h.t,tb); if(ha&&hb){ bool ord=ta<tb; st[sp++]=ord?l+1:l; st[sp++]=ord?l:l+1;} else if(ha) st[sp++]=l; else if(hb) st[sp++]=l+1; continue; }
        for(uint i=l;i<l+c;i++){ uint4 it=s.item[i]; bool r= it.y==0? hitObj(s,it.x,o,d,tmin,h.t,q) : csg(s,it.x,it.y,o,d,tmin,h.t,q); if(r&&q.t<h.t){h=q;f=true;} } }
    return f;
}

// ---------- materials ----------
struct Mat { float diff,amb,spec,metal,bump,trans,refl,ior,dens,edge,fuzzy,quality; float3 dc,ac,sc,hc,tc,vc; uint mode,mods; bool vol; float3 n; };
enum { M_ADD=1, M_BLUR=2, M_RECV=4, M_CAST=8, M_SELF=16, M_VALT=32, M_VDIST=64 };
static float3 mapP(uint m, float3 pl, float3 pw, float3 n, float2 uv, float3 sc, float3 r, thread float2& o){
    float3 p=pl; o=uv; switch(m){
    case 1: p=pw*0.05; o=p.xz; break;                                       // world space
    case 2: p=float3(uv,0); break;                                          // parametric
    case 3: o=uv*sc.xz*0.05; p=float3(o,0); break;                           // parametric scaled
    case 4: { float3 q=normalize(pl+1e-6); o=float2(atan2(q.z,q.x)/(2*M_PI_F)+.5,asin(q.y)/M_PI_F+.5); p=float3(o,0); break; }
    case 5: o=float2(atan2(pl.z,pl.x)/(2*M_PI_F)+.5,pl.y+.5); p=float3(o,0); break;
    case 6: o=pw.xz*0.05; p=float3(o.x,0,o.y); break;                         // world top
    case 7: o=pl.xz+.5; p=float3(o.x,0,o.y); break;                           // object top
    case 8: o=pl.xy+.5; p=float3(o,0); break;                                // object front
    case 9: o=float2(atan2(r.z,r.x)/(2*M_PI_F)+.5,asin(clamp(r.y,-1.0,1.0))/M_PI_F+.5); p=r; break; // reflection map
    case 10: { float3 q=pl*4; int3 i=int3(floor(q)); float a=h3(i)*6.283; float2 f=fract(q.xy+q.zz)-.5; o=float2(f.x*cos(a)-f.y*sin(a),f.x*sin(a)+f.y*cos(a))+.5; p=float3(o,h3(i,3)); break; }
    } return p; }
struct Slots { TexOut o[4]; };
NOINLINE static Slots evalSlots(S s, device const float4* m, uint used, float3 pl, float3 pw, float3 n, float2 uv, float3 sc, float3 r){
    int4 ti=as_type<int4>(m[13]); Slots q; TexCtx k; k.n=n; k.alt=saturate((pw.y-s.u.world.y)/max(s.u.world.x-s.u.world.y,1e-3));
    for(int i=0;i<4;i++){ q.o[i].col=0.5;q.o[i].a=1;q.o[i].bump=0; if(!((used>>i)&1)||ti[i]<0) continue; uint4 mm=as_type<uint4>(m[14+i]); float2 t; float3 p=mapP(mm.x,pl,pw,n,uv,sc,r,t); 
        p=rows(m+18+i*3,p); t=rows(m+18+i*3,float3(t-0.5*(mm.y&4?1:0),0)).xy+0.5*(mm.y&4?1:0); if(mm.y&1) t=1-abs(fract(t*.5)*2-1);
        q.o[i]=evalTex(s,ti[i],p,t,k,0); if((mm.y&2)&&any(t!=fract(t))) q.o[i].a=0; if(mm.y&8) q.o[i].col*=q.o[i].a; }
    return q; }
static float4 pick(uint src, thread Slots& q, float alt, float4 base){
    if(src==0) return base; float4 v[4]; for(int i=0;i<4;i++) v[i]=float4(q.o[i].col,q.o[i].a);
    if((src&3)==3) return (src&4)? mix(v[1],v[0],v[2].w) : mix(v[1],v[0],alt);
    return src&1?v[0]:src&2?v[1]:src&4?v[2]:v[3]; }
static float bumpOf(uint src, thread Slots& q, float alt){ if((src&3)==3) return (src&4)?mix(q.o[1].bump,q.o[0].bump,q.o[2].a):mix(q.o[1].bump,q.o[0].bump,alt); return src&1?q.o[0].bump:src&2?q.o[1].bump:src&4?q.o[2].bump:q.o[3].bump; }
NOINLINE static Mat material(S s, uint oi, float3 pw, float3 n, float2 uv, float3 rd, float dist, bool wantBump){
    device const float4* ob=s.obj+oi*OBJ; device const float4* m=s.mat+as_type<uint4>(ob[6]).y*MAT; bool tex=!(s.u.flags.y&F_NOTEX); Mat r;
    uint4 a=as_type<uint4>(m[9]),b=as_type<uint4>(m[10]),c=as_type<uint4>(m[11]),f=as_type<uint4>(m[12]); uint cs[6]; uint used=a.x|a.y|a.z|a.w|b.y|b.z|b.w|c.x; for(int i=0;i<6;i++){cs[i]=uint(m[3+i].w);used|=cs[i];} if(b.x) used|=b.x;
     if(!tex){ a=b=c=0; used=0; for(int i=0;i<6;i++) cs[i]=0; }
    Slots q; float3 pl=rows(ob,pw), sc=float3(length(float3(ob[3].x,ob[4].x,ob[5].x)),length(float3(ob[3].y,ob[4].y,ob[5].y)),length(float3(ob[3].z,ob[4].z,ob[5].z))); 
    if(as_type<uint4>(ob[6]).x>=K_PLANE) pl=pw*0.02; // infinite objects have no useful object space
    float3 rr=reflect(rd,n); float alt=saturate((pw.y-s.u.world.y)/max(s.u.world.x-s.u.world.y,1e-3));
    if(used) q=evalSlots(s,m,used,pl,pw,n,uv,sc,rr);
    #define V(x,src) (src? pick(src,q,alt,0).w : (x))
    r.diff=V(m[0].x,a.x); r.amb=V(m[0].y,a.y); r.spec=V(m[0].z,a.z); r.metal=V(m[0].w,a.w); r.bump=m[1].x; r.trans=V(m[1].y,b.y); r.refl=V(m[1].z,b.z); r.ior=m[1].w; if(b.w) r.ior=1+pick(b.w,q,alt,0).w; 
    r.dens=V(m[2].x,c.x); r.edge=m[2].y; r.fuzzy=m[2].z; r.quality=m[2].w;
    r.dc=pick(cs[0],q,alt,m[3]).xyz; r.ac=pick(cs[1],q,alt,m[4]).xyz; r.sc=pick(cs[2],q,alt,m[5]).xyz; r.hc=pick(cs[3],q,alt,m[6]).xyz; r.tc=pick(cs[4],q,alt,m[7]).xyz; r.vc=pick(cs[5],q,alt,m[8]).xyz;
    #undef V
    r.mode=f.x; r.mods=f.y; r.vol=f.z; r.n=n;
    if(!tex){ r.trans= r.vol?0:min(r.trans,0.0); r.refl=0; r.vol=false; r.mode=0; }
    if(wantBump&&b.x&&r.bump!=0){ float e=max(dist*7e-4,2e-4*length(sc)); float3 t1=normalize(abs(n.y)<.9?cross(n,float3(0,1,0)):cross(n,float3(1,0,0))),t2=cross(n,t1); float b0=bumpOf(b.x,q,alt); float3 g=0; 
        for(int i=0;i<2;i++){ float3 t=i?t2:t1; float3 p2=pw+t*e; float3 l2=as_type<uint4>(ob[6]).x>=K_PLANE?p2*.02:rows(ob,p2); float2 uv2=uv+(float2(dot(ob[0].xyz,t),dot(ob[2].xyz,t)))*e; Slots z=evalSlots(s,m,b.x,l2,p2,n,uv2,sc,rr); g+=t*(bumpOf(b.x,z,alt)-b0)/e; }
        r.n=normalize(n-g*r.bump*2.5); if((r.mods&M_BLUR)) r.n=normalize(mix(r.n,n,saturate(dist/600))); if(dot(r.n,rd)*dot(n,rd)<0) r.n=n; }
    return r;
}

// ---------- sky ----------
NOINLINE static float cloudDensity(S s, float2 xz, bool cumulus){
    constant U& u=s.u; float2 q=xz*0.0012*u.cloudA.z+u.cloudB.w*float2(0.05,0.03); int ti=cumulus?u.cloudTex.x:u.cloudTex.y; float v;
    if(ti>=0){ TexCtx k; k.n=float3(0,1,0);k.alt=0; v=evalTex(s,ti,float3(q.x,0,q.y),q,k,0).a; }
    else if(cumulus){ float3 p=float3(q.x,u.cloudB.w*.05,q.y); p+= u.cloudB.z*(octaves(0,p*1.7,3,0)-.5); v=octaves(1,p*1.4,6,0); }
    else { float3 p=float3(q.x*.5,0,q.y*2.2); p+=u.cloudB.z*(octaves(0,p,3,0)-.5)*1.5; v=octaves(4,p,5,3); }
    float cov=u.cloudA.x; return saturate((v-(1-cov)*(cumulus?.78:.95))*(1.5+u.cloudA.w*4)); }
static float cloudShadow(S s, float3 p){ constant U& u=s.u; if(u.cloudB.x+u.cloudB.y==0||u.sunDir.y<.02||(u.flags.y&F_NOTEX)) return 1; float t=(u.cloudA.y-p.y)/u.sunDir.y; if(t<0) return 1; float2 q=p.xz+u.sunDir.xz*t; float d=0; if(u.cloudB.x>0) d=cloudDensity(s,q,true)*.85; if(u.cloudB.y>0) d=max(d,cloudDensity(s,q,false)*.35); return 1-d*u.ambient.w; }
static float3 dome(constant U& u, float3 d){
    float mode=u.skyCol.w; if(mode==3) return u.skyCol.xyz; float up=max(d.y,0.0); float3 z=u.skyCol.xyz,h=u.horizCol.xyz; float sy=u.sunDir.y;
    if(mode<2){ float day=smoothstep(-.12,.35,sy), set=exp(-pow(sy*5,2.0)); z=mix(z*.035+float3(.004,.006,.018),z,day); h=mix(h*.05,h,day); float az=.5+.5*dot(normalize(d.xz+1e-5),normalize(u.sunDir.xz+1e-5)); h=mix(h,mix(float3(.75,.3,.22),float3(1.3,.62,.2),az),set*.85*(0.35+.65*az)); z=mix(z,z*float3(.75,.62,.9),set*.5); if(mode==1){z*=.45;h*=.6;} }
    float3 c=mix(h,z,pow(up,.45)); float g=max(dot(d,u.sunDir.xyz),0.0); if(u.sunDir.w>0) c+=u.haloCol.xyz*u.haloCol.w*(pow(g,8.0)*.22+pow(g,64.0)*.4)*smoothstep(-.2,.05,sy); return c; }
static float disc(float3 d, float3 c, float r, float soft){ float a=acos(clamp(dot(d,c),-1.0,1.0)); return 1-smoothstep(r*(1-soft),r*(1+soft*.5),a); }
NOINLINE static float3 sky(S s, float3 o, float3 d, bool bodies){
    constant U& u=s.u; float3 c=dome(u,d); if(u.skyCol.w==3) return c; float vis=1; float3 cl=0;
    if(d.y>.004&&u.cloudB.x+u.cloudB.y>0&&!(u.flags.y&F_NOTEX)){ float3 oo=u.cloudTex.w?float3(0,0,0):o; float fade=smoothstep(.004,.12,d.y), day=smoothstep(-.15,.2,u.sunDir.y);
        if(u.cloudB.y>0){ float t=(u.cloudA.y*2.2-min(oo.y,u.cloudA.y))/d.y; float a=cloudDensity(s,(oo+d*t).xz,false)*fade*.8; cl+=vis*a*u.cloudColS.xyz*(mix(.06,1.0,day)*mix(float3(1),u.sunCol.xyz,.5)); vis*=1-a; }
        if(u.cloudB.x>0){ float t=(u.cloudA.y-min(oo.y,u.cloudA.y*.98))/d.y; float2 q=(oo+d*t).xz; float a=cloudDensity(s,q,true); float2 L=normalize(u.sunDir.xz+1e-5)*(90/max(u.cloudA.z,.05)); float occ=a>0?cloudDensity(s,q+L,true)*.6+a*.35:0; float3 lit=mix(u.cloudColC.xyz*u.sunCol.xyz*1.15,u.cloudColC.xyz*.62*mix(float3(.7,.75,.9),u.ambient.xyz,.5),saturate(occ)); float edge=pow(max(dot(d,u.sunDir.xyz),0.0),12.0)*(1-a)*.8; lit=lit*mix(.05,1.0,day)+u.sunCol.xyz*edge*a; a*=fade; float A=1-a; cl=cl*A+lit*a; vis*=A; } }
    float3 b=0; if(bodies){ float big=1+u.fx2.w*2.2*(1-smoothstep(0.0,.45,abs(u.sunDir.y)));
        if(u.sunDir.w>0){ float k=disc(d,u.sunDir.xyz,.0095*big,.25); b+=u.sunCol.xyz*k*3*u.sunCol.w; }
        float night=1-smoothstep(-.12,.08,u.sunDir.y); if(u.fx.z>0&&night>0&&d.y>0){ float3 p=d*160; float3 q=cells(p,0); float r=h3(int3(q.z*9999,1,2)); b+=night*u.fx.z*smoothstep(.16,.02,q.x)*step(.55,r)*r*r*float3(.9+.2*q.z,.95,1.15-.25*q.z)*1.4; }
        if(u.fx.w>0&&night>0) for(int i=0;i<4;i++){ float a=h3(int3(i,7,int(u.world.w)))*6.283, e=.25+h3(int3(i,8,1))*.7; float3 cd=normalize(float3(cos(a),e,sin(a))), tl=normalize(cross(cd,float3(.3,1,.2*i))); float al=dot(d-cd,tl), ac=length(d-cd-tl*al); if(al>0&&al<.16) b+=night*u.fx.w*exp(-ac*ac/(1e-6+al*al*.012))*(1-al/.16)*float3(.7,.85,1); }
        float mr=.021*u.moon.z*big; float ma=acos(clamp(dot(d,u.moonDir.xyz),-1.0,1.0)); if(ma<mr*1.3){ float cov=disc(d,u.moonDir.xyz,mr,.02+u.moon.x*.35); float3 X=normalize(cross(float3(0,1,0),u.moonDir.xyz)),Y=cross(u.moonDir.xyz,X); float2 q=float2(dot(d,X),dot(d,Y))/mr; float z=sqrt(max(1-dot(q,q),0.0)); float ph=u.moonDir.w*6.2832; float3 L=float3(sin(ph),0,-cos(ph)); float lit=smoothstep(-.03,.12+u.moon.x*.3,dot(float3(q,z),L)); float crater=.72+.4*(octaves(1,float3(q*3,z*3),4,0)-.35); float3 mc=float3(1,.97,.9)*crater*(lit+u.moon.y*.18); c=mix(c,c*(1-night)+mc*mix(.25,1.0,night),cov*mix(.35,1.0,night)); }
        if(u.fx2.x>0) for(int w=0;w<2;w++){ float3 k=w?u.moonDir.xyz:u.sunDir.xyz; if((w==0)!=(u.sunDir.y>-.05)) continue; float a=acos(clamp(dot(d,k),-1.0,1.0)); float3 rc=w?float3(.7,.8,1):u.sunCol.xyz; b+=rc*u.fx2.x*.5*exp(-pow((a-u.fx2.y)*38,2.0)); if(u.fx2.z>0) b+=rc*u.fx2.x*.25*exp(-pow((a-u.fx2.y*1.8)*34,2.0)); }
        if(u.fx.x>0&&u.sunDir.y>0){ float a=acos(clamp(dot(d,-u.sunDir.xyz),-1.0,1.0)); float w=(a-u.fx.y)/.045; if(abs(w)<1.4) b+=u.fx.x*.35*hsv(float3(saturate(.5-.5*w)*-.78+.78,.85,1))*exp(-w*w*2.2); float w2=(a-u.fx.y*1.27)/.07; b+=u.fx.x*.1*hsv(float3(saturate(.5+.5*w2)*-.78+.78,.7,1))*exp(-w2*w2*3)*step(abs(w2),1.6); } }
    return (c+b)*vis+cl; }
NOINLINE static float3 atmosphere(S s, float3 o, float3 d, float t, float3 c, bool isSky){
    constant U& u=s.u; if((u.flags.y&(F_NOTEX|F_NOATMO))||u.skyCol.w==3) return c; float day=smoothstep(-.2,.15,u.sunDir.y); float T=min(t,2.5e4);
    float3 base=dome(u,normalize(float3(d.x,.02,d.z)));
    if(u.haze.x>0){ float hgt=max(u.haze.y,1.0); float k=exp(-max(o.y,0.0)/(hgt*40)); float D=isSky? 9000/(1+max(d.y,0.0)*60/ max(hgt*.02,.1)) : T; float3 e=exp(-D*u.haze.x*k*2.2e-4*u.persp.xyz); float3 hc=mix(u.hazeCol.xyz*mix(.05,1.0,day),base,.35+.65*u.haze.z); c=c*e+hc*(1-e); }
    if(u.fog.x>0){ float H=max(u.fog.y,.05); float a=o.y/H,b=d.y/H; float dens=u.fog.x*u.fog.x*.05; float od= abs(b*T)<1e-3? exp(-max(a,-20.0))*T : exp(-max(a,-20.0))*(1-exp(-clamp(b*T,-20.0,60.0)))/b; if(u.fog.w>0&&!(isSky&&d.y>.2)){ float3 p=(o+d*min(T,300.0))*.012*u.fog.w; od*=.35+1.3*octaves(1,p,3,0); } float f=exp(-max(od,0.0)*dens); float3 fc=mix(u.fogCol.xyz*mix(.05,1.0,day),base,u.fog.z); c=mix(fc,c,f); }
    return c; }

// ---------- lighting ----------
NOINLINE static float3 shadowRay(S s, float3 p, float3 d, float maxT, uint self){
    if(!(s.u.flags.y&F_SHADOWS)) return 1; float3 T=1; float t=0; Hit h;
    for(int i=0;i<6;i++){ if(!closest(s,p,d,t,maxT,h)) return T; t=h.t+max(1e-3,h.t*1e-5);
        device const float4* m=s.mat+as_type<uint4>(s.obj[h.matObj*OBJ+6]).y*MAT; uint4 f=as_type<uint4>(m[12]); if(!(f.y&M_CAST)||(h.obj==self&&!(f.y&M_SELF))) continue;
        if(s.u.flags.y&F_NOTEX) return 0; uint tsrc=as_type<uint4>(m[10]).y; if(tsrc==0&&m[1].y<=0&&!f.z&&f.x==0) return 0;
        float3 pw=p+d*h.t; Mat q=material(s,h.matObj,pw,h.n,h.uv,d,h.t,false); if(q.vol){ Hit e; float len=h.front&&hitObj(s,h.obj,p,d,t,maxT,e)? e.t-h.t : h.t; T*=q.mode==2?1:exp(-q.dens*min(len,400.0)*.05); if(h.front) t=h.t+len+1e-3; }
        else if(q.mode==1&&q.trans>.99) continue; else if(q.mode==3||(q.mods&M_ADD)) continue; else if(q.mode==2) T*=1-pow(abs(dot(d,h.n)),2.0)*(1-q.trans); else T*=q.trans*mix(float3(1),q.tc,.5);
        if(max3(T.x,T.y,T.z)<.004) return 0; }
    return T; }
// light record: 0 pos,kind | 1..3 inverse rows | 4 col,intensity | 5 falloff,range,softness,cast | 6 tex, flags, visible, density | 7,8 fwd dir / spare
NOINLINE static float3 lightAt(S s, uint i, float3 p, thread float3& L, thread float& dist){
    device const float4* l=s.light+i*LIGHT; float3 v=l[0].xyz-p; dist=length(v); L=v/max(dist,1e-6); uint kind=uint(l[0].w); float3 q=rows(l+1,p); float3 dir=l[7].xyz; float k=1; float2 uv=q.xy;
    if(kind==0) uv=float2(atan2(L.z,L.x)/(2*M_PI_F)+.5,asin(clamp(L.y,-1.0,1.0))/M_PI_F+.5);
    else if(kind<=2){ if(q.y>.5) return 0; float r=.5*(.5-q.y); float2 z=q.xz/max(r,1e-5); float m=kind==1?length(z):max(abs(z.x),abs(z.y)); k=1-smoothstep(1-l[5].z,1.0,m); uv=z*.5+.5; }
    else { if(q.y>.5) return 0; float m=kind==3?max(abs(q.x),abs(q.z))*2:length(q.xz)*2; k=1-smoothstep(1-l[5].z*.999,1.0,m); uv=q.xz+.5; L=-dir; dist=(.5-q.y)*l[7].w; }
    if(k<=0) return 0; float f=1; uint fo=uint(l[5].x); float rr=max(l[5].y,.01); if(fo==1) f=rr/(rr+dist); else if(fo==2) f=rr*rr/(rr*rr+dist*dist); else if(fo==3) f=1-smoothstep(rr*.6,rr,dist);
    float3 c=l[4].xyz*l[4].w*f*k; int ti=as_type<int>(l[6].x); if(ti>=0){ TexCtx c2; c2.n=float3(0,1,0);c2.alt=0; c*=evalTex(s,ti,float3(uv*2,0),uv,c2,0).col; } return c; }
NOINLINE static float3 shade(S s, Hit h, thread Mat& m, float3 p, float3 rd, float3 n){
    constant U& u=s.u; if(m.mode==3) return m.dc*m.diff+m.ac*m.amb; float day=smoothstep(-.1,.2,u.sunDir.y); 
    float3 skyAmb= u.skyCol.w==3? u.ambient.xyz : u.ambient.xyz*mix(.2,1.0,day); float3 c=m.ac*m.amb*skyAmb+m.dc*m.diff*skyAmb*.32*(.65+.35*n.y);
    float3 pg=p+h.g*(dot(h.g,rd)<0?1:-1)*max(2e-4,length(p-u.camPos.xyz)*3e-5); float gl=exp2(1+ (1-saturate(dot(m.hc,float3(.333))))*9); bool recv=m.mods&M_RECV; float3 v=-rd; float3 sp=mix(m.sc,m.dc,m.metal*.8);
    for(int w=0;w<2;w++){ float3 L=w?u.moonDir.xyz:u.sunDir.xyz; float3 lc=w?float3(.5,.6,.85)*(.05+.2*(1-abs(1-2*u.moonDir.w)))*(1-day)*smoothstep(0.0,.1,u.moonDir.y):u.sunCol.xyz*u.sunDir.w*smoothstep(-.03,.06,u.sunDir.y); if(max3(lc.x,lc.y,lc.z)<.001) continue; float nl=dot(n,L); float gl0=dot(h.g*(dot(h.g,rd)<0?1:-1),L); if(nl<=0||gl0<=0) continue; float3 sh=recv?mix(float3(1),shadowRay(s,pg,L,FAR,h.obj),u.ambient.w):1; if(!w) sh*=cloudShadow(s,p); float3 H=normalize(L+v); c+=sh*lc*(m.dc*m.diff*nl+sp*m.spec*pow(saturate(dot(n,H)),gl)); }
    for(uint i=0;i<u.counts.z;i++){ float3 L; float D; float3 lc=lightAt(s,i,p,L,D); if(max3(lc.x,lc.y,lc.z)<.002) continue; float nl=dot(n,L); if(nl<=0) continue; float3 sh=recv&&s.light[i*LIGHT+5].w>0?shadowRay(s,pg,L,D,h.obj):1; float3 H=normalize(L+v); c+=sh*lc*(m.dc*m.diff*nl+sp*m.spec*pow(saturate(dot(n,H)),gl)); }
    return c; }
NOINLINE static float3 visibleLights(S s, float3 o, float3 d, float t, float jit){
    float3 c=0; for(uint i=0;i<s.u.counts.z;i++){ device const float4* l=s.light+i*LIGHT; float den=l[6].z; if(den<=0) continue; float rr=max(l[5].y,1.0); float tc=dot(l[0].xyz-o,d); float a=max(0.0,tc-rr*2.5),b=min(t,tc+rr*2.5); if(b<=a) continue; int N=28; float st=(b-a)/N; bool sh=l[6].w>0; for(int k=0;k<N;k++){ float3 p=o+d*(a+(k+jit)*st); float3 L; float D; float3 q=lightAt(s,i,p,L,D); if(max3(q.x,q.y,q.z)<.003) continue; if(sh) q*=shadowRay(s,p,L,D,~0u); c+=q*st*den*.02*(uint(l[0].w)==0? 1/(1+D*D/(rr*rr*.06)) : 1); } } return c; }

struct Ray { float3 o,d; float3 w; int depth; };
static float3 trace(S s, float3 o, float3 d, float jit, thread uint& idOut, thread float& distOut, thread float3& posOut){
    constant U& u=s.u; Ray st[8]; int sp=0; st[sp++]={o,d,float3(1),0}; float3 c=0; int maxD=int(u.flags.z); bool prim=true; int steps=0;
    while(sp>0&&steps++<40){ Ray r=st[--sp]; Hit h; float tmin=0; bool f=closest(s,r.o,r.d,tmin,FAR,h);
        if(prim){ prim=false; idOut=f?as_type<uint>(s.obj[h.obj*OBJ+9].w):0u; distOut=f?h.t:FAR; posOut=r.o+r.d*(f?h.t:0); }
        if(u.counts.z&&!(u.flags.y&F_NOTEX)) c+=r.w*visibleLights(s,r.o,r.d,f?h.t:3000.0,jit);
        if(u.moon.w>0&&!(u.flags.y&F_NOTEX)){ float T=min(f?h.t:800.0,800.0); int N=24; float dt=T/N; float a=0; for(int k=0;k<N;k++){ float3 p=r.o+r.d*(k+jit)*dt; a+=shadowRay(s,p,u.sunDir.xyz,FAR,~0u).x*cloudShadow(s,p); } float e=1-exp(-T*u.moon.w*.004); c+=r.w*e*(a/N)*u.sunCol.xyz*(.25+.6*pow(max(dot(r.d,u.sunDir.xyz),0.0),6.0)); r.w*=1-e*.75; }
        if(!f){ c+=r.w*atmosphere(s,r.o,r.d,2e4,sky(s,r.o,r.d,true),true); continue; }
        float3 p=r.o+r.d*h.t; float3 n=dot(h.n,r.d)<0?h.n:-h.n; Mat m=material(s,h.matObj,p,n,h.uv,r.d,h.t,true); float eps=max(3e-4,h.t*2e-5);
        if(m.vol){ float t0=h.front?h.t:0,t1=h.t; Hit e; if(h.front) t1=hitObj(s,h.obj,r.o,r.d,h.t+eps,FAR,e)?e.t:h.t; t1=min(t1,t0+4000); int N=int(clamp(12+m.quality*84,12.0,96.0)); float dt=(t1-t0)/N; float3 T=1,acc=0; Hit in; bool block=closest(s,r.o+r.d*(t0+eps),r.d,0,t1-t0-2*eps,in)&&in.obj!=h.obj; float lim=block?t0+in.t:t1; device const float4* ob=s.obj+h.obj*OBJ;
            for(int k=0;k<N;k++){ float t=t0+(k+jit)*dt; if(t>lim) break; float3 q=r.o+r.d*t; Mat v=material(s,h.matObj,q,float3(0,1,0),h.uv,r.d,t,false); float den=v.dens; float3 lp=rows(ob,q); if(m.edge>0){ float ed=as_type<uint4>(ob[6]).x>=K_PLANE? 1-abs(lp.y)*2 : 1-2*length(lp)*(as_type<uint4>(ob[6]).x==K_CUBE?.8:1.0); den*=smoothstep(0.0,m.edge+1e-3,ed); } if(m.mods&M_VALT) den*=saturate(.5-lp.y); if(m.mods&M_VDIST) den*=exp(-t*.004); den=max(den-(m.fuzzy<0?-m.fuzzy:0),0.0)*mix(3.0,1.0,saturate(m.fuzzy)); if(den<=0) continue;
                float3 lc; if(m.mode==0) lc=v.dc; else { float3 sh=(m.mods&M_RECV)?shadowRay(s,q,u.sunDir.xyz,FAR,(m.mods&M_SELF)?~0u:h.obj):1; lc=v.dc*(u.sunCol.xyz*u.sunDir.w*sh*smoothstep(-.03,.1,u.sunDir.y)*(m.mode==1?.9*v.diff:1.2)+(m.mode==1?u.ambient.xyz*(.25+v.amb*.5):0)); for(uint i=0;i<u.counts.z;i++){ float3 L; float D; float3 q2=lightAt(s,i,q,L,D); if(max3(q2.x,q2.y,q2.z)>.004) lc+=v.dc*q2*((m.mods&M_RECV)?shadowRay(s,q,L,D,h.obj):1); } }
                float3 a=exp(-den*dt); acc+=T*(1-a)*lc; if(!(m.mods&M_ADD)) T*=a; if(T.x<.01) break; }
            c+=r.w*acc; if(T.x>.01){ st[sp++]={r.o+r.d*(block?lim-eps:t1+eps),r.d,r.w*T,r.depth}; } continue; }
        float tr=saturate(m.trans); if(m.mode==1&&tr>.985){ st[sp++]={p+r.d*eps,r.d,r.w,r.depth}; continue; }
        if(m.mode==2){ float e=pow(abs(dot(h.n,r.d)),mix(1.0,5.0,tr)); tr=1-e; } if(m.mode==3) tr=1-(1-tr)*pow(abs(dot(h.n,r.d)),1.5);
        float3 col=shade(s,h,m,p,r.d,m.n); bool add=m.mods&M_ADD||m.mode==3; float rf=saturate(m.refl); if(rf>0&&m.ior>1.01&&tr>.05){ float ct=abs(dot(m.n,r.d)); float F=pow(1-ct,5.0); rf=saturate(rf*.75+rf*F+F*tr*.5*rf); }
        float3 hazed=atmosphere(s,r.o,r.d,h.t,col,false); float3 through=atmosphere(s,r.o,r.d,h.t,float3(1),false)-atmosphere(s,r.o,r.d,h.t,float3(0),false);
        float3 body=add? col*(1-tr)*through : (hazed*(1-tr)*(1-rf) + (hazed-col*through)*(1-(1-tr)*(1-rf))); c+=r.w*body; r.w*=through;
        if(r.depth>=maxD) { if(tr+rf>0) c+=r.w*(tr*(1-rf)+rf)*dome(u,r.d)*.5; continue; }
        float3 wt=r.w*(add?float3(1):tr*(1-rf)*mix(float3(1),m.tc,.85)); 
        if(rf>.004&&sp<7&&!add){ float3 rr=reflect(r.d,m.n); if(dot(rr,n)<.001) rr=normalize(rr+n*(.002-dot(rr,n))); st[sp++]={p+n*eps,rr,r.w*rf*mix(float3(1),m.dc,m.metal),r.depth+1}; }
        if((tr>.004||add)&&sp<7){ float3 rr=r.d; if(!add&&m.mode==0&&m.ior!=1){ float eta=h.front?1/m.ior:m.ior; rr=refract(r.d,m.n,eta); if(dot(rr,rr)<.5) rr=reflect(r.d,m.n); } st[sp++]={p+rr*eps,normalize(rr),wt,r.depth+(rr.x==r.d.x&&rr.y==r.d.y?0:1)}; }
        if(max3(r.w.x,r.w.y,r.w.z)<.003) continue; }
    return c; }

kernel void render(constant U& u [[buffer(0)]], device const float4* obj [[buffer(1)]], device const float4* mat [[buffer(2)]], device const float4* tex [[buffer(3)]], device const float4* light [[buffer(4)]],
    device const uint4* item [[buffer(5)]], device const Node* top [[buffer(6)]], device const Node* bvh [[buffer(7)]], device const float4* vert [[buffer(8)]], device const uint4* tri [[buffer(9)]], device const float* height [[buffer(10)]], device const uint* plane [[buffer(11)]],
    device float4* accum [[buffer(12)]], constant uint2& origin [[buffer(13)]], texture2d_array<float> pics [[texture(0)]], uint2 gid [[thread_position_in_grid]]){
    S s={u,obj,mat,tex,light,item,top,bvh,vert,tri,height,plane,pics}; uint bs=max(u.flags.w,1u); uint2 px=origin+gid*bs; if(px.x>=u.size.x||px.y>=u.size.y) return;
    uint seed=hash(px.x+hash(px.y+u.size.z*7919u)); float jit=hash(seed)*(1.0/4294967296.0); float2 j=.5; if(u.flags.y&F_AA) j=fract(float2(u.size.z*.7548776662,u.size.z*.5698402910)+.5);
    float2 q=(float2(px)+(bs>1?float2(bs)*.5:j))/float2(u.size.xy)*2-1; q.y=-q.y; float asp=float(u.size.x)/u.size.y; float3 o=u.camPos.xyz,d;
    if(u.size.w==2){ float a=q.x*M_PI_F; float y=q.y*M_PI_F/asp; d=normalize(u.camZ.xyz*cos(a)+u.camX.xyz*sin(a)+u.camY.xyz*tan(clamp(y,-1.5,1.5))); }
    else if(u.size.w==1){ o+=(u.camX.xyz*q.x*asp+u.camY.xyz*q.y)*u.camZ.w; d=u.camZ.xyz; }
    else d=normalize(u.camZ.xyz+(u.camX.xyz*q.x*asp+u.camY.xyz*q.y)*u.camZ.w);
    uint id=0; float dist=FAR; float3 pos=0; float4 res; uint mode=u.flags.x;
    if(mode==0) res=float4(trace(s,o,d,jit,id,dist,pos),1);
    else { Hit h; bool f=closest(s,o,d,0,FAR,h); id=f?as_type<uint>(obj[h.obj*OBJ+9].w):0; pos=o+d*(f?h.t:0); bool sel=f&&(as_type<uint4>(obj[h.obj*OBJ+6]).w&O_SEL);
        if(mode==1) res=float4(float3(sel?1:0),1); else if(mode==2) res=float4(float3(f?saturate(h.t/u.persp.w):1),1); else if(mode==3) res=float4(float3(f?saturate((pos.y-u.world.y)/(u.world.x-u.world.y)):0),1); else res=float4(f?float(id):0,f?h.t:-1,pos.y,1); }
    if(any(isnan(res))||any(isinf(res))) res=float4(0,0,0,1);
    for(uint y=0;y<bs;y++)for(uint x=0;x<bs;x++){ uint2 z=px+uint2(x,y); if(z.x<u.size.x&&z.y<u.size.y){ uint i=z.y*u.size.x+z.x; accum[i]= u.size.z==0||bs>1? res : accum[i]+res; } }
}
kernel void resolve(constant U& u [[buffer(0)]], device const float4* accum [[buffer(12)]], texture2d<float,access::write> out [[texture(0)]], uint2 g [[thread_position_in_grid]]){
    if(g.x>=u.size.x||g.y>=u.size.y) return; float4 a=accum[g.y*u.size.x+g.x]; float3 c= a.w>0? a.xyz/a.w : float3(.13);
    if(u.flags.x==0&&(u.flags.y&F_GAMMA)) c=pow(max(c,0.0),float3(1/1.25)); if(u.flags.y&F_DITHER) c+=(hash(g.x+hash(g.y))*(1.0/4294967296.0)-.5)/255; out.write(float4(saturate(c),1),g); }
