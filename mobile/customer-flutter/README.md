# NutriFresh Customer (Flutter — Android & iOS)

Aplikasi pelanggan native resmi **NutriFresh** berbasis **Flutter (Impeller GPU)** yang menggantikan APK Capacitor lama (`mobile/customer-android` telah dihapus) dan terhubung langsung ke backend **Supabase** bersama Web (`https://nutrifresh.my.id`), POS, Staff, dan Office.

- **Package ID Resmi:** `id.my.nutrifresh.app`
- **Versi & Build Monotonik:** `2.6.0+20000001` *(lebih tinggi dari Capacitor lama `16402122` sehingga langsung update menimpa tanpa uninstall).*

## Fitur Utama
- Design System **Botanical Colorful** (Light & Dark Mode), ambient mood alami tiap 10 detik, & 60/120fps Impeller GPU.
- Login/Daftar **WhatsApp + PIN 6 digit**, **Google Sign-In native 1-ketuk**, **Lupa PIN OTP Email**, & Mode Tamu.
- Katalog cabang otomatis, cache offline, Obral timer, Durian butiran/paket, & Wizard PO Parsel 3 tahap auto-save.
- Checkout QRIS dinamis/statis (simpan PNG & bagikan), Transfer Bank, COD, Voucher & kode promo manual, & Struk resmi kasir.
- Peta **Google Maps** bersih ala GrabMaps (pin alamat & lacak kurir rute jalan raya real-time).
- Push Notification **FCM native** (MessagingStyle, Direct Reply, Live Order progress bar) + Kotak Masuk auto-terbaca & anti-duplikat.

## Build & Rilis APK (`latest-apks/NutriFresh.apk`)
Setiap push ke `mobile/customer-flutter/**` menjalankan workflow [`.github/workflows/build_customer_flutter.yml`](../../.github/workflows/build_customer_flutter.yml):
1. Membuat shell native Android & iOS sesuai Flutter stable terbaru.
2. Menerapkan `applicationId = id.my.nutrifresh.app`, release keystore permanen, ikon aplikasi, FCM native, dan callback OAuth.
3. Menjalankan `flutter analyze` dan `flutter test`.
4. Membuild APK release bertanda tangan permanen untuk rilis resmi `latest-apks/NutriFresh.apk`.
