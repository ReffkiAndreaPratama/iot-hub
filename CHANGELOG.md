# Changelog

All notable changes to IOT Hub are documented here.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and this project uses [Semantic Versioning](https://semver.org/). The version
matches the `version` field returned by `GET /api/info`.

## 1.2.0 - 2026-12-06

### Added

- Complete ESP32 example (`examples/esp32-sensor`): WiFi + HTTPClient only,
  posts light and motion readings every 10 s, with wiring table, `hub.json`
  sensor metadata and a matching automation rule.
- README links the example from the API section (EN + ID).

## 1.1.0 - 2026-12-06

First public release.

### Added

- Sensor ingestion: `POST /api/sensors/<id>` with arbitrary JSON fields, latest value,
  timestamp and the last 120 readings per sensor.
- Relay control: ON / OFF / toggle over HTTP (`/api/devices/<id>`) with remembered state.
- Automation rules engine: sensor field comparison, device action, cooldown and
  de-duplication; rules can be added, toggled and deleted from the UI or API.
- Live dashboard (vanilla JS): sensor cards with sparklines, relay cards, rule cards,
  test-data form, auto refresh every 2 s.
- JSON persistence in `data/hub-data.json`; config backup to `hub.json.bak`.
- CORS preflight support for other local dashboards.
- End-to-end self test (`Test-IotHub.ps1`, 12 checks) and GitHub Actions CI.
- Indonesian and English documentation.

### Changed

- Internal server entry point renamed from `Start-PhoneDeckServer` to `Start-HubServer`.

### Security

- No authentication by design; intended for trusted home networks only (see SECURITY.md).

### Notes

- Version 1.0.0 was an internal development milestone and was never published.
