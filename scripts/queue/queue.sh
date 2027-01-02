#!/usr/bin/env bash
# The local, serial PR queue: which follow-up PR to build, push or wait for next. At most one PR of
# the queue is pushed (in CI) at a time; the others are built locally meanwhile, a dependent entry
# on its parent's local branch, and pushed against `main` only after its parent is merged. Entries
# that need the owner (kind `owner`: a protected path, ESCALATE_TO_HUMAN, a question to the owner) come last.
#
#   scripts/queue/queue.sh add <slug> --branch <branch> --task <file|-> [--after <slug> | --first] [--kind agent|owner]
#   scripts/queue/queue.sh task <slug>
#   scripts/queue/queue.sh set <slug> <field>=<value>...     fields: status, pr, branch, kind, owner_word
#   scripts/queue/queue.sh show
#   scripts/queue/queue.sh waiting
#   scripts/queue/queue.sh next
#   scripts/queue/queue.sh may-push <branch>
#   scripts/queue/queue.sh --self-test
#
# The queue file: ${QUEUE_FILE:-<state_dir>/queue/queue.tsv}, outside the repository
# (scripts/dev/clean-agent-workspace.sh keeps this file and the `queue/` folder, and cleans inside the
# folder only what its header lists). `state_dir` is in the settings of the project of the current directory
# (config/workflow/project.json, read with scripts/lib/project-config.sh), so each project has a queue of its own. When
# they are needed and cannot be read, every command exits 2 with the reason on stderr and nothing on stdout: `next`
# names no action and `may-push` allows nothing. One tab-separated line per
# entry, lines starting with `#` ignored:
#   order  slug  branch  after  kind  status  pr
#   order   integer given by `add` (insertion order; below every other with --first)    after   a slug, or `-`
#   kind    agent | owner                     status  planned | building | ready | pushed | waiting | merged | dropped
#   pr      the PR number, or `-`
# An entry is open while its status is not `merged` or `dropped`. Queue order: agent entries before
# owner entries, then by `order`. There is no limit on open entries (owner decision of 2026-11-27): a
# new entry gets the next `order`, so it comes after every entry of its kind. `add --first` gives it an order one below
# the lowest in the file (0 at most, so an order can be negative), so it comes before every entry of its kind: the
# fix or revert of a red push run of `main`, `main-ci-red-<run id>` (agent-loop, queue.md). --first takes no --after
# (a parent always sorts ahead of its child).
#
# The task text. Every entry carries the text of its task, so a session that did not queue it can build
# it: `add` needs `--task <file>` (or `--task -` for stdin) and copies the text to `tasks/<slug>.md` in
# the folder of the queue file; `task <slug>` prints it. The cleaner deletes a text only once its entry is
# `merged` or `dropped` and the text is older than 3 days, never the text of an open entry. The text
# is what the task template (`task-template.md`) asks for: what to do, its scope, when it is done.
#
# Waiting for the owner (owner decision of 2026-12-19): `waiting` is the status of an owner entry that the owner holds, or
# that waits for an answer of the owner, before its PR is opened. It is set only on the owner's explicit word:
#   set <slug> status=waiting owner_word=<the owner's sentence, or its date and source>
# and refused for an agent entry, for an entry that is not `planned`, `building` or `ready`, and for an entry that has a PR.
# An entry that already has a branch can wait (owner decision of 2026-12-28), so that its question does not hold up the
# entries behind it; the branch stays as it is, and the work goes on from it after the owner's answer.
# When the owner answers or says go, it goes back with `set <slug> status=planned owner_word=<...>`, one entry at a time, and
# is started at once: the way back is refused unless `next` would then print `BUILD <slug>` (so a second entry cannot go
# back while the first is not built yet, and an entry behind other open work waits as it is). The owner's words are appended to the entry's log: a section `## Queue log` at the end of its task
# text (`task <slug>` prints it), one dated line per change. From `waiting` an entry goes to `planned` or `dropped` only, and
# `kind=agent` is refused while it waits, so an agent entry is never in it. `waiting` prints the slugs of the waiting
# entries in queue order, one per line (the epic start report lists them).
#
# Reserved by the owner (owner decision of 2027-01-02): when the owner wants to test or merge an entry's PR in person, the
# agent entry becomes an owner entry, and the agent does not merge it:
#   set <slug> kind=owner owner_word=<the owner's sentence, or its date and source>
# It is for any open entry, a pushed one included, and goes with status=waiting in one command when the owner also holds it.
# The entry keeps its order, status, PR and branch, and sorts with the owner entries, so the agent entries behind it do not
# wait for it. The word is in the entry's log, and from then on `kind=agent` needs the owner's word too.
#
# add refuses: no task text (no --task, a file that is not there, an empty or blank text), a slug
#   already in the file, --first together with --after, an --after slug that is not in the file or is dropped, an agent entry after an owner entry, a branch already in the file, a branch
#   without a feature/, bugfix/ or chore/ prefix. A new entry is `planned` with PR `-`.
# set refuses: an unknown slug, field or status, a PR that is not a number or `-`; status `pushed`
#   without a PR number, for an entry that is not `ready`, while another entry is pushed, for an
#   entry that is not the first open one in queue order (waiting entries and the entries after them not counted), or whose
#   parent is not merged; status `waiting` and the way back as "Waiting for the owner" says; `owner_word` with any other change
#   than these and a change of kind; status
#   `merged` without a PR number, or for an entry that is not `pushed`, and status `dropped` for an entry
#   that an open entry comes after (it would hold that entry; `set <slug> --force status=dropped` overrides);
#   a kind that the entry already has, and any kind for an entry that is merged or dropped; `kind=owner` without `owner_word`, or for
#   an entry that an open agent entry comes after; `kind=agent` for an entry whose parent is an open owner entry (an agent entry
#   never comes after one), and, without `owner_word`, for one that the owner reserved. `kind=agent` turns an owner entry into an ordinary
#   entry once the owner has answered the question that was its only reason to be `owner`, or once its pushed diff
#   touches no protected path and no reviewer escalated it (`agent-loop`, `queue.md`); it keeps the entry's order,
#   status, PR and branch.
#
# next prints one answer line, from the file alone (no network, no git), and then the lines of main_red_report (see below):
#   PUSH <slug>                   nothing is pushed, the first open entry is `ready`, its parent (if
#                                 any) is merged: gate, local review, push, PR against main
#   FINISH_BUILD <slug>           an entry is `building` (it is finished before another starts)
#   BUILD <slug>                  the first `planned` entry whose parent is ready, pushed or merged
#                                 (or that has none); a dependent one is built on the parent's branch
#   WAIT <slug> #<pr> <kind>      an entry is pushed and nothing is left to build
#   WAIT <slug> #- owner          nothing is pushed and every open entry is waiting, or comes after a waiting one: the
#                                 first waiting entry in queue order
#   HOLD <slug> after <parent>    nothing is pushed and the first open entry cannot go on because
#                                 its parent is dropped: re-point or drop it
#   DONE                          no open entry
# While nothing is pushed, a first open entry that is not ready is built (FINISH_BUILD, BUILD) before
# anything else; while an entry is pushed, the other entries are built in queue order. A waiting entry, and an entry that
# comes after one (`--after`, at any depth), is skipped: `next` never names it for BUILD, PUSH or HOLD.
#
# The `next` command (and only it: not `may-push`, which the push hook calls, and not the `next:` line of add and set) then
# reads main's push runs once and prints, after its one line, the lines of main_red_report: `MAIN_RED <run line>` and a
# `MAIN_RED_HINT` line for an unacknowledged red run, `MAIN_UNKNOWN <reason>` when they cannot be read, nothing otherwise
# (entry 425). They are a report: the first line is the answer, exactly as before, and a reader takes the first line.
#
# add and set end with a line `next: <what next would print>`, so the agent reads its next action
# from the script, not from its own plan: after `add` of the first entry it says BUILD, after `set
# <slug> status=ready` it says PUSH, and a second entry is built only while the first is pushed.
#
# set also runs the workspace cleaner (scripts/dev/clean-agent-workspace.sh) when an entry becomes `merged`
# or `dropped`, and prints its summary line before the `next:` line: the workspace is cleaned as a long
# queue session goes. The cleaner keeps everything an open entry uses and refuses a directory that is not
# the agent workspace, so it does nothing for a queue file outside it; its failure never fails the `set`. A queue file
# from the settings means the project's own folders; with QUEUE_FILE it is the folder above that file's `queue/`.
#
# may-push <branch> says whether a push of <branch> (or a PR from it) is allowed, from the file alone
# (owner decision of 2026-11-26: a PR of the queue is pushed only when the queue says PUSH for it). The
# push hook (scripts/claude-hooks/require-local-review.sh) asks it for every branch a `git push` or
# `gh pr create` names; a `refs/heads/` prefix is ignored. One line:
#   OUTSIDE <branch>        exit 0   no entry has this branch (a task outside the queue, an epic branch)
#   ALLOW <slug> PUSH       exit 0   `next` prints `PUSH <slug>`: the entry's first push and its PR
#   ALLOW <slug> pushed #N  exit 0   the entry is pushed: a new commit for its open PR (a CI fix, a merge)
#   REFUSE <slug> ...       exit 1   any other state: planned, building, waiting, ready behind another entry,
#                                    merged or dropped
# A missing queue file is OUTSIDE for every branch; an unreadable one, or settings that cannot be read, exits 2 (the hook
# then blocks).
#
# show prints the entries in queue order as aligned columns (awk only, no `column`).
#
# Lock: `add` and `set` read the file, validate against it and replace it, so two of them at the same
# time would lose one update (and could both take the same `order`). Each runs under an exclusive
# flock(2) on `<queue file>.lock`, held from before the read until the process ends; a second one
# waits, and refuses (exit 1, "the queue file is locked by another add or set") after
# ${WF_QUEUE_LOCK_WAIT:-30} seconds. The kernel drops the lock when its holder dies, so a killed `add`
# leaves nothing to clean up. `show` and `next` take no lock: the file is replaced atomically, so they
# read either the old or the new state. The lock is per machine, like the file. Needs perl.
#
# Exit: 0 ok, 1 refused (reason on stderr), 2 usage error, unreadable queue file or unreadable settings.
# Bash 3.2 compatible.
set -u -o pipefail

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
READER="$(dirname "$SELF")/../lib/project-config.sh"
QUEUE_FILE="${QUEUE_FILE:-}"
QUEUE_FROM_SETTINGS=0
TAB="$(printf '\t')"
USAGE="usage: scripts/queue/queue.sh add <slug> --branch <branch> --task <file|-> [--after <slug> | --first] [--kind agent|owner]
       scripts/queue/queue.sh task <slug>
       scripts/queue/queue.sh set <slug> <field>=<value>...   (status, pr, branch, kind, owner_word)
       scripts/queue/queue.sh may-push <branch>
       scripts/queue/queue.sh show | next | waiting | --self-test"

usage() { echo "$USAGE" >&2; exit 2; }
refuse() { echo "queue: refused: $*" >&2; exit 1; }
die() { echo "queue: $*" >&2; exit 2; }

# need_queue_file: sets QUEUE_FILE from the project's settings unless the caller's environment named one. Not exported:
# the second start under the lock (`locked`) reads them again, so it still knows where the file came from.
need_queue_file() {
    local why state
    [ -z "$QUEUE_FILE" ] || return 0
    # shellcheck source=/dev/null
    if ! { [ -f "$READER" ] && . "$READER" && project_config_load && state="$(project_config_get state_dir)"; } 2>/dev/null; then
        why="${PROJECT_CONFIG_REASON:-$READER cannot be read}"
        die "the project's settings (config/workflow/project.json) cannot be used, so the queue is not known: ${why#config/workflow/project.json: }"
    fi
    QUEUE_FILE="$state/queue/queue.tsv"
    QUEUE_FROM_SETTINGS=1
}

