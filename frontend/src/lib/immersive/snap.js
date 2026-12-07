/* Where the journey settles once a scroll gesture ends: on a stop, with its copy fully in view.
   The visitor's direction wins: any real move down flies on to the next stop, any move up goes
   back to the previous one, so one swipe (or one wheel notch) = one scene. A tiny accidental move
   returns to the nearest stop. Past the last stop going down the page is free (the content below).

   snapTarget({ points, y, dir, moved, tol, minMove, freeAbove }) -> scroll offset or null (stay)
     points: ascending stop offsets; y: current offset (same origin); dir: -1 | 0 | 1;
     moved: distance scrolled in this gesture; tol: "already on a stop"; minMove: below it the
     gesture counts as accidental; freeAbove: past this offset nothing snaps. */
export function snapTarget({ points, y, dir, moved, tol, minMove, freeAbove }) {
  if (!points || !points.length || y > freeAbove) return null;
  if (points.some((p) => Math.abs(y - p) <= tol)) return null;
  const last = points[points.length - 1];
  if (y > last) return dir > 0 ? null : last;
  if (y < points[0]) return points[0];
  let k = 0;
  while (k < points.length - 2 && y > points[k + 1]) k++;
  const a = points[k], b = points[k + 1];
  if (Math.abs(moved) < minMove || dir === 0) return y - a <= b - y ? a : b;
  return dir > 0 ? b : a;
}
