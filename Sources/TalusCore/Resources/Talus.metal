#include <metal_stdlib>
using namespace metal;
// Buffer layouts are written by GPUScene.swift; every record is an array of float4 so both sides agree on alignment.

#ifndef NOINLINE
#define NOINLINE __attribute__((noinline)) // keeps the first launch short; Programs.swift compiles the programs of a scene without it
#endif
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
enum { O_NEG=1, O_SEL=2, O_SOLID=4, O_LATTICE=8, O_CLIP=16, O_SMOOTH=32, O_BLOCKS=64, O_CLEAR=128 }; // blocks: stops light completely | clear: light passes, so its material decides how much
enum { SEEN=0, BLOCKER, FILTER }; // what `closest` looks for: any object, a solid one that stops the light (no matter which), or one that lets light pass

// What the scene uses. Renderer.swift compiles a program for each combination, and the compiler drops the rest: a program that carries every feature runs several times slower. Without values, everything is on.
constant uint fcKinds [[function_constant(0)]]; constant uint fcParts [[function_constant(1)]]; constant uint fcNoises [[function_constant(2)]]; constant uint fcMixes [[function_constant(3)]]; constant uint fcSlots [[function_constant(4)]];
constant uint KINDS = is_function_constant_defined(fcKinds)? fcKinds : ~0u;    // bit per shape
constant uint PARTS = is_function_constant_defined(fcParts)? fcParts : ~0u;    // bit per P_
constant uint NOISES = is_function_constant_defined(fcNoises)? fcNoises : ~0u; // bit per noise
constant uint MIXES = is_function_constant_defined(fcMixes)? fcMixes : ~0u;    // bit per way to add octaves
constant uint SLOTS = is_function_constant_defined(fcSlots)? fcSlots : 15u;   // bit per texture of a material
enum { P_SOLIDS=1, P_VOLUMES=2, P_LIGHTS=4, P_BEAMS=8, P_HAZYSUN=16, P_PICTURES=32, P_BUMP=64, P_CUMULUS=128, P_STRATUS=256, P_CLOUDTEX=512, P_NIGHT=1024, P_RING=2048, P_RAINBOW=4096, P_FOG=8192, P_TEXTURES=16384, P_MODES=32768, P_LAYERS=65536, P_PHASE=131072, P_CLEAR=262144, P_GELS=524288, P_SPECKS=1048576, P_LATTICE=2097152, P_WALLS=4194304, P_FILTERTEX=8388608, P_FILTERTREE=16777216 };
#define HAS(x) ((PARTS&(x))!=0)

struct Node { float4 lo, hi; };  // lo.w = left child or first item, hi.w = count (0 for inner)
struct S {                       // every buffer the tracer needs
    constant U& u;
    device const float4* obj; device const float4* mat; device const float4* tex; device const float4* light;
    device const uint4* item; device const Node* top; device const Node* bvh; device const float4* vert;
    device const uint4* tri; device const float* height; device const uint* plane;
    texture2d_array<float> pics;
};
struct Near { float t; uint obj, part, mat; };  // what a ray meets first: how far, the object, its face or triangle, and the object that gives the material
struct Hit { float t; float3 n, g; float2 uv; uint obj, matObj; bool front; }; // the same with all that follows from it, see `look`
constexpr constant uint WALL=1u<<31;                          // in `part`: a side of a terrain (0 to 3) or its floor (4)
constexpr constant uint GROUP=1u<<31, ENTER=1u<<30, CUT=1u<<29; // in `mat`: a group of solids, a ray that goes into it, a surface left by a solid that was cut out
constexpr constant int OBJ=10, MAT=30, TEXS=41, COMP=13, LIGHT=9;
constexpr constant float FAR=1e9;

static uint hash(uint x){ x^=x>>16; x*=0x7feb352du; x^=x>>15; x*=0x846ca68bu; return x^(x>>16); }
static uint2 hash(uint2 x){ x^=x>>16; x*=0x7feb352du; x^=x>>15; x*=0x846ca68bu; return x^(x>>16); }
static uint3 hash(uint3 x){ x^=x>>16; x*=0x7feb352du; x^=x>>15; x*=0x846ca68bu; return x^(x>>16); }
constexpr constant uint HX=73856093u, HY=19349663u, HZ=83492791u; constexpr constant float UNIT=1.0/4294967296.0;
static float h3(int3 p, uint s=0u){ return hash(uint(p.x)*HX ^ hash(uint(p.y)*HY ^ hash(uint(p.z)*HZ+s)))*UNIT; }

// ---------- noise basis, all in 0...1 ----------
// The corners of a cell share the hashes of their z and y, which saves almost half of them.
static float vnoise(float3 p, int smooth_){
    float3 i=floor(p), f=p-i; if(smooth_) f=f*f*f*(f*(f*6-15)+10); uint3 c=uint3(int3(i));
    uint2 z=hash(uint2(c.z,c.z+1)*HZ); uint y0=c.y*HY,y1=y0+HY,x0=c.x*HX,x1=x0+HX; uint2 a=hash(y0^z), b=hash(y1^z);
    float4 l=float4(float2(hash(x0^a)),float2(hash(x0^b))), r=float4(float2(hash(x1^a)),float2(hash(x1^b))); l=mix(l,r,f.x);
    float2 m=mix(l.xy,l.zw,f.y); return mix(m.x,m.y,f.z)*UNIT;
}
static float corner(uint3 h, float3 f){ return dot(float3(h)*(2*UNIT)-1,f); }
static float gnoise(float3 p){
    float3 i=floor(p), f=p-i, w=f*f*f*(f*(f*6-15)+10), g=f-1; uint3 c=uint3(int3(i));
    uint3 z0=hash(c.z*HZ+uint3(1,2,3)), z1=hash((c.z+1)*HZ+uint3(1,2,3)); uint y0=c.y*HY,y1=y0+HY,x0=c.x*HX,x1=x0+HX;
    uint3 a=hash(y0^z0), b=hash(y1^z0), d=hash(y0^z1), e=hash(y1^z1);
    float4 l=float4(corner(hash(x0^a),f),corner(hash(x0^b),float3(f.x,g.y,f.z)),corner(hash(x0^d),float3(f.xy,g.z)),corner(hash(x0^e),float3(f.x,g.yz)));
    float4 r=float4(corner(hash(x1^a),float3(g.x,f.yz)),corner(hash(x1^b),float3(g.xy,f.z)),corner(hash(x1^d),float3(g.x,f.y,g.z)),corner(hash(x1^e),g));
    l=mix(l,r,w.x); float2 m=mix(l.xz,l.yw,w.y); return saturate(0.5+0.75*mix(m.x,m.y,w.z));
}
static float3 cells(float3 p, int metric){ // F1, F2, id
    float3 i=floor(p), f=p-i; int3 base=int3(i), best=0; uint3 c=uint3(base); float a=9,b=9;
    for(int z=0;z<3;z++){ int dz=z==2?-1:z; uint3 hz=hash((c.z+dz)*HZ+uint3(1,2,3));
        for(int y=0;y<3;y++){ int dy=y==2?-1:y; uint3 hy=hash((c.y+dy)*HY^hz);
            for(int x=0;x<3;x++){ int dx=x==2?-1:x; float3 d=float3(dx,dy,dz)-f, far=max(max(d,-1-d),0.0); if(metric==0&&dot(far,far)>=b*b) continue; // the whole cell is too far
                d+=float3(hash((c.x+dx)*HX^hy))*UNIT; float3 q=abs(d);
                float r= metric==0? length(d) : metric==1? (q.x+q.y+q.z)*0.7 : max3(q.x,q.y,q.z)*1.2;
                if(r<a){ b=a; a=r; best=int3(dx,dy,dz); } else if(r<b) b=r; } } }
    return float3(a,b,h3(base+best,9));
}
static float triw(float x){ return abs(fract(x)*2-1); }
// Every kind of noise appears once here, and the callers loop in place of calling twice: the compiler copies a function into each place that calls it, and a program full of copies runs several times slower.
#define KIND(x) (type==(x)&&((NOISES>>(x))&1))
#define KINDS_OF(m) ((NOISES&(m))&&((m)>>min(type,31u)&1))
static float basis(uint type, float3 p){
    float3 f=fract(p); type=min(type,26u);
    if(KINDS_OF(0x5u)) return vnoise(p,type==0);
    if(KINDS_OF(0x1000012u)){ float g=gnoise(p); return type==1? g : type==4? 1-abs(g*2-1) : smoothstep(0.02,0.09,abs(g-0.5)); }
    if(KINDS_OF(0x7E0u)){ float3 c=cells(p,type==8?1:type==9?2:0); return type==10? c.z : saturate(type==6? c.y*0.8 : type==7? (c.y-c.x)*1.6 : c.x); }
    if(KIND(3)) return h3(int3(floor(p)));
    if(KIND(11)) return 0.5+0.5*sin(p.x*M_PI_F*2);
    if(KIND(12)) return triw(p.x);
    if(KIND(13)) return f.x<0.5?0.0:1.0;
    if(KIND(14)) return f.x;
    if(KIND(15)) return 0.5+0.5*sin(p.x*2*M_PI_F)*cos(p.y*2*M_PI_F)*cos(p.z*2*M_PI_F);
    if(KIND(16)){ int3 i=int3(floor(p)); return float((i.x+i.y+i.z)&1); }
    if(KIND(17)){ float2 q=p.xy; q.x+=0.5*fmod(floor(q.y)+1000,2.0); float2 e=abs(fract(q)-0.5); return smoothstep(0.5,0.46,max(e.x,e.y)); }
    if(KIND(18)) return smoothstep(0.42,0.32,length(f-0.5));
    if(KIND(19)){ float3 c=abs(f-0.5); return smoothstep(0.42,0.48,max3(c.x,c.y,c.z)); }
    if(KIND(20)) return fract(length(p.xz));
    if(KIND(21)) return 0.5+0.5*sin(length(p)*2*M_PI_F);
    if(KIND(22)){ float a=atan2(p.z,p.x)/(2*M_PI_F); return fract(a*3+length(p.xz)); }
    if(KIND(23)){ float2 r=float2(1,1.7320508), h=r*0.5; float2 a=fract(p.xz/r)*r-h, b=fract((p.xz-h)/r)*r-h; float2 g=dot(a,a)<dot(b,b)?a:b; g=abs(g); return saturate(1-2*max(dot(g,normalize(r)),g.x)); }
    if(KIND(25)){ float s=0; for(int k=0;k<4;k++){ float a=k*2.399; s+=sin(dot(p,float3(cos(a),0.3*k,sin(a)))*2*M_PI_F);} return 0.5+0.125*s; }
    if(KIND(26)){ int3 i=int3(floor(p*float3(1,2,1))); float a=h3(i); float3 q=fract(p*float3(1,2,1)); return a>0.5? q.x : (a>0.25? q.y : a); }
    return 0;
}
static float3 rot3(float3 p){ return float3(0.36*p.x+0.48*p.y-0.8*p.z, -0.8*p.x+0.6*p.y, 0.48*p.x+0.64*p.y+0.6*p.z); }
#define MIX(x) (mode==(x)&&((MIXES>>(x))&1))
static float octaves(uint type, float3 p, uint oct, uint mode){
    float s=0,a=1,w=0,r=0,prev=0; mode=min(mode,13u); bool turn=MIX(8)||MIX(9), high=MIX(4)||MIX(9)||MIX(11), low=MIX(6)||MIX(8), times=MIX(7);
    for(uint i=0;i<oct;i++){
        float b=basis(type, i==0? p : MIX(10)? p+prev*0.7 : MIX(11)? p+r : p); if(i==0) prev=r=b; if(oct==1) return b;
        if(high||low||times){
            if(i>0) r= high? max(r,b*(1-0.12*i)) : low? min(r,b+0.1*i) : r*mix(1.0,b*1.6,0.7);
            p=(turn?float3(-p.z,p.y,p.x):p)*2+1.7*(i+1); continue; }
        float k=a; if(MIX(1)) k=a*(0.35+1.1*prev); else if(MIX(2)) k=a*(0.15+1.7*prev*prev); else if(MIX(3)) k=a*clamp(prev*2,0.0,1.3);
        if(MIX(12)) s=abs(s-b*a); else { s+=b*k; w+=k; }
        prev=b; a*=0.5; p= MIX(5)? rot3(p)*2+1.7 : p*2+1.7;
    }
    return high||low? r : times? saturate(r) : saturate(MIX(12)? s : s/max(w,1e-4));
}
// The two mixes that the sky always needs, without the choice: soft is octaves(0,p,3,0), billow is octaves(1,p,oct,0) or, ridged, octaves(4,p,oct,3).
static float soft(float3 p){ float s=0,a=1; for(int i=0;i<3;i++){ s+=vnoise(p,1)*a; a*=0.5; p=p*2+1.7; } return saturate(s/1.75); }
static float billow(float3 p, int oct, bool ridged){
    float s=0,a=1,w=0,prev=0; for(int i=0;i<oct;i++){ float b=gnoise(p); if(ridged) b=1-abs(b*2-1); if(i==0) prev=b; float k=ridged? a*clamp(prev*2,0.0,1.3) : a; s+=b*k; w+=k; prev=b; a*=0.5; p=p*2+1.7; } return saturate(s/max(w,1e-4)); }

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
    float x=0; float3 d=0; // the first three rounds move the point, the last one looks up the pattern there
    for(int j=HAS(P_PHASE)&&amp!=0?0:3;j<4;j++){ bool last=j==3; if(last&&HAS(P_PHASE)) p+=d*amp; uint4 i=last?i0:i4;
        x=octaves(i.x, last? rows(c+1,p) : rows(c+5,p)+(j==0?0:j==1?17.3:41.9), i.y, i.z); if(!last) d+=(x-0.5)*float3(j==0,j==1,j==2); }
    v=saturate(filt(as_type<uint>(c[8].x),x,c[8].y,c[8].z,c[8].w,k));
    uint4 m=as_type<uint4>(c[12]); outMask=m.y; TexOut o; float3 c0=c[9].xyz,c1=c[10].xyz,c2=c[11].xyz;
    switch(m.x){
    case 0: o.col= v<0.5? mix(c0,c1,v*2) : mix(c1,c2,v*2-1); break;
    case 1: o.col= v<0.333? c0 : v<0.666? c1 : c2; break;
    case 2: o.col= mix(c0,c2,smoothstep(0.3,0.7,v)); break;
    case 3: o.col= hsv(float3(v,0.75,0.9)); break;
    case 4: if(!HAS(P_SPECKS)) break; { float w=saturate(v+0.25*(gnoise(p*9)-0.5)); o.col= w<0.5? mix(c0,c1,w*2) : mix(c1,c2,w*2-1); break; }
    default: { float w=triw(v*3); o.col=mix(mix(c0,c1,w),c2,v*v); } }
    o.a=v; o.bump=v*c[12].z; return o;
}
static float3 mix3(uint mode, float3 a, float3 b, float w){
    switch(mode){ case 2: return (a+b)*0.5; case 3: return a*b; case 4: return max(a,b); case 6: return min(a,b);
    case 5: { float3 h=saturate(0.5+0.5*(a-b)/0.25); return mix(b,a,h)+0.25*h*(1-h);} case 7: { float3 h=saturate(0.5+0.5*(b-a)/0.25); return mix(b,a,h)-0.25*h*(1-h);} 
    case 8: return a+b; case 9: return max(a-b,0.0); case 18: return abs(a-b); default: return mix(a,b,w);} }
