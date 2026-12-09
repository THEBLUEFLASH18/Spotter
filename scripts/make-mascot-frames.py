#!/usr/bin/env python3
"""Regenerate the Spotter mascot ("Terminal Spotter") assets in assets/Mascot.

Usage:
    python3 scripts/make-mascot-frames.py [--src DIR] [--out DIR]
                                          [--curl-from idle|thinking]

    --src  folder with the source clips (default assets/MascotSource, which is
           NOT bundled into the app):
               idle.mp4              rest pose AND a one-arm dumbbell curl
                                     -> idle loop, curl loop, rest.png
               session-complete.mp4  victory hop -> complete, hurray.png
               thinking.mp4          leans over and taps a dumbbell lying on
                                     the floor; it has no curl, so it is only
                                     read with --curl-from thinking
               correct.mp4           thumbs-up (optional) -> correct; skipped
                                     with a message while the file is absent
    --out  folder to (re)write (default assets/Mascot). It is emptied first, so
           it only ever holds what playback needs.

Needs python3 with Pillow + numpy, and ffmpeg/ffprobe (used via subprocess).
Only the video stream is decoded, so the clips' audio never reaches the output.

Output (the Swift renderer depends on this layout):
    OUT/manifest.json
    OUT/idle/000.png ...      loop      12 fps, 360x360 palette PNG with alpha
    OUT/curl/000.png ...      loop
    OUT/complete/000.png ...  one-shot
    OUT/correct/000.png ...   one-shot, only when correct.mp4 exists
    OUT/rest.png, hurray.png, complete.png   stills on the same canvas

One registration for everything
-------------------------------
The clips draw the character at different sizes (standing height 444 source
pixels in idle.mp4, 410 in session-complete.mp4, 520 in thinking.mp4). Each
clip has an ANCHOR frame showing the standing pose; its body height (top of
the monitor to the sole line) and the centre of its feet are measured after
keying. Every frame of that clip is then scaled so the standing body is BODY_H
canvas pixels tall, the sole line sits on canvas row BASELINE and the feet
centre on canvas column FEET_X. So the character is the same size and stands
on the same spot in every animation and still.
BODY_H is 232 of 360 because the curl reaches 0.85 body heights to the left of
the feet, the landing dust of the hop 0.65 to the right, and the hop needs
1.46 body heights of room; FEET_X is right of centre for the same reason.

Frame choices (0-based source frames, clips are 24 fps, output is 12 fps)
------------------------------------------------------------------------
idle      idle.mp4, tail 208..239: the rest pose with one breathing bob.
          Frames 208..226 are played forward and backward (ping-pong, both
          turning points are the bob's own still points), so the loop has no
          seam. Three cycles = 54 frames; the clip has no blink at rest, so
          one is drawn in the second cycle by squashing the eyes on the flat
          mint screen (BLINK).
curl      idle.mp4, 36..104 (35 frames): two whole reps of the one-arm curl,
          cut from the top of one lift to the same point two reps later.
          Frame 36 is the top of a rep; the dumbbell passes that height,
          still rising, between 104 and 106, with the same grin and head
          pose. So 104 -> 36 continues the rise into its turning point
          (hand height per frame: -10, -10, -6 | +2, +6, +8 canvas px) and no
          rep is cut short. (The old cut 43..99 matched the pose but joined
          a rising arm to a falling one.) The frames are written starting at
          54, the bottom of a rep: 54..104, then 36..52. The cut is inside
          the list, the wrap 52 -> 54 is consecutive source frames, and
          frame 0 is the phase nearest to the rest pose.
          Same clip as the idle loop, so the same hand-held dumbbell and
          registration; the feet do not move between idle and curl. The
          generator draws the body about 3% bigger during the curl, so these
          frames are shrunk about the ground point (CURL_ZOOM) to keep the
          head at the idle height.
          NOT fixable here: the clip turns the monitor the other way for the
          whole curl (source frames ~28..198; at rest the side vents are on
          the viewer's left, in the curl on the right). Against idle/000 the
          casing sits 23 canvas px further right at the bottom of a rep and
          34 at the top, the screen face 6..12 px further left. No part of
          the curl faces the rest way, and mirroring would swap the dumbbell
          hand, so the loop only starts where the offset is smallest.
          (--curl-from thinking: thinking.mp4 144..210, its third lean-and-tap
          cycle, hold thinned, with the floor dumbbell frozen from the median
          of the hold frames because its digit texture boils.)
complete  session-complete.mp4, frames 0..159 only (from 160 the generator
          swaps to a different character model). Stand 16,20; the slow first
          squat 22..38 at every 4th frame; second squat 40..46; the take-off
          46..52 at every frame so the rise can be read; the 3.5 s slow-motion
          hover 56..140 thinned to 11 frames; fall and landing 140..159; then
          48,49,50 again so it rises out of the landing crouch into the
          grounded fist pump (frame 50), which is also complete.png. 43 frames.
          (Rejoining at 48, where the eyes are already closing, makes the cut
          from the eyes-closed landing no bigger than the steps after it.)
          The clip draws the character about 7% smaller in the air; those
          frames are enlarged about the ground point (COMPLETE_ZOOM) so the
          size does not pulse. The static dumbbell lying on the floor of that
          clip is removed as a connected component (remove_prop). The landing
          dust puffs are part of the art and are kept, un-mixed from the
          green screen as translucent grey and faded out over the last two
          landing frames (COMPLETE_DUST). This clip draws the gloves cream
          where idle.mp4 draws them white; whiten() neutralises that first.
          The clip has no dumbbell in the hand, so going from idle/curl into
          it the prop disappears; that is in the source art and is not
          hidden here (the renderer may cross-fade, or re-export the clip).
stills    rest.png = idle frame 208 (identical to idle/000.png);
          hurray.png = complete.png = session-complete frame 50.

How the backgrounds are removed
-------------------------------
Green clips (idle, session-complete; screen about 19,190,62 / 25,208,55 with a
darker green floor shadow): the mint screen has the same "greenness" as the
shadow, so the key never uses greenness alone.
 1. CORE = low red and green far above red and blue
        R < 75 and G - R > 80 and G - B > 70
    This is the screen at any brightness: background, floor shadow, the shadow
    left on the floor during the hop, motion-blur smudges. It is a colour
    test, not a flood, so the gaps between arm and body, between the legs and
    inside the dumbbell handle are cleared too. Compression makes a few pixels
    inside the teal shoe/sock stripes and at the mint screen edge pass the
    test; those are enclosed blobs under 150 px that touch trim colour and
    are clearly bluer than the screen, and they are kept opaque (otherwise
    the stripes get pinholes that shimmer). Core is fully transparent.
    Two corrections to the colour test:
    - The dark edge of the floor shadow (about 25,134,64) just misses it
      and used to stay behind as a grey smudge on the floor in some frames.
      A pixel that is still screen green by a looser test (and low in blue,
      which keeps the teal stripes out) and more than 3 px from any other
      colour is core as well.
    - Nothing on the mint screen is ever keyed (screen_face: the biggest
      mint blob filled across its rows and columns, so eyes, brows, mouth and
      cursor are inside). Chroma ringing at the ends of those dark strokes
      passes the colour test and used to punch blinking pinholes into the
      face; such pixels stay opaque and are darkened to stroke colour.
 2. RIM = non-core pixels within 2 px of the core, excluding mint/teal. Only
    these get soft alpha, from how far they are towards the screen colour:
        alpha = 1 - (G - max(R,B) + 12) / (screen excess + 12)
    They are un-mixed from the screen colour, and green is clamped to
    max(R,B) + 4 there and in a 4 px band, so no green survives on any desktop.
    Rim pixels beside the dark outline are also capped to outline brightness:
    the clips carry a thin light halo outside the outline that would show as
    a pale dotted line on a dark desktop.
    Everything else (screen face, gloves, dumbbell digits) keeps alpha 255.
 3. DUST (landing frames of the hop only, rows near the floor): light grey
    puffs that are translucent over the screen and have no outline. A pixel
    is dust when taking out the screen share given by its green excess
    leaves a light, low-chroma colour and its blob touches the cleared
    background. Those pixels get that share as alpha and the un-mixed colour,
    so the puffs are neutral grey on any desktop instead of sage green.
 4. STRAYS (drop_strays): whatever is not connected to the character and is
    tiny (< 80 source px), mostly transparent or still screen green in the
    source is cleared: shadow leftovers and single-pixel key debris. Dust
    blobs and solid detached art (the mint sparkles over the fist in the
    hop, a prop) are kept.
After the resize to the canvas, pixels whose own source footprint is empty
are cleared (Lanczos overshoot would otherwise become faint specks at the
palette's lowest alpha step), and seal() makes enclosed blend spots of up to
12 px that are nowhere more than half transparent fully opaque. Real gaps
(arm/hip, between the legs, dumbbell handle, fist/casing) reach alpha 0 and
are left alone.

Dark clip (thinking, optional; flat 21,23,27 with a darker floor shadow): the
outline is only ~15 levels from the background, so no chroma or luma key.
 1. Background-like = within a few levels of the measured background colour
    (red no lower than background - 4: the outline's red is <= 15, which is
    what keeps the outline). Plus the floor shadow (neutral near-black, rows
    just above the sole line) and everything below the sole line.
 2. Only background-like regions that touch the frame border, or enclosed ones
    of at least 150 px (the arm-on-hip gap), become transparent. Smaller
    enclosed ones stay opaque: they are the pinholes between the dumbbell's
    ASCII digits, so the digits are never perforated.
 3. Stray specks under 150 px are dropped. The matte is binary at source size;
    the 2x downscale on premultiplied alpha gives the soft edge. Edge pixels
    are dark outline over dark background, so there is nothing to despill.
"""
import argparse
import json
import os
import shutil
import subprocess

