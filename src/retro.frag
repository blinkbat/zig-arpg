in vec2 fragTexCoord;
in vec4 fragColor;
uniform sampler2D texture0;
uniform vec2 resolution;
uniform float time;
uniform float desaturation;
uniform float titlePhase;
uniform float titleSeed;
uniform float titleOpacity;
uniform sampler2D sceneDepth;
uniform vec4 lens;
out vec4 finalColor;

float hash21(vec2 p){ p=fract(p*vec2(123.34,456.21)); p+=dot(p,p+45.32); return fract(p.x*p.y); }
float tapeNoise(vec2 pixel, float clock){
  float tick = floor(clock);
  vec2 drift = vec2(137.0, 291.0);
  float a = hash21(pixel + mod(tick,97.0)*drift);
  float b = hash21(pixel + mod(tick+1.0,97.0)*drift);
  return mix(a,b,smoothstep(0.0,1.0,fract(clock))) - 0.5;
}

vec2 clampTexel(vec2 uv){
  vec2 halfTexel = 0.5/resolution;
  return clamp(uv, halfTexel, 1.0-halfTexel);
}
vec2 diskAspect(){
  return vec2(resolution.y/resolution.x, 1.0);
}
vec2 sourceUV(vec2 p){
  // A colour-fringe or VHS tap can cross an edge independently of the tube.
  vec2 reflected = 1.0 - abs(mod(p, 2.0) - 1.0);
  return clampTexel(reflected);
}
vec4 sourceTap(vec2 p){
  return texture(texture0, sourceUV(p));
}

float viewDepth(vec2 uv) {
  float depth = texture(sceneDepth, uv).r;
  return lens[lens_perspective] == 0.0 ? mix(lens[lens_near], lens[lens_far], depth)
                                       : linearDepth(depth, lens[lens_near], lens[lens_far]);
}

// Opposed pairs keep the disk centered even at a coarse scene resolution.
const vec2 disk[12] = vec2[12](
  vec2(0.28, 0.16), vec2(-0.28,-0.16), vec2(-0.24,0.45), vec2(0.24,-0.45),
  vec2(0.64,-0.12), vec2(-0.64,0.12), vec2(0.48,0.62), vec2(-0.48,-0.62),
  vec2(-0.26,0.88), vec2(0.26,-0.88), vec2(0.89,-0.40), vec2(-0.89,0.40));

vec3 depthBlur(vec2 uv, vec3 center) {
  float z = viewDepth(sourceUV(uv));
  float amount = smoothstep(0.65, 5.0, abs(z-lens[lens_focus])) * fDepthBlur;
  vec2 fromCenter = (fragTexCoord - 0.5) * resolution / min(resolution.x, resolution.y);
  amount *= mix(0.20, 1.0, smoothstep(0.08, 0.50, length(fromCenter)));
  if (amount < 0.001) return center;
  vec2 radius = diskAspect() * (0.013 * amount);
  vec3 sum = center * 2.0;
  float total = 2.0;
  for (int i=0; i<disk.length(); ++i) {
    vec2 sampleUV = sourceUV(uv + disk[i]*radius);
    // Keep sharply focused foreground silhouettes out of background samples.
    float weight = 1.0-smoothstep(0.45,1.75,z-viewDepth(sampleUV));
    sum += weight*texture(texture0, sampleUV).rgb;
    total += weight;
  }
  return mix(center,sum/total,smoothstep(0.0,0.22,amount));
}

vec3 brightPass(vec3 c) {
  float peak = max(c.r,max(c.g,c.b));
  return c*smoothstep(0.54,0.93,peak);
}

vec3 bloomGlow(vec2 uv, vec3 center) {
  vec2 radius = diskAspect() * 0.016;
  vec3 sum = 2.0*brightPass(center);
  float weight = 2.0;
  for (int i=0; i<disk.length(); ++i) {
    float w = 1.0 - 0.75*dot(disk[i],disk[i]);
    sum += w*brightPass(sourceTap(uv+radius*disk[i]).rgb);
    weight += w;
  }
  return sum/weight;
}
// 4x4 Bayer matrix, thresholds at +0.5/16 centers.
const float bayer[16] = float[16](
     0.0,  8.0,  2.0, 10.0,
    12.0,  4.0, 14.0,  6.0,
     3.0, 11.0,  1.0,  9.0,
    15.0,  7.0, 13.0,  5.0);
