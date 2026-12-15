#include <flutter/runtime_effect.glsl>
// Orthographic ray intersections in object space. Screen coords are y-down.
// Common world units: viewport width 2.42, camera at z=4.
uniform vec2 uSize;
uniform float uTime;
uniform float uYaw;
uniform float uPitch;
uniform float uKind;
uniform sampler2D uSky;
out vec4 fragColor;

mat3 rx(float a) {
  float s=sin(a), c=cos(a);
  return mat3(1.,0.,0.,0.,c,s,0.,-s,c);
}
mat3 ry(float a) {
  float s=sin(a), c=cos(a);
  return mat3(c,0.,-s,0.,1.,0.,s,0.,c);
}
mat3 rz(float a) {
  float s=sin(a), c=cos(a);
  return mat3(c,s,0.,-s,c,0.,0.,0.,1.);
}
struct Surface {
  float depth;
  vec3 norm;
  float wall;
  float hue;
  float edge;
  float coverage;
};
vec2 roots(vec3 o,vec3 d){
  float a=dot(d,d);
  float b=dot(o,d);
  vec3 q=o-d*b/a;
  float h=sqrt(max(0.,(1.-dot(q,q))/a));
  return vec2(-b/a-h,-b/a+h);
}
void ellipsoid(inout Surface hit, vec3 o, vec3 d, vec3 center, vec3 b, mat3 local, float hue){
  vec3 q=local*(o-center)/b;
  vec3 v=local*d/b;
  vec2 t=roots(q,v);
  if(t.y>t.x && t.x<hit.depth){
    vec3 n=normalize((q+t.x*v)/b)*local;
    hit=Surface(t.x,n,t.y-t.x,hue,0.,1.);
  }
}
// Slab bounds followed by local rounded-edge correction.
void ice(inout Surface hit,vec3 o,vec3 d,vec3 center,vec3 b,mat3 local,float hue){
  vec3 q=local*(o-center);
  vec3 v=local*d;
  vec3 inv=1./mix(min(vec3(-.00001),v),max(vec3(.00001),v),step(vec3(0.),v));
  vec3 nearT=-q*inv-abs(b*inv);
  vec3 farT=-q*inv+abs(b*inv);
  float t=max(nearT.x,max(nearT.y,nearT.z));
  float back=min(farT.x,min(farT.y,farT.z));
  if(t<back && t<hit.depth){
    float r=min(b.y*.53,b.x*.138);
    vec3 inner=b-r;
    for(int j=0;j<3;++j) {
      vec3 p=q+v*t;
      vec3 diff=p-clamp(p,-inner,inner);
      t+=max(0.,length(diff)-r)/max(.15,-dot(normalize(diff),v));
    }
    vec3 p=q+v*t;
    vec3 diff=p-clamp(p,-inner,inner);
    float dist=length(diff)-r;
    if(t<back && t<hit.depth && dist<.006){
      vec3 face=normalize(diff);
      vec3 n=normalize(face+.060*p/b)*local;
      float bevel=1.-max(abs(face.x),max(abs(face.y),abs(face.z)));
      vec3 gaps=b-abs(p);
      float seam=min(max(gaps.x,gaps.y),min(max(gaps.y,gaps.z),max(gaps.z,gaps.x)));
      float rim=.65*smoothstep(.015,.21,bevel)+.23*(1.-smoothstep(r*.95,r*1.7,seam));
      hit=Surface(t,n,back-t,hue,rim,1.-smoothstep(.0,.006,dist));
    }
  }
}
void halo(inout Surface hit,vec3 o,vec3 d,mat3 local,float radius,float width) {
  vec3 q=local*o;
  vec3 v=local*d;
  if(abs(v.y)<.012) return;
  float t=-q.y/v.y;
  vec3 p=q+v*t;
  float dist=length(p.xz)-radius;
  if(abs(dist)<width && t<hit.depth){
    vec3 n=normalize(vec3(p.x*dist,-sign(v.y)*sqrt(max(.0,width*width-dist*dist)),p.z*dist))*local;
    hit=Surface(t,n,.01,6.,.08,1.-smoothstep(.7,1.,abs(dist)/width));
  }
}
vec3 sky(vec3 d){
  vec2 st=.50+vec2(.47,-.474)*d.xy;
  return texture(uSky,st).rgb;
}
float ggx(vec3 n,vec3 v,vec3 l,float a){
  vec3 h=normalize(v+l);
  float noH=max(.0,dot(n,h));
  float noV=max(.001,dot(n,v));
  float noL=max(.0,dot(n,l));
  float a2=a*a;
  float k=.5*a;
  float denom=noH*noH*(a2-1.)+1.;
  float D=a2/(3.14159*denom*denom);
  float G=noL/(noL*(1.-k)+k)/(noV*(1.-k)+k);
  float F=.046+.954*pow(1.-max(0.,dot(v,h)),5.);
  return min(1.,F*D*G*.25);
}
vec3 glass(Surface s,vec3 n,vec2 p) {
  vec3 v=vec3(0.,0.,1.);
  float facing=clamp(dot(n,v),.0,1.);
  float fres=.045+.955*pow(1.-facing,5.);
  vec3 r=reflect(-v,n);
  vec3 tr=refract(-v,n,.688);
  vec3 path=normalize(tr+vec3(p*.39,.0));
  vec3 through=sky(vec3(path.x,path.y*1.65,path.z));
  vec3 env=sky(r);
  vec3 iceBlue=vec3(.38,.55,.83);
  vec3 colour=iceBlue;
  if(s.hue>.5) colour=vec3(.31,.69,.80);
  if(s.hue>1.5) colour=vec3(.57,.47,.81);
  if(s.hue>2.5) colour=vec3(.91,.58,.74);
  if(s.hue>3.5) colour=vec3(.94,.72,.55);
  if(s.hue>4.5) colour=vec3(.87,.84,.98);
  vec3 sun=normalize(vec3(-.62,.71,.76));
  float wash=clamp(.34+.53*dot(n,sun)+.25*p.y,.0,1.);
  vec3 diffuse=mix(colour*.56,vec3(1.,.966,.985),wash);
  vec3 undertone=vec3(.22,.24,.44);
  vec3 refraction=through*exp(-s.wall*(1.-colour)*.91);
  float thickness=smoothstep(.0,.44,s.wall);
  vec3 col=mix(diffuse,refraction,.39);
  col=mix(col,undertone,.30*(1.-thickness));
  // Softbox reflection, thin-film interference and warm core.
  float film=dot(r,vec3(.43,-.55,.38))+.32*s.wall+.16*p.x;
  vec3 oil=.5+.5*cos(vec3(.15,2.4,4.7)+film*7.4);
  col+=.07*(oil-.48);
  col=mix(col,env*(.79+.15*r.y),.10+.53*fres);
  float line=abs(r.y+.54*r.x-.04);
  float band=exp(-11.*line)*.16+exp(-72.*line)*.25;
  float caustic=exp(-17.*abs(s.wall-.185));
  col+=band*vec3(1.,.91,.85)+caustic*vec3(.139,.120,.111);
  col+=ggx(n,v,sun,.25)*1.14+ggx(n,v,normalize(vec3(.81,-.48,.45)),.185)*.79;
  col+=s.edge*mix(vec3(.14,.19,.23),vec3(.62,.54,.46),wash);
  col-=.12*exp(-11.*abs(s.wall-.31))*vec3(.79,.77,.62);
  col+=.07*sin(4.*p.x+2.*p.y+uTime)*vec3(.79,.36,-.6);
  col+=.29*fres+.11*pow(1.-facing,2.);
  if(s.hue>5.5) col=mix(vec3(.76,.49,.40),vec3(1.,.99,.86),.5+.48*n.y)+.19*facing;
  return col;
}

