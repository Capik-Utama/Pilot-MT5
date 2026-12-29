# Panduan operasi MT5 Pilot

## Arsitektur dan batas data

Frontend statis Vercel memanggil Express API HTTPS di VPS. Supabase self-hosted pada VPS menyediakan Auth dan PostgreSQL. Pemeriksaan baca-saja pada 2026-12-04 menemukan keenam tabel aplikasi Pilot, tetapi tidak menemukan tabel riwayat migrasi; cara tabel dibuat tidak dapat disimpulkan hanya dari pemeriksaan tersebut. Jangan menganggap akun, saldo, histori, password, atau sesi dari sumber lain telah diimpor.

## Login dan role

Autentikasi identitas menggunakan Supabase Auth. API Express memeriksa role dan scope pada operasi aplikasi. User Auth harus memiliki profile `public.users` dengan UUID sama persis dengan `auth.users.id`; migration fresh tidak membuat profil otomatis. Role aplikasi harus berasal dari proses tepercaya dan tidak boleh dipercaya dari browser.

## Menghubungkan EA Pilot (BreakTrend dan HedgingTrap)

1. Kompilasi `ea/Break-Trend-Pilot.mq5` di MetaEditor ke `.ex5` setelah meninjau source.
2. Login dan buat koneksi melalui aplikasi; salin token yang hanya ditampilkan satu kali.
3. Atur `PilotApiBaseUrl` ke endpoint HTTPS API dan isi token EA.
4. Izinkan hanya origin HTTPS API pada WebRequest MT5.
5. Uji pada akun demo; periksa simbol, mode, lot, batas risiko dan konfigurasi sebelum mempertimbangkan akun live.

Koneksi EA remote baru dimulai dengan pilihan pengguna AUTO. Pilihan AUTO/MANUAL disimpan terpisah dari status safety akun dan koneksi/telemetry; saldo atau equity invalid tidak boleh mengganti pilihan tersebut. Safety mencatat satu hasil untuk setiap sampel telemetry terjadwal: dua kegagalan berurutan menampilkan peringatan, kegagalan ketiga mengunci entry AUTO, dan satu sampel sehat mereset hitungan serta mengizinkan AUTO berjalan lagi bila pilihan pengguna masih AUTO. Mata uang selain USD, USC, atau IDC/IDR cent, serta metadata cent USD yang bertentangan, juga dihitung sebagai kegagalan sampel. Guard ini menahan entry baru, bukan menutup posisi terbuka; proteksi posisi yang sudah aktif tetap berjalan. Uji dahulu di akun demo.

## Environment dan keamanan

`DATABASE_URL`, kredensial PostgreSQL, serta key/service secrets Supabase server-only disimpan hanya di Express VPS. Runtime menggunakan login database khusus yang diberi membership role NOLOGIN `pilot_api`; jangan gunakan akun postgres/admin atau service-role. `CORS_FRONTEND_ORIGIN` adalah origin frontend Vercel secara persis. Vercel hanya menerima `VITE_API_BASE_URL` dan, bila browser Auth langsung diperlukan, `VITE_SUPABASE_URL` serta anon/publishable `VITE_SUPABASE_ANON_KEY`. Semua `VITE_` bersifat publik; dilarang memasukkan password DB atau service-role/secret key.

Policy RLS pada migration memberi `pilot_api` hak penuh ke tabel aplikasi sehingga login tersebut harus eksklusif untuk API terpercaya. Jangan berikan role ini ke browser. Database tidak boleh dibuka langsung ke internet.

## Skema database dan migrasi

File `supabase/migrations/20261123150000_pilot_mt5_postgres_fresh.sql` adalah referensi provisioning untuk database baru. Keenam tabel aplikasi sudah terdeteksi di VPS, tetapi tidak ada catatan migrasi untuk menentukan prosedur pembuatannya. Migrasi additive `20261211114000_pilot_auto_safety_state.sql` menambahkan kolom status safety dan default AUTO untuk koneksi baru; migrasi tersebut belum diterapkan ke VPS dan harus ditinjau serta diterapkan sebelum deploy/restart API yang memakai kolom baru. Jangan jalankan fresh migration atau `db:push` pada database produksi. Setup role runtime, keanggotaan `pilot_api`, kredensial, dan backup ditangani administrator VPS sesuai kebijakan setempat—migration tidak menghardcode username/password dan tidak mengimpor data.

