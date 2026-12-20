# Release Process

Releases are fully automated: push a tag, GitHub Actions does the rest.

```bash
just release 3.0.0
```

This:
1. Verifies the working tree is clean
2. Builds and smoke-tests locally
3. Tags `v3.0.0` and pushes the tag

The `Release` workflow (`.github/workflows/release.yml`) then:
1. Builds `cheers.app` with the tagged version stamped into Info.plist
2. Runs the smoke tests
3. Creates the GitHub release (install instructions in the body)
4. Calculates the source tarball SHA256
5. Fires a repository dispatch to `xorvo/homebrew-tap`, whose
   `update-formula.yml` workflow bumps the formula's `url` and `sha256`

Distribution is Homebrew-only — the release carries no binary artifacts; the
formula builds from the source tarball GitHub generates for the tag.

## Requirements

- The `TAP_UPDATE_TOKEN` secret in the cheers repo: a PAT with write access to
  `xorvo/homebrew-tap`, used by the repository dispatch step.

## Verifying a release

```bash
brew update
brew upgrade cheers   # or: brew install cheers
cheers --version      # should print the new version
cheers "Release works" --sound Clink
```
