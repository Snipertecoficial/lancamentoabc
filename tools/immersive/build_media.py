"""Builds the media of the immersive page (frontend/public/exp) from the real renders and the
ComfyUI flight frames.

  python tools/immersive/build_media.py anchors   # real-render stops -> anchors/*.png + exp/img/*.webp
  python tools/immersive/build_media.py designed  # zoom + dissolve legs between real images (no AI)
  python tools/immersive/build_media.py flights   # ComfyUI frames -> scroll-scrubbed mp4 (24 fps)
  python tools/immersive/build_media.py loops     # living-stop ambient loops (ping-pong) from ComfyUI frames
  tools/immersive/parallax.py kids coberta                  # living stops without generative video (see that file)
  python tools/immersive/build_media.py chain     # CHAINED legs: an existing flight + designed dive into a new stop
  python tools/immersive/build_media.py reframe   # ONCE after flights: pans on phone legs touching REFRAMED stops
  python tools/immersive/build_media.py lazer     # leisure gallery webp (800 + 1600 wide)
  python tools/immersive/build_media.py lighten   # ONCE, last: phone flights to every other frame, crf 30 (~1/3 the bytes)
  python tools/immersive/build_media.py report    # sizes against the 15 MB (phone) / 40 MB (desktop) budget

Stop images and the flights' first/last frames are the same crops, so seams line up.
Desktop = 1280x720; phone = 540x960 (portrait crop of the same render, real pixels only).
"""
import os
import subprocess
import sys

from PIL import Image, ImageFilter

RENDERS = os.environ.get("RENDERS", r"C:/Users/Windows/OneDrive/Desktop/LP ESPONTONE PADAN/Landscape Imagens")
WORK = os.environ.get("WORK", r"C:/AI/work")
ANCH = os.path.join(WORK, "anchors")
FRAMES = os.path.join(WORK, "output")
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "frontend", "public", "exp")
IMG, VID = os.path.join(OUT, "img"), os.path.join(OUT, "vid")
BG = (10, 25, 48)  # #0A1930, behind "contain" stops (floor plan)

# stop -> (render file, horizontal focus, vertical focus, fit)
STOPS = {
    "ceu": ("PADDAN_PEREIRABARRETO.jpg", 0.5, 0.5, "cover"),
    "alta": ("FACHADA PERSPECTIVA ALTA CONJUNTO ANOITECENDO.jpg", 0.5, 0.45, "cover"),
    "rua": ("FACHADA_NIVEL_RUA.jpg", 0.5, 0.5, "cover"),  # portrait crop centred at 0.4 (see PORTRAIT_FX)
    "piscina": ("PISCINA_01.jpg", 0.5, 0.5, "cover"),
    "bar": ("BAR_PISCINA.jpg", 0.5, 0.5, "cover"),
    "churras": ("CHURRASQUEIRA.jpg", 0.5, 0.5, "cover"),
    "fogo": ("PRACA_FOGO.jpg", 0.5, 0.5, "cover"),
    "apartamento": ("DECORADO_02_02.jpg", 0.5, 0.5, "cover"),
    "kids": ("PLAYGROUND.jpg", 0.5, 0.5, "cover"),
    "coberta": ("PISCINA_COBERTA.jpg", 0.5, 0.5, "cover"),
    "planta": ("DECORADO_02_OP01_FINAL R01.jpg", 0.5, 0.5, "contain"),
}
# Phone crops aim at each stop's subject: the grill and table (churras), the fire pit (fogo).
PORTRAIT_FX = {"rua": 0.4, "churras": 0.27, "fogo": 0.66, "coberta": 0.3}
# Phone flights were generated on centred crops (fx 0.5); where a stop's phone crop moved, the flight
# gets a short pan over the real render between the centred crop and the stop's crop (see reframe).
REFRAMED = {"churras": 0.27, "fogo": 0.66}
DESIGNED = [("fogo", "apartamento"), ("apartamento", "planta"), ("kids", "coberta"), ("coberta", "piscina")]
# A real AI flight kept, continued by a designed dive into a new stop: the towers-to-street flight now
# dives on into the playground, so the journey shows the towers once (the street stop is gone).
CHAINED = {"alta_kids": ("alta_rua", "kids")}
FLIGHTS = ["alta_rua", "rua_piscina", "piscina_bar", "bar_churras", "churras_fogo"]


