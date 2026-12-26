// =========================================================================
// NUTRIFRESH REVERSE WHATSAPP VERIFICATION EDGE FUNCTION (v170.0)
// - 100% Gratis (Inbound WA + Emoji Reaction unlimited, Text reply <= 1.000/bln)
// - Resmi Meta WhatsApp Cloud API (anti-banned, X-Hub-Signature-256 verified)
// - Menutup 100% celah pendaftaran nomor palsu, klaim member lama & reset PIN WA
// =========================================================================
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const VERSION = "v170.2";
const APP_OPEN_URL = "https://nutrifresh.my.id/open";
const DEFAULT_TENANT_ID = "nutrifresh";
const CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"; // Tanpa 0/O/1/I agar mudah dibaca

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

function jsonRes(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json; charset=utf-8" },
  });
}

function normalizePhone(raw: unknown): string {
  let d = String(raw ?? "").replace(/\D/g, "");
  if (!d) return "";
  if (d.startsWith("0")) d = "62" + d.slice(1);
  else if (d.startsWith("8")) d = "62" + d;
  return d;
}

function isValidIndoPhone(raw: unknown): boolean {
  const v = normalizePhone(raw);
  if (!/^628[1-9][0-9]{7,11}$/.test(v)) return false;
  const local = v.slice(2);
  if (/([0-9])\1{6,}/.test(local)) return false;
  if (
    local.includes("12345678") ||
    local.includes("23456789") ||
    local.includes("87654321") ||
    local.includes("98765432") ||
    local.includes("01234567")
  ) {
    return false;
  }
  return true;
}

function randomCode(prefix: string, len = 6): string {
  const bytes = new Uint8Array(len);
  crypto.getRandomValues(bytes);
  let out = "";
  for (let i = 0; i < len; i++) {
    out += CODE_ALPHABET[bytes[i] % CODE_ALPHABET.length];
  }
  return `${prefix}-${out}`;
}

function randomHex(numBytes = 24): string {
  const bytes = new Uint8Array(numBytes);
  crypto.getRandomValues(bytes);
  return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}

async function sha256Hex(input: string): Promise<string> {
  const data = new TextEncoder().encode(input);
  const digest = await crypto.subtle.digest("SHA-256", data);
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

function timingSafeEqualStr(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

async function verifyMetaSignature(
  rawBody: ArrayBuffer,
  headerSig: string | null,
  appSecret: string,
): Promise<boolean> {
  if (!headerSig || !appSecret) return false;
  const clean = headerSig.trim();
  if (!clean.startsWith("sha256=")) return false;
  const providedHex = clean.slice(7).toLowerCase();
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(appSecret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sigBuf = await crypto.subtle.sign("HMAC", key, rawBody);
  const expectedHex = Array.from(new Uint8Array(sigBuf), (b) =>
    b.toString(16).padStart(2, "0")
  ).join("");
  return timingSafeEqualStr(providedHex, expectedHex);
}

async function sendMetaReaction(
  phoneNumberId: string,
  accessToken: string,
  toPhone: string,
  wamid: string,
  emoji: string,
): Promise<void> {
  if (!phoneNumberId || !accessToken || !toPhone || !wamid) return;
  try {
    await fetch(`https://graph.facebook.com/v21.0/${encodeURIComponent(phoneNumberId)}/messages`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${accessToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        messaging_product: "whatsapp",
        recipient_type: "individual",
        to: toPhone,
        type: "reaction",
        reaction: { message_id: wamid, emoji },
      }),
    });
  } catch (err) {
    console.warn("[whatsapp-verify] reaction failed:", err);
  }
}

async function sendMetaTextReply(
  phoneNumberId: string,
  accessToken: string,
  toPhone: string,
  textBody: string,
): Promise<void> {
  if (!phoneNumberId || !accessToken || !toPhone || !textBody) return;
  try {
    await fetch(`https://graph.facebook.com/v21.0/${encodeURIComponent(phoneNumberId)}/messages`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${accessToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        messaging_product: "whatsapp",
        recipient_type: "individual",
        to: toPhone,
        type: "text",
        text: { preview_url: false, body: textBody },
      }),
    });
  } catch (err) {
    console.warn("[whatsapp-verify] text reply failed:", err);
  }
}

