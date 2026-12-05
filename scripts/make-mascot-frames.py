#!/usr/bin/env python3
"""Regenerate the Spotter mascot animation assets (assets/Mascot).

Usage:
    python3 scripts/make-mascot-frames.py [VIDEO] [HURRAY_STILL] [REST_STILL] [OUT_DIR]

All four arguments are optional; the defaults are the constants below.
Needs python3 with Pillow + numpy, and ffmpeg (used through subprocess).

Output:
    OUT_DIR/idle/000.png ...   idle loop   (12 fps, RGBA, CANVAS x CANVAS)
    OUT_DIR/curl/000.png ...   curl loop   (same canvas, same registration)
    OUT_DIR/hurray.png, rest.png           (stills on the same canvas/baseline)
    OUT_DIR/manifest.json

How the green screen is removed
-------------------------------
The mascot wears mint-green stripes (about RGB 64,224,170) that are close in
hue to the screen (about RGB 31,200,78), and there is a darker-green floor
shadow (about RGB 20,108,46). A plain hue/distance chroma key either eats the
stripes or leaves the shadow. So the key works in three steps:

1. CORE background: a pixel whose colour sits on the "black -> screen colour"
   line, i.e. green dominates strongly *relative to its own brightness*:
       (G - max(R,B)) / G > 0.45   and   G > 60
   The screen (0.61) and its shadow (0.57) pass; the mint stripes (0.24) and
   every other colour of the character do not. Core pixels become fully
   transparent. This is a colour test, so enclosed gaps (the triangle between
   the arm on the hip and the body, between the legs) are removed as well.

2. RIM: only pixels that touch the core background (grown a few pixels through
   pixels that still have some green excess) get a soft alpha, from the linear
   colour-difference key  alpha = 1 - (G - max(R,B)) / screen_excess.
   Because the mint stripes are always fenced in by the dark outline, the rim
   growth never reaches them: anything not connected to the core background
   keeps alpha 255 untouched. That is the "protected interior".

3. DESPILL: rim pixels are un-mixed from the screen colour and, together with
   a 2 px band next to them, have green clamped to max(R,B), so no green halo
   survives on dark or light desktops.

Everything is keyed at full video resolution, then placed on one shared square
crop and downscaled with LANCZOS on premultiplied alpha.
"""
import glob
import json
import os
import shutil
import subprocess
import sys

import numpy as np
from PIL import Image

# ---------------------------------------------------------------- settings --
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VIDEO = os.path.expanduser("~/Downloads/gemini_generated_video_b7eb79b6.mp4")
# The file names contain a straight / a curly apostrophe: resolve with globs.
HURRAY_GLOB = os.path.expanduser("~/Desktop/Passion_Projects/Spotter*overhead*celebration.png")
REST_GLOB = os.path.expanduser("~/Desktop/Passion_Projects/Spotter*Rest*ASCII*.png")
OUT_DIR = os.path.join(ROOT, "assets", "Mascot")
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"

CANVAS = 360          # output frames are CANVAS x CANVAS pixels
FPS = 12              # the video is 24 fps; we use every second frame
PAD = 14              # source pixels of padding around the union bounding box
PALETTE = True        # write 256-colour palette PNGs with alpha (see to_palette)

# Source frame numbers (0-based, 24 fps video).
#
# CURL: frame 0 and frame 158 are the same rest pose, so 0..158 loops. To keep
# the loop near 60 frames the near-static stretches are thinned: the opening
# rest (0..20), the motionless part of the top hold (82..90) and the final
# settle (130..158, every 4th frame). The last frame is blended 50 % towards
# frame 0 (CURL_SEAM_BLEND) to hide the remaining ~1 px difference at the seam.
CURL_FRAMES = ([0, 6, 12, 18] + list(range(22, 82, 2)) +
               list(range(92, 130, 2)) + list(range(130, 160, 4)))
CURL_SEAM_BLEND = 0.5

# IDLE: frames 160..222 (breathing, then a happy eyes-closed smile), played
# forward and then backward (ping-pong) so the loop has no seam at all.
# Frame 160 is also where the curl ends, so idle <-> curl switches are clean.
_IDLE_FWD = ([160, 164, 168] + list(range(170, 188, 2)) + [190, 194, 198] +
             list(range(200, 224, 2)))
