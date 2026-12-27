#!/usr/bin/env bash
# Writes `.review-verdict` (pr-review, "Orchestrator's part", step 3) from the reviewer's report,
# after checking its format, so the session does not copy the verdict by hand.
#
#   scripts/local-review-record-verdict.sh            the report the SubagentStop hook recorded for HEAD
#   scripts/local-review-record-verdict.sh <file>     a report in a file (`-` = stdin), e.g. of a headless run
#   scripts/local-review-record-verdict.sh --self-test
#
# The report must be the reviewer's own: line 1 `VERDICT: APPROVE|CHANGES|ESCALATE_TO_HUMAN`, line 2
# `REVIEWED_SHA: <full sha>`, and that sha is HEAD. A `NO_VERDICT:` line, another sha, a malformed
# line 1 or 2, or no recorded report refuses (exit 1, nothing written). So does an APPROVE or ESCALATE_TO_HUMAN that does
# not name every file of the diff the reviewer had to read (scripts/local-review-gate.sh read-check; owner decision of
# 2026-12-22): an incomplete review is no verdict, and the full gate does not start on it. A split review (scripts/local-review-gate.sh,
# header; owner decision of 2026-12-27) refuses while a part is missing or incomplete, and when a part has a [blocking] finding under
# another verdict than CHANGES; its verdict is the strictest of its parts. On success it writes
# `<sha> <VERDICT>` to the git dir's `.review-verdict` (never committed) and prints it. This only
# writes the older push hook's record; the push is allowed by the hook's own check of the recorded
# report and dispositions (scripts/local-review-gate.sh check), which this script does not replace.
# The recorded report is read from ${LOCAL_REVIEWS_DIR:-<state_dir>/local-reviews}/<sha>/report; `state_dir` is in the
# project's settings (config/workflow/project.json, read with scripts/lib/project-config.sh). While these cannot be read,
# nothing is written, whatever the source of the report.
#
# Exit: 0 written, 1 refused, 2 usage error. Bash 3.2 compatible.
set -euo pipefail

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
READER="$(dirname "$SELF")/lib/project-config.sh"
USAGE="usage: scripts/local-review-record-verdict.sh [<report file> | -] | --self-test"
SHA_RE='^([0-9a-f]{40}|[0-9a-f]{64})$'

refuse() { echo "local-review-record-verdict: refused: $*" >&2; exit 1; }

