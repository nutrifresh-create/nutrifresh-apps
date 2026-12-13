#!/usr/bin/env node
/**
 * =========================================================================
 * NUTRIFRESH SMART WA AUTO-SENDER v1.0 (ANTI-BLOKIR META)
 * =========================================================================
 * 7 Lapis Perlindungan Anti-Blokir:
 *  1. Browser Chrome Asli & Profil Persisten (bukan API bot ilegal / headless)
 *  2. Spintax & Variasi Kalimat Otomatis (sidik jari tiap pesan berbeda)
 *  3. Simulasi Kecepatan Ketik Manusia (35-85 ms/karakter, jeda antar baris)
 *  4. Jeda Acak Manusiawi (32-68 detik antar pelanggan)
 *  5. Istirahat Panjang (Coffee Break 3-5 menit tiap 10 pesan)
 *  6. Warm-Up 3 Hari (18/hari -> 40/hari) + Jam Tenang (tidak kirim 21.00-07.00)
 *  7. Circuit Breaker (STOP otomatis jika gagal 3x berturut-turut atau WA logout)
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { createClient } from "@supabase/supabase-js";
import { chromium } from "playwright";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const CONFIG_PATH = path.join(__dirname, "config.json");
const STATE_PATH = path.join(__dirname, ".sender-state.json");
const OPTOUT_PATH = path.join(__dirname, "optout.json");
const CHROME_PROFILE_DIR = path.join(__dirname, ".wa-chrome-profile");

function loadJson(filePath, fallback) {
  try { return JSON.parse(fs.readFileSync(filePath, "utf-8")); } catch { return fallback; }
}
function saveJson(filePath, data) {
  fs.writeFileSync(filePath, JSON.stringify(data, null, 2), "utf-8");
}
function todayWibStr() {
  return new Date(Date.now() + 7 * 3600 * 1000).toISOString().slice(0, 10);
}
function currentWibHour() {
  return new Date(Date.now() + 7 * 3600 * 1000).getUTCHours();
}
function randInt(min, max) {
  return Math.floor(Math.random() * (max - min + 1)) + min;
}
function humanDelayMs(minSec, maxSec) {
  const u = (Math.random() + Math.random()) / 2;
  return Math.round((minSec + u * (maxSec - minSec)) * 1000);
}
function sleep(ms) {
  return new Promise((r) => setTimeout(r, ms));
}
function normalizePhone(raw) {
  let d = String(raw || "").replace(/\D/g, "");
  if (d.startsWith("0")) d = "62" + d.slice(1);
  else if (d.startsWith("8")) d = "62" + d;
  return d;
}
function resolveSpintax(text) {
  return String(text || "").replace(/\{([^{}]+)\}/g, (match, inner) => {
    if (!inner.includes("|")) return match;
    const parts = inner.split("|").map((s) => s.trim()).filter(Boolean);
    return parts.length > 0 ? parts[randInt(0, parts.length - 1)] : match;
  });
}
function applySmartVariation(rawMsg, customerName, enabled) {
  let msg = resolveSpintax(rawMsg).trim();
  if (!enabled) return msg;
  const h = currentWibHour();
  const timeGreet = h < 11 ? "pagi" : (h < 15 ? "siang" : (h < 18 ? "sore" : "malam"));
  const greetings = [
    `Halo Kak ${customerName}, selamat ${timeGreet}!`,
    `Assalamu'alaikum Kak ${customerName}, selamat ${timeGreet}.`,
    `Selamat ${timeGreet} Kak ${customerName}!`,
    `Hai Kak ${customerName}, semoga sehat selalu ya.`
  ];
  const closings = [
    "Kalau sedang tidak butuh info promo, balas STOP ya Kak.",
    "Terima kasih sudah jadi pelanggan setia NutriFresh!",
    "Semoga sehat & segar selalu ya Kak.",
    "Bisa langsung balas chat ini kalau mau pesan atau tanya stok hari ini."
  ];
  const firstLine = msg.split("\n")[0] || "";
  if (customerName && customerName !== "Pelanggan" && !firstLine.toLowerCase().includes(customerName.toLowerCase())) {
    msg = `${greetings[randInt(0, greetings.length - 1)]}\n\n${msg}`;
  }
  if (!/stop/i.test(msg)) {
    msg = `${msg}\n\n_${closings[randInt(0, closings.length - 1)]}_`;
  }
  return msg;
}
function getDailyLimit(cfg, state) {
  const firstDate = state.firstRunDate || todayWibStr();
  const diffDays = Math.floor((Date.parse(todayWibStr()) - Date.parse(firstDate)) / 86400000);
  if (diffDays < (cfg.warmupDays || 3)) {
    return Math.min(cfg.warmupDailyLimit || 18, cfg.dailyLimitMax || 40);
  }
  return cfg.dailyLimitMax || 40;
}
function isQuietHours(cfg) {
  const h = currentWibHour();
  const start = Number(cfg.quietHoursStart ?? 21);
  const end = Number(cfg.quietHoursEnd ?? 7);
  if (start > end) return h >= start || h < end;
  return h >= start && h < end;
}
async function humanTypeMessage(page, boxLocator, messageText) {
  await boxLocator.click();
  await sleep(randInt(250, 500));
  const lines = String(messageText || "").split("\n");
  for (let i = 0; i < lines.length; i++) {
    if (lines[i].length > 0) {
      await page.keyboard.type(lines[i], { delay: randInt(35, 85) });
    }
    if (i < lines.length - 1) {
      await page.keyboard.down("Shift");
      await page.keyboard.press("Enter");
      await page.keyboard.up("Shift");
      await sleep(randInt(180, 420));
    }
  }
}

async function main() {
  console.log("==============================================================");
  console.log("  NUTRIFRESH SMART WA AUTO-SENDER (ANTI-BLOKIR META)");
  console.log("==============================================================");

  const cfg = loadJson(CONFIG_PATH, null);
  if (!cfg || !cfg.supabaseUrl || !cfg.supabaseServiceRoleKey || cfg.supabaseServiceRoleKey.includes("TEMPEL_")) {
    console.error("\n[STOP] File config.json belum diisi supabaseServiceRoleKey!");
    console.error("Buka config.json lalu isi Service Role Key dari Supabase Dashboard -> Settings -> API.\n");
    process.exit(1);
  }

  const state = loadJson(STATE_PATH, { firstRunDate: todayWibStr(), sentByDate: {} });
  if (!state.firstRunDate) state.firstRunDate = todayWibStr();
  saveJson(STATE_PATH, state);

  const sb = createClient(cfg.supabaseUrl, cfg.supabaseServiceRoleKey, { auth: { persistSession: false } });

  console.log("[1/3] Membuka Chrome WhatsApp Web (sesi tersimpan otomatis)...");
  const context = await chromium.launchPersistentContext(CHROME_PROFILE_DIR, {
    headless: false,
    channel: "chrome",
    viewport: { width: 1180, height: 820 },
    args: ["--disable-blink-features=AutomationControlled"]
  }).catch(async () => {
    return await chromium.launchPersistentContext(CHROME_PROFILE_DIR, {
      headless: false,
      viewport: { width: 1180, height: 820 },
      args: ["--disable-blink-features=AutomationControlled"]
    });
  });

  const page = context.pages()[0] || await context.newPage();
  await page.goto("https://web.whatsapp.com", { waitUntil: "domcontentloaded" });

  console.log("[2/3] Menunggu WhatsApp Web siap... (Jika baru pertama kali, silakan scan QR di jendela Chrome)");
  await page.waitForSelector('div[aria-label="Chat list"], #pane-side, div[data-testid="chat-list"]', { timeout: 180000 });
  console.log("[3/3] WhatsApp Web TERHUBUNG! Memantau antrean dari NutriFresh POS...\n");

  let consecutiveErrors = 0;
  let sentInSession = 0;

  while (true) {
    try {
      const today = todayWibStr();
      const sentToday = Number(state.sentByDate[today] || 0);
      const dailyLimit = getDailyLimit(cfg, state);

      if (isQuietHours(cfg)) {
        console.log(`[JEDA JAM TENANG] Di luar jam operasional (${cfg.quietHoursEnd}:00-${cfg.quietHoursStart}:00 WIB). Cek lagi 5 menit...`);
        await sleep(5 * 60 * 1000);
        continue;
      }
      if (sentToday >= dailyLimit) {
        console.log(`[BATAS AMAN HARIAN TERCAPAI] Sudah mengirim ${sentToday}/${dailyLimit} pesan hari ini. Menunggu besok agar akun WA 100% aman...`);
        await sleep(10 * 60 * 1000);
        continue;
      }

      const { data: rows, error } = await sb
        .from("nf_wa_broadcast_queue")
        .select("*")
        .eq("tenant_id", cfg.tenantId || "nutrifresh")
        .eq("status", "pending")
        .order("created_at", { ascending: true })
        .limit(1);

      if (error) {
        console.warn("[DB Warning]", error.message);
        await sleep((cfg.pollIntervalSec || 15) * 1000);
        continue;
      }
      if (!rows || rows.length === 0) {
        await sleep((cfg.pollIntervalSec || 15) * 1000);
        continue;
      }

      const job = rows[0];
      const phone = normalizePhone(job.phone);
      const optout = loadJson(OPTOUT_PATH, { phones: [] });
      const optSet = new Set((optout.phones || []).map(normalizePhone));

      if (!phone || phone.length < 10 || optSet.has(phone)) {
        const reason = optSet.has(phone) ? "Pelanggan masuk daftar Opt-Out (STOP)" : "Nomor WA tidak valid";
        await sb.from("nf_wa_broadcast_queue").update({ status: "skipped", error_msg: reason, updated_at: new Date().toISOString() }).eq("tenant_id", job.tenant_id).eq("id", job.id);
        console.log(`[LEWATI] ${job.customer_name} (${phone}): ${reason}`);
        continue;
      }

      await sb.from("nf_wa_broadcast_queue").update({ status: "sending", updated_at: new Date().toISOString() }).eq("tenant_id", job.tenant_id).eq("id", job.id);

      const finalMsg = applySmartVariation(job.message_text, job.customer_name, cfg.addSmartVariation !== false);
      console.log(`\n[MENGIRIM ${sentToday + 1}/${dailyLimit}] ${job.customer_name} (${phone})...`);

      await page.goto(`https://web.whatsapp.com/send?phone=${phone}`, { waitUntil: "domcontentloaded" });

      const resultRace = await Promise.race([
        page.waitForSelector('footer div[contenteditable="true"][role="textbox"]', { timeout: 35000 }).then(() => "READY"),
        page.waitForSelector('div[data-animate-modal-popup="true"]', { timeout: 35000 }).then(() => "MODAL")
      ]).catch(() => "TIMEOUT");

      if (resultRace !== "READY") {
        const errText = resultRace === "MODAL" ? "Nomor tidak terdaftar di WhatsApp" : "Timeout membuka chat WhatsApp Web";
        await sb.from("nf_wa_broadcast_queue").update({ status: "failed", error_msg: errText, updated_at: new Date().toISOString() }).eq("tenant_id", job.tenant_id).eq("id", job.id);
        console.warn(`[GAGAL] ${job.customer_name}: ${errText}`);
        if (resultRace === "TIMEOUT") {
          consecutiveErrors++;
          if (consecutiveErrors >= (cfg.maxConsecutiveErrors || 3)) {
            console.error("\n[CIRCUIT BREAKER AKTIF] Gagal 3x berturut-turut! Program berhenti otomatis demi keamanan akun WA toko.");
            break;
          }
        }
        await sleep(randInt(8000, 15000));
        continue;
      }

      await sleep(randInt(1200, 2800));
      const inputBox = page.locator('footer div[contenteditable="true"][role="textbox"]').first();
      await humanTypeMessage(page, inputBox, finalMsg);
      await sleep(randInt(500, 1100));
      await page.keyboard.press("Enter");
      await sleep(randInt(2500, 4000));

      await sb.from("nf_wa_broadcast_queue").update({
        status: "sent",
        sent_at: new Date().toISOString(),
        error_msg: "",
        updated_at: new Date().toISOString()
      }).eq("tenant_id", job.tenant_id).eq("id", job.id);

      consecutiveErrors = 0;
      sentInSession++;
      state.sentByDate[today] = sentToday + 1;
      saveJson(STATE_PATH, state);
      console.log(`[TERKIRIM OK] ${job.customer_name} (${phone}) — Hari ini: ${state.sentByDate[today]}/${dailyLimit}`);

      if (sentInSession % (cfg.coffeeBreakEvery || 10) === 0) {
        const breakMs = humanDelayMs(cfg.coffeeBreakMinSec || 180, cfg.coffeeBreakMaxSec || 300);
        console.log(`[ISTIRAHAT AMAN] Sudah ${sentInSession} pesan. Jeda alami ${Math.round(breakMs / 1000)} detik sebelum lanjut...`);
        await sleep(breakMs);
      } else {
        const delayMs = humanDelayMs(cfg.minDelaySec || 32, cfg.maxDelaySec || 68);
        console.log(`[JEDA ANTI-BLOKIR] Menunggu ${Math.round(delayMs / 1000)} detik sebelum pelanggan berikutnya...`);
        await sleep(delayMs);
      }
    } catch (loopErr) {
      consecutiveErrors++;
      console.error("[ERROR]", loopErr?.message || loopErr);
      if (consecutiveErrors >= (cfg.maxConsecutiveErrors || 3)) {
        console.error("\n[CIRCUIT BREAKER AKTIF] Terlalu banyak error beruntun. Berhenti demi keamanan WA toko.");
        break;
      }
      await sleep(15000);
    }
  }
}

main().catch((err) => { console.error("Fatal error:", err); process.exit(1); });