## Polling dan trading

- Default telemetry 500 ms dan polling perintah 1000 ms; WebRequest sinkron/latensi dapat menambah waktu.
- Status online bergantung heartbeat dan command queued bukan bukti order selesai.
- Jangan gunakan remote MANUAL/Close sebagai emergency stop instan.
- Setelah mengubah source `.mq5`, compile ulang dan ganti `.ex5` pada terminal MT5.
- Jangan kirim BUY/SELL ulang sebelum memeriksa apakah posisi/order sudah berubah.


## Menghubungkan EA HedgingTrap-Pilot

1. Compile `ea/HedgingTrap-Pilot.mq5` di MetaEditor setelah meninjau source. Pembuatan `.ex5` harus dilakukan pada instalasi MetaTrader 5 pengguna.
2. Buat koneksi akun melalui dashboard Pilot, masukkan token yang ditampilkan satu kali ke input `EAConnectionToken`, dan izinkan `https://personal-database.my.id` pada **Tools → Options → Expert Advisors → Allow WebRequest for listed URL**.
3. Input `InputPengirimanInfoKePilotMs` dan `InputPengecekanPerintahPilotMs` default 1000 ms; nilai yang didukung adalah 500, 1000, atau 2000 ms. Telemetri mengirim nilai akun dan posisi HedgingTrap pada simbol chart dengan `InpMagicNumber`.
4. Atur input `InpMinimumAutoBalanceUSD` pada grup **AUTO Safety**. Default `10` berarti minimum `10 USD` pada akun USD dan `1000 USC` pada akun USC; untuk akun IDC atau akun cent yang dilaporkan sebagai IDR, nilai dikonversi memakai `InpUSDIDRRate`. Guard ini berlaku untuk AUTO lokal maupun remote, dan backend memakai nilai mentah akun yang sama dari telemetry. AUTO/entry hedging baru diblokir bila saldo berada di bawah minimum; posisi yang sudah terbuka tidak ditutup oleh guard, sementara trailing dan manajemen proteksi posisi tetap berjalan. Mata uang yang tidak didukung atau deteksi cent yang bertentangan memblokir AUTO.
5. Dashboard mendukung MANUAL/AUTO, BUY/SELL pada lot `InpStartLot`, penutupan BUY/SELL/semua posisi HedgingTrap pada simbol dan magic number ini, serta reset statistik. Aksi penutupan jarak jauh menghentikan entry otomatis terlebih dahulu.
6. Nama panel EA dan kartu beranda adalah `HedgingTrap`. Tampilan uang pada panel memakai titik pemisah ribuan, misalnya `95065` menjadi `95.065`; nilai telemetry dan perhitungan tetap numerik mentah. Parameter HedgingTrap yang didukung tersedia di input EA dan editor Pilot. Uji dahulu pada akun demo dan pastikan unit lot/risiko sesuai; WebRequest MT5 berjalan sinkron sehingga latensi jaringan dapat menunda eksekusi.

## Satuan trailing HedgingTrap

`TrailingStartPoints` adalah satu ambang gabungan TP/aktivasi trailing dalam point dari BEP basket (default `1250`), dan `TrailingLockPoints` adalah jarak retrace dari puncak basket (default `250`). Untuk posisi satu arah, pergerakan basket dihitung dari BEP weighted-average seluruh layer. Untuk basket BUY/SELL campuran, point dihitung dari signed movement setiap posisi karena tidak ada satu BEP harga yang valid untuk kedua arah. Semua pergerakan memakai harga keluar yang berlaku—Bid untuk BUY dan Ask untuk SELL—serta dibobot berdasarkan volume posisi pada simbol dan magic EA yang sama. Saat komposisi basket berubah, high-watermark trailing diinisialisasi ulang berdasarkan BEP komposisi terbaru agar lock lama tidak diterapkan pada BEP yang sudah bergeser. Saat lock `0`, basket ditutup tepat ketika ambang point tercapai; jika lock lebih besar dari `0`, basket ditutup setelah retrace dari puncak mencapai jarak lock. Exit trailing diperiksa sebelum EA menambah layer hedge pada tick yang sama. Setiap penutupan basket yang berhasil menandai candle `Entry tiap` saat itu selesai, sehingga EA menunggu candle entry berikutnya untuk memulai siklus baru. TP uang terpisah tidak digunakan. Basket SL tetap memakai nominal mata uang akun melalui `BasketSL_USD`.