def crop(im, ar, fx, fy):
    W, H = im.size
    if W / H > ar:
        w, h = int(H * ar), H
    else:
        w, h = W, int(W / ar)
    x = int(min(max(fx * W - w / 2, 0), W - w))
    y = int(min(max(fy * H - h / 2, 0), H - h))
    return im.crop((x, y, x + w, y + h))


def contain(im, size):
    canvas = Image.new("RGB", size, BG)
    im = im.copy()
    im.thumbnail((int(size[0] * 0.94), int(size[1] * 0.94)), Image.LANCZOS)
    canvas.paste(im, ((size[0] - im.width) // 2, (size[1] - im.height) // 2))
    return canvas


def anchor(name, portrait):
    """The exact frame a stop shows (and a flight starts/ends on). Reuses the frames the flights
    were generated from when they exist, so the seam is pixel-identical."""
    suffix = "916" if portrait else "169"
    os.makedirs(ANCH, exist_ok=True)
    path = os.path.join(ANCH, f"{name}_{suffix}.png")
    if os.path.exists(path):
        return Image.open(path).convert("RGB")
    f, fx, fy, fit = STOPS[name]
    im = Image.open(os.path.join(RENDERS, f)).convert("RGB")
    size = (720, 1280) if portrait else (1280, 720)
    if fit == "contain":
        out = contain(im, size)
    else:
        out = crop(im, 9 / 16 if portrait else 16 / 9, PORTRAIT_FX.get(name, fx) if portrait else fx, fy).resize(size, Image.LANCZOS)
    out.save(path)
    return out


def anchors(*only):
    os.makedirs(IMG, exist_ok=True)
    os.makedirs(ANCH, exist_ok=True)
    for name in only or STOPS:
        anchor(name, False).save(os.path.join(IMG, f"{name}.webp"), quality=80, method=6)
        anchor(name, True).resize((540, 960), Image.LANCZOS).save(os.path.join(IMG, f"{name}-m.webp"), quality=78, method=6)
        print("stop", name)


def smooth(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


def zoomed(im, z, blur):
    W, H = im.size
    w, h = W / z, H / z
    out = im.crop((int((W - w) / 2), int((H - h) / 2), int((W + w) / 2), int((H + h) / 2))).resize((W, H), Image.BICUBIC)
    return out.filter(ImageFilter.GaussianBlur(blur)) if blur > 0.3 else out


def encode(pattern, fps_in, out, w, h, crf, gop, interpolate):
    vf = f"scale={w}:{h}:flags=lanczos"
    if interpolate:
        vf = "minterpolate=fps=24:mi_mode=mci:mc_mode=aobmc:vsbmc=1," + vf
    vf += ",unsharp=5:5:0.5:5:5:0.0"
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-framerate", str(fps_in), "-i", pattern, "-vf", vf, "-an",
                    "-c:v", "libx264", "-preset", "slow", "-crf", str(crf), "-pix_fmt", "yuv420p", "-g", str(gop),
                    "-keyint_min", str(gop), "-sc_threshold", "0", "-movflags", "+faststart", out], check=True)


def dive_frames(A, B, n=48):
    """Dive into A (zoom + rising blur) and dissolve into B, which settles from a slight zoom to its
    exact frame (2 s at 24 fps). First and last frames are the real images."""
    out = []
    for k in range(n):
        t = k / (n - 1)
        fa = zoomed(A, 1 + 0.9 * smooth(t / 0.8), 14 * smooth(t / 0.8))
        fb = zoomed(B, 1.25 - 0.25 * smooth((t - 0.3) / 0.7), 14 * (1 - smooth((t - 0.3) / 0.7)))
        out.append(Image.blend(fa, fb, smooth((t - 0.3) / 0.45)))
    return out


def encode_phone(frames, out):
    """Phone clip in the light form (see lighten): every other frame plus the last, 24 fps, short GOP."""
    import shutil
    tmp = os.path.join(WORK, "phone_tmp"); shutil.rmtree(tmp, ignore_errors=True); os.makedirs(tmp)
    keep = frames[::2] if (len(frames) - 1) % 2 == 0 else frames[::2] + [frames[-1]]
    for k, f in enumerate(keep):
        f.resize((540, 960), Image.LANCZOS).save(os.path.join(tmp, f"f{k:04d}.png"))
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-framerate", "24", "-i", os.path.join(tmp, "f%04d.png"),
                    "-fps_mode", "cfr", "-r", "24", "-c:v", "libx264", "-preset", "slower", "-profile:v", "high",
                    "-pix_fmt", "yuv420p", "-crf", "30", "-g", "10", "-keyint_min", "10", "-sc_threshold", "0", "-bf", "0",
                    "-movflags", "+faststart", "-an", out], check=True)
    shutil.rmtree(tmp)


