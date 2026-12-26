// Supabase Edge Function: send-push (NutriFresh v160.21)
// Fitur lengkap + Security Hardening v160.21:
// 0. Health Ping (ping: true) & Pembersihan Fisik Media Storage (action: "cleanup_expired_media", Owner JWT)
// 0B. Pemulihan PIN Member via OTP Server-Side tanpa membocorkan email utuh (member_send_reset_otp / member_verify_reset_otp)
// 1. Direct Reply terverifikasi (action: "direct_reply")
// 2. Konfirmasi Pesanan Diterima oleh Pelanggan untuk Ojol/Maxim (action: "customer_confirm_received")
// 3. Dispatch Push Instan terautentikasi (action: "dispatch_order_push" — Staff JWT / Service Role / Customer Order Token)
// 4. Smart Shift-Aware Staff Routing (fix kolom req_type/req_date)
// 5. Database Webhook INSERT dari tabel public.nf_push_outbox (wajib Service Role Authorization)

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const ALLOWED_ORIGINS = new Set([
  "https://nutrifresh.my.id",
  "https://office.nutrifresh.my.id",
  "https://localhost",
  "http://localhost",
  "capacitor://localhost",
  "tauri://localhost",
  "http://tauri.localhost",
  "https://tauri.localhost",
]);

function getCorsHeaders(req: Request): Record<string, string> {
  const origin = String(req.headers.get("origin") || "").trim();
  let allowOrigin = "https://nutrifresh.my.id";
  if (ALLOWED_ORIGINS.has(origin) || /^https?:\/\/(localhost|127\.0\.0\.1)(:\d{1,5})?$/i.test(origin)) {
    allowOrigin = origin;
  }
  return {
    "Access-Control-Allow-Origin": allowOrigin,
    "Vary": "Origin",
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Content-Type": "application/json",
  };
}

function timingSafeEqualStr(a: string, b: string): boolean {
  const s1 = String(a || "");
  const s2 = String(b || "");
  if (!s1 || !s2) return false;
  const maxLen = Math.max(s1.length, s2.length);
  let diff = s1.length ^ s2.length;
  for (let i = 0; i < maxLen; i++) {
    diff |= (s1.charCodeAt(i % s1.length) ^ s2.charCodeAt(i % s2.length));
  }
  return diff === 0;
}

let cachedOAuthToken = "";
let cachedOAuthExp = 0;

function base64UrlEncode(input: Uint8Array | string): string {
  const bytes = typeof input === "string" ? new TextEncoder().encode(input) : input;
  let str = "";
  for (let i = 0; i < bytes.length; i++) str += String.fromCharCode(bytes[i]);
  return btoa(str).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function pemToArrayBuffer(pem: string): ArrayBuffer {
  const clean = pem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s+/g, "");
  const bin = atob(clean);
  const buf = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) buf[i] = bin.charCodeAt(i);
  return buf.buffer;
}

async function getGoogleAccessToken(sa: { client_email: string; private_key: string }): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedOAuthToken && now < cachedOAuthExp - 120) {
    return cachedOAuthToken;
  }
  const header = base64UrlEncode(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = base64UrlEncode(JSON.stringify({
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3500,
  }));
  const signingInput = `${header}.${claim}`;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToArrayBuffer(sa.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(signingInput));
  const jwt = `${signingInput}.${base64UrlEncode(new Uint8Array(sig))}`;

  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: `grant_type=urn:ietf:params:oauth:grant-type:jwt-bearer&assertion=${encodeURIComponent(jwt)}`,
  });
  const json = await res.json();
  if (!res.ok || !json.access_token) {
    throw new Error("Google OAuth2 failed: " + JSON.stringify(json));
  }
  cachedOAuthToken = json.access_token;
  cachedOAuthExp = now + 3500;
  return cachedOAuthToken;
}

function escapeTgHtml(str: unknown): string {
  return String(str ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function normPhone(raw: unknown): string {
  const d = String(raw || "").replace(/\D/g, "");
  if (!d) return "";
  if (d.startsWith("0")) return "62" + d.slice(1);
  if (d.startsWith("8")) return "62" + d;
  return d;
}

function maskEmail(email: string): string {
  const clean = String(email || "").trim().toLowerCase();
  const at = clean.indexOf("@");
  if (at <= 1) return "***";
  const local = clean.slice(0, at);
  const domain = clean.slice(at);
  if (local.length <= 2) return local.slice(0, 1) + "***" + domain;
  return local.slice(0, 2) + "*".repeat(Math.min(5, local.length - 2)) + domain;
}

function deriveBranchId(branchName: string, fallback = "cabang-1"): string {
  const raw = String(branchName || "").trim().toLowerCase();
  if (!raw) return fallback;
  const m = raw.match(/cabang[\s_-]*([a-z0-9]+)/i);
  if (m) return `cabang-${m[1]}`;
  if (/^[a-z0-9_-]{2,40}$/i.test(raw)) return raw;
  return fallback;
}

function isServiceRoleRequest(req: Request, serviceKey: string): boolean {
  if (!serviceKey) return false;
  const authHeader = req.headers.get("authorization") || req.headers.get("Authorization") || "";
  const token = authHeader.replace(/^Bearer\s+/i, "").trim();
  const apiKey = (req.headers.get("apikey") || "").trim();
  return timingSafeEqualStr(token, serviceKey) || timingSafeEqualStr(apiKey, serviceKey);
}

async function deriveReplyHmacKey(secret: string): Promise<CryptoKey> {
  const dedicated = (Deno.env.get("REPLY_TOKEN_SECRET") || "").trim();
  const seed = dedicated || `nf_reply_hmac_v2:${secret}`;
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(seed));
  return crypto.subtle.importKey(
    "raw",
    digest,
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
}

async function computeStaffReplyToken(secret: string, orderId: string, staffRole: string, expUnix?: number): Promise<string> {
  if (!secret || !orderId) return "";
  const exp = expUnix ?? (Math.floor(Date.now() / 1000) + 48 * 3600);
  const key = await deriveReplyHmacKey(secret);
  const sig = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(`nf_reply_v2:${orderId}:${staffRole}:${exp}`));
  const hex = Array.from(new Uint8Array(sig)).map((b) => b.toString(16).padStart(2, "0")).join("");
  return `STF2.${exp}.${hex.slice(0, 24).toUpperCase()}`;
}

async function verifyStaffReplyToken(secret: string, orderId: string, staffRole: string, token: string, orderIsActive: boolean): Promise<boolean> {
  if (!secret || !orderId || !token || !orderIsActive) return false;
  const tok = token.trim().toUpperCase();
  // Format baru ber-TTL 48 jam: STF2.<expUnix>.<24HEX>
  if (tok.startsWith("STF2.")) {
    const parts = tok.split(".");
    if (parts.length !== 3) return false;
    const exp = parseInt(parts[1], 10);
    if (!Number.isFinite(exp) || exp < Math.floor(Date.now() / 1000)) return false;
    const expected = await computeStaffReplyToken(secret, orderId, staffRole, exp);
    return timingSafeEqualStr(tok, expected);
  }
  // Kompatibilitas sementara (hanya untuk notifikasi lama pada order yang masih aktif!)
  if (tok.startsWith("STF-")) {
    const key = await crypto.subtle.importKey(
      "raw",
      new TextEncoder().encode(secret),
      { name: "HMAC", hash: "SHA-256" },
      false,
      ["sign"],
    );
    const sig = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(`nf_reply:${orderId}:${staffRole}`));
    const hex = Array.from(new Uint8Array(sig)).map((b) => b.toString(16).padStart(2, "0")).join("");
    return timingSafeEqualStr(tok, "STF-" + hex.slice(0, 24).toUpperCase());
  }
  return false;
}

async function verifyAuthenticatedStaff(sb: any, req: Request, tenantId: string): Promise<{ ok: boolean; email: string; isOwner: boolean; name: string }> {
  if (!sb) return { ok: false, email: "", isOwner: false, name: "" };
  const authHeader = req.headers.get("authorization") || req.headers.get("Authorization") || "";
  const jwt = authHeader.replace(/^Bearer\s+/i, "").trim();
  if (!jwt) return { ok: false, email: "", isOwner: false, name: "" };
  try {
    const { data: userRes, error: userErr } = await sb.auth.getUser(jwt);
    const email = String(userRes?.user?.email || "").trim().toLowerCase();
    if (userErr || !email) return { ok: false, email: "", isOwner: false, name: "" };
    const [empRes, srRes, secRes] = await Promise.all([
      sb.from("nf_employees").select("id, name, email, role, status, data").eq("tenant_id", tenantId),
      sb.from("nf_staff_roles").select("email, active").eq("tenant_id", tenantId),
      sb.from("nf_settings").select("data").eq("tenant_id", tenantId).eq("id", "security_config").limit(1),
    ]);
    const ownerEmail = String(secRes.data?.[0]?.data?.ownerEmail || "").trim().toLowerCase();
    if (ownerEmail && email === ownerEmail) {
      return { ok: true, email, isOwner: true, name: "Owner NutriFresh" };
    }
    const emp = (empRes.data || []).find((e: any) =>
      String(e.email || e.data?.email || "").trim().toLowerCase() === email &&
      String(e.status || e.data?.status || "Aktif") !== "Non-Aktif"
    );
    if (emp) {
      return { ok: true, email, isOwner: false, name: String(emp.name || emp.data?.name || email.split("@")[0]) };
    }
    const sr = (srRes.data || []).find((r: any) =>
      String(r.email || "").trim().toLowerCase() === email && r.active !== false
    );
    if (sr) {
      return { ok: true, email, isOwner: false, name: email.split("@")[0] };
    }
    return { ok: false, email, isOwner: false, name: "" };
  } catch (_) {
    return { ok: false, email: "", isOwner: false, name: "" };
  }
}

function getTodayWibDateStr(): string {
  const nowWib = new Date(Date.now() + 7 * 3600 * 1000);
  return nowWib.toISOString().slice(0, 10);
}

function formatRp(n: number): string {
  return "Rp " + Math.round(Number(n) || 0).toLocaleString("id-ID");
}

function getOrderStep(status: string): number {
  const s = String(status || "").trim();
  if (s === "Selesai" || s.startsWith("Terkirim") || s.startsWith("Pesanan Diterima")) return 5;
  if (
    s.startsWith("Diantar") ||
    ["Siap Diambil", "Siap Ambil/Kirim", "Disetujui — Siap Kirim", "Disetujui — Siap Diambil", "Siap Diambil Kurir"].includes(s)
  ) return 4;
  if (["Menunggu Pembayaran", "Menunggu Persetujuan", "Menunggu Verifikasi Bayar"].includes(s)) return 3;
  if (["Sedang Ditimbang", "PO Sedang Dirakit", "Sedang Dirakit", "PO Selesai Dirakit", "Selesai Dirakit"].includes(s)) return 2;
  return 1;
}

function buildItemsSummary(oData: Record<string, unknown>): string {
  const arr = (Array.isArray(oData.weighedItems) && oData.weighedItems.length > 0)
    ? oData.weighedItems
    : (Array.isArray(oData.items) ? oData.items : []);
  if (!Array.isArray(arr) || arr.length === 0) return "Pesanan buah segar NutriFresh";
  const parts = arr.slice(0, 3).map((it: any) => {
    const nm = String(it?.name || "Buah").replace("[OBRAL]", "").trim();
    const qty = Number(it?.qty) || 1;
    const unit = String(it?.unit || "");
    if (unit === "Gram" && qty >= 1000) return `${(qty / 1000).toFixed(qty % 1000 === 0 ? 0 : 1)} Kg ${nm}`;
    return `${qty}${unit === "Gram" ? "g" : (unit ? " " + unit : "x")} ${nm}`;
  });
  if (arr.length > 3) parts.push(`+${arr.length - 3} item`);
  return parts.join(", ");
}

