import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const ALLOWED_ORIGINS = new Set([
  "https://transmindnusantararentalmobil.co.id",
  "https://www.transmindnusantararentalmobil.co.id",
  "https://transmind-nusantara-rental-mobil.panaungan22.workers.dev",
]);
const MAX_BODY_BYTES = 16_384;
const MEMORY_TYPES = new Set(["birthday", "important_date", "preference", "family_context", "travel_preference", "relationship_note"]);

function cors(origin: string | null) {
  return {
    "Access-Control-Allow-Origin": origin && ALLOWED_ORIGINS.has(origin) ? origin : "null",
    "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
    "Content-Type": "application/json; charset=utf-8",
    "Cache-Control": "no-store",
    "X-Content-Type-Options": "nosniff",
  };
}
function json(origin: string | null, data: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: cors(origin) });
}
function normalizePhone(value: unknown) {
  return String(value || "").replace(/[^0-9]/g, "").slice(0, 16);
}
function validMemory(value: unknown) {
  if (!Array.isArray(value)) return [];
  return value.slice(0, 8).flatMap((item: any) => {
    const type = String(item?.type || "");
    const text = String(item?.value || "").trim();
    if (!MEMORY_TYPES.has(type) || !text || text.length > 1000) return [];
    const date = item?.event_date ? String(item.event_date) : null;
    if (date && !/^\d{4}-\d{2}-\d{2}$/.test(date)) return [];
    return [{ type, value: text, event_date: date }];
  });
}

Deno.serve(async (req: Request) => {
  const origin = req.headers.get("origin");
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors(origin) });
  if (!origin || !ALLOWED_ORIGINS.has(origin)) return json(origin, { success: false, message: "Origin tidak diizinkan." }, 403);
  if (req.method !== "POST") return json(origin, { success: false, message: "Gunakan POST." }, 405);
  const declaredSize = Number(req.headers.get("content-length") || 0);
  if (declaredSize > MAX_BODY_BYTES) return json(origin, { success: false, message: "Permintaan terlalu besar." }, 413);

  const authorization = req.headers.get("authorization") || "";
  const token = authorization.match(/^Bearer\s+(.+)$/i)?.[1];
  if (!token) return json(origin, { success: false, message: "Sesi login diperlukan." }, 401);

  try {
    const raw = await req.text();
    if (new TextEncoder().encode(raw).byteLength > MAX_BODY_BYTES) return json(origin, { success: false, message: "Permintaan terlalu besar." }, 413);
    const body = JSON.parse(raw);
    if (body?.action !== "capture_lead") return json(origin, { success: false, message: "Aksi tidak didukung." }, 400);

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!supabaseUrl || !anonKey || !serviceKey) return json(origin, { success: false, message: "Konfigurasi layanan belum lengkap." }, 503);

    const userClient = createClient(supabaseUrl, anonKey, {
      auth: { persistSession: false, autoRefreshToken: false },
      global: { headers: { Authorization: "Bearer " + token } },
    });
    const { data: userData, error: userError } = await userClient.auth.getUser(token);
    if (userError || !userData.user) return json(origin, { success: false, message: "Sesi login tidak valid." }, 401);

    const [{ data: allowed, error: permissionError }, { data: organizationId, error: organizationError }] = await Promise.all([
      userClient.rpc("has_permission", { p_permission_code: "admin.manage" }),
      userClient.rpc("current_organization_id"),
    ]);
    if (permissionError || allowed !== true || organizationError || !organizationId) {
      return json(origin, { success: false, message: "Akses Customer Care tidak diizinkan." }, 403);
    }

    const name = String(body?.lead?.name || "").trim();
    const phone = normalizePhone(body?.lead?.phone);
    if (!name || name.length > 120 || phone.length < 9 || body?.lead?.consent !== true) {
      return json(origin, { success: false, message: "Nama, nomor telepon, dan persetujuan eksplisit wajib diisi." }, 400);
    }
    const sessionId = String(body?.session_id || "").trim().slice(0, 120) || null;
    const intent = String(body?.intent || "").slice(0, 60) || null;
    const humanRequired = body?.human_required === true;

    const adminClient = createClient(supabaseUrl, serviceKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const existing = await adminClient.from("customer_care_leads")
      .select("id")
      .eq("organization_id", organizationId)
      .eq("phone", phone)
      .eq("status", "open")
      .order("created_at", { ascending: false })
      .limit(1)
      .maybeSingle();

    const leadRow = {
      organization_id: organizationId,
      session_id: sessionId,
      name,
      phone,
      consent_status: "granted",
      source: "nexus_authenticated_customer_care",
      stage: humanRequired ? "human_review" : "qualified_lead",
      intent,
      status: "open",
      human_required: humanRequired,
      human_reason: humanRequired ? "Memerlukan pemeriksaan admin." : null,
      last_activity_at: new Date().toISOString(),
      metadata: { capture_channel: "authenticated_crm", created_by: userData.user.id },
    };
    const saved = existing.data?.id
      ? await adminClient.from("customer_care_leads").update(leadRow).eq("organization_id", organizationId).eq("id", existing.data.id).select("id").single()
      : await adminClient.from("customer_care_leads").insert({ ...leadRow, created_by: userData.user.id }).select("id").single();
    if (saved.error || !saved.data?.id) return json(origin, { success: false, message: "Lead tidak dapat disimpan." }, 500);

    const leadId = saved.data.id;
    const followups = [
      { stage: "30m", minutes: 30, message: "Tindak lanjuti kebutuhan rental pelanggan dan pastikan informasi kendaraan serta jadwal sudah jelas." },
      { stage: "1d", minutes: 1440, message: "Hubungi kembali pelanggan bila masih memerlukan bantuan, sesuai persetujuan yang diberikan." },
      { stage: "3d", minutes: 4320, message: "Periksa apakah kebutuhan pelanggan berubah dan tawarkan bantuan tanpa memaksa." },
      { stage: "7d", minutes: 10080, message: "Tinjau kembali status kebutuhan pelanggan dan hormati permintaan berhenti dihubungi." },
    ];
    const queueRows = followups.map((item) => ({
      organization_id: organizationId,
      lead_id: leadId,
      stage: item.stage,
      scheduled_at: new Date(Date.now() + item.minutes * 60_000).toISOString(),
      channel: "internal",
      message_body: item.message,
      status: "queued",
      requires_human: humanRequired,
      metadata: { consent_status: "granted", created_by: userData.user.id },
    }));
    const queued = await adminClient.from("customer_care_followup_queue").upsert(queueRows, { onConflict: "organization_id,lead_id,stage" });
    if (queued.error) return json(origin, { success: false, message: "Lead tersimpan, tetapi antrean follow-up perlu diperiksa admin." }, 207);

    const memories = validMemory(body?.lead?.memory);
    if (memories.length) {
      const rows = memories.map((item) => ({
        organization_id: organizationId,
        phone,
        name,
        memory_type: item.type,
        memory_value: item.value,
        event_date: item.event_date,
        source: "authenticated_customer_care",
        consent_status: "granted",
        active: true,
        metadata: { session_id: sessionId, created_by: userData.user.id },
      }));
      const memoryResult = await adminClient.from("customer_care_memory").insert(rows);
      if (memoryResult.error) return json(origin, { success: false, message: "Lead tersimpan, tetapi memori perlu diperiksa admin." }, 207);
    }

    return json(origin, { success: true, lead_id: leadId, organization_id: organizationId, followup_stages: followups.map((x) => x.stage) });
  } catch {
    return json(origin, { success: false, message: "Layanan Customer Care mengalami gangguan sementara." }, 400);
  }
});
