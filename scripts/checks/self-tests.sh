#!/usr/bin/env bash
# Runs and checks the list of script self-tests: scripts/checks/self-tests-tooling.list (group `tooling`
# only) and scripts/checks/self-tests.list (the groups a platform's job runs; format and groups in its header).
# The gate reads the lists through --list; CI runs a job's groups through --run in one step.
#
#   scripts/checks/self-tests.sh --list <group>...   print `<step name><TAB><script>` per line
#   scripts/checks/self-tests.sh --run <group>...    run each `<script> --self-test`, every one
#                                                    even after a failure; exit 1 if any failed,
#                                                    naming each failed step and its script
#   scripts/checks/self-tests.sh --check             every script with a self-test is listed (in either list),
#                                                    every line is well-formed and names an executable script
#                                                    that has one, and the tooling list holds only the group
#                                                    `tooling` (a group that only a platform's job runs belongs in
#                                                    self-tests.list: the classifier treats the tooling list as light).
#                                                    The groups a line may name: `tooling`, the method's own, and the
#                                                    project's `self_test_groups` (config/workflow/project.json, read with
#                                                    scripts/lib/project-config.sh); settings that cannot be read: exit 2
#   scripts/checks/self-tests.sh --self-test         the cases in scripts/checks/self-tests-fixtures/
#   --root <dir>   (first) the repository to read (default: the git work tree of the current directory, owner
#                  decision D12 of docs/epics/neutral-workflow.md; the fixtures give theirs). Without --root and outside a
#                  git work tree --list, --run and --check fail closed: exit 2 with the reason. Its fixtures are found from
#                  this script's own folder.
#
# A script "has a self-test" when it is an executable `*.sh` file under scripts/ (not in a
# `*-fixtures/` directory) whose header documents `scripts/<its own path> --self-test`, or whose
# code tests its first argument against `--self-test`. A `*.py` helper is reached through its
# `.sh` wrapper, so it is never listed itself. scripts/pre-push-check.sh, which runs the
# self-tests, is not a script with one.
# Exit: 0 ok, 1 a failed self-test or check, 2 usage error or unreadable list.
# Bash 3.2 compatible.
set -u

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT=""   # the repository to read: --root, or the git work tree of the current directory (below)
USAGE="usage: scripts/checks/self-tests.sh [--root <dir>] (--list <group>... | --run <group>... | --check) | --self-test"
GROUPS_ALLOWED=""   # `tooling` and the project's self_test_groups, in one line (allowed_groups)
READER="$SELF_DIR/../lib/project-config.sh"

die() { echo "self-tests: $1" >&2; exit 2; }

# allowed_groups: sets GROUPS_ALLOWED from the settings of $ROOT's project, or ends with exit 2 and the reason.
allowed_groups() {
    local groups group
    [ -f "$READER" ] || die "scripts/lib/project-config.sh is missing, so the groups of the project cannot be read"
    # shellcheck source=scripts/lib/project-config.sh
    . "$READER" || die "scripts/lib/project-config.sh cannot be used, so the groups of the project cannot be read"
    if ! project_config_load "$ROOT" 2>/dev/null || ! groups="$(project_config_list self_test_groups 2>/dev/null)"; then
        die "the project's settings cannot be used: ${PROJECT_CONFIG_REASON:-self_test_groups cannot be read}"
    fi
    GROUPS_ALLOWED=tooling
    while IFS= read -r group; do
        [ -z "$group" ] || GROUPS_ALLOWED="$GROUPS_ALLOWED $group"
    done <<< "$groups"
}

TOOLING_LIST=scripts/checks/self-tests-tooling.list
MAIN_LIST=scripts/checks/self-tests.list

# The list files, tooling first (the order of the gate's steps); the tooling list is optional, the main one is not.
list_files() {
    [ ! -f "$ROOT/$TOOLING_LIST" ] || printf '%s\n' "$ROOT/$TOOLING_LIST"
    printf '%s\n' "$ROOT/$MAIN_LIST"
}