async function fetchOrderJson(sb: any, orderId: string, tenantId = "nutrifresh"): Promise<{ id: string; data: Record<string, unknown> } | null> {
  if (!sb || !orderId) return null;
  const cleanId = String(orderId).replace(/^#/, "").trim();
  if (!/^[A-Za-z0-9_-]{3,64}$/.test(cleanId)) return null;
  const cols = "id, order_code, receipt_token, customer_name, customer_phone, delivery_mode, order_status, estimated_total, final_total, shipping_fee, data";
  let { data } = await sb
    .from("nf_online_orders")
    .select(cols)
    .eq("tenant_id", tenantId)
    .eq("id", cleanId)
    .limit(1);
  if (!data || data.length === 0) {
    const resCode = await sb
      .from("nf_online_orders")
      .select(cols)
      .eq("tenant_id", tenantId)
      .eq("order_code", cleanId)
      .limit(1);
    data = resCode.data;
  }
  if (!data || data.length === 0) return null;
  const row = data[0];
  const merged: Record<string, unknown> = {
    ...(row.data && typeof row.data === "object" ? row.data : {}),
    id: row.id,
    orderCode: row.order_code || row.data?.orderCode || row.id,
    receiptToken: row.receipt_token || row.data?.receiptToken || "",
    customerName: row.customer_name || row.data?.customerName || "Pelanggan",
    customerPhone: row.customer_phone || row.data?.customerPhone || "",
    deliveryMode: row.delivery_mode || row.data?.deliveryMode || "Kirim ke Rumah",
    orderStatus: row.order_status || row.data?.orderStatus || "Menunggu Timbang",
    estimatedTotal: row.estimated_total ?? row.data?.estimatedTotal ?? 0,
    finalTotal: row.final_total ?? row.data?.finalTotal ?? 0,
    shippingFee: row.shipping_fee ?? row.data?.shippingFee ?? 0,
  };
  return { id: row.id, data: merged };
}

async function populateOrderEnrichment(
  fcmData: Record<string, string>,
  ordId: string,
  oData: Record<string, unknown>,
  targetRole: string,
  isChat: boolean,
  fallbackBody: string,
  serviceKey = "",
) {
  const status = String(oData.orderStatus || oData.order_status || "Menunggu Timbang");
  const grand = (Number(oData.finalTotal) || Number(oData.estimatedTotal) || 0) + (Number(oData.shippingFee) || 0);
  let rTok = String(oData.receiptToken || oData.receipt_token || "");
  if ((targetRole === "pos" || targetRole === "staff") && serviceKey) {
    const replyRole = targetRole === "staff" ? "courier" : "store";
    rTok = await computeStaffReplyToken(serviceKey, ordId, replyRole);
  }
  fcmData.order_id = ordId;
  fcmData.order_code = String(oData.orderCode || oData.order_code || ordId);
  fcmData.order_status = status;
  fcmData.step = String(getOrderStep(status));
  fcmData.items_summary = buildItemsSummary(oData);
  fcmData.total_text = formatRp(grand);
  fcmData.receipt_token = rTok;
  fcmData.customer_name = String(oData.customerName || oData.customer_name || "Pelanggan");
  fcmData.courier_name = String(oData.courierName || oData.courier_name || "");
  fcmData.delivery_mode = String(oData.deliveryMode || oData.delivery_mode || "Kirim ke Rumah");

  if (isChat) {
    const chats = Array.isArray(oData.orderChat) ? oData.orderChat : [];
    const lastMsg = chats.length > 0 ? chats[chats.length - 1] : null;
    if (!fcmData.sender_name) {
      fcmData.sender_name = String(lastMsg?.name || (targetRole === "customer" ? "Toko NutriFresh" : fcmData.customer_name));
    }
    if (!fcmData.chat_text) {
      fcmData.chat_text = String(lastMsg?.text || fallbackBody);
    }
  }
}

function parseRoleList(emp: any): string[] {
  const rawArr = Array.isArray(emp?.roles) ? emp.roles : (Array.isArray(emp?.data?.roles) ? emp.data.roles : []);
  const rawStr = String(emp?.role || emp?.data?.role || "");
  const parts = rawArr.length > 0 ? rawArr : rawStr.split(/[,\n|;]+/);
  return parts.map((x: any) => String(x || "").trim().toLowerCase()).filter(Boolean);
}

/**
 * Smart Shift-Aware Staff Notification Routing (v155.0):
 * - Owner & Kepala Toko: SELALU menerima notifikasi operasional (meski sedang libur/di rumah).
 * - Kasir & Kurir: Menerima HANYA saat sedang bertugas hari ini (sudah Absen Masuk & belum Pulang, tidak Izin/Cuti)
 *   atau menyalakan sakelar "Siaga Antar".
 * - Fallback otomatis bila semua kurir libur/izin -> kirim ke semua staf yang sedang bertugas + Siaga Antar + Kepala Toko.
 */
async function resolveEligibleStaffEmails(
  sb: any,
  tenantId: string,
  assignedEmail: string,
  routingMode: string,
): Promise<string[] | null> {
  if (!sb) return null;
  try {
    const todayWib = getTodayWibDateStr();
    const nowMs = Date.now();
    const maxShiftMs = 14 * 3600 * 1000;

    const [empRes, attRes, hrRes, secRes] = await Promise.all([
      sb.from("nf_employees").select("id, name, email, role, status, data").eq("tenant_id", tenantId),
      sb.from("nf_attendance").select("id, employee_id, employee_name, date_str, clock_in_time, clock_out_time, data").eq("tenant_id", tenantId).eq("date_str", todayWib),
      sb.from("nf_office_hr_requests").select("id, emp_name, req_type, status, req_date, data").eq("tenant_id", tenantId).eq("status", "Disetujui"),
      sb.from("nf_settings").select("data").eq("tenant_id", tenantId).eq("id", "security_config").limit(1),
    ]);

    const emps = (empRes.data || []).filter((e: any) => {
      const st = String(e.status || e.data?.status || "Aktif");
      return st !== "Non-Aktif";
    });
    const ownerEmail = String(secRes.data?.[0]?.data?.ownerEmail || "").trim().toLowerCase();

    // Always eligible: Owner & Kepala Toko
    const alwaysEmails = new Set<string>();
    if (ownerEmail) alwaysEmails.add(ownerEmail);

    // If POS explicitly assigned a specific staff member, route to that staff + Owner & Kepala Toko
    const cleanAssigned = String(assignedEmail || "").trim().toLowerCase();

    // Check who is on approved leave (Cuti/Izin/Sakit) today
    const onLeaveNames = new Set<string>();
    const onLeaveEmails = new Set<string>();
    for (const r of (hrRes.data || [])) {
      const t = String(r.req_type || r.data?.type || "").toLowerCase();
      if (!["cuti", "izin", "sakit"].some((k) => t.includes(k))) continue;
      const startDate = String(r.req_date || r.data?.date || "").slice(0, 10);
      const endDate = String(r.data?.endDate || startDate).slice(0, 10);
      if (startDate && todayWib >= startDate && todayWib <= (endDate || startDate)) {
        const nm = String(r.emp_name || r.data?.empName || "").trim().toLowerCase();
        const em = String(r.data?.empEmail || "").trim().toLowerCase();
        if (nm) onLeaveNames.add(nm);
        if (em) onLeaveEmails.add(em);
      }
    }

    // Check who is currently clocked-in & not clocked-out today (within 14h safety window)
    const onDutyEmpIds = new Set<string>();
    const onDutyNames = new Set<string>();
    let totalClockInsToday = 0;
    for (const a of (attRes.data || [])) {
      const cin = a.clock_in_time || a.data?.clockInTime;
      const cout = a.clock_out_time || a.data?.clockOutTime;
      if (!cin) continue;
      totalClockInsToday++;
      if (cout) continue;
      const cinMs = Date.parse(String(cin));
      if (!Number.isNaN(cinMs) && (nowMs - cinMs) > maxShiftMs) continue;
      if (a.employee_id) onDutyEmpIds.add(String(a.employee_id));
      const nm = String(a.employee_name || a.data?.employeeName || "").trim().toLowerCase();
      if (nm) onDutyNames.add(nm);
    }

    const onDutyKurirEmails = new Set<string>();
    const onDutyKasirEmails = new Set<string>();
    const onDutyAllEmails = new Set<string>();
    const standbyEmails = new Set<string>();
    const fallbackKurirEmails = new Set<string>();

    for (const e of emps) {
      const email = String(e.email || e.data?.email || "").trim().toLowerCase();
      if (!email) continue;
      const nameLow = String(e.name || e.data?.name || "").trim().toLowerCase();
      const roles = parseRoleList(e);
      const roleJoined = roles.join(" ");

      const isOwnerOrHead = email === ownerEmail || roleJoined.includes("kepala toko") || roleJoined.includes("owner");
      if (isOwnerOrHead) {
        alwaysEmails.add(email);
        continue;
      }

      const isLeave = onLeaveEmails.has(email) || (nameLow && onLeaveNames.has(nameLow));
      if (isLeave) continue;

      const isOnDuty = onDutyEmpIds.has(String(e.id)) || (nameLow && onDutyNames.has(nameLow));
      const isKurir = roleJoined.includes("kurir");
      const isKasirOrOps = roleJoined.includes("kasir") || roleJoined.includes("operasional");
      const isStandby = Boolean(e.data?.courierStandby === true);

      if (isStandby) standbyEmails.add(email);
      if (isKurir) fallbackKurirEmails.add(email);

      if (isOnDuty) {
        onDutyAllEmails.add(email);
        if (isKurir) onDutyKurirEmails.add(email);
        if (isKasirOrOps) onDutyKasirEmails.add(email);
      }
    }

    const result = new Set<string>(alwaysEmails);
    if (cleanAssigned) {
      result.add(cleanAssigned);
      return Array.from(result);
    }

    if (routingMode === "all_on_duty") {
      onDutyAllEmails.forEach((em) => result.add(em));
      standbyEmails.forEach((em) => result.add(em));
    } else {
      // Auto Smart Routing:
      // 1) Kurir on-duty + Kasir on-duty + siapa pun dengan Siaga Antar ON
      onDutyKurirEmails.forEach((em) => result.add(em));
      onDutyKasirEmails.forEach((em) => result.add(em));
      standbyEmails.forEach((em) => result.add(em));
      // 2) Fallback jika TIDAK ada kurir yang sedang masuk hari ini -> alihkan ke semua staf bertugas
      if (onDutyKurirEmails.size === 0) {
        onDutyAllEmails.forEach((em) => result.add(em));
      }
      // 3) Safety net jika belum ada yang absen sama sekali hari ini -> tetap kirim ke kurir terdaftar (tidak sedang izin)
      if (totalClockInsToday === 0) {
        fallbackKurirEmails.forEach((em) => result.add(em));
      }
    }

    return result.size > 0 ? Array.from(result) : null;
  } catch (err) {
    console.warn("[send-push] resolveEligibleStaffEmails fallback:", String(err));
    return null;
  }
}

async function sendToRoleTargets(opts: {
  sb: any;
  fcmSaRaw: string;
  tgToken: string;
  tgChatId: string;
  tenantId: string;
  targetRole: string;
  targetPhone: string;
  targetEmail: string;
  targetBranchId?: string;
  allowedEmails?: string[] | null;
  title: string;
  body: string;
  fcmData: Record<string, string>;
}) {
  const { sb, fcmSaRaw, tgToken, tgChatId, tenantId, targetRole, targetPhone, targetEmail, targetBranchId, allowedEmails, title, body, fcmData } = opts;
  const out: Record<string, unknown> = { targetRole, tokensFound: 0, fcmSent: 0, telegramSent: false };

  if (tgToken && tgChatId && ["pos", "staff", "office"].includes(targetRole) && fcmData.silent_live_only !== "1") {
    try {
      const roleTag = targetRole === "pos" ? "🖥️ POS KASIR" : (targetRole === "staff" ? "🛵 KURIR / STAFF" : "💼 OFFICE");
      const tgText = `<b>[${escapeTgHtml(roleTag)}] ${escapeTgHtml(title)}</b>\n${escapeTgHtml(body)}`;
      const tgRes = await fetch(`https://api.telegram.org/bot${tgToken}/sendMessage`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ chat_id: tgChatId, text: tgText, parse_mode: "HTML" }),
      });
      out.telegramSent = tgRes.ok;
    } catch (_) {}
  }

  if (!fcmSaRaw || !sb) return out;
  if (targetRole === "customer" && !targetPhone) return out;

  let q = sb.from("nf_push_devices").select("token, user_email, branch_id, platform").eq("tenant_id", tenantId);
  if (targetRole) q = q.eq("app_role", targetRole);
  if (targetRole === "customer" && targetPhone) q = q.eq("customer_phone", targetPhone);
  if (targetEmail && targetRole !== "customer") q = q.eq("user_email", targetEmail);

  let { data: devs, error: devErr } = await q.limit(150);
  if (devErr && /branch_id/i.test(String(devErr.message || ""))) {
    let qFb = sb.from("nf_push_devices").select("token, user_email, platform").eq("tenant_id", tenantId);
    if (targetRole) qFb = qFb.eq("app_role", targetRole);
    if (targetRole === "customer" && targetPhone) qFb = qFb.eq("customer_phone", targetPhone);
    if (targetEmail && targetRole !== "customer") qFb = qFb.eq("user_email", targetEmail);
    const retry = await qFb.limit(150);
    devs = retry.data;
    devErr = retry.error;
  }
  if (devErr) out.deviceQueryError = devErr.message;

  let filteredDevs = devs || [];
  const cleanBranch = String(targetBranchId || "").trim().toLowerCase();
  if (cleanBranch && (targetRole === "pos" || targetRole === "staff") && !targetEmail) {
    const branchMatched = filteredDevs.filter((d: any) => String(d.branch_id || "").trim().toLowerCase() === cleanBranch);
    if (branchMatched.length > 0) {
      filteredDevs = branchMatched;
    }
  }
  if (["staff", "pos", "office"].includes(targetRole) && !targetEmail && Array.isArray(allowedEmails) && allowedEmails.length > 0) {
    const allowSet = new Set(allowedEmails.map((e) => e.toLowerCase()));
    filteredDevs = filteredDevs.filter((d: any) => allowSet.has(String(d.user_email || "").trim().toLowerCase()));
    out.smartStaffFilterCount = allowSet.size;
  }

  const tokenPlatforms = new Map<string, string>();
  for (const d of filteredDevs) {
    const t = String(d?.token || "").trim();
    if (!t) continue;
    const p = String(d?.platform || "").trim().toLowerCase();
    // Utamakan penanda 'ios_flutter' hanya untuk iOS; Android (baik Flutter maupun Capacitor) pakai data-only agar NfPushDataReceiver mendukung Direct Reply & Live Order.
    if (!tokenPlatforms.has(t) || (p.includes("ios") && p.includes("flutter"))) {
      tokenPlatforms.set(t, p);
    }
  }
  const tokens = Array.from(tokenPlatforms.keys());
  out.tokensFound = tokens.length;
  if (tokens.length === 0) return out;

  const sa = JSON.parse(fcmSaRaw);
  const accessToken = await getGoogleAccessToken(sa);
  const fcmUrl = `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;
  const isSilentOnly = fcmData.silent_live_only === "1";

  const sends = tokens.map(async (token) => {
    try {
      const plat = tokenPlatforms.get(token) || "";
      // Hanya iOS Flutter yang membutuhkan blok `notification` untuk APNs background banner.
      // Android Flutter memakai NfPushDataReceiver (data-only) agar MessagingStyle + tombol Balas & Live Order bekerja penuh!
      const isIosFlutter = plat.includes("ios") && plat.includes("flutter");
      const message: Record<string, unknown> = isIosFlutter && !isSilentOnly
        ? {
            token,
            notification: {
              title: title || "NutriFresh",
              body: body || "Ada pembaruan pesanan untuk Anda.",
            },
            android: {
              priority: "HIGH",
              ttl: "3600s",
              notification: {
                channel_id: "nutrifresh_alerts",
                sound: "default",
              },
            },
            data: fcmData,
          }
        : {
            // Data-only untuk Android (Flutter & Capacitor) agar plugin notif kustom / Direct Reply berjalan penuh.
            token,
            android: {
              priority: "HIGH",
              ttl: "3600s",
            },
            data: fcmData,
          };
      const r = await fetch(fcmUrl, {
        method: "POST",
        headers: {
          "Authorization": `Bearer ${accessToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ message }),
      });
      if (r.ok) return true;
      const errTxt = await r.text();
      if (errTxt.includes("UNREGISTERED") || errTxt.includes("registration-token-not-registered")) {
        await sb.from("nf_push_devices").delete().eq("token", token);
      }
      return false;
    } catch (_) {
      return false;
    }
  });

  const results = await Promise.all(sends);
  out.fcmSent = results.filter(Boolean).length;
  return out;
}


