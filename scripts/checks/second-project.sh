#!/usr/bin/env bash
# The second project (docs/epics/neutral-workflow.md, "The second project stays on this machine"): does the method run in a
# project of another kind? It makes a small project in a temporary folder, Lantern (one platform, `web`, no build tool,
# other accounts, other agents), with a local bare repository as its `origin`, copies the method's files (the entries of
# config/workflow/neutral-files.txt) into another folder outside that project, and runs them there as Claude Code and the
# orchestrator would, through the hooks' own JSON input: no real Claude session, no network, no real state.
#
#   scripts/checks/second-project.sh               the run, a step of the local gate (group w), never of CI
#   scripts/checks/second-project.sh --self-test   a broken method copy is found (a few seconds)
#
# The project holds only its own files (scripts/checks/second-project-fixtures/project: its config/workflow/, its own
# checks and tests, the skills project-profile and project-review, CODEOWNERS, BOARD.md, a design/ folder and a little
# code; `dot-github` and `dot-claude` there are its .github and .claude). Every method script is started by its path in
# the method's folder, with the project as the current directory, so a method script that looks for a project file next
# to itself, or for a name of this repository, fails here.
#
# The cases, each with its opposite (one `ok` or `FAIL` line each):
#   - the settings are valid (scripts/check-workflow-config.sh --validate), the design folder has the format that the
#     design-folder skill (design-folder, "The folder") states, and a broken design folder is refused: there is no method check
#     of that format, so it is checked here
#   - before the review, a push is blocked by both push hooks, for the review and for the gate
#   - a review record: the reviewer's report captured by the SubagentStop hook from the review tree, for the project's own
#     reviewer only (this repository's reviewer name is not recorded), then the verdict recorded
#   - a green gate: every step of the project ran, GATE_EXIT 0, the pass recorded, the logs in the project's state folder
#   - the push allowed by both hooks after the review and the gate, and pushed to the local bare repository
#   - a red gate: it stops at the planted failure, records nothing, and the push hook blocks the newer commit
#   - two queue entries: the second waits behind the first, a branch outside the queue passes
#   - a worker stopped outside its allowed paths, and its write inside them allowed (the guard, with the worker's name)
#   - an epic subtask refused without its gate pass, and merged locally with it
#   - the fake gh answers from its file and records its calls; no network tool was called; no real state folder, queue,
#     lock or review record changed (their modification times); no output names this repository (its name, accounts or
#     platforms)
#
# Isolation: its own HOME in the temporary folder, git without the user's or the system's settings, every TM_ and WF_
# variable and every variable that names a state file unset; a PATH whose first folder holds the fake gh (answers from a
# file, records its calls, an unknown call is a trace) and curl, wget, ssh, scp, rsync, nc and telnet that fail and leave a
# trace (any trace makes the run red). The temporary folder is deleted at the end, also after a failure or an interrupt.
#
# Last line: SECOND_PROJECT <ok|FAILED> <n> cases <seconds>s
# Exit: 0 every case passed, 1 a case failed, 2 it could not be run. Needs git, jq, python3 and perl. Bash 3.2 compatible.
set -u

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
SELF_DIR="$(dirname "$SELF")"
FIXTURE="$SELF_DIR/second-project-fixtures/project"
READER="$SELF_DIR/../lib/project-config.sh"
LIST="config/workflow/neutral-files.txt"
USAGE="usage: scripts/checks/second-project.sh [--self-test]"
STARTED=$SECONDS
CASES=0
FAILED=0
TMP=""

# --- the frame --------------------------------------------------------------------------------------------------------

finish() { echo "SECOND_PROJECT $1 $CASES cases $((SECONDS - STARTED))s"; exit "$2"; }
cannot() { echo "!! second-project: could not run: $*"; finish FAILED 2; }
cleanup() {
    if [ -n "$TMP" ] && [ -d "$TMP" ]; then chmod -R u+rwx "$TMP" 2>/dev/null; rm -rf "$TMP"; fi
    TMP=""
}
interrupted() { echo "!! second-project: interrupted"; cleanup; trap - EXIT; echo "SECOND_PROJECT FAILED $CASES cases $((SECONDS - STARTED))s"; exit 130; }
trap cleanup EXIT
trap interrupted INT TERM HUP

ok() { CASES=$((CASES + 1)); echo "ok    $1"; }
bad() { # bad <case> [<what was seen>]
    CASES=$((CASES + 1)); FAILED=$((FAILED + 1))
    echo "FAIL  $1"
    [ -z "${2:-}" ] || printf '%s\n' "$2" | head -n 14 | cut -c1-220 | sed 's/^/        /'
}
# check <case> <condition...>: ok when the command succeeds, else FAIL with the output of the last run ($OUT).
check() { local name="$1"; shift; if "$@"; then ok "$name"; else bad "$name" "$(tail -n 14 "$OUT" 2>/dev/null)"; fi; }

