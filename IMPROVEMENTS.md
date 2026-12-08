# MyFitness: ideas taken from other apps

Written 8 Dec 2026 after reading these apps and repositories:
- **openGym:** its README, `docs/WATCH_SYNC.md`, `ROADMAP.md`, and video-import PR #848 (not merged).
- **PeakBFF:** peakbff.com, the home and import pages.
- **Kinetic:** PR #59.
- **Seven other open-source iPhone and Apple Watch workout apps:** WODrounds, SaliHIIT, Cladiron (parso),
  workout-plan-tracker, Loopback, IntervalTimer and similar timers.

Nothing here is decided. Each item still needs the owner's OK, and screens drawn in the design canvas
first.

## What MyFitness already does that none of them do
- **The timeline follows the playing video** (`getCurrentTime`), so ads, pauses and seeks never move it.
  - openGym (PR #848), PeakBFF and Zestimer turn a video into their own routine. You then follow their timer.
  - Kinetic is the only other app that follows the video. It is a web page with no watch and no
    HealthKit, and it reads only speech captions, so it can't read silent videos like growingannanas.
- **The watch shows the video's exercise, countdown, rest and what's next**, with skip, "always skip"
  and the Digital Crown to go back. Each exercise is saved to Health as its own segment.
- **Import needs no server and downloads nothing:** chapters, then Gemini, then tap-along.
  openGym's import needs a Docker worker with yt-dlp (against YouTube's terms) and allows 12 imports a
  day. PeakBFF needs a paid plan, has a weekly cap and takes videos up to 50 minutes.

Keep all of this as the core. The ideas below build on it.

---

## 1. Import accuracy (top priority: Gemini import is still unreliable)

| # | Idea | Taken from | What we'd build | Size |
|---|---|---|---|---|
| 1.1 | **Read the on-screen countdown and exercise name** | openGym PR #848 (Tesseract on 1 frame/s, scores 0.94 on 18 videos) | No download: read YouTube's storyboard thumbnails (one frame about every 10 s) on the phone with Apple Vision text recognition. Start of an exercise = frame time − (work − seconds left). | L |
| 1.2 | **Snap readings to the work/rest rhythm** | Our own idea. openGym places each reading as it comes, and its worst videos scored 0.56 and 0.76. | Find the rhythm (for example 40/10 from 0:15) from the readings, then let `PlanBlock.layout` lay it out. One misread second can't move an exercise. | M |
| 1.3 | **A test set with a score** | openGym's `video-import/test/fixtures`: per-second OCR text plus a hand-checked timeline for 18 videos, run with `npm run score` | Our three hand-checked built-ins (`cbKkB3POqaY`, `WxAkMuXERBE`, `l9_SoClAO5g`) as fixtures. Every import path (chapters, OCR, Gemini) gets a score in `swift test`. Unlike openGym, keep one or two videos out of tuning (a hold-out set). | M |
| 1.4 | **Remember each channel** | openGym saves where the name and timer boxes are for each channel | Save a channel's rhythm, its usual start offset and where its timer sits. The next video from the same trainer starts from that guess. | S |
| 1.5 | **Repeated rounds become one circuit** | openGym: "A B C D E done twice is one circuit" | In the editor, show "Round 1 ×2" rather than ten rows. Editing one exercise name changes it in both rounds. | M |
| 1.6 | **"Move 1 starts now" tap** | Kinetic | A single tap during the first play to set `firstExerciseStart` when it was misread. Cheaper than a full tap-along. | S |
| 1.7 | **Fix as you go** | Nobody can do this: the other apps don't play the video | During a workout, a "this started early/late" tap moves the current exercise, and the fix is saved to the timeline. | M |
| 1.8 | **Say what the AI wasn't sure about** | Kinetic shows "what the AI was unsure about" | Gemini returns a confidence for each block. The editor marks the doubtful rows in amber. | S |
| 1.9 | **Plain reasons when a video can't be read** | Kinetic | Separate messages for a private video, embedding turned off, no text on screen, and Gemini over its limit. Each one shows the next step to take. | S |

## 2. Watch and sync (reliability)

| # | Idea | Taken from | What we'd build | Size |
|---|---|---|---|---|
| 2.1 | **Outbox with acknowledgements** | openGym `WATCH_SYNC.md`: the phone sends the whole state (newest wins); the watch sends numbered events that it keeps until the phone confirms them, and each is applied once | Our watch sends a finished workout with `transferUserInfo`, and TODO.md says delivery is still unverified. Keep it in an outbox on the watch until the phone confirms it, and give each record an ID so a second copy is ignored. | M |
| 2.2 | **Lock button** | openGym watch | Stops a wet wrist or sleeve from turning the Crown (which means Back for us) or skipping by accident. It matters more for us because the Crown seeks the video. | S |
| 2.3 | **"Still working out?"** | openGym `stillHere` event | If the video has been paused for 10 minutes or more, ask on the watch whether to keep going or end, so a forgotten workout isn't saved as 2 hours. | S |
| 2.4 | **Timing that survives sleep** | WODrounds: elapsed = now − start − paused time, never a frame timer | Check that `WatchTimerRunner` (the timer-only and walk mode) works this way. A watch that sleeps mid-rest must come back on the right second. | S |
| 2.5 | **Heart rate per exercise** | openGym (heart rate per set) | We already know when each exercise starts and ends. Save the average and peak heart rate for each one, and show "hardest moves" in the summary and in Progress. | M |

