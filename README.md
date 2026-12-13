# Syrebrum for iPhone, iPad and Mac

One app, built with Xcode: a universal iPhone/iPad app (`Apps/iOS`) and a Mac
app (`Apps/macOS`) that share one Swift package, `SyrebrumKit`.

**What it is today:** each app is a native shell around the phone page your own
Syrebrum computer serves (`/phone/index.html` on port 5580). The shell handles
pairing, registers the device with the computer, checks in once a minute and
runs the small set of commands the computer may send (`ping`, `refresh`,
`sign_out`). Native Fleet, Approvals, Chat and Activity screens are planned and
not built yet.

## Layout

| Path | Purpose |
|---|---|
| `Apps/iOS/` | Universal iPhone/iPad app (Xcode project). This is the app that ships. |
| `Apps/macOS/` | Mac app (Xcode project). |
| `Sources/SyrebrumKit/` | Shared code: hub client, pairing, link policy, phone-page bridge. |
| `Tests/SyrebrumKitTests/` | Unit tests for the shared code (`swift test`). |
| `Apps/README.md` | How the apps work: pairing, the device link, link handling. |
| `docs/devices-api-contract.md` | The verified contract with the computer. One source of truth. |
| `docs/` | App Store metadata draft, privacy page, landing page. **Out of date: do not submit as written.** |
| `Archive/Syrebrum.swiftpm/` | The earlier Swift Playgrounds iPad app. Not built, not shipped; kept as reference for native chat, history and Keychain pairing. |

## Build and test

Nothing here needs a Mac on your desk. Every push and pull request runs on a
GitHub macOS runner (`.github/workflows/apple-shell-build.yml`):

- `swift test` for SyrebrumKit
- the iPhone/iPad app, built for the simulator
- the Mac app

CI runs on `macos-26` because App Store Connect only accepts uploads built with
Xcode 26 and the iOS 26 SDK.

## TestFlight

`.github/workflows/appstore.yml` archives `Apps/iOS`, signs it and uploads to
TestFlight, on a manual run or a version tag such as `v1.0.0`. It has not been
run end to end yet. Before it can:

1. Apple Developer Program membership is active (paid).
2. The bundle ID is registered (the projects use `ai.crosspc.syrebrum` and
   `ai.crosspc.syrebrum.mac`, matching the Android app) and an app record exists
   in App Store Connect.
3. These repository secrets are set. Signing material lives only there, never in
   code, commits or chat: `APPLE_DISTRIBUTION_CERT_BASE64`,
   `APPLE_DISTRIBUTION_CERT_PASSWORD`, `APPLE_PROV_PROFILE_BASE64`,
   `ASC_API_KEY_ID`, `ASC_API_ISSUER_ID`, `ASC_API_KEY_BASE64`, `APPLE_TEAM_ID`.
4. The listing in `docs/` is rewritten to match the build being submitted.

Nothing is submitted, and no public listing changes, without Graham's approval
of the exact build and copy.

## Known gaps

- The Mac app cannot register with the computer yet: the hub accepts `android`
  and `ios` only (see `docs/devices-api-contract.md`).
- The check-in runs in the foreground only.
- No loading or failure screen when the computer is unreachable.
- The pairing code is stored in UserDefaults, not the Keychain.