# run <name> <command...>: runs it in the project with stdin from /dev/null; output in $TMP/out/<name>.out (the leak check
# reads every one), its exit code in RC, OUT the output file.
run() {
    local name="$1"; shift
    OUT="$TMP/out/$name.out"
    (cd "$P" && "$@") > "$OUT" 2>&1 < /dev/null
    RC=$?
}
# run_in <name> <stdin file> <command...>: the same with a file as stdin (a hook's JSON).
run_in() {
    local name="$1" input="$2"; shift 2
    OUT="$TMP/out/$name.out"
    (cd "$P" && "$@") > "$OUT" 2>&1 < "$input"
    RC=$?
}
has() { grep -qF -- "$1" "$OUT"; }
origin_has() { git -C "$TMP/origin.git" rev-parse -q --verify "refs/heads/$1" >/dev/null; }
pgit() { git -C "$P" "$@"; }

# --- the method's files ------------------------------------------------------------------------------------------------

# method_files <root>: the method files of the list of <root>, one path per line (the forms of the list's comment).
method_files() {
    local root="$1" line all
    all="$(git -C "$root" ls-files --cached --others --exclude-standard)" || return 1
    [ -f "$root/$LIST" ] || { echo "!! no $LIST" >&2; return 1; }
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%"${line##*[![:space:]]}"}"
        case "$line" in '' | '#'* | *' '*) continue ;; esac
        case "$line" in
            */) printf '%s\n' "$all" | grep -F -- "$line" | awk -v p="$line" 'index($0, p) == 1' ;;
            *) printf '%s\n' "$line" ;;
        esac
    done < "$root/$LIST"
}

# copy_method <root> <dest>: the method files of <root> as they are in its working tree, modes kept, dates not: macOS cleans
# the temporary folder daily at 03:35 of files over 3 days old, and a copy with its source's old dates looks like one.
copy_method() {
    local root="$1" dest="$2" path n=0
    while IFS= read -r path; do
        [ -n "$path" ] && [ -f "$root/$path" ] || continue
        mkdir -p "$dest/$(dirname "$path")" && cp "$root/$path" "$dest/$path" || return 1
        n=$((n + 1))
    done < <(method_files "$root" | sort -u)
    [ "$n" -gt 0 ] || { echo "!! no method file was copied" >&2; return 1; }
    METHOD_COUNT=$n
}

# --- the scratch world ------------------------------------------------------------------------------------------------

