#!/usr/bin/env python3
"""Sync hasil `flutter build web --release --base-href "/pos/"` ke folder `web/pos/`,
menjaga versi klasik di `web/pos-classic.html`, dan mengalihkan `web/pos.html` -> `/pos/`
tanpa menyentuh Customer Web, staff.html, office.html, bio.html, maupun download*.html.
"""
from __future__ import annotations

import json
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
BUILD_WEB = ROOT / "mobile" / "pos-flutter" / "build" / "web"
DEST_WEB = ROOT / "web"
DEST_POS = DEST_WEB / "pos"

REDIRECT_STUB_HTML = """<!DOCTYPE html>
<html lang="id">
<head>
  <meta charset="UTF-8">
  <meta http-equiv="refresh" content="0;url=/pos/">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>NutriFresh POS — Membuka Aplikasi...</title>
  <script>
    (function () {
      var target = '/pos/' + (window.location.search || '') + (window.location.hash || '');
      window.location.replace(target);
    })();
  </script>
</head>
<body style="margin:0;background:#0F766E;color:#fff;font-family:sans-serif;display:flex;align-items:center;justify-content:center;min-height:100vh;">
  <p>Membuka <a href="/pos/" style="color:#A3E635;">NutriFresh POS</a>...</p>
</body>
</html>
"""


def copy_file(src: Path, dst: Path) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, dst)


def replace_dir(src: Path, dst: Path) -> None:
    if dst.exists():
        shutil.rmtree(dst)
    shutil.copytree(src, dst)


def main() -> int:
    if not (BUILD_WEB / "index.html").is_file() or not (BUILD_WEB / "main.dart.js").is_file():
        print(f"[sync_pos_web] ERROR: build/web tidak lengkap di {BUILD_WEB}", file=sys.stderr)
        return 1

    # 1. Amankan POS HTML klasik ke web/pos-classic.html bila belum ada atau web/pos.html masih versi penuh (>50KB)
    pos_html = DEST_WEB / "pos.html"
    pos_classic = DEST_WEB / "pos-classic.html"
    if pos_html.is_file() and pos_html.stat().st_size > 50_000:
        copy_file(pos_html, pos_classic)
        print("  preserved classic HTML POS -> web/pos-classic.html")

    # 2. Sinkronkan bundle POS Flutter Web ke web/pos/
    DEST_POS.mkdir(parents=True, exist_ok=True)
    root_files = [
        "index.html",
        "flutter.js",
        "flutter_bootstrap.js",
        "main.dart.js",
        "version.json",
    ]
    for name in root_files:
        src = BUILD_WEB / name
        if src.is_file():
            copy_file(src, DEST_POS / name)
            print(f"  synced web/pos/{name}")

    ck_src = BUILD_WEB / "canvaskit"
    if ck_src.is_dir():
        replace_dir(ck_src, DEST_POS / "canvaskit")
        print("  synced web/pos/canvaskit/")

    assets_src = BUILD_WEB / "assets"
    if assets_src.is_dir():
        replace_dir(assets_src, DEST_POS / "assets")
        print("  synced web/pos/assets/")

    # 3. Hapus web/pos.html agar Cloudflare Pages tidak 308-redirect /pos/ -> /pos (alihan /pos.html ada di web/_redirects)
    if pos_html.is_file():
        pos_html.unlink()
        print("  removed web/pos.html (served cleanly by web/pos/index.html + web/_redirects)")

    # 4. Arahkan manifest-pos.json ke /pos/
    manifest_pos = DEST_WEB / "manifest-pos.json"
    if manifest_pos.is_file():
        try:
            m = json.loads(manifest_pos.read_text(encoding="utf-8"))
            m["id"] = "/pos/"
            m["start_url"] = "/pos/"
            m["theme_color"] = "#0F766E"
            manifest_pos.write_text(json.dumps(m, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
            print("  updated web/manifest-pos.json -> /pos/")
        except Exception as err:
            print(f"  [warn] manifest-pos.json tidak diubah: {err}")

    # 5. Pastikan file web penting lain tetap utuh
    must_exist = [
        "index.html",
        "pos/index.html",
        "pos-classic.html",
        "bio.html",
        "staff.html",
        "office/index.html",
        "office-classic.html",
        "download.html",
        "_headers",
    ]
    missing = [f for f in must_exist if not (DEST_WEB / f).is_file()]
    if missing:
        print(f"[sync_pos_web] ERROR: file web penting hilang: {missing}", file=sys.stderr)
        return 1

    print("[sync_pos_web] OK: POS Flutter Web tersinkron penuh ke web/pos/ (klasik aman di /pos-classic).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
