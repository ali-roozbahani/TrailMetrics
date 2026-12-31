#!/usr/bin/env bash
# The record of the local reviewer's report per commit, and the decision whether a push of that
# commit is allowed. Used by scripts/claude-hooks/require-local-review.sh (SubagentStop: record;
# PreToolUse: check); the hook is the only caller of `record`.
#
#   local-review-gate.sh record <run-on-sha> [<k>/<n>]  the reviewer's final report on stdin; <k>/<n>: of part k of a split review
#   local-review-gate.sh disposition <sha> <disp>...  one argument per [important] finding, in order
#   local-review-gate.sh check <sha>                  exit 0 allowed, 1 blocked (reason on stderr)
#   local-review-gate.sh not-recorded <sha|-> <reason>  the SubagentStop hook's reason for not recording a review
#   local-review-gate.sh must-read <sha> <base>       the files the reviewer has to read, one per line
#   local-review-gate.sh must-read-full <sha> <base>  those of them that it reads in full, not only their diff
#   local-review-gate.sh read-check <sha> [<report>]  exit 0 when the report names every file it had to read, 1 when not
#   local-review-gate.sh parts <sha> <base>           the parts of a split review, one line `<part><TAB><file>` per changed file
#   local-review-gate.sh split-check <sha>            exit 0 when <sha> has no split review, or a whole one that lets the gate start
#   local-review-gate.sh --self-test
#
# `record` accepts a report only if line 1 is `VERDICT: APPROVE|CHANGES|ESCALATE_TO_HUMAN`, line 2 is
# `REVIEWED_SHA: <full sha>` and that sha equals <run-on-sha> (the sha the reviewer was started on,
# which the hook reads from the reviewer's own transcript) and names a commit of this repository.
# The [blocking] and [important] counts are parsed here from the numbered finding lines
# (`<n>. [blocking]`, `<n>. [important]`), never given by the caller. `check` also blocks on any line
# that mentions `[blocking]` or `[important]` and is not a numbered finding line (`<n>. [blocking]`,
# `<n>. [important]` or `<n>. [note]` at the start, leading spaces allowed): a bullet, a heading or
# prose ("a finding line the gate cannot parse"), so a finding in another format never counts as
# zero. A numbered `[note]` that quotes a tag in its text is fine; a numbered `[blocking]` line that
# quotes `[important]` is one blocking finding.
#
# `check <sha>` allows when the recorded review of exactly that sha has verdict APPROVE, or
# ESCALATE_TO_HUMAN, with zero [blocking] findings, and every [important] finding has a
# disposition recorded for that report: `fixed in <sha>` (the reviewed commit or an ancestor of it,
# not on origin/main), `board record <slug>`, `queued <slug>` (the slug names an entry of the PR queue
# file, scripts/queue/queue.sh, whose status is not `dropped`), `rejected: <reason>` (`human check`
# is not one) or, in an epic subtask's review only, `fixed in a later subtask of epic <slug> subtask <id>: <phrase>`
# (below). Form and the existence of the queue entry are checked, not that the finding is handled.
# A review of another commit never counts.
#
# `fixed in a later subtask of epic <slug> subtask <id>: <phrase>` (owner decision of 2026-12-20, queue entry
# review-later-subtask-disposition): a finding of a subtask's review that a later subtask of the same epic fixes, by the
# words of that subtask's acceptance as the plan on feature/epic/<slug> writes it. The phrase is 15+ characters, starts with
# no space and holds no newline or carriage return. Accepted only when all hold (later_subtask_ok; anything that cannot be
# read is a refusal):
#   1. refs/heads/feature/epic/<slug> and origin/main resolve;
#   2. the review was a subtask review run with --base feature/epic/<slug>: the review's must-read record (written by
#      `record` from git) says `# required, base <B>` with B = merge-base(<sha>, the epic tip); at `disposition` also the
#      live review input: its head is <sha> and its base is B (at `check` the input may be another subtask's by then);
#   3. <sha> is not on the epic branch (not the whole-branch review, not a commit already merged);
#   4. the plan read with `git show feature/epic/<slug>:docs/epics/<slug>.md` (never the working tree) gives, through
#      `python3 -I scripts/epic/start-check.py --acceptance <tmp> <id>`, exit 0 and exactly the lines `SLUG <slug>`,
#      `BRANCH <branch>`, one or more `ACCEPTANCE <item>`, zero or more `GATE_WITH <id> <branch>` and `START_CHECK ok` (a
#      missing script or python3, another exit or empty output is a refusal);
#   5. the phrase is in the text of that subtask's acceptance items (the `ACCEPTANCE ` prefix stripped first), matched
#      with grep -F, never against the whole plan or another subtask;
#   5a. the named subtask is no member of the reviewed subtask's integration unit (owner decisions of 2026-12-20): the
#      mode's GATE_WITH lines are every other member of the named subtask's unit, the transitive closure over gate_with in
#      both directions (a chain S1 -> S3 -> S2 is one unit); no member's branch is the review input's branch (at
#      `disposition`) or contains <sha> (at both moments). Why: the members of an integration unit are gated as one
#      combination that holds their heads, so the full gate of the combination and merge-subtask.sh --gated-at would
#      refuse by condition 6 what the review accepted;
#   6. the subtask is later: no `Epic-Subtask: <id>` trailer in origin/main..<epic tip> (merged, its branch since
#      deleted); a local branch of that name is not merged into the epic tip, does not contain <sha>, and at
#      `disposition` is not the review input's branch (the subtask under review); a branch only on origin, or a ref that
#      does not resolve, is a refusal; no branch at all counts as later, since the plan names the subtask. A new branch
#      with no commit of its own reads as merged and is refused (fail closed).
# Who calls `check` on a subtask's head: the full gate only for the halves of an integration unit, scripts/epic/merge-
# subtask.sh before its merge, both while the subtask is not merged. After the merge the reviewed commit is on the epic
# branch, so condition 3 refuses it; no step checks it then (the push of the integration branch checks its tip, reviewed by
# the whole-branch review, where the form is refused by 2 and 3).
# Its limit: it proves that a local feature/epic/<slug> exists whose plan holds the phrase, not that the epic is real or its
# plan approved (as for the epic base of the must-read list, queue entry review-gate-epic-base-bound); the whole-branch
# review checks each deferred finding against the code.
#
# The files to read (owner decision of 2026-12-16, queue entry reviewer-reads-code-before-cannot-judge). `record` also
# writes <sha>/must-read, which it computes itself from git, never from what the session wrote: the first line is
# `# required, base <sha>` followed by one path per line, or `# not required: ...` while origin/main's
# .claude/skills/pr-review/SKILL.md has no `READ: ` line in its report format (a change is not judged by a rule it adds
# itself; the PR that adds the rule is reviewed under the old one). The list (`must-read <sha> <base>` prints it, and
# scripts/local-review-prepare.sh puts it into the reviewer's message): every file of `git diff <base> <sha>` that is not
# deleted (owner decision of 2026-12-22, queue entry review-unread-diff-files-no-verdict: on #683 a review that had not read
# part of the app's diff counted as a verdict; before, only the files of `must-read-full` were listed). `must-read-full` prints those that
# scripts/check-protected-paths.sh calls protected or that lie under scripts/, .claude/ or config/workflow/: the reviewer
# reads these in full, of the others every line of the diff. The base is the review input's `base` when the input's `head` is <sha> and that base is an ancestor
# of <sha> and either the merge-base of <sha> and origin/main or the tip of a local feature/epic/* branch; otherwise the
# merge-base with origin/main. When the list is required, `check` also blocks:
#   - a report whose fourth line is not `READ: none` or `READ: <file>, <file>, ...`;
#   - a line that says `cannot judge`, in any spelling (CJ_RE), and is not `<n>. [note] cannot judge: <file>: <binary
#     file | generated file | the tools refuse it>: <what was tried>`; the quoted rule line of a `rule-weakened` note
#     is left out (a copy of a skill line, which excuses no file);
#   - a file named both in READ and in a `cannot judge` finding, and a `cannot judge` under another verdict than
#     ESCALATE_TO_HUMAN;
#   - a file of the list that is neither in READ nor in a `cannot judge` finding.
# `read-check` is that reading rule alone, for scripts/local-review-record-verdict.sh, so that an incomplete review stops
# before the full gate and not only at the push: of the recorded report with its recorded list, or of a report in a file.
# It also blocks a review recorded without a list, once the rule binds. Its limit: it checks what the report says it read, not that the
# reviewer read it. A known limit (queue entry review-gate-epic-base-bound): a made-up local feature/epic/* branch is taken
# as an epic base, which can shorten the list; the epic's final review against main reads every file. When origin/main cannot be read, `record` records nothing and `check` blocks a review without a list.
#
# A split review (owner decision of 2026-12-27): a diff too large for one reviewer is read by several, each with a fixed part
# of the files (scripts/local-review-prepare.sh --split starts one). `parts` computes the parts from git alone, so nobody
# chooses them: every changed file, a deleted one too, is in exactly one part. The files are grouped by related code, not by
# count alone: by their top folder (a platform or a layer) and their module (the path before `src`, `Sources` or `Tests`,
# otherwise the first two folders). Whole modules go together while a part stays within MAX_FILES and MAX_LINES (parts_of); a
# module over that is cut between code files, each kept with the test files named after it, also when that makes a part
# larger than the limits.
# `record <sha> <k>/<n>` writes the report of part k to <sha>/parts/<k>/ with its own must-read list (first line
# `# required, base <sha>, part <k> of <n>`). It refuses a number that `parts` does not give, and any part while the READ rule
# is not on origin/main. The parts count only together (join_parts, run by `check`, `disposition`, `read-check` and
# `split-check`): they are computed again from git and compared with the full list of changed files. It blocks when a file is
# in no part or in two, when a part has no report, and when a part's report is incomplete by the rules above (a file of the
# part neither read nor `cannot judge`, a finding line the gate cannot parse). Only then is <sha>/report written: the strictest
# verdict of the parts (CHANGES, which allows nothing, then ESCALATE_TO_HUMAN, then APPROVE; one reviewer lets an escalation
# win over CHANGES, but here that would hide a part that says CHANGES), their PROTECTED and READ files and all their findings,
# numbered through. Every rule above then applies to it as to the report of one reviewer: a [blocking] finding of any part
# blocks, and every [important] one needs its disposition. As a later report of a commit replaces an earlier one, a later
# review by one reviewer sets the parts aside (parts.<n>), and a later part sets the report aside (report.<n>).
#
# Records: ${LOCAL_REVIEWS_DIR:-<state_dir>/local-reviews}/<sha>/report (latest report),
# report.<n> (earlier reports of the same sha, kept), dispositions (first line `report <sha256>`,
# then one disposition per line). Outside the repo; nothing here deletes a record.
#
# Settings: `state_dir` (the records, and the queue file unless QUEUE_FILE is set) and `reviewer_agent` (a name in a message)
# of the project of the current directory (config/workflow/project.json, read with scripts/lib/project-config.sh). When they
# cannot be read, `record` records nothing, and every command that needs the folder fails with a reason that names the file.
#
# `not-recorded <sha|-> <reason>` (the hook's call, like `record`): the SubagentStop hook ends on exit 0 and its stderr
# never reaches the session, so a review it refused to record left no reason anywhere (entry 7 of the queue of
# 2026-12-07: three refusals, no reason). It writes `<time> <reason>` to <sha>/not-recorded (the SHA the reviewer was
# started on, when the hook knows it; scripts/dev/clean-agent-workspace.sh ages it out with the SHA's directory) and to
# not-recorded-last, in the records directory (replaced on every refusal; the cleaner deletes it once it is over 3 days
# old and never counts it as unknown). `check <sha>` with no report
# prints the stored reason for that SHA, or the last one with its time when none names it;
# scripts/local-review-record-verdict.sh does the same. It records no report and allows nothing. When the settings cannot
# be read the records directory is unknown: the line then goes to `.review-not-recorded` in the clone's git directory, which
# both print as the last refusal, until a later refusal or record is written.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
READER="$SCRIPT_DIR/lib/project-config.sh"
REVIEWS_DIR="${LOCAL_REVIEWS_DIR:-}"
SHA_RE='^([0-9a-f]{40}|[0-9a-f]{64})$'

die() { echo "local-review-gate: $*" >&2; exit 1; }

# setting <key>: one value of the project's settings, or 1 with the reason on stdout.
setting() {
    local why
    # shellcheck source=/dev/null
    { [ -f "$READER" ] && . "$READER" && project_config_load && project_config_get "$1"; } 2>/dev/null && return 0
    why="${PROJECT_CONFIG_REASON:-$READER cannot be read}"
    echo "the project's settings (config/workflow/project.json) cannot be used: ${why#config/workflow/project.json: }"
    return 1
}

# need_reviews_dir: sets REVIEWS_DIR, or returns 1 with the reason in SETTINGS_PROBLEM.
SETTINGS_PROBLEM=""
need_reviews_dir() {
    local state
    [ -z "$REVIEWS_DIR" ] || return 0
    state="$(setting state_dir)" || { SETTINGS_PROBLEM="$state"; return 1; }
    REVIEWS_DIR="$state/local-reviews"
}

# git_dir_note: the file for a reason when the records directory is unknown (header, `not-recorded`).
git_dir_note() {
    local common
    common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
    echo "$common/.review-not-recorded"
}

sha256_of() {
    if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

# count_tag <file> <tag>: numbered finding lines with that tag.
count_tag() {
    local n
    n="$(grep -cE "^[[:space:]]*[0-9]+\.[[:space:]]+\[$2\]" "$1" || true)"
    echo "${n:-0}"
}

# must_read_files <sha> <base>: every changed file that is not deleted, one per line, sorted.
must_read_files() {
    local files
    files="$(git -c core.quotepath=off diff --name-only --no-renames --diff-filter=d "$2" "$1")" || return 1
    [ -z "$files" ] || printf '%s\n' "$files" | sort -u
}

# full_read_files <sha> <base>: those of them that are protected or lie under scripts/, .claude/ or config/workflow/.
full_read_files() {
    local files f prot
    local -a list
    files="$(must_read_files "$1" "$2")" || return 1
    [ -n "$files" ] || return 0
    list=()
    while IFS= read -r f; do [ -z "$f" ] || list+=("$f"); done <<<"$files"
    prot="$(cd "$(git rev-parse --show-toplevel)" && bash "$SCRIPT_DIR/check-protected-paths.sh" --files "${list[@]}")" || return 1
    case "$(printf '%s\n' "$prot" | sed -n 1p)" in protected | unprotected) ;; *) return 1 ;; esac
    {
        printf '%s\n' "$prot" | sed -n '2,$p' | sed -E 's/  \(.*\)$//'
        printf '%s\n' "$files" | grep -E '^(scripts/|\.claude/|config/workflow/)' || true
    } | { grep -v '^$' || true; } | sort -u
}

