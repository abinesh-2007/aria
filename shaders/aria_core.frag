#version 460 core

#include <flutter/runtime_effect.glsl>

// =============================================================================
// ARIA — LIVING INTELLIGENCE: Sculptural 3D Raymarched Core Fragment Shader
// =============================================================================
// Uniform float layout (must match AriaCoreShaderUniforms in Dart):
//   [0, 1]   uSize          (vec2)  - logical/physical drawing rect width, height
//   [2]      uTime          (float) - continuous animation time in seconds
//   [3]      uYaw           (float) - interactive + orbital 3D yaw (radians)
//   [4]      uPitch         (float) - interactive + orbital 3D pitch (radians)
//   [5]      uDeform        (float) - surface organic displacement amplitude
//   [6]      uGyroidSpeed   (float) - internal gyroid wave velocity
//   [7]      uGyroidScale   (float) - internal gyroid spatial frequency
//   [8]      uAmplitude     (float) - real microphone amplitude (0..1) or 0
//   [9]      uTokenPulse    (float) - decaying photon burst on real token arrival
//   [10]     uSearchScan    (float) - 0..1 intensity of outward discovery sweep
//   [11]     uSpeakPulse    (float) - 0..1 smooth vocal synthesis cadence pulse
//   [12]     uErrorMix      (float) - 0..1 damped error state coloration
//   [13]     uLoadProgress  (float) - 0..1 model assembly ring progression
//   [14]     uQualitySteps  (float) - raymarch step budget (18 balanced, 34 high)
//   [15]     uIsLightTheme  (float) - 1.0 on editorial light themes, 0.0 on dark
//   [16..18] uPrimary       (vec3)  - theme primary accent (0..1 RGB)
//   [19..21] uSecondary     (vec3)  - theme secondary accent (0..1 RGB)
//   [22..24] uGlow          (vec3)  - theme luminous highlight glow (0..1 RGB)
//   [25..27] uCoreDark      (vec3)  - theme deep sculptural obsidian/core base
//   [28..30] uErrorColor    (vec3)  - theme semantic error color

uniform vec2 uSize;
uniform float uTime;
uniform float uYaw;
uniform float uPitch;
uniform float uDeform;
uniform float uGyroidSpeed;
uniform float uGyroidScale;
uniform float uAmplitude;
uniform float uTokenPulse;
uniform float uSearchScan;
uniform float uSpeakPulse;
uniform float uErrorMix;
uniform float uLoadProgress;
uniform float uQualitySteps;
uniform float uIsLightTheme;
uniform vec3 uPrimary;
uniform vec3 uSecondary;
uniform vec3 uGlow;
uniform vec3 uCoreDark;
uniform vec3 uErrorColor;

out vec4 fragColor;

const float PI = 3.14159265359;
const int MAX_RAY_STEPS = 34;

// 2D rotation helper
mat2 rot2(float a) {
  float c = cos(a);
  float s = sin(a);
  return mat2(c, -s, s, c);
}

// 3D Gyroid scalar field: smooth organic minimal-surface waves
float gyroid(vec3 p) {
  return dot(sin(p), cos(p.yzx));
}

// Rotates a 3D point into the Core's local frame (interactive drag + drift)
vec3 toLocalCore(vec3 p) {
  p.xz = rot2(uYaw) * p.xz;
  p.yz = rot2(uPitch) * p.yz;
  return p;
}

// Sculptural deformed liquid-metal sphere SDF
float mapCore(vec3 worldP) {
  vec3 p = toLocalCore(worldP);
  float r = length(p);

  // Subtle breathing radius modulated by real amplitude & speaking cadence
  float breathe = 0.018 * sin(uTime * 1.45)
                + 0.055 * uAmplitude * sin(uTime * 8.5 + p.y * 4.2)
                + 0.028 * uSpeakPulse * sin(uTime * 4.4 - r * 3.0)
                + 0.032 * uTokenPulse * exp(-abs(p.y) * 2.2);

  float baseRadius = 0.74 + breathe;

  // Dual-octave gyroid liquid-metal displacement
  float phase = uTime * uGyroidSpeed;
  vec3 gp1 = p * uGyroidScale + vec3(phase * 0.55, -phase * 0.42, phase * 0.31);
  float g1 = gyroid(gp1);

  vec3 gp2 = p * (uGyroidScale * 1.85) + vec3(-phase * 0.78, phase * 0.61, -phase * 0.49);
  float g2 = gyroid(gp2) * 0.42;

  // Acoustic harmonic ripple across latitude when listening
  float acousticRipple = sin(p.y * 12.0 - uTime * 9.0) * uAmplitude * 0.045;

  // Token-arrival radial wave travelling from bottom pole to crown
  float pulseWave = sin((p.y + 1.0) * 6.5 - uTime * 11.0) * uTokenPulse * 0.036;

  float disp = (g1 + g2) * uDeform + acousticRipple + pulseWave;

  // Scale distance safely (Lipschitz guard <= 0.65 for artifact-free steps)
  return (r - baseRadius - disp) * 0.62;
}

