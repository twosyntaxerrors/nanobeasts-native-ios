#!/usr/bin/env python3
"""Upload Design Assets/R2 Delivery/home-v3 to the nanobeasts-assets bucket and
verify every public URL (https://assets.nanobeasts.app/<key>) serves the same
number of bytes. Needs `wrangler login` first. Files already live with the
right size are skipped, so a re-run only sends what's missing or changed.

usage: upload_home_v3_r2.py [--jobs N] [--verify-only]
"""
import argparse
import json
import subprocess
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "Design Assets/R2 Delivery/home-v3"
BUCKET = "nanobeasts-assets"
PUBLIC = "https://assets.nanobeasts.app/"
TYPES = {".webp": "image/webp", ".mp4": "video/mp4", ".jpg": "image/jpeg"}
WRANGLER = str(Path.home() / ".npm-global/bin/wrangler")


def live_size(key):
    req = urllib.request.Request(PUBLIC + key, method="HEAD", headers={"User-Agent": "nanobeasts-asset-check"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return int(r.headers.get("Content-Length", -1)), r.headers.get("Content-Type")
    except Exception:
        return None, None


def upload(entry, verify_only):
    key, path = entry["key"], OUT / entry["file"]
    size, _ = live_size(key)
    if size == entry["bytes"]:
        return key, "live"
    if verify_only:
        return key, f"missing (live {size})"
    cmd = [WRANGLER, "r2", "object", "put", f"{BUCKET}/{key}", "--file", str(path), "--remote",
           "--content-type", TYPES[path.suffix], "--cache-control", "public, max-age=31536000, immutable"]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        return key, "upload failed: " + (res.stderr or res.stdout).strip().splitlines()[-1]
    size, ctype = live_size(key)
    return key, "uploaded" if size == entry["bytes"] else f"uploaded, but live size {size}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--jobs", type=int, default=6)
    ap.add_argument("--verify-only", action="store_true")
    args = ap.parse_args()
    files = json.loads((OUT / "upload-manifest.json").read_text())
    results = {}
    with ThreadPoolExecutor(args.jobs) as pool:
        for i, (key, status) in enumerate(pool.map(lambda e: upload(e, args.verify_only), files), 1):
            results[key] = status
            print(f"[{i}/{len(files)}] {status} {key}", flush=True)
    bad = {k: v for k, v in results.items() if v not in ("live", "uploaded")}
    (OUT / "r2-public-verification.json").write_text(json.dumps(
        {"files": len(files), "ok": len(files) - len(bad), "problems": bad}, indent=1) + "\n")
    print(f"{len(files) - len(bad)}/{len(files)} verified on {PUBLIC}")
    if bad:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