const vec3 gbRamp[4] = vec3[4](
    vec3(0.055, 0.149, 0.055),
    vec3(0.188, 0.384, 0.188),
    vec3(0.545, 0.675, 0.059),
    vec3(0.741, 0.890, 0.420));
// CGA mode-4 high intensity (black / cyan / magenta / white), then the DawnBringer 16 palette.
const int cgaSwatches = 4, dbSwatches = 16;
const vec3 swatches[cgaSwatches + dbSwatches] = vec3[](
    vec3(0.0), vec3(0.333, 1.0, 1.0), vec3(1.0, 0.333, 1.0), vec3(1.0),
    vec3(0.078, 0.047, 0.110), vec3(0.267, 0.141, 0.204),
    vec3(0.188, 0.204, 0.427), vec3(0.306, 0.290, 0.306),
    vec3(0.522, 0.298, 0.188), vec3(0.204, 0.396, 0.141),
    vec3(0.816, 0.275, 0.282), vec3(0.459, 0.443, 0.380),
    vec3(0.349, 0.490, 0.808), vec3(0.824, 0.490, 0.173),
    vec3(0.522, 0.584, 0.631), vec3(0.427, 0.667, 0.173),
    vec3(0.824, 0.667, 0.600), vec3(0.427, 0.761, 0.792),
    vec3(0.855, 0.831, 0.369), vec3(0.871, 0.933, 0.839));
vec3 nearestSwatch(vec3 col, int first, int count){
  vec3 best = swatches[first];
  float bestD = dot(col - best, col - best);
  for (int i = first + 1; i < first + count; i++){
    vec3 d = col - swatches[i];
    float dist = dot(d, d);
    if (dist < bestD){ bestD = dist; best = swatches[i]; }
  }
  return best;
}
#ifdef MENU_TITLE
float titleNoise(vec2 p){
  vec2 cell = floor(p);
  vec2 f = smoothstep(0.0,1.0,fract(p));
  float lower = mix(hash21(cell),hash21(cell+vec2(1.0,0.0)),f.x);
  float upper = mix(hash21(cell+vec2(0.0,1.0)),hash21(cell+vec2(1.0,1.0)),f.x);
  return mix(lower,upper,f.y);
}
#endif

