# Development

This guide covers local setup, build/test commands, coding standards, CI expectations, and common troubleshooting.

## Requirements

* macOS with current Xcode support for the repo's configured Xcode version.
* Xcode version and simulator runtime configured in `.github/ci-config.env` (single source of truth for CI and release tooling).
* iOS Simulator runtime for iOS 26 or later.
* Swift 6.4 toolchain.
* Homebrew for optional tools such as SwiftLint and actionlint.

`run_tests.sh` and `run_ui_tests.sh` auto-detect the newest available `iPhone * Pro` simulator locally unless `DESTINATION` is set. CI defaults are configured in `.github/ci-config.env`.

## Setup

From the repository root:

```bash
xcodebuild -version
xcodebuild -project Hackers.xcodeproj -scheme Hackers -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build
```

If the simulator is missing or stale, compare your environment with the CI setup script:

```bash
scripts/ci/setup-xcode-simulator.sh
```

That script reads `.github/ci-config.env` (unless `CI_XCODE_VERSION`, `CI_IOS_RUNTIME_VERSION`, or `CI_DEVICE_NAME` explicitly overrides it), selects/prints Xcode, runs first launch setup, builds UI tests when `--prepare-ui-tests` is passed, and creates/boots the simulator. CI build and test commands use the selected simulator's UDID so another installed runtime with the same device name cannot be selected accidentally.

