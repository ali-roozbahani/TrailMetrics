#!/usr/bin/env bash
# The orchestrator's tool for an implementer subagent's git worktree (tm-agent-loop, "Subagents"):
# create the worktree from a local branch, take the implementer's commits back into the task branch,
# remove it. Run it from the main clone, never from inside a worktree, and never as the implementer
# (the implementer's guard, scripts/subagent/guard.sh, refuses this script to it).
#
#   scripts/subagent/worktree.sh create <name> --from <local branch> --allow <path>... [<secrets file option>...]
#   scripts/subagent/worktree.sh take <name>
#   scripts/subagent/worktree.sh remove <name> [--force]
#   scripts/subagent/worktree.sh list
#   scripts/subagent/worktree.sh check-path <worktree dir> <repo-relative path>    (used by the guard)
#   scripts/subagent/worktree.sh --self-test
#
# The secrets files with their options, the shared build daemons, the leftover folders, the kept processes and the worker's
# name in the messages are `secret_files`, `shared_daemons`, `worktree_leftover_dirs`, `kept_processes` and `worker_agent` of
# the main clone's settings (config/workflow/project.json, read with scripts/lib/project-config.sh). create, take and remove
# refuse, and change nothing, when these cannot be read.
#
# create <name>: `<name>` is lowercase letters, digits and `-`. It makes the worktree
#   `<main clone>/.claude/worktrees/<name>` (inside the clone, so the subagent's file tools work
#   there without a prompt; the folder is git-ignored by the repository's .gitignore and is not part of
#   any build) on a new local branch `chore/wt-<name>` that starts at the tip of `--from`
#   (the committed state: uncommitted changes of the main clone are not in it). Each `--allow` is a
#   repo-relative path the implementer may write: a directory (a prefix) or one file; no `..`, no
#   absolute path, no glob, nothing under `.git`. A path written with a trailing `/` (`dir/`) is a
#   directory whether or not it exists in the start commit (a new directory the task creates); a path
#   without one is a directory only when it exists there, else one file. At least one is required. The record is written to
#   the worktree's own git directory (`<git dir>/worktrees/<name>/tm-subagent/`: `allowed`, `from`,
#   `base`, `branch`), which no file tool of the implementer is allowed to write, and is what the
#   guard and `take` read.
#   A path that already exists refuses, except one that holds only an empty directory whose name is in the settings'
#   `worktree_leftover_dirs` (a leftover that reappears after `remove`), which `create` clears with `rmdir` and reports.
#   Each secrets file of the settings has an option (`worktree_flag`; a usage error lists them) that puts a symbolic link to
#   that git-ignored file of the main clone into the worktree, at the same path, so the module's build works there. The files
#   are never read, printed or copied by this script; a missing one refuses. The worktree path differs from the root
#   the deny rules of .claude/settings.json name, so reading the link through the worktree needs its
#   own deny rule (the guard also refuses it).
#   The branch name has the `chore/` prefix, is local only and is never pushed (no queue entry, no PR).
#   The implementer's task file goes next to the worktree, `<main clone>/.claude/worktrees/<name>.task.md`
#   (written by the orchestrator, git-ignored with the folder, inside the project directory so the
#   subagent can read it, and outside the worktree so it never shows up in its `git status`); `create`
#   prints the path and `remove` deletes the file.
#
# take <name>: brings the commits the implementer made since the last take (or since the start) into
#   the branch the worktree was created from, which must be checked out and clean in the main clone,
#   one commit at a time with `git cherry-pick`, oldest first. Refuses, and changes nothing, when: the
#   worktree has uncommitted changes, is not on its branch, or a commit is a merge or changes a file
#   outside the allowed paths. A conflict or any failing pick ends with the branch reset to where it
#   was before the take (only our own picks are discarded) and exit 1. On success the take's end point
#   becomes the new `base`, so a second take brings only newer commits.
#
# remove <name>: removes the links, the worktree and its branch. Refuses while the worktree has
#   uncommitted changes or commits that were not taken, unless `--force`.
#
# Processes: a successful `take` (also one with nothing to take) and `remove` end every process that
#   belongs to the worktree, before `remove` deletes it, and print one line per process: `ended pid <pid>
#   started <start time>: <command>` (the command cut to 200 characters, a word with '=', '://' or '@'
#   shown as <value>, the rule of scripts/heavy-run.sh). A process belongs to it when its current
#   directory is the worktree or below it, or its command line names the worktree's path (followed by '/',
#   a space, a quote or the end, so `<name>-2` is another worktree's). Both are read from the system (`/proc`
#   or `lsof`, and `ps`), never from a session's list of its shells, and the path reaches the matcher
#   through the environment, so no matcher matches its own command line. Never ended: this script, its
#   ancestors and its children; the heavy-run lock holder (its pid from the lock's info file) and every
#   process below it; a shared build daemon of the settings (`daemon_pids`) and every process below it; a process whose
#   command line matches one of the extended regular expressions of the settings' `kept_processes` (devices and their tools;
#   each printed as `kept`). A build tool's client that a worker started is
#   not a daemon and is ended. A process gets TERM, and KILL
#   after 5 s if it is still the same one (same start time); a second and third pass end what the first
#   one's processes started while they ended. The orchestrator copies these lines into its report (a
#   subtask's close note in an epic, `epic-orchestration`, `subtask-merge.md`). Why: two wait loops of an
#   implementer outlived it and hid from a search by the session's shell list and from a plain `pgrep -f`
#   pattern, which can match its own command line.
#
# Exit: 0 ok (check-path: allowed), 1 refused (reason on stderr; check-path: not allowed),
#   2 usage error. Bash 3.2 compatible.
set -u

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
NAME_RE='^[a-z0-9][a-z0-9-]{0,40}$'
HEAVY_INFO="${TM_LOCK_DIR:-$HOME/agent-workspace/queue/locks}/heavy-run.info" # scripts/heavy-run.sh: holder pid, first field
READER="$(dirname "$SELF")/../lib/project-config.sh"
MAIN=""
WORKER=worker
SECRETS=""  # from the settings, one line per secrets file: <path> <option> <file name> <name in a message> (secret-files.awk)
DAEMONS=""  # from the settings, one line per shared daemon: <exact|prefix> <main class, or its prefix>
LEFTOVERS="" # from the settings, one folder name per line (worktree_leftover_dirs)
KEPT=""     # from the settings, the kept_processes joined with '|' into one extended regex; empty: none is kept
SETTINGS_PROBLEM=""

