# Release Cheers

The Mac app, Linux client and server use one stable version. iOS follows its own TestFlight build sequence. Publishing a server binary leaves running installations untouched.

## Prepare a stable release

1. Update `[workspace.package].version` in the root `Cargo.toml` and `version` in [the installer](../scripts/install.sh). Run `cargo build --workspace` to refresh `Cargo.lock`. Check `make -s version` and both Rust binaries’ `--version` output.
2. Replace [the release notes](release-notes.md), including the versioned links. Review installation examples, compatibility and upgrade instructions.
3. Follow the [development checks](development.md) and run `sh Tests/install.sh` on Linux. Test the iPhone app in a simulator if the app or shared transport changed.
4. Merge the reviewed changes into `main` and check the [workflow](https://github.com/xorvo/cheers/actions/workflows/release.yml). Use a clean Mac checkout at the same commit as `origin/main`.
5. Run `just release`. It checks the version and Git state, runs Mac and cross-client tests, then pushes an annotated tag. The tag must be a new `vMAJOR.MINOR.PATCH` version.

## Automated publication

[Build and release](../.github/workflows/release.yml) runs on pull requests, main, version tags and manual checks. Only a tag push can publish.

- The Mac runner tests the app bundle and compiles the iPhone app and test target without signing.
- Native x86-64 and ARM64 Linux runners test the installer and both Rust executables. They build on Ubuntu 22.04 to keep the glibc baseline at 2.35.
- The publish job checks the tag, computes the GitHub source archive checksum and gathers four binaries, `install.sh`, `cheers.service` and `SHA256SUMS` in one GitHub release.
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
