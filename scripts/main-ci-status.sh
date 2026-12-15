#!/bin/bash
# Prints the result of the CI runs that `push`es to `main` started (tm-pr-workflow, "Before starting").
# Nobody else reads them: a PR is green before the merge, and `main` can still be red after it,
# also after a merge the agent did not make.
#
#   scripts/main-ci-status.sh                 the latest completed `push` run of ci.yml on main
#   scripts/main-ci-status.sh --recent <n>    the last n (1 to 20) push runs, newest first (below)
#   scripts/main-ci-status.sh --ack <run id>  record that a red run is accepted (below)
#   scripts/main-ci-status.sh --self-test
#
# Reads only through REST (`gh api` GET); `origin/main`'s head is read
# from the local ref, so run `git fetch origin` first. It never cancels or re-runs anything.
#
# The project is the repository of the current directory. Its settings (config/workflow/project.json, read with
# scripts/lib/project-config.sh) give the platforms with the full name of each one's build job (`platforms`,
# `ci_build_job`) and the folder of the acknowledged run (`state_dir`). Settings that are needed and cannot be read are
# MAIN_UNKNOWN (exit 4) with the reason, before any call of `gh`: never green.
#
# Output: a line `run <id> <sha> <conclusion> <url>`, a line `failed jobs: <names>` for a red run,
# a line `of head` (the run is the one of origin/main's head), then one summary line and the exit
# code. When head has no completed run (not started yet or still running), the line
# `latest completed: run <id> <sha> <conclusion> (OLDER than head <sha>)` precedes MAIN_RUNNING:
#   MAIN_GREEN <sha>                       the run of the commit concluded success, and its build
#                                          jobs ran (a full run)                                exit 0
#   MAIN_GREEN <sha> light                 the run concluded success with its build jobs skipped
#                                          (a light run, below): nothing broke, and it verifies
#                                          no earlier commit                                   exit 0
#   MAIN_GREEN <sha> <id>-only             the run concluded success with the build job of one platform run (<id>: its
#                                          id in the settings, so android-only or ios-only) and every other skipped (a
#                                          one-platform run, below)                            exit 0
#   MAIN_GREEN <sha> partial               only with three or more platforms: the build jobs of more than one of them
#                                          ran, not all (below)                                exit 0
#   MAIN_GREEN <sha> no-platforms          the project has no platform, so no build job (below)  exit 0
#   MAIN_RED <sha> <failed jobs>           failure, timed_out or startup_failure               exit 1
#   MAIN_RUNNING <sha>                     the commit's run is queued or in progress, or no
#                                          run exists yet (a push run appears a few seconds
#                                          after the merge); an older result is printed above  exit 3
#   MAIN_UNVERIFIED <sha> <what verifies it>
#                                          the commit's only push run was cancelled: it is
#                                          neither green nor red, and nothing re-runs main.
#                                          The line names what verifies the commit instead: a
#                                          green local full UI run on that commit (`scripts/
#                                          main-ui-run.sh --status`), or the next push run of
#                                          main that is full and green (a later full run tests
#                                          a tree that holds it; a light or one-platform run
#                                          does not)                                           exit 5
#   MAIN_UNKNOWN <reason>                  a failed `gh` call, unreadable data, a conclusion
#                                          that is none of the above (skipped, neutral, ...)   exit 4
# The commit is origin/main's head. A usage error exits 2.
#
# --recent <n> prints one line per run, newest first, then a summary line:
#   <run id> <merge SHA> <#PR|-> <conclusion|running> [full|light|<id>-only|partial|no-platforms] [failed: <job names>]
#   RECENT green=<n> light=<n> one-platform=<n> red=<n> running=<n> unverified=<n> unacknowledged-red=<n>[ other-green=<n>]
# The PR number is the `(#N)` that ends the commit subject (first line of the head commit message; the run title is cut short), `-` when there is none. A red run is
# failure, timed_out or startup_failure (its failed jobs are read); a run that is not completed is
# `running`; a cancelled run is `unverified` until a newer FULL run of main is green (the line says `cancelled
# unverified`, or `cancelled verified-by <run id>` once one is); another conclusion (skipped, ...) is printed and counted
# nowhere.
# Light and full (owner decision of 2026-12-07): a push run is classified like a pull request
# (scripts/classify-changes.sh --github), and a light one skips the platforms' build jobs. A green run is
# `success full` when the build jobs of all platforms succeeded and `success light` when
# all were skipped, read from its jobs, each found by its full name. One platform (owner decision of 2026-12-08): a full push whose files can affect
# one platform only runs that platform's build job alone (classify-changes.sh, "CI platform"); its green run is
# `success <id>-only` (that platform's job succeeded, every other was skipped). A job that is missing or there twice, any
# other conclusion, or a jobs read that fails, is MAIN_UNKNOWN (exit 4), so a run is never taken for full by mistake. `green=`
# counts the full green runs, `light=` the light ones and `one-platform=` the `<id>-only` ones.
# Other projects: with one platform its green run is full or light. With three or more, a run in which several jobs
# succeeded and the others were skipped is `partial`. A project without platforms has no build job to tell a full run by: its green run is
# `no-platforms`, never full. `other-green=` counts these two kinds and is printed only when there is one. They are treated as
# a one-platform run is: nothing broke, and they verify no cancelled run. A light
# or one-platform run is green for "nothing broke" (exit 0 when it is the newest), but it is not a full green run: it
# does not verify an older cancelled run and it is not the "later green push run" of the red-run acknowledgement
# (below). In a flake count a run counts for a platform's job when that job ran and was green: a full run, or the
# one-platform run of that platform; a light run counts for neither (tm-pr-workflow, flake-log.md). The exit code is that of the newest run (0 green, 1 red, 3 running, 5 unverified, 4 for another conclusion,
# no run, or any failed or unreadable `gh` read). A red run is unacknowledged when its id is above the stored
# acknowledged id.
#
# --ack <run id> stores the run id in <state_dir>/main-ci-ack (outside the repo, created when
# missing, one per project; MAIN_CI_ACK_FILE replaces the path, for the self-test) and prints `ACK <stored id>`. It
# never lowers the stored id. Every red run at or below the stored id counts as acknowledged, so one
# --ack acknowledges all of them, not only <run id>. A reason to call it is the owner's "go on" after a red
# run, or the one case the agent acknowledges itself (tm-pr-workflow, "Before starting"): the failed job's
# annotation says "The job was not acquired by Runner of type hosted", that job ran no step, and a later
# green run of main or a green full UI run is on a commit that contains the red run's commit. That case
# allows --ack <run id> only when every unacknowledged red run at or below <run id> is of this kind. "A later green run
# of main" means a full one (`success full`): a light run built nothing, and a one-platform run built one platform. The
# script does not check the three facts; the caller reads them.
# Environment: MAIN_CI_STATUS_HEAD (a 40-hex SHA) replaces the local ref, for the self-test.
#
# --self-test runs every case in scripts/main-ci-status-fixtures/ against a fake `gh` (no network):
# a case directory holds `arg` (the arguments), `head` (origin/main's head), runs.json (the run list),
# jobs-<run id>.json (the jobs of a run), `expected` (the output), `expected-exit`, `ack` (the stored
# acknowledged id, when the case has one), and `gh-fail` for a `gh` that always fails or
# `gh-fail-jobs` for a `gh` that fails only on the jobs read. Each case runs in a scratch project with the settings
# `project.json` of the case, or else those of the fixtures folder.
# Bash 3.2 compatible.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SELF="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
FIXTURES="$SCRIPT_DIR/main-ci-status-fixtures"
READER="$SCRIPT_DIR/lib/project-config.sh"
USAGE="usage: scripts/main-ci-status.sh [--recent <n (1-20)> | --ack <run id>] | --self-test"
ACK_FILE="${MAIN_CI_ACK_FILE:-}"
PLATFORMS=""    # the settings' platforms, one per line: <id><TAB><label><TAB><build job>
KINDS=""        # the kinds a green run of this project can have, as the reason of an unknown one names them

