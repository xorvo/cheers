# Building and testing Cheers

Run commands from the repository root unless a section says otherwise. Each platform can build independently.

```sh
git clone https://github.com/xorvo/cheers.git
cd cheers
```

## macOS CLI and menu bar app

Use macOS 13+ and the Xcode Command Line Tools with Swift 5.9 or later. Swift Package Manager fetches the pinned argument parser on the first build.

```sh
make build
build/cheers.app/Contents/MacOS/cheers --version
make test
```

`make build` assembles and signs the app and its menu helper. The bare `swift build` executable can parse options but lacks the bundle identity required for notifications. `make test` builds the app and runs the Swift tests and non-interactive CLI checks. For live notifications, grant permission and run `SEND=1 ./test.sh`.

Use a separate profile when testing changes alongside an installed copy.

```sh
make preview
build/preview/cheers cloud status
build/preview/cheers inbox
```

The preview uses its own bundle ID, helper and history in `~/Library/Application Support/Cheers Preview`. Use the preview executable throughout the [pairing guide](shared-inbox.md) and give it a separate token. Keep each CLI and its helper on the same version.

### Manual click checks

```sh
app=build/preview/cheers
"$app" "Open the report" --open https://example.org
"$app" "Pick one" --actions "Yes,No" --timeout 30
"$app" "Name the report" --reply
```

Click the first banner after the sender exits. macOS relaunches the bundle with its saved notification payload. `main.swift` forwards that launch to `ClickHandler.swift`. For the other two examples, the sender stays alive and reports the response on stdout.

## Linux CLI and server

Install Rust 1.89+ with Cargo, a C toolchain for bundled SQLite and OpenSSL for temporary certificates. On a small Raspberry Pi, set `CARGO_BUILD_JOBS=1` to reduce peak memory.

```sh
cargo build --locked --release -p cheers-server -p cheers-linux
cargo test --locked --workspace
cargo fmt --all -- --check
cargo clippy --workspace --locked --all-targets -- -D warnings
```

The release binaries are `target/release/cheers-server` and `target/release/cheers`. On Mac, use the Rust client only for testing with an isolated `CHEERS_DATA_DIR`. For deployment, see [server setup](../server/README.md) and [Linux installation](../linux/README.md).

## Shared Inbox tests

On a Mac with the Swift and Rust prerequisites, run the cross-client suite. It builds the Mac preview, Linux CLI and HTTPS server, then exercises pairing, offline retry, web links, shared edits and deletion against a temporary loopback database.

```sh
make test-shared
```

Run `CHEERS_TEST_MENU=1 make test-shared` in a graphical Mac session to exercise the menu helper too. Quit any running preview helper first. The [wire protocol](shared-api.md) documents data formats and limits.

## iPhone

Follow the [XcodeGen and simulator instructions](../ios/README.md#build-and-test). Edit `ios/project.yml` and regenerate the ignored Xcode project. Use an isolated server and dedicated tokens for pairing tests. Verify production push delivery on a physical phone with an internal TestFlight build.

## Android

Install JDK 17 and Android SDK 35 (`ANDROID_HOME`), then run from `android/` (or use `just android-test` / `just android-build`):

```sh
cd android
./gradlew testDebugUnitTest assembleDebug
```

See [Cheers for Android](../android/README.md#build-and-test) for release signing details. `android/app/build.gradle.kts` reads its version directly from the root `Cargo.toml`, and `design/generate.swift` keeps `CheersDesign.kt` in sync with `design/tokens.json`.

## Source map

| Location | Purpose |
| --- | --- |
| `Sources/cheers/` | macOS commands, Notification Center, menu UI, SQLite store and sync |
| `Shared/SharedAPI.swift` | Shared Swift transport and data types for Apple clients |
| `Shared/web_link.rs` | Common web link validation for the server and Linux CLI |
| `ios/App/`, `ios/Tests/` | iPhone app and tests |
| `android/app/` | Android app (Kotlin / Jetpack Compose), assets, and JVM unit tests |
| `linux/`, `server/` | Rust workspace packages and integration tests |
| `Tests/cheersTests/`, `Tests/shared/` | Swift unit tests and cross-client tests |
| `Support/Info.plist.in`, `Makefile` | macOS bundle metadata and build targets |
| `scripts/`, `Sounds/` | Linux installer, asset generators and bundled sounds |

The optional `just` recipes support building, testing and auditioning sounds. Run `just` to list them. `just sounds` regenerates the committed AIFF files with Swift. See the [release process](release-process.md) for packaging and distribution.