void main(){
  vec2 p=(FlutterFragCoord().xy/uSize-.5)*vec2(2.42,-2.42);
  float t=uTime;
  float sway=sin(t);
  float yaw=uYaw+.36*sway;
  float pitch=uPitch+.096*cos(t*2.);
  float bias=0.;
  if(uKind<1.5) bias=.62;
  float lean=(uKind<1.5)?.495:.30;
  mat3 view=ry(yaw+bias)*rx(pitch-lean)*rz(.085*sway+.084);
  vec3 o=view*vec3(p,4.);
  vec3 d=view*vec3(0.,0.,-1.);
  Surface s=Surface(100.,vec3(.0,.0,1.),0.,0.,0.,0.);
  mat3 id=mat3(1.);
  if (uKind<.5){
    mat3 turn=rz(.09+.075*sway);
    float drift=.026+.017*sin(t*2.);
    ice(s,o,d,vec3(0.,-.146,0.)*turn,vec3(.482,.338,.482),turn,0.);
    ice(s,o,d,vec3(.024*sway,.345+drift,.012)*turn,vec3(.48,.123,.48),ry(.025+.064*sway)*turn,1.);
    ice(s,o,d,vec3(-.81,.615+.074*cos(t*2.),.31),vec3(.118),ry(t)*rz(-.42),3.);
    ice(s,o,d,vec3(.75,-.48,-.44+.1*sway),vec3(.146),rz(.41)*rx(-t),1.);
    ice(s,o,d,vec3(.75,.74,-.37),vec3(.068),rx(.35)*rz(t),5.);
    ice(s,o,d,vec3(-.63,-.73-.05*sway,.49),vec3(.075),ry(.5)*rz(-t),2.);
  } else if (uKind<1.5){
    for(int i=0;i<3;i++){
      float j=float(i)-1.;
      vec3 center=vec3(j*.04,j*(.287+.052*sin(2.*t)),.0);
      ice(s,o,d,center,vec3(.615,.068,.465),ry(j*(.29+.135*sway))*rz(-.09),1.-j);
    }
    ellipsoid(s,o,d,vec3(-.18,.655+.055*cos(t*2.),.0),vec3(.147),id,5.);
  } else if (uKind<2.5){
    ellipsoid(s,o,d,vec3(.0),vec3(.54),id,2.);
    halo(s,o,d,rz(-.59)*rx(-.17),.95,.026);
    halo(s,o,d,rz(.52)*rx(.87),.85,.017);
    halo(s,o,d,rz(-.63)*rx(-.17),.994,.009);
    vec3 sat=vec3(.95*cos(t+.25),0.,.95*sin(t+.25))*rz(-.59)*rx(-.17);
    ellipsoid(s,o,d,sat,vec3(.123),id,4.);
  } else if (uKind<3.5){
    for (int i=0;i<7;i++){
      float j=float(i);
      float angle=(j-3.)*(.45+.042*cos(2.*t));
      mat3 rot=rx(.33*cos(j*3.14))*rz(angle);
      vec3 stem=vec3(.0,-.43,.0);
      vec3 c=stem+vec3(.0,.614-abs(angle)*.126,.0)*rot;
      ellipsoid(s,o,d,c,vec3(.18,.59-abs(angle)*.114,.125),rot,mod(j,3.)+1.);
    }
    ellipsoid(s,o,d,vec3(.0,-.32,.34),vec3(.173),id,4.);
    ellipsoid(s,o,d,vec3(.61,.68+.065*sway,-.36),vec3(.076),id,5.);
  } else {
    vec3 c=vec3(-.08,.0,.0);
    vec3 cut=c+vec3(.40,.31,.035);
    vec2 a=roots((o-c)/.797,d/.797);
    vec2 b=roots((o-cut)/vec3(.743,.743,1.36),d/vec3(.743,.743,1.36));
    if(a.y>a.x){
      vec3 n=normalize(o+a.x*d-c);
      if(b.x>a.x || b.y<=a.x || b.x==b.y){
        s=Surface(a.x,n,a.y-a.x,4.,0.,1.);
      } else if(b.y<a.y){
        s=Surface(b.y,normalize((cut-o-b.y*d)*vec3(1.,1.,.3)),a.y-b.y,4.,.18,1.);
      }
    }
    ellipsoid(s,o,d,vec3(.37,.226+.064*sway,.52),vec3(.251),id,1.);
    ellipsoid(s,o,d,vec3(.68,.734+.046*cos(t*2.),.4),vec3(.078),id,5.);
  }
  if(s.depth>90.){
    fragColor=vec4(.0);
  } else {
  vec3 n=s.norm*view;
  vec3 col=glass(s,n,p);
  vec2 center=p-vec2(-.045+.05*sway,.06*cos(t*2.));
  float len=length(center);
  float pulse=.94+.06*sin(t*3.);
  if(uKind<.5|| (uKind>1.5 && uKind<2.5)){
    float core=exp(-len*len*10.)*.30+exp(-len*len*92.)*.53;
    col+=vec3(1.,.80,.56)*core*pulse;
  }
  // Soft highlight shoulder keeps rim detail in bright skies.
  vec3 shoulder=max(vec3(0.),col-.81);
  col=min(col,vec3(.81))+.19*(1.-exp(-shoulder*5.26));
  col=clamp(col,.0,1.);
  fragColor=vec4(col*s.coverage,s.coverage);
}
}
