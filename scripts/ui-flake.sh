#!/usr/bin/env bash
# Local UI flakes: a UI-test run of the gate or of the main run that fails and then passes with no related
# change is counted and logged like a CI flake (owner decision of 2026-11-15, step 4). There is no retry anywhere:
# this script only records what already ran, and says when a pass follows a failure that nothing explains.
#
#   scripts/ui-flake.sh --record --platform <platform id> --result <pass|fail> --log <file> --context <gate|main>
#                       [--sha <sha>] [--selected] [--suite <name>]
#                                           called after every UI-test step of the gate and of scripts/main-ui-run.sh
#   scripts/ui-flake.sh --last --platform <platform id> [--suite <name>]
#                                           the last line of the history of that suite, nothing when there is none
#   scripts/ui-flake.sh --pending           the flakes detected and not yet in CI_FLAKES.md, one block each
#   scripts/ui-flake.sh --pending-count     just the number
#   scripts/ui-flake.sh --logged <id>       mark one as logged (after the entry or occurrence is in CI_FLAKES.md)
#   scripts/ui-flake.sh --self-test
#
# What is recorded. Every run is one line of the history (time, commit, platform, result, context, signature). The
# signature of a failure is `Class.test: first error message` read from the run's log, in one of the two formats of test
# tools it knows, tried in this order for every platform (XCTest's
# `error: -[<test target>.Class test] : message`, the JUnit device runner's `Class > test[...] FAILED` and the
# assertion under it); a failure before any test ran (a build, the emulator, the simulator), or one that another test tool
# reports, has the last line of the log.
#
# Suites. A platform can have more than one UI suite (for example its UI tests and a release smoke test of the main run). A
# run is compared only with runs of the same suite (entry 427: on 2026-12-17 a pass of a smoke test was counted as the pass
# after a failure of the same platform's UI tests). `--suite <name>` names a suite other than the platform's first; a run without it (the
# gate's, and every line from before) is of the platform's first suite. The history keeps it as an 8th column.
#
# The files. The 9th column is the id of the git tree the suite ran on (`git rev-parse HEAD^{tree}`), or `-` when that is not
# known: the working tree was not clean (a changed or an untracked file) or the recorded commit is not HEAD. The gate can run
# with uncommitted edits, so its commit alone does not say which files were tested. scripts/main-ui-run.sh reads it with
# `--last` (owner decision of 2026-12-25). `--last` prints nothing when a later line of the history does not have the nine
# columns, because nobody can say which suite it was of.
#
# What is a flake. A pass whose previous run of the same suite on the same platform (the gate or the main run, any branch) failed, when
# nothing related changed in between: the same commit, or a later one (the failed commit is an ancestor of the
# passing one) whose changes since then are, by `scripts/classify-changes.sh --ui-scope`, not in that platform's
# UI scope (none, or another platform only). A pass after a fix in the platform's scope, or on an unrelated
# branch, is not a flake: the script says why. A flake is added to the pending list with the evidence for
# CI_FLAKES.md; `--record` never changes the test result: exit 0 unless the
# usage is wrong or the settings cannot be read (2; nothing is recorded then). Its callers go on whatever it answers.
# A selected run (`--selected`: the gate ran only the UI classes the changed features map to, or a few basic ones,
# scripts/classify-changes.sh --ui-select) is recorded with `selected` in a 7th column (a line without it is a full
# run). A selected pass is never the pass of a flake: the test that failed before may not have run. So:
#   - a selected failure followed by a full pass is compared like any failure (a flake if nothing in that platform's
#     UI scope changed in between);
#   - a selected failure followed by a selected pass is not compared (a selected pass is never the pass of a flake);
#   - a full failure followed by a selected pass is not compared either, and a later full pass looks past the selected
#     pass: the run before a full pass is the last one on that platform that is not a selected pass.
#
# Where it lives: ${WF_UI_FLAKE_DIR:-<state_dir>/ui-flakes}/history.tsv, pending.tsv and logged.tsv (a folder
# of the project's state, which the cleaner does not delete). `state_dir` and the platforms are in the settings of the
# project of the current directory (config/workflow/project.json, read with scripts/lib/project-config.sh); when they cannot
# be read every option but a listing with WF_UI_FLAKE_DIR exits 2 with the reason, so no flake is hidden behind a `0`. The gate prints the pending flakes in a report-only
# step and `scripts/main-ui-run.sh --status` the number, so one is not forgotten; the rule for logging them is
# pr-workflow, "Flake log".
# Bash 3.2 compatible.
set -uo pipefail

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(dirname "$SELF")"
READER="$SCRIPT_DIR/lib/project-config.sh"
DIR="${WF_UI_FLAKE_DIR:-}"
ROOT=""     # the project, and its platform ids, one per line (read_settings)
IDS=""

