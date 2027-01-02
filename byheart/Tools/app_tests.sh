#!/bin/bash
# Runs app tests on the simulator: Tools/app_tests.sh NAME -only-testing:TESTS
#
# For every tap the test tool connects a touchscreen. About once in 4,000 taps the simulator registers it twice and
# misses that the finger was lifted, so the button does nothing. A phone has one fixed screen and cannot do this.
# The simulator writes it down. If it did, the tests that failed run once more. If not, a failure is a failure.
set -o pipefail
out="$RUNNER_TEMP/out"

run() {
  xcodebuild test-without-building $XCODE -destination "$PHONE" -resultBundlePath "$RUNNER_TEMP/$1.xcresult" "${@:2}" 2>&1 \
    | tee "$out/$1.log" | grep -E "$SHOW"
}

name=$1
shift
xcrun simctl spawn "$SIMULATOR" log stream --style compact \
  --predicate 'process == "backboardd" AND eventMessage CONTAINS "see a previous touch down"' > "$out/$name-lost-taps.log" 2>&1 &
trap "kill $!" EXIT

run "$name" "$@" && exit
grep -q "backboardd\[" "$out/$name-lost-taps.log" || exit 1
failed=$(sed -nE '/^Failing tests:/,/^$/s#^[[:space:]]+([A-Za-z0-9_]+)\.([A-Za-z0-9_]+)\(\).*#-only-testing:ByheartUITests/\1/\2#p' "$out/$name.log" | sort -u)
[ -n "$failed" ] || exit 1
echo "::warning::The simulator lost a tap, so these tests run again:" $failed
run "$name-again" $failed
