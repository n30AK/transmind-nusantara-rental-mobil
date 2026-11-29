# Audit Kesiapan TRANSMIND NEXUS — Jalur Rp0

Tanggal audit: 29 November 2026  
Ruang lingkup: pemeriksaan read-only Supabase production dan development, serta status repository setelah PR #125 dan #126.

## Prinsip biaya dan keselamatan

- Target biaya tambahan: Rp0.
- Tidak membuat Supabase project atau staging branch berbayar.
- Tidak menjalankan migrasi, SQL tulis, deploy Edge Function, perubahan DNS, atau perubahan Cloudflare route pada production tanpa persetujuan eksplisit.
- Semua eksperimen database dilakukan pada project development yang sudah ada.
- Hasil development tidak boleh disebut sebagai bukti production apabila skema kedua project berbeda.

## Status infrastruktur dan repository

- Production Supabase project: `ynigwuutmqpnfnkhlaip`.
- Development sandbox: `unbysxbtzuncifugiqql`.
- Production Worker tetap pada URL workers.dev yang sudah berjalan; domain kustom belum tersedia.
- GitHub Pages deploy tetap dinonaktifkan sesuai keputusan sebelumnya.
- PR #125 dan #126 sudah digabung. Migrasi khusus sandbox berada di `supabase/staging-migrations/` dan fungsi CRM sandbox di `supabase/staging-functions/`, di luar jalur deploy default.
- Supabase staging branch ditawarkan dengan tarif US$0.01344/jam. Tidak dibuat karena target Rp0.

## Temuan audit read-only

### Production

1. Customer Care masih memiliki kebijakan RLS luas pada tabel leads, follow-up, dan learning. Migrasi admin-only yang sudah ada di repository belum diterapkan ke production.
2. Model membership tenant belum memadai untuk menegakkan isolasi Customer Care per organisasi. Tabel Customer Care production belum memiliki organization key yang sesuai dengan rancangan sandbox.
3. Fungsi Edge `transmind-ai` yang lama masih merupakan jalur AI production. Pemisahan AI publik dan CRM yang dibuat untuk sandbox belum menjadi deployment production.
4. Advisor mendeteksi fungsi `SECURITY DEFINER` yang dapat dipanggil role `authenticated`. Temuan ini harus ditinjau berdasarkan isi fungsi dan hak akses yang dimaksud; jangan mencabut seluruh grant secara massal karena sebagian merupakan RPC aplikasi yang memang dipakai.
5. Advisor juga mendeteksi fungsi booking publik `create_booking`, `create_booking_with_attribution`, dan `get_booking_driver_card` yang dapat dipanggil `anon`. Endpoint publik ini perlu pemeriksaan validasi input, pembatasan laju, enumerasi kode booking, dan kebocoran data sebelum dinyatakan aman.
6. Ada tabel RLS aktif tanpa policy. Kondisi ini biasanya menolak akses API bagi role biasa, tetapi setiap tabel harus diklasifikasikan: service-only, internal-only, atau salah konfigurasi.
7. Proteksi kata sandi bocor Supabase Auth dilaporkan belum aktif.
8. Tidak ada perubahan production yang dilakukan selama audit ini.

### Development sandbox

1. Pengujian penerimaan Customer Care lintas tenant, accounting, rekonsiliasi bank, reporting view, dan pencegahan eskalasi role sebelumnya lulus dengan fixture transaksi yang di-rollback.
2. Lima tabel Growth internal memiliki RLS aktif tanpa policy dan hak tabel hanya untuk `postgres` serta `service_role`. Ini merupakan pola service-only yang disengaja; jangan menambahkan policy pengguna hanya untuk menghilangkan lint.
3. Advisor masih melaporkan fungsi `SECURITY DEFINER` yang dapat dipanggil pengguna login. Perlu klasifikasi fungsi dan verifikasi pemeriksaan izin di dalam body fungsi.
4. Hasil sandbox bukan bukti kompatibilitas production karena struktur database berbeda.

## Prioritas kerja tanpa biaya

### P0 — Keamanan production (belum diterapkan)

- Bangun pemetaan `user_profiles` ke unit organisasi production yang benar.
- Tentukan model tenant untuk Customer Care dan relasikan data ke organisasi.
- Porting AI publik yang tidak memiliki akses CRM dan AI CRM yang memvalidasi JWT serta permission ke skema production yang sebenarnya.
- Tinjau setiap fungsi `SECURITY DEFINER`: caller yang sah, validasi `auth.uid()`, permission check, search_path aman, dan grant minimum.
- Tinjau endpoint booking publik: rate limiting gratis berbasis kuota aplikasi/Worker, respons anti-enumerasi, dan validasi data.
- Uji migrasi admin-only pada skema yang cocok sebelum ada rencana penerapan.

### P1 — Accounting dan transaksi

- Petakan skema accounting production sebelum mengadaptasi jurnal, pembayaran, settlement, refund, dan rekonsiliasi.
- Tambahkan acceptance test untuk debit/kredit seimbang, periode tertutup, lintas organisasi, idempotensi, refund, dan settlement.
- Jangan menganggap test accounting development telah membuktikan accounting production.

### P2 — Kesiapan rilis

- Pertahankan CI GitHub sebagai gerbang gratis.
- Jalankan smoke test Worker setelah perubahan runtime; catat jika pemeriksaan preview Cloudflare gagal atau tidak dapat diverifikasi.
- Domain kustom tetap ditunda sampai pengguna memiliki domain; jangan melakukan perubahan DNS.
- Dokumentasikan setiap batasan yang belum bisa diuji karena tidak ada staging production-shaped.

## Matriks status

| Area | Status |
|---|---|
| Target biaya tambahan Rp0 | Ditetapkan |
| Production tidak disentuh | Dipatuhi selama audit |
| PR #125 dan #126 | Sudah digabung |
| Uji sandbox Customer Care/accounting/RLS | Lulus pada skema development |
| Skema staging yang identik dengan production | Belum tersedia |
| AI publik/CRM terpisah di production | Belum |
| Customer Care tenant RLS production | Belum |
| Audit menyeluruh fungsi privileged production | Belum |
| Accounting production acceptance | Belum |
| Domain kustom | Belum ada |
| Kesiapan komersial penuh | Belum tercapai |

## Aturan rilis

TRANSMIND NEXUS belum boleh diberi status siap komersial penuh sebelum temuan P0 diselesaikan dan diuji terhadap skema production yang benar. Keterbatasan biaya tidak boleh dijadikan alasan untuk melewati pengujian keamanan. Jika sebuah pengujian tidak bisa dibuktikan secara gratis, tandai sebagai belum terverifikasi dan jangan melakukan perubahan production berdasarkan asumsi.
