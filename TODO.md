# MyFitness: open TODOs

Gaps found after steps 1–7 (4 Dec 2026). Tick them off as they're fixed.

## Behaviour
- [x] **Phone app in the background:** tested 6 Dec 2026 on the real devices: the video and the watch
      both stop, which is fine.
- [x] **watchOS ends the workout session itself** (rare): fixed 6 Dec 2026, the watch remembers ended
      workout IDs (`EndedWorkouts`) and doesn't restart them.

## Decide
- [ ] Program start date: `Program.standard` assumes Monday 30 Nov 2026, so Mon–Thu of this week
      show as missed. Move it to Monday 7 Dec if the program should start fresh next week.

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

## Housekeeping
- [ ] Push `scaffold-v1` and open a PR (nothing is pushed yet).
- [ ] Decide whether `.claude/` (the code-reviewer skill) belongs in the repo.

## Installing on the real devices (notes, 4 Dec 2026)
- The watch is an Apple Watch SE (1st gen); it can't go past watchOS 10, so the watch app targets watchOS 10.
- Xcode 27.2 didn't see the watch at first. What fixed it: unplug the iPhone, Settings → General →
  Transfer or Reset iPhone → Reset → Reset Location & Privacy, plug back in and Trust, then wake the
  watch at once and accept its Trust prompt.
- The watch must be awake when building, or it isn't added to the signing profile. Build the
  `MyFitnessWatch` scheme for the watch once (`-allowProvisioningDeviceRegistration`), then the
  `MyFitness` scheme for the iPhone, and install with `xcrun devicectl device install app`.
