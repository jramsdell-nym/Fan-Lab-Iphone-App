# Swing Match and Swing Library tests

Use an isolated, booted iPhone simulator with the generated Open Side benchmark already installed. The test sets a local username and fixture execution updates the simulator’s saved swing. It uses Xcode, Python 3 and [XcodeGen](https://github.com/yonaskolb/XcodeGen). Run from the repository root.

```sh
xcrun simctl list devices booted
sh Benchmarks/OpenSide/Tests/run-simulator.sh "$SIMULATOR_UDID"
```

Set `SIMULATOR_UDID` to the identifier listed for that simulator. For a custom benchmark bundle ID, pass it as a second argument. The runner reads the installed app's build configuration, uses the first bundled 2D reconstruction fixture when present, and otherwise opens the last saved reconstruction. XCTest reports a skip when the rig, match gallery or input is unavailable. A missing app, invalid build configuration or runtime failure fails the run.

The test checks identity after relaunch, tap-to-show controls, paused seeking, orbit, zoom, camera reset, resumed playback after a slider adjustment and a finger drag, and returning to replay. The test log and screenshots are in `build-openside-ui-tests/DerivedData/Logs/Test`. The harness does not ship in the iPhone app.

The favorite-player smoke test opens Lindor’s player bio, plays and scrubs his 3D swing, rotates the phone and starts a camera challenge. For two-device integration, opt in with `COMPETITION_TEST_WRITES=YES` on the QA service and run the three `testGlobalDevice…` tests in numeric device order. The simulator feeds the Jack and Bruin fixtures through camera processing. Both batting-side references compete on one Lindor leaderboard across both installations.

For the guest arcade flow, install MetsMocap Design with local camera fixtures on a fresh simulator. Supply one 60-frame take that meets the challenge tracking checks and another tracked take that can replay but does not qualify for posting. The test plays both against Juan Soto, checks the Library and local leaderboard, and exercises cancellation, explicit nickname confirmation, and the persisted board after relaunch.

```sh
SWING_ARCADE_QUALIFIED_CLIP=camera-fixture-a SWING_ARCADE_INELIGIBLE_CLIP=camera-fixture-b \
  sh Benchmarks/OpenSide/Tests/run-simulator.sh "$SIMULATOR_UDID" com.nymets.metsmocap.design
```

The camera replay test uses the same cloud opt-in. It checks that a captured swing opens as a tracked video, plays through 3D and Swing Match, and can be reopened from Library. A separate check opens the Library sync status and verifies that no upload key or pairing controls appear. Installing over a pre-library build with a saved swing also exercises migration to 3D replay.

The live camera writer test can also run on a Mac with Xcode. It encodes synthetic frames into a movie and reads them back to check the image sequence and timestamps. Run from the repository root.

```sh
xcrun swiftc -D LIVE_WRITER_STANDALONE -parse-as-library \
  Benchmarks/OpenSide/LiveSwingMovieWriter.swift \
  Benchmarks/OpenSide/Tests/LiveSwingMovieWriterTests.swift -o /tmp/mets-live-writer-test
/tmp/mets-live-writer-test
```

### Design build swing-side tests

Run the opening-stance regression on a Mac with Xcode. Pass labeled field fixtures from the AppleHitting handoff to exercise the estimator on measured joint trajectories. The synthetic cases exercise left and right stances, missing joints, mirrored views, neutral starts, delayed loads, and recordings that begin mid-swing.

```sh
xcrun swiftc -D SWING_DESIGN -D STANCE_ESTIMATOR_STANDALONE -parse-as-library \
  Benchmarks/OpenSide/BallparkStanceEstimator.swift Benchmarks/OpenSide/Tests/OpeningStanceTests.swift \
  -o /tmp/mets-opening-stance-tests
/tmp/mets-opening-stance-tests "$APPLE_HITTING/Redshift/Validation/field/jack.input.json" \
  "$APPLE_HITTING/Redshift/Validation/field/bruin.input.json"
```

To check the loading screen through replay, install a design preview on the simulator with local camera samples. Set `SWING_SIDE_TEST_LEFT_CLIP` and `SWING_SIDE_TEST_RIGHT_CLIP` to a known left- and right-handed sample ID when running `run-simulator.sh "$SIMULATOR_UDID" com.nymets.metsmocap.design`. The test uses the same batter profile for both recordings.

For recovery tests, set `SWING_RECOVERY_LEFT_CLIP` to a well-tracked left-handed camera sample whose starting stance is ambiguous. To exercise an older failure, seed a local simulator with its original movie and Build 2 capture and failure receipts, then pass that capture's UUID in `SWING_RECOVERY_LEGACY_ID`. This case uses a sparse body track and verifies that the original stays available after relaunch.