import numpy as np
from PIL import Image

# ---------------------------------------------------------------- settings --
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC_DIR = os.path.join(ROOT, "assets", "MascotSource")
OUT_DIR = os.path.join(ROOT, "assets", "Mascot")
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
FFPROBE = shutil.which("ffprobe") or "/opt/homebrew/bin/ffprobe"

CANVAS = 360          # output frames are CANVAS x CANVAS pixels
FPS = 12              # the clips are 24 fps; we use every second frame
BODY_H = 232          # standing body height on the canvas
BASELINE = 349        # canvas row just below the soles
FEET_X = 203          # canvas column of the centre of the feet
PALETTE = True        # write 256-colour palette PNGs with alpha (see to_palette)

# idle ----------------------------------------------------------------------
_IDLE_FWD = list(range(208, 228, 2))                    # 208..226
_IDLE_CYCLE = _IDLE_FWD + _IDLE_FWD[-2:0:-1]            # 18 frames, ping-pong
IDLE_CYCLES = 3
BLINK_CYCLE = 1                                         # blink in 2nd cycle
BLINK = {4: 0.5, 5: 0.14, 6: 0.14, 7: 0.55}             # cycle pos -> eye height
IDLE = dict(file="idle.mp4", kind="green", ground=643, anchor=208,
            anchor_xmin=0)        # zoom for the curl frames is added below

# curl ----------------------------------------------------------------------
# Default: the real one-arm curl inside idle.mp4 (same clip, same registration
# as the idle loop). The dumbbell is at the top of a rep in frame 36 and passes
# the same point, still rising, between 104 and 106 two reps later, with the
# same face and head pose. So 36..104 is two whole reps and 104 -> 36 is an
# ordinary step into the top of the lift. The list starts at the bottom of the
# first rep (54), where the arm and the head are nearest to the rest pose,
# and carries the cut inside it.
CURL_CUT = (36, 104)                                    # first, last frame
CURL_START = 54                                         # bottom of the rep
CURL_FRAMES = (list(range(CURL_START, CURL_CUT[1] + 1, 2)) +
               list(range(CURL_CUT[0], CURL_START, 2)))