record() {
    local src="${1:-}" head file l1 l2 verdict reviewed out why state REVIEWS_DIR note
    head="$(git rev-parse HEAD 2>/dev/null)" || refuse "not inside a git work tree"
    # shellcheck source=/dev/null
    if ! { [ -f "$READER" ] && . "$READER" && project_config_load && state="$(project_config_get state_dir)"; } 2>/dev/null; then
        why="${PROJECT_CONFIG_REASON:-$READER cannot be read}"
        refuse "the project's settings (config/workflow/project.json) cannot be used: ${why#config/workflow/project.json: }"
    fi
    REVIEWS_DIR="${LOCAL_REVIEWS_DIR:-$state/local-reviews}"
    note="$(git rev-parse --path-format=absolute --git-common-dir)/.review-not-recorded" # local-review-gate.sh, `not-recorded`
    file="$(mktemp)"
    trap 'rm -f -- "$file"' RETURN
    if [ -z "$src" ]; then
        # A split review: its parts are joined to the one report read below, or it refuses and says what is missing.
        why="$(LOCAL_REVIEWS_DIR="$REVIEWS_DIR" bash "$(dirname "$SELF")/local-review-gate.sh" split-check "$head" 2>&1)" || refuse "${why#Blocked: }"
        if [ ! -f "$REVIEWS_DIR/$head/report" ]; then
            why=""
            if [ -f "$REVIEWS_DIR/$head/not-recorded" ]; then
                why=" The hook's reason: $(cat "$REVIEWS_DIR/$head/not-recorded")"
            else
                [ -f "$note" ] || note="$REVIEWS_DIR/not-recorded-last"
                [ ! -f "$note" ] || why=" The hook's last refusal (it names no SHA or another one): $(cat "$note")"
            fi
            refuse "no report is recorded for HEAD ${head:0:12}: the reviewer has not finished, or the SubagentStop hook did not capture it (scripts/local-review-gate.sh check $head says what is held).$why"
        fi
        head -c 200000 "$REVIEWS_DIR/$head/report" > "$file"
    elif [ "$src" = - ]; then
        head -c 200000 > "$file"
    else
        [ -f "$src" ] || refuse "'$src' is not a file"
        head -c 200000 "$src" > "$file"
    fi
    l1="$(sed -n 1p "$file")"
    l2="$(sed -n 2p "$file")"
    case "$l1" in NO_VERDICT:*) refuse "the reviewer answered '$l1'; fix the cause and ask again (no verdict is recorded)" ;; esac
    [[ "$l1" =~ ^VERDICT:\ (APPROVE|CHANGES|ESCALATE_TO_HUMAN)$ ]] || refuse "line 1 is not 'VERDICT: APPROVE|CHANGES|ESCALATE_TO_HUMAN' (got '${l1:0:60}')"
    verdict="${BASH_REMATCH[1]}"
    [[ "$l2" =~ ^REVIEWED_SHA:\ ([0-9a-f]{40}|[0-9a-f]{64})$ ]] || refuse "line 2 is not 'REVIEWED_SHA: <full sha>' (got '${l2:0:60}')"
    reviewed="${BASH_REMATCH[1]}"
    [ "$reviewed" = "$head" ] || refuse "the report is for ${reviewed:0:12}, HEAD is ${head:0:12}; review the current commit"
    # CHANGES allows nothing: its findings are fixed first, and the next review is held to the whole list.
    if [ "$verdict" != CHANGES ]; then
        why="$(LOCAL_REVIEWS_DIR="$REVIEWS_DIR" bash "$(dirname "$SELF")/local-review-gate.sh" read-check "$head" ${src:+"$file"} 2>&1)" \
            || refuse "the review is incomplete, so it is no verdict: ${why#Blocked: }"
    fi
    out="$(git rev-parse --path-format=absolute --git-path .review-verdict)"
    printf '%s %s\n' "$head" "$verdict" > "$out"
    echo "$head $verdict"
}

