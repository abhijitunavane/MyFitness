# Fitness Watch App: project brief

A personal iPhone + Apple Watch workout app (SwiftUI, HealthKit, WatchConnectivity) for the owner's own use. It does what Apple Fitness+ does for Apple's videos, but for the owner's favourite YouTube workouts: the watch shows the current exercise, a countdown, rest periods and what's next, and it supports skipping. It also covers dumbbell training, a weekly routine, a calendar of completed workouts, and progress tracking. The app is called MyFitness.

## Owner's goal and routine (decided 4 Dec 2026)
- **Goal:** fat loss over 6 months, Dec 2026 to Jun 2027. Trains at home with dumbbells.
- **Weekly routine:**
  - Mon, Wed, Fri: bodyweight HIIT, video `cbKkB3POqaY`
  - Tue, Thu: standing HIIT with dumbbells, video `WxAkMuXERBE`
  - Sat: brisk walk, 45-60 min
  - Sun: easy walk plus stretching, or rest
- **Phases:**
  - Month 1: dumbbells 2-4 kg
  - Months 2-3: dumbbells 5 kg
  - Months 4-6: dumbbells 6-8 kg
  - Every 4th week is a lighter week.

## Built-in video timelines (the first two by growingannanas)
### `cbKkB3POqaY`: bodyweight HIIT
Length 1699 s; the first exercise starts at 15 s (measured 4 Dec 2026 against the video's own on-screen counter).
- **Round 1 (40 s on / 10 s off):** Standing Jacks, 4 Crunches + 4 Squat Pulses, Squats, Walk It Out, Reach Up & Down, Plank Side Steps, Push Up + Child's Pose, Split Squat R, Split Squat L, Step Back Burpee, Plank Toe Tap, Squat + Crunch, Slow Climbers, Squat + 3 sec hold, Shoulder Taps, Superman, Push Ups, Low Plank Leg Raises.
- **Round 2 (30 s on / 10 s off):** Crunches, Lean Back Body Twists, Reach + Knee Hug, Legs In Up Down, Ab Hold, 1 Leg Glute Bridge R, 1 Leg Glute Bridge Pulses R, 1 Leg Glute Bridge L, 1 Leg Glute Bridge Pulses L, Step Back Burpee + 2 Punches, Leg Lift + Push Up R, Leg Lift + Push Up L, Plank Front Back Walk, Low Plank Dips, Low Plank Hold.
- **Cool-down (30 s on / 10 s off):** Child's Pose, Deep Lunge R, Deep Lunge L, Inhale Exhale.
- **Breaks between rounds:** 5 s longer than the usual rest before Round 2 (starts at 920 s) and before the Cool-down (starts at 1525 s). The last exercise ends at 1675 s.

### `WxAkMuXERBE`: 30-min standing HIIT with weights
Length 34:33; the first exercise starts at 15 s (measured 4 Dec 2026). The Cool-down starts at 1825 s, after a break 10 s longer than the usual rest; the last stretch ends at 2055 s.
- **Workout (50 s on / 10 s off):** Squat + Pulse, Standing Knee + Toe Tap, Good Morning + Reverse Lunge, Front Kicks, Dumbbells to Floor Sumo Squats, Sumo Pulses, Romanian Deadlift + Row, One Arm Thruster R, One Arm Thruster L, Romanian Deadlift + Reverse Lunge, Dumbbell Overhead Swing, Dumbbell Row + 3 sec hold, Alternating Shoulder Press, Gorilla Row, Overhead Hold March, Dumbbell Swings, Tricep Extensions, Reverse Lunge + Curl, Curl + Press, Squat + 2 x Press, Goblet Squat + Pulse, Goblet Duck Walk, Reach Up + Down, Goblet Side Squats R, Goblet Side Squats L, Split Squats R, Split Squats L, Arnold Press, Shoulder Press Pulses, Thrusters.
- **Cool-down (30 s on / 10 s off):** Quad Stretch R, Quad Stretch L, Wide Leg Side Swing, Chest Opener + Forward Fold, Hamstring Calf Stretch R, Hamstring Calf Stretch L.

### `l9_SoClAO5g`: 20-min full body with dumbbells (Caroline Girvan, added 8 Dec 2026)
Length 24:02; the first exercise starts at 74 s (1:14). 19 exercises at 40 s on / 20 s off, then a 20 s rest and the 1-minute Maker (20:14 to 21:14). Timings read from the video's on-screen timer by video analysis, not yet checked by hand.
- **Workout (40 s on / 20 s off):** Chest Press, Alternating Chest Press, Deadstop Chest Press, Suitcase Squat, Slow Lower Goblet Squat, 1/2 Rep Squats, Renegade Row R, Renegade Row L, Alternating Renegade Row, Static Lunge R, Static Lunge L, Forward Lean Lunge R, Forward Lean Lunge L, Shoulder Press, Arnold Press, Push Press, Slow RDL, RDL + Pause at Bottom, 1/2 Rep RDL.
- **Finisher:** Maker (60 s).

## Key design decisions
- **Video sync:** the iPhone plays the video through the YouTube IFrame Player API inside a `WKWebView`. `getCurrentTime` drives the timeline, so ads don't throw it off. The watch gets updates over WatchConnectivity. If the video is unavailable, the workout runs as a timer only. The embed must identify itself with the app's bundle ID as its origin (`https://com.abhicodes.myfitness`). Claiming youtube.com as the origin makes YouTube refuse with error 152.
- **Health data:** `HKWorkoutSession` with `HKLiveWorkoutBuilder` and the activity type `.highIntensityIntervalTraining`. Each exercise is saved as a workout event or segment. Calories come from HealthKit itself.
- **Skipping:** the user can skip the current exercise or mark it "always skip". Turning the Digital Crown goes back. The video seeks to match.
- **Dumbbell weight:** logged for each workout so progress shows over time.
- **Data:** stays on the device and is saved to the Health app. Export to CSV. No server.
- **Importing any video (decided 5–6 Dec 2026):** paste a YouTube link. The app reads the title,
  length and description; chapters ("0:15 Squats") become the plan. Otherwise Google Gemini (the
  owner's own key, kept in the Keychain, sent in the `x-goog-api-key` header) watches the video and
  returns the plan as JSON. Either way it opens in an editor, which also offers a work/rest pattern
  and a tap-along mode (play the video, tap Exercise and Rest). Workouts are saved in `WorkoutStore`;
  any of them, the built-ins too, can be edited or deleted, and Settings restores the built-ins.
- **Editable routine:** each weekday picks a video, a brisk walk or rest; deleting a video in use turns
  its days into rest days. The program start date is set in Settings. Both sync to the watch.
- **Coaching cues:** a 3-2-1 countdown, the exercise name and "Rest, next …", spoken on the iPhone and
  tapped on the watch; a seek never sets off a burst. Switches in Settings.
- **Signing:** a free Apple account means the app must be reinstalled every 7 days. Plan: a weekly launchd job that runs `xcodebuild -allowProvisioningUpdates` and then `xcrun devicectl device install app`. The paid account ($99/year) removes the need. Check whether HealthKit works with a free account.

## Roadmap
- **v1 core:**
  - Exercise library.
  - Video HIIT with both timelines above: watch screens, skip, and "always skip".
  - Saving workouts to the Health app.
  - Logging dumbbell weight.
  - Basic calendar.
- **v2 routine:**
  - The weekly plan above as the default.
  - Reminders.
  - Watch-face complication showing today's workout.
  - Streaks where planned rest days don't break the streak.
  - Siri.
- **v3 insights:**
  - Average heart rate on the same video over time.
  - Personal records.
  - Muscle map.
  - Weight trend and waist measurements.
  - Recovery.
- **v4 polish:**
  - Live Activity.
  - Share cards.
  - Multi-week programs.
  - Claude reading a new video's description to build its timeline.

## Decided 4 Dec 2026
- **Starting a workout:** from both. Video workouts start on the iPhone, or from the watch, which then opens the player on the iPhone. Timer-only workouts and walks can run on the watch alone.
- **Why not an existing app:** Intervals (App Store) imports YouTube routines, but it doesn't play the video, it drifted (its import of `WxAkMuXERBE` dropped the cool-down), and it showed no calories. Live watch calories and heart rate plus timing locked to the video are the core of this app.
- **App name:** MyFitness.
- **Repo:** https://github.com/abhijitunavane/MyFitness (public). Push after every finished change.
- **Brand:** abhicodes (abhicodes.com, for a future portfolio site). Bundle IDs use com.abhicodes.*.
- **Design:** https://claude.ai/artifact/3p3ED7YcHm5kGZsUrrN942. Dark UI, lime #C6F432 for work, blue #5B9BFF for rest, Inter and Space Grotesk fonts.

