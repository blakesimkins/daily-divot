# Daily Divot

A chunky, toy-like 3D golf game with a new nine-hole course every day. Everyone gets the same course and one round to play it.

This repo holds the native iOS version. It starts with **DivotCore**, a Swift package with the game's rules:

- **Course generation:** the daily world, hole layouts, hazards and props, built from the date so every player gets the same course.
- **Ball physics:** a fixed 240-steps-per-second simulation with bounces, spin, wind and per-surface friction.
- **Hole rules:** penalty drops, automatic tap-ins and a 10-stroke maximum.
- **Replays:** a round is a list of shots (club, power, aim), which a server can replay to verify a score.

The original web prototype is in `web/index.html`. DivotCore is a line-for-line port of it.

## Matching the web game

`Tests/DivotCoreTests/Fixtures/golden.json` is generated from the web game's own code:

```sh
node tools/make-fixtures.js > Tests/DivotCoreTests/Fixtures/golden.json
```

The tests check that the Swift port produces the same:

- Hashes and random numbers.
- Daily worlds and par layouts.
- Hole geometry and obstacles.
- Terrain heights and surfaces.

They also replay 288 full shots across all eight worlds. Every shot finishes on the same physics step and in the same spot as the web game.

`tools/core.js` is the web game's generator and physics, extracted from `web/index.html` (lines 134–136 and 140–317). If you change the web game's rules, re-extract it and regenerate the fixtures.

## Build and test

Needs Swift 5.9 or newer (Xcode 15+ on a Mac, or the Swift toolchain on Linux).

```sh
swift build
swift test
```

## Using it

```swift
import DivotCore

let course = Course(date: CourseDate.today())   // today's official course
var play = HolePlay(hole: course.hole(0))

let club = Shots.suggestedClub(play.hole, play.ball)
let yaw = Shots.suggestedYaw(play.hole, play.ball)
let event = play.play(club: club, power: 0.8, yaw: yaw)
print(event.outcome, event.yards, play.strokes)
```

For drawing a shot in flight, call `strike(club:power:yaw:)` once, then call `advance(steps:)` each frame (240 steps per second of game time) until it returns an outcome. Then pass that outcome to `finish(_:)`.

## Known risk: floating-point determinism

Scores are only fair if every device computes the same physics. The Swift port matches the web game exactly on Linux. The ball's path depends on `sin`, `cos` and `atan2`, and Apple's maths library could differ in the last bit. Before launch, run `swift test` on an iPhone and on the server. If any shot drifts, the fix is to bundle a portable implementation of those three functions in DivotCore.

## The iPhone app

`App/` holds the iPhone app (milestone 2): Pinecrest Links, nine holes that change every day, with pull-to-shoot, the predicted arc, the landing ring and the HUD. It draws with RealityKit and uses DivotCore for every rule and every physics step.

- Create the Xcode project with `cd App && xcodegen` (install it once with `brew install xcodegen`), then open `App/DailyDivot.xcodeproj` in Xcode, pick your iPhone or a simulator, and press Run.
- The project file is not committed: `App/project.yml` is the source of truth ([XcodeGen](https://github.com/yonaskolb/XcodeGen)). Re-run `xcodegen` after pulling changes that add or remove files.
- Needs iOS 18 or newer.
- The menu (house button) has **Check the physics on this phone**, which replays the 288 golden shots on the device itself.

### Build numbers and asking old builds to update

- **Build numbers:** every archived build gets the UTC time it was built as its build number, for example `202612191530`. The **Stamp build number** phase in `project.yml` does this for Release builds, which is what Product > Archive uses. So TestFlight and App Store builds always count up, and nobody has to bump the number. Debug builds from Xcode keep `1`.
- **Asking old builds to update:** when a change to the course or the physics means older apps would play a different course than the server replays, set the server's `MIN_BUILD` (`server/wrangler.jsonc`) to the first build with the change, and deploy.
  - Older builds can't post today's scores or challenges. They show **Time to update Dimple**, which opens TestFlight or the App Store, depending on where the app came from.
  - Practice worlds still play.
  - Debug builds tell the server they are Debug builds (`X-Dimple-Dev`), so they're never blocked.

## Roadmap

1. **DivotCore:** generator, physics, rules, replays. *(done)*
2. One world playable in RealityKit, with pull-to-shoot, the shot arc and the HUD.
3. All eight worlds, saved rounds, Game Center leaderboards and the daily notification.
4. Haptics, sound, celebrations and onboarding, then TestFlight.
5. Backend for friend groups, replay-checked scores and nudges, then App Store launch.