## Satuan BreakTrend-Pilot

Pada editor parameter BreakTrend, **Saldo minimum**, **Target SL**, dan **Target profit** diisi dalam mata uang akun. **Trailing basket** dan **Jarak trailing** diisi dalam point simbol. Tidak ada lagi pengaturan TP global terpisah. Jika **Jarak trailing = 0**, trailing basket berubah menjadi TP global: basket ditutup ketika pergerakan dari BEP mencapai **Trailing basket**. Jika jarak trailing lebih besar dari 0, basket ditutup saat retrace dari high-watermark mencapai jarak tersebut. Pergerakan basket dihitung relatif terhadap BEP berbobot lot; untuk posisi satu arah, BEP adalah weighted-average harga open. Pada basket campuran BUY/SELL, EA memakai signed movement net berbobot lot karena tidak ada satu BEP harga yang valid untuk dua arah berlawanan.

### Pemulihan setelah reload

BreakTrend menyimpan state virtual grid saat EA dilepas dari chart, timeframe berubah, parameter dimuat ulang, atau terminal ditutup. Saat dipasang kembali, EA melanjutkan posisi dan grid yang cocok dengan simbol serta Magic Number yang sama. Jika Magic berbeda, EA dapat mengenali posisi BreakTrend dari komentar `BreakTrend Buy`/`BreakTrend Sell`; bila hanya ada satu Magic lama yang cocok, EA memakai Magic tersebut untuk memuat state grid. Posisi manual atau posisi EA lain tanpa komentar itu tidak diadopsi. Jika state level virtual tidak tersedia, posisi yang dikenali tetap dikelola, tetapi level grid yang hilang tidak direka ulang.

Dashboard menampilkan **Grid Virtual** dan **Posisi** secara terpisah. Angka grid menghitung level pending internal, bukan posisi terbuka atau pending order broker; karena itu grid dapat bernilai 0 sementara posisi tetap terbuka dan dikelola. Jika tidak ada posisi maupun level virtual aktif, EA membuat grid baru pada tick berikutnya hanya saat AUTO aktif, jam trading mengizinkan, dan saldo memenuhi batas minimum. Tombol **RESET & RESTART GRID** dan **CLOSE PENDING** tetap menghapus state grid dengan sengaja.


### Perintah BUY/SELL dari Pilot

Perintah **BUY** atau **SELL** dari Pilot membuka market order memakai lot awal BreakTrend yang dinormalisasi sesuai spesifikasi simbol. Order memakai Magic Number dan komentar BreakTrend, sehingga floating profit, BEP basket, trailing/SL basket, serta perintah penutupan menghitungnya bersama posisi BreakTrend lain. Jumlah **Grid Virtual** hanya menghitung level pending internal; order market BUY/SELL tidak menambah angka tersebut.


## Mode, safety, dan koneksi telemetry

Pilihan AUTO/MANUAL adalah preferensi pengguna yang disimpan terpisah dari izin entry efektif. Telemetry balance/equity invalid langsung menahan entry baru, tetapi tidak mengubah pilihan AUTO; status safety memperingatkan pada satu atau dua sampel gagal dan mengunci entry AUTO setelah tiga sampel telemetry gagal berturut-turut. Setelah telemetry kembali sehat, EA membuka kembali entry bila pilihan terakhir tetap AUTO. Status koneksi online/offline ditentukan terpisah dari mode dan safety.
