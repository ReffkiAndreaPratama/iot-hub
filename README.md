# IOT Hub

Dashboard lokal untuk perangkat ESP32/IoT di rumah - satu server kecil di PC (PowerShell murni),
dibuka dari HP atau TV.

## Fitur

- **Sensor**: ESP32 cukup `POST /api/sensors/<id>` dengan JSON apa saja
  (`{"temp": 29.5, "hum": 61}`) - hub otomatis menyimpan nilai terakhir + riwayat
  (120 titik) dan menampilkan kartu dengan grafik sparkline.
- **Perangkat/relay**: daftar relay di `config/hub.json`, tombol ON/OFF di UI menembak
  URL HTTP perangkat (Tasmota, Shelly, relay apa pun) dan menyimpan status terakhir.
- **Data tersimpan** di `data/hub-data.json` - tetap ada setelah PC restart.
- **UI live** - otomatis diperbarui tiap 2 detik, ada form kirim data uji.

## Jalankan

```powershell
.\Start-IotHub.bat
# atau
powershell -ExecutionPolicy Bypass -File .\Start-IotHub.ps1
```

Buka `http://localhost:8745/` di PC, atau `http://IP-PC:8745/` dari HP.
Jika HP tidak bisa terhubung: `.\Start-IotHub.ps1 -FirewallRule` sebagai Administrator.

## Konfigurasi `config/hub.json`

```json
{
  "port": 8745,
  "devices": {
    "lampu-kamar": { "name": "Lampu Kamar", "on": "http://...ON", "off": "http://...OFF" }
  },
  "sensors": {
    "suhu-ruang": { "name": "Suhu Ruang", "unit": "°C" }
  }
}
```

Nama/unit sensor hanya untuk tampilan - sensor baru otomatis muncul walau belum ada di config.

## API

| Endpoint | Method | Body |
| --- | --- | --- |
| `/api/data` | GET | - (semua sensor + perangkat) |
| `/api/sensors/<id>` | POST | JSON bebas, mis. `{"temp": 29.5}` |
| `/api/devices/<id>` | POST | `{"state": "on"\|"off"\|"toggle"}` |
| `/api/info` | GET | - |

Contoh dari ESP32 (Arduino):

```cpp
HTTPClient http;
http.begin("http://192.168.1.36:8745/api/sensors/suhu-ruang");
http.addHeader("Content-Type", "application/json");
http.POST("{\"temp\": 29.5, \"hum\": 61}");
```

Dari PowerShell:

```powershell
Invoke-RestMethod http://192.168.1.36:8745/api/sensors/suhu-ruang -Method Post -Body '{"temp":29.5}' -ContentType application/json
```

## Sudah diuji

- Kirim 4 bacaan dari 2 sensor (riwayat terkumpul), dibaca ulang dari `/api/data`.
- Persistensi ke `data/hub-data.json` dan dimuat kembali.
- Toggle relay lewat UI & API (URL perangkat benar-benar dipanggil).
- Validasi: state salah dan JSON rusak ditolak 400.
- UI: kartu sensor/perangkat, sparkline, form data uji - tanpa error console.

Selama tes ditemukan dan diperbaiki beberapa bug:
- Penyimpanan memakai `Add-Member` pada Hashtable sehingga data tidak tersimpan.
- POST JSON dari halaman lain (Family Board) diblokir CORS preflight - ditambahkan penanganan `OPTIONS`.
- State relay baru tersimpan setelah menunggu URL perangkat - sekarang disimpan lebih dulu.

## Aturan otomasi (rules)

Selain relay manual, hub bisa mengeksekusi aturan otomatis saat data sensor masuk:

```json
"rules": [
  { "id": "kipas-panas", "name": "Kipas saat panas", "enabled": true,
    "sensor": "suhu-ruang", "field": "temp", "op": ">", "value": 30,
    "device": "lampu-kamar", "state": "on", "cooldownSec": 60 }
]
```

- Operator: `>`, `>=`, `<`, `<=`, `==` - dibandingkan dengan field tertentu di bacaan sensor.
- Cooldown mencegah aturan memicu berulang-ulang.
- Kelola dari UI (tambah / aktif-nonaktif / hapus) atau API:
  `GET/POST /api/rules`, `POST /api/rules/toggle`, `DELETE /api/rules?id=...`.
- Perubahan aturan disimpan kembali ke `config/hub.json` (dengan backup `.bak`).

Sudah diuji: aturan `temp > 30 -> lampu-kamar on` memicu tepat saat suhu 31,
tidak memicu saat 29, menghormati cooldown, berhenti saat dinonaktifkan, dan
tersimpan ke file config.
