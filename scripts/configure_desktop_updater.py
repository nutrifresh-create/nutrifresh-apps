import json
import os
import re
import sys
from pathlib import Path

# NutriFresh Windows Desktop (.exe) Auto-Updater & Version Stamp Configurator (v154.9)
# Usage: python scripts/configure_desktop_updater.py <tauri_subdir> <app_role> <exe_filename> [manifest_out_path]
# Example: python scripts/configure_desktop_updater.py desktop/pos-tauri pos NutriFresh_POS.exe

RUST_UPDATER_SNIPPET = r"""
// =========================================================================
// NUTRIFRESH WINDOWS DESKTOP AUTO-UPDATER v154.9
// (GITHUB RELEASES + ATOMIC RUST RENAME-SWAP + ZERO-POWERSHELL RELAUNCH)
// =========================================================================
#[tauri::command]
async fn check_desktop_update(manifest_url: String) -> Result<String, String> {
    let url = manifest_url.trim().to_string();
    if !(url.starts_with("https://github.com/")
        || url.starts_with("https://api.github.com/")
        || url.starts_with("https://raw.githubusercontent.com/"))
    {
        return Err("URL manifest update tidak valid.".to_string());
    }

    tauri::async_runtime::spawn_blocking(move || {
        // Bersihkan sisa file *.old dari proses auto-update sebelumnya secara diam-diam
        if let Ok(cur_exe) = std::env::current_exe() {
            let raw = cur_exe.to_string_lossy().to_string();
            let clean_path = std::path::PathBuf::from(raw.strip_prefix(r#"\\?\"#).unwrap_or(&raw));
            if let (Some(parent), Some(fname)) = (
                clean_path.parent(),
                clean_path.file_name().and_then(|s| s.to_str()),
            ) {
                let old_prefix = format!("{}.", fname);
                if let Ok(entries) = std::fs::read_dir(parent) {
                    for entry in entries.flatten() {
                        let p = entry.path();
                        if let Some(n) = p.file_name().and_then(|s| s.to_str()) {
                            if n.starts_with(&old_prefix) && n.ends_with(".old") {
                                let _ = std::fs::remove_file(&p);
                            }
                        }
                    }
                }
            }
        }

        let ts = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_secs())
            .unwrap_or(0);
        let sep = if url.contains('?') { '&' } else { '?' };
        let req_url = format!("{}{}t={}", url, sep, ts);

        // 1. Utama: Native curl.exe bawaan Windows 10/11 (cepat, bebas bug PowerShell byte[] pada application/octet-stream)
        let mut curl_cmd = std::process::Command::new("curl.exe");
        curl_cmd.args([
            "-fsSL",
            "--max-time",
            "18",
            "-A",
            "NutriFresh-Desktop-Updater/1.2",
            &req_url,
        ]);
        curl_cmd.stdin(std::process::Stdio::null());
        #[cfg(target_os = "windows")]
        {
            use std::os::windows::process::CommandExt;
            curl_cmd.creation_flags(0x08000000); // CREATE_NO_WINDOW
        }
        if let Ok(out) = curl_cmd.output() {
            if out.status.success() {
                let body = String::from_utf8_lossy(&out.stdout)
                    .trim_start_matches('\u{feff}')
                    .trim()
                    .to_string();
                if body.starts_with('{') {
                    return Ok(body);
                }
            }
        }

        // 2. Fallback: PowerShell WebClient UTF-8 (selalu mengembalikan String UTF-8 meski Content-Type = application/octet-stream)
        let ps_script = concat!(
            "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor 12288; ",
            "[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; ",
            "$wc = New-Object System.Net.WebClient; ",
            "$wc.Encoding = [System.Text.Encoding]::UTF8; ",
            "$wc.Headers.Add('User-Agent', 'NutriFresh-Desktop-Updater/1.2'); ",
            "$txt = $wc.DownloadString($env:NF_UPD_URL); ",
            "[Console]::Write($txt)"
        );

        let mut cmd = std::process::Command::new("powershell.exe");
        cmd.args([
            "-NoProfile",
            "-NonInteractive",
            "-ExecutionPolicy",
            "Bypass",
            "-WindowStyle",
            "Hidden",
            "-Command",
            ps_script,
        ]);
        cmd.env("NF_UPD_URL", &req_url);
        cmd.stdin(std::process::Stdio::null());
        #[cfg(target_os = "windows")]
        {
            use std::os::windows::process::CommandExt;
            cmd.creation_flags(0x08000000); // CREATE_NO_WINDOW
        }

        let out = cmd
            .output()
            .map_err(|e| format!("Gagal menjalankan pemeriksa update: {}", e))?;

        if !out.status.success() {
            let err_txt = String::from_utf8_lossy(&out.stderr).trim().to_string();
            return Err(if err_txt.is_empty() {
                "Belum ada rilis Desktop terbaru di GitHub Releases.".to_string()
            } else {
                err_txt.chars().take(220).collect()
            });
        }

        let body = String::from_utf8_lossy(&out.stdout)
            .trim_start_matches('\u{feff}')
            .trim()
            .to_string();
        if body.is_empty() || !body.starts_with('{') {
            return Err("Format manifest update tidak valid.".to_string());
        }
        Ok(body)
    })
    .await
    .map_err(|e| format!("Task pemeriksa update terhenti: {}", e))?
}

#[tauri::command]
async fn download_and_install_desktop_update(
    exe_url: String,
    app: tauri::AppHandle,
) -> Result<String, String> {
    let url = exe_url.trim().to_string();
    if !(url.starts_with("https://github.com/")
        || url.starts_with("https://objects.githubusercontent.com/")
        || url.starts_with("https://release-assets.githubusercontent.com/"))
    {
        return Err("URL unduhan .exe tidak valid.".to_string());
    }

    let current_exe_raw = std::env::current_exe()
        .map_err(|e| format!("Gagal membaca lokasi aplikasi aktif: {}", e))?;
    let raw_target_str = current_exe_raw.to_string_lossy().to_string();
    let target_str = raw_target_str
        .strip_prefix(r#"\\?\"#)
        .unwrap_or(&raw_target_str)
        .to_string();
    let current_exe = std::path::PathBuf::from(&target_str);

    let current_pid = std::process::id();
    let exe_name = current_exe
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("NutriFresh.exe")
        .to_string();

    let temp_dir = std::env::temp_dir();
    let staged_exe = temp_dir.join(format!("nf_upd_{}_{}", current_pid, exe_name));
    let staged_str = staged_exe.to_string_lossy().to_string();
    let log_path = temp_dir.join("nutrifresh_updater.log");

    // 1. Unduh file .exe terbaru secara diam-diam di background thread (curl.exe utama + PowerShell WebClient fallback)
    let dl_url = url.clone();
    let dl_out = staged_str.clone();
    let expected_size = tauri::async_runtime::spawn_blocking(move || -> Result<u64, String> {
        let mut downloaded_ok = false;
        let mut curl_dl = std::process::Command::new("curl.exe");
        curl_dl.args([
            "-fsSL",
            "--max-time",
            "240",
            "-A",
            "NutriFresh-Desktop-Updater/1.2",
            "-o",
            &dl_out,
            &dl_url,
        ]);
        curl_dl.stdin(std::process::Stdio::null());
        #[cfg(target_os = "windows")]
        {
            use std::os::windows::process::CommandExt;
            curl_dl.creation_flags(0x08000000); // CREATE_NO_WINDOW
        }
        if let Ok(out) = curl_dl.output() {
            if out.status.success() {
                downloaded_ok = true;
            }
        }

        if !downloaded_ok {
            let ps_dl = concat!(
                "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor 12288; ",
                "$wc = New-Object System.Net.WebClient; ",
                "$wc.Headers.Add('User-Agent', 'NutriFresh-Desktop-Updater/1.2'); ",
                "$wc.DownloadFile($env:NF_EXE_URL, $env:NF_EXE_OUT)"
            );
            let mut cmd = std::process::Command::new("powershell.exe");
            cmd.args([
                "-NoProfile",
                "-NonInteractive",
                "-ExecutionPolicy",
                "Bypass",
                "-WindowStyle",
                "Hidden",
                "-Command",
                ps_dl,
            ]);
            cmd.env("NF_EXE_URL", &dl_url);
            cmd.env("NF_EXE_OUT", &dl_out);
            cmd.stdin(std::process::Stdio::null());
            #[cfg(target_os = "windows")]
            {
                use std::os::windows::process::CommandExt;
                cmd.creation_flags(0x08000000); // CREATE_NO_WINDOW
            }

            let out = cmd
                .output()
                .map_err(|e| format!("Gagal mengunduh file update: {}", e))?;
            if !out.status.success() {
                let err_txt = String::from_utf8_lossy(&out.stderr).trim().to_string();
                let _ = std::fs::remove_file(&dl_out);
                return Err(if err_txt.is_empty() {
                    "Unduhan file .exe gagal. Cek koneksi internet.".to_string()
                } else {
                    err_txt.chars().take(220).collect()
                });
            }
        }

        // Validasi file PE Windows ("MZ") & ukuran minimal 500 KB
        let meta = std::fs::metadata(&dl_out)
            .map_err(|_| "File hasil unduhan tidak ditemukan.".to_string())?;
        let file_size = meta.len();
        if file_size < 500_000 {
            let _ = std::fs::remove_file(&dl_out);
            return Err("File unduhan tidak lengkap atau rusak.".to_string());
        }
        let mut f = std::fs::File::open(&dl_out)
            .map_err(|_| "Gagal membaca file hasil unduhan.".to_string())?;
        let mut magic = [0u8; 2];
        use std::io::Read;
        f.read_exact(&mut magic)
            .map_err(|_| "Gagal memverifikasi header file .exe.".to_string())?;
        if &magic != b"MZ" {
            let _ = std::fs::remove_file(&dl_out);
            return Err("File yang diunduh bukan aplikasi Windows (.exe) yang valid.".to_string());
        }
        Ok(file_size)
    })
    .await
    .map_err(|e| format!("Proses unduhan terhenti: {}", e))??;

    // 2. Tukar file .exe secara ATOMIK langsung di Rust SEBELUM menutup aplikasi!
    // Di Windows NTFS, file .exe yang sedang berjalan BOLEH di-rename ke .old dalam folder yang sama,
    // sehingga .exe baru langsung menggantikan lokasi aslinya tanpa bentrok file lock & tanpa skrip PowerShell .ps1.
    let mut old_backup = std::path::PathBuf::from(format!("{}.old", target_str));
    if old_backup.exists() && std::fs::remove_file(&old_backup).is_err() {
        old_backup = std::path::PathBuf::from(format!("{}.{}.old", target_str, current_pid));
    }

    let mut final_launch_path: Option<std::path::PathBuf> = None;
    let mut swap_mode = "in_place";
    let mut last_swap_err = String::new();

    match std::fs::rename(&current_exe, &old_backup) {
        Ok(()) => {
            let mut copy_ok = false;
            for _ in 0..8 {
                match std::fs::copy(&staged_exe, &current_exe) {
                    Ok(written) if written == expected_size => {
                        copy_ok = true;
                        break;
                    }
                    Ok(_) => {
                        last_swap_err = "Ukuran salinan .exe tidak cocok.".to_string();
                    }
                    Err(e) => {
                        last_swap_err = e.to_string();
                    }
                }
                std::thread::sleep(std::time::Duration::from_millis(450));
            }
            if copy_ok {
                let _ = std::fs::remove_file(&staged_exe);
                final_launch_path = Some(current_exe.clone());
            } else {
                // Rollback aman agar .exe lama tetap utuh
                let _ = std::fs::remove_file(&current_exe);
                let _ = std::fs::rename(&old_backup, &current_exe);
            }
        }
        Err(e) => {
            last_swap_err = e.to_string();
        }
    }

    // Fallback jika folder asal terkunci hak akses Admin (mis. Program Files): simpan di Desktop / LocalAppData
    if final_launch_path.is_none() {
        let mut fallback_candidates: Vec<std::path::PathBuf> = Vec::new();
        if let Ok(profile) = std::env::var("USERPROFILE") {
            let p = std::path::PathBuf::from(&profile);
            let od_desk = p.join("OneDrive").join("Desktop");
            if od_desk.is_dir() {
                fallback_candidates.push(od_desk.join(&exe_name));
            }
            let desk = p.join("Desktop");
            if desk.is_dir() {
                fallback_candidates.push(desk.join(&exe_name));
            }
        }
        if let Ok(local_app) = std::env::var("LOCALAPPDATA") {
            let nf_dir = std::path::PathBuf::from(local_app).join("NutriFresh");
            let _ = std::fs::create_dir_all(&nf_dir);
            fallback_candidates.push(nf_dir.join(&exe_name));
        }

        for cand in fallback_candidates {
            if cand == current_exe {
                continue;
            }
            if let Ok(written) = std::fs::copy(&staged_exe, &cand) {
                if written == expected_size {
                    let _ = std::fs::remove_file(&staged_exe);
                    final_launch_path = Some(cand);
                    swap_mode = "fallback";
                    break;
                }
            }
        }
    }

    let launch_path = match final_launch_path {
        Some(p) => p,
        None => {
            let _ = std::fs::remove_file(&staged_exe);
            return Err(format!(
                "Gagal mengganti file .exe ({}). Pindahkan aplikasi ke Desktop atau unduh manual lewat browser.",
                last_swap_err
            ));
        }
    };

    let launch_str = launch_path.to_string_lossy().to_string();
    let app_dir = launch_path
        .parent()
        .map(|p| p.to_string_lossy().to_string())
        .unwrap_or_else(|| ".".to_string());
    let old_str = if swap_mode == "in_place" {
        old_backup.to_string_lossy().to_string()
    } else {
        String::new()
    };

    let log_msg = format!(
        "mode={} pid={} target={} launch={} old={} size={}\n",
        swap_mode, current_pid, target_str, launch_str, old_str, expected_size
    );
    let _ = std::fs::write(&log_path, &log_msg);

    // 3. Jalankan ulang .exe baru lewat cmd.exe native (tanpa file .ps1 di %TEMP%, bebas blokir PowerShell/AMSI,
    // tanpa bentrok flag CREATE_NO_WINDOW|DETACHED_PROCESS, dan memakai working directory asli aplikasi)
    let mut relaunch = std::process::Command::new("cmd.exe");
    relaunch
        .env("NF_NEW_EXE", &launch_str)
        .env("NF_APP_DIR", &app_dir)
        .current_dir(&app_dir)
        .stdin(std::process::Stdio::null())
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null());
    if !old_str.is_empty() {
        relaunch.env("NF_OLD_EXE", &old_str);
    }
    #[cfg(target_os = "windows")]
    {
        use std::os::windows::process::CommandExt;
        // CREATE_NO_WINDOW (0x08000000) | CREATE_NEW_PROCESS_GROUP (0x00000200)
        relaunch.creation_flags(0x08000000 | 0x00000200);
        relaunch.raw_arg(
            r#"/D /C "ping -n 3 127.0.0.1 >nul & if defined NF_OLD_EXE del /f /q "%NF_OLD_EXE%" >nul 2>&1 & (start "" /D "%NF_APP_DIR%" "%NF_NEW_EXE%" || explorer.exe "%NF_NEW_EXE%") & ping -n 4 127.0.0.1 >nul & if defined NF_OLD_EXE del /f /q "%NF_OLD_EXE%" >nul 2>&1""#,
        );
    }
    #[cfg(not(target_os = "windows"))]
    {
        relaunch.args(["-c", "true"]);
    }

    relaunch.spawn().map_err(|e| {
        format!(
            "Update sudah tersimpan di {}, namun gagal membuka ulang otomatis: {}",
            launch_str, e
        )
    })?;

    // 4. Beri jeda 350ms agar UI menampilkan status restart lalu tutup proses lama + safety-net exit
    let app_handle = app.clone();
    std::thread::spawn(move || {
        std::thread::sleep(std::time::Duration::from_millis(350));
        app_handle.exit(0);
        std::thread::sleep(std::time::Duration::from_millis(1200));
        std::process::exit(0);
    });

    Ok(if swap_mode == "fallback" {
        format!("RESTARTING_FALLBACK:{}", launch_str)
    } else {
        "RESTARTING".to_string()
    })
}

#[tauri::command]
async fn show_desktop_notification(title: String, body: String) -> Result<(), String> {
    let t = title.chars().take(120).collect::<String>();
    let b = body.chars().take(280).collect::<String>();
    tauri::async_runtime::spawn_blocking(move || {
        let ps_toast = concat!(
            "try { ",
            "Add-Type -AssemblyName System.Windows.Forms; ",
            "Add-Type -AssemblyName System.Drawing; ",
            "$n = New-Object System.Windows.Forms.NotifyIcon; ",
            "$n.Icon = [System.Drawing.SystemIcons]::Information; ",
            "$n.BalloonTipIcon = [System.Windows.Forms.ToolTipIcon]::Info; ",
            "$n.BalloonTipTitle = $env:NF_N_TITLE; ",
            "$n.BalloonTipText = $env:NF_N_BODY; ",
            "$n.Visible = $true; ",
            "$n.ShowBalloonTip(5000); ",
            "Start-Sleep -Milliseconds 5500; ",
            "$n.Dispose(); ",
            "} catch {}"
        );
        let mut cmd = std::process::Command::new("powershell.exe");
        cmd.args([
            "-NoProfile",
            "-NonInteractive",
            "-ExecutionPolicy",
            "Bypass",
            "-WindowStyle",
            "Hidden",
            "-Command",
            ps_toast,
        ]);
        cmd.env("NF_N_TITLE", &t);
        cmd.env("NF_N_BODY", &b);
        cmd.stdin(std::process::Stdio::null());
        cmd.stdout(std::process::Stdio::null());
        cmd.stderr(std::process::Stdio::null());
        #[cfg(target_os = "windows")]
        {
            use std::os::windows::process::CommandExt;
            cmd.creation_flags(0x08000000); // CREATE_NO_WINDOW
        }
        let _ = cmd.spawn();
    });
    Ok(())
}
"""