# entries: the valid entry lines of the queue file (no comments, no blank lines); exits 2 on a bad line.
entries() {
    [ -f "$QUEUE_FILE" ] || return 0
    awk -F '\t' -v f="$QUEUE_FILE" '
        /^#/ || /^[[:space:]]*$/ { next }
        NF != 7 || $1 !~ /^-?[0-9]+$/ || $5 !~ /^(agent|owner)$/ ||
        $6 !~ /^(planned|building|ready|pushed|waiting|merged|dropped)$/ || $7 !~ /^([0-9]+|-)$/ {
            printf "queue: %s:%d is not <order> <slug> <branch> <after> <kind> <status> <pr>\n", f, NR > "/dev/stderr"; bad = 1; exit 2
        }
        { print }
        END { if (bad) exit 2 }' "$QUEUE_FILE" || exit 2
}

# sorted: the entries in queue order (agent first, then order).
sorted() {
    entries | awk -F '\t' '{ print ($5 == "agent" ? 0 : 1) "\t" $0 }' | sort -t "$TAB" -k1,1n -k2,2n | cut -f2-
}

field() { # field <slug> <column number>
    entries | awk -F '\t' -v s="$1" -v c="$2" '$2 == s { print $c; exit }'
}

is_open() { case "$1" in merged | dropped) return 1 ;; *) return 0 ;; esac; }

LOCK_WAIT="${WF_QUEUE_LOCK_WAIT:-30}"
# Holds <queue file>.lock (flock) and then execs `bash <this script> <args>`; the descriptor stays open
# across the exec ($^F), so the lock lives exactly as long as that process.
PERL_LOCK='
use strict; use warnings; no warnings "exec";
use Fcntl qw(:flock);
my ($lock, $wait, $qf, @cmd) = @ARGV;
$^F = 255;
open(my $fh, ">>", $lock) or do { print STDERR "queue: cannot open $lock: $!\n"; exit 2 };
my $deadline = time + $wait;
until (flock($fh, LOCK_EX | LOCK_NB)) {
    if (time >= $deadline) {
        print STDERR "queue: refused: the queue file is locked by another add or set (waited $wait s); run it again\n";
        exit 1;
    }
    select(undef, undef, undef, 0.1);
}
$ENV{WF_QUEUE_LOCKED} = $qf;
exec { $cmd[0] } @cmd;
print STDERR "queue: cannot run $cmd[0]: $!\n";
exit 127;
'

# locked <add|set> <args>...: runs cmd_<sub> holding the queue file's lock (see the header, "Lock").
locked() {
    local sub="$1"
    shift
    if [ "${WF_QUEUE_LOCKED:-}" = "$QUEUE_FILE" ]; then "cmd_$sub" "$@"; return; fi
    mkdir -p "$(dirname "$QUEUE_FILE")" || die "cannot create $(dirname "$QUEUE_FILE")"
    exec perl -e "$PERL_LOCK" "$QUEUE_FILE.lock" "$LOCK_WAIT" "$QUEUE_FILE" bash "$SELF" "$sub" "$@"
}

write_file() { # write_file <content file>: atomic replace
    local dir
    dir="$(dirname "$QUEUE_FILE")"
    mkdir -p "$dir" || die "cannot create $dir"
    cp -- "$1" "$QUEUE_FILE.tmp.$$" && mv -- "$QUEUE_FILE.tmp.$$" "$QUEUE_FILE" || die "cannot write $QUEUE_FILE"
}

# task_file <slug>: where the task text of an entry is kept.
task_file() { echo "$(dirname "$QUEUE_FILE")/tasks/$1.md"; }

cmd_add() {
    local slug="${1:-}" branch="" after="-" kind="agent" task="" text n open order pkind pstatus tmp first=0
    [ -n "$slug" ] || usage
    shift
    while [ "$#" -gt 0 ]; do
        case "$1" in
            --branch) [ "$#" -ge 2 ] || usage; branch="$2"; shift 2 ;;
            --after) [ "$#" -ge 2 ] || usage; after="$2"; shift 2 ;;
            --kind) [ "$#" -ge 2 ] || usage; kind="$2"; shift 2 ;;
            --task) [ "$#" -ge 2 ] || usage; task="$2"; shift 2 ;;
            --first) first=1; shift ;;
            *) usage ;;
        esac
    done
    [ -n "$branch" ] || usage
    [ "$first" = 0 ] || [ "$after" = - ] || refuse "--first takes no --after: a first entry has no parent"
    [[ "$slug" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] || refuse "slug '$slug' is not kebab-case"
    [[ "$branch" =~ ^(feature|bugfix|chore)/[A-Za-z0-9._/-]+$ ]] || refuse "branch '$branch' has no feature/, bugfix/ or chore/ prefix"
    case "$kind" in agent | owner) ;; *) refuse "kind '$kind' is not agent or owner" ;; esac
    [ -n "$task" ] || refuse "an entry needs its task text: --task <file> (or --task - for stdin)"
    if [ "$task" = - ]; then text="$(cat)"; else
        [ -f "$task" ] || refuse "the task text file '$task' does not exist"
        text="$(cat -- "$task")" || refuse "cannot read the task text file '$task'"
    fi
    [ -n "$(printf '%s' "$text" | tr -d '[:space:]')" ] || refuse "the task text is empty"
    entries > /dev/null
    [ -z "$(field "$slug" 2)" ] || refuse "slug '$slug' is already in the queue"
    n="$(entries | awk -F '\t' -v b="$branch" '$3 == b' | wc -l | tr -d ' ')"
    [ "$n" = 0 ] || refuse "branch '$branch' is already in the queue"
    if [ "$after" != "-" ]; then
        [ "$after" != "$slug" ] || refuse "an entry cannot come after itself"
        pkind="$(field "$after" 5)"
        [ -n "$pkind" ] || refuse "--after '$after' is not in the queue"
        pstatus="$(field "$after" 6)"
        [ "$pstatus" != dropped ] || refuse "--after '$after' is dropped"
        if [ "$kind" = agent ] && [ "$pkind" = owner ]; then
            refuse "an agent entry cannot come after the owner entry '$after' (owner entries are pushed last)"
        fi
    fi
    if [ "$first" = 1 ]; then
        order="$(entries | awk -F '\t' 'BEGIN { m = 1 } $1 < m { m = $1 } END { print m - 1 }')"
    else
        order="$(entries | awk -F '\t' 'BEGIN { m = 0 } $1 > m { m = $1 } END { print m + 1 }')"
    fi
    # The text first, so an entry in the file always has its text; written whole, then moved into place.
    mkdir -p "$(dirname "$(task_file "$slug")")" || die "cannot create $(dirname "$(task_file "$slug")")"
    tmp="$(mktemp)"
    printf '%s\n' "$text" > "$tmp" && cp -- "$tmp" "$(task_file "$slug").tmp.$$" && mv -- "$(task_file "$slug").tmp.$$" "$(task_file "$slug")" || die "cannot write $(task_file "$slug")"
    rm -f -- "$tmp"
    tmp="$(mktemp)"
    { [ -f "$QUEUE_FILE" ] && cat -- "$QUEUE_FILE"
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$order" "$slug" "$branch" "$after" "$kind" planned -; } > "$tmp"
    write_file "$tmp"
    rm -f -- "$tmp"
    if [ "$after" = - ]; then echo "added $slug ($kind, order $order)"; else echo "added $slug ($kind, order $order, after $after)"; fi
    print_next
}

cmd_task() {
    local slug="${1:-}"
    [ -n "$slug" ] || usage
    entries > /dev/null
    [ -n "$(field "$slug" 2)" ] || refuse "'$slug' is not in the queue"
    [ -f "$(task_file "$slug")" ] || refuse "'$slug' has no task text ($(task_file "$slug") is missing)"
    cat -- "$(task_file "$slug")"
}

# clean_workspace: runs scripts/dev/clean-agent-workspace.sh on the folders of the settings, or, for a queue file that
# QUEUE_FILE named, on the folder it lives in (<folder>/queue/queue.tsv), best effort, so a long queue session cleans the workspace as entries
# finish and not only at the start of a task. The cleaner never deletes what an open entry uses, and
# refuses a directory that is not the agent workspace (a test's temporary queue), so this is safe to
# run here; its failure never fails the `set`, but it is not silent: a cleaner that exits with a status
# other than 0 (done) or 2 (the guard refused a directory that is not the agent workspace) leaves a
# one-line warning on stderr, with the cleaner's own first error line. It prints the cleaner's summary line.
clean_workspace() {
    local cleaner all rc=0 summary problem
    cleaner="$(dirname "$SELF")/../dev/clean-agent-workspace.sh"
    [ -f "$cleaner" ] || return 0
    if [ "$QUEUE_FROM_SETTINGS" = 1 ]; then
        all="$(bash "$cleaner" 2>&1)" || rc=$?
    else
        all="$(bash "$cleaner" "$(dirname "$(dirname "$QUEUE_FILE")")" 2>&1)" || rc=$?
    fi
    summary="$(printf '%s\n' "$all" | grep -E '^clean-agent-workspace: (removed|would remove) ' | tail -n 1)"
    [ -z "$summary" ] || echo "$summary"
    if [ "$rc" != 0 ] && [ "$rc" != 2 ]; then
        problem="$(printf '%s\n' "$all" | grep -E '^clean-agent-workspace: could not' | head -n 1)"
        echo "queue: warning: the workspace cleaner exited with status $rc${problem:+ ($problem)}; run scripts/dev/clean-agent-workspace.sh to see it" >&2
    fi
}

# BLOCKED_AWK: awk functions over the arrays slug[], after[], st[] and idx[slug] (1..n): blocked(i) is true for a waiting
# entry and for an entry that comes after one, at any depth (see the header, "Waiting for the owner").
BLOCKED_AWK='
function blocked(i,   d, j) {
    for (d = 0; d <= n; d++) {
        if (st[i] == "waiting") return 1
        if (after[i] == "-" || !(after[i] in idx)) return 0
        j = idx[after[i]]
        if (st[j] == "merged" || st[j] == "dropped") return 0
        i = j
    }
    return 0
}'