usage() {
    local options=""
    MAIN="${MAIN:-$(main_root)}"
    if [ -n "$MAIN" ] && read_settings; then options="$(printf '%s\n' "$SECRETS" | awk -F '\t' 'NF && !seen[$2]++ { printf " [%s]", $2 }')"; fi
    echo "usage: scripts/subagent/worktree.sh create <name> --from <local branch> --allow <path>...$options
       scripts/subagent/worktree.sh take <name> | remove <name> [--force] | list
       scripts/subagent/worktree.sh check-path <worktree dir> <path> | --self-test" >&2
    exit 2
}
refuse() { echo "worktree: refused: $*" >&2; exit 1; }

# read_settings: WORKER, SECRETS, DAEMONS, LEFTOVERS and KEPT of the main clone's settings, or 1 with SETTINGS_PROBLEM, which
# names the file.
read_settings() {
    local platforms files kept line
    # shellcheck source=/dev/null
    if { [ -f "$READER" ] && . "$READER" && project_config_load "$MAIN" && WORKER="$(project_config_get worker_agent)" \
        && platforms="$(project_config_list platforms)" \
        && files="$(project_config_list secret_files)" && DAEMONS="$(project_config_list shared_daemons)" \
        && LEFTOVERS="$(project_config_list worktree_leftover_dirs)" && kept="$(project_config_list kept_processes)" \
        && SECRETS="$(printf '%s\n--\n%s\n' "$platforms" "$files" | awk -f "$(dirname "$SELF")/secret-files.awk")"; } 2>/dev/null; then
        KEPT=""
        while IFS= read -r line; do
            [ -z "$line" ] || KEPT="$KEPT${KEPT:+|}$line"
        done <<< "$kept"
        return 0
    fi
    SETTINGS_PROBLEM="${PROJECT_CONFIG_REASON:-$READER or secret-files.awk cannot be used}"
    SETTINGS_PROBLEM="the project's settings (config/workflow/project.json) cannot be used: ${SETTINGS_PROBLEM#config/workflow/project.json: }"
    return 1
}

need_settings() { read_settings || refuse "$SETTINGS_PROBLEM; nothing was changed"; }

main_root() { # the main clone's top directory, from the current directory (a worktree resolves to the main clone)
    local common
    common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
    (cd "$common/.." && pwd -P)
}

wt_root_dir() { # the worktree folder, canonical (git lists canonical paths), created when missing
    local d="${TM_WORKTREE_DIR:-$MAIN/.claude/worktrees}"
    mkdir -p "$d" 2>/dev/null && (cd "$d" && pwd -P) || echo "$d"
}

record_dir() { # record_dir <worktree dir>: the worktree's own tm-subagent directory
    git -C "$1" rev-parse --path-format=absolute --git-path tm-subagent 2>/dev/null
}

# normalize_allow <path>: prints the stored form or returns 1.
normalize_allow() {
    local p="$1" part rest
    while [ "${p#./}" != "$p" ]; do p="${p#./}"; done
    p="${p%/}"
    [ -n "$p" ] || return 1
    case "$p" in /* | *'*'* | *'?'* | *'['* | *'\'*) return 1 ;; esac
    case "$p" in *[[:cntrl:]]*) return 1 ;; esac
    rest="$p"
    while [ -n "$rest" ]; do
        part="${rest%%/*}"
        case "$part" in '' | . | .. | .git) return 1 ;; esac
        if [ "$part" = "$rest" ]; then rest=""; else rest="${rest#*/}"; fi
    done
    printf '%s' "$p"
}

