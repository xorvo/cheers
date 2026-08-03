# Homebrew Formula

The formula lives in the tap repository `xorvo/homebrew-tap`
(`Formula/cheers.rb`). Users install with:

```bash
brew tap xorvo/tap
brew install cheers
```

## ⚠️ Required formula rewrite for v2.0.0

The v1 formula does two things that are **incompatible with v2** and must be
changed when v2.0.0 is tagged:

1. **It compiles `cheers.swift` directly.** That file no longer exists — v2 is
   a Swift Package (`swift build` via `make build`).
2. **It installs a "smart wrapper" that launches cheers through `open -n`.**
   `open` detaches the process, discarding stdout and exit codes. That breaks
   v2's core features: `--wait` (prints the chosen action / reply, exit codes
   0/2/3), `cheers run` (propagates the wrapped command's exit code), and
   `cheers sounds`. The wrapper was a v1 workaround and must be replaced with
   an exec script (`bin.write_exec_script`) that runs the real binary inside
   the app bundle. Note a plain symlink does NOT work: Bundle.main doesn't
   resolve through symlinks, so the bundle identity is lost and notifications
   fail.

## The v2 formula

```ruby
class Cheers < Formula
  desc "Delightful macOS notification tool"
  homepage "https://github.com/xorvo/cheers"
  url "https://github.com/xorvo/cheers/archive/refs/tags/v2.0.0.tar.gz"
  sha256 "REPLACED_BY_CI"
  license "MIT"

  # No `depends_on macos:` — newer Homebrew disables that call in formulas
  # with no replacement. Unsupported macOS versions fail at compile time.

  def install
    # --disable-sandbox: SPM's own build sandbox can't nest inside Homebrew's
    system "make", "build", "VERSION=#{version}",
           "SWIFT_BUILD_FLAGS=--disable-sandbox"

    # Install the whole app bundle, then an exec wrapper (NOT a symlink:
    # symlinks break Bundle.main so notifications fail; NOT `open -n`:
    # that detaches stdio/exit codes, breaking --wait and `cheers run`).
    prefix.install "build/cheers.app"
    bin.write_exec_script prefix/"cheers.app/Contents/MacOS/cheers"
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/cheers --version")
    assert_match "Clink", shell_output("#{bin}/cheers sounds")
  end
end
```

Notes:

- `swift build` fetches swift-argument-parser at build time, so the build
  needs network access (normal for Homebrew source builds).
- The exec script gives the process its real executable path inside
  `cheers.app`, preserving bundle identity (notifications) plus stdio and
  exit codes (--wait, `cheers run`).
- After the one-time rewrite, the tap's `update-formula.yml` automation
  (bumping `url` and `sha256` on repository dispatch) keeps working unchanged.

## Version bumps (automated)

Pushing a `v*` tag to the cheers repo triggers `.github/workflows/release.yml`,
which builds, smoke-tests, creates the GitHub release, calculates the source
tarball SHA256, and fires a repository dispatch to the tap, updating `url` and
`sha256` automatically.

Manual bump, if ever needed:

```bash
just sha 2.0.1          # prints the tarball SHA256
# edit Formula/cheers.rb url + sha256 in xorvo/homebrew-tap, then:
brew install --build-from-source Formula/cheers.rb
brew audit --strict Formula/cheers.rb
```
