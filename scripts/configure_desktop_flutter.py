#!/usr/bin/env python3
"""Konfigurasi Desktop Native (Windows PC & MacBook macOS) untuk NutriFresh POS & Office Flutter.
Pemakaian:
  python3 scripts/configure_desktop_flutter.py mobile/pos-flutter pos
  python3 scripts/configure_desktop_flutter.py mobile/office-flutter office
"""
from __future__ import annotations

import datetime
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

APPS = {
    "pos": {
        "display_name": "NutriFresh POS",
        "window_title": "NutriFresh POS - Kasir & Operasional Toko",
        "bundle_id": "id.my.nutrifresh.pos",
        "exe_name": "nutrifresh_pos",
        "installer_name": "NutriFresh_POS",
        "app_guid": "{B2E94F41-6E8A-4D7E-A74F-01F74C9A1001}",
        "copyright": "Copyright (C) 2026 NutriFresh Indonesia",
    },
    "office": {
        "display_name": "NutriFresh Office",
        "window_title": "NutriFresh Office - Keuangan, HRD & Payroll",
        "bundle_id": "id.my.nutrifresh.office",
        "exe_name": "nutrifresh_office",
        "installer_name": "NutriFresh_Office",
        "app_guid": "{B2E94F41-6E8A-4D7E-A74F-01F74C9A1002}",
        "copyright": "Copyright (C) 2026 NutriFresh Indonesia",
    },
}


def read_pubspec_version(proj: Path) -> tuple[str, int]:
    pub = (proj / "pubspec.yaml").read_text(encoding="utf-8")
    m = re.search(r"^version:\s*([0-9.]+)\+(\d+)", pub, re.M)
    if m:
        return m.group(1), int(m.group(2))
    return "2.2.0", 20000001


def write_png_ico(png_path: Path, ico_path: Path, fallback_ico: Path | None = None) -> None:
    """Buat file Windows .ico multi-resolusi (16..256px) valid untuk MSVC rc.exe & Inno Setup 6."""
    ico_path.parent.mkdir(parents=True, exist_ok=True)
    sizes = (16, 24, 32, 48, 64, 128, 256)
    images: list[tuple[int, bytes]] = []

    if png_path.is_file() and sys.platform == "win32":
        with tempfile.TemporaryDirectory(prefix="nf_ico_") as tmp:
            tmp_dir = Path(tmp)
            ps_script = (
                "Add-Type -AssemblyName System.Drawing; "
                f"$src = [System.Drawing.Image]::FromFile('{str(png_path).replace(chr(39), chr(39)*2)}'); "
                "foreach ($s in @(16,24,32,48,64,128,256)) { "
                "  $bmp = New-Object System.Drawing.Bitmap($s, $s); "
                "  $g = [System.Drawing.Graphics]::FromImage($bmp); "
                "  $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic; "
                "  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality; "
                "  $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality; "
                "  $g.DrawImage($src, 0, 0, $s, $s); "
                f"  $bmp.Save((Join-Path '{str(tmp_dir).replace(chr(39), chr(39)*2)}' \"$s.png\"), [System.Drawing.Imaging.ImageFormat]::Png); "
                "  $g.Dispose(); $bmp.Dispose(); "
                "}; $src.Dispose();"
            )
            res = subprocess.run(
                ["powershell", "-NoProfile", "-Command", ps_script],
                check=False,
                capture_output=True,
                text=True,
            )
            if res.returncode == 0:
                for px in sizes:
                    f = tmp_dir / f"{px}.png"
                    if f.is_file():
                        images.append((px, f.read_bytes()))
            else:
                print(f"[desktop] [warn] PowerShell icon resize failed: {res.stderr.strip()}")

    if images:
        header = struct.pack("<HHH", 0, 1, len(images))
        entries = bytearray()
        payload = bytearray()
        offset = 6 + 16 * len(images)
        for px, data in images:
            dim = 0 if px >= 256 else px
            entries += struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(data), offset)
            payload += data
            offset += len(data)
        ico_path.write_bytes(header + bytes(entries) + bytes(payload))
        print(f"[desktop] Generated multi-res Windows ICO ({len(images)} sizes): {ico_path}")
        return

    if fallback_ico and fallback_ico.is_file():
        shutil.copy2(fallback_ico, ico_path)
        print(f"[desktop] Copied fallback multi-res Windows ICO: {fallback_ico} -> {ico_path}")
        return

    print(f"[desktop] [warn] Skipping custom Windows ICO (no resizer or fallback available)")


