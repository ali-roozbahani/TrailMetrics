#!/usr/bin/env bash
# Gate wiring: is every cheap check of the gate still connected? For every step of the gate's groups (a) repo checks and
# (b) static checks, self-tests included, this plants one violation in a scratch copy, runs the gate's --static there with
# only that step really executed, and requires that the gate stops at that step and exits non-zero. A check whose command
# became a no-op, whose failure is swallowed or whose step is gone passes every other test, because a tree without a
# violation is green either way.
#
#   scripts/checks/gate-wiring.sh               the checkout this script is in (uncommitted and untracked files included)
#   scripts/checks/gate-wiring.sh --self-test   the cases below, on a small project with a gate of its own; seconds, no build
#   --root <dir>, --table <file>                another project and its violations (the self-test)
#
# It fails when the clean copy is not green, when the gate passed or stopped at another step, when the step's log does not
# show the planted violation (`evidence`), when a step of (a) or (b) has no violation in the table (a new check cannot be
# added without one) and when a step of the table is gone from the gate.
#
# The clean copy runs every step of the table for real, except the slow ones (`build` in the table, a build tool) and the
# self-tests: those run only with their violation planted, so each build tool runs once. For a group of self-tests one
# listed script is replaced by one that fails; that a script is on a list at all is the gate's own list check.
#
# The gate is the copy's own scripts/pre-push-check.sh; only the body of gate_exec, the one place a step's command starts,
# is replaced: it records the step and runs the command only for the steps asked for. The copy is in a temporary
# directory, on a branch with a change on both platforms and in the shared code, so that the gate decides `full` and every
# static check is due.
# Runs under scripts/heavy-run.sh (it starts itself there unless the lock is held already), because the build tools run.
# Git-ignored files the build tools need (LINKED_FILES) are linked into the copy, never read.
#
# Last line: GATE_WIRING <ok|FAILED> <n> steps <seconds>s
# Exit: 0 every step is connected, 1 one is not, 2 it could not be run. Needs git, perl and what the steps need.
# Bash 3.2 compatible.
set -u

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
ROOT="$(cd "$(dirname "$SELF")/../.." && pwd)"
USAGE="usage: scripts/checks/gate-wiring.sh [--root <dir>] [--table <file>] | --self-test"

