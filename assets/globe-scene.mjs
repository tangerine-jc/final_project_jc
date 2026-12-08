import {
  BackSide, BufferAttribute, BufferGeometry, Color, LineSegments,
  Mesh, Raycaster, RepeatWrapping, ShaderMaterial, SphereGeometry, SRGBColorSpace,
  TextureLoader, Vector2, Vector3
} from "./vendor/three.core-0.183.0.min.mjs";
import {
  atmosphereFragment, atmosphereVertex, cloudFragment, surfaceFragment, surfaceVertex
} from "./watched-earth/shaders.mjs";

const CLOUD_RADIUS = 1.006;
const ATMOSPHERE_RADIUS = 1.025;
const GROUND_OFFSET = .002;

// Fixed geographic directions give the opening North America view both daylight
// and a readable night side. They do not encode the dates of the flight records.
export async function prepareEarth() {
  const loader = new TextureLoader();
  const names = ["earth-day-4k", "earth-night-2k", "earth-clouds-2k", "earth-data-4k"];
  const [day, night, clouds, relief] = await Promise.all(names.map(name =>
    loader.loadAsync(new URL(`watched-earth/${name}.webp`, import.meta.url).href)));
  day.colorSpace = night.colorSpace = SRGBColorSpace;
  clouds.wrapS = RepeatWrapping;
  return { day, night, clouds, relief };
}

export function installEarth(globe, textures, lite) {
  const { day, night, clouds, relief } = textures;
  const radius = globe.getGlobeRadius();
  const direction = (latitude, longitude) => {
    const { x, y, z } = globe.getCoords(latitude, longitude);
    return new Vector3(x, y, z).normalize();
  };
  const uniform = value => ({ value });
  const uSunDir = uniform(direction(12, -10));
  const uMoonDir = uniform(direction(29, -151));
  const uTwilightColor = uniform(new Color("#eab28b"));
  const uClouds = uniform(clouds);
  const uCloudOffset = uniform(0);
  const uSunIntensity = uniform(1.27);
  const defines = lite ? { LITE: "" } : {};
  const surface = new ShaderMaterial({
    defines, vertexShader: surfaceVertex, fragmentShader: surfaceFragment,
    uniforms: {
      uDay: uniform(day), uNight: uniform(night), uClouds, uData: uniform(relief),
      uDataTexel: uniform(new Vector2(1 / relief.image.width, 1 / relief.image.height)),
      uSunDir, uMoonDir, uCloudOffset, uSunIntensity, uTwilightColor,
      uBump: uniform(.01), uCloudHeight: uniform(CLOUD_RADIUS - 1),
      uCityColor: uniform(new Color("#fac78d")), uHazeColor: uniform(new Color("#b4cde6")),
      uNightTint: uniform(new Color(.86, .92, 1)), uReveal: uniform(1)
    }
  });
  globe.globeMaterial(surface).showAtmosphere(false).globeCurvatureResolution(lite ? 2.3 : 1.4);
  const addShell = (name, scale, segments, material) => {
    const mesh = new Mesh(new SphereGeometry(radius * scale, segments, Math.round(segments / 2)), material);
    mesh.name = name;
    mesh.rotation.y = -Math.PI / 2;
    mesh.raycast = () => {};
    globe.scene().add(mesh);
  };
  addShell("Watched cloud shell", CLOUD_RADIUS, lite ? 72 : 128, new ShaderMaterial({
    defines, vertexShader: surfaceVertex, fragmentShader: cloudFragment,
    transparent: true, depthWrite: false,
    uniforms: {
      uClouds, uSunDir, uMoonDir, uCloudOffset, uSunIntensity, uTwilightColor,
      uTexel: uniform(new Vector2(1 / clouds.image.width, 1 / clouds.image.height)),
      uCloudColor: uniform(new Color("#e4e3de")), uNightColor: uniform(new Color("#101a27")),
      uCloudFade: uniform(1), uOpacity: uniform(.93)
    }
  }));
  addShell("Watched atmosphere", ATMOSPHERE_RADIUS, 96, new ShaderMaterial({
    vertexShader: atmosphereVertex, fragmentShader: atmosphereFragment,
    side: BackSide, transparent: true, depthWrite: false,
    uniforms: {
      uSunDir, uTwilightColor, uRadius: uniform(radius), uShell: uniform(ATMOSPHERE_RADIUS),
      uScaleHeight: uniform(.0052), uRayleigh: uniform(new Color("#77a8e9")),
      uHorizon: uniform(new Color("#dcebf9")), uIntensity: uniform(.59), uReveal: uniform(1)
    }
  }));
}

const routeVertex = /* glsl */ `
  attribute vec4 route;
  varying vec4 vRoute;
  void main() {
    vRoute = route;
    gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
  }
`;
const routeFragment = /* glsl */ `
  uniform float time;
  uniform float motion;
  uniform float origin;
  uniform float emphasis;
  varying vec4 vRoute;
  void main() {
    float focused = 1.0 - step(0.5, abs(vRoute.w - origin));
    float strength = 0.020 + vRoute.x * 0.14;
    strength *= mix(1.0, mix(0.24, 1.50, focused), emphasis);
    float pulse = smoothstep(0.73, 0.92, fract(vRoute.y * 1.9 + vRoute.z - time * 0.095));
    strength *= 0.78 + 0.52 * pulse * motion;
    vec3 tint = mix(vec3(0.18, 0.50, 0.44), vec3(0.74, 0.87, 0.73), vRoute.x);
    tint = mix(tint, vec3(0.95, 0.61, 0.31), focused);
    gl_FragColor = vec4(tint, strength);
  }
`;