IDLE_FRAMES = _IDLE_FWD + _IDLE_FWD[-2:0:-1]


# ------------------------------------------------------------------ helpers --
def dilate(mask, n=1):
    """8-neighbour binary dilation, n iterations (numpy only)."""
    for _ in range(n):
        p = np.pad(mask, 1)
        mask = (p[1:-1, 1:-1] | p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] |
                p[1:-1, 2:] | p[:-2, :-2] | p[:-2, 2:] | p[2:, :-2] | p[2:, 2:])
    return mask


def erode(mask, n=1):
    return ~dilate(~mask, n)


def measure_screen(rgb):
    """Median colour of a 24 px band along the top, left and right edges."""
    band = np.concatenate([rgb[:24].reshape(-1, 3), rgb[:, :24].reshape(-1, 3),
                           rgb[:, -24:].reshape(-1, 3)])
    return np.median(band, axis=0).astype(np.float32)


def key_frame(rgb, screen):
    """uint8 HxWx3 green-screen frame -> uint8 HxWx4 straight-alpha RGBA."""
    a = rgb.astype(np.float32)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    excess = g - np.maximum(r, b)                 # how much green dominates
    ratio = excess / np.maximum(g, 1.0)           # ... relative to brightness
    screen_excess = screen[1] - max(screen[0], screen[2])

    # 1. core background: screen colour at any brightness (includes the shadow)
    core = (ratio > 0.45) & (g > 60)

    # 2. rim: grow the core 5 px, but only through pixels with green excess.
    #    The dark outline (no green excess) stops the growth, which protects
    #    the mint stripes inside the character.
    candidate = core | (excess > 6)
    reach = core
    for _ in range(5):
        reach = dilate(reach) & candidate
    rim = reach & ~core

    alpha = np.ones_like(g)
    linear = 1.0 - np.clip(excess / screen_excess, 0.0, 1.0)
    alpha[rim] = np.clip((linear[rim] - 0.12) / 0.76, 0.0, 1.0)  # tighten edge
    alpha[core] = 0.0

    # 3. despill: un-mix the screen from rim pixels, then clamp green there and
    #    in a 2 px band around them.
    out = a.copy()
    al = alpha[..., None]
    unmixed = np.clip((a - (1.0 - al) * screen) / np.maximum(al, 0.25), 0, 255)
    out[rim] = unmixed[rim]
    near = dilate(reach, 2) & ~core
    limit = np.maximum(out[..., 0], out[..., 2])
    green = out[..., 1]
    green[near] = np.minimum(green, limit)[near]
    out[alpha == 0] = 0
    return np.dstack([out, alpha * 255.0]).round().astype(np.uint8)


def read_video_frames(path, wanted):
    """Decode the video once with ffmpeg; return {frame_index: HxWx3 uint8}."""
    probe = subprocess.run(
        [FFMPEG.replace("ffmpeg", "ffprobe"), "-v", "error", "-select_streams",
         "v:0", "-show_entries", "stream=width,height", "-of", "csv=p=0", path],
        capture_output=True, text=True, check=True).stdout.strip().split(",")
    w, h = int(probe[0]), int(probe[1])
    proc = subprocess.Popen(
        [FFMPEG, "-v", "error", "-i", path, "-f", "rawvideo", "-pix_fmt",
         "rgb24", "-"], stdout=subprocess.PIPE)
    frames, index, size, wanted = {}, 0, w * h * 3, set(wanted)
    while True:
        buf = proc.stdout.read(size)
        if len(buf) < size:
            break
        if index in wanted:
            frames[index] = np.frombuffer(buf, np.uint8).reshape(h, w, 3)
        index += 1
    proc.wait()
    missing = wanted - set(frames)
    if missing:
        raise SystemExit(f"video has no frame(s) {sorted(missing)}")
    return frames


def premultiply(rgba):
    f = rgba.astype(np.float32)
    f[..., :3] *= f[..., 3:] / 255.0
    return f


def resize_rgba(rgba, size):
    """LANCZOS resize of a straight-alpha uint8 RGBA array, done premultiplied
    so transparent pixels do not bleed colour into the edges."""
    pm = premultiply(rgba)
    chans = [Image.fromarray(pm[..., c]).resize(size, Image.LANCZOS)
             for c in range(4)]
    pm = np.dstack([np.asarray(c) for c in chans])
    al = np.clip(pm[..., 3:], 0, 255)
    rgb = np.where(al > 0.5, pm[..., :3] * 255.0 / np.maximum(al, 0.5), 0)
    out = np.dstack([np.clip(rgb, 0, 255), al]).round().astype(np.uint8)
    out[out[..., 3] == 0] = 0
    return out


