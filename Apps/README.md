# Syrebrum for Apple

Syrebrum on iPhone, iPad and Mac. Starter code — a WKWebView shell
around Syrebrum's own phone page, mirroring the Android app
(`jarvas-orus/android`, `ai.crosspc.syrebrum`).

There is no native UI for Syrebrum itself: the phone page is the UI.
The apps are the same design as Android — a locked-down WebView of
`/phone/index.html` on the hub (port 5580), plus the devices API.
They never talk to the relay (port 5563).

## Architecture

```
syrebrum-apple/
├── Package.swift                 # SyrebrumKit Swift package
├── Sources/SyrebrumKit/          # shared logic, both apps
│   ├── HubConfiguration.swift  # hub host/port (default 5580), URLs
│   ├── HubClient.swift         # devices API: register, heartbeat,
│   │                           #   command results (ping/refresh/sign_out)
│   ├── Pairing.swift           # syrebrum://pair + phone-link parsing
│   ├── DeviceTelemetry.swift   # battery + network kind for heartbeat
│   ├── LinkPolicy.swift        # http/https/mailto/tel out, rest blocked
│   └── PhonePageBridge.swift   # "Send to Muse" TODO (see below)
├── Apps/iOS/                     # Syrebrum — ONE universal target,
│   │                             #   iPhone + iPad (UIDeviceFamily 1,2)
│   ├── Syrebrum.xcodeproj/
│   ├── SyrebrumApp.swift
│   ├── ContentView.swift        # WebView or hub setup screen
│   ├── SettingsView.swift       # hub address setting
│   ├── WebView.swift            # WKWebView + link policy
│   └── Info.plist               # ATS exception, syrebrum://pair
├── Apps/macOS/                   # Syrebrum for Mac
│   ├── Syrebrum.xcodeproj/
│   ├── SyrebrumMacApp.swift
│   ├── ContentView.swift
│   ├── SettingsView.swift
│   ├── WebView.swift
│   ├── Syrebrum.entitlements   # app sandbox + outgoing network
│   └── Info.plist
└── .github/workflows/apple-shell-build.yml  # CI: builds both apps on macOS
```

Shared code lives in `SyrebrumKit` (a local Swift package both Xcode
projects reference). The two apps are thin shells over it: same hub
config, same devices API, same link policy.

## Opening in Xcode

Open `Apps/iOS/Syrebrum.xcodeproj` or
`Apps/macOS/Syrebrum.xcodeproj`. The local `SyrebrumKit` package
resolves automatically (it is referenced as `../..` from each project).

For a first run on a simulator / your Mac, no signing setup is needed
(the CI builds pass `CODE_SIGNING_ALLOWED=NO`). To run on a real
iPhone/iPad, set your Development Team in Signing & Capabilities.

Note: the `.xcodeproj` files were written by hand on a Linux VM with
no Xcode. If Xcode reports a project error on first open, the CI build
(`.github/workflows/apple-shell-build.yml`) is the check that matters — fix the
project there, not by regenerating it locally and losing the
hand-written structure.

## Configuring the hub address

In the app, tap the gear icon and enter the hub address — a LAN IP or
a Tailscale IP (`100.x.x.x`) — and the port (default 5580). It is
stored in UserDefaults. Nothing is hardcoded: the starter ships with
an empty address and shows the setup screen until you enter one.

The hub is Syrebrum's HTTP API on port 5580, reached over plain http
on private IPs, exactly like the Android app.

## How it behaves

- **Pairing.** Open a phone link from Syrebrum → Settings → Remote
  access (or paste it in Hub settings). The link is
  `<base>/phone/index.html#code=<code>`; the app checks the host is
  loopback or a private IP, stores the code, and loads the phone page
  with the `#code=` fragment so the page has it too. Replacing an
  existing pairing asks first, with Android's exact wording.
- When paired, the app registers with the hub
  (`POST /api/mobile/register`: a proposed device id, name, model,
  platform, OS version, app version; the hub answers
  `{"ok": true, "device_id": ...}`), then sends a heartbeat every
  minute while it is in the foreground
  (`POST /api/mobile/<device id>/heartbeat`: battery, network, app
  version). Every call carries the pairing code as a Bearer token and
  nowhere else. This is the contract in `jarvas-orus/android`
  `DeviceLink.kt` and in the hub's routes.
- The hub may answer a heartbeat with `reregister` (register again),
  `revoked` (back to the pairing screen), and/or a list of commands.
  The allowlist is fixed: `ping`, `refresh`, `sign_out`. Anything else
  is reported as `not supported in this app version: <action>`, never
  executed. Results go to `POST /api/mobile/commands/{id}/result` as
  `{"ok", "result"}` (`pong`, `reloaded`, `signed out`).
- Links: `http`, `https`, `mailto` and `tel` open in the matching app;
  every other scheme is blocked. The "Talk to Ziggy" link points to
  `https://muse.ai`. The only incoming deep link is `syrebrum://pair`.
- The heartbeat runs while the app is in the foreground. Background
  operation is a TODO (iOS background execution is limited).

The devices API, pairing flow, link policy and even the dialog wording
were verified against the real Android app (`ai.crosspc.syrebrum`
0.2.0, from the APK) — the Apple apps match it, not a description of
it.

## One app, any hub

The app is not tied to one product build. It pairs with whichever
computer's phone link it is given, so the same app works with a
customer's Syrebrum and with CCD's own CCD Forge copy: the link carries
the address and the port, and both serve the same phone page and
devices API. It holds one pairing at a time and asks before replacing
it.

## App Transport Security

Both `Info.plist` files set `NSAllowsArbitraryLoads` and
`NSAllowsLocalNetworking`, because the hub is plain http on private
IPs (LAN + Tailscale `100.64.0.0/10`), like the Android app. This is
broad on purpose for a starter. Narrow it with `NSExceptionDomains`
before release if the hub address is ever fixed.

## CI

`.github/workflows/apple-shell-build.yml` runs on every push and pull request on
`macos-latest`:

- iOS app: `xcodebuild build -project Apps/iOS/Syrebrum.xcodeproj
  -scheme Syrebrum -destination 'generic/platform=iOS Simulator'`
- macOS app: `xcodebuild build -project Apps/macOS/Syrebrum.xcodeproj
  -scheme Syrebrum`

Both pass `CODE_SIGNING_ALLOWED=NO`. A third job runs `swift test`.

## Tests without a Mac

`SyrebrumKit` builds and tests on Linux with the plain Swift toolchain
(no Xcode): run `swift test` in the repo root. The tests in
`Tests/SyrebrumKitTests` cover pairing-link parsing, the private-address
host policy, hub URLs, the link policy and heartbeat decoding. The two
app shells (SwiftUI + WebKit) still need the macOS CI build.

## TODO

- **"Send to Muse" route (hub work, not app work).** The action is a
  button on the phone page that calls a NEW Syrebrum route, which posts
  `ask_teammate` to the CCDops queue. That route does not exist yet.
  See the marked TODO in `Sources/SyrebrumKit/PhonePageBridge.swift` —
  the app must not invent its own API call to the queue.
- **Results view (hub phone-page work).** The phone page needs a view
  that reads `teammate_result`, so results Muse completes show up in
  the app.
- **Background heartbeat** (foreground only for now).
- App icon, launch screen, narrower ATS exception, and final bundle
  IDs (`ai.crosspc.syrebrum` for iOS, `ai.crosspc.syrebrum.mac` for
  macOS — both are starter values, change them in Xcode if needed).