# --- the project's data -----------------------------------------------------------------------------------------------
# One line per step: <step><TAB><kind><TAB><operation><TAB><file><TAB><argument><TAB><evidence>
#   step       the gate's step name, or `@group <name>` for the self-tests of a group of scripts/checks/self-tests.sh
#   kind       `fast`, or `build` for a step that starts a build tool
#   operation  append   the argument (with \n) at the end of the file
#              create   the file with the argument as its content
#              script   the same, executable
#              replace  the first match of the Perl pattern before `=>` by the text after it
#              stub     (a group) a listed script replaced by one whose --self-test fails
#   evidence   an extended regular expression that the step's log has to match
VIOLATIONS="$(cat <<'TABLE'
board check	fast	append	BOARD.md	\n### Planted Slug\n	Planted Slug
roadmap links	fast	append	BOARD.md	\n### planted-link\n- Roadmap step: P99\n	'planted-link': Roadmap step 'P99' is not a step
protected paths	fast	append	.github/CODEOWNERS	!/planted/ @nobody\n	problem\(s\)
workflow config	fast	append	config/workflow/project.json	planted\n	project\.json: malformed JSON
workflow guard	fast	append	.github/workflows/ci.yml	# ${{ secrets.PLANTED }}\n	adds a reference to secrets
ci triggers	fast	create	.github/workflows/planted.yml	name: planted\non: push\njobs: {}\n	planted\.yml
no println	fast	create	domain/src/commonMain/kotlin/Planted.kt	fun planted() { println("x") }\n	Planted\.kt:1
swiftlint disable reason	fast	create	iosApp/Planted.swift	// swiftlint:disable:next force_try\n	Planted\.swift:1
ios version settings	fast	replace	iosApp/TrailMetrics.xcodeproj/project.pbxproj	(?<=MARKETING_VERSION = )[^;]+=>99.99	differs from
design tokens	fast	replace	design/tokens.json	(?<="light": ")#[0-9A-Fa-f]{6}=>#010203	010203
scripts index check	fast	script	scripts/planted.sh	#!/bin/bash\n	scripts/planted\.sh has no line
heavy scripts check	fast	append	settings.gradle.kts	\nval planted = "scripts/check-board.sh"\n	scripts/check-board\.sh is started by settings\.gradle\.kts
kover floors	fast	replace	config/kover-floors.properties	(?m)(?<==)\d+$=>1	floor lowered
ios coverage floors	fast	replace	config/ios-package-coverage-floors.properties	(?m)(?<==)\d+$=>1	floor lowered
room schema	fast	create	data/src/commonMain/kotlin/Planted.kt	fun planted() = "fallbackToDestructiveMigration"\n	fallbackToDestructiveMigration
neutral check	fast	append	.claude/agents/explorer.md	\nPlanted: the TrailMetrics app.\n	explorer\.md:[0-9]+: app name 'TrailMetrics'
self-test list check	fast	script	scripts/planted.sh	#!/bin/bash\nif [ "${1:-}" = "--self-test" ]; then exit 0; fi\n	scripts/planted\.sh has a --self-test
@group tooling	fast	stub	-	-	planted self-test failure
@group macos	fast	stub	-	-	planted self-test failure
swiftlint version	fast	replace	config/swiftlint.pin	(?<=version=)[0-9.]+=>0.0.1	the pinned version is 0\.0\.1
swiftlint	fast	create	iosApp/TrailMetrics/Planted.swift	let planted = try! String(contentsOfFile: "x", encoding: .utf8)\n	force_try
@group ios-swiftlint	fast	stub	-	-	planted self-test failure
android lint	build	create	androidApp/app/src/main/res/values-de/planted.xml	<resources><string name="planted">x</string></resources>\n	ExtraTranslation|MissingTranslation
detekt	build	create	domain/src/commonMain/kotlin/Planted.kt	class Planted {\n    lateinit var planted: String\n}\n	LateinitUsage
coverage verify (static)	build	replace	config/kover-floors.properties	(?m)^domain=\d+$=>domain=100	Rule violated: lines covered percentage is [0-9.]+, but expected minimum is 100
swift api dump (static)	build	replace	config/swift-api/TrailMetricsShared.h	(?m)^@interface=>@planted	The Swift-visible API differs from config/swift-api/TrailMetricsShared\.h
TABLE
)"
# The change that makes every static check due: one source file per platform and one of the shared code.
SCOPE_FILES="androidApp/app/src/main/kotlin/WiringScope.kt iosApp/TrailMetrics/WiringScope.swift shared/src/commonMain/kotlin/WiringScope.kt"
LINKED_FILES="local.properties"

# Names of the gate's own interface.
GATE=scripts/pre-push-check.sh
LOCK=scripts/heavy-run.sh
SELF_TEST_LISTS=scripts/checks/self-tests.sh
STATE_PREFIXES="TM_ WF_"

TAB="$(printf '\t')"
NL=$'\n'
PROBLEMS=0
STEPS=0
CLONE=""
WORK=""
STARTED=$SECONDS

problem() { echo "!! gate-wiring: $*"; PROBLEMS=$((PROBLEMS + 1)); }

# finish <ok|FAILED> <exit>: the last line and the end.
finish() { echo "GATE_WIRING $1 $STEPS steps $((SECONDS - STARTED))s"; exit "$2"; }
cannot() { echo "!! gate-wiring: could not run: $*"; finish FAILED 2; }

quiet_git() { # quiet_git <args>: git in the scratch copy, without the user's hooks, signing and maintenance
    git -C "$CLONE" -c user.name=gate-wiring -c user.email=gate-wiring@example.invalid -c commit.gpgsign=false \
        -c core.hooksPath=/dev/null -c gc.auto=0 -c maintenance.auto=false "$@"
}

commit_all() { quiet_git add -A && quiet_git commit -q --allow-empty -m "$1"; }

