#!/usr/bin/env bash
# Run every headless test scene in tests/ and report a summary.
#
# Each test is a scene named tests/<name>_test.tscn next to its script; a test
# passes when the scene exits with 0 and printed no engine-level error. A test
# that crashes before reaching its own _finish() would otherwise hang forever,
# so every run is bounded by PER_TEST_TIMEOUT.
#
# Usage:
#   tools/run_tests.sh                 # run the whole suite
#   tools/run_tests.sh wand            # run every scene matching "wand"
#   PER_TEST_TIMEOUT=60 tools/run_tests.sh
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1

PER_TEST_TIMEOUT="${PER_TEST_TIMEOUT:-60}"
GODOT="${GODOT:-godot}"
LOG_DIR="${LOG_DIR:-/tmp/koala-tests}"

mkdir -p "$LOG_DIR"

pattern="${1:-}"
scenes=()
for scene in tests/*_test.tscn; do
	[[ -e "$scene" ]] || continue
	[[ -n "$pattern" && "$scene" != *"$pattern"* ]] && continue
	scenes+=("$scene")
done

if [[ ${#scenes[@]} -eq 0 ]]; then
	echo "No test scenes matched '${pattern}'." >&2
	exit 1
fi

passed=()
failed=()

for scene in "${scenes[@]}"; do
	name="$(basename "$scene" .tscn)"
	log="$LOG_DIR/$name.log"

	timeout --foreground "$PER_TEST_TIMEOUT" \
		"$GODOT" --headless --path . "$scene" >"$log" 2>&1
	status=$?

	# Everything the engine prints at shutdown about objects/resources it could
	# not free is noise: it is present in passing tests too.
	errors="$(grep -E '^(SCRIPT )?ERROR:' "$log" \
		| grep -vE 'resources still in use at exit|leaked at exit\.|was leaked\.' \
		|| true)"

	reason=""
	if [[ $status -eq 124 ]]; then
		reason="timed out after ${PER_TEST_TIMEOUT}s"
	elif [[ -n "$errors" ]]; then
		reason="engine error (see $log)"
	elif [[ $status -ne 0 ]]; then
		reason="exit code $status (see $log)"
	fi

	if [[ -z "$reason" ]]; then
		passed+=("$name")
		printf '  ok    %s\n' "$name"
	else
		failed+=("$name: $reason")
		printf '  FAIL  %s — %s\n' "$name" "$reason"
	fi
done

printf '\n%d passed, %d failed, %d total\n' \
	"${#passed[@]}" "${#failed[@]}" "${#scenes[@]}"

if [[ ${#failed[@]} -gt 0 ]]; then
	printf '\nFailures:\n'
	printf '  %s\n' "${failed[@]}"
	exit 1
fi
