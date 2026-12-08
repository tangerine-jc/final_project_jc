// Adapted from Watched.earth by Armaan Gupta (MIT).
// Source revision 2da3000fd62e3d9702155ffa9156ba00d9886133.
// See Watched-MIT.txt. The airline globe uses only the Earth layers,
// with the geographic frame shared with Globe.GL.
export const COMMON = `
  #define EARTH_PI 3.141592653589793
  #define EARTH_TWO_PI 6.283185307179586
  float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
  float sat01(float x) { return clamp(x, 0.0, 1.0); }
  // exp(−x²) without pow(): GLSL leaves pow() undefined for a negative base and Apple GPUs (Metal) return NaN,
  // which the bloom mip chain spreads into flickering black squares. Never use pow(x, 2.0) on signed values.
  float gauss(float x) { return exp(-x * x); }
`
export const TANGENT_FRAME = `
  void tangentFrame(vec3 n, out vec3 east, out vec3 north) {
    vec3 e = vec3(n.z, 0.0, -n.x);
    float l = length(e);
    east = l < 1e-6 ? vec3(0.0, 0.0, -1.0) : e / l;
    north = cross(n, east);
  }
`
export const CLOUD_COVER = `
  float cloudCover(float c) { return smoothstep(0.16, 0.78, c); }
`
export const OUTPUT = `
  #include <tonemapping_fragment>
  #include <colorspace_fragment>
`
export const surfaceVertex = `
  varying vec3 vPos;
  varying vec2 vUv;
  void main() {
    vUv = uv;
    vPos = (modelMatrix * vec4(position, 1.0)).xyz;
    gl_Position = projectionMatrix * viewMatrix * vec4(vPos, 1.0);
  }
`
export const surfaceFragment = `
  ${COMMON}
  ${TANGENT_FRAME}
  ${CLOUD_COVER}
  uniform sampler2D uDay;
  uniform sampler2D uNight;
  uniform sampler2D uClouds;
  uniform sampler2D uData;
  uniform vec2 uDataTexel;      // 1 / data texture size
  uniform vec3 uSunDir;
  uniform vec3 uMoonDir;
  uniform float uCloudOffset;
  uniform float uSunIntensity;
  uniform float uBump;          // relief exaggeration, Earth radii per unit of the R channel
  uniform float uCloudHeight;   // cloud shell height above the surface, Earth radii
  uniform vec3 uCityColor;
  uniform vec3 uTwilightColor;
  uniform vec3 uHazeColor;
  uniform vec3 uNightTint;
  uniform float uReveal;

  varying vec3 vPos;
  varying vec2 vUv;

  vec3 gradeDay(vec3 c, float ocean) {
    float l = luma(c);
    // −12% saturation, cool-neutral balance.
    c = mix(vec3(l), c, 0.88) * vec3(0.96, 0.99, 1.03);
    // Oceans: deep and quiet, toward ink-navy, so land, cloud and the glint carry the image.
    vec3 sea = mix(vec3(l), c, 0.55) * vec3(0.46, 0.56, 0.7);
    return mix(c, sea, ocean);
  }

  void main() {
    vec3 N = normalize(vPos);
    vec3 V = normalize(cameraPosition - vPos);
    vec3 L = normalize(uSunDir);
    float NdL = dot(N, L);
    vec3 E, Nn;
    tangentFrame(N, E, Nn);
    float cosLat = max(length(N.xz), 0.04);

    // ── data: elevation (R) + ocean mask (G)
    vec4 data = texture2D(uData, vUv);
    float ocean = smoothstep(0.35, 0.65, data.g);
    float land = 1.0 - ocean;

    // ── relief: central differences over 1.5 texels, converted to slope per radian on the sphere.
    // LITE (phones): no relief fetches; at phone sizes the 1k elevation map reads as noise anyway.
  #ifdef LITE
    vec3 Nb = N;
  #else
    vec2 du = vec2(uDataTexel.x * 1.5, 0.0);
    vec2 dv = vec2(0.0, uDataTexel.y * 1.5);
    float hE = texture2D(uData, vUv + du).r;
    float hW = texture2D(uData, vUv - du).r;
    float hN = texture2D(uData, vUv + dv).r;
    float hS = texture2D(uData, vUv - dv).r;
    vec2 slope = vec2((hE - hW) / (2.0 * du.x * EARTH_TWO_PI * cosLat), (hN - hS) / (2.0 * dv.y * EARTH_PI));
    // The elevation source is soft at coastlines: keep relief off the sea and fade it out at the poles' pinch.
    float reliefMask = land * smoothstep(0.02, 0.12, cosLat);
    vec3 Nb = normalize(N - uBump * reliefMask * (slope.x * E + slope.y * Nn));
  #endif

    // ── clouds (for shadows and to dim lights / glint)
    vec2 cloudUv = vUv + vec2(uCloudOffset, 0.0);
    float cloudHere = cloudCover(texture2D(uClouds, cloudUv).r);
  #ifdef LITE
    // One fetch: the shadow sits under its cloud (the sun-ward offset is a few pixels at phone scale).
    float cloudShadow = cloudHere;
  #else
    // The cloud above a surface point P that shades it sits toward the sun, displaced by h / N·L.
    vec2 sunT = vec2(dot(L, E), dot(L, Nn));
    vec2 shift = sunT * (uCloudHeight / max(NdL, 0.12)) * vec2(1.0 / (EARTH_TWO_PI * cosLat), 1.0 / EARTH_PI);
    float cloudShadow = cloudCover(texture2D(uClouds, cloudUv + shift).r);
  #endif

    // ── day
    vec3 dayTex = texture2D(uDay, vUv).rgb;
    // A touch of contrast in linear light: deeper mid-tones, highlights kept.
    vec3 albedo = pow(gradeDay(dayTex, ocean), vec3(1.12)) * 1.06;
    // Soft terminator: the sun is a disc and the atmosphere scatters past the geometric line.
    float dayMix = smoothstep(-0.05, 0.09, NdL);
    float lambert = sat01((NdL + 0.04) / 1.04);
    // Relief as a bounded hill-shade on top of the geometric light: slopes brighten / darken, never go black.
    float relief = clamp(1.0 + (dot(Nb, L) - NdL) * 2.2, 0.62, 1.32);
    vec3 day = albedo * uSunIntensity * lambert * mix(1.0, relief, smoothstep(0.0, 0.08, NdL));
    // Low sun: light that grazed the atmosphere arrives reddened.
    float lowSun = gauss((NdL - 0.03) / 0.11);
    day *= mix(vec3(1.0), vec3(1.0, 0.74, 0.55), lowSun * 0.5);
    day *= 1.0 - 0.38 * cloudShadow * smoothstep(0.0, 0.2, NdL);

    // Ocean glint: a tight core plus a broad sheen, Fresnel-weighted, killed by cloud and low sun.
    vec3 H = normalize(L + V);
    float NdH = max(dot(N, H), 0.0);
    float VdH = max(dot(V, H), 0.0);
    float fres = 0.02 + 0.98 * pow(sat01(1.0 - VdH), 5.0);
    float spec = pow(NdH, 220.0) * 0.55 + pow(NdH, 28.0) * 0.045;
    spec *= (0.35 + fres) * ocean * (1.0 - 0.9 * cloudHere) * smoothstep(0.0, 0.25, NdL);
    day += vec3(1.0, 0.97, 0.92) * spec * uSunIntensity;

    // Day-side haze toward the limb (Rayleigh-ish, pale blue-white), continuous with the atmosphere rim.
    float NdV = max(dot(N, V), 0.0);
    float limb = pow(sat01(1.0 - NdV), 3.2);
    float hazeLight = smoothstep(0.02, 0.45, NdL);
    day = mix(day, uHazeColor * uSunIntensity * 0.4 * hazeLight, limb * 0.7 * smoothstep(-0.02, 0.2, NdL));

    // ── night
    vec3 nightTex = texture2D(uNight, vUv).rgb;
    float nl = luma(nightTex);
    // Night ground: never a void (PRD-09). A cool-neutral floor clearly above space (#07080A): night ocean
    // ≈ #0E1114 (linear 0.0046, 0.0057, 0.0070), land a shade lighter, plus faint earthshine from the day albedo
    // so coastlines and ice read. City lights sit far above this, so their contrast is kept.
    float earthshine = luma(dayTex) * 0.012;
    vec3 nightBase = vec3(0.0046, 0.0057, 0.0070) * mix(1.3, 1.0, ocean) + uNightTint * earthshine + vec3(nl) * uNightTint * 0.25;
    // Lights: isolate from the map's base, sodium amber with warmer-white cores; only the brightest cores
    // exceed 1.0, so the bloom stays a whisper.
    float lights = smoothstep(0.014, 0.55, nl);
    lights = pow(lights, 1.45);
    float lightsOn = 1.0 - smoothstep(-0.14, 0.03, NdL);
    vec3 cityTint = mix(uCityColor, vec3(1.0, 0.8, 0.58), lights * lights * lights * 0.8);
    vec3 city = cityTint * lights * (1.0 - 0.45 * cloudHere) * 1.7;
    vec3 night = nightBase + city * lightsOn;
    // A separate, cooler light adds directional relief on the night side.
    vec3 moon = normalize(uMoonDir);
    float moonLight = max(dot(Nb, moon), 0.0);
    night += albedo * vec3(0.13, 0.22, 0.36) * moonLight;
    vec3 col = mix(night, day, dayMix);

    // ── twilight: the faintest warm glow just past the terminator (the dark side is nearly ink, so this is tiny)
    float dusk = gauss((NdL + 0.035) / 0.05);
    col += uTwilightColor * dusk * 0.012;

    gl_FragColor = vec4(col * uReveal, 1.0);
    ${OUTPUT}
  }
`
export const cloudFragment = `
  ${COMMON}
  ${TANGENT_FRAME}
  ${CLOUD_COVER}


  uniform float uCloudFade;     // camera-height fade: the global weather layer steps aside for close views

  uniform sampler2D uClouds;
  uniform vec2 uTexel;
  uniform vec3 uSunDir;
  uniform vec3 uMoonDir;
  uniform float uCloudOffset;
  uniform float uSunIntensity;
  uniform vec3 uCloudColor;
  uniform vec3 uTwilightColor;
  uniform vec3 uNightColor;
  uniform float uOpacity;

  varying vec3 vPos;
  varying vec2 vUv;

  void main() {
    vec3 N = normalize(vPos);
    vec3 V = normalize(cameraPosition - vPos);
    vec3 L = normalize(uSunDir);
    float NdL = dot(N, L);
    vec3 E, Nn;
    tangentFrame(N, E, Nn);
    float cosLat = max(length(N.xz), 0.04);

    vec2 uv = vUv + vec2(uCloudOffset, 0.0);
    float c = texture2D(uClouds, uv).r;
    float cover = cloudCover(c);
    if (cover < 0.004) discard;

    // Self-shading: treat coverage as thickness, light its gradient (thick cores bulge toward the sun).
    // LITE (phones): skip the 4 gradient fetches; decks get a coverage-based shade instead.
  #ifdef LITE
    float shade = mix(0.86, 1.02, cover) * mix(0.78, 1.06, sat01(NdL * 0.5 + 0.5));
  #else
    vec2 du = vec2(uTexel.x * 2.0, 0.0);
    vec2 dv = vec2(0.0, uTexel.y * 2.0);
    float gx = texture2D(uClouds, uv + du).r - texture2D(uClouds, uv - du).r;
    float gy = texture2D(uClouds, uv + dv).r - texture2D(uClouds, uv - dv).r;
    vec3 Nc = normalize(N - 0.9 * (gx / cosLat * E + gy * Nn));
    float shade = mix(0.78, 1.06, sat01(dot(Nc, L) * 0.5 + 0.5));
  #endif

    float dayMix = smoothstep(-0.05, 0.12, NdL);
    float lambert = sat01((NdL + 0.08) / 1.08);
    vec3 lit = uCloudColor * uSunIntensity * mix(0.32, 1.0, lambert) * shade;
    // Sunset: clouds near the terminator catch warm, low light.
    float band = gauss((NdL - 0.02) / 0.06);
    lit = mix(lit, uTwilightColor * uSunIntensity * 0.5, band * 0.38);

    float moon = max(dot(N, normalize(uMoonDir)), 0.0);
    vec3 moonlit = uNightColor + vec3(0.04, 0.085, 0.16) * moon;
    vec3 col = mix(moonlit, lit, dayMix);
    // Thin decks stay translucent; on the night side clouds are a faint veil.
    float alpha = cover * mix(0.20 + 0.21 * moon, 0.94, dayMix) * uOpacity;
    // Toward the limb clouds sink into the haze rather than outlining the disc.
    float limb = pow(sat01(1.0 - dot(N, V)), 4.0);
    alpha *= 1.0 - 0.55 * limb;

    alpha *= uCloudFade;
    if (alpha < 0.002) discard;

    gl_FragColor = vec4(col, alpha);
    ${OUTPUT}
  }
`
export const atmosphereVertex = `
  varying vec3 vPos;
  void main() {
    vPos = (modelMatrix * vec4(position, 1.0)).xyz;
    gl_Position = projectionMatrix * viewMatrix * vec4(vPos, 1.0);
  }
`
export const atmosphereFragment = `
  ${COMMON}
  uniform vec3 uSunDir;
  uniform float uRadius;       // Globe.GL uses scene units for its radius
  uniform float uShell;        // outer radius of the shell
  uniform float uScaleHeight;  // visual scale height, Earth radii
  uniform vec3 uRayleigh;      // pale blue-white
  uniform vec3 uHorizon;       // whiter near the surface
  uniform vec3 uTwilightColor;
  uniform float uIntensity;
  uniform float uReveal;
  varying vec3 vPos;

  void main() {
    vec3 ro = cameraPosition / uRadius;
    vec3 rd = normalize(vPos / uRadius - ro);
    float tca = -dot(ro, rd);
    vec3 pc = ro + rd * tca;            // tangent point (closest approach to the centre)
    float b = length(pc);
    if (b < 1.0) discard;               // behind the planet (depth test also catches it)
    float h = b - 1.0;
    vec3 n = pc / b;
    vec3 L = normalize(uSunDir);

    // Chord optical depth of an exponential atmosphere ∝ exp(−h/H)·sqrt(b·H); fade to zero at the shell.
    float od = exp(-h / uScaleHeight);
    od *= 1.0 - smoothstep(0.55, 1.0, h / (uShell - 1.0));

    float mu = dot(n, L);
    // Lit side of the limb; light reaches a little past the terminator at altitude.
    float lit = mix(0.09, 1.0, smoothstep(-0.22, 0.28, mu));
    float cosT = dot(rd, L);
    float rayleigh = 0.75 * (1.0 + cosT * cosT);
    float forward = pow(max(cosT, 0.0), 10.0) * smoothstep(-0.25, 0.1, mu);
    float twilight = gauss((mu - 0.02) / 0.14);

    vec3 tint = mix(uHorizon, uRayleigh, smoothstep(0.0, 2.5 * uScaleHeight, h));
    vec3 col = tint * rayleigh * lit + uHorizon * forward * 1.6;
    col = mix(col, uTwilightColor * 0.9, twilight * 0.35 * lit);
    // The surrounding page is visible through the shell. Carry the optical
    // depth in alpha so the night rim cannot darken the transparent canvas.
    float alpha = clamp(od * uIntensity * uReveal * (0.24 + 0.75 * lit + 0.15 * forward), 0.0, 0.82);
    if (alpha < 0.002) discard;
    gl_FragColor = vec4(col, alpha);
    ${OUTPUT}
  }
`
