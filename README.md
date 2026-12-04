# flutter_dapurkita

Aplikasi mobile Flutter untuk **DapurKita**, UMKM penjual sayur dan lauk matang.
Backend terhubung ke:

```text
https://project-akhir-umkm-dapur-kita-uxjc.vercel.app
```

## Fitur yang sudah ada

- Autentikasi: login, register (register diarahkan ke login), profil, logout.
- Sesi tersimpan aman dengan `flutter_secure_storage` + cache profil.
- Katalog produk, kategori, pencarian, dan detail produk.
- Keranjang dengan batasan jumlah sesuai stok.
- Checkout dengan alamat tersimpan (`address_id`), catatan, dan metode pembayaran.
- Pesanan: riwayat, detail item, status pesanan, upload bukti pembayaran.
- Notifikasi realtime untuk user dan admin, lengkap dengan detail produk, total, metode bayar, nama pemesan, dan waktu pesanan.
- Panel admin: dashboard & grafik, kelola produk, kategori, pesanan, biaya pengeluaran, dan data pelanggan.
- Dashboard ikut berubah realtime saat admin menambah/mengubah/menghapus pengeluaran.
- Filter kategori di homepage user ikut berubah saat admin menambah/mengubah/menghapus kategori (event Socket.IO + fallback refresh 20 detik).

## Ide Fitur Berikutnya (Admin)

### Kelola Metode Pembayaran + Verifikasi Bukti Pembayaran

**Status:** rencana, belum diimplementasikan.

#### Kenapa ini paling cocok
Alur pembayaran di project ini sudah ada, tetapi masih tersebar dan sebagian hardcode:

- `lib/screens/user/checkout_screen.dart` masih menuliskan pilihan `cod`, `transfer`, `qris` dan teks rekening/QRIS secara statis.
- `lib/screens/user/order_screen.dart` sudah bisa mengunggah bukti transfer ke `/api/payments/{id}/proof`.
- `lib/models/order_model.dart` sudah memiliki `paymentStatus` dan `proofUrl`.
- `lib/screens/admin/dashboard_screen.dart` sudah memiliki kartu **“Kelola Pesanan — Status & verifikasi bayar”**, tetapi belum ada aksi verifikasinya.
- Notifikasi dan dashboard sudah memiliki jalur realtime melalui `ApiService.notifyRealtime(...)` dan Socket.IO.

Jadi fitur ini tinggal **disambungkan**, bukan membuat domain baru dari nol.

#### Rencana implementasi

1. **Halaman admin “Metode Pembayaran”**
   - Tambah/edit metode: COD, Transfer Bank, QRIS.
   - Nomor rekening / QRIS dapat diubah admin tanpa rebuild aplikasi.
   - Aktif/nonaktif metode dan atur urutan tampilan.

2. **Checkout dinamis**
   - Ambil daftar metode pembayaran dari API, bukan hardcode.
   - Instruksi transfer/QRIS mengikuti data terbaru dari admin.
   - Metode yang nonaktif tidak bisa dipilih user.

3. **Verifikasi pembayaran di Kelola Pesanan**
   - Admin melihat bukti transfer yang diunggah user.
   - Tombol **Verifikasi** / **Tolak** mengubah `payment_status`.
   - Perubahan langsung tampil di dashboard, notifikasi, dan halaman pesanan user lewat realtime.

4. **Kebutuhan backend yang perlu disiapkan**
   - `GET /api/payment-methods` (daftar metode aktif untuk checkout).
   - `POST/PUT/DELETE /api/payment-methods` (CRUD admin).
   - `PATCH /api/orders/{id}/payment-status` (verifikasi/tolak pembayaran).
   - Event Socket.IO untuk perubahan metode/status pembayaran.

#### File yang akan tersentuh

- `lib/screens/admin/` → screen baru kelola metode pembayaran.
- `lib/screens/admin/order_screen.dart` → aksi verifikasi bukti.
- `lib/screens/user/checkout_screen.dart` → metode pembayaran dari API.
- `lib/models/` → model metode pembayaran.
- `lib/services/socket_service.dart` → forward event pembayaran.
- `lib/screens/admin/dashboard_screen.dart` & `lib/screens/notifications_screen.dart` → refresh realtime.

#### Alternatif runner-up

**Peringatan stok menipis** di dashboard + quick restock di kelola produk.
Alasannya: `checkout_screen.dart` sudah punya pengecekan stok dan `cart_service.dart` sudah membatasi quantity, jadi ini juga mudah disambungkan.

## Getting Started

Proyek ini adalah aplikasi Flutter dasar. Untuk mulai:

```bash
flutter pub get
flutter run
```

Pastikan emulator/perangkat tersedia dan backend DapurKita dapat dijangkau.

Untuk build APK:

```bash
flutter build apk --debug
```

Catatan: setelah mengubah kode yang menyentuh `main.dart` atau model/state baru, gunakan **hot restart** atau rebuild penuh, bukan hanya hot reload.

### Menjalankan di Web (penting: CORS)

Browser selalu mengirim header `Origin` untuk request ke domain lain. Backend
DapurKita saat ini hanya mengizinkan origin `http://localhost:3000`, sehingga
aplikasi web **harus dijalankan tepat di port 3000**. Jika memakai port acak
(perilaku default `flutter run -d chrome`), login akan gagal walaupun email dan
kata sandi benar.

```bash
flutter run -d chrome --web-hostname=localhost --web-port=3000
```

Gunakan `localhost` (bukan `127.0.0.1`) karena backend hanya mengizinkan
origin `http://localhost:3000`.

Di VS Code gunakan konfigurasi **DapurKita (Web :3000)**, atau di Android Studio
gunakan **main.dart (Web :3000)**.

Untuk build produksi:

```bash
flutter build web --release
```

Saat di-hosting, domain web harus ditambahkan ke allowlist CORS backend. Jika
tidak bisa mengubah backend, gunakan proxy same-origin di domain frontend lalu
arahkan API lewat `--dart-define`:

```bash
flutter build web --release \
  --dart-define=API_BASE_URL=https://domain-proxy-anda
```

Tanpa salah satu langkah tersebut, browser akan memblokir respons dan login di
web tidak akan bisa. Pesan error aplikasi sekarang juga menyebutkan kemungkinan
masalah CORS ini.

Contoh proxy same-origin bila frontend di-hosting di Vercel (file `vercel.json`):

```json
{
  "rewrites": [
    {
      "source": "/api/:path*",
      "destination": "https://project-akhir-umkm-dapur-kita-uxjc.vercel.app/api/:path*"
    }
  ]
}
```

Lalu build dengan `--dart-define=API_BASE_URL=https://domain-frontend-anda`
(bukan alamat backend) agar request `/api/...` dikirim ke origin frontend dan
diteruskan oleh proxy Vercel tanpa masalah CORS.
