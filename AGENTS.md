# Cheers Agent Guidelines

## Ship aggressively (no external users yet)

- **Ship every non-breaking update immediately without waiting for approval.** Cheers has no external users yet, so iterate fast and keep every installed device current.
- On every meaningful update, automatically:
  1. Bump the single version across all five targets (`Cargo.toml`, `scripts/install.sh`, `ios/project.yml`, refresh `Cargo.lock`; `android/app/build.gradle.kts` reads `Cargo.toml` directly) and update `docs/release-notes.md`.
  2. Verify parity and tests (`just check-parity`, `make test`, `make test-shared`, `just android-test`, `just android-build`, and iOS `xcodebuild`).
  3. Commit, push to `main`, and run `just release` to tag `vMAJOR.MINOR.PATCH` and trigger GitHub Actions (Linux binaries, Android APK, GitHub Release, Homebrew tap dispatch).
  4. Upload the matching iOS build to TestFlight (using the `ship-ios-app` workflow / App Store Connect API key in `~/.appstoreconnect/config`) and install the updated Android APK via `adb` when the user's phone is connected.
- **Only pause for approval before breaking changes** (breaking wire-protocol changes, incompatible SQLite/cache migrations, or destructive credential/data resets).

## Keep all five platforms in lockstep

- Every feature, protocol change, design token, icon, and sound change must be applied across **macOS, Linux, server, iOS, and Android** in the same release.
- Never edit generated outputs by hand without updating their source:
  - Design tokens (`design/tokens.json`) → `swift design/generate.swift` (updates Swift, CSS, and Kotlin `CheersDesign.kt`).
  - Icons (`design/icons/approved/`) → `just generate-icon` (updates macOS, iOS, Linux, and Android Vector Drawables).
  - Sounds (`scripts/make_sounds.swift`, `design/sounds/`) → `just sounds` (updates macOS/iOS AIFFs and Android `res/raw/*.wav`).
- Run `just check-parity` before every commit or release.
