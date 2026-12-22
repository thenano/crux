# Crux — rules

Plan: [PLAN.md](PLAN.md). Designs: [design/screens.html](design/screens.html). Logo: [design/logo.html](design/logo.html). Breaking a rule = not done.

## Writing
- Terse. Minimal words. Say each thing once; link instead of repeating.

## Latest tech
- Current stable Xcode, Swift 6 mode (strict concurrency), latest iOS SDK and deployment target.
- Check official docs for current APIs before writing code; don't trust memory.
- First-party only: SwiftUI, `@Observable`, SwiftData, Swift Testing, Foundation Models, App Intents, ActivityKit, EventKit, HealthKit, CloudKit, CryptoKit, Swift Charts.
- No Combine, `ObservableObject`, UIKit (unless unavoidable), XCTest unit tests.
- New dependency needs a reason in PLAN.md. Default: no.
- Deprecation warnings = errors. Re-check versions each milestone.

## Tests
- 100% line coverage; `scripts/check.sh` (pre-push + Xcode Cloud) fails below. Exclusions only in `coverage-exclusions.txt`.
- Pyramid: ~80% unit, ~15% integration (in-memory SwiftData, faked adapters/AI), ~5% XCUITest (critical flows only).
- Hard to unit-test → refactor, don't UI-test.
- Inject clock, calendar, RNG, network. Unit tests never touch I/O.
- Bugs: failing test first.
- Save full test output to a file on first run.

## Design
- One primary action per screen. Any log ≤ 3 taps; zero-typing path always (prefill, tap, voice, photo).
- Dark-first, tokens from `design/screens.html` only. Targets ≥ 44pt, ≥ 64pt in workout.
- Type: Avenir Next via `Font.crux`. Titles, headings, buttons and chips read lowercase; names, sentences and the user's words don't.
- Buttons: one lime `.primary` per screen; `.secondary`, `.quiet`, `.pill` for the rest. Teal = rehab, purple = cycle, coral = alert, blue = rest.
- Icons: SF Symbols only, plus Today's climber (`design/brand/climber.svg`). No emoji in UI (exception: post-session feel scale). Secondary inputs (mic, camera) = icon buttons.
- Dynamic Type + VoiceOver everywhere.
- Nutrition, AI, analytics never block a workout. Nothing to tap mid-set.
- Every new control logs a `UsageEvent` (see PLAN.md › Usage analytics).

## Code
- Layers = targets in `CruxKit/`: `Domain` (pure Swift) ← `Platform` (persistence, Keychain, system adapters) ← `Features` (SwiftUI). Inward deps only.
- Patterns: Strategy (AI, progression), Repository, Adapter (system frameworks), State machine (workout), Command (plan edits, undoable), Specification (exercise filters), Builder (sessions).
- Value types, protocols, actors. No singletons outside composition root.
- AI output untrusted: decode → `PlanEdit` → safety validation → user applies.
- Small units, no dead/commented code.
- After each feature, before push: run `/review` (`.claude/skills/review`).

## Security & data
- Local SwiftData, file protection `.complete`. Sync only to user's CloudKit private DB. No backend, accounts, or trackers. Usage counters stay on-device; leave only via user's share.
- Store minimum: no name/email/birthdate. Sex, weight, cycle only if feature opted in.
- Photo/voice: extract values, discard media.
- Health data never leaves device unless user enables it per provider; send minimal de-identified summary.
- API keys: Keychain, `WhenUnlockedThisDeviceOnly`. Never in logs/SwiftData/UserDefaults.
- No custom crypto. Logs use `.private`.
- Export + delete-all in Settings.
- Data/AI/network change: `/review` security step.
- Signing, bundle IDs, CloudKit, App Store Connect: personal team only, never the company team.

## Commands
- `scripts/check.sh` — lint, test, coverage gate. Logs in `.build-logs/`.
- `scripts/install-hooks.sh` — once per clone.
- `xcrun swift-format format -i -r --configuration .swift-format CruxKit` — fix lint.

## Git
- Commit: one line, lowercase verb ("adds interleaver").
