#!/usr/bin/env python3
"""Compress the Gemini-finished Home animations for R2 and write the app manifest.

Sources (Design Assets/UI Review/Idle Animations):
  Backgrounds/roster-manifest.json   100 creature idles + Home placement
  Eggs/eggs-manifest.json            egg idles + placement
  Transitions/<name>/<name>.webp     hatch and evolution clips
  Backgrounds/preview.html           habitat spec (colours, dim, ground line)

Output: Design Assets/R2 Delivery/home-v3/{idle,egg,transition,bg}/ plus
home-v3-manifest.json (also copied into the app's Resources). R2 keys live
under images/home-v3/.

Creature, egg and transition clips stay animated WebP (they need alpha):
lossy colour at quality 82 (method 4) with full-quality alpha, full resolution, original
frame timing. Habitat backgrounds are opaque and full screen, so they become
HEVC MP4 loops (hardware decoded) plus a JPEG poster shown until the video
starts. Re-running skips outputs that already exist.

usage: prepare_home_v3_delivery.py [--only idle|egg|transition|bg] [--jobs N]
"""
import argparse
import hashlib
import json
import os
import colorsys
import re
import subprocess
import sys
from multiprocessing import Pool
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "Design Assets/UI Review/Idle Animations"
OUT = ROOT / "Design Assets/R2 Delivery/home-v3"
PREFIX = "images/home-v3/"
APP_MANIFEST = ROOT / "Nanobeasts/Resources/home-v3-manifest.json"
QUALITY = 82
VIDEO_CRF = 22


def norm(name):
    return re.sub(r"[^a-z]", "", name.lower())


def repo_path(p):
    return ROOT / p.split("?")[0].lstrip("/")


