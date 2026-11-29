# Formline — progress

Checkpoint reports, newest last. Each covers: what was built, tests added and passing, deviations, new assumptions,
known gaps, and the next step.

**How this was verified.** There is no Mac in the build environment. Pure logic is built and unit-tested locally
with Swift 6.4 on Linux. Everything that touches Apple frameworks is compiled and tested only by the GitHub Actions
macOS job (`xcodebuild test` on an iOS Simulator). Nothing has been run on a physical iPhone or Apple Watch, with a
real camera, or on real video.

**Read this first.** The product specification arrived truncated partway through §4.8. Sections §5–§12 are covered
by stand-ins recorded at the top of `ASSUMPTIONS.md`. The phase list below is one of those stand-ins.

---

## Phase 0 — Foundations · checkpoint

**Status: green on the iOS Simulator.** CI run 4 (commit `8426a3a`): Linux job passed; macOS job passed 25 of 25
steps on macOS 27.0.1, Xcode 27.2, iPhone 17 simulator (iOS 27.2), XcodeGen 2.48.0.

### What was built

- **Core** — the shared vocabulary: metric catalog IDs (one per reported quantity), confidence tiers and reasons,
  band status, evidence grades, verdicts, pose and gait types (including multi-pass outdoor clips), capture
  metadata, Form Drift types, 27 feature flags with safe defaults, the ports that real devices and simulator
  doubles both implement, and `CopySafety`, the banned-wording lint behind the "no medical claims" rule.
  **Core/Math**: seeded generator, robust statistics, bootstrap and block-bootstrap intervals, 1-€ filter,
  zero-phase Butterworth, Savitzky–Golay, least squares and Huber regression, change-point search, angle helpers.
  **Core/Units**: locale-independent formatting.
- **Resources** — a Swift package serving bands, evidence, drills and fixtures to every module and the app.
- **TestSupport** — `SyntheticRunner`: a forward-kinematic running model that produces pose tracks as a side-on
  camera would see them, with exact event times and true metric values measured on the noise-free model; frame
  feeders, a synthetic clip file, sample builders, two demo fixtures. This is what lets everything run with no
  camera, no video, no Watch and no FootPose model.
- **DesignSystem** — colour tokens with WCAG contrast checks in light and dark, status styles that pair every
  status with a text label and a symbol, and SwiftUI components built on Dynamic Type text styles.
- **Analytics** — a local-only event vocabulary and sinks; nothing is sent anywhere.
- **Also landed early** (their phases report them properly later): Coaching, Store, Entitlements, Sync, WatchBridge.
- **Project and CI** — `project.yml` (XcodeGen), an app shell with the device/simulated run-time switch, an empty
  watchOS target, the Linux test script, and the two-job CI workflow.

### Tests added and passing

| Where | Result |
|---|---|
| iOS Simulator, per package | Core 261 · Coaching 159 · Store 141 · WatchBridge 128 · Entitlements 127 · DesignSystem 107 · Analytics 100 · Sync 59 · Resources 3 · TestSupport passed (count not shown, see gaps) |
| iOS Simulator, app | build-for-testing passed; 30 unit + UI tests, 0 failures |
| watchOS Simulator | watch target builds |
| Linux | every package builds and passes (`Scripts/test-linux.sh`) |

The first macOS run was also the first time any SwiftUI, SwiftData or StoreKit code met the real SDK; all of it
compiled and its tests passed without changes.

### Deviations from the spec's layout

- One Swift package per module with its tests inside the package; the root `Tests/` holds the app-hosted tests
  (and will hold the repo-wide policy tests). The spec tree put per-package tests in a root folder.
- `Resources/` is itself a package.
- `project.yml` is committed; `Formline.xcodeproj` is generated and ignored.
- The ports (`FrameSource`, `PoseProvider`, `FootKeypointProvider`, `HealthDataSource`) are declared in Core.

### New assumptions

252 entries so far in `ASSUMPTIONS.md`. The ones most worth a second opinion:
- the stand-ins for the missing spec sections (Focus ranking, copy, Free vs Pro, phase list, test list);
- outdoor clips may contain several passes, and the near side is per pass;
- a 95 % interval is only shown with five or more valid steps;
- `footPose` defaults to on but is inert without a model file; treadmill Form Drift defaults to off;
- voice commands cannot be enabled without a product decision, because they need the microphone.

### Known gaps

- The synthetic runner is still under independent review; it has a side-view model only (rear view is v1.1) and no
  stride-to-stride variability (noise is the only source of step variation).
- The CI summary shows no test count for the TestSupport package; that step needs to be confirmed as having run
  tests rather than only building.
- The 1-€ filter parameters come from synthetic trajectories and need re-tuning on recorded clips.
- No rendering or snapshot check exists for the SwiftUI components: appearance at AX5, in dark mode and under
  VoiceOver has not been looked at by a person.
- The StoreKit configuration file has not been exercised (tests use a scripted provider).
- Everything lives on a branch of an unrelated repository; it is to move to its own repository.

### Next step

Phases 1–2: capture logic, pose tracking, gait events, the MVP metrics with confidence, bands and Focus, and the
analysis pipeline, each checked against synthetic ground truth; then the screens.