# need_folder: sets DIR and the files in it; reads the settings only when the environment does not name the folder.
need_folder() {
    [ -n "$DIR" ] || read_settings
    HISTORY="$DIR/history.tsv"
    PENDING="$DIR/pending.tsv"
    LOGGED="$DIR/logged.tsv"
}

# read_settings: sets ROOT, IDS and DIR (unless the environment named it), or exits 2 with the reason.
read_settings() {
    local why state platforms
    # shellcheck source=/dev/null
    if ! { [ -f "$READER" ] && . "$READER" && project_config_load && state="$(project_config_get state_dir)" \
        && platforms="$(project_config_platforms)"; } 2>/dev/null; then
        why="${PROJECT_CONFIG_REASON:-$READER cannot be read}"
        echo "ui-flake: the project's settings (config/workflow/project.json) cannot be used: ${why#config/workflow/project.json: }" >&2
        exit 2
    fi
    ROOT="$PROJECT_CONFIG_ROOT"
    IDS="$(printf '%s\n' "$platforms" | cut -f1)"
    DIR="${DIR:-$state/ui-flakes}"
}

is_platform() { [ -n "$1" ] && printf '%s\n' "$IDS" | grep -qxF -- "$1"; }

usage() { sed -n '2,10p' "$SELF" >&2; echo "usage: scripts/ui-flake.sh --record ... | --last ... | --pending | --pending-count | --logged <id> | --self-test" >&2; exit 2; }

short() { printf '%s' "${1:0:8}"; }

# The signature of a failed run, from its log.
signature() { # <log>
    local log="$1" sig=""
    [ -f "$log" ] || { echo "no log of the run"; return; }
    local clean
    clean="$(perl -pe 's/\e\[[0-9;]*[A-Za-z]//g; s/\r//g' "$log" 2>/dev/null)"
    # XCTest, whatever the test target is called.
    sig="$(printf '%s\n' "$clean" | sed -n 's/.*error: -\[[A-Za-z0-9_]*\.\([A-Za-z0-9_]*\) \([A-Za-z0-9_]*\)\] : \(.*\)$/\1.\2: \3/p' | head -n 1)"
    # The JUnit device runner (`Class > test[...] FAILED`).
    if [ -z "$sig" ]; then
        sig="$(printf '%s\n' "$clean" | awk '
            /^[A-Za-z0-9_.]+ > [A-Za-z0-9_]+\[.*FAILED/ { n = $0; sub(/^.*\.([A-Za-z0-9_]+) > /, "&", n); split($0, a, " > "); cls = a[1]; sub(/^.*\./, "", cls); t = a[2]; sub(/\[.*$/, "", t); name = cls "." t; want = 1; next }
            want && NF { m = $0; sub(/^[ \t]*(java\.lang\.)?/, "", m); print name ": " m; exit }')"
    fi
    if [ -z "$sig" ]; then
        sig="before any test: $(printf '%s\n' "$clean" | grep -v '^[[:space:]]*$' | tail -n 1)"
    fi
    printf '%s' "$sig" | sed -E 's/0x[0-9a-fA-F]+/0x../g' | cut -c1-220
}

# 0 when the platform's UI tests could be affected by the changes from $1 to HEAD (or the answer is unknown).
related_change() { # <platform> <from sha>
    local scope
    scope="$("$SCRIPT_DIR/classify-changes.sh" --root "$ROOT" --ui-scope --base "$2" 2>/dev/null | head -n 1)"
    case "$scope" in
        'ui-scope: none') return 1 ;;
        # Exactly one platform, and another one than this: not related. Any other answer (both, no answer) is.
        'ui-scope: '*) [ "${scope#ui-scope: }" = "$1" ] || ! is_platform "${scope#ui-scope: }" ;;
        *) return 0 ;;
    esac
}

