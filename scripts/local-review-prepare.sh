#!/usr/bin/env bash
# Prepares the local reviewer's run (pr-review, "Orchestrator's part", steps 1 and 2) in one
# command: fills the review input directory from git and writes the reviewer's whole message to a
# file in it, so the session pastes neither the input block nor the ~7 KB message by hand.
#
#   scripts/local-review-prepare.sh [--base <ref>] [--split] <body file>     <body file> = the draft PR description,
#                                                   <workspace>/pr-body-<slug>.md
#   scripts/local-review-prepare.sh --self-test
#
# The reviewer's name (`reviewer_agent`) comes from the project's settings (config/workflow/project.json, read with
# scripts/lib/project-config.sh; `workspace` is a key of it too). It refuses while they cannot be read: the hook would not
# record the review.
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
# clean). Anywhere else it refuses and names the root, so the paths it computes are the clone's. The reviewer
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
# hook records only a review run there, at HEAD. Each run makes the tree again. A branch, not a detached HEAD: pr-review's input check
# GIT_HEAD_MISMATCH wants the checkout's HEAD to name a branch whose SHA is the reviewed one, and a detached tree failed it
# (NO_VERDICT on the first review of the fix PR of 2026-12-07).
# The tree is not a linked worktree of the clone: in one, Claude Code tells the session to stay there and not to `cd` back to the
# repository root, while the push hook needs the session back in the clone (#609, 2026-12-12; LEARNINGS.md). It borrows the
# clone's objects (objects/info/alternates), so it copies no history; it has no remote, so nothing can be pushed from
# it, and its branch is its own, so no ref of the clone holds a reviewed commit. What the linked worktree of an earlier
# version left (its registration and the clone's branch `local-review-tree`) is removed.
# It writes, in
# the review input directory (`git rev-parse --git-path review-input`): head, base, branch, status,
# commits, diff, protected, rule-changes, config-changes (the files the reviewer's Inputs list) and `message`, the
# output of scripts/review-task.sh --base <BASE> <body file> (SHA, BASE, INPUT_DIR and TASK; BASE is the one written to `base`, also with --base <ref>),
# followed by the section "Files to read line by line" (the list of scripts/local-review-gate.sh must-read, which `record`
# writes with the report and `check` holds it to) and, for a diff that changes a guard, a hook or a rule, the section "Try
# to get around the rule" (`reading_sections`). It then prints the two-line prompt to give the reviewer (Agent tool, subagent_type
# `reviewer_agent`): `SHA:` (the SubagentStop hook reads the commit from that line) and `MESSAGE_FILE:`
# (the reviewer reads the file; pr-review, "Inputs"). Exit 0 prepared, 1 refused (reason on
# stderr), 2 usage error.
#
# rule-changes and config-changes are what the BASE commit's copies of their scripts say about this commit, so that a diff
# cannot weaken the check that judges it. config-changes: the `WEAKER ...` lines of scripts/check-workflow-config.sh --base,
# or `none`. When the base has no such script the file says so after `none`; when the copy fails, no file is written, a
# warning says it, and the reviewer answers NO_VERDICT (scripts/review-input-check.sh).
#
# --split prepares a split review (owner decision of 2026-12-27; pr-review, "A split review"), for a diff that is too large for
# one reviewer: scripts/local-review-gate.sh parts gives each changed file to one part, and this script writes, next to the
# files above, `parts` (its output) and for each part k the input directory `part-<k>`, with the same files. In it `diff`,
# `protected` and `rule-changes` hold what concerns the part's files; the others are the same as for the whole; `message` has a
# section "Part <k> of <n>" and lists the part's files to read. No message of the whole is written. It prints one prompt per
# part, with a `PART: <k>/<n>` line from which the hook knows the part. A diff that makes one part only is refused with --split;
# without --split, a diff that makes more is prepared as always, with a note that names the option.
#
# Bash 3.2 compatible.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SELF="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
READER="$SCRIPT_DIR/lib/project-config.sh"
USAGE="usage: scripts/local-review-prepare.sh [--base <ref>] [--split] <body file> | --self-test"

refuse() { echo "local-review-prepare: refused: $*" >&2; exit 1; }

