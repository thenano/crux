# Crux — plan

Climbing-first training planner + workout runner. iPhone. Each user = own install, own data. Rules: [CLAUDE.md](CLAUDE.md).

## Decisions
- **Platform:** iOS native.
- **Storage:** on-device; optional CloudKit private sync. No backend.
- **AI:** rules engine → on-device Foundation Models → optional BYO key / Claude-app handoff.
- **Distribution:** TestFlight → App Store, under a **personal** developer account (see Setup).
- Claude Pro/Max sign-in isn't allowed in third-party apps; hence BYO key or handoff.

## Setup (personal Apple account)
1. Create a new personal Apple Account (personal email).
2. Enroll it in the Apple Developer Program as **Individual** ($99/yr; seller name = your legal name).
3. Xcode → Settings → Accounts: add it alongside the work account; select the personal team in the project. Mac/iCloud login can stay as-is.
4. Bundle ID `com.<personal>.crux`, CloudKit container and App Store Connect app all under the personal team.
5. Testers join via TestFlight with their own Apple Accounts.

6. Xcode Cloud: in Xcode → Integrate → Create Workflow (personal team). Start condition: push to any branch → Test; merge to `main` → Archive → TestFlight. `ci_scripts/ci_post_clone.sh` runs the same gate.

Free (unpaid) team works for early dev on your own phone but lacks TestFlight, CloudKit and 7-day expiry → enroll before M2.

## Domain
- **Profile:** age band, experience, grades, days/hours, locations, equipment; opt-in sex/cycle, weight.
- **Goal:** one primary (e.g. 7b+ by Oct 2027) + any side goals (rehab, back, core, mobility). Type, date, metric, priority.
- **Condition:** injury/pain — region, side, mechanism, pain 0–10, red flags, phase (acute → protected → loading → return → healed).
- **Context:** location + equipment (gym, home board, travel kit, nothing, crag). Switching re-resolves today only.
- **Plan:** macro (to goal) → 3–4 wk blocks + deload → week → session → exercise prescription (sets, reps/time, load, rest, RPE).
- **Exercise:** regions loaded, demand type, equipment, contraindications, video/image, cues, `sided` (runner splits into left/right steps).
- **Equipment:** fixed `Equipment` enum in `Domain`, shipped with the exercise library (each exercise lists what it needs). We maintain it; users can't add items.
- **Location:** user preset = name + equipment toggles from that enum (Home board, Travel kit…). Created in onboarding, edited in Settings › Locations.
- **Fixed lists** (symptoms, feedback): toggles map to engine rules; anything else by voice.
- **Log:** per set (load, reps/time, RPE, pain, skipped); per session (RPE, enjoyment, note).
- **Feedback events:** disliked, too much/little (day/week), pain, no time, travel, goal changed.

