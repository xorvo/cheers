#!/bin/bash
# Smoke tests for cheers. Non-interactive checks always run; pass SEND=1 to
# also fire real notifications (requires notification permission).

set -u
CHEERS="./build/cheers.app/Contents/MacOS/cheers"
FAILURES=0

if [ ! -f "$CHEERS" ]; then
    echo "❌ $CHEERS not found. Run 'make build' first."
    exit 1
fi

check() {
    local desc="$1" expected="$2"
    shift 2
    "$@" >/dev/null 2>&1
    local actual=$?
    if [ "$actual" -eq "$expected" ]; then
        echo "✅ $desc"
    else
        echo "❌ $desc (expected exit $expected, got $actual)"
        FAILURES=$((FAILURES + 1))
    fi
}

echo "🧪 cheers smoke tests"
echo "====================="

HELPER="./build/cheers.app/Contents/Helpers/Cheers Inbox.app/Contents"
check "menu bar helper" 0 test -x "$HELPER/MacOS/cheers"
check "menu bar icon" 0 test -r "$HELPER/Resources/$(plutil -extract CFBundleIconFile raw -o - "$HELPER/Info.plist").icns"
check "invalid program" 64 "$CHEERS" send --on-click '["relative"]' test
check "exclusive callbacks" 64 "$CHEERS" send --on-click '["/usr/bin/true"]' --open https://example.org test
check "inbox only cannot wait" 64 "$CHEERS" send --inbox-only --wait test
check "inbox only needs history" 64 "$CHEERS" send --inbox-only --no-history test
check "invalid progress" 64 "$CHEERS" send --progress 120 test
check "--version exits 0"            0  "$CHEERS" --version
check "--help exits 0"               0  "$CHEERS" --help
check "sounds exits 0"               0  "$CHEERS" sounds
check "preview requires a name"     64 "$CHEERS" sounds --play
check "preview rejects missing file" 64 "$CHEERS" sounds --play __missing__ Bloom
for name in Pebble Bloom Clink Pop Success Failure Knock Drift; do
    file="./build/cheers.app/Contents/Resources/$name.aiff"
    check "$name bundled" 0 cmp "Sounds/$name.aiff" "$file"
    check "$name readable" 0 afinfo "$file"
    if ! result=$("$CHEERS" send --dry-run --sound "$name" "Test" 2>&1) || [[ "$result" == *warning:* ]]; then
        echo "❌ could not prepare $name"
        FAILURES=$((FAILURES + 1))
    fi
done
check "missing message fails"        64 "$CHEERS"
check "unknown option fails"         64 "$CHEERS" --nope "hi"
check "invalid --open URL fails"     64 "$CHEERS" "hi" -o "not a url"
check "invalid --timeout fails"      64 "$CHEERS" "hi" --timeout -5
check "missing --image fails"        64 "$CHEERS" "hi" --image /nonexistent.png
check "run without command fails"    64 "$CHEERS" run

check "thread and Finder target" 0 "$CHEERS" send --dry-run --thread test --reveal README.md "Review"
check "reject mixed click targets" 64 "$CHEERS" send --dry-run --reveal README.md --open https://example.com "Review"
check "reject mixed attachments" 64 "$CHEERS" send --dry-run --preview README.md --image README.md "Review"
check "missing reveal target" 64 "$CHEERS" send --dry-run --reveal /nonexistent.txt "Review"
check "optional preview" 0 "$CHEERS" send --dry-run --preview /nonexistent.png "Preview"
if ! "$CHEERS" send --dry-run --thread sample --id output-1 --reveal README.md "A file" | grep -q '"thread":"sample"'; then
    echo "❌ missing dry-run grouping"
    FAILURES=$((FAILURES + 1))
fi

if [ "${SEND:-0}" = "1" ]; then
    echo ""
    echo "📨 Live notification tests"
    check "simple send"              0  "$CHEERS" "Hello from test.sh"
    check "title/subtitle/sound"     0  "$CHEERS" -t "Test" -m "Message" -s "Subtitle" --sound Clink
    check "silent"                   0  "$CHEERS" -t "Silent" -m "No sound" --sound none
    check "unknown sound falls back" 0  "$CHEERS" "bad sound" --sound DoesNotExist
    check "updatable --id"           0  "$CHEERS" -t "Progress" -m "step 1/2" --id smoke-test
    check "updatable --id (update)"  0  "$CHEERS" -t "Progress" -m "step 2/2" --id smoke-test
    check "run success"              0  "$CHEERS" run -- true
    check "run failure propagates"   7  "$CHEERS" run -- sh -c "exit 7"
    check "wait timeout exits 3"     3  "$CHEERS" -t "Ignore me" -m "timeout test" --timeout 2
else
    echo ""
    echo "ℹ️  Set SEND=1 to also run live notification tests."
fi

echo ""
if [ "$FAILURES" -eq 0 ]; then
    echo "✅ All tests passed"
else
    echo "❌ $FAILURES test(s) failed"
    exit 1
fi
