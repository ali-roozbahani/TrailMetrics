#!/usr/bin/env bash
# Misses of the UI selection: a UI-test class that fails in the full UI run on main although a pull request merged since
# the last green run left it out of its gate (`scripts/classify-changes.sh --ui-select`; owner decision of 2026-12-23).
#
#   scripts/ui-selection-misses.sh --record --platform <platform id> --log <file> --since <sha>
#                                         called by scripts/main-ui-run.sh for a red run of the platform's first UI suite, with
#                                         the clone at the commit that ran: names every failed class that a pull request
#                                         since <sha> left out, and records the miss
#   scripts/ui-selection-misses.sh --allowed   exit 0 `ALLOWED`, or 3 `OFF <reason>`; the gate asks before it narrows a suite
#   scripts/ui-selection-misses.sh --status    the recorded misses and whether the selection is on (never fails the caller)
#   scripts/ui-selection-misses.sh --on        switch it on again, only on the owner's word; the misses so far are filed away
#   scripts/ui-selection-misses.sh --self-test
#
# What is a miss. The commits of main since <sha>, one per pull request, are classified again with today's rules, each with
# its own changed files. A pull request left a class out when the answer is `select` and has the class as `left-out:`. A merge
# commit is an epic, whose gate ran everything, and a commit whose own rules had no selection for the platform ran everything
# too: neither counts. When several pull requests left the class out, each is named: the run cannot tell which one broke it.
# One red run is one miss, whatever the number of its classes. The same class left out by the same pull request is recorded
# once, so a main that stays red is not a second miss. Whether a flake was behind the failure is not judged here: it is
# recorded, and the owner is told.
#
# Off. With LIMIT misses within DAYS days the selection is switched off: a file that says why is written, and it stays until
# `--on`, however much time passes. While it is off every gate runs the full suite.
# This is a rule, not a lock: nothing here can tell the owner from another caller, and the state is a file. An agent never runs
# `--on`, deletes or moves the state, or sets WF_UI_SELECTION_DIR or WF_TEST_NOW (both for the self-test) without the owner's word.
#
# Where it lives: ${WF_UI_SELECTION_DIR:-<state_dir>/ui-selection}/misses.tsv (`<epoch>`, time, commit of main, classes, pull
# requests) and the file `off`. The project is the repository of the current directory (config/workflow/project.json).
# Fail closed: --allowed exits 2 with the reason when the settings or the records cannot be read, and the gate then runs the
# full suite; --record says UNKNOWN when it cannot tell and exits 2, never that nothing was missed.
# Bash 3.2 compatible.
set -uo pipefail

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(dirname "$SELF")"
READER="$SCRIPT_DIR/lib/project-config.sh"
LIMIT=2
DAYS=30
DIR="${WF_UI_SELECTION_DIR:-}"
ROOT=""

usage() { sed -n '5,13p' "$SELF" >&2; exit 2; }
unknown() { echo "UNKNOWN $*"; exit 2; }

# read_settings: sets ROOT, DIR and the files in it, or ends with the reason.
read_settings() {
    local state
    # shellcheck source=/dev/null
    if ! { [ -f "$READER" ] && . "$READER" && project_config_load && state="$(project_config_get state_dir)"; } 2>/dev/null; then
        unknown "the project's settings (config/workflow/project.json) cannot be used: ${PROJECT_CONFIG_REASON:-$READER cannot be read}"
    fi
    ROOT="$PROJECT_CONFIG_ROOT"
    DIR="${DIR:-$state/ui-selection}"
    MISSES="$DIR/misses.tsv"
    OFF="$DIR/off"
}

now() { echo "${WF_TEST_NOW:-$(date +%s)}"; }

# recent_misses: how many misses are not older than DAYS days. Fails on a line that is no record.
recent_misses() {
    [ -e "$MISSES" ] || { echo 0; return 0; }
    awk -F '\t' -v from="$(($(now) - DAYS * 86400))" 'NF != 5 || $1 !~ /^[0-9]+$/ { bad = 1 } $1 >= from { n++ } END { if (bad) exit 1; print n + 0 }' "$MISSES" 2>/dev/null
}

# selects_for <commit> <platform>: did the rules of that commit have a selection for the platform? 0 yes, 1 no, 2 not known.
selects_for() {
    git -C "$ROOT" show "$1:config/workflow/scope.json" 2>/dev/null | python3 -I -S -c '
import json, sys
try:
    platform = json.load(sys.stdin).get("ui_selection", {}).get("platform")
except Exception:
    sys.exit(2)
sys.exit(platform != sys.argv[1])' "$2" 2>/dev/null
}

