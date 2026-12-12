#!/usr/bin/env bash
# Prepares the local pr-reviewer run (tm-pr-review, "Orchestrator's part", steps 1 and 2) in one
# command: fills the review input directory from git and writes the reviewer's whole message to a
# file in it, so the session pastes neither the input block nor the ~7 KB message by hand.
#
#   scripts/local-review-prepare.sh [--base <ref>] <body file>     <body file> = the draft PR description,
#                                                   ~/agent-workspace/pr-body-<slug>.md
#   scripts/local-review-prepare.sh --self-test
#
# BASE is the merge-base of HEAD and origin/main, or, with `--base <ref>`, the merge-base of HEAD and <ref>. The
# option is for the review of an epic's subtask branch (epic-orchestration, subtask-merge.md): its reviewer must see
# the subtask's own commits and diff, so <ref> is the integration branch (`feature/epic/<slug>`) that the subtask will
# be merged into, and BASE is that branch's tip once the subtask branch holds it. Without the option a subtask's
# review got the whole epic so far (the earlier subtasks' files included) and answered "cannot judge" for them. The
# protected-path classification and the rule-change script are computed against the same BASE. The review of the
# whole integration branch before the one push (and of any ordinary branch) uses no option: its base is origin/main.
#
# Run it from the repository root (`git rev-parse --show-toplevel`) after the last commit (the working tree must be
# clean). Anywhere else it refuses and names the root, so the paths it computes are the clone's. The pr-reviewer
# started next runs from the session's working directory and reads the repository's files from there: that is the
# review tree below, which the session enters with `cd` before the reviewer and leaves after it. A review started
# anywhere else (the root, a subdirectory, or inside the git directory as .git/review-input was in the first epic run)
# is not recorded by the SubagentStop hook (scripts/claude-hooks/require-local-review.sh).
# It also makes the review tree, `<git common dir>/review-tree` (a repository of its own on its branch
# `local-review-tree`, at HEAD), and replaces
# its instruction files with the base's copies: every .claude/ directory, CLAUDE.md, CLAUDE.local.md and .mcp.json and
# .github/CODEOWNERS are removed and the base's are extracted, from the tip of the base branch (origin/main, or <ref>
# with --base). The reviewer runs from that tree (owner decision of 2026-12-07: a PR is not judged by rules it changes
# itself); the SubagentStop
# hook records only a review run there, at HEAD. Each run makes the tree again. A branch, not a detached HEAD: tm-pr-review's input check
# GIT_HEAD_MISMATCH wants the checkout's HEAD to name a branch whose SHA is the reviewed one, and a detached tree failed it
# (NO_VERDICT on the first review of the fix PR of 2026-12-07).
# The tree is not a linked worktree of the clone: in one, Claude Code tells the session to stay there and not to `cd` back to the
# repository root, while the push hook needs the session back in the clone (#609, 2026-12-12; LEARNINGS.md). It borrows the
# clone's objects (objects/info/alternates), so it copies no history; it has no remote, so nothing can be pushed from
# it, and its branch is its own, so no ref of the clone holds a reviewed commit. What the linked worktree of an earlier
# version left (its registration and the clone's branch `local-review-tree`) is removed.
# It writes, in
# the review input directory (`git rev-parse --git-path review-input`): head, base, branch, status,
# commits, diff, protected, rule-changes (the files the reviewer's Inputs list) and `message`, the
# output of scripts/review-task.sh --base <BASE> <body file> (SHA, BASE, INPUT_DIR and TASK; BASE is the one written to `base`, also with --base <ref>). It then prints the two-line prompt to give the reviewer (Agent tool, subagent_type
# pr-reviewer): `SHA:` (the SubagentStop hook reads the commit from that line) and `MESSAGE_FILE:`
# (the reviewer reads the file; tm-pr-review, "Inputs"). Exit 0 prepared, 1 refused (reason on
# stderr), 2 usage error.
#
# Bash 3.2 compatible.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SELF="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
USAGE="usage: scripts/local-review-prepare.sh [--base <ref>] <body file> | --self-test"

refuse() { echo "local-review-prepare: refused: $*" >&2; exit 1; }

