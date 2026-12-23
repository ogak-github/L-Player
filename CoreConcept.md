# L-Player

Core:
1. Player Video/Audio menggunakan libmpv rust yg nantinya di run pakai package flutter_rust_bridge
2. MultiOS (MacOS, Linux, Android, iOS) pertama di Linux dulu.

Features:
1. User dapat menambah/remove list video/audio drag n drop.
2. Memainkan semua list secara default berurutan, bisa shuffle, list bisa diatur geser atas atau bawah.
3. Subtitle on/off, bila file subtitle terpisah cukup drag n drop ke list video/audio.
4. Bisa memainkan video/audio via internet/url.
5. Player bisa di slider, percepat forward or backward, bisa percepat 10s, 5s, 2s, 1s, 0,5s, button next prev, pause, play, and stop memperlambat/mempercepat.
6. Volume Slider. Ada tombol mute, volume sebelumnya balik lagi waktu di-unmute.
7. Playlist menampilkan judul, durasi, dan info lagu tiap item, plus total durasi.
8. Playlist tersimpan otomatis (urutan, subtitle, shuffle, item terakhir) dan muncul lagi waktu app dibuka, tanpa langsung play.
9. Tampilan musik untuk file audio: cover art, judul, artist, album.
10. Equalizer 10 band dengan preset, setelannya tersimpan.
11. Visualizer yang mengikuti musik:
    - 16 style, tiap style punya gerakan sendiri (Bars naik turun, Pulse jalan ke samping, Spikes goyang, dst).
    - 9 palet warna, dipilih dari panel dengan preview langsung. Pilihannya tersimpan.
    - Tinggi gelombang menyesuaikan kencangnya lagu, jadi beat tetap kelihatan di lagu kencang maupun pelan.
12. Mini player (Linux): window kecil dengan cover, tombol utama, dan bar musik yang sekaligus jadi seek bar.
13. Rendering video pakai GPU di Linux, otomatis pindah ke CPU kalau GPU tidak bisa dipakai.
14. Shortcut keyboard, daftarnya ada di `README.md`.
15. Lirik di bawah cover art, jalan mengikuti lagu:
    - Diambil dari file `.lrc` di sebelah lagu, simpanan sebelumnya, atau online dari LRCLIB (bisa dimatikan).
    - Klik baris untuk lompat ke bagian itu, waktunya bisa digeser per 0,5 detik.
16. Settings, dibuka dari ikon di title bar (Linux) atau `Ctrl+,`:
    - Rendering engine: Auto (GPU, pindah ke CPU kalau gagal) atau Software, berlaku setelah app dibuka ulang.
    - Daftar shortcut keyboard, tidak tampil di HP/tablet yang tidak pakai keyboard.
    - About: versi app, mpv, dan engine yang aktif, bisa di-copy untuk laporan bug.
