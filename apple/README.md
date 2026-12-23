# Canvas Companion for iPhone, iPad and Mac

The native SwiftUI version of Canvas Companion (see #24). One app target builds for iOS 26+ and macOS 26+. It has the same dashboard as the Electron app in the repo root: your courses with grades and category weights, what's due in the next two weeks, missing work, and recent announcements. Wide windows (iPad, Mac) get a course grid and two columns; on iPhone it's one column, with the courses in a row you swipe through.

Tap a course to open its page: the grade, what's next, the latest announcement, who teaches it, and the sections the course has turned on in Canvas. Announcements, Syllabus, Modules, Pages, Files, Assignments and Grades open in the app; the other sections open in Canvas for now (#39 brings in Discussions and Quizzes). A section only shows when the course has it turned on, under the name the instructor gave it. To see only one course's work on the dashboard, touch and hold its card, or right-click it on a Mac.

- **Announcements** lists every announcement in the course, newest first, with the ones Canvas marks unread. Tap one for the whole message and its attachments. The dashboard's announcements open here too.
- **Syllabus** shows the syllabus page. If the syllabus is a file, the page links to it.
- **Modules** shows each module's items in order, what each asks you to do (view, submit, score at least…) and whether you've done it, and your progress. Anything locked says when it unlocks: on a date, once you've completed other modules, or once you've completed the items before it. Assignments and pages open in the app; files, quizzes, discussions, links and tools open in your browser.
- **Pages** lists the course's pages, the front page first, with a search. Each page opens in the app. Pages in a module open even when the course's Pages section is off.
- **Files** shows the course's folders and files with their sizes and dates, and searches every file. Folders open in the app; a file opens on its Canvas page in your browser, where you can preview or download it.
- **Assignments** lists every assignment by date (overdue, upcoming, no due date, past) or by assignment group, with the due date, points, your score and its status. Tap one for its instructions, rubric, comments, class statistics and your submission. Submitting still happens in Canvas: the page has a button for it.
- **Grades** shows the course total and letter Canvas reports, each assignment group's score with its weight and drop rules, which scores were dropped, the grading scale, and class statistics if your instructor allows them. A grade that's marked but not posted says so instead of showing as zero, and a course whose total is hidden says that too.
- **What-if grades**: on the Grades page, type a score for any assignment, or fill a group's ungraded work with one percent, and the total, letter and group scores update as you type. Reset puts Canvas's grades back. **What do I need?** takes a letter or a percent to aim for and the work that's left, and gives the lowest score that gets there: one score for one assignment, or the same percent on each for several, with a table of what the last one needs for each score on the others. It says when the grade is already safe or out of reach, and which work the drop rules could leave out. In a group that drops both its lowest and highest scores a higher score can lower the grade, so there it says the answer is only a guide. What-if scores stay until you quit the app and are never saved or sent to Canvas. Both are off for a course whose total is hidden.

Announcements, the syllabus, pages and assignment instructions are written in Canvas as web pages. The app shows their headings, lists, tables, quotes, code and links as native text instead of loading the page, so nothing in them can run or track you. Links open in your browser. A Canvas equation shows as its LaTeX. [Pictures and videos](#pictures-and-videos-from-canvas) show in the app.

With a keyboard, Esc goes back a page.

## Run it

You need Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
cd apple
xcodegen
open CanvasCompanion.xcodeproj
```

Pick the **CanvasCompanion** scheme, then an iPhone simulator or **My Mac**, and run. The `.xcodeproj` is generated from `project.yml` and isn't committed. Run `xcodegen` again after pulling changes that add or move files.

On first launch, enter your school's Canvas address and a personal access token (Canvas → Account → Settings → Approved Integrations → + New Access Token). The token is saved in the Keychain on that device only (no iCloud sync), and is only ever sent to your Canvas site.

The app keeps a copy of your last dashboard on the device, so it opens straight to it and refreshes in the background. With no connection it still shows that copy, marked **Offline**. The copy is in Application Support, left out of backups, and never includes the token. Disconnecting deletes it.

### Try it without a real account

```bash
npm run mock:canvas   # from the repo root: fake Canvas on port 4010
```

Then either connect in the app to `http://127.0.0.1:4010` with the token `mock-token`, or turn on the `CANVAS_DEV_BASE_URL` and `CANVAS_DEV_TOKEN` variables in the scheme (Product → Scheme → Edit Scheme → Run → Arguments). Plain http is only accepted for `localhost`, `127.0.0.1` and `[::1]`, so this works without opening up anything else. Use `127.0.0.1` for the mock: it plays a second site at `localhost`, where pictures and videos live, and refuses the token there. Every real Canvas address needs https.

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

Some tests read `src/renderer/src/dev/sample-dashboard.json`, the dashboard the TypeScript app writes with `npm run sample:update`. They check that both apps use the same JSON shape and count "due this week" the same way. The SwiftUI previews show that sample too, so rerun `npm run sample:update` after changing what the dashboard shows.

`MockGradesTests` reads `scripts/mock-grades.json`, the mock Canvas's assignments, scores and grade totals. Canvas's own grade code gives those totals for that data, and the test checks the grade engine does too. If you change a score there, change the total to match.

On GitHub, every pull request that changes `apple/`, that sample or the mock grades runs these tests. It then builds the app, unsigned, for the iOS Simulator and the Mac with Xcode 27.2 ([`swift.yml`](../.github/workflows/swift.yml)).

### Check the grade engine against Canvas

`grade-check` works out every course's grade with the grade engine and compares it with the total Canvas shows you. It only reads from Canvas and never prints your token.

```bash
cd apple/CanvasKit
printf "Canvas token: "; read -rs CANVAS_DEV_TOKEN; echo; export CANVAS_DEV_TOKEN
CANVAS_DEV_BASE_URL=https://school.instructure.com swift run grade-check
unset CANVAS_DEV_TOKEN
```

The first line asks for your token without showing it. Typing it into the command instead (`CANVAS_DEV_TOKEN=… swift run grade-check`) would save it in your shell history.

With the mock Canvas running, use `http://127.0.0.1:4010` and `mock-token`. For a course that differs, it shows how each assignment group adds up and what was dropped. `--details` shows that for every course. It exits with 1 if any course differs, so it's easy to script. A course can differ for a reason the engine can't see: a teacher can override the final grade, and Canvas then shows that instead. The engine also doesn't handle weighted grading periods (#8) or points-based grading schemes yet, and the check notes courses that use them.

## How it's put together

- `CanvasKit/`: a Swift package with no UI. It's shared by the app now, and later by widgets and other extensions.
  - `CanvasClient.swift`: the Canvas API client. It handles pagination, rate-limit retries and readable errors. The token never leaves your Canvas site: pagination links and redirects to other sites are refused.
  - `CanvasURL.swift`: turns what you type into a Canvas address, builds request URLs, and reads Link headers.
  - `CredentialStore.swift`: Keychain storage for the address and token, plus an in-memory version for tests and previews.
  - `Models.swift`: the dashboard's data types, with the same JSON shape as `src/shared/types.ts`.
  - `DashboardBuilder.swift`: fetches courses, grades, weights, planner items, missing work and announcements, and shapes them into the dashboard. A section that fails shows a warning instead of hiding everything. `RawCanvas.swift` has the Canvas response types it reads.
  - `DueRules.swift`: what counts as "due this week" (still open, and due between midnight this morning and the end of the 7th day, counting today as day 1), what shows in "Coming up", and the status badge next to each item. The course cards and the top stat both use it, so they always agree.
  - `DashboardFilter.swift`: which courses and items show, for "Show all" and for picking a course. It counts "due this week" again for the current time, so an older saved dashboard still shows the right numbers.
  - `CourseDetails.swift`: what the course page loads from Canvas: the course's tabs (without the ones an instructor hid), instructors and TAs, and the latest announcement.
  - `CoursePage.swift`: one course's page. Each part loads on its own, so one that Canvas refuses says "Not available for this course" and the rest still shows. It's kept in memory until you quit or disconnect, never saved on the device.
  - `DashboardCache.swift`: saves the last dashboard on the device and reads it back, for the right Canvas site only.
  - `GradeEngine.swift`, `GradeDrops.swift`, `GradingScheme.swift`: works out a course grade from its assignments, the way Canvas does: which work counts, drop lowest and drop highest, weighted groups, rounding, and the letter grade. The Grades page uses it for each group's score and to mark dropped scores (the course total comes from Canvas), and for what-if grades.
  - `WhatIf.swift`: what-if grades and "what do I need" (#6), on top of the grade engine. It finds the lowest score that reaches a target by trying scores with the engine itself, so its answers follow the same weights, drop rules and rounding. It doesn't talk to Canvas, so a Claude tool (#2) can call it too.
  - `GradeData.swift`: loads a course's assignment groups, assignments and your submissions from Canvas for the grade engine.
  - `CourseWork.swift`: what the Assignments, Grades and assignment pages load from Canvas: assignment groups with their assignments, your submissions and class statistics, the course total, and one assignment's rubric, marks and comments. It also sorts assignments into overdue, upcoming, no due date and past, and works out each one's status. Fields that only change what's shown are read leniently, so one odd value can't hide a score.
  - `GradeCheck.swift`: compares the engine's grade with the total Canvas shows, for every course. `Sources/GradeCheckTool` is the `grade-check` command that prints it.
  - `CourseText.swift`: a course's announcements, with their attachments and whether Canvas marks them unread, and its syllabus.
  - `CourseModules.swift`, `WikiPages.swift`, `CourseFiles.swift`: a course's modules with their items, your progress and why anything is locked (`ContentLock`); its pages; and its folders and files, without the hidden ones.
  - `HTMLParser.swift`, `RichText.swift`: reads the HTML that instructors write in Canvas, however messy, and keeps only what's safe to show: text, headings, lists, tables, quotes, code, and http, https and mailto links. Scripts, styles, forms, hidden text and tracking pixels are dropped. Pictures and videos become `CanvasMedia`, and other embedded pages become links.
  - `CanvasMedia.swift`: the pictures, videos and recordings in a page, and how each one loads (see below).
  - `CourseColors.swift`, `HTMLText.swift`: course colors, and turning Canvas HTML into plain text for previews and the syllabus check.
- `CanvasCompanion/`: the SwiftUI app.
  - `AppModel.swift`: what's on screen (loading, connect, dashboard, error), plus refresh, connect and disconnect. It shows the saved dashboard first, and the Offline banner when Canvas can't be reached.
  - `DashboardView.swift`, `CourseCard.swift`, `DashboardLists.swift`, `DashboardStyle.swift`: the dashboard screen.
  - `CourseView.swift`: the course page.
  - `CourseSubpage.swift`: what the course's own pages share: loading, errors, Refresh and Open in Canvas, and the assignment row.
  - `AssignmentsView.swift`, `AssignmentView.swift`, `GradesView.swift`: the Assignments, assignment and Grades pages.
  - `WhatIfView.swift`: the Grades page's what-if rows and the "What do I need?" sheet.
  - `AnnouncementsView.swift`, `SyllabusView.swift`: the Announcements, announcement and Syllabus pages.
  - `ModulesView.swift`, `PagesView.swift`, `FilesView.swift`: the Modules, Pages, page and Files pages.
  - `RichTextView.swift`: shows a `RichText` (an announcement, the syllabus, a page, instructions) with native views.
  - `CanvasMediaView.swift`: the pictures and players in it.
  - `SetupView.swift`: the connect screen. Settings on the dashboard opens it too, with Cancel and Disconnect.
- `project.yml`, `Config/`: the XcodeGen spec and build settings.

### Pictures and videos from Canvas

- Pictures on your Canvas site load by themselves. A picture on another site waits until you tap Show, because loading it tells that site you opened the page.
- Videos and audio wait for Play. Canvas files, Canvas recordings and direct links play in Apple's player.
- YouTube and Vimeo play in a small web view, the only one in the app. It holds their player and nothing else, and forgets its cookies when you leave.
- Other embeds (Panopto, Kaltura, Canvas Studio) are links for now, since they often need you to sign in.
- The token only goes to Canvas's API. The app asks the API for a file's temporary address, then loads that address without the token.
- Anything that won't load becomes a link. Pictures are kept in memory only.

Ported from the Electron app:

| Electron | Swift |
|---|---|
| `src/main/canvas.ts` | `CanvasClient.swift`, `CanvasURL.swift` |
| `src/main/dashboard.ts` | `DashboardBuilder.swift`, `RawCanvas.swift` |
| `src/main/html.ts` | `HTMLText.swift` (`RichText.swift` is new) |
| `src/shared/types.ts` | `Models.swift` |
| `src/shared/due.ts`, status chips in `Dashboard.tsx` | `DueRules.swift` |
| `src/renderer/src/App.tsx` | `AppModel.swift`, `CanvasCompanionApp.swift` |
| `src/renderer/src/Dashboard.tsx` | `DashboardView.swift`, `CourseCard.swift`, `DashboardLists.swift`, `DashboardFilter.swift` |
| `src/renderer/src/format.ts` | `CourseColors.swift`, `Format` in `DashboardStyle.swift` |
| `src/renderer/src/Setup.tsx` | `SetupView.swift` |

A change to the dashboard's rules should go into both apps until the Electron app is retired.
