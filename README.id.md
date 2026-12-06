# IOT Hub

**Satu dashboard lokal kecil untuk semua ESP32 dan perangkat pintar di rumahmu.**

Board ESP32 mengirim bacaan sensor cukup dengan `POST` biasa, hub menyimpan nilai terakhir
plus riwayat berjalan, menampilkan kartu live dengan sparkline, menyalakan relay lewat HTTP,
dan menjalankan aturan otomasi ("kalau suhu > 30 nyalakan kipas"). Semuanya satu server
PowerShell tanpa dependensi, jalan di PC Windows mana pun, dan UI-nya bisa dibuka dari HP,
TV, atau browser desktop.

![Platform: Windows 10/11](https://img.shields.io/badge/platform-Windows%2010%2F11-0078D6)
![PowerShell 5.1+](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE)
![Dependencies: none](https://img.shields.io/badge/dependencies-none-success)
![License: MIT](https://img.shields.io/badge/license-MIT-green)

![Dashboard IOT Hub - kartu sensor dengan sparkline, saklar relay, aturan otomasi](docs/dashboard.jpeg)

## Fitur

| Bagian | Isi |
| --- | --- |
| **Sensor** | Apa pun yang bisa mengirim JSON: `POST /api/sensors/<id>` dengan `{"temp": 29.5, "hum": 61}`. Hub menyimpan nilai terakhir, waktu, dan 120 bacaan terakhir untuk sparkline. |
| **Perangkat / relay** | Relay di `config/hub.json`. Tombol ON / OFF / toggle di UI menembak URL perangkat (Tasmota, Shelly, relay HTTP apa pun) dan mengingat state terakhir. |
| **Aturan otomasi** | `sensor.field > nilai` → nyalakan/matikan perangkat, dengan cooldown dan anti-duplikat. Tambah, aktif/nonaktif, hapus dari UI atau API. |
| **UI live** | Otomatis diperbarui tiap 2 detik, cocok di HP / TV / desktop. |
| **Persistensi** | Semua disimpan sebagai JSON biasa (`data/hub-data.json`), tetap ada setelah reboot. |

## Kenapa bukan dashboard IoT lain?

- **Tanpa cloud, akun, broker MQTT, atau install Home Assistant.** Cukup satu folder PowerShell.
- **Protokol sesederhana mungkin.** ESP32 hanya perlu HTTP POST berisi JSON.
- **Cocok dengan yang sudah kamu punya.** Tasmota, Shelly, ESPHome dengan web server, sketch Arduino sendiri.
- **Aturan tetap di LAN-mu.** Tidak ada data yang keluar jaringan.

## Kebutuhan

- Windows 10 atau 11 dengan Windows PowerShell 5.1+
- ESP32 / perangkat pintar di Wi-Fi yang sama (opsional - form data uji bisa mensimulasikannya)

## Mulai cepat

1. Unduh atau clone repo ini.
2. Double-click **`Start-IotHub.bat`** (atau jalankan `Start-IotHub.ps1`).
3. Buka `http://localhost:8745/` di PC, atau `http://<IP-PC>:8745/` dari HP atau TV.
4. Kalau HP tidak bisa terhubung, izinkan port-nya sekali lewat Windows Firewall sebagai Administrator:

   ```powershell
   .\Start-IotHub.ps1 -FirewallRule
   ```

### Opsi launcher

| Opsi | Arti |
| --- | --- |
| `-Port 8746` | Pakai port lain (default `8745` atau `config/hub.json`). |
| `-NoBrowser` | Jangan buka browser saat start. |
| `-FirewallRule` | Tambah aturan firewall inbound untuk port (butuh Administrator). |

## Konfigurasi - `config/hub.json`

```json
{
  "port": 8745,
  "devices": {
    "lampu-kamar": { "name": "Lampu Kamar", "on": "http://192.168.1.10/cm?cmnd=Power%20ON", "off": "http://192.168.1.10/cm?cmnd=Power%20OFF" }
  },
  "sensors": {
    "suhu-ruang": { "name": "Suhu Ruang", "unit": "°C" }
  },
  "rules": [
    { "id": "kipas-panas", "name": "Kipas saat panas", "enabled": true,
      "sensor": "suhu-ruang", "field": "temp", "op": ">", "value": 30,
      "device": "lampu-kamar", "state": "on", "cooldownSec": 60 }
  ]
}
```

- `devices` - URL HTTP `on` / `off` untuk tiap relay.
- `sensors` - hanya nama tampilan dan unit; sensor baru otomatis muncul walau belum ada di config.
- `rules` - juga bisa diedit dari UI (file di-backup ke `hub.json.bak` setiap ada perubahan).

## API

| Endpoint | Method | Body / query | Fungsi |
| --- | --- | --- | --- |
| `/api/info` | GET | - | IP, port, hostname, versi |
| `/api/data` | GET | - | Semua sensor + perangkat (nilai terakhir, riwayat) |
| `/api/sensors/<id>` | POST | JSON, field bebas | Kirim bacaan, evaluasi aturan |
| `/api/devices/<id>` | POST | `{"state": "on" \| "off" \| "toggle"}` | Saklar relay |
| `/api/rules` | GET | - | Daftar aturan |
| `/api/rules` | POST | JSON aturan | Buat / ganti aturan |
| `/api/rules?id=<id>` | DELETE | - | Hapus aturan |
| `/api/rules/toggle` | POST | `{"id": "...", "enabled": true}` | Aktif / nonaktif aturan |

### Dari ESP32 (Arduino)

```cpp
HTTPClient http;
http.begin("http://192.168.1.36:8745/api/sensors/suhu-ruang");
http.addHeader("Content-Type", "application/json");
http.POST("{\"temp\": 29.5, \"hum\": 61}");
```

Contoh lengkap (WiFi + HTTPClient, tanpa library tambahan) ada di
[`examples/esp32-sensor`](examples/esp32-sensor/) - mengirim bacaan cahaya dan
gerak, lengkap dengan contoh aturan automasinya.

### Dari PowerShell

```powershell
Invoke-RestMethod http://192.168.1.36:8745/api/sensors/suhu-ruang -Method Post -Body '{"temp":29.5}' -ContentType application/json
Invoke-RestMethod http://192.168.1.36:8745/api/devices/lampu-kamar -Method Post -Body '{"state":"toggle"}' -ContentType application/json
```

## Cara kerja

```
ESP32 / browser ──HTTP──► PowerShell TcpListener ──► Routes
                                                      ├─ Store.ps1   riwayat sensor + state relay (JSON)
                                                      ├─ Rules.ps1   mesin otomasi
                                                      └─ public/     UI dashboard live
```

- `server/HttpServer.ps1` - HTTP server minimal di atas `System.Net.Sockets.TcpListener`.
- `server/Store.ps1` - persistensi JSON untuk riwayat sensor, state relay, state aturan.
- `server/Rules.ps1` - evaluasi aturan dengan cooldown dan anti-duplikat.
- `server/Routes.ps1` - semua endpoint, CORS untuk dashboard lokal lain.
- `public/` - dashboard (vanilla JS, tanpa build step).

## Struktur project

```
Start-IotHub.bat        launcher double-click
Start-IotHub.ps1        launcher + server
server/
  HttpServer.ps1        HTTP server minimal
  Routes.ps1            semua endpoint
  Rules.ps1             mesin otomasi
  Store.ps1             penyimpanan JSON
public/                 UI dashboard
config/hub.json         perangkat, sensor, aturan, port
data/hub-data.json      data runtime (diabaikan git)
Test-IotHub.ps1         tes mandiri end-to-end
```

## Tes mandiri

```powershell
powershell -ExecutionPolicy Bypass -File .\Test-IotHub.ps1
```

Skrip mem-backup `config/hub.json` dan `data/hub-data.json`, menyalakan server sementara di
port 18745, lalu menguji API, CORS, penyimpanan sensor dan riwayat, sanitasi ID, validasi
error, state relay, pemanggilan HTTP sungguhan ke relay palsu, mesin aturan (picu, toggle,
hapus), persistensi, dan file statis. 12 pemeriksaan, semuanya lulus di Windows 11.

## FAQ

**Kartu sensor tidak muncul.** Kirim minimal satu bacaan dulu - sensor baru tampil setelah
POST pertama.

**Relay tidak menyala.** Hub memanggil URL dengan timeout 4 detik. Coba buka URL-nya dari
browser PC dulu, dan pastikan perangkat terjangkau dari jaringan PC.

**Unit suhu / kelembapan salah.** Unit hanya untuk tampilan - atur di `config/hub.json`
bagian `sensors`.

**Data hilang.** `data/hub-data.json` terhapus atau server dijalankan dari folder lain. Hub
akan membuatnya kosong lagi.

**Aman tidak?** Tanpa autentikasi, hanya untuk jaringan rumah yang dipercaya. Jangan pernah
diekspos ke internet. Lihat [SECURITY.md](SECURITY.md).

## Rencana

- PIN lock untuk dashboard (seperti pc-toolbox)
- Beberapa field per kartu dengan sparkline terpisah
- Aksi aturan selain satu perangkat (notifikasi, delay)
- Bridge MQTT sebagai adapter opsional

## Kontribusi

Issue dan pull request dipersilakan - lihat [CONTRIBUTING.md](CONTRIBUTING.md).

## Lisensi

[MIT](LICENSE) © Reffki Andrea Pratama

English: [README.md](README.md)