def to_palette(rgba, semi_colours=6, alpha_levels=7):
    """256-entry palette PNG image with per-entry alpha (tRNS).

    Pillow's only alpha-aware quantizer (FASTOCTREE) visibly bands the soft
    blue shading, so the palette is built by hand instead:
      entry 0            fully transparent
      next 213 entries   median-cut colours of the fully opaque pixels
      last 42 entries    6 median-cut colours of the soft edge pixels, each at
                         7 alpha levels
    No dithering: it would shimmer from frame to frame.
    """
    alpha = rgba[..., 3]
    opaque, clear = alpha >= 250, alpha <= 5
    semi = ~opaque & ~clear
    n_opaque = 255 - semi_colours * alpha_levels
    palette = np.zeros((256, 3), np.uint8)
    trans = np.full(256, 255, np.uint8)
    trans[0] = 0
    index = np.zeros(alpha.shape, np.uint8)

    def median_cut(pixels, n):
        """-> (palette array, palette index of every pixel)"""
        strip = Image.fromarray(np.ascontiguousarray(pixels).reshape(1, -1, 3))
        q = strip.quantize(n, method=Image.Quantize.MEDIANCUT,
                           dither=Image.Dither.NONE)
        pal = np.array(q.getpalette(), np.uint8).reshape(-1, 3)[:n]
        return pal, np.asarray(q).ravel()

    if opaque.any():
        pal, idx = median_cut(rgba[opaque][:, :3], n_opaque)
        palette[1:1 + len(pal)] = pal
        index[opaque] = 1 + idx
    if semi.any():
        pal, idx = median_cut(rgba[semi][:, :3], semi_colours)
        levels = np.round(np.linspace(0, 255, alpha_levels + 2)[1:-1]).astype(int)
        nearest = np.abs(alpha[semi].astype(int)[:, None] - levels[None]).argmin(1)
        for c in range(len(pal)):
            for l in range(alpha_levels):
                k = 1 + n_opaque + c * alpha_levels + l
                palette[k], trans[k] = pal[c], levels[l]
        index[semi] = 1 + n_opaque + idx * alpha_levels + nearest

    im = Image.fromarray(index).convert("P")   # indices are kept as they are
    im.putpalette(palette.tobytes())
    im.info["transparency"] = bytes(trans)
    return im


def save_png(rgba, path):
    im = to_palette(rgba) if PALETTE else Image.fromarray(rgba)
    im.save(path, optimize=True)


def body_width(rgba):
    """Width of the cloud body: the sky-blue pixels with the thin limbs removed
    by an erosion whose radius scales with the amount of blue."""
    r, g, b, al = (rgba[..., i].astype(np.int32) for i in range(4))
    blue = (al > 128) & (b > 170) & (b - r > 60) & (g > 120) & (g < b)
    radius = max(2, int(round(0.075 * np.sqrt(blue.sum()))))
    core = erode(blue, radius)
    xs = np.where(core.any(axis=0))[0]
    return (xs.max() - xs.min() + 1) + 2 * radius


def opaque_bbox(rgba, threshold=128):
    ys, xs = np.where(rgba[..., 3] > threshold)
    return xs.min(), ys.min(), xs.max() + 1, ys.max() + 1


