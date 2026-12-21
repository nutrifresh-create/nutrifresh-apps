import base64
import os
import re
import subprocess
import sys
from pathlib import Path


def main() -> int:
    app_dir = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    android_dir = app_dir / "android"
    if not android_dir.exists():
        print("[signing] android/ directory not found, skipping.")
        return 0

    ks_b64 = re.sub(r"\s+", "", os.environ.get("ANDROID_KEYSTORE_BASE64") or "")
    ks_pass = (os.environ.get("ANDROID_KEYSTORE_PASSWORD") or "").strip()
    key_alias = (os.environ.get("ANDROID_KEY_ALIAS") or "nutrifresh_key").strip()
    key_pass = (os.environ.get("ANDROID_KEY_PASSWORD") or ks_pass).strip()

    if not (ks_b64 and ks_pass and key_alias and key_pass):
        print("[signing] Keystore secrets not fully set -> fallback to debug signing.")
        return 0

    ks_file = android_dir / "app" / "nutrifresh-release.jks"
    ks_file.parent.mkdir(parents=True, exist_ok=True)
    ks_file.write_bytes(base64.b64decode(ks_b64))

    def prop_esc(val: str) -> str:
        return val.replace("\\", "\\\\").replace(":", "\\:").replace("=", "\\=")

    key_props = android_dir / "key.properties"
    key_props.write_text(
        "\n".join(
            [
                f"storePassword={prop_esc(ks_pass)}",
                f"keyPassword={prop_esc(key_pass)}",
                f"keyAlias={prop_esc(key_alias)}",
                "storeFile=nutrifresh-release.jks",
                "",
            ]
        ),
        encoding="utf-8",
    )

    # Patch Kotlin DSL (Flutter 3.29+ default)
    kts_path = android_dir / "app" / "build.gradle.kts"
    if kts_path.exists():
        txt = kts_path.read_text(encoding="utf-8")
        if "java.util.Properties" not in txt:
            txt = (
                "import java.io.FileInputStream\n"
                "import java.util.Properties\n\n"
                + txt
            )
        if 'create("release")' not in txt:
            loader_and_cfg = (
                "\n    val keystoreProperties = Properties()\n"
                '    val keystorePropertiesFile = rootProject.file("key.properties")\n'
                "    if (keystorePropertiesFile.exists()) {\n"
                "        keystoreProperties.load(FileInputStream(keystorePropertiesFile))\n"
                "    }\n\n"
                "    signingConfigs {\n"
                '        create("release") {\n'
                '            keyAlias = keystoreProperties.getProperty("keyAlias")\n'
                '            keyPassword = keystoreProperties.getProperty("keyPassword")\n'
                '            storeFile = keystoreProperties.getProperty("storeFile")?.let { file(it) }\n'
                '            storePassword = keystoreProperties.getProperty("storePassword")\n'
                "        }\n"
                "    }\n\n"
                "    buildTypes {"
            )
            txt = re.sub(r"([ \t]*buildTypes\s*\{)", loader_and_cfg, txt, count=1)

        bt_match = re.search(r"buildTypes\s*\{", txt)
        if bt_match:
            head = txt[: bt_match.end()]
            tail = txt[bt_match.end() :]
            if 'signingConfigs.getByName("debug")' in tail:
                tail = tail.replace(
                    'signingConfigs.getByName("debug")',
                    'if (keystorePropertiesFile.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")',
                    1,
                )
            elif 'signingConfigs.getByName("release")' not in tail:
                tail = re.sub(
                    r"(release\s*\{)",
                    r'\1\n            signingConfig = signingConfigs.getByName("release")',
                    tail,
                    count=1,
                )
            txt = head + tail
        kts_path.write_text(txt, encoding="utf-8")
        print(f"[signing] Configured Kotlin DSL release signing: {kts_path}")

    # Patch Groovy DSL (legacy Flutter template fallback)
    groovy_path = android_dir / "app" / "build.gradle"
    if groovy_path.exists():
        txt = groovy_path.read_text(encoding="utf-8")
        if "def keystoreProperties = new Properties()" not in txt:
            loader = (
                "def keystoreProperties = new Properties()\n"
                "def keystorePropertiesFile = rootProject.file('key.properties')\n"
                "if (keystorePropertiesFile.exists()) {\n"
                "    keystoreProperties.load(new FileInputStream(keystorePropertiesFile))\n"
                "}\n\n"
            )
            txt = loader + txt
        if "signingConfigs {" not in txt:
            sc = (
                "\n    signingConfigs {\n"
                "        release {\n"
                "            keyAlias keystoreProperties['keyAlias']\n"
                "            keyPassword keystoreProperties['keyPassword']\n"
                "            storeFile keystoreProperties['storeFile'] ? file(keystoreProperties['storeFile']) : null\n"
                "            storePassword keystoreProperties['storePassword']\n"
                "        }\n"
                "    }\n"
                "    buildTypes {"
            )
            txt = re.sub(r"([ \t]*buildTypes\s*\{)", sc, txt, count=1)
        txt = txt.replace(
            "signingConfig = signingConfigs.debug",
            "signingConfig = keystorePropertiesFile.exists() ? signingConfigs.release : signingConfigs.debug",
            1,
        ).replace(
            "signingConfig signingConfigs.debug",
            "signingConfig keystorePropertiesFile.exists() ? signingConfigs.release : signingConfigs.debug",
            1,
        )
        groovy_path.write_text(txt, encoding="utf-8")
        print(f"[signing] Configured Groovy release signing: {groovy_path}")

    try:
        res = subprocess.run(
            [
                "keytool",
                "-list",
                "-v",
                "-keystore",
                str(ks_file),
                "-alias",
                key_alias,
                "-storepass",
                ks_pass,
            ],
            capture_output=True,
            text=True,
            timeout=15,
        )
        if res.returncode == 0:
            for line in res.stdout.splitlines():
                if any(k in line for k in ("Alias name:", "SHA1:", "SHA256:")):
                    print("[signing]", line.strip())
        else:
            print("[signing] WARNING: keytool check failed:", (res.stderr or res.stdout).strip())
            return 1
    except FileNotFoundError:
        print("[signing] keytool not available on runner to verify fingerprint.")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
