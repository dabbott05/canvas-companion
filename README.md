# Canvas Companion

[![Electron app](https://github.com/dabbott05/canvas-companion/actions/workflows/electron.yml/badge.svg)](https://github.com/dabbott05/canvas-companion/actions/workflows/electron.yml)
[![Swift app](https://github.com/dabbott05/canvas-companion/actions/workflows/swift.yml/badge.svg)](https://github.com/dabbott05/canvas-companion/actions/workflows/swift.yml)

A Mac desktop app for Canvas. It shows every course, what's due, what's missing, and recent announcements in one place. Claude chat and a grade calculator come next.

A native SwiftUI version for iPhone, iPad and Mac is in [`apple/`](apple/README.md). It has the same dashboard, and new features will be built there.

## Run it

```bash
npm install
npm run dev
```

On first launch, enter your school's Canvas address and a personal access token (Canvas → Account → Settings → Approved Integrations → + New Access Token). The token is encrypted with macOS's secure storage and is only sent to your Canvas site. macOS may ask once whether the app can use your Keychain. Allow it.

## Scripts

| Command | What it does |
|---|---|
| `npm run dev` | Runs the desktop app with live reload |
| `npm run build` | Builds the app into `out/` |
| `npm run typecheck` | TypeScript checks for all of the code |
| `npm run check:mock` | Runs the Canvas client against a fake Canvas server and checks the results |
| `npm run sample:update` | Runs the same checks, then saves the result as the sample data for the browser preview, the Swift tests and the SwiftUI previews. Run it after changing what the dashboard shows, and commit the updated sample |
| `npm run mock:canvas` | Starts the fake Canvas server on port 4010 |
| `npm run web:preview` | Shows the UI in a normal browser with sample data (add `?setup` for the connect screen) |

GitHub runs `typecheck`, `check:mock` and `build` on pull requests and pushes to `main`, except ones that only change `apple/` ([`electron.yml`](.github/workflows/electron.yml)). It runs the Swift tests and builds when `apple/` changes ([`swift.yml`](.github/workflows/swift.yml)).

The checks use the fake Canvas server and stubs, so they never need a real token. If you keep your own token on your machine, put it in `.env`: git ignores that file, and nothing in the repo reads it. Paste the token into the app's connect screen, and don't add it to the repo's GitHub secrets.

To try the desktop app without a real account:

```bash
npm run mock:canvas
CANVAS_DEV_BASE_URL=http://127.0.0.1:4010 CANVAS_DEV_TOKEN=mock-token npm run dev
```

## How it's put together

- `src/main/canvas.ts`: Canvas API client (auth, pagination, rate-limit retries, readable errors)
- `src/main/dashboard.ts`: fetches courses, grades, weights, planner items, missing work and announcements, and shapes them for the UI
- `src/main/config.ts`: saves the address and the encrypted token
- `src/main/index.ts`: app window and the IPC handlers the UI calls
- `src/preload/index.ts`: exposes those handlers to the UI as `window.canvas`
- `src/renderer/`: the React UI
- `scripts/`: the fake Canvas server and the checks that use it

The UI never sees the token. It asks the main process for data, and only the main process talks to Canvas.