function normalizeBranchKey(b: string): string {
  return String(b || "Cabang 1 - Cilacap Tengah").trim().toLowerCase();
}

function addDaysIso(dateStr: string, offsetDays: number): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(dateStr || "").trim());
  if (!m) return dateStr;
  const d = new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]) + offsetDays));
  return d.toISOString().slice(0, 10);
}

async function verifyCallerHrPrivilege(sb: any, req: Request, tenantId: string) {
  const authHeader = req.headers.get("authorization") || req.headers.get("Authorization") || "";
  const jwt = authHeader.replace(/^Bearer\s+/i, "").trim();
  if (!jwt) return { ok: false, status: 401, error: "Sesi login tidak ditemukan. Muat ulang aplikasi." };
  const { data: userRes, error: userErr } = await sb.auth.getUser(jwt);
  const email = String(userRes?.user?.email || "").trim().toLowerCase();
  if (userErr || !email) return { ok: false, status: 401, error: "Sesi login tidak valid atau kedaluwarsa." };

  const [empRes, secRes] = await Promise.all([
    sb.from("nf_employees").select("id, name, email, role, status, branch, branch_id, data").eq("tenant_id", tenantId),
    sb.from("nf_settings").select("data").eq("tenant_id", tenantId).eq("id", "security_config").limit(1),
  ]);
  const allEmps = empRes.data || [];
  const ownerEmail = String(secRes.data?.[0]?.data?.ownerEmail || "").trim().toLowerCase();
  const empRow = allEmps.find((e: any) => String(e.email || e.data?.email || "").trim().toLowerCase() === email) || null;
  const roles = empRow ? parseRoleList(empRow) : [];
  const roleJoined = roles.join(" ");

  const isOwner = Boolean(ownerEmail && email === ownerEmail);
  const isHr = /\b(hr|hrd|sdm|personalia)\b/i.test(roleJoined);
  const isHead = /\bkepala\s+toko\b/i.test(roleJoined);
  const isActive = !empRow || String(empRow.status || empRow.data?.status || "Aktif") !== "Non-Aktif";

  if (!isActive || (!isOwner && !isHr && !isHead)) {
    return { ok: false, status: 403, error: "Akses ditolak: hanya Kepala Toko, HR, atau Owner yang berwenang." };
  }

  return {
    ok: true,
    email,
    empRow,
    allEmps,
    isOwner,
    isHr,
    isHead,
    actorId: empRow ? String(empRow.id) : (isOwner ? "OWNER" : email),
    actorName: String(empRow?.name || empRow?.data?.name || userRes?.user?.user_metadata?.full_name || (isOwner ? "Owner NutriFresh" : email.split("@")[0])),
    actorRoleLabel: isOwner ? "Owner" : (isHr ? "HR / SDM" : "Kepala Toko"),
    actorBranch: String(empRow?.branch || empRow?.data?.branch || "Cabang 1 - Cilacap Tengah"),
  };
}