# path_allowed <record dir> <repo-relative path>: 0 when an allowed entry is the path or a directory above it.
path_allowed() {
    local rec="$1" p="$2" e
    [ -f "$rec/allowed" ] || return 1
    case "$p" in '' | /* | .. | ../* | */.. | */../* | .git | .git/* | */.git | */.git/*) return 1 ;; esac
    while IFS= read -r e || [ -n "$e" ]; do
        [ -n "$e" ] || continue
        if [ "${e%/}" != "$e" ]; then
            case "$p" in "$e"*) return 0 ;; esac
        else
            [ "$p" = "$e" ] && return 0
        fi
    done < "$rec/allowed"
    return 1
}

find_wt() { # find_wt <name>: sets WT, REC, FROM, BASE, BRANCH or refuses
    local name="$1"
    [[ "$name" =~ $NAME_RE ]] || refuse "'$name' is not a worktree name (lowercase letters, digits, '-')"
    WT="$(wt_root_dir)/$name"
    [ -d "$WT" ] || refuse "no worktree '$name' at $WT"
    git worktree list --porcelain | grep -qxF "worktree $WT" || refuse "$WT is not a registered worktree of this clone"
    REC="$(record_dir "$WT")" || refuse "cannot read the git directory of $WT"
    [ -f "$REC/allowed" ] && [ -f "$REC/from" ] && [ -f "$REC/base" ] && [ -f "$REC/branch" ] \
        || refuse "$WT has no complete tm-subagent record (not created by this script?)"
    FROM="$(cat "$REC/from")"; BASE="$(cat "$REC/base")"; BRANCH="$(cat "$REC/branch")"
}

require_main_clone() {
    MAIN="$(main_root)" || refuse "not inside a git work tree"
    [ "$(git rev-parse --path-format=absolute --git-dir)" = "$(git rev-parse --path-format=absolute --git-common-dir)" ] \
        || refuse "run this from the main clone, not from a linked worktree"
}

cmd_create() {
    local name="${1:-}" from="" options="" links="" n allowed="" branch dir sha e rec option path label leftover
    [ -n "$name" ] || usage
    shift
    while [ $# -gt 0 ]; do
        case "$1" in
            --from) [ $# -ge 2 ] || usage; from="$2"; shift 2 ;;
            --allow)
                [ $# -ge 2 ] || usage
                n="$(normalize_allow "$2")" || refuse "--allow '$2' is not a repo-relative path (no '..', no absolute path, no glob, nothing under .git)"
                case "$2" in */) n="$n/" ;; esac
                allowed="$allowed$n"$'\n'; shift 2 ;;
            --?*) options="$options$1"$'\n'; shift ;; # a secrets file's option: checked below, once the settings are read
            *) usage ;;
        esac
    done
    [ -n "$from" ] && [ -n "$allowed" ] || usage
    [[ "$name" =~ $NAME_RE ]] || refuse "'$name' is not a worktree name (lowercase letters, digits, '-')"
    require_main_clone
    need_settings
    while IFS= read -r option; do
        [ -n "$option" ] || continue
        printf '%s\n' "$SECRETS" | cut -f2 | grep -qxF -- "$option" || usage
    done <<< "$options"
    # The secrets files asked for, in the order of the settings.
    while IFS=$'\t' read -r path option e label; do
        [ -n "$path" ] || continue
        case $'\n'"$options" in *$'\n'"$option"$'\n'*) links="$links$path"$'\t'"$option"$'\t'"$label"$'\n' ;; esac
    done <<< "$SECRETS"
    git show-ref --verify --quiet "refs/heads/$from" || refuse "--from '$from' is not a local branch"
    branch="chore/wt-$name"
    dir="$(wt_root_dir)/$name"
    git show-ref --verify --quiet "refs/heads/$branch" && refuse "the branch $branch already exists"
    # A removed worktree's path can come back holding only an empty directory of the settings' worktree_leftover_dirs (in
    # this project `.gradle`: seen after `remove` in 2026-11 and 2026-12, written later by something outside this script,
    # not by the worktree's own processes). It holds nothing, so it is cleared; `rmdir` removes only empty directories, so
    # anything else still refuses.
    if [ -d "$dir" ]; then
        leftover="$(ls -A "$dir")"
        case "$leftover" in '' | *$'\n'*) leftover="" ;; esac
        if [ -n "$leftover" ] && printf '%s\n' "$LEFTOVERS" | grep -qxF -- "$leftover" && [ -z "$(ls -A "$dir/$leftover" 2>/dev/null)" ]; then
            rmdir "$dir/$leftover" "$dir" 2>/dev/null && echo "cleared a leftover empty $leftover at $dir"
        fi
    fi
    [ ! -e "$dir" ] || refuse "$dir already exists"
    while IFS=$'\t' read -r path option label; do
        [ -z "$path" ] || [ -f "$MAIN/$path" ] || refuse "$option: $label is missing in the clone (the README says how to make it); not created, not read"
    done <<< "$links"
    sha="$(git rev-parse "refs/heads/$from")"
    mkdir -p "$(dirname "$dir")" || refuse "cannot create $(dirname "$dir")"
    git worktree add -q -b "$branch" "$dir" "$sha" || refuse "git worktree add failed"
    rec="$(record_dir "$dir")" || refuse "cannot read the new worktree's git directory"
    mkdir -p "$rec"
    # A directory is stored with a trailing slash (a prefix): one given as `dir/`, or one that exists in the
    # start commit.
    : > "$rec/allowed"
    printf '%s' "$allowed" | while IFS= read -r e; do
        [ -n "$e" ] || continue
        case "$e" in */) printf '%s\n' "$e" >> "$rec/allowed"; continue ;; esac
        if [ -d "$dir/$e" ]; then printf '%s/\n' "$e" >> "$rec/allowed"; else printf '%s\n' "$e" >> "$rec/allowed"; fi
    done
    printf '%s\n' "$from" > "$rec/from"
    printf '%s\n' "$sha" > "$rec/base"
    printf '%s\n' "$branch" > "$rec/branch"
    while IFS=$'\t' read -r path option label; do
        [ -n "$path" ] || continue
        mkdir -p "$(dirname "$dir/$path")" && ln -s "$MAIN/$path" "$dir/$path" || refuse "cannot link $label"
    done <<< "$links"
    echo "created worktree $dir"
    echo "branch: $branch (local only, from $from at $sha)"
    echo "allowed paths:"
    sed 's/^/  /' "$rec/allowed"
    while IFS=$'\t' read -r path option label; do
        [ -z "$path" ] || echo "${label#the }: linked, not read"
    done <<< "$links"
    echo "task file for the $WORKER: $(wt_root_dir)/$name.task.md (write it before starting the $WORKER)"
    echo "The $WORKER works in $dir; the orchestrator brings its commits back with: scripts/subagent/worktree.sh take $name"
}

# ---- The processes of a worktree (take and remove end them; header, "Processes") ----