# log_owner_word <slug> <change> <text>: appends one dated line to the entry's log, the `## Queue log` section at the end of
# its task text.
log_owner_word() {
    local f tmp
    f="$(task_file "$1")"
    [ -f "$f" ] || refuse "'$1' has no task text ($f is missing), so its log cannot be written"
    tmp="$(mktemp)"
    { cat -- "$f"
      grep -qxF '## Queue log' "$f" || printf '\n## Queue log\n\n'
      printf -- "- %s %s, the owner's word: %s\n" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$2" "$3"; } > "$tmp" \
        && cp -- "$tmp" "$f.tmp.$$" && mv -- "$f.tmp.$$" "$f" || die "cannot write $f"
    rm -f -- "$tmp"
}

# reserved <slug>: 0 when the last change of kind in the entry's log is the owner's word that made it an owner entry.
reserved() {
    [ "$(sed -nE 's/^- [0-9-]+T[0-9:]+Z kind ([a-z]+ -> [a-z]+), .*$/\1/p' "$(task_file "$1")" 2>/dev/null | tail -n 1)" = "agent -> owner" ]
}

# main_red_report: the unacknowledged red push runs of main, read once with scripts/main-ci-status.sh --recent 5 (entry
# 425), as report lines: `MAIN_RED <run line>` for each (the newest `unacknowledged-red=<n>` red lines: the acknowledged id
# is a highest id, so the unacknowledged runs are the newest red ones) and one `MAIN_RED_HINT ...` line; `MAIN_UNKNOWN
# <reason>` when the read gives no summary line; nothing when main has no unacknowledged red run. It never fails its caller.
# WF_MAIN_CI_STATUS names another script (the self-tests' stub).
main_red_report() {
    local status_script="${WF_MAIN_CI_STATUS:-$(dirname "$SELF")/../main-ci-status.sh}" out n
    out="$(bash "$status_script" --recent 5 2>&1 < /dev/null)"
    n="$(printf '%s\n' "$out" | sed -n 's/^RECENT .*unacknowledged-red=\([0-9][0-9]*\).*$/\1/p' | tail -n 1)"
    if [ -z "$n" ]; then
        n="$(printf '%s\n' "$out" | grep -v '^[[:space:]]*$' | tail -n 1 | cut -c1-200)"
        case "$n" in MAIN_UNKNOWN*) echo "$n" ;; *) echo "MAIN_UNKNOWN ${n:-no answer from main-ci-status.sh}" ;; esac
        return 0
    fi
    [ "$n" -gt 0 ] || return 0
    printf '%s\n' "$out" | awk -v n="$n" '$4 ~ /^(failure|timed_out|startup_failure)$/ && c < n { print "MAIN_RED " $0; c++ }'
    echo "MAIN_RED_HINT main has $n unacknowledged red push run(s): stop before the next push and report it with the failed jobs and your classification (pr-workflow, \"Before starting\"); only a job that no hosted runner acquired is acknowledged without the owner"
}

# print_next: the line `next` would print, after the change just made.
print_next() { echo "next: $(cmd_next)"; }

cmd_set() {
    local slug="${1:-}" kv key val status pr branch kind oldkind kindset=0 tmp first other parent old force=0 word="" wordset=0 change
    [ -n "$slug" ] && [ "$#" -ge 2 ] || usage
    shift
    entries > /dev/null
    [ -n "$(field "$slug" 2)" ] || refuse "'$slug' is not in the queue"
    status="$(field "$slug" 6)"; old="$status"; pr="$(field "$slug" 7)"; branch="$(field "$slug" 3)"
    kind="$(field "$slug" 5)"; oldkind="$kind"
    for kv in "$@"; do
        if [ "$kv" = --force ]; then force=1; continue; fi
        key="${kv%%=*}"; val="${kv#*=}"
        [ "$key" != "$kv" ] || usage
        case "$key" in
            status)
                case "$val" in planned | building | ready | pushed | waiting | merged | dropped) status="$val" ;;
                    *) refuse "status '$val' is not planned, building, ready, pushed, waiting, merged or dropped" ;; esac ;;
            pr) [[ "$val" =~ ^([0-9]+|-)$ ]] || refuse "pr '$val' is not a number or -"; pr="$val" ;;
            branch)
                [[ "$val" =~ ^(feature|bugfix|chore)/[A-Za-z0-9._/-]+$ ]] || refuse "branch '$val' has no feature/, bugfix/ or chore/ prefix"
                other="$(entries | awk -F '\t' -v b="$val" -v s="$slug" '$3 == b && $2 != s { print $2; exit }')"
                [ -z "$other" ] || refuse "branch '$val' belongs to '$other'"
                branch="$val" ;;
            kind)
                case "$val" in agent | owner) kind="$val"; kindset=1 ;; *) refuse "kind '$val' is not agent or owner" ;; esac ;;
            owner_word)
                [ -n "$(printf '%s' "$val" | tr -d '[:space:]')" ] || refuse "owner_word is empty: give the owner's sentence, or its date and source"
                case "$val" in *"$TAB"* | *$'\n'* | *$'\r'*) refuse "owner_word is one line, with no tab" ;; esac
                word="$val"; wordset=1 ;;
            *) refuse "unknown field '$key' (status, pr, branch, kind, owner_word)" ;;
        esac
    done
    if [ "$kindset" = 1 ]; then
        if [ "$oldkind" = "$kind" ]; then
            if [ "$kind" = agent ]; then refuse "'$slug' is already an agent entry"; else refuse "'$slug' is already an owner entry"; fi
        fi
        case "$old" in merged | dropped) refuse "'$slug' is $old; only an open entry changes its kind" ;; esac
    fi
    if [ "$kindset" = 1 ] && [ "$kind" = owner ]; then
        [ "$wordset" = 1 ] || refuse "kind owner is set only on the owner's explicit word: add owner_word=<the owner's sentence, or its date and source>"
        other="$(entries | awk -F '\t' -v s="$slug" '$4 == s && $5 == "agent" && $6 != "merged" && $6 != "dropped" { print $2; exit }')"
        [ -z "$other" ] || refuse "the agent entry '$other' comes after '$slug' and is open; an agent entry cannot come after an owner entry (owner entries are pushed last)"
    fi
    if [ "$kindset" = 1 ] && [ "$kind" = agent ]; then
        if [ "$wordset" != 1 ] && reserved "$slug"; then
            refuse "'$slug' is reserved by the owner (its log says so); it becomes an agent entry only on the owner's explicit word: add owner_word=<the owner's sentence, or its date and source>"
        fi
        parent="$(field "$slug" 4)"
        if [ "$parent" != - ] && [ "$(field "$parent" 5)" = owner ]; then
            case "$(field "$parent" 6)" in merged | dropped) ;;
                *) refuse "the parent '$parent' is an open owner entry; an agent entry cannot come after it (owner entries are pushed last)" ;; esac
        fi
    fi
    if [ "$status" = waiting ] && [ "$old" != waiting ]; then
        [ "$wordset" = 1 ] || refuse "status waiting is set only on the owner's explicit word: add owner_word=<the owner's sentence, or its date and source>"
        [ "$kind" = owner ] || refuse "'$slug' is an agent entry; only an owner entry waits for the owner"
        case "$old" in planned | building | ready) ;; *) refuse "'$slug' is $old; only a planned, building or ready entry becomes waiting" ;; esac
        [ "$pr" = - ] || refuse "'$slug' has PR #$pr; only an entry without a PR becomes waiting"
    fi
    if [ "$old" = waiting ] && [ "$status" != waiting ]; then
        case "$status" in planned | dropped) ;;
            *) refuse "'$slug' is waiting; it goes back to planned (owner_word=<the owner's answer or go>) or is dropped" ;; esac
        if [ "$status" = planned ] && [ "$wordset" != 1 ]; then
            refuse "'$slug' goes back to planned only on the owner's word: add owner_word=<the owner's answer or go>"
        fi
    fi
    if [ "$status" = waiting ] && [ "$kindset" = 1 ] && [ "$kind" = agent ]; then refuse "'$slug' is waiting; an agent entry never waits (set it planned first)"; fi
    if [ "$wordset" = 1 ] && [ "$kindset" != 1 ] && ! { [ "$status" = waiting ] && [ "$old" != waiting ]; } && ! { [ "$old" = waiting ] && [ "$status" = planned ]; }; then
        refuse "owner_word goes with status=waiting, with status=planned for a waiting entry, or with a change of kind"
    fi
    if [ "$status" = dropped ] && [ "$old" != dropped ] && [ "$force" != 1 ]; then
        other="$(entries | awk -F '\t' -v s="$slug" '$4 == s && $6 != "merged" && $6 != "dropped" { print $2; exit }')"
        [ -z "$other" ] || refuse "'$other' comes after '$slug' and is open; dropping '$slug' would hold it (merged is the status of a merged PR; or add --force)"
    fi
    if [ "$status" = pushed ] && [ "$old" != pushed ]; then
        [ "$pr" != - ] || refuse "status pushed needs pr=<number>"
        [ "$old" = ready ] || refuse "'$slug' is $old; only a ready entry is pushed"
        other="$(entries | awk -F '\t' -v s="$slug" '$6 == "pushed" && $2 != s { print $2; exit }')"
        [ -z "$other" ] || refuse "'$other' is pushed; one PR of the queue is pushed at a time"
        first="$(sorted | awk -F '\t' "$BLOCKED_AWK"'
            { n++; slug[n] = $2; after[n] = $4; st[n] = $6; idx[$2] = n }
            END { for (i = 1; i <= n; i++) if (st[i] != "merged" && st[i] != "dropped" && !blocked(i)) { print slug[i]; exit } }')"
        [ "$first" = "$slug" ] || refuse "'$first' comes first in the queue; '$slug' is pushed after it is merged"
        parent="$(field "$slug" 4)"
        if [ "$parent" != - ] && [ "$(field "$parent" 6)" != merged ]; then
            refuse "the parent '$parent' is not merged"
        fi
    fi
    if [ "$status" = merged ] && [ "$pr" = - ]; then refuse "status merged needs pr=<number>"; fi
    if [ "$status" = merged ] && [ "$old" != merged ] && [ "$old" != pushed ]; then
        refuse "'$slug' is $old; only a pushed entry is merged"
    fi
    tmp="$(mktemp)"
    awk -F '\t' -v OFS='\t' -v s="$slug" -v st="$status" -v p="$pr" -v b="$branch" -v k="$kind" '
        !/^#/ && NF == 7 && $2 == s { $3 = b; $5 = k; $6 = st; $7 = p } { print }' "$QUEUE_FILE" > "$tmp"
    if [ "$old" = waiting ] && [ "$status" = planned ]; then
        # Started at once, one entry at a time: after the change, `next` must name this entry for BUILD.
        other="$QUEUE_FILE"; QUEUE_FILE="$tmp"; first="$(cmd_next)"; QUEUE_FILE="$other"
        if [ "$first" != "BUILD $slug" ]; then
            rm -f -- "$tmp"
            refuse "'$slug' would not be started at once: after it, the queue would say '$first'; finish that first, then set it back to planned"
        fi
    fi
    if [ "$wordset" = 1 ] && [ ! -f "$(task_file "$slug")" ]; then
        rm -f -- "$tmp"
        refuse "'$slug' has no task text ($(task_file "$slug") is missing), so its log cannot be written"
    fi
    if [ "$wordset" = 1 ]; then
        change=""
        if [ "$kind" != "$oldkind" ]; then change="kind $oldkind -> $kind"; fi
        if [ "$status" != "$old" ]; then change="$change${change:+, }$old -> $status"; fi
        log_owner_word "$slug" "$change" "$word"
    fi
    write_file "$tmp"
    rm -f -- "$tmp"
    [ "$kind" = "$oldkind" ] || echo "set $slug: kind $oldkind -> $kind"
    echo "set $slug: status $status, pr $pr, branch $branch"
    case "$status" in merged | dropped) [ "$old" = "$status" ] || clean_workspace ;; esac
    print_next
}

cmd_show() {
    local rows
    rows="$(sorted)" || exit 2
    if [ -z "$rows" ]; then echo "(queue empty: $QUEUE_FILE)"; return 0; fi
    { printf 'order\tslug\tbranch\tafter\tkind\tstatus\tpr\n'; printf '%s\n' "$rows"; } | awk -F '\t' '
        { n[NR] = NF; for (i = 1; i <= NF; i++) { c[NR, i] = $i; if (length($i) > w[i]) w[i] = length($i) } }
        END {
            for (r = 1; r <= NR; r++) {
                line = ""
                for (i = 1; i < n[r]; i++) line = line sprintf("%-" (w[i] + 2) "s", c[r, i])
                print line c[r, n[r]]
            }
        }'
}

# waiting: the slugs of the waiting entries, in queue order, one per line.
cmd_waiting() {
    local rows
    rows="$(sorted)" || exit 2
    printf '%s\n' "$rows" | awk -F '\t' 'NF == 7 && $6 == "waiting" { print $2 }'
}