prepare() {
    local body="$1" against="${2:-origin/main}" sha base in rc_on_base rc status problems tree
    [ -f "$body" ] || refuse "the PR description draft '$body' does not exist"
    local root here gd
    if ! root="$(git rev-parse --show-toplevel 2>/dev/null)"; then
        gd="$(git rev-parse --absolute-git-dir 2>/dev/null)" || refuse "not inside a git work tree"
        # Inside the git directory (.git/review-input, say) there is no work tree: name the clone's root when it is the
        # git directory's parent (the main clone).
        if [ "$(basename "$gd")" = .git ]; then
            refuse "the working directory $PWD is inside the git directory, not in the work tree: run it from the repository root (cd $(dirname "$gd"))"
        fi
        refuse "the working directory $PWD is inside the git directory $gd, not in the work tree: run it from the repository root"
    fi
    here="$(pwd -P)"
    [ "$here" = "$root" ] || refuse "run it from the repository root (cd $root), not from $PWD: the pr-reviewer runs from the session's working directory and reads the repository's files from there"
    # The description is the reviewer's TASK and final before the first push: its structure is checked here, before the
    # local review and long before the push (scripts/check-pr-description.sh).
    problems="$("$SCRIPT_DIR/check-pr-description.sh" "$body" 2>&1)" || refuse "the PR description draft is not in the form the reviewer reads it by:
$problems"
    git rev-parse --git-dir >/dev/null 2>&1 || refuse "not inside a git work tree"
    status="$(git status --porcelain)"
    [ -z "$status" ] || refuse "the working tree is not clean (git status --porcelain is not empty); commit first"
    sha="$(git rev-parse HEAD)"
    base="$(git merge-base HEAD "$against")" || refuse "no merge-base with $against (git fetch origin first, or name an existing branch)"
    [ "$base" != "$sha" ] || refuse "HEAD is already in $against: there is nothing to review against it"
    in="$(git rev-parse --path-format=absolute --git-path review-input)"
    mkdir -p "$in"
    rm -f -- "${in:?}/head" "${in:?}/base" "${in:?}/branch" "${in:?}/status" "${in:?}/commits" \
        "${in:?}/diff" "${in:?}/protected" "${in:?}/rule-changes" "${in:?}/message"
    echo "$sha" > "$in/head"
    echo "$base" > "$in/base"
    git rev-parse --abbrev-ref HEAD > "$in/branch"
    printf '%s' "$status" > "$in/status"
    git log --reverse --format='commit %H%n%B' --name-status "$base..$sha" > "$in/commits"
    git diff --no-color --find-renames "$base" "$sha" > "$in/diff"
    "$SCRIPT_DIR/check-protected-paths.sh" --base "$base" > "$in/protected" 2>&1
    # rule-changes: the script as it is on BASE, never the working tree's copy. If it can't be
    # read or fails, no file is written and the reviewer answers NO_VERDICT: INPUT_MISSING.
    if ! rc_on_base="$(git ls-tree --name-only "$base" scripts/check-skill-rule-changes.sh)"; then
        echo "local-review-prepare: rule-changes: cannot read $base" >&2
    elif [ -z "$rc_on_base" ]; then
        echo 'none (script not on the base)' > "$in/rule-changes"
    else
        rc="$(mktemp -d)"
        if git archive "$base" -- scripts/check-skill-rule-changes.sh scripts/check-skill-rule-changes.py \
            | tar -x -C "$rc" && bash "$rc/scripts/check-skill-rule-changes.sh" "$base" "$sha" > "$rc/out"; then
            mv -- "$rc/out" "$in/rule-changes"
        else
            echo "local-review-prepare: rule-changes: the script failed on $base" >&2
        fi
        rm -rf -- "$rc"
    fi
    "$SCRIPT_DIR/review-task.sh" --base "$base" "$body" > "$in/message.tmp"
    mv -- "$in/message.tmp" "$in/message"
    review_tree "$sha" "$(git rev-parse "$against^{commit}")"
    echo "prepared the review of $sha (base $base)"
    echo "input directory: $in"
    echo "message file: $in/message ($(wc -c < "$in/message" | tr -d ' ') bytes)"
    echo "review tree: $tree (HEAD's files, with the instruction files of $against)"
    echo "Start the reviewer from the review tree, in three turns: run 'cd $tree' as a tool call of its own (and pwd); then,"
    echo "in a later message and alone, start the reviewer (Agent tool, subagent_type pr-reviewer) with exactly this prompt and"
    echo "nothing else; then run 'cd $root' as a tool call of its own. A cd sent in the same message as the Agent call does not"
    echo "move the reviewer, and the hook then records nothing (scripts/local-review-gate.sh check <sha> prints its reason):"
    echo "---"
    printf 'SHA: %s\nMESSAGE_FILE: %s\n' "$sha" "$in/message"
    echo "---"
    [ -s "$in/rule-changes" ] || echo "WARNING: $in/rule-changes was not written; the reviewer will answer NO_VERDICT: INPUT_MISSING rule-changes" >&2
}

