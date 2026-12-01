// Supabase Edge Function: send-push (NutriFresh v156.0)
// Fitur lengkap:
// 1. Direct Reply dari notifikasi Android (action: "direct_reply")
// 2. Konfirmasi Pesanan Diterima oleh Pelanggan untuk Ojol/Maxim (action: "customer_confirm_received")
// 3. Dispatch Push Instan dari POS / Katalog / Staff (action: "dispatch_order_push")
// 4. Smart Shift-Aware Staff Routing:
//    - Owner & Kepala Toko: SELALU dapat notifikasi (termasuk saat libur/di rumah)
//    - Kasir & Kurir: Hanya saat sedang bertugas (sudah Absen Masuk & belum Pulang, tidak Izin/Cuti) atau Siaga Antar ON
//    - Fallback otomatis jika semua Kurir sedang izin/tidak masuk -> alihkan ke tim bertugas + Siaga Antar + Kepala Toko
//    - Notifikasi HR Pribadi (Shift, Pengumuman, Cuti/Kasbon, Slip Gaji): Tetap masuk kapan saja
// 5. Database Webhook INSERT dari tabel public.nf_push_outbox

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};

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

async function fetchOrderJson(sb: any, orderId: string): Promise<{ id: string; data: Record<string, unknown> } | null> {
  if (!sb || !orderId) return null;
  const cleanId = String(orderId).replace(/^#/, "").trim();
  const { data } = await sb
    .from("nf_online_orders")
    .select("id, order_code, receipt_token, customer_name, customer_phone, delivery_mode, order_status, estimated_total, final_total, shipping_fee, data")
    .or(`id.eq.${cleanId},order_code.eq.${cleanId}`)
    .limit(1);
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

function populateOrderEnrichment(
  fcmData: Record<string, string>,
  ordId: string,
  oData: Record<string, unknown>,
  targetRole: string,
  isChat: boolean,
  fallbackBody: string,
) {
  const status = String(oData.orderStatus || oData.order_status || "Menunggu Timbang");
  const grand = (Number(oData.finalTotal) || Number(oData.estimatedTotal) || 0) + (Number(oData.shippingFee) || 0);
  const rTok = String(oData.receiptToken || oData.receipt_token || "");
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
      sb.from("nf_office_hr_requests").select("id, emp_name, type, status, date, data").eq("tenant_id", tenantId).eq("status", "Disetujui"),
      sb.from("nf_settings").select("data").eq("id", "security_config").limit(1),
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
      const t = String(r.type || r.data?.type || "").toLowerCase();
      if (!["cuti", "izin", "sakit"].some((k) => t.includes(k))) continue;
      const startDate = String(r.date || r.data?.date || "").slice(0, 10);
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
  allowedEmails?: string[] | null;
  title: string;
  body: string;
  fcmData: Record<string, string>;
}) {
  const { sb, fcmSaRaw, tgToken, tgChatId, tenantId, targetRole, targetPhone, targetEmail, allowedEmails, title, body, fcmData } = opts;
  const out: Record<string, unknown> = { targetRole, tokensFound: 0, fcmSent: 0, telegramSent: false };

  if (tgToken && tgChatId && ["pos", "staff", "office"].includes(targetRole) && fcmData.silent_live_only !== "1") {
    try {
      const roleTag = targetRole === "pos" ? "🖥️ POS KASIR" : (targetRole === "staff" ? "🛵 KURIR / STAFF" : "💼 OFFICE");
      const tgText = `<b>[${roleTag}] ${title}</b>\n${body}`;
      const tgRes = await fetch(`https://api.telegram.org/bot${tgToken}/sendMessage`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ chat_id: tgChatId, text: tgText, parse_mode: "HTML" }),
      });
      out.telegramSent = tgRes.ok;
    } catch (_) {}
  }

  if (!fcmSaRaw || !sb) return out;

  let q = sb.from("nf_push_devices").select("token, user_email").eq("tenant_id", tenantId);
  if (targetRole) q = q.eq("app_role", targetRole);
  if (targetRole === "customer" && targetPhone) q = q.eq("customer_phone", targetPhone);
  if (targetEmail && targetRole !== "customer") q = q.eq("user_email", targetEmail);

  const { data: devs, error: devErr } = await q.limit(150);
  if (devErr) out.deviceQueryError = devErr.message;

  let filteredDevs = devs || [];
  if (targetRole === "staff" && !targetEmail && Array.isArray(allowedEmails) && allowedEmails.length > 0) {
    const allowSet = new Set(allowedEmails.map((e) => e.toLowerCase()));
    filteredDevs = filteredDevs.filter((d: any) => allowSet.has(String(d.user_email || "").trim().toLowerCase()));
    out.smartStaffFilterCount = allowSet.size;
  }

  const tokens = Array.from(new Set(filteredDevs.map((d: any) => d.token).filter(Boolean)));
  out.tokensFound = tokens.length;
  if (tokens.length === 0) return out;

  const sa = JSON.parse(fcmSaRaw);
  const accessToken = await getGoogleAccessToken(sa);
  const fcmUrl = `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;

  const sends = tokens.map(async (token) => {
    try {
      const r = await fetch(fcmUrl, {
        method: "POST",
        headers: {
          "Authorization": `Bearer ${accessToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          message: {
            token,
            android: {
              priority: "HIGH",
              ttl: "3600s",
            },
            data: fcmData,
          },
        }),
      });
      if (r.ok) return true;
      const errTxt = await r.text();
      if (errTxt.includes("UNREGISTERED") || errTxt.includes("INVALID_ARGUMENT")) {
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
    sb.from("nf_employees").select("id, name, email, role, status, data").eq("tenant_id", tenantId),
    sb.from("nf_settings").select("data").eq("id", "security_config").limit(1),
  ]);
  const allEmps = empRes.data || [];
  const ownerEmail = String(secRes.data?.[0]?.data?.ownerEmail || "").trim().toLowerCase();
  const empRow = allEmps.find((e: any) => String(e.email || e.data?.email || "").trim().toLowerCase() === email) || null;
  const roles = empRow ? parseRoleList(empRow) : [];
  const roleJoined = roles.join(" ");

  const isOwner = Boolean((ownerEmail && email === ownerEmail) || roleJoined.includes("owner") || roleJoined.includes("pemilik"));
  const isHr = Boolean(roleJoined.includes("hr") || roleJoined.includes("sdm") || roleJoined.includes("personalia"));
  const isHead = Boolean(roleJoined.includes("kepala toko"));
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
    actorBranch: String(empRow?.data?.branch || "Cabang 1 - Cilacap Tengah"),
  };
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  try {
    const payload = await req.json();
    const supabaseUrl = (Deno.env.get("SUPABASE_URL") || "").trim();
    const serviceKey = (Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "").trim();
    const anonKey = (Deno.env.get("SUPABASE_ANON_KEY") || "").trim();
    const tgToken = (Deno.env.get("TELEGRAM_BOT_TOKEN") || "").trim();
    const tgChatId = (Deno.env.get("TELEGRAM_CHAT_ID") || "").trim();
    const fcmSaRaw = (Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON") || "").trim();
    const tenantId = String(payload?.tenant_id || payload?.record?.tenant_id || "nutrifresh");

    const sb = (supabaseUrl && serviceKey)
      ? createClient(supabaseUrl, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } })
      : null;

    // 1. DIRECT REPLY DARI NOTIFIKASI ANDROID
    if (payload?.action === "direct_reply") {
      if (!sb) return new Response(JSON.stringify({ ok: false, error: "Supabase env missing" }), { status: 500, headers: CORS_HEADERS });
      const orderId = String(payload.order_id || "").replace(/^#/, "").trim();
      const receiptToken = String(payload.receipt_token || "").trim().toUpperCase();
      const senderRole = String(payload.sender_role || "customer").trim();
      const senderName = String(payload.sender_name || (senderRole === "customer" ? "Pelanggan" : "Toko NutriFresh")).trim();
      const message = String(payload.message || "").trim();

      if (!orderId || !receiptToken || !message) {
        return new Response(JSON.stringify({ ok: false, error: "Data balasan tidak lengkap" }), { status: 400, headers: CORS_HEADERS });
      }
      const ordRec = await fetchOrderJson(sb, orderId);
      if (!ordRec) {
        return new Response(JSON.stringify({ ok: false, error: "Pesanan tidak ditemukan" }), { status: 404, headers: CORS_HEADERS });
      }
      const curData = ordRec.data;
      const expectedTok = String(curData.receiptToken || curData.receipt_token || "").trim().toUpperCase();
      if (!expectedTok || expectedTok !== receiptToken) {
        return new Response(JSON.stringify({ ok: false, error: "Token verifikasi pesanan tidak cocok" }), { status: 403, headers: CORS_HEADERS });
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
        .update({ data: curData, updated_at: new Date().toISOString() })
        .eq("id", ordRec.id);
      if (updErr) {
        return new Response(JSON.stringify({ ok: false, error: updErr.message }), { status: 500, headers: CORS_HEADERS });
      }

      const targetRoles = senderRole === "customer" ? ["pos", "staff"] : ["customer"];
      const notifTitle = `💬 Pesan dari ${senderName} (#${curData.orderCode || ordRec.id})`;
      const notifBody = message;
      const targetPhone = String(curData.customerPhone || "").replace(/\D/g, "");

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
        populateOrderEnrichment(fcmData, ordRec.id, curData, tRole, true, notifBody);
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
      const ordRec = await fetchOrderJson(sb, orderId);
      if (!ordRec) {
        return new Response(JSON.stringify({ ok: false, error: "Pesanan tidak ditemukan" }), { status: 404, headers: CORS_HEADERS });
      }
      const curData = ordRec.data;
      const expectedTok = String(curData.receiptToken || curData.receipt_token || "").trim().toUpperCase();
      if (!expectedTok || expectedTok !== receiptToken) {
        return new Response(JSON.stringify({ ok: false, error: "Token verifikasi pesanan tidak cocok" }), { status: 403, headers: CORS_HEADERS });
      }

      const pmLow = String(curData.paymentMethod || "").toLowerCase();
      const isCod = (pmLow.includes("cash") || pmLow.includes("tunai") || pmLow.includes("cod")) && String(curData.paymentStatus || "") !== "Lunas";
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
        .update({ order_status: nextStatus, data: curData, updated_at: new Date().toISOString() })
        .eq("id", ordRec.id);
      if (updErr) {
        return new Response(JSON.stringify({ ok: false, error: updErr.message }), { status: 500, headers: CORS_HEADERS });
      }

      // Sync PO Parsel mirror if applicable
      if (String(ordRec.id).startsWith("PO-") || curData.isParcelOrder) {
        await sb.from("nf_parcel_orders").update({ order_status: nextStatus, updated_at: new Date().toISOString() }).eq("id", ordRec.id).catch(() => {});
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
      populateOrderEnrichment(fcmData, ordRec.id, curData, "pos", false, posBody);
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
        .select("id, email, data")
        .eq("tenant_id", tenantId);
      if (empErr) {
        return new Response(JSON.stringify({ ok: false, error: empErr.message }), { status: 500, headers: CORS_HEADERS });
      }
      const empRow = (emps || []).find((e: any) => String(e.email || e.data?.email || "").trim().toLowerCase() === userEmail);
      if (!empRow) {
        return new Response(JSON.stringify({ ok: false, error: "Data karyawan tidak ditemukan untuk akun ini." }), { status: 404, headers: CORS_HEADERS });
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
        .eq("id", reqId)
        .limit(1);
      if (fetchErr || !rows || rows.length === 0) {
        return new Response(JSON.stringify({ ok: false, error: "Data pengajuan tidak ditemukan." }), { status: 404, headers: CORS_HEADERS });
      }
      const row = rows[0];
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
        if (!Number.isNaN(parsedH) && parsedH > 0) {
          if (curData.requestedHours === undefined && parsedH !== finalHours) {
            curData.requestedHours = finalHours;
          }
          finalHours = Math.round(parsedH * 2) / 2;
          curData.hours = finalHours;
          curData.durationLabel = `${finalHours} Jam`;
        }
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
          data: curData,
          updated_at: nowIso,
        })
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
              branch_id: "cabang-1",
              sched_date: dt,
              employee_id: schData.employeeId || null,
              employee_name: targetEmpName,
              shift_name: reqType,
              note: schNote,
              data: schData,
              updated_at: nowIso,
            }, { onConflict: "id" });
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
              branch_id: "cabang-1",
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
              branch_id: "cabang-1",
              sched_date: reqDate,
              employee_id: realBId || null,
              employee_name: empBName,
              shift_name: shiftA,
              note: noteB,
              data: { id: idB, date: reqDate, schedDate: reqDate, employeeId: realBId, employeeName: empBName, branch: String(empBObj?.data?.branch || targetBranch), shiftName: shiftA, note: noteB, autoFromHrId: reqId, updatedAt: nowIso },
              updated_at: nowIso,
            },
          ], { onConflict: "id" });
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
      if (!empName || !dateStr || hours <= 0 || !note) {
        return new Response(JSON.stringify({ ok: false, error: "Lengkapi nama karyawan, tanggal, jumlah jam (>0), dan alasan lembur." }), { status: 400, headers: CORS_HEADERS });
      }

      const targetEmpObj = (caller.allEmps || []).find((e: any) =>
        (empId && String(e.id) === empId) ||
        String(e.name || e.data?.name || "").trim().toLowerCase() === empName.toLowerCase()
      ) || null;
      const targetEmail = String(targetEmpObj?.email || targetEmpObj?.data?.email || "").trim().toLowerCase();
      const targetBranch = String(targetEmpObj?.data?.branch || caller.actorBranch);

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
        emp_name: empName,
        req_type: "Lembur",
        req_date: dateStr,
        status: "Disetujui",
        hours,
        cash_amount: 0,
        note: entryData.note,
        data: entryData,
        updated_at: nowIso,
      }, { onConflict: "id" });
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
        const empBranch = String(ch.branch || empObj?.data?.branch || caller.actorBranch);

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
            branch_id: "cabang-1",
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
        const { error: uErr } = await sb.from("nf_hr_schedules").upsert(toUpsert, { onConflict: "id" });
        if (uErr) return new Response(JSON.stringify({ ok: false, error: uErr.message }), { status: 500, headers: CORS_HEADERS });
      }
      if (toDeleteIds.length > 0) {
        const { error: dErr } = await sb.from("nf_hr_schedules").delete().in("id", toDeleteIds);
        if (dErr) return new Response(JSON.stringify({ ok: false, error: dErr.message }), { status: 500, headers: CORS_HEADERS });
      }

      return new Response(JSON.stringify({ ok: true, saved: toUpsert.length, deleted: toDeleteIds.length }), { headers: CORS_HEADERS });
    }

    // 3. DISPATCH ORDER PUSH INSTAN DARI APLIKASI (POS / KATALOG / STAFF)
    if (payload?.action === "dispatch_order_push") {
      const orderId = String(payload.order_id || "").replace(/^#/, "").trim();
      const targetRoles: string[] = Array.isArray(payload.target_roles)
        ? payload.target_roles.map((r: any) => String(r || "").toLowerCase()).filter(Boolean)
        : [String(payload.target_role || "").toLowerCase()].filter(Boolean);
      const targetPhone = String(payload.target_phone || "").replace(/\D/g, "");
      const targetEmail = String(payload.target_email || "").trim().toLowerCase();
      const assignedEmail = String(payload.assigned_email || "").trim().toLowerCase();
      const staffRoutingMode = String(payload.staff_routing_mode || "auto").trim().toLowerCase();
      const eventType = String(payload.event_type || "order_status");
      const title = String(payload.title || "NutriFresh");
      const body = String(payload.body || "");

      const ordRec = sb && orderId ? await fetchOrderJson(sb, orderId) : null;
      const oData = ordRec?.data || {};
      const statusNow = String(payload.order_status || oData.orderStatus || "");
      const dedupeKey = String(payload.dedupe_key || `${eventType}:${orderId}:${statusNow}:${Math.floor(Date.now() / 15000)}`);
      const isChat = eventType === "chat";

      const perRoleResults: Record<string, unknown> = {};
      for (const tRole of targetRoles) {
        let allowedStaff: string[] | null = null;
        if (tRole === "staff" && !targetEmail && ["order_status", "chat", "delivery"].includes(eventType)) {
          // Jangan bunyikan HP kurir staff bila chat berasal dari order yang sedang dikirim via Ojol/Maxim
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
        if (payload.silent_live_only) fcmData.silent_live_only = "1";
        if (payload.skip_live_order) fcmData.skip_live_order = "1";
        if (payload.sender_name) fcmData.sender_name = String(payload.sender_name);
        if (payload.chat_text) fcmData.chat_text = String(payload.chat_text);
        if (payload.order_status) fcmData.order_status = String(payload.order_status);
        if (payload.courier_name) fcmData.courier_name = String(payload.courier_name);
        if (payload.receipt_token) fcmData.receipt_token = String(payload.receipt_token);
        if (payload.total_text) fcmData.total_text = String(payload.total_text);

        if (ordRec) {
          populateOrderEnrichment(fcmData, ordRec.id, oData, tRole, isChat, body);
        }

        perRoleResults[tRole] = await sendToRoleTargets({
          sb, fcmSaRaw, tgToken, tgChatId, tenantId,
          targetRole: tRole, targetPhone, targetEmail, allowedEmails: allowedStaff,
          title, body, fcmData,
        });
      }

      return new Response(JSON.stringify({ ok: true, results: perRoleResults }), { headers: CORS_HEADERS });
    }

    // 4. WEBHOOK INSERT DARI public.nf_push_outbox (HR SHIFT, PENGUMUMAN, ACC, DLL.)
    const rec = payload?.record || payload;
    if (!rec || !rec.title) {
      return new Response(JSON.stringify({ ok: false, reason: "empty payload" }), { status: 400, headers: CORS_HEADERS });
    }
    const targetRole = String(rec.target_role || "").toLowerCase();
    const targetPhone = String(rec.target_phone || "").replace(/\D/g, "");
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
      const ordRec = await fetchOrderJson(sb, refId);
      if (ordRec) {
        populateOrderEnrichment(fcmData, ordRec.id, ordRec.data, targetRole, false, body);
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
    return new Response(JSON.stringify({ ok: false, error: String(err) }), { status: 500, headers: CORS_HEADERS });
  }
});
