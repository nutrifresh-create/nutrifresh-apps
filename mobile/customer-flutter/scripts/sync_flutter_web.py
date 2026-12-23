#!/usr/bin/env python3
"""Sync hasil `flutter build web --release` ke folder `web/` tanpa menyentuh
pos.html, staff.html, office.html, bio.html, download*.html, vendor/, maupun assets/catalog/.
"""
from __future__ import annotations

import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
BUILD_WEB = ROOT / "mobile" / "customer-flutter" / "build" / "web"
DEST_WEB = ROOT / "web"


def copy_file(src: Path, dst: Path) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, dst)


def replace_dir(src: Path, dst: Path) -> None:
    if dst.exists():
        shutil.rmtree(dst)
    shutil.copytree(src, dst)


def main() -> int:
    if not (BUILD_WEB / "index.html").is_file() or not (BUILD_WEB / "main.dart.js").is_file():
        print(f"[sync_flutter_web] ERROR: build/web tidak lengkap di {BUILD_WEB}", file=sys.stderr)
        return 1

    # 1. File root Flutter Web (selalu timpa versi terbaru)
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
            copy_file(src, DEST_WEB / name)
            print(f"  synced web/{name}")

    # 2. CanvasKit runtime (jika di-bundle lokal)
    ck_src = BUILD_WEB / "canvaskit"
    if ck_src.is_dir():
        replace_dir(ck_src, DEST_WEB / "canvaskit")
        print("  synced web/canvaskit/")

    # 3. Aset internal Flutter Web (JANGAN sentuh web/assets/catalog, bio-bg.jpg, alan-fruits-3d.png!)
    assets_src = BUILD_WEB / "assets"
    assets_dst = DEST_WEB / "assets"
    assets_dst.mkdir(parents=True, exist_ok=True)
    if assets_src.is_dir():
        for item in assets_src.iterdir():
            if item.name in {"catalog", "bio-bg.jpg", "alan-fruits-3d.png"}:
                continue
            target = assets_dst / item.name
            if item.is_dir():
                replace_dir(item, target)
                print(f"  synced web/assets/{item.name}/")
            else:
                copy_file(item, target)
                print(f"  synced web/assets/{item.name}")

    # 4. Pastikan semua halaman web lain tetap utuh 100%
    must_exist = [
        "bio.html",
        "pos/index.html",
        "pos-classic.html",
        "staff.html",
        "office/index.html",
        "office-classic.html",
        "download.html",
        "nf-map-frame.html",
        "manifest.json",
        "sw.js",
        "_headers",
    ]
    missing = [f for f in must_exist if not (DEST_WEB / f).is_file()]
    if missing:
        print(f"[sync_flutter_web] ERROR: file web penting hilang: {missing}", file=sys.stderr)
        return 1

    print("[sync_flutter_web] OK: Flutter Web tersinkron penuh ke web/ (semua halaman lain utuh).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
