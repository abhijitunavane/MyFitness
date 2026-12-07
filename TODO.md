# MyFitness: open TODOs

Gaps found after steps 1–7 (4 Dec 2026). Tick them off as they're fixed.

## Behaviour
- [x] **Phone app in the background:** tested 6 Dec 2026 on the real devices: the video and the watch
      both stop, which is fine.
- [x] **watchOS ends the workout session itself** (rare): fixed 6 Dec 2026, the watch remembers ended
      workout IDs (`EndedWorkouts`) and doesn't restart them.

## Decide
- [x] Program start date: chosen in Settings → Weekly routine and start date (6 Dec 2026). Still
      defaults to Monday 30 Nov 2026; move it to 7 Dec there if the program should start fresh.

- [ ] A video opened on the phone while a walk or watch timer runs: the watch keeps its own workout
      and ignores the phone's (by design). Decide whether it should offer to switch.
- [x] Timer workouts on the watch follow the "always skip" list: the phone sends every list in the
      application context (`SkipLists`), fixed 6 Dec 2026.

## Check on real devices (the simulator can't show these)
- [ ] Digital Crown → Back: does one deliberate turn trigger once? Tune `CrownBackDetector(threshold:)`
      and the crown sensitivity in `WorkoutView`.
- [x] Active calories rise during a workout (tested 6 Dec 2026 on the real watch).
- [x] Ads in the in-app player don't knock the countdown out of step (no ads shown in testing, 6 Dec 2026).
- [x] HealthKit works with a free Apple account (entitlement + 7-day provisioning). Confirmed 4 Dec 2026
      on the owner's iPhone 17 and Apple Watch SE (1st gen, watchOS 10.6.2).
- [ ] Weekly reinstall job: launchd + `xcodebuild -allowProvisioningUpdates` + `xcrun devicectl device install app`.

## Verify
- [ ] On real devices, the watch's queued record (`transferUserInfo`) reaches the phone when the phone
      app was closed. In the simulator only the live-message copy arrived.
- [ ] Read a saved workout back from Health and confirm each exercise is a named segment.

## v2 routine (built 6 Dec 2026)
- [x] Weekly plan as the default (Today tab), streaks where Sundays don't break the streak.
- [x] Reminders: bell on Today; one per planned day at 7:00 by default, two weeks ahead.
- [x] Watch-face complication / Smart Stack widget: today's workout, weight and length.
- [x] Siri: "Start today's workout in MyFitness", "What's my workout today in MyFitness".
- [ ] Try the Siri phrases and add the complication to a face on the real devices.
- [ ] The complication doesn't show whether today is already done (needs an App Group shared with the
      watch app; check it works on the free account first).
- [ ] Reminders are planned 14 days ahead; they stop if the app isn't opened for two weeks.

## Import, routine, insights, cues, polish (built 6 Dec 2026)
Installed on the iPhone 6 Dec 2026: the Live Activity extension signs with the free account. The
watch build was installed directly the same day (with the PAUSED label and faster Gemini import).
Check on the real devices:
- [ ] **Gemini import:** add a key from Google AI Studio in Settings → Gemini, import a video with no
      chapters, and check the plan against the video. Note how far off the timings are.
- [ ] **Import from chapters:** a video whose description has timestamps fills the editor straight away.
- [ ] **Imported workouts on the watch:** an imported video shows on the watch's Home and runs as a
      watch timer (timelines go over `transferUserInfo`).
- [ ] **Edited routine on the watch:** change a day; the watch's Home shows it.
- [x] ~~Spoken cues over the video on the iPhone~~: speech moved to the watch on 7 Dec 2026 (see below).
- [ ] **Watch taps:** the countdown taps line up with the video's seconds; no double taps.
- [ ] **Live Activity:** lock the phone mid-workout. (In the simulator the video pauses in the
      background, so the countdown freezes, as expected.) Check the Dynamic Island while another app
      is open.
- [ ] **Body log in Health:** a weight entered in the app shows in Health; a smart-scale reading in
      Health shows in the app; deleting one in the app doesn't bring it back.
- [ ] **Share card:** share to Photos and Instagram; check the PNG size (1080 × 1350).

## Feedback fixes (built 7 Dec 2026, not yet installed)
Commits d8acf2c, bd18b7c and 3eab4bf. Install on both devices, then check:
- [ ] **Voice on the watch:** "3, 2, 1" (all three numbers), the exercise name and "Rest, next …" are
      spoken by the watch, not the iPhone. Try it with the wrist down and with music or the video
      playing (other audio should dip, not stop). The switch is Settings → "Spoken cues on the watch".
- [ ] **Skip lands on the rest:** Skip goes to the rest before the next exercise and says "Rest, next …";
      Skip again during that rest goes straight to the exercise. The video seeks to match.
- [ ] **Gemini background job:** import a video with no chapters. The waiting card should say "Running
      on Google's side"; lock the phone for a minute, unlock, and it should still finish. Cancel should
      stop it. Check AI Studio usage shows Flash-Lite, not 3.8 Flash. (Never tried against the real API.)