# worktree_pids <dir>: every pid whose current directory is <dir> or below it, or whose command line
# names <dir> as a path (followed by '/', a space, a quote or the end: `<dir>-2` is another worktree).
# The path is handed to awk through the environment, so no matcher's own command line holds it.
worktree_pids() {
    local dir="$1" p c
    {
        if [ -L /proc/self/cwd ]; then
            for p in /proc/[0-9]*; do
                c="$(readlink "$p/cwd" 2>/dev/null)" || continue
                case "$c" in "$dir" | "$dir"/*) echo "${p#/proc/}" ;; esac
            done
        else
            lsof -n -P -w -d cwd -Fpn 2>/dev/null | TM_WT_DIR="$dir" awk '
                BEGIN { d = ENVIRON["TM_WT_DIR"] }
                /^p/ { pid = substr($0, 2) }
                /^n/ { c = substr($0, 2); if (c == d || index(c, d "/") == 1) print pid }'
        fi
        ps -A -ww -o pid= -o command= 2>/dev/null | TM_WT_DIR="$dir" awk '
            BEGIN { d = ENVIRON["TM_WT_DIR"]; n = length(d) }
            { line = $0; sub(/^ *[0-9]+ /, "", line)
              while ((i = index(line, d)) > 0) {
                  nx = substr(line, i + n, 1)
                  if (nx == "" || nx !~ /[A-Za-z0-9._-]/) { print $1; next }
                  line = substr(line, i + n)
              } }'
    } | sort -un
}

# daemon_pids: the shared build daemons, one pid per line: a `java` process with a word that is the main class of a
# `shared_daemons` entry of the settings (`exact`) or starts with it (`prefix`), compared as literal text.
# Other builds reuse them, and their current directory is that of the build that started them. The match is
# on the program and a whole word, so the client of a build tool with another main class
# and a shell loop that only names a daemon (`pgrep -f <daemon>`) are not daemons.
daemon_pids() {
    ps -A -ww -o pid= -o command= 2>/dev/null | TM_DAEMONS="$DAEMONS" awk '
        BEGIN { count = split(ENVIRON["TM_DAEMONS"], row, "\n")
                for (k = 1; k <= count; k++) { split(row[k], field, "\t"); match_kind[k] = field[1]; class[k] = field[2] } }
        { line = $0; sub(/^ *[0-9]+ +/, "", line); n = split(line, w, " "); b = w[1]; sub(/.*\//, "", b)
          if (b != "java") next
          for (i = 2; i <= n; i++)
              for (k = 1; k <= count; k++)
                  if (class[k] != "" && (w[i] == class[k] || (match_kind[k] == "prefix" && index(w[i], class[k]) == 1))) { print $1; next } }'
}

# related_pids <ps pid/ppid table> <self pid> <holder pid or empty> <daemon pids>: the pids never to be
# ended, one per line with a tag: `self` (this script, its ancestors and its own children: the shell that
# started it, a pipe stage of it), `holder` (the heavy-run lock holder and every process below it) and
# `daemon` (a shared build daemon and every process below it, its workers).
related_pids() {
    printf '%s\n' "$1" | awk -v self="$2" -v holder="$3" -v daemons="$4" '
        { pp[$1] = $2 }
        END {
            # Descendants first, of this script, the holder and the daemons only. An ancestor (the session
            # that started this script) is never a root: its other children are exactly the leaked loops.
            tag[self] = "self"
            if (holder != "" && (holder in pp)) tag[holder] = "holder"
            nd = split(daemons, d, " ")
            for (i = 1; i <= nd; i++) if ((d[i] in pp) && !(d[i] in tag)) tag[d[i]] = "daemon"
            changed = 1
            for (k = 0; changed && k < 1000; k++) { changed = 0
                for (c in pp) if (!(c in tag) && (pp[c] in tag)) { tag[c] = tag[pp[c]]; changed = 1 } }
            p = self
            for (k = 0; k < 1000 && (p in pp) && pp[p] > 1; k++) { p = pp[p]; if (!(p in tag)) tag[p] = "self" }
            for (c in tag) print c, tag[c]
        }'
}

redact_cmd() { # the same rule as scripts/heavy-run.sh `redact`: a word with '=', '://' or '@' becomes <value>
    printf '%s' "$1" | awk '{ for (i = 1; i <= NF; i++) if ($i ~ /=|:\/\/|@/) $i = "<value>"; print }' | cut -c1-200
}

# end_worktree_processes <dir>: ends (TERM, then KILL after 5 s) every process of the worktree except the
# ones related_pids names (a shared build daemon among them) and those the settings keep (KEPT), and prints one
# line per process it ended or kept.
end_worktree_processes() {
    local dir="$1" table holder="" rel pids p cmd lst list="" round alive deadline sig
    table="$(ps -A -o pid= -o ppid= 2>/dev/null)"
    if [ -f "$HEAVY_INFO" ]; then
        holder="$(head -n 1 "$HEAVY_INFO" | cut -f1)"
        case "$holder" in '' | *[!0-9]*) holder="" ;; esac
    fi
    rel="$(related_pids "$table" "$$" "$holder" "$(daemon_pids | tr '\n' ' ')")"
    for round in 1 2 3; do
        pids="$(worktree_pids "$dir")"
        alive=""
        for p in $pids; do
            case "$(printf '%s\n' "$rel" | awk -v p="$p" '$1 == p { print $2 }')" in
                self) continue ;;
                holder) cmd="$(ps -ww -o command= -p "$p" 2>/dev/null)"
                    [ "$round" = 1 ] && echo "processes: kept pid $p (the heavy-run lock holder or below it): $(redact_cmd "$cmd")"
                    continue ;;
                daemon) cmd="$(ps -ww -o command= -p "$p" 2>/dev/null)"
                    [ "$round" = 1 ] && echo "processes: kept pid $p (a shared build daemon): $(redact_cmd "$cmd")"
                    continue ;;
            esac
            cmd="$(ps -ww -o command= -p "$p" 2>/dev/null)" || continue
            [ -n "$cmd" ] || continue
            if [ -n "$KEPT" ] && printf '%s\n' "$cmd" | grep -Eq -- "$KEPT"; then
                [ "$round" = 1 ] && echo "processes: kept pid $p (a process the settings keep): $(redact_cmd "$cmd")"
                continue
            fi
            lst="$(ps -o lstart= -p "$p" 2>/dev/null | sed 's/^ *//')"
            kill -TERM "$p" 2>/dev/null || continue
            echo "processes: ended pid $p started $lst: $(redact_cmd "$cmd")"
            list="$list $p"; alive="$alive $p|$lst"
        done
        [ -n "$alive" ] || break
        # A bounded wait for the TERM to take effect, then KILL for a process that is still the same one.
        deadline=$((SECONDS + 5))
        while [ "$SECONDS" -lt "$deadline" ]; do
            sig=0
            for p in $alive; do kill -0 "${p%%|*}" 2>/dev/null && sig=1; done
            [ "$sig" = 1 ] || break
            sleep 0.2
        done
        for p in $alive; do
            if kill -0 "${p%%|*}" 2>/dev/null && [ "$(ps -o lstart= -p "${p%%|*}" 2>/dev/null | sed 's/^ *//')" = "${p#*|}" ]; then
                kill -KILL "${p%%|*}" 2>/dev/null && echo "processes: pid ${p%%|*} did not end on TERM within 5 s: KILL sent"
            fi
        done
    done
    [ -n "$list" ] || echo "processes: none of $dir to end"
}

cmd_take() {
    local name="${1:-}" head0 cur tip commits c parents f files n=0 picked
    [ -n "$name" ] && [ $# -eq 1 ] || usage
    require_main_clone
    need_settings
    find_wt "$name"
    [ -z "$(git -C "$WT" status --porcelain)" ] || refuse "the worktree has uncommitted changes; the $WORKER commits first: $(git -C "$WT" status --porcelain | head -3 | tr '\n' ';')"
    [ "$(git -C "$WT" symbolic-ref --short -q HEAD)" = "$BRANCH" ] || refuse "the worktree is not on its branch $BRANCH"
    cur="$(git symbolic-ref --short -q HEAD)" || cur=""
    [ "$cur" = "$FROM" ] || refuse "check out $FROM in the main clone first (it is on '${cur:-a detached HEAD}')"
    [ -z "$(git status --porcelain)" ] || refuse "the main clone's tree is not clean"
    for f in CHERRY_PICK_HEAD MERGE_HEAD REBASE_HEAD; do
        [ ! -e "$(git rev-parse --path-format=absolute --git-path "$f")" ] || refuse "a $f is in progress in the main clone"
    done
    tip="$(git rev-parse "refs/heads/$BRANCH")"
    git merge-base --is-ancestor "$BASE" "$tip" || refuse "the base $BASE is not an ancestor of $BRANCH (history was rewritten)"
    commits="$(git rev-list --reverse "$BASE..$tip")"
    if [ -z "$commits" ]; then echo "nothing to take: $BRANCH has no commit after $BASE"; end_worktree_processes "$WT"; return 0; fi
    for c in $commits; do
        parents="$(git rev-list --parents -n 1 "$c" | wc -w | tr -d ' ')"
        [ "$parents" -le 2 ] || refuse "commit $c is a merge commit"
        files="$(git diff-tree -r --no-commit-id --name-only --no-renames --root "$c")"
        while IFS= read -r f; do
            [ -n "$f" ] || continue
            path_allowed "$REC" "$f" || refuse "commit $c changes '$f', outside the allowed paths"
        done <<< "$files"
        # Renames and deletes name their old path in the same list (--no-renames), so both are checked.
        n=$((n + 1))
    done
    head0="$(git rev-parse HEAD)"
    picked=0
    for c in $commits; do
        if ! git cherry-pick "$c" >/dev/null 2>"${TMPDIR:-/tmp}/wt-pick.$$"; then
            echo "worktree: the pick of $c failed: $(head -2 "${TMPDIR:-/tmp}/wt-pick.$$" | tr '\n' ' ')" >&2
            rm -f "${TMPDIR:-/tmp}/wt-pick.$$"
            git cherry-pick --abort >/dev/null 2>&1
            git reset -q --hard "$head0"
            refuse "the take of $name was undone ($picked of $n commits had applied); $FROM is at $head0 again. Remove the worktree (--force) and create it again from the new tip of $FROM, or take sooner."
        fi
        picked=$((picked + 1))
    done
    rm -f "${TMPDIR:-/tmp}/wt-pick.$$"
    printf '%s\n' "$tip" > "$REC/base"
    echo "took $n commit(s) of $BRANCH into $FROM, one at a time: $head0..$(git rev-parse HEAD)"
    end_worktree_processes "$WT"
}

cmd_remove() {
    local name="${1:-}" force=0 tip path
    [ -n "$name" ] || usage
    shift
    while [ $# -gt 0 ]; do
        case "$1" in --force) force=1; shift ;; *) usage ;; esac
    done
    require_main_clone
    need_settings
    find_wt "$name"
    tip="$(git rev-parse "refs/heads/$BRANCH" 2>/dev/null)" || tip=""
    if [ "$force" = 0 ]; then
        [ -z "$(git -C "$WT" status --porcelain)" ] || refuse "the worktree has uncommitted changes (--force discards them)"
        [ "$tip" = "$BASE" ] || refuse "$BRANCH has commits that were not taken (take them, or --force discards them)"
    fi
    end_worktree_processes "$WT"
    # The links are ours: remove them first so a worktree removal never follows them.
    while IFS=$'\t' read -r path _; do
        [ -z "$path" ] || [ ! -L "$WT/$path" ] || rm -f -- "$WT/$path"
    done <<< "$SECRETS"
    if [ "$force" = 1 ]; then
        git worktree remove --force "$WT" || refuse "git worktree remove failed"
    else
        git worktree remove "$WT" || refuse "git worktree remove failed (untracked files? --force)"
    fi
    git worktree prune
    rm -f -- "$(wt_root_dir)/$name.task.md"
    if git branch -D "$BRANCH" >/dev/null 2>&1; then
        echo "removed worktree $WT and branch $BRANCH"
    else
        echo "removed worktree $WT, but the branch $BRANCH could not be deleted (delete it with git branch -D $BRANCH)" >&2
        return 1
    fi
}

cmd_list() {
    local line path name rec base tip n
    require_main_clone
    echo "worktree list: $(wt_root_dir)"
    git worktree list --porcelain | sed -n 's/^worktree //p' | while IFS= read -r path; do
        case "$path" in "$(wt_root_dir)"/*) ;; *) continue ;; esac
        name="$(basename "$path")"
        rec="$(record_dir "$path")" || continue
        [ -f "$rec/base" ] || { echo "$name  (no record)"; continue; }
        base="$(cat "$rec/base")"; tip="$(git -C "$path" rev-parse HEAD)"
        n="$(git rev-list --count "$base..$tip")"
        echo "$name  branch $(cat "$rec/branch")  from $(cat "$rec/from")  untaken commits: $n  uncommitted: $(git -C "$path" status --porcelain | wc -l | tr -d ' ')"
    done
}

cmd_check_path() { # check-path <worktree dir> <path>
    local dir="${1:-}" p="${2:-}" rec
    [ $# -eq 2 ] || usage
    rec="$(record_dir "$dir")" || exit 1
    [ -f "$rec/allowed" ] || exit 1
    path_allowed "$rec" "$p"
}

self_test() {
    local tmp fails=0 repo out rc main_tip
    tmp="$(cd "$(mktemp -d)" && pwd -P)"
    TMP_ROOT="$tmp"
    trap 'rm -rf -- "$TMP_ROOT"' EXIT
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null TM_WORKTREE_DIR="$tmp/wts"
    check() { # check <description> <expected substring> <expected exit> <command...>
        local d="$1" want="$2" wantrc="$3"
        shift 3
        out="$("$@" 2>&1)" && rc=0 || rc=$?
        if [ "$rc" = "$wantrc" ] && { [ -z "$want" ] || printf '%s' "$out" | grep -qF -- "$want"; }; then echo "ok   $d"; else
            echo "FAIL $d: expected exit $wantrc and '$want', got exit $rc:" >&2
            printf '%s\n' "$out" | sed 's/^/       /' >&2; fails=$((fails + 1)); fi
    }
    repo="$tmp/repo"
    git init -q -b main "$repo"
    git -C "$repo" config user.email t@example.com
    git -C "$repo" config user.name t
    mkdir -p "$repo/src" "$repo/docs" "$repo/app" "$repo/config/workflow"
    echo one > "$repo/src/a.txt"; echo two > "$repo/docs/b.txt"; echo three > "$repo/c.txt"
    printf 'app/secret.conf\nkeys.local\n' > "$repo/.gitignore"
    # The settings of another project (secrets app/secret.conf and keys.local, two daemons), so that a name left in the code
    # is found.
    local settings_file="$repo/config/workflow/project.json"
    settings() { # settings <sed edit>
        sed "$1" "$(dirname "$SELF")/../check-workflow-config-fixtures/project/project.json" > "$settings_file"
    }
    settings 's#"--web"}\]#"--web"}, {"path": "keys.local", "worktree_flag": "--desk"}]#'
    git -C "$repo" add -A && git -C "$repo" commit -q -m base
    git -C "$repo" switch -q -c chore/task
    w() { (cd "$repo" && bash "$SELF" "$@"); }
    local wt="$tmp/wts/impl"
    # In the worktree, commit as the implementer would.
    commit_in() { # commit_in <file> <content>
        mkdir -p "$(dirname "$wt/$1")"; printf '%s\n' "$2" > "$wt/$1"
        git -C "$wt" add -A && git -C "$wt" commit -q -m "change $1"
    }

    check "create refuses a bad name" "is not a worktree name" 1 w create Bad_Name --from chore/task --allow src
    check "create refuses a missing --from branch" "is not a local branch" 1 w create impl --from nope --allow src
    check "create refuses '..' in an allowed path" "is not a repo-relative path" 1 w create impl --from chore/task --allow ../x
    check "create refuses an absolute allowed path" "is not a repo-relative path" 1 w create impl --from chore/task --allow /etc
    check "create refuses a glob" "is not a repo-relative path" 1 w create impl --from chore/task --allow 'src/*'
    check "create refuses .git" "is not a repo-relative path" 1 w create impl --from chore/task --allow .git/hooks
    check "create needs an allowed path" "usage:" 2 w create impl --from chore/task
    check "the usage lists the options of the settings" "--allow <path>... [--web] [--desk]" 2 w create impl --from chore/task
    check "create refuses --web without its file" "--web: the Web secrets config is missing" 1 w create impl --from chore/task --allow src --web
    check "create refuses --desk without its file" "--desk: keys.local is missing" 1 w create impl --from chore/task --allow src --desk
    check "create refuses an option the settings do not have" "usage:" 2 w create impl --from chore/task --allow src --ios
    check "an option is literal text" "usage:" 2 w create impl --from chore/task --allow src --w.b
    check "nothing was made by the refusals" "none" 0 bash -c "[ ! -e '$wt' ] && echo none"
    : > "$repo/app/secret.conf"; : > "$repo/keys.local"
    check "create makes the worktree" "created worktree $wt" 0 w create impl --from chore/task --allow src --allow docs/new.txt --desk --web
    local create_out="$out"
    check "create says what it linked, in the order of the settings" "Web secrets config: linked, not read|keys.local: linked, not read" 0 bash -c 'printf "%s" "$1" | tr "\n" "|"' _ "$create_out"
    check "create names the settings' worker" "The demo-worker works in $wt;" 0 printf '%s' "$create_out"
    out="$create_out"
    check "create named the task file next to the worktree" "$tmp/wts/impl.task.md" 0 printf '%s' "$out"
    check "the allowed paths are stored, a directory with a slash" "src/" 0 cat "$repo/.git/worktrees/impl/tm-subagent/allowed"
    check "a file entry is stored as given" "docs/new.txt" 0 cat "$repo/.git/worktrees/impl/tm-subagent/allowed"
    check "each secrets link is a symbolic link to the clone's file" "link" 0 bash -c "[ \"\$(readlink '$wt/app/secret.conf')\" = '$repo/app/secret.conf' ] && [ \"\$(readlink '$wt/keys.local')\" = '$repo/keys.local' ] && echo link"
    check "create with one option links only that file" "created worktree" 0 w create onelink --from chore/task --allow src --desk
    check "the other file is not linked" "one" 0 bash -c "[ -L '$tmp/wts/onelink/keys.local' ] && [ ! -e '$tmp/wts/onelink/app/secret.conf' ] && echo one"
    # Settings that cannot be read: create, take and remove refuse and change nothing.
    local mode
    for mode in missing empty malformed; do
        case "$mode" in missing) rm -f "$settings_file" ;; empty) : > "$settings_file" ;; malformed) echo '{' > "$settings_file" ;; esac
        check "settings $mode: create refuses and names the file" "(config/workflow/project.json) cannot be used" 1 w create later --from chore/task --allow src
        check "settings $mode: take refuses and names the file" "(config/workflow/project.json) cannot be used" 1 w take onelink
        check "settings $mode: remove refuses and names the file" "(config/workflow/project.json) cannot be used" 1 w remove onelink --force
        check "settings $mode: nothing changed" "same" 0 bash -c "[ -L '$tmp/wts/onelink/keys.local' ] && [ ! -e '$tmp/wts/later' ] && echo same"
        check "settings $mode: check-path needs none" "" 0 w check-path "$wt" src/deep/x.kt
    done
    git -C "$repo" checkout -q -- config/workflow/project.json
    check "remove removes a worktree with one link" "removed worktree" 0 w remove onelink
    # A project without secrets files.
    settings 's#"secret_files": \[.*\]#"secret_files": []#'
    check "no secrets files: the usage has no such option" "--allow <path>...|" 0 bash -c "cd '$repo' && bash '$SELF' create bare --from chore/task 2>&1 | tr '\n' '|'"
    check "no secrets files: an option is a usage error" "usage:" 2 w create bare --from chore/task --allow src --web
    check "no secrets files: create works" "created worktree" 0 w create bare --from chore/task --allow src
    check "no secrets files: remove works" "removed worktree" 0 w remove bare
    git -C "$repo" checkout -q -- config/workflow/project.json
    echo task > "$tmp/wts/impl.task.md"
    check "the branch is chore/wt-impl" "chore/wt-impl" 0 git -C "$wt" symbolic-ref --short HEAD
    check "create refuses a second worktree of the same name" "already exists" 1 w create impl --from chore/task --allow src
    mkdir -p "$tmp/wts/leftover/.gradle"
    check "create clears a leftover path that holds only an empty .gradle" "cleared a leftover empty .gradle" 0 w create leftover --from chore/task --allow src
    w remove leftover --force >/dev/null 2>&1
    mkdir -p "$tmp/wts/leftover2/.gradle" && : > "$tmp/wts/leftover2/.gradle/x"
    check "create refuses a leftover whose .gradle holds a file" "already exists" 1 w create leftover2 --from chore/task --allow src
    mkdir -p "$tmp/wts/leftover3/.gradle" "$tmp/wts/leftover3/other"
    check "create refuses a leftover that holds more than .gradle" "already exists" 1 w create leftover3 --from chore/task --allow src
    # The folders are those of the settings: the demo project's .cache too, which this project's settings do not name.
    mkdir -p "$tmp/wts/leftover4/.cache"
    check "create clears a leftover that holds only an empty folder of the settings, another one than .gradle" "cleared a leftover empty .cache" 0 w create leftover4 --from chore/task --allow src
    w remove leftover4 --force >/dev/null 2>&1
    check "check-path: a file under an allowed directory" "" 0 w check-path "$wt" src/deep/x.kt
    check "check-path: the allowed file" "" 0 w check-path "$wt" docs/new.txt
    check "check-path: another file of that directory is not allowed" "" 1 w check-path "$wt" docs/b.txt
    check "check-path: a sibling with the same prefix is not allowed" "" 1 w check-path "$wt" src2/x
    check "check-path: .git is never allowed" "" 1 w check-path "$wt" src/.git/config
    check "check-path: a '..' path is not allowed" "" 1 w check-path "$wt" src/../c.txt
    check "check-path: a directory that is not a worktree" "" 1 w check-path "$tmp" src/a.txt
    check "list names the worktree" "impl  branch chore/wt-impl" 0 w list
    check "create keeps a new directory given with a slash" "created worktree" 0 w create newdir --from chore/task --allow lib/new/ --allow lib/one.kt
    check "the new directory is stored with its slash" "lib/new/" 0 cat "$repo/.git/worktrees/newdir/tm-subagent/allowed"
    check "check-path: a file under the new directory" "" 0 w check-path "$tmp/wts/newdir" lib/new/deep/a.kt
    check "check-path: a sibling of the new directory is not allowed" "" 1 w check-path "$tmp/wts/newdir" lib/new-x/a.kt
    check "check-path: a path without a slash that does not exist stays one file" "" 1 w check-path "$tmp/wts/newdir" lib/one.kt/a.kt
    w remove newdir --force >/dev/null 2>&1

    check "take with nothing to take" "nothing to take" 0 w take impl
    commit_in src/a.txt "one changed"
    commit_in src/new.txt "new"
    check "take brings both commits, one at a time" "took 2 commit(s)" 0 w take impl
    check "the task branch has the change" "one changed" 0 cat "$repo/src/a.txt"
    check "a second take has nothing new" "nothing to take" 0 w take impl
    main_tip="$(git -C "$repo" rev-parse HEAD)"

    commit_in c.txt "outside"
    check "take refuses a commit outside the allowed paths" "outside the allowed paths" 1 w take impl
    check "a refused take changes nothing" "$main_tip" 0 git -C "$repo" rev-parse HEAD
    git -C "$wt" reset -q --hard HEAD~1
    echo dirty >> "$wt/src/a.txt"
    check "take refuses uncommitted changes" "uncommitted changes" 1 w take impl
    git -C "$wt" checkout -q -- src/a.txt

    # A conflict undoes the whole take.
    commit_in src/a.txt "conflicting"
    commit_in src/second.txt "second"
    echo "main side" > "$repo/src/a.txt"; git -C "$repo" commit -q -am "main moved"
    main_tip="$(git -C "$repo" rev-parse HEAD)"
    check "a conflicting pick is refused and undone" "was undone" 1 w take impl
    check "the task branch is where it was" "$main_tip" 0 git -C "$repo" rev-parse HEAD
    check "the main tree is clean after the undo" "" 0 test -z "$(git -C "$repo" status --porcelain)"
    check "remove refuses commits that were not taken" "were not taken" 1 w remove impl
    check "take must run on the --from branch" "check out chore/task" 1 bash -c "cd '$repo' && git switch -q main && bash '$SELF' take impl"
    git -C "$repo" switch -q chore/task

    # A merge commit is refused.
    git -C "$wt" reset -q --hard "$(cat "$repo/.git/worktrees/impl/tm-subagent/base")"
    git -C "$wt" switch -q -c side && commit_in src/side.txt side && git -C "$wt" switch -q chore/wt-impl
    commit_in src/main-side.txt ms
    git -C "$wt" merge -q --no-ff side -m merge >/dev/null 2>&1
    check "take refuses a merge commit" "is a merge commit" 1 w take impl
    git -C "$wt" reset -q --hard "$(cat "$repo/.git/worktrees/impl/tm-subagent/base")"

    check "remove removes the worktree and its branch" "removed worktree $wt" 0 w remove impl
    check "remove deleted the task file" "gone" 0 bash -c "[ ! -e '$tmp/wts/impl.task.md' ] && echo gone"
    check "the directory is gone" "gone" 0 bash -c "[ ! -e '$wt' ] && echo gone"
    check "the branch is gone" "" 1 git -C "$repo" show-ref --verify --quiet refs/heads/chore/wt-impl
    check "the clone's secrets config is untouched" "ok" 0 bash -c "[ -f '$repo/app/secret.conf' ] && [ -f '$repo/keys.local' ] && echo ok"
    check "remove of an unknown worktree is refused" "no worktree" 1 w remove impl
    check "take from inside a linked worktree is refused" "main clone" 1 bash -c "cd '$repo' && bash '$SELF' create other --from chore/task --allow src >/dev/null && cd '$tmp/wts/other' && bash '$SELF' take other"
    check "remove --force discards untaken work" "removed worktree" 0 bash -c "cd '$repo' && echo x > '$tmp/wts/other/src/x.txt' && bash '$SELF' remove other --force"

    # Processes: wait loops of the leaked shape, started in a worktree, are ended by take and remove and
    # listed; the same shape in a sibling worktree (`loops-2`), the lock holder, an emulator and a shared
    # build daemon are not, while a leaked client of the build tool is.
    local lw="$tmp/wts/loops" lw2="$tmp/wts/loops-2" pa pb pc ph pe pt pd pf pw pn px pk k take_out remove_out
    export TM_LOCK_DIR="$tmp/locks"; mkdir -p "$TM_LOCK_DIR"; HEAVY_INFO="$TM_LOCK_DIR/heavy-run.info"
    TEST_PIDS=""
    trap 'for k in $TEST_PIDS; do pkill -KILL -P "$k" 2>/dev/null; done; kill -KILL $TEST_PIDS 2>/dev/null; rm -rf -- "$TMP_ROOT"' EXIT
    w create loops --from chore/task --allow src >/dev/null 2>&1
    w create loops-2 --from chore/task --allow src >/dev/null 2>&1
    started() { # started <pid>: waits at most 10 s until the process runs its loop
        local end=$((SECONDS + 10))
        while [ "$SECONDS" -lt "$end" ]; do ps -o pid= -p "$1" >/dev/null 2>&1 && return 0; sleep 0.1; done
        return 1
    }
    # A: the current directory is the worktree, the command line does not name it.
    (cd "$lw" && exec bash -c 'until pgrep -x tm-no-such-process-xyz >/dev/null; do sleep 1; done') & pa=$!
    # B: the command line names the worktree, the current directory is elsewhere.
    (cd "$tmp" && exec bash -c 'while ! pgrep -x tm-no-such-process-xyz >/dev/null; do sleep 1; done # $0' "$lw/src") & pb=$!
    # C: the same shape in the sibling worktree loops-2 (its path starts with the path of loops).
    (cd "$lw2" && exec bash -c 'until pgrep -x tm-no-such-process-xyz >/dev/null; do sleep 1; done') & pc=$!
    # The heavy-run lock holder and an emulator, both in the worktree.
    (cd "$lw" && exec bash -c 'while :; do sleep 1; done # holder') & ph=$!
    (cd "$lw" && exec -a qemu-system-x86_64 sleep 300) & pe=$!
    # adb, which this project's kept_processes keep and the demo project's settings of this test do not.
    (cd "$lw" && exec -a adb sleep 300) & pk=$!
    # The settings' daemon with an `exact` class (a `java` program with that main class; its `sleep` child stands for its
    # workers), one of the `prefix` entry, a leaked build client of a worker, a loop that only names the daemon class, and a
    # program whose words match only if an entry is read as a pattern, or an exact class as a prefix.
    (cd "$lw" && exec -a java bash -c 'sleep 300; :' org.example.build.Daemon 8.11.1) 2>/dev/null & pd=$!
    (cd "$lw" && exec -a java bash -c 'sleep 300; :' org.example.cache.Worker) 2>/dev/null & pf=$!
    (cd "$lw" && exec -a java bash -c 'sleep 300; :' org.example.build.ClientMain test) 2>/dev/null & pw=$!
    (cd "$lw" && exec bash -c 'until pgrep -x tm-no-such-process-xyz >/dev/null; do sleep 1; done # org.example.build.Daemon') & pn=$!
    (cd "$lw" && exec -a java bash -c 'sleep 300; :' org.example.build.DaemonTwo orgXexample.build.Daemon org.example.cacheX x.org.example.cache.W) 2>/dev/null & px=$!
    TEST_PIDS="$pa $pb $pc $ph $pe $pd $pf $pw $pn $px $pk"
    printf '%s\t2026-01-01T00:00:00\t%s\tfake heavy command\n' "$ph" "$lw" > "$HEAVY_INFO"
    for k in $TEST_PIDS; do started "$k" || echo "FAIL the test process $k did not start" >&2; done
    sleep 1
    commit_in_loops() { printf 'x\n' > "$lw/src/l.txt"; git -C "$lw" add -A && git -C "$lw" commit -q -m loops; }
    commit_in_loops
    check "take ends a loop whose current directory is the worktree, and lists it" "ended pid $pa started " 0 w take loops
    take_out="$out"
    check "take lists the loop that names the worktree in its command line" "ended pid $pb started " 0 printf '%s' "$out"
    check "take keeps the heavy-run lock holder, and says so" "kept pid $ph (the heavy-run lock holder" 0 printf '%s' "$out"
    check "take keeps an emulator, and says so" "kept pid $pe (a process the settings keep" 0 printf '%s' "$out"
    check "take ends a process that only another project's settings keep" "ended pid $pk started " 0 printf '%s' "$out"
    check "take does not list the sibling worktree's loop" "" 1 grep -q "pid $pc " <<< "$out"
    check "the loop A is gone" "" 1 kill -0 "$pa"
    check "the loop B is gone" "" 1 kill -0 "$pb"
    check "the sibling worktree's loop still runs" "" 0 kill -0 "$pc"
    check "the lock holder still runs" "" 0 kill -0 "$ph"
    check "the emulator still runs" "" 0 kill -0 "$pe"
    check "take keeps a shared build daemon, and says so" "kept pid $pd (a shared build daemon): java " 0 printf '%s' "$take_out"
    check "take keeps a daemon of a prefix entry" "kept pid $pf (a shared build daemon): java " 0 printf '%s' "$take_out"
    check "take ends a program that only resembles the daemons" "ended pid $px started " 0 printf '%s' "$take_out"
    check "take ends a leaked build client, and lists it" "ended pid $pw started " 0 printf '%s' "$take_out"
    check "take ends a loop that only names the daemon class" "ended pid $pn started " 0 printf '%s' "$take_out"
    check "the daemon still runs after take" "" 0 kill -0 "$pd"
    check "the daemon's child still runs after take" "" 0 pgrep -P "$pd"
    check "the build client is gone" "" 1 kill -0 "$pw"
    # remove: a new loop of the same shape, started after the take.
    (cd "$lw/src" && exec bash -c 'until pgrep -x tm-no-such-process-xyz >/dev/null; do sleep 1; done') & pt=$!
    TEST_PIDS="$TEST_PIDS $pt"
    started "$pt"; sleep 1
    check "remove ends the loop and lists it with its start time and command" "ended pid $pt started " 0 w remove loops --force
    remove_out="$out"
    check "the line names the loop's command" "until pgrep -x tm-no-such-process-xyz" 0 printf '%s' "$out"
    check "remove removed the worktree after ending it" "removed worktree $lw" 0 printf '%s' "$out"
    check "the loop is gone" "" 1 kill -0 "$pt"
    check "remove keeps the daemon, and says so" "kept pid $pd (a shared build daemon)" 0 printf '%s' "$remove_out"
    check "the sibling worktree's loop survives the remove" "" 0 kill -0 "$pc"
    check "the daemon survives the remove" "" 0 kill -0 "$pd"
    rm -f "$HEAVY_INFO"
    check "remove of the sibling ends its loop" "ended pid $pc started " 0 w remove loops-2 --force
    check "a worktree with no process says so" "processes: none of" 0 bash -c "cd '$repo' && bash '$SELF' create quiet --from chore/task --allow src >/dev/null && bash '$SELF' remove quiet"
    { for k in $TEST_PIDS; do pkill -KILL -P "$k"; done; kill -KILL $TEST_PIDS; wait $TEST_PIDS; } 2>/dev/null

    # The redact rule has three copies (heavy-run.sh `redact`, guard.sh `redact_words`, redact_cmd here):
    # each is taken from its file as it is and run on the same words, so a change of one copy fails here.
    local sdir heavy_sub guard_fn rin rh rg rw
    sdir="$(dirname "$SELF")"
    heavy_sub="$(grep -E '^sub redact \{' "$sdir/../heavy-run.sh")"
    guard_fn="$(grep -E '^redact_words\(\) \{' "$sdir/guard.sh")"
    check "heavy-run.sh still has its redact line" "sub redact" 0 printf '%s' "$heavy_sub"
    check "guard.sh still has its redact_words line" "redact_words()" 0 printf '%s' "$guard_fn"
    for rin in 'build :app:test plainword' 'curl https://x.example/a TOKEN=abc user@host.example -p x' 'a=1 b c://d e@ f'; do
        rh="$(perl -e "$heavy_sub"' print redact($ARGV[0]), "\n"' "$rin")"
        rg="$(eval "$guard_fn"; printf '%s' "$rin" | redact_words)"
        rw="$(redact_cmd "$rin")"
        check "the three redact copies agree on: $rin" "" 0 bash -c '[ -n "$3" ] && [ "$1" = "$3" ] && [ "$2" = "$3" ] || { echo "heavy-run=[$3] guard=[$1] worktree=[$2]"; exit 1; }' _ "$rg" "$rw" "$rh"
    done

    if [ "$fails" -eq 0 ]; then echo "worktree.sh self-test: all passed"; else echo "worktree.sh self-test: $fails failed" >&2; fi
    [ "$fails" -eq 0 ]
}

case "${1:-}" in
    --self-test) [ $# -eq 1 ] || usage; self_test; exit $? ;;
    create) shift; cmd_create "$@" ;;
    take) shift; cmd_take "$@" ;;
    remove) shift; cmd_remove "$@" ;;
    list) [ $# -eq 1 ] || usage; cmd_list ;;
    check-path) shift; cmd_check_path "$@" ;;
    *) usage ;;
esac