Deno.serve(async (req: Request) => {
  const CORS_HEADERS = getCorsHeaders(req);
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  try {
    const payload = await req.json().catch(() => ({}));
    if (payload?.ping === true || payload?.action === "ping") {
      return new Response(JSON.stringify({ ok: true, pong: true, version: "v169.0" }), { headers: CORS_HEADERS });
    }
    const supabaseUrl = (Deno.env.get("SUPABASE_URL") || "").trim();
    const serviceKey = (Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "").trim();
    const anonKey = (Deno.env.get("SUPABASE_ANON_KEY") || "").trim();
    const tgToken = (Deno.env.get("TELEGRAM_BOT_TOKEN") || "").trim();
    const tgChatId = (Deno.env.get("TELEGRAM_CHAT_ID") || "").trim();
    const fcmSaRaw = (Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON") || "").trim();
    const rawTenant = String(payload?.tenant_id || payload?.record?.tenant_id || "nutrifresh").trim();
    const tenantId = isServiceRoleRequest(req, serviceKey) && /^[a-z0-9_-]{2,32}$/i.test(rawTenant) ? rawTenant : "nutrifresh";

    const sb = (supabaseUrl && serviceKey)
      ? createClient(supabaseUrl, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } })
      : null;

    // 0A. PEMBERSIHAN MEDIA ORDER KEDALUWARSA + HAPUS FILE FISIK DI STORAGE (KHUSUS OWNER / SERVICE ROLE)
    if (payload?.action === "cleanup_expired_media") {
      if (!sb) return new Response(JSON.stringify({ ok: false, error: "Supabase env missing" }), { status: 500, headers: CORS_HEADERS });
      const isSrv = isServiceRoleRequest(req, serviceKey);
      if (!isSrv) {
        const caller = await verifyCallerHrPrivilege(sb, req, tenantId);
        if (!caller.ok || !caller.isOwner) {
          return new Response(JSON.stringify({ ok: false, error: "Akses ditolak: pembersihan media khusus Owner." }), { status: 403, headers: CORS_HEADERS });
        }
      }
      const cleanDays = Math.max(7, Math.min(365, parseInt(String(payload.days || "30"), 10) || 30));
      const { data: rpcRes, error: rpcErr } = await sb.rpc("nf_cleanup_old_order_media", {
        p_days: cleanDays,
        p_tenant_id: tenantId,
      });
      if (rpcErr) {
        return new Response(JSON.stringify({ ok: false, error: rpcErr.message }), { status: 500, headers: CORS_HEADERS });
      }
      const paths: string[] = Array.isArray(rpcRes?.storagePaths) ? rpcRes.storagePaths.filter((p: any) => typeof p === "string" && p.length > 0) : [];
      let deletedFiles = 0;
      for (let i = 0; i < paths.length; i += 50) {
        const chunk = paths.slice(i, i + 50);
        const { data: remData, error: remErr } = await sb.storage.from("nutrifresh-media").remove(chunk);
        if (!remErr) deletedFiles += Array.isArray(remData) ? remData.length : chunk.length;
      }
      return new Response(JSON.stringify({
        ok: true,
        days: cleanDays,
        cleanedOrders: Number(rpcRes?.cleanedOrders || 0),
        deletedFiles,
      }), { headers: CORS_HEADERS });
    }

    // 0B. PEMULIHAN PIN MEMBER VIA OTP SERVER-SIDE (TANPA MEMBOCORKAN EMAIL UTUH KE ANON)
    if (payload?.action === "member_send_reset_otp") {
      if (!sb || !supabaseUrl || !anonKey) {
        return new Response(JSON.stringify({ ok: false, error: "Supabase env missing" }), { status: 500, headers: CORS_HEADERS });
      }
      const rawId = String(payload.identifier || "").trim();
      if (!rawId) {
        return new Response(JSON.stringify({ ok: false, error: "Masukkan Email atau Nomor WA yang terdaftar." }), { status: 400, headers: CORS_HEADERS });
      }
      let memberRow: any = null;
      if (rawId.includes("@")) {
        const em = rawId.toLowerCase();
        if (!/^[^\s@%_]+@[^\s@%_]+\.[^\s@%_]+$/.test(em)) {
          return new Response(JSON.stringify({ ok: false, error: "Format email tidak valid." }), { status: 400, headers: CORS_HEADERS });
        }
        const { data } = await sb.from("nf_members").select("id, email, phone").eq("tenant_id", tenantId).eq("email", em).limit(1);
        memberRow = data?.[0] || null;
      } else {
        const ph = normPhone(rawId);
        if (ph.length >= 10) {
          const { data } = await sb.from("nf_members").select("id, email, phone").eq("tenant_id", tenantId).or(`phone.eq.${ph},id.eq.${ph}`).limit(1);
          memberRow = data?.[0] || null;
        }
      }
      if (!memberRow) {
        return new Response(JSON.stringify({ ok: true, found: false, hasEmail: false }), { headers: CORS_HEADERS });
      }
      const foundEmail = String(memberRow.email || "").trim().toLowerCase();
      if (!foundEmail || !foundEmail.includes("@")) {
        return new Response(JSON.stringify({ ok: true, found: true, hasEmail: false }), { headers: CORS_HEADERS });
      }

      const nowIso = new Date().toISOString();
      await sb.from("nf_recovery_challenges").delete().lt("expires_at", nowIso);
      const { count: recentCnt } = await sb
        .from("nf_recovery_challenges")
        .select("id", { count: "exact", head: true })
        .eq("tenant_id", tenantId)
        .eq("member_id", String(memberRow.id))
        .gte("expires_at", nowIso);
      if ((recentCnt || 0) >= 3) {
        return new Response(JSON.stringify({ ok: false, error: "Terlalu banyak permintaan OTP. Tunggu beberapa menit sebelum mencoba lagi." }), { status: 429, headers: CORS_HEADERS });
      }

      const masked = maskEmail(foundEmail);
      const challengeId = "RCH-" + crypto.randomUUID().replace(/-/g, "");
      const expiresAt = new Date(Date.now() + 15 * 60 * 1000).toISOString();

      const { error: chErr } = await sb.from("nf_recovery_challenges").insert({
        id: challengeId,
        tenant_id: tenantId,
        member_id: String(memberRow.id),
        email: foundEmail,
        masked_email: masked,
        expires_at: expiresAt,
        attempt_count: 0,
      });
      if (chErr) {
        return new Response(JSON.stringify({ ok: false, error: "Gagal membuat sesi OTP." }), { status: 500, headers: CORS_HEADERS });
      }

      const authClient = createClient(supabaseUrl, anonKey, { auth: { persistSession: false, autoRefreshToken: false } });
      const { error: otpErr } = await authClient.auth.signInWithOtp({
        email: foundEmail,
        options: { shouldCreateUser: true },
      });
      if (otpErr) {
        return new Response(JSON.stringify({ ok: false, error: "Gagal mengirim kode OTP email." }), { status: 400, headers: CORS_HEADERS });
      }
      return new Response(JSON.stringify({
        ok: true,
        found: true,
        hasEmail: true,
        maskedEmail: masked,
        challengeId,
      }), { headers: CORS_HEADERS });
    }

    if (payload?.action === "member_verify_reset_otp") {
      if (!sb || !supabaseUrl || !anonKey) {
        return new Response(JSON.stringify({ ok: false, error: "Supabase env missing" }), { status: 500, headers: CORS_HEADERS });
      }
      const challengeId = String(payload.challenge_id || "").trim();
      const otpCode = String(payload.otp_code || "").replace(/\D/g, "").trim();
      if (!challengeId || otpCode.length < 6 || otpCode.length > 8) {
        return new Response(JSON.stringify({ ok: false, error: "Kode OTP 6–8 digit tidak valid." }), { status: 400, headers: CORS_HEADERS });
      }
      const { data: chRows } = await sb
        .from("nf_recovery_challenges")
        .select("*")
        .eq("id", challengeId)
        .eq("tenant_id", tenantId)
        .is("used_at", null)
        .limit(1);
      const ch = chRows?.[0];
      if (!ch || new Date(ch.expires_at).getTime() < Date.now()) {
        return new Response(JSON.stringify({ ok: false, error: "Sesi OTP sudah kedaluwarsa. Silakan minta kode OTP baru." }), { status: 400, headers: CORS_HEADERS });
      }
      const attempts = Number(ch.attempt_count || 0);
      if (attempts >= 5) {
        return new Response(JSON.stringify({ ok: false, error: "Batas percobaan OTP terlampaui. Minta kode OTP baru." }), { status: 429, headers: CORS_HEADERS });
      }
      // Atomic conditional increment BEFORE OTP verification to prevent concurrent TOCTOU race
      const { data: bumped, error: bumpErr } = await sb
        .from("nf_recovery_challenges")
        .update({ attempt_count: attempts + 1 })
        .eq("id", challengeId)
        .eq("tenant_id", tenantId)
        .eq("attempt_count", attempts)
        .is("used_at", null)
        .select("id");
      if (bumpErr || !bumped || bumped.length === 0) {
        return new Response(JSON.stringify({ ok: false, error: "Terlalu banyak percobaan bersamaan. Coba lagi." }), { status: 429, headers: CORS_HEADERS });
      }
      const authClient = createClient(supabaseUrl, anonKey, { auth: { persistSession: false, autoRefreshToken: false } });
      let ver = await authClient.auth.verifyOtp({ email: ch.email, token: otpCode, type: "email" });
      if (ver.error) {
        ver = await authClient.auth.verifyOtp({ email: ch.email, token: otpCode, type: "magiclink" });
      }
      if (ver.error || !ver.data?.session) {
        return new Response(JSON.stringify({ ok: false, error: "Kode OTP salah atau kedaluwarsa. Periksa kembali inbox Anda." }), { status: 400, headers: CORS_HEADERS });
      }
      const { data: consumed, error: consErr } = await sb
        .from("nf_recovery_challenges")
        .update({ used_at: new Date().toISOString() })
        .eq("id", challengeId)
        .eq("tenant_id", tenantId)
        .is("used_at", null)
        .select("id");
      if (consErr || !consumed || consumed.length === 0) {
        return new Response(JSON.stringify({ ok: false, error: "Kode OTP sudah pernah digunakan." }), { status: 400, headers: CORS_HEADERS });
      }
      return new Response(JSON.stringify({
        ok: true,
        maskedEmail: ch.masked_email,
        access_token: ver.data.session.access_token,
        refresh_token: ver.data.session.refresh_token,
      }), { headers: CORS_HEADERS });
    }

    // 1. DIRECT REPLY DARI NOTIFIKASI ANDROID
    if (payload?.action === "direct_reply") {
      if (!sb) return new Response(JSON.stringify({ ok: false, error: "Supabase env missing" }), { status: 500, headers: CORS_HEADERS });
      const orderId = String(payload.order_id || "").replace(/^#/, "").trim();
      const receiptToken = String(payload.receipt_token || "").trim().toUpperCase();
      const requestedRole = String(payload.sender_role || "customer").trim().toLowerCase();
      const message = String(payload.message || "").trim().slice(0, 1000);

      if (!orderId || !message) {
        return new Response(JSON.stringify({ ok: false, error: "Data balasan tidak lengkap" }), { status: 400, headers: CORS_HEADERS });
      }
      const ordRec = await fetchOrderJson(sb, orderId, tenantId);
      if (!ordRec) {
        return new Response(JSON.stringify({ ok: false, error: "Pesanan tidak ditemukan atau token verifikasi tidak cocok" }), { status: 403, headers: CORS_HEADERS });
      }
      const curData = ordRec.data;
      const expectedTok = String(curData.receiptToken || curData.receipt_token || "").trim().toUpperCase();

      let senderRole = "customer";
      let senderName = String(curData.customerName || "Pelanggan").trim().slice(0, 80);

      if (requestedRole === "store" || requestedRole === "courier") {
        const isSrv = isServiceRoleRequest(req, serviceKey);
        const ordStLower = String(curData.orderStatus || "").trim().toLowerCase();
        const orderIsActive = !["selesai", "dibatalkan", "dibatalkan (void)"].includes(ordStLower);
        const validStaffTok = await verifyStaffReplyToken(serviceKey, ordRec.id, requestedRole, receiptToken, orderIsActive);
        const staffAuth = isSrv
          ? { ok: true, name: String(payload.sender_name || (requestedRole === "courier" ? "Kurir NutriFresh" : "Toko NutriFresh")) }
          : (validStaffTok
            ? { ok: true, name: String(payload.sender_name || (requestedRole === "courier" ? "Kurir NutriFresh" : "Toko NutriFresh")) }
            : await verifyAuthenticatedStaff(sb, req, tenantId));
        if (!staffAuth.ok) {
          return new Response(JSON.stringify({ ok: false, error: "Akses ditolak: balasan sebagai staf wajib login staf aktif atau token balasan aktif." }), { status: 401, headers: CORS_HEADERS });
        }
        senderRole = requestedRole;
        senderName = String(payload.sender_name || staffAuth.name || (senderRole === "courier" ? "Kurir NutriFresh" : "Toko NutriFresh")).trim().slice(0, 80);
      } else {
        if (!timingSafeEqualStr(receiptToken, expectedTok)) {
          return new Response(JSON.stringify({ ok: false, error: "Pesanan tidak ditemukan atau token verifikasi tidak cocok" }), { status: 403, headers: CORS_HEADERS });
        }
      }

      const chatArr = Array.isArray(curData.orderChat) ? [...curData.orderChat] : [];
      const msgObj = {
        id: "MSG-" + Date.now(),
        sender: senderRole,
        name: senderName,
        text: message,
        at: new Date().toISOString(),
      };
      chatArr.push(msgObj);
      curData.orderChat = chatArr;
      curData.updatedAt = new Date().toISOString();

      const { error: updErr } = await sb
        .from("nf_online_orders")
        .update({ order_chat: chatArr, data: curData, updated_at: new Date().toISOString() })
        .eq("tenant_id", tenantId)
        .eq("id", ordRec.id);
      if (updErr) {
        return new Response(JSON.stringify({ ok: false, error: updErr.message }), { status: 500, headers: CORS_HEADERS });
      }

      const targetRoles = senderRole === "customer" ? ["pos", "staff"] : ["customer"];
      const notifTitle = `💬 Pesan dari ${senderName} (#${curData.orderCode || ordRec.id})`;
      const notifBody = message;
      const targetPhone = normPhone(curData.customerPhone || "");

      for (const tRole of targetRoles) {
        let allowedStaff: string[] | null = null;
        if (tRole === "staff") {
          const curChannel = String(curData.deliveryChannel || "").toLowerCase();
          if (curChannel === "ojol") continue; // Order Ojol tidak perlu membunyikan HP kurir staff
          allowedStaff = await resolveEligibleStaffEmails(sb, tenantId, String(curData.courierEmail || ""), "auto");
        }
        const fcmData: Record<string, string> = {
          title: notifTitle,
          body: notifBody,
          target_role: tRole,
          event_type: "chat",
          ref_id: ordRec.id,
          dedupe_key: `chat:${ordRec.id}:${msgObj.id}`,
          sender_name: senderName,
          chat_text: message,
          reply_apikey: anonKey,
        };
        await populateOrderEnrichment(fcmData, ordRec.id, curData, tRole, true, notifBody, serviceKey);
        await sendToRoleTargets({
          sb, fcmSaRaw, tgToken, tgChatId, tenantId,
          targetRole: tRole, targetPhone, targetEmail: "", allowedEmails: allowedStaff,
          title: notifTitle, body: notifBody, fcmData,
        });
      }
      return new Response(JSON.stringify({ ok: true, messageId: msgObj.id }), { headers: CORS_HEADERS });
    }

    // 2. KONFIRMASI PESANAN DITERIMA OLEH PELANGGAN (UNTUK PENGIRIMAN OJOL / MAXIM)
    if (payload?.action === "customer_confirm_received") {
      if (!sb) return new Response(JSON.stringify({ ok: false, error: "Supabase env missing" }), { status: 500, headers: CORS_HEADERS });
      const orderId = String(payload.order_id || "").replace(/^#/, "").trim();
      const receiptToken = String(payload.receipt_token || "").trim().toUpperCase();
      if (!orderId || !receiptToken) {
        return new Response(JSON.stringify({ ok: false, error: "Order ID & token wajib diisi" }), { status: 400, headers: CORS_HEADERS });
      }
      const ordRec = await fetchOrderJson(sb, orderId, tenantId);
      if (!ordRec) {
        return new Response(JSON.stringify({ ok: false, error: "Pesanan tidak ditemukan atau token verifikasi tidak cocok" }), { status: 403, headers: CORS_HEADERS });
      }
      const curData = ordRec.data;
      const expectedTok = String(curData.receiptToken || curData.receipt_token || "").trim().toUpperCase();
      if (!timingSafeEqualStr(receiptToken, expectedTok)) {
        return new Response(JSON.stringify({ ok: false, error: "Pesanan tidak ditemukan atau token verifikasi tidak cocok" }), { status: 403, headers: CORS_HEADERS });
      }

      const curStatus = String(curData.orderStatus || "");
      const allowedPrevStatuses = ["Diantar Ojol", "Diantar Kurir", "Siap Diambil", "Dikirim"];
      if (!allowedPrevStatuses.includes(curStatus)) {
        return new Response(JSON.stringify({ ok: false, error: `Pesanan berstatus "${curStatus || "-"}" belum dapat dikonfirmasi diterima.` }), { status: 400, headers: CORS_HEADERS });
      }

      const pmLow = String(curData.paymentMethod || "").toLowerCase();
      const isPaid = String(curData.paymentStatus || "").trim().toLowerCase() === "lunas" || curData.isPaid === true;
      const isCod = (pmLow.includes("cash") || pmLow.includes("tunai") || pmLow.includes("cod")) && !isPaid;
      if (!isCod && !isPaid) {
        return new Response(JSON.stringify({ ok: false, error: "Pembayaran belum diverifikasi lunas oleh kasir." }), { status: 400, headers: CORS_HEADERS });
      }
      const nextStatus = isCod ? "Terkirim • Tunggu Setor COD" : "Terkirim • Lunas";
      const chatArr = Array.isArray(curData.orderChat) ? [...curData.orderChat] : [];
      chatArr.push({
        id: "MSG-" + Date.now(),
        sender: "customer",
        name: String(curData.customerName || "Pelanggan"),
        text: "✅ Pesanan sudah saya terima dengan baik.",
        at: new Date().toISOString(),
      });
      curData.orderStatus = nextStatus;
      curData.orderChat = chatArr;
      curData.deliveredAt = new Date().toISOString();
      curData.customerConfirmedReceived = true;
      curData.updatedAt = new Date().toISOString();

      const { error: updErr } = await sb
        .from("nf_online_orders")
        .update({ order_status: nextStatus, order_chat: chatArr, data: curData, updated_at: new Date().toISOString() })
        .eq("tenant_id", tenantId)
        .eq("id", ordRec.id);
      if (updErr) {
        return new Response(JSON.stringify({ ok: false, error: updErr.message }), { status: 500, headers: CORS_HEADERS });
      }

      // Sync PO Parsel mirror if applicable
      if (String(ordRec.id).startsWith("PO-") || curData.isParcelOrder) {
        try {
          await sb.from("nf_parcel_orders").update({ order_status: nextStatus, updated_at: new Date().toISOString() }).eq("tenant_id", tenantId).eq("id", ordRec.id);
        } catch (_) {}
      }

      // Notify POS Kasir immediately
      const posTitle = `✅ Pelanggan Terima Paket! #${curData.orderCode || ordRec.id}`;
      const posBody = `${curData.customerName || "Pelanggan"} mengonfirmasi pesanan (${curData.courierName || "Ojol"}) telah diterima. Siap terbitkan resi!`;
      const fcmData: Record<string, string> = {
        title: posTitle,
        body: posBody,
        target_role: "pos",
        event_type: "order_status",
        ref_id: ordRec.id,
        dedupe_key: `custrecv:${ordRec.id}`,
        reply_apikey: anonKey,
      };
      await populateOrderEnrichment(fcmData, ordRec.id, curData, "pos", false, posBody, serviceKey);
      await sendToRoleTargets({
        sb, fcmSaRaw, tgToken, tgChatId, tenantId,
        targetRole: "pos", targetPhone: "", targetEmail: "",
        title: posTitle, body: posBody, fcmData,
      });

      return new Response(JSON.stringify({ ok: true, orderStatus: nextStatus }), { headers: CORS_HEADERS });
    }


    // 2B. TOGGLE SAKELAR SIAGA ANTAR KARYAWAN (AMAN VIA VERIFIKASI JWT, BEBAS BLOKIR RLS nf_employees)
    if (payload?.action === "toggle_courier_standby") {
      if (!sb) return new Response(JSON.stringify({ ok: false, error: "Supabase env missing" }), { status: 500, headers: CORS_HEADERS });
      const authHeader = req.headers.get("authorization") || req.headers.get("Authorization") || "";
      const jwt = authHeader.replace(/^Bearer\s+/i, "").trim();
      if (!jwt) {
        return new Response(JSON.stringify({ ok: false, error: "Sesi login tidak ditemukan. Muat ulang aplikasi." }), { status: 401, headers: CORS_HEADERS });
      }
      const { data: userRes, error: userErr } = await sb.auth.getUser(jwt);
      const userEmail = String(userRes?.user?.email || "").trim().toLowerCase();
      if (userErr || !userEmail) {
        return new Response(JSON.stringify({ ok: false, error: "Sesi login tidak valid atau kedaluwarsa." }), { status: 401, headers: CORS_HEADERS });
      }

      const nextStandby = Boolean(payload.standby);
      const { data: emps, error: empErr } = await sb
        .from("nf_employees")
        .select("id, email, status, data")
        .eq("tenant_id", tenantId);
      if (empErr) {
        return new Response(JSON.stringify({ ok: false, error: empErr.message }), { status: 500, headers: CORS_HEADERS });
      }
      const empRow = (emps || []).find((e: any) =>
        String(e.email || e.data?.email || "").trim().toLowerCase() === userEmail &&
        String(e.status || e.data?.status || "Aktif") !== "Non-Aktif"
      );
      if (!empRow) {
        return new Response(JSON.stringify({ ok: false, error: "Data karyawan aktif tidak ditemukan untuk akun ini." }), { status: 403, headers: CORS_HEADERS });
      }
      const nowIso = new Date().toISOString();
      const nextData = {
        ...(empRow.data && typeof empRow.data === "object" ? empRow.data : {}),
        courierStandby: nextStandby,
        updatedAt: nowIso,
      };
      const { error: updErr } = await sb
        .from("nf_employees")
        .update({ data: nextData, updated_at: nowIso })
        .eq("tenant_id", tenantId)
        .eq("id", empRow.id);
      if (updErr) {
        return new Response(JSON.stringify({ ok: false, error: updErr.message }), { status: 500, headers: CORS_HEADERS });
      }
      return new Response(JSON.stringify({ ok: true, courierStandby: nextStandby }), { headers: CORS_HEADERS });
    }


    // 2C. PERSETUJUAN HR OLEH KEPALA TOKO / HR / OWNER (ANTI SELF-APPROVAL, ANTI KASBON KEPALA TOKO, AUTO-SYNC JADWAL)
    if (payload?.action === "hr_lead_review_request") {
      if (!sb) return new Response(JSON.stringify({ ok: false, error: "Supabase env missing" }), { status: 500, headers: CORS_HEADERS });
      const caller = await verifyCallerHrPrivilege(sb, req, tenantId);
      if (!caller.ok) return new Response(JSON.stringify({ ok: false, error: caller.error }), { status: caller.status, headers: CORS_HEADERS });

      const reqId = String(payload.request_id || "").trim();
      const nextStatus = String(payload.status || "").trim();
      if (!reqId || !["Disetujui", "Ditolak"].includes(nextStatus)) {
        return new Response(JSON.stringify({ ok: false, error: "ID pengajuan & status tidak valid." }), { status: 400, headers: CORS_HEADERS });
      }

      const { data: rows, error: fetchErr } = await sb
        .from("nf_office_hr_requests")
        .select("*")
        .eq("tenant_id", tenantId)
        .eq("id", reqId)
        .limit(1);
      if (fetchErr || !rows || rows.length === 0) {
        return new Response(JSON.stringify({ ok: false, error: "Data pengajuan tidak ditemukan." }), { status: 404, headers: CORS_HEADERS });
      }
      const row = rows[0];
      if (String(row.status || "Menunggu") !== "Menunggu") {
        return new Response(JSON.stringify({ ok: false, error: `Pengajuan ini sudah berstatus "${row.status}".` }), { status: 400, headers: CORS_HEADERS });
      }
      const curData: Record<string, any> = (row.data && typeof row.data === "object") ? { ...row.data } : {};
      const reqType = String(row.req_type || curData.type || "");
      const targetEmpId = String(curData.employeeId || "");
      const targetEmpName = String(row.emp_name || curData.empName || "");
      const targetEmpObj = (caller.allEmps || []).find((e: any) =>
        (targetEmpId && String(e.id) === targetEmpId) ||
        (targetEmpName && String(e.name || e.data?.name || "").trim().toLowerCase() === targetEmpName.trim().toLowerCase())
      ) || null;
      const targetEmpEmail = String(targetEmpObj?.email || targetEmpObj?.data?.email || "").trim().toLowerCase();
      const targetBranch = String(curData.branch || targetEmpObj?.data?.branch || "Cabang 1 - Cilacap Tengah");

      // Kunci Keamanan Khusus Kepala Toko (bukan Owner/HR)
      if (!caller.isOwner && !caller.isHr) {
        const isSelf = (targetEmpEmail && targetEmpEmail === caller.email) ||
          (targetEmpId && targetEmpId === caller.actorId) ||
          (targetEmpName && targetEmpName.trim().toLowerCase() === caller.actorName.trim().toLowerCase());
        if (isSelf) {
          return new Response(JSON.stringify({ ok: false, error: "Kepala Toko tidak dapat menyetujui pengajuan sendiri. Menunggu ACC HR / Owner." }), { status: 403, headers: CORS_HEADERS });
        }
        if (reqType === "Kasbon") {
          return new Response(JSON.stringify({ ok: false, error: "Persetujuan Kasbon hanya dapat diproses oleh HR / Owner." }), { status: 403, headers: CORS_HEADERS });
        }
        if (normalizeBranchKey(targetBranch) !== normalizeBranchKey(caller.actorBranch)) {
          return new Response(JSON.stringify({ ok: false, error: "Pengajuan ini berasal dari cabang lain." }), { status: 403, headers: CORS_HEADERS });
        }
      }

      const nowIso = new Date().toISOString();
      let finalHours = Number(row.hours ?? curData.hours ?? 0) || 0;
      if (reqType === "Lembur" && nextStatus === "Disetujui" && payload.approved_hours !== undefined && payload.approved_hours !== null) {
        const parsedH = Number(payload.approved_hours);
        if (Number.isNaN(parsedH) || parsedH <= 0 || parsedH > 16) {
          return new Response(JSON.stringify({ ok: false, error: "Jam lembur disetujui harus antara 0.5 hingga 16 jam." }), { status: 400, headers: CORS_HEADERS });
        }
        if (curData.requestedHours === undefined && parsedH !== finalHours) {
          curData.requestedHours = finalHours;
        }
        finalHours = Math.round(parsedH * 2) / 2;
        curData.hours = finalHours;
        curData.durationLabel = `${finalHours} Jam`;
      }

      curData.status = nextStatus;
      curData.approvedBy = caller.actorName;
      curData.approvedByRole = caller.actorRoleLabel;
      curData.reviewedAt = nowIso;
      if (reqType === "Kasbon") {
        if (nextStatus === "Disetujui" && curData.disbursementStatus !== "Sudah Ditransfer") {
          curData.disbursementStatus = "Menunggu Transfer";
        } else if (nextStatus === "Ditolak") {
          curData.disbursementStatus = "";
        }
      }

      const { error: updErr } = await sb
        .from("nf_office_hr_requests")
        .update({
          status: nextStatus,
          hours: finalHours,
          disbursement_status: curData.disbursementStatus ?? row.disbursement_status ?? null,
          data: curData,
          updated_at: nowIso,
        })
        .eq("tenant_id", tenantId)
        .eq("id", reqId);
      if (updErr) {
        return new Response(JSON.stringify({ ok: false, error: updErr.message }), { status: 500, headers: CORS_HEADERS });
      }

      // Auto-sync jadwal shift saat Cuti / Izin / Sakit / Tukar Shift disetujui
      const reqDate = String(row.req_date || curData.date || "").slice(0, 10);
      if (nextStatus === "Disetujui" && reqDate) {
        if (["Cuti", "Izin", "Sakit"].includes(reqType)) {
          const daysCount = Math.max(1, Math.min(31, parseInt(String(curData.days || curData.durationLabel || "1"), 10) || 1));
          const safeEmpKey = String(targetEmpId || targetEmpName || "STAFF").replace(/[^a-zA-Z0-9]/g, "");
          for (let dIdx = 0; dIdx < daysCount; dIdx++) {
            const dt = addDaysIso(reqDate, dIdx);
            const schId = `SCH-${dt}-${safeEmpKey}`;
            const schNote = `Otomatis ACC ${reqType} (${caller.actorRoleLabel}: ${caller.actorName})`;
            const schData = {
              id: schId,
              date: dt,
              schedDate: dt,
              employeeId: targetEmpId || targetEmpObj?.id || "",
              employeeName: targetEmpName,
              branch: targetBranch,
              shiftName: reqType,
              note: schNote,
              autoFromHrId: reqId,
              updatedAt: nowIso,
            };
            await sb.from("nf_hr_schedules").upsert({
              id: schId,
              tenant_id: tenantId,
              branch_id: String(targetEmpObj?.branch_id || deriveBranchId(targetBranch)),
              sched_date: dt,
              employee_id: schData.employeeId || null,
              employee_name: targetEmpName,
              shift_name: reqType,
              note: schNote,
              data: schData,
              updated_at: nowIso,
            }, { onConflict: "tenant_id,id" });
          }
        } else if (reqType === "Tukar Shift" && curData.swapWithEmpName) {
          const empAId = targetEmpId || targetEmpObj?.id || "";
          const empAName = targetEmpName;
          const empBName = String(curData.swapWithEmpName || "").trim();
          const empBId = String(curData.swapWithEmpId || "").trim();
          const empBObj = (caller.allEmps || []).find((e: any) =>
            (empBId && String(e.id) === empBId) ||
            (empBName && String(e.name || e.data?.name || "").trim().toLowerCase() === empBName.toLowerCase())
          ) || null;
          const realBId = empBId || empBObj?.id || "";
          const { data: daySchs } = await sb
            .from("nf_hr_schedules")
            .select("*")
            .eq("tenant_id", tenantId)
            .eq("sched_date", reqDate);
          const findSch = (eid: string, enm: string) => (daySchs || []).find((s: any) =>
            (eid && String(s.employee_id || s.data?.employeeId || "") === eid) ||
            (enm && String(s.employee_name || s.data?.employeeName || "").trim().toLowerCase() === enm.trim().toLowerCase())
          ) || null;
          const schA = findSch(empAId, empAName);
          const schB = findSch(realBId, empBName);
          const shiftA = String(schA?.shift_name || schA?.data?.shiftName || "Shift 1");
          const shiftB = String(schB?.shift_name || schB?.data?.shiftName || (shiftA === "Shift 1" ? "Shift 2" : "Shift 1"));
          const safeA = String(empAId || empAName).replace(/[^a-zA-Z0-9]/g, "");
          const safeB = String(realBId || empBName).replace(/[^a-zA-Z0-9]/g, "");
          const idA = schA?.id || `SCH-${reqDate}-${safeA}`;
          const idB = schB?.id || `SCH-${reqDate}-${safeB}`;
          const noteA = `Tukar shift dgn ${empBName} (ACC ${caller.actorName})`;
          const noteB = `Tukar shift dgn ${empAName} (ACC ${caller.actorName})`;
          await sb.from("nf_hr_schedules").upsert([
            {
              id: idA,
              tenant_id: tenantId,
              branch_id: String(targetEmpObj?.branch_id || deriveBranchId(targetBranch)),
              sched_date: reqDate,
              employee_id: empAId || null,
              employee_name: empAName,
              shift_name: shiftB,
              note: noteA,
              data: { id: idA, date: reqDate, schedDate: reqDate, employeeId: empAId, employeeName: empAName, branch: targetBranch, shiftName: shiftB, note: noteA, autoFromHrId: reqId, updatedAt: nowIso },
              updated_at: nowIso,
            },
            {
              id: idB,
              tenant_id: tenantId,
              branch_id: String(empBObj?.branch_id || deriveBranchId(String(empBObj?.branch || empBObj?.data?.branch || targetBranch))),
              sched_date: reqDate,
              employee_id: realBId || null,
              employee_name: empBName,
              shift_name: shiftA,
              note: noteB,
              data: { id: idB, date: reqDate, schedDate: reqDate, employeeId: realBId, employeeName: empBName, branch: String(empBObj?.branch || empBObj?.data?.branch || targetBranch), shiftName: shiftA, note: noteB, autoFromHrId: reqId, updatedAt: nowIso },
              updated_at: nowIso,
            },
          ], { onConflict: "tenant_id,id" });
        }
      }

      // Kirim notifikasi push ke HP karyawan terkait
      if (targetEmpEmail) {
        const stTitle = nextStatus === "Disetujui" ? `✅ Pengajuan ${reqType} Disetujui` : `❌ Pengajuan ${reqType} Ditolak`;
        const stBody = `${reqType} tanggal ${reqDate} (${curData.durationLabel || "-"}) ${nextStatus.toLowerCase()} oleh ${caller.actorName} (${caller.actorRoleLabel}).`;
        await sendToRoleTargets({
          sb, fcmSaRaw, tgToken, tgChatId, tenantId,
          targetRole: "staff", targetPhone: "", targetEmail: targetEmpEmail,
          title: stTitle, body: stBody,
          fcmData: { title: stTitle, body: stBody, target_role: "staff", event_type: "hr_general", ref_id: reqId, dedupe_key: `hrrev:${reqId}:${nextStatus}`, reply_apikey: anonKey },
        });
      }

      return new Response(JSON.stringify({ ok: true, status: nextStatus, hours: finalHours, approvedBy: caller.actorName, approvedByRole: caller.actorRoleLabel }), { headers: CORS_HEADERS });
    }

    // 2D. INPUT LEMBUR SUSULAN OLEH KEPALA TOKO / HR / OWNER UNTUK STAF YANG LUPA MENGAJUKAN
    if (payload?.action === "hr_lead_add_overtime") {
      if (!sb) return new Response(JSON.stringify({ ok: false, error: "Supabase env missing" }), { status: 500, headers: CORS_HEADERS });
      const caller = await verifyCallerHrPrivilege(sb, req, tenantId);
      if (!caller.ok) return new Response(JSON.stringify({ ok: false, error: caller.error }), { status: caller.status, headers: CORS_HEADERS });

      const empId = String(payload.employee_id || "").trim();
      const empName = String(payload.employee_name || "").trim();
      const dateStr = String(payload.date || "").slice(0, 10);
      const hours = Math.round((Number(payload.hours) || 0) * 2) / 2;
      const note = String(payload.note || "").trim();
      if (!empName || !dateStr || hours <= 0 || hours > 16 || !note) {
        return new Response(JSON.stringify({ ok: false, error: "Lengkapi nama karyawan, tanggal, jumlah jam (0.5–16 jam), dan alasan lembur." }), { status: 400, headers: CORS_HEADERS });
      }

      const targetEmpObj = (caller.allEmps || []).find((e: any) =>
        (empId && String(e.id) === empId) ||
        String(e.name || e.data?.name || "").trim().toLowerCase() === empName.toLowerCase()
      ) || null;
      if (!caller.isOwner && !caller.isHr && !targetEmpObj) {
        return new Response(JSON.stringify({ ok: false, error: "Karyawan tidak terdaftar di database." }), { status: 404, headers: CORS_HEADERS });
      }
      const targetEmail = String(targetEmpObj?.email || targetEmpObj?.data?.email || "").trim().toLowerCase();
      const targetBranch = String(targetEmpObj?.branch || targetEmpObj?.data?.branch || caller.actorBranch);

      if (!caller.isOwner && !caller.isHr) {
        const isSelf = (targetEmail && targetEmail === caller.email) ||
          (empId && empId === caller.actorId) ||
          (empName.toLowerCase() === caller.actorName.toLowerCase());
        if (isSelf) {
          return new Response(JSON.stringify({ ok: false, error: "Kepala Toko tidak dapat menginput lembur untuk diri sendiri. Ajukan lewat tab Pengajuan agar disetujui HR / Owner." }), { status: 403, headers: CORS_HEADERS });
        }
        if (normalizeBranchKey(targetBranch) !== normalizeBranchKey(caller.actorBranch)) {
          return new Response(JSON.stringify({ ok: false, error: "Karyawan ini berasal dari cabang lain." }), { status: 403, headers: CORS_HEADERS });
        }
      }

      const nowIso = new Date().toISOString();
      const reqId = "HR-" + Date.now() + "-" + Math.random().toString(36).slice(2, 5).toUpperCase();
      const entryData = {
        id: reqId,
        empName,
        employeeId: empId || targetEmpObj?.id || "",
        branch: targetBranch,
        type: "Lembur",
        date: dateStr,
        days: 0,
        durationLabel: `${hours} Jam`,
        hours,
        cashAmount: 0,
        note: `${note} (Dicatat ${caller.actorRoleLabel}: ${caller.actorName})`,
        status: "Disetujui",
        approvedBy: caller.actorName,
        approvedByRole: caller.actorRoleLabel,
        createdByLead: true,
        createdAt: nowIso,
        reviewedAt: nowIso,
      };

      const { error: insErr } = await sb.from("nf_office_hr_requests").upsert({
        id: reqId,
        tenant_id: tenantId,
        branch_id: String(targetEmpObj?.branch_id || deriveBranchId(targetBranch)),
        emp_name: empName,
        req_type: "Lembur",
        req_date: dateStr,
        status: "Disetujui",
        hours,
        cash_amount: 0,
        note: entryData.note,
        data: entryData,
        updated_at: nowIso,
      }, { onConflict: "tenant_id,id" });
      if (insErr) {
        return new Response(JSON.stringify({ ok: false, error: insErr.message }), { status: 500, headers: CORS_HEADERS });
      }

      if (targetEmail) {
        const otTitle = `⏱️ Lembur ${hours} Jam Dicatat`;
        const otBody = `${caller.actorName} (${caller.actorRoleLabel}) mencatat lembur ${hours} jam tgl ${dateStr}: ${note}`;
        await sendToRoleTargets({
          sb, fcmSaRaw, tgToken, tgChatId, tenantId,
          targetRole: "staff", targetPhone: "", targetEmail,
          title: otTitle, body: otBody,
          fcmData: { title: otTitle, body: otBody, target_role: "staff", event_type: "hr_general", ref_id: reqId, dedupe_key: `otlead:${reqId}`, reply_apikey: anonKey },
        });
      }

      return new Response(JSON.stringify({ ok: true, id: reqId, entry: entryData }), { headers: CORS_HEADERS });
    }

    // 2E. SIMPAN BATCH JADWAL SHIFT MINGGUAN (AMAN UNTUK KEPALA TOKO PER CABANG & OWNER/HR SEMUA CABANG)
    if (payload?.action === "hr_save_schedule_batch") {
      if (!sb) return new Response(JSON.stringify({ ok: false, error: "Supabase env missing" }), { status: 500, headers: CORS_HEADERS });
      const caller = await verifyCallerHrPrivilege(sb, req, tenantId);
      if (!caller.ok) return new Response(JSON.stringify({ ok: false, error: caller.error }), { status: caller.status, headers: CORS_HEADERS });

      const changes: any[] = Array.isArray(payload.changes) ? payload.changes : [];
      if (changes.length === 0) {
        return new Response(JSON.stringify({ ok: true, saved: 0, deleted: 0 }), { headers: CORS_HEADERS });
      }

      const nowIso = new Date().toISOString();
      const toUpsert: any[] = [];
      const toDeleteIds: string[] = [];

      for (const ch of changes) {
        const op = String(ch.op || "upsert");
        const id = String(ch.id || "").trim();
        const empId = String(ch.employeeId || "").trim();
        const empName = String(ch.employeeName || "").trim();
        const date = String(ch.date || ch.schedDate || "").slice(0, 10);
        const shiftName = String(ch.shiftName || "").trim();
        const note = String(ch.note || "").trim();
        const empObj = (caller.allEmps || []).find((e: any) =>
          (empId && String(e.id) === empId) ||
          (empName && String(e.name || e.data?.name || "").trim().toLowerCase() === empName.toLowerCase())
        ) || null;
        if (!caller.isOwner && !caller.isHr && !empObj) {
          return new Response(JSON.stringify({ ok: false, error: `Karyawan tidak terdaftar (${empName || empId}).` }), { status: 403, headers: CORS_HEADERS });
        }
        const empBranch = String(empObj?.branch || empObj?.data?.branch || ch.branch || caller.actorBranch);

        if (!caller.isOwner && !caller.isHr) {
          if (normalizeBranchKey(empBranch) !== normalizeBranchKey(caller.actorBranch)) {
            return new Response(JSON.stringify({ ok: false, error: `Tidak dapat mengubah jadwal cabang lain (${empName}).` }), { status: 403, headers: CORS_HEADERS });
          }
        }

        if (op === "delete") {
          if (id) toDeleteIds.push(id);
        } else if (id && date && empName && shiftName) {
          const rowData = {
            id,
            date,
            schedDate: date,
            employeeId: empId || empObj?.id || "",
            employeeName: empName,
            branch: empBranch,
            shiftName,
            note,
            updatedBy: caller.actorName,
            updatedAt: nowIso,
          };
          toUpsert.push({
            id,
            tenant_id: tenantId,
            branch_id: String(empObj?.branch_id || deriveBranchId(empBranch)),
            sched_date: date,
            employee_id: rowData.employeeId || null,
            employee_name: empName,
            shift_name: shiftName,
            note,
            data: rowData,
            updated_at: nowIso,
          });
        }
      }

      if (toUpsert.length > 0) {
        const { error: uErr } = await sb.from("nf_hr_schedules").upsert(toUpsert, { onConflict: "tenant_id,id" });
        if (uErr) return new Response(JSON.stringify({ ok: false, error: uErr.message }), { status: 500, headers: CORS_HEADERS });
      }
      if (toDeleteIds.length > 0) {
        if (!caller.isOwner && !caller.isHr) {
          const { data: existingDel } = await sb.from("nf_hr_schedules").select("id, branch_id, data").eq("tenant_id", tenantId).in("id", toDeleteIds);
          for (const ex of (existingDel || [])) {
            const exBr = String(ex.data?.branch || ex.branch_id || caller.actorBranch);
            if (normalizeBranchKey(exBr) !== normalizeBranchKey(caller.actorBranch)) {
              return new Response(JSON.stringify({ ok: false, error: "Tidak dapat menghapus jadwal milik cabang lain." }), { status: 403, headers: CORS_HEADERS });
            }
          }
        }
        const { error: dErr } = await sb.from("nf_hr_schedules").delete().eq("tenant_id", tenantId).in("id", toDeleteIds);
        if (dErr) return new Response(JSON.stringify({ ok: false, error: dErr.message }), { status: 500, headers: CORS_HEADERS });
      }

      return new Response(JSON.stringify({ ok: true, saved: toUpsert.length, deleted: toDeleteIds.length }), { headers: CORS_HEADERS });
    }

    // 3. DISPATCH ORDER PUSH INSTAN DARI APLIKASI (TERAUTENTIKASI: STAFF JWT / SERVICE ROLE / CUSTOMER ORDER TOKEN)
    if (payload?.action === "broadcast_customer_push") {
      if (!sb) return new Response(JSON.stringify({ ok: false, error: "Supabase env missing" }), { status: 500, headers: CORS_HEADERS });
      const isSrv = isServiceRoleRequest(req, serviceKey);
      if (!isSrv) {
        const caller = await verifyCallerHrPrivilege(sb, req, tenantId);
        if (!caller.ok || (!caller.isOwner && !caller.isHead)) {
          return new Response(JSON.stringify({ ok: false, error: "Akses ditolak: Broadcast Push khusus Owner / Kepala Toko." }), { status: 403, headers: CORS_HEADERS });
        }
      }
      if (!fcmSaRaw) {
        return new Response(JSON.stringify({ ok: false, error: "FIREBASE_SERVICE_ACCOUNT_JSON belum terpasang di Edge Function." }), { status: 500, headers: CORS_HEADERS });
      }
      const title = String(payload.title || "Promo Segar NutriFresh!").trim().slice(0, 110);
      const bodyText = String(payload.body || "").trim().slice(0, 320);
      const rawImageUrl = String(payload.image_url || "").trim().slice(0, 650);
      const imageUrl = /^https:\/\//i.test(rawImageUrl) ? rawImageUrl : "";
      const rawAction = String(payload.target_action || "promo_popup").trim().toLowerCase();
      const targetAction = ["promo_popup", "obral", "parcel", "member_rewards"].includes(rawAction) ? rawAction : "promo_popup";
      const promoRefId = `PROMO:${targetAction}`;
      if (!bodyText) {
        return new Response(JSON.stringify({ ok: false, error: "Isi pesan promo tidak boleh kosong." }), { status: 400, headers: CORS_HEADERS });
      }
      const targetMode = String(payload.target_mode || "all_apk").trim().toLowerCase();
      const rawPhones: string[] = Array.isArray(payload.target_phones)
        ? payload.target_phones.map((x: any) => normPhone(x)).filter((x: string) => x.length >= 9)
        : [];
      const phoneSet = new Set(rawPhones);
      if (targetMode === "filtered" && phoneSet.size === 0) {
        return new Response(JSON.stringify({ ok: true, tokensFound: 0, fcmSent: 0, note: "Tidak ada nomor pelanggan yang cocok dengan filter ini." }), { headers: CORS_HEADERS });
      }

      const { data: devs, error: devErr } = await sb
        .from("nf_push_devices")
        .select("token, customer_phone")
        .eq("tenant_id", tenantId)
        .eq("app_role", "customer")
        .limit(5000);
      if (devErr) {
        return new Response(JSON.stringify({ ok: false, error: devErr.message }), { status: 500, headers: CORS_HEADERS });
      }
      let matched = devs || [];
      if (targetMode === "filtered") {
        matched = matched.filter((d: any) => {
          const ph = normPhone(d.customer_phone);
          return Boolean(ph && phoneSet.has(ph));
        });
      }
      const tokens = Array.from(new Set(matched.map((d: any) => String(d.token || "").trim()).filter(Boolean)));
      if (tokens.length === 0) {
        return new Response(JSON.stringify({ ok: true, tokensFound: 0, fcmSent: 0, note: "Belum ada perangkat APK pelanggan terdaftar untuk filter ini." }), { headers: CORS_HEADERS });
      }

      // Simpan info promo terbaru ke store_settings (scoped tenant_id) agar saat pelanggan tap notif, APK menampilkan detail promo terbaru
      try {
        const { data: setRow } = await sb
          .from("nf_settings")
          .select("data")
          .eq("tenant_id", tenantId)
          .eq("id", "store_settings")
          .limit(1)
          .maybeSingle();
        const prevData = (setRow && setRow.data && typeof setRow.data === "object") ? setRow.data : {};
        const nextData = {
          ...prevData,
          latestBroadcastPromo: {
            id: `PROMO-${Date.now()}`,
            title,
            body: bodyText,
            imageUrl,
            targetAction,
            sentAt: new Date().toISOString(),
          },
        };
        await sb
          .from("nf_settings")
          .update({ data: nextData, updated_at: new Date().toISOString() })
          .eq("tenant_id", tenantId)
          .eq("id", "store_settings");
      } catch (_spErr) {}

      const sa = JSON.parse(fcmSaRaw);
      const accessToken = await getGoogleAccessToken(sa);
      const fcmUrl = `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;
      let fcmSent = 0;
      const staleTokens: string[] = [];

      for (let i = 0; i < tokens.length; i += 20) {
        const chunk = tokens.slice(i, i + 20);
        await Promise.all(chunk.map(async (tok) => {
          try {
            const fcmRes = await fetch(fcmUrl, {
              method: "POST",
              headers: {
                "Authorization": `Bearer ${accessToken}`,
                "Content-Type": "application/json",
              },
              body: JSON.stringify({
                message: {
                  token: tok,
                  notification: imageUrl
                    ? { title, body: bodyText, image: imageUrl }
                    : { title, body: bodyText },
                  data: {
                    title,
                    body: bodyText,
                    image_url: imageUrl,
                    target_role: "customer",
                    event_type: "promo_broadcast",
                    ref_id: promoRefId,
                    nf_open_order_id: promoRefId,
                    promo_action: targetAction,
                    dedupe_key: `promo:${Date.now()}:${i}`,
                  },
                  android: {
                    priority: "high",
                    notification: imageUrl
                      ? { channel_id: "nutrifresh_alerts", sound: "default", image: imageUrl }
                      : { channel_id: "nutrifresh_alerts", sound: "default" },
                  },
                },
              }),
            });
            if (fcmRes.ok) {
              fcmSent++;
            } else {
              const errTxt = await fcmRes.text().catch(() => "");
              if (/UNREGISTERED|NOT_FOUND/i.test(errTxt)) staleTokens.push(tok);
            }
          } catch (_) {}
        }));
      }

      if (staleTokens.length > 0) {
        try {
          const { error: staleErr } = await sb
            .from("nf_push_devices")
            .delete()
            .eq("tenant_id", tenantId)
            .in("token", staleTokens);
          if (staleErr) console.warn("[broadcast_customer_push] stale token cleanup:", staleErr.message);
        } catch (_stErr) {}
      }

      return new Response(JSON.stringify({
        ok: true,
        tokensFound: tokens.length,
        fcmSent,
        hasImage: Boolean(imageUrl),
        staleCleaned: staleTokens.length,
      }), { headers: CORS_HEADERS });
    }

    // 2E. SIMPAN TITIK LOKASI RUMAH PELANGGAN (DIVERIFIKASI RECEIPT TOKEN)
    if (payload?.action === "customer_save_location") {
      if (!sb) return new Response(JSON.stringify({ ok: false, error: "Supabase env missing" }), { status: 500, headers: CORS_HEADERS });
      const orderId = String(payload.order_id || "").replace(/^#/, "").trim();
      const reqTok = String(payload.receipt_token || "").trim().toUpperCase();
      const lat = Number(payload.lat);
      const lng = Number(payload.lng);
      if (!orderId || !Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) {
        return new Response(JSON.stringify({ ok: false, error: "Koordinat lokasi tidak valid." }), { status: 400, headers: CORS_HEADERS });
      }
      const ordRec = await fetchOrderJson(sb, orderId, tenantId);
      const oData = ordRec?.data || {};
      const expectedTok = String(oData.receiptToken || oData.receipt_token || "").trim().toUpperCase();
      if (!ordRec || !timingSafeEqualStr(reqTok, expectedTok)) {
        return new Response(JSON.stringify({ ok: false, error: "Unauthorized: token pesanan tidak cocok." }), { status: 401, headers: CORS_HEADERS });
      }
      const nowIso = new Date().toISOString();
      const statusNow = String(oData.orderStatus || "").trim();
      const canModifyFee = statusNow === "" || statusNow === "Menunggu Timbang";
      const addrLabel = String(payload.address_label || "").trim().slice(0, 40);
      const branchName = String(payload.branch_name || "").trim().slice(0, 80);

      // Validasi & hitung ulang jarak/ongkir dari pengaturan cabang server saat masih Menunggu Timbang.
      let computedDistKm: number | null = null;
      let computedShipFee: number | null = null;
      try {
        const { data: stRow } = await sb
          .from("nf_settings")
          .select("data")
          .eq("tenant_id", tenantId)
          .eq("id", "store_settings")
          .maybeSingle();
        const stData = (stRow?.data && typeof stRow.data === "object") ? stRow.data : {};
        const branches = Array.isArray(stData.branches) ? stData.branches : [];
        const ordBranchId = String(oData.branchId || oData.branch_id || "cabang-1").trim().toLowerCase();
        const matchedBr = branches.find((b: any) => String(b?.id || "").trim().toLowerCase() === ordBranchId) || branches[0];
        const bLat = Number(matchedBr?.lat ?? -7.705366);
        const bLng = Number(matchedBr?.lng ?? 109.014959);
        if (Number.isFinite(bLat) && Number.isFinite(bLng)) {
          const toRad = (d: number) => (d * Math.PI) / 180;
          const dLat = toRad(lat - bLat);
          const dLng = toRad(lng - bLng);
          const a = Math.sin(dLat / 2) ** 2 + Math.cos(toRad(bLat)) * Math.cos(toRad(lat)) * Math.sin(dLng / 2) ** 2;
          const straightKm = 6371 * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
          computedDistKm = Number(Math.max(0.1, straightKm * 1.28).toFixed(2));
          if (canModifyFee && String(oData.deliveryMode || "").trim() === "Kirim ke Rumah") {
            const delivChannel = String(matchedBr?.deliveryChannel || stData.defaultDeliveryChannel || "").trim().toLowerCase();
            const feeMode = String(matchedBr?.shippingMode || (delivChannel === "staff" ? "branch_tariff" : "ojol")).trim().toLowerCase();
            const freeMin = Number(matchedBr?.freeShippingMinOrder || stData.freeShippingMinOrder || 0);
            const freeMaxKm = Number(matchedBr?.freeShippingMaxKm || 0);
            const estTotal = Number(oData.total || oData.estimatedTotal || 0);
            const withinFreeDist = freeMaxKm <= 0 || computedDistKm <= freeMaxKm;
            if (delivChannel === "ojol" && feeMode === "ojol") {
              computedShipFee = 0;
            } else if (freeMin > 0 && estTotal >= freeMin && withinFreeDist) {
              computedShipFee = 0;
            } else if (delivChannel === "staff" || matchedBr?.shippingBaseFee !== undefined || matchedBr?.shippingPerKmFee !== undefined) {
              const baseFee = Math.max(0, Number(matchedBr?.shippingBaseFee ?? 0));
              const baseKm = Math.max(0, Number(matchedBr?.shippingBaseKm ?? 0));
              const perKm = Math.max(0, Number(matchedBr?.shippingPerKmFee ?? matchedBr?.ratePerKm ?? 2500));
              const extraKm = computedDistKm > baseKm ? Math.ceil(computedDistKm - baseKm) : 0;
              const rawFee = baseFee + (extraKm * perKm);
              computedShipFee = rawFee <= 0 ? 0 : Math.round(rawFee / 500) * 500;
            } else if (feeMode === "flat") {
              computedShipFee = Math.max(0, Math.round(Number(matchedBr?.flatFee ?? 5000)));
            } else if (feeMode === "per_km") {
              const rate = Math.max(0, Number(matchedBr?.ratePerKm ?? 2500));
              computedShipFee = Math.round((computedDistKm * rate) / 500) * 500;
            } else {
              const reqFee = Number(payload.shipping_fee);
              if (Number.isFinite(reqFee) && reqFee >= 0 && reqFee <= 250000) {
                computedShipFee = Math.round(reqFee);
              }
            }
          }
        }
      } catch (_stErr) {}

      const merged: Record<string, any> = {
        ...oData,
        customerLat: lat,
        customerLng: lng,
        customerLocAt: nowIso,
      };
      if (canModifyFee && computedShipFee !== null) {
        merged.shippingFee = computedShipFee;
      }
      if (computedDistKm !== null) {
        merged.distanceKm = computedDistKm;
      } else {
        const distKm = Number(payload.distance_km);
        if (Number.isFinite(distKm) && distKm >= 0 && distKm <= 250) {
          merged.distanceKm = Number(distKm.toFixed(2));
        }
      }
      if (addrLabel) merged.addressLabel = addrLabel;
      if (branchName && canModifyFee) merged.branchName = branchName;
      const updPayload: Record<string, any> = { data: merged, updated_at: nowIso };
      if (canModifyFee && computedShipFee !== null) updPayload.shipping_fee = computedShipFee;
      await sb.from("nf_online_orders").update(updPayload).eq("tenant_id", tenantId).eq("id", ordRec.id);
      return new Response(JSON.stringify({ ok: true, lat, lng, shippingFee: merged.shippingFee ?? null, distanceKm: merged.distanceKm ?? null }), { headers: CORS_HEADERS });
    }

    // 2F. LIVE LOCATION KURIR STAFF (REAL-TIME SEPERTI WA + AUTO NOTIF MENDEKAT <=300m & SAMPAI <=60m)
    if (payload?.action === "courier_live_location" || payload?.action === "courier_arrived_ping") {
      if (!sb) return new Response(JSON.stringify({ ok: false, error: "Supabase env missing" }), { status: 500, headers: CORS_HEADERS });
      const isSrv = isServiceRoleRequest(req, serviceKey);
      const staffAuth = isSrv ? { ok: true, isOwner: true, email: "", name: "Kurir NutriFresh" } : await verifyAuthenticatedStaff(sb, req, tenantId);
      if (!staffAuth.ok) {
        return new Response(JSON.stringify({ ok: false, error: "Unauthorized: khusus akun Staff terdaftar." }), { status: 401, headers: CORS_HEADERS });
      }
      const orderId = String(payload.order_id || "").replace(/^#/, "").trim();
      if (!orderId) {
        return new Response(JSON.stringify({ ok: false, error: "order_id wajib diisi." }), { status: 400, headers: CORS_HEADERS });
      }
      const ordRec = await fetchOrderJson(sb, orderId, tenantId);
      if (!ordRec) {
        return new Response(JSON.stringify({ ok: false, error: "Pesanan tidak ditemukan." }), { status: 404, headers: CORS_HEADERS });
      }
      const oData = ordRec.data || {};
      const stNow = String(oData.orderStatus || "").trim();
      if (stNow !== "Diantar Kurir") {
        return new Response(JSON.stringify({ ok: true, stopped: true, reason: "Order bukan lagi Diantar Kurir" }), { headers: CORS_HEADERS });
      }

      const nowIso = new Date().toISOString();
      const courierName = String(payload.courier_name || oData.courierName || staffAuth.name || "Kurir NutriFresh").slice(0, 60);
      const targetPhone = normPhone(oData.customerPhone || "");
      const ordCode = String(oData.orderCode || ordRec.id);

      // Mode manual 1-ketuk dari Staff: "Sudah Sampai Lokasi"
      if (payload.action === "courier_arrived_ping") {
        const merged = {
          ...oData,
          courierArrivedManualAt: nowIso,
          arrivedNotifiedAt: nowIso,
          approachingNotifiedAt: oData.approachingNotifiedAt || nowIso,
        };
        await sb.from("nf_online_orders").update({ data: merged, updated_at: nowIso }).eq("tenant_id", tenantId).eq("id", ordRec.id);
        const title = `📍 Kurir Sudah Sampai di Lokasi! #${ordCode}`;
        const body = `${courierName} sudah tiba di depan alamat Anda. Silakan temui kurir untuk menerima pesanan.`;
        const fcmData: Record<string, string> = {
          title, body, target_role: "customer", event_type: "order_status",
          ref_id: ordRec.id, order_status: "Diantar Kurir", courier_name: courierName,
          dedupe_key: `arrived-manual:${ordRec.id}:${Math.floor(Date.now() / 60000)}`,
          reply_apikey: anonKey,
        };
        await populateOrderEnrichment(fcmData, ordRec.id, merged, "customer", false, body, serviceKey);
        const pushRes = await sendToRoleTargets({
          sb, fcmSaRaw, tgToken, tgChatId, tenantId,
          targetRole: "customer", targetPhone, targetEmail: "",
          title, body, fcmData,
        });
        return new Response(JSON.stringify({ ok: true, arrivedPingSent: true, pushRes }), { headers: CORS_HEADERS });
      }

      const lat = Number(payload.lat);
      const lng = Number(payload.lng);
      if (!Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) {
        return new Response(JSON.stringify({ ok: false, error: "Koordinat GPS kurir tidak valid." }), { status: 400, headers: CORS_HEADERS });
      }
      const accuracy = Number.isFinite(Number(payload.accuracy)) ? Math.round(Number(payload.accuracy)) : null;
      const speed = Number.isFinite(Number(payload.speed)) ? Math.max(0, Number(payload.speed)) : null;
      const heading = Number.isFinite(Number(payload.heading)) ? Math.round(Number(payload.heading)) : null;

      let distM: number | null = null;
      const cLat = Number(oData.customerLat);
      const cLng = Number(oData.customerLng);
      if (Number.isFinite(cLat) && Number.isFinite(cLng) && (Math.abs(cLat) > 0.001 || Math.abs(cLng) > 0.001)) {
        const toRad = (d: number) => (d * Math.PI) / 180;
        const R = 6371000;
        const dLat = toRad(cLat - lat);
        const dLng = toRad(cLng - lng);
        const a = Math.sin(dLat / 2) ** 2 + Math.cos(toRad(lat)) * Math.cos(toRad(cLat)) * Math.sin(dLng / 2) ** 2;
        distM = Math.round(2 * R * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a)));
      }

      const merged: Record<string, any> = {
        ...oData,
        courierLiveLat: lat,
        courierLiveLng: lng,
        courierLiveAccuracy: accuracy,
        courierLiveSpeed: speed,
        courierLiveHeading: heading,
        courierLiveAt: nowIso,
        courierLiveDistanceM: distM,
      };

      let notifSentType = "";
      if (distM !== null && targetPhone) {
        if (distM <= 65 && !oData.arrivedNotifiedAt) {
          merged.arrivedNotifiedAt = nowIso;
          if (!merged.approachingNotifiedAt) merged.approachingNotifiedAt = nowIso;
          notifSentType = "arrived";
          const title = `📍 Kurir Sudah Sampai di Lokasi! #${ordCode}`;
          const body = `${courierName} sudah tiba di depan alamat Anda (±${Math.max(10, distM)} m). Yuk bersiap menerima pesanan!`;
          const fcmData: Record<string, string> = {
            title, body, target_role: "customer", event_type: "order_status",
            ref_id: ordRec.id, order_status: "Diantar Kurir", courier_name: courierName,
            dedupe_key: `geo-arrived:${ordRec.id}`, reply_apikey: anonKey,
          };
          await populateOrderEnrichment(fcmData, ordRec.id, merged, "customer", false, body, serviceKey);
          await sendToRoleTargets({
            sb, fcmSaRaw, tgToken, tgChatId, tenantId,
            targetRole: "customer", targetPhone, targetEmail: "",
            title, body, fcmData,
          }).catch(() => {});
        } else if (distM <= 300 && !oData.approachingNotifiedAt) {
          merged.approachingNotifiedAt = nowIso;
          notifSentType = "approaching";
          const etaMin = Math.max(1, Math.round(distM / 250));
          const title = `🛵 Kurir Sudah Dekat! (±${distM} m) • #${ordCode}`;
          const body = `${courierName} diperkirakan tiba dalam ±${etaMin} menit lagi. Yuk bersiap menerima pesanan!`;
          const fcmData: Record<string, string> = {
            title, body, target_role: "customer", event_type: "order_status",
            ref_id: ordRec.id, order_status: "Diantar Kurir", courier_name: courierName,
            dedupe_key: `geo-near:${ordRec.id}`, reply_apikey: anonKey,
          };
          await populateOrderEnrichment(fcmData, ordRec.id, merged, "customer", false, body, serviceKey);
          await sendToRoleTargets({
            sb, fcmSaRaw, tgToken, tgChatId, tenantId,
            targetRole: "customer", targetPhone, targetEmail: "",
            title, body, fcmData,
          }).catch(() => {});
        }
      }

      await sb.from("nf_online_orders").update({ data: merged, updated_at: nowIso }).eq("tenant_id", tenantId).eq("id", ordRec.id);
      return new Response(JSON.stringify({ ok: true, distM, notifSentType }), { headers: CORS_HEADERS });
    }

    // 2G. NOTIFIKASI TRANSFER STOK ANTAR CABANG KE POS CABANG TUJUAN
    if (payload?.action === "stock_transfer_push") {
      if (!sb) return new Response(JSON.stringify({ ok: false, error: "Supabase env missing" }), { status: 500, headers: CORS_HEADERS });
      const staffAuth = isServiceRoleRequest(req, serviceKey) ? { ok: true } : await verifyAuthenticatedStaff(sb, req, tenantId);
      if (!staffAuth.ok) {
        return new Response(JSON.stringify({ ok: false, error: "Unauthorized" }), { status: 401, headers: CORS_HEADERS });
      }
      const toBranch = String(payload.target_branch_id || "").trim().toLowerCase();
      const title = String(payload.title || "📦 Transfer Stok Antar Cabang").slice(0, 140);
      const body = String(payload.body || "Ada kiriman/permintaan stok antar cabang baru.").slice(0, 400);
      const refId = String(payload.transfer_id || "").trim();
      const fcmData: Record<string, string> = {
        title, body, target_role: "pos", event_type: "stock_transfer",
        ref_id: refId, branch_id: toBranch,
        dedupe_key: `trf:${refId || Date.now()}`, reply_apikey: anonKey,
      };
      const pushRes = await sendToRoleTargets({
        sb, fcmSaRaw, tgToken, tgChatId, tenantId,
        targetRole: "pos", targetPhone: "", targetEmail: "", targetBranchId: toBranch,
        title, body, fcmData,
      });
      return new Response(JSON.stringify({ ok: true, pushRes }), { headers: CORS_HEADERS });
    }

    // 2H. NOTIFIKASI KULAKAN / BONGKAR BARANG STAF KE OWNER (POS + OFFICE)
    if (payload?.action === "purchase_pending_owner_push") {
      if (!sb) return new Response(JSON.stringify({ ok: false, error: "Supabase env missing" }), { status: 500, headers: CORS_HEADERS });
      const staffAuth = isServiceRoleRequest(req, serviceKey) ? { ok: true, name: "Staf" } : await verifyAuthenticatedStaff(sb, req, tenantId);
      if (!staffAuth.ok) {
        return new Response(JSON.stringify({ ok: false, error: "Unauthorized" }), { status: 401, headers: CORS_HEADERS });
      }
      const purchaseId = String(payload.purchase_id || "").trim();
      const branchId = String(payload.branch_id || "").trim().toLowerCase();
      const title = String(payload.title || "📦 Kulakan Baru Menunggu Harga Owner").slice(0, 140);
      const body = String(payload.body || "Staf baru saja input bongkaran barang. Buka Office/POS untuk isi harga beli & harga jual.").slice(0, 400);

      const ownerEmails = new Set<string>();
      try {
        const [secRes, empRes] = await Promise.all([
          sb.from("nf_settings").select("data").eq("tenant_id", tenantId).eq("id", "security_config").limit(1),
          sb.from("nf_employees").select("email, role, status, data").eq("tenant_id", tenantId),
        ]);
        const secOwner = String(secRes.data?.[0]?.data?.ownerEmail || "").trim().toLowerCase();
        if (secOwner) ownerEmails.add(secOwner);
        for (const e of (empRes.data || [])) {
          const st = String(e.status || e.data?.status || "Aktif");
          if (st === "Non-Aktif") continue;
          const r = String(e.role || e.data?.role || "").toLowerCase();
          const em = String(e.email || e.data?.email || "").trim().toLowerCase();
          if (em && (r.includes("owner") || r.includes("pemilik"))) ownerEmails.add(em);
        }
      } catch (_) {}

      const allowedOwners = Array.from(ownerEmails);
      const baseData: Record<string, string> = {
        title,
        body,
        event_type: "purchase_pending_owner",
        ref_id: purchaseId,
        branch_id: branchId,
        dedupe_key: `pur_owner:${purchaseId || Date.now()}`,
        reply_apikey: anonKey,
      };

      const [officePush, posPush] = await Promise.all([
        sendToRoleTargets({
          sb, fcmSaRaw, tgToken, tgChatId, tenantId,
          targetRole: "office", targetPhone: "", targetEmail: "",
          allowedEmails: allowedOwners.length > 0 ? allowedOwners : null,
          title, body, fcmData: { ...baseData, target_role: "office" },
        }),
        sendToRoleTargets({
          sb, fcmSaRaw, tgToken: "", tgChatId: "", tenantId,
          targetRole: "pos", targetPhone: "", targetEmail: "",
          allowedEmails: allowedOwners.length > 0 ? allowedOwners : null,
          title, body, fcmData: { ...baseData, target_role: "pos" },
        }),
      ]);

      return new Response(
        JSON.stringify({ ok: true, ownerEmailsCount: allowedOwners.length, officePush, posPush }),
        { headers: CORS_HEADERS },
      );
    }

    if (payload?.action === "dispatch_order_push") {
      if (!sb) return new Response(JSON.stringify({ ok: false, error: "Supabase env missing" }), { status: 500, headers: CORS_HEADERS });
      const orderId = String(payload.order_id || "").replace(/^#/, "").trim();
      const rawTargetRoles: string[] = Array.isArray(payload.target_roles)
        ? payload.target_roles.map((r: any) => String(r || "").toLowerCase()).filter(Boolean)
        : [String(payload.target_role || "").toLowerCase()].filter(Boolean);
      const isSrv = isServiceRoleRequest(req, serviceKey);
      const staffAuth = isSrv ? { ok: true, isOwner: true, email: "", name: "System" } : await verifyAuthenticatedStaff(sb, req, tenantId);

      const ordRec = orderId ? await fetchOrderJson(sb, orderId, tenantId) : null;
      const oData = ordRec?.data || {};
      let targetRoles = rawTargetRoles;

      if (!staffAuth.ok) {
        // Klien anon (pelanggan) HANYA boleh memicu push menuju POS/Staff untuk pesanan nyata aktif dengan receipt_token cocok!
        const reqTok = String(payload.receipt_token || "").trim().toUpperCase();
        const expectedTok = String(oData.receiptToken || oData.receipt_token || "").trim().toUpperCase();
        if (!ordRec || !timingSafeEqualStr(reqTok, expectedTok)) {
          return new Response(JSON.stringify({ ok: false, error: "Unauthorized: autentikasi staf atau token pesanan diperlukan." }), { status: 401, headers: CORS_HEADERS });
        }
        const stLow = String(oData.orderStatus || "").trim().toLowerCase();
        const rawEvt = String(payload.event_type || "").trim().toLowerCase();
        const cancelAgeMs = oData.cancelledAt ? (Date.now() - new Date(String(oData.cancelledAt)).getTime()) : 9999999;
        const allowRecentCancel = rawEvt === "customer_cancelled" && stLow.includes("batal") && cancelAgeMs >= 0 && cancelAgeMs <= 180000;
        if ((stLow === "selesai" || stLow.includes("batal")) && !allowRecentCancel) {
          return new Response(JSON.stringify({ ok: false, error: "Pesanan sudah selesai/dibatalkan." }), { status: 403, headers: CORS_HEADERS });
        }
        targetRoles = rawTargetRoles.filter((r) => r === "pos" || r === "staff");
        if (targetRoles.length === 0) {
          return new Response(JSON.stringify({ ok: false, error: "Forbidden target role" }), { status: 403, headers: CORS_HEADERS });
        }
      } else if (!isSrv && !staffAuth.isOwner && targetRoles.includes("customer")) {
        // Non-owner staf hanya boleh kirim push ke nomor pelanggan yang terikat pada pesanan nyata
        const ordPhone = normPhone(oData.customerPhone || "");
        const reqPhone = normPhone(payload.target_phone || ordPhone);
        if (!ordRec || !ordPhone || reqPhone !== ordPhone) {
          return new Response(JSON.stringify({ ok: false, error: "Forbidden: target pelanggan harus sesuai pesanan aktif." }), { status: 403, headers: CORS_HEADERS });
        }
      }

      const targetPhone = normPhone(staffAuth.ok ? (payload.target_phone || oData.customerPhone || "") : (oData.customerPhone || ""));
      const targetEmail = staffAuth.ok ? String(payload.target_email || "").trim().toLowerCase() : "";
      const assignedEmail = staffAuth.ok ? String(payload.assigned_email || "").trim().toLowerCase() : "";
      const staffRoutingMode = staffAuth.ok ? String(payload.staff_routing_mode || "auto").trim().toLowerCase() : "auto";
      const rawEventType = String(payload.event_type || "order_status").trim().toLowerCase();
      const eventType = staffAuth.ok
        ? rawEventType
        : (["chat", "new_order", "new_parcel", "payment_proof", "customer_approved", "customer_cancelled"].includes(rawEventType) ? rawEventType : "order_status");
      const custNameSafe = String(oData.customerName || "Pelanggan").slice(0, 40);
      const ordCodeSafe = String(oData.orderCode || orderId);
      const title = staffAuth.ok
        ? String(payload.title || "NutriFresh").slice(0, 140)
        : (eventType === "chat"
          ? `💬 Pesan dari ${custNameSafe} (#${ordCodeSafe})`
          : (eventType === "new_order"
            ? `🔔 Order Baru Masuk! #${ordCodeSafe}`
            : (eventType === "new_parcel"
              ? `🎁 PO Parsel Baru! #${ordCodeSafe}`
              : (eventType === "payment_proof"
                ? `💳 Bukti Bayar Masuk! #${ordCodeSafe}`
                : (eventType === "customer_approved"
                  ? `✅ Pelanggan ACC Timbangan! #${ordCodeSafe}`
                  : (eventType === "customer_cancelled"
                    ? `❌ Pesanan Dibatalkan Pelanggan #${ordCodeSafe}`
                    : `📦 Update Pesanan #${ordCodeSafe}`)))))).slice(0, 140);
      // Untuk klien anon, turunkan body/chat/status/cabang langsung dari DB agar tidak bisa di-spoof!
      const chatsArr = Array.isArray(oData.orderChat) ? oData.orderChat : [];
      const lastCustChat = [...chatsArr].reverse().find((m: any) => String(m?.sender || "") === "customer");
      const dbSafeBody = eventType === "chat"
        ? String(lastCustChat?.text || `Pesan baru dari ${custNameSafe}`).slice(0, 300)
        : (eventType === "new_order"
          ? `${custNameSafe} memesan ${buildItemsSummary(oData)} (${formatRp(Number(oData.estimatedTotal) || 0)})`
          : (eventType === "new_parcel"
            ? `${custNameSafe} mengajukan PO Parsel (${formatRp(Number(oData.totalAmount) || Number(oData.estimatedTotal) || 0)})`
            : (eventType === "payment_proof"
              ? `${custNameSafe} mengunggah bukti bayar untuk #${ordCodeSafe}`
              : (eventType === "customer_approved"
                ? `${custNameSafe} menyetujui hasil timbangan #${ordCodeSafe}`
                : (eventType === "customer_cancelled"
                  ? `${custNameSafe} membatalkan pesanan #${ordCodeSafe}: ${String(oData.voidReason || "-")}`
                  : `Update pesanan #${ordCodeSafe} (${String(oData.orderStatus || "-")})`)))));
      const body = (staffAuth.ok ? String(payload.body || dbSafeBody) : dbSafeBody).slice(0, 500);
      const statusNow = String(oData.orderStatus || (staffAuth.ok ? payload.order_status : "") || "");
      const dedupeKey = staffAuth.ok
        ? String(payload.dedupe_key || `${eventType}:${orderId}:${statusNow}:${Math.floor(Date.now() / 15000)}`)
        : `${eventType}:${orderId}:${statusNow}:${Math.floor(Date.now() / 15000)}`;
      const isChat = eventType === "chat";

      const perRoleResults: Record<string, unknown> = {};
      for (const tRole of targetRoles) {
        let allowedStaff: string[] | null = null;
        if (tRole === "staff" && !targetEmail && ["order_status", "chat", "delivery"].includes(eventType)) {
          if (isChat && String(oData.deliveryChannel || "").toLowerCase() === "ojol") {
            perRoleResults[tRole] = { skipped: "ojol_order" };
            continue;
          }
          allowedStaff = await resolveEligibleStaffEmails(
            sb,
            tenantId,
            assignedEmail || String(oData.courierEmail || ""),
            staffRoutingMode,
          );
        }

        const fcmData: Record<string, string> = {
          title,
          body,
          target_role: tRole,
          event_type: eventType,
          ref_id: orderId,
          dedupe_key: dedupeKey,
          reply_apikey: anonKey,
        };
        if (staffAuth.ok) {
          if (payload.silent_live_only) fcmData.silent_live_only = "1";
          if (payload.skip_live_order) fcmData.skip_live_order = "1";
          if (payload.sender_name) fcmData.sender_name = String(payload.sender_name);
          if (payload.chat_text) fcmData.chat_text = String(payload.chat_text);
          if (payload.order_status) fcmData.order_status = String(payload.order_status);
          if (payload.courier_name) fcmData.courier_name = String(payload.courier_name);
          if (payload.receipt_token) fcmData.receipt_token = String(payload.receipt_token);
          if (payload.total_text) fcmData.total_text = String(payload.total_text);
        }

        if (ordRec) {
          await populateOrderEnrichment(fcmData, ordRec.id, oData, tRole, isChat, body, serviceKey);
        }

        const orderBranchId = String((staffAuth.ok ? payload.branch_id : "") || oData.branchId || oData.branch_id || "").trim().toLowerCase();
        perRoleResults[tRole] = await sendToRoleTargets({
          sb, fcmSaRaw, tgToken, tgChatId, tenantId,
          targetRole: tRole, targetPhone, targetEmail,
          targetBranchId: (tRole === "pos" || tRole === "staff") ? orderBranchId : "",
          allowedEmails: allowedStaff,
          title, body, fcmData,
        });
      }

      return new Response(JSON.stringify({ ok: true, results: perRoleResults }), { headers: CORS_HEADERS });
    }

    // 4. WEBHOOK INSERT DARI public.nf_push_outbox (WAJIB SERVICE ROLE AUTHORIZATION)
    if (!isServiceRoleRequest(req, serviceKey)) {
      return new Response(JSON.stringify({ ok: false, error: "Unauthorized webhook caller" }), { status: 401, headers: CORS_HEADERS });
    }
    const rec = payload?.record || payload;
    if (!rec || !rec.title) {
      return new Response(JSON.stringify({ ok: false, reason: "empty payload" }), { status: 400, headers: CORS_HEADERS });
    }
    const targetRole = String(rec.target_role || "").toLowerCase();
    const targetPhone = normPhone(rec.target_phone || "");
    const targetEmail = String(rec.target_email || "").trim().toLowerCase();
    const title = String(rec.title || "NutriFresh");
    const body = String(rec.body || "");
    const refId = String(rec.ref_id || "");

    const isOperationalOrder = Boolean(refId && (refId.startsWith("ORD-") || refId.startsWith("PO-")));
    let allowedStaff: string[] | null = null;
    if (targetRole === "staff" && !targetEmail && isOperationalOrder && sb) {
      allowedStaff = await resolveEligibleStaffEmails(sb, tenantId, "", "auto");
    }

    const fcmData: Record<string, string> = {
      title,
      body,
      target_role: targetRole,
      event_type: isOperationalOrder ? "order_status" : "hr_general",
      ref_id: refId,
      outbox_id: String(rec.id || ""),
      dedupe_key: rec.id ? `outbox:${rec.id}` : `outbox:${refId}:${title}`,
      reply_apikey: anonKey,
    };

    if (sb && isOperationalOrder) {
      const ordRec = await fetchOrderJson(sb, refId, tenantId);
      if (ordRec) {
        await populateOrderEnrichment(fcmData, ordRec.id, ordRec.data, targetRole, false, body, serviceKey);
      }
    }

    const res = await sendToRoleTargets({
      sb, fcmSaRaw, tgToken, tgChatId, tenantId,
      targetRole, targetPhone, targetEmail, allowedEmails: allowedStaff,
      title, body, fcmData,
    });

    if (rec.id !== undefined && rec.id !== null && sb) {
      await sb.from("nf_push_outbox").update({ sent_at: new Date().toISOString() }).eq("id", rec.id);
    }

    return new Response(JSON.stringify({ ok: true, ...res }), { headers: CORS_HEADERS });
  } catch (err) {
    console.error("[send-push] Fatal error:", String(err));
    return new Response(JSON.stringify({ ok: false, error: "Terjadi kesalahan internal server." }), { status: 500, headers: CORS_HEADERS });
  }
});
