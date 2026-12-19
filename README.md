# Dimple

**A new nine-hole golf course every day.** Everyone in the world gets the same course and one go at it, then compares scores on the leaderboard. Between dailies you can practise on a dozen worlds, from Pinecrest Links and Moon Base to real Utah courses, and challenge friends to the same nine holes.

- Website: [dailydimple.com](https://dailydimple.com)
- Beta: [join on TestFlight](https://testflight.apple.com/join/jFPg9Bgt)

The project started out as *Daily Divot*, so some names in the code (`DivotCore`, `App/DailyDivot`, the `dailydivot://` link scheme and the bundle id `com.blakesimkins.dailydivot`) still use the old name. The bundle id and link scheme have to stay as they are, because the App Store and existing invite links depend on them.

## What's in here

| Folder | What it is |
| --- | --- |
| [`App/`](App) | The iPhone app (SwiftUI + RealityKit). |
| [`Sources/DivotCore/`](Sources/DivotCore) | The game's rules as a Swift package: course generator, ball physics, hole rules, real courses. Used by the app. |
| [`Tests/DivotCoreTests/`](Tests/DivotCoreTests) | Checks that DivotCore matches the JavaScript rules shot for shot. |
| [`server/`](server) | The leaderboard: a Cloudflare Worker with a D1 database. Also serves dailydimple.com, invite links and push alerts. See [server/README.md](server/README.md). |
| [`tools/`](tools) | Scripts that make data: test fixtures, golfer faces, real courses from OpenStreetMap. |
| [`web/`](web) | The original browser version of the game, still kept in step with the rules. |

## How it fits together

```
          tools/core.js  (the rules, in JavaScript)
           /                         \
  DivotCore (Swift)              server/src/core.gen.js
  the same rules, ported         a generated copy
          |                              |
  iPhone app plays a round  ──shots──▶  Worker replays every shot,
  and sends each hole's shots           stores the real score, ranks the leaderboard
```

A hole is sent to the server as its list of shots (club, power, aim, spin), not as a score. The server replays them with the same physics and keeps the score the replay gives, so nobody can post a made-up score. That only works if the Swift and JavaScript rules match exactly, which is what the tests check.

### Changing the rules

Any change to the physics or the course generator has to be made in three places: `tools/core.js`, `web/index.html` and `Sources/DivotCore`. New rules start on a set course day (like `breaksFromDay` and `spinFromDay` in `Generator.swift`, with matching constants such as `BRK_DAY` and `SPIN_DAY` in `core.js`) so old dailies replay the same as before. Then:

```sh
node tools/make-fixtures.js > Tests/DivotCoreTests/Fixtures/golden.json   # fixtures from the JS rules
swift test                                                                 # Swift must match them
cd server && npm run core                                                  # refresh the server's copy
cd .. && DIVOT_WRITE_ROUNDS=1 swift test --filter ServerFixtureTests       # record bot rounds
cd server && npm test                                                      # server must replay them
```

The server and a new app build both need to go out before the day the new rule starts.

## The iPhone app

Needs a Mac with Xcode 26 or newer and iOS 18 or newer on the phone.

```sh
brew install xcodegen      # once
cd App && xcodegen         # makes App/DailyDivot.xcodeproj
open DailyDivot.xcodeproj
```

The Xcode project isn't committed: [`App/project.yml`](App/project.yml) is the source of truth. Run `xcodegen` again after pulling changes that add or remove files.

Runs from Xcode use [`App/Dimple.storekit`](App/Dimple.storekit), a pretend App Store, so purchases can be tested for free.

Useful files in `App/DailyDivot/`:

| File | What it does |
| --- | --- |
| `Game.swift` | One round: shots, scoring, saving the daily. |
| `SceneRig.swift`, `WorldBuilder.swift` | Draws the course and the ball in RealityKit. |
| `HUDView.swift` | Club picker, power, scorecard and the words that pop up after a shot. |
| `MenuView.swift`, `MenuParts.swift` | The clubhouse: today's course, worlds, bag, past rounds, settings. |
| `Leaderboard.swift`, `LeaderboardView.swift` | Talks to the server; the leaderboard and friends screens. |
| `Challenges.swift`, `Rivals.swift` | Friend challenges, and watching a friend's shots play out. |
| `Onboarding.swift` | First launch: name, golfer and a coached practice hole. |
| `Store.swift`, `AllWorldsView.swift` | The All Worlds purchase (switched off for now). |

Debug builds take launch arguments for testing, such as `-menu`, `-date YYYY-MM-DD`, `-onboarding` and `-autoplay`.

### Build numbers and asking old builds to update

- **Build numbers:** every archived build gets the UTC time it was built as its build number, for example `202612191530`. The **Stamp build number** phase in `project.yml` does this for Release builds, which is what Product > Archive uses. So TestFlight and App Store builds always count up, and nobody has to bump the number. Debug builds from Xcode keep `1`.
- **Asking old builds to update:** when a change to the course or the physics means older apps would play a different course than the server replays, set the server's `MIN_BUILD` (`server/wrangler.jsonc`) to the first build with the change, and deploy.
  - Older builds can't post today's scores or challenges. They show **Time to update Dimple**, which opens TestFlight or the App Store, depending on where the app came from.
  - Practice worlds still play.
  - Debug builds tell the server they are Debug builds (`X-Dimple-Dev`), so they're never blocked.

## DivotCore

```sh
swift build
swift test
```

Needs Swift 5.9 or newer (Xcode on a Mac, or the Swift toolchain on Linux).

```swift
import DivotCore

let course = Course(date: CourseDate.today())   // today's official course
var play = HolePlay(hole: course.hole(0))

let club = Shots.suggestedClub(play.hole, play.ball)
let yaw = Shots.suggestedYaw(play.hole, play.ball)
let event = play.play(club: club, power: 0.8, yaw: yaw)
print(event.outcome, event.yards, play.strokes)
```

To draw a shot in flight, call `strike(club:power:yaw:)` once, then `advance(steps:)` each frame (240 steps per second of game time) until it returns an outcome, then pass that outcome to `finish(_:)`.

## Floating-point determinism

Scores are only fair if every device computes the same physics, and the physics is chaotic: one bit of difference can end a shot somewhere else. Everything the rules use is exact in IEEE 754 (`+ − × ÷`, `sqrt`, `floor`, and `hyp`, which is V8's own `Math.hypot` algorithm), except `sin`, `cos` and `atan2`, which each platform's maths library computes its own way. On game-sized arguments glibc disagrees with V8 on about 3% of `sin` and `cos` results and 18% of `atan2` results.

So the rules never call the platform's versions. DivotCore uses `Trig` (`Sources/DivotCore/Trig.swift`), and the web game and the server use `TRIG` in `tools/core.js`. Both are fdlibm exactly as V8 has it, so on Chrome, Node and Cloudflare Workers they give the same bits as `Math`. `TrigTests` and `server/test/trig.test.js` hold both to the bits in `Tests/DivotCoreTests/Fixtures/trig.json`:

```sh
node tools/make-trig-fixtures.js > Tests/DivotCoreTests/Fixtures/trig.json
```

That fixture includes inputs where real maths libraries disagree (`tools/trig-hard-inputs.json`), so the test fails if a platform's own `sin` slips back in. Run `swift test` on an iPhone and a Mac before launch to confirm. Rendering code is free to use the system functions.

## Real courses

The real-course worlds (Gold Mill, Pillow Creek, Pebble Breach and others, each a playful twist on a real name) are built from public map data by [`tools/osm_courses.py`](tools/osm_courses.py). It writes `Sources/DivotCore/RealCourseData.swift`; the downloaded map data it works from is kept in `tools/osm/`.

Map data © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors. Elevation from USGS 3DEP; ground cover from USDA NAIP aerial photos.

## Golfers

The golfer faces are drawn by [`tools/avatars/avatars.py`](tools/avatars/avatars.py), which also writes `App/DailyDivot/GolferCast.swift`. See the comments at the top of each script in `tools/avatars/` for how to re-render them.