# The generator draws the body bigger during the curl than at rest (casing
# 6% taller, whole figure 3% taller) while the feet stay put. Shrinking the
# curl frames about the ground point brings the head back to the idle height;
# 0.97 is the compromise that keeps the shoes within 3% of their idle size.
CURL_ZOOM = 0.97
IDLE["zoom"] = {i: CURL_ZOOM for i in CURL_FRAMES}
# --curl-from thinking: the lean-and-tap cycle of thinking.mp4 instead.
THINK_HOLD = list(range(144, 168, 2))                   # motionless frames
THINK_FRAMES = [144, 148, 152, 156, 160, 164] + list(range(166, 212, 2))
DUMBBELL_BOX = (256, 522, 486, 652)                     # x0, y0, x1, y1
THINK = dict(file="thinking.mp4", kind="dark", ground=650, anchor=150,
             anchor_xmin=480,                           # ignore floor dumbbell
             prop_box=DUMBBELL_BOX)

# complete ------------------------------------------------------------------
COMPLETE_FRAMES = ([16, 20] + list(range(22, 40, 4)) +      # stand, first squat
                   [40, 42, 44, 46, 47, 48, 49, 50, 51, 52, 54] +  # take-off
                   [56, 58, 60, 62] + list(range(64, 140, 12)) +   # hover
                   list(range(140, 160, 2)) + [159] +       # fall, landing
                   [48, 49, 50])                            # up into fist pump
# The generator draws the character smaller while it is in the air (screen
# 166 px wide on the ground, 155 in the air, 145 just before it lands).
# Source frame -> enlargement about the ground point that undoes it.
COMPLETE_ZOOM = {51: 1.035, 144: 1.08, 146: 1.09, 148: 1.10, 150: 1.11,
                 151: 1.12, 152: 1.13}
COMPLETE_ZOOM.update({i: 1.075 for i in range(52, 144)})
# Landing dust: source frame -> opacity. The puffs are translucent grey over
# the green screen, so they get their own un-mixing (see key_green); the last
# two are faded so the dust does not blink off when the clip cuts to frame 48.
COMPLETE_DUST = {150: 1.0, 152: 1.0, 154: 1.0, 156: 1.0, 158: 0.6, 159: 0.3}
COMPLETE = dict(file="session-complete.mp4", kind="green", ground=647,
                anchor=20, anchor_xmin=482, zoom=COMPLETE_ZOOM,
                prop_area=(490, 500),     # floor dumbbell: x < 490, y > 500
                dust=COMPLETE_DUST, dust_rows=50, whiten=True)
HURRAY_FRAME = 50                                       # grounded fist pump

# correct (optional clip, does not exist yet) -------------------------------
# None = every second frame with the motionless lead-in and tail trimmed.
CORRECT_FRAMES = None
CORRECT = dict(file="correct.mp4", kind="auto", ground=None, anchor=None,
               anchor_xmin=0)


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


def box_blur(a, radius):
    """Mean over a (2r+1)^2 window, edges replicated."""
    k = 2 * radius + 1
    p = np.pad(a.astype(np.float32), radius, mode="edge")
    c = np.cumsum(np.pad(p, ((1, 0), (0, 0))), axis=0)
    p = c[k:] - c[:-k]
    c = np.cumsum(np.pad(p, ((0, 0), (1, 0))), axis=1)
    return (c[:, k:] - c[:, :-k]) / (k * k)


def label(mask):
    """8-connected components of a boolean mask, numpy + a union-find over the
    horizontal runs. -> (labels int32 HxW with 0 = not in mask, area per label
    [index 0 unused], touches-the-image-border flag per label)."""
    h, w = mask.shape
    d = np.diff(np.pad(mask, ((0, 0), (1, 1))).astype(np.int8), axis=1)
    rs, c0 = np.nonzero(d == 1)
    _, c1 = np.nonzero(d == -1)               # exclusive end, same order
    n = len(rs)
    parent = list(range(n))

    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    row_start = np.searchsorted(rs, np.arange(h + 1))
    rsl, c0l, c1l = rs.tolist(), c0.tolist(), c1.tolist()
    for r in range(1, h):
        a, a_end = row_start[r - 1], row_start[r]
        b, b_end = row_start[r], row_start[r + 1]
        while a < a_end and b < b_end:
            if c0l[a] <= c1l[b] and c0l[b] <= c1l[a]:      # touch (8-conn.)
                ra, rb = find(a), find(b)
                if ra != rb:
                    parent[rb] = ra
            if c1l[a] < c1l[b]:
                a += 1
            else:
                b += 1
    roots = np.array([find(i) for i in range(n)], np.int64)
    uniq, ids = np.unique(roots, return_inverse=True)
    ids = ids.astype(np.int64) + 1
    count = len(uniq) + 1
    area = np.bincount(ids, weights=(c1 - c0), minlength=count)
    edge = (rs == 0) | (rs == h - 1) | (c0 == 0) | (c1 == w)
    border = np.bincount(ids, weights=edge, minlength=count) > 0
    delta = np.zeros(h * (w + 1) + 1, np.int64)
    np.add.at(delta, rs * (w + 1) + c0, ids)
    np.add.at(delta, rs * (w + 1) + c1, -ids)
    labels = np.cumsum(delta)[:-1].reshape(h, w + 1)[:, :w].astype(np.int32)
    return labels, area, border


def measure_background(rgb):
    """Median colour of a 24 px band along the top, left and right edges."""
    band = np.concatenate([rgb[:24].reshape(-1, 3), rgb[:, :24].reshape(-1, 3),
                           rgb[:, -24:].reshape(-1, 3)])
    return np.median(band, axis=0).astype(np.float32)