def patch_windows(proj: Path, role: str, cfg: dict[str, str], ver_name: str) -> None:
    win_dir = proj / "windows"
    if not win_dir.is_dir():
        return

    # 0. CMake 4.x compatibility untuk subproject plugin (seperti firebase_cpp_sdk_windows)
    # yang masih mendeklarasikan cmake_minimum_required < 3.5.
    cmake_root = win_dir / "CMakeLists.txt"
    if cmake_root.is_file():
        cm = cmake_root.read_text(encoding="utf-8")
        if "CMAKE_POLICY_VERSION_MINIMUM" not in cm:
            snippet = (
                "\n# CMake 4+ compatibility for third-party plugin subprojects (e.g. firebase_cpp_sdk_windows)\n"
                'set(CMAKE_POLICY_VERSION_MINIMUM "3.5" CACHE STRING "Allow CMake < 3.5 subprojects" FORCE)\n'
                'set(ENV{CMAKE_POLICY_VERSION_MINIMUM} "3.5")\n'
            )
            m = re.search(r"^cmake_minimum_required\([^\n]*\)\s*$", cm, flags=re.M)
            if m:
                cm = cm[: m.end()] + snippet + cm[m.end() :]
            else:
                cm = snippet.lstrip("\n") + cm
            cmake_root.write_text(cm, encoding="utf-8")
            print(f"[desktop] Patched {cmake_root} with CMAKE_POLICY_VERSION_MINIMUM=3.5")

    # 1. App icon .ico (multi-res 16..256px)
    icon_png = proj / "assets" / "images" / "icon.png"
    repo_root = Path(__file__).resolve().parents[1]
    fallback_ico = repo_root / "desktop" / f"{role}-tauri" / "src-tauri" / "icons" / "icon.ico"
    ico_dst = win_dir / "runner" / "resources" / "app_icon.ico"
    write_png_ico(icon_png, ico_dst, fallback_ico=fallback_ico)

    # 2. Window title & size di main.cpp
    main_cpp = win_dir / "runner" / "main.cpp"
    if main_cpp.is_file():
        txt = main_cpp.read_text(encoding="utf-8")
        txt = re.sub(
            r'window\.Create\(L"[^"]*"',
            f'window.Create(L"{cfg["display_name"]}"',
            txt,
        )
        txt = re.sub(
            r"Win32Window::Size\(\d+,\s*\d+\)",
            "Win32Window::Size(1280, 800)",
            txt,
        )
        main_cpp.write_text(txt, encoding="utf-8")

    # 3. Runner.rc metadata (pakai lambda agar `\0` tetap literal 2-karakter `\0`, BUKAN null byte 0x00!)
    rc = win_dir / "runner" / "Runner.rc"
    if rc.is_file():
        rt = rc.read_text(encoding="utf-8", errors="ignore")
        rt = re.sub(
            r'VALUE "CompanyName",\s*"[^"]*"',
            lambda _: 'VALUE "CompanyName", "NutriFresh Indonesia\\0"',
            rt,
        )
        rt = re.sub(
            r'VALUE "FileDescription",\s*"[^"]*"',
            lambda _: f'VALUE "FileDescription", "{cfg["window_title"]}\\0"',
            rt,
        )
        rt = re.sub(
            r'VALUE "ProductName",\s*"[^"]*"',
            lambda _: f'VALUE "ProductName", "{cfg["display_name"]}\\0"',
            rt,
        )
        rc.write_text(rt, encoding="utf-8")

    # 4. Generate Inno Setup Script (`windows/installer.iss`) untuk 1-File Installer `.exe` (tanpa wajib Admin)
    iss = f"""; NutriFresh Desktop Windows Installer ({cfg['display_name']} v{ver_name})
[Setup]
AppId={{{cfg['app_guid']}
AppName={cfg['display_name']}
AppVersion={ver_name}
AppPublisher=NutriFresh Indonesia
AppPublisherURL=https://nutrifresh.my.id
DefaultDirName={{localappdata}}\\Programs\\{cfg['display_name']}
DefaultGroupName={cfg['display_name']}
PrivilegesRequired=lowest
OutputDir=..\\dist_windows
OutputBaseFilename={cfg['installer_name']}
SetupIconFile=runner\\resources\\app_icon.ico
UninstallDisplayIcon={{app}}\\{cfg['exe_name']}.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Buat pintasan (shortcut) di Desktop"; GroupDescription: "Pintasan:"

[Files]
Source: "..\\build\\windows\\x64\\runner\\Release\\*"; DestDir: "{{app}}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{{group}}\\{cfg['display_name']}"; Filename: "{{app}}\\{cfg['exe_name']}.exe"
Name: "{{userdesktop}}\\{cfg['display_name']}"; Filename: "{{app}}\\{cfg['exe_name']}.exe"; Tasks: desktopicon

[Run]
Filename: "{{app}}\\{cfg['exe_name']}.exe"; Description: "Buka {cfg['display_name']} sekarang"; Flags: nowait postinstall skipifsilent
"""
    (win_dir / "installer.iss").write_text(iss, encoding="utf-8")
    print(f"[desktop] Patched Windows Runner & generated {win_dir / 'installer.iss'}")


