/* Scroll-scrubbed camera flight (ported from the scroll-world skill engine).
   Scroll position drives video time: each scene is a short "hold" clip on a real render, and
   the connectors are the camera flights between scenes. Vanilla DOM, mounted by React.

   mountScrollWorld(container, config) -> { destroy() }
   config: {
     sections: [{ id, label, still, stillMobile, clip, clipMobile, accent, scroll, linger,
                  eyebrow, title, body, tags, cta: { primary: { label }, secondary: { label } } }],
     connectors: [url|null], connectorsMobile: [url|null],   // length = sections - 1
     sections[].loop / loopMobile: ambient clip played in a loop while resting at the stop
     captions: [text|null],    // narration shown mid-flight, one per connector
     logo: { src, alt },       // brand mark top-left during the flight
     note,                     // small fixed footnote (e.g. 'Imagens meramente ilustrativas')
     diveScroll, connScroll, crossfade, hint, hintMobile,
     nextHint,                 // after the last stop: "keep scrolling" button that jumps to the page below
     lite,                     // true = never load video: real stills cross-dissolve on scroll
     snap,                     // false = free scroll; default: a gesture ends settled on a stop (snap.js)
     onSection(index),         // the scene in view changed
     onCta(index, which),      // a scene button was pressed ("primary" | "secondary")
     onSlow(),                 // video seeking is too slow on this device (called once)
   }
   The container sits at the top of the page; content placed after it scrolls over the fixed
   stage (give that content position:relative and a z-index above 60), and the fixed layers
   hide once the flight is over. */
import { isSlowSeeking } from "./liteMode";
import { snapTarget } from "./snap";