def mint_like(r, g, b):
    return (r > 90) & (r < 145) & (g > 212) & (b > 128) & (b < 195)


def trim_like(r, g, b):
    """Mint screen and the teal shoe / sock stripes."""
    return (r > 50) & (r < 145) & (g > 200) & (b > 128) & (b < 205)


def whiten(rgb):
    """session-complete.mp4 draws the gloves and soles cream (about 250,245,236
    on the ground, 245,235,219 in the air) where idle.mp4 draws them white.
    Pull green and blue up towards red on the big light warm areas so the
    gloves keep one colour across clips. Small light areas (the cream bezel
    buttons, which are cream in every clip) are left alone. -> new array."""
    a = rgb.astype(np.float32)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    warm = (r > 140) & (r >= g - 2) & (g >= b - 2) & (r - b < 90)
    labels, area, _ = label(warm)
    big = area >= 400
    big[0] = False
    warm &= big[labels]
    k = 0.92 * np.clip((r - 140.0) / 50.0, 0.0, 1.0) * warm
    out = a.copy()
    out[..., 1] = g + (r - g) * k
    out[..., 2] = b + (r - b) * k
    return out.round().astype(np.uint8)


def screen_face(r, g, b):
    """Mask of the monitor's mint screen INCLUDING everything drawn on it
    (eyes, brows, mouth, cursor): a pixel belongs to it when the biggest mint
    blob has pixels to its left and right in the same row and above and below
    in the same column. That is a subset of the screen's convex hull, and the
    screen lies inside the casing, so it never holds any background."""
    mint = mint_like(r, g, b)
    labels, area, _ = label(mint)
    if len(area) < 2 or area[1:].max() < 2000:
        return np.zeros(mint.shape, bool)
    m = labels == 1 + int(area[1:].argmax())
    across = (np.maximum.accumulate(m, axis=1) &
              np.maximum.accumulate(m[:, ::-1], axis=1)[:, ::-1])
    down = (np.maximum.accumulate(m, axis=0) &
            np.maximum.accumulate(m[::-1], axis=0)[::-1])
    return across & down


def drop_strays(out, alpha, src, protect):
    """Clear what is left of the floor shadow and other key debris: every
    blob that is not connected to the character (the biggest blob) and is
    tiny, mostly transparent, or still screen green in the source (low red:
    the mint sparkles of the hop are not). Blobs holding `protect` pixels
    (landing dust) are kept, and so are solid detached parts of the art
    (sparkles, a prop). In place."""
    labels, area, _ = label(alpha > 0)
    count = len(area)
    if count < 3:
        return
    flat = labels.ravel()
    mean_alpha = np.bincount(flat, weights=alpha.ravel(), minlength=count)
    mean_alpha /= np.maximum(area, 1)
    r, g, b = src[..., 0], src[..., 1], src[..., 2]
    shadow = (r < 75) & (g - np.maximum(r, b) > 30)
    green = np.bincount(flat, weights=shadow.ravel(), minlength=count)
    drop = (area < 80) | (mean_alpha < 0.5) | (green > 0.5 * area)
    drop &= ~(np.bincount(labels[protect], minlength=count) > 0)
    drop[0] = drop[1 + int(area[1:].argmax())] = False
    gone = drop[labels]
    alpha[gone] = 0.0
    out[gone] = 0.0


