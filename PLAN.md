# Crux — plan

Climbing-first training planner + workout runner. iPhone. Each user = own install, own data. Rules: [CLAUDE.md](CLAUDE.md).

## Decisions
- **Platform:** iOS native.
- **Storage:** on-device; optional CloudKit private sync. No backend.
- **Research-first:** every exercise and program comes from cited, reviewed research (see Research). Nothing hand-authored, climbing included.
- **AI:** research needs a remote model with web search (BYO key) or Claude-app handoff. On-device Foundation Models parse input and make small edits.
- **Distribution:** TestFlight → App Store, under a **personal** developer account (see Setup).
- Claude Pro/Max sign-in isn't allowed in third-party apps; hence BYO key or handoff.

## Setup (personal Apple account)
1. Create a new personal Apple Account (personal email).
2. Enroll it in the Apple Developer Program as **Individual** ($99/yr; seller name = your legal name).
3. Xcode → Settings → Accounts: add it alongside the work account; select the personal team in the project. Mac/iCloud login can stay as-is.
4. Bundle ID `it.crux.app`, CloudKit container and App Store Connect app all under the personal team.
5. Testers join via TestFlight with their own Apple Accounts.

6. Xcode Cloud: in Xcode → Integrate → Create Workflow (personal team). Start condition: push to any branch → Test; merge to `main` → Archive → TestFlight. `ci_scripts/ci_post_clone.sh` runs the same gate.

Free (unpaid) team works for early dev on your own phone but lacks TestFlight, CloudKit and 7-day expiry → enroll before M3.

