# Devices API contract (verified)

The one source of truth for how the Apple apps talk to the hub. Verified on
2026-12-13 by running the hub headless (`python -m jarvas --server`, jarvas-orus
main `91a0e78`, version 1.0.94) and calling every route below; also read against
the hub source (`jarvas/server.py`, `jarvas/mobile.py`) and the Android source
(`android/.../DeviceLink.kt`). Re-run the check whenever the hub's mobile routes
change.

## Rules that apply to every call

- Base: `http://<hub>:5580/api/mobile`.
- Auth: `Authorization: Bearer <pairing code>` on every call. No bearer, or a
  wrong one, is HTTP 401 `{"error": "unauthorized"}`. Loopback is not trusted
  on its own. The code never goes in a body or an address.
- **Failures are HTTP 200 with `"ok": false`.** Never treat a 2xx status as
  success; read `ok`. Only an unknown route (404) or missing bearer (401) uses
  the status code.

## Routes the app calls

| Call | Body | Answer |
|---|---|---|
| `POST /register` | `platform`, `name`, `model`, `os_version`, `app_version`, `device_id` (the app's proposed 12-character id), optional `push_token` | `{"ok": true, "device_id": "...", "device": {...}}`. Keep the returned `device_id`. Unknown platform: `{"ok": false, "error": "unknown platform: <x>"}` |
| `POST /<device id>/heartbeat` | `battery` (omit when unknown), `network`, `app_version`, optional `error` | `{"ok": true, "commands": [...], "interval": 60, "server_time": ...}` |
| `POST /commands/<command id>/result` | `ok` (bool), `result` (text, 500 characters at most) | `{"ok": true}` |

Heartbeat answers the app must handle:

- `{"ok": false, "error": "unknown device", "reregister": true}`: drop the
  stored device id and register again.
- `{"ok": false, "error": "device revoked", "revoked": true}`: forget the
  pairing and return to the pairing screen.
- Each command is `{"id", "device_id", "action", "args", "status", ...}`; the
  app uses `id` and `action`.

**`POST /api/mobile/heartbeat` does not exist** (HTTP 404, "no route"). The
Dec 1 reading of the Android APK that suggested it was wrong: the Android source
posts to `/api/mobile/<device id>/heartbeat`, same as this document.

## Commands

The hub will only queue: `ping`, `refresh`, `collect_logs`, `report_needs`,
`sign_out`, `update_check`. Anything else is refused at the hub
(`"unknown command"`). The Apple apps run `ping`, `refresh` and `sign_out` and
report the other three as `not supported in this app version: <action>` with
`ok: false`.

## Known gap: the Mac app cannot register

The hub accepts `platform` `android` or `ios` only. The Mac app sends `macos`
and gets `{"ok": false, "error": "unknown platform: macos"}`, so it never
receives a device id and never sends a heartbeat. The phone page inside the
Mac app still loads; only the device link is down. The fix belongs in the hub
(`PLATFORMS` in `jarvas/mobile.py`), not in a Mac app that claims to be an
iPhone.

## Owner-side routes (same bearer), used by the native Fleet screen

| Call | Answer |
|---|---|
| `GET /devices` (optional `?platform=`) | `devices[]` (`id`, `platform`, `name`, `model`, `os_version`, `app_version`, `battery`, `network`, `approved`, `last_seen`, `last_error`, `heartbeats`, `registered_at`, `online`), `summary`, `commands` |
| `GET /devices/<id>` | `device`, `commands[]` (recent) |
| `POST /devices/<id>/command` | body `action`; answer `{"ok": true, "id", "action"}` |
| `POST /devices/<id>/approve` | body `approved` (bool); `false` revokes |
| `DELETE /devices/<id>` | `{"ok": bool}` |

A device counts as online for 150 seconds after its last heartbeat.