def key_green(rgb, screen, dust_top=None, dust_gain=1.0):
    """uint8 HxWx3 green-screen frame -> uint8 HxWx4 straight-alpha RGBA.
    dust_top: first source row that may hold landing dust (None = no dust in
    this frame); dust_gain: opacity multiplier for that dust."""
    a = rgb.astype(np.float32)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    excess = g - np.maximum(r, b)
    screen_excess = screen[1] - max(screen[0], screen[2])

    # 1. core: the screen colour at any brightness. Compression makes a few
    # pixels of the teal shoe/sock stripes and of the mint screen edge match
    # too; those are small enclosed blobs right next to trim colour and much
    # bluer than the real screen, and they stay opaque.
    core = (r < 75) & (g - r > 80) & (g - b > 70)
    labels, area, border = label(core)
    count = len(area)
    near_trim = dilate(trim_like(r, g, b), 3)
    touches = np.bincount(labels[near_trim], minlength=count) > 0
    blue = np.bincount(labels.ravel(), weights=b.ravel(), minlength=count)
    blue = blue / np.maximum(area, 1)
    false_hit = touches & ~border & (area < 150) & (blue > screen[2] + 22)
    false_hit[0] = False
    core &= ~false_hit[labels]
    # The dark edge of the floor shadow (about 25,134,64) just misses the
    # test above and used to survive as a grey smudge on the floor. Anything
    # that is still clearly screen green (low blue keeps the teal stripes
    # out) and more than 3 px away from every other colour is background
    # too; nearer than that it is the soft edge of the character and is left
    # to the rim rule below.
    loose = (r < 75) & (g - r > 70) & (g - b > 40) & (b < 100)
    core |= loose & ~dilate(~(loose | core), 3)
    # Chroma ringing at the ends of the dark strokes on the mint screen
    # (mouth, brows, cursor) passes the colour test as well and punched
    # pinholes into the face. Nothing on the screen is ever keyed: those
    # pixels keep full alpha and become stroke-dark instead of green.
    face = screen_face(r, g, b)
    ringing = core & face
    core &= ~face

    # 2. rim: soft alpha only right next to the core, never on mint / teal
    # (b - r > 20 keeps light grey dust over green out of this exemption)
    keep = (b > 120) & (g > 190) & (r < 200) & (b - r > 20)

    # 2b. landing dust: neutral light grey, translucent over the screen and
    # not enclosed by an outline. A pixel is dust when removing the screen
    # share (taken from its green excess) leaves a light, low-chroma colour
    # and its blob touches the cleared background (white shoe parts never do,
    # the outline is in between).
    dust = np.zeros(core.shape, bool)
    if dust_top is not None:
        d_al = np.clip(1.0 - (excess - 4.0) / (screen_excess - 4.0), 0.0, 1.0)
        d_rgb = (a - (1.0 - d_al[..., None]) * screen) / np.maximum(d_al, 0.15)[..., None]
        cand = (~core & (d_al > 0.15) & (d_rgb.min(axis=2) > 125) &
                (d_rgb.max(axis=2) - d_rgb.min(axis=2) < 70))
        cand[:dust_top] = False
        labels, area, _ = label(cand)
        hit = np.bincount(labels[dilate(core, 2)], minlength=len(area)) > 0
        hit[0] = False
        dust = hit[labels]
    rim = dilate(core, 2) & ~core & ~keep & ~dust & ~face
    t = np.clip((excess + 12.0) / (screen_excess + 12.0), 0.0, 1.0)
    alpha = np.ones_like(g)
    alpha[rim] = np.clip((1.0 - t[rim] - 0.08) / 0.84, 0.0, 1.0)
    alpha[core] = 0.0

    # 3. un-mix the screen from the rim, clamp green in a band around the core
    out = a.copy()
    out[..., 1][ringing] = np.minimum(g, np.maximum(r, b) + 4.0)[ringing]
    al = alpha[..., None]
    unmixed = np.clip((a - (1.0 - al) * screen) / np.maximum(al, 0.3), 0, 255)
    out[rim] = unmixed[rim]
    # The clips have a thin light halo between the outline and the screen
    # (src about 73,158,93 between outline 4,22,27 and screen); un-mixed it is
    # mid grey and shows as a dotted light line on a dark desktop. A rim pixel
    # beside the dark outline, and not beside anything light, is an outline
    # blend: cap its brightness to outline level.
    by_dark = dilate(~core & (a.max(axis=2) < 70), 3)
    by_light = dilate(~core & (a.min(axis=2) > 150), 1)
    halo = rim & by_dark & ~by_light
    peak = np.maximum(out.max(axis=2), 1.0)
    out[halo] *= np.minimum(1.0, 40.0 / peak)[halo][:, None]
    near = dilate(core, 4) & ~core & ~keep & ~dust
    limit = np.maximum(out[..., 0], out[..., 2]) + 4.0
    green = out[..., 1]
    green[near] = np.minimum(green, limit)[near]
    if dust.any():
        d = np.clip(d_rgb, 0, 255)
        d[..., 1] = np.minimum(d[..., 1], np.maximum(d[..., 0], d[..., 2]) + 2.0)
        out[dust] = d[dust]
        alpha[dust] = d_al[dust] * dust_gain
    drop_strays(out, alpha, a, dust)
    out[alpha == 0] = 0
    return np.dstack([out, alpha * 255.0]).round().astype(np.uint8)


def key_dark(rgb, bg, ground, prop_box=None):
    """uint8 HxWx3 frame on a flat dark background -> uint8 HxWx4 RGBA.
    `ground` is the last source row of the soles (None = no floor rule).
    `prop_box` (x0, y0, x1, y1) holds a prop whose own fill has the colour of
    the floor shadow (the ASCII dumbbell): there a shadow-coloured pixel is
    only removed when nothing solid is directly above it, so the plates stay
    solid down to the floor while the shadow beside and between them goes."""
    a = rgb.astype(np.int16)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    br, bgn, bb = (int(round(v)) for v in bg)
    like = ((r >= br - 4) & (r <= br + 6) & (g >= bgn - 5) & (g <= bgn + 7) &
            (b >= bb - 5) & (b <= bb + 13) & (b - r <= 16))
    if ground is not None:
        shadow = (r <= br - 1) & (b - r <= 14) & (r + g + b < br + bgn + bb + 4)
        shadow[:ground - 14] = False          # floor shadow hugs the sole line
        if prop_box:
            x0, _, x1, _ = prop_box
            solid = ~like[ground - 15, x0:x1]
            for y in range(ground - 14, ground + 1):
                # close 8 px gaps (the spaces between the digits), so single
                # columns are not punched out of the bottom of the plates
                solid = erode(dilate(solid[None], 4), 4)[0]
                shadow[y, x0:x1] &= ~solid
                solid = ~like[y, x0:x1] & ~shadow[y, x0:x1]
        like |= shadow
        like[ground + 1:] = True
    labels, area, border = label(like)
    gone = (border | (area >= 150))
    gone[0] = False
    alpha = ~gone[labels]
    labels, area, _ = label(alpha)            # drop stray specks
    small = area < 150                        # (motion ghosts reach ~50 px)
    small[0] = False
    alpha &= ~small[labels]
    # The cut runs through the noisy outline/background blend and is ragged.
    # Smooth it and let it grow about 1 px into the background: those pixels
    # are near-black, so on a light desktop they complete the dark outline and
    # on a dark one they cannot be seen.
    # (Not along the floor, where it would grow back into the shadow.)
    grown = box_blur(alpha, 2) > 0.3
    if ground is not None:
        grown[ground - 14:] = alpha[ground - 14:]
        # Shadow leftovers on the floor are hairlines: keep only what is at
        # least 4 px thick vertically there (soles and dumbbell plates are).
        band = np.pad(grown[ground - 14:ground + 1], ((0, 3), (0, 0)))
        thick = band[:-3] & band[1:-2] & band[2:-1] & band[3:]
        thick = np.pad(thick, ((3, 0), (0, 0)))
        thick = thick[3:] | thick[2:-1] | thick[1:-2] | thick[:-3]
        if prop_box:                          # the plates are handled above
            thick[:, prop_box[0]:prop_box[2]] = band[:-3, prop_box[0]:prop_box[2]]
        grown[ground - 14:ground + 1] = thick
    alpha = grown
    out = rgb.copy()
    out[~alpha] = 0
    return np.dstack([out, alpha.astype(np.uint8) * 255])