unknown() {
    echo "MAIN_UNKNOWN $1"
    exit 4
}

# read_settings: sets ACK_FILE (unless the environment named it), PLATFORMS and KINDS, or ends with MAIN_UNKNOWN. Called in the
# script's own shell, like run_kind.
read_settings() {
    local why state id rest ids="" count=0
    # shellcheck source=/dev/null
    if ! { [ -f "$READER" ] && . "$READER" && project_config_load && state="$(project_config_get state_dir)" \
        && PLATFORMS="$(project_config_platforms)"; } 2>/dev/null; then
        why="${PROJECT_CONFIG_REASON:-$READER cannot be read}"
        unknown "the project's settings (config/workflow/project.json) cannot be used: ${why#config/workflow/project.json: }"
    fi
    ACK_FILE="${ACK_FILE:-$state/main-ci-ack}"
    while IFS=$'\t' read -r id rest; do
        [ -n "$id" ] || continue
        count=$((count + 1))
        ids="$ids, $id-only"
    done <<< "$PLATFORMS"
    [ "$count" -gt 1 ] || ids=""
    [ "$count" -lt 3 ] || ids="$ids, partial"
    KINDS="full, light$ids"
    KINDS="${KINDS%, *} or ${KINDS##*, }"
}

# run_kind <run id>: sets KIND from the run's jobs, each platform's build job found by its full name: `full` (all
# succeeded), `light` (all skipped), `<id>-only` (one succeeded, the others skipped), `partial` (several succeeded, the others skipped) or
# `no-platforms` (the settings have none).
# Anything else ends the script with MAIN_UNKNOWN. Called in the script's own shell (never in $(...)), so that unknown
# exits it.
run_kind() {
    gh api "repos/{owner}/{repo}/actions/runs/$1/jobs?per_page=100" > "$D/kind.json" 2>/dev/null \
        || unknown "gh api failed reading the jobs of run $1"
    jq -e '.jobs | type == "array"' "$D/kind.json" > /dev/null 2>&1 || unknown "the job list of run $1 is not readable"
    KIND="$(jq -r --arg platforms "$PLATFORMS" '.jobs as $jobs
        | [$platforms | split("\n")[] | select(. != "") | split("\t") | {id: .[0], job: .[2]}
           | .job as $name | .found = [$jobs[] | select(.name == $name) | .conclusion]] as $all
        | [$all[] | select(.found == ["success"])] as $ran
        | [$all[] | select(.found == ["skipped"])] as $skipped
        | if ($all | length) == 0 then "no-platforms"
          elif ($ran | length) + ($skipped | length) != ($all | length) then "-"
          elif ($skipped | length) == 0 then "full"
          elif ($ran | length) == 0 then "light"
          elif ($ran | length) == 1 then $ran[0].id + "-only"
          else "partial" end' \
        "$D/kind.json" 2>/dev/null)"
    case "$KIND" in
        full | light | partial | no-platforms | ?*-only) ;;
        *) unknown "run $1 concluded success, but its build jobs are not one of $KINDS: the kind is not known" ;;
    esac
}

