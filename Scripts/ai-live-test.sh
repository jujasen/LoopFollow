#!/bin/zsh
# Runs the AI features against the real Claude API (Tests/AILiveTests.swift) with the test key
# from ~/.config/loop-test/anthropic-key. About 2–4 kr a run. The data is made up.
#
#   Scripts/ai-live-test.sh            # from the root of a LoopFollow checkout
#   SIMULATOR_ID=<udid> Scripts/ai-live-test.sh
#
# Exit code 0 = the API took every request and the app read every answer.

set -u
cd "$(dirname "$0")/.." || exit 2

KEY_FILE="$HOME/.config/loop-test/anthropic-key"
if [[ ! -s "$KEY_FILE" ]]; then
    echo "Ingen testnøkkel i $KEY_FILE: AI-en er IKKE prøvd mot ekte tjeneste." >&2
    exit 3
fi

# A shut-down iPhone simulator of our own, so other sessions' booted ones are left alone.
SIM="${SIMULATOR_ID:-$(xcrun simctl list devices available | grep -E 'iPhone 17 Pro \(' | grep -v Max | head -1 | grep -oE '[0-9A-F-]{36}')}"
if [[ -z "$SIM" ]]; then
    echo "Fant ingen iPhone-simulator. Sett SIMULATOR_ID." >&2
    exit 2
fi
xcrun simctl boot "$SIM" 2>/dev/null
xcrun simctl bootstatus "$SIM" -b >/dev/null 2>&1
sleep 10

OUT="${TMPDIR:-/tmp}/loopfollow-ai-live"
mkdir -p "$OUT"
LOG="$OUT/test.log"

TEST_RUNNER_ANTHROPIC_TEST_KEY="$(cat "$KEY_FILE")" xcodebuild test \
    -workspace LoopFollow.xcworkspace -scheme LoopFollow -configuration Debug \
    -destination "id=$SIM" -derivedDataPath "$OUT/dd" \
    CODE_SIGNING_ALLOWED=NO -parallel-testing-enabled NO \
    -testLanguage en -testRegion US \
    -only-testing:Tests/AILiveTests > "$LOG" 2>&1
STATUS=$?

# Never print the key: only test results and the timing lines.
grep -E "Kompass( chat)? live:|✔|✘|recorded an issue|skipped|Test run with|\*\* TEST" "$LOG" | grep -v "sk-ant-" | sort -u
echo "Full logg: $LOG"
exit $STATUS