prepare() {
    local body="$1" against="${2:-origin/main}" split="${3:-}" plan n k sha base in rc_on_base rc_reader rc status problems tree
    [ -f "$body" ] || refuse "the PR description draft '$body' does not exist"
    local root here gd reviewer why config_check file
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
    [ "$here" = "$root" ] || refuse "run it from the repository root (cd $root), not from $PWD: the reviewer runs from the session's working directory and reads the repository's files from there"
    # shellcheck source=/dev/null
    if ! { [ -f "$READER" ] && . "$READER" && project_config_load "$root" && reviewer="$(project_config_get reviewer_agent)"; } 2>/dev/null; then
        why="${PROJECT_CONFIG_REASON:-$READER cannot be read}"
        refuse "the project's settings (config/workflow/project.json) cannot be used: ${why#config/workflow/project.json: }"
    fi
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
    plan="$("$SCRIPT_DIR/local-review-gate.sh" parts "$sha" "$base")" || plan=""
    n="$(printf '%s\n' "$plan" | tail -n 1 | cut -f1)"
    if [ -n "$split" ]; then
        [ -n "$plan" ] || refuse "the parts of the diff cannot be listed (scripts/local-review-gate.sh parts)"
        [ "$n" -ge 2 ] || refuse "the diff makes one part only: one reviewer reads it, run this without --split"
    fi
    in="$(git rev-parse --path-format=absolute --git-path review-input)"
    mkdir -p "$in"
    rm -rf -- "${in:?}"/part-* "${in:?}/parts"
    rm -f -- "${in:?}/head" "${in:?}/base" "${in:?}/branch" "${in:?}/status" "${in:?}/commits" \
        "${in:?}/diff" "${in:?}/protected" "${in:?}/rule-changes" "${in:?}/config-changes" "${in:?}/message"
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
        # The reader of the settings goes with it when the base has one: the script may take its lists through it.
        rc_reader="$(git ls-tree --name-only "$base" scripts/lib/project-config.sh)" || rc_reader=""
        # shellcheck disable=SC2086 # one path or nothing
        if git archive "$base" -- scripts/check-skill-rule-changes.sh scripts/check-skill-rule-changes.py $rc_reader \
            | tar -x -C "$rc" && bash "$rc/scripts/check-skill-rule-changes.sh" "$base" "$sha" > "$rc/out"; then
            mv -- "$rc/out" "$in/rule-changes"
        else
            echo "local-review-prepare: rule-changes: the script failed on $base" >&2
        fi
        rm -rf -- "$rc"
    fi
    # config-changes: the same with the settings check of BASE, which reads its own parts next to itself.
    if ! config_check="$(git ls-tree --name-only "$base" scripts/check-workflow-config.sh)"; then
        echo "local-review-prepare: config-changes: cannot read $base" >&2
    elif [ -z "$config_check" ]; then
        echo 'none (the base has no settings check)' > "$in/config-changes"
    else
        rc="$(mktemp -d)"
        if git archive "$base" -- scripts/check-workflow-config.sh scripts/check-workflow-config.py scripts/lib/project-config.sh \
            | tar -x -C "$rc" && bash "$rc/scripts/check-workflow-config.sh" --root "$root" --base "$base" > "$rc/out" 2> "$rc/err"; then
            cat "$rc/err" >&2
            [ -s "$rc/out" ] || echo none > "$rc/out"
            mv -- "$rc/out" "$in/config-changes"
        elif added="$(config_keys_added "$rc/err")" && config_without_keys "$rc" "$base" "$sha" "$added"; then
            # Owner decision D20 of docs/epics/neutral-workflow.md: the head adds settings keys that the base's check does not
            # know, and that is its only failure. One `key added: <key>` line per key (each escalates, pr-review item 20),
            # then what the base's check says of every other setting with those keys set aside.
            mv -- "$rc/out" "$in/config-changes"
        else
            cat "$rc/err" >&2
            echo "local-review-prepare: config-changes: the settings check of $base failed" >&2
        fi
        rm -rf -- "$rc"
    fi
    "$SCRIPT_DIR/review-task.sh" --base "$base" "$body" > "$in/message.tmp"
    if [ -n "$split" ]; then
        printf '%s\n' "$plan" > "$in/parts"
        for ((k = 1; k <= n; k++)); do
            part_input "$sha" "$base" "$in" "$k" "$n" || refuse "the input of part $k of $n cannot be written"
        done
        rm -f -- "$in/message.tmp"
    else
        reading_sections "$sha" "$base" "$in" >> "$in/message.tmp" || refuse "the files to read line by line cannot be listed (scripts/local-review-gate.sh must-read)"
        mv -- "$in/message.tmp" "$in/message"
    fi
    review_tree "$sha" "$(git rev-parse "$against^{commit}")"
    echo "prepared the review of $sha (base $base)${split:+ in $n parts}"
    echo "input directory: $in"
    if [ -n "$split" ]; then
        for ((k = 1; k <= n; k++)); do
            echo "part $k: $(awk -F '\t' -v k="$k" '$1 == k { c++ } END { print c }' "$in/parts") files, $(wc -l < "$in/part-$k/diff" | tr -d ' ') diff lines, $(awk -F '\t' -v k="$k" '$1 == k { split($2, d, "/"); if (!(d[1] in s)) { s[d[1]]; o = o (o ? ", " : "") d[1] } } END { print o }' "$in/parts")"
        done
    else
        echo "message file: $in/message ($(wc -c < "$in/message" | tr -d ' ') bytes)"
    fi
    echo "review tree: $tree (HEAD's files, with the instruction files of $against)"
    echo "Start the reviewer from the review tree, in three turns: run 'cd $tree' as a tool call of its own (and pwd); then,"
    if [ -n "$split" ]; then
        echo "in a later message, start one reviewer per part (Agent tool, subagent_type $reviewer), each with exactly its prompt below"
        echo "and nothing else, several at once if you like and with no other tool call beside them; when all have ended, run"
        echo "'cd $root' as a tool call of its own. A cd sent in the same message as the Agent calls does not"
    else
        echo "in a later message and alone, start the reviewer (Agent tool, subagent_type $reviewer) with exactly this prompt and"
        echo "nothing else; then run 'cd $root' as a tool call of its own. A cd sent in the same message as the Agent call does not"
    fi
    echo "move the reviewer, and the hook then records nothing (scripts/local-review-gate.sh check <sha> prints its reason):"
    echo "---"
    if [ -n "$split" ]; then
        for ((k = 1; k <= n; k++)); do
            printf 'SHA: %s\nPART: %s/%s\nMESSAGE_FILE: %s\n---\n' "$sha" "$k" "$n" "$in/part-$k/message"
        done
    else
        printf 'SHA: %s\nMESSAGE_FILE: %s\n' "$sha" "$in/message"
        echo "---"
        [ "${n:-1}" -le 1 ] || echo "NOTE: this diff is larger than one reviewer reads in full (it makes $n parts); prepare it with --split (pr-review, \"A split review\")"
    fi
    for file in rule-changes config-changes; do
        [ -s "$in/$file" ] || echo "WARNING: $in/$file was not written; the reviewer will answer NO_VERDICT: INPUT_MISSING $file" >&2
    done
}

