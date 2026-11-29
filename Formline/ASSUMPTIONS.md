# Formline — assumptions

Every non-trivial decision made where the specification was silent, ambiguous, or missing. Each entry has four
parts: the **decision**, **why**, **how to reverse** it, and the **related flag** (or "none").

Read the first section first: the product specification arrived truncated partway through §4.8, so several whole
sections (§5–§12) are covered by stand-ins recorded there.

252 entries, grouped by the part of the codebase they belong to:

- [Architecture, process and the truncated spec](#architecture-process-and-the-truncated-spec) — 22
- [Project scaffold and CI](#project-scaffold-and-ci) — 25
- [Core maths and units](#core-maths-and-units) — 23
- [TestSupport (synthetic runner)](#testsupport-synthetic-runner) — 31
- [DesignSystem](#designsystem) — 19
- [PoseKit](#posekit) — 14
- [Store](#store) — 22
- [Sync](#sync) — 11
- [Coaching](#coaching) — 30
- [Entitlements](#entitlements) — 22
- [Analytics](#analytics) — 17
- [WatchBridge](#watchbridge) — 16

## Architecture, process and the truncated spec

#### — Spec and process —

### The specification arrived truncated
- **Decision:** The product prompt ended mid-sentence in §4.8 ("…excluding S9, S11 and observation metri"). §5–§12 (data model, screens and copy, architecture details, mock strategy, phase list, test list, open questions) never arrived. The build proceeds on §1–§4.7 plus every cross-reference to the missing sections, with documented stand-ins for each (entries below).
- **Why:** The prompt says never to block on a question, and §1–§4 fix the engineering core (constraints, metrics, confidence, drift). Stopping would have produced nothing.
- **How to reverse:** Paste the missing sections. Each stand-in below names the code it drives, so the difference can be applied directly.
- **Related flag:** none

### Focus ranking beyond the received text (§4.8)
- **Decision:** Candidates are metrics at confidence ≥ medium with status `watch` or `outside`, excluding S9, S11 (speed and step length), observation metrics and Watch metrics; `elbowRange` qualifies only below 20° (S12 row). Score = `distanceOutside × grade weight (A 1.0, B 0.8, C 0.6, weakest grade of the band) × confidence weight (high 1.0, medium 0.85)`. Related metrics collapse to one Focus ({S2,S3}, {S4,S5}, {S7,S7 ratio}, {S8, duty factor}, {R1 left,right}, {R2 left,right}). Take the top item; add a second only if it scores at least half the top score; never more than two. No candidates with ≥ 4 confident metrics → "nothing stands out"; fewer → "not enough to go on". The score is never displayed.
- **Why:** Only the candidate filter survived the truncation. `distanceOutside` is stated to be "reused by Focus", evidence grades exist to weight claims, and the product promise is one or two priorities with no composite score.
- **How to reverse:** Edit `FocusRanker` in MetricsKit (weights and clusters are constants with tests).
- **Related flag:** none

### Phase list reconstructed
- **Decision:** Phases are 0 Foundations · 1 Capture · 2 Pose, gait, metrics, pipeline · 3 Results · 4 History, compare, baseline, shoes · 5 Watch data (Form Drift) · 6 Coaching and sharing · 7 Paywall, onboarding, settings, export/delete · Hardening. Packages were built layer by layer (several phases in parallel) and each phase checkpoint is reported in PROGRESS.md when both its package logic and its screens exist.
- **Why:** §9 never arrived, but "the v1.1 pass revisits Phases 1, 2, 4, 5, 6" only fits a split where those five phases own the v1.1 items (rear view, new metrics, Shoe Test/pain/sync, the Watch app, drills/PDF/Coach mode/App Clip).
- **How to reverse:** Re-label PROGRESS.md; the code does not depend on phase numbers.
- **Related flag:** none

### Required-test list reconstructed
- **Decision:** The missing §10 is replaced by the list in the architecture notes: no-network (static scan plus a runtime trap around the pipeline), sync mapping, no audio input or microphone key, HealthKit read-only, copy lint, no pronation identifiers, paywall timing and disclosure, no weekly plan, post-MVP flags default off, contrast, bands, confidence, verdicts, Focus, gait events and every MVP metric against synthetic ground truth, drift and change-point recovery, personal baseline, view gating, FootPose fallbacks.
- **Why:** The received text names two tests explicitly (no network, sync mapping) and states the other rules as hard constraints, which only stay true if a test pins them.
- **How to reverse:** Add or remove tests; `Tests/PolicyTests` holds the repo-wide ones.
- **Related flag:** none

### Copy that was to come from §6.12
- **Decision:** The pain banner, the "Why no pronation score?" row and the three permission purpose strings are written in-house (text in `MetricsKit.MetricCopy`, the app's Info.plist). The banned-word list is enforced even inside negations, so the pain banner says "It can't tell you why something hurts" rather than using any banned verb.
- **Why:** §6.12 never arrived; the hard constraints fully determine what the copy may not say.
- **How to reverse:** Replace the strings; the copy lint test will reject banned wording.
- **Related flag:** none

### Verification environment
- **Decision:** Development happened in a Linux container with no Mac attached. Pure business logic is compiled and unit-tested locally with Swift 6.4 on Linux. Everything that needs Apple frameworks (SwiftUI, SwiftData, AVFoundation, Vision, HealthKit, StoreKit) is compiled and tested only by the macOS GitHub Actions job (`xcodebuild test` on an iOS Simulator). Nothing was ever run on a physical device, with a real camera, a real Watch, or a real video.
- **Why:** No Xcode is available in the build environment; a hosted macOS runner is the closest equivalent to "run xcodebuild test on the simulator after every phase".
- **How to reverse:** Run `Scripts/bootstrap.sh` then `Scripts/ci-ios.sh` on a Mac.
- **Related flag:** none

#### — Repository shape —

### XcodeGen manifest instead of a committed project
- **Decision:** `project.yml` is the source of truth; `Formline.xcodeproj` is generated (`xcodegen generate`) and git-ignored.
- **Why:** A hand-written `.pbxproj` cannot be validated without Xcode, and a manifest diff is reviewable.
- **How to reverse:** Generate once and commit the `.xcodeproj`; remove it from `.gitignore`.
- **Related flag:** none

### One Swift package per module, tests inside each package
- **Decision:** Each of the 15 modules is its own SwiftPM package under `Packages/<Name>` with its tests in `Packages/<Name>/Tests`. The root `Tests/` folder holds `PolicyTests` (repo-wide constraint tests) and `AppTests`; `UITests/` holds XCUITests.
- **Why:** The spec tree put "per-package test targets" in a root `Tests/` folder, which SwiftPM only allows with a single root manifest. Separate manifests let each module build and test in isolation (also on Linux) and enforce the dependency graph at compile time.
- **How to reverse:** Collapse into one root `Package.swift` with explicit target paths.
- **Related flag:** none

### The Resources folder is a package
- **Decision:** `Resources/` has its own `Package.swift` (product `FormlineResources`) so bands, evidence, drills and fixtures are loaded the same way by every module, by tests, and by the app. `Formline.storekit` stays in that folder but is excluded from the package and referenced by the Xcode scheme.
- **Why:** SwiftPM targets cannot read files outside their own package.
- **How to reverse:** Move each JSON into the package that decodes it.
- **Related flag:** none

### Ports live in Core
- **Decision:** `FrameSource`, `PoseProvider`, `FootKeypointProvider` and `HealthDataSource` are declared in Core, not in CaptureKit/PoseKit/HealthKitBridge. Those kits own the real implementations; TestSupport owns the synthetic ones.
- **Why:** TestSupport must supply doubles to every kit's tests and to the simulator build without depending on the kits (which would be a package cycle).
- **How to reverse:** Move the protocols into the kits and give each kit its own doubles.
- **Related flag:** none

### Watch app target is not embedded in the iOS app yet
- **Decision:** The MVP has a watchOS target that compiles but is not shipped inside the iOS app.
- **Why:** The spec says "MVP: empty target compiles"; shipping an empty companion would be a visible, useless install.
- **How to reverse:** Add the embed dependency in `project.yml` during the v1.1 Watch work.
- **Related flag:** watchCompanion

#### — Measurement model —

### Leg length
- **Decision:** Leg length = the runner's override, otherwise 0.53 × height.
- **Why:** Stated in §4.1; recorded here as required.
- **How to reverse:** Change `RunnerProfile.legLengthToHeightRatio`.
- **Related flag:** none

### One metric ID per reported quantity
- **Decision:** Catalog rows that report two numbers get two IDs (`S7` and `S7.ratio`, `S8` and `S8.duty`, `S11` and `S11.step`, per-side `R1`/`R2`, three `S13` symmetries, `W5` and `W5.speed`). Canonical units: flexion degrees, centimetres, %LL, milliseconds, percent, m/s, spm.
- **Why:** Each quantity has its own band, MDC, confidence and verdict.
- **How to reverse:** Storage keys are the raw values; a migration would rename them.
- **Related flag:** none

### "Correct with the leg-length ratio" (scale)
- **Decision:** Scale from standing calibration is `height ÷ (ankle→nose pixels ÷ 0.94)` (the 0.06 × height head offset), then multiplied by `standing leg pixels ÷ running leg pixels` to correct for the runner passing at a different distance from the camera than where they stood. With no calibration, scale falls back to leg segments in the clip vs the runner's leg length and every scaled metric gets `scaleUncertain`.
- **Why:** The phrase is not defined in the received text; the runner's distance from the lens during the run-through is the one thing that makes a standing calibration wrong, and leg segments are visible in both.
- **How to reverse:** `ScaleEstimator` in GaitKit.
- **Related flag:** referenceObjectScale, lidarScale

### Outdoor clips can contain several passes
- **Decision:** A treadmill clip is one pass. An outdoor clip may contain several passes in alternating directions; near side and forward direction are per pass, and angle metrics pool near-side steps across passes.
- **Why:** One pass at a usable distance shows roughly six steps, three per leg, while the catalog asks for ≥ 6 steps (cadence) and ≥ 4 near-side steps (angles); S13 explicitly "needs both directions".
- **How to reverse:** Restrict capture to a single pass and accept lower confidence.
- **Related flag:** symmetryMetrics

### Mixed evidence grades
- **Decision:** A "B/C" band carries both grades for display and uses the weaker one (C) wherever a single grade is needed (Focus weighting).
- **Why:** The honest reading of a mixed grade is its weaker half.
- **How to reverse:** `AppliedBand.weakestGrade`.
- **Related flag:** none

### Fresh-vs-Tired
- **Decision:** Two things carry this name: (1) each clip can be tagged fresh or tired and compared with the normal comparison rules; (2) for a Watch-recorded run, the first and last parts of the run are compared pace-adjusted alongside Form Drift.
- **Why:** The received text lists Fresh-vs-Tired next to Form Drift under HealthKit features and as a differentiator, without defining it.
- **How to reverse:** Remove either half; they are independent.
- **Related flag:** none

#### — Flags and open questions —

### FootPose flag defaults to on but is inert
- **Decision:** `footPose` defaults to on; with no model file in the bundle the provider reports unavailable, S2/S8 use the ankle fallback capped at low confidence and S9 is not reported.
- **Why:** The spec ties availability to "no model file, or flag off"; the model file is the real switch.
- **How to reverse:** Set the flag default to off until a model has been validated.
- **Related flag:** footPose

### Treadmill Form Drift is off
- **Decision:** Form Drift is not computed for indoor/treadmill workouts by default.
- **Why:** The spec calls treadmill availability of W2–W4 an open question; hiding beats guessing.
- **How to reverse:** Turn the flag on; missing series already degrade to "not enough data".
- **Related flag:** treadmillDriftAnalysis

### Voice commands cannot be enabled without a product decision
- **Decision:** Voice commands exist only as a protocol and flag. The app has no microphone purpose string, so the feature cannot activate.
- **Why:** On-device speech recognition needs microphone input, and the hard constraint says never request microphone permission. The two statements conflict; the constraint wins.
- **How to reverse:** Decide that the opt-in voice feature may request the microphone, add the purpose strings, turn the flag on.
- **Related flag:** voiceCommands

### Free vs Pro split
- **Decision:** Free forever: unlimited capture and analysis, all camera metrics, Focus, confidence, full history, comparing two sessions, the Focus's drills, shoes, export and delete. Pro: Form Drift and race reports, Fresh-vs-Tired, the full drill library and plans, share-card customisation, and the v1.1 Shoe Test, Patterns, PDF report and Coach mode. Monthly and annual plans, 7-day trial on annual.
- **Why:** The pricing section never arrived; §2.2 fixes only "unlimited free core analysis and all history free".
- **How to reverse:** `AppFeature.requiredTier` in Entitlements and the StoreKit configuration file.
- **Related flag:** none

### iOS 26-only APIs
- **Decision:** `BGContinuedProcessingTask` and Foundation Models code is both compile-gated (`#if canImport` / `#if compiler`) and run-time gated (`if #available(iOS 26.0, *)`).
- **Why:** The spec asks for `#available`; the compile gate keeps the project building if a CI runner only has an older SDK.
- **How to reverse:** Drop the compile gates once the minimum Xcode is 26.
- **Related flag:** continuedBackgroundProcessing, foundationModelsSummaries

## Project scaffold and CI

### XcodeGen manifest instead of a committed project
- **Decision:** `Formline/project.yml` (XcodeGen ProjectSpec, written against 2.49.0, `minimumXcodeGenVersion: 2.47.0`) is the source of truth. `Formline.xcodeproj` is generated by `Scripts/bootstrap.sh` and is git-ignored. Nothing in the repository pins the XcodeGen version: CI installs whatever Homebrew serves (2.49.0 on 2026-11-29) and prints it.
- **Why:** A hand-written `.pbxproj` cannot be checked without Xcode, and none exists in the build environment. XcodeGen 2.47 is the first release whose projects Xcode 27.2 opens (changelog fixes for duplicated group membership and missing `dstPath`).
- **How to reverse:** Run `Scripts/bootstrap.sh` on a Mac, commit `Formline.xcodeproj`, and drop `Formline/Formline.xcodeproj/` from the root `.gitignore`.
- **Related flag:** none

### Generated Info.plist files are not committed
- **Decision:** `App/Info.plist` and `WatchApp/Info.plist` are written by XcodeGen from the `info:` blocks of `project.yml` on every generate and are ignored through `App/.gitignore` and `WatchApp/.gitignore`. The three purpose strings therefore exist in exactly one committed place: `project.yml`. `Tests/AppTests/BundleConfigurationTests.swift` checks the bundled result on the simulator (exact wording of the three strings, absence of microphone / Health-write / tracking / speech keys, export-compliance key, background identifiers, privacy manifest).
- **Why:** Nobody can run XcodeGen in the Linux container, so a committed copy would be hand-maintained and could drift from the manifest that CI really builds from.
- **How to reverse:** Delete the two `.gitignore` files and commit the plists after a generate (XcodeGen leaves an identical plist untouched).
- **Related flag:** none

### Bundle identifiers
- **Decision:** `app.formline.ios` (iOS app), `app.formline.ios.tests`, `app.formline.ios.uitests`, `app.formline.ios.watchkitapp` (watch app); `bundleIdPrefix` is `app.formline`. No development team is in the manifest.
- **Why:** The task fixed the prefix and the app identifier. A companion watch app's identifier must start with the iOS app's identifier, and `.watchkitapp` is the suffix Xcode's own template uses. Simulator builds need no team.
- **How to reverse:** Edit `PRODUCT_BUNDLE_IDENTIFIER` in `project.yml`; also update `WKCompanionAppBundleIdentifier`, `BGTaskSchedulerPermittedIdentifiers`, `BackgroundTaskIdentifiers.analysisPrefix`, the subsystem string in `Core/Support/Log.swift` and the expectations in `BundleConfigurationTests`. For device builds pass `DEVELOPMENT_TEAM=<id>` to xcodebuild or pick the team in Xcode.
- **Related flag:** none

### Watch app: single target, companion keys, not embedded, no package dependencies
- **Decision:** `FormlineWatch` is a modern single-target watchOS app (`type: application`, `platform: watchOS`) whose Info.plist carries only `WKApplication = true` and `WKCompanionAppBundleIdentifier = app.formline.ios` on top of the standard bundle keys. It is not a dependency of the iOS target, so nothing is embedded, and it links none of the packages. CI only builds it for `generic/platform=watchOS Simulator`.
- **Why:** The spec says "MVP: empty target compiles". The Watch features (remote, live form page, haptics) work with the phone, so it is declared as a companion (dependent) app, not `WKWatchOnly` and not `WKRunsIndependentlyOfCompanionApp`. Linking the packages would make an MVP-irrelevant target able to break the build.
- **How to reverse:** In `project.yml` add `- target: FormlineWatch` to the `Formline` target's dependencies (XcodeGen then adds the Embed Watch Content phase) and add `- package: Core` / `WatchBridge` to the watch target. Until then, nothing proves the packages compile for watchOS.
- **Related flag:** watchCompanion

### CI runner label and Xcode version
- **Decision:** The iOS job runs on the GitHub-hosted label `xcode-27` (image "macOS 27.0.1", Apple silicon, 3 cores / 7 GB). Inside the job `Scripts/ci-ios.sh` selects the newest Xcode in `/Applications` that is not a beta or release candidate, by exporting `DEVELOPER_DIR` (no `sudo xcode-select`). On the image of 2026-11-23 that is Xcode 27.2 (27B52), although the image default is 27.1. `workflow_dispatch` offers `macos-26` and `macos-15` as alternative runners and an `xcode_app` path override.
- **Why:** On 2026-11-29 the runner-images README lists `xcode-27`, `macos-26` (= `macos-latest`) and `macos-15`; GitHub's runner reference lists `xcode-27` as a standard label with no preview marker and its announcement (actions/runner-images#15397, 2026-11-23) declares it generally available. The spec says "build with the latest SDK", and Xcode 27 is the only image with the iOS 27 SDK. Pre-release detection uses the bundle name (`beta`, `Release_Candidate`, `RC`) and `LicenseInfo.plist` `licenseType == Beta`.
- **How to reverse:** Change the default in `.github/workflows/formline-ci.yml` (`inputs.macos_runner || 'xcode-27'`) to `macos-26`, or dispatch the workflow with another runner / `xcode_app`. Locally: `FORMLINE_XCODE=/Applications/Xcode_26.6.app Scripts/ci-ios.sh`.
- **Related flag:** none

### Simulator choice
- **Decision:** The simulator is picked at run time from `xcrun simctl list devices available -j`: only iPhones; only runtimes not newer than the selected Xcode's simulator SDK (when any exist); a plain numbered model ("iPhone <number>") before other numbered models before anything else; then the newest runtime. No device name or OS version appears in the scripts or the workflow. The device is booted once with `simctl bootstatus -b` before the first test.
- **Why:** Hosted images change device sets weekly, and the Xcode 27 image has runtimes that hold only an unusual device. A mainstream phone shape is the least surprising target for UI tests.
- **How to reverse:** Set `FORMLINE_SIMULATOR_UDID`, or change `simulator_candidates` in `Scripts/lib/ci_ios_tools.py` (unit-tested).
- **Related flag:** none

### Linux job toolchain
- **Decision:** The Linux job runs in the official container image `swift:6.4.3-noble`, pinned by digest (`sha256:4ed5e021…`), on `ubuntu-latest`.
- **Why:** It is the same compiler version as the development container (6.4.3), so a green local run and a green CI run mean the same thing; the digest pin follows the repository's convention of pinning third-party code. Both Ubuntu runner images also preinstall Swift 6.4.3 today, but that version moves with the weekly image updates.
- **How to reverse:** Delete the `container:` line to use the runner's preinstalled toolchain, or bump the tag and digest together.
- **Related flag:** none

### Background processing keys for BGContinuedProcessingTask
- **Decision:** Info.plist lists `BGTaskSchedulerPermittedIdentifiers = ["app.formline.ios.analysis.*"]` and `UIBackgroundModes = ["processing"]`. `App/Composition/BackgroundTaskIdentifiers.swift` holds the matching prefix; each analysis run is meant to register and submit one concrete identifier under that wildcard.
- **Why:** Apple's documentation requires continued-processing identifiers to be listed in the permitted-identifiers array, to start with the bundle identifier, and allows the `.*` wildcard form for per-run suffixes; an Apple engineer confirmed on the developer forums that one handler per concrete identifier is the intended pattern (a single handler for the wildcard itself is rejected). Whether the `processing` background mode is also required for this task type is NOT stated by Apple; developer reports include it, so it is declared to avoid a silent run-time refusal that cannot be observed without a device.
- **How to reverse:** Remove `UIBackgroundModes` from `project.yml` (and the matching assertion in `BundleConfigurationTests`) once a device test shows continued processing still starts without it.
- **Related flag:** continuedBackgroundProcessing

### No Background GPU Access entitlement
- **Decision:** `App/Formline.entitlements` contains HealthKit only (`com.apple.developer.healthkit = true`). The entitlement `com.apple.developer.background-tasks.continued-processing.gpu` is not requested, so a continued-processing request must not ask for `.gpu`.
- **Why:** The task limits entitlements to HealthKit (no iCloud, no push). Vision and Core ML work continues on CPU / Neural Engine in the background; GPU use in the background needs that extra capability.
- **How to reverse:** Add the key to the entitlements file and enable the capability for the App ID, then set `requiredResources = .gpu` only when `BGTaskScheduler.supportedResources` contains it.
- **Related flag:** continuedBackgroundProcessing

### Privacy manifest contents
- **Decision:** `App/PrivacyInfo.xcprivacy` declares `NSPrivacyTracking = false`, no tracking domains, no collected data types, and two required-reason categories: UserDefaults with reason `CA92.1` (app-only defaults) and FileTimestamp with reason `C617.1` (metadata of files inside the app container).
- **Why:** The app collects nothing and tracks nothing. Preferences use UserDefaults; the media store and export read sizes and dates of the app's own files. Disk-space (`E174.1`) and system-boot-time (`35F9.1`) reasons are deliberately absent because no code calls those APIs yet.
- **How to reverse:** Add a category the moment code starts calling `volumeAvailableCapacity…` / `statfs` or `systemUptime` / `mach_absolute_time`; update `BundleConfigurationTests.testPrivacyManifest…` with it.
- **Related flag:** none

### Code signing in CI
- **Decision:** Package tests and the watch build pass `CODE_SIGNING_ALLOWED=NO`. The app's build-for-testing / test-without-building runs with Xcode's default simulator signing ("sign to run locally", no team, no certificate) so the HealthKit entitlement is embedded the way it is in a normal simulator run.
- **Why:** The task asks for signing to be disabled for package tests. For the app, default simulator signing needs no secrets and keeps the entitlements path exercised.
- **How to reverse:** Add `CODE_SIGNING_ALLOWED=NO` to the two app xcodebuild calls in `Scripts/ci-ios.sh` if signing ever fails on a runner.
- **Related flag:** none

### RuntimeMode details beyond contract B4
- **Decision:** `RuntimeMode.detect` returns `.simulated` for `-FormlineSimulated YES` (also `TRUE`, `1`, `ON`, any case, or the bare flag), for `FORMLINE_SIMULATED=1` in the environment, when the environment contains a non-empty `SIMULATOR_UDID`, or when there is no camera. `-FormlineSimulated NO` only declines to force simulated mode; it can never force `.device` in the Simulator or on hardware without a camera. The last occurrence of the flag wins, and the launch argument takes precedence over the environment variable. The Simulator is recognised from the environment rather than from `#if targetEnvironment(simulator)` so the function stays pure and both paths stay compiled.
- **Why:** B4 names three triggers but not the edge cases; forcing device mode without a camera could only crash or show an empty capture screen.
- **How to reverse:** Edit `App/Composition/RuntimeMode.swift`; `Tests/AppTests/RuntimeModeTests.swift` pins every rule above.
- **Related flag:** none

### Policy tests are not part of the iOS job
- **Decision:** `Scripts/ci-ios.sh packages` tests `Resources` and every folder under `Packages/` on the iOS Simulator. `Tests/PolicyTests` runs only in the Linux job (`Scripts/test-linux.sh` picks it up when the folder exists). It can be added to an iOS run by name: `Scripts/ci-ios.sh packages PolicyTests`.
- **Why:** The contract describes PolicyTests as pure Swift source scanning that runs on Linux; inside a simulator process it would have to read the host's source tree.
- **How to reverse:** Add `PolicyTests` to `discover_packages` in `Scripts/ci-ios.sh`.
- **Related flag:** none

### App-hosted tests do not link the packages
- **Decision:** `FormlineTests` depends only on the app target and uses `@testable import Formline`; it does not declare package dependencies. `FormlineUITests` hard-codes the two identifiers and the promise text it looks for.
- **Why:** The packages are linked statically into the app; linking them into the hosted test bundle as well would duplicate every type at run time. Package logic is tested in each package.
- **How to reverse:** Add `- package: <Name>` with `link: false` to `FormlineTests` in `project.yml` when an app test needs to import a module.
- **Related flag:** none

### Placeholder asset catalogs and shell copy
- **Decision:** `App/Assets.xcassets` and `WatchApp/Assets.xcassets` each contain one empty `AppIcon` set (no artwork, no accent colour). The placeholder root shows the product name, the promise verbatim, and the notice "Showing simulated data" (text plus symbol) in simulated mode.
- **Why:** XcodeGen's presets set the app-icon name to `AppIcon`; the first asset catalog anyone adds without that set would fail to compile. The notice makes the mode visible and gives the UI test something mode-specific to assert.
- **How to reverse:** Drop artwork into the icon sets; replace `RootPlaceholderView` when the real navigation lands.
- **Related flag:** none

### Other Info.plist choices
- **Decision:** `UILaunchScreen` is a dictionary with only `UIImageRespectsSafeAreaInsets = false` (a plain system-background launch screen, no storyboard); `UIApplicationSupportsMultipleScenes = false`; iPhone supports portrait and both landscapes, iPad all four orientations; `ITSAppUsesNonExemptEncryption = false`; version 0.1.0 (build 1) comes from `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION`.
- **Why:** A non-empty launch-screen dictionary avoids depending on how an empty one survives YAML → plist conversion. The app uses no encryption beyond the system's. Filming is done with the phone propped in either orientation.
- **How to reverse:** Edit the `info.properties` block of the `Formline` target in `project.yml`.
- **Related flag:** none

### StoreKit configuration in the scheme
- **Decision:** The `Formline` scheme's Run action points at `Resources/Formline.storekit` (path relative to the project folder). The file belongs to no target and is not listed under `fileGroups`; it is visible in Xcode through the `Resources` local package folder. Tests do not use it; `xcodebuild test` does not apply the Run action's StoreKit configuration.
- **Why:** The file is a local testing aid owned by the Resources package folder (where it is excluded from the package) and must never ship in the bundle. A separate `fileGroups` entry would create a second project group over the package's own folder, an overlap not worth risking with Xcode 27.2's stricter project validation. Whether Xcode's Run action picks the file up without that entry has not been checked in Xcode.
- **How to reverse:** If Xcode shows "None" for the scheme's StoreKit configuration, add `fileGroups: [Resources/Formline.storekit]` to `project.yml`; to drop local StoreKit testing remove `storeKitConfiguration`.
- **Related flag:** none

### CI script design
- **Decision:** `Scripts/ci-ios.sh` (bash 3.2 compatible) runs phases `setup`, `packages`, `app`, `watch`, `summary`; every step logs to its own file, has a watchdog timeout (package 20 min, app build 40 min, app test 30 min, watch 25 min), and is recorded in `status.tsv`. Decisions that are easy to get wrong (newest stable Xcode, simulator, package scheme, summary digest capped at 400 lines) live in `Scripts/lib/ci_ios_tools.py`, a standard-library Python 3.9+ file with its own unit tests that also run as the first CI step. Each package is built in its own DerivedData folder. Outputs go to `Formline/DerivedData/ci`, which the root `.gitignore` already covers.
- **Why:** The macOS job is the only place Apple-framework code is compiled, and only the tail of its log is read remotely, so the summary must be reliable and a hung simulator must not consume the 90-minute job. Shared DerivedData across separately opened packages would be faster but risks stale products.
- **How to reverse:** Tune the `FORMLINE_*_TIMEOUT` variables; replace the per-package DerivedData paths with one shared path in `test_package` if the job gets too slow.
- **Related flag:** none

### Stub packages
- **Decision:** PoseKit, GaitKit, MetricsKit, AnalysisKit, CaptureKit and HealthKitBridge were created as stubs: a contract-shaped `Package.swift` depending on Core only, one `enum <Name>Module { public static let isStub = true }`, and one XCTest.
- **Why:** The Xcode project lists all fifteen packages and cannot be generated, built or tested until every folder has a manifest.
- **How to reverse:** Each package's own task replaces the whole folder.
- **Related flag:** none

#### — Added by the independent review of the scaffold (2026-11-29) —

### Simulator runtimes older than the deployment target are never chosen
- **Decision:** `Scripts/ci-ios.sh` reads `options.deploymentTarget.iOS` from `project.yml` (override: `FORMLINE_MIN_IOS`) and passes it to `ci_ios_tools.py pick-simulator --min-version`. Devices on an older runtime are dropped outright; if nothing is left the step fails instead of falling back.
- **Why:** The picker prefers a plain numbered iPhone before it looks at the runtime version, so "iPhone 15" on iOS 17.5 beat "iPhone 18 Pro" on iOS 27.2. Nothing built for iOS 18.0 installs on iOS 17.5, so every package test and the app tests would have failed on any machine that still has an older runtime (the hosted `xcode-27` image has none today).
- **How to reverse:** Set `FORMLINE_MIN_IOS` to another version, or pass no `--min-version` in `select_simulator`.
- **Related flag:** none

### A package's own scheme is tried before any other scheme
- **Decision:** `pick_scheme` now tries `<package>-Package`, then the package or folder name, then the package's single declared product, and only then a lone foreign umbrella scheme.
- **Why:** `xcodebuild -list` run inside a package can also list schemes that belong to its local dependencies. The earlier order took any `*-Package` scheme before the package's own name, which could run a dependency's tests (for example `TestSupport-Package`) and report them as this package's result. Whether Xcode 27 lists dependency schemes could not be checked without a Mac; the new order is right in both cases.
- **How to reverse:** Restore the earlier order in `pick_scheme` (`Scripts/lib/ci_ios_tools.py`).
- **Related flag:** none

### Interrupted CI steps are shown as NO-RESULT
- **Decision:** In the summary, a planned step that has a log without a `# finished:` line and no status row is shown as `NO-RESULT` with the tail of its log, instead of `NOT-RUN never started`.
- **Why:** Only the tail of the job log is read remotely. When the job limit or a cancellation stops a step mid-way, the step that was running is the one that matters.
- **How to reverse:** Remove `interrupted_log` from `load_status`.
- **Related flag:** none

### iOS job limit is 120 minutes
- **Decision:** `timeout-minutes` of the `ios` job went from 90 to 120. The per-step watchdogs in `ci-ios.sh` are unchanged.
- **Why:** Seventeen packages are each built in their own DerivedData folder before the app and Watch builds; nobody has timed that on the hosted runner. A healthy run that needs 95 minutes would have been cancelled and the whole cycle lost, while a stuck step is already stopped by its own watchdog.
- **How to reverse:** Edit `timeout-minutes` in `.github/workflows/formline-ci.yml` once real timings are known.
- **Related flag:** none

### App-hosted copy lint goes through the app, not through a second copy of Core
- **Decision:** `App/Shell/ProductCopy.swift` imports Core and exposes `ProductCopy.all` and `ProductCopy.violations(in:)` (a one-line call to `CopySafety.violations(in:)`). `BundleConfigurationTests` lints the shell strings and the three bundled purpose strings with it. The test target still links no package.
- **Why:** Contract A.11 asks for a unit test that lints user-facing copy with `CopySafety`; the scaffold had none for its own strings. Linking Core into the test bundle as well as into the host app would load two copies of the module into one process.
- **How to reverse:** Delete the two members and the three tests; a repo-wide PolicyTests lint would then have to cover `ProductCopy.swift` and the purpose strings in `project.yml`.
- **Related flag:** none

### Bundles without Contents/Developer are not Xcodes
- **Decision:** `describe_xcode` ignores any `Xcode*.app` that has no `Contents/Developer` folder.
- **Why:** `/Applications/Xcodes.app` (the version manager) matches the search pattern and has a version number; it must never become `DEVELOPER_DIR`.
- **How to reverse:** Remove the check in `describe_xcode`.
- **Related flag:** none

## Core maths and units

### Undefined statistics return nil, never NaN
- **Decision:** Every `Stats` function returns `nil` for empty input, for too few values (sample SD and CV need 2), for a zero mean in the CV, for a probability/level outside its range, and for any NaN/±∞ in the input. `Stats.mad` is the UNSCALED median absolute deviation about the median; `Stats.madToSigma` (1.4826) is exposed separately.
- **Why:** Honesty rule: a caller that gets `nil` hides the figure; a caller that gets NaN or a silently "cleaned" number shows a guess.
- **How to reverse:** Filter non-finite values inside `Stats.allFinite` call sites, or return NaN, in `Packages/Core/Sources/Core/Math/Stats.swift`.
- **Related flag:** none

### Quantiles are Hyndman & Fan type 7
- **Decision:** `Stats.quantile`, `median`, `iqr`, `percentileInterval` and the bootstrap interval all use linear interpolation between order statistics (`h = (n − 1)·q`), the default of R and NumPy.
- **Why:** The task names it; it also makes every reference value reproducible with `numpy.quantile`.
- **How to reverse:** Change `Stats.quantile(sorted:_:)`; the reference tests in `StatsTests` pin the definition.
- **Related flag:** none

### Bootstrap interval is the plain percentile method and refuses when the statistic is mostly undefined
- **Decision:** `Stats.bootstrapCI` resamples with replacement, drops replicates where the statistic is `nil`/non-finite, and returns `nil` when fewer than half of the resamples produced a value. No bias correction (BCa) is applied. Defaults: 1000 resamples, 95 %.
- **Why:** The spec asks for "a bootstrap CI over steps"; the percentile method is the simplest defensible one. It under-covers slightly for small samples (≈ 93–94 % at n = 30 in the coverage test), which is documented rather than hidden. The half-defined rule stops an interval being reported from a biased subset of resamples.
- **How to reverse:** Replace the last two lines of `bootstrapCI` (threshold) or swap in a BCa interval; `BootstrapTests` holds the coverage test to re-run.
- **Related flag:** none

### Moving-block bootstrap is non-circular and takes the block length in samples
- **Decision:** `Stats.blockBootstrapIndices(count:blockLength:using:)` draws block starts uniformly from the `count − L + 1` positions where a whole block fits (Künsch 1989, no wrap-around), concatenates ⌈count/L⌉ blocks and truncates. `blockLength ≤ 1` is the i.i.d. bootstrap; `blockLength ≥ count` returns the identity. The caller converts "60 s blocks" (spec §4.5) into samples.
- **Why:** A run has a start and an end, so wrapping the end onto the start would join unrelated states. Samples near the two ends are drawn slightly less often — the standard property of the non-circular scheme.
- **How to reverse:** Draw starts from `0 ..< count` and index modulo `count` for the circular variant, in `Stats+Bootstrap.swift`.
- **Related flag:** none

### Resampling never uses the standard library's random(in:using:)
- **Decision:** All index draws go through `RandomSampling.uniformIndex(below:using:)` (Lemire's multiply-shift with rejection) and `RandomSampling.uniform(using:)`, which consume only `next() -> UInt64`.
- **Why:** The standard library is free to change how it turns bits into bounded integers between Swift releases; the Linux compiler here (6.4.3) and the macOS CI compiler may differ. Tests hard-code sequences, so they must not depend on that.
- **How to reverse:** Replace the helper calls with `Int.random(in:using:)`.
- **Related flag:** none

### SeededGenerator is xoshiro256** seeded by SplitMix64, with a platform-independent Gaussian
- **Decision:** `SeededGenerator(seed:)` fills the xoshiro256** state with four SplitMix64 outputs. `nextUniform()` is the top 53 bits × 2⁻⁵³. `nextGaussian` uses Marsaglia's polar method with a logarithm built from a fixed 13-term series (only `+ − × ÷ √`, `significand`, `exponent`), and discards the second deviate of each pair.
- **Why:** "Identical seeds must give identical sequences on every platform." libm `log`/`cos` are not correctly rounded and can differ in the last bit between glibc and Apple's libm, so Box–Muller with libm would not be bit-identical. The tests assert exact equality against an independent Python implementation, in debug and in optimised builds. Discarding the spare deviate keeps calls independent of interleaved `nextUniform()` calls and of changing mean/SD.
- **How to reverse:** Swap `deterministicLog` for `Foundation.log` (faster, last-bit differences across platforms), or cache the spare deviate.
- **Related flag:** none

### 1-€ filter follows the paper's Algorithm 1, with defined behaviour for bad samples
- **Decision:** The speed estimate is `(x − previous FILTERED value)/Δt` (as in the paper and the authors' published Python reference, which was read but not executed; reference numbers come from a separately written Python transcription). The first sample passes through. A sample whose timestamp is not later than the previous one is ignored (previous output returned, state untouched). A non-finite sample or timestamp is returned as-is without touching the state. Constructor arguments are clamped (cutoffs ≥ 1e-6 Hz, beta ≥ 0; non-finite → 1 Hz / 0 / 1 Hz) instead of trapping.
- **Why:** No force-unwraps or traps in production paths; duplicate frames must not divide by zero and one NaN must not poison a whole joint track.
- **How to reverse:** Edit `OneEuroFilter.filter(_:timestamp:)` and `Parameters.init`.
- **Related flag:** none

### 1-€ recommended parameters: leg-length units, two modes, values from a synthetic study
- **Decision:** `OneEuroFilter.Parameters.recommended(fps:mode:)` returns per-tier values for a signal measured in LEG LENGTHS; pixel signals must call `.scaled(forSignalUnitsPerLegLength:)`. Two tables exist: `.causal` (default; minCutoff 4 Hz, beta 64/128/128/256, derivative cutoff 4/4/8/8 Hz for 240/120/60/<60 fps) and `.zeroPhase` (minCutoff 25/25/25/40 Hz, beta 0.5/1/2/4, derivative cutoff 4 Hz) for the offline forward–backward helper `OneEuroFilter.smooth(_:timestamps:parameters:mode:)`. Values came from a grid search on synthetic gait-like trajectories (3–5 m/s, white jitter 0.5–2 % of leg length) constrained so no trajectory gets more than ≈ 10 % worse than unfiltered.
- **Why:** The spec says "tuned per fps" but gives no numbers, and beta is unit-dependent, so a table in pixels would be wrong for every resolution. The study showed a causal pass cannot both smooth and keep up with running limbs (error ≈ 0.8–1.0 × jitter), whereas the forward–backward pass reaches ≈ 0.4 / 0.5 / 0.7 × jitter at 240 / 120 / 60 fps. Causal is the default because zero-phase settings used causally would lag badly; the default therefore fails safe. Forgetting to rescale beta for pixels also fails safe (almost no smoothing).
- **How to reverse:** Change the table in `OneEuroFilter+Parameters.swift`; `OneEuroFilterTuningTests` states the error levels the table must keep. Re-tune on recorded clips when validation footage exists (real keypoint jitter is unlikely to be white).
- **Related flag:** none

### Butterworth filtfilt mirrors scipy defaults and applies no dual-pass cutoff correction
- **Decision:** `butterworthLowPassFiltFilt` designs by bilinear transform with pre-warping, as cascaded second-order sections (orders 1–8), pads `3·(order + 1)` samples by odd reflection and starts each pass from the steady state (as `scipy.signal.filtfilt`/`sosfiltfilt`). `cutoffHz` is the design cutoff of ONE pass, so after the two passes the gain at `cutoffHz` is −6 dB. The input is returned unchanged when it is not longer than the padding (≤ 9 samples for order 2, ≤ 15 for order 4), when the cutoff is ≥ Nyquist, when an argument is not a positive finite number, when the order is outside 1…8, or when any sample is non-finite.
- **Why:** Matching scipy makes reference values checkable. The spec's "6–8 Hz" is read as the design cutoff; biomechanics papers sometimes divide the cutoff by 0.802 (2nd order, two passes) so the −3 dB point of the double pass lands on the nominal value — not done here, to keep the function a plain filtfilt.
- **How to reverse:** Callers that want the corrected cutoff pass `cutoffHz / (√2 − 1)^(1/(2·order))`, i.e. `/ 0.802` for order 2 and `/ 0.896` for order 4; behaviour on short input is in the guards at the top of the function.
- **Related flag:** none

### Savitzky–Golay edges use the fitted polynomial of the first/last window; invalid settings fall back
- **Decision:** `savitzkyGolay` matches `scipy.signal.savgol_filter(mode="interp")`. When the settings cannot be applied (even or non-positive window, window ≤ order, negative order/derivative, fewer samples than the window, a non-finite sample, or — for derivatives only — a sample spacing that is not positive and finite) it returns the input for `derivative == 0` and zeros otherwise. `sampleSpacing` is ignored for smoothing. `savitzkyGolayIsApplicable` lets a caller detect the fallback.
- **Why:** The task fixes the fallback; the helper exists because a silent pass-through is otherwise invisible. Zeros for an unavailable derivative mean "no velocity information", which GaitKit must not read as "foot at rest" — it should check applicability for short passes.
- **How to reverse:** Edit the guards in `SignalProcessing+SavitzkyGolay.swift`.
- **Related flag:** none

### centralDifference uses first-order one-sided differences at the ends
- **Decision:** Interior `(x[i+1] − x[i−1])/(2·dt)`; ends `(x[1] − x[0])/dt` and `(x[n−1] − x[n−2])/dt` (numpy.gradient's default). Fewer than 2 samples or an invalid `dt` gives zeros.
- **Why:** Simplest scheme that keeps the count; the ends are outside the central 70 % of the frame that steps are taken from anyway.
- **How to reverse:** Use the second-order one-sided formula `(−3x₀ + 4x₁ − x₂)/(2·dt)` in `SignalProcessing.swift`.
- **Related flag:** none

### Least squares: column-scaled Householder QR with pivoting, rank-deficient means nil
- **Decision:** `Regression.ordinaryLeastSquares` / `weightedLeastSquares` scale each column to unit length, run Householder QR with column pivoting, and return `nil` when a pivot falls below 1e-10 (relative, after scaling), when there are fewer rows than columns, or when shapes/values are invalid. The kernel uses two manually allocated buffers (freed by `defer`) for speed.
- **Why:** Form Drift columns are `[1, speed, grade, t]` with scales from 1e-2 to 1e4; scaling makes the rank decision unit-independent, and QR avoids squaring the condition number. A constant speed column next to the intercept (treadmill) is correctly reported as rank-deficient rather than fitted — the caller must drop the column. The pointer-based kernel made the Huber fit 3× faster in debug builds (9 ms for 1500 × 4), which matters for 500 bootstrap refits.
- **How to reverse:** `LeastSquaresSolver.defaultRankTolerance`; replace the kernel with plain arrays if unsafe pointers are unwanted (tests are implementation-independent).
- **Related flag:** none

### Huber regression uses the regression form of the MAD scale and converges on coefficients
- **Decision:** Scale each iteration `s = median(|rᵢ|)/0.6745` (deviations from ZERO, as R's `MASS::rlm` and statsmodels' `RLM`), not `Stats.mad` (deviations from the median). Start from OLS; stop when the largest coefficient change is ≤ `tolerance · max(1, max|β|)` or after `maxIterations` reweighted solves. `HuberFit.scale` and `.weights` are recomputed at the returned coefficients. A scale of exactly 0 (≥ half the points fitted exactly) ends the iteration as converged; a non-finite scale returns `nil`.
- **Why:** The task says "MAD(residuals)/0.6745"; in robust regression that phrase denotes the zero-centred form, and the contract's defaults (1.345, 50, 1e-8) are statsmodels' defaults. Agreement with statsmodels 0.15.0 is 2.8e-8 on coefficients (it uses 0.67449 instead of 0.6745).
- **How to reverse:** In `huberState` replace the selection median of `|r|` by `Stats.mad(residuals)`; the reference tests then need regenerating.
- **Related flag:** none

### Binary segmentation: SSE cost, strict threshold, and a stricter-than-BIC suggested penalty
- **Decision:** `binarySegmentationMeanShift` splits where the drop in summed squared deviations is largest and strictly greater than `penalty`; each returned index is the FIRST sample of the new segment. `ChangePoint.suggestedMeanShiftPenalty(for:)` returns `3·σ̂²·ln n` with σ̂ from the MAD of first differences.
- **Why:** The spec allows "PELT or binary segmentation"; binary segmentation is the simpler one. Monte Carlo on pure noise (n = 200, minSegment 10) gave ≈ 4 % false change points with the BIC factor 2 and ≈ 0.3–0.5 % with factor 3; reporting a drift onset that is not there is the worse error. Greedy splitting can misplace a change by a few samples when two changes are close (the reference data set shows 75 instead of 70 at high penalties).
- **How to reverse:** Change the factor in `suggestedMeanShiftPenalty`, or pass any penalty explicitly.
- **Related flag:** none

### Hinge onset searches the breakpoint over observed x values only
- **Decision:** `ChangePoint.hingeOnset` tries `τ = x[k]` for every admissible k (at least `minSegment` samples on the flat part and on the ramp, with `minSegment` raised to 2), fits `a` and `b` by least squares in closed form, and keeps the smallest error (earliest on ties). `HingeFit.breakIndex` is the knot sample: samples `0...breakIndex` are on the flat part. `HingeFit` also carries `varianceExplained` and `improvementOverLine` as convenience ratios of the three SSEs; no significance test is built in.
- **Why:** A grid over the samples is exact enough for "the km where drift began" and needs no optimiser. Because τ is chosen by search, an F-test would be optimistic, so the decision is left to the caller with the raw SSEs.
- **How to reverse:** Add a continuous refinement of τ between `x[k]` and `x[k+1]` in `ChangePoint+Hinge.swift`.
- **Related flag:** none

### Angle sign conventions
- **Decision:** `Angles.signedAngle(from:to:)` = `atan2(from × to, from · to)` in (−180, 180]. `Angles.angleFromVertical(segment:gravityDown:forward:)` = `atan2(h, |v|)` in −90…+90, where `h` is the segment's component along the horizontal part of `forward` and `v` its component along gravity: POSITIVE when the segment's far end (head of the vector) is displaced towards `forward`. S3 passes `ankle − knee` (+ = ankle ahead), S6 passes `shoulderMid − hipMid` (+ = forward lean), S10 passes `knee − hip` and negates (knee behind = extension). `Angles.forwardAxis(gravityDown:direction:)` builds the travel axis perpendicular to gravity.
- **Why:** Using the gravity LINE (|v|) lets one function serve segments that point down (shank, thigh) and up (trunk) with the same sign rule; the cost is that a segment past horizontal is reported by its acute angle, which never occurs for S3/S6/S10 at their critical frames.
- **How to reverse:** Replace `abs(vertical)` by `vertical` for a full ±180° reading relative to "down".
- **Related flag:** none

### Display strings are locale-independent English with a real minus sign
- **Decision:** `NumberText.fixed` builds digits by hand (no `NumberFormatter`, `String(format:)` or `MeasurementFormatter`); the decimal separator is always ".", there is no grouping, negatives use U+2212, a value that rounds to zero carries no sign (also in signed deltas: "0 ms"), and a missing number is an en dash "–". Number and unit are separated by an ordinary space (not a no-break space) except `°` and `%`. Pace is rounded to the nearest second ("4:15 /km"); a non-positive speed or a pace of 100 min or slower shows "– /km".
- **Why:** Copy is English-only until the `localization` flag ships, and tests must not depend on the device locale. A plain space keeps the strings easy to compare and to read with VoiceOver; the UI layer can swap in a no-break space if wrapping becomes a problem.
- **How to reverse:** Route `UnitFormat` through Foundation formatters when localization is built.
- **Related flag:** localization

### Decimal places per MetricUnit
- **Decision:** `MetricUnit.displayDecimals`: spm 0, %LL 0, cm 1, degrees 1, ms 0, percent 1, m/s 2, W 0, bpm 0. In imperial display only centimetres are converted (to inches); cadence, angles, ms, % and m/s read the same in both systems, and speed is shown as pace or km/h / mph through dedicated functions.
- **Why:** The last digit shown should be no finer than about a tenth of the metric's smallest real change (MDC priors in spec §4.2). Step length (MDC 4 cm) shares the centimetre unit with bounce (MDC 0.8 cm), so it shows one decimal unless the presenter passes `decimals: 0`.
- **How to reverse:** Edit the switch in `MetricUnit+Display.swift`, or pass `decimals:` per call.
- **Related flag:** none

### The angle-convention setting applies only to joint-bend metrics
- **Decision:** `MetricID.followsAngleConvention` is true for S4, S5 and R2 (left/right) only. `AngleConvention.displayDelta` flips the sign of a change for the included convention and `displayInterval` swaps band ends.
- **Why:** "Included angle (180° = straight)" has a meaning only for an angle between two limb segments. Shank angle, trunk lean, foot strike angle, hip extension and pelvic drop are tilts against gravity or the ground; the elbow metric is a RANGE (unchanged by the convention); the neck observation is left out until its definition is fixed in v1.1.
- **How to reverse:** Edit the switch in `AngleConvention+Conversion.swift`.
- **Related flag:** carriageMetrics

### (Review) Finite input never yields NaN or ±∞ from Core/Math
- **Decision:** Where arithmetic on finite input can overflow, the functions return their documented fallback instead of a non-finite number: `Stats` returns `nil` when a spread does not fit in a Double (and computes mean/quantiles overflow-safely, so location statistics always exist); `ChangePoint.hingeOnset` returns `nil`; `SignalProcessing.savitzkyGolay` and `butterworthLowPassFiltFilt` return their fallback (input, or zeros for a derivative).
- **Why:** The module's stated promise is "callers never receive NaN". Review found `Stats.quantile([-1e308, 1e308], 0) == NaN`, a `HingeFit` with a NaN baseline and `varianceExplained == 1`, and all-NaN Butterworth output. Hiding is more honest than a number that poisons everything downstream.
- **How to reverse:** Remove the `isFinite` guards at the end of each function (`Stats.swift`, `ChangePoint+Hinge.swift`, `SignalProcessing+SavitzkyGolay.swift`, `SignalProcessing+Butterworth.swift`).
- **Related flag:** none

### (Review) Butterworth refuses cutoffs below 1e-6 of the sampling rate
- **Decision:** `butterworthLowPassFiltFilt` returns the input unchanged when `cutoffHz < sampleRateHz · 1e-6` (`SignalProcessing.butterworthMinimumCutoffRatio`).
- **Why:** With poles that close to z = 1 the double-precision sections lose accuracy (error 4e-7 of the signal at a ratio of 1e-6, 2e-4 at 1e-7, measured against an extended-precision run) and produce NaN near 1e-10. The limit is 0.00024 Hz at 240 fps, far below any cutoff a clip can use (spec: 6–8 Hz).
- **How to reverse:** Lower `butterworthMinimumCutoffRatio`; below about 1e-8 a different filter structure would be needed.
- **Related flag:** none

### (Review) Suggested change-point penalty when the robust noise estimate is zero
- **Decision:** `ChangePoint.suggestedMeanShiftPenalty` falls back from the MAD of first differences to their standard deviation when the MAD is exactly 0 (noise-free steps, heavily quantised series), and returns `nil` when both are 0 (constant series, exact straight line).
- **Why:** It used to return 0 for such series. A zero penalty makes binary segmentation accept every split with any gain, so a whole-number cadence trace with occasional one-step blips was cut at each blip. `nil` means "no noise estimate"; callers then report no change point.
- **How to reverse:** Delete the fallback branch and the `penalty > 0` condition in `ChangePoint.swift`.
- **Related flag:** none

### (Review) One-call 1-€ smoothing that carries the frame rate, the unit scale and the mode together
- **Decision:** Added `OneEuroFilter.smooth(_:timestamps:fps:signalUnitsPerLegLength:mode:)` (default `.zeroPhase`). It selects `Parameters.recommended(fps:mode:)` for the SAME mode, scales `beta` by the runner's leg length in the signal's units, and returns the input unchanged when that scale is not a positive finite number.
- **Why:** `recommended(fps:)` defaults to the causal table while `smooth(...parameters:mode:)` defaults to the zero-phase pass, and both tables are in leg lengths. A caller who follows the short names on pixel coordinates gets a smoother that removes 0–10 % of the jitter instead of 30–55 % (measured in `OneEuroRecommendedSmoothingTests`). One call that cannot be mis-paired is safer than three that must agree.
- **How to reverse:** Delete the overload in `OneEuroFilter.swift`; the explicit three-step form is unchanged.
- **Related flag:** none

## TestSupport (synthetic runner)

#### — The synthetic body —

### The synthetic runner's nose is placed to satisfy the spec's scale formula, not anatomy
- **Decision:** While standing, the ankle→nose distance of the synthetic figure is exactly `0.94 × height` (`BodyDimensions.ankleToNoseShareOfHeight`). All other segments use anthropometric ratios of height (thigh 0.245, shank 0.246, ankle height 0.039, foot 0.152, trunk 0.288, upper arm 0.186, forearm 0.146, hip width 0.191, shoulder width 0.259).
- **Why:** Spec §4.1 computes scale as "pixel height = ankle→nose distance + a head offset of 0.06 × height", which only holds if ankle→nose is 0.94 × height. With real proportions (ankle joint ≈ 0.04 H above the floor, nose ≈ 0.92 H) that formula over-estimates metres-per-pixel by about 7 %. Building the synthetic body on the formula makes the pipeline's scale exact on synthetic data, so length metrics can be tested to tight tolerances. The real-world bias of the formula is NOT exercised by any synthetic test and needs validation footage.
- **How to reverse:** Change `noseOffset` in `Packages/TestSupport/Sources/TestSupport/Model/BodyDimensions.swift` to an anatomical value (the standing calibration then yields a scale ≈ 7 % off `truth.metersPerPixel`).
- **Related flag:** none (open question for validation; `lidarScale` / `referenceObjectScale` are the alternative scale sources)

### Leg length means floor→hip; the standing "leg pixels" stop at the ankle
- **Decision:** `RunnerProfile.legLengthCm` (override or 0.53 × height) is the standing hip height: thigh + shank + ankle height. `StandingCalibration.legLengthPixels` is hip→knee + knee→ankle as Core documents it, i.e. about 0.491 × height in pixels, shorter than the leg length by the ankle height.
- **Why:** 0.53 × height is the greater-trochanter height in the anthropometric tables; Core defines the calibration's leg pixels by the two visible segments. A no-calibration scale fallback that divides the profile's leg length by thigh + shank pixels will therefore read about 8 % long on the synthetic runner (and on real people) unless it adds the ankle height.
- **How to reverse:** In `BodyDimensions.init`, make `thigh + shank` equal the full leg length (drop the `- ankleHeight`).
- **Related flag:** none

### Two-dimensional figure: both hips (and both shoulders) coincide in a perpendicular view
- **Decision:** The model is sagittal. Left and right joints differ only by a lateral offset that the camera projection turns into a horizontal shift when the camera is yawed. There is no pelvic rotation, no pelvic drop and no arm crossover.
- **Why:** The task asks for a 2D forward-kinematic model for the side view; the rear-view model is a later pass.
- **How to reverse:** Add the frontal-plane motion in a rear-view generator behind `SyntheticViewGenerating` (see "Rear view" below).
- **Related flag:** `rearView`

#### — Kinematics —

### Initial contact and toe-off are defined by the planted point, so an ankle-only detector sees them shifted
- **Decision:** IC is the instant the landing point (heel for heel-first and flat landings, toe for toe-first) reaches the ground with exactly zero velocity over the ground; TO is the instant the toe is released. During the landing rocker (about 30–70 ms after a heel-first IC) the ANKLE is still moving forward and down while the foot rolls flat, and from heel-off (about 45–65 % of stance) the ankle is already rising.
- **Why:** The task prescribes heel rocker → flat → toe rocker with a planted contact point. This is also how real feet behave. The consequence is honest: with FootPose keypoints the events are sharp; with the ankle fallback IC looks late and TO looks early, which is why the spec caps the [F] metrics at low confidence.
- **How to reverse:** Not reversible without breaking the planted-foot guarantee. To study an idealised case set `footStrikeAngleDegrees = 0` (flat landing: the ankle stops at IC).
- **Related flag:** `footPose`

### Knee flexion velocity at contact is tuned to 300°/s by the duration of the landing rocker
- **Decision:** The landing rocker's duration is solved so that the knee flexes at 300°/s at IC (clamped to 12 ms … 30 % of stance); after that the knee flexes at up to about 550°/s as the hip passes over the planted foot. Toe-off happens at 22° of knee flexion (reduced automatically when the contact length needs a straighter leg, floor 8°), flexing at 120°/s.
- **Why:** A rigid leg planted ahead of a hip moving at running speed must shorten quickly; without the rocker the knee would flex at 900–1200°/s at IC and the leg would have to be longer than itself just before contact. The values are in the range reported for distance runners. S4 is therefore sensitive to IC timing in the synthetic data (about 0.4° per millisecond) — more than in real runners.
- **How to reverse:** `GaitTuning` in `Model/GaitTuning.swift` (internal constants: `kneeFlexionVelocityAtContact`, `toeOffKneeFlexion`, …).
- **Related flag:** none

### Peak stance knee flexion can only be steered by a few degrees
- **Decision:** `peakStanceKneeFlexionDegrees` is met by warping the shape of the pelvis's vertical path (`PelvisPath.warp`, limited to −0.5 … 0.75), which gives roughly 2° below to 3° above what the other targets imply; outside that the nearest reachable value is used and ground truth reports it. The defaults were chosen so that every metric is near the middle of its band: knee at contact 15°, landing 15 %LL, strike angle 16°, peak knee 44°, VO 8 cm, cadence 170 spm, contact time 250 ms, trunk lean 7°.
- **Why:** With rigid segments, hip height at IC is fixed by S4 and S2, and the drop into mid-stance by vertical oscillation; S5 follows. Faking it would break the bone-length or planted-foot guarantees.
- **How to reverse:** Widen `GaitTuning.warpRange`, or add another degree of freedom (for example a hip that is higher than the pelvis centre on the stance side).
- **Related flag:** none

### Contact length is limited by the leg; faster presets land further ahead with shorter contact
- **Decision:** At toe-off the hip–ankle–toe chain may use at most 96.5 % of its straight length. A configuration whose `speed × contact time` cannot be spanned throws `SyntheticRunnerError.infeasibleKinematics`. `typical(speed:)` therefore moves the landing point forward with speed (14 → 20 %LL from 2.5 to 5 m/s), raises knee flexion at contact (15 → 18°), uses contact times slightly below the middle of the spec bands at high speed (215 ms at 4.0, 182 ms at 5.0) and holds the contact length above 5 m/s.
- **Why:** A straighter chain would need an ankle plantarflexed beyond what an ankle does and makes the foot whip at toe-off (the toe then dips into the ground after release).
- **How to reverse:** `GaitTuning.toeOffReachUse` / `minimumToeOffKneeFlexion`.
- **Related flag:** none

### The pelvis path is a warped cosine, lowest exactly at mid-stance
- **Decision:** `height = mean − (VO/2)·cos(p + κ·sin p)`, `p` = step phase measured from mid-stance. Mid-stances of the two feet are exactly one step apart even with asymmetric contact times, so the trough is always at mid-stance; the peak is half a step later, which is mid-flight when contact times are equal (off by a quarter of the asymmetry otherwise). Forward speed is constant (no braking/propulsion ripple).
- **Why:** The task asks for a smooth periodic function at step frequency with these properties and a peak-to-trough equal to the configured oscillation.
- **How to reverse:** Replace `PelvisPath.height(at:)`.
- **Related flag:** none

### No stride-to-stride variability
- **Decision:** The gait is exactly periodic. The only variation between steps of the same foot in a clip is detector noise.
- **Why:** Exact ground truth and exact kinematic guarantees were the priority. On noise-free clips the between-step coefficient of variation is 0, so the confidence term (d) is 1 and bootstrap intervals have zero width; use the `.noisy` preset (or set noise) to exercise those paths.
- **How to reverse:** Add per-stride perturbations of the stance requests in `SagittalRunnerModel` (each stride would need its own stance and swing model).
- **Related flag:** none

### Asymmetry knobs are contact time and landing distance only
- **Decision:** `contactTimeAsymmetryMs` and `footLandingAsymmetryFraction` (left minus right). Knee flexion at contact becomes asymmetric as a consequence of the landing asymmetry; it cannot be set independently.
- **Why:** With one pelvis, each leg has one free parameter at contact: S2 and S4 are tied together by leg geometry.
- **How to reverse:** Give each side its own strike angle or add a frontal-plane hip offset.
- **Related flag:** `symmetryMetrics`

#### — Ground truth —

### Cadence truth counts step intervals, not contacts
- **Decision:** S1 truth = (number of intervals between consecutive contacts) ÷ (time from first to last contact) × 60, pooled over passes. The spec's literal "count(IC) ÷ (t_lastIC − t_firstIC) × 60" divides N contacts by the time of N − 1 steps and overstates cadence by N/(N − 1) (200 instead of 171 spm for 7 contacts).
- **Why:** The honest reading of the formula; it reproduces the configured cadence exactly.
- **How to reverse:** `GroundTruthDefinitions.cadenceSPM`.
- **Related flag:** none

### Truth is the runner's mechanics, independent of the camera
- **Decision:** Every truth value is measured on the continuous model in metres (x forward, y up), so yaw, roll, frame rate, noise, resolution and pass direction do not change it. `metersPerPixel` is the true scale of the runner's plane; with yaw, along-travel pixel distances are additionally foreshortened by cos(yaw). Angle metrics (S2–S6, S9) use the steps of the side facing the camera in each pass and take the median; S7 uses every step, S8 every contact whose toe-off is in view; the duty factor needs the next contact of the same foot in view. S2 and S9 use the heel and big-toe keypoints.
- **Why:** The task: "truth is MEASURED on the continuous noise-free model at the exact event times using the spec §4.2 definitions"; the contract: "angle metrics use near-side steps from all passes".
- **How to reverse:** `Truth/GroundTruthMeasurement.swift` (which steps) and `Truth/GroundTruthDefinitions.swift` (the definitions, one function per metric).
- **Related flag:** none

### Truth indices refer to the delivered track
- **Decision:** `GaitEvent.frameIndex` and `RunPass.first/lastFrameIndex` in `SyntheticGroundTruth` are positions in `SyntheticRun.track.frames` (after frame dropout), nearest in time within the same pass; event `time` is always the exact model time. `cleanTrack` keeps every in-view frame.
- **Why:** Core documents these indices as positions in `PoseTrack.frames`, and the delivered track is the one the pipeline sees.
- **How to reverse:** Index `cleanTrack` instead in `SideViewGenerator.groundTruth`.
- **Related flag:** none

### The heel keypoint is on the sole by default, so the standing foot angle is 0
- **Decision:** Heel, big toe and small toe keypoints lie on the sole line; `heelKeypointLiftMeters` (default 0) raises the heel keypoint above the sole to give a non-zero standing angle for testing that S9 subtracts it.
- **Why:** With the keypoint on the contact point, the heel is exactly stationary from IC, which keeps event truth unambiguous.
- **How to reverse:** Set `heelKeypointLiftMeters` (for example 0.02).
- **Related flag:** `footPose`

#### — Camera and detector —

### Orthographic camera; yaw and roll conventions
- **Decision:** No perspective. `u = centre + ppm·(groundX·cos(yaw) + depth·sin(yaw))`, so positive yaw moves far-side joints towards image-right; roll rotates every point about the image centre (positive turns +x towards +y) and `gravityDown = (−sin roll, cos roll)`. Treadmill default scale: runner = 55 % of frame height; outdoor default: frame 10 m wide; the runner's mid-height is on the horizontal centre line. Running towards image-right shows the runner's right side.
- **Why:** As specified in the task.
- **How to reverse:** `Projection/SideCameraProjection.swift`.
- **Related flag:** none

### Joints outside the picture are not reported; a frame exists while the pelvis centre is in the picture
- **Decision:** Outdoor frames are emitted while the projected pelvis centre (`root`) is inside the image. In those frames any joint that projects outside the image is absent from both tracks. With yaw one hip joint can be just outside at a frame edge, so `hipMid` can be missing in the first or last frame of a pass.
- **Why:** A detector cannot return a point that is not in the image.
- **How to reverse:** Remove the `projection.contains(pixel)` guard in `SideViewGenerator.cleanFrame`.
- **Related flag:** none

### Capture quality terms are placeholders
- **Decision:** `perpendicularity = max(0, 1 − |yaw|/30°)`, `runnerSize = min(1, share of frame height / 0.3)`, `steadiness = 1`, `frameRate` from `CaptureQuality.frameRateTerm`. The capture id is derived from the seed and `capturedAt` is fixed at 2026-01-01 UTC.
- **Why:** CaptureKit's `CaptureQualityScorer` did not exist yet; the values only need to be consistent with the configuration and deterministic.
- **How to reverse:** `SideViewGenerator+Capture.swift`; replace with CaptureKit's scorer once TestSupport tests can compare against it.
- **Related flag:** none

### Detector model
- **Decision:** Near-side and mid-line joints get `nearConfidence` (0.92), far-side joints `farConfidence` (0.65); far leg joints lose up to `occlusionDipDepth` (45 %) while within `occlusionRadiusMeters` (7 cm) of the near leg, far elbow/wrist behind the trunk or near arm. Noise is independent Gaussian per coordinate; dropouts are independent per joint and per frame. Random draws are made only for effects that are switched on, in `JointName.allCases` order.
- **Why:** Enough structure for the "near leg = more confident, less occluded" heuristic of spec §4.6.5 to be testable, and no more.
- **How to reverse:** `Projection/DetectorModel.swift`.
- **Related flag:** none

#### — Feeders, clip files, fixtures —

### A synthetic source emits every frame of the clip; frames with nobody carry an empty pose
- **Decision:** `SyntheticFrameSource` and `SyntheticClipFrameSource` emit frame indices `0 ..< frameCount`; where the track has no frame the payload is a `.syntheticPose` with no joints, for which `SyntheticPoseProvider` returns no person. `SyntheticPoseProvider` strips the six foot joints unless asked not to; `SyntheticFootKeypointProvider` serves them (and nothing for a bystander or an image frame).
- **Why:** A recorded movie delivers every frame, and Vision reports 19 joints; this keeps the simulated path shaped like the real one.
- **How to reverse:** Pass `emitsEmptyFrames: false` / `includesFootJoints: true`.
- **Related flag:** `footPose`

### Clip file format
- **Decision:** `*.formlineclip.json` is a JSON object `{ "formatVersion": 1, "track": PoseTrack, "capture"?: CaptureMetadata, "profile"?: RunnerProfile, "truth"?: SyntheticGroundTruth }` with default `Codable` encoding and sorted keys. A bare `PoseTrack` object is accepted as version 0; a higher version is rejected.
- **Why:** The contract calls a recorded clip "a JSON-encoded PoseTrack"; CaptureKit's simulated recorder cannot depend on TestSupport, so the reader accepts what a Core-only writer would produce while the wrapper leaves room for metadata.
- **How to reverse:** `Feeders/SyntheticClipFile.swift`.
- **Related flag:** none

### Fixtures are generator output rounded to 0.1 px, compared with a one-step tolerance
- **Decision:** `Resources/Fixtures/demo-treadmill-clip.json` (3 s, 120 fps, 367 KB) and `demo-outdoor-clip.json` (out-and-back, 60 fps, 295 KB) are written by `FixtureTests.testWriteFixtures` (only with `FORMLINE_WRITE_FIXTURES=1`). Both carry 19 joints (no FootPose keypoints), 1.5 px noise, capture metadata and ground truth. The regression test requires identical structure, events and truth, and keypoints within 0.1 px / 0.01 confidence. Together they use 662 KB of the 1.2 MB fixture budget.
- **Why:** The motion uses libm trigonometry, whose last bit can differ between Linux and Apple platforms; after rounding to 0.1 px that can flip a digit. The tolerance is one rounding step, far below anything a test of the pipeline could notice.
- **How to reverse:** Shorten the clips or lower their frame rate in `Fixtures/SyntheticFixtures.swift` and regenerate.
- **Related flag:** none

### Sample bands are a copy of the spec's seed bands
- **Decision:** `Samples.referenceBand(for:)` hard-codes the 3.3 m/s seed bands so that `Samples.metricValue` can produce self-consistent status and `distanceOutside` values (§4.1 rule) without depending on MetricsKit.
- **Why:** TestSupport may depend only on Core and FormlineResources, and decoding `bands.json` is MetricsKit's job.
- **How to reverse:** Pass `band:` explicitly, or delete the table once tests build their samples from `BandsCatalog`.
- **Related flag:** none

### Rear view
- **Decision:** `SyntheticRunner.generate()` throws `SyntheticRunnerError.viewNotImplemented` for `.rear`. Views are dispatched through the internal `SyntheticViewGenerating` protocol (`SideViewGenerator` is the only implementation).
- **Why:** The task defers the rear-view model to a later pass.
- **How to reverse:** Add a `RearViewGenerator` and return it from `SyntheticRunner.generator(for:)`.
- **Related flag:** `rearView`

### Not built in this task: `FixtureHealthDataSource`
- **Decision:** Contract B4 lists `TestSupport.FixtureHealthDataSource` (generated workouts with known drift). It was not in this task's scope and does not exist yet.
- **Why:** The task enumerated the frame feeders and pose doubles only.
- **How to reverse:** Add it to `Packages/TestSupport/Sources/TestSupport/` (it needs only Core's `HealthDataSource`, `WorkoutSummary`, `TimedSample`).
- **Related flag:** `treadmillDriftAnalysis`

#### — Review pass (independent verification of the synthetic runner) —

### Ground truth describes only passes the detector delivered
- **Decision:** A pass in which every frame was dropped (`frameDropoutProbability` at or near 1) gets no `RunPass`, no events and no share in `truth.values`. Before, its events were emitted with `frameIndex` 0 although the track held no such frame.
- **Why:** Core documents `GaitEvent.frameIndex` and `RunPass` indices as positions in `PoseTrack.frames`; an index into an empty track is a crash waiting for the first consumer that subscripts with it.
- **How to reverse:** Remove the `guard let firstDelivered …` in `SideViewGenerator.groundTruth`.
- **Related flag:** none

### More configurations are rejected as invalid instead of being generated or mislabelled
- **Decision:** `SyntheticRunnerConfig.validate()` now also rejects: a contact-time asymmetry that leaves a foot under 40 ms of contact (it used to surface as an unrelated "leg's reach" kinematics error, or reach the solver with a negative contact time); `trunkLeanOscillationDegrees` above 30; `armSwingDegrees` or `elbowAngleRangeDegrees` above 180; a scale that makes the runner shorter than 2 px or taller than 100 000 px; and outdoor clips with more than one pass whose `gapSeconds` spans fewer than two frames. `speedMetersPerSecond` of exactly 0.5 is now accepted, as the message always said.
- **Why:** Each of these produced a clip without complaint that no camera could have recorded (a trunk spinning through 500°, a runner collapsed into one pixel, two passes with nothing between them although contract B3 defines passes as "separated by gaps with no detection").
- **How to reverse:** Delete the corresponding `require` lines in `SyntheticRunnerConfig+Derived.swift`.
- **Related flag:** none

### Replaying a clip is bounded, and frame counts never trap
- **Decision:** `SyntheticRunnerConfig.frameCount`, `SyntheticClipFrameSource.totalFrameCount` and the padding done by the frame sources are capped at 600 000 frames (600 s at 1000 fps, the generator's own limit) and return 0 for durations or frame rates that are not positive finite numbers. `SyntheticClipFile.rounded` clamps its decimal counts to 0…12. `Samples.gaitEvent` and `Samples.bandStatus` tolerate NaN/infinite input.
- **Why:** The app links TestSupport for simulated mode, and a "recorded clip" is a JSON file. `Int(Double)` traps on NaN, infinity and out-of-range values, and a file claiming a duration of 1e9 s asked for billions of padding frames.
- **How to reverse:** `FrameStream.maximumFrameCount` / `SyntheticRunnerConfig.maximumFrameCount`.
- **Related flag:** none

### Real-time pacing takes its sleeper as a parameter; the timing test is opt-in
- **Decision:** `FrameStream.make` has an internal `sleep:` parameter (default `Task.sleep`), a pause is capped at 60 s and non-finite timestamp gaps do not pause. Tests pass a recorder, so nothing sleeps. The generation-time test (`testTenSecondsAt240FPSGeneratesInWellUnderASecond`) runs only with `FORMLINE_TIMING_TESTS=1`.
- **Why:** Contract A.8: tests use "no sleeps, no wall-clock". Under load from parallel builds the timing test ran at about 0.3 s per generation against a 1 s limit, which is not a safe margin for CI.
- **How to reverse:** Call the public sources with `.realTime` in the test again; remove the `guard` in the timing test.
- **Related flag:** none

### Committed fixtures are compared byte for byte on Linux only
- **Decision:** `FixtureFileTests.testCommittedFixturesAreExactlyTheGeneratorOutputOnLinux` asserts byte equality between the committed files, their decode→encode round trip and a fresh generation, but only under `#if os(Linux)`; elsewhere it is skipped and the existing one-rounding-step comparison in `FixtureTests` applies.
- **Why:** The fixtures are written on Linux. Byte equality is the strongest proof that the files are reproducible, but libm's last bit and Foundation's number formatting can differ on Apple platforms, and that could not be checked here.
- **How to reverse:** Remove the `#if os(Linux)` once the comparison has been seen to pass on macOS.
- **Related flag:** none

### A landing on an almost straight knee is an impact
- **Decision:** Left as it is and documented on `kneeFlexionAtICDegrees`: with less than about 3° of knee flexion at contact the swing has no room to bring the landing point to rest gradually, so it arrives at roughly 0.3 m/s and stops within the last 0.2–2 ms. Position and velocity are still continuous mathematically.
- **Why:** The leg must already be shortening at contact, so just before contact it was longer; when it is within 0.02 % of its full length there is nowhere longer to come from. Real heel strikes are impacts too. At any video frame rate the two are indistinguishable.
- **How to reverse:** Raise the lower limit of `kneeFlexionAtICDegrees` in `validate()` to about 4°, or lower `GaitTuning.reachLimitShare`.
- **Related flag:** none

### What the independent re-measurement established (no change, recorded for downstream)
- **Decision:** `truth.values` is kept as defined. Re-measured from the pixels of 1000 fps clean clips with code that shares nothing with the generator, every S1–S9/S11 value agrees to the resolution of that method (angles ≤ 0.05°, S2 ≤ 0.02 %LL, S8 ≤ 0.06 ms) for both travel directions, both treadmill orientations and rolled cameras. Three consequences for the kits: (1) S1 by the spec's literal formula is N/(N−1) too high; truth counts step intervals. (2) With heel/toe keypoints the toe passes the default 0.5 LL/s toe-off threshold 3–6 ms after true toe-off; seen through the ANKLE alone the same threshold is passed 60–150 ms early and the ankle keeps sinking for 10–70 ms after contact, so an ankle-only S8 will read roughly 100 ms short unless GaitKit models heel-off. (3) For a forefoot landing the HEEL keeps descending for about 60 ms after contact; contact must be taken from the lower of heel and toe.
- **Why:** These are properties of a planted-foot model (and of real feet), not defects; they decide the tolerances GaitKit and MetricsKit can be held to against this generator.
- **How to reverse:** Not applicable.
- **Related flag:** `footPose`

## DesignSystem

### Palette avoids red / amber / green for status
- **Decision:** Band status uses teal (typical), indigo (watch), plum (outside) and slate (not measured); confidence is a blue-to-slate ramp; verdicts are cobalt / slate / warm grey; the only amber in the palette is the caution banner. Values live in `ColorToken+Palette.swift` as sRGB hex, one light and one dark value per token.
- **Why:** The brief asks for "a calm, trustworthy, sporty look — not a traffic-light dashboard", and the spec bans any implied health judgement. A test (`testBandStatusColoursAvoidTrafficLightHues`) keeps the three band hues out of the red, amber and green ranges.
- **How to reverse:** Change the hex pairs in `ColorToken+Palette.swift`; `ContrastTests` tells you immediately if a new value breaks AA. Relax or delete the hue test if brand colours require it.
- **Related flag:** none

### 4.5:1 for all text, 3:1 for non-text, on both surfaces
- **Decision:** Every text pairing must reach 4.5:1 regardless of size (no "large text" 3:1 allowance); icons, outlines and gauge parts must reach 3:1. Anything drawn "on the surface" is tested on both `surface` and `surfaceRaised`, in light and dark. The declared list is `ColorPairing.all`; a test also requires every token to appear in it.
- **Why:** WCAG 2.2 AA is a hard requirement, and with Dynamic Type the size of a given label is not known, so the stricter threshold is the honest one.
- **How to reverse:** Add a `largeText` case to `ColorPairing.Usage` with a 3.0 minimum and move specific pairings to it.
- **Related flag:** none

### Tokens are opaque colours and are themselves SwiftUI shape styles
- **Decision:** `ColorToken` conforms to `ShapeStyle` and resolves to its light or dark value from `EnvironmentValues.colorScheme`; `Color(token:)` uses SwiftUI's `Color.init(_:)` for custom shape styles (iOS 17+). There is no asset catalogue and no UIKit/AppKit dynamic colour. No token has alpha.
- **Why:** One table of values feeds both the contrast tests (Linux) and the UI, so they cannot drift apart; the same code works on iOS, watchOS and the macOS test host; opaque colours make a contrast ratio well defined.
- **How to reverse:** Replace the body of `ColorToken+ShapeStyle.swift` with asset-catalogue lookups (`Color("name", bundle: .module)`), keeping the token names.
- **Related flag:** none

### No separate Increase Contrast palette
- **Decision:** There is one light and one dark palette. `colorSchemeContrast == .increased` does not select different values.
- **Why:** The spec requires WCAG 2.2 AA, which both palettes meet with margin (lowest declared pairing is the `border` outline at about 3.7:1; lowest text pairing about 5.3:1). A third and fourth palette would double the surface to verify for MVP.
- **How to reverse:** Add `lightHighContrast` / `darkHighContrast` to `PaletteVariant`, extend the palette table, and pick the variant in `ColorToken.resolve(in:)` from `environment.colorSchemeContrast`.
- **Related flag:** none

### Card outlines use the 3:1 `border` token
- **Decision:** Cards, chips, banners, secondary buttons and gauge tracks are all outlined with a colour that reaches 3:1 against both surfaces, rather than a faint decorative hairline.
- **Why:** It removes any argument about which outlines are "decorative" under SC 1.4.11, and the two surface colours are too close to separate a card on their own.
- **How to reverse:** Add a `divider` token and use it in `Card`; declare it in `ColorPairing.all` under a new usage with no minimum.
- **Related flag:** none

### Status wording, and a personal-band variant
- **Decision:** `StatusStyle` labels are the product phrases given in the task ("Typical for your pace", "Worth watching", "Outside the usual range", "Not measured"; "High/Medium/Low confidence", "Not reported"; "Real change", "Within noise", "Not comparable"). Evidence grades read "Grade A/B/C evidence". When the runner's personal band is primary (`BandSource.personal`) the chip says "Typical for you" / "Outside your usual range" instead. Each style also has a one-word `shortLabel` and a fuller `accessibilityLabel`.
- **Why:** Saying "typical for your pace" about a band built from the runner's own sessions would be inaccurate (honesty rule). MetricsKit's `MetricCopy.label(for:)` may define the same phrases; the design system needs them to draw chips without depending on MetricsKit.
- **How to reverse:** Edit `StatusStyle+Core.swift`; drop the `source:` parameter to remove the variant. If MetricsKit should own the wording, give the chips a `label:` parameter and pass `MetricCopy` strings from the app.
- **Related flag:** none

### SF Symbols chosen for each status
- **Decision:** Band: checkmark.circle.fill / eye.fill / flag.fill / minus.circle. Confidence: circle.fill / circle.bottomhalf.filled / circle.dotted / circle.slash. Verdict: arrow.up.arrow.down / plusminus / nosign. Evidence: a/b/c.circle.fill. Banners: info.circle.fill / exclamationmark.triangle.fill. All names are constants in `IconName`.
- **Why:** Shapes differ within each family, so the symbol alone separates the cases; none is an alarm glyph for an ordinary result. All 41 names were checked against Apple's SF Symbols availability list (newest is `shoe.fill`, SF Symbols 5, iOS 17 / watchOS 10 / macOS 14).
- **How to reverse:** Change the constants in `IconName.swift`. The distinctness tests in `StatusStyleTests` must still pass.
- **Related flag:** none

### Spoken units live in the design system; number text comes from Core
- **Decision:** `UnitText` pairs Core's `MetricID.unitSymbol` with a spoken form ("steps per minute", "percent of leg length", "centimetres"…), British spelling to match the contract copy. `DisplayNumber` turns a number into what is shown and what VoiceOver says ("−2" / "minus 2", "162–180" / "162 to 180"); its digits and rounding are Core's `NumberText.fixed`, its minus sign and its missing-value placeholder are Core's constants (`NumberText.minusSign`, `NumberText.placeholder`, an en dash). Components take numbers that are already in display units.
- **Why:** VoiceOver cannot be trusted to read "spm" or "% leg length". Unit and angle-convention conversion belongs to MetricsKit's presenter, which the design system may not import. The type was first written as a second public `NumberText` at the same time as Core's; that name was ambiguous in any file importing both modules, and two rounding implementations could drift, so the review renamed it and made it delegate to Core. `PublicNameTests` now fails if a public DesignSystem type ever shares a name with a public Core type.
- **How to reverse:** Move the spoken names into Core next to `unitSymbol` (see coreRequests) and replace `DisplayNumber` with `FormatStyle`-based formatting when localisation lands.
- **Related flag:** localization

### An uncertainty is never shown as "±0"
- **Decision:** `IntervalTextModel` adds up to two decimal places when a non-zero half-width would otherwise round to zero ("±0.3 spm", not "±0 spm"). An interval with no width at all, one that would still be written "±0" after those two decimals, or one with a bound that is not a finite number is not displayable (`IntervalTextModel.isDisplayable`): `IntervalText` draws nothing and `MetricRow` drops it from the row and from the VoiceOver value.
- **Why:** Showing zero uncertainty for a measured value would overstate precision (honesty rule: hide rather than guess). A bootstrap over identical, frame-quantised steps can legitimately return a zero-width interval.
- **How to reverse:** Remove the `digitsAvoidingZero` call in `IntervalTextModel`, and the `isDisplayable` checks in `IntervalText` and `MetricRowModel.displayedInterval`.
- **Related flag:** none

### MetricRow enforces the display honesty rules
- **Decision:** `MetricRowModel` shows a dash and "Not reported" whenever the tier is `notReported` or there is no value, even if a number is passed; it shows a status chip only at medium confidence or better and never for `notMeasured`.
- **Why:** Spec §4.1 ("low-confidence values never get a status chip") and contract B3. Putting the rule in the component means a screen cannot break it by accident.
- **How to reverse:** Relax `displayedStatus` / `isReported` in `MetricRowModel.swift`.
- **Related flag:** none

### BandGauge geometry and colours
- **Decision:** The bar spans everything drawn (both bands and the value) plus 15 % on each side, so the marker is always on the bar. The band segment is always drawn in `bandTypical`, whatever the status; the value is a taller ink-coloured marker with a light halo; the secondary band is a bracket under the bar. The bar always runs low-to-high from left to right. Captions name the bands "Typical band" / "Your usual band" / "Runners at your pace".
- **Why:** The gauge shows where the band is; the status chip says what that means. Parts are told apart by shape and by captions, not hue. A numeric axis that flips in right-to-left layouts would be misread.
- **How to reverse:** Change `BandGaugeModel.domainPadding`, the `visibleName`/`spokenName` tables, or the drawing in `BandGauge.swift`; remove the `.environment(\.layoutDirection, .leftToRight)` to let the bar mirror.
- **Related flag:** none

### No gauge for a low-confidence value
- **Decision:** `BandGaugeModel.init?(_ metricValue:)` returns `nil` for a reported value below medium confidence (as well as for a metric with no band). A value that is not reported gives a gauge with the band and no marker. The explicit initialiser is unrestricted.
- **Why:** Spec §4.1 withholds the status chip from low-confidence values; a marker drawn outside a band is the same judgement in picture form (honesty rule: hide rather than guess).
- **How to reverse:** Delete the confidence guard in `BandGaugeModel.init?(_:fractionDigits:)`.
- **Related flag:** none

### Stage names and banner copy are defined here
- **Decision:** `StageProgressModel.title(for:)` names the seven `AnalysisStage` cases in plain words ("Reading the video" … "Saving"). `BannerCopy.pain` holds the pain banner text from contract C2, shown as a `.caution` banner whose spoken prefix is "Important".
- **Why:** The progress view and the banner need copy to be previewable and lintable; no other package was assigned these strings.
- **How to reverse:** Give `StageProgressView` a `titles:` parameter, or move the strings to the app and delete the constants.
- **Related flag:** none

### Typography is roles over Dynamic Type styles only
- **Decision:** `TextRole` maps to one of the eleven Dynamic Type text styles plus a weight; display, title and metric value use the rounded design, metric values use monospaced digits. `caption2` is never used. Nothing sets `lineLimit`, `minimumScaleFactor` or `dynamicTypeSize` outside previews; rows restack with `AdaptiveStack` (AnyLayout, at accessibility sizes) or `FittingStack` (ViewThatFits, when they do not fit).
- **Why:** "Dynamic Type up to AX5" with reflow is a hard requirement. Source-scan tests enforce the bans on Linux because the SwiftUI layer is not compiled there.
- **How to reverse:** Edit `TextRole.swift`; relax the rules in `SwiftUISourceRulesTests` if a specific component needs a cap.
- **Related flag:** none

### Disabled buttons are dimmed, pressed buttons change colour
- **Decision:** Disabled buttons are drawn at 50 % opacity. The pressed state swaps to `accentPressed` / `accentSubtle`, with no scale or movement.
- **Why:** Inactive controls are exempt from the contrast minimum (SC 1.4.3) and still need to look inactive; a colour-only press state needs nothing from Reduce Motion and both pressed pairings are in the tested list.
- **How to reverse:** Add disabled tokens and pairings, or a motion-safe scale effect, in `ButtonStyles.swift`.
- **Related flag:** none

### Previews are compiled only in debug builds and can be switched off
- **Decision:** Every component's `#Preview`s are wrapped in `#if DEBUG && !FORMLINE_NO_PREVIEWS`.
- **Why:** `#Preview` needs Xcode's `PreviewsMacros` compiler plugin. There are reports of command-line builds failing with "external macro implementation type 'PreviewsMacros.SwiftUIView' could not be found" when that plugin is not on the toolchain's path; the flag lets a CI job build the package anyway (`swift build -Xswiftc -DFORMLINE_NO_PREVIEWS`).
- **How to reverse:** Remove the conditions (or only the `FORMLINE_NO_PREVIEWS` half) around the previews.
- **Related flag:** none

### Some requirements are enforced by reading the package's own source
- **Decision:** `CopySafetyTests` and `SwiftUISourceRulesTests` read `Sources/DesignSystem/**/*.swift` (located through `#filePath`) and lint the text: copy rules on every string literal, no fixed font sizes, no non-token colours, animations only through the Reduce Motion helper, whole-file `#if canImport(SwiftUI)`, a `#Preview` and accessibility modifiers in every component file, 44 pt minimums in the button styles. They throw `XCTSkip` if the sources are not on the test machine's disk.
- **Why:** Linux cannot compile SwiftUI, so this is the only way to hold the SwiftUI layer to these rules before the macOS job runs. SwiftUI-gated tests only construct views, as instructed.
- **How to reverse:** Delete the two test files (and `SourceFiles.swift`) once the same rules are covered by UI or snapshot tests on macOS.
- **Related flag:** none

### A gauge built from a MetricValue uses Core's precision for the unit
- **Decision:** `BandGaugeModel.init?(_ metricValue:fractionDigits:)` defaults `fractionDigits` to Core's `MetricUnit.displayDecimals` (0 for spm, ms and %LL; 1 for cm, degrees and percent; 2 for m/s). Band limits that are whole numbers at that precision are written without decimals ("Typical band 6–10 cm", "3 to 12"); limits that are not (a personal band) keep the value's precision ("7.3–9.1 cm").
- **Why:** With the earlier default of 0 the gauge showed "8 cm" beside a row showing "8.4 cm" for a metric whose smallest real change is 0.8 cm. Core now owns the precision table, so the gauge follows it. Trimming whole limits keeps captions and speech short ("three to twelve", not "three point zero to twelve point zero").
- **How to reverse:** Pass `fractionDigits:` explicitly, or change `limitDigits(for:)` in `BandGaugeModel.swift` to return `fractionDigits`.
- **Related flag:** none

### Units that attach to the number are drawn closed up in a row
- **Decision:** `MetricRow` leaves no gap between the value and a unit that starts with "°" or "%" ("8°", "18% leg length") and the normal small gap before any other unit ("172 spm"), using `MetricRowModel.attachesUnitToValue`.
- **Why:** It matches Core's `UnitFormat` and the gauge captions, which write these units against the number.
- **How to reverse:** Use a constant `Spacing.xs` for the value/unit stack in `MetricRow.swift`.
- **Related flag:** none

## PoseKit

#### — Picking and following the runner —

### The runner is the person whose legs move; size only decides among those
- **Decision:** `RunnerTracker` ranks people by movement first and size second. A person's legs "move" when the ankle's position relative to the same-side hip spreads (standard deviation over both image axes) by at least 0.07 body heights (`minimumLimbSpread`); a person watched for 0.4 s (`stillnessEvidenceSeconds`) without that is "still". Whole clips (`RunnerTracker.runnerFrames`, used by `PoseTrackBuilder`): if anyone moved, only movers are considered; the main pass is the person who was largest for longest (mean joint-box height × time in view); every other stretch that does not overlap it in time, is within a height ratio of 0.6 (`minimumPassHeightRatio`) and lasts ≥ 0.2 s is a further pass. If nobody moved, the largest-for-longest person is returned anyway.
- **Why:** The task asks to "prefer the largest person … do not jump to a bystander" and to survive "a bystander larger but static". Size alone would pick a spectator standing near the camera in any outdoor clip. Leg movement works on a treadmill too (the hips are still, the ankles are not). Measured on the synthetic runner: spread 0.145–0.19 at 2.5–5 m/s and 30–240 fps, reached within 0.2 s; a standing person with 4 px of jitter at 300 px tall reads under 0.045. Deciding with hindsight (after the whole clip) means the track never contains a bystander's frames from before the runner arrived.
- **How to reverse:** `RunnerTracker.Configuration.prefersMovingPerson = false` gives pure "largest person" behaviour; thresholds are fields of the same struct (`Packages/PoseKit/Sources/PoseKit/Tracking/RunnerTracker+Configuration.swift`); the rule itself is `RunnerSelection.runnerTrackletIDs`.
- **Related flag:** none

### Two moving people of similar size cannot be told apart
- **Decision:** No appearance model. When two people both move and are of similar size (another runner, a close passer-by), whole clips take the one who was largest for longest and never mix the two; live tracking stays with whoever it followed first unless the other is clearly larger (the followed person under 0.6 of their height). A similar-sized stranger who walks through while the runner is out of frame is kept as an extra "pass".
- **Why:** Simplest honest behaviour for the MVP; GaitKit/AnalysisKit can still refuse a clip whose passes disagree. Re-identification by clothing colour would need image access the tracker deliberately does not have.
- **How to reverse:** Add an appearance or stride-frequency feature to `Tracklet` and use it in `RunnerSelection.outranks` / the pass filter.
- **Related flag:** none

### Who counts as a person, and what "same person" means between frames
- **Decision:** A detection is a person only with ≥ 6 of Vision's 19 body joints at confidence ≥ 0.3. It continues an existing person when it is the nearest detection to that person's predicted position (last box centre + velocity smoothed over 0.25 s), within 0.5 body heights + 6 body heights per second since last seen, and its height is within a factor 2 (`minimumHeightRatio` 0.5). Holes ≤ 0.5 s (`maximumGapSeconds`) are bridged; after a longer hole the next detection is a new person (a new pass). Detections are processed in a canonical order (tallest, then leftmost), so results never depend on the order the detector lists people in.
- **Why:** 0.3 is the spec's critical keypoint confidence (§4.6.4); six joints is the least that gives a usable box. The radius covers sprinting (≈ 5.7 body heights/s) even before a velocity is known. 0.5 s bridges dropped detections and a moment behind a post without merging two outdoor passes (the synthetic default gap is 1.5 s).
- **How to reverse:** Fields of `RunnerTracker.Configuration`; association lives in `TrackletAssociator`.
- **Related flag:** none

### Live tracking is provisional and has a separate setting for the standing calibration
- **Decision:** `RunnerTracker.update(people:timestamp:)` (for capture gates) follows the largest person until someone's legs are seen moving; a followed person is given up only for a moving person, and only if the followed one is known to be still or clearly smaller. Once a moving person has been followed, people known to be standing still are never picked up (after the runner leaves the answer is `nil`, not the bystander). Its movement estimate forgets with a 1 s time constant. `Configuration.standingCalibration` switches the movement preference off, for the step where the runner is supposed to stand still.
- **Why:** Live code cannot use hindsight, so it must answer something before anyone has moved; and during calibration "the one who moves" would be exactly the wrong person. Analysis never uses the live path.
- **How to reverse:** `RunnerTracker.update` in `Tracking/RunnerTracker.swift`; `recentMovementSeconds` for the memory.
- **Related flag:** none

#### — Building the track —

### Foot keypoints are requested for every candidate person, not only the runner
- **Decision:** When heel/toe keypoints are in use, `PoseTrackBuilder` asks the foot provider for each detection that counts as a person in each frame, and keeps the answers with that person until the runner is chosen at the end of the clip.
- **Why:** The runner is only known once the whole clip has been seen, and frames (pixel buffers) cannot be kept until then. With one person in view this costs nothing extra; with bystanders it multiplies FootPose inference. The MVP ships no model, so the cost is theoretical today.
- **How to reverse:** Decide the runner online (`RunnerTracker.update`) inside `PoseTrackBuilder.buildTrack` and call the foot provider for that person only — at the price of bystander frames leaking into the start of some tracks.
- **Related flag:** `footPose`

### `hasFootKeypoints` describes what is in the track; heel/toe joints only ever come from the foot provider
- **Decision:** Foot keypoints are merged only when flag `footPose` is on AND `footProvider.isAvailable`. `PoseTrack.hasFootKeypoints` is then true only if at least one heel/toe joint actually arrived. Heel/toe joints returned by the body pose provider are dropped, as are non-foot joints and non-finite values returned by the foot provider. `PoseTrackBuilder.poseModelIdentifier` is "<body>" or "<body>+<foot>" on the same condition (for `AnalysisVersion.poseModel`).
- **Why:** Spec §4.1 ties the [F] metrics to FootPose availability; Core documents the field as "true when heel/toe keypoints … are present". A flag that is on with a model that found nothing must not unlock full-confidence [F] metrics.
- **How to reverse:** `PoseTrackBuilder.buildTrack` (the `hasFeet` line and `bodyJoints(of:)`).
- **Related flag:** `footPose`

### A build either succeeds completely or throws
- **Decision:** `buildTrack` rethrows errors from the frame source, the pose provider AND the foot provider unchanged, throws `CancellationError` when the task is cancelled (checked on entry, before every frame and after the stream ends), and never returns a partial track. Frames whose timestamp is not later than the previous frame's (or not finite) are skipped without being sent to the detector. Frames in which the runner was not found are omitted.
- **Why:** A truncated track would be analysed as if it were the clip — a silent guess. `AsyncThrowingStream` simply ends when its consumer is cancelled, hence the extra check after the loop. Ascending timestamps are an invariant of `PoseTrack` that GaitKit and the 1-€ filter rely on. Failing the whole build on a foot-model error is the simplest rule; the MVP provider never throws.
- **How to reverse:** Catch foot-provider errors per frame in `buildTrack` and fall back to no foot keypoints for that frame.
- **Related flag:** none

### Progress is frames read ÷ frames expected; `PoseTrack.source` is inferred from the payloads
- **Decision:** Progress starts at 0, ends at exactly 1, never decreases, is held at 0.99 until the clip has really ended and is reported at most every 0.01 (`Configuration.progressStep`). The expected frame count is `durationSeconds × nominalFPS` from `describe()`; a source without a duration (live) reports only 0 and 1. `source` is `.vision` if any frame carried an image, otherwise `.synthetic`, unless `Configuration.source` says otherwise (the app passes `.fixture` when replaying a clip file). `nominalFPS` and `imageSize` are taken from `describe()`.
- **Why:** The builder cannot know a live source's length, and inventing a fraction would be a guess. `PoseSource` has no "unknown" case.
- **How to reverse:** `ProgressReporter` in `Builder/ProgressReporter.swift`; the last lines of `buildTrack`.
- **Related flag:** none

#### — Smoothing —

### The smoother is Core's zero-phase 1-€ tuning, scaled by the leg length of each pass
- **Decision:** `PoseSmoother.smooth` filters x and y of every joint with `OneEuroFilter.smooth(_:timestamps:fps:signalUnitsPerLegLength:mode: .zeroPhase)` — i.e. `Parameters.recommended(fps:mode: .zeroPhase)` scaled by the leg length in pixels (median hip→knee + knee→ankle over joints at ≥ 0.3 confidence), measured per pass. Every joint present is filtered whatever its confidence; confidences, joint sets, indices and timestamps are untouched. A pass with no measurable leg is returned unsmoothed.
- **Why:** Contract B6 prescribes the zero-phase mode and the leg-length scaling for offline analysis (the task text's `recommended(fps:)` defaults to the causal table, which is for live use). Measuring the scale per pass — not per track, as B6's wording suggests — is what makes "never bleeds across passes" exact: a pass comes out bit-for-bit as if it were alone, and it is also right when two passes are at different distances. Measured on the synthetic runner with 3 px jitter: error left ≈ 0.85 / 0.66 / 0.50 / 0.38 of the jitter at 30 / 60 / 120 / 240 fps, mean position moved < 0.03 px, lag < 0.2 ms; noise-free motion changes by < 0.2 % of leg length.
- **How to reverse:** `PoseSmoother.apply` (mode) and `smooth` (pass loop) in `Smoothing/PoseSmoother.swift`; use `PoseQuality.legLengthPixels(in: track.frames)` for a track-wide scale.
- **Related flag:** none

### A gap is a hole longer than max(0.1 s, 3.5 frame intervals)
- **Decision:** `PoseSmoother` starts a new pass (filters restart, leg length re-measured) wherever consecutive frames are further apart than `max(0.1 s, 3.5 / fps)`; the same threshold restarts a single joint that was missing for longer. `PoseSmoother.passRanges(in:)` exposes the split.
- **Why:** One or two dropped frames must not break a pass at any frame rate (at 30 fps two dropped frames are a 0.1 s hole), while nobody can leave and re-enter the picture within 0.1 s. This is deliberately smaller than the tracker's 0.5 s bridging: restarting a filter a little too often costs almost nothing, whereas filtering across a real hole drags the two ends together. GaitKit defines its own passes; the two need not agree.
- **How to reverse:** `PoseSmoother.Configuration.gapSeconds`.
- **Related flag:** none

#### — Pose quality —

### "Runner height in pixels" is the joint span along gravity, not full stature
- **Decision:** `PoseQuality.runnerHeightPixels` is the extent along `gravityDown` between the highest and lowest of Vision's 19 body joints at ≥ 0.3 confidence, and is `nil` unless at least one head/neck joint and one ankle are among them. `shareOfFrameHeight` divides by the frame's own extent along gravity (`|g.x|·width + |g.y|·height`, the frame height for a level phone). FootPose joints never count. `meanConfidence` counts a missing joint as 0.
- **Why:** The top of the head and the soles are not keypoints, so a stature estimate would need an anthropometric guess; the plain span is what was measured (≈ 0.88–0.94 of stature while running on the synthetic runner, ≥ 0.92 standing). Callers that gate on size should set thresholds for this definition. Using gravity follows the contract ("vertical always means along gravity"); excluding foot joints keeps the number independent of whether the FootPose model was available.
- **How to reverse:** Divide by 0.94 (spec §4.1's ankle→nose share) inside `runnerHeightPixels` for a stature estimate; relax the head/ankle requirement there.
- **Related flag:** none

#### — iOS adapters (compiled only on macOS CI) —

### Vision is told the buffer's orientation; a buffer on its side is assumed to be `.right`
- **Decision:** `VisionPoseProvider` and `CoreMLFootKeypointProvider` pass an orientation to `VNImageRequestHandler` and convert Vision's normalised bottom-left points to pixels of `VideoFrame.size` with `x·width`, `(1 − y)·height` — i.e. they assume Vision's results are relative to the upright (oriented) image. The orientation is `.up` when the pixel buffer has the frame's shape and `rotatedBufferOrientation` (default `.right`: the back camera's sensor layout while the phone is in portrait) when the shapes are swapped. A frame source that delivers the other quarter turn, or upside-down or mirrored buffers, must construct the providers with the matching setting or deliver upright buffers.
- **Why:** `VideoFrame` carries an upright size but no orientation, and a `CVPixelBuffer` has none of its own. Apple's documentation says Vision "assumes that images are oriented upright, so pass your image with orientation in mind". Best case CaptureKit delivers upright buffers and this is a no-op.
- **How to reverse:** `PoseBufferOrientation.resolve` (pure, unit-tested) and the `rotatedBufferOrientation` initialiser argument; if a device test shows Vision reporting in buffer space instead, rotate in `VisionGeometry.pixel`.
- **Related flag:** none

### Vision joints under 0.1 confidence are treated as not found; left/right are the subject's
- **Decision:** A recognised point becomes a `Keypoint` only with confidence > 0 and ≥ 0.1 (`VisionGeometry.defaultMinimumJointConfidence`, an initialiser argument of `VisionPoseProvider`). Vision's `leftX`/`rightX` joints map to Core's joints of the same name. Every observation is returned; points slightly outside the picture are not clamped. One `VNDetectHumanBodyPoseRequest` is created per frame and performed synchronously on the calling task.
- **Why:** Apple: "Ignore any recognized points with a confidence value of 0, because they're invalid" — barely-positive points are no better and would drag medians and the smoother. WWDC20 session 10653 states the joints are named from the subject's point of view ("the subject's right arm, not the one on the right side of the image"), which is Core's convention. A fresh request per frame avoids sharing a non-Sendable object between tasks.
- **How to reverse:** `VisionPoseProvider(minimumJointConfidence:)`; the joint table is `visionJointName(for:)`.
- **Related flag:** none

### The FootPose model interface (version 1) is defined here, since no model exists yet
- **Decision:** `FootPoseModelInterface` documents and enforces what a FootPose model must look like: a compiled `FootPose.mlmodelc` in the app bundle; exactly one input, an image named `image` of any fixed size; an output named `keypoints`, a multi-array of shape [3, 3] (leading 1s allowed) with rows heel, big toe, small toe and columns x, y, confidence, where x/y are normalised to the crop with a top-left origin. The model runs once per foot on an upright, unmirrored square crop centred on the ankle, 2 shank lengths on a side (`FootPoseCrop`), moved back inside the picture at the edges; it is never told which foot it sees. The identifier is `footpose-<model version string>` (`footpose-1` without one). A file that is missing, fails to load or does not match makes `CoreMLFootKeypointProvider.isAvailable` false. Cropping/rotation/scaling is done by Vision (`VNCoreMLRequest` with `regionOfInterest` and `.scaleFill`); predictions are serialised with a lock.
- **Why:** The spec says only "a custom Core ML model, FootPose, adds 6 keypoints … the real model is dropped in later". A per-foot crop gives the model far more pixels per foot than one crop of both legs and lets it be trained on single feet; a fixed, strict interface means an unexpected model is ignored (ankle fallback, capped confidence) instead of trusted. Core ML's documentation asks for a model instance to be used from one thread at a time.
- **How to reverse:** Change `FootPoseModelInterface` / `FootPoseCrop` (pure, unit-tested) to the delivered model's interface and bump `FootPoseModelInterface.version`; `CoreMLFootKeypointProvider` only translates.
- **Related flag:** `footPose`

## Store

### Media files are protected and kept out of device backups
- **Decision:** On iOS, `MediaStore` creates its folders with data-protection class `completeUnlessOpen`, applies the same class to every file it writes or imports, and flags the media root `isExcludedFromBackup`. Both are settings of `MediaStoreConfiguration` (defaults: `.completeUnlessOpen`, `true`). Preparing a folder fails if the attributes cannot be applied (nothing is stored where the default could not be set); re-applying the class to a file that was just moved in is best effort and only logged.
- **Why:** The spec says videos never leave the phone by default, and a device backup may be stored in iCloud. `completeUnlessOpen` is the strongest class that still lets an analysis that is already reading a clip finish after the screen locks and lets the pose-track sidecar be created while locked. Consequences: after restoring a device from backup, sessions come back without their video, pose track and thumbnail (the UI must treat a missing media file as normal), and a clip cannot be OPENED while the device is locked, so background work must open it before the lock and must tolerate a thumbnail that could not be made.
- **How to reverse:** Pass `MediaStoreConfiguration(protection: .completeUntilFirstUserAuthentication, excludesFromBackup: false)` at the composition root.
- **Related flag:** none (interacts with `continuedBackgroundProcessing`)

### Health and pain stores are kept out of device backups; the main store is backed up
- **Decision:** `StoreFileLayout` puts each SwiftData store in its own folder (`Main/`, `Health/`, `Pain/`) and, on iOS, flags the `Health` and `Pain` folders (and `Media`) `isExcludedFromBackup`. The main store (session results, shoes, profile, preferences, drill progress) stays in backups. The rule is data (`StorageLocation.isExcludedFromBackup`) and tested on Linux; the flag itself is only set under `#if os(iOS)`.
- **Why:** Guideline 5.1.3(ii) forbids storing personal health information in iCloud, the spec calls HealthKit-derived data "re-derived per device" and the pain journal "device-only", and an iCloud backup is storage in iCloud. Keeping the main store in backups preserves the runner's history across a restore. Consequence: the pain journal and workout shoe tags do not survive a device restore.
- **How to reverse:** Change `StorageLocation.isExcludedFromBackup`.
- **Related flag:** `painJournal` (for the pain store)

### No explicit data-protection class on the SwiftData stores
- **Decision:** The three SwiftData stores keep the system default protection (`completeUntilFirstUserAuthentication`). Only media files get a stricter class.
- **Why:** `ModelConfiguration` has no protection option, and setting a class on SQLite files (with their `-wal`/`-shm` side files) from outside could not be verified here; a wrong guess fails at run time, not at compile time. A stricter class would also make opening a store fail whenever the app is started while the device is locked.
- **How to reverse:** Set `.protectionKey` on the `Health` and `Pain` folders in `StoreFileLayout.prepare()` after verifying on a device that Core Data's store files inherit it, and create those two containers lazily.
- **Related flag:** none

### SwiftData files are gated with `canImport(SwiftData)`, not `os(iOS)`
- **Decision:** Every file under `Sources/Store/SwiftData` is wrapped in `#if canImport(SwiftData)`; the SwiftData tests use the same gate. The repositories are internal `@ModelActor` actors, reachable only through `FormlineModelContainers.makeRepositories(flags:)`.
- **Why:** The Store task asked for this gate; it lets the round-trip tests run on a macOS host with `swift test` as well as on the iOS Simulator. Keeping the actors internal means the macro-generated members never have to be public and each actor can only be bound to the container that holds its entities.
- **How to reverse:** Replace the gate with `#if os(iOS)` in those files and in the two SwiftData test files (the source-scan test checks the first line of each file).
- **Related flag:** none

### Three stores, three schemas, never CloudKit
- **Decision:** `FormlineModelContainers` builds three `ModelContainer`s (main, health, pain), each from its own entity list (`StoreSchema`) and its own `ModelConfiguration`, all with `cloudKitDatabase: .none`. In-memory configurations also pass `groupContainer: .none`. Entities are plain rows: a unique key, the few columns needed to sort or filter, and a JSON payload of the Core value. No `VersionedSchema`/migration plan yet.
- **Why:** Personal health information is not just unsynced, it sits in different files from everything else, so the main store could later be given to a sync engine without the health or pain data being anywhere near it. JSON payloads keep the SwiftData layer thin and make most Core type changes a Codable matter, not a schema migration.
- **How to reverse:** Edit `StoreSchema`/`FormlineModelContainers`. To add versioning, wrap the current entity lists in a first `VersionedSchema` that matches them exactly.
- **Related flag:** `iCloudSessionSync` (off; nothing in Store reads it)

### Where each record kind lives
- **Decision:** `RepositoryKind.holder(of:)` is the single, exhaustive mapping: `session` → sessions; `sessionVideo`, `poseTrack` → `MediaStore` (files); `shoe` → shoes; `runnerProfile`, `preferences` → profile; `drillProgress` → drill progress; `driftReport`, `watchMetricCache`, `workoutShoeTag` → health cache; `painEntry`, `painPattern` → pain journal. Thumbnails have no record kind and follow `sessionVideo`. Onboarding state and the first-result latch are counted as `preferences`.
- **Why:** The task requires every `RecordKind` to be held by exactly one repository and PHI kinds only by the health and pain repositories. An exhaustive switch makes a new Core record kind a compile error until someone decides where it is stored.
- **How to reverse:** Change the switch; `RecordKindSeparationTests` will say what else has to move.
- **Related flag:** none

### Value types Store had to define because Core has none
- **Decision:** `OnboardingState`/`OnboardingStep`, `DrillCompletion`/`DrillProgress`, `CachedDriftReport`, `WorkoutShoeTag`, `WatchMetricSeries` and `StoredPainPattern` live in Store. Drill progress is a log of completions (drill id, date, optional session). A drift report is cached per workout with the `algorithmVersion` that produced it and the time it was cached; stale versions are not served and can be purged. A pain pattern records only region, side, metric and the ids of the entries and sessions it was drawn from: no wording, direction or strength.
- **Why:** Core declares the record kinds but not these values, and Part A forbids editing Core. The shapes are the smallest that let export, erase and the repositories work; the pain pattern deliberately cannot carry a claim about why something hurts.
- **How to reverse:** Move the types to Core (listed under coreRequests) and re-export or delete them here.
- **Related flag:** `painPatterns` (for `StoredPainPattern`)

### The pain journal is flag-gated in the storage layer too
- **Decision:** `RepositorySet` always wraps the pain journal in `FlagGatedPainJournalRepository`: saving an entry throws `StoreError.featureDisabled(.painJournal)` while flag `painJournal` is off, and saving patterns additionally needs `painPatterns`. Reading and deleting always work.
- **Why:** v1.1 items must be behind their flag. Blocking only writes means data written while a flag was on can still be exported and erased after it is turned off, which "export everything" and "delete everything" require.
- **How to reverse:** Remove the wrapping in `RepositorySet.init`.
- **Related flag:** `painJournal`, `painPatterns`

### Session list order, saving and archiving
- **Decision:** Sessions are listed newest capture first (`capture.capturedAt`), ties by newest analysis then by id. `save` inserts or replaces (idempotent); `update` throws `recordNotFound` when the session is not stored. Archived sessions are left out of queries unless `includeArchived` is set (`SessionQuery.history` vs `.everything`); they are always exported, counted and erased. Queries can also filter by shoe.
- **Why:** Ordering by capture date means re-analysing a clip does not move it in history. An idempotent `save` is safe to retry after an interrupted analysis; a strict `update` cannot bring back a session that was deleted while it was being edited.
- **How to reverse:** `StoredSession.isOrderedNewestFirst` and `SessionQuery.apply(to:)` are the only places that decide; both stores call them.
- **Related flag:** none

### The SwiftData store narrows, `SessionQuery` decides
- **Decision:** `SwiftDataSessionRepository` picks one of seven fixed `#Predicate`s, or none (plain `column == value` terms joined with `&&`), and a capture-date sort, then passes the rows through `SessionQuery.apply(to:)` for the final filter, tie-breaking and limit. Shoe filtering and the limit happen in Swift. Other list queries do the same with their shared ordering functions.
- **Why:** Predicates that compile can still fail at run time in SwiftData; only the simplest forms are used, and both implementations provably return the same lists because the same Swift function has the last word. A runner has hundreds of sessions, not millions.
- **How to reverse:** Push the limit and the remaining filters into the `FetchDescriptor` once verified on a device.
- **Related flag:** none

### A record that cannot be decoded
- **Decision:** Lists skip a row whose payload cannot be decoded and log it locally; reading one record by id throws `StoreError.corruptPayload`; counts and erase still include it. Reading the first-result latch throws, and `hasSeenFirstResultFailingClosed()` turns any error into `false`.
- **Why:** One bad row should not make the whole history unreadable, and a storage problem must only ever keep the paywall hidden ("never before the first result").
- **How to reverse:** Make the list methods rethrow.
- **Related flag:** none

### Media files are named after their session
- **Decision:** A media file is `<session id>.<extension>` in a folder per kind (`Videos`, `PoseTracks`, `Thumbnails`); the extension comes from the imported file (lowercased; `formlineclip.json` is kept whole for simulated clips) or the kind's default. Importing again for the same session and kind replaces the file. An orphan is a file no stored session refers to; `SessionLibrary` never reports files of sessions the caller lists as still being analysed. Deleting a session deletes its record first, then its files.
- **Why:** Names never have to be invented or stored twice, and the owner of any file can be read from its name. A clip has files before it has a record, so an orphan sweep without that exception would delete a clip mid-analysis.
- **How to reverse:** `MediaFileNaming` holds the rule.
- **Related flag:** none

### Deleting a shoe does not touch sessions or workouts
- **Decision:** `ShoeRepository.delete` removes only the shoe. `HealthCacheRepository.removeShoeTags(forShoe:)` exists for the caller to drop its workout tags; sessions keep their `shoeID`.
- **Why:** The repositories sit on three different stores and a session's shoe is part of its capture metadata; an unknown shoe id is simply "no shoe".
- **How to reverse:** Add a small coordinator next to `SessionLibrary`.
- **Related flag:** none

### Export format
- **Decision:** `DataExporter` writes `Formline-Export-<UTC date>-<UTC time>` (from the injected clock) into the folder the caller names: one JSON file per area, `manifest.json`, `Media/` and `README.txt`. JSON is pretty-printed with sorted keys; dates are UTC ISO 8601 text to the millisecond (`ExportTimestamp`, plain integer arithmetic so every platform writes the same text). The export includes the HealthKit-derived cache and the pain journal, is not encrypted, and the README says both and carries the pain banner. Media can be left out (`ExportOptions`). A failed export removes its partial folder. The exporter never deletes a finished export.
- **Why:** It is the runner's own data, written locally and sent nowhere; readable dates matter more in a hand-off file than bit-exact ones (sub-millisecond digits are rounded; the stores themselves keep full precision). The pain banner goes wherever pain data goes.
- **How to reverse:** `ExportCoding` owns the JSON dialect; `ExportFile` owns names and README wording. The caller should write into a temporary folder and delete it after sharing.
- **Related flag:** none

### What "delete everything" does
- **Decision:** `DataEraser` empties every repository (personal health information first, then media, then the rest), removes the whole media folder, then recounts and returns before/after inventories. It never throws: a repository that fails is named in the report and `isVerifiedEmpty` is false. Rows are deleted through the repositories; the SQLite files stay. `StoreFileLayout.removeEverything()` deletes the files themselves and must only be called while no container is open (for example at the next launch). Export folders written earlier are outside the app's control and are not tracked. The first-result latch is reset too.
- **Why:** A verified recount is the honest proof the task asks for. Deleting open SQLite files is unsafe; deleted rows can linger in free pages until the files are removed, which the layout helper makes possible.
- **How to reverse:** Not applicable; to tighten, call `removeEverything()` on next launch after an erase.
- **Related flag:** none

### Model actors are created off the main actor
- **Decision:** `FormlineModelContainers.makeRepositories` builds the six model actors inside `Task.detached`.
- **Why:** A model actor works on the queue of the `ModelContext` made in its initialiser; created on the main actor it would do its database work there.
- **How to reverse:** Construct them directly.
- **Related flag:** none

### How the SwiftData code was checked
- **Decision:** SwiftData cannot be compiled on Linux. Every API used was read from developer.apple.com (ModelConfiguration and both initialisers, CloudKitDatabase/GroupContainer `.none`, ModelContainer `init(for:migrationPlan:configurations:)`, ModelContext, FetchDescriptor, Schema, `@Attribute(.unique)`, `@Model`, `@ModelActor` and its documented expansion, DataStoreConfiguration.name). In addition the SwiftData sources and their tests were compiled and run on Linux against a hand-written stand-in module with those signatures (macros replaced by their documented expansions; `#Predicate` and `SortDescriptor` are the real Foundation ones). A Linux test scans the real sources for the non-negotiable rules (wholly gated, `cloudKitDatabase: .none` on every configuration, one store per entity, right container per actor).
- **Why:** The stand-in catches type, isolation and logic errors; it cannot prove the real macros and the real SQL translation behave the same.
- **How to reverse:** Not applicable. The macOS CI run of `swift test` / `xcodebuild test` is the real verification.
- **Related flag:** none

#### — Store (review pass) —

### A stored session that cannot be decoded still owns its media
- **Decision:** `SessionRepository` has a new requirement, `referencedMediaFiles()`, which returns the media file names of every stored session read from the records themselves (the three name columns in SwiftData), never from the decoded analyses. `SessionLibrary.orphanedMedia` uses it. `SessionLibrary.delete(sessionID:)` can also delete a session whose analysis no longer decodes: it then finds the files by the naming rule (`<session id>.<extension>`), and it skips stored file names the media store would reject instead of stopping at them.
- **Why:** Lists skip a session whose payload cannot be decoded. The orphan sweep was built from those lists, so it would have deleted the video, pose track and thumbnail of every such session, although the record is still stored and may become readable again with a later app version. Losing a runner's video to a clean-up job is the worst outcome available here.
- **How to reverse:** Build the referenced set from `allSessions()` again in `SessionLibrary.orphanedMedia` and drop the requirement.
- **Related flag:** none

### Only plain files are media
- **Decision:** `MediaStore.files(of:)` lists regular files only; symbolic links and sub-folders inside a media folder are not listed, counted, measured, exported or swept as orphans (`deleteAll` still removes the whole folder). `importFile` refuses a source that is not a plain file (a link to a file is followed once, so the file itself is stored) and treats importing a stored file onto itself as a no-op, by path and by file identity.
- **Why:** A link or folder that ends up in a media folder must not make the export copy things from outside the store or make the orphan sweep delete a folder tree. Before this, a sub-folder was exported with its contents and counted as a video.
- **How to reverse:** Remove the `isRegularFile` filter in `MediaStore.files(of:)` and the guard in `importFile`.
- **Related flag:** none

### A failed SwiftData save is rolled back
- **Decision:** Every SwiftData repository saves through `ModelContext.saveOrRollBack()`, which calls `rollback()` before rethrowing. Replacing pain patterns is a single save: ids that stay are updated in place, the others are deleted, new ones are inserted, and payloads are encoded before anything is touched.
- **Why:** Each model actor keeps one long-lived context. A change whose save failed would stay pending there, be written by the next unrelated save, and make the recount after a failed erase report zero rows (fetches include pending changes). The old pattern replacement saved the deletions before inserting, so a failure in between lost every saved pattern.
- **How to reverse:** Replace `saveOrRollBack()` with `save()`; `SourcePolicyScanTests` will name every call.
- **Related flag:** `painPatterns` (pattern replacement only)

### The export manifest counts what is in the export
- **Decision:** `manifest.json` counts the records actually written: the lengths of the exported lists, the profile repository's own counts for the single-value files, and the files in the export's media folder. Media record kinds are 0 when media was left out, and a stored record that could not be read (and so is not in the export) is not counted.
- **Why:** The README says the manifest tells "how many records of each kind are included". Counting the store instead claimed videos in an export made without media, and sessions that the export did not contain.
- **How to reverse:** Take the counts from `StoreInventory.take` again in `DataExporter.fill`.
- **Related flag:** none

### Export folders are kept out of device backups
- **Decision:** On iOS `DataExporter` flags the folder it creates `isExcludedFromBackup`. Best effort: a failure is logged and the export continues.
- **Why:** An export holds the pain journal and the HealthKit-derived cache. If the caller writes it somewhere that is backed up, a device backup would carry that data to iCloud, which the stores themselves are careful to avoid. Failing the export instead would make exporting impossible in a location where the flag cannot be set.
- **How to reverse:** Remove the `keepOutOfBackups` call in `DataExporter.export`.
- **Related flag:** none

## Sync

### The runner profile never leaves the device
- **Decision:** `SyncMapping` gives `runnerProfile` (height, leg length, display name) the rule `.deviceOnly(.bodyMeasurements)`. No flag lifts it, including `iCloudSessionSync`.
- **Why:** The spec is silent on the profile. Core does not class it as personal health information, but height and leg length are body measurements, and the working rule is to take the more privacy-preserving option. Consequence: on a second device the runner enters height again before the first analysis there, and synced sessions keep the scale they were analysed with.
- **How to reverse:** In `SyncMapping.rule(for:)` move `.runnerProfile` to the flag-gated case, and move it from `bodyMeasurements` to `otherFlagGated` in the tests' `ExpectedKinds`. Get the legal check first.
- **Related flag:** `iCloudSessionSync`

### Shoes, preferences and drill progress ride the same flag as sessions
- **Decision:** `shoe`, `preferences` and `drillProgress` are allowed only while `iCloudSessionSync` is on, exactly like the camera kinds (`session`, `sessionVideo`, `poseTrack`). There is no second flag and no separate switch for videos.
- **Why:** The spec names one flag and says the MVP has no sync. One switch means "off" lets nothing at all out, which is the property the tests pin (`allowedKinds(flags: .defaults)` is empty). A session that syncs without its shoe would point at a shoe the other device does not have.
- **How to reverse:** Add a case to `SyncRule` (for example a rule gated by another flag) and give those kinds that rule; `SyncRule.policy` and the flag-combination tests then need the second input.
- **Related flag:** `iCloudSessionSync`

### Workout shoe tags stay on the device although shoes may sync
- **Decision:** `workoutShoeTag` follows Core's classification (origin HealthKit) and is `.deviceOnly(.healthKitDerived)`.
- **Why:** A tag is a pointer to a HealthKit workout, so it says the runner ran, when and how far. Consequence for v1.1: a shoe that syncs arrives on the second device without its tagged workouts, so its mileage there starts from `startingKilometers` until workouts are tagged on that device. The user-facing sentence for this reason therefore does not claim that everything is worked out again on each device.
- **How to reverse:** Needs a Core change first (`RecordKind.origin`); while Core calls the kind personal health information, `SyncMapping` keeps it device-only whatever its own list says.
- **Related flag:** `iCloudSessionSync`

### Core's classification has the last word
- **Decision:** A kind that `SyncMapping` lists as flag-gated is still device-only when `RecordKind.isPersonalHealthInformation` is true for it; the reason is then the generic `.personalHealthInformation`. Today no kind takes this path.
- **Why:** The rule "personal health information never syncs" should hold at run time, not only while the tests are run. If Core later reclassifies a kind, or someone lists a new health kind under the wrong case, the record stays on the device and the exact-rule test fails to say so.
- **How to reverse:** Remove the check in `SyncMapping.flagGatedRule(isPersonalHealthInformation:)` (not advised).
- **Related flag:** none

### The mapping reads one flag, and device-only rules read none
- **Decision:** `SyncMapping.rule(for:)` takes no flags and returns `.deviceOnly(reason)` or `.whenSessionSyncIsOn`. `policy(for:flags:)` is `rule(for:).policy(sessionSyncIsOn: flags.isEnabled(.iCloudSessionSync))`. The exhaustive switch with no catch-all clause is in `rule(for:)`.
- **Why:** With 27 flags there are 2^27 combinations, too many to enumerate. A rule with no flag input makes "never, under any flags" true by construction; the tests then cover both values of the single input, every single flag on, all on, all off, all but one on, every pair on, and prove the answer equals the answer under a snapshot holding only the gating flag.
- **How to reverse:** Give `SyncRule.policy` more inputs; the flag-combination tests must grow with it.
- **Related flag:** `iCloudSessionSync`

### An engine takes a plan, and only the planner can make one
- **Decision:** `SyncPlan` has no public initializer; `SyncPlanner.plan(for:)` is the only way to get one, and `SyncEngineProviding.submit(_:)` takes a `SyncPlan` rather than a list of records.
- **Why:** The rules are meant to be in force before any sync code exists. This way a future engine cannot be handed records that skipped the mapping, and the compiler checks it. The planner is a pure filter: order and repeats are kept, and a `SyncRecordReference` holds only a kind and an opaque identifier, never the record's contents.
- **How to reverse:** Make `SyncPlan.init` public, or add a `submit` that takes references and plans inside the engine.
- **Related flag:** none

### The only engine does nothing; the flag alone moves no data
- **Decision:** `DisabledSyncEngine` is the only `SyncEngineProviding` in the package. It has no stored state, takes no flags, takes on no records and always reports `.disabled`. The package has no iCloud code and no import other than Core and Foundation; a source-scan test pins the exact list of source files, the imports, and the absence of iCloud and networking symbols.
- **Why:** Spec §2.3: the MVP has "No sync". Turning `iCloudSessionSync` on in an MVP build changes what the mapping allows but still sends nothing, because nothing exists that could send it. The scan makes the arrival of an engine a visible, deliberate change.
- **How to reverse:** In the v1.1 pass add the iOS-only engine under its own folder, extend `expectedSources` in `SyncSourceScanTests`, and narrow the import and symbol scans to every file except that adapter.
- **Related flag:** `iCloudSessionSync`

### The engine protocol is provisional
- **Decision:** `SyncEngineProviding` has three async, non-throwing methods (`status()`, `submit(_:)`, `synchronize()`), and `SyncEngineStatus` has `disabled`, `idle`, `syncing`, `unavailable`. Only `disabled` is ever reported in the MVP. Not decided here: how deletions are sent, what happens to records already in iCloud when the flag is turned off again or the runner erases their data, conflict handling, and account changes.
- **Why:** The task asks for the protocol and the disabled engine only. Non-throwing calls with a status keep the app's composition root and Settings screen simple. The open points need the legal check and a real engine to answer; guessing them now would be design without evidence.
- **How to reverse:** Change the protocol in the v1.1 pass; the MVP app only constructs `DisabledSyncEngine()` and may read `status()`.
- **Related flag:** `iCloudSessionSync`

### One user-facing sentence per block reason
- **Decision:** `SyncBlockReason.explanation` gives one sentence per reason ("Your pain journal stays on this device." and so on) for Settings or a privacy screen. The text is linted with `CopySafety` in the package's tests.
- **Why:** The mapping is the single place that knows why something stays on the device, so the wording lives next to it. It says "this device" because the app also runs on iPad.
- **How to reverse:** Replace the strings, or ignore the property and write the copy in the app.
- **Related flag:** none

### "Allowed" speaks about a kind of record, not about its fields or the runner's choice (review)
- **Decision:** `SyncPolicy.allowed` means only "records of this kind may sync as far as the flags are concerned". Two things are stated in the doc comments as the v1.1 engine's duty and are not modelled in the MVP: (1) the runner's own opt-in (spec §2.3 "Opt-in sync"); (2) which fields are sent. Free text the runner typed (`StoredSession.note` can mention pain) and anything read from Apple Health must be left out of what is sent even when the kind is allowed.
- **Why:** The mapping works on `RecordKind`, which is as fine as Core's vocabulary goes, so it cannot hold back one field of a kind it allows. A session note is free text inside a `.session` record; the flag would release it with the session. The more privacy-preserving reading is that it stays on the device. A session also carries enough (a landing distance in cm and in % of leg length, the scale) to work out leg length, although `runnerProfile` is device-only; the legal check for `iCloudSessionSync` has to look at that too. Nothing is at risk in the MVP: no engine exists.
- **How to reverse:** Ask Core for a kind of its own for session notes (see the Sync review's `coreRequests`) so the mapping can keep them on the device by rule, or decide in the v1.1 pass that notes may sync and delete the two doc paragraphs in `SyncPolicy.swift` and `SyncMapping.swift`.
- **Related flag:** `iCloudSessionSync`

### Source scans pin who makes a plan and where the flags are read (review)
- **Decision:** `SyncDesignRuleScanTests` fails when any source file other than `SyncPlanner.swift` constructs or returns a `SyncPlan`, when `SyncPlan` gains a public initializer, a public factory or a `Codable` conformance, when a source file makes its own flag snapshot or gives a `FeatureFlags` parameter a default, and when the flags are read anywhere but the one `isEnabled(gatingFlag)` call in `SyncMapping`. The import allow-list now also sees imports with an access level (`internal import X`) and a second import after a `;`.
- **Why:** These rules were stated in the package but nothing tested them; each of them could be broken with the 59 original tests still green (checked by mutation). The `SyncPlan` initializer is internal, so an engine added inside the package in v1.1 could otherwise build a plan without the planner.
- **How to reverse:** When the v1.1 engine arrives, extend the expectations in `SyncDesignRuleScanTests` deliberately (for example if the engine must read the flag itself); do not delete the tests.
- **Related flag:** `iCloudSessionSync`

## Coaching

### Which (metric, direction) pairs are "Focus-eligible"
- **Decision:** `FocusCatalog` treats every camera metric that is not excluded by `MetricID.isExcludedFromFocus` as eligible in both directions, with one exception: arm swing range (S12 elbow) is eligible only below its band. That gives 20 MVP side pairs (S1–S8 and their second quantities) and 39 pairs with every flag on, including the three S13 left/right-difference metrics and R2 knee line (both directions). Drills, cues and tests cover all 39.
- **Why:** The Focus ranker picks any banded metric that is `watch` or `outside`, whichever side of the band it is on, and bands.json was still a placeholder when this was written, so coverage could not be limited to directions that "really happen". S13 is not an observation metric and its row has a band ("> 10 % watch"), so it can become a Focus even though the task list did not name it. R2 is "descriptive" in the spec; covering it costs little and avoids a Focus with no cue if it is later banded.
- **How to reverse:** Edit `FocusCatalog.eligibleDirections(for:)`; the coverage tests list what must then exist.
- **Related flag:** rearView, hipExtensionMetric, carriageMetrics, symmetryMetrics

### A cue is optional
- **Decision:** `CueEngine.cue(for:metrics:)` returns `nil` for a pair that can never be a Focus (S9 foot strike, S11, observation and Watch metrics, arm swing above its band) and for a v1.1 metric whose flag is off. A plan or summary asked to explain such a Focus says "not enough to go on" / "film again" instead of inventing advice.
- **Why:** "Hide rather than guess". No pattern of foot strike is recommended, so there is nothing honest to say for S9.
- **How to reverse:** Add a template in `CueCatalog` and let `FocusCatalog` mark the pair eligible.
- **Related flag:** none

### Personal cadence range
- **Decision:** For cadence below its band the cue quotes a range computed from the runner's own cadence: lower end = round(cadence × 1.05), upper end = round(cadence × 1.10), each rounded to the nearest whole step per minute (half away from zero). Cadences outside 100–260 spm, or a missing value, give a relative instruction ("about 5 to 10 % quicker than you do now") with no number. No copy anywhere names 180.
- **Why:** Spec S1: "+5–10 % at the same speed… Never a universal 180." A range may legitimately end on 180 for one runner (cadence near 164 or 171); that is their own number, not a target for everyone.
- **How to reverse:** Change `CadenceRange.lowerIncrease` / `upperIncrease` / `plausibleCadence`.
- **Related flag:** none

### "Typical for runners at your pace" versus the runner's own band
- **Decision:** Cue and summary wording uses the standard phrase "typical for runners at your pace" when the value was judged against the population band, and "usual for you in your recent sessions" / "your own recent range" when the applied band is the personal rolling band. The phrase is also used for metrics whose population band is not speed-dependent.
- **Why:** Saying "typical for runners" about a value that was compared with the runner's own history would be untrue. Using one standard phrase for all population bands follows contract C2.
- **How to reverse:** `CueTemplate.populationPhrase` / `personalPhrase`, `SummaryCopy.populationRange` / `personalRange`.
- **Related flag:** none

### Coaching copy never mentions injuries, pain, foot strike or foot roll
- **Decision:** Beyond `CopySafety`, `CoachingCopyLint` rejects any mention of injuries, promises ("guarantee", "will fix"), scores or ratings, a recommended foot strike, and how the foot rolls. Drill copy additionally avoids "pain", "correct/proper/perfect/ideal", "spm" and the number 180 (tested). The hip-drop cue describes the cross-sectional finding as movement that goes together (pelvis, knee, trunk) and says the studies do not show which comes first, instead of quoting the association with injuries from the spec table.
- **Why:** Task: "no promises about injuries, no 'correct' foot strike, never a universal 180 spm target". Persona Priya: the app must never imply causation. The evidence citation itself belongs in the Evidence screen (MetricsKit), not in a cue.
- **How to reverse:** Remove patterns from `CoachingCopyLint.coachingPatterns`; edit the R1 template in `CueCatalog+Rear.swift`.
- **Related flag:** none

### Drill file schema details
- **Decision:** `category` is one of technique, cuedRunning, plyometric, strength, mobility. `equipment` is an array of free text (empty = none). `treadmillFriendly` means "works on a treadmill or on the spot beside one"; drills needing open ground or a hill are false. `minutes` is the time for the whole dosage (1–20). `media` is `<id>.mp4`. Top level is `{ "version": 1, "drills": [...] }`. MVP drills may also list v1.1 metrics among their targets.
- **Why:** The task fixed the field names but not these value sets. Letting MVP drills target v1.1 metrics means a v1.1 metric flag can be turned on before the 60-drill library is, and every Focus still has a drill (tested).
- **How to reverse:** Edit `DrillCategory`, `DrillValidator`, and the JSON.
- **Related flag:** extendedDrillLibrary

### Drill validation is strict
- **Decision:** `DrillLibrary.decode` rejects the whole file on: duplicate ids, non-kebab-case ids, unknown metric keys, unknown directions, targets that can never be a Focus (so no drill can target foot strike), fewer than 3 or more than 6 steps, minutes outside 1–20, no targets, duplicate targets, empty text. Copy is linted in tests, not at load.
- **Why:** A drill pointing at S9 would be a recommendation about foot strike, which the spec forbids. Linting copy on every launch would cost regex time for no user benefit.
- **How to reverse:** Relax `DrillValidator`.
- **Related flag:** none

### Beginner drills are at most 4 minutes; every MVP pair has 3 beginner drills
- **Decision:** Library invariants beyond the required "≥ 3 MVP drills incl. ≥ 1 beginner": every MVP Focus pair has at least three beginner drills, and no beginner drill is longer than 4 minutes.
- **Why:** A beginner's week-2 and week-3 sessions hold three drills and must stay within 12 minutes without dropping any.
- **How to reverse:** Change the JSON; the plan generator still enforces the 12-minute cap by dropping trailing drills.
- **Related flag:** none

### Plan shape
- **Decision:** Sessions per week: beginner 2/2/3, intermediate 2/3/3, advanced 3/3/3. Session cap: 12 / 15 / 20 minutes of drill work. Sessions inside a week are the same routine. A plan works through a "ladder" of up to four drills: week 1 = drills 1–2, week 2 = drills 1–3, week 3 = drills 2–4. Each session also has a "run cue" practised inside an easy run (4 × 30 s, 6 × 30 s, 6 × 1 min), which adds no session time. With two Focus items the ladder takes two drills from each, in rounds, and sessions alternate between the two cues.
- **Why:** The task fixed 3 weeks, 2–3 short sessions, ≤ 12 minutes for beginners and "drills progress week to week", but not how. Repeating one routine within a week is how drills are learned; adding then swapping one drill a week is progression a runner can follow; one cue at a time is standard coaching practice.
- **How to reverse:** Constants on `PlanGenerator` and the windows in `DrillLadder.drills(inWeek:ladder:)`.
- **Related flag:** none

### Level fallback
- **Decision:** A plan uses drills at the runner's own level first, then easier ones. Harder drills are offered only when nothing at or below the runner's level targets the Focus. Drills longer than the session cap are never offered.
- **Why:** A plan with no drill is less useful than one harder drill; this cannot happen with the bundled library (tested) and exists for edited libraries.
- **How to reverse:** `DrillLadder.picks(for:count:excluding:)`.
- **Related flag:** none

### Re-film date is 21 calendar days
- **Decision:** The re-film date is the plan date plus 21 days in the injected `Calendar` (default: Gregorian, device time zone), so it falls at the same time of day even across a clock change. In UTC that is exactly 21 × 86 400 s.
- **Why:** "Exactly 21 days after the plan date" is a calendar statement to a runner; a fixed number of seconds would move the reminder by an hour twice a year.
- **How to reverse:** Replace `PlanGenerator.refilmDate(after:)` with `date.addingTimeInterval(21 * 86_400)`.
- **Related flag:** none

### "Not enough confidence" plan has no re-film date
- **Decision:** `.notEnoughConfidence` (and a `.priorities` selection with no usable item) gives a plan of kind `filmAgain`: no weeks, no drills, `refilm == nil`, and up to four filming tips chosen from the session's confidence reasons, then general basics.
- **Why:** The advice is to film a clearer clip now, not in three weeks.
- **How to reverse:** Give `filmAgainPlan` a `RefilmReminder` dated at the plan date.
- **Related flag:** none

### Maintenance plan
- **Decision:** `.nothingStandsOut` gives three weeks of two sessions (≤ 10 minutes, two drills each): session 1 = one mobility + one technique drill, session 2 = one strength + one plyometric drill, rotating through the library week by week. Running-with-a-cue drills are excluded. It still ends with a re-film date 21 days out.
- **Why:** "A light maintenance plan." Cue drills exist to change something, and nothing needs changing; re-filming builds the personal baseline (3 comparable sessions).
- **How to reverse:** `PlanGenerator.maintenancePlan` and `DrillLadder.maintenanceDrill`.
- **Related flag:** none

### Result summary shape
- **Decision:** Headline = "Focus: " + the cue headline. Paragraphs: the Focus value with its direction and confidence label, "What to try", an "Also worth a look" line for a second Focus, and a re-film nudge. At most 5 numbers in the whole summary and at most 4 caveats (session warnings first, then confidence reasons ranked by how many metrics carry them; a warning and a reason that say the same thing are shown once). Band edges are not quoted. "Nothing stands out" quotes up to three reference values.
- **Why:** "Leads with the Focus, never lists more than a handful of numbers, states confidence caveats, never a score." The band is on the metric detail screen.
- **How to reverse:** `SummaryComposer`, `SummaryCopy`, `CaveatCopy`.
- **Related flag:** none

### Share card content
- **Decision:** Lines are the Focus metrics first, then cadence, contact time, bounce, trunk lean… (rear view: hip drop, step width, knee line), only for values at medium confidence or better, at most four. Foot strike never appears. `date` is when the clip was filmed, as a `Date` the app formats. Default title "My running form"; the title is caller-supplied and is not linted.
- **Why:** A share card leaves the app without its context, so numbers the app itself is unsure of stay off it. Foot strike is descriptive only.
- **How to reverse:** `SummaryComposer.displayOrder(for:)` and the tier filter in `confidentValues(in:order:)`.
- **Related flag:** none

### Comparison summary
- **Decision:** Not comparable → says what differs, quotes no change. Comparable → up to three real changes, each quoted with its smallest real change ("Cadence +6 spm (smallest real change: 3 spm)"); otherwise one within-noise example quoted the same way. The earlier session's Focus metrics (optional parameter) are quoted first, then the largest change relative to its smallest real change. `overall` is `nil` when the sessions are comparable but no metric has a verdict. Changes are described as higher/lower, never better/worse.
- **Why:** The task asks for real change / within noise / not comparable "quoting the smallest real change"; there is no composite score, so no overall "improved".
- **How to reverse:** `SummaryComposer+Comparison.swift`.
- **Related flag:** none

### Number formatting lives behind a protocol
- **Decision:** `MetricTextProviding` renders names, values, changes, smallest-real-change sizes and confidence labels. `StandardMetricText` is the default: whole numbers for spm, %LL, degrees and ms; one decimal for bounce and bounce per step; inches for centimetre metrics in the imperial setting; the included-angle setting applies to the two knee flexion metrics only (value = 180 − flexion, change sign flipped); speed stays in m/s. Core/Units was not used.
- **Why:** Coaching may not depend on MetricsKit, whose presenter owns on-screen formatting, and Core/Units was still being written. The protocol lets the app inject the presenter so summary numbers match the screen exactly, which is also what "the prompt contains only values already on screen" needs.
- **How to reverse:** Inject an adapter over `MetricsKit.MetricPresenter`, or change `StandardMetricText`.
- **Related flag:** none

### Caveat and confidence-label copy is duplicated in Coaching
- **Decision:** Coaching has its own one-line copy for every `AnalysisWarning`, `ConfidenceReason`, `ComparabilityIssue` and confidence tier.
- **Why:** The task asks the composer to state these caveats, and Coaching cannot import MetricsKit (`MetricCopy`). The wording may therefore differ slightly from the metric detail screen.
- **How to reverse:** Move the shared strings into Core and have both packages read them (see coreRequests in the Coaching report).
- **Related flag:** none

### Foundation Models summarizer
- **Decision:** `FoundationModelsSummarizer` is compiled under `#if canImport(FoundationModels) && os(iOS)` and marked `@available(iOS 26.0, *)`. It always uses `SystemLanguageModel.default` (the on-device model), rewrites only the paragraphs of the result summary (headline, caveats and all comparison summaries stay templated), uses temperature 0.2 and at most 220 response tokens, and falls back to the templated summary when the flag is off, the model is unavailable, the call throws, or the output fails `GeneratedSummaryValidator` (`CopySafety`, the coaching rules, a length cap, and no number that is not already in the templated text). `SummaryProviderFactory.make(flags:)` adds the run-time `#available` check.
- **Why:** Apple's documentation (read 2026-11-29) lists FoundationModels on macOS 26 and, for parts of it, watchOS 27, and now also documents a server-backed `PrivateCloudComputeLanguageModel`; with macOS 15 and watchOS 11 in the manifest, `@available(iOS 26.0, *)` alone would not compile on those platforms, and "on-device only" requires naming the system model explicitly. Verdict and caveat wording must not drift, and a model must not introduce numbers.
- **How to reverse:** Widen the `#if` and the availability attribute; let `SummaryPrompt.merging` replace more of the summary.
- **Related flag:** foundationModelsSummaries

### Banned words are not spelled in Coaching sources
- **Decision:** The lint patterns that reject foot-roll wording are written with optional separators, and the tests build their bad examples from fragments, so neither file contains those words as plain text.
- **Why:** The repo-wide policy test scans for those identifiers; a lint that bans a word should not itself trip the scan.
- **How to reverse:** Write the patterns plainly and allow-list `CoachingCopyLint.swift` in PolicyTests.
- **Related flag:** rearfootResearch

### Package-local .gitignore
- **Decision:** `Packages/Coaching/.gitignore` ignores `.build/`.
- **Why:** No repository-level ignore covered package build output when this package was written.
- **How to reverse:** Delete the file once a Formline-level `.gitignore` exists.
- **Related flag:** none

#### — Coaching — independent review pass (supersedes entries above where they differ) —

### Summary numbers are formatted by Core's UnitFormat (supersedes "Number formatting lives behind a protocol")
- **Decision:** `StandardMetricText` no longer has its own rounding rules or its own `NumberText`. It calls `UnitFormat.value` / `signedDelta` / `angle` / `angleDelta` and `MetricID.followsAngleConvention` from Core. Decimals and symbols are therefore Core's (`12.4°`, `18% leg length`, `7.9%`, `114.6 cm`), and the included-angle setting also covers the rear-view knee line. A smallest real change is formatted like a value (`3.0°`). The `MetricTextProviding` protocol is unchanged, so the app can still inject another presenter.
- **Why:** Contract B6 makes Core the owner of `NumberText` and `UnitFormat` and forbids a second type of the same name. Core/Units now exists; with the local rules a summary said "12°" where the results screen would say "12.4°".
- **How to reverse:** Give `SummaryComposer` a different `MetricTextProviding`.
- **Related flag:** none

### "At your pace" is only said when the pace is known
- **Decision:** When a value carries the `defaultSpeedBand` annotation or the `speedUnknown` confidence reason (and was not judged against a personal band), cues say "typical for runners at a moderate pace" and summaries say "the range that is typical for runners at a moderate pace". The standard phrase "typical for runners at your pace" is used in every other population-band case.
- **Why:** With an unknown speed the 3.3 m/s band row is used (spec §4), so the value was not compared with runners at the runner's pace. Honesty rule: do not claim a comparison that was not made.
- **How to reverse:** Make `BandReference.init(_:)` return `.population` for those values.
- **Related flag:** none

### A Focus on a low-confidence value is not coached
- **Decision:** `CueEngine.cue(for:metrics:)` returns `nil` when `metrics` holds the Focus item's value and that value is not reported at medium confidence or better. Summaries then say "Not enough to go on" and the plan is a film-again plan. A cue requested without the session's values is still given.
- **Why:** Spec §4.1: low-confidence values are never used for the Focus. The ranker enforces it; this is a second check so a malformed or stale selection cannot produce coaching from a number the app does not trust.
- **How to reverse:** Remove the guard in `CueEngine.cue(for:metrics:)`.
- **Related flag:** none

### Week notes are computed from the sessions
- **Decision:** A Focus plan's week note says "plus one more" / "A new drill joins" only when that week's session really contains a drill the week before did not; otherwise it says the drills repeat. A plan with no drills gets cue-only notes.
- **Why:** With three or fewer suitable drills (for example shin angle below band for a beginner, or a v1.1 metric while the 60-drill library is off) the fixed notes announced a drill that was not there.
- **How to reverse:** `PlanCopy.focusWeekNote(week:drillCount:addsDrill:)`.
- **Related flag:** extendedDrillLibrary

### Re-film reminder for an out-and-back clip
- **Decision:** `RefilmConditions` has `filmedBothDirections`. When the passes of a side-view clip disagree on the near side, the checklist says "Same sides: run past the camera in both directions again" and names no side. The capture fingerprint's side is used only when no pass names one. Rear-view conditions never carry a side.
- **Why:** The fingerprint holds one side; naming it for a clip that showed both would ask the runner to film differently next time.
- **How to reverse:** `RefilmConditions.init(_:)` and `PlanCopy.refilmChecklist(_:)`.
- **Related flag:** none

### Drill targets removed after a coaching read-through
- **Decision:** Removed four targets: Metronome Run and Quick Feet no longer target "share of stride on the ground above band"; Short Hill Strides no longer targets "cadence above band"; Calf Raises no longer targets "knee bend at landing above band". Wording: Hip Thrust uses a bench or couch that cannot slide (not a chair), Wall Sit goes "as far as a right angle if that feels comfortable", Loose Hands Run no longer uses the word "crisp".
- **Why:** A quicker beat at the same speed shortens the float more than the contact, and steps on the spot barely leave the ground, so both push that share up, not down. The hill drill asks for quick steps. Calf strength has no route to the knee angle at landing. Every MVP pair still has at least three beginner MVP drills.
- **How to reverse:** Re-add the target lines in `Resources/Drills/drills.json`; `DrillsJSONIndependentTests` lists which drill may not claim which target.
- **Related flag:** none

### Shared easy drills do not push a runner onto harder ones
- **Decision:** In a two-Focus plan, drills already chosen for the first Focus still count as "targeting" the second. Harder drills are offered for the second Focus only when no drill at or below the runner's level targets it at all.
- **Why:** Otherwise a beginner could be given an advanced drill only because the two suitable beginner drills were already in the plan.
- **How to reverse:** `DrillLadder.picks(for:count:excluding:)`.
- **Related flag:** none

### A sign is part of a generated number
- **Decision:** `GeneratedSummaryValidator.numbers(in:)` keeps a leading minus (U+2212 or an ASCII hyphen that does not follow a digit or letter), so a rewrite that turns "−2.6°" into "2.6°" is rejected as a new number.
- **Why:** "No new numbers" should hold for sign as well as magnitude; a dropped minus turns a backward lean into a forward one.
- **How to reverse:** Remove `isNegative(numberAt:in:)`.
- **Related flag:** foundationModelsSummaries

### A generated summary must state the same confidence tiers
- **Decision:** `GeneratedSummaryValidator` rejects generated text (`.changedConfidence`) unless it states exactly the confidence tiers the templated summary states ("High / Medium / Low confidence", any letter case). The model instructions ask for each confidence statement to be kept in the same words.
- **Why:** The product promise is that every number carries its confidence tier. Without this check a rewrite could quote "31% leg length" and silently drop "Medium confidence", or claim a higher tier.
- **How to reverse:** Remove the `changedConfidence` check in `rejections(for:groundedIn:)`. With a custom `MetricTextProviding` whose labels are worded differently the check finds no statements and has no effect.
- **Related flag:** foundationModelsSummaries

## Entitlements

### The gateable-capability type is `AppFeature`, not `ProFeature`
- **Decision:** The package exposes `AppFeature` (22 cases: 12 free, 10 Pro), each with `requiredTier`. There is no `ProFeature` type; `AppFeature.proFeatures` is the Pro subset.
- **Why:** The Entitlements task and the "Free vs Pro split" entry in `00-Architecture.md` both name `AppFeature.requiredTier`; contract B5 says `ProFeature`. One enum that also lists the free features lets the gate state, and the tests prove, that the free ones can never be locked. A type called `ProFeature` that contained free features would mislead.
- **How to reverse:** Add `public typealias ProFeature = AppFeature`, or a second enum of the ten Pro cases with a `feature: AppFeature` mapping.
- **Related flag:** none

### The standard share card is free; only its customisation is Pro
- **Decision:** `AppFeature.shareCard` is a free feature. `AppFeature.shareCardCustomisation` is Pro.
- **Why:** The MVP scope lists "Image share card" and contract C7 puts only "share-card customisation" under Pro, so the card itself has to be free. The free list in C7 does not mention it; making it an explicit case stops a screen from gating the whole card behind the Pro case.
- **How to reverse:** Change `AppFeature.requiredTier` for `.shareCard`, or delete the case.
- **Related flag:** none

### A Pro feature whose flag is off is hidden, not sold
- **Decision:** `EntitlementGate.access` returns `.notReleased` for a Pro feature when any of its `requiredFlags` is off, for free and Pro runners alike. `EntitlementGate.paywallFeatures(flags:)` leaves such features off the paywall. Patterns needs BOTH `painJournal` and `painPatterns`. Free features are checked before flags and never consult them.
- **Why:** The v1.1 Pro items (Shoe Test, Patterns, PDF, Coach mode) do not exist in the MVP build. Listing them on a paywall would sell something the runner cannot use. Patterns are drawn from the pain journal and cannot exist without it.
- **How to reverse:** Edit `AppFeature.requiredFlags`.
- **Related flag:** shoeTest, painJournal, painPatterns, pdfReport, coachMode

### The pain journal itself is not an `AppFeature`
- **Decision:** There is no case for the v1.1 pain journal; it is free and is switched only by its feature flag elsewhere.
- **Why:** C7 lists only "Patterns" as Pro, and the task's list of gateable capabilities does not include the journal.
- **How to reverse:** Add a free case with `requiredFlags` `[.painJournal]`.
- **Related flag:** painJournal

### Only monthly and annual plans can be represented
- **Decision:** `SubscriptionPeriod` is an enum with two cases. Its initialiser accepts exactly "1 month", "1 year" and "12 months"; weekly, every other day-based period, and 2-, 3-, 6-month plans return `nil`. `StorePeriod` (any number of days, months or years; weeks stored as days) is used only for trial lengths and for what the store reports. `OfferCatalog` additionally requires the product identifier to be one of the two `ProProduct`s and its period to be the one that identifier promises.
- **Why:** The spec bans weekly plans and C7 names monthly and annual only. Making the weekly case unrepresentable is stronger than filtering it. StoreKit testing reports one week as "1 week" and the production App Store as "7 days", so both are normalised to the same value before the check.
- **How to reverse:** Add a case to `SubscriptionPeriod` and `ProProduct` (the exhaustive switches and `SubscriptionOfferTests` show what else must change).
- **Related flag:** none

### A plan with a reduced introductory price is not shown to the customer who would get it
- **Decision:** `OfferCatalog.offer(from:)` builds `TrialTerms` only from an introductory offer that is a free trial of known length AND that the customer is eligible for. If an eligible customer would get a pay-as-you-go or pay-up-front introductory price (or an unknown mode or length), the plan is refused (`introductoryTermsNotDisclosable`). A customer who is not eligible is shown the plan at its plain price with no trial.
- **Why:** C7: no discounts presented as time-limited. `PaywallDisclosure` has no line for an introductory price, and showing the regular price while the store charges a different first amount would be inaccurate. The App Store configuration is expected to contain only the 7-day free trial on annual.
- **How to reverse:** Add introductory-price terms to `SubscriptionOffer` and a matching line to `PaywallDisclosure`/`PaywallCopy`, then relax rule 5 in `OfferCatalog`.
- **Related flag:** none

### Trial end date is "now" plus the trial length on the caller's calendar
- **Decision:** `PaywallDisclosure.make(offer:now:calendar:locale:)` computes the trial end as `calendar.date(byAdding:)` from `now` and writes it as a long calendar date with no time of day, in the given locale. The trial line reads "Free for 7 days. If you start today, the free trial ends on <date>. You then pay <price per period> unless you cancel at least 24 hours before the trial ends." The UI must rebuild the disclosure when the paywall appears and again right before a purchase starts.
- **Why:** Guideline 3.1.2 wants the date, not a duration. The date depends on when the purchase happens and on the runner's time zone (tested near midnight and across daylight-saving changes), so the copy says "if you start today" and the calendar is injected.
- **How to reverse:** Change `PaywallCopy.trialTerms` and `PaywallDisclosure.dateText`.
- **Related flag:** localization (only the date follows the locale today; the sentences are English)

### What counts as a complete disclosure
- **Decision:** `PaywallDisclosure.isComplete` is false unless: the price string from the store is present in the price line; the line names the offer's own period ("per month" / "per year"); for an offer with a trial, the trial terms contain the formatted end date; the renewal statement mentions renewing; the cancellation line mentions cancelling and Settings; the restore title mentions restoring. The automatic-renewal statement is treated as required although spec §1 does not list it. A purchase button may be shown only while `isComplete` is true.
- **Why:** The task asks for `isComplete == false` when any required element is missing; checking content, not just non-emptiness, catches a wrong period or a trial line without its date. Apple's subscription guidance expects the renewal statement.
- **How to reverse:** Edit `PaywallDisclosure.missingElements`.
- **Related flag:** none

### Paywall copy rules are wider than the four phrases in the task
- **Decision:** `PaywallCopyRules` bans eight groups: countdowns and timers (including clock-like `09:59`), "N hours left", "ends soon/today/in N", "% off" and "save N", any discount wording (discount, sale, deal, half price, special offer), "limited time", "only today" and similar urgency (last chance, act now, hurry, don't miss), and any weekly price framing ("per week", "a week", "/week", "weekly"). All paywall copy is also linted with Core's `CopySafety`.
- **Why:** The spec bans countdown timers, fake discounts and weekly plans; near-synonyms would defeat a four-phrase check. Weekly framing of an annual price is the usual way a weekly plan sneaks back in.
- **How to reverse:** Edit `PaywallCopyRules.bannedPatterns`.
- **Related flag:** none

### Paywall policy inputs
- **Decision:** `PaywallPolicy.decide` allows the paywall only when `hasSeenFirstResult && !isCaptureInProgress && !isAnalysisInProgress && trigger.isUserInitiated`. "Capture in progress" means the capture flow is open in ANY state (setup through reviewing); "analysis in progress" includes background analysis. Triggers the runner did not ask for are modelled explicitly (`AutomaticPaywallTrigger`: launch, became active, onboarding finished, result shown, session saved, history opened, timer) and are always refused. A tap on a FREE feature is also refused (`featureIsFree`). A caller that cannot read the first-result latch passes `false`. The policy does not look at the tier: a Pro runner's taps never reach it because the gate says `.available`.
- **Why:** Spec §1: "The paywall never appears before the first result or during capture"; the task adds analysis and "no automatic interstitials". Modelling the automatic triggers makes "never automatic" a tested fact instead of a convention.
- **How to reverse:** Edit `PaywallPolicy.decide`; `PaywallPolicyTests.testFullTruthTable` enumerates every row.
- **Related flag:** none

### The tier is the authority; expiry is not compared with a clock
- **Decision:** `EntitlementGate` reads only `EntitlementState.tier`. `EntitlementResolver` grants Pro for any verified, unrevoked, non-upgraded transaction of the two products that the store lists as a CURRENT entitlement, even when its expiry date is in the past. Unverified transactions never grant Pro and are never finished. `EntitlementState` is not Codable and is never cached to disk.
- **Why:** `Transaction.currentEntitlements` keeps a subscription current through a billing grace period, when the expiry date has already passed; second-guessing it with a clock would lock out a paying runner. StoreKit already works offline, so a private cache would only be something to tamper with.
- **How to reverse:** Add a clock to `EntitlementResolver.state(from:)` and filter on `expiresAt`.
- **Related flag:** none

### `updates` is multi-subscriber and replays the latest state
- **Decision:** Every access to `EntitlementProviding.updates` returns a new `AsyncStream` that yields the latest known state first, then each CHANGE (equal states are not repeated), with an unbounded buffer, and finishes when the provider is deallocated. A consumer unsubscribes by cancelling its task. `currentState()` always re-reads the source; the app should call it at launch and on returning to the foreground, because an expiry produces no event.
- **Why:** A single shared stream silently splits elements between two consumers. Replay removes the race between reading the state and subscribing. Entitlement changes are rare, so an unbounded buffer costs nothing. Fan-out lives in `EntitlementBroadcaster`, a lock-protected `@unchecked Sendable` class (NSLock, as in Core's `ManualDateProvider`), so subscribing is synchronous and tests are deterministic.
- **How to reverse:** Replace `EntitlementBroadcaster.stream()`; the protocol does not change.
- **Related flag:** none

### StoreKit adapter choices
- **Decision:** `StoreKitEntitlementProvider` (actor, whole file in `#if canImport(StoreKit) && os(iOS)`) starts its `Transaction.updates` listener (background priority) and a first entitlement read in `init`; neither task captures `self`. Purchases call `Product.purchase(options:)` rather than the SwiftUI `PurchaseAction`. Only products that passed `OfferCatalog` can be bought. After a verified purchase the entitlement read also includes the purchased transaction, then the transaction is finished. Concurrent reads publish through tickets so an older read cannot overwrite a newer one. Every StoreKit error becomes `storeUnavailable`, except a cancelled purchase sheet (`.cancelled`) and a cancelled sign-in during restore (treated as "nothing new"). `restore()` calls `AppStore.sync()` and is meant only for the Restore purchases button.
- **Why:** Apple asks for the listener as early as possible; starting it in `init` cannot be forgotten. `purchase(options:)` works from a non-view service on iOS and keeps StoreKit out of the views (visionOS, where it is unavailable, is not a target). The adapter stays free of decisions so the rules are tested on Linux.
- **How to reverse:** Inject the SwiftUI `purchase` environment action into the paywall view and add a method that accepts its `Product.PurchaseResult`.
- **Related flag:** none

### The StoreKit adapter was type-checked against a stub, not the SDK
- **Decision:** With no Xcode available, the adapter was compiled on Linux against a hand-written `StoreKit` stub module (built with library evolution) whose declarations were copied from Apple's documentation pages read on 2026-11-29: `Product.products(for:)`, `Product.purchase(options:)` (`@MainActor`), `Product.PurchaseResult`, `Product.SubscriptionInfo` (`subscriptionPeriod`, `introductoryOffer`, `isEligibleForIntroOffer { get async }`), `Product.SubscriptionPeriod` and `.Unit`, `Product.SubscriptionOffer` and `.PaymentMode`, `Transaction` (`productID`, `expirationDate`, `revocationDate`, `isUpgraded`, `offer`, `finish()`, `currentEntitlements`, `updates`), `Transaction.Offer` and `.PaymentMode`, `Transaction.OfferType`, `VerificationResult`, `AppStore.sync()`, `StoreKitError.userCancelled`. It has never been compiled against the real SDK or run.
- **Why:** The container has no Mac. The stub check catches type and concurrency errors but cannot catch a mistake in the stub itself.
- **How to reverse:** Not applicable; the macOS CI job compiles the real thing. The stub lives only in the scratchpad (`entitlements-skcheck`).
- **Related flag:** none

### StoreKit configuration file format and contents
- **Decision:** `Resources/Formline.storekit` uses file format version 4.0 with the keys Xcode writes for a local (unsynced) file: `appPolicies`, `identifier`, `nonRenewingSubscriptions`, `products`, `settings` (`_failTransactionsEnabled`, `_locale` en_US, `_storefront` USA, `_storeKitErrors`), `subscriptionGroups`, `version`. One group "Formline Pro", both plans at level 1: `app.formline.pro.monthly` (P1M, 5.99, no introductory offer) and `app.formline.pro.annual` (P1Y, 39.99, free introductory offer of `P1W`). No offer codes, promotional or win-back offers. Prices are placeholders.
- **Why:** The newest format seen in the wild is 5.0 (`introductoryOffers` array, `billingPlans`), but an Xcode is not expected to open a file format newer than itself, and the CI workflow can also be dispatched on the Xcode 16 image. 4.0 is the format that added `winbackOffers` (the Xcode 16 generation), so it should open in every Xcode from 16 to 27; this was not tried in any Xcode. The structure was copied from real 4.0 files, including a shipping app's. Xcode writes a 7-day trial as `P1W`; the file therefore contains that string once, as the TRIAL length, never as a `recurringSubscriptionPeriod`. The pricing section of the spec never arrived, so 39.99 per year comes from the task's example and 5.99 per month is a guess. The default USA storefront is the only value confirmed in real files, so local StoreKit testing shows dollar prices.
- **How to reverse:** Open the file in Xcode and edit it (Xcode upgrades the format on save); pick another storefront under Editor › Default Storefront. Real prices are set in App Store Connect.
- **Related flag:** none

### Simulated offers and provider
- **Decision:** `SubscriptionOffer.simulatedCatalog` is monthly "€5.99" and annual "€39.99" with a 7-day trial. `StaticEntitlementProvider` succeeds at once unless scripted (`.succeed`, `.pending`, `.cancel`, `.fail`), grants a trial only once and then stops advertising it, leaves a pending purchase locked until `resolvePendingPurchase(approved:)`, and never expires a subscription by itself (use `setState`). Its clock and calendar are injected.
- **Why:** The task's example line is "€39.99 per year". Mirroring App Store behaviour (trial once, Ask to Buy) lets the paywall screens be exercised honestly in the simulator.
- **How to reverse:** Pass other `offers:` to the initialiser.
- **Related flag:** none

### Tests read the StoreKit file from the source tree
- **Decision:** `EntitlementsTests` find `Resources/Formline.storekit` by walking up from `#filePath` and do not depend on the `FormlineResources` package. If the file is not found (package moved out of the repository) those tests skip.
- **Why:** `Formline.storekit` is excluded from the `FormlineResources` bundle so that it never ships in the app.
- **How to reverse:** Add the file as a test resource of the Entitlements package.
- **Related flag:** none

#### — Entitlements — changes made in review (2026-11-29) —

### `ProFeature` exists next to `AppFeature` (supersedes "The gateable-capability type is `AppFeature`, not `ProFeature`")
- **Decision:** The package now also declares `ProFeature`, the binding name from contract B5: an enum of exactly the ten Pro capabilities, each with the same raw value as its `AppFeature` counterpart (`ProFeature.feature`, `ProFeature(_:)`, `AppFeature.proFeature`). `AppFeature` stays the full catalogue the gate is asked about; `EntitlementGate` has no `ProFeature` overloads, so call `EntitlementGate.access(to: ProFeature.formDrift.feature, …)`.
- **Why:** The contract's entry-point names are binding, and code written against it expects `ProFeature`. A type alias to `AppFeature` would make `ProFeature.allCases` contain the free features, which a paywall list would then show as Pro. Overloads on both enums would make `.formDrift` ambiguous at every call site.
- **How to reverse:** Delete `Tiers/ProFeature.swift` and `ProFeatureTests.swift`.
- **Related flag:** shoeTest, painJournal, painPatterns, pdfReport, coachMode (forwarded from `AppFeature.requiredFlags`)

### The plan period type is `PlanPeriod`, not `SubscriptionPeriod`
- **Decision:** `SubscriptionPeriod` was renamed `PlanPeriod` (file `Offers/PlanPeriod.swift`). Nothing else about it changed.
- **Why:** StoreKit declares a top-level `typealias SubscriptionPeriod = Product.SubscriptionPeriod` (documented for the iOS 18.4 SDK and later). A file that imports both StoreKit and Entitlements could not use the name unqualified; that compiles on Linux and fails only on the macOS runner, which is the failure contract B6 warns about. `SubscriptionOffer` (a binding name) has no top-level StoreKit twin and keeps its name. `PublicSurfaceTests` now holds the package's public names against StoreKit's top-level names and Core's public types.
- **How to reverse:** Rename the type back and qualify it as `Entitlements.SubscriptionPeriod` wherever StoreKit is also imported.
- **Related flag:** none

### Trial and billing periods are counted the App Store's way (supersedes "Trial end date is "now" plus the trial length on the caller's calendar")
- **Decision:** `StorePeriod.date(after:calendar:)` adds day-based periods as fixed 24-hour days (a 7-day trial ends exactly 168 hours after it starts) and month/year periods as Gregorian months/years in the given calendar's time zone, whatever calendar the device displays. The runner's calendar and locale are used only to write the resulting moment as a date.
- **Why:** The store's servers do not know the runner's time zone, so a trial cannot follow the local clock through a daylight-saving change. With calendar-day arithmetic, a trial started at 00:30 in the week the clocks go back was shown as ending one day later than it really does (the real end is 23:30 the evening before). With the device's own calendar, a month or year was a Hebrew, Islamic or Persian one (a year from 15 January 2027 came out as 4 February 2028). Stating a date later than the first charge is the one error a trial disclosure must not make.
- **How to reverse:** Restore `calendar.date(byAdding:)` in `StorePeriod.date(after:calendar:)`. Which time zone the App Store uses for month and year periods is not documented; the caller's zone is an assumption and can be a day off for purchases within a few hours of local midnight at a month end.
- **Related flag:** none

### Ties between granting transactions are broken completely
- **Decision:** `EntitlementResolver.state(from:)` ranks granting transactions by expiry, then product identifier, then paid-before-trial.
- **Why:** With only the first two, two transactions for the same product and period (one a trial, one paid) gave a different `isInTrial` depending on the order of the input, although the documentation promised order independence. A paid period wins because the runner has been charged.
- **How to reverse:** Remove the last line of the comparison.
- **Related flag:** none

### StoreKit adapter: status listener and purchase errors (adds to "StoreKit adapter choices")
- **Decision:** The adapter also listens to `Product.SubscriptionInfo.Status.updates` and re-reads the current entitlements on each element. `Product.PurchaseError.productUnavailable` and `.purchaseNotAllowed` are mapped to `EntitlementError.productUnavailable` and the new `EntitlementError.purchasesNotAllowed` (with its own line in `PaywallCopy.message(for:)`); every other StoreKit error is still `storeUnavailable`. `Product.purchase(options:)` is kept because `project.yml` declares a single scene.
- **Why:** An expiry, a billing problem or a revocation reaches a running app through the status sequence, not through `Transaction.updates`; without it Pro stayed unlocked until the next foreground. Telling a runner whose device forbids purchases that "the App Store can't be reached" is not true. All signatures were read from Apple's documentation JSON on 2026-11-29 and the file builds against a stub written from them (scratchpad `ent-review/skcheck`); it has still never met the real SDK.
- **How to reverse:** Delete the `statusListener` task and the `PurchaseError` catch clause.
- **Related flag:** none

## Analytics

### The event vocabulary is closed and finite, and the package can list all of it
- **Decision:** `AnalyticsEvent` has exactly the 18 cases the task names. Payloads are only `Bool`, Core enums (`CameraView`, `CaptureEnvironment`, `RefusalReason`, `MetricID`) and two enums defined in the package (`AnalysisDurationBucket`, `PaywallTrigger`). `AnalyticsEvent` is `CaseIterable`: `allCases` is every case with every payload combination (73 events today). Tests prove the payload rule three ways: reflection over all 73, the payload types read from the enum's source text against an allow-list, and the enum's memory size (under 4 bytes, so no text, floating-point number, integer, date, identifier or reference fits).
- **Why:** Contract C3 says events carry no free text, no metric values and no identifiers. A finite list is the strongest form of that rule, it lets the app show the runner everything that could ever be noted, and it lets every test run over every possible event rather than samples.
- **How to reverse:** Add a case to `AnalyticsEvent`; the compiler then asks for its `Kind`, its `events(of:)` entry and its coding. A payload type outside the allow-list also needs the allow-list in `EventPayloadTests` changed, which is the deliberate speed bump.
- **Related flag:** none

### Stable names are snake_case; payload tokens are the enums' raw values
- **Decision:** `event.name` is the raw value of `AnalyticsEvent.Kind` (`"app_opened"`, `"capture_started"`, ...), the same for every payload of a case. In the log an event is a flat JSON object: `name` plus one key per payload value (`view`, `environment`, `durationBucket`, `reason`, `detailed`, `metric`, `comparable`, `trigger`), each value a JSON boolean or the raw value of its enum. The names, both package enums' raw values and the JSON form are pinned by tests.
- **Why:** "Each has a stable name". Explicit raw values survive a Swift rename. Using Core's raw values (`"S7.ratio"`, `"tooFewSteps"`, `"side"`) reuses keys Core already treats as stable storage keys instead of inventing a second vocabulary.
- **How to reverse:** Names and tokens are part of the log file format: add new ones, never rename. If Core renames a raw value used here, old log lines with the old token become unreadable lines (skipped and counted), nothing worse.
- **Related flag:** none

### A refusal with several reasons is recorded once per reason
- **Decision:** `analysisRefused(RefusalReason)` carries one reason, as the task specifies. `AnalyticsEvent.refusals(for: AnalysisRefusal)` returns one event per reason in order, and `sink.record(contentsOf:)` records them.
- **Why:** `AnalysisRefusal.reasons` is an array; an event must not carry a collection. One event per reason keeps counts per reason exact; the number of refused clips is then not the number of `analysis_refused` events.
- **How to reverse:** Record only `refusal.reasons.first` at the call site if one event per refused clip is preferred.
- **Related flag:** none

### Analysis duration buckets
- **Decision:** `AnalysisDurationBucket`: under 5 s, 5–15 s, 15–30 s, 30–60 s, 60–120 s, 120 s or more; lower bound included, upper excluded. Negative times count as the shortest bucket, a time that is not a number as the longest. The caller measures elapsed time and passes it to `init(seconds:)` or `init(duration:)`; only the bucket is kept.
- **Why:** The task asks for a bucket, not a number. The steps follow what a 10 s clip costs (roughly 600 frames at 60 fps to 2400 at 240 fps of pose estimation). Device time is not a measurement of the runner.
- **How to reverse:** Edit the enum; raw values are tokens in the log, so add cases rather than renaming.
- **Related flag:** none

### Paywall triggers cover the MVP Pro features only
- **Decision:** `PaywallTrigger`: `formDrift`, `raceReport`, `freshVsTired`, `drillLibrary`, `trainingPlan`, `shareCardCustomisation` (the Pro features of contract C7), `settings`, and `other`. No v1.1 triggers (Shoe Test, Patterns, PDF, Coach mode) yet. There is no trigger for capture, onboarding or anything before the first result, and a test keeps it that way.
- **Why:** Analytics may depend on Core only, so it cannot use the Entitlements package's `ProFeature`; the app maps one to the other. `other` keeps the app from being blocked by a missing case. v1.1 items wait for the v1.1 pass (contract A.14). The paywall may never appear during capture or before the first result, so there is nothing to name there.
- **How to reverse:** Add cases (each v1.1 Pro feature should get one in the v1.1 pass).
- **Related flag:** `shoeTest`, `painPatterns`, `pdfReport`, `coachMode` (their triggers are not added yet)

### A stored record adds a time, cut to the whole second
- **Decision:** `LocalAnalyticsSink` keeps `AnalyticsRecord { event, recordedAt }`. `recordedAt` comes from an injected `DateProviding`, is cut down to the whole second, and is written as an ISO 8601 UTC date-time (`"at":"2026-11-29T14:02:11Z"`). The event itself still carries no date.
- **Why:** A local log the runner can read is hard to make sense of without times, and counts per day are the obvious local use. The time is a property of the local record, never of the event, and the record never leaves the device. Whole seconds make memory and disk agree exactly.
- **How to reverse:** Coarsen `AnalyticsRecord.wholeSecond` (to the minute or the day), or drop `recordedAt` and the `at` key. Old lines stay readable if `at` is kept optional.
- **Related flag:** none

### LocalAnalyticsSink is a lock-protected class that writes on the calling thread
- **Decision:** `LocalAnalyticsSink` is a `final class` marked `@unchecked Sendable`; one `NSLock` guards the ring, the failure counter and every file operation. `record` is synchronous: when it returns, the event is in the ring and (if there is a file) on disk. The ring holds this run of the app only; it is not refilled from the file at start. One sink per file.
- **Why:** The task allows a lock or an actor that hops. A lock keeps order exact and tests free of awaits and sleeps; an actor hop would make ordering depend on task scheduling. Events are rare and a line is about 100 bytes, so the write is far below a frame. Verified with the thread sanitizer on Linux.
- **How to reverse:** Wrap the file append in a serial queue or an actor inside `record` if profiling on a device ever shows a hitch; the public API need not change.
- **Related flag:** none

### Log file format, damage tolerance and size limit
- **Decision:** JSON lines, one record per line, keys sorted, oldest first. Lines that cannot be decoded (cut short by a crash, or written by a newer app version) are skipped on read and counted in `AnalyticsStoredLog.unreadableLineCount`; a last line without a newline gets one before the next record is appended. The file is limited to `maximumFileBytes` (default 256 KiB, minimum 1024): an append that takes it past the limit rewrites it, in one atomic step, with the newest lines that fit in half the limit. The in-memory ring defaults to 200 events (minimum 1).
- **Why:** "Bounded" should hold for the file too: an append-only file would grow for the life of the install. Dropping the oldest lines in bulk keeps appends cheap. Skipping instead of failing means one bad line never hides the rest from the runner.
- **How to reverse:** Pass a larger `maximumFileBytes` or `capacity` at the composition root.
- **Related flag:** none

### The log file is kept out of device backups; a log that cannot be kept local is not kept
- **Decision:** On iOS and watchOS the file is flagged `isExcludedFromBackup` when it is created and again after every rewrite (an atomic rewrite makes a new file). If the flag cannot be set, the file is removed and the write counts as failed. The data-protection class is left at the app's default.
- **Why:** "Nothing is ever sent anywhere": a device backup may be stored in iCloud. The default protection class is kept so that an event noted while the phone is locked (analysis finishing in the background) can still be written. This code is behind `#if os(iOS) || os(watchOS)` and is not compiled or tested on Linux.
- **How to reverse:** Remove the `#if` block in `AnalyticsLogFile.replaceContents`. For a stricter protection class pass write options there.
- **Related flag:** none (interacts with `continuedBackgroundProcessing`)

### What counts as a log file, and what happens when it is not one
- **Decision:** `fileURL` is the file itself. A URL that is not a file URL is ignored (memory only). A URL that names a folder (trailing slash, or a folder exists there) is never written to, read, or removed: file operations throw `AnalyticsLogError.notAFile`. `init(capacity:directory:...)` is the convenience for "put it in this folder" and uses the name `analytics-events.jsonl`. The log is read through a file handle, never by handing the URL to a type that would also load a remote one. `record` never throws: failed writes are counted in `fileWriteFailureCount` and the event stays in memory. `clear()` empties memory first and throws if the file could not be removed.
- **Why:** The task says "under an injected URL", which can be read as a file or a folder, so both spellings are offered and the dangerous mix-up (handing the Application Support folder to something that later removes "its file") cannot delete anything. A cleared log that is still on disk must not be reported as cleared.
- **How to reverse:** n/a (these are safety rails); relax `AnalyticsLogFile.fileExists()` if a folder URL should ever be accepted.
- **Related flag:** none

### Which sink the app uses, and "delete everything", are the app's decisions
- **Decision:** The package only provides the sinks. `NoOpAnalyticsSink` (also `.noOp`) is the default per contract C3; nothing in the package chooses `LocalAnalyticsSink` or a file location. `Store.DataEraser` does not know about the log, so the composition root must call `LocalAnalyticsSink.clear()` as part of "delete everything", and decide whether the log belongs in the data export.
- **Why:** Analytics may depend on Core only, and Core has no flag for a local activity log. Keeping the choice at the composition root keeps the default at "record nothing".
- **How to reverse:** Add a `FeatureFlag` (Core) or a setting for the local log and switch on it where the sink is created.
- **Related flag:** none today (a `localActivityLog`-style flag would be a Core request if the app wants one)

### The no-network scan covers the whole package and more than the five named symbols
- **Decision:** `SourceScanTests` scans every Swift file under `Sources` (comments included, ignoring case) for the five symbols the task names, plus a wider list (more of the Network framework, the Core Foundation networking layer, sockets, web views, peer-to-peer, iCloud, the Watch link, other URL schemes), restricts imports in `Sources` to `Core` and `Foundation`, bans one-step "contents of URL" loaders in `Sources`, and applies the symbol scan to `Tests` and `Package.swift` too. The symbols are spelled in pieces in the test file so that it passes its own scan and any repo-wide one. The scan skips only when the checkout is not on the test machine's disk.
- **Why:** Contract C3: "No sink may use the network." A scan that only looked for five strings would miss most other ways out; an import allow-list catches the framework however the import is written.
- **How to reverse:** Trim `NetworkSymbolScan.further`, or drop `testTestsAndManifestAreFreeOfNetworkingSymbolsToo` if a test ever legitimately needs one of the strings.
- **Related flag:** none

### (Review) The paywall payload enum is named `AnalyticsPaywallTrigger`
- **Decision:** The enum the entry "Paywall triggers cover the MVP Pro features only" calls `PaywallTrigger` is now `AnalyticsPaywallTrigger` (file `Events/AnalyticsPaywallTrigger.swift`). The case label `paywallShown(trigger:)`, the JSON key `trigger` and every token are unchanged, so the log format is the same. A test pins the list of public top-level type names and requires each to carry the package's name.
- **Why:** The Entitlements package already has a public `PaywallTrigger` (the one that carries the tapped `AppFeature`). The app imports both packages; two public types with one name compile alone and make every unqualified use in the app ambiguous (contract B6 states this rule for Core; the reason is the same for any two packages).
- **How to reverse:** Rename the type back and qualify every use in the app as `Analytics.PaywallTrigger` / `Entitlements.PaywallTrigger`.
- **Related flag:** none

### (Review) A symbolic link at the log URL is refused, like a folder
- **Decision:** When the last path component of the log URL is a symbolic link (to a file, to a folder, or to nothing), nothing is written, read or removed: `AnalyticsLogError.notAFile`. Links further up the path are followed as usual.
- **Why:** Through a link, appends landed in the link's target, the first trim replaced the link with a new file and left the target (with the older events) behind, and `clear()` removed only the link. Events then outlived "clear", which the runner is promised does not happen. Refusing is the more privacy-preserving reading, and it also keeps the sink from writing or deleting outside the place it was given.
- **How to reverse:** Remove the `destinationOfSymbolicLink` guard in `AnalyticsLogFile.fileExists()`.
- **Related flag:** none

### (Review) A log line is readable only if its date-time is exactly in the written form
- **Decision:** `AnalyticsRecord` decodes `at` only when writing the decoded date again gives the same text (`yyyy-MM-ddTHH:mm:ssZ`, UTC, whole seconds, years 1 to 4001). Offsets, fractions of a second, dates that do not exist and text after the date-time make the line an unreadable line (counted, left in place).
- **Why:** The platform parser accepted all of those on Linux (for example `2026-02-30T00:00:00Z` and `2026-11-29T14:02:11Zjunk`), and how forgiving it is can differ between Foundation implementations. This package never writes such a line, so being strict loses nothing and makes "readable" mean the same thing on every platform.
- **How to reverse:** Remove the second `guard` in `AnalyticsRecord.init(from:)`.
- **Related flag:** none

### (Review) Backup exclusion is a request to the system, not a guarantee; the folder is the app's choice
- **Decision:** This amends the entry "The log file is kept out of device backups". The code is unchanged (it is the call Apple's article "Optimizing Your App's Data for iCloud Backup" shows), but the documentation no longer says the file is kept out of backups. It says the file is flagged, and tells the app to keep the log in its Caches folder where staying out of backups matters.
- **Why:** Apple's documentation: the flag "exists only to provide guidance to the system ... it's not a mechanism to guarantee those items never appear in a backup or on a restored device", while `tmp` and `Library/Caches` are left out of iCloud Backup by default. Caches can be emptied by the system; for an activity log that costs nothing. The package cannot choose the folder (it gets a URL), so this is a wiring decision for the composition root and a line for PRIVACY.md.
- **How to reverse:** n/a (documentation and guidance only).
- **Related flag:** none

### (Review) `deleteAllCompleted` and `clear()`: clear is the last step
- **Decision:** Documented on the event and on `LocalAnalyticsSink.clear()`: with a local sink, note `.deleteAllCompleted` before `clear()` or not at all. A test shows both orders.
- **Why:** The sink stays usable after `clear()`, so an event noted afterwards starts a new log file, and "delete everything" would leave a file with one dated line behind.
- **How to reverse:** n/a (guidance; the app could also swap in a `NoOpAnalyticsSink` after deleting).
- **Related flag:** none

## WatchBridge

### The MVP has the vocabulary and two transports, and no code against Apple's Watch link
- **Decision:** The package holds `WatchMessage`, `WatchEnvelope` (with its coding), the `WatchTransport` protocol, `LoopbackWatchTransport` (tests and the simulator) and `UnavailableWatchTransport` (the MVP default). No source file imports or names a Watch framework; a test scans for that. Everything compiles and is tested on Linux; there is no `#if` in the sources.
- **Why:** The watchOS app is v1.1 (spec §2.3). Fixing the messages now lets CaptureKit and the app be written against a stable interface, and the adapter can be added later without changing callers.
- **How to reverse:** In the v1.1 pass add an iOS/watchOS-only adapter that conforms to `WatchTransport`, sends `envelope.encodedPropertyList()` and feeds `WatchEnvelope.decode(propertyList:)` into `incoming`. Relax the two scan tests that forbid the framework names and conditional compilation.
- **Related flag:** `watchCompanion`

### The Watch link stays behind `watchCompanion` through one gate
- **Decision:** `WatchTransportGate.transport(flags:whenAllowed:)` returns the offered transport only when `watchCompanion` is on, otherwise `UnavailableWatchTransport`; the offered transport is not even created while the flag is off. The composition root should get its transport there.
- **Why:** Contract A.14: v1.1 items are always behind their flag, off by default. One function is harder to forget than a check at each call site.
- **How to reverse:** Construct a transport directly; nothing else depends on the gate.
- **Related flag:** `watchCompanion`

### Wire form, schema version 1
- **Decision:** An envelope is a JSON object `{"schemaVersion":1,"id":"<UUID>","sentAt":<seconds>,"message":{"kind":…}}`. A message is its `kind` token plus exactly one payload key: `command`, `state`, `checkpoint` or `sample`. `sentAt` is seconds since 2001-01-01T00:00:00Z as a number. A missing value has no key; there are no nulls. `encodedData()` is UTF-8 JSON with sorted keys. Enum raw values are the tokens. The exact bytes are pinned by tests.
- **Why:** With only strings, numbers, booleans, lists and objects, the same form is valid JSON and a valid property list, so one `encode(to:)`/`init(from:)` pair serves both. Seconds since the reference date is what a `Date` stores, so a time arrives bit for bit. Sorted keys make equal envelopes equal bytes.
- **How to reverse:** Any change to the layout or to the meaning of a field needs a new `schemaVersion` and a reader for the old one. Adding a token or an optional key does not (see the next entry).
- **Related flag:** `watchCompanion`

### What a reader refuses and what it tolerates
- **Decision:** `schemaVersion` is read first; a version outside `supportedSchemaVersions` (today `1...1`) is refused with `unsupportedSchemaVersion` and nothing else is examined. An unknown message kind is `unknownMessageKind`; an unknown command, phase or checkpoint is `unknownValue(field:value:)`; a missing or mistyped field is `malformed(path:)`. Keys the build does not know are ignored. `decode(data:)` and `decode(propertyList:)` are declared `throws(WatchCodingError)`, so "typed error" is checked by the compiler. Tokens carried in errors are cut to 64 characters. A refused envelope is never partly used.
- **Why:** The task: unknown version or unknown message "fails with a typed error, never a crash". The iPhone and Watch apps are separate binaries that can be on different builds for a while. Ignoring unknown keys lets a newer build add an optional field without breaking an older one; refusing unknown tokens stops an older build from acting on something it does not understand.
- **How to reverse:** To make additions breaking, bump `currentSchemaVersion` with every addition. To be stricter about unknown keys, check `container.allKeys` in each `init(from:)`.
- **Related flag:** `watchCompanion`

### The dictionary form is written by the property-list encoder and read through the JSON reader
- **Decision:** `encodedPropertyList()` runs `PropertyListEncoder` (binary) and reads the result back with `PropertyListSerialization`. `decode(propertyList:)` checks `JSONSerialization.isValidJSONObject`, turns the dictionary into JSON and calls `decode(data:)`. A dictionary holding a date, raw bytes, a number that is not finite or any other object is refused with `invalidPropertyList`.
- **Why:** The first version built the dictionary by parsing the JSON form with `JSONSerialization`. On Linux that reader holds long decimals (e.g. 0.30000000000000004) in a decimal number type, which was then written into a property list one unit in the last place off (0.3000000000000001); the round-trip test caught it. The property-list encoder keeps every `Double` as the 8-byte value it is. On the reading side JSON is the lenient, well-defined path (a whole number may arrive as an integer where a decimal number is expected), and the validity check is what keeps the serializer from being handed something it would trap on.
- **How to reverse:** Replace both functions with hand-written conversions, or with `PropertyListDecoder` on the reading side once its number coercion has been checked on Apple platforms. The tests in `WatchMessageRoundTripTests` hold for any correct implementation.
- **Related flag:** `watchCompanion`

### Capture phases are CaptureKit's flow states plus `inactive`
- **Decision:** `WatchCapturePhase` is `inactive, setup, calibrating, armed, recording, reviewing`. The five capture phases are the states of contract B5's `CaptureFlow`; `inactive` means the iPhone is not on the capture screen. The app translates `CaptureFlow`'s state into this enum.
- **Why:** WatchBridge may depend on Core only (contract B2), so it cannot use CaptureKit's type. Without `inactive` the Watch would keep showing the last phase after the capture screen closed.
- **How to reverse:** If the phase type moves to Core, replace this enum with it and keep the tokens.
- **Related flag:** `watchCompanion`

### Which command applies in which phase is the iPhone's decision
- **Decision:** `WatchRemoteCommand` is `arm, start, stop, cancel` with no table of valid phases in this package. The iPhone's capture flow ignores a command that does not apply.
- **Why:** The transition rules live in CaptureKit's `CaptureFlow`; a second copy here could disagree with it.
- **How to reverse:** Add the set of accepted commands to `WatchCaptureState` (an optional key, no version bump) so the Watch can disable buttons from the iPhone's own answer.
- **Related flag:** `watchCompanion`

### The readiness summary is a verdict, two counts and up to eight opaque check identifiers
- **Decision:** `WatchReadinessSummary { isReady, passedCheckCount, totalCheckCount, blockingCheckIDs }`. `blockingCheckIDs` are the raw values of CaptureKit's live-check identifiers, most important first, at most 8 of at most 64 characters. Values that contradict each other are repaired, on creation and on arrival alike: counts below zero become zero, passed is capped at total, and a summary that lists a blocking check is never ready. `isReady` may be true while a check fails (an advisory check).
- **Why:** "captureState(phase + readiness summary)". The list of live checks was in the part of the spec that never arrived and belongs to CaptureKit, so this package carries identifiers without knowing them. When the flag and the list disagree, "not ready" is the safe reading.
- **How to reverse:** Replace the strings with a typed identifier once Core has one. The limits are constants on the type.
- **Related flag:** `watchCompanion`

### Checkpoint kinds and their taps are a reading of "checkpoint haptics"
- **Decision:** `WatchCheckpointKind` is `calibrationComplete, armed, recordingStarted, recordingStopped, captureCancelled, analysisFinished, formCheck`. Each has a `WatchHapticStyle` (`success, success, start, stop, failure, notification, notification`), named after the watchOS system taps so the Watch app maps them one to one. `analysisFinished` is a neutral tap because the analysis may end in a refusal.
- **Why:** Spec §2.3 says only "watchOS app (remote, live form page, checkpoint haptics)"; the section that defined the checkpoints never arrived. Two readings are plausible: the steps of a capture, felt by a runner who cannot see the phone, and reminders during a run. The six capture steps cover the first; `formCheck` is one case for the second.
- **How to reverse:** Add or stop sending cases. A build that does not know a token refuses that one message with `unknownValue`, nothing worse. The mapping to taps is one switch.
- **Related flag:** `watchCompanion`

### A live form sample is three optional values in Core's units, and is never stored
- **Decision:** `LiveFormSample` carries cadence (spm), ground contact time (ms) and vertical oscillation (cm), each optional, the units of Core's W1–W3. A value that is not finite or is below zero is dropped to `nil`, on creation and on arrival. Zero is kept. Plausibility is not judged here. The message may travel in either direction. The package keeps no sample.
- **Why:** Contract B3 fixes the units. Dropping what cannot be a measurement follows the honesty rule (hide rather than guess). These readings come from the Watch's sensors, so they are shown and forgotten: nothing here persists or syncs them (spec §1, guideline 5.1.3(ii)).
- **How to reverse:** Add fields as optional keys. If samples must ever be kept, that belongs in Store with `RecordKind.watchMetricCache`, which never syncs.
- **Related flag:** `watchCompanion`

### Messages expire: commands and checkpoints after 5 s, live readings after 10 s, capture state never
- **Decision:** `WatchFreshnessPolicy.isFresh(_:at:)` is true when the receiver's clock and `sentAt` differ by no more than the lifetime of the message kind, in either direction. Capture state has no lifetime (the newest one wins). The receiver is expected to ask before acting; the policy is not applied inside the transports.
- **Why:** A link may deliver late. A `start` that arrives half a minute late must not begin a recording. Judging both directions means a message stamped far in the future is not trusted either. The cost: remote commands are ignored while the two clocks disagree by more than 5 s. A paired Watch takes its time from the iPhone, so that is rare, and ignoring a command is the safe failure.
- **How to reverse:** Pass other lifetimes at the composition root, or do not consult the policy.
- **Related flag:** `watchCompanion`

### `WatchTransport` has one incoming stream with one reader, and `send` throws
- **Decision:** `incoming` is an `AsyncStream<WatchEnvelope>` per endpoint, meant for a single reading task. `isReachable` is a synchronous property. `send` is `async throws` and throws `WatchTransportError` (`unavailable`, `notReachable`, `closed`, `receiverBackedUp`); it is not declared with a typed throw. A convenience `send(_:id:clock:)` stamps the envelope from an injected `DateProviding`.
- **Why:** The task names "send, incoming AsyncStream, isReachable". One buffered stream lets a test send first and read afterwards, which a fan-out to subscribers would not. Leaving `send` untyped keeps room for the errors the real link will report.
- **How to reverse:** If several parts of the app must listen, put a router on top that reads `incoming` once and fans out by `message.kind`.
- **Related flag:** `watchCompanion`

### The loopback link is bounded, symmetric and never drops silently
- **Decision:** `LoopbackWatchTransport.makePair(isReachable:bufferLimit:)` returns `(phone:, watch:)`. Each inbox holds 1024 unread envelopes by default; when it is full the sender gets `receiverBackedUp` and the envelope is not delivered. `setReachable(_:)` takes the link down or up for both ends; while down, `send` throws `notReachable` and nothing is queued. `close()` ends both streams for good. When both endpoints are released, waiting readers are let go. Envelopes are delivered as values, not through the wire form.
- **Why:** "Pairs two endpoints, for tests and the simulator." A bounded inbox cannot grow without limit in a simulator session nobody reads, and an error is more honest than losing a message. The state is two flags behind one `NSLock` (the one `@unchecked Sendable` in the package), checked with the thread sanitizer on Linux.
- **How to reverse:** Pass a larger `bufferLimit`; to imitate queued delivery, add a queue in `LoopbackLink`.
- **Related flag:** `watchCompanion`

### A payload over 64 KiB is refused unread
- **Decision:** `decode(data:)` refuses data longer than `WatchEnvelope.maximumEncodedBytes` (65 536) with `payloadTooLarge`. A real envelope is under 2 KB.
- **Why:** Bounds the work done on anything that is plainly not one of our messages.
- **How to reverse:** Raise the constant if a future message carries a batch.
- **Related flag:** none

### The package has no text for the runner
- **Decision:** No labels, symbols or sentences for phases, readiness or checkpoints are defined here. Texts inside `WatchCodingError` are for logs and tests. A test runs `CopySafety` over every source file, comments included.
- **Why:** The task is the vocabulary and the transports. The Watch screens are v1.1 and their copy belongs with them, where "every status has a text label and an SF Symbol" (contract A.11) must be met.
- **How to reverse:** Add a copy file in the v1.1 pass and lint it with `CopySafety`.
- **Related flag:** `watchCompanion`

### Typed throws are used for the coding functions
- **Decision:** `encodedData()`, `encodedPropertyList()`, `decode(data:)`, `decode(propertyList:)` and the internal decoding helpers are declared `throws(WatchCodingError)`.
- **Why:** It makes "fails with a typed error" a compile-time fact. Typed throws are part of Swift 6.0 (contract A.5 allows 6.0 features). Built here with Swift 6.4.3 only; not compiled with an older 6.x compiler.
- **How to reverse:** Remove the type from the four signatures and the helpers; callers that switch on the error then need a cast.
- **Related flag:** none