def habitat_spec():
    html = (SRC / "Backgrounds/preview.html").read_text()
    script = re.search(r"<script>(.*?)</script>", html, re.S).group(1)
    head = script[: script.find("function renderHomeTemplate")]
    js = head + "\nconsole.log(JSON.stringify({HABITATS, HERO_OVERRIDES, BASE_COLORS}));"
    out = subprocess.run(["node", "-e", js], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


def hex_rgb(h):
    h = h.lstrip("#")
    return [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]


def rgb_hex(rgb):
    return "#" + "".join(f"{round(min(1, max(0, v)) * 255):02x}" for v in rgb)


def palette(hab, base):
    """The mockup's UI colours, re-hued toward the habitat accent when recolor is on."""
    if not hab.get("recolor"):
        return dict(base)
    target = colorsys.rgb_to_hls(*hex_rgb(hab.get("accent") or "#c5f152"))[0] * 360
    out = {}
    for k, v in base.items():
        if k == "cream":
            out[k] = v
            continue
        h, l, s = colorsys.rgb_to_hls(*hex_rgb(v))
        out[k] = rgb_hex(colorsys.hls_to_rgb(((target + (h * 360 - 77) * 0.12 + 720) % 360) / 360, l, s))
    return out


def css_filter(hab):
    """brightness, contrast and saturate exactly as the mockup's CSS filter applies them."""
    dim = hab.get("dim", 1)
    sat = hab.get("saturate") or (0.6 + 0.4 * dim if dim < 1 else None)
    return dim, hab.get("contrast"), sat


def apply_filter(arr, flt):
    dim, contrast, sat = flt
    x = arr.astype(np.float32) / 255
    if dim != 1:
        x = x * dim
    if contrast:
        x = (x - 0.5) * contrast + 0.5
    if sat:
        s = sat
        m = np.array([[0.213 + 0.787 * s, 0.715 - 0.715 * s, 0.072 - 0.072 * s],
                      [0.213 - 0.213 * s, 0.715 + 0.285 * s, 0.072 - 0.072 * s],
                      [0.213 - 0.213 * s, 0.715 - 0.715 * s, 0.072 + 0.928 * s]], np.float32)
        x = np.clip(x, 0, 1) @ m.T
    return (np.clip(x, 0, 1) * 255 + 0.5).astype(np.uint8)


def encode_webp(job):
    src, dst = job
    if dst.exists() and dst.stat().st_mtime >= src.stat().st_mtime:
        return str(dst), "kept"
    im = Image.open(src)
    frames, durations = [], []
    for i in range(im.n_frames):
        im.seek(i)
        im.load()
        frames.append(im.convert("RGBA"))
        durations.append(im.info.get("duration") or 62)
    tmp = dst.with_suffix(".tmp.webp")
    frames[0].save(tmp, save_all=True, append_images=frames[1:], duration=durations, loop=0,
                   lossless=False, quality=QUALITY, alpha_quality=100, method=4, allow_mixed=True)
    tmp.replace(dst)
    return str(dst), "made"


def encode_background(job):
    src, mp4, poster, flt = job
    if mp4.exists() and poster.exists() and mp4.stat().st_mtime >= src.stat().st_mtime:
        return str(mp4), "kept"
    im = Image.open(src)
    w, h = im.size
    w2, h2 = w - w % 2, h - h % 2
    frames = []
    for i in range(im.n_frames):
        im.seek(i)
        im.load()
        frames.append(Image.fromarray(apply_filter(np.asarray(im.convert("RGB").crop((0, 0, w2, h2))), flt)))
    frames[0].save(poster, quality=88, optimize=True, progressive=True)
    tmp = mp4.with_suffix(".tmp.mp4")
    cmd = ["ffmpeg", "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24",
           "-s", f"{w2}x{h2}", "-r", "16", "-i", "-", "-c:v", "libx265", "-preset", "slow",
           "-crf", str(VIDEO_CRF), "-pix_fmt", "yuv420p", "-tag:v", "hvc1",
           "-x265-params", "log-level=error:keyint=80:min-keyint=80",
           "-movflags", "+faststart", "-an", str(tmp)]
    p = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    for f in frames:
        p.stdin.write(f.tobytes())
    p.stdin.close()
    if p.wait() != 0:
        raise RuntimeError(f"ffmpeg failed for {src}")
    tmp.replace(mp4)
    return str(mp4), "made"


def clip_info(path):
    im = Image.open(path)
    total = 0
    for i in range(im.n_frames):
        im.seek(i)
        im.load()
        total += im.info.get("duration") or 62
    return im.n_frames, round(total / 1000, 3), im.size[0]


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", choices=["idle", "egg", "transition", "bg"])
    ap.add_argument("--jobs", type=int, default=6)
    args = ap.parse_args()
    for sub in ("idle", "egg", "transition", "bg"):
        (OUT / sub).mkdir(parents=True, exist_ok=True)

    spec = habitat_spec()
    roster = json.loads((SRC / "Backgrounds/roster-manifest.json").read_text())
    eggs = json.loads((SRC / "Eggs/eggs-manifest.json").read_text())
    transitions = sorted((SRC / "Transitions").glob("*/*.webp"))
    transitions = [t for t in transitions if t.stem == t.parent.name]

    webp_jobs, bg_jobs = [], []
    if args.only in (None, "idle"):
        webp_jobs += [(repo_path(c["sprite"]), OUT / "idle" / f"{norm(c['name'])}-idle.webp") for c in roster]
    if args.only in (None, "egg"):
        webp_jobs += [(repo_path(e["sprite"]), OUT / "egg" / f"{norm(e['species'])}-egg-idle.webp") for e in eggs]
    if args.only in (None, "transition"):
        webp_jobs += [(t, OUT / "transition" / f"{t.stem}.webp") for t in transitions]
    if args.only in (None, "bg"):
        for slug, h in spec["HABITATS"].items():
            bg_jobs.append((repo_path(h["bg"]), OUT / "bg" / f"{slug}.mp4", OUT / "bg" / f"{slug}.jpg", css_filter(h)))

    missing = [str(j[0]) for j in webp_jobs + bg_jobs if not j[0].exists()]
    if missing:
        sys.exit("missing sources:\n" + "\n".join(missing))

    with Pool(args.jobs) as pool:
        for i, (dst, status) in enumerate(pool.imap_unordered(encode_webp, webp_jobs), 1):
            print(f"[{i}/{len(webp_jobs)}] {status} {Path(dst).name}", flush=True)
        for i, (dst, status) in enumerate(pool.imap_unordered(encode_background, bg_jobs), 1):
            print(f"[bg {i}/{len(bg_jobs)}] {status} {Path(dst).name}", flush=True)

    # Manifest (always rebuilt from everything on disk).
    overrides = spec["HERO_OVERRIDES"]
    files = []

    def record(path):
        rel = path.relative_to(OUT).as_posix()
        files.append({"key": PREFIX + rel, "file": rel, "bytes": path.stat().st_size, "sha256": digest(path)})
        return PREFIX + rel

    habitats = {}
    for slug, h in spec["HABITATS"].items():
        mp4, jpg = OUT / "bg" / f"{slug}.mp4", OUT / "bg" / f"{slug}.jpg"
        if not mp4.exists():
            continue
        ink = h.get("ink") or "#031a17"
        habitats[slug] = {
            "name": h["name"], "video": record(mp4), "poster": record(jpg),
            "ink": ink, "panelFill": rgb_hex([min(1, v + 0.012) for v in hex_rgb(ink)]),
            "ground": h["ground"], "tall": bool(h.get("tall")),
            "colors": palette(h, spec["BASE_COLORS"]),
        }

    creatures = {}
    for c in roster:
        f = OUT / "idle" / f"{norm(c['name'])}-idle.webp"
        if not f.exists():
            continue
        ov = overrides.get(c["name"], {})
        frames, seconds, px = clip_info(f)
        creatures[norm(c["name"])] = {
            "name": c["name"], "habitat": c["habitat"], "idle": record(f),
            "size": ov.get("size", c["size"]), "footFraction": ov.get("ff", c["ff"]),
            "centerX": c.get("cx", 0.5), "offsetY": c.get("offsetY", 0),
            "frames": frames, "seconds": seconds, "pixels": px,
        }

    egg_entries = {}
    for e in eggs:
        f = OUT / "egg" / f"{norm(e['species'])}-egg-idle.webp"
        if not f.exists():
            continue
        egg_entries[norm(e["species"])] = {
            "name": e["name"], "habitat": e["habitat"], "idle": record(f),
            "size": e["size"], "footFraction": e["ff"], "centerX": e.get("cx", 0.5),
        }

    staging = {c["slug"]: c for c in json.loads((SRC / "Transitions/transitions-manifest.json").read_text())}
    clips = {}
    for t in transitions:
        f = OUT / "transition" / f"{t.stem}.webp"
        if not f.exists():
            continue
        frames, seconds, px = clip_info(f)
        clips[t.stem] = {"clip": record(f), "frames": frames, "seconds": seconds}
        if t.stem in staging:
            clips[t.stem].update({k: staging[t.stem][k] for k in ("blastAt", "size", "ff")})

    manifest = {
        "version": 3, "baseURL": "https://assets.nanobeasts.app/",
        "habitats": habitats,
        "creatures": creatures, "eggs": egg_entries, "transitions": clips,
    }
    (OUT / "home-v3-manifest.json").write_text(json.dumps(manifest, indent=1) + "\n")
    (OUT / "upload-manifest.json").write_text(json.dumps(files, indent=1) + "\n")
    APP_MANIFEST.write_text(json.dumps(manifest, separators=(",", ":")) + "\n")
    total = sum(x["bytes"] for x in files)
    print(f"manifest: {len(habitats)} habitats, {len(creatures)} creatures, {len(egg_entries)} eggs, "
          f"{len(clips)} transitions, {len(files)} files, {total / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
