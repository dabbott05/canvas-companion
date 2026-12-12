# Canvas Companion for iPhone, iPad and Mac

The native SwiftUI version of Canvas Companion (see #24). One app target builds for iOS 26+ and macOS 26+. The Electron app in the repo root keeps working until this one catches up.

## Run it

You need Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
cd apple
xcodegen
open CanvasCompanion.xcodeproj
```

Pick the **CanvasCompanion** scheme, then an iPhone simulator or **My Mac**, and run. The `.xcodeproj` is generated from `project.yml` and isn't committed. Run `xcodegen` again after pulling changes that add or move files.

On first launch, enter your school's Canvas address and a personal access token (Canvas → Account → Settings → Approved Integrations → + New Access Token). The token is saved in the Keychain on that device only (no iCloud sync), and is only ever sent to your Canvas site.

### Try it without a real account

```bash
npm run mock:canvas   # from the repo root: fake Canvas on port 4010
```

Then either connect in the app to `http://127.0.0.1:4010` with the token `mock-token`, or turn on the `CANVAS_DEV_BASE_URL` and `CANVAS_DEV_TOKEN` variables in the scheme (Product → Scheme → Edit Scheme → Run → Arguments). Plain http is only accepted for `localhost`, `127.0.0.1` and `[::1]`, so this works without opening up anything else. Every real Canvas address needs https.

## Signing

Nothing personal is committed. Unsigned builds run in the simulator, and on the Mac with "Sign to Run Locally". To run on your own iPhone or share through TestFlight:

```bash
cp Config/Signing.local.xcconfig.example Config/Signing.local.xcconfig
# fill in your bundle ID prefix and Team ID, then:
xcodegen
```

`Signing.local.xcconfig` is git-ignored, so each of us can use our own team and bundle ID. Never commit certificates, provisioning profiles or App Store Connect keys. The root `.gitignore` blocks their usual file types (`.p8`, `.p12`, `.cer`, `.mobileprovision`).

## Tests

```bash
cd apple/CanvasKit && swift test
```

They also run from Xcode (⌘U on the CanvasCompanion scheme). They use a stubbed network, so no server is needed.

On GitHub, every pull request that changes `apple/` runs these tests. It then builds the app, unsigned, for the iOS Simulator and the Mac with Xcode 27.2 ([`swift.yml`](../.github/workflows/swift.yml)).

## How it's put together

- `CanvasKit/`: a Swift package with no UI. It's shared by the app now, and later by widgets and other extensions.
  - `CanvasClient.swift`: the Canvas API client. It handles pagination, rate-limit retries and readable errors. The token never leaves your Canvas site: pagination links and redirects to other sites are refused.
  - `CanvasURL.swift`: turns what you type into a Canvas address, builds request URLs, and reads Link headers.
  - `CredentialStore.swift`: Keychain storage for the address and token, plus an in-memory version for tests and previews.
  - `Models.swift`: the dashboard's data types, ported from `src/shared/types.ts`.
- `CanvasCompanion/`: the SwiftUI app. For now it has a connect screen and a placeholder home screen.
- `project.yml`, `Config/`: the XcodeGen spec and build settings.

Ported from the Electron app: `src/main/canvas.ts` → `CanvasClient.swift` and `CanvasURL.swift`; `src/shared/types.ts` → `Models.swift`; `src/renderer/src/Setup.tsx` → `SetupView.swift`. Next is `src/main/dashboard.ts` and the dashboard screens.