## Engines (pure, unit-tested)
1. **Planner** — periodisation per Anderson (4-3-2-1), Bechtel (undulating), López (MaxHangs/IntHangs), Lattice/Tom Randall (repeaters, assessments), Tyler Nelson (isometrics, tendon loading, density/min-edge hangs). Deload every 3–4 wks. Fits requested days/hours; proposes outside them only with consent. Reserves outdoor fun days.
2. **Interleaver** — pairs sets so one exercise's rest holds another with disjoint regions and fitting duration. Neural work (max hangs, limit bouldering) first, paired only with mobility/antagonists.
3. **Progression** — RPE/RIR autoregulation: hit target easily → +2–5% (or −1 mm edge); match → hold; miss/RPE ≥ 9.5 → −5–10%; pain → freeze + rehab. Periodic assessments recalibrate.
4. **Safety filter** — drops/regresses exercises contraindicated by active conditions; re-admits as phase advances. Pain rule: ≤ 3/10 and settled next morning = OK.
5. **Rehab** — templates for pulleys, flexors/lumbricals, elbows, shoulder, low back, knee (Hooper's Beta, MacLeod, Nelson, Schöffl). Red flags → see a professional first. "Not medical advice."
6. **Cycle** (opt-in) — phase from logs or HealthKit; symptom check-in overrides (evidence is individual — McNulty 2020; Sims).
7. **Nutrition** (opt-in) — protein 1.6–2.2 g/kg/day; creatine 3–5 g; collagen + vit C 30–60 min pre-finger session (Shaw/Baar 2017); post-session protein. Timed nudges.
8. **Motivation** — phase messages ("peak week — go crush"), PRs, weekly recap, gentle streaks, goal countdown.

## AI
`PlanAdvisor` strategy → `[PlanEdit]` → safety check → diff → user applies (undoable).
- **Rules:** swaps, volume cuts, pain routing.
- **On-device:** Foundation Models guided generation; parses voice/free text, small edits.
- **Remote (BYO key):** Anthropic (Haiku tweaks, Sonnet replans) or OpenAI-compatible (incl. local Ollama).
- **Handoff:** copy prompt → Claude app → paste JSON back.

## Input
Feedback points (each asks once, no overlap):
- **Set log** (after each set): load, RPE, pain. Pain here is tied to the exercise → 3 questions → rehab starts.
- **Post-session:** feel, volume (too much/right/more). Follow-up on pain reported in session (better/same/worse); else "anything hurt?".
- **Adjust** (Plan tab, any time): dislikes, schedule, travel, goals — chips + voice.

Modes:
- Voice → on-device speech → structured log ("3 at 20 kilos").
- Photo → food only. Not weights: unreliable, the prefilled stepper is faster.
- App Intents/Siri for logging and starting sessions.

## Usage analytics
- On-device counters per button/screen/feature (`UsageEvent`, no health data, no IDs).
- Settings › Share usage stats → share sheet with the aggregate counts. User-initiated only.
- Review each milestone; remove anything rarely used.

## Workout runner
- Step kinds: **timed** (interval timer, audio + haptic cues) or **reps** (target shown, never counted; one tap = done).
- Circuit: a main exercise's rest is a recovery window filled by other steps. Screen shows the current step; a bar shows recovery left for the main one. Filler done early → wait out remaining recovery. No filler → plain rest timer.
- Sided exercises → separate left/right steps.
- No videos mid-workout; they live on Today and Plan (learn before, not during).
- Controls: back, pause (timed) / done (reps), skip.
- Screen stays awake; Live Activity on lock screen.
- Mid-session context switch re-resolves remaining steps.

## Integrations
- EventKit: write blocks to a "Crux" calendar; optional read for free slots.
- Notifications: sessions, nutrition, phase, recap. Minimal by default.
- HealthKit (opt-in): write workouts; read weight, cycle.

## Onboarding
~2 min, chips not typing: goal, grade, date, side goals, pains (body map), days/hours, equipment, opt-ins, AI provider → plan preview → add to calendar.

## Exercise library
Bundled JSON, ~150 exercises incl. mobility/flexibility and rehab, each with video (Lattice, Hooper's Beta, Camp4, López) or image. Separate CI link check.

## Milestones
- **M0** Packages, CI with coverage gate, tokens, icon, personal team. *Done: package, gate, hook, Xcode Cloud script, tokens, icon. Left: app project (needs Xcode), personal team.*
- **M1** Domain, library, Planner, Interleaver, Progression. *Done: Domain models, Equipment, exercise Specification, Interleaver, Progression, library (52, no media yet). Left: Planner, library to ~150 + media.*
- **M2** Workout runner + logging.
- **M3** Onboarding, Today/Plan, contexts.
- **M4** Feedback loop: Rules + on-device AI, PlanEdit, pain → rehab.
- **M5** Safety/rehab, cycle, nutrition, notifications, calendar.
- **M6** Progress, motivation, remote AI/handoff, voice/photo, sync, TestFlight.
- **Every milestone** Ship usage counters with each new control; prune by usage.

## Later
Watch app, widgets, plan sharing.