// Native arc tubes remain the foreground focus layer. The fixed network is a
// single LineSegments draw with per-vertex route volume, direction and origin.
export function addNetwork(globe, routes) {
  const radius = globe.getGlobeRadius();
  const peak = routes[0].scheduled;
  const ports = new Map();
  function axis(airport) {
    if (!ports.has(airport.id)) {
      const { x, y, z } = globe.getCoords(airport.lat, airport.lng);
      ports.set(airport.id, new Vector3(x, y, z).normalize());
    }
    return ports.get(airport.id);
  }

  const definitions = routes.map(route => {
    const from = axis(route.from);
    const to = axis(route.to);
    const angle = from.angleTo(to);
    const segments = Math.max(5, Math.min(32, Math.ceil(angle / .037)));
    return { route, from, to, angle, segments };
  });
  const segmentCount = definitions.reduce((sum, row) => sum + row.segments, 0);
  const vertices = new Float32Array(segmentCount * 6);
  const attributes = new Float32Array(segmentCount * 8);
  const segmentRoutes = new Uint16Array(segmentCount);
  let vertex = 0;
  const p = new Vector3();
  const q = new Vector3();

  for (const [index, { route, from, to, angle, segments }] of definitions.entries()) {
    const sinAngle = Math.sin(angle);
    const altitude = angle * (route.from.id < route.to.id ? .33 : .44);
    const control = (t, target) => {
      if (sinAngle < 1e-5) return target.copy(from).lerp(to, t).normalize();
      return target.copy(from).multiplyScalar(Math.sin((1 - t) * angle) / sinAngle)
        .addScaledVector(to, Math.sin(t * angle) / sinAngle);
    };
    const a = control(.25, new Vector3()).multiplyScalar(radius * (1 + 1.5 * altitude));
    const b = control(.75, new Vector3()).multiplyScalar(radius * (1 + 1.5 * altitude));
    const start = from.clone().multiplyScalar(radius * (1 + GROUND_OFFSET));
    const end = to.clone().multiplyScalar(radius * (1 + GROUND_OFFSET));
    const phase = ((route.from.id * 97 + route.to.id * 17) % 101) / 101;
    const volume = Math.pow(route.scheduled / peak, .42);
    const curve = (t, target) => {
      const s = 1 - t;
      return target.copy(start).multiplyScalar(s ** 3)
        .addScaledVector(a, 3 * s * s * t).addScaledVector(b, 3 * s * t * t)
        .addScaledVector(end, t ** 3);
    };
    curve(0, p);
    for (let i = 0; i < segments; i += 1) {
      const t = (i + 1) / segments;
      curve(t, q);
      segmentRoutes[vertex / 2] = index;
      p.toArray(vertices, vertex * 3);
      q.toArray(vertices, (vertex + 1) * 3);
      attributes.set([volume, i / segments, phase, route.from.id], vertex * 4);
      attributes.set([volume, t, phase, route.from.id], (vertex + 1) * 4);
      vertex += 2;
      p.copy(q);
    }
  }

  const geometry = new BufferGeometry();
  geometry.setAttribute("position", new BufferAttribute(vertices, 3));
  geometry.setAttribute("route", new BufferAttribute(attributes, 4));
  const uniforms = {
    time: { value: 0 }, motion: { value: 0 }, origin: { value: -1 }, emphasis: { value: 0 }
  };
  const network = new LineSegments(geometry, new ShaderMaterial({
    vertexShader: routeVertex, fragmentShader: routeFragment, uniforms,
    transparent: true, depthWrite: false
  }));
  network.name = "All directional routes";
  network.userData.routeCount = routes.length;
  network.raycast = () => {}; // Keep native hover from raycasting the entire network per frame.
  let then = 0;
  network.onBeforeRender = () => {
    const now = performance.now();
    if (then && uniforms.motion.value) uniforms.time.value += Math.min(.045, (now - then) / 1000);
    then = now;
  };
  globe.scene().add(network);

  const ray = new Raycaster();
  const cursor = new Vector2();
  return {
    motion(playing) {
      uniforms.motion.value = Number(playing);
      then = 0;
    },
    focus(airport, selection) {
      uniforms.origin.value = airport?.id || -1;
      uniforms.emphasis.value = Number(Boolean(airport || selection));
    },
    pick(event) {
      const bounds = globe.renderer().domElement.getBoundingClientRect();
      cursor.set(
        (event.clientX - bounds.left) / bounds.width * 2 - 1,
        1 - (event.clientY - bounds.top) / bounds.height * 2
      );
      ray.setFromCamera(cursor, globe.camera());
      const origin = ray.ray.origin;
      const towardCenter = -origin.dot(ray.ray.direction);
      const discriminant = towardCenter ** 2 - origin.lengthSq() + radius ** 2;
      const globeHit = discriminant >= 0 ? towardCenter - Math.sqrt(discriminant) : Infinity;
      ray.params.Line.threshold = Math.max(.36, ray.ray.origin.length() / bounds.height * 1.6);
      const hits = [];
      LineSegments.prototype.raycast.call(network, ray, hits);
      let best;
      let nearest = Infinity;
      for (const hit of hits) {
        if (hit.distance > globeHit + .1) continue;
        const miss = ray.ray.distanceSqToPoint(hit.point);
        if (miss < nearest) {
          nearest = miss;
          best = hit;
        }
      }
      return best && routes[segmentRoutes[Math.floor(best.index / 2)]];
    }
  };
}