// Fast 4-tap tetrahedral surface normal
vec3 calcNormal(vec3 p) {
  const float h = 0.0028;
  const vec2 k = vec2(1.0, -1.0);
  return normalize(
    k.xyy * mapCore(p + k.xyy * h) +
    k.yyx * mapCore(p + k.yyx * h) +
    k.yxy * mapCore(p + k.yxy * h) +
    k.xxx * mapCore(p + k.xxx * h)
  );
}

// Cheap 2-tap local ambient occlusion inside sculpted valleys
float calcSculptAO(vec3 p, vec3 n) {
  float d1 = mapCore(p + n * 0.065);
  float d2 = mapCore(p + n * 0.16);
  float occ = clamp((0.065 - d1) * 5.2 + (0.16 - d2) * 2.1, 0.0, 0.72);
  return 1.0 - occ;
}

void main() {
  vec2 size = max(uSize, vec2(1.0));
  vec2 frag = FlutterFragCoord().xy;

  // Aspect-corrected centered UV in [-1, 1] along shortest axis
  float minDim = min(size.x, size.y);
  vec2 uv = (frag - 0.5 * size) / (0.5 * minDim);
  float radial = length(uv);

  // Soft circular containment fade so glow never clips against square bounds
  float edgeFade = 1.0 - smoothstep(0.84, 0.995, radial);
  if (edgeFade <= 0.001) {
    fragColor = vec4(0.0);
    return;
  }

  // Camera & perspective ray
  vec3 ro = vec3(0.0, 0.0, 2.75);
  vec3 rd = normalize(vec3(uv, -1.78));

  // Active accent colors blended gracefully toward semantic error when needed
  vec3 primaryCol = mix(uPrimary, uErrorColor, uErrorMix * 0.85);
  vec3 secondaryCol = mix(uSecondary, uErrorColor * 1.15, uErrorMix * 0.65);
  vec3 glowCol = mix(uGlow, uErrorColor, uErrorMix * 0.78);

  // Raymarch against sculptural core SDF
  float t = 0.0;
  float minDist = 10.0;
  bool hit = false;
  int stepBudget = int(clamp(uQualitySteps, 12.0, float(MAX_RAY_STEPS)));

  for (int i = 0; i < MAX_RAY_STEPS; i++) {
    if (i >= stepBudget) {
      break;
    }
    vec3 p = ro + rd * t;
    float d = mapCore(p);
    minDist = min(minDist, d);
    if (d < 0.0022) {
      hit = true;
      break;
    }
    t += d;
    if (t > 4.4) {
      break;
    }
  }

  // Ambient atmospheric outer aura (refined & tightly controlled on light theme)
  float auraStrength = mix(0.56, 0.28, uIsLightTheme);
  float outerGlow = exp(-max(minDist, 0.0) * 5.2) * auraStrength;
  outerGlow += exp(-radial * radial * 3.4) * (0.14 + 0.16 * uAmplitude + 0.14 * uTokenPulse) * mix(1.0, 0.45, uIsLightTheme);

  // Searching outward radar shimmer ring in the ambient halo
  float scanRingPos = fract(uTime * 0.55) * 0.62 + 0.36;
  float scanWave = exp(-abs(radial - scanRingPos) * 28.0) * uSearchScan * 0.42;

  vec3 haloColor = mix(primaryCol, secondaryCol, 0.35 + 0.25 * sin(uTime * 0.9 + uv.x * 2.2));
  vec3 finalRgb = haloColor * (outerGlow + scanWave);
  float finalAlpha = clamp((outerGlow * 0.92 + scanWave) * edgeFade, 0.0, 1.0);

  if (hit) {
    vec3 p = ro + rd * t;
    vec3 n = calcNormal(p);
    vec3 v = -rd;
    vec3 localP = toLocalCore(p);

    // Fresnel edge iridescence
    float ndv = clamp(dot(n, v), 0.0, 1.0);
    float fresnel = pow(1.0 - ndv, 2.75);
    float tightFresnel = pow(1.0 - ndv, 5.0);

    // Sculptural valley ambient occlusion
    float ao = calcSculptAO(p, n);

    // Internal refracted gyroid light currents (subsurface living energy)
    vec3 refractedDir = normalize(mix(-v, -n, 0.45));
    vec3 innerSample1 = toLocalCore(p + refractedDir * 0.26);
    vec3 innerSample2 = toLocalCore(p + refractedDir * 0.52);

    float flowT = uTime * (uGyroidSpeed * 1.15);
    float vein1 = gyroid(innerSample1 * (uGyroidScale * 1.35) + vec3(flowT, -flowT * 0.7, flowT * 0.45));
    float vein2 = gyroid(innerSample2 * (uGyroidScale * 2.05) - vec3(flowT * 0.85, flowT * 0.55, -flowT * 0.65));

    // Luminous internal filaments concentrated along zero-crossings of the gyroid
    float filament = exp(-abs(vein1) * 4.4) * 0.72 + exp(-abs(vein2) * 5.2) * 0.48;
    filament *= (0.72 + 0.55 * uAmplitude + 0.50 * uTokenPulse + 0.30 * uSpeakPulse);

    // Subsurface core radiance (stronger toward sphere center & crevices)
    float coreDepth = pow(ndv, 1.35);
    vec3 internalLight = mix(primaryCol, secondaryCol, smoothstep(-0.7, 0.7, vein1 + localP.y * 0.6));
    internalLight = mix(internalLight, glowCol, clamp(filament * 0.55 + uTokenPulse * 0.45, 0.0, 1.0));

    // Studio 3-point lighting for liquid-metal sculptural tangibility
    vec3 keyDir = normalize(vec3(-0.62, 0.76, 0.68));
    vec3 rimDir = normalize(vec3(0.78, -0.45, -0.35));
    vec3 fillDir = normalize(vec3(0.32, 0.58, 0.82));

    float keyDiff = clamp(dot(n, keyDir), 0.0, 1.0);
    float rimDiff = clamp(dot(n, rimDir), 0.0, 1.0);
    float fillDiff = clamp(dot(n, fillDir), 0.0, 1.0);

    vec3 keyHalf = normalize(keyDir + v);
    vec3 fillHalf = normalize(fillDir + v);
    float specSharp = pow(clamp(dot(n, keyHalf), 0.0, 1.0), 54.0);
    float specBroad = pow(clamp(dot(n, keyHalf), 0.0, 1.0), 12.0) * 0.34;
    float specFill = pow(clamp(dot(n, fillHalf), 0.0, 1.0), 26.0) * 0.28;

    // Iridescent metallic reflection tint shifted across surface normal
    float iridPhase = dot(n, vec3(0.55, 0.72, 0.42)) * 2.4 + uTime * 0.45;
    vec3 iridescence = mix(primaryCol, secondaryCol, 0.5 + 0.5 * sin(iridPhase));

    // Base sculptural liquid-obsidian body
    vec3 baseBody = uCoreDark * (0.55 + 0.65 * ao);
    baseBody += primaryCol * (keyDiff * 0.24 + fillDiff * 0.10) * ao;
    baseBody += secondaryCol * (rimDiff * 0.30) * ao;

    // Combine internal living plasma currents + liquid-metal sheen
    vec3 coreCol = baseBody;
    coreCol += internalLight * filament * (0.48 + 0.35 * coreDepth);
    coreCol += iridescence * fresnel * (0.82 + 0.28 * uAmplitude + 0.22 * uSpeakPulse);
    coreCol += glowCol * tightFresnel * (0.65 + 0.45 * uTokenPulse);

    // Crisp studio specular highlights
    vec3 specTint = mix(vec3(1.0), glowCol, 0.35);
    coreCol += specTint * (specSharp * 0.92 + specBroad * 0.55) + secondaryCol * specFill;

    // Model loading progressive luminous meridian band
    if (uLoadProgress > 0.001) {
      float bandY = mix(-0.85, 0.85, uLoadProgress);
      float loadBand = exp(-abs(localP.y - bandY) * 14.0);
      coreCol += glowCol * loadBand * 0.65;
    }

    // Searching horizontal telemetry scanline sweep over core surface
    if (uSearchScan > 0.01) {
      float sweepY = sin(uTime * 3.2) * 0.72;
      float sweepLine = exp(-abs(localP.y - sweepY) * 22.0) * uSearchScan;
      coreCol += secondaryCol * sweepLine * 0.78;
    }

    // Token arrival surface photon flash
    if (uTokenPulse > 0.01) {
      float burstRing = exp(-abs(ndv - 0.58) * 10.0) * uTokenPulse;
      coreCol += glowCol * burstRing * 0.55;
    }

    // Gentle filmic tone compression (preserves rich saturation without harsh clipping)
    coreCol = coreCol / (coreCol + vec3(0.68)) * 1.48;
    coreCol = clamp(coreCol, 0.0, 1.0);

    // Soft anti-aliased limb transition into the surrounding atmospheric halo
    float limbAA = smoothstep(0.0, 0.14, ndv);
    finalRgb = mix(finalRgb + coreCol * 0.65, coreCol, limbAA);
    finalAlpha = clamp(max(finalAlpha, smoothstep(0.0, 0.05, ndv + 0.02)) * edgeFade, 0.0, 1.0);
  }

  // Premultiplied alpha output required by Flutter FragmentShader compositing
  fragColor = vec4(finalRgb * finalAlpha, finalAlpha);
}