self_test() {
    local failed=0 dir name expected expected_exit actual code T settings
    T="$(mktemp -d)"
    trap 'rm -rf "$T"' EXIT
    # Every case runs in this scratch project, with the settings of the case or of the fixtures folder.
    unset GIT_DIR GIT_WORK_TREE
    settings="$T/project/config/workflow/project.json"
    mkdir -p "$(dirname "$settings")" && git init -q "$T/project" && cd "$T/project" || exit 1
    for dir in "$FIXTURES"/*/; do
        name="$(basename "$dir")"
        if [ -e "$dir/project.json" ]; then cp "$dir/project.json" "$settings"; else cp "$FIXTURES/project.json" "$settings"; fi
        expected="$(cat "$dir/expected")"
        expected_exit="$(cat "$dir/expected-exit")"
        rm -f "$T/ack"
        [ -e "$dir/ack" ] && cp "$dir/ack" "$T/ack"
        actual="$(PATH="$FIXTURES:$PATH" FAKE_GH_DIR="$dir" MAIN_CI_STATUS_HEAD="$(cat "$dir/head")" MAIN_CI_ACK_FILE="$T/ack" \
            "$SELF" $(cat "$dir/arg") 2>/dev/null)"
        code=$?
        if [ "$actual" = "$expected" ] && [ "$code" = "$expected_exit" ]; then
            echo "ok   $name (exit $code)"
        else
            echo "FAIL $name: expected exit $expected_exit and"
            echo "$expected" | sed 's/^/       /'
            echo "     got exit $code and"
            echo "$actual" | sed 's/^/       /'
            failed=1
        fi
    done
    # usage errors exit 2
    "$SELF" abc > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL an unknown argument does not exit 2"; failed=1; }
    "$SELF" --sha aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL the removed --sha does not exit 2"; failed=1; }
    "$SELF" extra > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL an extra argument does not exit 2"; failed=1; }
    "$SELF" --recent > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL --recent without a value does not exit 2"; failed=1; }
    "$SELF" --recent 0 > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL --recent 0 does not exit 2"; failed=1; }
    "$SELF" --recent 21 > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL --recent 21 does not exit 2"; failed=1; }
    "$SELF" --recent x > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL --recent with a non-number does not exit 2"; failed=1; }
    "$SELF" --recent 5 extra > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL --recent with an extra argument does not exit 2"; failed=1; }
    "$SELF" --ack > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL --ack without a value does not exit 2"; failed=1; }
    "$SELF" --ack x > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL --ack with a non-number does not exit 2"; failed=1; }
    # One stored id acknowledges every red run at or below it, not only that run (fixture
    # recent-ack-covers-every-lower-red: ack 44 leaves only run 45 unacknowledged). The agent's own --ack for a
    # runner-not-acquired run (tm-pr-workflow, "Before starting") is therefore allowed only when every
    # unacknowledged red run up to that id is of that kind.
    # --ack creates the file (and its directory), raises the id and never lowers it
    local ack="$T/sub/ack" out
    out="$(MAIN_CI_ACK_FILE="$ack" "$SELF" --ack 50 2>&1)"
    [ "$out" = "ACK 50" ] && [ "$(cat "$ack")" = "50" ] || { echo "FAIL --ack 50 on a missing file: $out"; failed=1; }
    out="$(MAIN_CI_ACK_FILE="$ack" "$SELF" --ack 40 2>&1)"
    [ "$out" = "ACK 50" ] && [ "$(cat "$ack")" = "50" ] || { echo "FAIL --ack 40 lowered the stored id: $out"; failed=1; }
    out="$(MAIN_CI_ACK_FILE="$ack" "$SELF" --ack 60 2>&1)"
    [ "$out" = "ACK 60" ] && [ "$(cat "$ack")" = "60" ] || { echo "FAIL --ack 60 did not raise the stored id: $out"; failed=1; }
    # Without MAIN_CI_ACK_FILE the id is stored in the settings' state folder, and read from there by --recent.
    sed 's#"/srv/demo-state"#"~/demo-state"#' "$SCRIPT_DIR/check-workflow-config-fixtures/project/project.json" > "$settings"
    out="$(env -u MAIN_CI_ACK_FILE HOME="$T/home" "$SELF" --ack 70 2>&1)"
    if [ "$out" = "ACK 70" ] && [ "$(cat "$T/home/demo-state/main-ci-ack")" = 70 ] && [ "$(ls "$T/home")" = demo-state ]; then
        echo "ok   --ack stores the id in the settings' state folder"; else echo "FAIL --ack with the settings' folder: $out"; failed=1; fi
    # Settings that cannot be read: MAIN_UNKNOWN (exit 4) with the file's name for every form, and nothing is stored.
    local broken args
    for broken in missing empty malformed; do
        case "$broken" in missing) rm -f "$settings" ;; empty) : > "$settings" ;; malformed) echo '{' > "$settings" ;; esac
        for args in "" "--recent 5" "--ack 80"; do
            # shellcheck disable=SC2086 # the words of one command
            out="$(env -u MAIN_CI_ACK_FILE HOME="$T/home" PATH="$FIXTURES:$PATH" FAKE_GH_DIR="$FIXTURES/head-green" \
                MAIN_CI_STATUS_HEAD="$(cat "$FIXTURES/head-green/head")" "$SELF" $args 2>&1)"; code=$?
            case "$code $out" in
                "4 MAIN_UNKNOWN "*"(config/workflow/project.json) cannot be used"*) echo "ok   settings $broken: '$args' is MAIN_UNKNOWN" ;;
                *) echo "FAIL settings $broken: '$args': exit $code, $out"; failed=1 ;;
            esac
        done
    done
    [ "$(cat "$T/home/demo-state/main-ci-ack")" = 70 ] || { echo "FAIL --ack with broken settings changed the stored id"; failed=1; }
    if [ "$failed" = 0 ]; then echo "main-ci-status: self-test passed"; else echo "main-ci-status: self-test FAILED"; fi
    exit "$failed"
}

if [ "${1:-}" = "--self-test" ] && [ "$#" = 1 ]; then
    self_test
fi

RECENT=""
if [ "$#" = 0 ]; then
    :
elif [ "$#" = 2 ] && [ "$1" = "--ack" ] && [[ "$2" =~ ^[0-9]+$ ]]; then
    ID="$((10#$2))"
    [ -n "$ACK_FILE" ] || read_settings
    OLD=0
    if [ -s "$ACK_FILE" ]; then
        OLD="$(tr -d '[:space:]' < "$ACK_FILE")"
        [[ "$OLD" =~ ^[0-9]+$ ]] || unknown "$ACK_FILE does not hold a run id"
    fi
    if [ "$ID" -gt "$((10#$OLD))" ]; then
        mkdir -p "$(dirname "$ACK_FILE")" && echo "$ID" > "$ACK_FILE" || unknown "cannot write $ACK_FILE"
        echo "ACK $ID"
    else
        echo "ACK $((10#$OLD))"
    fi
    exit 0
elif [ "$#" = 2 ] && [ "$1" = "--recent" ] && [[ "$2" =~ ^[0-9]+$ ]] && [ "$((10#$2))" -ge 1 ] && [ "$((10#$2))" -le 20 ]; then
    RECENT="$((10#$2))"
else
    echo "$USAGE" >&2
    exit 2
fi
for tool in gh jq git; do
    command -v "$tool" >/dev/null 2>&1 || unknown "$tool is not installed"
done
read_settings

HEAD_SHA="${MAIN_CI_STATUS_HEAD:-$(git rev-parse --verify -q origin/main 2>/dev/null)}"
[[ "$HEAD_SHA" =~ ^[0-9a-f]{40}$ ]] || unknown "origin/main is not readable"
WANT="$HEAD_SHA"

D="$(mktemp -d)"
trap 'rm -rf "$D"' EXIT
gh api "repos/{owner}/{repo}/actions/workflows/ci.yml/runs?branch=main&event=push&per_page=100" > "$D/runs.json" 2>/dev/null \
    || unknown "gh api failed reading the runs of ci.yml"
jq -e '.workflow_runs | type == "array"' "$D/runs.json" > /dev/null 2>&1 || unknown "the run list is not readable"

if [ -n "$RECENT" ]; then
    ACKED=0
    if [ -s "$ACK_FILE" ]; then
        ACKED="$(tr -d '[:space:]' < "$ACK_FILE")"
        [[ "$ACKED" =~ ^[0-9]+$ ]] || unknown "$ACK_FILE does not hold a run id"
        ACKED="$((10#$ACKED))"
    fi
    ROWS="$(jq -r --argjson n "$RECENT" '[.workflow_runs[]] | sort_by(.id) | reverse | .[0:$n][]
        | [.id, .head_sha,
           ((((.head_commit.message // "") | split("\n")[0] | [match("\\(#([0-9]+)\\)\\s*$").captures[0].string] | .[0]) // "-")),
           (if .status != "completed" then "running" else (.conclusion // "-") end)] | @tsv' "$D/runs.json")" \
        || unknown "the run list is not readable"
    [ -n "$ROWS" ] || unknown "no push run of ci.yml on main"
    GREEN=0 LIGHT=0 ONE=0 OTHER=0 RED=0 RUNNING=0 UNVER=0 UNACK=0 FIRST="" NEWER_GREEN=""
    while IFS=$'\t' read -r RID RSHA RPR RCONC; do
        [[ "$RID" =~ ^[0-9]+$ && "$RSHA" =~ ^[0-9a-f]{40}$ ]] || unknown "a run of the list is not readable"
        [ -n "$FIRST" ] || FIRST="$RCONC"
        PRTXT="-"; [ "$RPR" = "-" ] || PRTXT="#$RPR"
        case "$RCONC" in
            success)
                run_kind "$RID"
                case "$KIND" in
                    full) GREEN=$((GREEN + 1)); [ -n "$NEWER_GREEN" ] || NEWER_GREEN="$RID" ;;
                    light) LIGHT=$((LIGHT + 1)) ;;
                    partial | no-platforms) OTHER=$((OTHER + 1)) ;;
                    *) ONE=$((ONE + 1)) ;;
                esac
                echo "$RID $RSHA $PRTXT success $KIND"
                ;;
            cancelled)
                # The rows are newest first: NEWER_GREEN is the newest full green run above this one, if any (a light
                # run built nothing and a one-platform run one platform, so neither verifies it; nor does a partial or a
                # no-platforms one).
                if [ -n "$NEWER_GREEN" ]; then
                    echo "$RID $RSHA $PRTXT cancelled verified-by $NEWER_GREEN"
                else
                    UNVER=$((UNVER + 1))
                    echo "$RID $RSHA $PRTXT cancelled unverified"
                fi
                ;;
            running) RUNNING=$((RUNNING + 1)); echo "$RID $RSHA $PRTXT running" ;;
            failure | timed_out | startup_failure)
                gh api "repos/{owner}/{repo}/actions/runs/$RID/jobs?per_page=100" > "$D/jobs.json" 2>/dev/null \
                    || unknown "gh api failed reading the jobs of run $RID"
                jq -e '.jobs | type == "array"' "$D/jobs.json" > /dev/null 2>&1 || unknown "the job list of run $RID is not readable"
                NAMES="$(jq -r '[.jobs[] | select(.conclusion as $c | ["success", "skipped"] | index($c) | not) | .name] | join("; ")' "$D/jobs.json")"
                RED=$((RED + 1))
                [ "$RID" -gt "$ACKED" ] && UNACK=$((UNACK + 1))
                echo "$RID $RSHA $PRTXT $RCONC failed: ${NAMES:-(none listed)}"
                ;;
            *) echo "$RID $RSHA $PRTXT $RCONC" ;;
        esac
    done <<< "$ROWS"
    echo "RECENT green=$GREEN light=$LIGHT one-platform=$ONE red=$RED running=$RUNNING unverified=$UNVER unacknowledged-red=$UNACK$([ "$OTHER" = 0 ] || echo " other-green=$OTHER")"
    case "$FIRST" in
        success) exit 0 ;;
        running) exit 3 ;;
        failure | timed_out | startup_failure) exit 1 ;;
        cancelled) [ "$UNVER" -gt 0 ] && exit 5; exit 4 ;;
        *) exit 4 ;;
    esac
fi

# The newest run of the wanted commit (the list is newest first) and the newest completed run.
RUN="$(jq -c --arg sha "$WANT" '[.workflow_runs[] | select(.head_sha == $sha)] | .[0] // empty' "$D/runs.json")"
if [ -z "$RUN" ] || [ "$(jq -r '.status' <<< "$RUN")" != "completed" ]; then
    OLD="$(jq -c '[.workflow_runs[] | select(.status == "completed")] | .[0] // empty' "$D/runs.json")"
    if [ -n "$OLD" ]; then
        echo "latest completed: run $(jq -r '.id' <<< "$OLD") $(jq -r '.head_sha' <<< "$OLD") $(jq -r '.conclusion' <<< "$OLD") (OLDER than head $WANT)"
    fi
    echo "MAIN_RUNNING $WANT"
    exit 3
fi

ID="$(jq -r '.id' <<< "$RUN")"
CONCLUSION="$(jq -r '.conclusion // "-"' <<< "$RUN")"
echo "run $ID $WANT $CONCLUSION $(jq -r '.html_url' <<< "$RUN")"
echo "of head"

case "$CONCLUSION" in
    success)
        run_kind "$ID"
        if [ "$KIND" = full ]; then echo "MAIN_GREEN $WANT"; else echo "MAIN_GREEN $WANT $KIND"; fi
        exit 0
        ;;
    failure | timed_out | startup_failure)
        gh api "repos/{owner}/{repo}/actions/runs/$ID/jobs?per_page=100" > "$D/jobs.json" 2>/dev/null \
            || unknown "gh api failed reading the jobs of run $ID"
        jq -e '.jobs | type == "array"' "$D/jobs.json" > /dev/null 2>&1 || unknown "the job list of run $ID is not readable"
        NAMES="$(jq -r '[.jobs[] | select(.conclusion as $c | ["success", "skipped"] | index($c) | not) | .name] | join("; ")' "$D/jobs.json")"
        echo "failed jobs: ${NAMES:-(none listed)}"
        echo "MAIN_RED $WANT ${NAMES:-(none listed)}"
        exit 1
        ;;
    cancelled)
        echo "MAIN_UNVERIFIED $WANT cancelled: nothing verified this commit; a green local full UI run on it (scripts/main-ui-run.sh --status) or the next full green push run of main does (a light or one-platform run does not)"
        exit 5
        ;;
    *)
        unknown "run $ID concluded '$CONCLUSION'"
        ;;
esac