# part_input <sha> <base> <input dir> <k> <n>: the input directory `part-<k>` of a split review (header), from the files of the
# whole, `parts` and the whole's message without its reading sections (message.tmp). A line of `protected` or `rule-changes`
# goes to the part that holds its file; when one names no file of the diff, or the file is not in its form, every part gets it
# whole: a line is never lost.
part_input() {
    local sha="$1" base="$2" in="$3" k="$4" n="$5" d="$3/part-$4" files f gone
    local -a paths
    files="$(awk -F '\t' -v k="$k" '$1 == k { print $2 }' "$in/parts")"
    [ -n "$files" ] || return 1
    paths=()
    while IFS= read -r f; do paths+=("$f"); done <<<"$files"
    mkdir -p "$d" || return 1
    for f in head base branch status commits rule-changes config-changes protected; do
        [ ! -e "$in/$f" ] || cp -- "$in/$f" "$d/$f" || return 1
    done
    git --literal-pathspecs diff --no-color --find-renames "$base" "$sha" -- "${paths[@]}" > "$d/diff" || return 1
    python3 -I - "$in" "$d" "$k" <<'EOF' || return 1
import os, sys
whole, part, k = sys.argv[1:]


def read(folder, name):
    with open(os.path.join(folder, name), encoding="utf-8", errors="surrogateescape") as f:
        return f.read().split("\n")


def write(name, lines):
    with open(os.path.join(part, name), "w", encoding="utf-8", errors="surrogateescape") as f:
        f.write("\n".join(lines) + "\n")


owner = {path: number for number, path in (line.split("\t", 1) for line in read(whole, "parts") if line)}


def file_of(line, end):
    """The longest file of the diff that the line starts with, followed by <end> or nothing."""
    return max((p for p in owner if line == p or line.startswith(p + end)), key=len, default=None)


lines = [line for line in read(whole, "protected") if line]
if lines and lines[0] == "protected" and all(file_of(line, "  (") for line in lines[1:]):
    mine = [line for line in lines[1:] if owner[file_of(line, "  (")] == k]
    write("protected", ["protected"] + mine if mine else ["unprotected"])
if os.path.exists(os.path.join(whole, "rule-changes")):
    lines = [line for line in read(whole, "rule-changes") if line]
    if lines and not lines[0].startswith("none") and all(file_of(line, ":") for line in lines):
        write("rule-changes", [line for line in lines if owner[file_of(line, ":")] == k] or ["none"])
EOF
    {
        sed "3s|^INPUT_DIR: .*|INPUT_DIR: $d|" "$in/message.tmp"
        printf '\n## Part %s of %s\n\n' "$k" "$n"
        printf '(Added by scripts/local-review-prepare.sh --split.) %s reviewers read this change, each a part of its files, and yours\n' "$n"
        printf 'is part %s. In INPUT_DIR, "diff", "protected" and "rule-changes" hold your part only; "commits" and "config-changes" are\n' "$k"
        printf 'those of the whole change. The whole diff is %s/diff, and %s/parts\n' "$in" "$in"
        printf 'names the part of every file. Review the files of your part by the whole checklist. A test, a doc or a caller that you\n'
        printf 'miss may be in another part: look in these two files before you call it missing. The items about the change as a\n'
        printf 'whole (the description, the commits, the board, the follow-ups) belong to part 1; in another part, report such a\n'
        printf 'defect only when you see one. Name the files of your part in the READ line.\n'
        gone="$(git -c core.quotepath=off --literal-pathspecs diff --name-only --no-renames --diff-filter=D "$base" "$sha" -- "${paths[@]}")" || return 1
        if [ -n "$gone" ]; then
            printf '\nDeleted files of your part (judge the deletion from the diff; they are not in the READ line):\n\n'
            printf '%s\n' "$gone" | sed 's/^/- /'
        fi
        reading_sections "$sha" "$base" "$d" "$files"
    } > "$d/message"
}

