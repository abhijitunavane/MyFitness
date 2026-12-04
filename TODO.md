# MyFitness: open TODOs

Gaps found after steps 1–7 (4 Dec 2026). Tick them off as they're fixed.

## Behaviour
- [ ] **Phone app in the background:** the YouTube video stops, but the watch keeps counting and the
      Health workout keeps running until 10 minutes of silence end it. Fix: on `scenePhase` background,
      send a paused snapshot (and on return, a fresh one).
- [ ] **watchOS ends the workout session itself** (rare): the next snapshot from the phone starts a
      second workout. Fix: remember that this workout ID was ended and don't restart it.

## Decide
- [ ] Program start date: `Program.standard` assumes Monday 30 Nov 2026, so Mon–Thu of this week
      show as missed. Move it to Monday 7 Dec if the program should start fresh next week.

- [ ] A video opened on the phone while a walk or watch timer runs: the watch keeps its own workout
      and ignores the phone's (by design). Decide whether it should offer to switch.
- [ ] Timer workouts on the watch don't use the "always skip" list (it lives on the phone).
      Sync it to the watch via the application context if wanted.

## Check on real devices (the simulator can't show these)
- [ ] Digital Crown → Back: does one deliberate turn trigger once? Tune `CrownBackDetector(threshold:)`
      and the crown sensitivity in `WorkoutView`.
- [ ] Active calories rise during a workout (the simulator only fakes heart rate).
- [ ] Ads in the in-app player don't knock the countdown out of step.
- [x] HealthKit works with a free Apple account (entitlement + 7-day provisioning). Confirmed 4 Dec 2026
      on the owner's iPhone 17 and Apple Watch SE (1st gen, watchOS 10.6.2).
- [ ] Weekly reinstall job: launchd + `xcodebuild -allowProvisioningUpdates` + `xcrun devicectl device install app`.

## Verify
- [ ] On real devices, the watch's queued record (`transferUserInfo`) reaches the phone when the phone
      app was closed. In the simulator only the live-message copy arrived.
- [ ] Read a saved workout back from Health and confirm each exercise is a named segment.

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
