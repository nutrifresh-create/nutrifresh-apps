#!/usr/bin/env python3
"""Sync hasil `flutter build web --release --base-href "/office/"` ke folder `web/office/`,
menjaga versi HTML klasik di `web/office-classic.html`, dan mengarahkan `web/manifest-office.json` -> `/office/`.
"""
from __future__ import annotations

import json
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
BUILD_WEB = ROOT / "mobile" / "office-flutter" / "build" / "web"
DEST_WEB = ROOT / "web"
DEST_OFFICE = DEST_WEB / "office"


def copy_file(src: Path, dst: Path) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, dst)


def replace_dir(src: Path, dst: Path) -> None:
    if dst.exists():
        shutil.rmtree(dst)
    shutil.copytree(src, dst)


def main() -> int:
    if not (BUILD_WEB / "index.html").is_file() or not (BUILD_WEB / "main.dart.js").is_file():
        print(f"[sync_office_web] ERROR: build/web tidak lengkap di {BUILD_WEB}", file=sys.stderr)
        return 1

    office_html = DEST_WEB / "office.html"
    office_classic = DEST_WEB / "office-classic.html"
    if office_html.is_file() and office_html.stat().st_size > 50_000:
        copy_file(office_html, office_classic)
        print("  preserved classic HTML Office -> web/office-classic.html")

    DEST_OFFICE.mkdir(parents=True, exist_ok=True)
    for name in ("index.html", "flutter.js", "flutter_bootstrap.js", "main.dart.js", "version.json"):
        src = BUILD_WEB / name
        if src.is_file():
            copy_file(src, DEST_OFFICE / name)
            print(f"  synced web/office/{name}")

    for folder in ("canvaskit", "assets"):
        src = BUILD_WEB / folder
        if src.is_dir():
            replace_dir(src, DEST_OFFICE / folder)
            print(f"  synced web/office/{folder}/")

    if office_html.is_file():
        office_html.unlink()
        print("  removed web/office.html (served cleanly by web/office/index.html + web/_redirects)")

    manifest_off = DEST_WEB / "manifest-office.json"
    if manifest_off.is_file():
        try:
            m = json.loads(manifest_off.read_text(encoding="utf-8"))
            m["id"] = "/office/"
            m["start_url"] = "/office/"
            manifest_off.write_text(json.dumps(m, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
            print("  updated web/manifest-office.json -> /office/")
        except Exception as err:
            print(f"  [warn] manifest-office.json skipped: {err}")

    print("[sync_office_web] OK: Office Flutter Web tersinkron penuh ke web/office/ (klasik aman di /office-classic).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