## Domain
- **Profile:** age band, experience, days/hours, locations; optional weight; opt-in cycle.
- **Goal:** one primary (e.g. 7b+ by Oct 2027) + any side goals ("six-pack", "surf pop-up", "knee OA range", "low back"). Each resolves to a Program. Date, metric, priority. Side goals only add work; a body-area side goal (care) never removes any.
- **Condition:** limits training — region, side, mechanism, pain 0–10, red flags, phase (acute → protected → loading → return → healed). Only active conditions feed the safety filter and region caps. Chronic issues (OA, back pain) = care goal + **dormant** condition: pain logged on that region asks "flare-up?" → yes activates it; settled (pain rule) → dormant again.
- **Triage:** region → 2–3 tap questions (on-device decision tree, offline, no AI) → specific condition (elbow: inside/outside → golfer's/tennis; finger: which, crimp pain, pop; shoulder: front/top/back). Unclear → general "<region> care" seed, optional AI research refines. Red-flag answers → see a professional.
- **Context:** location + equipment (gym, home board, travel kit, nothing, crag). Current location is sticky: set from Today's pill or Settings, used by every session until changed; never changes mid-session.
- **Plan:** macro (to goal) → 3–4 wk blocks + deload → week → session → exercise prescription (sets, reps/time, load, rest, RPE).
- **Program:** research output for a goal or condition — exercises, dosing, phase progression, citations, evidence grade.
- **Exercise:** regions loaded, demand type, contraindications, video/image, cues, `sided` (runner splits into left/right steps), **variants**: each an equipment option + load type (squat: barbell | dumbbells | band | bodyweight). Runner picks the best variant the location has.
- **Equipment:** open vocabulary (normalized ids from research output), not a fixed list. Ticked per place in onboarding from a checklist prefilled by place type; household items count everywhere; synonyms fold to one id. Today never asks.
- **Location:** user preset = name + answered equipment + edge sizes (Home board, Travel kit…). Edited in Settings › Locations.
- **Fixed lists** (symptoms, feedback): toggles map to engine rules; anything else by voice.
- **Log:** per set (load, reps/time, RPE, pain, skipped); per session (RPE, enjoyment, note).
- **Feedback events:** disliked, too much/little (day/week), pain, no time, travel, goal changed.

## Engines (pure, unit-tested)
1. **Planner** — composes any number of Programs into blocks/weeks/sessions. Each goal has a role: rehab (first; its pain rules cap load on its regions), primary (sets blocks, best sessions), secondary, maintenance (open-ended minimum effective dose in warm-ups, cool-downs or rest days; deloads with the rest), accessory (finishers). Same movement across Programs merges into one exercise (same regions, demand and mode, similar name); the higher role's exercise and dose win, contraindications union. No weekly cap per region (no evidence for one; the user doses by feel after sessions); session length bounds each day, and each day runs what its place can (alternatives first). What doesn't fit → Plan tab trade-offs; never silently drop a goal. Crag days run a fixed warm-up (`CragDay`) and take only care work the crag's kit runs; other work goes elsewhere or shows in Didn't fit. Every day at a wall climbs. Optional AI merge review proposes swaps as `PlanEdit`s through the gate.
   Periodisation itself is a researched Program (Anderson 4-3-2-1, Bechtel undulating, López MaxHangs/IntHangs, Lattice/Randall, Nelson/Camp4 isometrics and tendon loading, Hörst). One shared 3:1 grid: a deload after every 3 hard weeks for all Programs, each pausing on it (it repeats the week before, lighter); Programs' own mid-plan deloads give way, a final deload/taper stays. One rhythm across Programs and a cycle (28 days = 4 weeks); her weak stretch can move a deload a week early or late. Fits requested days/hours; proposes outside them only with consent. Reserves outdoor fun days.
2. **Interleaver** — pairs sets so one exercise's rest holds another with disjoint regions and fitting duration. Neural work (max hangs, limit bouldering) first, paired only with mobility/antagonists.
3. **Progression** — RPE/RIR autoregulation, by the hardest rated set: hit target easily → +2–5% (added kg or lifted kg, else next available edge, else time); match → hold; miss/RPE ≥ 9.5 → −5–10%; pain → freeze + rehab. Periodic assessments recalibrate. *Done (`Loading`): the Program's load is the first guess; in each rest the user corrects the set's load (− / + by the kit's step: 2.5 kg barbell, plates and cables, 4 kg kettlebells, else 1 kg; assumption), and later sets follow. Easy → + 10 % hips and legs, 5 % elsewhere (NSCA 2–10 %), 2.5 % of system mass for fingers; miss → − 7.5 %; rounded to the step, at least one. After that each exercise progresses from its last logged sets: the last done set's load, skipped sets count as missed; a weak day, deload or ramp-in week, or a log from before the plan started can lower but not raise. A new block (Program dose or load changed, kept as `SetLog.planned`) sets weights and lifts from the last set's one-rep max (Epley, reps in reserve = 10 − RPE) at the new reps and target RPE; other loads keep the user's offset from the old Program load. No added kg where the place has no weights. Rehab and mobility keep the Program's dose. Optional body weight sizes added-kg steps. Periodic retests: not yet. Swaps: an alternative runs at a Program's own dose for it (this Program's nearest block, then any other), else the slot's; one of another kind (reps vs timed) needs its own dose, else it is dropped. Seed alternatives of another movement were removed by hand (e.g. side plank for a front-on core move); the research prompt asks for same movement, mode and difficulty. Todo: reps done — a reps row in the rest card (− / +, prefilled with the target) so fewer reps count as missed; today a reps set logs its target.*
   Edge lift (lifting block, e.g. MXEdge Lift) is a variant of any hang: same edge, time, sets, RPE; load is total kg lifted, one hand at a time (left/right timers). Practitioner evidence only (Lattice, Nelson); no trial compares lifts with hangs.
4. **Safety filter** — drops/regresses exercises contraindicated by active conditions; re-admits as phase advances. Pain rule: ≤ 3/10 and settled next morning = OK.
5. **Rehab** — Programs for any condition (pulleys, tennis/golfer's elbow, biceps, knee OA…) from research (Hooper's Beta, MacLeod, Nelson, Schöffl, clinical literature). Red flags → see a professional first. "Not medical advice." The condition's phase picks the Program's phase and holds until the user moves it (`RehabStage`; the phase split is our assumption); healed → limits end, its last phase stays as care.
6. **Cycle** (opt-in) — uses the everyone readiness check-in (M5 3b); REDs and heavy-bleeding flags → see a clinician; education card. No fixed phase-based load or injury rules (group effects trivial: McNulty 2020, Colenso-Semple 2023; Sims is practitioner). Evidence: [design/cycle-research.md](design/cycle-research.md). After M5. Design: optional pre-session "weak · normal · strong" + "period started" tap; weak → today's RPE cap/volume down ~⅓ whatever the phase (works on contraception). After 3 logged natural cycles, weak clustering in the same pre-period window (≥2 of 3) → suggest moving the planned deload there; user confirms (practitioner-backed: Lattice/Cope; no claim it improves adaptation). Not for contraception or irregular cycles. *Done: opt-in on About you (+ hormonal contraception, last period's start), stored in `Profile.cycle` (off deletes it; never in AI prompts). Today, rest days too: "Period started" tap (same period within 10 days), its day movable, "Did your period come?" Yes · Not yet once due (her mean length over the last 4 cycles of 24–38 days, else 28; asks daily for a week), Heavy toggle, Undo. Flags → clinician card: no period 90 days (not on hormonal contraception; Mountjoy 2023), heavy period → ask about ferritin (Bruinvels 2016, Pedlar 2018). Pattern → planning: every 7-day stretch tested (first half counted from the start, second half back from the next), weak or strong in it at ≥2× the rest-of-cycle rate in ≥3 of the last 4 regular cycles (each within ±3 days of the mean; 3 of 4 because many stretches are tested). Weak → one card per period: move deload (Planner `deloadOn`: a deload lands one hard week early or late on that week, 2–4 hard weeks apart) or ease those days (train as a weak day; any check-in overrides); Stop under the period row; the kept stretch follows her logs. Strong → shown only, no added load. 7 days, 2× and 3 of 4 are assumptions. Every deload is its own Plan tile.*
7. **Nutrition** (opt-in) — protein 1.6–2.2 g/kg/day; creatine 3–5 g; collagen + vit C 30–60 min pre-finger session (Shaw/Baar 2017); post-session protein. Timed nudges.
8. **Motivation** — phase messages ("peak week — go crush"), PRs, weekly recap, gentle streaks, goal countdown.

## Research
`Researcher` strategy → Program + sources → source review → safety → user reviews (sources shown) → stored, reused.
- **Generate:** remote model with web search, asked for exercises, dosing, progression and the sources behind each claim. Practitioner sources (Camp4/Nelson, Lattice, López, Anderson, Hooper's Beta) allowed, labelled as such.
- **Verify (deterministic):** DOI → Crossref title/authors/year match; retraction → reject. Sends only DOIs. The device never fetches model-supplied URLs; link-only practitioner sources count only once the reviewer confirms them.
- **Review (separate model call):** per source — type (systematic review, RCT, cohort, case, expert/practitioner, opinion), peer review, sample size, conflicts, whether it supports the claim. Grades each claim; unsupported or bogus → dropped.
- **Gate:** no source or only rejected sources → Program rejected. Grade capped by source kind, and by how many exercises a claim covers (2 → moderate, 3+ → low). Load/dose bounds; exercises contraindicated by active conditions dropped. Evidence grade shown per exercise.
- **Privacy:** request is de-identified; conditions never sent. A pain goal's name (rehab or care) is health data: research and plan feedback send it only after the user agrees on that screen, every time. Review prompt marks model/web text as untrusted data.
- **Seed:** bundled Programs (climbing core, common rehab) made by the same pipeline at dev time, for offline use. A goal matches a seed first; research runs only when none fits.

## AI
`PlanAdvisor` strategy → `[PlanEdit]` → safety check → diff → user applies (undoable).
- **Rules:** swaps, volume cuts, pain routing. Not for typed feedback (keywords misread it).
- **On-device:** Foundation Models guided generation; parses voice/free text, small edits.
- **Plan feedback routing:** phone model if Apple Intelligence is on → else Claude with the user's key (`ClaudeAdvisor`, Haiku, no tools) → else Claude-app handoff. "Ask Claude instead" after a phone answer. Preview groups changes by day with minutes before → after; each change ticked, only ticked ones apply. Remove/swap can be scoped to days (`DayEdit`, restorable on the Plan tab); no part, since an exercise sits in one. Phone only when the words name an exercise or none of days/crag/weekend/warm-up/a place (`PlanAdvice.needsJudgement`; else Claude: tested on the Mac model, it made up ids and shortened every session); on the phone, session words drop whole-plan edits and no session words make day edits whole-plan. Phone errors (incl. its safety filter) show Ask Claude, not an auto-send, so nothing leaves without the user's tap. Words list is an assumption. A slot goes by the name each day shows (its place can run another option); removing one name keeps the slot's other options, on any day (`DayEdit.only`). *Todo: ask one question back when feedback is ambiguous.*
- **Remote (BYO key):** Anthropic (web search for research; Haiku tweaks, Sonnet replans) or OpenAI-compatible incl. local Ollama (edits only unless it can search).
- **Handoff:** copy prompt → Claude app → paste JSON back.
- **Cost (every key-path call):** prompt caching on the stable prefix (instructions, schema, plan context first; user words last); cheapest model that does the job; tight `max_tokens`; minimal context; log `usage` (cache hits) on-device. Feedback adoption of the key path must meet this. *Todo: `AIUsage` and its `estimatedCost` exist but nothing records them (`onUsage` isn't wired); store per call on-device and show spend in Settings.*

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
- Step kinds: **timed** (one hold), **intervals** (timed reps, e.g. repeaters 7:3: on/off per rep, set rest after) or **reps** (untimed: target shown, never counted; one tap = done). Audio + haptic cues on timed changes.
- One-handed or sided sets: left, a short switch rest, right, then the set rest.
- Screen: title stays on the current exercise; rest shows inside the ring in rest colour; "Next" names the next different exercise (or the filler in this rest).
- Circuit: a main exercise's rest is a recovery window filled by other steps. Screen shows the current step; a bar shows recovery left for the main one. Filler done early → wait out remaining recovery. No filler → plain rest timer.
- Sided exercises → separate left/right steps.
- Every set saves as it's done (`SessionLog.unfinished` until the end); closing early asks, then keeps the sets.
- Out of the app: at most the running hold and its rest end; the next hold waits paused.
- An injury counts the exercises on its area and all its own Program runs. Research tags each phase with its stage of healing; untagged, the four rehab phases split a Program evenly (assumption). "Healed" on the follow-up ends rehab early, after a confirm.
- On an area in rehab the card asks pain (0–10) before effort, mobility included; an unrated session never moves a phase on.
- Effort, pain and load can be given for every non-mobility set of a rest, and for the last set after the session.
- No videos mid-workout; they live on Today and Plan (learn before, not during).
- 5 s "Get ready" count-in before the first step (skippable).
- Controls: back, pause (timed) / done (reps), skip.
- Screen stays awake; Live Activity on lock screen shows exercise names (no hide option: decided).

## Integrations
- **Session times (agreed):** usual start per training day (Days page, default 18:00). A calendar clash shows the first free slot that day: move (this session only) or keep. Never moved without asking.
- **Calendar (agreed):** opt-in, full access (write-only can't edit or delete, so a changed plan would leave stale events). Own "Crux" calendar holds the next 14 days, rewritten when the plan changes; crag days all-day. Other calendars read on device for busy times in that window only; nothing stored or sent. Event text generic ("Crux · Training", place): calendars sync off the device. Off deletes the Crux calendar.
- **Notifications (agreed):** asked at the end of onboarding. Training-day reminder 1 h before; follow-up next morning (≥ 9:00) when a pain check falls due; weekly recap Sunday 19:00; period check-in "Did it come?" at 9:00 on the expected day, then 1, 3 and 7 days late, until logged (not on hormonal contraception). A tap opens Today. Each toggle in Settings. Lock-screen text never names pain, conditions, cycle or exercises. Next 14 days only, rescheduled on change (iOS caps pending requests).
- Nutrition and phase notifications: with nutrition (M6).
- HealthKit (opt-in): write workouts; read weight, cycle.

## Onboarding
~2 min, chips not typing: goal, grade, date, side goals (a typed one that reads as a pain offers "Add to pains"), pains, days/hours, equipment, opt-ins, AI provider → plan preview → add to calendar.
- **Side goals:** "Anything else to work on?" — core, mobility, another sport, look after a body area, free text.
- **Pains:** area (finger, wrist, elbow, shoulder, neck, back, hip, knee, foot and ankle, or "Somewhere else", typed: researched; once researched its own Program's exercises ask about pain and move its phases) → triage (Domain › Triage; splits checked against Schöffl 2023 wrist series and climbing-physio sources) → red flags (shared, plus wrist: scaphoid, tendon rupture; neck: cord signs) → "Stops/limits training" (active condition) · "Long-term, I train around it" (care goal + dormant condition) · "Fine, just want it better" (care goal).

## Exercise library
No fixed library: exercises arrive inside Programs. Bundled seed Programs ship offline. Media links from sources; separate CI link check.

## Milestones
- **Look:** the logo's type everywhere (Avenir Next, lowercase titles and buttons), one lime action per screen, a lead climber for Today. Rules: CLAUDE.md › Design.
- **M0** Packages, CI with coverage gate, tokens, icon, personal team. *Done: package, gate, hook, Xcode Cloud script, tokens, icon. App project (`App/Crux.xcodeproj`, runs in simulator). Personal team + `it.crux.app` in `App/Config/Signing.xcconfig`.*
- **M1** Domain, Program/Citation/variants, open equipment, Planner, Interleaver, Progression. *Done: Domain models, Specification, Interleaver, Progression, Program/Claim/Source, variants, open equipment, Planner. Outdoor days: crag days, M4.*
- **M2** Research: Researcher (BYO key + handoff), Keychain, network adapter, source verify + review, safety gate, seed Programs. *Done, including 13 bundled seed Programs. Security review done and fixed.*
- **M3** Workout runner + logging. *Done: state machine (recovery windows, pause, skip, back, left/right), session builder (variant per location, load adapt, edge snap), runner screen, SwiftData session logs + usage counts, app wiring (seed → first session), set rating in rest (RPE, pain), post-session (feel, amount), tone + haptic cues, Live Activity (lock screen + Dynamic Island).*
- **M4** Onboarding (broad goals, equipment checklist), Today/Plan, contexts. *Done: onboarding (6 pages, seeds first, typed goals kept for research), saved setup, Today (next planned session, sticky location chips, Start). Plan tab (week strip, sessions, block bars), tab bar, Settings export + delete-all. Research for typed goals (Claude-app handoff; key path once the AI provider step stores a key), results filtered on device against rehab regions, approved Programs stored never-synced. Left: opt-ins, AI provider step (key entry). Grade dropped: no reliable grade → dose mapping.*
  - Research is onboarding's last step (needs profile + equipment), skippable with Later. Today keeps: next session, location pill, equipment question, Start, and a research row only for skipped or failed goals.
  - **Redesign (agreed):** onboarding asks broad goals (harder boulders/routes, finger strength, endurance, back from injury, general climbing fitness) mapped to seed sets, plus grade/target date; equipment checklist per place (prefilled by place type), editable from the plan. Today = today: rest day says so. Plan: tap a day or block to inspect; adjust before and during (unavailable equipment, swap, remove, move; undoable). Then the M5 loop keeps adjusting.
  - **Base strength:** every plan carries researched general strength + mobility (shoulders/antagonists, push/pull, core, legs, mobility) as add-ons to sessions plus a full session a week when days allow. Dosing per phase from research.
  - **Base strength research:** [design/strength-research.md](design/strength-research.md). Five seeds (antagonist/shoulder, pull, core, legs/adductors, mobility). Variation rule: hold the primary lift per pattern for a block, rotate accessories every 3–4 wks, keep shoulder prehab constant.
  - **Library + variety:** Programs hold more exercises than a plan uses. A Prescription is a slot with `alternatives`; `Variety` (seeded by plan start + goal) picks one per block, changing from the last block where it can and preferring what the equipment allows. Same plan, same picks; new plans differ.
  - **Videos:** research adds a demo-video link per exercise from a credible source; opened in-app. YouTube preferred: Physitrack walls after 5 views a month, Prehab Guys is paid. Simple and climbing exercises go without. Left: ~20 rehab exercises still on Physitrack.
  - **Done (redesign):** broad goals + base add-ons in onboarding, equipment page, rest day, plan day and block inspection, videos (https only, nothing kept), swap to the slot's next alternative and remove/restore, both kept for the plan (`Setup.swaps`, `Setup.removed`). Left: move a session, M5 loop. Target date = the peak date (`Setup.peak`). Missing equipment done: Plan's didn't-fit list is one collapsed card per goal (exercises landed this week of its total, a bar, causes in one line); open, each exercise says why ("Home has no band") and "I have one" adds a single missing item to that place.
  - Seeds reuse one id per exercise across Programs, so a session never lists it twice.
  - **Session parts (agreed):** two parts, never mixed. Part 1 strength: fingers (hangboard, lifts), base strength, mobility. Part 2 climbing. Strength first by default, switchable. Overrun shows the tradeoff; target date sets plan length and peak. Design: [design/plan-proposal.html](design/plan-proposal.html).
  - **Done (plan design):** parts, sessions up to 3 h, overrun tradeoff (trim or keep), peak date sets plan length, Plan tab (block tiles, week stepper, day sheet), swap submenu with every option, AI feedback (Claude-app handoff, gated `PlanEdit`s incl. day places). Places per day: weekends default to the crag; place menu per day (this day / every such weekday / main place = travel). Crag day = fixed warm-up from the crag's portable kit (arm circles, leg swings; band pull-apart and external rotation with a band; 3 × 10 s light hangs on a portable hangboard or lift block unless finger-gated; care work that runs there), no core/legs/floor/held stretches (moving before climbing: Behm 2016; picks and doses are assumptions, no climbing warm-up study found); non-care work is never placed on a crag day (lead sessions with no other day show in Didn't fit), care only if the crag's kit runs it; then open climbing whose focus follows the block (mileage, limit, burns, send, easy; rehab caps at mileage). Done days show what was logged (place, minutes, sets), never rebuilt.
  - Edit plan (Plan tab) reopens the onboarding pages prefilled. Saving rebuilds the plan and keeps logs; changed goals restart the plan from this Monday, changed days/minutes/places keep the start.
  - **Done before M5:** phase types on every phase (`PhaseType`, incl. `rehab`; a taper is `performance` + `deload`), security review of AI feedback and per-day places, Anthropic key in Settings (Keychain; feature opt-ins arrive with their features in M6), side goals vs limits (`SideGoal`, `BodyArea` triage → `Ailment` → goal + `Condition`, chronic flare-ups via `Setup.planned`, side per pain), per-screen consent before pain goals or pain exercises leave the device.
- **M5** Feedback loop: rules, on-device AI or Claude → `PlanEdit` → gate → user applies.
  1. **Wire limits into the planner:** `TodayModel.schedule` passes no `conditions`, so active conditions never lower `RegionBudget` and the safety filter (`Specification.spares/safe`) never runs in the app. Pass `setup.injuredRegions`; failing test first. *Done: injured regions lower the budget and drop contraindicated items (tradeoff `.injury`); a dormant chronic condition doesn't.*
  2. **Set-log pain → rehab:** pain > 3/10 on a set (Progression: freeze) → after the session, on the exercise's region: quiet chronic condition → existing "flaring up?" row; none → 3 questions (Input › Set log) → `Condition` + rehab goal through the triage outcome. Never mid-set. *Done: pain > 3/10 on a region with no condition → Today "X pain logged. Check it?" → Check opens the pain page on that area (triage → Condition + goal) · Not now; asks again only on new pain (`Setup.painChecked`).*
  3. **Post-session:** volume "too much / more" and feel → rules: day/week volume ±, recorded on `SessionLog.volume`, shown as `PlanEdit`s the user applies. *Volume done: two matching "too much"/"want more" answers in a row → Today offers one set less/more on every non-rehab exercise (`PlanEdit.sets`, ±2); Apply · Not now; only later answers count. Rule, not trial-tested; single answers ignored as noise.* Pain follow-up next session (better/same/worse) moves `RehabPhase`. *Done: `RehabRule` per [design/rehab-progression-research.md](design/rehab-progression-research.md): Today asks "X since last session?" (better · same · worse) ≥ 12 h after a session on the region; bands ≤ 3 green, 4–5 hold (user's call), ≥ 6 step back; tendon advances on 3 green sessions past a floor; pulley stricter (≤ 1, step back at 4–5, grade III floors after a pop); clinician on repeated worse. Every phase change is a suggestion the user applies (user's call). Chronic OA/back keep flare ↔ settled. Floors and counts are assumptions.*
  3b. **Readiness check-in (everyone):** optional one tap before a session, "weak · normal · strong". Weak → today's RPE cap/volume down ~⅓; strong → top of the session's range. Logged per session; cycle (Engines › 6) later reads it for patterns. Subjective wellness tracks training response better than common objective markers (Saw 2016, BJSM); the ⅓ size is practitioner (Lattice), not trial-tested. *Done: chips above the session list; weak → ⅔ sets (min 1), RPE −1 on non-rehab/mobility work; normal/strong change nothing; answer kept per session (`Setup.readiness`) and on the log (`SessionLog.readiness`).*
  4. **Load from logs:** per [design/load-research.md](design/load-research.md): weekly load starts from logged recent load and ramps gradually; RPE autoregulation stays the per-user scaler; detrained = lower capacity; gate finger work for new climbers and growing teens. No multipliers or "safe %" rules. Replace the fixed `RegionBudget` numbers only with what the evidence supports. *Finger gate done: new climbers and under-18s get no isolated hard finger work (hangboard, lifting edge, campus; rehab and endurance kept); Plan says why. Spikes done (user's call: warn, not cap): a week planning > 30% more hard sets on a region than the last 4 weeks' logged average (2+ weeks history) → Today offers a set less, once a week; 30% from Nielsen 2014, an assumption. Detraining done: "Trained regularly in the last 3 months?" on the You page; no → first 3 weeks at ⅔ sets, RPE −1 (Bosquet 2013; 3 weeks is an assumption). Fixed caps removed (user's call): "too much / too little" doses, spikes warn.*
  5. **On-device AI:** *Done; see AI › Plan feedback routing. Research stays with Claude (needs web search, verified sources; on-device model too small).*
  6. Simulator pass: place menu, crag day, done day, swap submenu, research consent, feedback "Include pain exercises", AI key in Settings. *Done: readiness chips, feedback (on-device model live via the Mac), AI key, time-off question, pain list checked. Fixed: key buttons and pain remove buttons under 44 pt; keyboard on Settings now dismisses on scroll or Return (Return saves). Pain/rehab/volume rows only covered by tests (need logged sessions).*
  - Cycle (Engines › 6) comes after M5 as symptom inputs on this loop.
- **M6** Safety/rehab, cycle, nutrition, notifications, calendar. *Done: safety/rehab (M5), cycle (Engines › 6), notifications and the Crux calendar (Integrations). Left: nutrition (Engines › 7, opt-in) and its timed nudges.*
- **M7** Progress, motivation, voice/photo, sync, TestFlight. Setup sync (holds conditions, free-text goals) is opt-in, never default.
- **Every milestone** Ship usage counters with each new control; prune by usage.

## Status (start here)
M0–M5 done; M6 left: nutrition. Open todos, most useful first:
- Feedback asks one question back when ambiguous (AI › Plan feedback routing).
- Reps done in the rest card (Engines › Progression).
- AI spend: record `AIUsage` per key-path call, show in Settings (AI › Cost).
- Move a session (M4 redesign, left).
- Periodic load retests (Engines › Progression).
- ~20 rehab videos still on Physitrack (M4 › Videos).
- Small UI: rehab icon follows the exercise's demand, not whether it's care work; Didn't-fit summary reads "needs pull-up bar" (article undecided).

## Later
Watch app, widgets, plan sharing.
