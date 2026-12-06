# IOT Hub

**One small local dashboard for every ESP32 and smart device in your home.**

ESP32 boards push sensor readings with a plain `POST`, the hub stores the latest value plus
a rolling history, renders live cards with sparklines, toggles relays over HTTP, and runs
automation rules ("if temperature > 30 then turn the fan on"). It is a single PowerShell
server with zero dependencies, runs on any Windows PC, and the UI opens from your phone,
TV or desktop browser.

![Platform: Windows 10/11](https://img.shields.io/badge/platform-Windows%2010%2F11-0078D6)
![PowerShell 5.1+](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE)
![Dependencies: none](https://img.shields.io/badge/dependencies-none-success)
![License: MIT](https://img.shields.io/badge/license-MIT-green)

![IOT Hub dashboard - sensor cards with sparklines, relay switches, automation rules](docs/dashboard.jpeg)

## What it does

| Piece | What you get |
| --- | --- |
| **Sensors** | Anything that can send JSON: `POST /api/sensors/<id>` with `{"temp": 29.5, "hum": 61}`. The hub keeps the latest values, a timestamp and the last 120 readings for the sparkline. |
| **Devices / relays** | Relays listed in `config/hub.json`. ON / OFF / toggle buttons in the UI hit the device URL (Tasmota, Shelly, any HTTP relay) and remember the last state. |
| **Automation rules** | `sensor.field > value` → set a device on/off, with cooldown and de-duplication. Add, enable/disable and delete rules from the UI or the API. |
| **Live UI** | Auto-refreshes every 2 seconds, works on phone / TV / desktop. |
| **Persistence** | Everything is stored in plain JSON (`data/hub-data.json`), so it survives a reboot. |

## Why another IoT dashboard?

- **No cloud, no account, no MQTT broker, no Home Assistant install.** One PowerShell file tree.
- **Speak the simplest possible protocol.** An ESP32 only needs an HTTP POST with JSON.
- **Works with whatever you already have.** Tasmota, Shelly, ESPHome with a web server, a custom Arduino sketch.
- **Rules stay on your LAN.** Nothing leaves your network.

## Requirements

- Windows 10 or 11 with Windows PowerShell 5.1+
- An ESP32 / smart device on the same Wi-Fi (optional - the test form simulates one)

## Quick start

1. Download or clone this repo.
2. Double-click **`Start-IotHub.bat`** (or run `Start-IotHub.ps1`).
3. Open `http://localhost:8745/` on the PC, or `http://<PC-IP>:8745/` from your phone or TV.
4. If the phone cannot connect, allow the port through Windows Firewall once, as Administrator:

   ```powershell
   .\Start-IotHub.ps1 -FirewallRule
   ```

### Launcher options

| Option | Meaning |
| --- | --- |
| `-Port 8746` | Use another port (default `8745` or `config/hub.json`). |
| `-NoBrowser` | Do not open the browser on start. |
| `-FirewallRule` | Add an inbound firewall rule for the port (needs Administrator). |

## Configuration - `config/hub.json`

```json
{
  "port": 8745,
  "devices": {
    "lampu-kamar": { "name": "Kamar Light", "on": "http://192.168.1.10/cm?cmnd=Power%20ON", "off": "http://192.168.1.10/cm?cmnd=Power%20OFF" }
  },
  "sensors": {
    "suhu-ruang": { "name": "Living room temp", "unit": "°C" }
  },
  "rules": [
    { "id": "kipas-panas", "name": "Fan when hot", "enabled": true,
      "sensor": "suhu-ruang", "field": "temp", "op": ">", "value": 30,
      "device": "lampu-kamar", "state": "on", "cooldownSec": 60 }
  ]
}
```

- `devices` - any HTTP `on` / `off` URL per relay.
- `sensors` - display name and unit only; new sensors show up automatically even without config.
- `rules` - also editable from the UI (the file is backed up to `hub.json.bak` on every change).

## API

| Endpoint | Method | Body / query | Purpose |
| --- | --- | --- | --- |
| `/api/info` | GET | - | IP, port, hostname, version |
| `/api/data` | GET | - | All sensors + devices (latest values, history) |
| `/api/sensors/<id>` | POST | JSON, any fields | Push a reading, evaluate rules |
| `/api/devices/<id>` | POST | `{"state": "on" \| "off" \| "toggle"}` | Switch a relay |
| `/api/rules` | GET | - | List rules |
| `/api/rules` | POST | rule JSON | Create / replace a rule |
| `/api/rules?id=<id>` | DELETE | - | Delete a rule |
| `/api/rules/toggle` | POST | `{"id": "...", "enabled": true}` | Enable / disable a rule |

### From an ESP32 (Arduino)

```cpp
HTTPClient http;
http.begin("http://192.168.1.36:8745/api/sensors/suhu-ruang");
http.addHeader("Content-Type", "application/json");
http.POST("{\"temp\": 29.5, \"hum\": 61}");
```

A complete example (WiFi + HTTPClient, no extra libraries) lives in
[`examples/esp32-sensor`](examples/esp32-sensor/) - it posts light and motion
readings and includes a matching automation rule.

### From PowerShell

```powershell
Invoke-RestMethod http://192.168.1.36:8745/api/sensors/suhu-ruang -Method Post -Body '{"temp":29.5}' -ContentType application/json
Invoke-RestMethod http://192.168.1.36:8745/api/devices/lampu-kamar -Method Post -Body '{"state":"toggle"}' -ContentType application/json
```

## How it works

```
ESP32 / browser ──HTTP──► PowerShell TcpListener ──► Routes
                                                      ├─ Store.ps1   sensor history + relay state (JSON)
                                                      ├─ Rules.ps1   automation engine
                                                      └─ public/     live dashboard UI
```

- `server/HttpServer.ps1` - minimal HTTP server on `System.Net.Sockets.TcpListener`.
- `server/Store.ps1` - JSON persistence for sensor history, relay state, rule state.
- `server/Rules.ps1` - rule evaluation with cooldown and de-duplication.
- `server/Routes.ps1` - all endpoints, CORS for other local dashboards.
- `public/` - the dashboard (vanilla JS, no build step).

## Project structure

```
Start-IotHub.bat        double-click launcher
Start-IotHub.ps1        launcher + server
server/
  HttpServer.ps1        minimal HTTP server
  Routes.ps1            all endpoints
  Rules.ps1             automation engine
  Store.ps1             JSON store
public/                 dashboard UI
config/hub.json         devices, sensors, rules, port
data/hub-data.json      runtime data (ignored by git)
Test-IotHub.ps1         end-to-end self test
```

## Self test

```powershell
powershell -ExecutionPolicy Bypass -File .\Test-IotHub.ps1
```

It backs up `config/hub.json` and `data/hub-data.json`, starts a temporary server on port
18745, and checks the API, CORS, sensor storage and history, ID sanitization, validation
errors, relay state, a real HTTP call to a fake relay, the rule engine (trigger, toggle,
delete), persistence and static file handling. 12 checks, all passing on Windows 11.

## FAQ

**Sensor card does not appear.** Send at least one reading first - sensors only show up
after their first POST.

**Relay does not switch.** The hub calls the URL with a 4 second timeout. Check the URL
from the PC browser first, and make sure the device is reachable from the PC's network.

**Temperature / moisture unit is wrong.** Units are display-only - set them in
`config/hub.json` under `sensors`.

**Data disappeared.** `data/hub-data.json` was deleted or the server runs from another
folder. The hub recreates it empty.

**Is it safe?** It has no authentication and is meant for a trusted home network only.
Never expose it to the internet. See [SECURITY.md](SECURITY.md).

## Roadmap

- PIN lock for the dashboard (like pc-toolbox)
- Multiple fields per card with separate sparklines
- Rule actions beyond a single device (notify, delay)
- MQTT bridge as an optional adapter

## Contributing

Issues and pull requests are welcome - see [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE) © Reffki Andrea Pratama

Bahasa Indonesia: [README.id.md](README.id.md)