def encode_desktop(frames, out):
    import shutil
    tmp = os.path.join(WORK, "desktop_tmp"); shutil.rmtree(tmp, ignore_errors=True); os.makedirs(tmp)
    for k, f in enumerate(frames):
        f.save(os.path.join(tmp, f"f{k:04d}.png"))
    encode(os.path.join(tmp, "f%04d.png"), 24, out, 1280, 720, 23, 8, False)
    shutil.rmtree(tmp)


def designed(*only):
    """Designed transitions between real images (no AI): dive + dissolve. Pass leg names (a_b) to
    build only those; the older phone legs were lightened afterwards and must not be rebuilt raw."""
    os.makedirs(VID, exist_ok=True)
    for a, b in DESIGNED:
        if only and f"{a}_{b}" not in only:
            continue
        for portrait in (False, True):
            frames = dive_frames(anchor(a, portrait), anchor(b, portrait))
            name = f"{a}_{b}" + ("-m" if portrait else "")
            (encode_phone if portrait else encode_desktop)(frames, os.path.join(VID, name + ".mp4"))
            print("designed", name)


def chain(*only):
    """CHAINED legs: the frames of an existing flight, then a dive from its very last frame (so the
    seam inside the clip is exact) into the new stop. Phone source: WORK/src/<flight>-m.mp4 when
    present (the full-quality original), else the published clip."""
    import glob, shutil
    for leg, (flight, b) in CHAINED.items():
        if only and leg not in only:
            continue
        for portrait in (False, True):
            m = "-m" if portrait else ""
            src = os.path.join(WORK, "src", f"{flight}{m}.mp4")
            if not os.path.exists(src):
                src = os.path.join(VID, f"{flight}{m}.mp4")
            tmp = os.path.join(WORK, "chain_tmp"); shutil.rmtree(tmp, ignore_errors=True); os.makedirs(tmp)
            subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", src, os.path.join(tmp, "f%04d.png")], check=True)
            size = (720, 1280) if portrait else (1280, 720)
            frames = [Image.open(f).convert("RGB").resize(size, Image.LANCZOS) for f in sorted(glob.glob(os.path.join(tmp, "f*.png")))]
            shutil.rmtree(tmp)
            frames += dive_frames(frames[-1], anchor(b, portrait))[1:]
            (encode_phone if portrait else encode_desktop)(frames, os.path.join(VID, f"{leg}{m}.mp4"))
            print("chained", leg + m, len(frames), "frames")


