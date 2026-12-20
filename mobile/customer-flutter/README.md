# NutriFresh Customer (Flutter — Android & iOS)

Aplikasi pelanggan native **NutriFresh** berbasis **Flutter (Impeller GPU)** yang terhubung langsung ke backend **Supabase** yang sama dengan versi Web (`https://nutrifresh.my.id`), POS, Staff, dan Office.

- **Package ID sementara (uji berdampingan):** `id.my.nutrifresh.customer`
  *(Tidak menimpa APK Capacitor lama `id.my.nutrifresh.app`.)*

## Tahap 1 (Saat Ini)
- Design System **Botanical Modern** (Light & Dark Mode).
- GPU Glass nyata (`BackdropFilter`) pada kapsul header, tombol cepat, bottom sheet, dan floating bottom dock.
- Animasi **Splash** & **Gelombang Organik (`CustomPainter`)** pada layar Masuk/Daftar.
- Login/Daftar **WhatsApp + PIN 6 digit**, **Lupa PIN OTP Email**, serta tombol Google OAuth (PKCE) & mode **Lihat Katalog (Tamu)**.
- Beranda pratinjau membaca produk aktif langsung dari tabel `nf_inventory` (tanpa kolom internal `cost`).

## Build APK Otomatis (GitHub Actions)
Setiap push ke `mobile/customer-flutter/**` menjalankan workflow [`.github/workflows/build_customer_flutter.yml`](../../.github/workflows/build_customer_flutter.yml):
1. Membuat shell native Android & iOS sesuai versi Flutter stable terbaru.
2. Menerapkan `applicationId = id.my.nutrifresh.customer`, ikon aplikasi, `usesCleartextTraffic=false`, dan callback OAuth.
3. Menjalankan `flutter analyze` dan `flutter test`.
4. Mengunggah artifact **`NutriFresh_Customer_Flutter_APK`** (`NutriFresh-Flutter-Preview.apk`).
