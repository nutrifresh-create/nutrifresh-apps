import os
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WEB_DIR = ROOT / "web"

SHARED_ASSETS = [
    "supabase-adapter.js",
    "pos-ops-suite.js",
    "native-bridge.js",
    "nutri-theme.css",
    "nf-motion.css",
    "nf-motion.js",
    "export-download.html",
    "logo.png",
    "icon.png",
    "iconP.png",
    "icon-pos.png",
    "icon-office.png",
    "icon-staff.png",
    "manifest.json",
    "manifest-pos.json",
    "manifest-staff.json",
    "manifest-office.json",
]

SHARED_DIRS = [
    "vendor",
    "assets",
]


def ensure_offline_vendor_ready():
    """In CI (GitHub Actions), auto-build official vendor bundle if stubs are still present."""
    sb_js = WEB_DIR / "vendor" / "supabase.min.js"
    builder = ROOT / "scripts" / "build_offline_vendor.mjs"
    needs_build = (not sb_js.exists()) or ("NF_VENDOR_STUB" in sb_js.read_text(encoding="utf-8", errors="ignore"))
    if needs_build and builder.exists() and shutil.which("node"):
        print("[bundle] Offline vendor stubs detected — running scripts/build_offline_vendor.mjs...")
        subprocess.run(["node", str(builder)], cwd=str(ROOT), check=True)


def build_bundle(entry_html: str, app_role: str, scheme: str, out_dir: Path):
    if out_dir.exists():
        shutil.rmtree(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    for fn in SHARED_ASSETS:
        src = WEB_DIR / fn
        if src.exists():
            shutil.copy2(src, out_dir / fn)

    for dn in SHARED_DIRS:
        src_dir = WEB_DIR / dn
        if src_dir.exists() and src_dir.is_dir():
            shutil.copytree(src_dir, out_dir / dn, dirs_exist_ok=True)

    html = (WEB_DIR / entry_html).read_text(encoding="utf-8")
    marker = f'<script>window.__NF_NATIVE_APP__="{app_role}";window.__NF_ANDROID_SCHEME__="{scheme}";</script>\n'
    if "<head>" in html:
        html = html.replace("<head>", "<head>\n    " + marker, 1)
    else:
        html = marker + html

    (out_dir / "index.html").write_text(html, encoding="utf-8")
    if entry_html != "index.html":
        (out_dir / entry_html).write_text(html, encoding="utf-8")

    print(f"[bundle] Built {out_dir.relative_to(ROOT)} from web/{entry_html} (role={app_role}, scheme={scheme}, vendor+assets included)")


if __name__ == "__main__":
    ensure_offline_vendor_ready()
    build_bundle("pos.html", "pos", "id.my.nutrifresh.pos", ROOT / "desktop" / "pos-tauri" / "dist")
    build_bundle("office.html", "office", "id.my.nutrifresh.office", ROOT / "desktop" / "office-tauri" / "dist")
    build_bundle("pos.html", "pos", "id.my.nutrifresh.pos", ROOT / "mobile" / "pos-android" / "www")
    build_bundle("staff.html", "staff", "id.my.nutrifresh.staff", ROOT / "mobile" / "staff-android" / "www")
    build_bundle("index.html", "customer", "id.my.nutrifresh.app", ROOT / "mobile" / "customer-android" / "www")
    build_bundle("office.html", "office", "id.my.nutrifresh.office", ROOT / "mobile" / "office-android" / "www")