def flights():
    os.makedirs(VID, exist_ok=True)
    for leg in FLIGHTS:
        for portrait in (False, True):
            src = os.path.join(FRAMES, f"{leg}_{'916' if portrait else '169'}_%05d_.png")
            if not os.path.exists(src % 1):
                print("missing", leg, "portrait" if portrait else "desktop")
                continue
            name = leg + ("-m" if portrait else "")
            if portrait:
                encode(src, 16, os.path.join(VID, name + ".mp4"), 540, 960, 28, 4, True)
            else:
                encode(src, 16, os.path.join(VID, name + ".mp4"), 1280, 720, 23, 8, True)
            print("flight", name)


def lazer():
    """Gallery images (<slug>-800 / -1600 webp) for every leisure render listed in data/leisureShowcase.js."""
    import re
    src = open(os.path.join(os.path.dirname(__file__), "..", "..", "frontend", "src", "data", "leisureShowcase.js"), encoding="utf-8").read()
    slugs = re.findall(r'item\("[^"]+", "([a-z0-9-]+)"', src)  # an optional framing may follow the slug
    files = {re.sub(r"[^a-z0-9]+", "-", os.path.splitext(f)[0].lower()).strip("-"): f for f in os.listdir(RENDERS) if f.lower().endswith(".jpg")}
    out = os.path.join(OUT, "lazer"); os.makedirs(out, exist_ok=True)
    for slug in slugs:
        im = Image.open(os.path.join(RENDERS, files[slug])).convert("RGB")
        for w, q in ((800, 74), (1600, 78)):
            c = im.copy(); c.thumbnail((w, w * 2), Image.LANCZOS)
            c.save(os.path.join(out, f"{slug}-{w}.webp"), quality=q, method=6)
        print("lazer", slug)


def pan_frames(name, fx_from, fx_to, n=20):
    """A horizontal camera pan across the real render, between two phone crops at the same scale."""
    f, _, fy, _ = STOPS[name]
    im = Image.open(os.path.join(RENDERS, f)).convert("RGB")
    return [crop(im, 9 / 16, fx_from + (fx_to - fx_from) * smooth(k / (n - 1)), fy).resize((540, 960), Image.LANCZOS) for k in range(n)]


def reframe():
    """Phone flights into/out of a re-framed stop: decode the existing clip and add the pan at the end
    (arriving) and/or the start (leaving), so every seam still meets the stop's exact still."""
    import shutil
    for leg in FLIGHTS:
        a, b = leg.split("_")
        if a not in REFRAMED and b not in REFRAMED:
            continue
        src = os.path.join(VID, leg + "-m.mp4")
        tmp = os.path.join(WORK, "reframe_tmp"); shutil.rmtree(tmp, ignore_errors=True); os.makedirs(tmp)
        subprocess.run(["ffmpeg", "-loglevel", "error", "-i", src, os.path.join(tmp, "v%04d.png")], check=True)
        frames = [Image.open(os.path.join(tmp, f)).convert("RGB") for f in sorted(os.listdir(tmp))]
        if a in REFRAMED:
            frames = pan_frames(a, REFRAMED[a], 0.5) + frames
        if b in REFRAMED:
            frames = frames + pan_frames(b, 0.5, REFRAMED[b])
        for f in os.listdir(tmp):
            os.remove(os.path.join(tmp, f))
        for k, fr in enumerate(frames):
            fr.save(os.path.join(tmp, f"f{k:04d}.png"))
        out = os.path.join(WORK, leg + "-m.reframed.mp4")
        encode(os.path.join(tmp, "f%04d.png"), 24, out, 540, 960, 28, 4, False)
        shutil.move(out, src); shutil.rmtree(tmp)
        print("reframed", leg, len(frames), "frames")


LOOPS = ["alta", "rua", "piscina", "bar", "churras", "fogo", "apartamento"]