# make_copy: the working tree of $ROOT as a commit of a scratch clone, its gate with the recording gate_exec.
make_copy() {
    local sha file
    sha="$(git -C "$ROOT" rev-parse HEAD)" || return 1
    git clone -q --shared --no-checkout "$ROOT" "$CLONE" || return 1
    git -C "$CLONE" checkout -q -f --detach "$sha" || return 1
    git -C "$ROOT" diff --binary HEAD > "$WORK/uncommitted.patch" || return 1
    if [ -s "$WORK/uncommitted.patch" ]; then git -C "$CLONE" apply --whitespace=nowarn "$WORK/uncommitted.patch" || return 1; fi
    git -C "$ROOT" ls-files -o --exclude-standard -z > "$WORK/untracked" || return 1
    if [ -s "$WORK/untracked" ]; then
        (cd "$ROOT" && tar -cf - --null -T "$WORK/untracked") | (cd "$CLONE" && tar -xf -) || return 1
    fi
    [ "$(grep -c '^gate_exec() {$' "$CLONE/$GATE")" = 1 ] \
        || { echo "!! gate-wiring: $GATE has no single top-level gate_exec: its steps cannot be recorded"; return 1; }
    perl -0pi -e 's/^gate_exec\(\) \{\n.*?^\}\n/$ENV{WIRING_EXEC}/ms' "$CLONE/$GATE" || return 1
    commit_all "the working tree" || return 1
    quiet_git update-ref refs/remotes/origin/main HEAD || return 1
    quiet_git checkout -q -b chore/gate-wiring || return 1
    for file in $SCOPE_FILES; do
        mkdir -p "$CLONE/$(dirname "$file")" && printf '// gate wiring\n' > "$CLONE/$file" || return 1
    done
    commit_all "a change on both platforms and in the shared code" || return 1
    for file in $LINKED_FILES; do
        if [ -e "$ROOT/$file" ] && git -C "$ROOT" check-ignore -q "$file"; then ln -s "$ROOT/$file" "$CLONE/$file" || return 1; fi
    done
    SCOPE_COMMIT="$(quiet_git rev-parse HEAD)"
}

# shellcheck disable=SC2089,SC2090 # program text for perl, not a command line
# The recorder. WIRING_REAL holds the steps to execute, one per line; every other step is recorded and passes.
WIRING_EXEC='gate_exec() {
    printf "%s\t%s\n" "$GATE_CURRENT_STEP" "$(printf "%s" "$*" | tr "\n" " ")" >>"$WIRING_RECORD"
    if printf "%s\n" "$WIRING_REAL" | grep -qxF -- "$GATE_CURRENT_STEP"; then "$@"; else return 0; fi
}
'
export WIRING_EXEC

# run_static <steps to execute>: one --static run in the copy. Sets RC; output in $WORK/out, steps in $WORK/record.
run_static() {
    : > "$WORK/record"
    (cd "$CLONE" && WIRING_REAL="$1" WIRING_RECORD="$WORK/record" bash "$GATE" --static) > "$WORK/out" 2>&1 < /dev/null
    RC=$?
}

show_output() { tail -n "${1:-15}" "$WORK/out" | sed 's/^/!!     /'; }

# reset_copy: back to the commit without a violation (ignored build output stays, so a second build is short).
reset_copy() { quiet_git reset -q --hard "$SCOPE_COMMIT" && quiet_git clean -q -f -d; }

# group_tests <group>: the self-tests of a group, `<name><TAB><script>` each.
group_tests() { (cd "$CLONE" && "$SELF_TEST_LISTS" --list "$1" 2>/dev/null); }

# plant <operation> <file> <argument>: changes the copy and commits it; 1 when nothing changed.
plant() {
    local path="$CLONE/$2"
    case "$1" in
        append) [ -f "$path" ] && printf '%b' "$3" >> "$path" ;;
        create | script)
            [ ! -e "$path" ] && mkdir -p "$(dirname "$path")" && printf '%b' "$3" > "$path" \
                && { [ "$1" = create ] || chmod +x "$path"; } ;;
        replace)
            [ -f "$path" ] && WIRING_FROM="${3%%=>*}" WIRING_TO="${3#*=>}" \
                perl -0pi -e 's/$ENV{WIRING_FROM}/$ENV{WIRING_TO}/' "$path" ;;
        stub) printf '#!/bin/bash\necho "!! planted self-test failure"\nexit 1\n' > "$path" ;;
        *) echo "!! gate-wiring: unknown operation '$1'"; return 1 ;;
    esac || return 1
    [ -n "$(quiet_git status --porcelain)" ] || return 1
    commit_all "a planted violation"
}

