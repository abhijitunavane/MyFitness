# Muscle map: plan (IMPROVEMENTS 3.4)

Written 9 Dec 2026. No app code yet. Design first: every screen listed in section 5 goes into the
design canvas (https://claude.ai/artifact/3p3ED7YcHm5kGZsUrrN942) for the owner's OK before it is
built. The build is test-first (Swift Testing in `MyFitnessTests/`).

The owner's brief: *"Map our exercise names to muscles with a small table we write ourselves, then
show the week's map. … showcase a 3d model to display which muscle is trained which is not and
highlight those points, make it shareable on various platforms."*

## TL;DR

- **Recommendation:** build the map on one data layer, a fixed list of 15 muscle groups. Draw it
  first as **2D front and back views in SwiftUI**, using MIT-licensed SVG paths. A flip turns the
  body round ("2.5D"). It works on the iPhone, the watch and the share card from day one. A **real 3D
  body** (RealityKit, built on a MakeHuman body, CC0, with the muscle groups as regions of its skin)
  follows as its own phase, after a 2-day spike. It uses the same 15 muscle IDs, so nothing in the
  data or tests changes.
- **Your own shape (section 3.5):** the body is drawn at the owner's build, from BMI and, when
  logged, waist. So the muscles light up on a body that looks like his. It is honest: no
  exaggeration, and private by default.
- **His sex (section 3.7):** a male or female body, read from Apple Health. The app asks once if
  Health doesn't say, and it can be changed in Settings. The BMI shape adds width where each body
  typically carries it.
- **Before → now (section 3.6):** the body morphs from its shape at the program start (or any chosen
  date) to today's, with the training since then lighting up. It can be watched in the app, shown as
  a "then" outline behind today's body, and shared as a short video if the owner chooses.
- **Do first:** start saving *how long* each exercise was actually done. `WorkoutRecord.exercises`
  (`ExerciseResult`, added for heart rate and dumbbell weight per exercise) now lists the exercises,
  but not their seconds. Every week without that data is a week the map can only estimate.
- **MVP:**
  - Save the exercises actually done.
  - The muscle table for all 93 built-in exercise names, with its resolver.
  - This week's volume per muscle and the muscles left untrained.
  - A 2D map in Progress and in the workout summary.
  - A share image in 4:5 and 9:16.

---

## 1. Exercise-to-muscle data

### 1.1 The muscle list (15 groups)

The map shows muscle *groups*, not anatomy-atlas muscles. Fifteen is enough to look rich and few
enough to tag by hand. The IDs match the region names of the 2D art (react-native-body-highlighter's
slugs, in brackets) so the art needs no translation layer. The 3D model's mesh groups will use the
same names.

| ID | Shown as | Art slug | View |
|---|---|---|---|
| `chest` | Chest | chest | front |
| `shoulders` | Shoulders | deltoids | both |
| `biceps` | Biceps | biceps | front |
| `triceps` | Triceps | triceps | back |
| `forearms` | Forearms | forearm | both |
| `abs` | Abs | abs | front |
| `obliques` | Obliques | obliques | front |
| `traps` | Traps | trapezius | both |
| `upperBack` | Upper back & lats | upper-back | back |
| `lowerBack` | Lower back | lower-back | back |
| `glutes` | Glutes | gluteal | back |
| `quads` | Quads | quadriceps | front |
| `hamstrings` | Hamstrings | hamstring | back |
| `adductors` | Inner thighs | adductors | front |
| `calves` | Calves | calves | both |

Hip flexors and tibialis are left out on purpose. The art has no separate hip flexor region, and
both are tiny in this routine.

### 1.2 Weights and kinds

Each exercise lists muscles with a weight:

- **1.0:** primary, the muscle the move is for.
- **0.5:** secondary, clearly working.
- **0.25:** stabiliser or small helper.

Each exercise also has a **kind**:

- `work`: counts as volume.
- `cardio`: counts as volume (light weights) and also as cardio minutes.
- `stretch`: doesn't count as volume. It fills the separate "stretched this week" outline.
- `none`: breathing or transitions. Ignored.

**Sides.** Names ending in ` R` / ` L` are one side of a pair. A muscle marked ‡ is worked on that
side only, so it gets **half credit** per side, and R + L together equal one bilateral set. Without
this, Split Squat R + Split Squat L (80 s) would count twice as much leg work as Squats (40 s), even
though each leg did 40 s. A muscle without ‡ gets full credit. For example, in Leg Lift + Push Up R
the push-up works both sides of the chest.

### 1.3 The table: every built-in exercise

All 93 names in `Shared/Timelines/*.json` (`cbKkB3POqaY`, `WxAkMuXERBE`, `l9_SoClAO5g`), reduced to
the base names after the side is stripped. Format: `muscle weight`. ‡ = sided (half credit per side).

**Bodyweight HIIT, `cbKkB3POqaY`**

| Exercise | Kind | Muscles |
|---|---|---|
| Standing Jacks | cardio | calves .5, shoulders .25, glutes .25 |
| 4 Crunches + 4 Squat Pulses | work | abs 1, quads 1, glutes .5 |
| Squats | work | quads 1, glutes 1, hamstrings .25, adductors .25 |
| Walk It Out | work | shoulders .5, abs .5, hamstrings .25 |
| Reach Up & Down | cardio | quads .5, glutes .5, shoulders .25 |
| Plank Side Steps | work | shoulders 1, abs 1, chest .25, triceps .25 |
| Push Up + Child's Pose | work | chest 1, triceps .5, shoulders .5, abs .25 |
| Split Squat (R/L) | work | quads 1‡, glutes 1‡, hamstrings .25‡, adductors .25‡ |
| Step Back Burpee | cardio | quads .5, glutes .5, chest .5, shoulders .5, abs .25 |
| Plank Toe Tap | work | abs 1, shoulders .5, obliques .5 |
| Squat + Crunch | work | quads 1, glutes 1, abs .5 |
| Slow Climbers | work | abs 1, shoulders .5, quads .25 |
| Squat + 3 sec hold | work | quads 1, glutes 1, adductors .25 |
| Shoulder Taps | work | abs 1, shoulders .5, obliques .5, triceps .25 |
| Superman | work | lowerBack 1, glutes .5, upperBack .5, hamstrings .25 |
| Push Ups | work | chest 1, triceps .5, shoulders .5, abs .25 |
| Low Plank Leg Raises | work | glutes 1, abs .5, lowerBack .25 |
| Crunches | work | abs 1 |
| Lean Back Body Twists | work | obliques 1, abs .5 |
| Reach + Knee Hug | work | abs 1 |
| Legs In Up Down | work | abs 1, quads .25 |
| Ab Hold | work | abs 1 |
| 1 Leg Glute Bridge (R/L) | work | glutes 1‡, hamstrings .5‡, lowerBack .25 |
| 1 Leg Glute Bridge Pulses (R/L) | work | glutes 1‡, hamstrings .5‡ |
| Step Back Burpee + 2 Punches | cardio | quads .5, glutes .5, chest .5, shoulders .5, abs .25 |
| Leg Lift + Push Up (R/L) | work | chest 1, triceps .5, shoulders .5, glutes .25‡, abs .25 |
| Plank Front Back Walk | work | shoulders 1, abs 1, triceps .25 |
| Low Plank Dips | work | obliques 1, abs .5 |
| Low Plank Hold | work | abs 1, shoulders .25 |
| Child's Pose | stretch | lowerBack, upperBack |
| Deep Lunge (R/L) | stretch | quads‡, glutes‡ |
| Inhale Exhale | none | none |

**Standing HIIT with weights, `WxAkMuXERBE`**

| Exercise | Kind | Muscles |
|---|---|---|
| Squat + Pulse | work | quads 1, glutes 1 |
| Standing Knee + Toe Tap | cardio | abs .5, quads .25, calves .25 |
| Good Morning + Reverse Lunge | work | hamstrings 1, glutes 1, quads .5, lowerBack .5 |
| Front Kicks | cardio | quads .5, abs .5 |
| Dumbbells to Floor Sumo Squats | work | quads 1, glutes 1, adductors 1 |
| Sumo Pulses | work | adductors 1, glutes 1, quads .5 |
| Romanian Deadlift + Row | work | hamstrings 1, glutes 1, upperBack 1, lowerBack .5, biceps .5 |
| One Arm Thruster (R/L) | work | quads 1, glutes .5, shoulders 1‡, triceps .5‡ |
| Romanian Deadlift + Reverse Lunge | work | hamstrings 1, glutes 1, quads .5, lowerBack .5 |
| Dumbbell Overhead Swing | work | shoulders 1, glutes .5, abs .5, upperBack .25 |
| Dumbbell Row + 3 sec hold | work | upperBack 1, biceps .5, traps .5, forearms .25 |
| Alternating Shoulder Press | work | shoulders 1, triceps .5, abs .25 |
| Gorilla Row | work | upperBack 1, biceps .5, lowerBack .25, hamstrings .25, glutes .25 |
| Overhead Hold March | work | shoulders 1, abs 1, traps .5, quads .25 |
| Dumbbell Swings | work | glutes 1, hamstrings 1, lowerBack .5, shoulders .25 |
| Tricep Extensions | work | triceps 1 |
| Reverse Lunge + Curl | work | quads 1, glutes 1, biceps 1 |
| Curl + Press | work | biceps 1, shoulders 1, triceps .5 |
| Squat + 2 x Press | work | quads 1, glutes 1, shoulders 1, triceps .5 |
| Goblet Squat + Pulse | work | quads 1, glutes 1, adductors .25, abs .25 |
| Goblet Duck Walk | work | quads 1, glutes 1, adductors .5 |
| Reach Up + Down | cardio | same as Reach Up & Down (the resolver treats `&` and `+` alike) |
| Goblet Side Squats (R/L) | work | quads 1‡, glutes 1‡, adductors 1‡ |
| Split Squats (R/L) | work | same as Split Squat (plural folded) |
| Arnold Press | work | shoulders 1, triceps .5 |
| Shoulder Press Pulses | work | shoulders 1, triceps .5 |
| Thrusters | work | quads 1, glutes 1, shoulders 1, triceps .5 |
| Quad Stretch (R/L) | stretch | quads‡ |
| Wide Leg Side Swing | stretch | adductors |
| Chest Opener + Forward Fold | stretch | chest, hamstrings |
| Hamstring Calf Stretch (R/L) | stretch | hamstrings‡, calves‡ |

**Full body with dumbbells, `l9_SoClAO5g`**

| Exercise | Kind | Muscles |
|---|---|---|
| Chest Press | work | chest 1, triceps .5, shoulders .5 |
| Alternating Chest Press | work | same as Chest Press |
| Deadstop Chest Press | work | same as Chest Press |
| Suitcase Squat | work | quads 1, glutes 1, forearms .5, traps .25 |
| Slow Lower Goblet Squat | work | quads 1, glutes 1, adductors .25 |
| 1/2 Rep Squats | work | quads 1, glutes .5 |
| Renegade Row (R/L) | work | upperBack 1‡, biceps .5‡, abs 1, obliques .5, shoulders .25 |
| Alternating Renegade Row | work | upperBack 1, biceps .5, abs 1, obliques .5, shoulders .25 |
| Static Lunge (R/L) | work | quads 1‡, glutes 1‡, hamstrings .25‡ |
| Forward Lean Lunge (R/L) | work | glutes 1‡, quads 1‡, hamstrings .5‡ |
| Shoulder Press | work | shoulders 1, triceps .5 |
| Push Press | work | shoulders 1, triceps .5, quads .5 |
| Slow RDL | work | hamstrings 1, glutes 1, lowerBack .5, forearms .25 |
| RDL + Pause at Bottom | work | same as Slow RDL |
| 1/2 Rep RDL | work | same as Slow RDL |
| Maker | cardio | shoulders 1, quads 1, glutes 1, chest .5, upperBack .5, triceps .5, abs .5 |

**What the table already tells us about the routine.** The two built-in routine videos barely touch
`calves`, `forearms` and `traps`, and `biceps` / `upperBack` are worked only on Tue/Thu. A plan week
done in full will still show those as light or untrained. That's true, and the map should say so
plainly. A per-muscle "not a goal" switch (section 5) shows them as neutral instead of alarming.

### 1.4 Where it lives

- `Shared/Muscles/ExerciseMuscles.json` is the table, a bundled resource next to `Shared/Timelines`,
  in both the iPhone and watch targets. Entries are keyed by the **normalised base name**:

  ```json
  { "squats": { "kind": "work", "muscles": [
      { "id": "quads", "w": 1 }, { "id": "glutes", "w": 1 },
      { "id": "hamstrings", "w": 0.25 }, { "id": "adductors", "w": 0.25 } ] },
    "split squat": { "kind": "work", "muscles": [
      { "id": "quads", "w": 1, "sided": true }, ... ] },
    "split squats": { "sameAs": "split squat" } }
  ```

- `Shared/MuscleMap.swift` holds the pure, testable types and maths:
  - `MuscleID` (enum of the 15), `MuscleLoad`, `ExerciseMuscles`.
  - `MuscleResolver`: name → muscles, with where the answer came from.
  - `MuscleWeek`: volume, untrained and recovery from records.
- `MuscleOverrideStore` keeps the user's own tags and corrections as JSON in Application Support,
  like `WorkoutStore`. An override always wins over the table. A built-in workout's override survives
  "restore the built-ins".
- Imported workouts can store muscles found at import time (by Gemini) on their `WorkoutTimeline`
  as an optional `muscles: [String: ExerciseMuscles]` keyed by exercise name. Old saved workouts
  decode as before.

### 1.5 Imported workouts with unknown names

The resolver tries these in order and records which one answered (`.override`, `.table`,
`.compound`, `.fuzzy`, `.keyword`, `.gemini`, `.unknown`). A guess is shown as one ("guessed")
until the user confirms it.

1. **User override** (`MuscleOverrideStore`).
2. **Exact table hit** after normalising:
   - lower-case; `&` → `+`.
   - Strip the side suffix (` R`, ` L`, `(right)`, `left`, `- R`).
   - Strip counts and tempo words (`4 `, `3 sec hold`, `2 x`, `slow`, `alternating`, `deadstop`,
     `1/2 rep`, `pulses`, `pulse`, `pause at bottom`).
   - Fold plurals ("squats" → "squat").
   - Tempo words only qualify a name. If stripping one leaves an exact hit, take it. Otherwise keep
     the full name for the next steps.
3. **Compound split:** "A + B" resolves A and B separately and takes the **higher** weight per muscle
   (not the sum: one move doesn't double the load). Kinds combine as work > cardio > stretch.
4. **Fuzzy match** to table keys: token-set similarity (Jaccard on words, with a Levenshtein ≤ 1
   allowance per word for typos like "Bulgarain"). Accept ≥ 0.8; between 0.6 and 0.8 is only offered
   as a suggestion in the editor.
5. **Keyword rules**, a small ordered list. Examples:
   - "squat", "lunge" → quads, glutes.
   - "deadlift", "rdl", "good morning" → hamstrings, glutes, lowerBack.
   - "row" → upperBack, biceps.
   - "curl" → biceps.
   - "press" plus "chest" or "floor" → chest, triceps; any other "press" → shoulders, triceps.
   - "push up" → chest, triceps, shoulders.
   - "plank", "crunch", "hold", "sit up" → abs.
   - "twist", "side" with plank or crunch → obliques.
   - "bridge", "hip thrust", "kickback" → glutes.
   - "calf", "heel raise" → calves.
   - "jack", "burpee", "high knees", "skater", "jog" → cardio.
   - "stretch", "pose", "fold" → stretch.
6. **Gemini, at import time only.** The Gemini import already returns the plan as JSON. Add an
   optional `muscles` array per exercise to the requested schema, limited to the 15 IDs and the three
   weights. It costs one extra field, not an extra call. For chapter imports (no Gemini call), a
   **"Suggest muscles"** button in the editor sends *only the exercise names* as text, not the video.
   That's cheap and needs the user's own key, as today. The reply is validated:
   - Unknown IDs are dropped.
   - Weights are snapped to 1 / .5 / .25.
   - An empty answer counts as unknown.
7. **Ask the user.** Unknown exercises show as an "N exercises have no muscles" chip in the timeline
   editor and once on the map. Tapping it opens the tagging sheet (section 5): tap muscles on the body
   (tap once for primary, twice for secondary). The answer is saved as an override.

An unknown exercise counts as done (its time still shows in the totals). It colours nothing, and the
map shows "3 min not mapped" so the gap is visible rather than silently missing.

### 1.6 How the table is tested

All in a new `MyFitnessTests/MuscleMapTests.swift`, written before the code:

- **Coverage:** a parameterised `@Test(arguments:)` over every exercise name in every bundled
  `Shared/Timelines/*.json`. Each must resolve with source `.table` and not `.unknown`. Adding a
  built-in video without tagging it fails the build. That's the point.
- **Validity:**
  - Every ID in the JSON is a `MuscleID`.
  - Every weight is 1, .5 or .25.
  - Every `sameAs` points at a real entry.
  - No entry has both `muscles` and `sameAs`.
  - `stretch` and `none` entries are never counted as volume.
- **Art coverage:** every `MuscleID` has at least one region in the 2D art data (front or back).
  Later, every one also has a mesh group in the 3D model.
- **Normalisation table tests:**
  - "Split Squats R" → "split squat".
  - "Reach Up & Down" and "Reach Up + Down" → the same key.
  - "4 Crunches + 4 Squat Pulses" still hits its own entry before the compound split.
- **Resolver order:**
  - An override beats the table.
  - Compound takes the max, not the sum.
  - A fuzzy match at 0.79 is not applied.
  - Each keyword rule is pinned by one example.
- **Gemini decoding:** a fixture reply with a bad ID, weight 0.7 and a missing field decodes to clean
  values.

---

## 2. What the map measures

### 2.1 Prerequisite: save the exercises actually done

*Updated 9 Dec 2026: the per-exercise array has landed (commit `97608c8`).*

`WorkoutRecord` (`Shared/WorkoutLog.swift`) now has `exercises: [ExerciseResult]?`
(`Shared/ExerciseResults.swift`). Each entry has `name`, `exerciseNumber`, `averageHeartRate`,
`peakHeartRate` and `kg`, merged by exercise number. That's the **one** array; the muscle map adds
to it rather than making another. What it lacks is *how long* each exercise was done:

- The heart rate results come from `[RecordedSegment]`, the exercises actually done.
- The kg list (`initial(_:last:fallback:)`) starts with *every* exercise of the workout.

So a list entry alone doesn't prove the exercise was done.

`SegmentRecorder` (`Shared/WorkoutRecording.swift`) already knows the seconds: name, number, start
and end, rests excluded, skips and pauses ending a piece, pieces under 3 s dropped.

Add two optional fields to `ExerciseResult`:

```swift
var seconds: TimeInterval?        // pieces of one exercise added up; nil = not recorded
var plannedSeconds: TimeInterval?
```

- **Skips count as not done.** The map counts an entry only if
  `seconds ≥ plannedSeconds / 2`, the same rule as `exercisesDone(_:)`, so the count and the map
  always agree (a test pins this). An entry with `seconds == nil` (kg only) counts for nothing.
- **Partial work is weighted by time**, not counted as a full set: volume uses `seconds`.
- `ExerciseResult.merging` keeps the longer of the two times (the other device may have joined late);
  each time is capped at the planned length, so a clock that ran on while locked can't win. The array already travels over
  WatchConnectivity with the record, so watch-only timer workouts count too.
- **Old records** (no `seconds`): if the video has a timeline, *estimate* by taking its work
  segments minus "always skip", scaled by `exercisesDone / exerciseCount`. Mark the week as
  "estimated" in small print. Records without a timeline are left out.

### 2.2 Volume per muscle

For each `ExerciseDone` in the period with kind `work` or `cardio`:

```
load[muscle] += seconds / 60 × weight × (sided ? 0.5 : 1) × kindFactor
kindFactor: work 1.0, cardio 0.5
```

The unit is **weighted work minutes**. The UI rounds it and calls it simply "minutes". Time is the
honest unit here, more than sets or reps: these are timed intervals of 30, 40 or 50 s, and reps
aren't known. The UI also gives **sets** (an exercise done with weight ≥ .5 on that muscle), because
"12 sets" is easier to read than "9.5 min".

- **Period.** The default is **this week, Monday to Sunday**, matching the routine and
  `WeeklyRoutine`'s Monday start. Also offered: **last 7 days** (rolling, used for recovery) and
  **4 weeks** (balance). Tests use a fixed `Calendar` and time zone, as the existing tests do.
- **Colour scale** (volume mode): five steps from untrained grey to full lime `#C6F432`.
  - The thresholds are set relative to a **reference week**: the default plan done in full (Mon, Wed,
    Fri `cbKkB3POqaY`; Tue, Thu `WxAkMuXERBE`), worked out by `MuscleWeek` itself in a test.
  - A muscle at or above its reference-week load is full lime. Above 50 % is the step below, and so
    on. 0 is grey.
  - This keeps the map meaningful for this owner's HIIT routine, rather than using gym-style
    "10–20 sets per week" targets that HIIT can't reach.
  - If a muscle's reference load is ~0 (calves), it uses the median reference load instead, so one
    set of calf raises doesn't flash full lime.
- **Walks** (Sat/Sun) don't colour muscles. They appear as "cardio minutes" beside the map. A walk
  painting the legs lime would make the leg map meaningless.

### 2.3 Untrained

A muscle is **untrained** if its load in the period is 0, ignoring muscles marked "not a goal". The
map lists them by name ("Not trained this week: calves, forearms"). openGym's Balance mode does the
same over a week, a month or all time, and it's the most useful line on the screen.

**Stretched** is shown separately: muscles hit by a `stretch` exercise get a thin outline, not a
fill, so stretching isn't confused with training.

### 2.4 Recovery

Fitbod shows a 0–100 % "recovered" per muscle (full recovery within about 7 days, under 50 % =
"mostly fatigued"). openGym added a Fatigue view showing what is still recovering. We do a simple,
explainable version:

- Each workout gives each muscle a **dose** = its load from that workout.
- **Recovery time** for a dose = `baseHours[muscle] × clamp(dose / referenceDose[muscle], 0.5, 1.5)`.
  - `baseHours`: big muscles (quads, glutes, hamstrings, upperBack, chest, lowerBack) 48 h; smaller
    ones (shoulders, biceps, triceps, traps, calves, forearms, adductors) 36 h; abs and obliques 24 h.
  - `referenceDose` is that muscle's load from one full built-in workout that trains it most.
- **Recovered %** = the *lowest* over the recent workouts of `min(1, hoursSince / recoveryTime)`. A
  second session before you've recovered pushes it back.
- **States:** *Recovering* (< 70 %), *Ready* (≥ 70 %), *Untrained* (no load in 7 days). Recovery
  mode colours Recovering in **blue `#5B9BFF`** (the app's rest colour; it "needs rest"), Ready in
  lime, and Untrained in grey.
- In words, not a medical claim: "Legs are still recovering from Thursday. Ready tomorrow morning."
  It's a guide. Settings offers recovery speed (slower / normal / faster), which scales `baseHours` by
  1.25 / 1 / 0.8.

Recovery is Phase 2 (section 6), not MVP. Volume and untrained answer the owner's question ("which
muscle is trained, which is not") on their own.

### 2.5 Should heart rate or dumbbell weight weigh in?

- **Dumbbell weight (3.1): yes, lightly, in Phase 2.**
  - For a `work` exercise in a `usesDumbbells` video with a known kg (per exercise from 3.1, else the
    record's `dumbbellKg`), multiply by `loadFactor = 1 + min(kg, 10) / 10`. 4 kg gives × 1.4; 8 kg
    gives × 1.8, the cap at 10 kg.
  - This lets the months 4–6 phase (6–8 kg) show more volume than month 1 (2–4 kg) for the same
    video. That's the progress the owner is chasing.
  - The reference week is worked out at the 5 kg middle phase so the colours don't drift. Bodyweight
    exercises are × 1.
- **Heart rate (2.5): no, not in the muscle numbers.** Heart rate is about the whole body. A high
  heart rate in Step Back Burpee doesn't mean the chest worked harder. Use it next to the map instead:
  - the muscle detail sheet can show "hardest moves for this muscle" (highest average heart rate);
  - the share card can show the workout's average heart rate (opt-in).

---

## 3. The body: 3D, 2D or 2.5D

### 3.1 Options compared

| | **A. True 3D** (RealityKit or SceneKit, USDZ model) | **B. 2D front + back** (SwiftUI, SVG paths) | **C. 2.5D** (2D art with depth and a flip, or pre-rendered turntable) |
|---|---|---|---|
| **Wow** | Highest: spin, pinch, glowing muscles. A real showcase. | Clean, readable, familiar (Fitbod, Strava, openGym). | Good. The flip reads as "turning round"; shading gives depth. |
| **Model and licence** | See 3.2: BodyParts3D (CC BY 4.0) is the usable free source. Z-Anatomy is CC BY-SA 4.0 with some NC parts. Free Sketchfab muscle bodies are one mesh. Paid models can't go in the public repo. | react-native-body-highlighter: MIT (front and back, male and female, regions already named by muscle). Attribution in Settings → Acknowledgements. | Same art as B. A turntable needs the 3D model of A anyway. |
| **Colouring muscles** | One entity per muscle group (15 + a skin or "rest of body" shell). Set its material at runtime: `UnlitMaterial`, or `PhysicallyBasedMaterial` with emissive colour for a glow. 15 draw calls is nothing. | One `Path` per region, `.fill(colour(for: muscle))`. Hit-testing for taps is built in. | B's fill, plus a `rotation3DEffect` flip at 90° from front to back. A turntable instead needs ID-mask frames recoloured with a Core Image colour map. |
| **iPhone performance** | Fine at ≤ 60k triangles. `RealityView` is on iOS 18 (our deployment target). Load the model once, ~2–5 MB USDZ. | Trivial. | Trivial (flip). A turntable is 36–72 PNG frames, ~3–6 MB. |
| **Watch** | Not worth it. SceneKit runs on watchOS but is soft-deprecated since WWDC25; I found nothing confirming RealityKit on watchOS. Heavy for a glance. | **Yes.** The same paths at small size; front and back side by side fill a 46 mm screen. | Yes (flip). A turntable is too heavy. |
| **Share video** | Offscreen turntable render to MP4. `SCNRenderer.snapshot` is the easy, proven path; RealityKit offscreen capture must be checked in the spike. | No video (still image). A flip video is possible via C. | A 4–6 s MP4 of the flip or turntable, rendered frame by frame with `ImageRenderer`. |
| **Effort** | **L–XL.** Most of it is Blender work (section 3.2), then the viewer, then the export. | **M.** Convert the SVG paths once into a JSON of path strings, then a small SVG-path → `Path` parser and the view. | **S on top of B** for the flip. A turntable is L and needs A's model. |
| **Risk** | The asset pipeline, and whether a model made from medical scans looks good, not grisly. | Low. Looks like other apps unless styled (see 3.4). | Low (flip). |

### 3.2 3D body models and licences (checked 9 Dec 2026)

- **BodyParts3D** (Database Center for Life Science, Japan).
  - **Licence:** the current licence page (updated 27 Feb 2025) says **CC BY 4.0**, with the
    required credit "BodyParts3D, © The Database Center for Life Science licensed under CC
    Attribution 4.0 International". Older releases and the OBJ file comments say CC BY-SA 2.1 Japan;
    the current page supersedes that.
  - **Files:** OBJ meshes, one per atomic organ, individual muscles included (~136 MB zip).
  - **Fit for us:** it's anatomically real and very dense. It needs merging hundreds of meshes into
    our 15 groups, decimating, and adding a smooth skin shell.
  - **Best free source.**
- **Z-Anatomy** (open-source Blender atlas, built on BodyParts3D).
  - **Licence:** **CC BY-SA 4.0**. Any model derived from it must also be shared as BY-SA, which is
    fine for this public repo, and attribution must also credit BodyParts3D.
  - **Caveat:** some parts are under NC licences (an inner-ear model is CC BY-NC-SA, a kidney
    CC BY-NC). We'd take only the muscle layer.
  - **Fit for us:** it's already a cleaned-up `.blend` with muscles on their own layer and proper
    names. That's less work than raw BodyParts3D, at the price of share-alike.
- **Sketchfab CC BY bodies:**
  - "Practice muscle anatomy study of a body builder man" (CC BY, ~24k vertices) is light and
    stylised, but **one mesh**. Splitting it into 15 groups is manual Blender work, though doable.
  - Several others are CC BY-NC or NC-SA, or carry a NoAI tag. Avoid those.
- **Paid models** (TurboSquid, CGTrader, ~$50–300, often with muscles split) usually forbid
  redistributing the raw model. **The repo is public**, so a paid model would leak. Rule them out
  unless the asset is kept out of git, which would break "clone and build".

- **MakeHuman** (open-source body maker).
  - **Licence:** the program is AGPL, but models exported from an official, unmodified MakeHuman are
    **CC0** (no conditions). Since 2020 its base mesh and shape targets are CC0 graphics assets too.
    Assets downloaded from its user-contributed repositories are excluded; some are CC BY.
  - **Fit for us:** a whole, smooth, skinned human body, not an atlas of muscles under the skin.
    Its sliders (weight, muscle, proportions, sex) give **the same mesh at different builds**. That's
    exactly what a body shaped by BMI needs (section 3.5).

**Pick for the 3D phase: MakeHuman (CC0), with the muscle groups as regions of its skin.** This
changes the first draft's pick (an atlas of muscles from Z-Anatomy or BodyParts3D) because of the BMI
shape in section 3.5. An écorché (a figure without skin) can't sensibly look heavier or lighter. A
skinned body can, and it's what the share card should show anyway: *your* body with the trained
muscles lit, like the 2D map.

- **Export** one MakeHuman body at a neutral build. Export the same body at the extreme builds (lean,
  heavy, plus a belly-heavy variant) and add them to it as **shape keys** (blend shapes). Same
  topology, so this is a straight copy in Blender.
- **Paint the 15 muscle regions** on the skin as separate material slots, named exactly as the
  `MuscleID`s, plus `body` for the rest. Use Z-Anatomy or BodyParts3D only as a **reference** for
  where each muscle sits; nothing of theirs is shipped, so no share-alike applies. Add a light
  sculpted muscle definition through a normal map.
- **Keep it one mesh** with 16 material slots, so one set of blend shapes moves every region
  together and the muscles never slide off the body.
- **Decimate** to ≤ 60k triangles.
- **Style it** as smooth, slightly stylised forms with a dark matte base, so it looks like the app
  (lime glow on charcoal) and not like a medical scan.
- **Export** USDZ through Blender's USD exporter, then Reality Converter.

**Fallback** if the owner prefers the anatomical "muscles under the skin" look and gives up the BMI
shape in 3D: Z-Anatomy's muscle layer (BY-SA), or BodyParts3D directly, merged into the 15 groups.

Keep the `.blend` source and a `scripts/` note on the steps in the repo.
`Settings → Acknowledgements` carries the credit lines (CC0 needs none, but naming MakeHuman is
polite) and the MIT notice for the 2D art.

### 3.3 Recommendation

**Build B first, add C's flip in Phase 2, and make A its own Phase 3 behind a 2-day spike.**

1. B gets the feature into the owner's hands in the MVP, on the iPhone, the watch and the share
   card, with almost no risk.
2. The data layer (15 IDs, resolver, `MuscleWeek`) is identical for every renderer. A is purely a new
   view: `MuscleBodyView` becomes a protocol-free switch between `MuscleMap2DView` and
   `MuscleMap3DView`, both fed `[MuscleID: MuscleShade]`.
3. A's risk is the asset, not the code. The spike answers it before any commitment:
   - Can we get a good-looking, ≤ 60k-triangle, 15-group USDZ in a day of Blender?
   - Does RealityKit render it offscreen to frames for the spin video? If not, use `SCNRenderer`
     just for the export, with the same USDZ.

   If the spike fails, C's turntable or the flip remains the "showcase", and nothing is wasted.
4. Use **RealityKit** for the on-screen 3D view (`RealityView`, iOS 18). SceneKit is soft-deprecated
   since WWDC25. It still works and has no removal date, so it's an acceptable fallback for the export
   only.

### 3.4 Making it look like MyFitness, not a stock body chart

- Charcoal body on the app's dark background, muscles in a lime ramp (`#C6F432` at full, down to
  ~15 % alpha), untrained as a 1 px dashed outline rather than flat grey: "empty", not "dead".
- Recovery mode uses the blue `#5B9BFF` ramp: the app's rest colour means "resting".
- A soft outer glow on the top three muscles of the week (2D: a blurred copy of the path underneath;
  3D: emissive).
- Labels in Space Grotesk, numbers in Inter, as elsewhere.
- Male and female bodies, chosen from the owner's sex (section 3.7).

### 3.7 A body of the owner's sex

The body is male or female to match the owner, so the map and the shape in section 3.5 look like
*him*. It's a pure choice of art; the muscle data and the maths don't change.

- **Where it comes from:**
  1. **Apple Health.** Read the biological sex characteristic (`HKHealthStore.biologicalSex()`),
     which is set in the Health app.
     - It needs one more read type, `HKCharacteristicType(.biologicalSex)`, in the existing
       HealthKit authorisation.
     - It's read-only and never written.
  2. **If Health says "other" or "not set", or access is denied,** ask once on first opening the map:
     "Which body should the map show? Male · Female". The answer is saved.
  3. **Settings → Muscle map → Body** always lets the owner change it. The setting wins over Health.
- **Stored** as `BodyKind: male | female` in the same place as the other muscle-map settings, and
  sent to the watch with the map. The watch draws the same body.
- **2D art:** react-native-body-highlighter already ships male and female front and back views. The
  same 15 region names exist in both, and the art-coverage test (section 1.6) runs for **both**
  bodies.
- **3D:** MakeHuman's sex slider gives male and female bodies with the **same mesh topology**.
  - **Cheapest:** export the female body as one more shape key (`female`) on the same mesh. The 15
    painted regions then follow automatically, and the switch can even animate.
  - **If one mesh can't carry both convincingly** (proportions differ a lot), ship two USDZ files
    with identical region and shape-key names. The spike decides.
- **The shape from BMI differs by sex** (section 3.5): the warp's width profile is set per body.
  - **Male:** more of the extra width goes to the belly and waist.
  - **Female:** more goes to the hips and thighs.

  This follows typical fat distribution, so the same BMI looks right on each body. The
  waist-to-height mapping stays the same for both (its 0.5 cut-off is used for men and women alike).
- **Share cards** use the owner's body kind, but the shape stays the reference build unless "Use my
  shape" is on (section 4.3). Being male or female on its own isn't treated as a body number.
- **Tests first:**
  - Health male or female → that body.
  - Other, not set or an error → nil, so the app asks.
  - A saved setting beats Health.
  - The art-coverage test runs per body.
  - The warp profile differs per body at the same `BodyShape`, and both are identity at the
    reference.

### 3.5 A body that looks like yours (shape from BMI)

The owner asked for the model to look like his actual BMI, so the muscles that light up sit on a
body like his own. The app already knows enough:

- `BodyLog` holds the latest weight and height, and the waist when logged.
- `BMI.value(weightKg:heightCm:)` gives the BMI.
- Weight and waist entries have dates, so the shape on any past date is known too (section 3.6).

**From numbers to a shape.** `BodyShape` is a pure function of the measurements, in
`Shared/BodyShape.swift`. It's unit-tested like `BMI.swift`.

```swift
struct BodyShape: Equatable {
    var build: Double   // 0 = lean … 1 = heavy; from BMI
    var belly: Double   // 0 … 1; from waist ÷ height when logged, else follows build
}
static func shape(bmi: Double, waistCm: Double?, heightCm: Double) -> BodyShape
```

- **build:** BMI 17 → 0, and BMI 40 → 1, eased so the middle range (20–30), where real changes
  happen, gets the most visible change per BMI point. Clamped outside that range.
- **belly:** waist-to-height ratio 0.40 → 0, and 0.65 → 1, when a waist entry exists within 30 days
  of the weight used. This matters because BMI can't tell muscle from fat. A waist measurement makes
  the belly honest. Otherwise belly = build.
- **Reference shape:** BMI 22 with no waist logged is the art exactly as drawn (identity), so
  the MVP art needs no change.
- **Honesty rule:** the shape is a function of the measurements and nothing else. There's no
  "motivational" exaggeration and no slimming flattery. A test pins that the same numbers always
  give the same shape. The body never carries a category word such as "obese"; the Body screen's BMI
  scale already gives the category, where context is shown.
- An info line under the body says "Shape from your BMI 27.4 and waist (12 Dec). An estimate: BMI
  can't tell muscle from fat."

**2D: warp the same paths.** Every region (the outline and all 15 muscles) goes through one warp,
so the muscles stay on the body at every build:

- Each point is moved sideways from its region's own axis: the body's midline for the torso and legs,
  each arm's own axis for the arms.
- How far depends on height on the body, through a width profile:
  - little at the neck and wrists;
  - more at the chest, upper arms and thighs;
  - most at the waist and belly, driven by `belly`.
- The arms are then pushed outward by how much the torso widened at shoulder height, so they don't
  overlap it.
- Bezier control points warp with their points, so curves stay smooth.
- The back view uses the same profile, so the front and back always match.

The warp may look mechanical at the extremes. The fallback is three hand-drawn key builds (lean,
reference, heavy) with **identical path structure**, blended linearly. A test enforces the same
commands and point counts. That's more art work but a better look. Decide after seeing the warp in
the design canvas.

**3D: blend shapes.** The MakeHuman body (section 3.2) carries `lean`, `heavy` and `belly` shape
keys. `build` and `belly` map to their weights through RealityKit's `BlendShapeWeightsComponent`
(iOS 18, our target). A USD file with blend shapes loads as a `ModelEntity` with that component.

- **Known snag:** a developer forum thread reports Blender exports with blank blend-shape names that
  then don't update in RealityKit, while the same file worked in SceneKit.
- The spike (Phase 3) checks this first. The fallback is SceneKit's `SCNMorpher` for the body view.

**On the watch:** the 2D warp is just maths on the paths, so the watch shows the same shape. The
shape travels with the map as two numbers.

### 3.6 Before → now

The body morphs from how it was to how it is, while the training in between lights up. It's the
most motivating screen in the feature, and the most private.

- **"Before":**
  - The default is the **program start date** (Settings; Dec 2026).
  - The owner can pick another date, or "4 weeks ago" / "3 months ago".
  - The shape uses the weight entry nearest that date, within ±14 days, and the waist within ±30 days.
  - With no entry close enough, the date picker says so and offers the earliest entry instead.
- **"Now":** the latest entries.
- **The transition (in the app):**
  - About 3 s. The body morphs from the "before" shape to the "now" shape; in 2D the warp parameters
    are interpolated, in 3D the blend-shape weights.
  - Meanwhile the muscles fill in from grey with the volume trained between the two dates (the
    period's `MuscleWeek` load, scaled per week so a long period isn't all lime).
  - It ends with a short line: "Since 1 Dec: 38 workouts · 14 of 15 muscles trained", plus
    "−4.2 kg · waist −5 cm" only if body numbers are switched on.
- **Scrubbing:** a slider below the body runs through the months. Each logged weight is a keyframe, so
  dragging plays the change back and forth, labelled with the date.
- **Still version:** the "before" shape as a dashed outline behind today's filled body. That way the
  change reads in a still image and on the watch, without the animation.
- **Goal outline (optional):** if a weight goal is set on the Body screen, its shape can show as a
  faint third outline. Off by default.
- **Small changes stay small:** a 1-point BMI change is a small change in shape. That is the honest
  picture, and the numbers line carries the story. A test checks that the transition's first frame
  equals the "before" shape and its last frame the "now" shape, so nothing is amplified.
- **Hidden when there's nothing to show:** this needs two weight entries at least 14 days apart.
  Otherwise the card isn't shown.

---

## 4. Sharing

### 4.1 What can be shared

- **Week map card (image):**
  - front and back bodies;
  - the week's headline ("14 of 15 muscles trained", "Top: glutes · quads · shoulders");
  - workouts this week, minutes and kcal;
  - streak (`ShareCard` already has one).
- **Workout card (image):** today's muscles on the existing workout card
  (`MyFitness/ShareCardView.swift`, `ShareCard` in `Shared/WorkoutActivity.swift`). A small
  front/back pair sits beside the stats, so the card goes from "numbers" to "numbers + what I hit".
- **Spin or flip video:** a 4–6 s loop of the body turning, muscles lighting up in order of volume,
  ending on the headline. In Phase 2 it's the 2D flip; in Phase 3 the 3D turntable.
- **Before → now video (opt-in):** 6–8 s, 1080 × 1920.
  1. The "before" body with its date.
  2. The morph, with the muscles filling in.
  3. An end card with the period's training.
  4. Body numbers only if chosen.
- **Before → now image (opt-in):** the "then" outline behind today's body.

### 4.2 Sizes

| Target | Size | Notes |
|---|---|---|
| Instagram story, WhatsApp status | **1080 × 1920** (9:16) | Keep text inside the central ~1080 × 1420 (story UI covers the top and bottom ~250 px). |
| Instagram feed | **1080 × 1350** (4:5) | Today's card size. |
| WhatsApp chat, general | **1080 × 1080** (1:1) | Safe everywhere and previews uncropped. |
| X (Twitter) | **1600 × 900** (16:9) | Bodies side by side with stats on the right. Portrait is cropped in the timeline preview. |
| Video, all of the above | **MP4, H.264, 1080 × 1920 or 1080 × 1350, 30 fps, ≤ 8 s, ≤ 8 MB** | MP4 rather than GIF: all three take MP4, X turns GIFs into video anyway, and a GIF would be 5–10× bigger. |

- **Rendering:**
  - Each format is one SwiftUI layout rendered with `ImageRenderer`, as today. The share sheet's
    format chips switch the layout.
  - The video is rendered frame by frame (`ImageRenderer` for 2D, the offscreen renderer for 3D)
    and written with `AVAssetWriter`.
- **Sharing out:** through `ShareLink` with a `Transferable` that exports PNG or `.mpeg4Movie`.
  Saving to Photos is the share sheet's own option.

### 4.3 Privacy

- **Defaults:**
  - Off by default: body weight, BMI, waist and heart rate. Each is a toggle in the share composer,
    remembered per format.
  - Never shown: the name, the location or the exact time; the date only.
- **The body's shape is a body number.** A body drawn at your BMI shows roughly what you weigh, even
  with no number on it.
  - Share cards therefore use the **reference body** (section 3.5) by default, whatever the
    owner's BMI.
  - "Use my shape" is a separate toggle in the share composer, off by default, with a one-line note:
    "Shows your body shape from your weight."
  - Before → now cards and videos can't be made without it, so they're opt-in as a whole. They still
    keep the numbers line off unless chosen.
  - The in-app map uses the owner's shape (it's their phone). A setting can turn that off too.
- Our PNGs carry no location. `ImageRenderer` output has no EXIF.
- **Tests:**
  - The default card's text contains no "kg" body weight, "BMI" or "bpm".
  - The default card's body is the reference shape for any BMI (render with BMI 35 and compare
    against the reference render).
- The dumbbell weight (a training number, not a body number) stays on by default, as on today's card.
- A small "MyFitness" wordmark goes at the bottom (with an optional abhicodes.com line, off by
  default).
- Nothing is uploaded. Sharing is the iOS share sheet only, matching "no server".

---

## 5. Screens

### 5.1 Where it appears

- **Progress:** a "Muscles this week" card near the top, under the totals, before Personal records.
  Tapping it opens the full map.
- **Workout summary** (iPhone `WorkoutSummaryView`, watch `SummaryView`): "Today's muscles" with a
  small front/back pair, and the share button using the new card.
- **Watch:** a page in the watch app showing this week's map and the untrained list. Later, a Smart
  Stack widget ("Fresh: legs · Recovering: shoulders").
- **Timeline editor and import:** the unmapped-exercise chip and the tagging sheet.
- **Today, later:** a one-line hint under today's planned workout: "Hits glutes, quads: both ready".

### 5.2 Screens to design (for the canvas; not drawn yet)

1. **Progress: muscle map card.** Mini front and back bodies in the volume colours, "13 / 15 trained",
   untrained chips, and a "3 min not mapped" note when it applies.
2. **Muscle map (full screen):**
   - period picker: This week, Last 7 days, 4 weeks;
   - mode switch: Volume, Recovery, Balance (untrained);
   - front and back, or the flip;
   - a colour legend;
   - a ranked list of muscles with minutes and sets;
   - share button.
3. **Muscle detail sheet** (tap a muscle):
   - minutes and sets this week against the reference week;
   - the exercises and workouts that hit it;
   - last trained and recovered %;
   - an 8-week mini chart;
   - "hardest moves" by heart rate, once 2.5 lands.
4. **Workout summary: today's muscles** block (iPhone and watch versions).
5. **Share composer:**
   - format chips: Story 9:16, Post 4:5, Square 1:1, X 16:9;
   - content: Week or This workout;
   - toggles: stats, heart rate, body weight (off);
   - still or video;
   - live preview.
6. **The share cards themselves:** week card and workout card, in each of the four formats, plus
   the video's start, middle and end frames.
7. **Tag muscles sheet:**
   - the exercise name, the body (tap once primary, twice secondary), kind (work, cardio, stretch);
   - a "Suggest with Gemini" button and a "guessed" badge;
   - reached from the editor chip.
8. **Timeline editor: unmapped chip and muscle dots** next to each exercise row.
9. **Settings → Muscle map:**
   - body (male or female; filled in from Apple Health, see 3.7) and the one-time "Which body?"
     question when Health doesn't say;
   - "Shape from my BMI" on or off (in the app);
   - "not a goal" muscles;
   - recovery speed;
   - show on watch;
   - acknowledgements (licences).
10. **Watch: muscle map page** (front and back side by side) and the **Smart Stack widget**.
11. **Phase 3: 3D viewer** (drag to spin, tap a muscle, auto-rotate on open) and its share turntable
    frames.
12. **The body at three builds** (lean, reference, heavy; and heavy with a belly), front and back, so
    the owner can judge the warp before it's built. Include the info line ("Shape from your BMI …").
13. **Before → now screen:**
    - the before and now dates with a date picker;
    - the morph's start, middle and end frames;
    - the month slider;
    - the still version (the "then" outline behind today's body), with the goal outline shown on;
    - the numbers line on and off.
14. **Share composer with "Use my shape"** and its note; the before → now share card and the
    video's key frames.

---

## 6. Phases

Sizes: S ≈ a day, M ≈ 2–4 days, L ≈ a week+, XL ≈ 2 weeks+ (evenings, a solo developer with Claude).

### Phase 0: capture the data (S, do now)

- Add `seconds` and `plannedSeconds` to `ExerciseResult`, filled from `SegmentRecorder` on whichever
  device recorded it. They're carried and merged with the existing array, and exported in the CSV as
  an extra column of `name:seconds` pairs.
- **Tests first:**
  - Codable round-trip; old JSON without the fields still decodes.
  - `merging` keeps known seconds over nil, and the longer of two.
  - A time never exceeds the planned length (lock the phone, come back 10 minutes later).
  - The done entries agree with `exercisesDone(_:)`: a skipped exercise has no seconds or too few,
    and two pieces of one exercise sum.
- **Risk:** the 2.5 / 3.1 code is fresh. Read `ExerciseResults.swift` and its tests first, and
  change it only by adding fields.

### Phase 1: MVP (L)

- `ExerciseMuscles.json` for all built-ins, `MuscleID`, `MuscleResolver` with steps 1–3 (override,
  table, compound) and `.unknown`.
- `MuscleWeek`: volume per muscle, sets, untrained, stretched, reference-week thresholds,
  estimated-week fallback.
- 2D art: convert the MIT SVG front and back paths once into `Shared/Muscles/BodyPaths.json`, plus a
  tiny SVG-path parser (M/L/C/Q/Z, absolute and relative) to `Path`. Then `MuscleMap2DView`.
- The male and female bodies from the start, picked from Apple Health's biological sex, with the
  one-time question and the setting (section 3.7).
- Progress card, full map screen (Volume and Balance modes; no recovery yet), workout summary block.
- Share: the week card and the workout card with muscles, in 4:5 and 9:16, through the existing
  `ShareLink` path.
- Design first: screens 1, 2, 4, 6 (4:5 and 9:16) in the canvas before code.
- **Tests first:**
  - Section 1.6 (coverage, validity, normalisation, art coverage).
  - `MuscleWeek` golden tests: a fixture week of records gives exact loads, with sided halving,
    cardio factor, stretch excluded, walk excluded, Monday-week edges in a fixed time zone, and a skip
    giving zero.
  - The reference week puts each trained muscle at full.
  - The SVG parser on known paths.
  - Share card sizes (`ImageRenderer` output is 1080 × 1920 and 1080 × 1350).
  - The privacy default (no body weight text).
- **Risks:**
  - Tagging is a judgement call. Keep it consistent rather than perfect, and let overrides fix it.
  - The SVG art may need retouching to match the brand.

### Phase 2: depth (L)

- Recovery mode and states (section 2.4); muscle detail sheet; "not a goal"; recovery-speed setting.
- Resolver steps 4–7: fuzzy, keywords, Gemini `muscles` field at import plus "Suggest muscles",
  tagging sheet, editor chip.
- Dumbbell load factor (needs 3.1); "hardest moves" by heart rate (needs 2.5).
- The flip (2.5D) on screen, and the flip MP4 share video; Square and X formats.
- Watch page (same paths) with the map sent over WatchConnectivity as `[MuscleID: shade]`. The watch
  doesn't need the log.
- **Tests first:**
  - Recovery maths: one dose, two doses, the clamp, speed scaling, state thresholds.
  - Fuzzy thresholds; each keyword rule; Gemini decoding and cleaning.
  - Override persistence; the load factor at 0 / 4 / 8 / 12 kg (capped).
  - Video writer produces an MP4 of the expected length and size (a short 10-frame render in a test).
- **Risks:**
  - Recovery can feel made up; keep the wording humble.
  - Gemini mis-tags; mitigated by the "guessed" badge and one-tap correction.

### Phase 2b: your shape, and before → now (M–L)

- `BodyShape` from BMI and waist (section 3.5). The 2D warp of every region, with the info line and
  the setting. Design screen 12 first and decide warp versus hand-drawn key builds there.
- The before → now screen: the date picker, the morph, the month slider, the still "then" outline and
  the optional goal outline.
- Share: "Use my shape" (off by default), the before → now image, and the 6–8 s video (reusing
  Phase 2's video writer).
- The watch shows the owner's shape (two numbers sent with the map) and the "then" outline.
- **Tests first:**
  - `BodyShape`: BMI 17 → 0, BMI 40 → 1, clamps outside, monotonic, BMI 22 with no waist = reference.
    A waist within 30 days overrides belly; an older one is ignored.
  - The warp: identity at the reference shape. All points stay inside the canvas at both extremes. A
    muscle's centre stays inside the outline at every build (sampled).
  - Before/now picking: the nearest weight within ±14 days; none → nil; the earliest-entry offer.
  - The transition: frame 0 = before, last frame = now, nothing outside that range in between.
  - Privacy: the default share body is the reference shape for any BMI. Before → now can't be shared
    without "Use my shape".
  - Hidden with fewer than two weights 14 days apart.
- **Risks:**
  - **Body image.** A body that grows heavier on screen can sting. Keep the tone neutral (no
    category words on the body, no red), make the shape a switch, and never push it into a
    notification.
  - BMI misreads a muscular build as heavy. The waist entry and the info line soften this. Say so
    plainly rather than hide it.
  - The mechanical look of the warp at the extremes (fallback: key builds).

### Phase 3: 3D (spike S, then L–XL)

**As built (11 Dec 2026), where it differs from the plan below:**
- **SceneKit, not RealityKit.** The body is coloured per vertex (each vertex stores its muscle and
  how deep inside it), which SceneKit takes as a plain geometry source; RealityKit has no simple
  per-vertex colour. A small surface shader adds the lime glow.
- **Our own binary file, not USDZ** (`Body3D/Body3D-<sex>.bin`, format in
  `tools/muscle-3d/pack_body.py`): positions, the top two muscles per vertex with their strengths
  (so edges blend instead of switching), 16-bit indices and the `lean`, `heavy`, `belly` deltas.
  Built in Blender with MPFB 2 by `tools/muscle-3d/export_all.py`. ~2.4 MB per sex.
- **107k triangles, not ≤ 60k.** It renders smoothly on the simulator; to be checked on the
  owner's iPhone. Decimate later if it isn't.
- **Morphs on the CPU** (`Body3DMesh.positions(for:)`), not blend-shape components: the same
  weights as the 2D warp, applied once per shape change.
- **Picking** by hit-test triangle → the muscle with the most strength on its three vertices.
- **Legend:** Worked (lime) and Edge of the muscle (amber). Helpers (blue) wait until the report
  marks them.
- **Acknowledgements:** none yet. MakeHuman's assets are CC0, so no credit is required; add one when
  an Acknowledgements screen exists.
- The turntable share video and the 3D before → now stay with the share step (step 5).

- **Spike (2 days, a throwaway branch):**
  - The Blender pipeline from section 3.2 gives a MakeHuman body with 15 muscle regions and the
    `lean`, `heavy` and `belly` shape keys, as one USDZ.
  - `RealityView` shows it with per-region colours, and its blend shapes respond through
    `BlendShapeWeightsComponent`. A morph from before to now plays.
  - An offscreen 72-frame turntable is captured.
  - **Go/no-go** on: looks; ≤ 60k triangles; ≥ 60 fps on the owner's iPhone; the blend-shape names
    surviving export (else `SCNMorpher`); the export working.
- **Build:**
  - `MuscleMap3DView` (drag to spin, tap to pick by entity name → `MuscleID`, auto-turn to the
    most-trained side), emissive glow, a 2D/3D toggle in the map screen.
  - Turntable MP4 share video, and the before → now video in 3D (morph while turning).
  - `BodyShape` drives the blend-shape weights: the same numbers as the 2D warp.
  - Acknowledgements (MakeHuman, and the MIT 2D art).
  - The watch keeps 2D.
- **Tests first:**
  - Every `MuscleID` has exactly one material region of that name in the bundled USDZ (load it in a
    test).
  - The USDZ has the `lean`, `heavy` and `belly` blend shapes.
  - `BodyShape` → blend-shape weights: reference = all 0; the extremes = 1.
  - The shade → material mapping.
  - Turntable frame count and size.
- **Risks:**
  - Asset time; a grisly look; licence attribution forgotten (the test can check that the
    acknowledgements text names the model's source).
  - The USDZ adds a few MB to the app (fine).

### Phase 4: later ideas (each S–M)

- **Balance over 4 weeks:** "Your push:pull ratio is 3:1", and which saved video would fill the gap.
- **"Plan suggests":** under Today, which routine video best hits the muscles that are ready and
  untrained.
- **Widgets:** a medium iPhone widget with the week map.
- **Per-side map** (left/right) using the sided data already stored. The TeamBuildr fork of the art
  splits sides.
- **Not planned:** PeakBFF-style strength ranks per muscle. Ranks need 1-rep-max lifts and strength
  standards, which don't fit timed HIIT with light dumbbells.

---

## 7. Prior art (what we take, what we don't)

- **openGym:** a front and back body with three readings: where the volume went, what is still
  recovering, and what went untrained (over a week, a month or all time). It has a
  Balance | Fatigue | Strength switch on its Stats muscle card. We take the three modes, without
  Strength.
- **Fitbod:** a 0–100 % recovery per muscle group (under 50 % = "mostly fatigued"), a "Fresh muscle
  groups" list, and manual editing of recovery levels. The formula isn't public. We take the
  percentage and the fresh list, with our own simple, explained formula.
- **Strava:** a muscle map for strength activities. It shows the map is now expected even in
  cardio-first apps.
- **PeakBFF** and rank apps (Built, Caliber, TierLift): per-muscle ranks from lift standards. We
  don't take these (see Phase 4).

## Sources

- [Z-Anatomy: models of human anatomy (CC BY-SA 4.0)](https://github.com/Z-Anatomy/Models-of-human-anatomy) · [Z-Anatomy app repo](https://github.com/LluisV/Z-Anatomy)
- [BodyParts3D licence (CC BY 4.0, updated 2025-02-27)](https://dbarchive.biosciencedbc.jp/en/bodyparts3d/lic.html) · [BodyParts3D download](https://dbarchive.biosciencedbc.jp/en/bodyparts3d/download.html)
- [react-native-body-highlighter (MIT)](https://github.imc.re/HichamELBSI/react-native-body-highlighter) · [react-body-highlighter](https://github.com/giavinh79/react-body-highlighter) · [TeamBuildr fork (sides split)](https://www.jsdelivr.com/package/npm/@teambuildr/react-native-body-highlighter)
- [Sketchfab: practice muscle anatomy study (CC BY)](https://sketchfab.com/3d-models/bodybuilder-man-anatomy-practice-basemesh-67f60a34b71e497ead72645e8c5e9151) · [practice muscular man (CC BY)](https://sketchfab.com/3d-models/practice-muscular-man-anatomy-study-90a65453592b40b6b3e90f0685e5ba7d)
- [openGym README](https://raw.githubusercontent.com/DuarteSantos8/openGym/main/README.md) · [openGym v1.2.6 release (recovery view)](https://newreleases.io/project/github/DuarteSantos8/openGym/release/v1.2.6)
- [Fitbod: muscle recovery help](https://help.fitbod.me/hc/en-us/articles/360006269014-Muscle-Recovery) · [Fitbod blog: muscle recovery](https://fitbod.me/blog/muscle-recovery/)
- [Strava: muscle map for strength activities](https://support.strava.com/hc/en-us/articles/15401529-muscle-map-for-strength-activities)
- [MakeHuman: licence (exports CC0)](https://static.makehumancommunity.org/about/license.html) · [MakeHuman FAQ: 2020 licence change](https://static.makehumancommunity.org/oldsite/faq/what_changed_regarding_the_license_in_2020.html)
- [RealityKit BlendShapeWeightsComponent (iOS 18)](https://developer.apple.com/documentation/realitykit/blendshapeweightscomponent.md) · [Apple forums: USDZ blend shapes workflow](https://developer.apple.com/forums/thread/766484)
- [WWDC25 session 288: SceneKit to RealityKit](https://developer.apple.com/videos/play/wwdc2025/288/) · [Apple forums: SceneKit deprecation](https://developer.apple.com/forums/thread/795520)