# reading_sections <sha> <base> <input dir> [<files>]: with <files> (one per line) only for these. The two sections appended to the reviewer's message (owner decision of
# 2026-12-16, queue entry reviewer-reads-code-before-cannot-judge). "Files to read line by line": the list of
# scripts/local-review-gate.sh must-read, the one that `record` writes with the report and `check` holds the report to:
# every changed file that is not deleted, in two parts, the files of `must-read-full` ("In full") and the others ("Every
# line of the diff"; owner decision of 2026-12-22, queue entry review-unread-diff-files-no-verdict).
# "Try to get around the rule": only when the diff changes a script, a guard, a hook, the settings or a rule: a file
# under scripts/, config/workflow/ or .claude/ (skills, agent files, settings; owner decision of 2026-12-16, queue entry
# review-try-section-for-added-rule-lines: a rule that is only added counts too), any CLAUDE.md, .github/CODEOWNERS (the
# source of the protection, also when the diff unprotects it), any file that the review input's `protected` lists (queue
# entry review-later-subtask-try-section-and-step-records, member 415: a rule file outside those folders, such as a workflow,
# docs/architecture or a build file; the paths come from CODEOWNERS, not from a second list here; a `protected` file that
# is missing or cannot be read adds the section), or a rule line that rule-changes lists.
reading_sections() {
    local sha="$1" base="$2" in="$3" only="${4:-}" list full rest rules
    list="$("$SCRIPT_DIR/local-review-gate.sh" must-read "$sha" "$base")" || return 1
    full="$("$SCRIPT_DIR/local-review-gate.sh" must-read-full "$sha" "$base")" || return 1
    if [ -n "$only" ]; then
        list="$(grep -xF -e "$only" <<<"$list" || true)"
        full="$(grep -xF -e "$only" <<<"$full" || true)"
    fi
    rest="$list"
    [ -z "$full" ] || rest="$(printf '%s\n' "$list" | grep -vxF -e "$full" || true)"
    printf '\n## Files to read line by line\n\n'
    printf '(Added by scripts/local-review-prepare.sh.) Before the report, read each file of the first part in full, line by\n'
    printf 'line, with its diff, and of each file of the second part every line of its diff. Name the files of both parts in\n'
    printf 'the READ line. A protected path, an escalation or the size of the diff is no reason to skip one.\n'
    printf '\n### In full\n\n'
    if [ -n "$full" ]; then printf '%s\n' "$full" | sed 's/^/- /'; else echo "none"; fi
    printf '\n### Every line of the diff\n\n'
    if [ -n "$rest" ]; then printf '%s\n' "$rest" | sed 's/^/- /'; else echo "none"; fi
    rules="$(git -c core.quotepath=off diff --name-only --no-renames "$base" "$sha" \
        | grep -E '^(scripts/|config/workflow/|\.claude/|\.github/CODEOWNERS$)|(^|/)CLAUDE\.md$' || true)"
    [ -z "$only" ] || rules="$(grep -xF -e "$only" <<<"$rules" || true)"
    # Every protected file of the diff, from the review input's `protected` (the classification by .github/CODEOWNERS,
    # so no second list of paths here). When that file is missing or its first line is not `protected` or
    # `unprotected`, the section is added: more review, not less.
    local first
    first="$(sed -n 1p "$in/protected" 2>/dev/null || true)"
    if [ "$first" = protected ]; then
        rules="$(printf '%s\n%s\n' "$rules" "$(sed -n '2,$p' "$in/protected" | sed 's/  (.*)$//')" | grep -v '^$' | sort -u || true)"
    elif [ "$first" != unprotected ]; then
        rules="${rules:+$rules
}(the protected files: the review input's protected file could not be read)"
    fi
    if [ -s "$in/rule-changes" ] && ! sed -n 1p "$in/rule-changes" | grep -q '^none'; then
        rules="${rules:+$rules
}(the rule lines that rule-changes lists)"
    fi
    [ -n "$rules" ] || return 0
    printf '\n## Try to get around the rule\n\n'
    printf '(Added by scripts/local-review-prepare.sh.) The diff changes a script, a guard, a hook, the settings, a skill,\n'
    printf 'an agent file, a CLAUDE.md, a protected file or a rule:\n\n'
    printf '%s\n' "$rules" | sed 's/^/- /'
    printf '\nFor each rule it adds or changes, try to get around it. The read side: can a call it allows read what it\n'
    printf 'should not? The write side: can a call it allows write or run what it should not? Each way found is a finding.\n'
}

# config_keys_added <stderr of the base's check>: the keys, one per line, when the base's check failed only because
# config/workflow/project.json has top-level keys the base's reader does not know (every line of its stderr is that, and
# nothing else); otherwise returns 1 (owner decision D20 of docs/epics/neutral-workflow.md).
config_keys_added() {
    python3 -I - "$1" <<'EOF'
import re, sys
lines = [line for line in open(sys.argv[1], encoding="utf-8", errors="replace").read().splitlines() if line.strip()]
prefix = "check-workflow-config: config/workflow/project.json: "
keys = []
if not lines:
    sys.exit(1)
for line in lines:
    if not line.startswith(prefix):
        sys.exit(1)
    for part in line[len(prefix):].split("; "):
        found = re.fullmatch(r"([a-z][a-z0-9_]*) is an unknown key", part)
        if not found:
            sys.exit(1)
        keys.append(found.group(1))
print("\n".join(dict.fromkeys(keys)))
EOF
}

