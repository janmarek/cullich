#!/bin/bash
# Builds, runs the tests and checks formatting.
#
#   scripts/check.sh          run everything, print what failed
#   scripts/check.sh --hook   Claude Code Stop hook: skipped when the tree is clean; exit 2 sends
#                             the failures back to Claude, which then has to fix them
set -uo pipefail
cd "$(dirname "$0")/.."

MAX_HOOK_ATTEMPTS=3
ATTEMPTS_FILE=.build/check-attempts  # .build/ is git-ignored

if [ "${1:-}" = "--hook" ]; then
    cat >/dev/null  # the hook's JSON input isn't needed
    # A Stop hook's stdout must be only JSON: keep the real stdout as fd 3, silence the rest.
    exec 3>&1 1>/dev/null
    if [ -z "$(git status --porcelain)" ]; then
        rm -f "$ATTEMPTS_FILE"
        exit 0
    fi
fi

failures=""
run() {
    local name="$1"
    shift
    local out
    if out=$("$@" 2>&1); then
        echo "ok    $name"
    else
        echo "FAIL  $name"
        failures+=$'\n'"--- $name ---"$'\n'"$(echo "$out" | tail -40)"$'\n'
    fi
}

# Only the failures: a full test log is mostly ✔ lines and would push them out of view.
tests() {
    local out
    out=$(swift test 2>&1) && return 0
    echo "$out" | grep -E '✘|error:|Fatal error|signal' || echo "$out"
    return 1
}

# The hard safety rules in CLAUDE.md, checked by plain text search over the app's code (not the
# tests, which create and delete temporary files). Comment lines are skipped; a deliberate exception
# carries `safety-ok: <reason>` on the same line.
safety() {
    local hits
    hits=$(
        {
            # Rules 1 and 2: never delete files, never write file contents.
            grep -rnE 'removeItem|trashItem|replaceItem|unlink\(|rmdir\(|CGImageDestination|write\(to|createFile\(|FileHandle\(forWriting|forUpdating|setAttributes|setxattr|removexattr' Sources
            # Rule 5: moving files and writing tags happen only in FileOperations.swift.
            grep -rnE '\.(moveItem|copyItem|linkItem|setResourceValues)\(' Sources | grep -v '^Sources/CullichCore/FileOperations.swift:'
        } | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//' | grep -v 'safety-ok:'
    )
    [ -z "$hits" ] && return 0
    echo "Breaks a hard safety rule in CLAUDE.md:"
    echo "$hits"
    return 1
}

run "safety scan" safety
run "build" swift build
run "tests" tests
run "format (fix with: swift format -i -r Sources Tests)" \
    swift format lint --strict -r Sources Tests Package.swift scripts/*.swift

if [ -z "$failures" ]; then
    rm -f "$ATTEMPTS_FILE"
    exit 0
fi

if [ "${1:-}" = "--hook" ]; then
    attempts=$(($(cat "$ATTEMPTS_FILE" 2>/dev/null || echo 0) + 1))
    echo "$attempts" >"$ATTEMPTS_FILE"
    if [ "$attempts" -ge "$MAX_HOOK_ATTEMPTS" ]; then
        # Give up instead of looping forever; the message is shown to Jan, not to Claude.
        rm -f "$ATTEMPTS_FILE"
        echo "{\"systemMessage\": \"scripts/check.sh still failing after $MAX_HOOK_ATTEMPTS attempts.\"}" >&3
        exit 0
    fi
    echo "Checks failing (attempt $attempts of $MAX_HOOK_ATTEMPTS). Fix the cause; if you can't, say so." >&2
    echo "$failures" >&2
    exit 2
fi

echo "$failures" >&2
exit 1