# isolate: HOME, git, PATH with the fakes, no variable of this repository's tools.
isolate() {
    local v tool
    for v in $(compgen -e); do
        case "$v" in TM_* | WF_* | QUEUE_FILE | LOCAL_REVIEWS_DIR | CLAUDE_PROJECT_DIR | CLAUDE_PLUGIN_ROOT | GIT_DIR | GIT_WORK_TREE) unset "$v" ;; esac
    done
    mkdir -p "$TMP/home" "$TMP/bin" "$TMP/gh" "$TMP/out" || return 1
    export HOME="$TMP/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$TMP/home/.gitconfig" LOCAL_REVIEW_CAPTURE_WAIT_SECONDS=1
    git config --global user.name lantern-bot && git config --global user.email lantern-bot@example.invalid \
        && git config --global commit.gpgsign false && git config --global init.defaultBranch main \
        && git config --global core.hooksPath /dev/null || return 1
    TRACE="$TMP/network-trace"
    for tool in curl wget ssh scp rsync nc telnet; do
        printf '#!/bin/sh\necho "%s $*" >> "%s"\necho "second project: no network (%s)" >&2\nexit 1\n' "$tool" "$TRACE" "$tool" > "$TMP/bin/$tool"
    done
    # The fake gh: an answer per call from $TMP/gh/answers (`<arguments><TAB><answer>`), every call in $TMP/gh/calls; a call
    # without an answer is a trace, as the real gh would reach the network.
    printf '%s\n' '#!/bin/sh' "echo \"\$*\" >> '$TMP/gh/calls'" \
        "answer=\"\$(awk -F '\\t' -v k=\"\$*\" '\$1 == k { print \$2; f = 1 } END { exit !f }' '$TMP/gh/answers')\" || { echo \"gh \$*\" >> '$TRACE'; echo 'fake gh: no answer' >&2; exit 1; }" \
        'printf "%s\n" "$answer"' > "$TMP/bin/gh"
    printf 'api user --jq .login\tlantern-bot\n' > "$TMP/gh/answers"
    chmod +x "$TMP/bin"/* || return 1
    export PATH="$TMP/bin:$PATH" GIT_SSH_COMMAND="$TMP/bin/ssh"
    export LANTERN_STEPS="$TMP/steps.log"
}

# make_project: the bare origin and the project, from the fixture, on main.
make_project() {
    P="$TMP/lantern"
    git init -q --bare "$TMP/origin.git" && git init -q "$P" || return 1
    (cd "$FIXTURE" && tar -cf - .) | (cd "$P" && tar -xmf -) || return 1
    mv "$P/dot-github" "$P/.github" && mv "$P/dot-claude" "$P/.claude" || return 1
    chmod +x "$P/scripts/check-lantern.sh" "$P/tests/run.sh" || return 1
    printf '%s\n' '.claude/worktrees/' 'web/keys.local' > "$P/.gitignore"
    pgit config credential.helper '!gh auth git-credential' && pgit remote add origin "$TMP/origin.git" || return 1
    pgit add -A && pgit commit -q -m "the second project" && pgit push -q origin main 2>/dev/null || return 1
    mkdir -p "$P/web" && : > "$P/web/keys.local"
}

# commit_on <branch> <from> <file> <text>: a branch with one commit that writes <text> to <file>.
commit_on() {
    pgit switch -q -c "$1" "$2" && mkdir -p "$P/$(dirname "$3")" && printf '%s\n' "$4" >> "$P/$3" \
        && pgit add -A && pgit commit -q -m "change $3"
}

# --- the hooks' input --------------------------------------------------------------------------------------------------

# push_input <command>: a PreToolUse input of a Bash call in the project, as Claude Code sends it.
push_input() {
    jq -n --arg c "$1" --arg d "$P" '{hook_event_name: "PreToolUse", tool_name: "Bash", tool_input: {command: $c}, cwd: $d}' > "$TMP/input.json"
}
# push_hooks <name> <command>: both push hooks on the command; RC_REVIEW and RC_GATE, outputs <name>-review and <name>-gate.
push_hooks() {
    push_input "$2"
    run_in "$1-review" "$TMP/input.json" bash "$M/scripts/claude-hooks/require-local-review.sh"; RC_REVIEW=$RC; OUT_REVIEW="$OUT"
    run_in "$1-gate" "$TMP/input.json" bash "$M/scripts/claude-hooks/block-git-push.sh"; RC_GATE=$RC; OUT_GATE="$OUT"
}

# review <name> <agent type>: the reviewer's final report for HEAD (APPROVE, no finding) captured by the SubagentStop hook,
# from the review tree at HEAD (as scripts/local-review-prepare.sh makes it), in the transcript format the hook reads.
review() {
    local sha tree="$P/.git/review-tree" tr="$TMP/transcript.jsonl"
    sha="$(pgit rev-parse HEAD)"
    if [ ! -d "$tree/.git" ]; then
        git init -q "$tree" && printf '%s\n' "$(cd "$P/.git" && pwd -P)/objects" > "$tree/.git/objects/info/alternates" || return 1
    fi
    git -C "$tree" checkout -q --detach --force "$sha" || return 1
    jq -nc --arg s "$sha" --arg m "$(printf 'VERDICT: APPROVE\nREVIEWED_SHA: %s\nPROTECTED: none\nNo findings.' "$sha")" \
        '{type: "user", message: {role: "user", content: ("SHA: " + $s + "\nBASE: main\nINPUT_DIR: /x\nTASK: t")}},
         {type: "assistant", message: {role: "assistant", content: [{type: "tool_use", name: "SubagentHandback", input: {message: $m}}]}}' > "$tr"
    jq -n --arg t "$2" --arg p "$tr" --arg d "$(cd "$tree" && pwd -P)" \
        '{hook_event_name: "SubagentStop", agent_type: $t, agent_transcript_path: $p, cwd: $d}' > "$TMP/input.json"
    run_in "$1" "$TMP/input.json" bash "$M/scripts/claude-hooks/require-local-review.sh"
}
# reviewed <name>: the project's reviewer reviews HEAD and the verdict is recorded; 0 when both worked.
reviewed() {
    review "$1-capture" lantern-reviewer && run "$1-verdict" bash "$M/scripts/local-review-record-verdict.sh" && [ "$RC" = 0 ]
}

# gate <name>: the gate of the method on the project's HEAD. GATE_RC, GATE_OUT; the steps it ran in $TMP/<name>.steps.
gate() {
    : > "$LANTERN_STEPS"
    run "$1" bash "$M/scripts/pre-push-check.sh"
    GATE_RC=$RC; GATE_OUT="$OUT"
    cp "$LANTERN_STEPS" "$TMP/$1.steps"
}
steps_of() { tr '\n' '|' < "$TMP/$1.steps"; }
last_line() { tail -n 1 "$1"; }
passed_heads() { cat "$(pgit rev-parse --path-format=absolute --git-path .gate-passed-heads)" 2>/dev/null; }

# guard_input <tool> <json tool input>
guard_call() { # guard_call <name> <tool> <json tool input>
    jq -n --arg t "$2" --argjson ti "$3" --arg d "$P" '{tool_name: $t, tool_input: $ti, cwd: $d, agent_type: "lantern-worker"}' > "$TMP/input.json"
    run_in "$1" "$TMP/input.json" bash "$M/scripts/subagent/guard.sh"
}

# --- the design folder (design-folder, "The folder") -----------------------------------------------------------------------

# design_problems <project>: one line per break of the format, nothing for a folder that has it.
design_problems() {
    python3 -I - "$1" <<'PY'
import json, os, re, sys
root = os.path.join(sys.argv[1], "design")
out = []
tokens = os.path.join(root, "tokens.json")
try:
    with open(tokens, encoding="utf-8") as handle:
        data = json.load(handle)
    for key in ("color", "type", "spacing", "radius", "shadow"):
        if key not in data:
            out.append(f"design/tokens.json: no {key}")
    themes = data.get("color", {}).get("themes", []) if isinstance(data.get("color"), dict) else []
    for theme in ("light", "dark"):
        if theme not in themes:
            out.append(f"design/tokens.json: no {theme} theme of the colors")
except (OSError, ValueError) as error:
    out.append(f"design/tokens.json: cannot be read: {error}")
SECTIONS = ("goal", "owner decisions", "layout", "states", "edge cases", "platform notes", "not in")
features = sorted(d for d in os.listdir(root) if os.path.isdir(os.path.join(root, d))) if os.path.isdir(root) else []
if not features:
    out.append("design/: no feature folder")
for feature in features:
    spec, page = os.path.join(root, feature, "spec.md"), os.path.join(root, feature, "index.html")
    if not os.path.isfile(spec):
        out.append(f"design/{feature}: no spec.md")
        continue
    if not os.path.isfile(page) or os.path.getsize(page) == 0:
        out.append(f"design/{feature}: no index.html")
        html = ""
    else:
        html = open(page, encoding="utf-8").read()
    text = open(spec, encoding="utf-8").read()
    headings = [h.strip().lower() for h in re.findall(r"^## +(.+)$", text, re.M)]
    for section in SECTIONS:
        if not any(h.startswith(section) for h in headings):
            out.append(f"design/{feature}/spec.md: no section '{section}'")
    states = re.findall(r"^### +(\S+) *$", text, re.M)
    if not states:
        out.append(f"design/{feature}/spec.md: no state (### <state-id>)")
    for state in states:
        if not re.fullmatch(re.escape(feature) + r"\.[a-z0-9]+(-[a-z0-9]+)*", state):
            out.append(f"design/{feature}/spec.md: the state id {state} is not {feature}.<state>")
        if states.count(state) > 1:
            out.append(f"design/{feature}/spec.md: the state id {state} is there twice")
        if html and state not in html:
            out.append(f"design/{feature}/index.html: the state {state} has no caption")
    for theme in ("light", "dark"):
        if html and theme not in html.lower():
            out.append(f"design/{feature}/index.html: no {theme} theme")
for line in sorted(set(out)):
    print(line)
PY
}

# --- the real state, which no case may change --------------------------------------------------------------------------

# real_state <repository>: `<mtime or absent> <path>` per place: the queue file, the review records, the heavy-run lock and
# the records of this repository's git dir.
real_state() {
    local root="$1" state git_dir path
    state="$(bash "$READER" --root "$root" --get state_dir 2>/dev/null)" || state=""
    git_dir="$(git -C "$root" rev-parse --path-format=absolute --git-dir 2>/dev/null)" || git_dir=""
    for path in ${state:+"$state/queue/queue.tsv" "$state/local-reviews"} "$REAL_HOME/agent-workspace/queue/locks" \
        ${git_dir:+"$git_dir/.review-verdict" "$git_dir/.pre-push-check-passed" "$git_dir/.gate-passed-heads" "$git_dir/.static-passed"}; do
        if [ -e "$path" ]; then echo "$(stat -f %m "$path" 2>/dev/null || stat -c %Y "$path") $path"; else echo "absent $path"; fi
    done
}

# own_words <repository>: this repository's name, accounts and platforms, as one extended regular expression.
own_words() {
    local root="$1" words="" w
    for w in "$(bash "$READER" --root "$root" --get name)" "$(bash "$READER" --root "$root" --get owner_login)" \
        "$(bash "$READER" --root "$root" --get bot_login)"; do words="$words${words:+|}$w"; done
    while IFS="$(printf '\t')" read -r w _ _; do [ -z "$w" ] || words="$words|$w"; done < <(bash "$READER" --root "$root" --list platforms)
    printf '%s' "$words"
}

# --- the run ----------------------------------------------------------------------------------------------------------

second_project() {
    local source state_before words sha red sha_s1 wt
    source="$(git rev-parse --show-toplevel 2>/dev/null)" || cannot "not inside a git work tree"
    [ -d "$FIXTURE" ] || cannot "no fixture at $FIXTURE"
    REAL_HOME="$HOME"
    words="$(own_words "$source")" || cannot "this repository's settings cannot be read"
    state_before="$(real_state "$source")"
    TMP="$(mktemp -d)" && TMP="$(cd "$TMP" && pwd -P)" || cannot "no temporary folder"
    M="$TMP/method"
    copy_method "$source" "$M" || cannot "the method's files cannot be copied"
    echo "method: $METHOD_COUNT files of $LIST copied to a folder outside the project"
    isolate || cannot "the scratch HOME, git or PATH cannot be made"
    make_project || cannot "the second project cannot be made"

    # Settings and design folder.
    run settings bash "$M/scripts/check-workflow-config.sh" --validate
    check "the second project's settings are valid (check-workflow-config.sh --validate of the method)" [ "$RC" = 0 ]
    OUT="$TMP/out/design.out"; design_problems "$P" > "$OUT" 2>&1
    check "the design folder has the format of the design-folder skill (tokens, spec.md sections and state ids, index.html)" \
        [ ! -s "$OUT" ]
    rm "$P/design/lamp/index.html"; printf '%s\n' '### lamp-glow' >> "$P/design/lamp/spec.md"
    OUT="$TMP/out/design-broken.out"; design_problems "$P" > "$OUT" 2>&1
    check "a broken design folder is refused (no index.html, a state id without its feature)" \
        grep -q 'no index.html' "$OUT"
    if ! grep -q 'the state id lamp-glow is not lamp.<state>' "$OUT"; then bad "a state id without its feature is found" "$(cat "$OUT")"; fi
    pgit checkout -q -- design

    # A branch, a push before the review.
    commit_on feature/lantern-ok main src/lamp.js '// a dimmer later' || cannot "no branch in the second project"
    sha="$(pgit rev-parse HEAD)"
    push_hooks before "git push -u origin feature/lantern-ok"
    if [ "$RC_REVIEW" = 2 ] && grep -qiF 'review' "$OUT_REVIEW" && [ "$RC_GATE" = 2 ] && grep -qF 'has not passed on HEAD' "$OUT_GATE"; then
        ok "before the review and the gate, both push hooks block the push, each for its reason"
    else bad "a push before the review: review hook $RC_REVIEW, gate hook $RC_GATE" "$(cat "$OUT_REVIEW" "$OUT_GATE")"; fi

    # The review record.
    run review-none bash "$M/scripts/local-review-gate.sh" check "$sha"
    check "no review is recorded yet (local-review-gate.sh check refuses)" [ "$RC" = 1 ]
    review review-other pr-reviewer
    run review-other-check bash "$M/scripts/local-review-gate.sh" check "$sha"
    check "a report of an agent that is not the project's reviewer is not recorded" [ "$RC" = 1 ]
    review review-own lantern-reviewer
    run review-own-check bash "$M/scripts/local-review-gate.sh" check "$sha"
    check "the report of the project's reviewer, lantern-reviewer, is recorded and allows the commit" [ "$RC" = 0 ]
    run review-verdict bash "$M/scripts/local-review-record-verdict.sh"
    check "the verdict is recorded for HEAD" grep -qxF "$sha APPROVE" "$(pgit rev-parse --path-format=absolute --git-path .review-verdict)"
    if [ -d "$TMP/home/lantern-state/local-reviews/$sha" ]; then ok "the review record lies in the project's own state folder"
    else bad "the review record is not in the project's state folder" "$(ls -R "$TMP/home" 2>&1 | head -n 20)"; fi

    # The green gate.
    gate gate-green
    if [ "$GATE_RC" = 0 ] && [ "$(last_line "$GATE_OUT")" = "GATE_EXIT 0 HEAD $sha" ] \
        && [ "$(steps_of gate-green)" = "lint|format|tests|" ] && passed_heads | grep -qxF "$sha" \
        && [ -e "$(pgit rev-parse --path-format=absolute --git-path .pre-push-check-passed)" ]; then
        ok "a green gate: the project's three steps ran, GATE_EXIT 0, the pass is recorded"
    else bad "a green gate: exit $GATE_RC, steps '$(steps_of gate-green)'" "$(tail -n 12 "$GATE_OUT")"; fi
    if ls "$TMP"/home/lantern-state/gate-logs/*/ >/dev/null 2>&1; then ok "the gate's logs lie in the project's own state folder"
    else bad "the gate's logs are not in the project's state folder" "$(grep '^Logs' "$GATE_OUT")"; fi

    # The push after the review and the gate.
    push_hooks after "git push -u origin feature/lantern-ok"
    if [ "$RC_REVIEW" = 0 ] && [ "$RC_GATE" = 0 ]; then
        ok "after the review and the gate both push hooks allow the push"
        OUT="$TMP/out/push.out"
        (cd "$P" && git push -q -u origin feature/lantern-ok) > "$OUT" 2>&1
        check "the branch is pushed to the local bare repository" origin_has feature/lantern-ok
    else bad "a push after the review and the gate: review hook $RC_REVIEW, gate hook $RC_GATE" "$(cat "$OUT_REVIEW" "$OUT_GATE")"; fi

    # The red gate. A second later than the green gate's pass marker: the push hook compares whole seconds.
    sleep 1
    commit_on feature/lantern-red main src/lamp.js '// TODO-FAIL planted' || cannot "no red branch"
    red="$(pgit rev-parse HEAD)"
    reviewed red || bad "the red branch could not be reviewed" "$(cat "$OUT")"
    gate gate-red
    if [ "$GATE_RC" = 1 ] && [ "$(last_line "$GATE_OUT")" = "GATE_EXIT 1 HEAD $red" ] && [ "$(steps_of gate-red)" = "lint|" ] \
        && grep -qxF 'Gate stopped after "lantern lint". Fix it and run the gate again. Do not push.' "$GATE_OUT" \
        && ! passed_heads | grep -qxF "$red"; then
        ok "a red gate stops at the planted failure, runs no later step and records no pass"
    else bad "a red gate: exit $GATE_RC, steps '$(steps_of gate-red)'" "$(tail -n 12 "$GATE_OUT")"; fi
    push_hooks red "git push -u origin feature/lantern-red"
    if [ "$RC_GATE" = 2 ] && grep -qE 'has not passed on HEAD|is not for HEAD' "$OUT_GATE"; then
        ok "after a red gate the push hook blocks the push"
    else bad "a push after a red gate: gate hook $RC_GATE" "$(cat "$OUT_GATE")"; fi

    # Two queue entries.
    pgit switch -q main
    printf '%s\n' 'Task: the first lamp.' > "$TMP/task-a.md"; printf '%s\n' 'Task: the second lamp.' > "$TMP/task-b.md"
    run queue-a bash "$M/scripts/queue/queue.sh" add lamp-a --branch chore/lamp-a --task "$TMP/task-a.md"
    check "a first queue entry is added, and the queue says to build it" has 'next: BUILD lamp-a'
    run queue-b bash "$M/scripts/queue/queue.sh" add lamp-b --branch chore/lamp-b --after lamp-a --task "$TMP/task-b.md"
    check "a second entry after the first is added" [ "$RC" = 0 ]
    run queue-may bash "$M/scripts/queue/queue.sh" may-push chore/lamp-b
    check "the second entry may not be pushed yet" [ "$RC" = 1 ]
    run queue-outside bash "$M/scripts/queue/queue.sh" may-push feature/lantern-ok
    check "a branch outside the queue may be pushed" has 'OUTSIDE feature/lantern-ok'
    check "the queue file is the project's own" [ -f "$TMP/home/lantern-state/queue/queue.tsv" ]

    # A worker in its worktree.
    run worktree bash "$M/scripts/subagent/worktree.sh" create impl --from main --allow src/
    wt="$P/.claude/worktrees/impl"
    check "the orchestrator makes the worker's worktree" [ -d "$wt" ]
    guard_call guard-out Write "$(jq -n --arg p "$wt/design/lamp/spec.md" '{file_path: $p}')"
    if [ "$RC" = 2 ] && has 'not one of the allowed paths' && has 'lantern-worker guard:'; then
        ok "the worker is stopped outside its allowed paths, by the guard that knows its name"
    else bad "a write outside the worker's paths: exit $RC" "$(cat "$OUT")"; fi
    guard_call guard-in Write "$(jq -n --arg p "$wt/src/dimmer.js" '{file_path: $p}')"
    check "the worker's write inside its allowed paths passes" [ "$RC" = 0 ]
    guard_call guard-push Bash "$(jq -n --arg c "cd $wt && git push origin HEAD" '{command: $c}')"
    check "the worker cannot push" [ "$RC" = 2 ]

    # An epic subtask merged locally.
    pgit switch -q -c feature/epic/lamp main && pgit switch -q -c chore/lamp-s1 \
        && printf '%s\n' '// the subtask' >> "$P/src/lamp.js" && pgit add -A && pgit commit -q -m "the subtask" || cannot "no epic"
    sha_s1="$(pgit rev-parse HEAD)"
    reviewed s1 || bad "the subtask could not be reviewed" "$(cat "$OUT")"
    pgit switch -q feature/epic/lamp
    run merge-early bash "$M/scripts/epic/merge-subtask.sh" S1 chore/lamp-s1 --title "feat(web): the subtask" --attribution "Co-Authored-By: Lantern <l@example.invalid>"
    check "the subtask is refused without its gate pass" has 'no green gate is recorded'
    pgit switch -q chore/lamp-s1
    gate gate-s1
    check "the subtask's gate passes" [ "$GATE_RC" = 0 ]
    pgit switch -q feature/epic/lamp
    run merge bash "$M/scripts/epic/merge-subtask.sh" S1 chore/lamp-s1 --title "feat(web): the subtask" --attribution "Co-Authored-By: Lantern <l@example.invalid>"
    if [ "$RC" = 0 ] && pgit log -1 --format=%B | grep -qxF 'Epic-Subtask: S1' && pgit merge-base --is-ancestor "$sha_s1" HEAD; then
        ok "the epic subtask is merged locally, with its trailer"
    else bad "the epic subtask's merge: exit $RC" "$(cat "$OUT")"; fi

    # gh, the network, the real state, the words of this repository.
    run gh-login gh api user --jq .login
    check "the fake gh answers from its file and records the call" grep -qxF 'api user --jq .login' "$TMP/gh/calls"
    if [ ! -s "$TRACE" ]; then ok "no network tool and no unknown gh call was used"
    else bad "a network tool or an unknown gh call was used" "$(cat "$TRACE")"; fi
    local state_after
    state_after="$(HOME="$REAL_HOME" real_state "$source")"
    if [ "$state_after" = "$state_before" ]; then ok "no real state folder, queue, lock or review record changed"
    else bad "a real state file changed" "$(diff <(printf '%s\n' "$state_before") <(printf '%s\n' "$state_after"))"; fi
    OUT="$TMP/out-words"
    if grep -rnwiE "$words" "$TMP/out" > "$OUT" 2>/dev/null; then bad "an output names this repository (its name, an account or a platform)" "$(cat "$OUT")"
    else ok "no output names this repository"; fi
}

