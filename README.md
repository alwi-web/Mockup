# Promo Video Studio (Flutter Offline Edition)

Aplikasi mobile pembuat video promosi aplikasi & web **100% offline tanpa Supabase/server** dengan:
- **Mockup HP & Desktop**:
  - **HP**: iPhone Pro, Android Modern, Minimal Phone
  - **Desktop**: MacBook Pro & Desktop Browser Window
- **Rasio Video**: `9:16` Portrait (`1080×1920`) & `16:9` Landscape (`1920×1080`)
- **Animasi Device**: Diam, Fade, Slide Up, Zoom, Floating, 3D Tilt
- **Animasi Teks**: Diam, Fade, Slide Up, Pop, Typewriter
- **Background Solid & Gradasi** (Diagonal, Vertikal, Horizontal)
- Kustomisasi **Warna Background, Warna Frame Device, & Warna Teks**
- Pengaturan **Durasi (2–10 detik)** & **FPS (`30fps` / `60fps`)**
- **Simpan Draft Lokal** di HP menggunakan `shared_preferences`
- **Export MP4 Full HD 1080p @ 60fps** langsung di HP (`RepaintBoundary` + `ffmpeg_kit_flutter_new`)
- **Build APK otomatis** lewat GitHub Actions (`.github/workflows/build-apk.yml`) tanpa perlu GitHub Secrets

## Cara Build APK di GitHub
1. Upload seluruh isi folder ini (termasuk `.github/workflows/build-apk.yml`) ke repository GitHub.
2. Buka tab **Actions** di repository GitHub kamu.
3. Tunggu workflow **Build Android APK** selesai (centang hijau).
4. Unduh artifact **`promo-video-studio-release-apk`**.