# failed_classes <log>: `<target>/<Class>` of every test that failed, once each.
failed_classes() {
    sed -n "s/^Test Case '-\[\([A-Za-z0-9_]*\)\.\([A-Za-z0-9_]*\) [^]]*\]' failed .*/\1\/\2/p" "$1" | sort -u
}

cmd_record() {
    local platform="" log="" since="" failed commits commit answer class subject pr classes="" prs="" count path rc
    local -a files
    while [ $# -gt 0 ]; do
        [ $# -ge 2 ] || usage
        case "$1" in --platform) platform="$2" ;; --log) log="$2" ;; --since) since="$2" ;; *) usage ;; esac
        shift 2
    done
    [ -n "$platform" ] && [ -n "$log" ] || usage
    selects_for HEAD "$platform"; rc=$?
    case "$rc" in
        0) ;;
        1) echo "no selection for the UI tests of $platform: nothing can be missed"; return 0 ;;
        *) unknown "whether the selection missed something: the rules of HEAD (config/workflow/scope.json) cannot be read" ;;
    esac
    failed="$(failed_classes "$log")"
    [ -n "$failed" ] || unknown "whether the selection missed something: the log names no failed test"
    commits="$(git -C "$ROOT" rev-list --first-parent --no-merges "$since..HEAD" 2>/dev/null)" && [ -n "$since" ] \
        || unknown "whether the selection missed something: the commits since the last green run cannot be read"
    for commit in $commits; do
        selects_for "$commit" "$platform"; rc=$?
        [ "$rc" -ne 1 ] || continue
        [ "$rc" -eq 0 ] || unknown "whether the selection missed something: the rules of ${commit:0:8} cannot be read"
        files=()
        while IFS= read -r -d '' path; do files+=("$path"); done \
            < <(git -C "$ROOT" diff --no-ext-diff --no-renames --name-only -z "$commit^" "$commit" 2>/dev/null)
        [ "${#files[@]}" -gt 0 ] || continue
        answer="$("$SCRIPT_DIR/classify-changes.sh" --root "$ROOT" --ui-select --files "${files[@]}" 2>/dev/null)"
        case "${answer%%$'\n'*}" in
            select) ;;
            full) continue ;;
            *) unknown "whether the selection missed something: ${commit:0:8} cannot be classified" ;;
        esac
        subject="$(git -C "$ROOT" show -s --format=%s "$commit")"
        pr="$(sed -n 's/.*(#\([0-9][0-9]*\))$/#\1/p' <<< "$subject")"
        pr="${pr:-${commit:0:8}}"
        while IFS= read -r class; do
            grep -qxF -- "left-out: $class" <<< "$answer" || continue
            if [ -e "$MISSES" ] && awk -F '\t' -v c="$class" -v p="$pr" \
                'index("," $4 ",", "," c ",") && index("," $5 ",", "," p ",") { found = 1 } END { exit !found }' "$MISSES"; then
                echo "missed by the selection: $class, left out by $pr (recorded before)"
                continue
            fi
            echo "missed by the selection: $class, left out by $pr"
            case ",$classes," in *",$class,"*) ;; *) classes="$classes${classes:+,}$class" ;; esac
            case ",$prs," in *",$pr,"*) ;; *) prs="$prs${prs:+,}$pr" ;; esac
        done <<< "$failed"
    done
    [ -n "$classes" ] || { echo "no new miss of the selection"; return 0; }
    mkdir -p "$DIR" && printf '%s\t%s\t%s\t%s\t%s\n' "$(now)" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$(git -C "$ROOT" rev-parse HEAD)" \
        "$classes" "$prs" >> "$MISSES" || unknown "the miss could not be recorded in $MISSES"
    echo "each class joins the list of the feature that broke it (ui_selection of config/workflow/scope.json)"
    count="$(recent_misses)" || unknown "$MISSES cannot be read"
    if [ "$count" -ge "$LIMIT" ] && [ ! -e "$OFF" ]; then
        echo "$count misses in $DAYS days, the last one at $(git -C "$ROOT" rev-parse --short=8 HEAD) ($classes)" > "$OFF" \
            || unknown "the selection could not be switched off: $OFF cannot be written"
        echo "the selection is switched OFF until the owner decides: $(cat "$OFF")"
    fi
}

cmd_allowed() {
    if [ -e "$OFF" ] || [ -L "$OFF" ]; then echo "OFF $(cat "$OFF" 2>/dev/null)"; return 3; fi
    recent_misses >/dev/null || unknown "$MISSES cannot be read"
    echo ALLOWED
}

