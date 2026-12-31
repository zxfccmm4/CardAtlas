#!/usr/bin/env python3
"""Generate WebP variants (w640, w1024, w1536), rendered PNGs for SVGs,
and per-asset metadata (dimensions + dominant color hex) for Cardentify.

Inputs : <source>/images/* and <source>/data/cards.json
Outputs: <out>/webp/{w640,w1024,w1536}/<asset_id>.webp
         <out>/webp/png/<asset_id>.png (for .svg assets only)
         <out>/assets-meta.json
"""

from __future__ import annotations

import argparse
import concurrent.futures
import json
import os
import subprocess
import tempfile
import urllib.parse
from pathlib import Path

from PIL import Image

CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
VARIANTS = [("w640", 640, 82), ("w1024", 1024, 82), ("w1536", 1536, 85)]


def render_svg_to_png(svg_path: Path, png_path: Path, width: int = 1536, height: int = 969) -> None:
    png_path.parent.mkdir(parents=True, exist_ok=True)
    svg_url = "file://" + urllib.parse.quote(str(svg_path.resolve()))
    html = (
        "<!doctype html><html><head><meta charset='utf-8'>"
        "<style>html,body{margin:0;padding:0;background:transparent;overflow:hidden;}"
        f"img{{width:{width}px;height:{height}px;display:block;object-fit:contain;}}</style>"
        f"</head><body><img src='{svg_url}'></body></html>"
    )
    with tempfile.NamedTemporaryFile("w", suffix=".html", delete=False, encoding="utf-8") as tf:
        tf.write(html)
        html_path = Path(tf.name)
    try:
        # Use a temporary user-data-dir so parallel Chrome runs never collide on locks.
        with tempfile.TemporaryDirectory() as profile_dir:
            cmd = [
                CHROME,
                "--headless=new",
                "--disable-gpu",
                "--hide-scrollbars",
                "--no-sandbox",
                f"--user-data-dir={profile_dir}",
                "--default-background-color=00000000",
                f"--window-size={width},{height}",
                "--force-device-scale-factor=1",
                f"--screenshot={png_path}",
                "file://" + urllib.parse.quote(str(html_path.resolve())),
            ]
            res = subprocess.run(cmd, capture_output=True, text=True, timeout=45)
            if res.returncode != 0 or not png_path.exists() or png_path.stat().st_size == 0:
                raise RuntimeError(f"Chrome failed for {svg_path.name}: rc={res.returncode} {res.stderr[:200]}")
    finally:
        html_path.unlink(missing_ok=True)


def dominant_color_hex(img: Image.Image) -> str:
    """Weighted average of opaque pixels, preferring moderately saturated hues when present."""
    rgba = img.convert("RGBA")
    thumb = rgba.resize((48, 30), Image.Resampling.BILINEAR)
    pixels = list(thumb.getdata())
    opaque = [(r, g, b) for (r, g, b, a) in pixels if a >= 200]
    if not opaque:
        return "#808080"

    # Prefer non-extreme pixels (avoid white/black padding dominating ambient tint).
    mid = []
    for r, g, b in opaque:
        hi, lo = max(r, g, b), min(r, g, b)
        sat = (hi - lo) / hi if hi > 0 else 0
        if sat >= 0.12 and 24 <= hi <= 245:
            mid.append((r, g, b))
    sample = mid if len(mid) >= len(opaque) * 0.12 else opaque
    r = round(sum(p[0] for p in sample) / len(sample))
    g = round(sum(p[1] for p in sample) / len(sample))
    b = round(sum(p[2] for p in sample) / len(sample))
    return f"#{r:02X}{g:02X}{b:02X}"