def remove_prop(rgba, x_max, y_min):
    """Clear every part of the picture that is not connected to the character
    (the biggest component) and lies entirely left of x_max and below y_min:
    the floor dumbbell of the session-complete clip. In place. Nothing is cut
    by a straight line, so a glove swinging over that corner stays whole."""
    labels, area, _ = label(rgba[..., 3] > 0)
    if len(area) < 3:
        return
    main = 1 + int(area[1:].argmax())
    ys, xs = np.nonzero(labels)
    ids = labels[ys, xs]
    inside = (xs < x_max) & (ys > y_min)
    outside = np.bincount(ids[~inside], minlength=len(area)) > 0
    drop = ~outside
    drop[0] = drop[main] = False
    rgba[drop[labels]] = 0


def freeze_dumbbell(frames, hold):
    """The thinking clip's floor dumbbell is static but its digits boil. Paste
    the median of the hold frames over it in every frame, except where the
    frame really differs (the reaching glove and arm)."""
    x0, y0, x1, y1 = DUMBBELL_BOX
    still = np.median(np.stack([frames[i][y0:y1, x0:x1] for i in hold]),
                      axis=0).astype(np.uint8)
    out = {}
    for i, frame in frames.items():
        patch = frame[y0:y1, x0:x1]
        diff = np.abs(patch.astype(np.int16) - still).max(axis=2)
        live = dilate(box_blur(diff, 3) > 34, 5)
        frame = frame.copy()
        frame[y0:y1, x0:x1] = np.where(live[..., None], patch, still)
        out[i] = frame
    return out


def blink(rgb, eye_scale):
    """Draw a blink on the mint screen: each eye (the two biggest solid dark
    blobs on the screen) is squashed to `eye_scale` of its height."""
    a = rgb.astype(np.int16)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    mint = mint_like(r, g, b)
    ys, xs = np.nonzero(mint)
    sx0, sx1, sy0, sy1 = xs.min(), xs.max(), ys.min(), ys.max()
    dark = np.zeros(mint.shape, bool)
    dark[sy0:sy1, sx0:sx1] = (r + g + b < 200)[sy0:sy1, sx0:sx1]
    dark &= erode(dilate(mint, 30), 12)       # on the screen, not the bezel
    labels, area, border = label(dark)
    eyes = []
    for k in range(1, len(area)):
        if area[k] < 300:
            continue
        ys, xs = np.nonzero(labels == k)
        bw, bh = xs.max() - xs.min() + 1, ys.max() - ys.min() + 1
        if area[k] / (bw * bh) > 0.55 and bh > 1.1 * bw:
            eyes.append((area[k], k, xs.min(), ys.min(), xs.max() + 1, ys.max() + 1))
    eyes = sorted(eyes, reverse=True)[:2]
    if len(eyes) != 2:
        raise SystemExit("blink: could not find the two eyes")
    out = rgb.copy()
    for _, k, x0, y0, x1, y1 in eyes:
        pad = 6
        x0, y0, x1, y1 = x0 - pad, y0 - pad, x1 + pad, y1 + pad
        # the eye alone (blob + soft edge + its highlight), not a brow nearby
        eye = erode(dilate(labels == k, 8), 5)[y0:y1, x0:x1]
        patch = rgb[y0:y1, x0:x1].copy()
        fill = np.median(patch[~eye & mint[y0:y1, x0:x1]], axis=0).astype(np.uint8)
        patch[~eye] = fill
        if eye_scale < 0.3:                   # closed: no highlight in the eye
            lum = patch.astype(np.int16).sum(axis=2)
            patch[erode(eye, 5) & (lum >= 200)] = np.median(patch[lum < 120], axis=0)
        h, w = patch.shape[:2]
        nh = max(3, int(round(h * eye_scale)))
        small = np.asarray(Image.fromarray(patch).resize((w, nh), Image.LANCZOS))
        top = int(round(h * 0.62 - nh / 2))   # the lid comes down: sit low
        top = min(max(top, 0), h - nh)
        new = out[y0:y1, x0:x1]
        new[eye] = fill                       # erase the open eye
        new[top:top + nh] = np.where(
            (np.abs(small.astype(np.int16) - fill).sum(axis=2) > 24)[..., None],
            small, new[top:top + nh])
    return out


def video_size(path):
    probe = subprocess.run(
        [FFPROBE, "-v", "error", "-select_streams", "v:0", "-show_entries",
         "stream=width,height", "-of", "csv=p=0", path],
        capture_output=True, text=True, check=True).stdout.strip().split(",")
    return int(probe[0]), int(probe[1])


def read_video_frames(path, wanted=None):
    """Decode the video stream once with ffmpeg (audio is ignored: -an);
    return {frame_index: HxWx3 uint8}. wanted=None keeps every frame."""
    w, h = video_size(path)
    proc = subprocess.Popen(
        [FFMPEG, "-v", "error", "-i", path, "-an", "-f", "rawvideo",
         "-pix_fmt", "rgb24", "-"], stdout=subprocess.PIPE)
    frames, index, size = {}, 0, w * h * 3
    wanted = None if wanted is None else set(wanted)
    while True:
        buf = proc.stdout.read(size)
        if len(buf) < size:
            break
        if wanted is None or index in wanted:
            frames[index] = np.frombuffer(buf, np.uint8).reshape(h, w, 3)
        index += 1
    proc.wait()
    missing = (wanted or set()) - set(frames)
    if missing:
        raise SystemExit(f"{path} has no frame(s) {sorted(missing)}")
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
    # Lanczos overshoot leaves faint alpha a pixel or two outside the edge;
    # the palette's lowest alpha step would turn it into visible specks. A
    # pixel whose own footprint in the source is empty stays empty.
    foot = np.asarray(Image.fromarray(rgba[..., 3].astype(np.float32))
                      .resize(size, Image.BOX))
    out[(out[..., 3] <= 2) | (foot <= 0)] = 0
    return out


