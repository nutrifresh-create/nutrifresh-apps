import { execSync } from "node:child_process";
import { mkdirSync, writeFileSync, readFileSync, existsSync } from "node:fs";
import { resolve } from "node:path";

const ROOT = resolve(process.cwd());
const VENDOR = resolve(ROOT, "web", "vendor");
const FA_CSS_DIR = resolve(VENDOR, "fa", "css");
const FA_FONTS_DIR = resolve(VENDOR, "fa", "webfonts");

mkdirSync(FA_CSS_DIR, { recursive: true });
mkdirSync(FA_FONTS_DIR, { recursive: true });

async function downloadFile(urls, destPath, label) {
  let lastErr = null;
  for (const url of urls) {
    try {
      const res = await fetch(url, { redirect: "follow" });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const buf = Buffer.from(await res.arrayBuffer());
      if (buf.length < 500) throw new Error(`File too small (${buf.length} B)`);
      writeFileSync(destPath, buf);
      console.log(`[vendor] OK ${label} <- ${url} (${buf.length.toLocaleString()} B)`);
      return true;
    } catch (err) {
      lastErr = err;
      console.warn(`[vendor] Retry ${label} (${url}): ${err.message}`);
    }
  }
  throw new Error(`Failed downloading ${label}: ${lastErr?.message || "unknown"}`);
}

async function main() {
  console.log("[vendor] 1/4 Building official Tailwind CSS v3 (minified) -> web/vendor/tailwind.min.css");
  execSync(
    "npx --yes tailwindcss@3.4.17 -c tailwind.config.js -i src/tailwind.input.css -o web/vendor/tailwind.min.css --minify",
    { stdio: "inherit", cwd: ROOT }
  );

  console.log("[vendor] 2/4 Downloading official @supabase/supabase-js@2 UMD -> web/vendor/supabase.min.js");
  await downloadFile(
    [
      "https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/dist/umd/supabase.min.js",
      "https://unpkg.com/@supabase/supabase-js@2/dist/umd/supabase.min.js"
    ],
    resolve(VENDOR, "supabase.min.js"),
    "supabase.min.js"
  );

  console.log("[vendor] 3/4 Downloading official qrcode-generator@1.4.4 -> web/vendor/qrcode.min.js");
  await downloadFile(
    [
      "https://cdn.jsdelivr.net/npm/qrcode-generator@1.4.4/qrcode.min.js",
      "https://unpkg.com/qrcode-generator@1.4.4/qrcode.min.js"
    ],
    resolve(VENDOR, "qrcode.min.js"),
    "qrcode.min.js"
  );

  console.log("[vendor] 4/4 Downloading official FontAwesome 6.4.0 CSS + WOFF2 -> web/vendor/fa/");
  const faCssDest = resolve(FA_CSS_DIR, "all.min.css");
  await downloadFile(
    [
      "https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.4.0/css/all.min.css",
      "https://cdn.jsdelivr.net/npm/@fortawesome/fontawesome-free@6.4.0/css/all.min.css"
    ],
    faCssDest,
    "fa/css/all.min.css"
  );
  // Mark local FA ready so HTML head fallback skips CDN
  const faCss = readFileSync(faCssDest, "utf8");
  if (!faCss.includes("--nf-fa-local:1")) {
    writeFileSync(faCssDest, faCss + "\n:root{--nf-fa-local:1}\n", "utf8");
  }

  for (const wf of ["fa-solid-900.woff2", "fa-regular-400.woff2", "fa-brands-400.woff2"]) {
    await downloadFile(
      [
        `https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.4.0/webfonts/${wf}`,
        `https://cdn.jsdelivr.net/npm/@fortawesome/fontawesome-free@6.4.0/webfonts/${wf}`
      ],
      resolve(FA_FONTS_DIR, wf),
      `fa/webfonts/${wf}`
    );
  }

  console.log("[vendor] ALL offline vendor assets built cleanly!");
}

main().catch((err) => {
  console.error("[vendor] ERROR:", err);
  process.exit(1);
});