# read_rule_on_main: 0 when origin/main's review skill has the READ line in its report format (the rule binds), 1 when
# it has none, 2 when origin/main cannot be read (no answer: `record` records nothing and `check` blocks). The skill is
# read whole first: a pipe into `grep -q` could end `git show` early and read as "no rule".
read_rule_on_main() {
    local skill
    git rev-parse --verify --quiet origin/main >/dev/null 2>&1 || return 2
    if ! git cat-file -e origin/main:.claude/skills/pr-review/SKILL.md 2>/dev/null; then return 1; fi
    skill="$(git show origin/main:.claude/skills/pr-review/SKILL.md 2>/dev/null)" || return 2
    grep -q '^READ: ' <<<"$skill"
}

# must_read_record <sha>: the content of <sha>/must-read (header), or 1 when it cannot be computed.
must_read_record() {
    local sha="$1" in mb base b rc=0
    read_rule_on_main || rc=$?
    [ "$rc" != 2 ] || return 1
    if [ "$rc" = 1 ]; then
        echo "# not required: origin/main's .claude/skills/pr-review/SKILL.md has no READ line yet (a change is not judged by a rule it adds itself)"
        return 0
    fi
    mb="$(git merge-base "$sha" origin/main 2>/dev/null)" || return 1
    base="$mb"
    in="$(git rev-parse --path-format=absolute --git-path review-input 2>/dev/null)" || in=""
    if [ -n "$in" ] && [ "$(cat "$in/head" 2>/dev/null)" = "$sha" ]; then
        b="$(cat "$in/base" 2>/dev/null)" || b=""
        if [[ "$b" =~ $SHA_RE ]] && git merge-base --is-ancestor "$b" "$sha" 2>/dev/null \
            && { [ "$b" = "$mb" ] || git for-each-ref --format='%(objectname)' 'refs/heads/feature/epic/*' | grep -qx "$b"; }; then
            base="$b"
        fi
    fi
    echo "# required, base $base"
    must_read_files "$sha" "$base"
}

# parts_of <sha> <base>: the parts of a split review (header), one line `<part><TAB><file>` per changed file.
# MAX_FILES and MAX_LINES (changed lines) come from the reviews of the Tracking redesign epic: one reviewer read up to 47
# files and 2611 lines in full, and three tries did not get through 244 files with 22337 lines.
PARTS_PY='
import re, sys

MAX_FILES, MAX_LINES = 40, 2000
MODULE_ENDS = ("src", "Sources", "Tests")
TEST_FOLDER = re.compile(r"tests?$|^test", re.I)


def describe(path):
    """(top folder, module, name up to its first . or +, whether it is in a test folder)"""
    names = path.split("/")
    end = next((i for i, x in enumerate(names[:-1]) if x in MODULE_ENDS and i), None)
    module = "/".join(names[:end] if end else names[:-1][:2]) or "."
    stem = re.split(r"[.+]", names[-1].lstrip("."))[0]
    return names[0] if len(names) > 1 else ".", module, stem, any(TEST_FOLDER.search(x) for x in names[:-1])


def fits(files, lines):
    return len(files) <= MAX_FILES and sum(lines[f] for f in files) <= MAX_LINES


def pack(units, lines):
    """Neighbouring units in as few groups as the limits allow; a unit is never cut."""
    groups = []
    for unit in units:
        if groups and fits(groups[-1] + unit, lines):
            groups[-1] += unit
        else:
            groups.append(list(unit))
    return groups


def code_with_tests(files, info):
    """The files of one module as units: a code file with the test files whose name starts with its name."""
    code = {info[f][2] for f in files if not info[f][3]}
    units = {}
    for f in files:
        key = info[f][2]
        if info[f][3]:
            key = max((c for c in code if key.startswith(c)), key=len, default=key)
        units.setdefault(key, []).append(f)
    return [units[key] for key in sorted(units)]


def split(lines):
    info = {f: describe(f) for f in lines}
    small, large = [], []
    for top in sorted({i[0] for i in info.values()}):
        modules = {}
        for f in sorted(f for f in info if info[f][0] == top):
            modules.setdefault(info[f][1], []).append(f)
        units = []
        for m in sorted(modules):
            units += [modules[m]] if fits(modules[m], lines) else code_with_tests(modules[m], info)
        groups = pack(units, lines)
        (small if len(groups) == 1 else large).extend(groups)
    return pack(small, lines) + large


lines = {}
for record in sys.stdin.buffer.read().decode("utf-8", "surrogateescape").split("\0"):
    if record:
        added, deleted, path = record.split("\t", 2)
        if re.search(r"[\t\r\n]|, ", path):
            sys.exit("a changed file has a tab, a line break or a comma and a space in its name: " + repr(path))
        lines[path] = 0 if added == "-" else int(added) + int(deleted)
out = "".join(f"{k}\t{f}\n" for k, part in enumerate(split(lines), 1) for f in part)
sys.stdout.buffer.write(out.encode("utf-8", "surrogateescape"))
'
parts_of() {
    git diff --numstat --no-renames -z "$2" "$1" | python3 -I -c "$PARTS_PY"
}

# part_count <plan>: the number of parts of a plan that parts_of printed.
part_count() { printf '%s\n' "$1" | tail -n 1 | cut -f1; }

# part_must_read <sha> <base> <k> <plan>: the must-read record of part k: its files of the plan that are not deleted.
part_must_read() {
    local all mine
    all="$(must_read_files "$1" "$2")" || return 1
    mine="$(printf '%s\n' "$4" | awk -F '\t' -v k="$3" '$1 == k { print $2 }')"
    echo "# required, base $2, part $3 of $(part_count "$4")"
    [ -z "$all" ] || grep -xF -e "$all" <<<"$mine" || true
}

# set_aside <path>: moves a record that a later one replaces to the first free <path>.<n>.
set_aside() {
    local n=1
    [ -e "$1" ] || return 0
    while [ -e "$1.$n" ]; do n=$((n + 1)); done
    mv -- "$1" "$1.$n"
}

# part_ok <sha> <base> <k> <plan>: part k's report is of <sha>, over the files the plan gives it, and complete. Blocks, or
# returns 0.
part_ok() {
    local sha="$1" d="$REVIEWS_DIR/$1/parts/$3" want verdict unparsed
    want="$(part_must_read "$1" "$2" "$3" "$4")" || block "its files cannot be listed."
    [ "$(cat "$d/must-read" 2>/dev/null)" = "$want" ] || block "its report was recorded for another list of files."
    [[ "$(sed -n 1p "$d/report")" =~ ^VERDICT:\ (APPROVE|CHANGES|ESCALATE_TO_HUMAN)$ ]] || block "its report has no VERDICT line."
    verdict="${BASH_REMATCH[1]}"
    [ "$(sed -n 2p "$d/report")" = "REVIEWED_SHA: $sha" ] || block "its report is not of ${sha:0:12}."
    [[ "$(sed -n 3p "$d/report")" =~ ^PROTECTED:\ .+$ ]] || block "its report has no PROTECTED line as its third line."
    unparsed="$(count_unparsed "$d/report")"
    [ "$unparsed" -eq 0 ] || block "its report has a finding line the gate cannot parse: $unparsed line(s) mention [blocking] or [important] without being a numbered finding line."
    reading_ok "$d/report" "$d/must-read" "$sha" "$verdict"
}

