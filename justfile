# List available commands.
default:
    @just --list

stable := `make -s version`

# Build the Mac app bundle.
build version=stable:
    make build VERSION={{quote(version)}}

# Remove local build products and preserve signing configuration.
clean:
    make clean

# Install locally to /usr/local.
install:
    make install

# Run the Mac unit and CLI smoke tests.
test:
    make test

# Include live notifications.
test-live:
    make build && SEND=1 ./test.sh

# Tag the tested main commit and start publication.
release version=stable:
    #!/usr/bin/env bash
    set -euo pipefail
    version={{quote(version)}}
    [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$version" = "$(make -s version)" ]]
    grep -Fx "version=$version" scripts/install.sh
    test "$(git branch --show-current)" = main
    test -z "$(git status --porcelain)" || { echo "Commit or stash changes before releasing."; exit 1; }
    git fetch origin main --tags
    test "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)"
    if git show-ref --verify --quiet "refs/tags/v$version"; then
      echo "v$version already exists."
      exit 1
    fi
    make test
    make test-shared
    test -z "$(git status --porcelain)"
    git tag -a "v$version" -m "Release Cheers $version"
    git push origin "refs/tags/v$version"
    echo "Follow the release at https://github.com/xorvo/cheers/actions"

# Show the source checksum used by the Homebrew formula.
sha version=stable:
    #!/usr/bin/env bash
    set -eo pipefail
    curl -fsSL "https://github.com/xorvo/cheers/archive/refs/tags/v"{{quote(version)}}".tar.gz" | shasum -a 256

# Regenerate the bundled notification sounds.
sounds:
    swift scripts/make_sounds.swift
    swift scripts/make_sounds.swift --gestures

# Audition all bundled sounds.
play-sounds:
    @for f in Sounds/*.aiff; do echo "▶ $f"; afplay "$f"; done

# Render Cue for all platforms and package the macOS icon set.
generate-icon:
    swift scripts/icons.swift
    iconutil -c icns Cheers.iconset

# Review the prototype locally using the private URL printed on startup.
review round="01":
    cd design/prototype && ROUND=rounds/{{quote(round)}} cargo run --locked
