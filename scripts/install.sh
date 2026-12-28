#!/bin/sh
# Download this script from a release to install that exact version.
set -eu
version=3.4.1

die() {
    printf 'cheers: %s\n' "$*" >&2
    exit 1
}

download() {
    curl -q -fsSL --proto '=https' --proto-redir '=https' --retry 3 \
        -o "$tmp/$2" "https://github.com/xorvo/cheers/releases/download/v$version/$1"
}

install_cheers() {
    [ "$#" -le 1 ] || die 'Usage: sh install.sh [client|server]'
    case ${1-client} in
        client) program=cheers ;;
        server) program=cheers-server ;;
        *) die 'Usage: sh install.sh [client|server]' ;;
    esac
    [ "$(uname -s)" = Linux ] || die 'This installer is for Linux. On macOS use brew install xorvo/tap/cheers.'
    case $(uname -m) in
        x86_64|amd64) arch=x86_64 ;;
        aarch64|arm64) arch=aarch64 ;;
        *) die 'Use a 64-bit x86 or ARM Linux system, or build from source.' ;;
    esac
    for tool in curl sha256sum awk mktemp; do
        command -v "$tool" >/dev/null 2>&1 || die "Install $tool first."
    done

    asset="$program-linux-$arch"
    bin="${HOME:?Set HOME to your home directory}/.local/bin"
    [ ! -d "$bin/$program" ] || die "$bin/$program is a directory."
    umask 077
    mkdir -p "$bin"
    # Stay on the destination filesystem for an atomic upgrade.
    tmp=$(mktemp -d "$bin/.cheers.XXXXXXXX")
    trap 'rm -rf "$tmp"' 0
    trap 'exit 1' HUP INT TERM
    download SHA256SUMS SHA256SUMS
    download "$asset" "$program"
    expected=$(awk -v name="$asset" '$2 == name {print $1}' "$tmp/SHA256SUMS")
    digest=$(sha256sum < "$tmp/$program")
    [ "${digest%% *}" = "$expected" ] || die "Missing or incorrect checksum for $asset."
    chmod 755 "$tmp/$program"
    reported=$("$tmp/$program" --version) || die "Cannot run $asset on this system."
    [ "$reported" = "$program $version" ] || die "Unexpected version of $program."
    mv -f "$tmp/$program" "$bin/$program"
    printf 'Installed %s at %s\n' "$reported" "$bin/$program"
    case ":$PATH:" in
        *":$bin:"*) ;;
        *) printf '%s\n' 'Add to your shell profile: export PATH="$HOME/.local/bin:$PATH"' ;;
    esac
}

# With curl | sh, defer installation until the entire function has arrived.
install_cheers "$@"