self_test() {
    local tmp fails=0 repo sha out rc
    tmp="$(mktemp -d)"
    trap 'rm -rf -- "$tmp"' EXIT
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null LOCAL_REVIEWS_DIR="$tmp/reviews"
    repo="$tmp/repo"
    git init -q "$repo"
    git -C "$repo" config user.email t@example.com
    git -C "$repo" config user.name t
    # The settings of another project (state folder ~/demo-state), so that a path left in the code is found.
    local settings_file="$repo/config/workflow/project.json"
    settings() {
        mkdir -p "$(dirname "$settings_file")"
        sed 's#"/srv/demo-state"#"~/demo-state"#' "$(dirname "$SELF")/check-workflow-config-fixtures/project/project.json" > "$settings_file"
    }
    settings
    git -C "$repo" commit -q --allow-empty -m init
    sha="$(git -C "$repo" rev-parse HEAD)"
    git -C "$repo" update-ref refs/remotes/origin/main "$sha" # it has no review skill, so no READ line is required yet
    check() { # check <description> <expected substring> <expected exit> <command...>
        local d="$1" want="$2" wantrc="$3"
        shift 3
        out="$("$@" 2>&1)" && rc=0 || rc=$?
        if [ "$rc" = "$wantrc" ] && printf '%s' "$out" | grep -qF -- "$want"; then
            echo "ok   $d"
        else
            echo "FAIL $d: expected exit $wantrc and '$want', got exit $rc:" >&2
            printf '%s\n' "$out" | sed 's/^/       /' >&2
            fails=$((fails + 1))
        fi
    }
    run() { (cd "$repo" && bash "$SELF" "$@"); }
    vfile="$repo/.git/.review-verdict"
    printf 'VERDICT: APPROVE\nREVIEWED_SHA: %s\nPROTECTED: none\nNo findings.\n' "$sha" > "$tmp/approve"
    printf 'VERDICT: ESCALATE_TO_HUMAN\nREVIEWED_SHA: %s\n1. [note] x\n' "$sha" > "$tmp/escalate"
    printf 'VERDICT: CHANGES\nREVIEWED_SHA: %s\n' "$sha" > "$tmp/changes"
    printf 'VERDICT: APPROVE\nREVIEWED_SHA: %040d\n' 1 > "$tmp/other"
    printf 'NO_VERDICT: INPUT_MISSING diff\n' > "$tmp/noverdict"
    printf "I'm writing up the review now.\nVERDICT: APPROVE\nREVIEWED_SHA: %s\n" "$sha" > "$tmp/narration"
    printf 'VERDICT: MAYBE\nREVIEWED_SHA: %s\n' "$sha" > "$tmp/maybe"
    printf 'VERDICT: APPROVE\nREVIEWED_SHA: abc123\n' > "$tmp/short"
    check "no recorded report refuses" "no report is recorded for HEAD" 1 run
    check "APPROVE from a file" "$sha APPROVE" 0 run "$tmp/approve"
    check "the verdict file holds sha and verdict" "$sha APPROVE" 0 cat "$vfile"
    rm -f "$vfile"
    check "ESCALATE_TO_HUMAN from stdin" "$sha ESCALATE_TO_HUMAN" 0 sh -c "cd '$repo' && bash '$SELF' - < '$tmp/escalate'"
    check "CHANGES is written too (the push hook blocks it)" "$sha CHANGES" 0 run "$tmp/changes"
    rm -f "$vfile"
    check "a report of another commit refuses" "the report is for" 1 run "$tmp/other"
    check "NO_VERDICT refuses" "no verdict is recorded" 1 run "$tmp/noverdict"
    check "narration before the verdict refuses" "line 1 is not" 1 run "$tmp/narration"
    check "an unknown verdict refuses" "line 1 is not" 1 run "$tmp/maybe"
    check "a short sha refuses" "line 2 is not" 1 run "$tmp/short"
    check "a missing file refuses" "is not a file" 1 run "$tmp/nope"
    check "nothing was written by the refusals" "absent" 0 sh -c "[ ! -e '$vfile' ] && echo absent"
    mkdir -p "$LOCAL_REVIEWS_DIR/$sha" && cp "$tmp/approve" "$LOCAL_REVIEWS_DIR/$sha/report"
    check "the recorded report for HEAD is used without an argument" "$sha APPROVE" 0 run
    # The settings: their state folder, and nothing written while they cannot be read.
    local mode
    for mode in missing empty malformed; do
        rm -f "$vfile"
        case "$mode" in missing) rm -f "$settings_file" ;; empty) : > "$settings_file" ;; malformed) echo '{' > "$settings_file" ;; esac
        check "settings $mode: the recorded report is refused, with the file's name" "(config/workflow/project.json) cannot be used" 1 run
        check "settings $mode: a report in a file is refused too" "(config/workflow/project.json) cannot be used" 1 run "$tmp/approve"
        check "settings $mode: nothing was written" "absent" 0 sh -c "[ ! -e '$vfile' ] && echo absent"
    done
    settings
    home_run() { (unset LOCAL_REVIEWS_DIR; cd "$repo" && HOME="$tmp/home" bash "$SELF" "$@"); }
    check "no report in the settings' state folder" "no report is recorded for HEAD" 1 home_run
    echo "2026-01-01T00:00:00Z the settings were broken" > "$repo/.git/.review-not-recorded"
    check "a reason kept in the git directory is printed" "the settings were broken" 1 home_run
    rm -f "$repo/.git/.review-not-recorded"
    mkdir -p "$tmp/home/demo-state/local-reviews/$sha" && cp "$tmp/approve" "$tmp/home/demo-state/local-reviews/$sha/report"
    check "the report in the settings' state folder is used" "$sha APPROVE" 0 home_run
    # An incomplete review (queue entry review-unread-diff-files-no-verdict): origin/main has the READ rule, and HEAD changes
    # two files outside the protected folders.
    mkdir -p "$repo/.claude/skills/pr-review" "$repo/app"
    printf 'READ: none | <file>, <file>\n' > "$repo/.claude/skills/pr-review/SKILL.md"
    git -C "$repo" add -A && git -C "$repo" commit -q -m rule
    git -C "$repo" update-ref refs/remotes/origin/main "$(git -C "$repo" rev-parse HEAD)"
    echo a > "$repo/app/a.kt"; echo b > "$repo/app/b.kt"
    git -C "$repo" add -A && git -C "$repo" commit -q -m change
    sha="$(git -C "$repo" rev-parse HEAD)"
    report() { printf 'VERDICT: %s\nREVIEWED_SHA: %s\nPROTECTED: none\n%s\nNo findings.\n' "$1" "$sha" "$2"; }
    rm -f "$vfile"
    report APPROVE "READ: app/a.kt" > "$tmp/partial"
    check "a report that leaves out a changed file refuses, naming it" "does not name app/b.kt" 1 run "$tmp/partial"
    report ESCALATE_TO_HUMAN "1. [note] protected path: x" > "$tmp/noread"
    check "a report without a READ line refuses" "the review is incomplete, so it is no verdict" 1 run "$tmp/noread"
    mkdir -p "$LOCAL_REVIEWS_DIR/$sha" && cp "$tmp/partial" "$LOCAL_REVIEWS_DIR/$sha/report"
    check "the recorded report is held to the list too" "does not name app/b.kt" 1 run
    check "nothing was written by an incomplete review" "absent" 0 sh -c "[ ! -e '$vfile' ] && echo absent"
    report CHANGES "READ: app/a.kt" > "$tmp/partial-changes"
    check "an incomplete CHANGES is written (it allows nothing)" "$sha CHANGES" 0 run "$tmp/partial-changes"
    report APPROVE "READ: app/a.kt, app/b.kt" > "$tmp/whole"
    check "a report that names every changed file is written" "$sha APPROVE" 0 run "$tmp/whole"
    # A split review (scripts/local-review-gate.sh, header): two parts, recorded as the hook does.
    mkdir -p "$repo/a/src" "$repo/b/src"
    git -C "$repo" update-ref refs/remotes/origin/main "$sha"
    awk 'BEGIN { for (i = 0; i < 1500; i++) print i }' | tee "$repo/a/src/x.k" > "$repo/b/src/y.k"
    git -C "$repo" add -A && git -C "$repo" commit -q -m "two parts"
    sha="$(git -C "$repo" rev-parse HEAD)"
    part() { report "$2" "$3" | (cd "$repo" && bash "$(dirname "$SELF")/local-review-gate.sh" record "$sha" "$1") >/dev/null; } # part <k>/<n> <verdict> <lines from READ on>
    rm -f "$vfile"
    part 1/2 APPROVE "READ: a/src/x.k"
    check "split review: a missing part refuses, naming it" "these have no recorded report: 2" 1 run
    part 2/2 APPROVE "READ: none"
    check "split review: a part that leaves out a file refuses, naming it" "does not name b/src/y.k" 1 run
    part 2/2 ESCALATE_TO_HUMAN $'READ: b/src/y.k\n1. [blocking] b/src/y.k (y): item 2: a defect; fix it'
    check "split review: a [blocking] finding of a part refuses" "has 1 [blocking] finding(s)" 1 run
    check "split review: nothing was written by the refusals" "absent" 0 sh -c "[ ! -e '$vfile' ] && echo absent"
    part 2/2 CHANGES "READ: b/src/y.k"
    check "split review: CHANGES of one part is the verdict" "$sha CHANGES" 0 run
    part 2/2 ESCALATE_TO_HUMAN "READ: b/src/y.k"
    check "split review: an escalation of one part is the verdict" "$sha ESCALATE_TO_HUMAN" 0 run
    part 2/2 APPROVE "READ: b/src/y.k"
    check "split review: every part complete is written" "$sha APPROVE" 0 run
    check "usage error exits 2" "usage:" 2 bash "$SELF" a b
    if [ "$fails" = 0 ]; then echo "local-review-record-verdict.sh self-test: all passed"; else echo "local-review-record-verdict.sh self-test: $fails failed" >&2; fi
    [ "$fails" = 0 ]
    exit $?
}

case "${1:-}" in
    --self-test) [ "$#" = 1 ] || { echo "$USAGE" >&2; exit 2; }; self_test ;;
    "") record "" ;;
    -) [ "$#" = 1 ] || { echo "$USAGE" >&2; exit 2; }; record - ;;
    -*) echo "$USAGE" >&2; exit 2 ;;
    *) [ "$#" = 1 ] || { echo "$USAGE" >&2; exit 2; }; record "$1" ;;
esac
