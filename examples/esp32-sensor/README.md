# ESP32 sensor example

A minimal ESP32 node that pushes readings to IOT Hub. No extra libraries -
`WiFi` and `HTTPClient` ship with the ESP32 Arduino core.

## Wiring

| Part | Module pin | ESP32 |
| --- | --- | --- |
| LDR module | AO | GPIO 34 |
| LDR module | VCC / GND | 3V3 / GND |
| PIR (HC-SR501) | OUT | GPIO 27 |
| PIR (HC-SR501) | VCC / GND | 5V / GND |

## 1. Configure the hub

In `config/hub.json` add the sensor metadata (optional, for a nicer name and unit)
and a device + rule if you want automation:

```json
"sensors": {
  "kebun": { "name": "Kebun", "unit": "" }
},
"rules": [
  {
    "id": "lampu-saat-gelap",
    "name": "Nyalakan lampu saat gelap",
    "enabled": true,
    "sensor": "kebun",
    "field": "light",
    "op": "<",
    "value": 500,
    "device": "lampu-teras",
    "state": "on",
    "cooldownSec": 60
  }
]
```

## 2. Flash the sketch

1. Open `esp32_sensor.ino` in the Arduino IDE.
2. Set `WIFI_SSID`, `WIFI_PASS`, `HUB_URL` (the PC IP + port, see `GET /api/info`)
   and `SENSOR_ID`.
3. Select board **ESP32 Dev Module** and upload.

The serial monitor shows each POST and the HTTP status. Readings appear on the
dashboard within a few seconds.