# may-push <branch>: whether a push of <branch>, or a PR from it, is allowed by the queue (see the header).
cmd_may_push() {
    local branch="${1#refs/heads/}" row slug status pr nxt
    [ -n "$branch" ] || usage
    row="$(entries | awk -F '\t' -v b="$branch" '$3 == b { print; exit }')" || exit 2
    if [ -z "$row" ]; then echo "OUTSIDE $branch"; return 0; fi
    slug="$(printf '%s\n' "$row" | cut -f2)"; status="$(printf '%s\n' "$row" | cut -f6)"; pr="$(printf '%s\n' "$row" | cut -f7)"
    if [ "$status" = pushed ]; then echo "ALLOW $slug pushed #$pr"; return 0; fi
    nxt="$(cmd_next)" || exit 2
    if [ "$nxt" = "PUSH $slug" ]; then echo "ALLOW $slug PUSH"; return 0; fi
    echo "REFUSE $slug is $status and the queue says '$nxt', not 'PUSH $slug'"
    return 1
}

cmd_next() {
    local rows
    rows="$(sorted)" || exit 2
    printf '%s\n' "$rows" | awk -F '\t' "$BLOCKED_AWK"'
        NF != 7 { next }
        { n++; slug[n] = $2; after[n] = $4; kind[n] = $5; st[n] = $6; pr[n] = $7; status[$2] = $6; idx[$2] = n }
        function open(i) { return st[i] != "merged" && st[i] != "dropped" }
        function parent_ok(i, want,   p) {   # want: "merged" or "built"
            if (after[i] == "-") return 1
            p = status[after[i]]
            if (want == "merged") return p == "merged"
            return p == "ready" || p == "pushed" || p == "merged"
        }
        function build(   i) {
            for (i = 1; i <= n; i++) if (st[i] == "building") { print "FINISH_BUILD " slug[i]; return 1 }
            for (i = 1; i <= n; i++) if (st[i] == "planned" && parent_ok(i, "built")) { print "BUILD " slug[i]; return 1 }
            return 0
        }
        END {
            for (i = 1; i <= n; i++) if (st[i] == "pushed") { pushed = i; break }
            if (pushed) {
                if (build()) exit 0
                print "WAIT " slug[pushed] " #" pr[pushed] " " kind[pushed]; exit 0
            }
            for (i = 1; i <= n; i++) if (open(i) && !blocked(i)) { first = i; break }
            if (!first) {
                for (i = 1; i <= n; i++) if (st[i] == "waiting") { print "WAIT " slug[i] " #- owner"; exit 0 }
                print "DONE"; exit 0
            }
            # A parent always sorts ahead of its child, so the first open entry has a parent that is
            # merged, or dropped (or missing from a hand-edited file): the entry cannot go on.
            if (!parent_ok(first, "merged")) { print "HOLD " slug[first] " after " after[first]; exit 0 }
            if (st[first] == "ready") { print "PUSH " slug[first]; exit 0 }
            if (st[first] == "building") { print "FINISH_BUILD " slug[first]; exit 0 }
            print "BUILD " slug[first]
        }'
}

# The self-test's cases without QUEUE_FILE, the queue file from the settings. They use self_test's `tmp`, `check`, `fails`
# and `project`.
settings_cases() {
    local home="$tmp/home-s" clone="$tmp/home-s/shop-work/shop-clone" broken args
    mkdir -p "$home"
    project "$clone" shop "~/shop-state"
    git -C "$clone" add -A && git -C "$clone" commit -q -m one
    # in_clone <args>: this script in the clone, with nothing from the caller's environment
    in_clone() { (cd "$clone" && env -u QUEUE_FILE -u WF_QUEUE_LOCKED HOME="$home" bash "$SELF" "$@"); }
    check "settings: add" "added a (agent, order 1)" 0 in_clone add a --branch chore/a --task "$tmp/task.txt"
    check "settings: the queue file is in the settings' state folder" "here" 0 sh -c "[ -f '$home/shop-state/queue/queue.tsv' ] && [ -f '$home/shop-state/queue/tasks/a.md' ] && echo here"
    check "settings: nothing else was made in the home folder" "shop-state shop-work" 0 sh -c "ls '$home' | tr '\n' ' ' | sed 's/ \$//'"
    check "settings: set runs under the lock of that file" "next: PUSH a" 0 in_clone set a status=ready
    check "settings: QUEUE_FILE wins" "DONE" 0 sh -c "cd '$clone' && HOME='$home' QUEUE_FILE='$tmp/elsewhere.tsv' bash '$SELF' next"
    check "settings: a linked worktree has the project's queue" "PUSH a" 0 sh -c "git -C '$clone' worktree add -q '$tmp/wt-s' -b chore/wt && cd '$tmp/wt-s' && env -u QUEUE_FILE HOME='$home' bash '$SELF' next"
    # The cleaner with the project's two folders: the loose files of the workspace, the task texts of the state folder.
    echo '#!/bin/sh' >"$home/shop-work/start-agent.sh"
    echo old >"$home/shop-work/scratch.md"; echo old >"$home/shop-state/loose.md"
    touch -t 200001010000 "$home/shop-work/scratch.md" "$home/shop-state/loose.md" "$home/shop-state/queue/tasks/a.md"
    check "settings: the cleaner runs on the settings' folders" "clean-agent-workspace: removed 2 files, 0 review records; kept 0 fresh or in use, 0 unknown" 0 in_clone set a status=dropped
    check "settings: the workspace's scratch file and the finished text are gone, the state folder's own file stays" "right" 0 \
        sh -c "[ ! -e '$home/shop-work/scratch.md' ] && [ ! -e '$home/shop-state/queue/tasks/a.md' ] && [ -e '$home/shop-state/loose.md' ] && echo right"
    # Settings that cannot be read: exit 2, the file's name in the reason, nothing on stdout, nothing written.
    printf '1\ta\tchore/a\t-\tagent\tready\t-\n' >"$home/shop-state/queue/queue.tsv"
    cp "$home/shop-state/queue/queue.tsv" "$tmp/queue-before"
    for broken in missing empty malformed; do
        case "$broken" in missing) rm -f "$clone/config/workflow/project.json" ;; empty) : >"$clone/config/workflow/project.json" ;;
            malformed) echo '{' >"$clone/config/workflow/project.json" ;; esac
        for args in "next" "show" "task a" "may-push chore/a" "may-push chore/outside" "set a status=building" "add b --branch chore/b --task $tmp/task.txt"; do
            # shellcheck disable=SC2086 # the words of one command
            out="$(in_clone $args 2>"$tmp/err")" && rc=0 || rc=$?
            if [ "$rc" = 2 ] && [ -z "$out" ] && grep -qF "config/workflow/project.json" "$tmp/err"; then echo "ok   settings $broken: '${args%% --task*}' answers nothing"
            else echo "FAIL settings $broken: '$args': exit $rc, '$out', $(cat "$tmp/err")" >&2; fails=$((fails + 1)); fi
        done
    done
    check "settings: the broken ones changed no file" "same" 0 sh -c "cmp -s '$tmp/queue-before' '$home/shop-state/queue/queue.tsv' && echo same"
    check "settings: a folder that is no project has no queue" "2" 0 sh -c "cd '$tmp' && env -u QUEUE_FILE HOME='$home' bash '$SELF' next >/dev/null 2>&1; echo \$?"
}

# Two projects of one owner on one machine (one home folder): each has its own queue, acknowledged CI run and review
# records, and they share the lock of the heavy runs.
two_projects_cases() {
    local home="$tmp/home-2" a="$tmp/home-2/atlas-work/atlas" b="$tmp/home-2/boreas-work/boreas" dir sha sha2 holder waiter i
    dir="$(dirname "$SELF")"
    mkdir -p "$home"
    git init -q -b main "$tmp/seed"; git -C "$tmp/seed" config user.email t@example.com; git -C "$tmp/seed" config user.name t
    git -C "$tmp/seed" commit -q --allow-empty -m one
    sha="$(git -C "$tmp/seed" rev-parse HEAD)"; sha2="$(printf '%.12s' "$sha")"
    # Both hold the same commit, so a record of it in one could be taken for the other's.
    git clone -q "$tmp/seed" "$a" 2>/dev/null; git clone -q "$tmp/seed" "$b" 2>/dev/null
    project "$a" atlas "~/atlas-state"; project "$b" boreas "~/boreas-state"
    # in_project <clone> <script> <args>: with the home folder of the two and no variable that names a file or a folder
    in_project() {
        local where="$1" script="$2"
        shift 2
        (cd "$where" && env -u QUEUE_FILE -u WF_QUEUE_LOCKED -u MAIN_CI_ACK_FILE -u LOCAL_REVIEWS_DIR -u WF_LOCK_DIR -u WF_HEAVY_RUN_HELD \
            HOME="$home" bash "$dir/$script" "$@")
    }
    check "two projects: an entry in the first" "added one (agent, order 1)" 0 in_project "$a" queue.sh add one --branch chore/one --task "$tmp/task.txt"
    check "two projects: the second's queue is empty" "DONE" 0 in_project "$b" queue.sh next
    check "two projects: the same branch is outside the second's queue" "OUTSIDE chore/one" 0 in_project "$b" queue.sh may-push chore/one
    check "two projects: an entry in the second" "added two (owner, order 1)" 0 in_project "$b" queue.sh add two --branch chore/two --kind owner --task "$tmp/task.txt"
    check "two projects: the first still has its own" "BUILD one" 0 in_project "$a" queue.sh next
    check "two projects: the first acknowledges a run" "ACK 50" 0 in_project "$a" ../main-ci-status.sh --ack 50
    check "two projects: the second's acknowledged run is its own" "ACK 10" 0 in_project "$b" ../main-ci-status.sh --ack 10
    check "two projects: two acknowledged runs are stored" "50 10" 0 sh -c "echo \$(cat '$home/atlas-state/main-ci-ack' '$home/boreas-state/main-ci-ack')"
    mkdir -p "$home/atlas-state/local-reviews/$sha"
    printf 'VERDICT: APPROVE\nREVIEWED_SHA: %s\n\nNo findings.\n' "$sha" >"$home/atlas-state/local-reviews/$sha/report"
    check "two projects: the first has a review of the commit" "APPROVE $sha (0 updates)" 0 in_project "$a" local-verdict-for-head.sh "$sha"
    check "two projects: the second has none of the same commit" "NONE $sha2 has no recorded review and is not a merge-only update: has 0 parent(s), not 2" 1 in_project "$b" local-verdict-for-head.sh "$sha"

    # The lock: the first project holds it until the test lets go; the second's run waits meanwhile. Each step waits for
    # an event (the holder's own line, the waiter's `wait` line in the event log), not for a time, so a loaded machine
    # cannot reorder them; every wait has a cap (WF_TWO_PROJECT_WAIT, 120 s), after which the case fails and lets go.
    local cap="${WF_TWO_PROJECT_WAIT:-120}" events="$home/agent-workspace/queue/locks/heavy-run.log"
    # until_true <seconds> <command...>: 0 as soon as the command succeeds, 1 when the seconds run out
    until_true() { local end=$((SECONDS + $1)); shift; until "$@"; do [ "$SECONDS" -lt "$end" ] || return 1; sleep 0.1; done; }
    in_project "$a" ../heavy-run.sh bash -c "echo first-start >>'$tmp/order'; end=\$((SECONDS + $cap)); while [ ! -e '$tmp/let-go' ] && [ \$SECONDS -lt \$end ]; do sleep 0.1; done; echo first-end >>'$tmp/order'" 2>/dev/null &
    holder=$!
    if until_true "$cap" grep -sqx first-start "$tmp/order"; then echo "ok   two projects: the first project's run holds the lock"
    else echo "FAIL two projects: the first project's run did not start within $cap s" >&2; fails=$((fails + 1)); fi
    check "two projects: a run in the second does not start while the first's is going" "75" 0 sh -c "cd '$b' && env -u WF_LOCK_DIR -u WF_HEAVY_RUN_HELD HOME='$home' bash '$dir/../heavy-run.sh' --max-wait 1 true 2>/dev/null; echo \$?"
    out="$(in_project "$b" ../heavy-run.sh --status)"
    case "$out" in *"in $a: "*) echo "ok   two projects: the second sees who holds the lock" ;; *) echo "FAIL two projects: the holder is not named: $out" >&2; fails=$((fails + 1)) ;; esac
    in_project "$b" ../heavy-run.sh --max-wait "$cap" bash -c "echo second-start >>'$tmp/order'" 2>/dev/null &
    waiter=$!
    # The waiter has asked for the lock and is waiting: its `wait` event names its command.
    if until_true "$cap" sh -c "grep -F 'second-start' '$events' | grep -q '	wait	'"; then echo "ok   two projects: the second's run waits for the lock"
    else echo "FAIL two projects: the second's run did not wait for the lock within $cap s" >&2; fails=$((fails + 1)); fi
    : >"$tmp/let-go"
    wait "$holder"; wait "$waiter"
    check "two projects: the second's run starts when the first's has ended" "first-start first-end second-start" 0 sh -c "echo \$(cat '$tmp/order')"
    check "two projects: each has its own folders, and the machine's lock folder is the only shared one" "agent-workspace atlas-state atlas-work boreas-state boreas-work" 0 sh -c "echo \$(ls '$home')"
    check "two projects: the shared folder holds the lock and nothing else" "agent-workspace/queue agent-workspace/queue/locks" 0 sh -c "cd '$home' && echo \$(find agent-workspace -mindepth 1 -type d | sort)"
}