export function mountScrollWorld(container, config) {
  const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  const noVideo = reduce || !!config.lite;
  const coarse = window.matchMedia("(hover: none) and (pointer: coarse)").matches;
  const smallMQ = window.matchMedia("(max-width: 860px)");
  const isMobile = () => coarse || smallMQ.matches;
  const SECTIONS = config.sections || [];
  const CONNECTORS = config.connectors || [];
  const CONNECTORS_M = config.connectorsMobile || [];
  const DIVE_W = config.diveScroll || 1.2;
  const CONN_W = config.connScroll || 1.2;
  const CROSSFADE = config.crossfade != null ? config.crossfade : 0.08;
  const N = SECTIONS.length;
  const noop = { destroy() {} };
  if (!N) return noop;

  injectCSS();
  container.classList.add("sw-root");

  const SEGMENTS = [];
  SECTIONS.forEach((s, i) => {
    const dive = { kind: "dive", si: i, clip: s.clip, clipM: s.clipMobile, still: s.still, stillM: s.stillMobile,
      loop: s.loop, loopM: s.loopMobile,
      accent: s.accent, w: s.scroll || DIVE_W, linger: s.linger || 0 };
    SEGMENTS.push(dive);
    s._seg = dive;
    if (i < N - 1 && CONNECTORS[i]) {
      SEGMENTS.push({ kind: "conn", si: i, clip: CONNECTORS[i], clipM: CONNECTORS_M[i],
        still: SECTIONS[i + 1].still, stillM: SECTIONS[i + 1].stillMobile, accent: SECTIONS[i + 1].accent, w: CONN_W });
    }
  });
  const NSEG = SEGMENTS.length;

  // ---- DOM ----
  const stage = el("div", "sw-stage");
  const copylayer = el("div", "sw-copylayer");
  const route = el("div", "sw-route");
  const hint = el("div", "sw-hint");
  const hintText = el("span");
  hintText.textContent = (isMobile() && config.hintMobile) || config.hint || "role para entrar"; hint.appendChild(hintText);
  hint.appendChild(el("i", "sw-hint__mouse"));
  hint.appendChild(el("b", "sw-hint__swipe")); // phones: chevrons rising, the gesture to make
  // After the last stop: says the page goes on (tour video, leisure, location) and jumps there on tap.
  const next = el("button", "sw-next"); next.type = "button";
  next.innerHTML = `<span>${esc(config.nextHint || "Continue descendo")}</span><i aria-hidden="true"></i>`;
  const track = el("div", "sw-track");
  const note = el("div", "sw-note"); note.textContent = config.note || "";
  if (config.note) stage.appendChild(note);
  if (config.logo) { // brand over the flight only: it hides with the stage once the page content arrives
    const logo = el("div", "sw-logo");
    const im = el("img"); im.src = config.logo.src; im.alt = config.logo.alt || ""; logo.appendChild(im);
    stage.appendChild(logo);
  }
  const fixedLayers = [stage, copylayer, route, hint, next];
  [stage, copylayer, route, hint, next, track].forEach((n) => container.appendChild(n));

  SEGMENTS.forEach((s, k) => {
    const scene = el("div", "sw-scene"); scene.style.setProperty("--sw-accent", s.accent || "");
    const img = el("img", "sw-scene__still"); img.alt = ""; img.decoding = "async";
    if (k === 0) img.fetchPriority = "high"; // the first still is the LCP
    const poster = isMobile() && s.stillM ? s.stillM : s.still;
    // Only the first still loads now; the rest by distance in read(), so on a phone link the next
    // stop's still and flight are not queued behind stills of stops many screens away.
    if (poster && k === 0) img.src = poster;
    scene.appendChild(img); stage.appendChild(scene);
    Object.assign(s, { el: scene, img, poster, posterSet: k === 0, video: null, hasClip: false, loading: false, ready: false, cur: 0, target: 0, visible: false });
  });

  const copies = []; const shades = []; const dots = [];
  SECTIONS.forEach((s, i) => {
    // Phones: a stop whose subject sits low in the frame (pool, grill, fire) puts its copy at the top,
    // so the text and its shade never cover what the stop is about. Each copy brings its own shade.
    const top = s.copyMobile === "top";
    const shade = el("div", "sw-shade" + (top ? " sw-shade--top" : ""));
    stage.appendChild(shade); shades.push(shade); // over the scenes, under the logo and the note
    const c = el("article", "sw-copy" + (i === 0 ? " sw-copy--hero" : "") + (i === SECTIONS.length - 1 ? " sw-copy--last" : "") + (top ? " sw-copy--top" : "")); c.style.setProperty("--sw-accent", s.accent || "");
    const words = String(s.title || "").split(/\s+/).filter(Boolean)
      .map((w, k) => `<span class="sw-w" style="--i:${k}">${esc(w)}</span>`).join(" ");
    c.innerHTML =
      (s.eyebrow ? `<span class="sw-copy__eyebrow">${esc(s.eyebrow)}</span>` : "") +
      (s.title ? `<h2 class="sw-copy__title" aria-label="${esc(s.title)}">${words}</h2>` : "") +
      (s.body ? `<p class="sw-copy__body">${esc(s.body)}</p>` : "") +
      (s.tags && s.tags.length ? `<ul class="sw-copy__tags">${s.tags.map((t) => `<li>${esc(t)}</li>`).join("")}</ul>` : "") +
      (s.cta ? `<div class="sw-copy__cta">${ctaBtns(s.cta, i)}</div>` : "");
    copylayer.appendChild(c); copies.push(c);
    const dot = el("button", "sw-route__dot"); dot.type = "button";
    dot.setAttribute("aria-label", s.label || `Cena ${i + 1}`);
    dot.innerHTML = `<span class="sw-route__label"><em>Próximo: </em>${esc(s.label || "")}</span><i></i>`;
    dot.addEventListener("click", () => jumpTo(i)); route.appendChild(dot); dots.push(dot);
  });

  const captions = SEGMENTS.map((seg) => {
    if (seg.kind !== "conn" || !config.captions || !config.captions[seg.si]) return null;
    const cap = el("p", "sw-caption"); cap.textContent = config.captions[seg.si];
    copylayer.appendChild(cap); return cap;
  });

  // A tap on the scene itself (not on a button) flies on to the next stop, like turning a page: real
  // visitors tapped the image expecting something to happen.
  const onSceneTap = (e) => {
    if (e.target.closest && e.target.closest("button, a, input, textarea, select, label, [data-sw-cta]")) return;
    const y = (window.scrollY || window.pageYOffset) - top;
    if (y > totalW * vh || activeIndex >= N - 1) return;
    jumpTo(activeIndex + 1);
  };
  container.addEventListener("click", onSceneTap);

  const onCopyClick = (e) => {
    const b = e.target.closest && e.target.closest("[data-sw-cta]");
    if (!b || !config.onCta) return;
    const [i, which] = b.getAttribute("data-sw-cta").split(":");
    config.onCta(Number(i), which);
  };
  copylayer.addEventListener("click", onCopyClick);

  // ---- math ----
  const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x));
  // DOM writes only when the value changes. read() runs on every scroll frame over ~50 nodes; most are
  // off screen and unchanged, and each needless write costs a style pass on phones and a mutation the
  // session recorder (Clarity) has to serialize and upload.
  const setS = (n, prop, v) => { v = String(v); const k = "_sw" + prop; if (n[k] !== v) { n[k] = v; n.style[prop] = v; } };
  const setA = (n, name, v) => { if (n.getAttribute(name) !== v) n.setAttribute(name, v); };
  const setC = (n, cls, on) => { if (n.classList.contains(cls) !== on) n.classList.toggle(cls, on); };
  const r3 = (x) => Math.round(x * 1000) / 1000;
  const smooth = (x) => { x = clamp(x); return x * x * (3 - 2 * x); };
  const lingerEase = (x, L) => { L = clamp(L); const c = x - 0.5; return (1 - L) * x + L * (4 * c * c * c + 0.5); };
  let vh = window.innerHeight, top = 0, totalW = 0, activeIndex = -1, ticking = false, alive = true;
  let flashTimer = 0, nudgeTimer = 0;
  const SNAP = config.snap !== false;
  const HAS_SCROLLEND = "onscrollend" in window;
  let STOPS = [], glideRaf = 0, settleTimer = 0, touching = false, gestureFrom = null, gestureDir = 0;
  let lastY = (window.scrollY || window.pageYOffset);
  const NUDGE_MS = 3500;
  let laidOutW = window.innerWidth;
  const objectUrls = [];
  const seekSamples = []; let slowReported = false;

  function layout() {
    vh = window.innerHeight;
    laidOutW = window.innerWidth;
    top = container.getBoundingClientRect().top + (window.scrollY || window.pageYOffset);
    let off = 0;
    SEGMENTS.forEach((s) => { s.start = off * vh; off += s.w; s.end = off * vh; });
    totalW = off;
    STOPS = SECTIONS.map((_, i) => stopY(i));
    lastY = (window.scrollY || window.pageYOffset) - top;
    track.style.height = (totalW * vh + vh) + "px";
    read();
  }

  function jumpTo(i) { const sg = SECTIONS[i] && SECTIONS[i]._seg; if (sg) loadPoster(sg); glide(top + stopY(i)); }

  // ---- settle on a stop ----
  // Where a stop's copy is fully in view: the hero at the very top, the last stop once its copy and
  // the "keep scrolling" button are up, the others at their middle.
  function stopY(i) {
    const seg = SECTIONS[i]._seg;
    const f = i === 0 ? 0 : i === N - 1 ? 0.55 : 0.5;
    return seg.start + (seg.end - seg.start) * f;
  }
  // The journey flies itself to the stop (the flight video plays on the way), eased, at a pace set by
  // the distance. Any touch, wheel or key cancels it at once: the visitor always keeps control.
  function glide(to) {
    cancelGlide();
    const from = window.scrollY || window.pageYOffset;
    const dist = to - from;
    if (Math.abs(dist) < 1) return;
    if (reduce) { window.scrollTo(0, to); return; }
    const dur = clamp(450 + 520 * Math.abs(dist) / vh, 500, 1700);
    const t0 = performance.now();
    const step = (now) => {
      const p = clamp((now - t0) / dur);
      const e = p < 0.5 ? 4 * p * p * p : 1 - Math.pow(-2 * p + 2, 3) / 2;
      window.scrollTo(0, from + dist * e);
      glideRaf = p < 1 ? requestAnimationFrame(step) : 0;
    };
    glideRaf = requestAnimationFrame(step);
  }
  function cancelGlide() { if (glideRaf) { cancelAnimationFrame(glideRaf); glideRaf = 0; } }
  function settle() {
    clearTimeout(settleTimer);
    if (!alive || !SNAP || touching || glideRaf) return;
    const y = (window.scrollY || window.pageYOffset) - top;
    const moved = gestureFrom == null ? 0 : y - gestureFrom;
    const dir = gestureDir;
    gestureFrom = null; gestureDir = 0;
    const t = snapTarget({ points: STOPS, y, dir, moved, tol: 0.02 * vh, minMove: 0.08 * vh, freeAbove: totalW * vh });
    if (t != null) glide(top + t);
  }
  function armSettle() { clearTimeout(settleTimer); settleTimer = setTimeout(settle, HAS_SCROLLEND ? 450 : 180); }
  function trackGesture() {
    const y = (window.scrollY || window.pageYOffset) - top;
    if (!SNAP || glideRaf) { lastY = y; return; }
    if (gestureFrom == null) gestureFrom = lastY;
    if (y !== lastY) gestureDir = y > lastY ? 1 : -1;
    lastY = y;
    // scrollend says when the momentum is over; a quiet period backs it up (every scroll event pushes
    // it back, so it never fires mid-momentum), and is all older browsers get.
    armSettle();
  }

  function reportSlow() {
    if (slowReported) return;
    slowReported = true;
    if (config.onSlow) config.onSlow();
  }

  function loadPoster(s) {
    if (s.posterSet || !s.poster) return;
    s.posterSet = true; s.img.src = s.poster;
  }

  function loadClip(s) {
    if (noVideo || s.loading || s.failed || !s.clip) return;
    s.loading = true;
    const url = isMobile() && s.clipM ? s.clipM : s.clip;
    const t0 = performance.now();
    fetch(url).then((r) => (r.ok ? r.blob() : Promise.reject(new Error(String(r.status)))))
      .then((blob) => {
        if (!alive) return;
        // An SPA host answers a missing file with index.html (200): treat anything but video as missing.
        if (blob.type && !blob.type.startsWith("video/")) throw new Error("not a video");
        const v = document.createElement("video");
        v.className = "sw-scene__video";
        v.muted = true; v.playsInline = true; v.preload = "auto";
        v.setAttribute("muted", ""); v.setAttribute("playsinline", ""); v.setAttribute("aria-hidden", "true");
        const src = URL.createObjectURL(blob); objectUrls.push(src); v.src = src;
        let seekStart = 0;
        v.addEventListener("seeking", () => { seekStart = performance.now(); });
        v.addEventListener("seeked", () => {
          if (seekStart) { seekSamples.push(performance.now() - seekStart); if (seekSamples.length > 8) seekSamples.shift(); }
          if (isSlowSeeking(seekSamples)) reportSlow();
        });
        v.addEventListener("loadedmetadata", () => { s.ready = true; read(); });
        v.addEventListener("seeked", () => { s.el.classList.add("has-clip"); }, { once: true });
        v.addEventListener("loadeddata", () => {
          if (performance.now() - t0 > 2000 && s === SEGMENTS[0]) reportSlow();
          try { v.pause(); } catch (e) { /* ignore */ }
          if (userReady) primeVideo(v);
        });
        s.el.appendChild(v); s.video = v; s.hasClip = true;
      }).catch(() => { s.loading = false; s.failed = true; }); // a missing clip: the stills dissolve instead
  }

  // A "living" stop: a short ambient clip that starts and ends on the stop's real still, played in a
  // real-time loop while the visitor rests in the middle of the stop (not scroll-scrubbed).
  function loadLoop(s) {
    if (noVideo || s.loopLoading || s.loopFailed || !s.loop) return;
    s.loopLoading = true;
    const url = isMobile() && s.loopM ? s.loopM : s.loop;
    fetch(url).then((r) => (r.ok ? r.blob() : Promise.reject(new Error(String(r.status)))))
      .then((blob) => {
        if (!alive) return;
        if (blob.type && !blob.type.startsWith("video/")) throw new Error("not a video");
        const v = document.createElement("video");
        v.className = "sw-scene__loop";
        v.muted = true; v.loop = true; v.playsInline = true; v.preload = "auto";
        v.setAttribute("muted", ""); v.setAttribute("playsinline", ""); v.setAttribute("loop", ""); v.setAttribute("aria-hidden", "true");
        const src = URL.createObjectURL(blob); objectUrls.push(src); v.src = src;
        v.addEventListener("loadeddata", () => { s.loopReady = true; read(); });
        s.el.appendChild(v); s.loopEl = v;
      }).catch(() => { s.loopLoading = false; s.loopFailed = true; });
  }

  function setLoop(s, on) {
    const v = s.loopEl;
    if (!v || !s.loopReady) return;
    if (on) {
      clearTimeout(s.loopPause);
      v.classList.add("is-on");
      if (v.paused) { const p = v.play(); if (p && p.catch) p.catch(() => {}); }
    } else if (v.classList.contains("is-on")) {
      v.classList.remove("is-on");
      s.loopPause = setTimeout(() => { try { v.pause(); } catch (e) { /* ignore */ } }, 450);
    }
  }

  function read() {
    if (!alive) return;
    const y = (window.scrollY || window.pageYOffset) - top;
    const fade = CROSSFADE * vh;
    const flightEnd = totalW * vh;
    const past = clamp((y - flightEnd) / (0.6 * vh));
    setC(container, "sw-past", past >= 1);
    fixedLayers.forEach((n) => setS(n, "opacity", r3(1 - past)));

    let ci = 0;
    for (let i = 0; i < NSEG; i++) if (y >= SEGMENTS[i].start) ci = i;
    for (let i = 0; i < NSEG; i++) {
      const s = SEGMENTS[i];
      // Flights download first; a stop's ambient loop only once the visitor is close to it, so on a
      // phone connection the loops never compete with the next flight.
      if (y > s.start - 2.2 * vh) loadPoster(s); // a little ahead of its flight clip (1.6)
      if (y > s.start - 1.6 * vh && y < s.end + 1.6 * vh) loadClip(s);
      if (s.kind === "dive" && y > s.start - 0.8 * vh && y < s.end + 0.8 * vh) loadLoop(s);
      const local = clamp((y - s.start) / (s.end - s.start), 0, 1);
      s.target = s.linger ? lingerEase(local, s.linger) : local;
      let outside = 0;
      if (y < s.start) outside = s.start - y; else if (y > s.end) outside = y - s.end;
      // The last segment stays up after the flight ends, so the page below slides over it.
      const op = i === NSEG - 1 && y > s.end ? 1 : r3(smooth(1 - outside / fade));
      s.visible = op > 0.001 && past < 1;
      setS(s.el, "opacity", op);
      // An invisible scene leaves the compositor entirely (a phone GPU no longer blends ~15 full-screen layers).
      setS(s.el, "visibility", op > 0.001 ? "visible" : "hidden");
      setS(s.el, "zIndex", i === ci ? 120 : 100 + Math.round(op * 10));
      if (s.loop) setLoop(s, i === ci && local > 0.12 && local < 0.88 && past < 1);
      if ((!s.hasClip || !s.ready) && op > 0.001) {
        // A stop without video "breathes" on its real still and returns to scale 1 at both ends,
        // so it meets the flights' first and last frames (the same image) without a jump.
        const sc = reduce || s.kind === "conn" || s.loopReady ? 1 : 1 + 0.035 * Math.sin(Math.PI * local);
        setS(s.img, "transform", `scale(${sc.toFixed(4)})`);
      }
    }

    for (let i = 0; i < N; i++) {
      const seg = SECTIONS[i]._seg;
      const pr = clamp((y - seg.start) / (seg.end - seg.start), 0, 1);
      const before = y < seg.start, after = y > seg.end;
      let cop;
      if (i === 0) cop = after ? 0 : smooth(1 - pr / 0.62);
      else if (i === N - 1) cop = before ? 0 : smooth(pr / 0.4);
      // Middle stops: copy fully readable from 30% to 70% of the stop, not only at its exact centre.
      else cop = before || after ? 0 : smooth((0.5 - Math.abs(pr - 0.5)) / 0.2);
      const c = copies[i];
      cop = r3(cop);
      setS(c, "opacity", cop); setS(shades[i], "opacity", cop);
      if (cop > 0.35) setC(c, "is-in", true); else if (cop < 0.05) setC(c, "is-in", false);
      if (cop > 0) setS(c, "transform", reduce ? "" : `translateY(${((0.5 - pr) * 3).toFixed(2)}vh)`);
      setS(c, "pointerEvents", cop > 0.5 && past < 0.5 ? "auto" : "none");
      setA(c, "aria-hidden", cop > 0.5 ? "false" : "true");
    }

    for (let i = 0; i < NSEG; i++) {
      const cap = captions[i];
      if (!cap) continue;
      const seg = SEGMENTS[i];
      const pr = clamp((y - seg.start) / (seg.end - seg.start), 0, 1);
      const inside = y >= seg.start && y <= seg.end;
      setS(cap, "opacity", inside ? r3(smooth(1 - Math.abs(pr - 0.5) / 0.38)) : 0);
    }

    const cur = SEGMENTS[ci];
    const near = clamp(cur.kind === "dive" ? cur.si
      : ((y - cur.start) / (cur.end - cur.start) > 0.5 ? cur.si + 1 : cur.si), 0, N - 1);
    if (near !== activeIndex) {
      const first = activeIndex === -1;
      activeIndex = near;
      dots.forEach((d, k) => d.classList.toggle("is-active", k === near));
      container.style.setProperty("--sw-accent", SECTIONS[near].accent || "");
      if (config.onSection) config.onSection(near);
      // The side menu names the stop just reached for a moment: it reads as "you are here".
      if (!first) { route.classList.add("is-flash"); clearTimeout(flashTimer); flashTimer = setTimeout(() => route.classList.remove("is-flash"), 2200); }
    }
    setS(hint, "opacity", r3(clamp(1 - y / (0.5 * vh)) * (1 - past)));
    const lastSeg = SECTIONS[N - 1]._seg;
    const nx = r3(smooth(((y - lastSeg.start) / (lastSeg.end - lastSeg.start) - 0.15) / 0.3) * (1 - past));
    setS(next, "opacity", nx);
    setS(next, "pointerEvents", nx > 0.5 ? "auto" : "none");
    setA(next, "tabindex", nx > 0.5 ? "0" : "-1");
    // Someone who stops scrolling mid-journey gets a nudge: the next stop lights up in the side menu.
    setC(route, "is-nudge", false);
    clearTimeout(nudgeTimer);
    if (past < 1 && activeIndex < N - 1) {
      nudgeTimer = setTimeout(() => {
        dots.forEach((d, k) => d.classList.toggle("is-next", k === activeIndex + 1));
        route.classList.add("is-nudge");
      }, NUDGE_MS);
    }
    ticking = false;
  }

  function raf() {
    if (!alive) return;
    const eps = isMobile() ? 0.02 : 0.008;
    for (let i = 0; i < NSEG; i++) {
      const s = SEGMENTS[i];
      if (!s.hasClip || !s.ready || !s.video) continue;
      if (s.video.seeking) continue;
      if (!s.visible && Math.abs(s.cur - s.target) < 0.002) continue;
      s.cur += (s.target - s.cur) * (reduce ? 1 : 0.18);
      const dur = s.video.duration || 1;
      const t = clamp(s.cur, 0, 0.999) * dur;
      if (Math.abs(s.video.currentTime - t) > eps) { try { s.video.currentTime = t; } catch (e) { /* ignore */ } }
    }
    requestAnimationFrame(raf);
  }

  let userReady = false;
  function primeVideo(v) {
    if (!isMobile() || !v) return;
    try { const p = v.play(); if (p && p.then) p.then(() => { try { v.pause(); } catch (e) { /* ignore */ } }).catch(() => {}); }
    catch (e) { /* ignore */ }
  }
  function onFirstGesture() {
    if (userReady) return;
    userReady = true;
    SEGMENTS.forEach((s) => primeVideo(s.video));
  }
  const onScroll = () => { trackGesture(); if (!ticking) { ticking = true; requestAnimationFrame(read); } };
  const onScrollEnd = () => { clearTimeout(settleTimer); settleTimer = setTimeout(settle, 90); };
  const onTouchStart = () => { touching = true; cancelGlide(); clearTimeout(settleTimer); };
  const onTouchEnd = () => {
    touching = false;
    clearTimeout(settleTimer);
    if (gestureFrom != null) armSettle();
  };
  const onUserInput = () => cancelGlide(); // wheel, keys, mouse: the visitor takes over
  function onResize() {
    if (coarse && window.innerWidth === laidOutW) return;
    layout();
  }
  const onNext = () => window.scrollTo({ top: top + (totalW + 1) * vh, behavior: reduce ? "auto" : "smooth" });
  next.addEventListener("click", onNext);
  window.addEventListener("pointerdown", onFirstGesture, { once: true, passive: true });
  window.addEventListener("touchstart", onFirstGesture, { once: true, passive: true });
  window.addEventListener("scroll", onScroll, { passive: true });
  window.addEventListener("scrollend", onScrollEnd);
  window.addEventListener("touchstart", onTouchStart, { passive: true });
  window.addEventListener("touchend", onTouchEnd, { passive: true });
  window.addEventListener("touchcancel", onTouchEnd, { passive: true });
  window.addEventListener("wheel", onUserInput, { passive: true });
  window.addEventListener("keydown", onUserInput);
  window.addEventListener("mousedown", onUserInput);
  window.addEventListener("resize", onResize);
  window.addEventListener("orientationchange", layout);
  window.addEventListener("load", layout);
  layout();
  requestAnimationFrame(raf);

  return {
    destroy() {
      alive = false;
      clearTimeout(flashTimer); clearTimeout(nudgeTimer);
      next.removeEventListener("click", onNext);
      window.removeEventListener("pointerdown", onFirstGesture);
      window.removeEventListener("touchstart", onFirstGesture);
      window.removeEventListener("scroll", onScroll);
      window.removeEventListener("scrollend", onScrollEnd);
      window.removeEventListener("touchstart", onTouchStart);
      window.removeEventListener("touchend", onTouchEnd);
      window.removeEventListener("touchcancel", onTouchEnd);
      window.removeEventListener("wheel", onUserInput);
      window.removeEventListener("keydown", onUserInput);
      window.removeEventListener("mousedown", onUserInput);
      cancelGlide(); clearTimeout(settleTimer);
      window.removeEventListener("resize", onResize);
      window.removeEventListener("orientationchange", layout);
      window.removeEventListener("load", layout);
      copylayer.removeEventListener("click", onCopyClick);
      container.removeEventListener("click", onSceneTap);
      SEGMENTS.forEach((s) => { clearTimeout(s.loopPause); if (s.loopEl) { try { s.loopEl.pause(); } catch (e) { /* ignore */ } } });
      SEGMENTS.forEach((s) => { if (s.video) { try { s.video.pause(); s.video.removeAttribute("src"); s.video.load(); } catch (e) { /* ignore */ } } });
      objectUrls.forEach((u) => URL.revokeObjectURL(u));
      while (container.firstChild) container.removeChild(container.firstChild);
      container.classList.remove("sw-root", "sw-past");
    },
  };

  function el(tag, cls) { const n = document.createElement(tag); if (cls) n.className = cls; return n; }
  function esc(s) { return String(s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c])); }
  function ctaBtns(cta, i) {
    let h = "";
    if (cta.primary) h += `<button type="button" class="sw-btn sw-btn--primary" data-sw-cta="${i}:primary">${esc(cta.primary.label)}</button>`;
    if (cta.secondary) h += `<button type="button" class="sw-btn sw-btn--ghost" data-sw-cta="${i}:secondary">${esc(cta.secondary.label)}</button>`;
    return h;
  }
}