def loops():
    """Living stops: ComfyUI frames loopt_<stop>_<169|916>_* (Wan 2.2 TI2V-5B, 49 frames, 24 fps) ->
    ping-pong mp4 (forward + backward) so the loop starts and ends on the real still."""
    import glob, shutil
    for stop in LOOPS:
        for portrait in (False, True):
            fs = sorted(glob.glob(os.path.join(FRAMES, f"loopt_{stop}_{'916' if portrait else '169'}_*_.png")))
            if not fs:
                print("missing loop", stop, "portrait" if portrait else "desktop"); continue
            tmp = os.path.join(WORK, "pingpong"); shutil.rmtree(tmp, ignore_errors=True); os.makedirs(tmp)
            for k, f in enumerate(fs + fs[-2:0:-1]):
                shutil.copy(f, os.path.join(tmp, f"f{k:04d}.png"))
            w, h, crf = (540, 960, 30) if portrait else (1280, 720, 26)
            out = os.path.join(VID, f"loop_{stop}{'-m' if portrait else ''}.mp4")
            subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-framerate", "24", "-i", os.path.join(tmp, "f%04d.png"),
                            "-vf", f"scale={w}:{h}:flags=lanczos", "-an", "-c:v", "libx264", "-preset", "slow", "-crf", str(crf),
                            "-pix_fmt", "yuv420p", "-g", "48", "-movflags", "+faststart", out], check=True)
            shutil.rmtree(tmp)
            print("loop", os.path.basename(out))


def lighten():
    """Phone flights for real 4G: keep every other frame (first and last kept, so seams still match) and
    re-encode at crf 30, gop 10. An auto-glide shows ~50 display frames per flight, so 60 frames lose
    nothing on screen; the lab measured the old 2.2 MB clips arriving after the visitor had already
    flown past them on a weak 4G. Run once, after any other step that writes the phone clips, then bump
    VC in src/data/immersiveScenes.js."""
    for f in sorted(os.listdir(VID)):
        if not f.endswith("-m.mp4") or f.startswith("loop_"):
            continue
        src = os.path.join(VID, f)
        n = int(subprocess.check_output(["ffprobe", "-v", "error", "-select_streams", "v:0", "-count_frames",
                                         "-show_entries", "stream=nb_read_frames", "-of", "csv=p=0", src]).strip())
        tmp = src + ".tmp.mp4"
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", src,
                        "-vf", rf"select='eq(mod(n\,2)\,0)+eq(n\,{n - 1})',setpts=N/24/TB", "-fps_mode", "cfr", "-r", "24",
                        "-c:v", "libx264", "-preset", "slower", "-profile:v", "high", "-pix_fmt", "yuv420p",
                        "-crf", "30", "-g", "10", "-keyint_min", "10", "-sc_threshold", "0", "-bf", "0",
                        "-movflags", "+faststart", "-an", tmp], check=True)
        before = os.path.getsize(src)
        os.replace(tmp, src)
        print(f"lighten {f}: {n} frames, {before / 2**20:.2f} -> {os.path.getsize(src) / 2**20:.2f} MB")


def report():
    def total(suffix_m):
        files = [f for f in os.listdir(VID) if f.endswith(".mp4") and f.endswith("-m.mp4") == suffix_m]
        imgs = [f for f in os.listdir(IMG) if f.endswith("-m.webp") == suffix_m]
        size = sum(os.path.getsize(os.path.join(VID, f)) for f in files) + sum(os.path.getsize(os.path.join(IMG, f)) for f in imgs)
        return len(files), size / 2**20
    for label, m, limit in (("phone", True, 15), ("desktop", False, 40)):
        n, mb = total(m)
        print(f"{label}: {n} clips, {mb:.1f} MB (limit {limit} MB) {'OK' if mb <= limit else 'OVER'}")


if __name__ == "__main__":
    {"anchors": anchors, "chain": chain, "designed": designed, "flights": flights, "lazer": lazer, "loops": loops,
     "reframe": reframe, "lighten": lighten, "report": report}[sys.argv[1]](*sys.argv[2:])