static TexOut evalTex(S s, int ti, float3 p, float2 uv, TexCtx k){
    device const float4* t=s.tex+ti*TEXS; uint4 h=as_type<uint4>(t[0]); TexOut o;
    if(HAS(P_PICTURES)&&h.w==1){ // picture
        constexpr sampler sm(filter::linear,address::repeat); float4 q=s.pics.sample(sm,float2(uv.x,1-uv.y),uint(t[1].x),level(0));
        if(t[1].y>0) q.a=1-q.a; o.col=q.rgb; o.a=q.a; o.bump=dot(q.rgb,float3(0.3,0.6,0.1)); return o; }
    float v0=0,v1; uint m0=0,m1;
    for(uint i=0;i<(HAS(P_LAYERS)?h.x:1);i++){
        TexOut b=comp(t+2+i*COMP,p,k,v1,m1);
        if(i==0){ o=b; v0=v1; m0=m1; if(!(m0&1)) o.col=float3(0.5); if(!(m0&2)) o.a=1; if(!(m0&4)) o.bump=0; continue; }
        uint mode= i==1? h.y : h.z; float w=0.5, slope=1-saturate(k.n.y);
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
static bool convex(float3 o, float3 d, constant float4* pl, int n, float tmin, float tmax, thread Near& h){
    float t0=-FAR,t1=FAR; uint n0=0,n1=0; for(int i=0;i<n;i++){ float dn=dot(pl[i].xyz,d), q=pl[i].w-dot(pl[i].xyz,o);
        if(abs(dn)<1e-12){ if(q<0) return false; continue; } float t=q/dn; if(dn<0){ if(t>t0){t0=t;n0=i;} } else if(t<t1){t1=t;n1=i;} }
    if(t0>t1) return false; bool in=t0<=tmin; h.t=in?t1:t0; h.part=in?n1:n0; return h.t>tmin&&h.t<tmax; }
constant float4 CUBE[6]={float4(1,0,0,.5),float4(-1,0,0,.5),float4(0,1,0,.5),float4(0,-1,0,.5),float4(0,0,1,.5),float4(0,0,-1,.5)};
constant float4 PYR[5]={float4(0,-1,0,.5),float4(.894427,.447214,0,.223607),float4(-.894427,.447214,0,.223607),float4(0,.447214,.894427,.223607),float4(0,.447214,-.894427,.223607)};
static bool quadr(float a, float b, float c, thread float& x, thread float& y){ float D=b*b-a*c; if(D<0||a==0) return false; float s=sqrt(D); float q=-(b+(b<0?-s:s)); x=q/a; y= q!=0? c/q : x; if(x>y){float z=x;x=y;y=z;} return true; }
static float torusD(float3 p, float R, float r){ return length(float2(length(p.xz)-R,p.y))-r; }

// The four corners of a square of a terrain, in the order of its two triangles.
static void corners(S s, uint base, int N, int x, int y, float sy, float oy, thread float3* p){
    float cell=1.0/(N-1); uint k=base+y*N+x; float2 a=float2(x,y)*cell-.5, b=min(float2(x+1,y+1)*cell,1.0)-.5;
    p[0]=float3(a.x,s.height[k]*sy+oy,a.y); p[1]=float3(b.x,s.height[k+1]*sy+oy,a.y); p[2]=float3(a.x,s.height[k+N]*sy+oy,b.y); p[3]=float3(b.x,s.height[k+N+1]*sy+oy,b.y); }
static bool triangle(float3 o, float3 d, float3 v0, float3 v1, float3 v2, thread float& t, thread float2& at){
    float3 e1=v1-v0,e2=v2-v0,pv=cross(d,e2); float det=dot(e1,pv); if(det==0) return false; float id=1/det; float3 tv=o-v0; at.x=dot(tv,pv)*id; if(at.x<0||at.x>1) return false; float3 qv=cross(tv,e1); at.y=dot(d,qv)*id; if(at.y<0||at.x+at.y>1) return false; t=dot(e2,qv)*id; return true; }
NOINLINE static bool terrainHit(S s, device const float4* ob, float3 o, float3 d, float tmin, float tmax, bool any_, thread Near& h){
    uint4 q=as_type<uint4>(ob[6]); uint base=q.z, fl=q.w; int N=int(ob[7].w); float3 inv=safeInv(d); float tn; bool lat=HAS(P_LATTICE)&&(fl&O_LATTICE);
    if(!box(o,inv,float3(-.5),float3(.5),tmin,tmax,tn)) return false;
    float best=tmax, cell=1.0/(N-1); bool found=false, inside_=tn<=tmin; int L=int(ceil(log2(float(N-1))));
    // Walks the pyramid of lowest and highest points without a stack: the near quarter of a square comes first, then the others in a fixed order, then the squares one level up. `at` is where a level starts; level 0 is the heights themselves.
    // A ray that starts over the terrain begins at the square below it, because all that comes earlier in that order lies behind it.
    int nx=d.x>0?0:1, nz=d.z>0?0:1; bool xm=abs(d.x)>abs(d.z); uint top=base+N*N; if(!inside_) for(int l=1;l<L;l++){ int w=((N-2)>>l)+1; top+=w*w*2; }
    int2 first=inside_? clamp(int2((o.xz+d.xz*tmin+.5)*(N-1)),0,N-2) : 0;
    for(int side=0; side<(lat?2:1); side++){
        float prior=best, sy= lat? (side?-.5:.5) : 1.0, oy= lat? 0 : -0.5; int l=inside_?0:L,x=first.x,y=first.y; uint at=top;
        while(true){ int w=((N-2)>>l)+1; bool in=x<w&&y<w;
            if(in){ float2 a; if(l>0){ uint k=at+(y*w+x)*2; a=float2(s.height[k],s.height[k+1]); }
                else { uint k=base+y*N+x; float4 z=float4(s.height[k],s.height[k+1],s.height[k+N],s.height[k+N+1]); a=float2(min(min(z.x,z.y),min(z.z,z.w)),max(max(z.x,z.y),max(z.z,z.w))); }
                a=a*sy+oy; float span=(1<<l)*cell; in=box(o,inv,float3(x*span-.5,min(a.x,a.y)-1e-6,y*span-.5),float3(min((x+1)*span,1.0)-.5,max(a.x,a.y)+1e-6,min((y+1)*span,1.0)-.5),tmin,best,tn); }
            if(in&&l>0){ l--; x=x*2+nx; y=y*2+nz; if(l>0){ int v=((N-2)>>l)+1; at-=v*v*2; } continue; }
            if(in){ uint k=base+y*N+x; float xa=x*cell-.5,ya=y*cell-.5,xb=min(xa+cell,.5),yb=min(ya+cell,.5); float4 z=float4(s.height[k],s.height[k+1],s.height[k+N],s.height[k+N+1])*sy+oy;
                for(int tr=0;tr<2;tr++){ float3 v0=tr?float3(xb,z.w,yb):float3(xa,z.x,ya), e1=tr?float3(xa-xb,z.z-z.w,0):float3(xb-xa,z.y-z.x,0), e2=tr?float3(0,z.y-z.w,ya-yb):float3(0,z.z-z.x,yb-ya);
                    float3 pv=cross(d,e2); float det=dot(e1,pv); if(det==0) continue; float id=1/det; float3 tv=o-v0; float u=dot(tv,pv)*id; if(u<0||u>1) continue; float3 qv=cross(tv,e1); float v=dot(d,qv)*id; if(v<0||u+v>1) continue; float t=dot(e2,qv)*id; if(t<=tmin||t>=best) continue; if(fl&O_CLIP){ float hh=(o.y+t*d.y-oy)/sy; if(hh<ob[7].y||hh>ob[7].z) continue; }
                    best=t; found=true; h.part=((y*N+x)*2+tr)*2+side; if(any_) return true; } }
            // The ray crosses the cells in order. After both triangles, only the other side or the walls can be closer.
            if(best<prior) break;
            bool up=true; while(up){ if(l==L) break; int fx=(x&1)^nx, fz=(y&1)^nz, k=xm? fx*2+fz : fz*2+fx;
                if(k<3){ k++; fx=xm? k>>1 : k&1; fz=xm? k&1 : k>>1; x=(x&~1)|(fx^nx); y=(y&~1)|(fz^nz); up=false; }
                else { if(l>0){ w=((N-2)>>l)+1; at+=w*w*2; } l++; x>>=1; y>>=1; } }
            if(up) break; } }
    if(HAS(P_WALLS)&&(fl&O_SOLID)&&!lat){ // floor and skirts close the volume so booleans and glass work
        float t=(-.5-o.y)*inv.y; if(t>tmin&&t<best&&all(abs(o.xz+t*d.xz)<=.5)){ best=t; found=true; h.part=WALL|4; }
        for(int ax=0;ax<4;ax++){ int c=ax&1?2:0; float sgn=ax&2?1:-1; float tt=(sgn*.5-o[c])*inv[c]; float3 Q=o+tt*d; float w=Q[2-c]+.5; if(tt<=tmin||tt>=best||w<0||w>1||Q.y<-.5) continue; float g=w*(N-1); int i=min(int(g),N-2); int e=sgn>0?N-1:0; uint k0= c==0? base+i*N+e : base+e*N+i, k1= c==0? k0+N : k0+1; if(Q.y>mix(s.height[k0],s.height[k1],g-i)-.5) continue; best=tt; found=true; h.part=WALL|ax; } }
    h.t=best; return found;
}
NOINLINE static bool meshHit(S s, uint root, float3 o, float3 d, float tmin, float tmax, bool any_, thread Near& h){
    float3 inv=safeInv(d); int st[48],sp=0; st[sp++]=root; bool f=false; float tn; h.t=tmax;
    while(sp>0){ Node n=s.bvh[st[--sp]]; if(!box(o,inv,n.lo.xyz,n.hi.xyz,tmin,h.t,tn)) continue; uint l=as_type<uint>(n.lo.w),c=as_type<uint>(n.hi.w);
        if(c==0){ Node a=s.bvh[l],b=s.bvh[l+1]; float ta,tb; bool ha=box(o,inv,a.lo.xyz,a.hi.xyz,tmin,h.t,ta),hb=box(o,inv,b.lo.xyz,b.hi.xyz,tmin,h.t,tb); if(ha&&hb){ bool ord=ta<tb; st[sp++]=ord?l+1:l; st[sp++]=ord?l:l+1; } else if(ha) st[sp++]=l; else if(hb) st[sp++]=l+1; continue; }
        for(uint i=l;i<l+c;i++){ uint4 T=s.tri[i]; float t; float2 z; if(!triangle(o,d,s.vert[T.x*2].xyz,s.vert[T.y*2].xyz,s.vert[T.z*2].xyz,t,z)||t<=tmin||t>=h.t) continue; f=true; h.t=t; h.part=i; if(any_) return true; } }
    return f;
}
NOINLINE static bool hitObj(S s, uint oi, float3 ro, float3 rd, float tmin, float tmax, bool any_, thread Near& h){
    device const float4* ob=s.obj+oi*OBJ; float3 o=rows(ob,ro), d=float3(dot(ob[0].xyz,rd),dot(ob[1].xyz,rd),dot(ob[2].xyz,rd)); uint kind=as_type<uint4>(ob[6]).x;
    float t=0, a, b; h.obj=oi; if(HAS(P_SOLIDS)) h.mat=oi; h.part=0;
    switch(kind){
    case K_TERRAIN: if(!((KINDS>>K_TERRAIN)&1)) return false; return terrainHit(s,ob,o,d,tmin,tmax,any_,h);
    case K_MESH: if(!((KINDS>>K_MESH)&1)) return false; return meshHit(s,as_type<uint4>(ob[6]).z,o,d,tmin,tmax,any_,h);
    case K_CUBE: if(!((KINDS>>K_CUBE)&1)) return false; return convex(o,d,CUBE,6,tmin,tmax,h);
    case K_PYRAMID: if(!((KINDS>>K_PYRAMID)&1)) return false; return convex(o,d,PYR,5,tmin,tmax,h);
    case K_SPHERE: if(!((KINDS>>K_SPHERE)&1)||!quadr(dot(d,d),dot(o,d),dot(o,o)-.25,a,b)) return false; t=a>tmin?a:b; break;
    case K_CYL: if(!((KINDS>>K_CYL)&1)) return false; { float t0=-FAR,t1=FAR; uint n0=0,n1=0; float A=dot(d.xz,d.xz),C=dot(o.xz,o.xz)-.25; if(A>1e-14){ if(!quadr(A,dot(o.xz,d.xz),C,t0,t1)) return false; } else if(C>0) return false;
        if(d.y!=0){ float y0=(-.5-o.y)/d.y,y1=(.5-o.y)/d.y; bool down=y0>y1; if(down){ float z=y0; y0=y1; y1=z; } if(y0>t0){ t0=y0; n0=down?2:1; } if(y1<t1){ t1=y1; n1=down?1:2; } } else if(abs(o.y)>.5) return false;
        if(t0>t1) return false; t=t0>tmin?t0:t1; h.part=t0>tmin?n0:n1; break; }
    case K_CONE: if(!((KINDS>>K_CONE)&1)) return false; { float yo=.5-o.y, A=dot(d.xz,d.xz)-.25*d.y*d.y, B=dot(o.xz,d.xz)+.25*yo*d.y, C=dot(o.xz,o.xz)-.25*yo*yo; t=tmax; if(quadr(A,B,C,a,b)){ float ya=o.y+a*d.y, yb=o.y+b*d.y; if(b>tmin&&b<t&&abs(yb)<=.5) t=b; if(a>tmin&&a<t&&abs(ya)<=.5) t=a; }
        float z=(-.5-o.y)/d.y; float2 P=o.xz+z*d.xz; if(z>tmin&&z<t&&dot(P,P)<=.25){ t=z; h.part=1; } break; }
    case K_TORUS: if(!((KINDS>>K_TORUS)&1)) return false; { float r=ob[7].x*.5,R=.5-r,tn; float3 e=float3(.5,r,.5); if(!box(o,safeInv(d),-e,e,tmin,tmax,tn)) return false; float len=length(d); t=tn+(tn==tmin?2e-4/len:0); float s0=sign(torusD(o+t*d,R,r)); bool on=false;
        for(int i=0;i<160&&t<tmax&&!on;i++){ float3 P=o+t*d; if(any(abs(P)>e+.01)) return false; float D=torusD(P,R,r)*s0; if(D<1e-5) on=true; else t+=max(D,4e-6)/len; } if(!on) return false; break; }
    case K_DISC: case K_SQUARE: if(!((KINDS>>K_DISC)&3)) return false; { t=-o.y/d.y; float2 P=o.xz+t*d.xz; if(!(kind==K_DISC?dot(P,P)<=.25:all(abs(P)<=.5))) return false; break; }
    case K_PLANE: if(!((KINDS>>K_PLANE)&1)) return false; t=-o.y/d.y; break;
    case K_SLAB: if(!((KINDS>>K_SLAB)&1)||d.y==0) return false; { float y0=(-.5-o.y)/d.y,y1=(.5-o.y)/d.y,lo=min(y0,y1); t=lo>tmin?lo:max(y0,y1); h.part=t==y1?2:1; break; }
    default: return false; }
    h.t=t; return t>tmin&&t<tmax;
}
// The normals, the place on the surface and the material of the closest hit.
NOINLINE static Hit look(S s, Near q, float3 ro, float3 rd){
    device const float4* ob=s.obj+q.obj*OBJ; uint k=as_type<uint4>(ob[6]).x, fl=as_type<uint4>(ob[6]).w; float3 o=rows(ob,ro), d=float3(dot(ob[0].xyz,rd),dot(ob[1].xyz,rd),dot(ob[2].xyz,rd)), P=o+q.t*d, n=float3(0,1,0), g; Hit h; h.t=q.t; h.obj=q.obj; h.uv=P.xz+.5; bool flat_=true;
    if((KINDS>>K_TERRAIN&1)&&k==K_TERRAIN){ flat_=false; int N=int(ob[7].w); uint base=as_type<uint4>(ob[6]).z;
        if(HAS(P_WALLS)&&(q.part&WALL)){ uint ax=q.part&7; g= ax==4? float3(0,-1,0) : (ax&2?1:-1)*(ax&1?float3(0,0,1):float3(1,0,0)); if(ax<4) h.uv=float2((ax&1?P.x:P.z)+.5,P.y+.5); n=g; }
        else { bool side=q.part&1, lat=fl&O_LATTICE; float sy=lat?(side?-.5:.5):1; int c=q.part>>2; bool tr=q.part&2; float3 p[4]; corners(s,base,N,c%N,c/N,sy,lat?0:-.5,p); g=tr? cross(p[1]-p[3],p[2]-p[3]) : cross(p[2]-p[0],p[1]-p[0]); g=normalize(g); if((g.y<0)!=side) g=-g; n=g;
            if(fl&O_SMOOTH){ float cell=1.0/(N-1); float2 e0=clamp(h.uv*(N-1),0.0,float(N-1)-1e-3); int2 i=int2(e0); float2 f=e0-float2(i), gr=0; for(int c2=0;c2<4;c2++){ int2 j=i+int2(c2&1,c2>>1); int2 m=max(j-1,0),M=min(j+1,N-1); float2 e=float2((s.height[base+j.y*N+M.x]-s.height[base+j.y*N+m.x])/((M.x-m.x)*cell),(s.height[base+M.y*N+j.x]-s.height[base+m.y*N+j.x])/((M.y-m.y)*cell)); gr+=e*((c2&1)?f.x:1-f.x)*((c2>>1)?f.y:1-f.y); }
                n=normalize(float3(-gr.x*abs(sy),1,-gr.y*abs(sy))); if(side) n.y=-n.y; } } }
    else if((KINDS>>K_MESH&1)&&k==K_MESH){ flat_=false; uint4 T=s.tri[q.part]; float3 v0=s.vert[T.x*2].xyz,v1=s.vert[T.y*2].xyz,v2=s.vert[T.z*2].xyz; float t; float2 z=0; triangle(o,d,v0,v1,v2,t,z); g=normalize(cross(v1-v0,v2-v0)); float w=1-z.x-z.y; float4 a=s.vert[T.x*2+1],b=s.vert[T.y*2+1],c2=s.vert[T.z*2+1]; float3 sn=a.xyz*w+b.xyz*z.x+c2.xyz*z.y; n=(fl&O_SMOOTH)&&dot(sn,sn)>1e-6?normalize(sn):g; if(dot(n,g)<0) n=-n; h.uv=float2(s.vert[T.x*2].w*w+s.vert[T.y*2].w*z.x+s.vert[T.z*2].w*z.y,a.w*w+b.w*z.x+c2.w*z.y); }
    else switch(k){
        case K_SPHERE: n=normalize(P); break;
        case K_CYL: n= q.part? float3(0,q.part==1?-1:1,0) : normalize(float3(P.x,0,P.z)); break;
        case K_CONE: n= q.part? float3(0,-1,0) : normalize(float3(P.x,.25*(.5-P.y),P.z)); break;
        case K_CUBE: n=CUBE[q.part].xyz; break;
        case K_PYRAMID: n=PYR[q.part].xyz; break;
        case K_TORUS: { float2 c=normalize(P.xz)*(.5-ob[7].x*.5); n=normalize(P-float3(c.x,0,c.y)); break; }
        case K_SLAB: n.y=q.part==1?-1:1; }
    if(flat_){ g=n; float3 m=abs(n);
        if(k==K_SPHERE||k==K_TORUS) h.uv=float2(atan2(P.z,P.x)/(2*M_PI_F)+.5,k==K_SPHERE?asin(clamp(P.y*2,-1.0,1.0))/M_PI_F+.5:atan2(n.y,1-2*length(P.xz)*.5)/(2*M_PI_F)+.5);
        else if((k==K_CYL||k==K_CONE)&&m.y<.9) h.uv=float2(atan2(P.z,P.x)/(2*M_PI_F)+.5,P.y+.5);
        else if(m.y<max(m.x,m.z)) h.uv= m.x>m.z? P.zy+.5 : P.xy+.5; }
    h.front=dot(g,d)<0; // geometric side in local space, valid under any affine transform
    h.n=normalize(ob[0].xyz*n.x+ob[1].xyz*n.y+ob[2].xyz*n.z); h.g=normalize(ob[0].xyz*g.x+ob[1].xyz*g.y+ob[2].xyz*g.z); h.matObj=q.obj;
    if(HAS(P_SOLIDS)){ h.matObj=q.mat&~(GROUP|ENTER|CUT); if(q.mat&GROUP) h.front=q.mat&ENTER; if(q.mat&CUT){ h.n=-h.n; h.g=-h.g; } }
    return h;
}
// Boolean groups: walk surface crossings, tracking which solids contain the ray. Entries are in post-order: (object|~0, slot, op, parentSlot).
NOINLINE static bool csg(S s, uint first, uint n, float3 o, float3 d, float tmin, float tmax, thread Near& h){
    float next[24]; bool in[24]; Near q; n=min(n,24u);
    for(uint i=0;i<n;i++){ uint4 e=s.item[first+i]; in[i]=false; next[i]=FAR; if(e.x!=~0u&&hitObj(s,e.x,o,d,tmin,FAR,false,q)){ next[i]=q.t; in[i]=!look(s,q,o,d).front; } }
    bool was=false;
    for(int step=-1;step<96;step++){
        uint k=0; float t=FAR;
        if(step>=0){ for(uint i=0;i<n;i++) if(next[i]<t){t=next[i];k=i;} if(t>=tmax) return false;
            if(!hitObj(s,s.item[first+k].x,o,d,t-max(1e-5,t*2e-6),FAR,false,q)){ next[k]=FAR; in[k]=false; } else { in[k]=look(s,q,o,d).front; Near z; next[k]=hitObj(s,s.item[first+k].x,o,d,q.t+max(2e-5,q.t*4e-6),FAR,false,z)?z.t:FAR; } }
        uint pos=0,neg=0; // one bit per group slot
        for(uint i=0;i<n;i++){ uint4 e=s.item[first+i]; uint b=1u<<e.w; bool v= e.x!=~0u? in[i] : ((pos>>e.y)&1)&&!((neg>>e.y)&1);
            if(e.z==3){ if(!v) neg|=b; } else if(v){ if(e.z==2) neg|=b; else pos|=b; } } // missing an intersect solid removes the point
        bool now=(pos&1)&&!(neg&1);
        if(step<0){ was=now; continue; }
        if(now!=was){ uint4 e=s.item[first+k]; h=q; h.mat=GROUP|(now?ENTER:0)|(e.z==2? CUT|as_type<uint>(s.obj[e.x*OBJ+8].w) : e.x); return true; }
    }
    return false;
}
// The flags of an object or a group say if this search can leave it out. An object that casts no shadow has neither flag.
static bool wanted(uint fl, uint want){ return want==SEEN||(fl&(want==BLOCKER?O_BLOCKS:O_CLEAR)); }
NOINLINE static bool closest(S s, float3 o, float3 d, float tmin, float tmax, uint want, thread Near& h){
    bool f=false, any_=want==BLOCKER, flat_=true; h.t=tmax; uint st[96]; /* in memory: a list this long does not take registers */ int sp=0; float tn; Near q;
    bool few=want==FILTER&&!HAS(P_FILTERTREE); uint i=0, end=s.u.counts.y; if(!few&&s.u.counts.x) st[sp++]=0; // the planes without end first, then the leaves of the tree
    while(true){
        if(i==end&&flat_&&few){ i=0; end=s.u.counts.x; flat_=false; }
        if(i==end){ bool leaf=false; flat_=false; float3 inv=safeInv(d); // not kept during the search inside an object
           
            while(sp>0&&!leaf){ Node n=s.top[st[--sp]]; if(!box(o,inv,n.lo.xyz,n.hi.xyz,tmin,h.t,tn)) continue; uint l=as_type<uint>(n.lo.w),c=as_type<uint>(n.hi.w); if(c){ i=l; end=l+c; leaf=true; break; }
                Node a=s.top[l],b=s.top[l+1]; float ta,tb; bool ha=box(o,inv,a.lo.xyz,a.hi.xyz,tmin,h.t,ta),hb=box(o,inv,b.lo.xyz,b.hi.xyz,tmin,h.t,tb); bool ord=ta<tb; if(ha&&hb){ st[sp++]=ord?l+1:l; st[sp++]=ord?l:l+1; } else if(ha) st[sp++]=l; else if(hb) st[sp++]=l+1; }
            if(!leaf) break; }
        uint4 it= flat_? uint4(s.plane[i],0,as_type<uint4>(s.obj[s.plane[i]*OBJ+6]).w,0) : s.item[i]; i++; if(!wanted(it.z,want)) continue;
        if((HAS(P_SOLIDS)&&it.y!=0? csg(s,it.x,it.y,o,d,tmin,h.t,q) : hitObj(s,it.x,o,d,tmin,h.t,any_,q))&&q.t<h.t){ if(any_) return true; h=q; f=true; } }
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
// How much of a channel comes from texture i. Two textures together share it by height, or by the alpha of the third.
static float part(uint src, int i, float alt, float third){ src&=SLOTS; if((src&3)==3){ float m=(src&4)? third : alt; return i==0? m : i==1? 1-m : 0; } return src!=0&&i==int(ctz(src))? 1 : 0; }
NOINLINE static Mat material(S s, uint oi, float3 pw, float3 n, float2 uv, float3 rd, float dist, bool wantBump, bool thin){
    device const float4* ob=s.obj+oi*OBJ; device const float4* m=s.mat+as_type<uint4>(ob[6]).y*MAT; bool plain=s.u.flags.y&F_NOTEX; Mat r;
    uint4 a=as_type<uint4>(m[9]),b=as_type<uint4>(m[10]),f=as_type<uint4>(m[12]),c4=uint4(m[3].w,m[4].w,m[5].w,m[6].w); uint c=as_type<uint4>(m[11]).x; uint2 c2=uint2(m[7].w,m[8].w); int4 ti=as_type<int4>(m[13]);
    if(!HAS(P_TEXTURES)||plain||(thin&&!HAS(P_FILTERTEX))){ a=b=c4=0; c=0; c2=0; } if(thin){ a=c4=0; b=uint4(0,b.y,0,0); c2.y=0; } // a shadow only needs what the light goes through
    #define V(x,src) (src? 0 : (x))
    r.diff=V(m[0].x,a.x); r.amb=V(m[0].y,a.y); r.spec=V(m[0].z,a.z); r.metal=V(m[0].w,a.w); r.bump=m[1].x; r.trans=V(m[1].y,b.y); r.refl=V(m[1].z,b.z); r.ior=b.w? 1 : m[1].w; r.dens=V(m[2].x,c); r.edge=m[2].y; r.fuzzy=m[2].z; r.quality=m[2].w;
    r.dc=V(m[3].xyz,c4.x); r.ac=V(m[4].xyz,c4.y); r.sc=V(m[5].xyz,c4.z); r.hc=V(m[6].xyz,c4.w); r.tc=V(m[7].xyz,c2.x); r.vc=V(m[8].xyz,c2.y);
    #undef V
    r.mode=HAS(P_MODES)?f.x:0; r.mods=f.y; r.vol=HAS(P_VOLUMES)&&f.z; r.n=n; if(plain){ r.trans= r.vol?0:min(r.trans,0.0); r.refl=0; r.vol=false; r.mode=0; }
    uint used=a.x|a.y|a.z|a.w|b.x|b.y|b.z|b.w|c|c4.x|c4.y|c4.z|c4.w|c2.x|c2.y; if(!HAS(P_TEXTURES)||used==0) return r;
    bool endless=as_type<uint4>(ob[6]).x>=K_PLANE, bumpy=HAS(P_BUMP)&&wantBump&&b.x&&r.bump!=0; // infinite objects have no useful object space
    float3 sc=float3(length(float3(ob[3].x,ob[4].x,ob[5].x)),length(float3(ob[3].y,ob[4].y,ob[5].y)),length(float3(ob[3].z,ob[4].z,ob[5].z))), rr=reflect(rd,n);
    float e=max(dist*7e-4,2e-4*length(sc)); float3 t1=normalize(abs(n.y)<.9?cross(n,float3(0,1,0)):cross(n,float3(1,0,0))),t2=cross(n,t1), g=0;
    // the first two rounds find the bump a step to each side, the last one everything at the point itself
    for(int k=bumpy?0:2;k<3;k++){ bool last=k==2; float3 t=k==0?t1:t2, q=last?pw:pw+t*e, l=endless?q*.02:rows(ob,q); float2 u=last?uv:uv+float2(dot(ob[0].xyz,t),dot(ob[2].xyz,t))*e;
        TexCtx x; x.n=n; x.alt=saturate((q.y-s.u.world.y)/max(s.u.world.x-s.u.world.y,1e-3)); float alt=saturate((pw.y-s.u.world.y)/max(s.u.world.x-s.u.world.y,1e-3)), third=0, bump=0; uint want=last?used:b.x;
        for(int j=0;j<4;j++){ int i=(j+2)&3; if(!((want&SLOTS)>>i&1)||ti[i]<0) continue; // the third comes first, because it can mix the other two
            uint4 mm=as_type<uint4>(m[14+i]); float2 w; float3 v=mapP(mm.x,l,q,n,u,sc,rr,w); device const float4* place=m+18+i*3;
            v=rows(place,v); w=rows(place,float3(w-0.5*(mm.y&4?1:0),0)).xy+0.5*(mm.y&4?1:0); if(mm.y&1) w=1-abs(fract(w*.5)*2-1);
            TexOut o=evalTex(s,ti[i],v,w,x); if((mm.y&2)&&any(w!=fract(w))) o.a=0; if(mm.y&8) o.col*=o.a; if(i==2) third=o.a;
            #define W(src) part(src,i,alt,third)
            bump+=W(b.x)*o.bump; if(!last) continue;
            r.diff+=W(a.x)*o.a; r.amb+=W(a.y)*o.a; r.spec+=W(a.z)*o.a; r.metal+=W(a.w)*o.a; r.trans+=W(b.y)*o.a; r.refl+=W(b.z)*o.a; r.ior+=W(b.w)*o.a; r.dens+=W(c)*o.a;
            r.dc+=W(c4.x)*o.col; r.ac+=W(c4.y)*o.col; r.sc+=W(c4.z)*o.col; r.hc+=W(c4.w)*o.col; r.tc+=W(c2.x)*o.col; r.vc+=W(c2.y)*o.col;
            #undef W
        }
        g+= last? -(t1+t2)*bump/e : t*bump/e; }
    if(bumpy){ r.n=normalize(n-g*r.bump*2.5); if((r.mods&M_BLUR)) r.n=normalize(mix(r.n,n,saturate(dist/600))); if(dot(r.n,rd)*dot(n,rd)<0) r.n=n; }
    return r;
}

// ---------- sky ----------
NOINLINE static float cloudDensity(S s, float2 xz, bool cumulus){
    constant U& u=s.u; float2 q=xz*0.0012*u.cloudA.z+u.cloudB.w*float2(0.05,0.03); int ti=cumulus?u.cloudTex.x:u.cloudTex.y; float v;
    if(HAS(P_CLOUDTEX)&&ti>=0){ TexCtx k; k.n=float3(0,1,0);k.alt=0; v=evalTex(s,ti,float3(q.x,0,q.y),q,k).a; }
    else { float3 p=cumulus? float3(q.x,u.cloudB.w*.05,q.y) : float3(q.x*.5,0,q.y*2.2); p+=u.cloudB.z*(soft(cumulus?p*1.7:p)-.5)*(cumulus?1:1.5); v=billow(cumulus?p*1.4:p,cumulus?6:5,!cumulus); }
    float cov=u.cloudA.x; return saturate((v-(1-cov)*(cumulus?.78:.95))*(1.5+u.cloudA.w*4)); }
static float cloudShadow(S s, float3 p){ constant U& u=s.u; if(!HAS(P_CUMULUS|P_STRATUS)||u.cloudB.x+u.cloudB.y==0||u.sunDir.y<.02||(u.flags.y&F_NOTEX)) return 1; float t=(u.cloudA.y-p.y)/u.sunDir.y; if(t<0) return 1; float2 q=p.xz+u.sunDir.xz*t; float d=0; for(int k=0;k<2;k++) if(k? HAS(P_STRATUS)&&u.cloudB.y>0 : HAS(P_CUMULUS)&&u.cloudB.x>0) d=max(d,cloudDensity(s,q,k==0)*(k?.35:.85)); return 1-d*u.ambient.w; }
static float3 dome(constant U& u, float3 d){
    float mode=u.skyCol.w; if(mode==3) return u.skyCol.xyz; float up=max(d.y,0.0); float3 z=u.skyCol.xyz,h=u.horizCol.xyz; float sy=u.sunDir.y;
    if(mode<2){ float day=smoothstep(-.12,.35,sy), set=exp(-pow(sy*5,2.0)); z=mix(z*.035+float3(.004,.006,.018),z,day); h=mix(h*.05,h,day); float az=.5+.5*dot(normalize(d.xz+1e-5),normalize(u.sunDir.xz+1e-5)); h=mix(h,mix(float3(.75,.3,.22),float3(1.3,.62,.2),az),set*.85*(0.35+.65*az)); z=mix(z,z*float3(.75,.62,.9),set*.5); if(mode==1){z*=.45;h*=.6;} }
    float3 c=mix(h,z,pow(up,.45)); float g=max(dot(d,u.sunDir.xyz),0.0); if(u.sunDir.w>0) c+=u.haloCol.xyz*u.haloCol.w*(pow(g,8.0)*.22+pow(g,64.0)*.4)*smoothstep(-.2,.05,sy); return c; }
static float disc(float3 d, float3 c, float r, float soft){ float a=acos(clamp(dot(d,c),-1.0,1.0)); return 1-smoothstep(r*(1-soft),r*(1+soft*.5),a); }
NOINLINE static float3 sky(S s, float3 o, float3 d, bool bodies){
    constant U& u=s.u; float3 c=dome(u,d); if(u.skyCol.w==3) return c; float vis=1; float3 cl=0;
    if(HAS(P_CUMULUS|P_STRATUS)&&d.y>.004&&u.cloudB.x+u.cloudB.y>0&&!(u.flags.y&F_NOTEX)){ float3 oo=u.cloudTex.w?float3(0,0,0):o; float fade=smoothstep(.004,.12,d.y), day=smoothstep(-.15,.2,u.sunDir.y);
        float thin=0,puff=0,occ=0; float2 q=0; // the high clouds, the low ones, and the low ones a step towards the sun, which shade them
        for(int k=0;k<3;k++){ if(k==0? !(HAS(P_STRATUS)&&u.cloudB.y>0) : !(HAS(P_CUMULUS)&&u.cloudB.x>0)||(k==2&&puff<=0)) continue;
            if(k==0) q=(oo+d*((u.cloudA.y*2.2-min(oo.y,u.cloudA.y))/d.y)).xz; else if(k==1) q=(oo+d*((u.cloudA.y-min(oo.y,u.cloudA.y*.98))/d.y)).xz; else q+=normalize(u.sunDir.xz+1e-5)*(90/max(u.cloudA.z,.05));
            float v=cloudDensity(s,q,k>0); if(k==0) thin=v; else if(k==1) puff=v; else occ=v*.6+puff*.35; }
        if(HAS(P_STRATUS)&&u.cloudB.y>0){ float a=thin*fade*.8; cl+=vis*a*u.cloudColS.xyz*(mix(.06,1.0,day)*mix(float3(1),u.sunCol.xyz,.5)); vis*=1-a; }
        if(HAS(P_CUMULUS)&&u.cloudB.x>0){ float a=puff; float3 lit=mix(u.cloudColC.xyz*u.sunCol.xyz*1.15,u.cloudColC.xyz*.62*mix(float3(.7,.75,.9),u.ambient.xyz,.5),saturate(occ)); float edge=pow(max(dot(d,u.sunDir.xyz),0.0),12.0)*(1-a)*.8; lit=lit*mix(.05,1.0,day)+u.sunCol.xyz*edge*a; a*=fade; float A=1-a; cl=cl*A+lit*a; vis*=A; } }
    float3 b=0; if(bodies){ float big=1+u.fx2.w*2.2*(1-smoothstep(0.0,.45,abs(u.sunDir.y)));
        if(u.sunDir.w>0){ float k=disc(d,u.sunDir.xyz,.0095*big,.25); b+=u.sunCol.xyz*k*3*u.sunCol.w; }
        float night=1-smoothstep(-.12,.08,u.sunDir.y); if(HAS(P_NIGHT)&&u.fx.z>0&&night>0&&d.y>0){ float3 p=d*160; float3 q=cells(p,0); float r=h3(int3(q.z*9999,1,2)); b+=night*u.fx.z*smoothstep(.16,.02,q.x)*step(.55,r)*r*r*float3(.9+.2*q.z,.95,1.15-.25*q.z)*1.4; }
        if(HAS(P_NIGHT)&&u.fx.w>0&&night>0) for(int i=0;i<4;i++){ float a=h3(int3(i,7,int(u.world.w)))*6.283, e=.25+h3(int3(i,8,1))*.7; float3 cd=normalize(float3(cos(a),e,sin(a))), tl=normalize(cross(cd,float3(.3,1,.2*i))); float al=dot(d-cd,tl), ac=length(d-cd-tl*al); if(al>0&&al<.16) b+=night*u.fx.w*exp(-ac*ac/(1e-6+al*al*.012))*(1-al/.16)*float3(.7,.85,1); }
        float mr=.021*u.moon.z*big; float ma=acos(clamp(dot(d,u.moonDir.xyz),-1.0,1.0)); if(ma<mr*1.3){ float cov=disc(d,u.moonDir.xyz,mr,.02+u.moon.x*.35); float3 X=normalize(cross(float3(0,1,0),u.moonDir.xyz)),Y=cross(u.moonDir.xyz,X); float2 q=float2(dot(d,X),dot(d,Y))/mr; float z=sqrt(max(1-dot(q,q),0.0)); float ph=u.moonDir.w*6.2832; float3 L=float3(sin(ph),0,-cos(ph)); float lit=smoothstep(-.03,.12+u.moon.x*.3,dot(float3(q,z),L)); float crater=.72+.4*(billow(float3(q*3,z*3),4,false)-.35); float3 mc=float3(1,.97,.9)*crater*(lit+u.moon.y*.18); c=mix(c,c*(1-night)+mc*mix(.25,1.0,night),cov*mix(.35,1.0,night)); }
        if(HAS(P_RING)&&u.fx2.x>0) for(int w=0;w<2;w++){ float3 k=w?u.moonDir.xyz:u.sunDir.xyz; if((w==0)!=(u.sunDir.y>-.05)) continue; float a=acos(clamp(dot(d,k),-1.0,1.0)); float3 rc=w?float3(.7,.8,1):u.sunCol.xyz; b+=rc*u.fx2.x*.5*exp(-pow((a-u.fx2.y)*38,2.0)); if(u.fx2.z>0) b+=rc*u.fx2.x*.25*exp(-pow((a-u.fx2.y*1.8)*34,2.0)); }
        if(HAS(P_RAINBOW)&&u.fx.x>0&&u.sunDir.y>0){ float a=acos(clamp(dot(d,-u.sunDir.xyz),-1.0,1.0)); float w=(a-u.fx.y)/.045; if(abs(w)<1.4) b+=u.fx.x*.35*hsv(float3(saturate(.5-.5*w)*-.78+.78,.85,1))*exp(-w*w*2.2); float w2=(a-u.fx.y*1.27)/.07; b+=u.fx.x*.1*hsv(float3(saturate(.5+.5*w2)*-.78+.78,.7,1))*exp(-w2*w2*3)*step(abs(w2),1.6); } }
    return (c+b)*vis+cl; }
struct Air { float3 keep, add; };  // the colour behind it becomes c*keep+add
NOINLINE static Air atmosphere(S s, float3 o, float3 d, float t, bool isSky){
    constant U& u=s.u; Air r={float3(1),float3(0)}; if((u.flags.y&(F_NOTEX|F_NOATMO))||u.skyCol.w==3||(u.haze.x<=0&&u.fog.x<=0)) return r; float day=smoothstep(-.2,.15,u.sunDir.y); float T=min(t,2.5e4);
    float3 base=dome(u,normalize(float3(d.x,.02,d.z)));
    if(u.haze.x>0){ float hgt=max(u.haze.y,1.0); float k=exp(-max(o.y,0.0)/(hgt*40)); float D=isSky? 9000/(1+max(d.y,0.0)*60/ max(hgt*.02,.1)) : T; float3 e=exp(-D*u.haze.x*k*2.2e-4*u.persp.xyz); float3 hc=mix(u.hazeCol.xyz*mix(.05,1.0,day),base,.35+.65*u.haze.z); r.keep=e; r.add=hc*(1-e); }
    if(HAS(P_FOG)&&u.fog.x>0){ float H=max(u.fog.y,.05); float a=o.y/H,b=d.y/H; float dens=u.fog.x*u.fog.x*.05; float od= abs(b*T)<1e-3? exp(-max(a,-20.0))*T : exp(-max(a,-20.0))*(1-exp(-clamp(b*T,-20.0,60.0)))/b; if(u.fog.w>0&&!(isSky&&d.y>.2)){ float3 p=(o+d*min(T,300.0))*.012*u.fog.w; od*=.35+1.3*billow(p,3,false); } float f=exp(-max(od,0.0)*dens); float3 fc=mix(u.fogCol.xyz*mix(.05,1.0,day),base,u.fog.z); r.keep*=f; r.add=mix(fc,r.add,f); }
    return r; }

// ---------- lighting ----------
constant uint CROSSINGS=6; // Kernel.crossings in Programs.swift
// How much light gets through the next surface. True if there may be more to cross.
NOINLINE static bool filterStep(S s, float3 p, float3 d, float maxT, uint self, thread float& t, thread float3& T){
    Near q; if(!closest(s,p,d,t,maxT,FILTER,q)) return false; t=q.t+max(1e-3,q.t*1e-5); Hit h=look(s,q,p,d);
    device const float4* m=s.mat+as_type<uint4>(s.obj[h.matObj*OBJ+6]).y*MAT; uint4 f=as_type<uint4>(m[12]); if(!(f.y&M_CAST)||(h.obj==self&&!(f.y&M_SELF))) return true;
    if((s.u.flags.y&F_NOTEX)||(as_type<uint4>(s.obj[h.matObj*OBJ+6]).w&O_BLOCKS)) { T=0; return false; }
    float3 pw=p+d*h.t; Mat a=material(s,h.matObj,pw,h.n,h.uv,d,h.t,false,true); if(a.vol){ Near e; float len=h.front&&hitObj(s,h.obj,p,d,t,maxT,false,e)? e.t-h.t : h.t; T*=a.mode==2?1:exp(-a.dens*min(len,400.0)*.05); if(h.front) t=h.t+len+1e-3; }
    else if(a.mode==1&&a.trans>.99) return true; else if(a.mode==3||(a.mods&M_ADD)) return true; else if(a.mode==2) T*=1-pow(abs(dot(d,h.n)),2.0)*(1-a.trans); else T*=a.trans*mix(float3(1),a.tc,.5);
    if(max3(T.x,T.y,T.z)<.004) { T=0; return false; }
    return true; }
NOINLINE static float3 filtered(S s, float3 p, float3 d, float maxT, uint self){
    float3 T=1; float t=0; for(uint i=0;i<CROSSINGS;i++) if(!filterStep(s,p,d,maxT,self,t,T)) break;
    return T; }
NOINLINE static float3 shadowRay(S s, float3 p, float3 d, float maxT, uint self){
    Near h; if(!(s.u.flags.y&F_SHADOWS)) return 1; if(closest(s,p,d,0,maxT,BLOCKER,h)) return 0; return HAS(P_CLEAR)? filtered(s,p,d,maxT,self) : float3(1); }
// light record: 0 pos,kind | 1..3 inverse rows | 4 col,intensity | 5 falloff,range,softness,cast | 6 tex, flags, visible, density | 7,8 fwd dir / spare
NOINLINE static float3 lightAt(S s, uint i, float3 p, thread float3& L, thread float& dist){
    device const float4* l=s.light+i*LIGHT; float3 v=l[0].xyz-p; dist=length(v); L=v/max(dist,1e-6); uint kind=uint(l[0].w); float3 q=rows(l+1,p); float3 dir=l[7].xyz; float k=1; float2 uv=q.xy;
    if(kind==0) uv=float2(atan2(L.z,L.x)/(2*M_PI_F)+.5,asin(clamp(L.y,-1.0,1.0))/M_PI_F+.5);
    else if(kind<=2){ if(q.y>.5) return 0; float r=.5*(.5-q.y); float2 z=q.xz/max(r,1e-5); float m=kind==1?length(z):max(abs(z.x),abs(z.y)); k=1-smoothstep(1-l[5].z,1.0,m); uv=z*.5+.5; }
    else { if(q.y>.5) return 0; float m=kind==3?max(abs(q.x),abs(q.z))*2:length(q.xz)*2; k=1-smoothstep(1-l[5].z*.999,1.0,m); uv=q.xz+.5; L=-dir; dist=(.5-q.y)*l[7].w; }
    if(k<=0) return 0; float f=1; uint fo=uint(l[5].x); float rr=max(l[5].y,.01); if(fo==1) f=rr/(rr+dist); else if(fo==2) f=rr*rr/(rr*rr+dist*dist); else if(fo==3) f=1-smoothstep(rr*.6,rr,dist);
    float3 c=l[4].xyz*l[4].w*f*k; int ti=as_type<int>(l[6].x); if(HAS(P_GELS)&&ti>=0){ TexCtx c2; c2.n=float3(0,1,0);c2.alt=0; c*=evalTex(s,ti,float3(uv*2,0),uv,c2).col; } return c; }
NOINLINE static float3 visibleLights(S s, float3 o, float3 d, float t, float jit){
    float3 c=0; for(uint i=0;i<s.u.counts.z;i++){ device const float4* l=s.light+i*LIGHT; float den=l[6].z; if(den<=0) continue; float rr=max(l[5].y,1.0); float tc=dot(l[0].xyz-o,d); float a=max(0.0,tc-rr*2.5),b=min(t,tc+rr*2.5); if(b<=a) continue; int N=28; float st=(b-a)/N; bool sh=l[6].w>0; for(int k=0;k<N;k++){ float3 p=o+d*(a+(k+jit)*st); float3 L; float D; float3 q=lightAt(s,i,p,L,D); if(max3(q.x,q.y,q.z)<.003) continue; if(sh) q*=shadowRay(s,p,L,D,~0u); c+=q*st*den*.02*(uint(l[0].w)==0? 1/(1+D*D/(rr*rr*.06)) : 1); } } return c; }

// ---------- paths ----------
// Every kernel does one part of the work for all paths and leaves the result in memory for the next one. One kernel for everything needs so many registers that a tenth of the threads fit in the GPU.
constexpr constant float SPLIT=.1, FAINT=.01, DARK=5e-4;
static float most(float3 w){ return max3(w.x,w.y,w.z); }
constant int DEEP=6, LONG=40;           // rays that can wait in a path, and the most a path follows
struct Ray { packed_float3 o,d,w; int depth; };
struct Path { packed_float3 sum; int waiting, bounces; uint pixel, sample, seed; float jit; };
// Job rounds the path count up to a multiple of 64. Neighbouring threads read neighbouring paths and rays at the same depth.
constant uint LANES=64;
struct Kept { Path path[LANES]; Ray wait[DEEP*LANES]; };
#define PATH(i) paths[(i)/LANES].path[(i)%LANES]
#define WAIT(i) (paths[(i)/LANES].wait+(i)%LANES)
struct Seen { Ray ray; float t; packed_float3 n,g; packed_float2 uv; uint obj, matObj, what; };  // what the ray of this round hit
struct Lit { packed_float3 n,dif,spc; float gl, cloud; uint recv; };                             // what the light of the sun and the lights becomes there
struct Dim { packed_float3 o,d,add; float far; uint self, path; packed_float3 through; float t; };                               // light on its way to a path, if nothing stands between
static_assert(sizeof(Kept)==276*LANES&&sizeof(Seen)==88&&sizeof(Lit)==48&&sizeof(Dim)==64,"PathMemory.swift reserves this much for each path");
enum { NOTHING=0, BACK, FRONT };
constant uint NONE=~0u;
static void push(thread Path& a, device Ray* wait, float3 o, float3 d, float3 w, int depth){ Ray r; r.o=o; r.d=d; r.w=w; r.depth=depth; wait[a.waiting++*LANES]=r; }

struct Chunk { uint4 region, work; };       // Job.swift: x, y, width, height in pixels | rays to start, bounces for each thread, 1 = take the pixels from the list, 1 = also add up the odd samples
constant uint B=8;                          // pixels next to each other do similar work, so the picture goes in blocks of B by B
static uint2 place(constant U& u, constant Chunk& c, device const uint* list, uint i, uint bs){
    if(c.work.z){ uint k=list[i]; return uint2(k%u.size.x,k/u.size.x); }
    uint across=(c.region.z+B*bs-1)/(B*bs), b=i/(B*B), k=i%(B*B); return c.region.xy+(uint2(b%across,b/across)*B+uint2(k%B,k/B))*bs; }
static bool inside(constant Chunk& c, uint2 p){ return all(p>=c.region.xy)&&all(p<c.region.xy+c.region.zw); }
// The ray from the camera through a sample of a pixel. False outside the region.
static bool start(constant U& u, constant Chunk& c, uint pixels, device const uint* list, uint i, thread Path& a, thread Ray& r){
    uint bs=max(u.flags.w,1u), n=u.size.z+i/pixels; uint2 px=place(u,c,list,i%pixels,bs); if(!inside(c,px)) return false;
    a.waiting=0; a.bounces=0; a.sum=0; a.pixel=px.y*u.size.x+px.x; a.sample=n; a.seed=hash(px.x+hash(px.y+n*7919u)); a.jit=hash(a.seed)*UNIT; float2 j=.5; if(u.flags.y&F_AA) j=fract(float2(n*.7548776662,n*.5698402910)+.5);
    float2 q=(float2(px)+(bs>1?float2(bs)*.5:j))/float2(u.size.xy)*2-1; q.y=-q.y; float asp=float(u.size.x)/u.size.y; float3 o=u.camPos.xyz,d;
    if(u.size.w==2){ float t=q.x*M_PI_F; float y=q.y*M_PI_F/asp; d=normalize(u.camZ.xyz*cos(t)+u.camX.xyz*sin(t)+u.camY.xyz*tan(clamp(y,-1.5,1.5))); }
    else if(u.size.w==1){ o+=(u.camX.xyz*q.x*asp+u.camY.xyz*q.y)*u.camZ.w; d=u.camZ.xyz; }
    else d=normalize(u.camZ.xyz+(u.camX.xyz*q.x*asp+u.camY.xyz*q.y)*u.camZ.w);
    r.o=o; r.d=d; r.w=1; r.depth=0; return true; }
static void add(device float4* to, uint i, float3 c){ device atomic_float* f=(device atomic_float*)(to+i); for(int k=0;k<4;k++) atomic_fetch_add_explicit(f+k,k<3?c[k]:1.0,memory_order_relaxed); }
static void keep(constant U& u, constant Chunk& c, device float4* accum, device float4* odd, thread Path& a){
    float3 v=a.sum; if(any(isnan(v))||any(isinf(v))) v=0; uint bs=max(u.flags.w,1u); bool half_=c.work.w!=0;
    if(bs>1||u.size.z==0){ uint2 px=uint2(a.pixel%u.size.x,a.pixel/u.size.x); for(uint y=0;y<bs;y++)for(uint x=0;x<bs;x++){ uint2 z=px+uint2(x,y); if(all(z<u.size.xy)){ uint i=z.y*u.size.x+z.x; accum[i]=float4(v,1); if(half_) odd[i]=0; } } }
    else { add(accum,a.pixel,v); if(half_&&(a.sample&1)) add(odd,a.pixel,v); } }
#define ARGS constant U& u [[buffer(0)]], device const float4* obj [[buffer(1)]], device const float4* mat [[buffer(2)]], device const float4* tex [[buffer(3)]], device const float4* light [[buffer(4)]], \
    device const uint4* item [[buffer(5)]], device const Node* top [[buffer(6)]], device const Node* bvh [[buffer(7)]], device const float4* vert [[buffer(8)]], device const uint4* tri [[buffer(9)]], device const float* height [[buffer(10)]], device const uint* plane [[buffer(11)]], \
    device float4* accum [[buffer(12)]], constant Chunk& c [[buffer(13)]], device Kept* paths [[buffer(18)]], constant uint4& pass [[buffer(19)]], device atomic_uint* queue [[buffer(20)]], device Seen* seen [[buffer(21)]], device Lit* lit [[buffer(22)]], device uint* lists [[buffer(23)]], device Dim* dims [[buffer(24)]], constant int& which [[buffer(25)]], \
    texture2d_array<float> pics [[texture(0)]], uint gid [[thread_position_in_grid]]
#define SCENE S s={u,obj,mat,tex,light,item,top,bvh,vert,tri,height,plane,pics}
// The paths that need the same kernel next stand in one list, so its threads all have work. `queue` has 4 numbers for each list: the size of the indirect dispatch (3) and the length. Every light has one list of shadows and six crossings of clear surfaces.
enum { RAYS=0, HITS, MISSES, MISTS, LITS, SHADOWS, TINTS }; // Kernel in Programs.swift has the same order
#define QUEUE(name) (queue+4*(name+(name<SHADOWS?0:(1+CROSSINGS)*(which+2))))
static uint enter(device atomic_uint* q, bool in){
    uint n=simd_sum(uint(in)), first=0; if(!n) return 0;
    if(simd_is_first()){ first=atomic_fetch_add_explicit(q+3,n,memory_order_relaxed); atomic_fetch_max_explicit(q,(first+n+63)/64,memory_order_relaxed); }
    return simd_broadcast_first(first)+simd_prefix_exclusive_sum(uint(in)); }
#define LINE(name,path,in) { bool in_=in; uint at_=enter(QUEUE(name),in_); if(in_) lists[name*pass.z+at_]=path; }
#define PICK(name) if(gid>=atomic_load_explicit(QUEUE(name)+3,memory_order_relaxed)) return; uint i=lists[name*pass.z+gid]; SCENE
#define SEE(name) PICK(name); Seen k=seen[i]; float3 ro=k.ray.o, rd=k.ray.d, rw=k.ray.w
static void give(device Path& k, float3 c){ k.sum=float3(k.sum)+c; }

// Takes the next ray of every path. When a path ends, its thread adds it to the picture and starts the next one, so none waits for the longest path.
kernel void aim(ARGS, device const uint* list [[buffer(14)]], device float4* odd [[buffer(15)]], device atomic_uint* next [[buffer(16)]], device const Kept* from [[buffer(17)]]){
    device Path& k=PATH(gid); device const Path& old=from[gid/LANES].path[gid%LANES]; Ray r; bool idle=true, on=false; // pass: pixels, paths that the last submission left, paths, round
    if(pass.w||gid<pass.y){ bool moved=!pass.w; int n=moved? old.waiting : k.waiting, b=moved? old.bounces : k.bounces; idle=(moved? old.pixel : k.pixel)==NONE;
        if(!idle&&(n==0||b>=LONG)){ Path a=moved?old:k; keep(u,c,accum,odd,a); idle=true; }
        if(!idle){ device Ray* wait=WAIT(gid); device const Ray* prev=from[gid/LANES].wait+gid%LANES;
            on=true; n--; r=moved? prev[n*LANES] : wait[n*LANES]; if(moved){ k=old; for(int i=0;i<n;i++) wait[i*LANES]=prev[i*LANES]; } k.waiting=n; k.bounces=b+1; } }
    uint n=simd_sum(uint(idle));
    if(n){ uint first=0; if(simd_is_first()) first=atomic_fetch_add_explicit(next,n,memory_order_relaxed); first=simd_broadcast_first(first)+simd_prefix_exclusive_sum(uint(idle));
        if(idle){ Path a; if(first<c.work.x&&start(u,c,pass.x,list,first,a,r)){ on=true; a.bounces=1; k=a; } else k.pixel=NONE; } }
    if(on) seen[gid].ray=r;
    if(simd_any(on)&&simd_is_first()) atomic_store_explicit(next+1,1,memory_order_relaxed);
    LINE(RAYS,gid,on);
}
// Follows the rays to whatever they hit.
kernel void trace(ARGS){
    PICK(RAYS); Ray k=seen[i].ray; float3 o=k.o, d=k.d; Near q; bool f=closest(s,o,d,0,FAR,SEEN,q), mist=false, on=u.flags.x==0;
    if(!on){ // the masks and maps: what the camera sees, without light
        uint mode=u.flags.x, id=f?as_type<uint>(obj[q.obj*OBJ+9].w):0; float y=o.y+d.y*(f?q.t:0); bool sel=f&&(as_type<uint4>(obj[q.obj*OBJ+6]).w&O_SEL);
        give(PATH(i),mode==1? float3(sel?1:0) : mode==2? float3(f?saturate(q.t/u.persp.w):1) : mode==3? float3(f?saturate((y-u.world.y)/(u.world.x-u.world.y)):0) : float3(f?float(id):0,f?q.t:-1,y)); }
    else if(f){ Hit h=look(s,q,o,d); Seen e; e.ray=k; e.t=h.t; e.n=h.n; e.g=h.g; e.uv=h.uv; e.obj=h.obj; e.matObj=h.matObj; e.what=h.front?FRONT:BACK; seen[i]=e;
        mist=HAS(P_VOLUMES)&&!(u.flags.y&F_NOTEX)&&as_type<uint4>(mat[as_type<uint4>(obj[h.matObj*OBJ+6]).y*MAT+12]).z; }
    else seen[i].what=NOTHING;
    LINE(HITS,i,on&&f&&!mist); LINE(MISSES,i,on&&!f); if(HAS(P_VOLUMES)) LINE(MISTS,i,mist);
}
// The light that the air scatters on the way: the beams of the lights and the sun in a hazy world.
kernel void beams(ARGS){
    SEE(RAYS); float3 c0=0; float jit=PATH(i).jit; bool f=k.what!=NOTHING;
    if(HAS(P_BEAMS)&&u.counts.z) c0+=rw*visibleLights(s,ro,rd,f?k.t:3000.0,jit);
    if(HAS(P_HAZYSUN)&&u.moon.w>0){ float T=min(f?k.t:800.0,800.0); int N=24; float dt=T/N; float a=0; for(int j=0;j<N;j++){ float3 p=ro+rd*(j+jit)*dt; a+=shadowRay(s,p,u.sunDir.xyz,FAR,~0u).x*cloudShadow(s,p); }
        float e=1-exp(-T*u.moon.w*.004); c0+=rw*e*(a/N)*u.sunCol.xyz*(.25+.6*pow(max(dot(rd,u.sunDir.xyz),0.0),6.0)); seen[i].ray.w=rw*(1-e*.75); }
    give(PATH(i),c0);
}
// Clouds, smoke and other materials that fill an object. The ray goes through them in small steps.
kernel void mist(ARGS){
    SEE(MISTS); Path a=PATH(i); device Ray* wait=WAIT(i); float jit=a.jit; bool front=k.what==FRONT; float3 c0=0, p=ro+rd*k.t, n=float3(k.n); if(dot(n,rd)>=0) n=-n;
    Mat m=material(s,k.matObj,p,n,k.uv,rd,k.t,true,false); float eps=max(3e-4,k.t*2e-5);
    float t0=front?k.t:0,t1=k.t; Near e; if(front) t1=hitObj(s,k.obj,ro,rd,k.t+eps,FAR,false,e)?e.t:k.t; t1=min(t1,t0+4000); int N=int(clamp(12+m.quality*84,12.0,96.0)); float dt=(t1-t0)/N; float3 T=1,acc=0; Near in; bool block=closest(s,ro+rd*(t0+eps),rd,0,t1-t0-2*eps,SEEN,in)&&in.obj!=k.obj; float lim=block?t0+in.t:t1; device const float4* ob=s.obj+k.obj*OBJ;
    for(int j=0;j<N;j++){ float t=t0+(j+jit)*dt; if(t>lim) break; float3 q=ro+rd*t; Mat v=material(s,k.matObj,q,float3(0,1,0),k.uv,rd,t,false,false); float den=v.dens; float3 lp=rows(ob,q); if(m.edge>0){ float ed=as_type<uint4>(ob[6]).x>=K_PLANE? 1-abs(lp.y)*2 : 1-2*length(lp)*(as_type<uint4>(ob[6]).x==K_CUBE?.8:1.0); den*=smoothstep(0.0,m.edge+1e-3,ed); } if(m.mods&M_VALT) den*=saturate(.5-lp.y); if(m.mods&M_VDIST) den*=exp(-t*.004); den=max(den-(m.fuzzy<0?-m.fuzzy:0),0.0)*mix(3.0,1.0,saturate(m.fuzzy)); if(den<=0) continue;
        float3 lc; if(m.mode==0) lc=v.dc; else { float3 sh=(m.mods&M_RECV)?shadowRay(s,q,u.sunDir.xyz,FAR,(m.mods&M_SELF)?~0u:k.obj):1; lc=v.dc*(u.sunCol.xyz*u.sunDir.w*sh*smoothstep(-.03,.1,u.sunDir.y)*(m.mode==1?.9*v.diff:1.2)+(m.mode==1?u.ambient.xyz*(.25+v.amb*.5):0)); for(uint w=0;w<u.counts.z;w++){ float3 L; float D; float3 q2=lightAt(s,w,q,L,D); if(max3(q2.x,q2.y,q2.z)>.004) lc+=v.dc*q2*((m.mods&M_RECV)?shadowRay(s,q,L,D,k.obj):1); } }
        float3 e2=exp(-den*dt); acc+=T*(1-e2)*lc; if(!(m.mods&M_ADD)) T*=e2; if(T.x<.01) break; }
    c0+=rw*acc; if(T.x>.01) push(a,wait,ro+rd*(block?lim-eps:t1+eps),rd,rw*T,k.ray.depth); a.sum=float3(a.sum)+c0; PATH(i)=a;
}
// Rays that leave the scene.
kernel void outside(ARGS){ SEE(MISSES); Air air=atmosphere(s,ro,rd,2e4,true); give(PATH(i),rw*(sky(s,ro,rd,true)*air.keep+air.add)); }
// The material where a ray hits: its own colour, how it takes light, and the rays that go on from there.
kernel void paint(ARGS){
    SEE(HITS); Path a=PATH(i); device Ray* wait=WAIT(i); float3 c0=0, hn=k.n, p=ro+rd*k.t, n=dot(hn,rd)<0?hn:-hn; int depth=k.ray.depth; float eps=max(3e-4,k.t*2e-5); bool bright=false;
    Mat m=material(s,k.matObj,p,n,k.uv,rd,k.t,true,false); float tr=saturate(m.trans);
    if(m.mode==1&&tr>.985) push(a,wait,p+rd*eps,rd,rw,depth);
    else {
        Air air=atmosphere(s,ro,rd,k.t,false);
        if(m.mode==2){ float e=pow(abs(dot(hn,rd)),mix(1.0,5.0,tr)); tr=1-e; } if(m.mode==3) tr=1-(1-tr)*pow(abs(dot(hn,rd)),1.5);
        bool add=m.mods&M_ADD||m.mode==3; float rf=saturate(m.refl); if(rf>0&&m.ior>1.01&&tr>.05){ float ct=abs(dot(m.n,rd)); float F=pow(1-ct,5.0); rf=saturate(rf*.75+rf*F+F*tr*.5*rf); }
        float3 own=rw*air.keep*((1-tr)*(add?1:1-rf)), dif=m.dc*m.diff, day=u.skyCol.w==3?1:mix(.2,1.0,smoothstep(-.1,.2,u.sunDir.y)); if(!add) c0+=rw*air.add; // how much of the colour of the surface reaches the camera
        if(m.mode==3) c0+=own*(dif+m.ac*m.amb);
        else { c0+=own*u.ambient.xyz*day*(m.ac*m.amb+dif*.32*(.65+.35*m.n.y)); dif*=own; float3 spc=own*mix(m.sc,m.dc,m.metal*.8)*m.spec;
            if(max(most(dif),most(spc))>DARK){ Lit l; l.n=m.n; l.dif=dif; l.spc=spc; l.gl=exp2(1+(1-saturate(dot(m.hc,float3(.333))))*9); l.cloud=1; l.recv=m.mods&M_RECV; lit[i]=l; bright=true; } }
        rw*=air.keep;
        if(depth>=int(u.flags.z)){ if(tr+rf>0) c0+=rw*(tr*(1-rf)+rf)*dome(u,rd)*.5; }
        else {
            float3 wt=rw*(add?float3(1):tr*(1-rf)*mix(float3(1),m.tc,.85)), wr=rw*rf*mix(float3(1),m.dc,m.metal); float back=rf>.004&&!add?most(wr):0, on=tr>.004||add?most(wt):0;
            // Glass behind glass doubles the rays at every surface. Once both together matter little, one of them goes on at random and stands for the other.
            if(back>0&&on>0&&back+on<SPLIT){ float q=back/(back+on); a.seed=hash(a.seed); if(a.seed*UNIT<q){ wr/=q; on=0; } else { wt/=1-q; back=0; } }
            if(back>0){ float3 rr=reflect(rd,m.n); if(dot(rr,n)<.001) rr=normalize(rr+n*(.002-dot(rr,n))); if(back<FAINT||a.waiting==DEEP) c0+=wr*dome(u,rr)*.5; else push(a,wait,p+n*eps,rr,wr,depth+1); }
            if(on>0){ float3 rr=rd; if(!add&&m.mode==0&&m.ior!=1){ float eta=k.what==FRONT?1/m.ior:m.ior; rr=refract(rd,m.n,eta); if(dot(rr,rr)<.5) rr=reflect(rd,m.n); } if(on<FAINT||a.waiting==DEEP) c0+=wt*dome(u,rr)*.5; else push(a,wait,p+rr*eps,normalize(rr),wt,depth+(rr.x==rd.x&&rr.y==rd.y?0:1)); } } }
    a.sum=float3(a.sum)+c0; PATH(i)=a; LINE(LITS,i,bright);
}
// The shadow of the clouds of the sky.
kernel void cover(ARGS){ SEE(LITS); if(dot(float3(lit[i].n),u.sunDir.xyz)>0) lit[i].cloud=cloudShadow(s,ro+rd*k.t); }
// The light that the sun (-2), the moon (-1) or one of the lights would give without shadows.
kernel void lamp(ARGS){
    SEE(LITS); Lit m=lit[i]; float3 p=ro+rd*k.t, n=m.n, g=k.g, L, lc, add=0; if(dot(g,rd)>=0) g=-g; float D=FAR; bool sky_=which<0, cast_=m.recv&&(u.flags.y&F_SHADOWS);
    if(sky_){ L=which==-1?u.moonDir.xyz:u.sunDir.xyz; lc=which==-1?float3(.5,.6,.85)*(.05+.2*(1-abs(1-2*u.moonDir.w)))*(1-smoothstep(-.1,.2,u.sunDir.y))*smoothstep(0.0,.1,u.moonDir.y):u.sunCol.xyz*u.sunDir.w*smoothstep(-.03,.06,u.sunDir.y); }
    else { lc=lightAt(s,which,p,L,D); cast_=cast_&&light[which*LIGHT+5].w>0; }
    float nl=dot(n,L); if(most(lc)>=(sky_?.001:.002)&&nl>0&&!(sky_&&dot(g,L)<=0)){ add=lc*(m.dif*nl+m.spc*pow(saturate(dot(n,normalize(L-rd))),m.gl)); if(which==-2) add*=m.cloud; float shade=cast_?(sky_?u.ambient.w:1):0; if(shade<1) give(PATH(i),add*(1-shade)); add*=shade; }
    bool in=most(add)>1e-4; uint at=enter(QUEUE(SHADOWS),in); if(in){ Dim q; q.o=p+g*max(2e-4,length(p-u.camPos.xyz)*3e-5); q.d=L; q.add=add; q.far=D; q.self=k.obj; q.path=i; q.through=1; q.t=0; dims[at]=q; }
}
// The light that nothing solid stops.
kernel void shadow(ARGS){
    if(gid>=atomic_load_explicit(QUEUE(SHADOWS)+3,memory_order_relaxed)) return; SCENE; device const Dim& q=dims[gid]; Near h; bool open=!closest(s,q.o,q.d,0,q.far,BLOCKER,h);
    if(HAS(P_CLEAR)) LINE(TINTS,gid,open) else if(open) give(PATH(q.path),q.add);
}
// Only the rays that crossed a surface look for the next one. The two lists trade places at each crossing.
// Shadow reads dims directly, so its place in lists is free.
kernel void tint(ARGS, constant uint& step [[buffer(26)]]){
    device atomic_uint* line=QUEUE(TINTS)+4*step; if(gid>=atomic_load_explicit(line+3,memory_order_relaxed)) return;
    SCENE; uint i=lists[(TINTS-(step&1))*pass.z+gid]; Dim q=dims[i]; float3 T=q.through;
    bool more=filterStep(s,q.o,q.d,q.far,q.self,q.t,T)&&step+1<CROSSINGS;
    if(!more) give(PATH(q.path),float3(q.add)*T);
    else { dims[i].through=T; dims[i].t=q.t; }
    if(step+1<CROSSINGS){ uint at=enter(line+4,more); if(more) lists[(SHADOWS+(step&1))*pass.z+at]=i; }
}
static float3 shown(constant U& u, float3 c){ if(u.flags.x==0&&(u.flags.y&F_GAMMA)) c=pow(max(c,0.0),float3(1/1.25)); return c; }
// How far the picture of the odd samples is from the picture of the even ones. The mean of both is closer to the final colour than half of that.
static float doubt(constant U& u, device const float4* accum, device const float4* odd, uint2 p){
    uint i=p.y*u.size.x+p.x; float4 a=odd[i], b=accum[i]-a; float3 e=abs(saturate(shown(u,a.xyz/max(a.w,1.0)))-saturate(shown(u,b.xyz/max(b.w,1.0)))); return max3(e.x,e.y,e.z)*.5; }
// Lists the pixels that still change, block by block. A pixel also stays when a neighbour changes.
kernel void sieve(constant U& u [[buffer(0)]], device const float4* accum [[buffer(12)]], constant Chunk& c [[buffer(13)]], device uint* list [[buffer(14)]], device const float4* odd [[buffer(15)]], device atomic_uint& count [[buffer(16)]], constant float& limit [[buffer(17)]],
    uint2 gid [[thread_position_in_grid]], uint k [[thread_index_in_threadgroup]], uint2 size [[threads_per_threadgroup]], threadgroup uint* found [[threadgroup(0)]]){
    uint2 p=c.region.xy+gid; float e=0; for(int y=-1;y<2;y++)for(int x=-1;x<2;x++){ uint2 q=uint2(int2(p)+int2(x,y)); if(inside(c,q)) e=max(e,doubt(u,accum,odd,q)); }
    found[k]= e>limit? p.y*u.size.x+p.x : ~0u; threadgroup_barrier(mem_flags::mem_threadgroup); if(k) return;
    uint n=0,m=size.x*size.y; for(uint i=0;i<m;i++) n+=found[i]!=~0u; if(!n) return;
    uint at=atomic_fetch_add_explicit(&count,n,memory_order_relaxed); for(uint i=0;i<m;i++) if(found[i]!=~0u) list[at++]=found[i];
}
kernel void resolve(constant U& u [[buffer(0)]], device const float4* accum [[buffer(12)]], texture2d<float,access::write> out [[texture(0)]], uint2 g [[thread_position_in_grid]]){
    if(g.x>=u.size.x||g.y>=u.size.y) return; float4 a=accum[g.y*u.size.x+g.x]; float3 c=shown(u,a.w>0? a.xyz/a.w : float3(.13));
    if(u.flags.y&F_DITHER) c+=(hash(g.x+hash(g.y))*UNIT-.5)/255; out.write(float4(saturate(c),1),g); }