# The cases of the status `waiting` (see the header, "Waiting for the owner"). They use self_test's `tmp`, `check`, `q`,
# `fresh` and `line`.
waiting_cases() {
    wtask() { mkdir -p "$(dirname "$QF")/tasks"; echo "Task of $1." > "$(dirname "$QF")/tasks/$1.md"; }

    fresh wt1; line 1 o1 - owner planned -; line 2 o2 - owner planned -; line 3 c - owner planned -; wtask o1; wtask o2
    sed -i.bak 's/^3\tc\tchore\/c\t-/3\tc\tchore\/c\to1/' "$QF" && rm -f "$QF.bak"
    check "waiting: only on the owner's word" "queue: refused: status waiting is set only on the owner's explicit word: add owner_word=<the owner's sentence, or its date and source>" 1 q set o1 status=waiting
    check "waiting: an empty owner_word is refused" "queue: refused: owner_word is empty: give the owner's sentence, or its date and source" 1 q set o1 status=waiting "owner_word= "
    check "waiting: owner_word with another change is refused" "queue: refused: owner_word goes with status=waiting, with status=planned for a waiting entry, or with a change of kind" 1 q set o1 status=building owner_word=x
    check "waiting: set on the owner's word" "set o1: status waiting, pr -, branch chore/o1" 0 q set o1 status=waiting "owner_word=owner, 2026-12-19 chat: hold it"
    check "waiting: the owner's word is in the entry's log, dated" "1" 0 sh -c "grep -cx -- '- [0-9]*-[0-9]*-[0-9]*T[0-9:]*Z planned -> waiting, the owner.s word: owner, 2026-12-19 chat: hold it' '$(dirname "$QF")/tasks/o1.md'"
    check "waiting: the log has its heading" "## Queue log" 0 cat "$(dirname "$QF")/tasks/o1.md"
    check "waiting: the task text is kept above the log" "Task of o1." 0 sh -c "head -1 '$(dirname "$QF")/tasks/o1.md'"
    check "waiting: the next owner entry is built, the child of the waiting one is not" "BUILD o2" 0 q next
    check "waiting: a second entry on the owner's word" "next: WAIT o1 #- owner" 0 q set o2 status=waiting owner_word=hold
    check "next: only waiting owner entries (and a child of one) print WAIT for the first" "WAIT o1 #- owner" 0 q next
    check "waiting: lists the waiting entries in queue order" "o1 o2" 0 sh -c "echo \$(QUEUE_FILE='$QF' bash '$SELF' waiting)"
    check "may-push: a waiting entry is refused" "REFUSE o1 is waiting and the queue says 'WAIT o1 #- owner', not 'PUSH o1'" 1 q may-push chore/o1
    check "waiting: a waiting entry is not built" "queue: refused: 'o1' is waiting; it goes back to planned (owner_word=<the owner's answer or go>) or is dropped" 1 q set o1 status=building
    check "waiting: kind=agent is refused while it waits" "queue: refused: 'o1' is waiting; an agent entry never waits (set it planned first)" 1 q set o1 kind=agent
    check "waiting: back to planned only on the owner's word" "queue: refused: 'o1' goes back to planned only on the owner's word: add owner_word=<the owner's answer or go>" 1 q set o1 status=planned
    check "waiting: back to planned on the owner's go, and started at once" "next: BUILD o1" 0 q set o1 status=planned "owner_word=go, 2026-12-20"
    check "waiting: the go is in the log" "1" 0 sh -c "grep -c 'waiting -> planned, the owner.s word: go, 2026-12-20' '$(dirname "$QF")/tasks/o1.md'"
    check "waiting: one entry at a time, never a batch" "queue: refused: 'o2' would not be started at once: after it, the queue would say 'BUILD o1'; finish that first, then set it back to planned" 1 q set o2 status=planned owner_word=go
    check "waiting: the refused go leaves no log line" "0" 0 sh -c "grep -c 'waiting -> planned' '$(dirname "$QF")/tasks/o2.md' || true"

    fresh wt2; line 1 a - agent planned -; line 2 o - owner planned -; wtask o
    check "waiting: an agent entry never waits" "queue: refused: 'a' is an agent entry; only an owner entry waits for the owner" 1 q set a status=waiting owner_word=x
    check "next: a waiting owner entry and a planned agent entry build the agent entry" "next: BUILD a" 0 q set o status=waiting owner_word=x
    check "waiting: the go is refused while other work comes first" "queue: refused: 'o' would not be started at once: after it, the queue would say 'BUILD a'; finish that first, then set it back to planned" 1 q set o status=planned owner_word=go

    fresh wt3; line 1 held - owner planned -; line 2 rd - owner ready -; line 3 bd - owner building -; line 4 pr - owner planned 7; line 5 pu - owner pushed 8
    wtask held; wtask rd; wtask bd
    check "waiting: a pushed entry is refused" "queue: refused: 'pu' is pushed; only a planned, building or ready entry becomes waiting" 1 q set pu status=waiting owner_word=x
    check "waiting: an entry with a PR is refused" "queue: refused: 'pr' has PR #7; only an entry without a PR becomes waiting" 1 q set pr status=waiting owner_word=x
    check "waiting: a building entry can wait" "set bd: status waiting, pr -, branch chore/bd" 0 q set bd status=waiting owner_word=x
    # The case of 2026-12-28: a planned entry with a branch, whose question held up the ready entry behind it.
    fresh wt6; line 1 held - owner planned -; line 2 rd - owner ready -; wtask held; wtask rd
    check "next: a planned entry holds up the ready one behind it until it waits" "BUILD held" 0 q next
    check "waiting: then the ready entry behind it is pushed" "next: PUSH rd" 0 q set held status=waiting owner_word=x
    check "waiting: a ready entry can wait" "set rd: status waiting, pr -, branch chore/rd" 0 q set rd status=waiting owner_word=x
    check "waiting: a built entry goes back to planned, not to ready" "queue: refused: 'rd' is waiting; it goes back to planned (owner_word=<the owner's answer or go>) or is dropped" 1 q set rd status=ready
    check "waiting: and is started at once on the owner's go" "next: BUILD rd" 0 q set rd status=planned owner_word=go

    fresh wt4; line 1 p - agent pushed 12; line 2 o - owner waiting -
    check "next: a pushed entry and a waiting one wait for the pushed PR" "WAIT p #12 agent" 0 q next
    fresh wt5; line 1 o - owner waiting -; line 2 r - owner ready -
    check "next: a ready entry behind a waiting one is pushed" "PUSH r" 0 q next
    check "may-push: so its push is allowed" "ALLOW r PUSH" 0 q may-push chore/r
    check "set: and it can be recorded as pushed" "set r: status pushed, pr 20, branch chore/r" 0 q set r status=pushed pr=20
    check "waiting: a waiting entry can be dropped" "set o: status dropped, pr -, branch chore/o" 0 q set o status=dropped
}

# The cases of `kind=owner`, an agent entry that the owner reserves (see the header, "Reserved by the owner"). They use
# self_test's `tmp`, `check`, `q`, `fresh` and `line`, and `wtask` of waiting_cases.
reserved_cases() {
    local need="only on the owner's explicit word: add owner_word=<the owner's sentence, or its date and source>"
    # The case of 2027-01-01: two built entries, the owner tests the first one and the second does not wait for it.
    fresh rs1; line 1 a - agent ready -; line 2 b - agent ready -; wtask a; wtask b
    check "reserved: only on the owner's word" "queue: refused: kind owner is set $need" 1 q set a kind=owner
    check "reserved: the kind changes" "set b: kind agent -> owner" 0 q set b kind=owner owner_word=x
    check "reserved: a second time is refused" "queue: refused: 'b' is already an owner entry" 1 q set b kind=owner owner_word=x
    check "reserved: back to agent needs the owner's word too" "queue: refused: 'b' is reserved by the owner (its log says so); it becomes an agent entry $need" 1 q set b kind=agent
    check "reserved: back to agent on the owner's word" "set b: kind owner -> agent" 0 q set b kind=agent owner_word=merge-it
    check "reserved: the entry behind it is pushed first" "next: PUSH b" 0 q set a kind=owner "owner_word=owner, 2027-01-01 chat: I test it first"
    check "reserved: the owner's word is in the entry's log, dated" "1" 0 sh -c "grep -cx -- '- [0-9]*-[0-9]*-[0-9]*T[0-9:]*Z kind agent -> owner, the owner.s word: owner, 2027-01-01 chat: I test it first' '$(dirname "$QF")/tasks/a.md'"
    check "reserved: order, status, PR and branch are kept" "1      a     chore/a  -      owner  ready   -" 0 sh -c "QUEUE_FILE='$QF' bash '$SELF' show | tail -1"
    check "reserved: its own push waits" "REFUSE a is ready and the queue says 'PUSH b', not 'PUSH a'" 1 q may-push chore/a

    fresh rs2; line 1 p - agent pushed 7; line 2 m - agent merged 3; line 3 c - agent planned -; line 4 d c agent planned -; line 5 n - agent ready -; line 6 w - agent ready -
    wtask p; wtask m; wtask c; wtask w
    check "reserved: a merged entry is refused" "queue: refused: 'm' is merged; only an open entry changes its kind" 1 q set m kind=owner owner_word=x
    check "reserved: an entry that an open agent entry comes after is refused" "queue: refused: the agent entry 'd' comes after 'c' and is open; an agent entry cannot come after an owner entry (owner entries are pushed last)" 1 q set c kind=owner owner_word=x
    check "reserved: no task text, no log, so it is refused" "queue: refused: 'n' has no task text ($(dirname "$QF")/tasks/n.md is missing), so its log cannot be written" 1 q set n kind=owner owner_word=x
    check "reserved: the refused entry is unchanged" "agent ready" 0 sh -c "awk '\$2 == \"n\" { print \$5, \$6 }' '$QF'"
    check "reserved: a PR that is already pushed" "set p: kind agent -> owner" 0 q set p kind=owner owner_word=x
    check "reserved: a fix can still be pushed to it" "ALLOW p pushed #7" 0 q may-push chore/p
    check "reserved: reserved and held in one step" "set w: status waiting, pr -, branch chore/w" 0 q set w kind=owner status=waiting owner_word=hold
    check "reserved: the log has both changes in one line" "1" 0 sh -c "grep -c 'Z kind agent -> owner, ready -> waiting, the owner.s word: hold' '$(dirname "$QF")/tasks/w.md'"

    # An owner entry that `add` made and nobody reserved: its answered question needs no owner_word, as before.
    fresh rs3; line 1 o - owner planned -; wtask o
    check "not reserved: an owner entry becomes an agent entry as before" "set o: kind owner -> agent" 0 q set o kind=agent
}