def process_one(args: tuple[str, Path, Path, bool]) -> tuple[str, dict]:
    filename, src_path, out_dir, skip_existing = args
    stem, ext = os.path.splitext(filename)
    ext = ext.lower().lstrip(".")
    is_svg = ext == "svg"
    webp_root = out_dir / "webp"

    if is_svg:
        png_path = webp_root / "png" / f"{stem}.png"
        if not (skip_existing and png_path.exists() and png_path.stat().st_size > 0):
            render_svg_to_png(src_path, png_path, 1536, 969)
        open_path = png_path
    else:
        open_path = src_path

    with Image.open(open_path) as raw:
        w, h = raw.size
        has_alpha = raw.mode in ("RGBA", "LA") or (raw.mode == "P" and "transparency" in raw.info)
        img = raw.convert("RGBA" if has_alpha else "RGB")
        dc = dominant_color_hex(img)

        for subdir, target_w, quality in VARIANTS:
            dest = webp_root / subdir / f"{stem}.webp"
            dest.parent.mkdir(parents=True, exist_ok=True)
            if skip_existing and dest.exists() and dest.stat().st_size > 0:
                continue
            if w > target_w:
                new_h = max(1, round(h * target_w / w))
                resized = img.resize((target_w, new_h), Image.Resampling.LANCZOS)
            else:
                resized = img
            tmp = dest.with_suffix(".webp.tmp")
            resized.save(tmp, format="WEBP", quality=quality, method=4)
            os.replace(tmp, dest)

    meta = {
        "file": f"images/{filename}",
        "ext": ext,
        "w": w,
        "h": h,
        "dc": dc,
        "origBytes": src_path.stat().st_size,
    }
    if is_svg:
        meta["svgPng"] = f"webp/png/{stem}.png"
    return stem, meta


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", default="/Users/steve/Downloads/免费区/site_mirror")
    parser.add_argument("--out", default=str(Path(__file__).resolve().parent.parent / "data" / "cardentify"))
    parser.add_argument("--workers", type=int, default=max(2, min(8, (os.cpu_count() or 4))))
    parser.add_argument("--skip-existing", action="store_true")
    args = parser.parse_args()

    src_root = Path(args.source)
    out_dir = Path(args.out)
    images_dir = src_root / "images"
    out_dir.mkdir(parents=True, exist_ok=True)

    files = sorted(f for f in os.listdir(images_dir) if (images_dir / f).is_file() and not f.startswith("."))
    print(f"Processing {len(files)} unique Cardentify assets with {args.workers} workers...")

    svgs = [f for f in files if f.lower().endswith(".svg")]
    rasters = [f for f in files if not f.lower().endswith(".svg")]

    results: dict[str, dict] = {}
    errors: list[tuple[str, str]] = []

    # Render SVGs with lower concurrency to avoid spiking Chrome instances.
    svg_workers = min(4, args.workers)
    if svgs:
        print(f"Rendering {len(svgs)} SVGs via headless Chrome (workers={svg_workers})...", flush=True)
        with concurrent.futures.ThreadPoolExecutor(max_workers=svg_workers) as ex:
            futs = {ex.submit(process_one, (f, images_dir / f, out_dir, args.skip_existing)): f for f in svgs}
            for fut in concurrent.futures.as_completed(futs):
                fname = futs[fut]
                try:
                    stem, meta = fut.result()
                    results[stem] = meta
                except Exception as exc:
                    errors.append((fname, str(exc)))
                    print(f"  ERROR {fname}: {exc}", flush=True)
        print(f"SVGs done: {len(svgs) - len(errors)}/{len(svgs)}", flush=True)

    done = 0
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as ex:
        futs = {ex.submit(process_one, (f, images_dir / f, out_dir, args.skip_existing)): f for f in rasters}
        for fut in concurrent.futures.as_completed(futs):
            fname = futs[fut]
            done += 1
            try:
                stem, meta = fut.result()
                results[stem] = meta
            except Exception as exc:
                errors.append((fname, str(exc)))
                print(f"  ERROR {fname}: {exc}", flush=True)
            if done % 200 == 0 or done == len(rasters):
                print(f"Rasters: {done}/{len(rasters)} (errors={len(errors)})", flush=True)

    if errors:
        raise SystemExit(f"Failed with {len(errors)} errors: {errors[:5]}")

    ordered = {k: results[k] for k in sorted(results.keys(), key=lambda s: int(s) if s.isdigit() else s)}
    meta_path = out_dir / "assets-meta.json"
    meta_path.write_text(json.dumps(ordered, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    for sub in ["w640", "w1024", "w1536", "png"]:
        d = out_dir / "webp" / sub
        if d.exists():
            items = list(d.iterdir())
            mb = sum(p.stat().st_size for p in items) / (1024 * 1024)
            print(f"  webp/{sub}: {len(items)} files, {mb:.1f} MB")
    print(f"Wrote {meta_path} ({len(ordered)} assets)")


if __name__ == "__main__":
    main()