def patch_macos(proj: Path, cfg: dict[str, str], ver_name: str) -> None:
    mac_dir = proj / "macos"
    if not mac_dir.is_dir():
        return

    # 1. AppInfo.xcconfig
    xcconfig = mac_dir / "Runner" / "Configs" / "AppInfo.xcconfig"
    if xcconfig.is_file():
        xt = xcconfig.read_text(encoding="utf-8")
        xt = re.sub(r"^PRODUCT_NAME\s*=.*$", f"PRODUCT_NAME = {cfg['display_name']}", xt, flags=re.M)
        xt = re.sub(r"^PRODUCT_BUNDLE_IDENTIFIER\s*=.*$", f"PRODUCT_BUNDLE_IDENTIFIER = {cfg['bundle_id']}", xt, flags=re.M)
        xt = re.sub(r"^PRODUCT_COPYRIGHT\s*=.*$", f"PRODUCT_COPYRIGHT = {cfg['copyright']}", xt, flags=re.M)
        xcconfig.write_text(xt, encoding="utf-8")

    # 2. Podfile deployment target >= 12.0 (diperlukan geolocator_apple, mobile_scanner & firebase_core)
    podfile = mac_dir / "Podfile"
    if podfile.is_file():
        pt = podfile.read_text(encoding="utf-8")
        pt = re.sub(r"^#?\s*platform\s*:osx\s*,.*$", "platform :osx, '12.0'", pt, flags=re.M)
        podfile.write_text(pt, encoding="utf-8")

    pbxproj = mac_dir / "Runner.xcodeproj" / "project.pbxproj"
    if pbxproj.is_file():
        pb = pbxproj.read_text(encoding="utf-8")
        pb = re.sub(r"MACOSX_DEPLOYMENT_TARGET = [0-9.]+;", "MACOSX_DEPLOYMENT_TARGET = 12.0;", pb)
        pbxproj.write_text(pb, encoding="utf-8")

    # 3. Entitlements: matikan App Sandbox untuk distribusi langsung .DMG agar Loopback OAuth (127.0.0.1:43821),
    # HTTPS Supabase, CUPS USB Printer (`lp`) & simpan ke ~/Downloads/NutriFresh berjalan 100% tanpa blokir!
    ent_xml = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
