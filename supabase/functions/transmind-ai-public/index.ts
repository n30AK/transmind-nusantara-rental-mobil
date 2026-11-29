import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const ALLOWED_ORIGINS = new Set([
  "https://transmindnusantararentalmobil.co.id",
  "https://www.transmindnusantararentalmobil.co.id",
  "https://transmind-nusantara-rental-mobil.panaungan22.workers.dev",
]);
const MAX_BODY_BYTES = 8_192;
const WA_NUMBER = "628816654141";

function headers(origin: string | null) {
  return {
    "Access-Control-Allow-Origin": origin && ALLOWED_ORIGINS.has(origin) ? origin : "null",
    "Access-Control-Allow-Headers": "content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
    "Content-Type": "application/json; charset=utf-8",
    "Cache-Control": "no-store",
    "X-Content-Type-Options": "nosniff",
  };
}
function reply(origin: string | null, data: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: headers(origin) });
}
function classify(message: string) {
  const text = message.toLowerCase();
  const complaint = /(refund|pengembalian|komplain|keluhan|kecewa|kecelakaan|cedera|darurat|tidak aman)/i.test(text);
  const intent = /(harga|biaya|tarif|berapa|budget)/i.test(text)
    ? "pricing"
    : /(booking|pesan|reservasi|rental)/i.test(text)
    ? "booking"
    : /(wisata|libur|destinasi|perjalanan)/i.test(text)
    ? "travel_planning"
    : "rental_consultation";
  const tags: string[] = [];
  if (intent === "pricing") tags.push("harga");
  if (intent === "booking") tags.push("booking");
  if (/(driver|supir|sopir|pengemudi)/i.test(text)) tags.push("driver");
  if (/lepas\s*kunci/i.test(text)) tags.push("lepas_kunci");
  return { intent, tags, human_required: complaint };
}
function whatsapp(message: string) {
  return "https://wa.me/" + WA_NUMBER + "?text=" + encodeURIComponent(message);
}

Deno.serve(async (req: Request) => {
  const origin = req.headers.get("origin");
  if (req.method === "OPTIONS") return new Response("ok", { headers: headers(origin) });
  if (!origin || !ALLOWED_ORIGINS.has(origin)) return reply(origin, { success: false, message: "Origin tidak diizinkan." }, 403);
  if (req.method !== "POST") return reply(origin, { success: false, message: "Gunakan POST." }, 405);

  const declaredSize = Number(req.headers.get("content-length") || 0);
  if (declaredSize > MAX_BODY_BYTES) return reply(origin, { success: false, message: "Permintaan terlalu besar." }, 413);

  try {
    const raw = await req.text();
    if (new TextEncoder().encode(raw).byteLength > MAX_BODY_BYTES) return reply(origin, { success: false, message: "Permintaan terlalu besar." }, 413);
    const body = JSON.parse(raw);
    const message = String(body?.message || "").trim();
    const sessionId = String(body?.session_id || "").trim();
    if (!message || message.length > 2000 || !sessionId || sessionId.length > 120) {
      return reply(origin, { success: false, message: "Pesan atau sesi tidak valid." }, 400);
    }

    const triage = classify(message);
    let answer: string;
    if (triage.human_required) {
      answer = "Saya turut prihatin mendengar hal ini. Jika ada bahaya atau seseorang terluka, utamakan keselamatan dan hubungi layanan darurat setempat. Untuk keluhan, refund, perubahan booking, atau keputusan khusus, tim Transmind perlu memeriksa faktanya. Silakan hubungi admin melalui WhatsApp agar dapat ditangani langsung.";
    } else if (triage.intent === "pricing") {
      answer = "Saya bisa membantu menyiapkan estimasi, tetapi tidak akan menebak harga atau ketersediaan. Mohon sebutkan jenis kendaraan, layanan (lepas kunci/dengan driver), tanggal, tujuan, dan durasi. Admin akan mengonfirmasi harga final.";
    } else if (triage.intent === "booking") {
      answer = "Baik, saya bantu susun kebutuhan booking. Mohon siapkan kendaraan, tanggal mulai dan selesai, area/tujuan, jumlah penumpang, serta pilihan lepas kunci atau dengan driver. Booking belum dianggap terkonfirmasi sampai tim operasional menyetujuinya.";
    } else if (triage.intent === "travel_planning") {
      answer = "Ceritakan asal, tujuan, tanggal, durasi, dan jumlah penumpang. Saya bantu merapikan kebutuhan perjalanan; ketersediaan armada tetap perlu dikonfirmasi tim operasional.";
    } else {
      answer = "Saya siap membantu informasi layanan rental Transmind, pilihan kendaraan, kebutuhan perjalanan, dan langkah booking. Ceritakan kebutuhan Anda. Untuk harga dan ketersediaan final, tim Transmind akan melakukan konfirmasi.";
    }

    return reply(origin, {
      success: true,
      answer,
      intent: triage.intent,
      tags: triage.tags,
      human_required: triage.human_required,
      quote: null,
      whatsapp_link: whatsapp("Halo Transmind, saya ingin melanjutkan konsultasi rental dari Asisten AI."),
      data_policy: "public_chat_no_crm_read_or_write",
    });
  } catch {
    return reply(origin, { success: false, message: "Asisten AI sedang mengalami gangguan sementara." }, 400);
  }
});