cmd_status() {
    local count
    count="$(recent_misses)" || count="not known"
    echo "UI selection: $(cmd_allowed), misses in the last $DAYS days: $count"
    [ ! -s "$MISSES" ] || cut -f 2- "$MISSES"
    return 0
}

cmd_on() {
    if [ -e "$MISSES" ]; then mv "$MISSES" "$DIR/misses-until-$(now).tsv" || return 1; fi
    rm -f "$OFF" || return 1
    echo "the UI selection is on; the misses so far are in $DIR"
}

self_test() {
    local tmp here fails=0 out rc base day=86400 run
    here="$(cd "$SCRIPT_DIR/.." && pwd)"
    tmp="$(mktemp -d)" && tmp="$(cd "$tmp" && pwd -P)" || return 1
    trap 'rm -rf "$tmp"' RETURN
    unset GIT_DIR GIT_WORK_TREE
    # A small project of another kind: the platform `web`, its features Cart (PayFlow) and Search (SearchPage and PayFlow).
    local repo="$tmp/shop"
    mkdir -p "$repo/config/workflow" "$repo/app/cart" "$repo/app/search" "$repo/e2e/tests/cart" "$repo/e2e/tests/load"
    cp "$here/scripts/classify-changes-fixtures/rules/one-platform/project.json" "$repo/config/workflow/"
    cp "$here/scripts/classify-changes-fixtures/rules/one-platform/scope.json" "$repo/config/workflow/scope.json"
    for run in Smoke SearchPage cart/PayFlow load/Peak; do echo "class ${run##*/} {}" > "$repo/e2e/tests/$run.spec.ts"; done
    git init -q -b main "$repo"
    git -C "$repo" config user.email t@example.invalid; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
    save() { echo "$2" >> "$repo/$1"; git -C "$repo" add -A && git -C "$repo" commit -q -m "$2"; }
    fail_log() { local c; for c in "$@"; do echo "Test Case '-[e2e.$c test_a]' failed (1.0 seconds)."; done > "$tmp/log"; echo "Test Case '-[e2e.Smoke test_b]' passed (1.0 seconds)." >> "$tmp/log"; }
    t() { # name wanted-exit wanted-fragment command...
        local name="$1" want="$2" frag="$3"
        shift 3
        out="$(cd "$repo" && "$@" 2>&1)"; rc=$?
        if [ "$rc" -eq "$want" ] && grep -qF -- "$frag" <<< "$out"; then echo "ok   $name (exit $rc)"
        else echo "FAIL $name: wanted exit $want and \"$frag\", got $rc: $out"; fails=$((fails + 1)); fi
    }
    export WF_UI_SELECTION_DIR="$tmp/state" WF_TEST_NOW=2000000000
    save app/a.ts "base"
    base="$(git -C "$repo" rev-parse HEAD)"
    t "nothing recorded: allowed" 0 ALLOWED "$SELF" --allowed
    save app/cart/a.ts "cart change (#7)"
    fail_log SearchPage
    t "a class that the pull request left out is a miss" 0 "missed by the selection: e2e/SearchPage, left out by #7" "$SELF" --record --platform web --log "$tmp/log" --since "$base"
    t "one miss: still allowed" 0 ALLOWED "$SELF" --allowed
    t "the same class and pull request again is no second miss" 0 "no new miss of the selection" "$SELF" --record --platform web --log "$tmp/log" --since "$base"
    fail_log PayFlow
    t "a class that ran for the pull request is no miss" 0 "no new miss of the selection" "$SELF" --record --platform web --log "$tmp/log" --since "$base"
    save app/a.ts "a change that ran everything (#8)"
    fail_log SearchPage
    base="$(git -C "$repo" rev-parse HEAD~1)"
    t "a pull request that ran everything left nothing out" 0 "no new miss of the selection" "$SELF" --record --platform web --log "$tmp/log" --since "$base"
    git -C "$repo" switch -q -c epic && save app/cart/b.ts "an epic's work" && git -C "$repo" switch -q main && git -C "$repo" merge -q --no-ff -m "Epic (#9)" epic
    t "an epic's merge commit ran everything" 0 "no new miss of the selection" "$SELF" --record --platform web --log "$tmp/log" --since "$base"
    : > "$tmp/log"
    t "a log without a failed test is not known" 2 "UNKNOWN whether the selection missed something" "$SELF" --record --platform web --log "$tmp/log" --since "$base"
    fail_log SearchPage
    t "no last green run is not known" 2 "the commits since the last green run cannot be read" "$SELF" --record --platform web --log "$tmp/log" --since ""
    t "another platform has no selection" 0 "nothing can be missed" "$SELF" --record --platform desk --log "$tmp/log" --since "$base"
    base="$(git -C "$repo" rev-parse HEAD)"
    save app/cart/c.ts "without a number"
    WF_TEST_NOW=$((2000000000 + 31 * day))
    t "a commit without a number is named by its SHA" 0 "left out by $(git -C "$repo" rev-parse --short=8 HEAD)" "$SELF" --record --platform web --log "$tmp/log" --since "$base"
    t "two misses that are 31 days apart: allowed" 0 ALLOWED "$SELF" --allowed
    save app/cart/d.ts "another cart change (#10)"
    WF_TEST_NOW=$((2000000000 + 40 * day))
    t "the second miss within 30 days switches the selection off" 0 "switched OFF until the owner decides: 2 misses in 30 days" "$SELF" --record --platform web --log "$tmp/log" --since "$(git -C "$repo" rev-parse HEAD~1)"
    t "off: not allowed" 3 "OFF 2 misses in 30 days" "$SELF" --allowed
    WF_TEST_NOW=$((2000000000 + 400 * day))
    t "off stays off however much time passes" 3 OFF "$SELF" --allowed
    t "--status says so" 0 "UI selection: OFF 2 misses" "$SELF" --status
    t "--on switches it on again" 0 "the UI selection is on" "$SELF" --on
    t "on: allowed" 0 "misses in the last 30 days: 0" "$SELF" --status
    git -C "$repo" show HEAD:config/workflow/scope.json | sed '/"platform": "web",/d' > "$tmp/old-rules"
    base="$(git -C "$repo" rev-parse HEAD)"
    cp "$tmp/old-rules" "$repo/config/workflow/scope.json"; save app/cart/e.ts "before the selection (#11)"
    git -C "$repo" show HEAD~1:config/workflow/scope.json > "$repo/config/workflow/scope.json"; save docs.md "the selection comes (#12)"
    t "a commit whose rules had no selection ran everything" 0 "no new miss of the selection" "$SELF" --record --platform web --log "$tmp/log" --since "$base"
    base="$(git -C "$repo" rev-parse HEAD)"
    cp "$repo/config/workflow/scope.json" "$tmp/good-rules"
    echo '{' > "$repo/config/workflow/scope.json"; save app/cart/f.ts "broken rules (#13)"
    t "rules of HEAD that cannot be read: not known" 2 "the rules of HEAD" "$SELF" --record --platform web --log "$tmp/log" --since "$base"
    cp "$tmp/good-rules" "$repo/config/workflow/scope.json"; save docs.md "the rules are back (#14)"
    t "rules of a commit that cannot be read: not known" 2 "the rules of $(git -C "$repo" rev-parse --short=8 HEAD~1) cannot be read" "$SELF" --record --platform web --log "$tmp/log" --since "$base"
    mkdir -p "$tmp/copy/lib" && cp "$SELF" "$tmp/copy/" && cp "$SCRIPT_DIR"/lib/* "$tmp/copy/lib/"
    printf '#!/usr/bin/env bash\nexit 2\n' > "$tmp/copy/classify-changes.sh"; chmod +x "$tmp/copy/classify-changes.sh"
    t "a classifier without an answer: not known" 2 "cannot be classified" "$tmp/copy/ui-selection-misses.sh" --record --platform web --log "$tmp/log" --since "$(git -C "$repo" rev-parse HEAD~1)"
    echo garbage > "$tmp/state/misses.tsv"
    t "records that cannot be read: not allowed" 2 "UNKNOWN" "$SELF" --allowed
    echo '{' > "$repo/config/workflow/project.json"
    t "settings that cannot be read: not allowed" 2 "UNKNOWN the project's settings" "$SELF" --allowed
    if [ "$fails" -eq 0 ]; then echo "ui-selection-misses self-test: all cases passed"; return 0; fi
    echo "ui-selection-misses self-test: $fails case(s) failed" >&2
    return 1
}

case "${1:-}" in --record | --allowed | --status | --on) read_settings ;; esac
case "${1:-}" in
    --record) shift; cmd_record "$@" ;;
    --allowed) cmd_allowed ;;
    --status) cmd_status ;;
    --on) cmd_on ;;
    --self-test) self_test ;;
    *) usage ;;
esac