function injectCSS() {
  if (document.getElementById("sw-css")) return;
  const css = `
  .sw-root{--sw-bg:#0A1930;--sw-ink:#F0F5FA;--sw-ink-soft:#B9C7D6;--sw-accent:#25D366;
    --sw-font-display:"Playfair Display",Georgia,serif;--sw-font-body:Inter,system-ui,sans-serif;
    position:relative;color:var(--sw-ink);font-family:var(--sw-font-body);}
  .sw-stage{position:fixed;inset:0;z-index:10;pointer-events:none;background:var(--sw-bg);}
  .sw-scene{position:absolute;inset:0;opacity:0;overflow:hidden;will-change:opacity;}
  .sw-scene__video,.sw-scene__still{position:absolute;inset:0;width:100%;height:100%;object-fit:cover;object-position:center 45%;}
  .sw-scene__loop{position:absolute;inset:0;width:100%;height:100%;object-fit:cover;object-position:center 45%;z-index:2;opacity:0;transition:opacity .4s ease-out;}
  .sw-scene__loop.is-on{opacity:1;}
  .sw-scene__still{will-change:transform;} .sw-scene.has-clip .sw-scene__still{opacity:0;} .sw-scene__video{z-index:1;}
  .sw-copylayer{position:fixed;inset:0;z-index:20;pointer-events:none;}
  .sw-shade{display:none;}
  .sw-copylayer::before{content:"";position:absolute;inset:0;width:min(64vw,900px);background:linear-gradient(90deg,color-mix(in srgb,var(--sw-bg) 94%,transparent) 0%,color-mix(in srgb,var(--sw-bg) 86%,transparent) 42%,color-mix(in srgb,var(--sw-bg) 45%,transparent) 72%,transparent 100%);}
  .sw-copy{position:absolute;left:clamp(18px,5vw,72px);top:50%;transform:translateY(-50%);width:min(42vw,500px);opacity:0;will-change:opacity,transform;}
  .sw-copy--hero .sw-copy__title{font-size:clamp(2.8rem,6.2vw,5.4rem);line-height:.98;}
  .sw-copy--hero{width:min(50vw,680px);}
  .sw-w{display:inline-block;opacity:0;transform:translateY(.55em);transition:opacity .55s ease,transform .75s cubic-bezier(.2,.7,.2,1);transition-delay:calc(var(--i) * 65ms);}
  .sw-copy.is-in .sw-w{opacity:1;transform:none;}
  .sw-copy__eyebrow,.sw-copy__body,.sw-copy__tags,.sw-copy__cta{transition:opacity .6s ease .25s,transform .7s ease .25s;}
  .sw-copy:not(.is-in) .sw-copy__eyebrow,.sw-copy:not(.is-in) .sw-copy__body,.sw-copy:not(.is-in) .sw-copy__cta{opacity:0;transform:translateY(10px);}
  .sw-caption{position:absolute;left:50%;top:44%;transform:translate(-50%,-50%);margin:0;max-width:min(86vw,620px);text-align:center;font-family:var(--sw-font-display);font-style:italic;font-size:clamp(1.25rem,2.4vw,2rem);color:var(--sw-ink);text-shadow:0 2px 18px rgba(0,0,0,.65),0 0 2px rgba(0,0,0,.4);opacity:0;pointer-events:none;}
  .sw-logo{position:absolute;left:max(16px,env(safe-area-inset-left,0px));top:max(14px,env(safe-area-inset-top,0px));z-index:200;height:48px;padding:5px 10px;border-radius:12px;background:#fff;box-shadow:0 4px 15px rgba(0,0,0,.3);display:flex;align-items:center;}
  .sw-logo img{height:100%;width:auto;display:block;}
  .sw-stage::before{content:"";position:absolute;inset:0 0 auto;height:120px;z-index:150;background:linear-gradient(180deg,rgba(6,18,36,.75),transparent);pointer-events:none;}
  .sw-note{position:absolute;right:max(14px,env(safe-area-inset-right,0px));top:calc(16px + env(safe-area-inset-top,0px));z-index:200;font-size:10px;letter-spacing:.04em;color:var(--sw-ink);opacity:.6;text-shadow:0 1px 6px rgba(0,0,0,.6);}
  .sw-copy__eyebrow{display:block;font-weight:600;font-size:.78rem;letter-spacing:.18em;text-transform:uppercase;color:var(--sw-accent);}
  .sw-copy__title{font-family:var(--sw-font-display);font-weight:600;color:var(--sw-ink);font-size:clamp(2.2rem,4.6vw,3.9rem);line-height:1.02;margin:12px 0 0;text-wrap:balance;text-shadow:0 2px 24px color-mix(in srgb,var(--sw-bg) 70%,transparent);}
  .sw-copy__body{margin:16px 0 0;font-size:clamp(1rem,1.25vw,1.15rem);line-height:1.55;color:var(--sw-ink-soft);max-width:40ch;text-shadow:0 1px 12px color-mix(in srgb,var(--sw-bg) 90%,transparent);}
  .sw-copy__tags{list-style:none;display:flex;flex-wrap:wrap;gap:8px;margin:20px 0 0;padding:0;}
  .sw-copy__tags li{font-size:.8rem;font-weight:600;color:var(--sw-ink);padding:6px 13px;border-radius:999px;background:color-mix(in srgb,var(--sw-bg) 55%,transparent);border:1px solid color-mix(in srgb,var(--sw-ink) 22%,transparent);backdrop-filter:blur(6px);}
  .sw-copy__cta{display:flex;flex-wrap:wrap;gap:10px;margin-top:24px;pointer-events:auto;}
  .sw-btn{font:600 .95rem var(--sw-font-body);padding:13px 22px;border-radius:999px;cursor:pointer;transition:transform .2s;border:0;}
  .sw-btn:focus-visible{outline:2px solid var(--sw-ink);outline-offset:3px;}
  .sw-btn--primary{color:#06240f;background:#25D366;} .sw-btn--primary:hover{transform:translateY(-2px);}
  .sw-btn--ghost{color:var(--sw-ink);background:color-mix(in srgb,var(--sw-bg) 45%,transparent);border:1.5px solid color-mix(in srgb,var(--sw-ink) 35%,transparent);backdrop-filter:blur(6px);} .sw-btn--ghost:hover{transform:translateY(-2px);}
  .sw-route{position:fixed;right:clamp(10px,2.2vw,28px);top:50%;z-index:40;transform:translateY(-50%);display:flex;flex-direction:column;gap:20px;padding:16px 8px;}
  .sw-route::before{content:"";position:absolute;left:50%;top:22px;bottom:22px;width:2px;transform:translateX(-50%);background:var(--sw-ink);opacity:.18;}
  .sw-route__dot{position:relative;border:0;background:transparent;cursor:pointer;width:14px;height:14px;display:grid;place-items:center;padding:0;}
  .sw-route__dot i{width:8px;height:8px;border-radius:50%;background:color-mix(in srgb,var(--sw-ink) 45%,transparent);transition:transform .3s,background .3s;}
  .sw-route__dot.is-active i{background:var(--sw-accent);transform:scale(1.5);}
  .sw-route__label{position:absolute;right:24px;top:50%;transform:translateY(-50%);white-space:nowrap;font-size:.76rem;font-weight:600;color:var(--sw-ink);background:color-mix(in srgb,var(--sw-bg) 70%,transparent);backdrop-filter:blur(6px);padding:5px 11px;border-radius:999px;opacity:0;pointer-events:none;transition:opacity .25s;}
  .sw-route__dot:hover .sw-route__label,.sw-route__dot.is-active .sw-route__label{opacity:1;}
  .sw-hint{position:fixed;left:50%;bottom:calc(96px + env(safe-area-inset-bottom,0px));z-index:30;transform:translateX(-50%);display:flex;flex-direction:column;align-items:center;gap:10px;font-size:.72rem;letter-spacing:.16em;text-transform:uppercase;color:var(--sw-ink-soft);pointer-events:none;}
  .sw-hint i{width:22px;height:34px;border-radius:12px;border:2px solid color-mix(in srgb,var(--sw-ink) 35%,transparent);position:relative;}
  .sw-hint i::after{content:"";position:absolute;left:50%;top:7px;width:4px;height:7px;border-radius:2px;background:var(--sw-accent);transform:translateX(-50%);animation:sw-wheel 1.7s ease-in-out infinite;}
  @keyframes sw-wheel{0%{opacity:0;top:6px}40%{opacity:1}100%{opacity:0;top:17px}}
  .sw-hint__swipe{display:none;}
  .sw-route__label em{font-style:normal;display:none;}
  .sw-route.is-nudge .sw-route__dot.is-active .sw-route__label{opacity:0;}
  .sw-route.is-nudge .sw-route__dot.is-next .sw-route__label{opacity:1;}
  .sw-route.is-nudge .sw-route__dot.is-next .sw-route__label em{display:inline;}
  .sw-route.is-nudge .sw-route__dot.is-next .sw-route__label{pointer-events:auto;cursor:pointer;}
  .sw-route.is-nudge .sw-route__dot.is-next i{background:var(--sw-ink);animation:sw-pulse 1.3s ease-in-out infinite;}
  @keyframes sw-pulse{0%,100%{box-shadow:0 0 0 0 color-mix(in srgb,var(--sw-ink) 60%,transparent);}50%{box-shadow:0 0 0 7px transparent;transform:scale(1.35);}}
  .sw-next{position:fixed;left:50%;bottom:calc(96px + env(safe-area-inset-bottom,0px));z-index:45;transform:translateX(-50%);display:flex;align-items:center;gap:10px;padding:11px 18px;border-radius:999px;border:1px solid color-mix(in srgb,var(--sw-ink) 28%,transparent);background:color-mix(in srgb,var(--sw-bg) 72%,transparent);backdrop-filter:blur(8px);color:var(--sw-ink);font:600 .78rem var(--sw-font-body);letter-spacing:.12em;text-transform:uppercase;white-space:nowrap;cursor:pointer;opacity:0;pointer-events:none;}
  .sw-next:focus-visible{outline:2px solid var(--sw-ink);outline-offset:3px;}
  .sw-next i{width:9px;height:9px;border-right:2px solid var(--sw-accent);border-bottom:2px solid var(--sw-accent);transform:rotate(45deg);margin-top:-4px;animation:sw-down 1.4s ease-in-out infinite;}
  @keyframes sw-down{0%,100%{translate:0 0;}50%{translate:0 4px;}}
  .sw-root.sw-past .sw-next{visibility:hidden;}
  .sw-track{position:relative;z-index:1;width:100%;pointer-events:none;}
  .sw-root.sw-past .sw-stage,.sw-root.sw-past .sw-copylayer,.sw-root.sw-past .sw-route,.sw-root.sw-past .sw-hint{visibility:hidden;}
  @media (max-width:860px){
    .sw-copylayer::before{display:none;}
    .sw-shade{display:block;position:absolute;z-index:150;left:0;right:0;bottom:0;height:62%;opacity:0;pointer-events:none;background:linear-gradient(0deg,var(--sw-bg) 6%,color-mix(in srgb,var(--sw-bg) 72%,transparent) 48%,transparent 100%);}
    .sw-shade--top{top:0;bottom:auto;height:58%;background:linear-gradient(180deg,var(--sw-bg) 4%,color-mix(in srgb,var(--sw-bg) 74%,transparent) 50%,transparent 100%);}
    .sw-copy.sw-copy--top{top:calc(74px + env(safe-area-inset-top,0px));bottom:auto;}
    .sw-copy{left:max(18px,env(safe-area-inset-left,0px));right:max(40px,calc(env(safe-area-inset-right,0px) + 30px));top:auto;transform:none;width:auto;max-width:560px;bottom:calc(104px + env(safe-area-inset-bottom,0px));}
    .sw-copy__title{font-size:clamp(2rem,8vw,2.8rem);}
    .sw-copy--hero{width:auto;} .sw-copy--hero .sw-copy__title{font-size:clamp(2.6rem,11vw,3.4rem);}
    .sw-note{top:calc(28px + env(safe-area-inset-top,0px));right:14px;font-size:9px;}
    .sw-logo{height:40px;padding:4px 8px;}
    .sw-copy__body{max-width:none;font-size:clamp(.98rem,3.8vw,1.08rem);}
    /* Side menu: a visible capsule; it names the stop just reached, and the next one when idle. */
    .sw-route{gap:10px;right:4px;padding:10px 3px;border-radius:999px;background:color-mix(in srgb,var(--sw-bg) 55%,transparent);border:1px solid color-mix(in srgb,var(--sw-ink) 16%,transparent);backdrop-filter:blur(8px);}
    .sw-route::before{top:20px;bottom:20px;opacity:.25;}
    .sw-route__dot i{width:9px;height:9px;background:color-mix(in srgb,var(--sw-ink) 72%,transparent);}
    .sw-route__dot.is-active i{transform:scale(1.6);box-shadow:0 0 0 3px color-mix(in srgb,var(--sw-accent) 35%,transparent);}
    .sw-route__label{right:34px;font-size:.74rem;opacity:0;}
    .sw-route__dot.is-active .sw-route__label{opacity:0;}
    .sw-route.is-flash .sw-route__dot.is-active .sw-route__label{opacity:1;}
    .sw-route.is-nudge .sw-route__dot.is-next .sw-route__label{opacity:1;}
    /* Teach the gesture: a pill with rising chevrons above the contact bar on the first screen. */
    .sw-copy--hero,.sw-copy--last{bottom:calc(150px + env(safe-area-inset-bottom,0px));}
    .sw-hint{bottom:calc(88px + env(safe-area-inset-bottom,0px));flex-direction:row;gap:10px;padding:9px 16px;border-radius:999px;background:color-mix(in srgb,var(--sw-bg) 62%,transparent);backdrop-filter:blur(8px);border:1px solid color-mix(in srgb,var(--sw-ink) 18%,transparent);color:var(--sw-ink);font-weight:600;letter-spacing:.12em;white-space:nowrap;}
    .sw-hint__mouse{display:none;}
    .sw-hint__swipe{display:block;position:relative;width:12px;height:18px;}
    .sw-hint__swipe::before,.sw-hint__swipe::after{content:"";position:absolute;left:1px;width:8px;height:8px;border-left:2px solid var(--sw-accent);border-top:2px solid var(--sw-accent);transform:rotate(45deg);animation:sw-up 1.5s ease-in-out infinite;}
    .sw-hint__swipe::before{top:8px;} .sw-hint__swipe::after{top:2px;animation-delay:.2s;}
    @keyframes sw-up{0%{opacity:0;translate:0 6px;}50%{opacity:1;}100%{opacity:0;translate:0 -4px;}}
    .sw-next{bottom:calc(88px + env(safe-area-inset-bottom,0px));font-size:.72rem;padding:10px 16px;}
  }
  @media (hover:none) and (pointer:coarse){ .sw-route__dot{width:26px;height:26px;} .sw-btn{padding:14px 22px;} }
  /* Phones: no glass blur over the moving video (the GPU would re-blur it on every frame); denser
     fills keep the same legibility. */
  @media (max-width:860px),(hover:none) and (pointer:coarse){
    .sw-root *{backdrop-filter:none!important;-webkit-backdrop-filter:none!important;}
    .sw-route{background:color-mix(in srgb,var(--sw-bg) 80%,transparent);}
    .sw-hint{background:color-mix(in srgb,var(--sw-bg) 84%,transparent);}
    .sw-next{background:color-mix(in srgb,var(--sw-bg) 88%,transparent);}
    .sw-route__label{background:color-mix(in srgb,var(--sw-bg) 90%,transparent);}
    .sw-copy__tags li{background:color-mix(in srgb,var(--sw-bg) 75%,transparent);}
    .sw-btn--ghost{background:color-mix(in srgb,var(--sw-bg) 70%,transparent);}
  }
  @media (prefers-reduced-motion:reduce){ .sw-hint i::after,.sw-hint__swipe::before,.sw-hint__swipe::after,.sw-next i,.sw-route__dot i{animation:none!important;} .sw-w,.sw-copy__eyebrow,.sw-copy__body,.sw-copy__cta{transition:none;transform:none!important;} }
  `;
  // Unlayered on purpose: the site's Tailwind preflight is unlayered too, and a layered sheet would
  // lose to its element resets (h2, button). Every rule here is scoped by an .sw-* class.
  const style = document.createElement("style"); style.id = "sw-css";
  style.textContent = css;
  document.head.appendChild(style);
}