# Lines of the lists for the given groups, as `<name><TAB><script>`; exit 2 on a missing main list.
list_groups() {
    local f line group name script rest g want
    [ -f "$ROOT/$MAIN_LIST" ] || die "no list at $ROOT/$MAIN_LIST"
    while IFS= read -r f; do
        while IFS= read -r line || [ -n "$line" ]; do
            case "$line" in '#'* | '') continue ;; esac
            IFS=$'\t' read -r group name script rest <<< "$line"
            for want in "$@"; do
                if [ "$group" = "$want" ]; then printf '%s\t%s\n' "$name" "$script"; fi
            done
        done < "$f"
    done < <(list_files)
    return 0
}

has_self_test() { # <repo-relative path>
    local p="$1"
    [ -f "$ROOT/$p" ] && [ -x "$ROOT/$p" ] || return 1
    grep -qE "^#.*[[:space:]]${p//./\\.}[[:space:]]+--self-test" "$ROOT/$p" && return 0
    grep -vE '^[[:space:]]*#' "$ROOT/$p" | grep -qE '(=|!=)[[:space:]]*"?--self-test"?[[:space:]]*\]|^[[:space:]]*"?--self-test"?\)'
}

check() {
    local f fname problems=0 line n group name script rest seen="" p
    [ -f "$ROOT/$MAIN_LIST" ] || die "no list at $ROOT/$MAIN_LIST"
    allowed_groups
    while IFS= read -r f; do
        fname="$(basename "$f")"
        n=0
        while IFS= read -r line || [ -n "$line" ]; do
            n=$((n + 1))
            case "$line" in '#'* | '') continue ;; esac
            IFS=$'\t' read -r group name script rest <<< "$line"
            if [ -z "${script:-}" ] || [ -n "${rest:-}" ] || [ -z "$name" ]; then
                echo "$fname:$n: not <group><TAB><step name><TAB><script>"; problems=$((problems + 1)); continue
            fi
            case " $GROUPS_ALLOWED " in *" $group "*) ;; *)
                echo "$fname:$n: unknown group '$group' (allowed: $GROUPS_ALLOWED)"; problems=$((problems + 1)) ;;
            esac
            if [ "$fname" = "$(basename "$TOOLING_LIST")" ] && [ "$group" != tooling ]; then
                echo "$fname:$n: group '$group' does not belong here: this file holds the group tooling only; a group that only a platform's job runs goes in self-tests.list (the classifier treats this file as light)"
                problems=$((problems + 1))
            fi
            case "$seen" in *"|$script|"*)
                echo "$fname:$n: $script is listed twice"; problems=$((problems + 1)) ;;
            esac
            seen="$seen|$script|"
            if ! has_self_test "$script"; then
                echo "$fname:$n: $script is missing, not executable, or has no --self-test"; problems=$((problems + 1))
            fi
        done < "$f"
    done < <(list_files)
    while IFS= read -r p; do
        [ -n "$p" ] || continue
        case "$p" in scripts/pre-push-check.sh | *-fixtures/*) continue ;; esac
        has_self_test "$p" || continue
        case "$seen" in *"|$p|"*) ;; *)
            echo "$p has a --self-test but is in neither scripts/checks/self-tests-tooling.list nor scripts/checks/self-tests.list"; problems=$((problems + 1)) ;;
        esac
    done < <(cd "$ROOT" && find scripts -type f -name '*.sh' | LC_ALL=C sort)
    if [ "$problems" -ne 0 ]; then
        echo "self-tests: check FAILED, $problems problem(s)"
        return 1
    fi
    echo "self-tests: check OK, every script with a self-test is listed"
}

run_groups() {
    local entries name script failed=() total=0
    entries="$(list_groups "$@")" || exit 2
    [ -n "$entries" ] || die "no self-test in group(s): $*"
    while IFS=$'\t' read -r name script; do
        total=$((total + 1))
        echo "==> $name"
        if ! (cd "$ROOT" && "$script" --self-test); then
            failed+=("$name ($script)")
        fi
        echo
    done <<< "$entries"
    if [ "${#failed[@]}" -ne 0 ]; then
        echo "self-tests: ${#failed[@]} of $total FAILED:"
        printf '  %s\n' "${failed[@]}"
        return 1
    fi
    echo "self-tests: all $total passed ($*)"
}

# self_test_here: without --root the repository is the git work tree of the current directory (D12), from any folder in it, and
# outside one every mode but --self-test fails closed. In a scratch folder; GIT_CEILING_DIRECTORIES keeps git from looking above it.
self_test_here() {
    local tmp out code bad=0 mode
    tmp="$(cd "$(mktemp -d)" && pwd -P)" || { echo "FAIL no temporary folder"; return 1; }
    mkdir -p "$tmp/repo/scripts/checks" "$tmp/repo/sub" "$tmp/plain"
    printf 'tooling\tcurrent tree self-test\tscripts/here.sh\n' > "$tmp/repo/$MAIN_LIST"
    printf '#!/bin/bash\n# scripts/here.sh --self-test   a case\n[ "${1:-}" = --self-test ] && echo "here ran"\n' > "$tmp/repo/scripts/here.sh"
    chmod +x "$tmp/repo/scripts/here.sh"
    if ! git init -q "$tmp/repo"; then echo "FAIL no scratch repository"; rm -rf -- "$tmp"; return 1; fi
    out="$(cd "$tmp/repo/sub" && GIT_CEILING_DIRECTORIES="$tmp" bash "$SELF_DIR/self-tests.sh" --list tooling 2>&1)"; code=$?
    if [ "$code" = 0 ] && [ "$out" = "current tree self-test"$'\t'"scripts/here.sh" ]; then echo "ok   no --root: --list reads the current directory's git work tree (exit 0)"
    else echo "FAIL no --root, --list in a git work tree: exit $code: $out"; bad=1; fi
    out="$(cd "$tmp/repo/sub" && GIT_CEILING_DIRECTORIES="$tmp" bash "$SELF_DIR/self-tests.sh" --run tooling 2>&1)"; code=$?
    if [ "$code" = 0 ] && [[ "$out" == *"here ran"* ]]; then echo "ok   no --root: --run runs the listed script of the current directory's git work tree (exit 0)"
    else echo "FAIL no --root, --run in a git work tree: exit $code: $out"; bad=1; fi
    for mode in "--list tooling" "--run tooling" "--check"; do
        # shellcheck disable=SC2086 # the mode and its group
        out="$(cd "$tmp/plain" && GIT_CEILING_DIRECTORIES="$tmp" bash "$SELF_DIR/self-tests.sh" $mode 2>&1)"; code=$?
        if [ "$code" = 2 ] && [[ "$out" == *"is in no git work tree"* ]] && [[ "$out" != *"here ran"* ]]; then
            echo "ok   no --root, outside a git work tree: $mode fails closed (exit 2)"
        else echo "FAIL no --root, outside a git work tree, $mode: exit $code: $out"; bad=1; fi
    done
    rm -rf -- "$tmp"
    return "$bad"
}

# self_test_groups_case: the groups come from the project's settings. A project whose self_test_groups is ["web"] accepts a
# line of the group web and refuses one of this project's group macos.
self_test_groups_case() {
    local tmp out code bad=0 s
    tmp="$(cd "$(mktemp -d)" && pwd -P)" || { echo "FAIL no temporary folder"; return 1; }
    mkdir -p "$tmp/repo/scripts/checks" "$tmp/repo/config/workflow"
    printf '%s\n' '{"name":"n","owner_login":"o","bot_login":"b","workspace":"/w","state_dir":"/s","reviewer_agent":"r","worker_agent":"w","required_checks":["c"],"platforms":[],"secret_files":[],"shared_daemons":[],"open_skill_folders":[],"not_yet_tracked_patterns":[],"classifier_checks":[],"worktree_leftover_dirs":[],"kept_processes":[],"self_test_groups":["web"]}' \
        > "$tmp/repo/config/workflow/project.json"
    printf 'web\tweb self-test\tscripts/web.sh\nmacos\tmac self-test\tscripts/mac.sh\n' > "$tmp/repo/$MAIN_LIST"
    for s in web mac; do
        printf '#!/bin/bash\n# scripts/%s.sh --self-test   a case\n' "$s" > "$tmp/repo/scripts/$s.sh"
        chmod +x "$tmp/repo/scripts/$s.sh"
    done
    if ! git init -q "$tmp/repo"; then echo "FAIL no scratch repository"; rm -rf -- "$tmp"; return 1; fi
    out="$(GIT_CEILING_DIRECTORIES="$tmp" bash "$SELF_DIR/self-tests.sh" --root "$tmp/repo" --check 2>&1)"; code=$?
    if [ "$code" = 1 ] && [[ "$out" == *"self-tests.list:2: unknown group 'macos' (allowed: tooling web)"* ]] && [[ "$out" != *"'web'"* ]] \
        && [[ "$out" == *"check FAILED, 1 problem(s)"* ]]; then
        echo "ok   the groups are tooling and the settings' self_test_groups: another project's web is allowed, this one's macos is not"
    else echo "FAIL the groups of the settings: exit $code: $out"; bad=1; fi
    rm -rf -- "$tmp"
    return "$bad"
}

self_test() {
    local fixtures dir name args expect_exit expect out code failed=0
    fixtures="$SELF_DIR/self-tests-fixtures"
    for dir in "$fixtures"/*/; do
        [ -d "$dir" ] || { echo "FAIL no cases in $fixtures"; failed=1; break; }
        name="$(basename "$dir")"
        args="$(cat "$dir/args")"
        expect_exit="$(cat "$dir/expect-exit")"
        # shellcheck disable=SC2086
        out="$(bash "$SELF_DIR/self-tests.sh" --root "$dir/repo" $args 2>&1)"
        code=$?
        if [ "$code" != "$expect_exit" ]; then
            echo "FAIL $name: expected exit $expect_exit, got $code"; printf '%s\n' "$out" | sed 's/^/       /'; failed=1; continue
        fi
        while IFS= read -r expect || [ -n "$expect" ]; do
            [ -n "$expect" ] || continue
            if ! printf '%s\n' "$out" | grep -qF -- "$expect"; then
                echo "FAIL $name: output lacks '$expect'"; printf '%s\n' "$out" | sed 's/^/       /'; failed=1; continue 2
            fi
        done < "$dir/expect"
        echo "ok   $name (exit $code)"
    done
    bash "$SELF_DIR/self-tests.sh" --bogus > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL a usage error does not exit 2"; failed=1; }
    self_test_here || failed=1
    self_test_groups_case || failed=1
    if [ "$failed" = 0 ]; then echo "self-tests: self-test passed"; else echo "self-tests: self-test FAILED"; fi
    exit "$failed"
}