# The cases of the report of main's red runs (entry 425). They use self_test's `tmp`, `fails`, `q`, `fresh` and `line`.
# Stubs of scripts/main-ci-status.sh: green, red (it records each call) and unknown.
main_red_cases() {
    local green_out red_out
    printf '#!/bin/bash\necho called >> "%s/main-red.called"\necho "62 bbbb #10 failure failed: iOS build"\necho "61 aaaa #9 success full"\necho "RECENT green=1 light=0 one-platform=0 red=1 running=0 unverified=0 unacknowledged-red=1"\nexit 1\n' "$tmp" > "$tmp/main-red.sh"
    printf '#!/bin/bash\necho "MAIN_UNKNOWN gh api failed"\nexit 4\n' > "$tmp/main-unknown.sh"
    fresh mr1; line 1 a - agent planned -
    green_out="$(q next)"
    red_out="$(WF_MAIN_CI_STATUS="$tmp/main-red.sh" q next)"
    if [ "$green_out" = "BUILD a" ]; then echo "ok   next with a green main is one line"; else echo "FAIL next with a green main: $green_out" >&2; fails=$((fails + 1)); fi
    if [ "$(printf '%s\n' "$red_out" | head -n 1)" = "$green_out" ] && [ "$(printf '%s\n' "$red_out" | sed -n 2p)" = "MAIN_RED 62 bbbb #10 failure failed: iOS build" ] \
        && printf '%s\n' "$red_out" | sed -n 3p | grep -q '^MAIN_RED_HINT main has 1 unacknowledged red push run'; then
        echo "ok   next with a red main: the same first line, then MAIN_RED and its hint"
    else echo "FAIL next with a red main: $red_out" >&2; fails=$((fails + 1)); fi
    # A reader that takes the first line (the skills, the epic start check) reads the same answer either way.
    if [ "$(WF_MAIN_CI_STATUS="$tmp/main-red.sh" q next | head -n 1)" = "$(q next | head -n 1)" ]; then echo "ok   the first line of next is the same with and without a red main"
    else echo "FAIL the first line of next changes with a red main" >&2; fails=$((fails + 1)); fi
    out="$(WF_MAIN_CI_STATUS="$tmp/main-unknown.sh" q next)"
    if [ "$out" = "$(printf 'BUILD a\nMAIN_UNKNOWN gh api failed')" ]; then echo "ok   next when main cannot be read: the same first line, then MAIN_UNKNOWN"
    else echo "FAIL next when main cannot be read: $out" >&2; fails=$((fails + 1)); fi
    # The epic start check reads a WAIT line: it stays as it is, a red main is a line of its own after it.
    fresh mr2; line 1 o - owner waiting -
    out="$(WF_MAIN_CI_STATUS="$tmp/main-red.sh" q next | head -n 1)"
    if [ "$out" = "WAIT o #- owner" ]; then echo "ok   the WAIT line the epic start check reads stays as it is with a red main"
    else echo "FAIL the epic start check's line with a red main: $out" >&2; fails=$((fails + 1)); fi
    # may-push (the push hook) and the next: line of add and set never read main.
    rm -f "$tmp/main-red.called"
    fresh mr3; line 1 a - agent ready -
    out="$(WF_MAIN_CI_STATUS="$tmp/main-red.sh" q may-push chore/a)"
    WF_MAIN_CI_STATUS="$tmp/main-red.sh" q set a status=pushed pr=5 > "$tmp/mr3.set" 2>&1
    WF_MAIN_CI_STATUS="$tmp/main-red.sh" q add b --branch chore/b > "$tmp/mr3.add" 2>&1
    if [ "$out" = "ALLOW a PUSH" ] && [ ! -e "$tmp/main-red.called" ] && ! grep -q 'MAIN_' "$tmp/mr3.set" "$tmp/mr3.add"; then
        echo "ok   may-push and the next: line of add and set do not read main"
    else echo "FAIL may-push, set or add read main: $out; $(cat "$tmp/mr3.set" "$tmp/mr3.add" 2>&1 | tr '\n' ' ')" >&2; fails=$((fails + 1)); fi
}