# check_step <step> <operation> <file> <argument> <evidence>: plants, runs, judges.
check_step() {
    local step="$1" stopped log
    STEPS=$((STEPS + 1))
    if ! reset_copy || ! plant "$2" "$3" "$4"; then problem "$step: the violation could not be planted in $3"; return; fi
    run_static "$step"
    stopped="$(sed -n 's/^Gate stopped after "\(.*\)"\. Fix it.*/\1/p' "$WORK/out" | tail -n 1)"
    log="$(sed -n 's/^ *full log: //p' "$WORK/out" | tail -n 1)"
    if [ "$RC" = 0 ]; then
        problem "$step: the gate passed with a planted violation in $3"; show_output
    elif [ "$stopped" != "$step" ]; then
        problem "$step: the gate did not stop at this step but at '${stopped:-(none named)}' (exit $RC)"; show_output
    elif ! tail -n 1 "$WORK/out" | grep -qE '^STATIC_EXIT [1-9][0-9]* HEAD '; then
        problem "$step: the gate stopped but its last line is no failed STATIC_EXIT"; show_output 3
    elif [ ! -f "$log" ] || ! grep -qE -- "$5" "$log"; then
        problem "$step: it failed, but its log does not show the planted violation ($5)"; show_output 30
    else
        echo "ok   $step"
    fi
}

wiring() {
    local step kind operation file argument evidence real="" recorded known="" group name script tests
    WORK="$(cd "$(mktemp -d)" && pwd -P)" || cannot "no temporary directory"
    trap 'rm -rf -- "$WORK"' EXIT
    CLONE="$WORK/copy"
    make_copy || cannot "no scratch copy of $ROOT"
    for name in $STATE_PREFIXES; do export "${name}GATE_LOG_DIR=$WORK/logs"; done
    mkdir -p "$WORK/logs"

    # The clean copy: green, and the list of the steps there are.
    while IFS="$TAB" read -r step kind operation file argument evidence; do
        [ -n "$step" ] || continue
        [ -n "${evidence:-}" ] || cannot "a malformed line of the table: $step"
        case "$step" in @group*) continue ;; esac
        [ "$kind" = build ] || real="$real$step$NL"
    done <<< "$VIOLATIONS"
    run_static "$real"
    if [ "$RC" != 0 ] || ! tail -n 1 "$WORK/out" | grep -q '^STATIC_EXIT 0 HEAD '; then
        problem "the clean copy is not green (exit $RC), so no violation can be judged"; show_output 40
        finish FAILED 1
    fi
    echo "ok   the clean copy passes"
    recorded="$(cut -f1 "$WORK/record")"
    cut -f1,2 "$WORK/record" > "$WORK/clean-record"

    # Every violation of the table.
    while IFS="$TAB" read -r step kind operation file argument evidence; do
        [ -n "$step" ] || continue
        case "$step" in
            '@group '*)
                group="${step#@group }"
                tests="$(group_tests "$group")"
                [ -n "$tests" ] || { problem "$step: the group has no self-test"; continue; }
                known="$known$(printf '%s\n' "$tests" | cut -f1)$NL"
                name="$(printf '%s\n' "$tests" | tail -n 1 | cut -f1)"
                script="$(printf '%s\n' "$tests" | tail -n 1 | cut -f2)"
                if ! printf '%s\n' "$recorded" | grep -qxF -- "$name"; then problem "$step: the gate does not run its self-test '$name'"; continue; fi
                check_step "$name" stub "$script" - "$evidence" ;;
            *)
                known="$known$step$NL"
                if ! printf '%s\n' "$recorded" | grep -qxF -- "$step"; then problem "$step: the gate has no such step any more"; continue; fi
                check_step "$step" "$operation" "$file" "$argument" "$evidence" ;;
        esac
    done <<< "$VIOLATIONS"

    # Every step of the gate has one.
    while IFS= read -r step; do
        [ -n "$step" ] || continue
        printf '%s' "$known" | grep -qxF -- "$step" || problem "$step: a step of the gate with no planted violation; add one to the table in scripts/checks/gate-wiring.sh"
    done <<< "$(printf '%s\n' "$recorded" | sort -u)"

    if [ "$PROBLEMS" = 0 ]; then finish ok 0; fi
    finish FAILED 1
}

