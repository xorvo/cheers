# Release Cheers

All five targets — macOS, Linux, server, iOS, and Android — share one stable version from `[workspace.package].version` in the root `Cargo.toml`. Whenever a feature, protocol, token, icon, or sound changes, every platform stays in lockstep. Publishing a server binary leaves running installations untouched.

## Prepare a stable release

1. Update `[workspace.package].version` in the root `Cargo.toml`, `version` in [the installer](../scripts/install.sh), and `MARKETING_VERSION` in [ios/project.yml](../ios/project.yml). (`android/app/build.gradle.kts` reads `Cargo.toml` automatically.) Run `cargo build --workspace` to refresh `Cargo.lock`.
2. If design tokens, icons, or sounds changed, regenerate all platform outputs:
   ```sh
   swift design/generate.swift
   just generate-icon
   just sounds
   ```
3. Run `just check-parity` to verify version parity and generated design tokens across Swift, CSS, and Kotlin.
4. Replace [the release notes](release-notes.md), including the versioned links. Review installation examples, compatibility and upgrade instructions.
5. Follow the [development checks](development.md), run `sh Tests/install.sh` on Linux, `just android-test` for Android, and test the iPhone app in a simulator if mobile or shared transport changed.
6. Merge the reviewed changes into `main` and check the [workflow](https://github.com/xorvo/cheers/actions/workflows/release.yml). Use a clean Mac checkout at the same commit as `origin/main`.
7. Run `just release`. It runs `just check-parity`, Mac tests, cross-client tests, and Android unit tests, then pushes an annotated `vMAJOR.MINOR.PATCH` tag.

## Automated publication

[Build and release](../.github/workflows/release.yml) runs on pull requests, main, version tags and manual checks. Only a tag push can publish.

- The Mac runner checks design token parity (`swift design/generate.swift --check`) and iOS `MARKETING_VERSION` parity, tests the macOS app bundle, and compiles the iPhone app and test target without signing.
- Native x86-64 and ARM64 Linux runners test the installer and both Rust executables. They build on Ubuntu 22.04 to keep the glibc baseline at 2.35.
- The Android runner runs `./gradlew testDebugUnitTest assembleRelease` and packages the Android APK (signed if `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD` secrets are configured, or unsigned otherwise).
- The publish job checks the tag, computes the GitHub source archive checksum, and gathers the four Linux binaries, Android APK, `install.sh`, `cheers.service`, and `SHA256SUMS` in one GitHub release.
- The final job uses the repository secret `TAP_UPDATE_TOKEN` to dispatch the version and source checksum to [the tap](homebrew-formula.md). Scope that credential to the tap. Only the publish job needs write access to this repository.

## Verify and recover

```sh
version=$(make -s version)
gh release view "v$version"
dir=$(mktemp -d)
gh release download "v$version" -D "$dir"
(cd "$dir" && sha256sum -c SHA256SUMS)
```

On a disposable Linux account, run both [installer commands](release-notes.md), check the two versions and start a test server on loopback. Confirm that `/health` succeeds and an unauthenticated `/v1/inbox` request returns 401. Check the Homebrew upgrade and the [tap tests](homebrew-formula.md) on a Mac.

If a runner has a transient failure, rerun failed jobs. If only the tap dispatch failed, check its token and retry just that job. If a published build needs a code fix, issue a patch release. Keep existing public tags and their checksums intact. To roll back a personal installation, use the previous release’s pinned installer and the backup steps in the [server guide](../server/README.md).

## iPhone distribution

Keep [TestFlight signing and upload](../ios/README.md#testflight) on the release Mac for now. The shared inbox works without Apple push credentials. The server’s APNs key belongs on the server alone.