count_of() { # <platform> <signature>: how many flakes of this signature are pending or logged
    local n=0 f
    for f in "$PENDING" "$LOGGED"; do
        [ -f "$f" ] && n=$((n + $(awk -F '\t' -v p="$1" -v s="$2" '$2 == p && $3 == s {c++} END {print c + 0}' "$f")))
    done
    echo "$n"
}

# tested_tree <sha>: the id of the tree a run on this commit tested, `-` when it is not known (see the header).
tested_tree() {
    local dirty
    if [ "$(git -C "$ROOT" rev-parse HEAD 2>/dev/null)" = "$1" ] \
        && dirty="$(git -C "$ROOT" status --porcelain --untracked-files=all 2>/dev/null)" && [ -z "$dirty" ]; then
        git -C "$ROOT" rev-parse --verify -q "$1^{tree}" || echo -
    else
        echo -
    fi
}

cmd_last() {
    local platform="" suite=-
    while [ $# -gt 0 ]; do
        case "$1" in
            --platform) platform="${2:-}"; shift 2 || usage ;;
            --suite) suite="${2:-}"; shift 2 || usage ;;
            *) usage ;;
        esac
    done
    read_settings
    need_folder
    is_platform "$platform" || usage
    [ -f "$HISTORY" ] || return 0
    awk -F '\t' -v p="$platform" -v s="$suite" 'NF != 9 {l = ""; next} $3 == p && $8 == s {l = $0} END {if (l != "") print l}' "$HISTORY"
}