# review_tree <sha> <rules sha>: the repository <git common dir>/review-tree (header), on its branch local-review-tree at
# <sha>, with the instruction files of <rules sha> in place of its own. Sets `tree`.
review_tree() {
    local sha="$1" rules="$2" common p
    local -a trusted
    common="$(git rev-parse --path-format=absolute --git-common-dir)"
    common="$(cd "$common" && pwd -P)"
    tree="$common/review-tree"
    rm -rf -- "$tree"
    # The linked worktree of an earlier version: its registration and its branch in the clone.
    if git show-ref --verify --quiet refs/heads/local-review-tree; then
        git worktree prune
        git branch -q -D local-review-tree || refuse "the branch local-review-tree of the earlier review tree cannot be deleted"
    fi
    { git init -q --template= "$tree" && mkdir -p "$tree/.git/objects/info" \
        && printf '%s\n' "$common/objects" > "$tree/.git/objects/info/alternates" \
        && git -C "$tree" checkout -q -B local-review-tree "$sha"; } || refuse "the review tree $tree cannot be created at $sha"
    find "$tree" -type l -delete
    find "$tree" -name .claude -type d -prune -exec rm -rf {} +
    find "$tree" \( -name CLAUDE.md -o -name CLAUDE.local.md -o -name .mcp.json \) -type f -exec rm -f {} +
    rm -f -- "$tree/.github/CODEOWNERS"
    trusted=()
    while IFS= read -r p; do trusted+=("$p"); done < <(git ls-tree -r --name-only "$rules" \
        | grep -E '(^|/)(\.claude/|CLAUDE(\.local)?\.md$)|^\.github/CODEOWNERS$' || true)
    if [ "${#trusted[@]}" -gt 0 ]; then
        git archive "$rules" -- "${trusted[@]}" | tar -x -C "$tree" || refuse "the base's instruction files cannot be extracted into $tree"
    fi
}