# --------------------------------------------------------------------- main --
def main():
    args = sys.argv[1:]
    video = args[0] if len(args) > 0 else VIDEO
    hurray_src = args[1] if len(args) > 1 else glob.glob(HURRAY_GLOB)[0]
    rest_src = args[2] if len(args) > 2 else glob.glob(REST_GLOB)[0]
    out_dir = args[3] if len(args) > 3 else OUT_DIR

    used = sorted(set(CURL_FRAMES) | set(IDLE_FRAMES))
    raw = read_video_frames(video, used)
    screen = measure_screen(raw[used[0]])
    print("screen colour (RGB):", screen.tolist())

    # Key every used frame at full resolution.
    keyed = {i: key_frame(raw[i], screen) for i in used}

    # One crop box for everything: union of the opaque bounding boxes over all
    # used frames, padded, made square, centred horizontally on the union and
    # anchored so the feet sit PAD pixels above the bottom edge.
    boxes = np.array([opaque_bbox(keyed[i]) for i in used])
    x0, y0 = boxes[:, 0].min(), boxes[:, 1].min()
    x1, y1 = boxes[:, 2].max(), boxes[:, 3].max()
    side = max(x1 - x0, y1 - y0) + 2 * PAD
    left = int(round((x0 + x1) / 2 - side / 2))
    top = int(y1 + PAD - side)
    scale = CANVAS / side
    print(f"union bbox x {x0}..{x1}  y {y0}..{y1}; crop {side}px square at "
          f"({left},{top}); scale {scale:.4f}")

    def place(rgba):
        """Paste the full video frame onto the shared square crop, downscale."""
        h, w = rgba.shape[:2]
        canvas = np.zeros((side, side, 4), np.uint8)
        sx0, sy0 = max(left, 0), max(top, 0)
        sx1, sy1 = min(left + side, w), min(top + side, h)
        canvas[sy0 - top:sy1 - top, sx0 - left:sx1 - left] = rgba[sy0:sy1, sx0:sx1]
        return resize_rgba(canvas, (CANVAS, CANVAS))

    placed = {i: place(keyed[i]) for i in used}

    def write_sequence(name, indices, seam_blend=0.0):
        folder = os.path.join(out_dir, name)
        shutil.rmtree(folder, ignore_errors=True)
        os.makedirs(folder)
        frames = [placed[i] for i in indices]
        if seam_blend:
            # cross-fade the last frame towards the first (premultiplied)
            a, b = premultiply(frames[-1]), premultiply(frames[0])
            pm = a * (1 - seam_blend) + b * seam_blend
            al = pm[..., 3:]
            rgb = np.where(al > 0.5, pm[..., :3] * 255.0 / np.maximum(al, 0.5), 0)
            frames[-1] = np.dstack([np.clip(rgb, 0, 255), al]).round().astype(np.uint8)
        for n, frame in enumerate(frames):
            save_png(frame, os.path.join(folder, f"{n:03d}.png"))
        return len(frames)

    n_idle = write_sequence("idle", IDLE_FRAMES)
    n_curl = write_sequence("curl", CURL_FRAMES, CURL_SEAM_BLEND)

    # Stills: already transparent. Scale so the cloud body is as wide as in
    # the video frames (but never so large that the art leaves the canvas),
    # centre horizontally, and stand it on the same baseline as the video.
    video_body = body_width(placed[IDLE_FRAMES[0]])
    baseline = CANVAS - int(round(PAD * scale))
    margin = int(round(PAD * scale / 2))
    for name, src in (("hurray", hurray_src), ("rest", rest_src)):
        art = np.asarray(Image.open(src).convert("RGBA"))
        bx0, by0, bx1, by1 = opaque_bbox(art, 24)
        art = art[by0:by1, bx0:bx1]
        wanted = video_body / body_width(art)
        s = min(wanted, (CANVAS - 2 * margin) / art.shape[1],
                (baseline - margin) / art.shape[0])
        w, h = int(round(art.shape[1] * s)), int(round(art.shape[0] * s))
        small = Image.fromarray(resize_rgba(art, (w, h)))
        canvas = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
        canvas.alpha_composite(small, ((CANVAS - w) // 2, baseline - h))
        save_png(np.asarray(canvas), os.path.join(out_dir, f"{name}.png"))
        print(f"{name}: body-match scale {wanted:.4f}, used {s:.4f} -> {w}x{h}")

    manifest = {
        "fps": FPS,
        "canvas": [CANVAS, CANVAS],
        "animations": {"idle": {"frames": n_idle, "loop": True},
                       "curl": {"frames": n_curl, "loop": True}},
        "stills": {"hurray": "hurray.png", "rest": "rest.png"},
    }
    with open(os.path.join(out_dir, "manifest.json"), "w") as f:
        json.dump(manifest, f)
        f.write("\n")

    total = sum(os.path.getsize(os.path.join(d, n))
                for d, _, names in os.walk(out_dir) for n in names)
    print(f"idle {n_idle} frames, curl {n_curl} frames, "
          f"{total / 1e6:.2f} MB in {out_dir}")


if __name__ == "__main__":
    main()
