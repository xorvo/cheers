#!/bin/sh
# Exercise the installer offline with a disposable HOME and fake release assets.
set -eu
cd "$(dirname "$0")/.."
sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' 0
trap 'exit 1' HUP INT TERM
export HOME="$sandbox/test user" PATH="$sandbox:$PATH"
export version
version=$(sed -n 's/^version=//p' scripts/install.sh)

cat > "$sandbox/uname" <<'SH'
#!/bin/sh
case $1 in
    -s) echo "${os-Linux}" ;;
    -m) echo "${arch-x86_64}" ;;
esac
SH
cat > "$sandbox/curl" <<'SH'
#!/bin/sh
set -eu
while [ "$1" != -o ]; do shift; done
prefix="https://github.com/xorvo/cheers/releases/download/v$version/"
case $3 in
    "$prefix"*) cp "$HOME/release/${3#"$prefix"}" "$2" ;;
    *) exit 22 ;;
esac
SH
chmod +x "$sandbox/uname" "$sandbox/curl"

reject() {
    if sh scripts/install.sh "$@" > "$sandbox/log" 2>&1; then
        echo "Unexpected installer success" >&2
        exit 1
    fi
}

mkdir -p "$HOME/release"
client=cheers-linux-x86_64
server=cheers-server-linux-aarch64
bin="$HOME/.local/bin"
checksums() {
    (cd "$HOME/release" && sha256sum "$client" "$server" > SHA256SUMS)
}
for asset in "$client" "$server"; do
    cat > "$HOME/release/$asset" <<SH
#!/bin/sh
[ "\$1" = --version ] || exit 1
echo "${asset%-linux-*} $version"
SH
done
checksums

(os=Darwin reject)
(arch=armv7l reject)
reject unexpected
reject server client
[ ! -d "$bin" ]

sh < scripts/install.sh
arch=arm64 sh -s -- server < scripts/install.sh
[ "$("$bin/cheers" --version)" = "cheers $version" ]
[ "$("$bin/cheers-server" --version)" = "cheers-server $version" ]
cp "$bin/cheers" "$sandbox/original"
# A corrupt binary must be rejected before it can run.
printf '#!/bin/sh\ntouch "$HOME/ran"\n' > "$HOME/release/$client"
reject
[ ! -e "$HOME/ran" ]
checksums
reject
[ -e "$HOME/ran" ]
printf '#!/bin/sh\nexit 126\n' > "$HOME/release/$client"
checksums
reject
rm "$HOME/release/$client"
reject
cmp "$sandbox/original" "$bin/cheers"
[ -z "$(find "$bin" -name '.cheers.*')" ]
echo 'Installer tests passed.'