self_test() {
    local tmp fails=0 repo out rc
    tmp="$(mktemp -d)"
    trap 'rm -rf -- "$tmp"' EXIT
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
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
    # A scratch repository with an origin, the scripts this one calls, and one commit on a branch.
    repo="$tmp/repo"
    git init -q --bare "$tmp/origin.git"
    git init -q -b main "$repo"
    git -C "$repo" config user.email t@example.com
    git -C "$repo" config user.name t
    mkdir -p "$repo/scripts" "$repo/.github"
    for f in local-review-prepare.sh review-task.sh set-pr-body.sh check-protected-paths.sh check-protected-paths.py check-pr-description.sh; do
        cp "$SCRIPT_DIR/$f" "$repo/scripts/$f"
    done
    printf '/scripts/ @owner\n' > "$repo/.github/CODEOWNERS"
    mkdir -p "$repo/.claude/skills/s" "$repo/sub"
    printf 'base rule\n' > "$repo/.claude/skills/s/SKILL.md"
    printf 'base claude\n' > "$repo/CLAUDE.md"
    printf '# Board\n\n## Tasks\n\n### gone-task\n- Type: task\n' > "$repo/BOARD.md"
    git -C "$repo" add -A && git -C "$repo" commit -q -m base
    git -C "$repo" remote add origin "$tmp/origin.git"
    git -C "$repo" push -q origin main 2>/dev/null
    git -C "$repo" fetch -q origin
    git -C "$repo" switch -q -c chore/x
    echo hello > "$repo/a.txt"
    printf 'head rule\n' > "$repo/.claude/skills/s/SKILL.md"
    printf 'head claude\n' > "$repo/sub/CLAUDE.md"
    mkdir -p "$repo/.claude/agents" && printf 'new agent\n' > "$repo/.claude/agents/x.md"
    git -C "$repo" add -A && git -C "$repo" commit -q -m "chore: add a"
    printf '## What changed\nx\n\n## Skills/docs followed\ny\n\n## Tier 1\nz\n\n## Tier 2\nn\n\nBoard: -gone-task\n' > "$tmp/body.md"
    local sha
    sha="$(git -C "$repo" rev-parse HEAD)"
    run() { (cd "$repo" && bash scripts/local-review-prepare.sh "$@"); }
    check "prepares a clean committed branch" "SHA: $sha" 0 run "$tmp/body.md"
    local in="$repo/.git/review-input"
    check "head file holds the SHA" "$sha" 0 cat "$in/head"
    check "diff file holds the change" "+hello" 0 cat "$in/diff"
    check "protected file says unprotected" "unprotected" 0 cat "$in/protected"
    check "rule-changes file is written" "none (script not on the base)" 0 cat "$in/rule-changes"
    check "message file starts with SHA" "SHA: $sha" 0 cat "$in/message"
    check "message file carries the description" "Board: -gone-task" 0 cat "$in/message"
    check "message file carries the board record" "### gone-task" 0 cat "$in/message"
    # The review tree: HEAD's files, the base's instruction files.
    local rt
    rt="$(cd "$repo/.git" && pwd -P)/review-tree"
    check "the review tree is named" "review tree: $rt" 0 run "$tmp/body.md"
    check "the review tree is at HEAD" "$sha" 0 git -C "$rt" rev-parse HEAD
    check "the review tree's HEAD names its branch (GIT_HEAD_MISMATCH)" "ref: refs/heads/local-review-tree" 0 cat "$(git -C "$rt" rev-parse --absolute-git-dir)/HEAD"
    check "the review tree's branch is at HEAD" "$sha" 0 git -C "$rt" rev-parse refs/heads/local-review-tree
    check "the review tree is a repository of its own, not a linked worktree" "$rt/.git" 0 git -C "$rt" rev-parse --path-format=absolute --git-common-dir
    check "the clone lists no linked worktree" "1" 0 bash -c "git -C '$repo' worktree list | grep -c ''"
    check "the clone has no branch of the review tree" "absent" 0 bash -c "git -C '$repo' show-ref --verify --quiet refs/heads/local-review-tree && echo present || echo absent"
    check "the review tree has no remote" "none" 0 bash -c "[ -z \"\$(git -C '$rt' remote)\" ] && echo none"
    check "the review tree has HEAD's files" "hello" 0 cat "$rt/a.txt"
    check "the review tree has the base's skill" "base rule" 0 cat "$rt/.claude/skills/s/SKILL.md"
    check "the review tree has the base's CLAUDE.md" "base claude" 0 cat "$rt/CLAUDE.md"
    check "the review tree has the base's CODEOWNERS" "/scripts/ @owner" 0 cat "$rt/.github/CODEOWNERS"
    check "a CLAUDE.md the PR adds is not in the review tree" "absent" 0 bash -c "[ -e '$rt/sub/CLAUDE.md' ] && echo present || echo absent"
    check "a .claude file the PR adds is not in the review tree" "absent" 0 bash -c "[ -e '$rt/.claude/agents/x.md' ] && echo present || echo absent"
    check "the main clone's own files are untouched" "head rule" 0 cat "$repo/.claude/skills/s/SKILL.md"
    echo leftover > "$rt/left.txt"
    check "a second run leaves nothing of the first in the review tree" "absent" 0 bash -c "cd '$repo' && bash scripts/local-review-prepare.sh '$tmp/body.md' >/dev/null && { [ -e '$rt/left.txt' ] && echo present || echo absent; }"
    # A clone that still has the linked worktree of an earlier version.
    rm -rf -- "$rt"
    git -C "$repo" worktree add -q -B local-review-tree "$rt" HEAD
    check "the linked worktree of an earlier version is replaced" "review tree: $rt" 0 run "$tmp/body.md"
    check "the replaced tree is a repository of its own" "$rt/.git" 0 git -C "$rt" rev-parse --path-format=absolute --git-common-dir
    check "the earlier registration is gone" "1" 0 bash -c "git -C '$repo' worktree list | grep -c ''"
    check "the earlier branch is gone from the clone" "absent" 0 bash -c "git -C '$repo' show-ref --verify --quiet refs/heads/local-review-tree && echo present || echo absent"
    check "the prompt names the review tree to start from" "run 'cd $rt' as a tool call of its own" 0 run "$tmp/body.md"
    check "the prompt says the cd and the Agent call are separate turns" "in a later message and alone" 0 run "$tmp/body.md"
    printf 'What changed only\n\nBoard: no changes\n' > "$tmp/bad.md"
    check "a description the reviewer would fault is refused" "missing heading: skills/docs followed" 1 run "$tmp/bad.md"
    check "a missing draft is refused" "refused: the PR description draft" 1 run "$tmp/none.md"
    echo dirty > "$repo/b.txt"
    check "a dirty tree is refused" "working tree is not clean" 1 run "$tmp/body.md"
    check "usage error exits 2" "usage:" 2 bash "$SELF"
    # --base: a second commit on an integration branch that the subtask branch holds; only the subtask's own commit is reviewed.
    rm "$repo/b.txt"
    git -C "$repo" switch -q -c feature/epic/e
    echo two > "$repo/two.txt"; git -C "$repo" add -A; git -C "$repo" commit -q -m "feat: earlier subtask"
    git -C "$repo" switch -q -c chore/e-s2
    echo three > "$repo/three.txt"; git -C "$repo" add -A; git -C "$repo" commit -q -m "chore: this subtask"
    check "--base reviews only the subtask's own commits" "prepared the review of $(git -C "$repo" rev-parse HEAD) (base $(git -C "$repo" rev-parse feature/epic/e))" 0 run --base feature/epic/e "$tmp/body.md"
    in="$repo/.git/review-input"
    check "--base diff holds the subtask's file" "+three" 0 cat "$in/diff"
    check "--base starts the review after the earlier subtask" "0" 0 bash -c "grep -c two.txt '$in/diff' || true"
    check "without --base the diff is against origin/main" "two.txt" 0 bash -c "cd '$repo' && bash scripts/local-review-prepare.sh '$tmp/body.md' >/dev/null && grep two.txt '$in/diff'"
    check "--base with a branch that does not exist is refused" "no merge-base with feature/epic/none" 1 run --base feature/epic/none "$tmp/body.md"
    check "--base without a body is a usage error" "usage:" 2 run --base feature/epic/e
    # The message's BASE line is the base this script used (the queue entry local-review-message-base: with --base, the
    # message said origin/main's merge-base, and the reviewer answered NO_VERDICT: HEAD_OR_BASE_MISMATCH).
    local epic_tip main_mb
    epic_tip="$(git -C "$repo" rev-parse feature/epic/e)"
    main_mb="$(git -C "$repo" merge-base HEAD origin/main)"
    run --base feature/epic/e "$tmp/body.md" >/dev/null 2>&1 || true
    check "--base: the message's BASE is the integration branch's merge-base" "BASE: $epic_tip" 0 cat "$in/message"
    check "--base: the message's BASE equals the base file" "same" 0 bash -c "[ \"\$(sed -n 's/^BASE: //p' '$in/message')\" = \"\$(cat '$in/base')\" ] && echo same"
    check "--base: the message does not carry origin/main's merge-base" "absent" 0 bash -c "grep -qx 'BASE: $main_mb' '$in/message' && echo present || echo absent"
    run "$tmp/body.md" >/dev/null 2>&1 || true
    check "without --base the message's BASE is origin/main's merge-base" "BASE: $main_mb" 0 cat "$in/message"
    check "without --base the message's BASE equals the base file" "same" 0 bash -c "[ \"\$(sed -n 's/^BASE: //p' '$in/message')\" = \"\$(cat '$in/base')\" ] && echo same"
    check "review-task.sh --base with a non-commit is a usage error" "--base takes the full SHA" 2 bash -c "cd '$repo' && bash scripts/review-task.sh --base 0123 '$tmp/body.md'"
    # The start directory: only the root (where the reviewer reads the repository's files from).
    mkdir -p "$repo/sub"
    check "a run from a subdirectory is refused and names the root" "run it from the repository root (cd $(cd "$repo" && pwd -P))" 1 bash -c "cd '$repo/sub' && bash ../scripts/local-review-prepare.sh '$tmp/body.md'"
    check "a run from inside the git directory is refused and names the root" "inside the git directory, not in the work tree: run it from the repository root (cd $(cd "$repo" && pwd -P))" 1 bash -c "cd '$repo/.git/review-input' && bash '$repo/scripts/local-review-prepare.sh' '$tmp/body.md'"
    check "the prompt says to come back to the root" "then run 'cd $(cd "$repo" && pwd -P)' as a tool call of its own" 0 run "$tmp/body.md"
    if [ "$fails" = 0 ]; then echo "local-review-prepare.sh self-test: all passed"; else echo "local-review-prepare.sh self-test: $fails failed" >&2; fi
    [ "$fails" = 0 ]
    exit $?
}

case "${1:-}" in
    --self-test) [ "$#" = 1 ] || { echo "$USAGE" >&2; exit 2; }; self_test ;;
    --base) [ "$#" = 3 ] || { echo "$USAGE" >&2; exit 2; }; prepare "$3" "$2" ;;
    "" | -*) echo "$USAGE" >&2; exit 2 ;;
    *) [ "$#" = 1 ] || { echo "$USAGE" >&2; exit 2; }; prepare "$1" ;;
esac