if [ "${1:-}" = "--self-test" ]; then
    [ "$#" = 1 ] || { echo "$USAGE" >&2; exit 2; }
    self_test
fi
if [ "${1:-}" = "--root" ]; then
    [ "$#" -ge 3 ] || { echo "$USAGE" >&2; exit 2; }
    ROOT="$(cd "$2" 2>/dev/null && pwd)" || die "no such directory: $2"
    shift 2
fi
case "${1:-}" in
    --list | --run | --check)
        if [ -z "$ROOT" ]; then
            ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" && [ -n "$ROOT" ] \
                || die "$PWD is in no git work tree: the repository read is the current directory's (or --root <dir>)"
        fi ;;
esac
case "${1:-}" in
    --list)
        shift; [ "$#" -ge 1 ] || { echo "$USAGE" >&2; exit 2; }
        out="$(list_groups "$@")" || exit 2
        [ -n "$out" ] || die "no self-test in group(s): $*"
        printf '%s\n' "$out" ;;
    --run)
        shift; [ "$#" -ge 1 ] || { echo "$USAGE" >&2; exit 2; }
        run_groups "$@" ;;
    --check)
        [ "$#" = 1 ] || { echo "$USAGE" >&2; exit 2; }
        check ;;
    *) echo "$USAGE" >&2; exit 2 ;;
esac