def inject_version_script_into_html(html_path: Path, meta_obj: dict):
    if not html_path.exists():
        return
    txt = html_path.read_text(encoding="utf-8")
    payload_json = json.dumps(meta_obj, ensure_ascii=False, separators=(",", ":"))
    tag = f"<script>window.__NF_DESKTOP_VERSION__={payload_json};</script>"

    # Remove old marker if re-run
    txt = re.sub(r"<script>window\.__NF_DESKTOP_VERSION__=.*?</script>\s*", "", txt)
    if "<head>" in txt:
        txt = txt.replace("<head>", "<head>\n    " + tag, 1)
    else:
        txt = tag + "\n" + txt
    html_path.write_text(txt, encoding="utf-8", newline="\n")


def patch_tauri_rust_commands(src_dir: Path):
    candidates = [src_dir / "lib.rs", src_dir / "main.rs"]
    target = None
    for c in candidates:
        if c.exists() and "generate_handler![" in c.read_text(encoding="utf-8"):
            target = c
            break
    if not target:
        raise RuntimeError(f"Could not find tauri::generate_handler![ in {src_dir}")

    rust_txt = target.read_text(encoding="utf-8")
    if "fn check_desktop_update(" not in rust_txt:
        rust_txt = rust_txt.rstrip() + "\n\n" + RUST_UPDATER_SNIPPET.strip() + "\n"

    if "check_desktop_update" not in rust_txt.split("generate_handler![", 1)[1].split("]", 1)[0]:
        rust_txt = re.sub(
            r"(generate_handler!\s*\[)",
            r"\1\n            check_desktop_update,\n            download_and_install_desktop_update,\n            show_desktop_notification,",
            rust_txt,
            count=1,
        )

    target.write_text(rust_txt, encoding="utf-8", newline="\n")
    print(f"[desktop-updater] Patched Rust commands in {target}")