cmd_record() {
    local platform="" result="" log="" context="" sha="" scope=full suite=- now sig prev p_time p_sha p_result p_context id count
    while [ $# -gt 0 ]; do
        case "$1" in
            --platform) platform="${2:-}"; shift 2 ;;
            --result) result="${2:-}"; shift 2 ;;
            --log) log="${2:-}"; shift 2 ;;
            --context) context="${2:-}"; shift 2 ;;
            --sha) sha="${2:-}"; shift 2 ;;
            --selected) scope=selected; shift ;;
            --suite) suite="${2:-}"; shift 2 ;;
            *) usage ;;
        esac
    done
    read_settings
    need_folder
    is_platform "$platform" || usage
    case "$result" in pass | fail) ;; *) usage ;; esac
    case "$context" in gate | main) ;; *) usage ;; esac
    [[ "$suite" =~ ^(-|[a-z0-9][a-z0-9-]*)$ ]] || usage
    [ -n "$sha" ] || sha="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
    mkdir -p "$DIR" 2>/dev/null || { echo "ui-flake: cannot create $DIR: nothing recorded"; return 0; }
    now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    sig="-"
    [ "$result" = fail ] && sig="$(signature "$log")"
    # The run before this one: the last of this suite on this platform that is not a selected pass (see the header). A
    # line without an 8th column is of the platform's first suite (`-`).
    prev="$(awk -F '\t' -v p="$platform" -v s="$suite" '$3 == p && (NF >= 8 && $8 != "" ? $8 : "-") == s && !($7 == "selected" && $4 == "pass") {l = $0} END {print l}' "$HISTORY" 2>/dev/null)"
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$now" "$sha" "$platform" "$result" "$context" "$sig" "$scope" "$suite" \
        "$(tested_tree "$sha")" >> "$HISTORY"
    if [ "$result" = fail ]; then
        echo "ui-flake: recorded the $platform UI failure on $(short "$sha") ($context$([ "$scope" = selected ] && echo ", selected")): $sig"
        return 0
    fi
    if [ "$scope" = selected ]; then
        echo "ui-flake: recorded a selected $platform UI pass on $(short "$sha") ($context): a selection is never the pass of a flake"
        return 0
    fi
    [ -n "$prev" ] || return 0
    IFS=$'\t' read -r p_time p_sha p_result p_context sig_prev <<<"$(printf '%s' "$prev" | awk -F '\t' '{print $1 "\t" $2 "\t" $4 "\t" $5 "\t" $6}')"
    [ "$p_result" = fail ] || return 0
    sig="$sig_prev"
    if [ "$p_sha" != "$sha" ]; then
        if ! git -C "$ROOT" merge-base --is-ancestor "$p_sha" "$sha" 2>/dev/null; then
            echo "ui-flake: the $platform UI tests passed; the failure before it ($(short "$p_sha"), $p_context) is not on this commit's history: not counted as a flake"
            return 0
        fi
        if related_change "$platform" "$p_sha"; then
            echo "ui-flake: the $platform UI tests passed after a failure on $(short "$p_sha"); the commits since then change that platform's UI scope: not counted as a flake"
            return 0
        fi
    fi
    id="$(printf '%s' "$now" | tr -d ':-' | tr 'TZ' '-')$platform"
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$platform" "$sig" "$p_sha" "$p_time" "$p_context" "$sha" "$now" "$context" >> "$PENDING"
    count="$(count_of "$platform" "$sig")"
    echo "ui-flake: FLAKE $id: $platform UI tests: $sig"
    echo "    failed $p_time on $(short "$p_sha") ($p_context), passed $now on $(short "$sha") ($context); nothing that changes the $platform UI scope in between"
    echo "    occurrence $count of this signature on this machine. Log it (pr-workflow, \"Flake log\"): job \`local $p_context: $platform UI tests\`, step as the run printed it,"
    echo "    test and first error line as above, re-run: no (there is no retry; the next run passed); then scripts/ui-flake.sh --logged $id"
    return 0
}

cmd_pending() {
    [ -s "$PENDING" ] || { echo "ui-flake: no pending local UI flakes"; return 0; }
    awk -F '\t' '{ printf "%s: %s: %s\n    failed %s on %s (%s), passed %s on %s (%s); log it in CI_FLAKES.md, then scripts/ui-flake.sh --logged %s\n", $1, $2, $3, $5, substr($4, 1, 8), $6, $8, substr($7, 1, 8), $9, $1 }' "$PENDING"
}

cmd_pending_count() { if [ -s "$PENDING" ]; then wc -l < "$PENDING" | tr -d ' '; else echo 0; fi; }

cmd_logged() {
    local id="${1:-}" line
    [ -n "$id" ] || usage
    line="$(awk -F '\t' -v i="$id" '$1 == i {print; exit}' "$PENDING" 2>/dev/null)"
    [ -n "$line" ] || { echo "ui-flake: no pending flake $id" >&2; return 1; }
    printf '%s\n' "$line" >> "$LOGGED"
    awk -F '\t' -v i="$id" '$1 != i' "$PENDING" > "$PENDING.tmp.$$" && mv "$PENDING.tmp.$$" "$PENDING"
    echo "ui-flake: $id marked as logged"
}