void main(){
  vec2 tube = tubeUV(fragTexCoord, fCurve);
  vec2 uv = tube;
  float titleAlpha = 1.0;
  #ifdef MENU_TITLE
  float meltSplit;
  float flare;
  float emberAlpha = 0.0;
  float emberHeat = 0.0;
  {
    float t = titlePhase;
    float melt = smoothstep(1.1,4.5,t)*(1.0-smoothstep(5.5,7.8,t));
    float front = mix(0.53,0.47,melt);
    float upper = smoothstep(front,front+0.15,fragTexCoord.y);
    float heat = upper*smoothstep(0.6,2.8,t)*(1.0-smoothstep(6.0,titleCycle,t));
    uv.x += heat*(0.012*sin(uv.y*14.0+t*4.0)+0.005*sin(uv.y*31.0-t*5.0));
    float drip = 0.5+0.5*sin(uv.x*62.0+1.7*sin(uv.x*25.0+t*0.65));
    float crest = 1.0-smoothstep(0.018,0.11,abs(tube.x+0.16*(tube.y-0.5)-(t-2.55)*1.35));
    flare = crest*upper;
    meltSplit = heat*melt*(0.010+0.009*drip)+0.012*flare;
    uv.y += heat*(0.025+melt*(0.020+0.08*drip*drip));
    float burn = smoothstep(titleBurn.x,titleBurn.y,t)*(1.0-smoothstep(titleBurn.z,titleBurn.w,t));
    if (burn > 0.0 && upper > 0.0) {
      vec2 p = mat2(0.8,0.6,-0.6,0.8)*(tube*resolution*0.25);
      p += titleSeed*vec2(17.0,29.0);
      float field = mix(titleNoise(p),titleNoise(p*1.9+vec2(19.0,7.0)),0.35);
      float cutoff = 0.58*burn;
      titleAlpha = mix(1.0,smoothstep(cutoff-0.12,cutoff,field),upper);
    }
    if (t > titleEmbers && t < titleBurn.w && fragTexCoord.y < 0.86) {
      vec2 grid = vec2(60.0,18.0);
      float lane = floor(tube.x*grid.x);
      for (int i=-1; i<=1; ++i) {
        for (int j=0; j<3; ++j) {
          vec2 seed = vec2(lane+float(i),float(j)+1.0);
          float rand = hash21(seed);
          vec2 origin = vec2((seed.x+0.5)/grid.x,0.50+0.22*hash21(seed+9.1));
          float age = (t-titleEmbers-1.3*origin.x-1.7*rand)/1.65;
          if (age <= 0.0 || age >= 1.0) continue;
          vec2 offset = vec2((0.006+0.009*sin(age*4.0+rand*6.0))*age,
                             -(0.10+0.06*rand)*age);
          vec2 delta = (tube-origin-offset)*grid;
          float radius = mix(0.26,0.15,age);
          float fleck = (1.0-smoothstep(radius-0.11,radius+0.06,length(delta)))*smoothstep(0.0,0.07,age)*(1.0-age);
          if (fleck > emberAlpha) {
            float opacity = fleck*sourceTap(origin).r;
            if (opacity > emberAlpha) {
              emberAlpha = opacity;
              emberHeat = 1.0-age;
            }
          }
        }
      }
      emberAlpha *= 1.0-smoothstep(0.78,0.86,fragTexCoord.y);
    }
  }
  #endif
  if (fVHS > 0.0){
    float row = floor(uv.y*resolution.y);
    float band = smoothstep(0.986, 1.0, sin(uv.y*7.0 + time*1.6)*0.5 + 0.5);
    uv.x += band*fVHS*tapeNoise(vec2(row,7.0),time*13.0)*1.8/resolution.x;
  }
  vec4 baseTex = sourceTap(uv);
  vec3 col;
  if (fChroma > 0.0){
    float off = fChroma*0.0045;
    vec2 o = vec2(off, 0.0);
    col.r = sourceTap(uv + o).r;
    col.g = baseTex.g;
    col.b = sourceTap(uv - o).b;
    col += fVHS * (luma(baseTex.rgb) - luma(col));
  } else { col = baseTex.rgb; }
  #ifdef MENU_TITLE
  if (meltSplit > 0.0001) {
    vec2 shift = vec2(meltSplit,0.0);
    vec4 red = sourceTap(uv+shift);
    vec4 cyan = sourceTap(uv-shift);
    float coverage = max(red.a,cyan.a);
    vec3 split = vec3(red.r*red.a,cyan.gb*cyan.a)/max(coverage,0.001);
    float strength = smoothstep(0.0,0.003,meltSplit);
    col = mix(col,split,strength);
    baseTex.a = mix(baseTex.a,coverage,strength);
  }
  col = mix(col,vec3(1.0,0.85,0.42),flare*baseTex.a*0.9);
  if (emberAlpha > 0.0) {
    vec3 ember = mix(vec3(0.84,0.22,0.045),vec3(1.0,0.96,0.70),emberHeat*emberHeat);
    float under = baseTex.a*titleAlpha*(1.0-emberAlpha);
    baseTex.a = under+emberAlpha;
    col = (under*col+emberAlpha*ember)/baseTex.a;
    titleAlpha = 1.0;
  }
  titleAlpha *= titleOpacity;
  #endif
  if (fDepthBlur > 0.0) col = depthBlur(uv, col);
  float tone = luma(col);
  col *= 1.0 - 0.56 * fDeepShadows * (1.0 - smoothstep(0.05, 0.42, tone));
  col += (1.0 - clamp(col, 0.0, 1.0)) * (0.52 * fBrightHighlights * smoothstep(0.38, 0.84, tone));
  if (fBloom > 0.0) col += (1.0-clamp(col,0.0,1.0))*bloomGlow(uv,baseTex.rgb)*fBloom;
  float edgeF = 0.0;
  if (fEdges > 0.0){
    vec2 t = 1.5/resolution;
    float tl = luma(sourceTap(uv + vec2(-t.x, -t.y)).rgb);
    float tc = luma(sourceTap(uv + vec2( 0.0, -t.y)).rgb);
    float tr = luma(sourceTap(uv + vec2( t.x, -t.y)).rgb);
    float ml = luma(sourceTap(uv + vec2(-t.x,  0.0)).rgb);
    float mr = luma(sourceTap(uv + vec2( t.x,  0.0)).rgb);
    float bl = luma(sourceTap(uv + vec2(-t.x,  t.y)).rgb);
    float bc = luma(sourceTap(uv + vec2( 0.0,  t.y)).rgb);
    float br = luma(sourceTap(uv + vec2( t.x,  t.y)).rgb);
    float gx = (tr + 2.0*mr + br) - (tl + 2.0*ml + bl);
    float gy = (bl + 2.0*bc + br) - (tl + 2.0*tc + tr);
    edgeF = clamp(length(vec2(gx, gy))*2.2, 0.0, 1.0)*fEdges;
  }
  if (fPosterize > 0.0){
    float levels = mix(48.0, 4.0, fPosterize);
    col = floor(col*levels + 0.5)/levels;
  }
  if (fDither > 0.0){
    int bx = int(mod(floor(uv.x*resolution.x), 4.0));
    int by = int(mod(floor(uv.y*resolution.y), 4.0));
    float th = (bayer[by*4 + bx] + 0.5)/16.0 - 0.5;
    float levels = 6.0;
    vec3 q = clamp(floor((col + th*(1.5/levels))*levels + 0.5)/levels, 0., 1.);
    col = mix(col, q, fDither);
  }
  if (fGameBoy > 0.0){
    int gstep = int(clamp(floor(luma(col)*4.0), 0.0, 3.0));
    col = mix(col, gbRamp[gstep], fGameBoy);
  }
  if (fCGA > 0.0) col = mix(col, nearestSwatch(col, 0, cgaSwatches), fCGA);
  if (fPalette > 0.0) col = mix(col, nearestSwatch(col, cgaSwatches, dbSwatches), fPalette);
  if (fSepia > 0.0){
    float l = luma(col);
    col = mix(col, vec3(l*1.07 + 0.04, l*0.87, l*0.55), fSepia);
  }
  if (fMono > 0.0) col = mix(col, vec3(luma(col)), fMono);
  if (fAmber > 0.0) col = mix(col, vec3(1.0, 0.62, 0.14)*pow(max(luma(col), 0.0), 0.85), fAmber);
  col *= 1.0 - edgeF*0.85;
  if (fScanlines > 0.0){
    float beam = tube.y*min(resolution.y,360.0);
    // Integrate the beam profile over one output pixel, including the stretched corners.
    float span = max(fwidth(beam)*3.14159265, 0.001);
    float wave = cos(6.28318531*beam)*sin(span)/span;
    float power = smoothstep(0.10, 0.83, luma(baseTex.rgb));
    float valley = 0.5 - 0.5*wave;
    float gap = mix(valley, valley*valley, power);
    col *= 1.0 + fScanlines*(0.018 - mix(0.224, 0.156, power)*gap);
  }
  if (fVHS > 0.0){
    float n = tapeNoise(floor(uv*resolution*0.67),time*24.0);
    col += n*fVHS*0.07;
    col = mix(col, vec3(luma(col)), fVHS*0.25);
  }
  if (fGrain > 0.0){
    col += tapeNoise(floor(gl_FragCoord.xy), time*24.0)*fGrain*0.18;
  }
  if (fVignette > 0.0) {
    vec2 edge = 2.0*fragTexCoord-1.0;
    col *= 1.0-0.75*fVignette*smoothstep(0.28,1.82,dot(edge,edge));
  }
  finalColor = vec4(mix(col, vec3(luma(col)), desaturation) * fragColor.rgb, baseTex.a * titleAlpha * fragColor.a);
}
