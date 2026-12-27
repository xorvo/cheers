# Homebrew distribution

The public [Cheers formula](https://github.com/xorvo/homebrew-tap/blob/main/Formula/cheers.rb) lives in `xorvo/homebrew-tap`. The [release workflow](../.github/workflows/release.yml) sends the tag version and SHA-256 of GitHub’s **source tarball** to the [tap workflow](https://github.com/xorvo/homebrew-tap/actions/workflows/update-formula.yml) after publication. The Linux binary checksums are separate.

## How the formula builds

Homebrew runs `make build` with the formula version and `SWIFT_BUILD_FLAGS=--disable-sandbox`. Swift Package Manager fetches the pinned argument parser. The formula installs the signed app bundle, its resources and its nested menu helper. The CLI wrapper executes the binary inside the bundle so macOS can identify the app and shell callers receive stdout and exit codes. Building the Mac app requires no Rust toolchain.

## Check the published version

```sh
brew update
brew install xorvo/tap/cheers    # use brew upgrade xorvo/tap/cheers for an existing install
brew test xorvo/tap/cheers
"$(brew --prefix xorvo/tap/cheers)/bin/cheers" --version
type -a cheers
```

If the shell reports an older version, look for an earlier wrapper in `~/.local/bin` or `/usr/local/bin`. Quit an old menu helper before relaunching `cheers inbox`. Local history lives outside the Homebrew Cellar.

If the tap lags behind a release, check both workflow runs. Compare the formula's URL and checksum with `just sha VERSION` from this repository. For a manual repair, update those two fields in the tap, then verify a source build and run the formula test.