When multiple Xcode versions are installed locally, run the setup script (or set `DEVELOPER_DIR` to the selected Xcode's Developer directory) before invoking the bare `xcodebuild` commands below.

## Build

Run all `xcodebuild` commands from the repository root.

```bash
xcodebuild -project Hackers.xcodeproj -scheme Hackers -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build
```

Clean build:

```bash
xcodebuild clean build -project Hackers.xcodeproj -scheme Hackers -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

Quick build status check:

```bash
set -o pipefail
xcodebuild build \
  -project Hackers.xcodeproj \
  -scheme Hackers \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  2>&1 | tee /tmp/hackers-build.log
```

The `pipefail` setting preserves the `xcodebuild` exit status when output is piped.

## Test

Use the project test runner:

```bash
./run_tests.sh
```

The runner requires a successful `xcodebuild` exit and a positive executed-test summary. Its offline regression harness covers failure markers, misleading success summaries, crashes, and interruption:

```bash
bash scripts/tests/run-tests-harness-tests.sh
```

Verbose:

```bash
./run_tests.sh -v
```

Specific modules:

```bash
./run_tests.sh Domain
./run_tests.sh Feed Comments Settings
```

All modules live under `Packages/Package.swift` and run in a single
`HackersPackages-Package` invocation while preserving the requested test filters.

Do not use `swift test` as the project validation command. Packages target iOS and use iOS-only APIs, so tests must run through Xcode with an iOS Simulator destination.

## UI Tests And Screenshots

UI smoke tests cover feed launch and settings, browser media autoplay blocking, sheet gestures, WebKit edge swipes, thread collapse, and comment reply/draft posting. Run them with

```bash
./run_ui_tests.sh smoke
```

To diagnose one case, use its exact identifier from the full manifest.

```bash
./run_ui_tests.sh single CommentingUITests/testComposerReplyDraftAndPosting
```

**UI Tests workflow (`.github/workflows/ui.yml`)** runs post-merge smoke tests on `master` whenever UI-impacting paths change (coalescing bursts with `cancel-in-progress: false`), and supports manual `workflow_dispatch` for `smoke`, `full` (`shard1` + `shard2`), `single`, or `adaptive`. On fresh GitHub iOS 27.2 simulators, setup watches for wallpaper generation to finish because it stalls XCTest after boot. Manual and release dispatches default to `retry: false` so release evidence is clean.

Use native XCTest waits for interaction and disappearance. Use geometry checks for actual layout requirements. A polling deadline cannot interrupt an in-flight accessibility query, so the runner also enables Xcode’s five-minute per-test execution allowance.

Nightly validation runs every functional UI test, explicitly excluding screenshot generation:

```bash
./run_ui_tests.sh full
```

UI tests write result bundles under `artifacts/xcresults` by default, then verify that the bundle contains exactly the requested test manifest. All modes use explicit `-only-testing` selectors, so screenshot generation and newly added test classes cannot enter a functional run accidentally. Keep the fully qualified manifests in `run_ui_tests.sh` in the same order as the test methods across the listed functional and adaptive (`FoldContinuityUITests`) test source files; the runner fails before building if the class or method inventory drifts. It uses `DESTINATION` when set, otherwise a CI simulator selected by `CI_DEVICE_UDID` or `CI_DESTINATION`, and finally the newest available local `iPhone * Pro` simulator (falling back to `iPhone 17 Pro`). Prefer functional UI tests for complex features. Preserve the `.xcresult` bundle and record the exact command, destination, fixture configuration, and selected tests so the run can be verified and repeated.

UI tests should use the deterministic fixture layer under `App/UITesting`, not live Hacker News or Algolia. `UITestingBootstrap.swift` owns launch parsing and dependency wiring, while fixture data, fake services, and article fixtures live in focused companion files. `HACKERS_UI_TESTING=1` is the sole opt-in and installs dependency overrides for posts, comments, public profiles, search, settings, authentication, bookmarks, read state, history, voting, and article content. History fixtures normally stay in memory; passing a `UITEST_HISTORY_STORAGE` UUID makes them persist in an isolated Application Support file so a UI test can relaunch and verify saved history. It also selects the shared automation runtime policy, which disables nondeterministic system behavior such as review prompts and credential AutoFill without threading test flags through feature initializers. Invalid values and incompatible route options fail at launch rather than silently falling back.

The typed launch contract is:

* `HACKERS_UI_FIXTURE_PROFILE`: `functional`, `marketing`, or `stress`; defaults to `functional`.
* `HACKERS_UI_BROWSER_MODE`: `custom` or `inApp`; system-browser automation is unsupported.
* `HACKERS_UI_SAFARI_READER_MODE`: set to `1` to start with Reader enabled. The settings test starts with Reader off and changes it through the app. Safari article tests serve HTML from the test runner over loopback.
* `HACKERS_UI_ROUTE`: `feed`, `comments`, or `story`.
* `HACKERS_UI_POST_ID`: required for `comments` and `story`; rejected for `feed`.
* `HACKERS_UI_STORY_PRESENTATION`: `collapsedBrowser` or `expandedComments`; accepted only for `story` and defaults to `collapsedBrowser`.
* `HACKERS_UI_ARTICLE_SOURCE`: `fixture` or `live`; defaults to `fixture`.
* `HACKERS_UI_READ_POSTS`: `show`, `dim` (default), or `hide` for read-state display coverage.
* `HACKERS_UI_DIM_READ_POSTS`: legacy `1` or `0` override (mutually exclusive with `HACKERS_UI_READ_POSTS`) to test migration from the old `DimReadPosts` preference.
* `HACKERS_UI_READ_POST_IDS`: comma-separated post IDs to pre-mark as read.
* `HACKERS_UI_SHOW_THUMBNAILS`: set to `1` or `0`.
* `HACKERS_UI_MEDIA_PLAYBACK`: `standard` or `autoplayFixture`; the latter enables the deterministic local media fixture used by browser autoplay regression tests.
* `HACKERS_UI_AUTHENTICATED`: set to `1` or `0` to launch with the deterministic authenticated session fixture.
* `HACKERS_UI_COMMENTING_ENABLED`: set to `1` or `0`; defaults to `0` and gates the commenting feature surface in UI tests.
* `HACKERS_UI_FAIL_FIRST_COMMENT_LOAD`: set to `1` to send the Swift 6.2 fixture through the real item reader and interrupt its first request for page two.
* `HACKERS_UI_COMMENT_SUBMISSION`: `success`, `delayedSuccess`, `failure`, or `outcomeUnknown`; defaults to `success` and only has effect when commenting is enabled.

Only keys defined by the shared launch contract are accepted once UI testing is enabled. Functional tests use the `functional` profile, screenshot staging uses `marketing`, and oversized/scroll coverage opts into `stress`. Direct routes must refer to a post in the selected profile. A story route cannot use the in-app browser, and fixture article mode fails closed if the selected post has no local article. The standard release and DEBUG runtime policies enable commenting, with a DEBUG-only `disableCommenting` launch argument to opt out locally (non-persisting, absent from release builds, ignored when typed UI testing is active); the typed UI-testing automation policy still defaults commenting off and requires `HACKERS_UI_COMMENTING_ENABLED=1`.

Functional scenarios are grouped into feed/settings, browser/comments, and navigation/comments classes. Reuse `HackersUITestCase` for typed launch configuration, semantic selectors, rendered visibility assertions, gestures, and failure diagnostics; keep scenario-specific expectations in the owning test class. Screenshot staging intentionally retains its stricter capture-specific visibility rules.

Use `AccessibilityIdentifier` and `UITestFixtureReference` from `Shared` in both app code and tests instead of duplicating identifier strings or fixture IDs. Add new identifiers with the same stable, domain-specific naming style without changing existing values. An element's presence in the accessibility hierarchy is not proof that it is visible: require hittability for interactive controls, resolve and retain the exact stable candidate when identifiers are duplicated, and verify stable containment or meaningful intersection with the relevant viewport for rendered content. Geometry alone does not detect arbitrary occlusion. For overlapping presentations, move the UI into a state where the content is unobscured and assert the state-specific chrome as well as the content. For a pixel-level visual claim, reproduce and inspect a screenshot of the same state.

App Store screenshots are generated through fastlane:

```bash
fastlane ios screenshots
```

The screenshot class is a manual generation workflow and is excluded from both `smoke` and `full`. Its assertions only stage each intended screen before capture; it is not a functional or visual-regression suite. The lane uses the deterministic `marketing` profile, including locally rendered article HTML in the same browser web view used by its controls, then generates iPhone and iPad captures in light and dark appearances. It accepts only the exact raw and framed files under each appearance's `en-US` directory, validates PNG dimensions and portrait orientation, rejects duplicate names and duplicate captures within an appearance, confirms light and dark output differ, and writes a browsable summary under `artifacts/screenshots`. Keep fixture content stable and use descriptive snapshot names with numeric ordering.

## Test Layout

All local modules live under `Packages/Package.swift` with tests beside each target (`Packages/<Module>/Tests/<Module>Tests/` and `Packages/Features/<Feature>/Tests/<Feature>Tests/`), executed in a single `HackersPackages-Package` build alongside app-hosted `HackersAppTests` (`HackersAppTests/`) via `./run_tests.sh` (or `./run_tests.sh App` for app-hosted tests only).

Use Swift Testing (`import Testing`, `@Suite`, `@Test`) for unit, ViewModel, repository, routing, and app-hosted `App/` tests (`NavigationStore`, `PostCommentsSheetPresentation`, `ReplyInbox`, `ProfileModel`, `BrowserController`), and reserve `HackersUITests` for real end-to-end OS/UIKit flows (gestures, Safari, sheets, keyboard, real navigation). Keep `run_ui_tests.sh`'s manifests in source order.

## Coding Standards

Keep changes consistent with the existing Swift 6.4 codebase:

* Prefer small, focused types over broad utility objects.
* Use `async`/`await` for new asynchronous code.
* Keep UI-facing types and mutations on the main actor.
* Prefer initializer injection for ViewModels and services.
* Keep `DependencyContainer.shared` use near app/feature composition.
* Keep Domain models and protocols free of unnecessary UI dependencies.
* Use existing DesignSystem components before adding new visual primitives.
* Do not introduce new package dependencies unless the benefit is clear and the scope is narrow.
* Keep comments sparse and useful; explain non-obvious decisions, not mechanics.

## SwiftLint

CI runs SwiftLint. Locally:

```bash
swiftlint lint --config .swiftlint.yml
```

Install when needed:

```bash
brew install swiftlint
```

Some existing warnings are non-blocking; do not expand unrelated lint cleanup into feature work unless asked.

## CI

PR CI runs two jobs on PRs and pushes to `master`:
* `lint` (`ubuntu-latest`): verifies `Packages/Package.resolved` vs Xcode workspace pins, validates the `run_ui_tests.sh` manifests, runs script/verifier/release helper tests, and runs SwiftLint via `ghcr.io/realm/swiftlint:0.65.0`.
* `test` (`xcode-27`): selects Xcode 27.3 and resolves the `iPhone 18 Pro` simulator UDID (`--unit-tests`), compiles the app, extensions, and `HackersUITests` via `build-for-testing`, and runs all package unit tests in one `HackersPackages-Package` invocation (`./run_tests.sh -v`).

UI validation (`ui.yml`) runs post-merge on `master` when UI-impacting paths change (smoke suite, `cancel-in-progress: false`) and on demand via `workflow_dispatch` (`smoke`, sharded `full`, `single`, or `adaptive`).

Release workflows (`release-testflight.yml` and `release-appstore.yml`) run on `macos-26` for non-compiling operations (`local_ipa_asset`, `distribute_existing`, App Store review submission) and `xcode-27` only when archiving from source.

Primary workflows:

* `.github/workflows/pr.yml`
  * Runs on PRs and pushes to `master` (and manual dispatch). Checks: `lint` and `test`.
* `.github/workflows/ui.yml`
  * Runs post-merge UI smoke on `master` UI changes and on-demand `smoke` / sharded `full` / `single` / `adaptive` suites.
* `.github/workflows/release-testflight.yml`
  * Protected TestFlight release workflow.
* `.github/workflows/release-appstore.yml`
  * Protected App Store submission workflow. Human review and environment approval remain required.

Actions are pinned by commit SHA and the repository requires SHA pinning for Actions.

## Dependabot

Dependabot is configured for:

* GitHub Actions
* Bundler/fastlane
* Swift dependencies grouped by name across the Xcode project and local packages

`Packages/Package.swift` declares `SwiftSoup` directly. After updating `Packages/Package.resolved`, run `python3 scripts/ci/swiftsoup-pins.py --sync` to keep `Hackers.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved` aligned. CI runs the same check without `--sync` before linting.

Review dependency updates through PR checks. GitHub Actions updates must preserve SHA pinning. Bundler and fastlane updates deserve release-flow scrutiny because fastlane, Xcode, signing, and App Store Connect behavior are tightly coupled. Swift package updates should run the affected package tests, and parser/networking dependency updates should run the full test runner because Hacker News markup and HTTP behavior are high-risk integration points.

## Troubleshooting

If builds fail due to missing simulators:

```bash
scripts/ci/setup-xcode-simulator.sh
xcrun simctl list devices available
xcrun simctl list runtimes
```

If package tests fail only through `swift test`, rerun with `./run_tests.sh`; `swift test` is not the supported validation path.

If CI fails but local builds pass, inspect uploaded diagnostics:

* xcodebuild logs
* `.xcresult` bundles
* simulator diagnostics

If release signing or upload fails, use [Release Process](./release-process.md) and inspect `testflight-artifacts` before changing secrets or signing assets.
