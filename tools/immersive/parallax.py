"""Living stops without generative video: a 2.5D camera move over the real render. Depth Anything V2
Small (Apache-2.0, weights ~100 MB from Hugging Face) estimates depth from the stop's still; the camera
then sways sideways and pushes in a little, near things moving more than far ones, and comes back to
the exact still, so the loop is seamless and nothing is invented (only real pixels move).

  <python with torch + transformers + opencv> tools/immersive/parallax.py kids coberta

Writes frontend/public/exp/vid/loop_<stop>.mp4 (1280x720) and loop_<stop>-m.mp4 (540x960), the same
form as the other ambient loops (6 s, 24 fps). Depth maps are kept in WORK/depth for inspection.
"""
import math
import os
import shutil
import subprocess
import sys

import cv2
import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(__file__))
import build_media as bm  # noqa: E402  (anchors, paths)

N = 144          # 6 s at 24 fps
SWAY = 0.010     # sideways travel at the nearest depth, as a fraction of the width
RISE = 0.006     # upward travel at the nearest depth, as a fraction of the height
PUSH = 0.02      # push-in: the nearest depth grows this much at the peak, the farthest not at all
ZOOM = 0.02      # overall zoom at the peak, so the moving background never uncovers an edge
PIVOT = 0.4      # depth that stays put; nearer moves with the camera, farther slightly against it
SMOOTH = 0.02    # depth blur, as a fraction of the image size
# Architecture with thin near bars in front of glass (coberta: window posts and railing, which the
# model reads as far) bends as the camera moves: there the depth is much smoother, the sway smaller and
# the push-in uniform (no depth term), which keeps the straight lines straight.
TUNE = {"coberta": {"smooth": 0.09, "sway": 0.006, "rise": 0.004, "push": 0.0}}


def depth_of(img, pipe, smooth):
    """Disparity in 0..1 (1 = nearest), smoothed so edges bend instead of tearing."""
    d = np.asarray(pipe(img)["depth"].resize(img.size, Image.BICUBIC), dtype=np.float32)
    d = (d - d.min()) / max(d.max() - d.min(), 1e-6)
    k = int(max(img.size) * smooth) | 1
    return cv2.GaussianBlur(d, (k, k), 0)


def frames(img, d, sway=SWAY, rise=RISE, push=PUSH, **_):
    src = np.asarray(img)
    H, W = d.shape
    cx, cy = (W - 1) / 2, (H - 1) / 2
    xs, ys = np.meshgrid(np.arange(W, dtype=np.float32), np.arange(H, dtype=np.float32))
    rel = d - PIVOT
    for k in range(N):
        th = 2 * math.pi * k / N
        e = (1 - math.cos(th)) / 2           # 0 -> 1 -> 0
        tx, ty = sway * W * math.sin(th), -rise * H * e
        g = (1 + ZOOM * e) * (1 + push * e * d)
        mx = cx + (xs - cx) / g - tx * rel
        my = cy + (ys - cy) / g - ty * rel
        yield cv2.remap(src, mx, my, cv2.INTER_CUBIC, borderMode=cv2.BORDER_REFLECT101)


def main(names):
    from transformers import pipeline
    pipe = pipeline("depth-estimation", model="depth-anything/Depth-Anything-V2-Small-hf")
    os.makedirs(os.path.join(bm.WORK, "depth"), exist_ok=True)
    for stop in names:
        for portrait in (False, True):
            img = bm.anchor(stop, portrait)
            tune = TUNE.get(stop, {})
            d = depth_of(img, pipe, tune.get("smooth", SMOOTH))
            tag = "916" if portrait else "169"
            Image.fromarray((d * 255).astype(np.uint8)).save(os.path.join(bm.WORK, "depth", f"{stop}_{tag}.png"))
            tmp = os.path.join(bm.WORK, "parallax"); shutil.rmtree(tmp, ignore_errors=True); os.makedirs(tmp)
            for k, f in enumerate(frames(img, d, **tune)):
                Image.fromarray(f).save(os.path.join(tmp, f"f{k:04d}.png"))
            w, h, crf = (540, 960, 30) if portrait else (1280, 720, 26)
            out = os.path.join(bm.VID, f"loop_{stop}{'-m' if portrait else ''}.mp4")
            subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-framerate", "24", "-i", os.path.join(tmp, "f%04d.png"),
                            "-vf", f"scale={w}:{h}:flags=lanczos", "-an", "-c:v", "libx264", "-preset", "slow", "-crf", str(crf),
                            "-pix_fmt", "yuv420p", "-g", "48", "-movflags", "+faststart", out], check=True)
            shutil.rmtree(tmp)
            print("parallax", os.path.basename(out))


if __name__ == "__main__":
    main(sys.argv[1:])