self_test() {
    local tmp fails=0 out rc
    tmp="$(mktemp -d)"
    trap 'rm -rf -- "$tmp"' EXIT
    # has_line <line> <text>: the text has a line equal to <line>, whole (`BUILD a` is not `FINISH_BUILD a`).
    has_line() { printf '%s\n' "$2" | grep -qxF -- "$1"; }
    check() { # check <description> <expected line, whole> <expected exit> <command...>
        local d="$1" want="$2" wantrc="$3"
        shift 3
        out="$("$@" 2>&1)" && rc=0 || rc=$?
        if [ "$rc" = "$wantrc" ] && has_line "$want" "$out"; then
            echo "ok   $d"
        else
            echo "FAIL $d: expected exit $wantrc and '$want', got exit $rc:" >&2
            printf '%s\n' "$out" | sed 's/^/       /' >&2
            fails=$((fails + 1))
        fi
    }
    # The comparison itself: a substring of a line is not a match.
    if has_line "BUILD a" "FINISH_BUILD a" || ! has_line "BUILD a" "$(printf 'x\nBUILD a')"; then
        echo "FAIL the comparison is not whole-line" >&2; fails=$((fails + 1))
    else
        echo "ok   the comparison is whole-line (BUILD a does not match FINISH_BUILD a)"
    fi
    printf 'Do the thing.\nScope: this file.\n' > "$tmp/task.txt"
    # Every case reads a green main (a stub of scripts/main-ci-status.sh), so none reaches the network (entry 425).
    printf '#!/bin/bash\necho "61 aaaa #9 success full"\necho "RECENT green=1 light=0 one-platform=0 red=0 running=0 unverified=0 unacknowledged-red=0"\n' > "$tmp/main-green.sh"
    export WF_MAIN_CI_STATUS="$tmp/main-green.sh"
    # An add without its own --task gets the common text file, so the cases below stay about their subject.
    q() {
        case " $* " in
            " add "*" --task "*) QUEUE_FILE="$QF" bash "$SELF" "$@" ;;
            " add "*) QUEUE_FILE="$QF" bash "$SELF" "$@" --task "$tmp/task.txt" ;;
            *) QUEUE_FILE="$QF" bash "$SELF" "$@" ;;
        esac
    }
    fresh() { QF="$tmp/$1/queue.tsv"; }
    # line <order> <slug> <after> <kind> <status> <pr>: one entry, written straight into the file
    line() { mkdir -p "$(dirname "$QF")"; printf '%s\t%s\tchore/%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$2" "$3" "$4" "$5" "$6" >> "$QF"; }

    q_fresh_add() { QF="$tmp/nx1/queue.tsv"; q add a --branch chore/a; }
    q_ready_first() { QF="$tmp/nx2/queue.tsv"; q add a --branch chore/a >/dev/null && q add b --branch chore/b >/dev/null \
        && q set a status=building >/dev/null && q set a status=ready; }
    q_two_entries() { QF="$tmp/nx3/queue.tsv"; q add a --branch chore/a >/dev/null && q add b --branch chore/b >/dev/null \
        && q set a status=building; }

    # add, ordering, refusals
    fresh add
    check "next on a missing file" "DONE" 0 q next
    check "add a" "added a (agent, order 1)" 0 q add a --branch chore/a
    check "add writes the queue file" "$QF" 0 sh -c "test -f '$QF' && echo '$QF'"
    check "add owner o" "added o (owner, order 2)" 0 q add o --branch chore/o --kind owner
    check "add b after a" "added b (agent, order 3, after a)" 0 q add b --branch chore/b --after a
    check "duplicate slug" "queue: refused: slug 'a' is already in the queue" 1 q add a --branch chore/a2
    check "duplicate branch" "queue: refused: branch 'chore/a' is already in the queue" 1 q add c --branch chore/a
    check "unknown --after" "queue: refused: --after 'zz' is not in the queue" 1 q add c --branch chore/c --after zz
    check "agent after owner" "queue: refused: an agent entry cannot come after the owner entry 'o' (owner entries are pushed last)" 1 q add c --branch chore/c --after o
    check "owner after owner is fine" "added o2 (owner, order 4, after o)" 0 q add o2 --branch chore/o2 --kind owner --after o
    check "bad branch prefix" "queue: refused: branch 'docs/c' has no feature/, bugfix/ or chore/ prefix" 1 q add c --branch docs/c
    check "bad kind" "queue: refused: kind 'human' is not agent or owner" 1 q add c --branch chore/c --kind human
    check "bad slug" "queue: refused: slug 'C_1' is not kebab-case" 1 q add C_1 --branch chore/c
    check "fifth open entry" "added c (agent, order 5)" 0 q add c --branch chore/c
    check "agent entries order before owner entries" "5      c     chore/c   -      agent  planned  -" 0 sh -c "QUEUE_FILE='$QF' bash '$SELF' show | sed -n 4p"
    check "owner entries last" "4      o2    chore/o2  o      owner  planned  -" 0 sh -c "QUEUE_FILE='$QF' bash '$SELF' show | tail -1"
    check "next builds the first entry" "BUILD a" 0 q next
    check "set unknown slug" "queue: refused: 'zz' is not in the queue" 1 q set zz status=ready
    check "set bad status" "queue: refused: status 'done' is not planned, building, ready, pushed, waiting, merged or dropped" 1 q set a status=done
    check "set bad pr" "queue: refused: pr 'x1' is not a number or -" 1 q set a pr=x1
    check "set bad field" "queue: refused: unknown field 'after' (status, pr, branch, kind, owner_word)" 1 q set a after=b
    check "set a bad kind" "queue: refused: kind 'human' is not agent or owner" 1 q set a kind=human
    check "set kind agent on an agent entry refused" "queue: refused: 'a' is already an agent entry" 1 q set a kind=agent
    check "an owner entry after an open owner entry stays owner" "queue: refused: the parent 'o' is an open owner entry; an agent entry cannot come after it (owner entries are pushed last)" 1 q set o2 kind=agent
    check "pushed needs a PR" "queue: refused: status pushed needs pr=<number>" 1 q set a status=pushed
    check "a planned entry is not pushed" "queue: refused: 'c' is planned; only a ready entry is pushed" 1 q set c status=pushed pr=9
    check "merged needs a PR" "queue: refused: status merged needs pr=<number>" 1 q set c status=merged
    check "a planned entry is not merged" "queue: refused: 'c' is planned; only a pushed entry is merged" 1 q set c status=merged pr=9
    check "set a building" "set a: status building, pr -, branch chore/a" 0 q set a status=building
    check "FINISH_BUILD the building entry" "FINISH_BUILD a" 0 q next
    check "set a ready" "set a: status ready, pr -, branch chore/a" 0 q set a status=ready
    check "PUSH a ready first entry" "PUSH a" 0 q next
    check "set a pushed" "set a: status pushed, pr 11, branch chore/a" 0 q set a status=pushed pr=11
    check "child of a pushed parent is built" "BUILD b" 0 q next
    check "b ready" "set b: status ready, pr -, branch chore/b" 0 q set b status=ready
    check "a ready entry is not merged" "queue: refused: 'b' is ready; only a pushed entry is merged" 1 q set b status=merged pr=12
    check "next independent entry is built" "BUILD c" 0 q next
    check "a child is not pushed while its parent is pushed" "queue: refused: 'a' is pushed; one PR of the queue is pushed at a time" 1 q set b status=pushed pr=12
    check "set c dropped" "set c: status dropped, pr -, branch chore/c" 0 q set c status=dropped
    check "add after a dropped entry refused" "queue: refused: --after 'c' is dropped" 1 q add d --branch chore/d --after c
    check "add d" "added d (agent, order 6)" 0 q add d --branch chore/d
    check "a sixth open entry is added (no limit)" "added e (agent, order 7)" 0 q add e --branch chore/e
    check "a seventh open entry is added" "added f (agent, order 8)" 0 q add f --branch chore/f
    check "a new agent entry comes after the open agent entries, before the owner entries" "8      f     chore/f   -      agent  planned  -" 0 sh -c "QUEUE_FILE='$QF' bash '$SELF' show | sed -n 7p"
    check "the owner entries stay last after it" "4      o2    chore/o2  o      owner  planned  -" 0 sh -c "QUEUE_FILE='$QF' bash '$SELF' show | tail -1"
    check "add ends with the next action" "next: BUILD a" 0 q_fresh_add
    check "set ready ends with PUSH, not another BUILD" "next: PUSH a" 0 q_ready_first
    check "a second entry is not built before the first is pushed" "next: FINISH_BUILD a" 0 q_two_entries
    check "comments and blank lines are ignored" "BUILD d" 0 sh -c "printf '# note\n\n' >> '$QF'; QUEUE_FILE='$QF' bash '$SELF' next"

    # every branch of next, from a hand-written file
    fresh n1; mkdir -p "$(dirname "$QF")"; : > "$QF"
    check "DONE on an empty file" "DONE" 0 q next
    fresh n2; line 1 a - agent merged 3; line 2 b - owner dropped -
    check "DONE when every entry is merged or dropped" "DONE" 0 q next
    fresh n3; line 1 a - agent ready -; line 2 b - agent building -
    check "PUSH beats a building entry when nothing is pushed" "PUSH a" 0 q next
    fresh n4; line 1 a - agent merged 3; line 2 b a agent ready -
    check "PUSH a child whose parent is merged" "PUSH b" 0 q next
    fresh n5; line 1 a - agent pushed 3; line 2 b - agent ready -; line 3 c - agent building -; line 4 d - agent planned -
    check "FINISH_BUILD before BUILD while pushed" "FINISH_BUILD c" 0 q next
    fresh n6; line 1 a - agent pushed 3; line 2 b a agent planned -
    check "BUILD a child of the pushed entry" "BUILD b" 0 q next
    fresh n7; line 1 a - agent pushed 3; line 2 b - agent ready -; line 3 o - owner ready -
    check "WAIT when nothing is left to build" "WAIT a #3 agent" 0 q next
    fresh n8; line 1 a - agent merged 3; line 2 o - owner pushed 4
    check "WAIT names an owner entry" "WAIT o #4 owner" 0 q next
    fresh n9; line 1 a - agent dropped -; line 2 b a agent ready -
    check "HOLD a child of a dropped parent" "HOLD b after a" 0 q next
    fresh n10; line 1 a - agent dropped -; line 2 b a agent planned -
    check "HOLD a planned child of a dropped parent" "HOLD b after a" 0 q next
    fresh n11; line 1 a - agent planned -; line 2 o - owner ready -
    check "idle time builds the first entry, the owner entry waits" "BUILD a" 0 q next
    fresh n12; line 1 a - agent pushed 3; line 2 b a agent building -; line 3 c b agent planned -
    check "a grandchild waits until its parent is built" "FINISH_BUILD b" 0 q next
    fresh n13; line 1 a - agent pushed 3; line 2 b a agent planned -; line 3 c b agent planned -
    check "BUILD takes queue order" "BUILD b" 0 q next
    fresh n14; line 2 o - owner ready -; line 5 a - agent ready -
    check "an agent entry is pushed before an owner entry added earlier" "PUSH a" 0 q next
    fresh n15; line 1 a - agent merged 3; line 2 o - owner ready -
    check "PUSH an owner entry once everything ahead is merged" "PUSH o" 0 q next
    fresh n16; line 1 a - agent pushed 3; line 2 b - agent dropped -
    check "WAIT ignores dropped entries" "WAIT a #3 agent" 0 q next
    # kind=agent: an owner entry whose question the owner answered becomes an ordinary entry
    fresh kind0; line 1 a - agent merged 3; line 2 o - owner pushed 4
    check "set kind agent prints the change" "set o: kind owner -> agent" 0 q set o kind=agent
    check "the pushed entry now waits as an agent entry" "WAIT o #4 agent" 0 q next
    check "status, pr and branch are kept" "2      o     chore/o  -      agent  pushed  4" 0 sh -c "QUEUE_FILE='$QF' bash '$SELF' show | tail -1"
    fresh kind1; line 1 a - agent planned -; line 2 o - owner planned -; line 3 p - owner planned -
    check "kind agent with a status in one set" "set p: status building, pr -, branch chore/p" 0 q set p kind=agent status=building
    check "the changed entry is ordered with the agent entries" "3      p     chore/p  -      agent  building  -" 0 sh -c "QUEUE_FILE='$QF' bash '$SELF' show | sed -n 3p"
    fresh kind2; line 1 o - owner merged 3
    check "a merged entry keeps its kind" "queue: refused: 'o' is merged; only an open entry changes its kind" 1 q set o kind=agent
    fresh kind3; line 1 o - owner merged 3; line 2 p o owner planned -
    check "an owner entry after a merged owner entry may change" "set p: kind owner -> agent" 0 q set p kind=agent
    fresh n30; line 1 a - agent pushed 3; line 2 b a agent ready -
    check "dropping an entry that an open entry comes after is refused" "queue: refused: 'b' comes after 'a' and is open; dropping 'a' would hold it (merged is the status of a merged PR; or add --force)" 1 q set a status=dropped
    check "--force drops it" "set a: status dropped, pr 3, branch chore/a" 0 q set a --force status=dropped
    fresh n31; line 1 a - agent pushed 3; line 2 b a agent dropped -
    check "dropping an entry whose dependants are all closed is allowed" "set a: status dropped, pr 3, branch chore/a" 0 q set a status=dropped
    fresh n18; line 1 a - agent dropped -; line 2 b a agent ready -
    check "pushed refused while the parent is not merged" "queue: refused: the parent 'a' is not merged" 1 q set b status=pushed pr=5
    fresh n19; line 1 a - agent planned -; line 2 c - agent ready -
    check "pushed out of order" "queue: refused: 'a' comes first in the queue; 'c' is pushed after it is merged" 1 q set c status=pushed pr=9
    fresh n20; line 1 a - agent pushed 3; line 2 c - agent ready -
    check "a second pushed entry refused" "queue: refused: 'a' is pushed; one PR of the queue is pushed at a time" 1 q set c status=pushed pr=12
    check "a merged entry stays merged" "set a: status merged, pr 3, branch chore/a" 0 q set a status=merged
    check "setting merged again is no transition" "set a: status merged, pr 3, branch chore/a" 0 q set a status=merged
    fresh n21; line 1 a - agent building -
    check "a building entry is not pushed" "queue: refused: 'a' is building; only a ready entry is pushed" 1 q set a status=pushed pr=4
    # add --first: the fix or revert of a red run of main goes before every open entry of its kind
    fresh first; line 3 a - agent ready -; line 4 b - agent planned -; line 7 o - owner planned -
    check "--first refuses --after" "queue: refused: --first takes no --after: a first entry has no parent" 1 q add r --branch bugfix/r --first --after a
    check "add --first takes an order below every other" "added r (agent, order 0)" 0 q add r --branch bugfix/r --first
    check "the --first entry sorts first" "0      r     bugfix/r  -      agent  planned  -" 0 sh -c "QUEUE_FILE='$QF' bash '$SELF' show | sed -n 2p"
    check "next builds it before a ready entry" "BUILD r" 0 q next
    check "a second --first goes before the first" "added r2 (agent, order -1)" 0 q add r2 --branch bugfix/r2 --first
    fresh first0; line 0 a - agent ready -
    check "--first below order 0 is negative" "added r (agent, order -1)" 0 q add r --branch bugfix/r --first
    check "a negative order is read and sorted first" "-1     r     bugfix/r  -      agent  planned  -" 0 sh -c "QUEUE_FILE='$QF' bash '$SELF' show | sed -n 2p"
    check "an owner entry with --first stays after the agent entries" "added o (owner, order -2)" 0 q add o --branch chore/o --kind owner --first
    check "owner entries still last" "-2     o     chore/o   -      owner  planned  -" 0 sh -c "QUEUE_FILE='$QF' bash '$SELF' show | tail -1"
    fresh bad; mkdir -p "$tmp/bad"; printf 'x\ta\n' > "$QF"
    check "a malformed line exits 2" "queue: $QF:1 is not <order> <slug> <branch> <after> <kind> <status> <pr>" 2 q next
    fresh n17; line 1 a - agent pushed 3
    check "pushed entry can be set merged" "set a: status merged, pr 3, branch chore/a" 0 q set a status=merged
    check "after the merge: DONE" "DONE" 0 q next

    # The lock: six adds at once all land, each with its own order (without it, replacing the file loses
    # updates), and an add that cannot get the lock refuses instead of writing.
    fresh lk1; mkdir -p "$tmp/lk1"
    for s in a b c d e f; do q add "$s" --branch "chore/$s" >/dev/null 2>&1 & done
    wait
    out="$(q show 2>&1)"
    if [ "$(printf '%s\n' "$out" | grep -c ' planned ')" = 6 ]; then echo "ok   six concurrent adds all land"; else
        echo "FAIL six concurrent adds: expected 6 planned entries, got:" >&2; printf '%s\n' "$out" | sed 's/^/       /' >&2; fails=$((fails + 1)); fi
    check "the six concurrent adds have six different orders" "1 2 3 4 5 6" 0 sh -c "awk -F '\t' '{ print \$1 }' '$QF' | sort -n | tr '\n' ' ' | sed 's/ \$//'"
    fresh lk2; mkdir -p "$tmp/lk2"
    perl -e 'use Fcntl qw(:flock); open(my $f, ">>", $ARGV[0]) or exit 2; flock($f, LOCK_EX) or exit 2; sleep 4' "$QF.lock" &
    local holder=$!
    sleep 1
    out="$(WF_QUEUE_LOCK_WAIT=1 q add a --branch chore/a 2>&1)" && rc=0 || rc=$?
    if [ "$rc" = 1 ] && printf '%s' "$out" | grep -qF 'the queue file is locked by another add or set'; then echo "ok   an add that cannot get the lock refuses"; else
        echo "FAIL locked add: expected exit 1 and the refusal, got exit $rc: $out" >&2; fails=$((fails + 1)); fi
    if [ ! -e "$QF" ]; then echo "ok   the refused add wrote nothing"; else echo "FAIL the refused add wrote the file" >&2; fails=$((fails + 1)); fi
    wait "$holder"
    check "the same add works once the lock is free" "added a (agent, order 1)" 0 q add a --branch chore/a

    check "usage error exits 2" "usage: scripts/queue/queue.sh add <slug> --branch <branch> --task <file|-> [--after <slug> | --first] [--kind agent|owner]" 2 bash "$SELF" bogus
    check "add without --branch exits 2" "usage: scripts/queue/queue.sh add <slug> --branch <branch> --task <file|-> [--after <slug> | --first] [--kind agent|owner]" 2 q add x

    # `set` runs the workspace cleaner when an entry becomes merged or dropped (and only then), on the
    # workspace the queue file lives in; the cleaner's own guard refuses a directory that does not hold the clone it is
    # run in, so these cases run in one (its folder has another name than this project's).
    fresh wsq
    local wsd="$tmp/wsq" mout mrc back="$PWD"
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
    unset GIT_DIR GIT_WORK_TREE
    # project <clone folder> <name> <state folder>: a project with the settings of no real one
    project() {
        mkdir -p "$1/config/workflow" && git init -q -b main "$1" || return 1
        git -C "$1" config user.email t@example.com; git -C "$1" config user.name t
        sed -e "s#\"demo\"#\"$2\"#" -e "s#\"demo-owner\"#\"$2-owner\"#" -e "s#\"demo-bot\"#\"$2-bot\"#" -e "s#\"~/work\"#\"~/$2-work\"#" \
            -e "s#\"/srv/demo-state\"#\"$3\"#" "$(dirname "$SELF")/../check-workflow-config-fixtures/project/project.json" >"$1/config/workflow/project.json"
    }
    project "$wsd/shop-clone" shop "~/shop-state"; mkdir -p "$wsd/queue"; echo '#!/bin/sh' >"$wsd/start-agent.sh"
    cd "$wsd/shop-clone" || return 1
    QF="$wsd/queue/queue.tsv"
    printf 'Task.\n' >"$tmp/wsq-task.txt"
    q add a --branch chore/a --task "$tmp/wsq-task.txt" >/dev/null
    echo old >"$wsd/scratch-old.md"; touch -t 200001010000 "$wsd/scratch-old.md"
    echo old >"$wsd/mc-1.md"; touch -t 200001010000 "$wsd/mc-1.md"
    q set a status=building >/dev/null; q set a status=ready >/dev/null; q set a status=pushed pr=7 >/dev/null
    check "cleaner: setting an entry pushed does not run it" "kept" 0 sh -c "[ -e '$wsd/scratch-old.md' ] && echo kept"
    mout="$(q set a status=merged pr=7 2>&1)"
    check "cleaner: setting an entry merged deletes the old scratch file" "gone" 0 sh -c "[ ! -e '$wsd/scratch-old.md' ] && [ ! -e '$wsd/mc-1.md' ] && echo gone"
    check "cleaner: its summary line is printed before next" "clean-agent-workspace: removed 2 files, 0 review records; kept 1 fresh or in use, 0 unknown" 0 printf '%s\n' "$mout"
    check "cleaner: the queue file and the task text are kept" "kept" 0 sh -c "[ -e '$wsd/queue/queue.tsv' ] && [ -e '$wsd/queue/tasks/a.md' ] && echo kept"
    q add b --branch chore/b --task "$tmp/wsq-task.txt" >/dev/null
    echo old >"$wsd/older-than-b.md"; touch -t 200001010000 "$wsd/older-than-b.md"
    touch -t 200001010000 "$wsd/queue/tasks/b.md"
    out="$(q set b status=dropped 2>&1)"
    check "cleaner: dropping an entry runs it too" "gone" 0 sh -c "[ ! -e '$wsd/older-than-b.md' ] && echo gone"
    echo old >"$wsd/open-guard.md"; touch -t 200001010000 "$wsd/open-guard.md"
    q add c --branch chore/c --task "$tmp/wsq-task.txt" >/dev/null
    touch -t 200201010000 "$wsd/queue/tasks/c.md"
    echo old >"$wsd/used-by-c.md"; touch -t 200301010000 "$wsd/used-by-c.md"
    q add d --branch chore/d --task "$tmp/wsq-task.txt" >/dev/null
    q set d status=dropped >/dev/null
    check "cleaner: a file newer than the oldest open entry's text survives another entry's end" "kept" 0 sh -c "[ -e '$wsd/used-by-c.md' ] && echo kept"
    # A cleaner that fails is not silent: a warning on stderr, the set itself still succeeds.
    q set c status=building >/dev/null; q set c status=ready >/dev/null; q set c status=pushed pr=9 >/dev/null
    mkdir -p "$wsd/queue/subagent"; printf '2000-01-01T00:00:00\told\n' >"$wsd/queue/subagent/guard.log"; chmod 000 "$wsd/queue/subagent/guard.log"
    mout="$(q set c status=merged pr=9 2>&1)" && mrc=0 || mrc=$?
    chmod 600 "$wsd/queue/subagent/guard.log"
    check "cleaner: a failing cleaner does not fail the set" "0" 0 printf '%s\n' "$mrc"
    check "cleaner: a failing cleaner leaves a warning" "queue: warning: the workspace cleaner exited with status 1 (clean-agent-workspace: could not read queue/subagent/guard.log; it is not trimmed); run scripts/dev/clean-agent-workspace.sh to see it" 0 printf '%s\n' "$mout"
    check "cleaner: the set still prints its summary and next lines after a failing cleaner" "2" 0 sh -c "printf '%s\n' '$mout' | grep -c '^clean-agent-workspace: removed\|^next: '"
    check "cleaner: a set that is refused runs no cleaner" "quiet" 0 sh -c "QUEUE_FILE='$tmp/nowhere/queue.tsv' bash '$SELF' set zz status=merged pr=1 2>&1 | grep -q clean-agent || echo quiet"
    cd "$back" || return 1

    # The task text: required, copied next to the queue file, printed by `task`.
    fresh txt
    nt() { QUEUE_FILE="$QF" bash "$SELF" "$@"; }   # no common text file added
    check "add without --task is refused" "queue: refused: an entry needs its task text: --task <file> (or --task - for stdin)" 1 nt add a --branch chore/a
    check "a task file that is not there is refused" "queue: refused: the task text file '$tmp/nope.txt' does not exist" 1 nt add a --branch chore/a --task "$tmp/nope.txt"
    printf 'Other text.\n' > "$tmp/other.txt"
    : > "$tmp/empty.txt"; printf ' \n\t\n' > "$tmp/blank.txt"
    check "an empty task text is refused" "queue: refused: the task text is empty" 1 nt add a --branch chore/a --task "$tmp/empty.txt"
    check "a blank task text is refused" "queue: refused: the task text is empty" 1 nt add a --branch chore/a --task "$tmp/blank.txt"
    check "stdin text, empty, is refused" "queue: refused: the task text is empty" 1 sh -c "printf '' | QUEUE_FILE='$QF' bash '$SELF' add a --branch chore/a --task -"
    if [ ! -e "$QF" ] && [ ! -e "$(dirname "$QF")/tasks/a.md" ]; then echo "ok   a refused add writes neither the entry nor the text"; else echo "FAIL a refused add left a file" >&2; fails=$((fails + 1)); fi
    check "add with a task file" "added a (agent, order 1)" 0 nt add a --branch chore/a --task "$tmp/task.txt"
    check "the text is kept next to the queue file" "Scope: this file." 0 cat "$(dirname "$QF")/tasks/a.md"
    check "task prints it" "Do the thing." 0 nt task a
    check "add with the text on stdin" "added b (agent, order 2)" 0 sh -c "printf 'From stdin.\n' | QUEUE_FILE='$QF' bash '$SELF' add b --branch chore/b --task -"
    check "task prints the stdin text" "From stdin." 0 nt task b
    check "task of an unknown slug" "queue: refused: 'zz' is not in the queue" 1 nt task zz
    rm -f "$(dirname "$QF")/tasks/b.md"
    check "task of an entry whose text is gone" "queue: refused: 'b' has no task text ($(dirname "$QF")/tasks/b.md is missing)" 1 nt task b
    check "a refused add (duplicate slug) keeps the first text" "Do the thing." 0 sh -c "QUEUE_FILE='$QF' bash '$SELF' add a --branch chore/a2 --task '$tmp/other.txt' >/dev/null 2>&1; cat '$(dirname "$QF")/tasks/a.md' | head -1"
    # may-push: a push of an entry's branch only when the queue says PUSH for it, or for its open PR.
    fresh mp0
    check "may-push: no queue file, every branch is outside" "OUTSIDE chore/x" 0 q may-push chore/x
    fresh mp1; line 1 a - agent pushed 386; line 2 b - owner ready -; line 3 c - agent planned -; line 4 d - agent merged 380; line 5 e - agent dropped -
    check "may-push: a branch not in the queue is outside" "OUTSIDE feature/epic/route" 0 q may-push feature/epic/route
    check "may-push: the pushed entry takes new commits" "ALLOW a pushed #386" 0 q may-push chore/a
    check "may-push: refs/heads/ is ignored" "ALLOW a pushed #386" 0 q may-push refs/heads/chore/a
    check "may-push: a ready entry behind a PR waiting for the owner is refused (the #386/#387 case)" "REFUSE b is ready and the queue says 'BUILD c', not 'PUSH b'" 1 q may-push chore/b
    check "may-push: a planned entry is refused" "REFUSE c is planned and the queue says 'BUILD c', not 'PUSH c'" 1 q may-push chore/c
    check "may-push: a merged entry is refused" "REFUSE d is merged and the queue says 'BUILD c', not 'PUSH d'" 1 q may-push chore/d
    check "may-push: a dropped entry is refused" "REFUSE e is dropped and the queue says 'BUILD c', not 'PUSH e'" 1 q may-push chore/e
    fresh mp2; line 1 a - agent merged 386; line 2 b - owner ready -
    check "may-push: once the previous PR is merged, PUSH allows it" "ALLOW b PUSH" 0 q may-push chore/b
    fresh mp3; line 1 a - agent ready -; line 2 b - agent ready -
    check "may-push: only the entry that PUSH names" "REFUSE b is ready and the queue says 'PUSH a', not 'PUSH b'" 1 q may-push chore/b
    fresh mp4; line 1 a - agent building -
    check "may-push: a building entry is refused" "REFUSE a is building and the queue says 'FINISH_BUILD a', not 'PUSH a'" 1 q may-push chore/a
    fresh mpbad; mkdir -p "$tmp/mpbad"; printf 'x\ta\n' > "$QF"
    check "may-push: an unreadable queue file exits 2" "queue: $QF:1 is not <order> <slug> <branch> <after> <kind> <status> <pr>" 2 q may-push chore/a
    check "may-push without a branch is a usage error" "usage: scripts/queue/queue.sh add <slug> --branch <branch> --task <file|-> [--after <slug> | --first] [--kind agent|owner]" 2 q may-push

    waiting_cases
    reserved_cases
    main_red_cases
    settings_cases
    two_projects_cases

    if [ "$fails" = 0 ]; then echo "queue.sh self-test: all passed"; else echo "queue.sh self-test: $fails failed" >&2; fi
    [ "$fails" = 0 ]
    exit $?
}

case "${1:-}" in
    --self-test) [ "$#" = 1 ] || usage; self_test ;;
    add) shift; need_queue_file; locked add "$@" ;;
    set) shift; need_queue_file; locked set "$@" ;;
    show) [ "$#" = 1 ] || usage; need_queue_file; cmd_show ;;
    waiting) [ "$#" = 1 ] || usage; need_queue_file; cmd_waiting ;;
    task) [ "$#" = 2 ] || usage; need_queue_file; cmd_task "$2" ;;
    next) [ "$#" = 1 ] || usage; need_queue_file; cmd_next && main_red_report ;;
    may-push) [ "$#" = 2 ] || usage; need_queue_file; cmd_may_push "$2" ;;
    *) usage ;;
esac
