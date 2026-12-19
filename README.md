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

`tools/core.js` is the web game's generator and physics, extracted from `web/index.html` (from the `const cl=` helpers through the end of the physics). If you change the web game's rules, re-extract it, regenerate the fixtures, and rebuild the server's copy with `npm run core` in `server/`.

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

## Floating-point determinism

Scores are only fair if every device computes the same physics, and the physics is chaotic: one bit of difference can end a shot somewhere else. Everything the rules use is exact in IEEE 754 (`+ − × ÷`, `sqrt`, `floor`, and `hyp`, which is V8's own `Math.hypot` algorithm), except `sin`, `cos` and `atan2`, which each platform's maths library computes its own way. On game-sized arguments glibc disagrees with V8 on about 3% of `sin` and `cos` results and 18% of `atan2` results.

So the rules never call the platform's versions. DivotCore uses `Trig` (`Sources/DivotCore/Trig.swift`), and the web game and the server use `TRIG` in `tools/core.js`. Both are fdlibm exactly as V8 has it, so on Chrome, Node and Cloudflare Workers they give the same bits as `Math`. `TrigTests` and `server/test/trig.test.js` hold both to the bits in `Tests/DivotCoreTests/Fixtures/trig.json`:

```sh
node tools/make-trig-fixtures.js > Tests/DivotCoreTests/Fixtures/trig.json
```

That fixture includes inputs where real maths libraries disagree (`tools/trig-hard-inputs.json`), so the test fails if a platform's own `sin` slips back in. Run `swift test` on an iPhone and a Mac before launch to confirm. Rendering code is free to use the system functions.

## The iPhone app

`App/` holds the iPhone app (milestone 2): Pinecrest Links, nine holes that change every day, with pull-to-shoot, the predicted arc, the landing ring and the HUD. It draws with RealityKit and uses DivotCore for every rule and every physics step.

- Create the Xcode project with `cd App && xcodegen` (install it once with `brew install xcodegen`), then open `App/DailyDivot.xcodeproj` in Xcode, pick your iPhone or a simulator, and press Run.
- The project file is not committed: `App/project.yml` is the source of truth ([XcodeGen](https://github.com/yonaskolb/XcodeGen)). Re-run `xcodegen` after pulling changes that add or remove files.
- Needs iOS 18 or newer.
- The menu (house button) has **Check the physics on this phone**, which replays the 288 golden shots on the device itself.

## Roadmap

1. **DivotCore:** generator, physics, rules, replays. *(done)*
2. One world playable in RealityKit, with pull-to-shoot, the shot arc and the HUD.
3. All eight worlds, saved rounds, Game Center leaderboards and the daily notification.
4. Haptics, sound, celebrations and onboarding, then TestFlight.
5. Backend for friend groups, replay-checked scores and nudges, then App Store launch.