\t<key>com.apple.security.app-sandbox</key>
\t<false/>
\t<key>com.apple.security.network.client</key>
\t<true/>
\t<key>com.apple.security.network.server</key>
\t<true/>
\t<key>com.apple.security.print</key>
\t<true/>
\t<key>com.apple.security.files.downloads.read-write</key>
\t<true/>
</dict>
</plist>
"""
    for ent_name in ("DebugProfile.entitlements", "Release.entitlements"):
        ep = mac_dir / "Runner" / ent_name
        if ep.parent.is_dir():
            ep.write_text(ent_xml, encoding="utf-8")

    # 4. Info.plist
    plist = mac_dir / "Runner" / "Info.plist"
    if plist.is_file():
        pl = plist.read_text(encoding="utf-8")
        if "CFBundleDisplayName" not in pl:
            pl = pl.replace(
                "<dict>",
                f"<dict>\n\t<key>CFBundleDisplayName</key>\n\t<string>{cfg['display_name']}</string>",
                1,
            )
        extra_keys = []
        if "FirebaseMessagingInstallationIdEnabled" not in pl:
            extra_keys.append("\t<key>FirebaseMessagingInstallationIdEnabled</key>\n\t<true/>")
        if "NSCameraUsageDescription" not in pl:
            extra_keys.append("\t<key>NSCameraUsageDescription</key>\n\t<string>Digunakan untuk memindai barcode timbangan &amp; QR Member.</string>")
        if "NSLocationWhenInUseUsageDescription" not in pl:
            extra_keys.append("\t<key>NSLocationWhenInUseUsageDescription</key>\n\t<string>Digunakan untuk membaca koordinat GPS gerai toko NutriFresh.</string>")
        if extra_keys:
            idx = pl.rfind("</dict>")
            if idx != -1:
                pl = pl[:idx] + "\n".join(extra_keys) + "\n" + pl[idx:]
        plist.write_text(pl, encoding="utf-8")

    # 5. Window size default 1280x800 di MainFlutterWindow.swift
    mfw = mac_dir / "Runner" / "MainFlutterWindow.swift"
    if mfw.is_file():
        sw = mfw.read_text(encoding="utf-8")
        if "setContentSize" not in sw:
            sw = sw.replace(
                "super.awakeFromNib()",
                'self.title = "' + cfg["display_name"] + '"\n    self.setContentSize(NSSize(width: 1280, height: 800))\n    self.center()\n    super.awakeFromNib()',
                1,
            )
            mfw.write_text(sw, encoding="utf-8")

    # 6. Generate macOS AppIcon PNGs via `sips` (tersedia bawaan di macOS runner)
    icon_png = proj / "assets" / "images" / "icon.png"
    iconset_dir = mac_dir / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    if icon_png.is_file() and iconset_dir.is_dir() and shutil.which("sips"):
        for px in (16, 32, 64, 128, 256, 512, 1024):
            out = iconset_dir / f"app_icon_{px}.png"
            subprocess.run(["sips", "-z", str(px), str(px), str(icon_png), "--out", str(out)], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        print(f"[desktop] Generated macOS AppIcon sizes in {iconset_dir}")

    print(f"[desktop] Patched macOS Runner ({cfg['display_name']} v{ver_name})")


def write_desktop_manifest(proj: Path, role: str, out_path: Path) -> int:
    cfg = APPS[role]
    ver_name, ver_code = read_pubspec_version(proj)
    repo = os.environ.get("GITHUB_REPOSITORY", "nutrifresh-create/nutrifresh-apps").strip()
    input_notes = (os.environ.get("INPUT_NOTES") or "").strip()
    commit_msg = (os.environ.get("COMMIT_MSG") or "").strip()
    first_line = commit_msg.splitlines()[0].strip() if commit_msg else ""
    notes = input_notes or first_line or f"v{ver_name} - {cfg['display_name']} Native Windows Installer."
    exe_name = f"{cfg['installer_name']}.exe"
    dmg_name = f"{cfg['installer_name']}_MacBook.dmg"
    payload = {
        "appRole": role,
        "platform": "desktop",
        "versionCode": ver_code,
        "versionName": ver_name,
        "exeFileName": exe_name,
        "dmgFileName": dmg_name,
        "downloadUrl": f"https://github.com/{repo}/releases/download/latest-desktop/{exe_name}",
        "macDownloadUrl": f"https://github.com/{repo}/releases/download/latest-desktop/{dmg_name}",
        "notes": notes,
        "publishedAt": datetime.datetime.now(datetime.timezone.utc).isoformat(),
    }
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"[desktop] Wrote manifest {out_path} (v{ver_name}+{ver_code})")
    return 0


def main() -> int:
    if len(sys.argv) >= 5 and sys.argv[1] == "--manifest" and sys.argv[3] in APPS:
        proj = Path(sys.argv[2]).resolve()
        role = sys.argv[3]
        out_path = Path(sys.argv[4]).resolve()
        return write_desktop_manifest(proj, role, out_path)
    if len(sys.argv) < 3 or sys.argv[2] not in APPS:
        print(
            "Usage:\n"
            "  configure_desktop_flutter.py <flutter_project_dir> <pos|office>\n"
            "  configure_desktop_flutter.py --manifest <flutter_project_dir> <pos|office> <out_json>",
            file=sys.stderr,
        )
        return 1
    role = sys.argv[2]
    proj = Path(sys.argv[1]).resolve()
    cfg = APPS[role]
    ver_name, _ = read_pubspec_version(proj)
    patch_windows(proj, role, cfg, ver_name)
    patch_macos(proj, cfg, ver_name)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