# config_without_keys <dir of the base's check> <base> <sha> <keys>: runs the base's check again on a checkout of <sha>
# whose config/workflow/project.json lacks <keys> (a clone that shares this repository's objects; the check also reads
# other files of the tree, such as the CI file and the UI suites' scripts), and
# writes <dir>/out: one `key added: <key>` line per key, then the base's WEAKER lines. Returns 1, writing nothing, when
# that run fails too (D20: any other failure still gives no file).
config_without_keys() {
    local rc="$1" base="$2" sha="$3" keys="$4" copy="$1/head" key
    git clone -q --shared --no-checkout "$(git rev-parse --show-toplevel)" "$copy" 2>/dev/null \
        && git -C "$copy" checkout -q --detach "$sha" 2>/dev/null || return 1
    python3 -I - "$copy/config/workflow/project.json" "$keys" <<'EOF' || return 1
import json, sys
path, keys = sys.argv[1], sys.argv[2].split()
with open(path, encoding="utf-8") as f:
    data = json.load(f)
for key in keys:
    data.pop(key, None)
with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
EOF
    bash "$rc/scripts/check-workflow-config.sh" --root "$copy" --base "$base" > "$rc/rest" 2> "$rc/err2" || { cat "$rc/err2" >&2; return 1; }
    cat "$rc/err2" >&2
    : > "$rc/out"
    while IFS= read -r key; do [ -z "$key" ] || echo "key added: $key" >> "$rc/out"; done <<< "$keys"
    cat "$rc/rest" >> "$rc/out"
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
        # A here-string, not a pipe: under pipefail an early `grep -q` exit can kill the writer with a broken pipe and fail
        # a case whose output holds the text (epic neutral-workflow S9, 664880f8, under load).
        if [ "$rc" = "$wantrc" ] && grep -qF -- "$want" <<<"$out"; then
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
    mkdir -p "$repo/scripts/lib" "$repo/.github" "$repo/config/workflow"
    for f in local-review-prepare.sh local-review-gate.sh review-task.sh set-pr-body.sh check-protected-paths.sh check-protected-paths.py check-pr-description.sh lib/project-config.sh; do
        cp "$SCRIPT_DIR/$f" "$repo/scripts/$f"
    done
    # The settings of another project (reviewer demo-reviewer), so that a name left in the code is found.
    local settings_file="$repo/config/workflow/project.json"
    cp "$SCRIPT_DIR/check-workflow-config-fixtures/project/project.json" "$settings_file"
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
    check "config-changes file: a base without the check" "none (the base has no settings check)" 0 cat "$in/config-changes"
    check "the prompt names the settings' reviewer" "subagent_type demo-reviewer)" 0 run "$tmp/body.md"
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

    # config-changes with a base that has the settings check.
    commit() { git -C "$repo" add -A && git -C "$repo" commit -q -m "$1"; }
    config_is() { # config_is <description> <the whole file>
        check "$1" "equal" 0 bash -c '[ "$(cat "$1")" = "$2" ] && echo equal || { echo "the file holds:"; cat "$1"; }' _ "$in/config-changes" "$2"
    }
    git -C "$repo" switch -q -c feature/epic/settings
    cp "$SCRIPT_DIR/check-workflow-config.sh" "$SCRIPT_DIR/check-workflow-config.py" "$repo/scripts/"
    # A stand-in for the base's rule script: it says whether the reader of the settings lies next to it.
    printf '#!/bin/bash\n[ -f "$(dirname "$0")/lib/project-config.sh" ] && echo "reader there" || echo "no reader"\n' > "$repo/scripts/check-skill-rule-changes.sh"
    : > "$repo/scripts/check-skill-rule-changes.py"
    commit "chore: add the settings check"
    git -C "$repo" switch -q -c chore/settings
    echo four > "$repo/four.txt"; commit "chore: no settings change"
    review_settings() { run --base feature/epic/settings "$tmp/body.md"; }
    check "a change without settings is prepared" "prepared the review" 0 review_settings
    config_is "config-changes: nothing is weaker" "none"
    check "rule-changes: the base's script has the base's reader next to it" "reader there" 0 cat "$in/rule-changes"
    sed -i.bak 's/"demo-reviewer"/"other-reviewer"/' "$settings_file" && rm "$settings_file.bak"; commit "chore: another reviewer"
    check "a weaker setting is prepared" "prepared the review" 0 review_settings
    config_is "config-changes: the weakening" "WEAKER config/workflow/project.json: reviewer_agent: demo-reviewer -> other-reviewer"
    printf '#!/bin/bash\nexit 0\n' > "$repo/scripts/check-workflow-config.sh"; commit "chore: empty the check"
    check "a change that empties its own check is prepared" "prepared the review" 0 review_settings
    config_is "config-changes: the base's copy judges, not the changed one" "WEAKER config/workflow/project.json: reviewer_agent: demo-reviewer -> other-reviewer"
    # The check fails on a file it does not know: no file, not even the one of the run before, and a warning.
    echo x > "$repo/config/workflow/unknown.txt"; commit "chore: a settings file nobody checks"
    check "a failing settings check is a warning" "config-changes was not written; the reviewer will answer NO_VERDICT: INPUT_MISSING config-changes" 0 review_settings
    check "a failing settings check leaves no file" "absent" 0 bash -c "[ -e '$in/config-changes' ] && echo present || echo absent"
    check "the reviewer's input check then says NO_VERDICT" "NO_VERDICT: INPUT_MISSING config-changes" 1 bash "$SCRIPT_DIR/review-input-check.sh" "$repo" "$in" "$(git -C "$repo" rev-parse HEAD)" "$(git -C "$repo" rev-parse feature/epic/settings)"
    git -C "$repo" rm -q config/workflow/unknown.txt; commit "chore: remove it"
    check "prepared again" "prepared the review" 0 review_settings
    check "the reviewer's input check accepts what this script writes" "OK" 0 bash "$SCRIPT_DIR/review-input-check.sh" "$repo" "$in" "$(git -C "$repo" rev-parse HEAD)" "$(git -C "$repo" rev-parse feature/epic/settings)"
    # D20 of docs/epics/neutral-workflow.md: a head that adds a settings key the base's check does not know. The base's reader
    # forgets self_test_groups (its line in the reader and in the settings are taken out), the head brings both back.
    git -C "$repo" switch -q -c feature/epic/keys feature/epic/settings
    grep -v '("self_test_groups", ID,' "$repo/scripts/lib/project-config.sh" > "$tmp/reader" && cat "$tmp/reader" > "$repo/scripts/lib/project-config.sh"
    grep -v '"self_test_groups":' "$settings_file" > "$tmp/settings" && cat "$tmp/settings" > "$settings_file"
    commit "chore: a base whose check does not know self_test_groups"
    git -C "$repo" switch -q -c chore/keys
    cp "$SCRIPT_DIR/lib/project-config.sh" "$repo/scripts/lib/project-config.sh"
    cp "$SCRIPT_DIR/check-workflow-config-fixtures/project/project.json" "$settings_file"
    commit "chore: add self_test_groups"
    review_keys() { run --base feature/epic/keys "$tmp/body.md"; }
    check "D20 (1): a head that adds a key is prepared" "prepared the review" 0 review_keys
    config_is "D20 (1): config-changes: the added key, one line" "key added: self_test_groups"
    check "D20 (1): the reviewer's input check accepts it" "OK" 0 bash "$SCRIPT_DIR/review-input-check.sh" "$repo" "$in" "$(git -C "$repo" rev-parse HEAD)" "$(git -C "$repo" rev-parse feature/epic/keys)"
    sed -i.bak 's/"demo-reviewer"/"other-reviewer"/' "$settings_file" && rm "$settings_file.bak"; commit "chore: another reviewer too"
    check "D20 (2): an added key and a weaker setting are prepared" "prepared the review" 0 review_keys
    config_is "D20 (2): config-changes: the added key and the weakening the base's check still judges" "key added: self_test_groups
WEAKER config/workflow/project.json: reviewer_agent: demo-reviewer -> other-reviewer"
    echo x > "$repo/config/workflow/unknown.txt"; commit "chore: and a settings file nobody checks"
    check "D20 (3): another failure of the base's check is a warning" "config-changes was not written; the reviewer will answer NO_VERDICT: INPUT_MISSING config-changes" 0 review_keys
    check "D20 (3): and leaves no file" "absent" 0 bash -c "[ -e '$in/config-changes' ] && echo present || echo absent"
    git -C "$repo" switch -q chore/settings
    echo '{' > "$settings_file"; commit "chore: break the settings"
    check "settings that cannot be read are refused" "(config/workflow/project.json) cannot be used: malformed JSON" 1 review_settings

    # The files to read line by line (queue entry reviewer-reads-code-before-cannot-judge).
    git -C "$repo" switch -q main
    printf 'old rule\n' > "$repo/.claude/skills/s/OLD.md"; commit "chore: a skill page to delete later"
    git -C "$repo" push -q origin main 2>/dev/null; git -C "$repo" fetch -q origin
    git -C "$repo" switch -q -c chore/mr main
    git -C "$repo" rm -q .claude/skills/s/OLD.md
    mkdir -p "$repo/.claude/agents"; printf '#!/bin/bash\n' > "$repo/scripts/new-tool.sh"; printf 'agent\n' > "$repo/.claude/agents/y.md"
    mkdir -p "$repo/docs"; printf 'doc\n' > "$repo/docs/x.md"; commit "chore: a script, an agent, a doc, a deleted skill page"
    run "$tmp/body.md" >/dev/null 2>&1 || true
    check "must-read: the first part lists the .claude file" "- .claude/agents/y.md" 0 sed -n '/^### In full$/,/^### Every/p' "$in/message"
    check "must-read: the first part lists the script" "- scripts/new-tool.sh" 0 sed -n '/^### In full$/,/^### Every/p' "$in/message"
    check "must-read: the first part does not list the doc" "absent" 0 bash -c "sed -n '/^### In full\$/,/^### Every/p' '$in/message' | grep -F 'docs/x.md' >/dev/null && echo present || echo absent"
    check "must-read: the second part lists the doc" "- docs/x.md" 0 sed -n '/^### Every line of the diff$/,/^## Try/p' "$in/message"
    check "must-read: the second part lists no file of the first" "absent" 0 bash -c "sed -n '/^### Every line of the diff\$/,/^## Try/p' '$in/message' | grep -E 'y.md|new-tool' >/dev/null && echo present || echo absent"
    check "must-read: not a deleted file" "absent" 0 bash -c "sed -n '/^## Files to read line by line\$/,/^## Try/p' '$in/message' | grep -F 'OLD.md' >/dev/null && echo present || echo absent"
    check "must-read: a script in the diff gets the section to get around the rule" "- scripts/new-tool.sh" 0 sed -n '/^## Try to get around the rule$/,$p' "$in/message"
    git -C "$repo" switch -q -c chore/hook main
    mkdir -p "$repo/scripts/claude-hooks"; printf '#!/bin/bash\n' > "$repo/scripts/claude-hooks/h.sh"; commit "chore: a hook"
    run "$tmp/body.md" >/dev/null 2>&1 || true
    check "must-read: a diff with a hook file gets the section Try to get around the rule" "## Try to get around the rule" 0 cat "$in/message"
    check "must-read: the section names the hook file" "- scripts/claude-hooks/h.sh" 0 sed -n '/^## Try to get around the rule$/,$p' "$in/message"
    git -C "$repo" switch -q -c chore/docs main
    printf 'doc\n' > "$repo/docs.md"; commit "docs: a doc only"
    run "$tmp/body.md" >/dev/null 2>&1 || true
    check "must-read: a docs-only diff has nothing to read in full" "none" 0 bash -c "sed -n '/^### In full\$/,/^### Every/p' '$in/message' | sed -n 3p"
    check "must-read: a docs-only diff lists the doc" "- docs.md" 0 bash -c "sed -n '/^### Every line of the diff\$/,\$p' '$in/message' | tail -n 1"
    check "must-read: a docs-only diff gets no section to get around the rule" "absent" 0 bash -c "grep -q '^## Try to get around the rule' '$in/message' && echo present || echo absent"
    # A rule that is only added (queue entry review-try-section-for-added-rule-lines).
    git -C "$repo" switch -q -c chore/skill-add main
    printf 'a new rule: never skip it\n' >> "$repo/.claude/skills/s/SKILL.md"; commit "docs: add a rule line to a skill"
    run "$tmp/body.md" >/dev/null 2>&1 || true
    check "try section: a diff that only adds a line to a skill gets it, naming the skill" "- .claude/skills/s/SKILL.md" 0 sed -n '/^## Try to get around the rule$/,$p' "$in/message"
    git -C "$repo" switch -q -c chore/agent-add main
    mkdir -p "$repo/.claude/agents"; printf 'agent: always read\n' > "$repo/.claude/agents/z.md"; commit "docs: an agent file"
    run "$tmp/body.md" >/dev/null 2>&1 || true
    check "try section: a diff that changes an agent file gets it" "- .claude/agents/z.md" 0 sed -n '/^## Try to get around the rule$/,$p' "$in/message"
    git -C "$repo" switch -q -c chore/claude-add main
    printf 'a new rule\n' >> "$repo/CLAUDE.md"; commit "docs: a rule in CLAUDE.md"
    run "$tmp/body.md" >/dev/null 2>&1 || true
    check "try section: a diff that changes a CLAUDE.md gets it" "- CLAUDE.md" 0 sed -n '/^## Try to get around the rule$/,$p' "$in/message"
    # A protected file outside scripts/, config/workflow/ and .claude/ (member 415): the paths come from CODEOWNERS.
    git -C "$repo" switch -q main
    mkdir -p "$repo/.github/workflows"
    printf '/scripts/ @owner\n/build.config @owner\n/.github/workflows/ @owner\n' > "$repo/.github/CODEOWNERS"
    printf 'plugins {}\n' > "$repo/build.config"; printf 'on: push\n' > "$repo/.github/workflows/ci.yml"
    printf 'floor=10\n' > "$repo/floors.properties"
    commit "chore: protect a build file and a workflow"
    git -C "$repo" push -q origin main 2>/dev/null; git -C "$repo" fetch -q origin
    git -C "$repo" switch -q -c chore/build-file main
    printf 'plugins { id("x") }\n' > "$repo/build.config"; commit "chore: change a protected build file"
    run "$tmp/body.md" >/dev/null 2>&1 || true
    check "try section: a protected build file gets it, naming the file" "- build.config" 0 sed -n '/^## Try to get around the rule$/,$p' "$in/message"
    git -C "$repo" switch -q -c chore/workflow-file main
    printf 'on: pull_request\n' > "$repo/.github/workflows/ci.yml"; commit "ci: change a protected workflow"
    run "$tmp/body.md" >/dev/null 2>&1 || true
    check "try section: a protected workflow gets it, naming the file" "- .github/workflows/ci.yml" 0 sed -n '/^## Try to get around the rule$/,$p' "$in/message"
    git -C "$repo" switch -q -c chore/codeowners-only main
    printf '/scripts/ @owner\n' > "$repo/.github/CODEOWNERS"; commit "chore: unprotect the build file and the workflows"
    run "$tmp/body.md" >/dev/null 2>&1 || true
    check "try section: a diff of CODEOWNERS alone gets it, also when it unprotects .github/" "- .github/CODEOWNERS" 0 sed -n '/^## Try to get around the rule$/,$p' "$in/message"
    git -C "$repo" switch -q -c chore/floor-file main
    printf 'floor=12\n' > "$repo/floors.properties"; commit "chore: an unprotected file"
    run "$tmp/body.md" >/dev/null 2>&1 || true
    check "try section: an unprotected file outside the folders gets none" "absent" 0 bash -c "grep -q '^## Try to get around the rule' '$in/message' && echo present || echo absent"
    # --split: part 1 the skill page and a doc, part 2 one/, part 3 two/ with a script.
    git -C "$repo" switch -q main
    printf 'the first rule: never skip it\n' > "$repo/.claude/skills/s/RULES.md"; mkdir -p "$repo/one/src"; echo x > "$repo/one/src/gone.k"
    # A stand-in for the base's rule script: one line for the skill page.
    printf '#!/bin/bash\necho ".claude/skills/s/RULES.md:1: the first rule: never skip it"\n' > "$repo/scripts/check-skill-rule-changes.sh"; : > "$repo/scripts/check-skill-rule-changes.py"
    commit "chore: a rule"; git -C "$repo" push -q origin main 2>/dev/null; git -C "$repo" fetch -q origin
    git -C "$repo" switch -q -c chore/split main
    echo small > "$repo/docs.md"; commit "docs: one file"
    check "--split: a diff that makes one part is refused" "the diff makes one part only" 1 run --split "$tmp/body.md"
    check "without --split a small diff gets no note" "absent" 0 bash -c "cd '$repo' && bash scripts/local-review-prepare.sh '$tmp/body.md' | grep -q 'NOTE:' && echo present || echo absent"
    printf 'another rule\n' > "$repo/.claude/skills/s/RULES.md"; git -C "$repo" rm -q one/src/gone.k; mkdir -p "$repo/one/src" "$repo/two/src"
    awk 'BEGIN { for (i = 0; i < 1999; i++) print "l" i }' | tee "$repo/one/src/x.k" > "$repo/two/src/y.k"; echo '#' > "$repo/scripts/z.sh"
    commit "feat: two modules"
    sha="$(git -C "$repo" rev-parse HEAD)"
    printf '\nINPUT_DIR: a line of the description\n' >> "$tmp/body.md"
    check "without --split a large diff is prepared, with a note" "it makes 3 parts" 0 run "$tmp/body.md"
    check "--split: prepared in parts" "prepared the review of $sha" 0 run --split "$tmp/body.md"
    check "--split: a prompt for each part, with its PART line and message" "SHA: $sha
PART: 2/3
MESSAGE_FILE: $(cd "$repo/.git" && pwd -P)/review-input/part-2/message" 0 run --split "$tmp/body.md"
    check "--split: no message of the whole" "absent" 0 bash -c "[ -e '$in/message' ] && echo present || echo absent"
    check "--split: the parts file is the gate's list" "same" 0 bash -c "cd '$repo' && bash scripts/local-review-gate.sh parts '$sha' \"\$(cat '$in/base')\" | cmp - '$in/parts' && echo same"
    check "--split: the diffs of the parts hold every changed file once" "same" 0 bash -c "[ \"\$(cat '$in'/part-*/diff | grep '^diff --git' | sort)\" = \"\$(grep '^diff --git' '$in/diff' | sort)\" ] && echo same"
    check "--split: a part's diff holds no file of another part" "0" 0 bash -c "grep -c 'two/src' '$in/part-2/diff' || true"
    local k3
    for k3 in 1 2 3; do
        check "--split: the reviewer's input check accepts part $k3" "OK" 0 bash "$SCRIPT_DIR/review-input-check.sh" "$repo" "$in/part-$k3" "$sha" "$(cat "$in/base")"
    done
    check "--split: the message names the part's own input directory" "/review-input/part-2" 0 sed -n '3s/^INPUT_DIR: //p' "$in/part-2/message"
    check "--split: a description line of that form is left alone" "INPUT_DIR: a line of the description" 0 cat "$in/part-2/message"
    check "--split: the message says which part it is" "## Part 2 of 3" 0 cat "$in/part-2/message"
    check "--split: the message lists the part's files" "- one/src/x.k" 0 sed -n '/^### Every line of the diff$/,$p' "$in/part-2/message"
    check "--split: and the deleted one apart" "- one/src/gone.k" 0 sed -n '/^Deleted files of your part/,/^## Files/p' "$in/part-2/message"
    check "--split: and no file of another part" "0" 0 bash -c "sed -n '/^## Files to read/,\$p' '$in/part-2/message' | grep -c 'two/src\|RULES.md\|z.sh' || true"
    check "--split: protected holds the part's files" "scripts/z.sh" 0 cat "$in/part-3/protected"
    check "--split: a part without a protected file says unprotected" "unprotected" 0 cat "$in/part-2/protected"
    check "--split: a rule line goes to the part of its file" "RULES.md:1: the first rule" 0 cat "$in/part-1/rule-changes"
    check "--split: the other parts have none" "none" 0 cat "$in/part-3/rule-changes"
    check "--split: the part with the script gets the section to get around the rule" "- scripts/z.sh" 0 sed -n '/^## Try to get around the rule$/,$p' "$in/part-3/message"
    check "--split: a part with no such file does not" "0" 0 bash -c "grep -c '^## Try to get around the rule' '$in/part-2/message' || true"
    check "--base and --split together" "in 3 parts" 0 run --base origin/main --split "$tmp/body.md"
    check "--split without a body is a usage error" "usage:" 2 run --split
    run "$tmp/body.md" >/dev/null 2>&1 || true
    check "a later run without --split leaves no part behind" "absent" 0 bash -c "ls '$in' | grep -q '^part' && echo present || echo absent"
    # A rule line whose file the diff does not hold is not lost: every part gets the whole file.
    git -C "$repo" switch -q main; printf '#!/bin/bash\necho "somewhere else: a line"\n' > "$repo/scripts/check-skill-rule-changes.sh"
    commit "chore: another stand-in"; git -C "$repo" push -q origin main 2>/dev/null; git -C "$repo" fetch -q origin
    git -C "$repo" switch -q chore/split; git -C "$repo" merge -q --no-edit main
    run --split "$tmp/body.md" >/dev/null 2>&1 || true
    check "--split: a rule line of no known file goes to every part" "somewhere else: a line" 0 cat "$in/part-3/rule-changes"
    git -C "$repo" switch -q chore/floor-file; run "$tmp/body.md" >/dev/null 2>&1 || true
    sections_here() { (cd "$repo" && reading_sections "$(cat "$in/head")" "$(cat "$in/base")" "$in"); }
    rm -f -- "$in/protected"
    check "try section: a missing protected file adds it" "the review input's protected file could not be read" 0 sections_here
    printf 'check-protected-paths: an error\n' > "$in/protected"
    check "try section: an unreadable protected file adds it" "the review input's protected file could not be read" 0 sections_here
    if [ "$fails" = 0 ]; then echo "local-review-prepare.sh self-test: all passed"; else echo "local-review-prepare.sh self-test: $fails failed" >&2; fi
    [ "$fails" = 0 ]
    exit $?
}

case "${1:-}" in
    --self-test) [ "$#" = 1 ] || { echo "$USAGE" >&2; exit 2; }; self_test ;;
    *)
        against="" split=""
        if [ "${1:-}" = --base ] && [ "$#" -ge 3 ]; then against="$2"; shift 2; fi
        if [ "${1:-}" = --split ]; then split=1; shift; fi
        case "$#:${1:-}" in 1:-* | 1:) echo "$USAGE" >&2; exit 2 ;; 1:*) prepare "$1" "$against" "$split" ;; *) echo "$USAGE" >&2; exit 2 ;; esac
        ;;
esac