- [ ] **Notification opens the video:** with the iPhone app in the background, start a video workout
      from the watch, tap the notification on the iPhone; the player should open. Also try with the app
      fully closed, and with another workout already open. (The simulator couldn't show the notification.)

Follow-ups:
- [ ] The watch complication can't show imported workouts' titles or the edited routine: the widget
      runs in its own process with its own (empty) `WorkoutStore` and default `PlanSettings`. Needs an
      App Group (`group.com.abhicodes.myfitness`) on the watch app and the widget. Try it at the next
      device install; if free provisioning refuses it, leave the default routine.
- [ ] Muscle map and recovery (v3) aren't built yet.
- [ ] Multi-week programs (v4) aren't built yet; the routine is one week that repeats.
- [ ] Share preview in the share sheet shows a plain icon, not the card.

## Water logger and watch pages (built 7 Dec 2026)
- [ ] **Log and Undo on the iPhone:** tap Glass and Bottle on Today; the Health app should show each
      under Nutrition → Water, and Undo within 5 s should remove it there too. (Checked in the simulator.)
- [ ] **Reminder:** with the check time a few minutes ahead and under half the goal, the nudge should
      come; drink past half first and it shouldn't. Also after logging on the watch with the phone locked.
- [ ] **A drink on the watch** (home's Water page, or the third page during a workout): Today on the iPhone should show it within
      a few seconds, before Health sync brings the sample.
- [ ] **Settings sync:** change a size or the goal on the phone; the watch should follow.
- [ ] **Fixes of 7 Dec evening (on the devices):**
  - Log water on the watch's Water page: it stays on that page, and Undo is right there.
  - End a walk started from Walks, or a timer from Other workouts: the watch comes back to that page.
  - Start on the watch: it shows "Check iPhone" for up to 20 s, then Start again. Tapping twice
    no longer closes and reopens the workout on the iPhone, and nothing restarts after a workout ends.
  - The "start the video your watch asked for" notification: tap it with the app in the background,
    and again with the app closed. The workout should open both times. If not, check the `watch-sync`
    log for "Opening … from the notification".
- [ ] **Watch home pages:** the Digital Crown should page Today → Water → Other workouts → Walks (the
      simulator only paged with swipes). Start on Today should open the video on the iPhone.
- [x] Water widgets (built 7 Dec 2026): iPhone small (tap logs the first size), medium (Glass and
      Bottle buttons), lock screen ring; watch complication and Smart Stack (a tap opens Water). They
      read the App Group `group.com.abhicodes.myfitness`. Checked in the simulator: the medium
      widget's button logs to Health without opening the app.
- [ ] **Widgets on the devices:** add the medium widget, tap + Glass, and check Health. Add the water
      complication to a watch face; tapping it should open the Water page. A drink logged on the
      iPhone shows on the watch face only after the watch app has opened (it has its own copy).
- [ ] Siri: "Log a bottle in MyFitness" (in the design) isn't built yet.

## Gemini import by blocks (built 7 Dec 2026)
Gemini now returns blocks (start M:SS, work, rest, exercise names) and the app works out every time.
Long videos go as two clips: the first 3 min every second at high resolution, the rest at low.
Full Flash is asked first (20 free a day), then Lite.
- [ ] Import `UItWltVZZmE` (Chloe Ting: 0 s rest inside a set, 30 s between sets) and check the starts against the video.
- [ ] Import `gUpwkTsvAMs` (50/10 work, then a 30/10 cool-down) and check the cool-down starts on time.
- [ ] Check whether Google accepts two clips of one video, or the import falls back to the whole video (slower but fine).
- [ ] The import ended with no exercises on 7 Dec. If a two-clip job fails or finds nothing, the same
      model now tries the whole video. If it still fails, the reason is in the iPhone's log
      (Console, subsystem com.abhicodes.myfitness, category gemini), and in the note at the top of the editor.

## Housekeeping
- [x] Repo: https://github.com/abhijitunavane/MyFitness (public), `main` and `scaffold-v1` pushed 6 Dec 2026.
- [x] `.claude/` (the code-reviewer skill) is in the repo; `.claude/settings.local.json` is ignored.

## Installing on the real devices (notes, 4 Dec 2026)
- The watch is an Apple Watch SE (1st gen); it can't go past watchOS 10, so the watch app targets watchOS 10.
- Xcode 27.2 didn't see the watch at first. What fixed it: unplug the iPhone, Settings → General →
  Transfer or Reset iPhone → Reset → Reset Location & Privacy, plug back in and Trust, then wake the
  watch at once and accept its Trust prompt.
- The watch must be awake when building, or it isn't added to the signing profile. Build the
  `MyFitnessWatch` scheme for the watch once (`-allowProvisioningDeviceRegistration`), then the
  `MyFitness` scheme for the iPhone, and install with `xcrun devicectl device install app`.