async function sendMetaCtaReply(
  phoneNumberId: string,
  accessToken: string,
  toPhone: string,
  headerText: string,
  bodyText: string,
  buttonLabel: string,
  targetUrl: string,
): Promise<void> {
  if (!phoneNumberId || !accessToken || !toPhone || !bodyText) return;
  try {
    const resp = await fetch(
      `https://graph.facebook.com/v21.0/${encodeURIComponent(phoneNumberId)}/messages`,
      {
        method: "POST",
        headers: {
          Authorization: `Bearer ${accessToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          messaging_product: "whatsapp",
          recipient_type: "individual",
          to: toPhone,
          type: "interactive",
          interactive: {
            type: "cta_url",
            header: { type: "text", text: headerText.slice(0, 60) },
            body: { text: bodyText },
            footer: { text: "NutriFresh • Segar Setiap Hari" },
            action: {
              name: "cta_url",
              parameters: {
                display_text: buttonLabel.slice(0, 20),
                url: targetUrl,
              },
            },
          },
        }),
      },
    );
    if (!resp.ok) {
      const errTxt = await resp.text().catch(() => "");
      console.warn("[whatsapp-verify] cta_url fallback to text:", resp.status, errTxt);
      await sendMetaTextReply(
        phoneNumberId,
        accessToken,
        toPhone,
        `${headerText}\n\n${bodyText}\n${targetUrl}`,
      );
    }
  } catch (err) {
    console.warn("[whatsapp-verify] cta_url failed, fallback to text:", err);
    await sendMetaTextReply(
      phoneNumberId,
      accessToken,
      toPhone,
      `${headerText}\n\n${bodyText}\n${targetUrl}`,
    );
  }
}

async function resolveBotConfig(
  supabase: ReturnType<typeof createClient>,
  tenantId: string,
): Promise<{ enabled: boolean; botPhone: string; secretsReady: boolean }> {
  const envBot = normalizePhone(Deno.env.get("WA_BOT_PHONE") ?? "");
  const appSecret = (Deno.env.get("WA_APP_SECRET") ?? "").trim();
  const verifyTok = (Deno.env.get("WA_WEBHOOK_VERIFY_TOKEN") ?? "").trim();
  const secretsReady = appSecret.length >= 8 && verifyTok.length >= 6;

  let settingsEnabled: boolean | null = null;
  let settingsBot = "";
  try {
    const { data } = await supabase
      .from("nf_settings")
      .select("data")
      .eq("tenant_id", tenantId)
      .eq("id", "store_settings")
      .maybeSingle();
    const d = (data?.data ?? {}) as Record<string, unknown>;
    if (typeof d.waVerifyEnabled === "boolean") {
      settingsEnabled = d.waVerifyEnabled;
    }
    settingsBot = normalizePhone(d.waVerifyBotPhone ?? "");
  } catch (_) {}

  const botPhone = envBot || settingsBot;
  // Aktif hanya jika nomor bot tersedia + webhook secrets sudah terpasang, dan tidak dimatikan eksplisit di store_settings.
  const enabled =
    botPhone.length >= 10 &&
    secretsReady &&
    (settingsEnabled === null ? true : settingsEnabled);

  return { enabled, botPhone, secretsReady };
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }

  // =========================================================================
  // 1. META WEBHOOK HANDSHAKE (GET ?hub.mode=subscribe&hub.verify_token=...)
  // =========================================================================
  if (req.method === "GET") {
    const url = new URL(req.url);
    const mode = url.searchParams.get("hub.mode");
    const token = url.searchParams.get("hub.verify_token") ?? "";
    const challenge = url.searchParams.get("hub.challenge") ?? "";
    const expected = (Deno.env.get("WA_WEBHOOK_VERIFY_TOKEN") ?? "").trim();

    if (mode === "subscribe" && expected.length > 0 && timingSafeEqualStr(token, expected)) {
      return new Response(challenge, {
        status: 200,
        headers: { "Content-Type": "text/plain" },
      });
    }
    if (!mode) {
      return jsonRes({ ok: true, service: "nutrifresh-whatsapp-verify", version: VERSION });
    }
    return new Response("Forbidden", { status: 403 });
  }

  if (req.method !== "POST") {
    return jsonRes({ ok: false, error: "Method not allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (!supabaseUrl || !serviceKey) {
    return jsonRes({ ok: false, error: "Server Supabase tidak lengkap." }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const rawBuf = await req.arrayBuffer();
  const rawText = new TextDecoder().decode(rawBuf);
  let body: Record<string, unknown>;
  try {
    body = JSON.parse(rawText || "{}");
  } catch {
    return jsonRes({ ok: false, error: "Payload JSON tidak valid." }, 400);
  }

  // =========================================================================
  // 2. META CLOUD API INBOUND WEBHOOK (WAJIB X-Hub-Signature-256!)
  // =========================================================================
  const metaSig = req.headers.get("x-hub-signature-256");
  const isMetaWebhook =
    Boolean(metaSig) || body.object === "whatsapp_business_account";

  if (isMetaWebhook) {
    const appSecret = (Deno.env.get("WA_APP_SECRET") ?? "").trim();
    if (!appSecret) {
      return jsonRes({ ok: false, error: "WA_APP_SECRET belum diset." }, 503);
    }
    const validSig = await verifyMetaSignature(rawBuf, metaSig, appSecret);
    if (!validSig) {
      return jsonRes({ ok: false, error: "Tanda tangan webhook Meta tidak valid." }, 401);
    }

    const phoneNumberId = (Deno.env.get("WA_PHONE_NUMBER_ID") ?? "").trim();
    const accessToken = (Deno.env.get("WA_ACCESS_TOKEN") ?? "").trim();
    const sendTextReply = (Deno.env.get("WA_SEND_TEXT_REPLY") ?? "true").toLowerCase() !== "false";

    const entries = Array.isArray(body.entry) ? body.entry : [];
    for (const entry of entries) {
      const changes = Array.isArray((entry as Record<string, unknown>)?.changes)
        ? ((entry as Record<string, unknown>).changes as Array<Record<string, unknown>>)
        : [];
      for (const ch of changes) {
        const val = (ch?.value ?? {}) as Record<string, unknown>;
        const messages = Array.isArray(val.messages)
          ? (val.messages as Array<Record<string, unknown>>)
          : [];
        for (const msg of messages) {
          const sender = normalizePhone(msg.from);
          const wamid = String(msg.id ?? "");
          const txtObj = (msg.text ?? {}) as Record<string, unknown>;
          const txtBody = String(txtObj.body ?? "");
          if (!sender || !txtBody) continue;

          const match = txtBody.match(/\b(NF-(?:REG|RST|CHG)-[A-Z0-9]{6,10})\b/i);
          if (!match) continue;
          const code = match[1].toUpperCase();

          const { data: comp, error: compErr } = await supabase.rpc(
            "nf_wa_complete_verification",
            {
              p_code: code,
              p_sender_phone: sender,
              p_tenant_id: DEFAULT_TENANT_ID,
            },
          );
          if (compErr) {
            console.error("[whatsapp-verify] complete RPC error:", compErr.message);
            continue;
          }

          const res = (comp ?? {}) as Record<string, unknown>;
          if (res.ok === true) {
            // Reaksi emoji centang (100% gratis unlimited di Meta Cloud API!)
            await sendMetaReaction(phoneNumberId, accessToken, sender, wamid, "✅");
            if (sendTextReply) {
              const name = String(res.member_name ?? "Pelanggan");
              const purpose = String(res.purpose ?? "register");
              const headerText =
                purpose === "reset_pin"
                  ? "✅ PIN Baru NutriFresh Aktif"
                  : purpose === "change_phone"
                  ? "✅ Nomor WhatsApp Terverifikasi"
                  : "✅ Akun Member NutriFresh Aktif";
              const bodyText =
                purpose === "reset_pin"
                  ? `Halo ${name}! PIN baru Anda sudah aktif.\n\nKetuk tombol di bawah untuk langsung kembali ke aplikasi NutriFresh — akun Anda otomatis masuk.`
                  : purpose === "change_phone"
                  ? `Halo ${name}! Nomor WhatsApp akun member Anda sudah terverifikasi & diperbarui.\n\nKetuk tombol di bawah untuk kembali ke aplikasi NutriFresh.`
                  : `Halo ${name}! Nomor WhatsApp Anda sudah terverifikasi.\n\nKetuk tombol di bawah untuk langsung masuk ke aplikasi NutriFresh!`;
              await sendMetaCtaReply(
                phoneNumberId,
                accessToken,
                sender,
                headerText,
                bodyText,
                "Buka NutriFresh",
                APP_OPEN_URL,
              );
            }
          } else if (res.reason === "phone_mismatch") {
            await sendMetaReaction(phoneNumberId, accessToken, sender, wamid, "❌");
            if (sendTextReply) {
              await sendMetaTextReply(
                phoneNumberId,
                accessToken,
                sender,
                "❌ Verifikasi gagal: pesan dikirim dari nomor WhatsApp yang berbeda dengan nomor yang didaftarkan di aplikasi NutriFresh. Kirim kode dari nomor WA yang sama ya.",
              );
            }
          } else if (res.reason === "expired") {
            await sendMetaReaction(phoneNumberId, accessToken, sender, wamid, "⏱️");
            if (sendTextReply) {
              await sendMetaTextReply(
                phoneNumberId,
                accessToken,
                sender,
                "⏱️ Kode verifikasi sudah kedaluwarsa (lebih dari 10 menit). Silakan minta kode baru di aplikasi NutriFresh.",
              );
            }
          }
        }
      }
    }

    return jsonRes({ ok: true });
  }

  // =========================================================================
  // 3. CLIENT API DARI APLIKASI CUSTOMER (FLUTTER ANDROID / iOS / WEB)
  // =========================================================================
  const action = String(body.action ?? "").trim();
  const tenantId = String(body.tenant_id ?? DEFAULT_TENANT_ID).trim() || DEFAULT_TENANT_ID;

  if (action === "get_config") {
    const cfg = await resolveBotConfig(supabase, tenantId);
    return jsonRes({
      ok: true,
      version: VERSION,
      enabled: cfg.enabled,
      bot_phone: cfg.enabled ? cfg.botPhone : "",
      secrets_ready: cfg.secretsReady,
    });
  }

  if (action === "start_register" || action === "start_reset_pin") {
    const cfg = await resolveBotConfig(supabase, tenantId);
    if (!cfg.enabled || !cfg.botPhone) {
      return jsonRes(
        {
          ok: false,
          fallback_direct: true,
          error: "Verifikasi WhatsApp otomatis belum diaktifkan oleh toko.",
        },
        200,
      );
    }

    const phone = normalizePhone(body.phone);
    if (!isValidIndoPhone(phone)) {
      return jsonRes(
        {
          ok: false,
          error:
            "Nomor WhatsApp tidak valid atau terdeteksi palsu. Gunakan nomor HP Indonesia aktif (contoh: 0812xxxxxxxx).",
        },
        400,
      );
    }

    const pin = String(action === "start_reset_pin" ? body.new_pin ?? body.pin : body.pin ?? "").trim();
    if (!/^[0-9]{6}$/.test(pin)) {
      return jsonRes({ ok: false, error: "PIN harus tepat 6 digit angka." }, 400);
    }

    // Rate limit: maksimal 5 permintaan dalam 15 menit per nomor
    const fifteenMinAgo = new Date(Date.now() - 15 * 60 * 1000).toISOString();
    const { count: recentCount } = await supabase
      .from("nf_wa_verifications")
      .select("id", { count: "exact", head: true })
      .eq("tenant_id", tenantId)
      .eq("phone", phone)
      .gte("created_at", fifteenMinAgo);

    if ((recentCount ?? 0) >= 5) {
      return jsonRes(
        {
          ok: false,
          error: "Terlalu banyak percobaan verifikasi. Silakan tunggu 15 menit lalu coba lagi.",
        },
        429,
      );
    }

    // Cek keberadaan member di nf_members
    const { data: existingMember } = await supabase
      .from("nf_members")
      .select("id, phone, name, email, pin_hash")
      .eq("tenant_id", tenantId)
      .or(`phone.eq.${phone},id.eq.${phone}`)
      .limit(1)
      .maybeSingle();

    let payloadData: Record<string, unknown>;
    let isExistingClaim = false;

    if (action === "start_register") {
      const name = String(body.name ?? "").trim();
      const email = String(body.email ?? "").trim().toLowerCase();
      const address = String(body.address ?? "").trim();
      const addressNote = String(body.address_note ?? "").trim();

      if (name.length < 2) {
        return jsonRes({ ok: false, error: "Nama lengkap wajib diisi minimal 2 huruf." }, 400);
      }
      if (existingMember && existingMember.pin_hash) {
        return jsonRes(
          {
            ok: false,
            error:
              "Nomor WhatsApp ini sudah terdaftar. Silakan masuk dengan PIN 6 digit Anda atau klik Lupa PIN.",
          },
          409,
        );
      }
      if (existingMember) {
        isExistingClaim = true;
      }
      if (email) {
        if (!email.includes("@")) {
          return jsonRes({ ok: false, error: "Format email pemulihan tidak valid." }, 400);
        }
        const { data: emailOwner } = await supabase
          .from("nf_members")
          .select("id, phone")
          .eq("tenant_id", tenantId)
          .ilike("email", email)
          .neq("phone", phone)
          .limit(1)
          .maybeSingle();
        if (emailOwner) {
          return jsonRes(
            {
              ok: false,
              error:
                "Email ini sudah tertaut ke akun member lain. Gunakan tab Masuk atau Lupa PIN.",
            },
            409,
          );
        }
      }

      const { data: pinHash, error: hashErr } = await supabase.rpc("nf_wa_hash_pin", {
        p_pin: pin,
      });
      if (hashErr || !pinHash) {
        return jsonRes({ ok: false, error: "Gagal memproses PIN dengan aman." }, 500);
      }

      payloadData = {
        name,
        email,
        address,
        address_note: addressNote,
        pin_hash: String(pinHash),
      };
    } else {
      // start_reset_pin
      if (!existingMember) {
        return jsonRes(
          {
            ok: false,
            error: "Nomor WhatsApp ini belum terdaftar sebagai member NutriFresh.",
          },
          404,
        );
      }
      const { data: pinHash, error: hashErr } = await supabase.rpc("nf_wa_hash_pin", {
        p_pin: pin,
      });
      if (hashErr || !pinHash) {
        return jsonRes({ ok: false, error: "Gagal memproses PIN baru." }, 500);
      }
      payloadData = {
        name: existingMember.name ?? "Pelanggan",
        pin_hash: String(pinHash),
      };
    }

    const purpose = action === "start_reset_pin" ? "reset_pin" : "register";
    const code = randomCode(purpose === "reset_pin" ? "NF-RST" : "NF-REG", 6);
    const pollSecret = randomHex(24);
    const pollSecretHash = await sha256Hex(pollSecret);
    const expiresAt = new Date(Date.now() + 10 * 60 * 1000).toISOString();

    const { data: inserted, error: insErr } = await supabase
      .from("nf_wa_verifications")
      .insert({
        tenant_id: tenantId,
        purpose,
        phone,
        code,
        payload: payloadData,
        poll_secret_hash: pollSecretHash,
        status: "pending",
        expires_at: expiresAt,
      })
      .select("id")
      .single();

    if (insErr || !inserted?.id) {
      console.error("[whatsapp-verify] insert error:", insErr?.message || insErr);
      return jsonRes(
        { ok: false, error: "Gagal membuat sesi verifikasi WhatsApp. Coba lagi." },
        500,
      );
    }

    const waMessage =
      purpose === "reset_pin"
        ? `Halo NutriFresh, verifikasi reset PIN akun saya: ${code}`
        : `Halo NutriFresh, verifikasi pendaftaran akun saya: ${code}`;
    const waUrl = `https://wa.me/${cfg.botPhone}?text=${encodeURIComponent(waMessage)}`;

    return jsonRes({
      ok: true,
      verification_id: inserted.id,
      poll_secret: pollSecret,
      code,
      bot_phone: cfg.botPhone,
      wa_message: waMessage,
      wa_url: waUrl,
      expires_in_sec: 600,
      is_existing_claim: isExistingClaim,
    });
  }

  if (action === "start_change_phone") {
    const cfg = await resolveBotConfig(supabase, tenantId);
    if (!cfg.enabled || !cfg.botPhone) {
      return jsonRes(
        { ok: false, error: "Verifikasi WhatsApp otomatis belum aktif." },
        503,
      );
    }

    const currentPhone = normalizePhone(body.current_phone);
    const newPhone = normalizePhone(body.new_phone);
    const rawSession = String(body.session_token ?? "").trim();

    if (!currentPhone || rawSession.length < 8) {
      return jsonRes(
        { ok: false, error: "Sesi member tidak ditemukan. Silakan masuk ulang." },
        401,
      );
    }
    if (!isValidIndoPhone(newPhone)) {
      return jsonRes(
        {
          ok: false,
          error:
            "Nomor WhatsApp baru tidak valid atau terdeteksi palsu. Gunakan nomor HP Indonesia aktif (contoh: 0812xxxxxxxx).",
        },
        400,
      );
    }

    const { data: currentMember } = await supabase
      .from("nf_members")
      .select("id, phone, name")
      .eq("tenant_id", tenantId)
      .or(`phone.eq.${currentPhone},id.eq.${currentPhone}`)
      .limit(1)
      .maybeSingle();

    if (!currentMember?.id) {
      return jsonRes({ ok: false, error: "Data member tidak ditemukan." }, 404);
    }

    const sesTok = rawSession.startsWith("SES:") ? rawSession : `SES:${rawSession}`;
    const { data: sesOk } = await supabase.rpc("nf_verify_member_session", {
      p_member_id: currentMember.id,
      p_token: sesTok,
      p_tenant_id: tenantId,
    });
    if (sesOk !== true) {
      return jsonRes(
        { ok: false, error: "Sesi member habis. Silakan keluar lalu masuk ulang dulu." },
        401,
      );
    }

    // Pastikan nomor baru tidak dipakai oleh member lain
    const { data: conflict } = await supabase
      .from("nf_members")
      .select("id")
      .eq("tenant_id", tenantId)
      .or(`phone.eq.${newPhone},id.eq.${newPhone}`)
      .neq("id", currentMember.id)
      .limit(1)
      .maybeSingle();

    if (conflict?.id) {
      return jsonRes(
        {
          ok: false,
          error: "Nomor WhatsApp tersebut sudah terdaftar pada akun member lain.",
        },
        409,
      );
    }

    const fifteenMinAgo = new Date(Date.now() - 15 * 60 * 1000).toISOString();
    const { count: recentCount } = await supabase
      .from("nf_wa_verifications")
      .select("id", { count: "exact", head: true })
      .eq("tenant_id", tenantId)
      .eq("phone", newPhone)
      .gte("created_at", fifteenMinAgo);

    if ((recentCount ?? 0) >= 5) {
      return jsonRes(
        { ok: false, error: "Terlalu banyak percobaan. Tunggu 15 menit lalu coba lagi." },
        429,
      );
    }

    const code = randomCode("NF-CHG", 6);
    const pollSecret = randomHex(24);
    const pollSecretHash = await sha256Hex(pollSecret);
    const expiresAt = new Date(Date.now() + 10 * 60 * 1000).toISOString();

    const { data: inserted, error: insErr } = await supabase
      .from("nf_wa_verifications")
      .insert({
        tenant_id: tenantId,
        purpose: "register",
        phone: newPhone,
        code,
        payload: {
          action_type: "change_phone",
          member_id: currentMember.id,
          name: currentMember.name ?? "Pelanggan",
        },
        poll_secret_hash: pollSecretHash,
        status: "pending",
        expires_at: expiresAt,
      })
      .select("id")
      .single();

    if (insErr || !inserted?.id) {
      console.error("[whatsapp-verify] change_phone insert error:", insErr?.message || insErr);
      return jsonRes(
        { ok: false, error: "Gagal membuat sesi verifikasi WhatsApp. Coba lagi." },
        500,
      );
    }

    const isSamePhone = newPhone === normalizePhone(currentMember.phone);
    const waMessage = isSamePhone
      ? `Halo NutriFresh, verifikasi nomor WhatsApp akun saya: ${code}`
      : `Halo NutriFresh, konfirmasi ganti nomor WhatsApp akun saya: ${code}`;
    const waUrl = `https://wa.me/${cfg.botPhone}?text=${encodeURIComponent(waMessage)}`;

    return jsonRes({
      ok: true,
      verification_id: inserted.id,
      poll_secret: pollSecret,
      code,
      bot_phone: cfg.botPhone,
      wa_message: waMessage,
      wa_url: waUrl,
      expires_in_sec: 600,
    });
  }

  if (action === "check_status") {
    const verificationId = String(body.verification_id ?? "").trim();
    const pollSecret = String(body.poll_secret ?? "").trim();
    if (!verificationId || pollSecret.length < 16) {
      return jsonRes({ ok: false, error: "Parameter verifikasi tidak lengkap." }, 400);
    }

    const { data: rec } = await supabase
      .from("nf_wa_verifications")
      .select(
        "id, status, purpose, phone, poll_secret_hash, member_result, session_token, expires_at",
      )
      .eq("id", verificationId)
      .eq("tenant_id", tenantId)
      .maybeSingle();

    if (!rec) {
      return jsonRes({ ok: false, status: "not_found", error: "Sesi verifikasi tidak ditemukan." }, 404);
    }

    const providedHash = await sha256Hex(pollSecret);
    if (!timingSafeEqualStr(providedHash, String(rec.poll_secret_hash ?? ""))) {
      return jsonRes({ ok: false, error: "Token sesi verifikasi tidak valid." }, 403);
    }

    if (rec.status === "pending") {
      if (new Date(rec.expires_at).getTime() < Date.now()) {
        await supabase
          .from("nf_wa_verifications")
          .update({ status: "expired" })
          .eq("id", rec.id);
        return jsonRes({
          ok: true,
          status: "expired",
          error: "Waktu verifikasi habis (10 menit). Silakan minta kode baru.",
        });
      }
      return jsonRes({ ok: true, status: "pending" });
    }

    if (rec.status === "mismatch") {
      return jsonRes({
        ok: true,
        status: "mismatch",
        error:
          "Pesan dikirim dari nomor WhatsApp yang berbeda dengan nomor yang Anda masukkan. Kirim ulang kode dari nomor WhatsApp yang sesuai.",
      });
    }

    if (rec.status === "expired") {
      return jsonRes({
        ok: true,
        status: "expired",
        error: "Kode verifikasi sudah kedaluwarsa. Silakan ulangi pendaftaran/reset.",
      });
    }

    if (rec.status === "verified") {
      // Tandai consumed secara atomik agar token sesi hanya dapat diambil 1 kali!
      const { data: consumedRow } = await supabase
        .from("nf_wa_verifications")
        .update({ status: "consumed", session_token: null })
        .eq("id", rec.id)
        .eq("status", "verified")
        .select("id")
        .maybeSingle();

      if (!consumedRow) {
        return jsonRes({ ok: true, status: "consumed" });
      }

      const portal = (rec.member_result ?? {}) as Record<string, unknown>;
      return jsonRes({
        ok: true,
        status: "verified",
        purpose: rec.purpose,
        sessionToken: rec.session_token ?? "",
        member: portal.member ?? null,
        portal,
      });
    }

    return jsonRes({ ok: true, status: rec.status });
  }

  return jsonRes({ ok: false, error: "Aksi tidak dikenal." }, 400);
});