# --- self-test --------------------------------------------------------------------------------------------------------

# A gate with the interface this script relies on: gate_exec, the stop line, the log line and STATIC_EXIT. A check fails on
# a file that holds the word of its name.
self_test_project() { # self_test_project <dir>
    mkdir -p "$1/scripts/checks" && git init -q "$1" || return 1
    cat > "$1/$GATE" <<'GATE_TEXT'
#!/usr/bin/env bash
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 9
LOGS="$TM_GATE_LOG_DIR/run"; mkdir -p "$LOGS"
trap 'echo "STATIC_EXIT $? HEAD $(git rev-parse HEAD)"' EXIT
gate_exec() {
    "$@"
}
run_step() {
    GATE_CURRENT_STEP="$1"; shift
    gate_exec "$@" > "$LOGS/step.log" 2>&1 && { echo "  ok $GATE_CURRENT_STEP"; return 0; }
    echo "      full log: $LOGS/step.log"
    echo "Gate stopped after \"$GATE_CURRENT_STEP\". Fix it and run the gate again. Do not push."
    exit 1
}
run_step "word check" scripts/word.sh
run_step "slow check" scripts/slow.sh
while IFS="$(printf '\t')" read -r name script; do run_step "$name" "$script" --self-test; done <<< "$(scripts/checks/self-tests.sh --list tooling)"
GATE_TEXT
    printf '#!/bin/bash\n[ "$1 $2" = "--list tooling" ] && printf "first self-test\\tscripts/a.sh\\nsecond self-test\\tscripts/b.sh\\n"\n' > "$1/$SELF_TEST_LISTS"
    printf '#!/bin/bash\nif grep -n forbidden data.txt; then exit 1; fi\n' > "$1/scripts/word.sh"
    printf '#!/bin/bash\n[ ! -e slow.txt ] || { echo "slow.txt found"; exit 1; }\n' > "$1/scripts/slow.sh"
    printf '#!/bin/bash\nexit 0\n' | tee "$1/scripts/a.sh" > "$1/scripts/b.sh"
    printf 'fine\n' > "$1/data.txt"
    chmod +x "$1"/scripts/*.sh "$1"/scripts/checks/*.sh
    git -C "$1" add -A && git -C "$1" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -q -m one
}

self_test() {
    local tmp failed=0 out rc table good
    tmp="$(cd "$(mktemp -d)" && pwd -P)" || { echo "!! FAIL no temporary directory"; return 1; }
    # shellcheck disable=SC2064 # expanded now: tmp is local
    trap "rm -rf -- '$tmp'" EXIT
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
    table="$tmp/table"
    good="word check${TAB}fast${TAB}append${TAB}data.txt${TAB}forbidden\\n${TAB}forbidden${NL}slow check${TAB}build${TAB}create${TAB}slow.txt${TAB}x${TAB}slow.txt found${NL}@group tooling${TAB}fast${TAB}stub${TAB}-${TAB}-${TAB}planted self-test failure"
    # expect <name> <exit> <text> [<text>]: runs the project in $tmp/p with the table and looks for the texts.
    expect() {
        local name="$1" want="$2" text ok=1
        shift 2
        out="$(bash "$SELF" --root "$tmp/p" --table "$table" 2>&1)"; rc=$?
        [ "$rc" = "$want" ] || ok=0
        for text in "$@"; do case "$out" in *"$text"*) ;; *) ok=0 ;; esac; done
        if [ "$ok" = 1 ]; then echo "ok   $name"; else
            echo "!! FAIL $name: expected exit $want, got $rc"; printf '%s\n' "$out" | sed 's/^/!!     /'; failed=$((failed + 1)); fi
    }
    fresh() { rm -rf -- "$tmp/p"; self_test_project "$tmp/p" || { echo "!! FAIL no scratch project"; failed=$((failed + 1)); }; printf '%s\n' "$good" > "$table"; }

    fresh
    expect "a gate whose checks are connected is ok" 0 "GATE_WIRING ok 3 steps" "ok   second self-test"
    if [ -z "$(git -C "$tmp/p" status --porcelain)" ] && [ "$(git -C "$tmp/p" rev-list --all --count)" = 1 ]; then echo "ok   the project itself is untouched"; else echo "!! FAIL the project was changed"; failed=$((failed + 1)); fi
    fresh; perl -pi -e 's/^(run_step "word check") .*/$1 true/' "$tmp/p/$GATE"
    expect "a disconnected check is found, uncommitted too" 1 "word check: the gate passed with a planted violation" "GATE_WIRING FAILED"
    fresh; perl -pi -e 's/^(run_step "word check") .*/$1 bash -c "scripts\/word.sh || true"/' "$tmp/p/$GATE"
    expect "a swallowed failure is found" 1 "word check: the gate passed with a planted violation"
    fresh; perl -pi -e 's/^run_step "slow check".*\n//' "$tmp/p/$GATE"
    expect "a step that is gone is found" 1 "slow check: the gate has no such step any more"
    fresh; perl -pi -e 's/^(run_step "slow check".*)/$1\nrun_step "new check" true/' "$tmp/p/$GATE"
    expect "a new step without a violation is found" 1 "new check: a step of the gate with no planted violation"
    fresh; printf 'echo forbidden elsewhere >&2; exit 3\n' >> "$tmp/p/scripts/word.sh"
    expect "a clean copy that is red is no basis" 1 "the clean copy is not green"
    fresh; perl -pi -e 's/forbidden$/another reason/ if /^word check/' "$table"
    expect "a failure for another reason does not count" 1 "word check: it failed, but its log does not show the planted violation"
    fresh; perl -pi -e 's/^while .*--self-test; done.*\n//' "$tmp/p/$GATE"
    expect "a group of self-tests that does not run is found" 1 "@group tooling: the gate does not run its self-test"
    fresh; perl -pi -e 's/data\.txt/missing.txt/ if /^word check/' "$table"
    expect "a violation that cannot be planted is a failure" 1 "word check: the violation could not be planted"
    fresh; perl -pi -e 's/^gate_exec\(\)/other_exec()/' "$tmp/p/$GATE"
    expect "a gate without gate_exec is an error" 2 "no single top-level gate_exec"
    if [ "$failed" = 0 ]; then echo "gate-wiring self-test: all passed"; return 0; fi
    echo "!! gate-wiring self-test: $failed FAILED"
    return 1
}

