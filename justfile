# Cheers - build and release automation

# Default recipe - show available commands
default:
    @just --list

# Build the app bundle (optionally: just build 2.1.0)
build version="2.1.0":
    make build VERSION={{version}}

# Clean build artifacts
clean:
    make clean

# Install locally to /usr/local
install:
    make install

# Run smoke tests (arg parsing + errors only)
test:
    make build && ./test.sh

# Run smoke tests including live notifications
test-live:
    make build && SEND=1 ./test.sh

# 🚀 Create a new release - fully automated (e.g., just release 2.0.0)
release version:
    @if [ -n "$(git status --porcelain)" ]; then \
        echo "❌ Working directory is not clean. Commit or stash changes first."; \
        exit 1; \
    fi
    make build VERSION={{version}}
    ./test.sh
    git tag -a v{{version}} -m "Release v{{version}}"
    git push origin v{{version}}
    @echo ""
    @echo "✅ Release v{{version}} initiated. GitHub Actions will build, create the"
    @echo "   release, and update the Homebrew formula."
    @echo "📊 Monitor: https://github.com/xorvo/cheers/actions"

# Calculate SHA256 for a GitHub release tarball
sha version:
    @curl -sL https://github.com/xorvo/cheers/archive/refs/tags/v{{version}}.tar.gz | shasum -a 256

# Regenerate the bundled notification sounds from the synthesis script
sounds:
    python3 scripts/make_sounds.py

# Audition all bundled sounds
play-sounds:
    @for f in Sounds/*.aiff; do echo "▶ $f"; afplay "$f"; done

# Generate icns file from iconset
generate-icon:
    iconutil -c icns Cheers.iconset
    @echo "✅ Generated Cheers.icns"
