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

check "--version exits 0"            0  "$CHEERS" --version
check "--help exits 0"               0  "$CHEERS" --help
check "sounds exits 0"               0  "$CHEERS" sounds
check "missing message fails"        64 "$CHEERS"
check "unknown option fails"         64 "$CHEERS" --nope "hi"
check "invalid --open URL fails"     64 "$CHEERS" "hi" -o "not a url"
check "invalid --timeout fails"      64 "$CHEERS" "hi" --timeout -5
check "missing --image fails"        64 "$CHEERS" "hi" --image /nonexistent.png
check "run without command fails"    64 "$CHEERS" run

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