def stamp_tauri_version(src_tauri_dir: Path, ver_name: str):
    conf_path = src_tauri_dir / "tauri.conf.json"
    if conf_path.exists():
        conf = json.loads(conf_path.read_text(encoding="utf-8"))
        conf["version"] = ver_name
        conf_path.write_text(json.dumps(conf, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print(f"[desktop-updater] Stamped tauri.conf.json version -> {ver_name}")

    cargo_path = src_tauri_dir / "Cargo.toml"
    if cargo_path.exists():
        cargo_txt = cargo_path.read_text(encoding="utf-8")
        cargo_txt = re.sub(
            r'(?m)^version\s*=\s*"[^"]+"',
            f'version = "{ver_name}"',
            cargo_txt,
            count=1,
        )
        cargo_path.write_text(cargo_txt, encoding="utf-8", newline="\n")
        print(f"[desktop-updater] Stamped Cargo.toml version -> {ver_name}")


def main():
    if len(sys.argv) < 4:
        print("Usage: python scripts/configure_desktop_updater.py <tauri_subdir> <app_role> <exe_filename> [manifest_out_path]")
        sys.exit(1)

    import datetime

    app_root = Path(sys.argv[1]).resolve()
    app_role = sys.argv[2].strip().lower()
    exe_filename = sys.argv[3].strip()
    manifest_out_arg = sys.argv[4].strip() if len(sys.argv) >= 5 else ""

    run_num = int(os.environ.get("GITHUB_RUN_NUMBER", "1") or "1")
    sw_major, sw_minor = 154, 9
    for sw_cand in (Path("web/sw.js"), Path(__file__).resolve().parent.parent / "web" / "sw.js"):
        if sw_cand.exists():
            m_sw = re.search(r"SW_VERSION\s*=\s*['\"]v?(\d+)(?:\.(\d+))?", sw_cand.read_text(encoding="utf-8"))
            if m_sw:
                sw_major = int(m_sw.group(1))
                sw_minor = int(m_sw.group(2) or 0)
                break
    ver_code = (sw_major * 100000) + (sw_minor * 1000) + (run_num % 1000)
    ver_name = f"{sw_major}.{sw_minor}.{run_num}"
    gh_repo = (os.environ.get("GITHUB_REPOSITORY") or "nutrifresh-create/nutrifresh-apps").strip()
    manifest_url = f"https://github.com/{gh_repo}/releases/download/latest-desktop/update-desktop-{app_role}.json"
    exe_url = f"https://github.com/{gh_repo}/releases/download/latest-desktop/{exe_filename}"

    meta_out = {
        "appRole": app_role,
        "platform": "windows",
        "versionCode": ver_code,
        "versionName": ver_name,
        "exeFileName": exe_filename,
        "updateManifestUrl": manifest_url,
    }

    (app_root / ".nf_desktop_version.json").write_text(
        json.dumps(meta_out, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    print(f"[desktop-updater] Generated .nf_desktop_version.json: {meta_out}")

    # Also write public GitHub Release manifest JSON directly (avoids PowerShell quoting pitfalls)
    release_manifest = {
        "appRole": app_role,
        "platform": "windows",
        "versionCode": ver_code,
        "versionName": ver_name,
        "exeFileName": exe_filename,
        "exeUrl": exe_url,
        "notes": (os.environ.get("RELEASE_NOTES") or "").strip() or "Pembaruan fitur terbaru NutriFresh Desktop.",
        "force": str(os.environ.get("FORCE_UPDATE", "false")).strip().lower() == "true",
        "publishedAt": datetime.datetime.now(datetime.timezone.utc).isoformat(),
    }
    manifest_target = Path(manifest_out_arg) if manifest_out_arg else Path(f"update-desktop-{app_role}.json")
    manifest_target.write_text(
        json.dumps(release_manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    print(f"[desktop-updater] Generated {manifest_target}: {release_manifest}")

    # Stamp version into Tauri config & Cargo.toml
    src_tauri_dir = app_root / "src-tauri"
    stamp_tauri_version(src_tauri_dir, ver_name)

    # Inject version metadata into dist HTML files
    dist_dir = app_root / "dist"
    for html_name in ["index.html", "pos.html", "office.html"]:
        inject_version_script_into_html(dist_dir / html_name, meta_out)

    # Patch Rust commands into src-tauri/src/lib.rs or main.rs
    patch_tauri_rust_commands(src_tauri_dir / "src")


if __name__ == "__main__":
    main()
