# Dokumentasi Pengujian Product API — DapurKita

## 1. Informasi Pengujian

| Keterangan | Detail |
|---|---|
| Project | DapurKita |
| Modul | Product |
| Backend | Node.js, Express.js, TypeScript |
| Database | MySQL |
| Image Storage | Cloudinary |
| API Testing | Postman |
| Status | Selesai diuji |
| Branch | `feature/product` |

## 2. Daftar Endpoint

Base URL:

```text
http://localhost:5000/api/products
```

| Method | Endpoint | Fungsi | Hak Akses |
|---|---|---|---|
| GET | `/` | Mengambil semua produk | Publik |
| GET | `/:id` | Mengambil detail produk | Publik |
| POST | `/` | Menambahkan produk | Admin |
| PUT | `/:id` | Mengubah produk | Admin |
| DELETE | `/:id` | Menghapus produk | Admin |

## 3. Autentikasi dan Hak Akses

Endpoint POST, PUT, dan DELETE menggunakan:

- `authMiddleware` untuk memeriksa JWT.
- `adminMiddleware` untuk membatasi akses hanya kepada admin.

Hasil pengujian keamanan:

| Skenario | Status HTTP | Hasil |
|---|---:|---|
| Request tanpa token | 401 | PASS |
| Request menggunakan akun pengguna biasa | 403 | PASS |
| Request menggunakan akun admin | Berhasil | PASS |

## 4. Integrasi Cloudinary

Cloudinary digunakan untuk menyimpan gambar produk.

Ketentuan upload:

- Format gambar: JPG, JPEG, PNG, WEBP.
- Ukuran maksimal: 5 MB.
- Nama field gambar: `image`.
- Folder penyimpanan: `dapurkita/products`.

Data gambar yang disimpan ke database:

| Field | Keterangan |
|---|---|
| `gambar_url` | URL gambar dari Cloudinary |
| `gambar_public_id` | ID gambar untuk pengelolaan file Cloudinary |

Fitur upload yang berhasil diuji:

- Upload gambar saat menambahkan produk.
- Mengganti gambar saat memperbarui produk.
- Menghapus gambar lama setelah gambar baru berhasil digunakan.
- Menghapus gambar ketika produk dihapus.

## 5. Hasil Pengujian API

| No. | Skenario Pengujian | Status HTTP | Hasil |
|---|---|---:|---|
| 1 | Mengambil seluruh produk | 200 | PASS |
| 2 | Mengambil detail produk | 200 | PASS |
| 3 | Menambahkan produk sebagai admin | 201 | PASS |
| 4 | Upload gambar produk | 201 | PASS |
| 5 | Mengakses POST tanpa token | 401 | PASS |
| 6 | Mengakses POST sebagai pengguna biasa | 403 | PASS |
| 7 | Memperbarui data produk | 200 | PASS |
| 8 | Memperbarui gambar produk | 200 | PASS |
| 9 | Menghapus produk | 200 | PASS |
| 10 | Mengambil produk yang sudah dihapus | 404 | PASS |

**Keterangan:**
- PASS: Pengujian berhasil sesuai hasil yang diharapkan.
- Status HTTP merupakan hasil pengujian yang diperoleh selama proses pengembangan.

## 6. Contoh Data Produk

Data produk yang digunakan untuk pengujian:

| Field | Nilai |
|---|---|
| ID | 15 |
| Nama | Kangkung Matang Pedas |
| Kategori | Sayur |
| Deskripsi | Kangkung matang dengan sambal |
| Harga Modal | Rp4.500 |
| Harga Jual | Rp7.000 |
| Stok | 15 |
| Status | Tersedia |

Produk tersebut digunakan untuk menguji proses tambah, upload gambar, update, dan delete.

## 7. Catatan Perbaikan

Selama pengujian ditemukan kendala pada integrasi Cloudinary:

**Masalah:** `Invalid Signature` dengan HTTP 401.

**Penyebab:** Cloud Name yang digunakan backend tidak sesuai dengan Cloud Name pada dashboard Cloudinary.

**Perbaikan:**
- Memeriksa konfigurasi Cloudinary.
- Menyesuaikan Cloud Name dengan akun Cloudinary yang digunakan.
- Memastikan API Key dan API Secret berasal dari pasangan kredensial yang sama.
- Melakukan restart backend.
- Menguji kembali proses upload gambar.

Hasilnya, upload gambar berhasil dengan status HTTP 201.

## 8. Kesimpulan

Berdasarkan pengujian menggunakan Postman, seluruh endpoint Product API berhasil dijalankan sesuai fungsi yang diharapkan.

Fitur yang telah diuji meliputi:

1. Menampilkan daftar produk.
2. Menampilkan detail produk.
3. Menambahkan produk.
4. Mengunggah gambar produk ke Cloudinary.
5. Memperbarui data dan gambar produk.
6. Menghapus produk.
7. Memvalidasi autentikasi JWT.
8. Membatasi akses berdasarkan role admin.

**Kesimpulan akhir: Modul Product API DapurKita telah selesai diuji dan seluruh skenario pengujian yang dilakukan berhasil.**