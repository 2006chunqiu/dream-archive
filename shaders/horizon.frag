#include <flutter/runtime_effect.glsl>
uniform vec2 uSize;
uniform float uTime;
uniform float uKind;
uniform float uFocus;
uniform float uSpin;
uniform sampler2D uSky;
out vec4 fragColor;

void main() {
  vec2 uv=FlutterFragCoord().xy/uSize;
  float r=uSize.x/uSize.y;
  vec2 frame=vec2(1., min(1./r,1.));
  float breath=sin(uTime*2.);
  frame*=.965+.016*breath;
  vec2 sky=vec2(.5,.581)+(uv-vec2(.5,.628))*frame;
  float a=uv.y-.628;
  if(r<1.){
    // Preserve the tree, lake and islands at the horizon on tall screens.
    // Ease the outer sky into the available texture instead of cropping.
    float edge=a<0.?.581:.419;
    float reach=a<0.?.628:.372;
    float x=abs(a)/reach;
    float f=1.-pow(max(0.,1.-x),reach/(max(r,.35)*edge));
    sky.y=.581+sign(a)*edge*f*frame.x;
  }
  sky.x+=.007*sin(uTime)+.009*sin(uSpin);
  float lake=max(uv.y-.628,0.);
  float shore=smoothstep(.0,.17,lake);
  float waves=sin(sky.x*14.+cos(67.*lake+4.*uTime)+lake*126.+uTime*5.);
  sky.x+=shore*.005*waves;
  sky.y+=shore*(.0018*waves+.0012*sin(sky.x*31.-uTime*3.+lake*178.));
  vec3 col=texture(uSky,clamp(sky,vec2(.001),vec2(.999))).rgb;
  vec2 p=(uv-vec2(uFocus,.63))*vec2(r,1.);
  float shine=exp(-dot(p,p)*13.)*(.07+.023*breath);
  vec2 w=vec2(p.x,p.y*4.);
  float ring=length(w);
  float echo=.5+.5*cos(68.*ring-uTime*4.);
  float fall=exp(-ring*5.)*shore;
  vec3 tint=vec3(.96,.99,1.03);
  if (uKind>0.5) tint=vec3(.90,1.014,1.057);
  if (uKind>1.5) tint=vec3(.964,.945,1.042);
  if (uKind>2.5) tint=vec3(1.04,.955,1.);
  if (uKind>3.5) tint=vec3(1.,.976,.98);
  col=col*tint+shine*vec3(1.,.86,.63)+fall*echo*vec3(1.,.92,.85);
  col=mix(col,vec3(.39,.49,.74),.06*(1.-smoothstep(.05,.55,abs(uv.y-.63))));
  fragColor=vec4(clamp(col,0.,1.),1.);
}