# join_parts <sha>: nothing without a split review; otherwise the parts' reports as one report (header), or a block that says
# what is missing. REVIEWS_DIR is set.
join_parts() {
    local sha="$1" dir="$REVIEWS_DIR/$1" base="" plan="" n k f v why list ask missing="" verdict=APPROVE prot="" reads="" finds="" tmp
    [ -d "$dir/parts" ] || return 0
    ask="Start the $(reviewer_name) for each part that is missing or incomplete (pr-review, \"A split review\")."
    for f in "$dir"/parts/*/must-read; do
        [ -f "$f" ] || continue
        if [[ "$(sed -n 1p "$f")" =~ ^#\ required,\ base\ ([0-9a-f]+),\ part\ [0-9]+\ of\ [0-9]+$ ]]; then base="${BASH_REMATCH[1]}"; fi
        break
    done
    # On every block below, a whole report that an earlier state of the parts left does not count any more.
    if [ -z "$base" ] || ! plan="$(parts_of "$sha" "$base" 2>/dev/null)" || [ -z "$plan" ]; then
        set_aside "$dir/report"
        block "the parts of the split review of ${sha:0:12} cannot be listed from git. $ask"
    fi
    if [ "$(printf '%s\n' "$plan" | cut -f2- | LC_ALL=C sort)" != "$(git -c core.quotepath=off diff --name-only --no-renames "$base" "$sha" | LC_ALL=C sort)" ]; then
        set_aside "$dir/report"
        block "the parts of the split review of ${sha:0:12} do not hold every changed file exactly once."
    fi
    n="$(part_count "$plan")"
    for ((k = 1; k <= n; k++)); do [ -f "$dir/parts/$k/report" ] || missing="$missing $k"; done
    if [ -n "$missing" ]; then
        set_aside "$dir/report"
        why="$(not_recorded_reason "$sha")"
        block "the split review of ${sha:0:12} is incomplete: of its $n parts, these have no recorded report:$missing. $ask${why:+
$why}"
    fi
    for ((k = 1; k <= n; k++)); do
        if ! why="$(part_ok "$sha" "$base" "$k" "$plan" 2>&1)"; then
            set_aside "$dir/report"
            block "the split review of ${sha:0:12} is incomplete: part $k of $n: ${why#Blocked: } $ask"
        fi
        f="$dir/parts/$k/report"
        case "$(sed -n 1p "$f")" in
            *CHANGES) verdict=CHANGES ;;
            *ESCALATE_TO_HUMAN) [ "$verdict" = CHANGES ] || verdict=ESCALATE_TO_HUMAN ;;
        esac
        v="$(sed -n '3s/^PROTECTED: //p' "$f")"
        [ "$v" = none ] || prot="$prot${prot:+, }$v"
        finds="$finds$(sed -n '5,$p' "$f" | grep -vxE '[[:space:]]*|No findings\.' || true)
"
        # Only the part's own files: a file of another part that this reviewer opened is that part's to name.
        v=", $(sed -n '4s/^READ: //p' "$f"), "
        while IFS= read -r f; do
            case "$v" in *", $f, "*) reads="$reads${reads:+, }$f" ;; esac
        done < <(sed -n '2,$p' "$dir/parts/$k/must-read")
    done
    list="$(must_read_files "$sha" "$base")" || block "the files of ${sha:0:12} cannot be listed."
    tmp="$(mktemp)"
    {
        printf 'VERDICT: %s\nREVIEWED_SHA: %s\nPROTECTED: %s\nREAD: %s\n' "$verdict" "$sha" "${prot:-none}" "${reads:-none}"
        printf '%s' "$finds" | awk '/^[[:space:]]*[0-9]+\.[[:space:]]/ { sub(/^[[:space:]]*[0-9]+/, ++i) } NF { print; any = 1 } END { if (!any) print "No findings." }'
    } >"$tmp"
    if ! cmp -s "$tmp" "$dir/report"; then
        set_aside "$dir/report"
        cp -- "$tmp" "$dir/report"
    fi
    rm -f -- "$tmp"
    printf '# required, base %s\n%s\n' "$base" "$list" >"$dir/must-read"
}

# cmd_parts <sha> <base>
cmd_parts() {
    [ "$#" -eq 2 ] && [[ "$1" =~ $SHA_RE ]] || die "parts: usage: parts <full sha> <base>"
    git cat-file -e "$2^{commit}" 2>/dev/null || die "parts: $2 is not a commit"
    parts_of "$1" "$2" || die "parts: the parts cannot be computed"
}

# cmd_split_check <sha>: for scripts/local-review-record-verdict.sh, so that a split review that is not whole, or that has a
# [blocking] finding under a verdict that lets the full gate start, stops before that gate and not only at the push.
cmd_split_check() {
    local sha="${1:-}" n
    [ "$#" -eq 1 ] && [[ "$sha" =~ $SHA_RE ]] || die "split-check: usage: split-check <full sha>"
    need_reviews_dir || block "$SETTINGS_PROBLEM"
    [ -d "$REVIEWS_DIR/$sha/parts" ] || return 0
    join_parts "$sha"
    n="$(count_tag "$REVIEWS_DIR/$sha/report" blocking)"
    [ "$n" -eq 0 ] || [ "$(sed -n 1p "$REVIEWS_DIR/$sha/report")" = "VERDICT: CHANGES" ] \
        || block "the split review of ${sha:0:12} has $n [blocking] finding(s). Fix them as a new commit and review the new HEAD."
}

# cmd_must_read <must-read|must-read-full> <sha> <base>
cmd_must_read() {
    local cmd="$1"; shift
    [ "$#" -eq 2 ] && [[ "$1" =~ $SHA_RE ]] || die "$cmd: usage: $cmd <full sha> <base>"
    git cat-file -e "$2^{commit}" 2>/dev/null || die "$cmd: $2 is not a commit"
    case "$cmd" in
        must-read) must_read_files "$1" "$2" ;;
        *) full_read_files "$1" "$2" ;;
    esac || die "$cmd: the files cannot be listed"
}

cmd_record() {
    local run_on="${1:-}" part="${2:-}" tmp l1 l2 verdict reviewed dir n state must plan base
    [[ "$run_on" =~ $SHA_RE ]] && [ "$#" -le 2 ] && { [ "$#" -lt 2 ] || [[ "$part" =~ ^[1-9][0-9]{0,3}/[1-9][0-9]{0,3}$ ]]; } \
        || die "record: usage: record <full run-on sha> [<part>/<parts>] < report"
    # Also when LOCAL_REVIEWS_DIR names the folder: a report is recorded only for a project whose settings can be read.
    state="$(setting state_dir)" || die "record: $state"
    REVIEWS_DIR="${REVIEWS_DIR:-$state/local-reviews}"
    tmp="$(mktemp)"
    trap 'rm -f -- "$tmp"' RETURN
    # A report is short; refuse anything large instead of storing it.
    head -c 200000 >"$tmp"
    l1="$(sed -n 1p "$tmp")"
    l2="$(sed -n 2p "$tmp")"
    [[ "$l1" =~ ^VERDICT:\ (APPROVE|CHANGES|ESCALATE_TO_HUMAN)$ ]] || die "record: line 1 is not 'VERDICT: APPROVE|CHANGES|ESCALATE_TO_HUMAN' (NO_VERDICT and free text are never recorded)"
    verdict="${BASH_REMATCH[1]}"
    [[ "$l2" =~ ^REVIEWED_SHA:\ ([0-9a-f]{40}|[0-9a-f]{64})$ ]] || die "record: line 2 is not 'REVIEWED_SHA: <full sha>'"
    reviewed="${BASH_REMATCH[1]}"
    if [ "$reviewed" != "$run_on" ]; then
        # Say where they differ: a model copying 40 hex characters can get one wrong (a slip in the report, or in the
        # prompt's SHA line), which is not a different commit; the same 12-character prefix then looked like no reason.
        pos=""; n=0
        if [ "${#reviewed}" = "${#run_on}" ]; then
            for ((i = 0; i < ${#run_on}; i++)); do
                [ "${reviewed:i:1}" = "${run_on:i:1}" ] || { n=$((n + 1)); pos="$pos $((i + 1))"; }
            done
        fi
        if [ "$n" -gt 0 ] && [ "$n" -le 2 ]; then
            die "record: REVIEWED_SHA $reviewed differs from the sha the reviewer was run on $run_on at character${pos} only: a transcription slip, not another commit. Start the reviewer again with the prompt exactly as scripts/local-review-prepare.sh printed it (copy it, do not retype the SHA)."
        fi
        die "record: REVIEWED_SHA ${reviewed:0:12} differs from the sha the reviewer was run on ${run_on:0:12}"
    fi
    git cat-file -e "$run_on^{commit}" 2>/dev/null || die "record: $run_on is not a commit of this repository"
    must="$(must_read_record "$run_on")" || die "record: the files the reviewer had to read cannot be listed for ${run_on:0:12} (origin/main, the diff or scripts/check-protected-paths.sh)"
    dir="$REVIEWS_DIR/$run_on"
    if [ -n "$part" ]; then
        [[ "$(sed -n 1p <<<"$must")" =~ ^#\ required,\ base\ ([0-9a-f]+)$ ]] || die "record: a split review needs the READ rule on origin/main (part $part of ${run_on:0:12})"
        base="${BASH_REMATCH[1]}"
        plan="$(parts_of "$run_on" "$base")" || die "record: the parts of ${run_on:0:12} cannot be computed"
        n="$(part_count "$plan")"
        [ "${n:-0}" -ge 2 ] && [ "${part#*/}" = "$n" ] && [ "${part%/*}" -le "$n" ] \
            || die "record: $part is no part of ${run_on:0:12}, whose diff makes ${n:-0} part(s) (a split review has two or more); run scripts/local-review-prepare.sh --split again and use its prompts"
        must="$(part_must_read "$run_on" "$base" "${part%/*}" "$plan")" || die "record: the files of part $part cannot be listed"
        # Two parts can end at the same time: the one that finds the whole report already set aside goes on.
        set_aside "$dir/report" 2>/dev/null || [ ! -e "$dir/report" ] || die "record: the earlier report of ${run_on:0:12} cannot be set aside"
        dir="$dir/parts/${part%/*}"
    else
        set_aside "$dir/parts"
    fi
    mkdir -p "$dir"
    set_aside "$dir/report"
    cp -- "$tmp" "$dir/report"
    printf '%s\n' "$must" >"$dir/must-read"
    rm -f -- "$(git_dir_note)"
    echo "recorded ${run_on:0:12}${part:+ part $part}: $verdict, blocking $(count_tag "$dir/report" blocking), important $(count_tag "$dir/report" important)"
}

# count_unparsed <file>: lines that mention [blocking] or [important] and are not a numbered finding line.
count_unparsed() {
    local n
    n="$(grep -E '\[(blocking|important)\]' "$1" | grep -vcE '^[[:space:]]*[0-9]+\.[[:space:]]+\[(blocking|important|note)\]' || true)"
    echo "${n:-0}"
}

# fixed_in_ok <sha-or-prefix> <reviewed sha>: a commit that is the reviewed commit or its ancestor and
# is not on origin/main. Without origin/main there is nothing to compare with: refused.
fixed_in_ok() {
    local full
    full="$(git rev-parse --verify --quiet "$1^{commit}" 2>/dev/null)" || return 1
    git rev-parse --verify --quiet origin/main >/dev/null 2>&1 || return 1
    git merge-base --is-ancestor "$full" "$2" 2>/dev/null || return 1
    ! git merge-base --is-ancestor "$full" origin/main 2>/dev/null
}

# queue_entry_ok <slug>: the queue file has an entry of that slug that is not dropped. The queue file
# is the one scripts/queue/queue.sh reads (tab-separated: order slug branch after kind status pr).
queue_entry_ok() {
    local qf="${QUEUE_FILE:-}"
    if [ -z "$qf" ]; then
        qf="$(setting state_dir)" || { echo "local-review-gate: $qf" >&2; return 1; }
        qf="$qf/queue/queue.tsv"
    fi
    [ -f "$qf" ] || return 1
    awk -F '\t' -v s="$1" '!/^#/ && NF == 7 && $2 == s && $6 != "dropped" { found = 1 } END { exit !found }' "$qf"
}

# later_subtask_ok <slug> <id> <phrase> <reviewed sha> <disposition|check>: the six conditions of the header; on a
# refusal LATER_WHY says which.
LATER_RE='^fixed in a later subtask of epic ([a-z0-9]+(-[a-z0-9]+)*) subtask ([A-Za-z0-9_-]+): ([^ ].{14,})$'
LATER_WHY=""
later_subtask_ok() {
    local slug="$1" id="$2" phrase="$3" sha="$4" moment="$5" tip mb in under="" plan out items log branch bt
    LATER_WHY="feature/epic/$slug or origin/main does not resolve"
    tip="$(git rev-parse --verify --quiet "refs/heads/feature/epic/$slug^{commit}" 2>/dev/null)" || return 1
    git rev-parse --verify --quiet "refs/remotes/origin/main^{commit}" >/dev/null 2>&1 || return 1
    mb="$(git merge-base "$sha" "$tip" 2>/dev/null)" || { LATER_WHY="no merge-base of ${sha:0:12} and feature/epic/$slug"; return 1; }
    LATER_WHY="the review of ${sha:0:12} was not run with --base feature/epic/$slug (its recorded base is not ${mb:0:12})"
    [ "$(sed -n 1p "$REVIEWS_DIR/$sha/must-read" 2>/dev/null)" = "# required, base $mb" ] || return 1
    if [ "$moment" = disposition ]; then
        in="$(git rev-parse --path-format=absolute --git-path review-input 2>/dev/null)" || return 1
        [ "$(cat "$in/head" 2>/dev/null)" = "$sha" ] && [ "$(cat "$in/base" 2>/dev/null)" = "$mb" ] || return 1
        under="$(cat "$in/branch" 2>/dev/null)" || under=""
        [ -n "$under" ] || { LATER_WHY="the review input names no branch"; return 1; }
    fi
    LATER_WHY="${sha:0:12} is already on feature/epic/$slug (the whole-branch review, or a merged subtask)"
    ! git merge-base --is-ancestor "$sha" "$tip" 2>/dev/null || return 1
    LATER_WHY="$SCRIPT_DIR/epic/start-check.py or python3 is missing"
    [ -f "$SCRIPT_DIR/epic/start-check.py" ] && command -v python3 >/dev/null 2>&1 || return 1
    LATER_WHY="the plan cannot be read from feature/epic/$slug:docs/epics/$slug.md"
    plan="$(mktemp)" || return 1
    if ! git show "refs/heads/feature/epic/$slug:docs/epics/$slug.md" >"$plan" 2>/dev/null || [ ! -s "$plan" ]; then
        rm -f -- "$plan"; return 1
    fi
    out="$(python3 -I "$SCRIPT_DIR/epic/start-check.py" --acceptance "$plan" "$id" 2>&1)" || {
        rm -f -- "$plan"; LATER_WHY="start-check.py --acceptance refused: $(printf '%s\n' "$out" | tail -n 1)"; return 1
    }
    rm -f -- "$plan"
    LATER_WHY="the output of start-check.py --acceptance is not in its form"
    [ -n "$out" ] || return 1
    # SLUG, BRANCH, one or more ACCEPTANCE, zero or more GATE_WITH <id> <branch>, START_CHECK ok: in that order.
    printf '%s\n' "$out" | awk -v s="SLUG $slug" '
        NR == 1 { if ($0 != s) bad = 1; next }
        NR == 2 { if ($0 !~ /^BRANCH [^ ]+$/) bad = 1; next }
        { if (prev != "") {
              if (prev ~ /^ACCEPTANCE ./) { if (gw) bad = 1; acc++ }
              else if (prev ~ /^GATE_WITH [A-Za-z0-9_-]+ [^ ]+$/) gw = 1
              else bad = 1 }
          prev = $0; last = $0 }
        END { if (bad || !acc || last != "START_CHECK ok") exit 1 }' || return 1
    branch="$(printf '%s\n' "$out" | sed -n '2s/^BRANCH //p')"
    items="$(printf '%s\n' "$out" | sed -n 's/^ACCEPTANCE //p')"
    LATER_WHY="the phrase is not in the acceptance of subtask $id"
    grep -qF -- "$phrase" <<<"$items" || return 1
    # Not a member of the reviewed subtask's integration unit (condition 5a): the members are gated as one combination,
    # which holds their heads, so a later step would refuse it.
    local pid pbr
    while read -r _ pid pbr; do
        [ -n "$pid" ] || continue
        LATER_WHY="subtask $id and the reviewed subtask are members of one integration unit (gate_with, in either direction and through other members; $pid on $pbr): the unit is gated as one combination that holds their heads, so the form is not for a member of the unit; give the finding another disposition"
        [ "$under" != "$pbr" ] || return 1
        if git show-ref --verify --quiet "refs/heads/$pbr"; then
            git merge-base --is-ancestor "$sha" "refs/heads/$pbr" 2>/dev/null && return 1
        fi
    done <<<"$(printf '%s\n' "$out" | grep '^GATE_WITH ' || true)"
    LATER_WHY="the commits of feature/epic/$slug cannot be read"
    log="$(git log "refs/remotes/origin/main..$tip" --format=%B 2>/dev/null)" || return 1
    LATER_WHY="subtask $id is already merged into feature/epic/$slug (an Epic-Subtask: $id trailer)"
    ! grep -qxF "Epic-Subtask: $id" <<<"$log" || return 1
    if git show-ref --verify --quiet "refs/heads/$branch"; then
        LATER_WHY="the branch $branch of subtask $id does not resolve"
        bt="$(git rev-parse --verify --quiet "refs/heads/$branch^{commit}" 2>/dev/null)" || return 1
        LATER_WHY="$branch is merged into feature/epic/$slug (or has no commit of its own)"
        ! git merge-base --is-ancestor "$bt" "$tip" 2>/dev/null || return 1
        LATER_WHY="$branch contains ${sha:0:12} (the subtask under review)"
        ! git merge-base --is-ancestor "$sha" "$bt" 2>/dev/null || return 1
        [ "$under" != "$branch" ] || return 1
    elif git show-ref --quiet "refs/remotes/origin/$branch"; then
        LATER_WHY="$branch is on origin and not here"
        return 1
    fi
    LATER_WHY=""
    return 0
}

# valid_disposition <disposition> <reviewed sha> <disposition|check>
valid_disposition() {
    local d="$1"
    LATER_WHY=""
    if [[ "$d" =~ ^fixed\ in\ ([0-9a-f]{7,40})$ ]]; then
        fixed_in_ok "${BASH_REMATCH[1]}" "$2"
    elif [[ "$d" =~ ^board\ record\ [a-z0-9]+(-[a-z0-9]+)*$ ]]; then
        return 0
    elif [[ "$d" =~ ^queued\ ([a-z0-9]+(-[a-z0-9]+)*)$ ]]; then
        queue_entry_ok "${BASH_REMATCH[1]}"
    elif [[ "$d" == "fixed in a later subtask"* && ( "$d" == *$'\n'* || "$d" == *$'\r'* ) ]]; then
        LATER_WHY="the phrase holds a newline or a carriage return (grep -F would read it as several patterns)"
        return 1
    elif [[ "$d" =~ $LATER_RE ]]; then
        later_subtask_ok "${BASH_REMATCH[1]}" "${BASH_REMATCH[3]}" "${BASH_REMATCH[4]}" "$2" "$3"
    elif [[ "$d" =~ ^fixed\ in\ a\ later\ subtask ]]; then
        LATER_WHY="not in the form 'fixed in a later subtask of epic <slug> subtask <id>: <phrase of 15+ characters>'"
        return 1
    elif [[ "$d" =~ ^rejected:\ .{15,}$ ]]; then
        return 0
    else
        return 1
    fi
}

cmd_disposition() {
    local sha="${1:-}" dir imp d i=0
    [[ "$sha" =~ $SHA_RE ]] || die "disposition: usage: disposition <full sha> <disposition>..."
    shift
    need_reviews_dir || die "disposition: $SETTINGS_PROBLEM"
    dir="$REVIEWS_DIR/$sha"
    join_parts "$sha"
    [ -f "$dir/report" ] || die "disposition: no review recorded for ${sha:0:12}"
    imp="$(count_tag "$dir/report" important)"
    [ "$#" -eq "$imp" ] || die "disposition: the review of ${sha:0:12} has $imp [important] finding(s), got $# disposition(s)"
    for d in "$@"; do
        i=$((i + 1))
        valid_disposition "$d" "$sha" disposition || die "disposition $i is not 'fixed in <sha>' (the reviewed commit or an ancestor of it, not on origin/main), 'board record <slug>', 'queued <slug>' (an entry of the queue file that is not dropped), 'fixed in a later subtask of epic <slug> subtask <id>: <phrase of its acceptance>' (an epic subtask's review only) or 'rejected: <reason of 15+ characters>': $d${LATER_WHY:+ ($LATER_WHY)}"
    done
    {
        echo "report $(sha256_of "$dir/report")"
        for d in "$@"; do echo "$d"; done
    } >"$dir/dispositions.new"
    if [ -e "$dir/dispositions" ]; then
        i=1
        while [ -e "$dir/dispositions.$i" ]; do i=$((i + 1)); done
        mv -- "$dir/dispositions" "$dir/dispositions.$i"
    fi
    mv -- "$dir/dispositions.new" "$dir/dispositions"
    echo "dispositions recorded for ${sha:0:12}: $imp"
}

block() { echo "Blocked: $*" >&2; exit 1; }

# CJ_RE: the words "cannot judge" in the spellings it knows (grep -iE): cannot, can not, cant, can't, can’t, with any
# characters that are no letter or digit between the two words or none (spaces, `_`, `-`, Markdown such as `**`), and
# judge, judged, judging, at the start of a word. It needs the negation, so "can judge" is not matched, nor is
# "significant judgement". A paraphrase ("unable to judge") or the
# two words split over two lines is not seen: those are the reviewer's words the form check cannot read.
CJ_RE="(^|[^[:alnum:]])can(not|'?t|’t|[^[:alnum:]]+not)[^[:alnum:]]*judg"

# unquoted_rule_line <line>: the line without the quoted rule line of a `rule-weakened` note (pr-review item 10:
# `<n>. [note] rule-weakened: <file> ("<listed text>"): ...`): only the first `("` up to the first `"): ` is taken out, so
# the reviewer's own words after it are still judged. Any other line is printed whole.
unquoted_rule_line() {
    local line="$1" head after rest
    if [[ "$line" =~ ^[[:space:]]*[0-9]+\.[[:space:]]+\[note\]\ rule-weakened:\  ]] && [[ "$line" == *'("'* ]]; then
        head="${line%%\(\"*}"
        after="${line#*\(\"}"
        rest="${after#*\"\): }"
        if [ "$rest" != "$after" ]; then printf '%s\n' "$head: $rest"; return 0; fi
    fi
    printf '%s\n' "$line"
}

# read_check <report> <must-read file> <sha>: the reading rule (header). Blocks, or returns 0.
read_check() {
    local report="$1" list="$2" sha="$3" verdict="${4:-}" l4 read_s cj line f
    l4="$(sed -n 4p "$report")"
    [[ "$l4" =~ ^READ:\ (.+)$ ]] || block "the local review of ${sha:0:12} has no 'READ: <file>, <file>, ...' line as its fourth line: the report names the files it read line by line (pr-review, \"Report format\"). Ask the reviewer again."
    read_s=" ${BASH_REMATCH[1]//, / } "
    [ "$read_s" != " none " ] || read_s=" "
    cj=" "
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        # The quoted rule line of a rule-weakened note is a copy of a skill line, not the reviewer's claim: left out.
        unquoted_rule_line "$line" | grep -qiE "$CJ_RE" || continue
        [[ "$line" =~ ^[[:space:]]*[0-9]+\.[[:space:]]+\[note\]\ cannot\ judge:\ ([^[:space:]:]+):\ (binary\ file|generated\ file|the\ tools\ refuse\ it):\ .+$ ]] \
            || block "the local review of ${sha:0:12} says 'cannot judge' in another form than '<n>. [note] cannot judge: <file>: <binary file | generated file | the tools refuse it>: <what was tried>' (cannot judge is only for a file the reviewer cannot open): $line"
        f="${BASH_REMATCH[1]}"
        case "$read_s" in *" $f "*) block "the local review of ${sha:0:12} names $f both in its READ line and as cannot judge." ;; esac
        [ "$verdict" = ESCALATE_TO_HUMAN ] || block "the local review of ${sha:0:12} says cannot judge for $f but its verdict is $verdict: cannot judge is an escalation (pr-review, \"Verdict rules\")."
        cj="$cj$f "
    done < <(grep -iE "$CJ_RE" "$report" || true)
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        case "$read_s$cj" in *" $f "*) ;; *) block "the local review of ${sha:0:12} does not name $f, a file of the diff that it had to read, in its READ line or in a 'cannot judge' finding. Ask the reviewer again." ;; esac
    done < <(sed -n '2,$p' "$list")
    return 0
}

# reading_ok <report> <must-read file> <sha> <verdict>: the reading rule, by the first line of the list. Blocks, or returns 0.
reading_ok() {
    case "$(sed -n 1p "$2" 2>/dev/null || echo '# not required')" in
        "# not required"*) ;;
        "# required"*) read_check "$1" "$2" "$3" "$4" ;;
        *) block "the list of the files to read of ${3:0:12} is not in its form. Run the $(reviewer_name) again on this commit." ;;
    esac
}

cmd_read_check() {
    local sha="${1:-}" report="${2:-}" verdict
    [[ "$sha" =~ $SHA_RE ]] && [ "$#" -le 2 ] || die "read-check: usage: read-check <full sha> [<report file>]"
    need_reviews_dir || block "$SETTINGS_PROBLEM"
    list="$(mktemp)" # not local: the trap reads it after this function returned
    trap 'rm -f -- "$list"' EXIT
    [ -n "$report" ] || join_parts "$sha"
    if [ -z "$report" ] && [ -f "$REVIEWS_DIR/$sha/must-read" ]; then
        cp -- "$REVIEWS_DIR/$sha/must-read" "$list"
    else
        must_read_record "$sha" >"$list" || block "the files the reviewer had to read cannot be listed for ${sha:0:12} (origin/main, the diff or its base). Run git fetch origin."
    fi
    report="${report:-$REVIEWS_DIR/$sha/report}"
    [ -f "$report" ] || block "there is no report of ${sha:0:12} to check."
    verdict="$(sed -n '1s/^VERDICT: //p' "$report")"
    reading_ok "$report" "$list" "$sha" "$verdict"
}

cmd_not_recorded() {
    local sha="${1:-}" reason="${2:-}" line note
    { [ "$sha" = - ] || [[ "$sha" =~ $SHA_RE ]]; } && [ -n "$reason" ] && [ "$#" -eq 2 ] \
        || die "not-recorded: usage: not-recorded <full sha|-> <reason>"
    line="$(date -u +%Y-%m-%dT%H:%M:%SZ) $(printf '%s' "$reason" | tr '\n' ' ')"
    note="$(git_dir_note)" || note=""
    if ! need_reviews_dir; then
        [ -n "$note" ] || die "not-recorded: $SETTINGS_PROBLEM"
        printf '%s\n' "$line" >"$note"
        return 0
    fi
    [ -z "$note" ] || rm -f -- "$note"
    mkdir -p "$REVIEWS_DIR"
    if [ "$sha" != - ]; then
        mkdir -p "$REVIEWS_DIR/$sha"
        printf '%s\n' "$line" >"$REVIEWS_DIR/$sha/not-recorded"
    fi
    printf '%s\n' "$line" >"$REVIEWS_DIR/not-recorded-last"
}

# not_recorded_reason <sha>: the hook's stored reason for not recording a review of <sha>, or the last one it stored
# for any review (labelled), or nothing. The note in the git directory, when there is one, is newer than the last one.
not_recorded_reason() {
    local f="$REVIEWS_DIR/$1/not-recorded" last
    last="$(git_dir_note)" && [ -f "$last" ] || last="$REVIEWS_DIR/not-recorded-last"
    if [ -f "$f" ]; then
        printf 'The SubagentStop hook did not record the last review of %s: %s\n' "${1:0:12}" "$(cat "$f")"
    elif [ -f "$last" ]; then
        printf "The SubagentStop hook's last refusal (it names no SHA or another one): %s\n" "$(cat "$last")"
    fi
}

# reviewer_name: the reviewer's name for a message that blocks anyway.
reviewer_name() {
    local name
    if name="$(setting reviewer_agent)"; then echo "$name"; else echo reviewer; fi
}

cmd_check() {
    local sha="${1:-}" dir report verdict reviewed blocking imp unparsed lines want got line n=0 why rr
    [[ "$sha" =~ $SHA_RE ]] || die "check: usage: check <full sha>"
    need_reviews_dir || block "$SETTINGS_PROBLEM. So it is not known whether a review of ${sha:0:12} is recorded."
    dir="$REVIEWS_DIR/$sha"
    report="$dir/report"
    join_parts "$sha"
    if [ ! -f "$report" ]; then
        why="$(not_recorded_reason "$sha")"
        block "no local review is recorded for ${sha:0:12}. Run the $(reviewer_name) on this exact commit (pr-review, \"Orchestrator's part\"); a review of another commit does not count.${why:+
$why}"
    fi
    # Re-validate the stored report: a hand-placed or altered file must not pass.
    [[ "$(sed -n 1p "$report")" =~ ^VERDICT:\ (APPROVE|CHANGES|ESCALATE_TO_HUMAN)$ ]] \
        || block "the recorded review of ${sha:0:12} has no VERDICT line (UNKNOWN verdict)."
    verdict="${BASH_REMATCH[1]}"
    [[ "$(sed -n 2p "$report")" =~ ^REVIEWED_SHA:\ ([0-9a-f]{40}|[0-9a-f]{64})$ ]] \
        || block "the recorded review of ${sha:0:12} has no REVIEWED_SHA line."
    reviewed="${BASH_REMATCH[1]}"
    [ "$reviewed" = "$sha" ] || block "the recorded review is of ${reviewed:0:12}, not of ${sha:0:12} (wrong SHA)."
    [ "$verdict" != CHANGES ] || block "the local review of ${sha:0:12} is CHANGES. Fix the findings as a new commit and review the new HEAD."
    blocking="$(count_tag "$report" blocking)"
    imp="$(count_tag "$report" important)"
    unparsed="$(count_unparsed "$report")"
    [ "$unparsed" -eq 0 ] \
        || block "the local review of ${sha:0:12} has a finding line the gate cannot parse: $unparsed line(s) mention [blocking] or [important] without being a numbered finding line ('<n>. [blocking]', '<n>. [important]' or '<n>. [note]'). Ask the reviewer again, in the report format of pr-review."
    [ "$blocking" -eq 0 ] || block "the local review of ${sha:0:12} has $blocking [blocking] finding(s). Fix them as a new commit and review the new HEAD."
    if [ ! -f "$dir/must-read" ]; then
        # A record without a list blocks once the rule binds; before that (the PR that adds it) it is not required.
        rr=0; read_rule_on_main || rr=$?
        [ "$rr" != 2 ] || block "origin/main cannot be read, so it is not known whether the review of ${sha:0:12} had to name the files it read. Run git fetch origin."
        [ "$rr" != 0 ] || block "no list of the files to read is recorded with the review of ${sha:0:12} (record writes it). Run the $(reviewer_name) again on this commit."
    fi
    reading_ok "$report" "$dir/must-read" "$sha" "$verdict"
    if [ "$imp" -gt 0 ]; then
        [ -f "$dir/dispositions" ] || block "the local review of ${sha:0:12} has $imp [important] finding(s) and no dispositions are recorded. Run: scripts/local-review-gate.sh disposition ${sha} '<fixed in <sha> | board record <slug> | queued <slug> | fixed in a later subtask of epic <slug> subtask <id>: <phrase> | rejected: <reason>>' ... ($imp arguments, in report order)."
        want="report $(sha256_of "$report")"
        [ "$(sed -n 1p "$dir/dispositions")" = "$want" ] || block "the dispositions of ${sha:0:12} belong to an earlier report of that commit. Record them again for the latest review."
        lines="$(sed -n '2,$p' "$dir/dispositions")"
        while IFS= read -r line; do
            [ -n "$line" ] || continue
            n=$((n + 1))
            valid_disposition "$line" "$sha" check || block "disposition $n of ${sha:0:12} is not 'fixed in <sha>' (the reviewed commit or an ancestor of it, not on origin/main), 'board record <slug>', 'queued <slug>' (an entry of the queue file that is not dropped), 'fixed in a later subtask of epic <slug> subtask <id>: <phrase of its acceptance>' (an epic subtask's review only) or 'rejected: <reason>': $line${LATER_WHY:+ ($LATER_WHY)}"
        done <<<"$lines"
        got="$n"
        [ "$got" -eq "$imp" ] || block "the review of ${sha:0:12} has $imp [important] finding(s) but $got disposition(s) are recorded."
    fi
    echo "allowed: ${sha:0:12} $verdict, blocking 0, important $imp (all disposed)"
}

self_test() {
    local fx tmp fails=0 repo sha parent unrelated rc name want out mainc later orphan
    fx="$SCRIPT_DIR/local-review-gate-fixtures"
    tmp="$(mktemp -d)"
    trap 'rm -rf -- "$tmp"' RETURN
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null HOME="$tmp" LOCAL_REVIEWS_DIR="$tmp/reviews" QUEUE_FILE="$tmp/queue.tsv"
    repo="$tmp/repo"
    git init -q "$repo"
    git -C "$repo" config user.email t@example.com
    git -C "$repo" config user.name t
    # The settings of another project (reviewer demo-reviewer, state folder ~/demo-state), so that a name left in the code is found.
    local settings_file="$repo/config/workflow/project.json"
    settings() {
        mkdir -p "$(dirname "$settings_file")"
        sed 's#"/srv/demo-state"#"~/demo-state"#' "$SCRIPT_DIR/check-workflow-config-fixtures/project/project.json" >"$settings_file"
    }
    settings
    git -C "$repo" commit -q --allow-empty -m zero
    mainc="$(git -C "$repo" rev-parse HEAD)"
    git -C "$repo" update-ref refs/remotes/origin/main "$mainc"
    git -C "$repo" commit -q --allow-empty -m one
    parent="$(git -C "$repo" rev-parse HEAD)"
    git -C "$repo" commit -q --allow-empty -m two
    sha="$(git -C "$repo" rev-parse HEAD)"
    unrelated="$(printf '%040d' 7)"
    later="$(git -C "$repo" commit-tree -p "$sha" -m three "$sha^{tree}")"
    orphan="$(git -C "$repo" commit-tree -m orphan "$sha^{tree}")"
    cd "$repo"

    # fixture <name> <sha>: the fixture report with @SHA@ replaced.
    fixture() { sed "s/@SHA@/$2/g" "$fx/$1.md"; }
    # run <name> <want exit> <command...>: compare the script's own exit code.
    run() {
        name="$1"; want="$2"; shift 2
        rc=0
        out="$("$@" 2>&1 >/dev/null)" || rc=$?
        if [ "$rc" = "$want" ]; then
            echo "ok   $name (exit $rc)"
        else
            echo "FAIL $name: expected exit $want, got $rc: $out" >&2
            fails=$((fails + 1))
        fi
    }
    rec() { fixture "$1" "$2" | bash "$SCRIPT_DIR/local-review-gate.sh" record "$3"; }
    chk() { bash "$SCRIPT_DIR/local-review-gate.sh" check "$1"; }
    disp() { bash "$SCRIPT_DIR/local-review-gate.sh" disposition "$@"; }
    reset() { rm -rf -- "$LOCAL_REVIEWS_DIR"; }

    reset; run "no review recorded blocks" 1 chk "$sha"
    reset; rec approve "$sha" "$sha" >/dev/null; run "APPROVE allows" 0 chk "$sha"
    reset; rec escalate-no-blocking "$sha" "$sha" >/dev/null; run "ESCALATE_TO_HUMAN without blocking allows" 0 chk "$sha"
    reset; rec escalate-blocking "$sha" "$sha" >/dev/null; run "ESCALATE_TO_HUMAN with blocking blocks" 1 chk "$sha"
    reset; rec changes "$sha" "$sha" >/dev/null; run "CHANGES blocks" 1 chk "$sha"
    reset; run "report with no VERDICT line is not recorded" 1 rec no-verdict "$sha" "$sha"
    reset; run "report with no VERDICT line leaves nothing to check" 1 chk "$sha"
    reset; rec approve "$parent" "$parent" >/dev/null; run "review of the parent commit does not allow HEAD" 1 chk "$sha"
    reset; run "forged REVIEWED_SHA (not the run-on sha) is not recorded" 1 rec approve "$unrelated" "$sha"
    # A one-character slip is refused too, and the message says it is a slip and where.
    last="${sha:39:1}"; other=1; [ "$last" = 1 ] && other=2
    slip="${sha:0:39}$other"
    reset; msg="$(rec approve "$slip" "$sha" 2>&1 >/dev/null)" && rc=0 || rc=$?
    if [ "$rc" = 1 ] && printf '%s' "$msg" | grep -qF "at character 40 only: a transcription slip"; then echo "ok   a one-character slip is refused and named"
    else echo "FAIL a one-character slip: exit $rc: $msg" >&2; fails=$((fails + 1)); fi
    reset; run "run-on sha that is no commit is not recorded" 1 rec approve "$unrelated" "$unrelated"
    # A hand-placed file keyed by the sha but whose REVIEWED_SHA is another commit.
    reset; mkdir -p "$LOCAL_REVIEWS_DIR/$sha"; fixture approve "$parent" >"$LOCAL_REVIEWS_DIR/$sha/report"
    run "hand-placed report of another sha blocks" 1 chk "$sha"
    reset; mkdir -p "$LOCAL_REVIEWS_DIR/$sha"; printf 'APPROVE\n' >"$LOCAL_REVIEWS_DIR/$sha/report"
    run "hand-placed report without VERDICT line blocks" 1 chk "$sha"

    reset; rec two-important "$sha" "$sha" >/dev/null
    run "two importants, none disposed blocks" 1 chk "$sha"
    run "two importants, one disposition is refused" 1 disp "$sha" "board record some-slug"
    run "two importants, one disposition leaves the check blocked" 1 chk "$sha"
    run "human check is not a disposition" 1 disp "$sha" "board record some-slug" "human check"
    run "fixed in an unknown commit is refused" 1 disp "$sha" "board record some-slug" "fixed in deadbee"
    run "rejected without a reason is refused" 1 disp "$sha" "board record some-slug" "rejected:"
    run "two valid dispositions are recorded" 0 disp "$sha" "board record some-slug" "rejected: the null case cannot happen, see the guard in start()"
    run "two importants, both disposed allows" 0 chk "$sha"
    # A new report of the same commit invalidates the dispositions of the old one.
    rec three-important "$sha" "$sha" >/dev/null
    run "dispositions of an earlier report do not carry over" 1 chk "$sha"

    reset; rec three-important "$sha" "$sha" >/dev/null
    run "three valid dispositions are recorded" 0 disp "$sha" "fixed in ${parent:0:7}" "board record flake-some-test" "rejected: the reviewer misread the diff, line is in a comment"
    run "three importants, three dispositions allows" 0 chk "$sha"
    reset; rec approve "$sha" "$sha" >/dev/null
    run "no importants: a disposition is refused" 1 disp "$sha" "board record x-y"
    # fixed in <commit>: the reviewed commit or an ancestor of it, not on origin/main.
    reset; rec two-important "$sha" "$sha" >/dev/null
    run "fixed in the reviewed commit is recorded" 0 disp "$sha" "fixed in ${sha:0:7}" "board record some-slug"
    run "fixed in a descendant of the reviewed commit is refused" 1 disp "$sha" "fixed in ${later:0:7}" "board record some-slug"
    run "fixed in an unrelated commit is refused" 1 disp "$sha" "fixed in ${orphan:0:7}" "board record some-slug"
    run "fixed in a commit on origin/main is refused" 1 disp "$sha" "fixed in ${mainc:0:7}" "board record some-slug"
    # check re-validates hand-placed dispositions the same way.
    forge() { { echo "report $(sha256_of "$LOCAL_REVIEWS_DIR/$sha/report")"; printf '%s\n' "$@"; } >"$LOCAL_REVIEWS_DIR/$sha/dispositions"; }
    forge "fixed in ${parent:0:7}" "board record some-slug"; run "check: fixed in an ancestor allows" 0 chk "$sha"
    forge "fixed in ${later:0:7}" "board record some-slug"; run "check: fixed in a descendant blocks" 1 chk "$sha"
    forge "fixed in ${orphan:0:7}" "board record some-slug"; run "check: fixed in an unrelated commit blocks" 1 chk "$sha"
    forge "fixed in ${mainc:0:7}" "board record some-slug"; run "check: fixed in a commit on origin/main blocks" 1 chk "$sha"
    # queued <slug>: an entry of the queue file (scripts/queue/queue.sh) that is not dropped.
    reset; rec two-important "$sha" "$sha" >/dev/null
    run "queued without a queue file is refused" 1 disp "$sha" "queued some-entry" "board record some-slug"
    printf '1\tsome-entry\tchore/some-entry\t-\tagent\tplanned\t-\n2\told-entry\tchore/old-entry\t-\tagent\tdropped\t-\n' >"$QUEUE_FILE"
    run "queued with a slug that is no entry is refused" 1 disp "$sha" "queued other-entry" "board record some-slug"
    run "queued with a dropped entry is refused" 1 disp "$sha" "queued old-entry" "board record some-slug"
    run "queued with an empty slug is refused" 1 disp "$sha" "queued " "board record some-slug"
    run "queued with a slug that is not kebab-case is refused" 1 disp "$sha" "queued Some_Entry" "board record some-slug"
    run "queued with extra words is refused" 1 disp "$sha" "queued some-entry now" "board record some-slug"
    run "an unknown form is refused" 1 disp "$sha" "deferred some-entry" "board record some-slug"
    run "queued with an open entry is recorded" 0 disp "$sha" "queued some-entry" "rejected: the null case cannot happen, see the guard in start()"
    run "check: queued with an open entry allows" 0 chk "$sha"
    forge "queued old-entry" "board record some-slug"; run "check: queued with a dropped entry blocks" 1 chk "$sha"
    forge "queued some-entry" "board record some-slug"; run "check: queued with an open entry allows (forged file)" 0 chk "$sha"
    rm -f "$QUEUE_FILE"; run "check: queued after the queue file is gone blocks" 1 chk "$sha"
    # Fail closed on finding lines the strict parser does not see.
    reset; rec bullet-blocking "$sha" "$sha" >/dev/null; run "a bullet-formatted [blocking] finding blocks" 1 chk "$sha"
    reset; rec bullet-important "$sha" "$sha" >/dev/null; run "a bullet-formatted [important] finding blocks" 1 chk "$sha"
    reset; rec prose-mention "$sha" "$sha" >/dev/null; run "a prose line mentioning a tag blocks" 1 chk "$sha"
    reset; rec prose-no-findings "$sha" "$sha" >/dev/null; run "the prose line 'No [blocking] findings.' blocks" 1 chk "$sha"
    reset; rec note-quotes-blocking "$sha" "$sha" >/dev/null; run "a numbered [note] that quotes [blocking] allows" 0 chk "$sha"
    reset; out="$(rec blocking-quotes-important "$sha" "$sha")"
    case "$out" in *"blocking 1, important 0") echo "ok   a numbered [blocking] line that quotes [important] is counted once, as blocking" ;; *) echo "FAIL blocking line quoting [important] is not counted once: $out" >&2; fails=$((fails + 1)) ;; esac
    [ -f "$LOCAL_REVIEWS_DIR/$sha/report" ] && echo "ok   records are kept" || { echo "FAIL records are kept" >&2; fails=$((fails + 1)); }
    # not-recorded: the hook's reason reaches `check` (the hook's stderr never reaches the session).
    local nr_sha
    nr_sha="$(printf '%040d' 7)"
    out="$("$SCRIPT_DIR/local-review-gate.sh" not-recorded "$nr_sha" "the reviewer ran in /x, not in the review tree" 2>&1)" && rc=0 || rc=$?
    [ "$rc" = 0 ] && echo "ok   not-recorded stores a reason" || { echo "FAIL not-recorded: exit $rc: $out" >&2; fails=$((fails + 1)); }
    out="$("$SCRIPT_DIR/local-review-gate.sh" check "$nr_sha" 2>&1)" && rc=0 || rc=$?
    case "$rc:$out" in 1:*"did not record the last review of ${nr_sha:0:12}: "*"not in the review tree"*) echo "ok   check prints the stored reason for that SHA" ;;
        *) echo "FAIL check does not print the stored reason: exit $rc: $out" >&2; fails=$((fails + 1)) ;; esac
    "$SCRIPT_DIR/local-review-gate.sh" not-recorded - "no 'SHA: <full sha>' line in the reviewer's first message" >/dev/null 2>&1
    out="$("$SCRIPT_DIR/local-review-gate.sh" check "$(printf '%040d' 8)" 2>&1)" && rc=0 || rc=$?
    case "$rc:$out" in 1:*"last refusal (it names no SHA or another one): "*"no 'SHA: <full sha>' line"*) echo "ok   check prints the last reason when none names the SHA" ;;
        *) echo "FAIL check does not print the last reason: exit $rc: $out" >&2; fails=$((fails + 1)) ;; esac
    out="$("$SCRIPT_DIR/local-review-gate.sh" check "$nr_sha" 2>&1)" && rc=0 || rc=$?
    case "$out" in *"did not record the last review of ${nr_sha:0:12}"*) echo "ok   a reason for the SHA wins over the last one" ;;
        *) echo "FAIL a reason for the SHA does not win: $out" >&2; fails=$((fails + 1)) ;; esac
    [ ! -e "$LOCAL_REVIEWS_DIR/$nr_sha/report" ] && echo "ok   not-recorded records no report" || { echo "FAIL not-recorded wrote a report" >&2; fails=$((fails + 1)); }
    out="$("$SCRIPT_DIR/local-review-gate.sh" not-recorded "$nr_sha" 2>&1)" && rc=0 || rc=$?
    [ "$rc" = 1 ] && echo "ok   not-recorded without a reason is a usage error" || { echo "FAIL not-recorded without a reason: exit $rc" >&2; fails=$((fails + 1)); }

    # The settings: the state folder for the records and the queue, the reviewer's name, and what happens without them.
    says() { # says <name> <text>: the message of the last `run` holds it
        case "$out" in *"$2"*) echo "ok   $1" ;; *) echo "FAIL $1: no '$2' in: $out" >&2; fails=$((fails + 1)) ;; esac
    }
    local note="$repo/.git/.review-not-recorded" env_dir="$LOCAL_REVIEWS_DIR" state="$tmp/demo-state"
    reset
    run "no record: blocked" 1 chk "$sha"; says "the message names the settings' reviewer" "Run the demo-reviewer on this exact commit"
    rm -f "$settings_file"
    run "settings missing: nothing is recorded, LOCAL_REVIEWS_DIR set or not" 1 rec approve "$sha" "$sha"
    says "settings missing: the reason names the file" "config/workflow/project.json"
    [ ! -e "$env_dir/$sha/report" ] && echo "ok   settings missing: no report was written" || { echo "FAIL settings missing: a report was written" >&2; fails=$((fails + 1)); }
    unset LOCAL_REVIEWS_DIR QUEUE_FILE
    run "settings missing: check blocks" 1 chk "$sha"; says "settings missing: check names the file" "(config/workflow/project.json) cannot be used: is missing"
    run "settings missing: a disposition is refused" 1 disp "$sha" "board record some-slug"; says "settings missing: the disposition's reason names the file" "config/workflow/project.json"
    run "settings missing: not-recorded keeps the reason in the git directory" 0 bash "$SCRIPT_DIR/local-review-gate.sh" not-recorded - "the settings were broken"
    settings
    run "settings repaired: check blocks, no review is recorded" 1 chk "$sha"; says "settings repaired: check prints the kept reason" "the settings were broken"
    run "a later reason goes to the state folder" 0 bash "$SCRIPT_DIR/local-review-gate.sh" not-recorded - "a later reason"
    run "check blocks with the later reason" 1 chk "$sha"; says "check prints the later reason" "a later reason"
    [ ! -e "$note" ] && echo "ok   the kept reason is gone after a later one" || { echo "FAIL the kept reason stays" >&2; fails=$((fails + 1)); }
    run "a report is recorded in the settings' state folder" 0 rec two-important "$sha" "$sha"
    [ -f "$state/local-reviews/$sha/report" ] && echo "ok   the report is in the state folder" || { echo "FAIL no report in $state" >&2; fails=$((fails + 1)); }
    run "no queue file in the state folder: queued is refused" 1 disp "$sha" "queued some-entry" "board record some-slug"
    mkdir -p "$state/queue"; printf '1\tsome-entry\tchore/some-entry\t-\tagent\tplanned\t-\n' >"$state/queue/queue.tsv"
    run "the queue file of the state folder is read" 0 disp "$sha" "queued some-entry" "board record some-slug"
    run "check allows with both" 0 chk "$sha"
    rm -f "$settings_file"; LOCAL_REVIEWS_DIR="$state/local-reviews" run "settings missing: a queued disposition blocks" 1 chk "$sha"
    settings
    export LOCAL_REVIEWS_DIR="$env_dir" QUEUE_FILE="$tmp/queue.tsv"

    # The files to read (queue entry reviewer-reads-code-before-cannot-judge): a repository whose origin/main has the READ
    # rule in its review skill, and a commit that changes a script, a skill, a settings file and a doc, and deletes a script.
    local r2="$tmp/repo2" s2 rd
    git init -q -b main "$r2"
    git -C "$r2" config user.email t@example.com
    git -C "$r2" config user.name t
    mkdir -p "$r2/config/workflow" "$r2/.github" "$r2/.claude/skills/pr-review" "$r2/scripts" "$r2/docs"
    sed 's#"/srv/demo-state"#"~/demo-state"#' "$SCRIPT_DIR/check-workflow-config-fixtures/project/project.json" >"$r2/config/workflow/project.json"
    printf '/scripts/ @owner\n/.github/ @owner\n' >"$r2/.github/CODEOWNERS"
    printf '# Review\n\n```\nVERDICT: <v>\nREVIEWED_SHA: <sha>\nPROTECTED: none\nREAD: none | <file>, <file>\n```\n' >"$r2/.claude/skills/pr-review/SKILL.md"
    echo old >"$r2/scripts/old.sh"; echo doc >"$r2/docs/a.md"
    git -C "$r2" add -A && git -C "$r2" commit -q -m base
    git -C "$r2" update-ref refs/remotes/origin/main "$(git -C "$r2" rev-parse HEAD)"
    echo new >"$r2/scripts/new.sh"; echo rule >"$r2/.claude/skills/s.md"; echo '{}' >"$r2/config/workflow/x.json"
    echo doc2 >"$r2/docs/a.md"; git -C "$r2" rm -q scripts/old.sh
    git -C "$r2" add -A && git -C "$r2" commit -q -m change
    s2="$(git -C "$r2" rev-parse HEAD)"
    cd "$r2"
    rd() { # rd <READ line> [<finding line>]: records a report of s2 with that fourth line
        { printf 'VERDICT: ESCALATE_TO_HUMAN\nREVIEWED_SHA: %s\nPROTECTED: scripts/new.sh\n%s\n' "$s2" "$1"
          printf '%s\n' "${2:-1. [note] protected path: scripts/new.sh: the owner merges}"; } \
            | bash "$SCRIPT_DIR/local-review-gate.sh" record "$s2" >/dev/null
    }
    local full=".claude/skills/s.md, config/workflow/x.json, scripts/new.sh"
    local all="$full, docs/a.md"
    reset; rd "READ: $all"
    run "read rule: READ names every must-read file: allowed" 0 chk "$s2"
    case "$(cat "$LOCAL_REVIEWS_DIR/$s2/must-read")" in
        "# required, base "*$'\n.claude/skills/s.md\nconfig/workflow/x.json\ndocs/a.md\nscripts/new.sh') echo "ok   read rule: record lists every changed file itself, a doc too, not a deleted file" ;;
        *) echo "FAIL read rule: the recorded list is: $(cat "$LOCAL_REVIEWS_DIR/$s2/must-read")" >&2; fails=$((fails + 1)) ;; esac
    case "$(bash "$SCRIPT_DIR/local-review-gate.sh" must-read-full "$s2" "$(git -C "$r2" rev-parse origin/main)")" in
        $'.claude/skills/s.md\nconfig/workflow/x.json\nscripts/new.sh') echo "ok   read rule: must-read-full lists the protected and scripts/.claude/config files only" ;;
        *) echo "FAIL read rule: must-read-full printed another list" >&2; fails=$((fails + 1)) ;; esac
    # Every changed file, not only the protected ones (queue entry review-unread-diff-files-no-verdict).
    rdc() { bash "$SCRIPT_DIR/local-review-gate.sh" read-check "$@"; }
    run "read rule: read-check allows the full list" 0 rdc "$s2"
    reset; rd "READ: $full"
    run "read rule: an unprotected file missing from READ: blocked" 1 chk "$s2"; says "read rule: the unprotected file is named" "does not name docs/a.md"
    run "read rule: read-check blocks it too" 1 rdc "$s2"; says "read rule: read-check names the file" "does not name docs/a.md"
    cp "$LOCAL_REVIEWS_DIR/$s2/report" "$tmp/r2-report"; reset
    run "read rule: read-check of a report in a file, with nothing recorded" 1 rdc "$s2" "$tmp/r2-report"; says "read rule: the file's gap is named" "does not name docs/a.md"
    run "read rule: read-check with no report" 1 rdc "$s2"; says "read rule: the missing report is named" "there is no report"
    run "read rule: read-check without a full sha refuses" 1 rdc abc; says "read rule: read-check's usage is named" "usage: read-check <full sha>"
    reset; rd "1. [note] protected path: scripts/new.sh: the owner merges" "No findings."
    run "read rule: no READ line: blocked" 1 chk "$s2"; says "read rule: the reason names the READ line" "no 'READ: <file>, <file>, ...' line"
    reset; rd "READ: .claude/skills/s.md, docs/a.md, scripts/new.sh"
    run "read rule: a must-read file missing from READ: blocked" 1 chk "$s2"; says "read rule: the missing file is named" "does not name config/workflow/x.json"
    reset; rd "READ: .claude/skills/s.md, docs/a.md, scripts/new.sh" "1. [note] cannot judge: config/workflow/x.json: binary file: Read returned no text"
    run "read rule: cannot judge with a file and a listed reason: allowed" 0 chk "$s2"
    reset; rd "READ: .claude/skills/s.md, docs/a.md, scripts/new.sh" "1. [note] cannot judge: the protected-path escalation hands it to the human"
    run "read rule: cannot judge without a file: blocked" 1 chk "$s2"; says "read rule: the reason names the form" "in another form than"
    reset; rd "READ: .claude/skills/s.md, docs/a.md, scripts/new.sh" "1. [note] cannot judge: config/workflow/x.json: did not read it: too long"
    run "read rule: cannot judge with another reason: blocked" 1 chk "$s2"
    reset; rd "READ: $all" "1. [note] cannot judge: scripts/new.sh: binary file: Read returned no text"
    run "read rule: cannot judge for a file in READ: blocked" 1 chk "$s2"; says "read rule: both are named" "both in its READ line and as cannot judge"
    reset; rd "READ: $all"; rm -f "$LOCAL_REVIEWS_DIR/$s2/must-read"
    run "read rule: no must-read recorded: blocked" 1 chk "$s2"
    # The review input's base counts only when it is the merge-base or an epic branch's tip: an input base that would
    # shorten the diff is not used.
    reset; mkdir -p "$r2/.git/review-input"; echo "$s2" >"$r2/.git/review-input/head"; echo "$s2" >"$r2/.git/review-input/base"
    rd "READ: $all"
    run "read rule: an input base that is no merge-base is not used (the list stays whole)" 0 chk "$s2"
    case "$(sed -n 1p "$LOCAL_REVIEWS_DIR/$s2/must-read")" in "# required, base $(git -C "$r2" rev-parse origin/main)") echo "ok   read rule: record took the merge-base, not the input's base" ;;
        *) echo "FAIL read rule: the recorded base is: $(sed -n 1p "$LOCAL_REVIEWS_DIR/$s2/must-read")" >&2; fails=$((fails + 1)) ;; esac
    reset; rd "READ: none"
    run "read rule: READ none with files to read: blocked" 1 chk "$s2"
    # Quoted rule lines and other spellings (queue entry review-gate-cannot-judge-quoted-lines).
    local q='1. [note] rule-weakened: .claude/skills/s.md ("- `cannot judge` is only for a file you cannot open"): reworded, same force'
    reset; rd "READ: $all" "$q"
    run "read rule: a rule-weakened note quoting a line with the words: allowed" 0 chk "$s2"
    reset; rd "READ: $all" "$q; I cannot judge the rest"
    run "read rule: the same note with the words outside the quote: blocked" 1 chk "$s2"
    reset; rd "READ: $all" "1. [note] critical: scripts/new.sh: I can not judge this part"
    run "read rule: can not judge: blocked" 1 chk "$s2"
    reset; rd "READ: $all" "1. [note] critical: scripts/new.sh: I cannot  judge this part"
    run "read rule: cannot judge with two spaces: blocked" 1 chk "$s2"
    reset; rd "READ: $all" "1. [note] critical: scripts/new.sh: I can't judge this part"
    run "read rule: can't judge: blocked" 1 chk "$s2"
    reset; rd "READ: $all" "1. [note] critical: scripts/new.sh: Cannot judged here"
    run "read rule: Cannot judged: blocked" 1 chk "$s2"
    local v
    for v in "cant judge" "cannotjudge" "cannot **judge**" "can_not_judge"; do
        reset; rd "READ: $all" "1. [note] critical: scripts/new.sh: I $v this part"
        run "read rule: '$v': blocked" 1 chk "$s2"
    done
    reset; rd "READ: $all" "1. [note] critical: scripts/new.sh: I can judge this part, and it is wrong"
    run "read rule: 'can judge' (no negation) is not taken for cannot judge" 0 chk "$s2"
    reset; rd "READ: $all" "1. [note] critical: scripts/new.sh: a significant judgement call"
    run "read rule: 'significant judgement' is not taken for cannot judge" 0 chk "$s2"
    reset; rd "READ: .claude/skills/s.md, docs/a.md, scripts/new.sh" '1. [note] rule-weakened: .claude/skills/s.md ("1. [note] cannot judge: config/workflow/x.json: binary file: x"): same force'
    run "read rule: a quoted fixed-form cannot judge does not excuse a file" 1 chk "$s2"; says "read rule: the unexcused file is named" "does not name config/workflow/x.json"
    # The local review of dd97bb13: cannot judge escalates; a path git would quote; an origin/main that cannot be read.
    reset; { printf 'VERDICT: APPROVE\nREVIEWED_SHA: %s\nPROTECTED: none\nREAD: .claude/skills/s.md, docs/a.md, scripts/new.sh\n' "$s2"
             printf '1. [note] cannot judge: config/workflow/x.json: binary file: Read returned no text\n'; } \
        | bash "$SCRIPT_DIR/local-review-gate.sh" record "$s2" >/dev/null
    run "read rule: cannot judge under APPROVE: blocked" 1 chk "$s2"; says "read rule: the reason names the verdict" "cannot judge is an escalation"
    printf 'x\n' >"$r2/scripts/ünï.sh"; git -C "$r2" add -A && git -C "$r2" commit -q -m "a name git would quote"
    case "$(bash "$SCRIPT_DIR/local-review-gate.sh" must-read "$(git -C "$r2" rev-parse HEAD)" "$(git -C "$r2" rev-parse origin/main)")" in
        *"scripts/ünï.sh"*) echo "ok   read rule: a path with non-ASCII characters stays in the list" ;;
        *) echo "FAIL read rule: the non-ASCII path fell out of the list" >&2; fails=$((fails + 1)) ;; esac
    git -C "$r2" reset -q --hard "$s2"
    git -C "$r2" update-ref -d refs/remotes/origin/main
    reset; run "read rule: origin/main cannot be read: nothing is recorded" 1 rd "READ: $all"
    mkdir -p "$LOCAL_REVIEWS_DIR/$s2"; printf 'VERDICT: APPROVE\nREVIEWED_SHA: %s\nPROTECTED: none\nREAD: none\nNo findings.\n' "$s2" >"$LOCAL_REVIEWS_DIR/$s2/report"
    run "read rule: origin/main cannot be read: a review without a list blocks" 1 chk "$s2"; says "read rule: the reason names origin/main" "origin/main cannot be read"
    git -C "$r2" update-ref refs/remotes/origin/main "$(git -C "$r2" rev-parse HEAD~1)"
    # Without the rule on origin/main (the PR that adds it, or a project without it): not required.
    git -C "$r2" update-ref refs/remotes/origin/main "$(git -C "$r2" rev-parse HEAD~1)"
    printf '# Review\n' >"$r2/.claude/skills/pr-review/SKILL.md"; git -C "$r2" commit -q -am "no rule"
    git -C "$r2" update-ref refs/remotes/origin/main "$(git -C "$r2" rev-parse HEAD)"
    reset; rd "1. [note] protected path: scripts/new.sh: the owner merges" "No findings."
    run "read rule: origin/main without the rule: a report without READ is allowed" 0 chk "$s2"
    case "$(sed -n 1p "$LOCAL_REVIEWS_DIR/$s2/must-read")" in "# not required"*) echo "ok   read rule: record says not required" ;;
        *) echo "FAIL read rule: not required expected: $(sed -n 1p "$LOCAL_REVIEWS_DIR/$s2/must-read")" >&2; fails=$((fails + 1)) ;; esac

    # A split review (header; owner decision of 2026-12-27): a repository whose diff makes three parts. Part 1: back/ (one
    # changed, one deleted file) and docs/; part 2: List with its test; part 3: Panel with its test, together over MAX_LINES.
    local r3="$tmp/repo3" s3 b3 got3
    git init -q -b main "$r3"
    git -C "$r3" config user.email t@example.com
    git -C "$r3" config user.name t
    mkdir -p "$r3/config/workflow" "$r3/.github" "$r3/.claude/skills/pr-review" "$r3/back/src" "$r3/docs" "$r3/front/ui/src/main" "$r3/front/ui/src/test"
    cp "$r2/config/workflow/project.json" "$r3/config/workflow/project.json"
    printf '/scripts/ @owner\n' >"$r3/.github/CODEOWNERS"
    printf '# Review\n\nREAD: none | <file>, <file>\n' >"$r3/.claude/skills/pr-review/SKILL.md"
    echo x >"$r3/back/src/gone.k"
    git -C "$r3" add -A && git -C "$r3" commit -q -m base
    b3="$(git -C "$r3" rev-parse HEAD)"
    git -C "$r3" update-ref refs/remotes/origin/main "$b3"
    git -C "$r3" rm -q back/src/gone.k; mkdir -p "$r3/back/src"
    echo x >"$r3/back/src/core.k"; echo x >"$r3/docs/a.md"
    lines3() { awk -v n="$1" 'BEGIN { for (i = 0; i < n; i++) print i }'; }
    lines3 300 >"$r3/front/ui/src/main/List.k"; lines3 10 >"$r3/front/ui/src/test/ListTest.k"
    lines3 1500 >"$r3/front/ui/src/main/Panel.k"; lines3 800 >"$r3/front/ui/src/test/PanelCameraTest.k"
    git -C "$r3" add -A && git -C "$r3" commit -q -m change
    s3="$(git -C "$r3" rev-parse HEAD)"
    cd "$r3"
    got3="$(bash "$SCRIPT_DIR/local-review-gate.sh" parts "$s3" "$b3")"
    if [ "$got3" = $'1\tback/src/core.k\n1\tback/src/gone.k\n1\tdocs/a.md\n2\tfront/ui/src/main/List.k\n2\tfront/ui/src/test/ListTest.k\n3\tfront/ui/src/main/Panel.k\n3\tfront/ui/src/test/PanelCameraTest.k' ]; then
        echo "ok   split: every changed file is in one part, by module, each code file with its tests"
    else
        echo "FAIL split: the parts are: $got3" >&2; fails=$((fails + 1))
    fi
    local P1="back/src/core.k, docs/a.md" P2L="front/ui/src/main/List.k, front/ui/src/test/ListTest.k" P3L="front/ui/src/main/Panel.k, front/ui/src/test/PanelCameraTest.k"
    prt() { # prt <k>/<n> <verdict> <READ files> [<finding line>]: records a part's report
        printf 'VERDICT: %s\nREVIEWED_SHA: %s\nPROTECTED: none\nREAD: %s\n%s\n' "$2" "$s3" "$3" "${4:-No findings.}" \
            | bash "$SCRIPT_DIR/local-review-gate.sh" record "$s3" "$1" >/dev/null
    }
    spl() { bash "$SCRIPT_DIR/local-review-gate.sh" split-check "$s3"; }
    blocked3() { # blocked3 <what> <reason>: check and split-check both block, with that reason, and no whole report is left
        run "split: $1: check blocks" 1 chk "$s3"; says "split: $1: the reason" "$2"
        run "split: $1: split-check blocks (so the full gate does not start)" 1 spl; says "split: $1: split-check's reason" "$2"
    }
    no_report3() { [ ! -e "$LOCAL_REVIEWS_DIR/$s3/report" ] && echo "ok   split: $1: no whole report" || { echo "FAIL split: $1: a whole report is there" >&2; fails=$((fails + 1)); }; }
    all3() { reset; prt 1/3 APPROVE "$P1"; prt 2/3 APPROVE "$P2L"; prt 3/3 APPROVE "$P3L"; }
    all3; run "split: every part complete: allowed" 0 chk "$s3"; run "split: every part complete: split-check passes" 0 spl
    case "$(cat "$LOCAL_REVIEWS_DIR/$s3/report")" in
        "VERDICT: APPROVE"$'\n'"REVIEWED_SHA: $s3"$'\nPROTECTED: none\nREAD: '"$P1, $P2L, $P3L"$'\nNo findings.') echo "ok   split: the whole report names the files of all parts" ;;
        *) echo "FAIL split: the whole report is: $(cat "$LOCAL_REVIEWS_DIR/$s3/report")" >&2; fails=$((fails + 1)) ;; esac
    run "split: split-check without a split review passes" 0 bash "$SCRIPT_DIR/local-review-gate.sh" split-check "$b3"
    # A part with no report.
    reset; prt 1/3 APPROVE "$P1"; prt 3/3 APPROVE "$P3L"
    blocked3 "a part is missing" "these have no recorded report: 2"; no_report3 "a part is missing"
    # A file left out: of a part's READ line, also when another part's reviewer names it, and of the parts themselves.
    reset; prt 1/3 APPROVE "$P1"; prt 2/3 APPROVE "front/ui/src/main/List.k"; prt 3/3 APPROVE "$P3L"
    blocked3 "a part leaves out a file" "part 2 of 3: the local review of ${s3:0:12} does not name front/ui/src/test/ListTest.k"; no_report3 "a part leaves out a file"
    reset; prt 1/3 APPROVE "$P1"; prt 2/3 APPROVE "front/ui/src/main/List.k"; prt 3/3 APPROVE "$P3L, front/ui/src/test/ListTest.k"
    blocked3 "another part names the file left out" "does not name front/ui/src/test/ListTest.k"
    all3; sed -i.bak '/ListTest/d' "$LOCAL_REVIEWS_DIR/$s3/parts/2/must-read"
    blocked3 "a part's own list lacks a file" "part 2 of 3: its report was recorded for another list of files"
    local cut3="$tmp/cut-gate"
    mkdir -p "$cut3"; cp -R "$SCRIPT_DIR/lib" "$SCRIPT_DIR/check-protected-paths.sh" "$SCRIPT_DIR/check-protected-paths.py" "$cut3/"
    # The same script with parts that forget the test files: the comparison with git's list of changed files finds it.
    sed 's|^lines = {}$|&\nDROP = "ListTest"|; s|^out = .*|out = "".join(f"{k}\\t{f}\\n" for k, part in enumerate(split(lines), 1) for f in part if DROP not in f)|' \
        "$SCRIPT_DIR/local-review-gate.sh" >"$cut3/local-review-gate.sh"
    all3; run "split: parts that leave out a changed file: check blocks" 1 bash "$cut3/local-review-gate.sh" check "$s3"
    says "split: parts that leave out a changed file: the reason" "do not hold every changed file exactly once"
    # An incomplete part: no READ line, a finding in no form, cannot judge under APPROVE, no PROTECTED line; CHANGES is held to it too.
    reset; prt 1/3 APPROVE "$P1"; prt 3/3 APPROVE "$P3L"
    printf 'VERDICT: APPROVE\nREVIEWED_SHA: %s\nPROTECTED: none\nNo findings.\n' "$s3" | bash "$SCRIPT_DIR/local-review-gate.sh" record "$s3" 2/3 >/dev/null
    blocked3 "a part has no READ line" "part 2 of 3: the local review of ${s3:0:12} has no 'READ: "
    all3; prt 2/3 APPROVE "$P2L" "- [blocking] front/ui/src/main/List.k: a defect"
    blocked3 "a part has a finding in no form" "part 2 of 3: its report has a finding line the gate cannot parse"
    all3; prt 2/3 APPROVE "front/ui/src/main/List.k" "1. [note] cannot judge: front/ui/src/test/ListTest.k: binary file: Read returned no text"
    prt 1/3 ESCALATE_TO_HUMAN "$P1"
    blocked3 "a part's cannot judge under APPROVE is not covered by another part's escalation" "part 2 of 3: the local review of ${s3:0:12} says cannot judge"
    reset; prt 1/3 APPROVE "$P1"; prt 2/3 CHANGES "front/ui/src/main/List.k"; prt 3/3 APPROVE "$P3L"
    blocked3 "an incomplete part that says CHANGES" "does not name front/ui/src/test/ListTest.k"
    # A blocking finding of one part, under each verdict; the strictest verdict; findings numbered through; dispositions.
    local bf="1. [blocking] front/ui/src/main/List.k (f): item 2: a defect; fix it" v3
    for v3 in APPROVE ESCALATE_TO_HUMAN; do
        all3; prt 2/3 "$v3" "$P2L" "$bf"
        blocked3 "a part has a [blocking] finding under $v3" "1 [blocking] finding(s)"
    done
    all3; prt 2/3 CHANGES "$P2L" "$bf"; prt 3/3 ESCALATE_TO_HUMAN "$P3L" "1. [note] critical: front/ui/src/main/Panel.k (g): the owner decides"
    run "split: a part says CHANGES, another escalates: check blocks" 1 chk "$s3"; says "split: CHANGES is the strictest verdict" "is CHANGES"
    case "$(sed -n '5,$p' "$LOCAL_REVIEWS_DIR/$s3/report")" in
        "$bf"$'\n2. [note] critical: '*) echo "ok   split: the findings of the parts are numbered through" ;;
        *) echo "FAIL split: the findings are: $(sed -n '5,$p' "$LOCAL_REVIEWS_DIR/$s3/report")" >&2; fails=$((fails + 1)) ;; esac
    all3; prt 1/3 CHANGES "$P1"; prt 3/3 ESCALATE_TO_HUMAN "$P3L"
    run "split: CHANGES without a finding is not hidden by an escalation" 1 chk "$s3"
    all3; prt 3/3 ESCALATE_TO_HUMAN "$P3L" "1. [note] critical: front/ui/src/main/Panel.k (g): the owner decides"
    run "split: one part escalates without blocking: allowed" 0 chk "$s3"
    [ "$(sed -n 1p "$LOCAL_REVIEWS_DIR/$s3/report")" = "VERDICT: ESCALATE_TO_HUMAN" ] && echo "ok   split: an escalation wins over APPROVE" || { echo "FAIL split: an escalation does not win over APPROVE" >&2; fails=$((fails + 1)); }
    all3; prt 1/3 APPROVE "$P1" "1. [important] docs/a.md (x): item 9: maybe"; prt 3/3 APPROVE "$P3L" "1. [important] front/ui/src/main/Panel.k (g): R1: maybe"
    run "split: [important] findings of two parts, none disposed: blocked" 1 chk "$s3"
    run "split: one disposition for two findings is refused" 1 disp "$s3" "board record some-slug"
    run "split: a disposition for each" 0 disp "$s3" "board record some-slug" "board record other-slug"
    run "split: both disposed: allowed" 0 chk "$s3"
    prt 3/3 APPROVE "$P3L" "1. [important] front/ui/src/main/Panel.k (g): R2: another"
    run "split: a new report of a part voids the dispositions" 1 chk "$s3"
    # The latest review counts, whole or split; a part that is asked again replaces only itself.
    all3; run "split: allowed before a part is asked again" 0 chk "$s3"
    prt 2/3 APPROVE "front/ui/src/main/List.k"; no_report3 "a part asked again sets the whole report aside"
    blocked3 "a part asked again is incomplete" "part 2 of 3"
    all3; printf 'VERDICT: CHANGES\nREVIEWED_SHA: %s\nPROTECTED: none\nREAD: none\nNo findings.\n' "$s3" | bash "$SCRIPT_DIR/local-review-gate.sh" record "$s3" >/dev/null
    run "split: a later review by one reviewer counts instead of the parts" 1 chk "$s3"; says "split: that review's verdict" "is CHANGES"
    prt 1/3 APPROVE "$P1"; run "split: a part after it does not bring the other parts back" 1 chk "$s3"; says "split: the parts set aside stay so" "no recorded report: 2 3"
    # What is no part.
    local w3
    for w3 in 4/3 1/2 0/3 3 1/3x "1/3 "; do reset; run "split: '$w3' is not recorded" 1 prt "$w3" APPROVE "$P1"; done
    reset; run "split: a diff of one part has no parts to record" 1 bash -c "printf 'VERDICT: APPROVE\nREVIEWED_SHA: $s2\nPROTECTED: none\nREAD: none\nNo findings.\n' | (cd '$r2' && git update-ref refs/remotes/origin/main '$s2~1' && bash '$SCRIPT_DIR/local-review-gate.sh' record '$s2' 1/1)"
    says "split: the reason says one part" "makes 1 part(s)"
    git update-ref refs/remotes/origin/main "$(git commit-tree -m norule "$(git mktree </dev/null)")"
    reset; run "split: origin/main without the READ rule: no part is recorded" 1 prt 1/3 APPROVE "$P1"
    cd "$r2"

    # fixed in a later subtask of epic <slug> subtask <id>: <phrase> (queue entry review-later-subtask-disposition).
    # epic <dir> [<plan file>|-]: a scratch epic demo. main has the settings, a CODEOWNERS and the review skill with the READ
    # rule; feature/epic/demo adds the plan (none with -) and the merged subtask S4 (its trailer, its branch deleted); S1
    # (chore/demo-one, under review: E1) and S2 (chore/demo-two: E2) branch from that tip (ET); S3 has no branch. The
    # review input is a subtask review of E1 with --base feature/epic/demo, and a report of E1 with two [important]
    # findings is recorded. The epic branch is checked out.
    local e EM ET E1 E2 P2="removes the stale label" P3="adds the empty state" lp
    lp="$tmp/later-plan.md"
    printf '%s\n' '# Epic: demo' '' '- **Slug:** demo' '- **Integration branch:** feature/epic/demo' '' '## Subtasks' '' \
        '```yaml' '- id: S1' '  branch: chore/demo-one' '  acceptance:' '    - The first subtask adds the one file.' \
        '- id: S2' '  branch: chore/demo-two' '  acceptance:' '    - The second subtask removes the stale label from the panel.' \
        '    - Its test covers the dark theme.' '- id: S3' '  branch: chore/demo-three' '  acceptance:' \
        '    - The third subtask adds the empty state of the list.' '- id: S4' '  branch: chore/demo-four' '  acceptance:' \
        '    - The fourth subtask renames the old setting key.' '```' >"$lp"
    epic() {
        e="$1"
        rm -rf -- "$e"; git init -q -b main "$e"
        git -C "$e" config user.email t@example.com; git -C "$e" config user.name t
        mkdir -p "$e/config/workflow" "$e/.github" "$e/.claude/skills/pr-review" "$e/docs/epics"
        sed 's#"/srv/demo-state"#"~/demo-state"#' "$SCRIPT_DIR/check-workflow-config-fixtures/project/project.json" >"$e/config/workflow/project.json"
        printf '/scripts/ @owner\n' >"$e/.github/CODEOWNERS"
        printf '# Review\n\n```\nVERDICT: <v>\nREVIEWED_SHA: <sha>\nPROTECTED: none\nREAD: none | <file>, <file>\n```\n' >"$e/.claude/skills/pr-review/SKILL.md"
        echo a >"$e/a.txt"; git -C "$e" add -A && git -C "$e" commit -q -m base
        EM="$(git -C "$e" rev-parse HEAD)"; git -C "$e" update-ref refs/remotes/origin/main "$EM"
        git -C "$e" switch -q -c feature/epic/demo
        if [ "${2:--}" = - ]; then echo x >"$e/docs/epics/other.md"; else cp "$2" "$e/docs/epics/demo.md"; fi
        git -C "$e" add -A && git -C "$e" commit -q -m "chore(epic): the plan"
        git -C "$e" switch -q -c chore/demo-four; echo 4 >"$e/four.txt"; git -C "$e" add -A && git -C "$e" commit -q -m four
        git -C "$e" switch -q feature/epic/demo
        git -C "$e" merge -q --no-ff chore/demo-four -m "chore(x): four (subtask S4)" -m "Epic-Subtask: S4" && git -C "$e" branch -q -d chore/demo-four
        ET="$(git -C "$e" rev-parse HEAD)"
        git -C "$e" switch -q -c chore/demo-one; echo 1 >"$e/one.txt"; git -C "$e" add -A && git -C "$e" commit -q -m one
        E1="$(git -C "$e" rev-parse HEAD)"
        git -C "$e" switch -q -c chore/demo-two "$ET"; echo 2 >"$e/two.txt"; git -C "$e" add -A && git -C "$e" commit -q -m two
        E2="$(git -C "$e" rev-parse HEAD)"
        git -C "$e" switch -q feature/epic/demo
        cd "$e"
        reset
        einput "$E1" "$ET" chore/demo-one
        erec "$E1" 2
    }
    einput() { mkdir -p "$e/.git/review-input"; echo "$1" >"$e/.git/review-input/head"; echo "$2" >"$e/.git/review-input/base"; echo "$3" >"$e/.git/review-input/branch"; }
    erec() { # erec <sha> <number of [important] findings>: a report of <sha> that read its whole diff, recorded by `record`
        local files
        files="$(bash "$SCRIPT_DIR/local-review-gate.sh" must-read "$1" "$(cat "$e/.git/review-input/base")" | paste -sd, - | sed 's/,/, /g')"
        { printf 'VERDICT: APPROVE\nREVIEWED_SHA: %s\nPROTECTED: none\nREAD: %s\n' "$1" "${files:-none}"
          [ "$2" -lt 1 ] || printf '1. [important] one.txt (f): item 12: the panel keeps the stale label; fix\n'
          [ "$2" -lt 2 ] || printf '2. [important] one.txt (g): item 13: no empty state; fix\n'
          [ "$2" -ge 1 ] || printf 'No findings.\n'; } | bash "$SCRIPT_DIR/local-review-gate.sh" record "$1" >/dev/null
    }
    L() { printf 'fixed in a later subtask of epic %s subtask %s: %s' "$1" "$2" "$3"; }
    epic "$tmp/epic" "$lp"
    run "later subtask: the accepted form (a later branch, and a subtask with no branch yet)" 0 disp "$E1" "$(L demo S2 "$P2")" "$(L demo S3 "$P3")"
    run "later subtask: check allows it" 0 chk "$E1"
    run "later subtask: a subtask the plan does not name" 1 disp "$E1" "$(L demo S9 "$P2")" "board record x"; says "later subtask: the mode's stop is named" "names no subtask S9"
    run "later subtask: an acceptance without the phrase" 1 disp "$E1" "$(L demo S2 "the stale label of the menu")" "board record x"
    run "later subtask: a phrase under 15 characters" 1 disp "$E1" "$(L demo S2 "stale label")" "board record x"; says "later subtask: the short phrase is a form error" "not in the form"
    run "later subtask: the phrase only in another subtask's acceptance" 1 disp "$E1" "$(L demo S2 "$P3")" "board record x"
    run "later subtask: the ACCEPTANCE prefix is no part of the item" 1 disp "$E1" "$(L demo S2 "ACCEPTANCE The second")" "board record x"
    run "later subtask: outside an epic (no feature/epic/<slug>)" 1 disp "$E1" "$(L other S2 "$P2")" "board record x"
    run "later subtask: the subtask under review" 1 disp "$E1" "$(L demo S1 "adds the one file")" "board record x"
    run "later subtask: an already merged subtask" 1 disp "$E1" "$(L demo S4 "renames the old setting key")" "board record x"; says "later subtask: the trailer is named" "Epic-Subtask: S4"
    sed -i.bak 's/Its test covers the dark theme./Its test covers the dark theme and the missing key of the plan./' "$e/docs/epics/demo.md" && rm -f "$e/docs/epics/demo.md.bak"
    run "later subtask: a plan edited only in the working tree" 1 disp "$E1" "$(L demo S2 "the missing key of the plan")" "board record x"
    git -C "$e" checkout -q -- docs/epics/demo.md
    einput "$E1" "$EM" chore/demo-one
    run "later subtask: a review input without --base feature/epic/<slug>" 1 disp "$E1" "$(L demo S2 "$P2")" "board record x"
    erec "$E1" 2
    run "later subtask: a review recorded without --base feature/epic/<slug>" 1 disp "$E1" "$(L demo S2 "$P2")" "board record x"; says "later subtask: the base is named" "not run with --base feature/epic/demo"
    einput "$E1" "$ET" chore/demo-one; erec "$E1" 2
    git -C "$e" branch -q chore/demo-three "$ET"
    run "later subtask: a new branch with no commit of its own reads as merged" 1 disp "$E1" "$(L demo S3 "$P3")" "board record x"
    git -C "$e" branch -q -D chore/demo-three
    git -C "$e" update-ref refs/remotes/origin/chore/demo-three "$E2"
    run "later subtask: a branch only on origin" 1 disp "$E1" "$(L demo S3 "$P3")" "board record x"
    git -C "$e" update-ref -d refs/remotes/origin/chore/demo-three
    git -C "$e" branch -q -f chore/demo-two "$E1"; git -C "$e" switch -q chore/demo-two; echo 2 >"$e/two.txt"; git -C "$e" add -A && git -C "$e" commit -q -m two-on-one; git -C "$e" switch -q feature/epic/demo
    run "later subtask: a later branch that holds the reviewed commit" 1 disp "$E1" "$(L demo S2 "$P2")" "board record x"
    git -C "$e" branch -q -f chore/demo-two "$E2"
    # The integration branch's tip (the whole-branch review): base the merge-base with origin/main, the tip on the branch.
    einput "$ET" "$EM" feature/epic/demo; erec "$ET" 1
    run "later subtask: the integration branch's tip" 1 disp "$ET" "$(L demo S2 "$P2")"
    # check re-validates a hand-placed dispositions file of E1 the same way.
    einput "$E1" "$ET" chore/demo-one; erec "$E1" 2
    lforge() { { echo "report $(sha256_of "$LOCAL_REVIEWS_DIR/$1/report")"; shift; printf '%s\n' "$@"; } >"$LOCAL_REVIEWS_DIR/$E1/dispositions"; }
    lforge "$E1" "$(L demo S2 "$P3")" "board record x"; run "later subtask: check blocks a forged phrase of another subtask" 1 chk "$E1"
    lforge "$E1" "$(L demo S2 "$P2")" "board record x"; run "later subtask: check allows a valid one (forged file)" 0 chk "$E1"
    run "later subtask: a phrase with a newline" 1 disp "$E1" "$(L demo S2 "$P2")"$'\n'"e" "board record x"; says "later subtask: the newline is named" "a newline or a carriage return"
    run "later subtask: a phrase with a carriage return" 1 disp "$E1" "$(L demo S2 "$P2")"$'\r' "board record x"
    # gate_with partners, in either direction (owner decision of 2026-12-20): refused at disposition.
    awk '{ print } $0 == "  branch: chore/demo-one" { print "  gate_with: [S2]" }' "$lp" >"$tmp/later-gw-a.md"
    awk '{ print } $0 == "  branch: chore/demo-two" { print "  gate_with: [S1]" }' "$lp" >"$tmp/later-gw-b.md"
    epic "$tmp/epic" "$tmp/later-gw-a.md"
    run "later subtask: the reviewed subtask's gate_with lists the named one" 1 disp "$E1" "$(L demo S2 "$P2")" "board record x"; says "later subtask: the partners are named" "members of one integration unit"
    run "later subtask: a subtask outside the unit is still accepted" 0 disp "$E1" "$(L demo S3 "$P3")" "board record x"
    epic "$tmp/epic" "$tmp/later-gw-b.md"
    run "later subtask: the named subtask's gate_with lists the reviewed one" 1 disp "$E1" "$(L demo S2 "$P2")" "board record x"; says "later subtask: the reason is given" "the form is not for a member of the unit"
    awk '{ print } $0 == "  branch: chore/demo-one" { print "  gate_with: [S3]" } $0 == "  branch: chore/demo-three" { print "  gate_with: [S2]" }' "$lp" >"$tmp/later-gw-c.md"
    epic "$tmp/epic" "$tmp/later-gw-c.md"
    run "later subtask: a chain S1 -> S3 -> S2 is one unit: S1 deferring to S2 is refused" 1 disp "$E1" "$(L demo S2 "$P2")" "board record x"; says "later subtask: the chain's member is named" "S1 on chore/demo-one"
    # The integration-unit path, for that disposition that was never accepted (a hand-placed file): the combination, a
    # merge of both halves on S2's branch, is what the gate checks each half of (gate_combination_reviewed calls check on
    # each half's head) and what merge-subtask.sh --gated-at merges on; both refuse.
    lforge "$E1" "$(L demo S2 "$P2")" "board record x"
    git -C "$e" switch -q chore/demo-two && git -C "$e" merge -q --no-ff chore/demo-one -m "the combination of S1 and S2"
    local EC
    EC="$(git -C "$e" rev-parse HEAD)"; git -C "$e" switch -q feature/epic/demo
    run "integration unit: the combination's gate (check of the half S1) refuses" 1 chk "$E1"; says "integration unit: the gate's refusal names the partners" "members of one integration unit"
    echo "$EC" >>"$e/.git/.gate-passed-heads"
    run "integration unit: merge-subtask.sh --gated-at the combination refuses S1" 1 bash "$SCRIPT_DIR/epic/merge-subtask.sh" S1 chore/demo-one --title "chore(x): one" --attribution "Co-Authored-By: T <t@x>" --gated-at "$EC"; says "integration unit: merge-subtask.sh names the review" "no allowed local review"
    # An unreadable plan: none on the epic branch, then one the mode stops on.
    epic "$tmp/epic" -
    run "later subtask: no plan on the epic branch" 1 disp "$E1" "$(L demo S2 "$P2")" "board record x"; says "later subtask: the plan is named" "cannot be read from feature/epic/demo"
    sed 's/^  branch: chore\/demo-two$/  branch: {a: b}/' "$lp" >"$tmp/later-bad.md"
    epic "$tmp/epic" "$tmp/later-bad.md"
    run "later subtask: a plan the mode stops on" 1 disp "$E1" "$(L demo S2 "$P2")" "board record x"; says "later subtask: the mode's refusal is named" "flow map"
    # A copy of the script directory without start-check.py, and one whose start-check.py prints nothing (no override).
    epic "$tmp/epic" "$lp"
    rm -rf -- "$tmp/sd"; cp -R "$SCRIPT_DIR" "$tmp/sd"; rm -f -- "$tmp/sd/epic/start-check.py"
    run "later subtask: a missing start-check.py" 1 bash "$tmp/sd/local-review-gate.sh" disposition "$E1" "$(L demo S2 "$P2")" "board record x"; says "later subtask: the missing script is named" "start-check.py or python3 is missing"
    printf 'import sys\nsys.exit(0)\n' >"$tmp/sd/epic/start-check.py"
    run "later subtask: empty output of the mode" 1 bash "$tmp/sd/local-review-gate.sh" disposition "$E1" "$(L demo S2 "$P2")" "board record x"; says "later subtask: the output's form is named" "not in its form"
    rm -rf -- "$tmp/sd"

    # The whole flow: the subtask review with a deferred finding, the disposition, check, merge-subtask.sh, then the
    # whole-branch review and the push hook on the integration branch. Who checks what, and when, is in the header.
    epic "$tmp/epic" "$lp"
    run "flow: the deferred findings are disposed" 0 disp "$E1" "$(L demo S2 "$P2")" "$(L demo S3 "$P3")"
    run "flow: check allows the subtask head" 0 chk "$E1"
    einput "$E2" "$ET" chore/demo-two
    run "flow: check still allows it after another subtask's review input" 0 chk "$E1"
    echo "$E1" >>"$e/.git/.gate-passed-heads"
    run "flow: merge-subtask.sh merges S1 (its own check of the head)" 0 bash "$SCRIPT_DIR/epic/merge-subtask.sh" S1 chore/demo-one --title "chore(x): one" --attribution "Co-Authored-By: T <t@x>"
    local EW
    EW="$(git -C "$e" rev-parse HEAD)"
    run "flow: after the merge the subtask head is on the epic branch: check refuses it (no step of the flow asks)" 1 chk "$E1"
    einput "$EW" "$EM" feature/epic/demo; erec "$EW" 0
    run "flow: the whole-branch review of the tip allows" 0 chk "$EW"
    local hk='{"hook_event_name":"PreToolUse","tool_name":"Bash","cwd":"'"$e"'","tool_input":{"command":"git push -u origin feature/epic/demo"}}'
    printf '' >"$QUEUE_FILE"
    run "flow: the push hook allows the push of the integration branch (it checks the tip)" 0 bash -c "printf '%s' '$hk' | bash '$SCRIPT_DIR/claude-hooks/require-local-review.sh'"
    erec "$EW" 1
    run "flow: the form is refused in the whole-branch review" 1 disp "$EW" "$(L demo S2 "$P2")"
    run "flow: the push hook blocks the tip with an undisposed finding" 2 bash -c "printf '%s' '$hk' | bash '$SCRIPT_DIR/claude-hooks/require-local-review.sh'"
    cd "$repo"

    if [ "$fails" -ne 0 ]; then
        echo "local-review-gate.sh self-test: $fails failed" >&2
        return 1
    fi
    echo "local-review-gate.sh self-test: all passed"
}

case "${1:-}" in
    --self-test) self_test; exit $? ;;
    record) shift; cmd_record "$@" ;;
    disposition) shift; cmd_disposition "$@" ;;
    check) shift; cmd_check "$@" ;;
    not-recorded) shift; cmd_not_recorded "$@" ;;
    must-read | must-read-full) cmd_must_read "$@" ;;
    parts) shift; cmd_parts "$@" ;;
    split-check) shift; cmd_split_check "$@" ;;
    read-check) shift; cmd_read_check "$@" ;;
    *) echo "usage: $0 parts <sha> <base> | split-check <sha> | record <run-on-sha> [<part>/<parts>] | disposition <sha> <disp>... | check <sha> | not-recorded <sha|-> <reason> | must-read <sha> <base> | must-read-full <sha> <base> | read-check <sha> [<report file>] | --self-test" >&2; exit 2 ;;
esac