TABLE_FILE=""
OTHER_ROOT=false
ARGS=("$@")
while [ $# -gt 0 ]; do
    case "$1" in
        --self-test) [ $# = 1 ] && [ "${#ARGS[@]}" = 1 ] || { echo "$USAGE" >&2; exit 2; }; self_test; exit $? ;;
        --root) [ $# -ge 2 ] || { echo "$USAGE" >&2; exit 2; }; ROOT="$(cd "$2" && pwd -P)" || exit 2; OTHER_ROOT=true; shift 2 ;;
        --table) [ $# -ge 2 ] || { echo "$USAGE" >&2; exit 2; }; TABLE_FILE="$2"; shift 2 ;;
        *) echo "$USAGE" >&2; exit 2 ;;
    esac
done
if [ -n "$TABLE_FILE" ]; then VIOLATIONS="$(cat -- "$TABLE_FILE")" || exit 2; fi

# The lock: another project (the self-test) starts nothing heavy and needs none.
if [ "$OTHER_ROOT" = false ]; then
    HELD=false
    for prefix in $STATE_PREFIXES; do
        eval "holder=\${${prefix}HEAVY_RUN_HELD:-}"
        # shellcheck disable=SC2154 # set by the eval above
        case "$holder" in '' | *[!0-9]*) ;; *) kill -0 "$holder" 2>/dev/null && HELD=true ;; esac
    done
    if [ "$HELD" = false ]; then exec "$ROOT/$LOCK" "$SELF" ${ARGS[@]+"${ARGS[@]}"}; fi
fi
wiring