def seal(rgba):
    """Last pass on a canvas frame, in place: the inside of the character has
    to be opaque. An enclosed spot of at most 12 px that is no more than
    half transparent anywhere is a blend left by the resize, not a real gap
    (those reach alpha 0), and is made opaque; detached specks of at most
    3 faint pixels are cleared."""
    al = rgba[..., 3]
    labels, area, border = label(al < 250)
    count = len(area)
    low = np.full(count, 255, np.int64)
    np.minimum.at(low, labels.ravel(), al.ravel())
    fill = ~border & (area <= 12) & (low >= 128)
    fill[0] = False
    al[fill[labels]] = 255
    labels, area, _ = label(al > 0)
    count = len(area)
    high = np.zeros(count, np.int64)
    np.maximum.at(high, labels.ravel(), al.ravel())
    speck = (area <= 3) & (high < 128)
    speck[0] = False
    rgba[speck[labels]] = 0
    return rgba


def to_palette(rgba, semi_colours=12, alpha_levels=5):
    """256-entry palette PNG image with per-entry alpha (tRNS).

    Pillow's only alpha-aware quantizer (FASTOCTREE) visibly bands soft
    shading, so the palette is built by hand instead:
      entry 0            fully transparent
      next 195 entries   median-cut colours of the fully opaque pixels
      last 60 entries    12 median-cut colours of the soft edge pixels, each at
                         5 alpha levels (with fewer colours the light edges of
                         gloves and soles share one entry with the teal trim
                         and pick up a tint), refined with k-means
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
        pix = rgba[semi][:, :3].astype(np.float32)
        pal, idx = median_cut(rgba[semi][:, :3], semi_colours)
        # Median-cut boxes can hold dark outline edges and light edges at
        # once and average to mid grey, which shows as pale specks round the
        # outline on a dark desktop. A few k-means rounds pull them apart.
        pal = pal.astype(np.float32)
        for _ in range(6):
            idx = ((pix[:, None] - pal[None]) ** 2).sum(axis=2).argmin(axis=1)
            for c in range(len(pal)):
                if (idx == c).any():
                    pal[c] = pix[idx == c].mean(axis=0)
        idx = ((pix[:, None] - pal[None]) ** 2).sum(axis=2).argmin(axis=1)
        pal = pal.round().astype(np.uint8)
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


# ---------------------------------------------------------------- one clip --
class Clip:
    """Decodes, keys and registers the wanted frames of one source clip."""

    def __init__(self, cfg, path, wanted, edit=None):
        self.cfg, self.path = cfg, path
        ground, anchor = cfg["ground"], cfg["anchor"]
        raw = read_video_frames(path, None if wanted is None else
                                set(wanted) | ({anchor} - {None}))
        first = raw[min(raw)]
        bg = measure_background(first)
        kind = cfg["kind"]
        if kind == "auto":
            kind = "green" if bg[1] - max(bg[0], bg[2]) > 60 else "dark"
        if edit:
            raw = edit(raw)
        if cfg.get("whiten"):
            raw = {i: whiten(f) for i, f in raw.items()}
        if kind == "green":
            dust = cfg.get("dust", {})
            keyed = {i: key_green(f, bg,
                                  ground - cfg["dust_rows"] if i in dust else None,
                                  dust.get(i, 1.0))
                     for i, f in raw.items()}
        else:
            keyed = {i: key_dark(f, bg, ground, cfg.get("prop_box"))
                     for i, f in raw.items()}
        if cfg.get("prop_area"):              # static prop lying on the floor
            for f in keyed.values():
                remove_prop(f, *cfg["prop_area"])
        self.keyed = keyed

        # Registration from the anchor (standing) frame.
        if anchor is None:
            anchor = min(keyed)
        al = keyed[anchor][..., 3] > 128
        al[:, :cfg["anchor_xmin"]] = False
        rows = np.nonzero(al.any(axis=1))[0]
        if ground is None:
            ground = int(rows.max())
        top = int(rows.min())
        feet = np.nonzero(al[ground - 6:ground + 1].any(axis=0))[0]
        self.ground = ground
        self.height = ground - top + 1
        self.feet_x = (feet.min() + feet.max() + 1) / 2.0
        self.scale = BODY_H / self.height
        self.side, self.left, self.top = self.crop(1.0)
        print(f"{os.path.basename(path)}: {kind} key, background "
              f"{bg.astype(int).tolist()}, anchor frame {anchor}: body "
              f"{self.height} px, sole row {ground}, feet centre x "
              f"{self.feet_x:.1f} -> scale {self.scale:.4f}, crop {self.side} px "
              f"square at ({self.left},{self.top})")
        self._placed = {}

    def crop(self, zoom):
        """Source square (side, left, top) that lands on the canvas with the
        standing body BODY_H tall, the soles on BASELINE and the feet centre
        on FEET_X; `zoom` enlarges about that ground point."""
        scale = self.scale * zoom
        return (int(round(CANVAS / scale)),
                int(round(self.feet_x - FEET_X / scale)),
                int(round(self.ground + 1 - BASELINE / scale)))

    def frame(self, i):
        """Frame i on the shared canvas (uint8 CANVAS x CANVAS x 4)."""
        if i not in self._placed:
            rgba = self.keyed[i]
            h, w = rgba.shape[:2]
            side, left, top = self.crop(self.cfg.get("zoom", {}).get(i, 1.0))
            canvas = np.zeros((side, side, 4), np.uint8)
            sx0, sy0 = max(left, 0), max(top, 0)
            sx1, sy1 = min(left + side, w), min(top + side, h)
            canvas[sy0 - top:sy1 - top, sx0 - left:sx1 - left] = rgba[sy0:sy1, sx0:sx1]
            self._placed[i] = seal(resize_rgba(canvas, (CANVAS, CANVAS)))
        return self._placed[i]


def active_frames(path):
    """For a clip without a hand-picked frame list: every second frame from the
    first to the last frame that moves (motionless lead-in and tail cut)."""
    raw = read_video_frames(path)
    idx = sorted(raw)
    small = [np.asarray(Image.fromarray(raw[i]).convert("L").resize((160, 90)),
                        np.float32) for i in idx]
    motion = np.array([0.0] + [np.abs(a - b).mean()
                               for a, b in zip(small[1:], small[:-1])])
    moving = np.nonzero(motion > max(0.6, 0.25 * motion.max()))[0]
    if len(moving) == 0:
        return idx[::2]
    start, end = max(moving[0] - 2, 0), min(moving[-1] + 2, len(idx) - 1)
    return idx[start:end + 1:2]


def write_sequence(out_dir, name, frames):
    folder = os.path.join(out_dir, name)
    os.makedirs(folder)
    for n, frame in enumerate(frames):
        save_png(frame, os.path.join(folder, f"{n:03d}.png"))
    edge = max(int((f[..., 3][[0, -1], :] > 0).sum() +
                   (f[..., 3][:, [0, -1]] > 0).sum()) for f in frames)
    if edge:
        print(f"WARNING: {name} touches the canvas edge ({edge} px)")
    return len(frames)


# --------------------------------------------------------------------- main --
def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--src", default=SRC_DIR)
    ap.add_argument("--out", default=OUT_DIR)
    ap.add_argument("--curl-from", choices=["idle", "thinking"], default="idle",
                    help="clip the curl loop is cut from (default idle)")
    args = ap.parse_args()
    src, out_dir = args.src, args.out

    think = args.curl_from == "thinking"
    for cfg in (IDLE, COMPLETE) + ((THINK,) if think else ()):
        if not os.path.exists(os.path.join(src, cfg["file"])):
            raise SystemExit(f"missing source clip: {os.path.join(src, cfg['file'])}")

    for tool in (FFMPEG, FFPROBE):
        if not os.path.isfile(tool):
            raise SystemExit(f"missing {os.path.basename(tool)}: install ffmpeg first")
    if (os.path.isdir(out_dir) and os.listdir(out_dir)
            and not os.path.isfile(os.path.join(out_dir, "manifest.json"))):
        raise SystemExit(f"{out_dir} is not a mascot folder (no manifest.json); "
                         "refusing to empty it")
    shutil.rmtree(out_dir, ignore_errors=True)
    os.makedirs(out_dir)
    animations = {}

    # idle: ping-pong breathing, one drawn blink
    idle = Clip(IDLE, os.path.join(src, IDLE["file"]),
                set(_IDLE_CYCLE) | (set() if think else set(CURL_FRAMES)))
    blink_clip = Clip.__new__(Clip)
    blink_clip.__dict__.update(idle.__dict__)
    blink_clip._placed = {}
    raw = read_video_frames(idle.path, [_IDLE_CYCLE[p] for p in BLINK])
    bg = measure_background(next(iter(raw.values())))
    blink_clip.keyed = {p: key_green(blink(raw[_IDLE_CYCLE[p]], s), bg)
                        for p, s in BLINK.items()}
    frames = []
    for cycle in range(IDLE_CYCLES):
        for pos, i in enumerate(_IDLE_CYCLE):
            if cycle == BLINK_CYCLE and pos in BLINK:
                frames.append(blink_clip.frame(pos))
            else:
                frames.append(idle.frame(i))
    animations["idle"] = {"frames": write_sequence(out_dir, "idle", frames),
                          "loop": True}
    save_png(idle.frame(IDLE["anchor"]), os.path.join(out_dir, "rest.png"))

    # curl: the one-arm curl of idle.mp4 (or thinking.mp4's lean-and-tap)
    if think:
        curl = Clip(THINK, os.path.join(src, THINK["file"]),
                    set(THINK_FRAMES) | set(THINK_HOLD),
                    edit=lambda raw: freeze_dumbbell(raw, THINK_HOLD))
        frames = [curl.frame(i) for i in THINK_FRAMES]
    else:
        frames = [idle.frame(i) for i in CURL_FRAMES]
    animations["curl"] = {"frames": write_sequence(out_dir, "curl", frames),
                          "loop": True}

    # complete: victory hop, one-shot, ends on the grounded fist pump
    done = Clip(COMPLETE, os.path.join(src, COMPLETE["file"]),
                set(COMPLETE_FRAMES) | {HURRAY_FRAME})
    animations["complete"] = {
        "frames": write_sequence(out_dir, "complete",
                                 [done.frame(i) for i in COMPLETE_FRAMES]),
        "loop": False}
    save_png(done.frame(HURRAY_FRAME), os.path.join(out_dir, "hurray.png"))
    save_png(done.frame(COMPLETE_FRAMES[-1]), os.path.join(out_dir, "complete.png"))

    # correct: optional thumbs-up clip
    correct_path = os.path.join(src, CORRECT["file"])
    if os.path.exists(correct_path):
        wanted = CORRECT_FRAMES or active_frames(correct_path)
        correct = Clip(CORRECT, correct_path, wanted)
        animations["correct"] = {
            "frames": write_sequence(out_dir, "correct",
                                     [correct.frame(i) for i in wanted]),
            "loop": False}
    else:
        print(f"no {CORRECT['file']} in {src}: skipping the 'correct' "
              "animation (the app falls back to hurray.png)")

    manifest = {
        "fps": FPS,
        "canvas": [CANVAS, CANVAS],
        "animations": animations,
        "stills": {"rest": "rest.png", "hurray": "hurray.png",
                   "complete": "complete.png"},
    }
    with open(os.path.join(out_dir, "manifest.json"), "w") as f:
        json.dump(manifest, f)
        f.write("\n")

    total = sum(os.path.getsize(os.path.join(d, n))
                for d, _, names in os.walk(out_dir) for n in names)
    print(", ".join(f"{k} {v['frames']} frames" for k, v in animations.items())
          + f"; {total / 1e6:.2f} MB in {out_dir}")


if __name__ == "__main__":
    main()
