<p align="center">
  <img src="Resources/AppIcon.png" width="120" alt="FitTrack app icon">
</p>

# FitTrack

An iPhone fitness app for logging workouts, tracking routes and steps, and training to music. Built with SwiftUI.

**Developed by SA Brothers**

[Watch the intro video](Marketing/FitTrack-intro.mp4)

## Features

**Today**
- Daily activity goal, steps, distance and floors
- Water tracking, with optional reminders you can answer from the notification

**Workouts**
- Quick logging for running, walking, hiking, cycling, swimming, strength, HIIT, yoga and more, with a calorie estimate
- Strength sessions with sets, reps, weights and a rest timer
- Gym plans for dumbbells or a full gym, with set and rep targets, form tips and your last weights filled in
- Automatic logging of walks, runs, hikes and rides from the iPhone's motion history

**Routes**
- Live GPS tracking on a map, with auto-pause and elevation profiles
- "Take me back the way I came": guides you to the start along your own track with an arrow, the distance left and an alert if you leave the line. It needs GPS, not internet
- The walk in progress is saved about every 10 seconds and recovered if the app closes or the battery dies
- Saved walks keep their line, start and end, and can be followed again or back to the start
- Finds places to walk, run or cycle near you or in any area you search

**Timer**
- Interval (HIIT) timer with presets

**Music**
- Workout playlists played through YouTube's embedded player, Apple Music (subscription needed) or 30-second previews
- Songs downloaded in the Music app, once you allow access (not copy-protected Apple Music downloads)
- Your own songs, added from Files, another app's Share menu, Wi-Fi or USB

**You**
- Estimates for BMI, daily calories, protein, water and heart-rate zones
- Stamina score and a 12-minute test that estimates VO₂max
- Weekly progress charts and personal records
- A progress chart for each gym exercise: estimated max, weight, volume or reps

There is also a widget, plus a Live Activity that shows the running session on the Lock Screen and in the Dynamic Island.

## Requirements

- iOS 17 or later
- Swift 6 toolchain
- [xtool](https://github.com/xtool-org/xtool), set up with an Xcode SDK and signed in with an Apple ID

FitTrack is built on Windows using xtool inside WSL (Ubuntu).

## Build and install

From a Linux or WSL login shell, in the project folder:

```bash
# Build only
bash -l scripts/build.sh

# Build and install on a connected iPhone
bash -l scripts/build.sh run
```

The way-back guidance and gym plans can be tested without an iPhone:

```bash
bash -l scripts/test-wayback.sh
bash -l scripts/test-gymplans.sh
```

Developer Mode must be on in the iPhone's settings. Apps installed with a free Apple ID stop opening after 7 days and need to be installed again.

## Project structure

| Path | Contents |
| --- | --- |
| `Sources/FitTrack` | The app |
| `Sources/FitTrackWidget` | Widget and Live Activity |
| `Resources` | App icon, Info.plist files and entitlements |
| `scripts` | Build, install and helper scripts |
| `xtool.yml` | xtool app configuration |

## Privacy

FitTrack has no account or server of its own, and your profile stays on your iPhone. Features such as maps, track search and online music contact Apple, YouTube or the service you choose.

## Disclaimer

Calories, heart-rate zones, VO₂max and other health figures are estimates from standard formulas. They are not medical advice.
