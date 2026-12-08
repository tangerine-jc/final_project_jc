(() => {
  "use strict";

  const assetRoot = new URL(".", document.currentScript.src);
  const byId = id => document.getElementById(id);
  const stage = document.querySelector(".map-stage");
  const host = byId("route-globe");
  const status = byId("map-status");
  const coverage = byId("map-coverage");
  const selectedLink = byId("map-selected-link");
  const globeLink = byId("return-to-globe");
  const search = byId("airport-search");
  const airportSelect = byId("airport-select");
  const routeSelect = byId("route-select");
  const detail = byId("route-detail");
  const motion = byId("map-motion");
  const reset = byId("map-reset");
  const touchMode = byId("map-camera-mode");
  const allAirports = byId("all-airports");
  const quickPicks = [...document.querySelectorAll("[data-airport]")];
  const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)");
  const compact = matchMedia("(max-width: 900px)");
  const number = new Intl.NumberFormat("en-US");
  const percent = new Intl.NumberFormat("en-US", {
    style: "percent", minimumFractionDigits: 2, maximumFractionDigits: 2
  });
  const points = new Intl.NumberFormat("en-US", {
    minimumFractionDigits: 2, maximumFractionDigits: 2, signDisplay: "exceptZero"
  });
  let globe;
  let network;
  let hoveredArc;
  let routeByKey;
  let ready = false;
  let data;
  let airports;
  let byCode;
  let outbound;
  let ranked;
  let choices = [];
  let origin = null;
  let selected = null;
  let visible = false;
  let userPaused = false;
  let frameRunning = false;

  function node(tag, text, className) {
    const element = document.createElement(tag);
    if (className) element.className = className;
    element.textContent = text;
    return element;
  }

  function updateUrl() {
    const url = new URL(location.href);
    if (origin) url.searchParams.set("airport", origin.code);
    else url.searchParams.delete("airport");
    if (selected) url.searchParams.set("route", `${selected.from.code}-${selected.to.code}`);
    else url.searchParams.delete("route");
    if (url.href !== location.href && location.protocol !== "file:") {
      history.replaceState(history.state, "", url);
    }
  }

  function routeOptions() {
    return origin ? outbound.get(origin.id) || [] : ranked.slice(0, 180);
  }

  function updateAirportOptions() {
    const query = search.value.trim().toLowerCase();
    const matched = choices.filter(airport => airport.search.includes(query));
    const options = matched.map(airport =>
      new Option(`${airport.code} · ${airport.city}`, airport.id));
    if (origin && !matched.includes(origin)) {
      options.unshift(new Option(`${origin.code} · ${origin.city}`, origin.id));
    }
    airportSelect.replaceChildren(new Option("All airports", ""), ...options);
    airportSelect.value = origin ? origin.id : "";
    byId("airport-search-status").textContent = query
      ? `${number.format(matched.length)} matching airports`
      : "";
    return matched;
  }

  function updateRouteOptions() {
    const routes = routeOptions();
    const options = routes.map(route => new Option(
      `${route.from.code} to ${route.to.code} · ${number.format(route.scheduled)} flights`,
      route.key
    ));
    if (selected && !routes.includes(selected)) {
      options.unshift(new Option(`${selected.from.code} to ${selected.to.code}`, selected.key));
    }
    routeSelect.replaceChildren(new Option("Choose a route", ""), ...options);
    routeSelect.value = selected?.key || "";
    routeSelect.disabled = !routes.length;
  }

  function updateDetails() {
    selectedLink.hidden = !selected;
    if (!selected) {
      const text = origin
        ? `${origin.code} · ${origin.name}. ${number.format(routeOptions().length)} outbound routes in the study.`
        : `${number.format([...outbound.values()].reduce((sum, rows) => sum + rows.length, 0))} observed directional airport pairs.`;
      detail.replaceChildren(node("p", text, "detail-summary"),
        node("p", "Choose a route for its arrival rates, valid-arrival counts and scheduled volume."));
      return;
    }

    const { from, to, scheduled, morningValid, laterValid, morningLate, laterLate } = selected;
    const groups = [
      { label: "Morning", late: morningLate, valid: morningValid },
      { label: "Later", late: laterLate, valid: laterValid }
    ];
    const adequate = groups.every(group => group.valid >= data.minimum);
    const rates = node("dl", "", "route-rates");
    for (const { label, late, valid } of groups) {
      const group = node("div", "");
      group.append(node("dt", label),
        node("dd", valid >= data.minimum ? percent.format(late / valid) : "Small sample"),
        node("dd", `${number.format(late)} late / ${number.format(valid)} valid arrivals`));
      rates.append(group);
    }
    const gap = node("div", "");
    gap.append(node("dt", "Morning minus later"),
      node("dd", adequate ? `${points.format(100 * (morningLate / morningValid - laterLate / laterValid))} pp` : "Unavailable"));
    rates.append(gap);
    const note = adequate
      ? "Late means at least 15 minutes after scheduled arrival. Rates pool completed, non-diverted flights with valid arrival delays across carriers and months."
      : `Rates require at least ${data.minimum} valid arrivals in the displayed period. The gap requires ${data.minimum} in each period.`;
    detail.replaceChildren(
      node("h3", `${from.code} → ${to.code}`),
      node("p", `${from.city} to ${to.city} · ${number.format(scheduled)} scheduled flights across all hours.`),
      node("p", "Pooled observed rate", "detail-basis"), rates, node("p", note, "detail-note")
    );
  }

  function lookAt(place) {
    if (!ready) return;
    const airportView = place && Number.isFinite(place.lat)
      ? { lat: place.lat, lng: place.lng, altitude: 0.98 }
      : data.center;
    globe.pointOfView(airportView, reduceMotion.matches || !visible ? 0 : 680);
  }

  function selectOrigin(airport, focus = true) {
    origin = airport;
    selected = null;
    search.value = "";
    updateAirportOptions();
    updateRouteOptions();
    for (const button of quickPicks) {
      button.setAttribute("aria-pressed", String(button.dataset.airport === origin?.code));
    }
    allAirports.setAttribute("aria-pressed", String(!origin));
    updateDetails();
    drawRoutes();
    updateUrl();
    if (focus) lookAt(origin);
  }

  function selectRoute(route) {
    selected = route || null;
    updateRouteOptions();
    updateDetails();
    drawRoutes();
    updateUrl();
  }

  function colorRoute(route) {
    if (route === selected) return ["#fff4d6", "#ffd896"];
    if (origin && route.from === origin) return ["rgba(238,168,97,0.58)", "rgba(255,219,157,0.93)"];
    if (origin || selected) return "rgba(126,184,177,0.17)";
    return ["rgba(105,198,183,0.42)", "rgba(163,230,212,0.84)"];
  }

  function drawRoutes() {
    if (!ready) return;
    const fromOrigin = origin ? routeOptions().filter(route => route.mapped) : [];
    const arcs = origin ? fromOrigin : ranked.slice(0, compact.matches ? 55 : 94);
    const highlight = selected?.mapped && !arcs.includes(selected) ? [...arcs, selected] : arcs;
    network.focus(origin, selected);
    const busiest = ranked[0].scheduled;
    globe
      .arcColor(route => colorRoute(route))
      .arcStroke(route => 0.09 + 0.28 * Math.sqrt(route.scheduled / busiest))
      .arcLabel(route => `${route === selected ? "Selected · " : ""}${route.from.code} → ${route.to.code}`)
      .pointColor(airport => airport === origin ? "#fff0ce" : "#c3eedf")
      .pointRadius(airport => airport === origin ? .48 : .27)
      .arcsData(highlight)
      .pointsMerge(true)
      .pointsData(data.airports)
      .ringsData(origin && Number.isFinite(origin.lat) ? [origin] : []);
    const selection = selected
      ? ` Selected ${selected.from.code} to ${selected.to.code}${selected.mapped ? "." : " (list only)."}`
      : "";
    coverage.textContent = origin
      ? `${number.format(fromOrigin.length)} routes from ${origin.code} highlighted · ${number.format(ranked.length)} routes total.${selection}`
      : `All ${number.format(ranked.length)} observed directional routes.${selection}`;
  }

  function syncMotion() {
    if (!ready) return;
    const playing = !reduceMotion.matches && !userPaused;
    motion.dataset.paused = String(!playing);
    motion.textContent = playing ? "Pause motion" : "Play motion";
    motion.disabled = reduceMotion.matches;
    if (reduceMotion.matches) motion.textContent = "Motion off";
    globe.controls().enableDamping = playing;
    network.motion(playing);
    globe.arcDashAnimateTime(playing ? 9800 : 0)
      .arcDashGap(playing ? .18 : 0);
    const shouldRender = visible && !document.hidden;
    if (shouldRender !== frameRunning) {
      if (shouldRender) globe.resumeAnimation();
      else globe.pauseAnimation();
      frameRunning = shouldRender;
    }
    stage.dataset.frameState = shouldRender ? "running" : "paused";
  }

  function showStatic(message) {
    if (globe) globe.pauseAnimation();
    ready = false;
    frameRunning = false;
    stage.dataset.frameState = "paused";
    stage.dataset.mapState = "static";
    stage.removeAttribute("tabindex");
    stage.removeAttribute("aria-describedby");
    globeLink.hidden = true;
    for (const control of [motion, reset, touchMode, byId("map-zoom")]) control.hidden = true;
    if (ranked) coverage.textContent = `Static view · ${number.format(ranked.length)} observed directional routes.`;
    status.textContent = message;
  }

  function airportNearPointer(event, byForegroundArc = false) {
    const { left, top } = globe.renderer().domElement.getBoundingClientRect();
    const camera = globe.camera().position;
    const surface = globe.getGlobeRadius() ** 2;
    const touch = event.pointerType === "touch";
    let distance = byForegroundArc ? (touch ? 9 : 3) : (touch ? 13 : 8);
    let nearest = null;

    // Flight tubes often cross a hub. Give the nearest visible airport a
    // small selection area around the dot, independent of raycast order.
    for (const airport of globe.pointsData()) {
      const { x, y, z } = globe.getCoords(airport.lat, airport.lng);
      if (camera.x * x + camera.y * y + camera.z * z <= surface) continue;
      const point = globe.getScreenCoords(airport.lat, airport.lng, .005);
      const separation = Math.hypot(point.x + left - event.clientX, point.y + top - event.clientY);
      if (separation < distance) {
        nearest = airport;
        distance = separation;
      }
    }
    return nearest;
  }

  function selectMapItem(event, foregroundRoute) {
    if (!ready) return;
    const airport = airportNearPointer(event, Boolean(foregroundRoute));
    if (airport) selectOrigin(airport);
    else {
      const route = foregroundRoute || network.pick(event);
      if (route) selectRoute(route);
    }
  }

  function resize() {
    if (!globe) return;
    const { width, height } = stage.getBoundingClientRect();
    if (width && height) globe.width(Math.round(width)).height(Math.round(height));
  }

  function initializeGlobe(scene, textures) {
    globe = new window.Globe(host, {
      animateIn: false,
      rendererConfig: { alpha: true, antialias: true, powerPreference: "low-power" }
    });
    globe
      .backgroundColor("rgba(0,0,0,0)")
      .pointOfView(data.center)
      .arcStartLat(route => route.from.lat)
      .arcStartLng(route => route.from.lng)
      .arcEndLat(route => route.to.lat)
      .arcEndLng(route => route.to.lng)
      .arcAltitudeAutoScale(route => route.from.id < route.to.id ? .66 : .88)
      .arcCurveResolution(44)
      .arcCircularResolution(4)
      .arcDashLength(.82)
      .arcDashInitialGap(route => ((route.from.id * 97 + route.to.id * 17) % 101) / 101)
      .arcDashAnimateTime(0)
      .arcsTransitionDuration(0)
      .pointAltitude(.005)
      .pointResolution(8)
      .pointsTransitionDuration(0)
      .ringColor(() => "#fff0ce")
      .ringMaxRadius(.84)
      .ringPropagationSpeed(0)
      .ringRepeatPeriod(0)
      .onGlobeClick((_coords, event) => selectMapItem(event))
      .onArcHover(route => { hoveredArc = route; })
      .onArcClick((route, event) => selectMapItem(event, route))
      .onGlobeReady(() => {
        try {
          scene.installEarth(globe, textures, compact.matches);
          network = scene.addNetwork(globe, ranked);
          installNetworkHover();
        } catch (error) {
          console.error("Could not initialize the globe layers.", error);
          showStatic("The 3D view could not load. Browse routes in the explorer below.");
          return;
        }
        ready = true;
        frameRunning = true;
        for (const control of [motion, reset, touchMode, byId("map-zoom")]) control.hidden = false;
        resize();
        drawRoutes();
        lookAt(origin);
        syncMotion();
        requestAnimationFrame(() => {
          if (ready) {
            stage.dataset.mapState = "live";
            stage.tabIndex = 0;
            stage.setAttribute("aria-describedby", "map-keyboard-hint");
            globeLink.hidden = false;
            status.textContent = matchMedia("(pointer: coarse)").matches
              ? "Swipe vertically to scroll. Use touch controls to rotate or pinch."
              : "Drag to rotate, scroll to zoom, or choose an airport below.";
          }
        });
      });
    const renderer = globe.renderer();
    renderer.setPixelRatio(Math.min(devicePixelRatio, 1.6));
    host.querySelector("canvas").addEventListener("webglcontextlost", event => {
      event.preventDefault();
      showStatic("The 3D view lost its connection. The route explorer still works below.");
    });
    const controls = globe.controls();
    controls.autoRotate = false;
    controls.minDistance = 125;
    controls.maxDistance = 560;
    new ResizeObserver(resize).observe(stage);
  }

  function installNetworkHover() {
    const tooltip = node("span", "", "network-tooltip");
    tooltip.hidden = true;
    tooltip.setAttribute("aria-hidden", "true");
    host.append(tooltip);
    let timer;
    function clear() {
      clearTimeout(timer);
      tooltip.hidden = true;
      host.classList.remove("network-hover-airport");
    }
    host.addEventListener("pointerleave", clear);
    host.addEventListener("pointerdown", clear);
    host.addEventListener("pointermove", event => {
      clear();
      if (!ready || event.buttons || event.pointerType !== "mouse") return;
      timer = setTimeout(() => {
        if (!ready) return;
        const airport = airportNearPointer(event, Boolean(hoveredArc));
        const native = host.querySelector(".float-tooltip-kap");
        if (!airport && native?.offsetWidth) return;
        const route = airport ? null : network.pick(event);
        if (!airport && !route) return;
        const bounds = host.getBoundingClientRect();
        host.classList.toggle("network-hover-airport", Boolean(airport));
        tooltip.textContent = airport ? airport.code : `${route.from.code} → ${route.to.code}`;
        tooltip.style.left = `${Math.min(bounds.width - 105, event.clientX - bounds.left + 12)}px`;
        tooltip.style.top = `${Math.min(bounds.height - 32, event.clientY - bounds.top + 12)}px`;
        tooltip.hidden = false;
      }, 130);
    }, { passive: true });
  }

  function loadScript() {
    return new Promise((resolve, reject) => {
      const script = document.createElement("script");
      script.onload = resolve;
      script.onerror = reject;
      script.src = new URL("vendor/globe.gl-2.45.1.min.js", assetRoot).href;
      document.head.append(script);
    });
  }

  function canRenderWebgl() {
    const canvas = document.createElement("canvas");
    const context = canvas.getContext("webgl2");
    if (context) context.getExtension("WEBGL_lose_context")?.loseContext();
    return Boolean(context);
  }

  function installData(payload) {
    if (!Array.isArray(payload.airports) || !payload.routes || !payload.fields) {
      throw new Error("Invalid route data.");
    }
    data = payload;
    airports = new Map(data.airports.map(airport => {
      airport.search = `${airport.code} ${airport.city} ${airport.name}`.toLowerCase();
      return [airport.id, airport];
    }));
    byCode = new Map(data.airports.map(airport => [airport.code, airport]));
    outbound = new Map(Object.entries(data.routes).map(([id, rows]) => [
      Number(id), rows.map(([destination, scheduled, morningValid, morningLate, laterValid, laterLate, mapped]) => {
        const from = airports.get(Number(id));
        const to = airports.get(destination);
        return {
          from, to, scheduled, morningValid, morningLate, laterValid, laterLate,
          mapped: Boolean(mapped),
          key: `${from.code}-${to.code}`
        };
      })
    ]));
    const allRoutes = [...outbound.values()].flat();
    routeByKey = new Map(allRoutes.map(route => [route.key, route]));
    ranked = allRoutes.filter(route => route.mapped)
      .sort((a, b) => b.scheduled - a.scheduled || a.from.id - b.from.id || a.to.id - b.to.id);
    choices = data.airports.filter(airport => outbound.has(airport.id)).sort((a, b) => a.code.localeCompare(b.code));
    const url = new URL(location.href);
    const startingAirport = byCode.get(url.searchParams.get("airport")) || null;
    const startingRoute = url.searchParams.get("route");
    selectOrigin(startingAirport, false);
    if (startingRoute) {
      const startingRoutes = startingAirport ? routeOptions() : ranked;
      const route = startingRoutes.find(candidate => candidate.key === startingRoute);
      if (route) selectRoute(route);
    }
    byId("route-controls").hidden = false;
    status.textContent = "Loading the 3D view… The route explorer is ready.";
  }

  search.addEventListener("input", updateAirportOptions);
  search.addEventListener("keydown", event => {
    if (event.key !== "Enter") return;
    event.preventDefault();
    const matches = updateAirportOptions();
    const exact = byCode.get(search.value.trim().toUpperCase());
    if (exact && outbound.has(exact.id)) selectOrigin(exact);
    else if (matches.length === 1) selectOrigin(matches[0]);
    airportSelect.focus();
  });
  airportSelect.addEventListener("change", () => selectOrigin(airports.get(Number(airportSelect.value)) || null));
  routeSelect.addEventListener("change", () => selectRoute(routeByKey.get(routeSelect.value)));
  for (const button of quickPicks) {
    button.addEventListener("click", () => selectOrigin(byCode.get(button.dataset.airport)));
  }
  allAirports.addEventListener("click", () => selectOrigin(null));
  motion.addEventListener("click", () => {
    userPaused = !userPaused;
    syncMotion();
  });
  reset.addEventListener("click", () =>
    globe.pointOfView(data.center, reduceMotion.matches ? 0 : 680));
  touchMode.addEventListener("click", () => {
    const active = touchMode.getAttribute("aria-pressed") !== "true";
    touchMode.setAttribute("aria-pressed", String(active));
    stage.classList.toggle("touch-rotate", active);
    status.textContent = active ? "Drag or pinch on the globe. Turn off touch controls to scroll here."
      : "Swipe vertically to scroll, or drag sideways to rotate.";
  });
  for (const control of document.querySelectorAll("[data-zoom]")) {
    control.addEventListener("click", () => {
      const altitude = globe.pointOfView().altitude * Number(control.dataset.zoom);
      globe.pointOfView({ altitude: Math.min(4.5, Math.max(.28, altitude)) },
        reduceMotion.matches ? 0 : 260);
    });
  }
  const rotations = { ArrowUp: [10, 0], ArrowDown: [-10, 0], ArrowLeft: [0, -12], ArrowRight: [0, 12] };
  stage.addEventListener("keydown", event => {
    const rotation = rotations[event.key];
    if (event.target !== stage || !ready || !rotation) return;
    event.preventDefault();
    const [latitude, longitude] = rotation;
    const { lat, lng } = globe.pointOfView();
    globe.pointOfView({ lat: Math.max(-82, Math.min(82, lat + latitude)), lng: lng + longitude });
  });
  reduceMotion.addEventListener("change", syncMotion);
  compact.addEventListener("change", drawRoutes);
  document.addEventListener("visibilitychange", syncMotion);
  new IntersectionObserver(entries => {
    visible = entries[0].isIntersecting;
    syncMotion();
  }).observe(stage);

  async function start() {
    try {
      const response = await fetch(new URL("route-data.json", assetRoot), {
        signal: AbortSignal.timeout(30000)
      });
      if (!response.ok) throw new Error("Route data unavailable.");
      installData(await response.json());
    } catch {
      showStatic("Live route data could not load. See the New York route examples below.");
      byId("route-examples").open = true;
      return;
    }
    try {
      if (!canRenderWebgl()) throw new Error("WebGL unavailable.");
      const [scene] = await Promise.all([
        import(new URL("globe-scene.mjs", assetRoot).href), loadScript()
      ]);
      const textures = await scene.prepareEarth();
      initializeGlobe(scene, textures);
      setTimeout(() => {
        if (!ready && stage.dataset.frameState !== "paused") {
          showStatic("The 3D view could not load. Browse routes in the explorer below.");
        }
      }, 12000);
    } catch {
      showStatic("The 3D view is unavailable. Browse routes in the explorer below.");
    }
  }

  start();
})();