self_test() {
    local tmp fails=0 out rc kind back="$PWD"
    tmp="$(mktemp -d)" || return 1
    trap 'rm -rf "$tmp"' RETURN
    unset GIT_DIR GIT_WORK_TREE
    local repo="$tmp/repo"
    git init -q -b main "$repo"
    git -C "$repo" config user.email t@example.invalid; git -C "$repo" config user.name t
    mkdir -p "$repo/scripts" "$repo/androidApp" "$repo/iosApp" "$repo/docs"
    cp "$SELF" "$repo/scripts/ui-flake.sh"
    cp "$SCRIPT_DIR/classify-changes.sh" "$repo/scripts/classify-changes.sh"
    # What this script and the classifier read: the project's settings, its rules and their reader.
    mkdir -p "$repo/scripts/lib" "$repo/config/workflow"
    cp "$SCRIPT_DIR/lib/project-config.sh" "$repo/scripts/lib/project-config.sh"
    cp "$SCRIPT_DIR/../config/workflow/project.json" "$SCRIPT_DIR/../config/workflow/scope.json" "$repo/config/workflow/"
    chmod +x "$repo"/scripts/*.sh
    echo base > "$repo/README.md"
    git -C "$repo" add -A && git -C "$repo" commit -q -m base
    export WF_UI_FLAKE_DIR="$tmp/flakes"
    cd "$repo" || return 1
    local tool="$repo/scripts/ui-flake.sh"
    commit() { printf '%s\n' "$2" >> "$repo/$1"; git -C "$repo" add -A && git -C "$repo" commit -q -m "$1"; }
    sha() { git -C "$repo" rev-parse HEAD; }

    printf '%s\n' "11:05:01 /x/XCUIApplication+Scenario.swift:16: error: -[TrailMetricsUITests.DetailsDeleteTwiceUITests test_deleteConfirmedTwice_deletesOnce] : Failed to launch <XCUIApplicationImpl: 0x109806240 dev.roozbahani.TrailMetrics> via Xcode: Timed out while launching application via Xcode." "Test Case '-[TrailMetricsUITests.DetailsDeleteTwiceUITests test_deleteConfirmedTwice_deletesOnce]' failed (129.281 seconds)." > "$tmp/ios-fail.log"
    printf '%s\n' "dev.roozbahani.trailmetrics.ExternalStopIntentLeavesSessionTest > anExternalStopIntentLeavesTheLiveSessionAlone[TrailMetrics_UITest(AVD) - 17] FAILED " "	java.lang.AssertionError: MainActivity never came up. Expected value to be not null." > "$tmp/android-fail.log"
    printf '%s\n' "android-ui-tests: emulator-5560 is already attached; it is not started by this run" > "$tmp/env-fail.log"
    echo ok > "$tmp/pass.log"

    t() { # name wanted-fragment command... (the output must contain the fragment; "" means no flake line)
        local name="$1" frag="$2"
        shift 2
        out="$("$@" 2>&1)"
        if [ -z "$frag" ]; then
            if printf '%s' "$out" | grep -q "FLAKE"; then echo "FAIL $name: a flake was reported: $out"; fails=$((fails + 1)); else echo "ok   $name"; fi
        elif printf '%s' "$out" | grep -qF -- "$frag"; then echo "ok   $name"
        else echo "FAIL $name: wanted \"$frag\", got: $out"; fails=$((fails + 1)); fi
    }
    rec() { "$tool" --record --platform "$1" --result "$2" --log "$3" --context "${4:-gate}"; }

    t "a pass with no history records nothing" "" rec ios pass "$tmp/pass.log"
    t "an iOS failure is recorded with Class.test: message" "DetailsDeleteTwiceUITests.test_deleteConfirmedTwice_deletesOnce: Failed to launch <XCUIApplicationImpl: 0x.. dev.roozbahani.TrailMetrics>" rec ios fail "$tmp/ios-fail.log"
    t "the same commit passes: a flake" "FLAKE" rec ios pass "$tmp/pass.log"
    [ "$("$tool" --pending-count)" = 1 ] && echo "ok   one flake is pending" || { echo "FAIL pending count: $("$tool" --pending-count)"; fails=$((fails + 1)); }
    t "--pending names the platform and the signature" "ios: DetailsDeleteTwiceUITests.test_deleteConfirmedTwice_deletesOnce" "$tool" --pending
    t "a second pass is no flake" "" rec ios pass "$tmp/pass.log"
    id="$("$tool" --pending | head -n 1 | sed 's/:.*//')"
    t "--logged moves it out of the pending list" "marked as logged" "$tool" --logged "$id"
    [ "$("$tool" --pending-count)" = 0 ] && echo "ok   nothing is pending after --logged" || { echo "FAIL pending count after logged"; fails=$((fails + 1)); }
    t "--logged of an unknown id fails" "no pending flake" "$tool" --logged nonsense

    t "an Android failure signature has the class, test and assertion" "ExternalStopIntentLeavesSessionTest.anExternalStopIntentLeavesTheLiveSessionAlone: AssertionError: MainActivity never came up." rec android fail "$tmp/android-fail.log" main
    commit docs/a.md "docs only"
    t "a pass on a later commit with only docs changed: a flake (main, then gate)" "failed " rec android pass "$tmp/pass.log" gate
    out="$("$tool" --pending)"; printf '%s' "$out" | grep -qF "(main)" && echo "ok   the failure's context (main) is in the evidence" || { echo "FAIL context: $out"; fails=$((fails + 1)); }

    t "an environment failure has the last log line as its signature" "before any test: android-ui-tests: emulator-5560 is already attached" rec android fail "$tmp/env-fail.log"
    commit androidApp/X.kt "code"
    t "a pass after a change in the Android scope is not a flake" "not counted as a flake" rec android pass "$tmp/pass.log"
    t "an iOS failure, then an Android-only change, then an iOS pass: a flake" "FLAKE" sh -c "'$tool' --record --platform ios --result fail --log '$tmp/ios-fail.log' --context gate >/dev/null; printf 'y\n' >> '$repo/androidApp/Y.kt'; git -C '$repo' add -A; git -C '$repo' commit -q -m y; '$tool' --record --platform ios --result pass --log '$tmp/pass.log' --context gate"
    git -C "$repo" switch -q -c other HEAD~3
    mkdir -p "$repo/docs"
    commit docs/b.md "elsewhere"
    t "a failure on an unrelated history is not counted" "not on this commit's history" sh -c "'$tool' --record --platform ios --result fail --log '$tmp/ios-fail.log' --sha '$(git -C "$repo" rev-parse main)' --context gate >/dev/null; '$tool' --record --platform ios --result pass --log '$tmp/pass.log' --context gate"
    # A selected run (--selected): its pass is never the pass of a flake, and a full pass looks past it.
    t "a full failure, then a selected pass on the same commit: no flake" "a selection is never the pass of a flake" sh -c "'$tool' --record --platform ios --result fail --log '$tmp/ios-fail.log' --context gate >/dev/null; '$tool' --record --platform ios --result pass --log '$tmp/pass.log' --context gate --selected"
    t "then a full pass on the same commit: a flake (the selected pass in between hides nothing)" "FLAKE" rec ios pass "$tmp/pass.log"
    awk -F '\t' 'END {exit !($7 == "full")}' "$WF_UI_FLAKE_DIR/history.tsv" && echo "ok   a full run is recorded as full" || { echo "FAIL the last history line is not marked full"; fails=$((fails + 1)); }
    t "a selected failure, then a full pass on the same commit: a flake" "FLAKE" sh -c "'$tool' --record --platform ios --result fail --log '$tmp/ios-fail.log' --context gate --selected >/dev/null; '$tool' --record --platform ios --result pass --log '$tmp/pass.log' --context gate"
    grep -q "	fail	gate	.*	selected	-	" "$WF_UI_FLAKE_DIR/history.tsv" && echo "ok   a selected failure is recorded as selected" || { echo "FAIL no selected failure in the history"; fails=$((fails + 1)); }
    t "a selected failure, then a selected pass on the same commit: not compared, no flake" "a selection is never the pass of a flake" sh -c "'$tool' --record --platform ios --result fail --log '$tmp/ios-fail.log' --context gate --selected >/dev/null; '$tool' --record --platform ios --result pass --log '$tmp/pass.log' --context gate --selected"
    # Two suites of one platform: a failure of the first is not followed by the second's pass, and the same suite
    # failing and then passing still is (entry 427).
    t "a failure of the first suite, then a pass of a second suite of the platform: not a flake of the first" "" sh -c "'$tool' --record --platform ios --result fail --log '$tmp/ios-fail.log' --context main >/dev/null; '$tool' --record --platform ios --result pass --log '$tmp/pass.log' --context main --suite ios-release-smoke | grep FLAKE || true"
    t "then the first suite passes: a flake of the first suite" "FLAKE" sh -c "'$tool' --record --platform ios --result pass --log '$tmp/pass.log' --context main"
    awk -F '\t' 'END {exit !($8 == "-")}' "$WF_UI_FLAKE_DIR/history.tsv" && echo "ok   a run of the first suite is recorded with suite -" || { echo "FAIL the last history line has no suite -"; fails=$((fails + 1)); }
    t "a failure of the second suite, then its pass: a flake of the second suite" "FLAKE" sh -c "'$tool' --record --platform ios --result fail --log '$tmp/ios-fail.log' --context main --suite ios-release-smoke >/dev/null; '$tool' --record --platform ios --result pass --log '$tmp/pass.log' --context main --suite ios-release-smoke"
    # The files a run tested, and --last (owner decision of 2026-12-25).
    last_tree() { "$tool" --last --platform ios | cut -f9; }
    is() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: wanted '$3', got '$2'"; fails=$((fails + 1)); fi; }
    rec ios pass "$tmp/pass.log" >/dev/null
    is "a run on a clean tree records the tree of its commit" "$(last_tree)" "$(git -C "$repo" rev-parse 'HEAD^{tree}')"
    "$tool" --record --platform ios --result pass --log "$tmp/pass.log" --context main --suite ios-release-smoke >/dev/null
    is "--last is of the first suite without --suite" "$("$tool" --last --platform ios | cut -f8)" "-"
    is "--last --suite is of that suite" "$("$tool" --last --platform ios --suite ios-release-smoke | cut -f8)" "ios-release-smoke"
    echo new > "$repo/untracked.txt"; rec ios pass "$tmp/pass.log" >/dev/null; rm -f "$repo/untracked.txt"
    is "an untracked file: the tested files are not known" "$(last_tree)" "-"
    echo edit >> "$repo/README.md"; rec ios pass "$tmp/pass.log" >/dev/null; git -C "$repo" checkout -q -- README.md
    is "an uncommitted edit: the tested files are not known" "$(last_tree)" "-"
    "$tool" --record --platform ios --result pass --log "$tmp/pass.log" --context gate --sha "$(git -C "$repo" rev-parse HEAD~1)" >/dev/null
    is "a commit that is not HEAD: the tested files are not known" "$(last_tree)" "-"
    rec ios pass "$tmp/pass.log" >/dev/null; cp "$WF_UI_FLAKE_DIR/history.tsv" "$tmp/history-before"
    printf 'cut line\n' >> "$WF_UI_FLAKE_DIR/history.tsv"
    is "a later line that cannot be read: --last prints nothing" "$("$tool" --last --platform ios)" ""
    cp "$tmp/history-before" "$WF_UI_FLAKE_DIR/history.tsv"
    t "--last of an unknown platform is a usage error" "usage" sh -c "'$tool' --last --platform windows 2>&1; test \$? -eq 2"
    t "a bad suite name is a usage error" "usage" sh -c "'$tool' --record --platform ios --result pass --log x --context main --suite 'Bad Name' 2>&1; test \$? -eq 2"
    t "a usage error exits 2" "usage" sh -c "'$tool' --record --platform windows --result pass --log x --context gate 2>&1; test \$? -eq 2"

    # Another project: platforms web, desk and tv, a test target of another name, the records in its state folder.
    repo="$tmp/player"
    git init -q -b main "$repo"
    git -C "$repo" config user.email t@example.invalid; git -C "$repo" config user.name t
    mkdir -p "$repo/config/workflow" "$repo/desk" "$repo/web" "$tmp/home"
    cp "$SCRIPT_DIR/classify-changes-fixtures/rules/three-platforms/scope.json" "$repo/config/workflow/"
    put_settings() { sed 's#"/srv/player-state"#"~/player-state"#' "$SCRIPT_DIR/classify-changes-fixtures/rules/three-platforms/project.json" > "$repo/config/workflow/project.json"; }
    put_settings
    commit web/a.ts one
    cd "$repo" || return 1
    unset WF_UI_FLAKE_DIR
    export HOME="$tmp/home"
    tool="$SELF"    # from outside the project
    printf '%s\n' "/x/PlayTests.swift:9: error: -[PlayerUITests.PlayTests test_play] : Never started." > "$tmp/xctest-fail.log"
    t "another project: a failure of another test target has the same form of signature" "recorded the desk UI failure on $(git rev-parse HEAD | cut -c1-8) (gate): PlayTests.test_play: Never started." rec desk fail "$tmp/xctest-fail.log"
    t "another project: the other format is read for any platform" "ExternalStopIntentLeavesSessionTest.anExternalStopIntentLeavesTheLiveSessionAlone: AssertionError: MainActivity never came up." rec web fail "$tmp/android-fail.log"
    commit web/a.ts two
    t "another project: a pass after a change of another platform is a flake" "FLAKE" rec desk pass "$tmp/pass.log"
    t "another project: a pass after a change of the same platform is none" "not counted as a flake" rec web pass "$tmp/pass.log"
    rec tv fail "$tmp/xctest-fail.log" >/dev/null
    printf 'x\n' >> "$repo/web/a.ts"; commit desk/b.ts three
    t "another project: a change of two other platforms counts as related" "not counted as a flake" rec tv pass "$tmp/pass.log"
    t "another project: a platform it does not have is a usage error" "usage" rec ios pass "$tmp/pass.log"
    [ "$(wc -l < "$HOME/player-state/ui-flakes/history.tsv" | tr -d ' ')" = 6 ] && [ "$("$tool" --pending-count)" = 1 ] && echo "ok   another project: its records are in its state folder" \
        || { echo "FAIL the records of the other project: $(ls -R "$HOME")"; fails=$((fails + 1)); }
    # Settings that cannot be read: exit 2 with the file's name, no count, nothing recorded.
    for kind in missing empty malformed; do
        case "$kind" in missing) rm -f config/workflow/project.json ;; empty) : > config/workflow/project.json ;; malformed) echo '{' > config/workflow/project.json ;; esac
        for args in --pending-count "--last --platform web" --pending "--logged x" "--record --platform web --result pass --log $tmp/pass.log --context gate"; do
            # shellcheck disable=SC2086 # the words of one command
            out="$("$tool" $args 2>"$tmp/err")"; rc=$?
            if [ "$rc" = 2 ] && [ -z "$out" ] && grep -qF "(config/workflow/project.json) cannot be used" "$tmp/err"; then echo "ok   settings $kind: ${args%% *} exits 2"
            else echo "FAIL settings $kind: $args: exit $rc, '$out', $(cat "$tmp/err")"; fails=$((fails + 1)); fi
        done
    done
    [ "$(wc -l < "$HOME/player-state/ui-flakes/history.tsv" | tr -d ' ')" = 6 ] || { echo "FAIL a run was recorded without settings"; fails=$((fails + 1)); }
    cd "$back" || return 1
    if [ "$fails" -eq 0 ]; then echo "ui-flake self-test: all cases passed"; return 0; fi
    echo "ui-flake self-test: $fails case(s) failed" >&2
    return 1
}

case "${1:-}" in
    --record) shift; cmd_record "$@" ;;
    --last) shift; cmd_last "$@" ;;
    --pending) need_folder; cmd_pending ;;
    --pending-count) need_folder; cmd_pending_count ;;
    --logged) need_folder; cmd_logged "${2:-}" ;;
    --self-test) self_test ;;
    *) usage ;;
esac