## 3. Progress and training

| # | Idea | Taken from | What we'd build | Size |
|---|---|---|---|---|
| 3.1 | **Dumbbell weight per exercise** | openGym, PeakBFF, Cladiron | Today it's one `dumbbellKg` per workout. Allow weights per exercise in dumbbell videos, filled in from last time, like openGym. | M |
| 3.2 | **Planned lighter weeks** | openGym planned deloads; our own plan says every 4th week is lighter | Today and the watch say "Lighter week: 2 kg" in week 4, 8 and so on. The plan is already in CLAUDE.md but the app doesn't show it. | S |
| 3.3 | **Phase weights from the plan** | CLAUDE.md phases (2-4 kg, then 5 kg, then 6-8 kg) | Suggest the dumbbell weight from the program month. Mark a weight above the phase as a personal record. | S |
| 3.4 | **Muscle map** | openGym (where the volume went, what's still recovering, what went untrained), PeakBFF ranks for each muscle | Map our exercise names to muscles with a small table we write ourselves, then show the week's map. Already on the v3 roadmap. | L |
| 3.5 | **Year activity heatmap** | openGym, Cladiron | A GitHub-style year grid in Progress, built from `WorkoutLog`. | S |
| 3.6 | **Body weight against a goal line** | openGym (weekly rate and a lose range) | Body log plus a goal weight and a target of about 0.5 kg a week for the 6-month fat-loss goal. | S |
| 3.7 | **Daily check-in** | openGym (sleep, energy, soreness, 1-5) and Cladiron (recovery from HRV, resting heart rate and sleep) | An optional 3-tap check before a workout. Later, Recovery (v3) can combine it with HRV and resting heart rate from Health. | M |
| 3.8 | **Edit a past workout or add a missed one** | openGym | Add a workout done without the app, or fix its date. This keeps the streak and the calendar honest. | S |

## 4. Everyday use

| # | Idea | Taken from | What we'd build | Size |
|---|---|---|---|---|
| 4.1 | **Lock Screen controls** | openGym, SaliHIIT (pause, resume and skip in the Live Activity and Dynamic Island) | Our Live Activity only shows the workout. Add Skip and Pause buttons through App Intents. | S |
| 4.2 | **Music ducking** | SaliHIIT | If the owner plays music over a muted video, lower it briefly for each spoken cue. | S |
| 4.3 | **Read your log from Claude** | openGym MCP server, PeakBFF connector, Loopback | A small local MCP server, or simply the CSV export, so Claude can answer "how did my November go?". Fits v4's "Claude in the app". | M |
| 4.4 | **Rotation instead of weekdays** | openGym (A, B, C, A …: the next session is the next one not done) | A missed Tuesday moves to Wednesday rather than being lost. A routine option. | M |
| 4.5 | **Calories eaten from Health** | PeakBFF (food photos) | Don't build food logging. Read dietary energy from Health, where any food app saves it, and show eaten against burned for the fat-loss goal. | S |

---

## Not worth copying
- **A server, accounts, sync between devices or self-hosting** (openGym): this is a personal app on one
  phone and one watch.
- **yt-dlp downloads** (openGym's worker): against YouTube's terms, and needs a server.
- **TikTok and Instagram import as sets and reps** (PeakBFF): a different kind of workout. Revisit only if
  the owner starts saving reels.
- **AI physique ratings and strength ranks** (PeakBFF): not part of the goal.
- **Apple WorkoutKit** (Loopback): it hands workouts to Apple's Workout app, which can't follow a video.

## Suggested order
1. **Import:** 1.3 test set → 1.1 + 1.2 countdown reading snapped to the rhythm → 1.4 channel memory → 1.6 / 1.9 small fixes.
2. **Reliability:** 2.1 outbox → 2.2 lock → 2.3 "still working out?".
3. **Progress:** 2.5 heart rate per exercise → 3.2 / 3.3 lighter weeks and phase weights → 3.1 weight per exercise.
4. **The rest**, when wanted.

## Sources
- openGym: https://github.com/DuarteSantos8/openGym (README, `docs/WATCH_SYNC.md`, `ROADMAP.md`),
  PR https://github.com/DuarteSantos8/openGym/pull/848
- PeakBFF: https://www.peakbff.com/ and https://www.peakbff.com/import-workout
- Kinetic PR: https://github.com/amritabalaji-11/kinetic-aipm-1/pull/59
- WODrounds: https://github.com/JarlLyng/WODrounds
- SaliHIIT: https://github.com/ms-solutions-dev/salihiit
- Cladiron: https://github.com/johnarleyburns/parso-workout-ios-app
- workout-plan-tracker: https://github.com/victorkzam/workout-plan-tracker
- Loopback: https://github.com/aderaaij/loopback-training-app
- The earlier research: `reports/YouTube workout timeline solutions.md`