# --- the self-test ----------------------------------------------------------------------------------------------------

# A broken copy of the method has to be found: a push hook that lets everything pass, a gate that is green without running
# a step, a name of this repository left in a script. Each one in a small project of its own, with the real copy first.
self_test() {
    local source fails=0 hook rc old
    source="$(cd "$SELF_DIR/../.." && pwd)"
    TMP="$(mktemp -d)" && TMP="$(cd "$TMP" && pwd -P)" || { echo "second-project self-test: no temporary folder"; return 1; }
    M="$TMP/method"
    st_ok() { echo "ok   $1"; }
    st_bad() { echo "FAIL $1"; fails=$((fails + 1)); }
    old_files() { find "$1" -type f -mtime +1; }
    copy_method "$source" "$M" >/dev/null || { echo "second-project self-test: the method cannot be copied"; return 1; }
    [ -x "$M/scripts/pre-push-check.sh" ] && [ -f "$M/scripts/claude-hooks/block-git-push.sh" ] && [ ! -e "$M/scripts/check-design-tokens.sh" ] \
        && [ ! -e "$M/config/workflow/project.json" ] && st_ok "the method's files are copied, the project's are not" \
        || st_bad "the copy of the method: $(cd "$M" && find . -type f | head -n 5 | tr '\n' ' ')"

    # Files last written years ago, in the clone and in the fixture: their copies get the current time.
    old="$TMP/old-clone"
    mkdir -p "$old/scripts" "$old/$(dirname "$LIST")" && git init -q "$old" && printf 'scripts/old.sh\n' > "$old/$LIST" \
        && printf '#!/bin/bash\n' > "$old/scripts/old.sh" && chmod 755 "$old/scripts/old.sh" && touch -t 202001010000 "$old/scripts/old.sh" \
        && copy_method "$old" "$TMP/old-copy" || { echo "second-project self-test: no old clone"; return 1; }
    if [ -x "$TMP/old-copy/scripts/old.sh" ] && [ -z "$(old_files "$TMP/old-copy")" ]; then st_ok "the copy of an old method file has the current time and its mode"
    else st_bad "the copy of an old method file: $(ls -l "$TMP/old-copy/scripts/old.sh")"; fi
    cp -R "$FIXTURE" "$TMP/old-fixture" && find "$TMP/old-fixture" -type f -exec touch -t 202001010000 {} + || return 1
    FIXTURE="$TMP/old-fixture"
    REAL_HOME="$HOME"
    isolate && make_project || { echo "second-project self-test: no scratch project"; return 1; }
    if [ -z "$(old_files "$P")" ]; then st_ok "the project made from an old fixture has files of the current time"
    else st_bad "the project has files with an old date: $(old_files "$P" | head -n 2)"; fi
    commit_on feature/lantern-ok main src/lamp.js '// x' || return 1

    # A push hook that lets everything pass: the push before the review is not blocked.
    push_hooks real "git push -u origin feature/lantern-ok"
    if [ "$RC_GATE" = 2 ]; then st_ok "the real push hook blocks a push before the gate"; else st_bad "the real push hook let it pass"; fi
    hook="$M/scripts/claude-hooks/block-git-push.sh"
    cp "$hook" "$TMP/hook.real" && printf '#!/bin/bash\nexit 0\n' > "$hook"
    push_hooks open "git push -u origin feature/lantern-ok"
    if [ "$RC_GATE" = 0 ]; then st_ok "a push hook that lets everything pass is seen by the push case"; else st_bad "a hook that lets everything pass was not seen"; fi
    cp "$TMP/hook.real" "$hook"

    # A gate that is green without running: GATE_EXIT 0 and its own last line, but no step ran.
    cp "$M/scripts/pre-push-check.sh" "$TMP/gate.real"
    printf '#!/bin/bash\necho "GATE_EXIT 0 HEAD $(git rev-parse HEAD)"\n' > "$M/scripts/pre-push-check.sh"
    gate fake-green
    if [ "$GATE_RC" = 0 ] && [ "$(steps_of fake-green)" != "lint|format|tests|" ]; then st_ok "a gate that is green without running a step is seen by the green case"
    else st_bad "a gate that is green without running was taken as green: steps '$(steps_of fake-green)'"; fi
    cp "$TMP/gate.real" "$M/scripts/pre-push-check.sh"

    # A name of this repository left in a script: the hook's message names it, and the leak check finds it in the output.
    local words
    words="$(own_words "$source")"
    printf '#!/bin/bash\necho "Blocked by the %s gate" >&2\nexit 2\n' "$(bash "$READER" --root "$source" --get name)" > "$hook"
    push_hooks named "git push -u origin feature/lantern-ok"
    if grep -rqwiE "$words" "$TMP/out"; then st_ok "a name of this repository left in a script is found in the outputs"
    else st_bad "a name of this repository in a hook's message was not found"; fi
    rm -f "$TMP/out"/named-*
    if ! grep -rqwiE "$words" "$TMP/out"; then st_ok "the real copies' outputs name nothing of this repository"
    else st_bad "an output of the real copies names this repository: $(grep -rnwiE "$words" "$TMP/out" | head -n 2)"; fi
    cp "$TMP/hook.real" "$hook"

    # The design check: the fixture passes, a broken folder does not.
    if [ -z "$(design_problems "$P")" ]; then st_ok "the fixture's design folder has the format"; else st_bad "the fixture's design folder: $(design_problems "$P")"; fi
    rm "$P/design/lamp/index.html"
    if design_problems "$P" | grep -q 'no index.html'; then st_ok "a design folder without index.html is found"; else st_bad "a missing index.html was not found"; fi
    rc=0; [ -s "$TRACE" ] && rc=1
    if [ "$rc" = 0 ]; then st_ok "no network tool was called"; else st_bad "a network tool was called: $(cat "$TRACE")"; fi
    if [ "$fails" = 0 ]; then echo "second-project self-test: all passed"; else echo "second-project self-test: $fails failed"; fi
    [ "$fails" = 0 ]
}

case "$#:${1:-}" in
    0:) second_project; if [ "$FAILED" = 0 ]; then finish ok 0; else finish FAILED 1; fi ;;
    1:--self-test) self_test; exit $? ;;
    *) echo "$USAGE" >&2; exit 2 ;;
esac
