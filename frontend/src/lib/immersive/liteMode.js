// When the immersive page should skip video and show the real stills only.

/** True on reduced motion, data saver, or a device with 2 GB of memory or less (Chromium only). */
export function shouldStartLite(w = typeof window !== "undefined" ? window : undefined) {
  if (!w) return true;
  try {
    if (w.matchMedia && w.matchMedia("(prefers-reduced-motion: reduce)").matches) return true;
  } catch (e) { /* ignore */ }
  const nav = w.navigator || {};
  if (nav.connection && nav.connection.saveData) return true;
  if (typeof nav.deviceMemory === "number" && nav.deviceMemory <= 2) return true;
  return false;
}

const WINDOW = 8;
const SLOW_MS = 120;

/** Seek durations (ms) from the video decoder: slow when the mean of the last 8 passes 120 ms. */
export function isSlowSeeking(samples) {
  if (!samples || samples.length < WINDOW) return false;
  const last = samples.slice(-WINDOW);
  return last.reduce((a, b) => a + b, 0) / WINDOW > SLOW_MS;
}
