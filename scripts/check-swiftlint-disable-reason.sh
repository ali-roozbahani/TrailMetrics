#!/usr/bin/env bash
# Fails when a tracked Swift file under iosApp/ holds a `swiftlint:disable` comment with no reason. The convention
# (tm-ios, "SwiftLint", swiftlint.md) is `// swiftlint:disable:next <rule> - <reason>`; SwiftLint itself accepts a
# disable comment with no reason, or with ` - ` and nothing after it, even with --strict (0.65.1, measured on a
# fixture: exit 0, 0 violations). Text check, run by the gate and by CI's tooling job.
#
#   scripts/check-swiftlint-disable-reason.sh              scan the tracked iosApp/**/*.swift files of the checkout
#   scripts/check-swiftlint-disable-reason.sh --self-test  the cases below, on a throwaway git repository
#
# Why a script and not a SwiftLint custom rule: a custom rule on comments is silenced by the comment it checks
# (`// swiftlint:disable:this <rule>` or `// swiftlint:disable all`), and SwiftLint runs only in the macOS steps,
# which no ordinary pull request's CI runs; this script runs in CI's tooling job on every pull request.
#
# Every form counts: `swiftlint:disable`, `:next`, `:this`, `:previous`, in a `//` or a `/* */` comment. A command
# passes when one or more rule names (or `all`) follow it, then ` - ` (spaces around the dash) and at least one
# character of reason text; a trailing `*/` is not reason text. `swiftlint:enable` needs no reason. A line that holds
# the text anywhere else (a string literal) is reported too: the check reads text, not Swift tokens.
# Exit 0 clean, 1 a hit (listed as file:line:text), 2 usage or the file list could not be read.
# bash 3.2 compatible.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OK_RE='^swiftlint:disable(:(next|this|previous))?([[:space:]]+[A-Za-z0-9_,]+)+[[:space:]]+-[[:space:]]+[^[:space:]]'

scan() { # <repo dir>: prints the hits; returns 2 when the file list cannot be read (a check that could not look is not a pass)
    local list f line n cmd
    list="$(cd "$1" && git ls-files -z -- 'iosApp/*.swift' | tr '\0' '\n'; exit "${PIPESTATUS[0]}")" || return 2
    [ -n "$list" ] || return 2
    echo "$list" | while IFS= read -r f; do
        grep -n 'swiftlint:disable' "$1/$f" | while IFS= read -r line; do
            n="${line%%:*}"
            # the command from its last `swiftlint:disable` on, without a closing `*/` and trailing blanks
            cmd="$(printf '%s\n' "${line#*:}" | sed -E 's/.*(swiftlint:disable)/\1/; s/\*\/.*$//; s/[[:space:]]+$//')"
            printf '%s\n' "$cmd" | grep -qE "$OK_RE" || echo "$f:$n:${line#*:}"
        done
    done
}

if [ "${1:-}" = "--self-test" ] && [ $# -eq 1 ]; then
    WORK="$(mktemp -d)"
    trap 'rm -rf "$WORK"' EXIT
    cd "$WORK" && git init -q . && mkdir -p iosApp/Pkg other
    cat > iosApp/Pkg/Bad.swift <<'EOF'
// swiftlint:disable:next force_try
let a = 1
// swiftlint:disable:next force_try -
let b = 2
// swiftlint:disable:this force_try -
// swiftlint:disable:previous force_unwrapping
// swiftlint:disable async_without_await
// swiftlint:disable all
/* swiftlint:disable:next force_cast - */
// swiftlint:disable:next force_try -reason without a space
// swiftlint:disable:next - a reason but no rule
EOF
    cat > iosApp/Pkg/Good.swift <<'EOF'
// swiftlint:disable:next force_try - a failure here is a broken test setup
// swiftlint:disable:next identifier_name async_without_await - SKIE: `suspend fun save`
// swiftlint:disable:this force_unwrapping - the coder is the stub's own
// swiftlint:disable:previous force_cast - the type is checked above
// swiftlint:disable async_without_await - UIKit's thunk completes on this actor
// swiftlint:enable async_without_await
/* swiftlint:disable:next force_cast - the view is always this type */
// swiftlint:disable all - generated code
let c = 3 // swiftlint:disable:this force_unwrapping - set in init
EOF
    printf '// swiftlint:disable:next force_try\n' > other/Outside.swift
    printf '// swiftlint:disable:next force_try\n' > iosApp/Pkg/NotSwift.txt
    git add -A
    out="$(scan "$WORK")"
    failed=0
    for want in 1 3 5 6 7 8 9 10 11; do
        echo "$out" | grep -q "^iosApp/Pkg/Bad.swift:$want:" && echo "ok   hit: Bad.swift:$want" || { echo "FAIL missing: Bad.swift:$want"; failed=1; }
    done
    n="$(echo "$out" | grep -c . || true)"
    [ "$n" = 9 ] && echo "ok   only the nine hits (reasoned comments, enable, files outside iosApp/ and non-Swift files are skipped)" || { echo "FAIL expected 9 hits, got $n:"; echo "$out"; failed=1; }
    # the whole script: exit 1 with a hit, exit 0 once every comment has a reason
    mkdir -p "$WORK/scripts" && cp "$ROOT/scripts/check-swiftlint-disable-reason.sh" "$WORK/scripts/check.sh"
    bash "$WORK/scripts/check.sh" >/dev/null 2>&1; rc=$?
    [ "$rc" = 1 ] && echo "ok   a comment with no reason: exit 1" || { echo "FAIL a comment with no reason: exit $rc, expected 1"; failed=1; }
    git rm -q -f iosApp/Pkg/Bad.swift
    bash "$WORK/scripts/check.sh" >/dev/null 2>&1; rc=$?
    [ "$rc" = 0 ] && echo "ok   every comment with a reason: exit 0" || { echo "FAIL every comment with a reason: exit $rc, expected 0"; failed=1; }
    # a directory that is not a git checkout: the check cannot look, so it is not a pass
    mkdir -p "$WORK/not-a-repo/iosApp" && printf '// swiftlint:disable:next force_try\n' > "$WORK/not-a-repo/iosApp/A.swift"
    (cd "$WORK/not-a-repo" && GIT_CEILING_DIRECTORIES="$WORK" scan "$WORK/not-a-repo" >/dev/null 2>&1); rc=$?
    [ "$rc" = 2 ] && echo "ok   not a git checkout: scan fails (2)" || { echo "FAIL not a git checkout: scan returned $rc, expected 2"; failed=1; }
    [ "$failed" = 0 ] && echo "swiftlint disable reason check: self-test passed" || echo "swiftlint disable reason check: self-test FAILED"
    exit "$failed"
fi
if [ $# -ne 0 ]; then
    echo "usage: scripts/check-swiftlint-disable-reason.sh [--self-test]" >&2
    exit 2
fi

hits="$(scan "$ROOT")"
rc=$?
if [ "$rc" != 0 ]; then
    echo "check-swiftlint-disable-reason: could not list the tracked Swift files under iosApp/ of $ROOT (not a git checkout, or none): not a pass" >&2
    exit 2
fi
if [ -n "$hits" ]; then
    echo "swiftlint:disable comment with no reason (write \`// swiftlint:disable:next <rule> - <reason>\`; tm-ios, \"SwiftLint\"):"
    echo "$hits" | sed 's/^/  /'
    exit 1
fi
echo "swiftlint disable reason check: every swiftlint:disable comment under iosApp/ has a reason"
