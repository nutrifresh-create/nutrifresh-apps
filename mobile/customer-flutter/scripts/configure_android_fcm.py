import json
import os
import re
import sys
from pathlib import Path


def main() -> int:
    app_dir = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    android_dir = app_dir / "android"
    if not android_dir.exists():
        print("[fcm] android/ directory not found, skipping.")
        return 0

    raw_gs = (os.environ.get("FIREBASE_GOOGLE_SERVICES_JSON") or "").strip()
    if not raw_gs:
        print("[fcm] FIREBASE_GOOGLE_SERVICES_JSON not set -> FCM background push skipped.")
        return 0

    try:
        parsed = json.loads(raw_gs)
    except json.JSONDecodeError as exc:
        print(f"[fcm] WARNING: Invalid JSON in FIREBASE_GOOGLE_SERVICES_JSON: {exc}")
        return 1

    # Deteksi package name aktif dari build.gradle.kts / build.gradle
    pkg_id = "id.my.nutrifresh.customer"
    for gp in (android_dir / "app" / "build.gradle.kts", android_dir / "app" / "build.gradle"):
        if gp.exists():
            m = re.search(r'applicationId\s*=?\s*"([^"]+)"', gp.read_text(encoding="utf-8"))
            if m:
                pkg_id = m.group(1)
                break

    # Pastikan entri client untuk package ID Flutter tersedia agar plugin google-services tidak gagal
    clients = parsed.get("client")
    if isinstance(clients, list) and clients:
        has_pkg = any(
            (c.get("client_info", {}).get("android_client_info", {}).get("package_name") == pkg_id)
            for c in clients
            if isinstance(c, dict)
        )
        if not has_pkg:
            clone = json.loads(json.dumps(clients[0]))
            clone.setdefault("client_info", {}).setdefault("android_client_info", {})["package_name"] = pkg_id
            clients.append(clone)
            print(f"[fcm] Added package alias '{pkg_id}' into google-services.json (temporary until official ID switch).")

    gs_out = android_dir / "app" / "google-services.json"
    gs_out.parent.mkdir(parents=True, exist_ok=True)
    gs_out.write_text(json.dumps(parsed, indent=2), encoding="utf-8")
    print(f"[fcm] Wrote {gs_out}")

    # Tambah default notification channel metadata di AndroidManifest.xml
    manifest = android_dir / "app" / "src" / "main" / "AndroidManifest.xml"
    if manifest.exists():
        mt = manifest.read_text(encoding="utf-8")
        meta = (
            '\n        <meta-data\n'
            '            android:name="com.google.firebase.messaging.default_notification_channel_id"\n'
            '            android:value="nutrifresh_alerts" />\n'
        )
        if "default_notification_channel_id" not in mt:
            mt = mt.replace("</application>", meta + "    </application>", 1)
            manifest.write_text(mt, encoding="utf-8")
            print("[fcm] Added default FCM notification channel 'nutrifresh_alerts'.")

    # Tambah plugin com.google.gms.google-services di settings.gradle.kts / build.gradle.kts
    settings_kts = android_dir / "settings.gradle.kts"
    if settings_kts.exists():
        st = settings_kts.read_text(encoding="utf-8")
        if "com.google.gms.google-services" not in st:
            st = re.sub(
                r'(id\("com\.android\.application"\)[^\n]*)',
                r'\1\n    id("com.google.gms.google-services") version "4.4.2" apply false',
                st,
                count=1,
            )
            settings_kts.write_text(st, encoding="utf-8")
            print("[fcm] Added google-services classpath plugin to settings.gradle.kts")

    app_kts = android_dir / "app" / "build.gradle.kts"
    if app_kts.exists():
        at = app_kts.read_text(encoding="utf-8")
        if "com.google.gms.google-services" not in at:
            at = re.sub(
                r'(id\("com\.android\.application"\))',
                r'\1\n    id("com.google.gms.google-services")',
                at,
                count=1,
            )
            app_kts.write_text(at, encoding="utf-8")
            print("[fcm] Applied com.google.gms.google-services in app/build.gradle.kts")

    # Fallback Groovy
    root_gr = android_dir / "build.gradle"
    if root_gr.exists() and not settings_kts.exists():
        rt = root_gr.read_text(encoding="utf-8")
        if "com.google.gms:google-services" not in rt:
            rt = re.sub(
                r"(dependencies\s*\{)",
                r"\1\n        classpath 'com.google.gms:google-services:4.4.2'",
                rt,
                count=1,
            )
            root_gr.write_text(rt, encoding="utf-8")
            print("[fcm] Added google-services classpath to build.gradle")

    app_gr = android_dir / "app" / "build.gradle"
    if app_gr.exists() and not app_kts.exists():
        gt = app_gr.read_text(encoding="utf-8")
        if "com.google.gms.google-services" not in gt:
            gt = gt.rstrip() + "\napply plugin: 'com.google.gms.google-services'\n"
            app_gr.write_text(gt, encoding="utf-8")
            print("[fcm] Applied com.google.gms.google-services in app/build.gradle")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
