#!/usr/bin/env bash
# The report of an epic run must name every protected-path file the run changed (running-an-epic.md, step 5). In the
# first run the last fix changed one skill file that no earlier commit had touched, and the report did not say so.
#
#   scripts/epic/check-report.sh <report file> [--base <ref>] [--final-report]
#                                                  (default base: origin/main; run on the integration branch)
#   scripts/epic/check-report.sh --self-test
#
# Lists the protected files of `git diff <base>...HEAD` (scripts/check-protected-paths.sh, which reads CODEOWNERS) and
# checks that each path appears in <report file>: the epic PR's description, and the text of the final report (write
# the report to a file first). Prints `PROTECTED_CHANGED <n>` and one line per file, `listed` or `MISSING`. Exit 0 when
# every file is listed (or there are none), 1 when one is missing, 2 usage error or an unreadable file.
# --final-report (the report text, not the PR description) also needs the `Workflow review` section that ends every report
# (tm-agent-loop, "Report"; owner decision of 2026-12-14): its heading, and below it, before the next heading, the lines
# `Bottlenecks:`, `Time lost:`, `Done badly:` and `Proposals:`, each with a text (`none` counts; the text may be in the
# lines below the label). It prints `WORKFLOW_REVIEW ok` or `WORKFLOW_REVIEW MISSING <what>` (exit 1). Run it again
# after every commit that follows the report: the check reads the branch as it is now.
# Bash 3.2 compatible.
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SELF="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
CLASSIFIER="${TM_PROTECTED_CLASSIFIER:-$SCRIPT_DIR/../check-protected-paths.sh}"
USAGE="usage: scripts/epic/check-report.sh <report file> [--base <ref>] [--final-report] | --self-test"

# names_path <path> <report file>: the path appears in the report as a whole path, not as a part of a longer one: not
# after a path character (`docs/BOARD.md` does not name `BOARD.md`), and not before one that continues it
# (`SKILL.md.bak`, `SKILL.md/x`, `SKILL.mdx`); a sentence's period or comma after the path is not a continuation.
names_path() {
    python3 -I - "$1" "$2" <<'PY'
import re, sys
path, report = sys.argv[1], sys.argv[2]
text = open(report, encoding="utf-8", errors="replace").read()
pattern = r"(?<![A-Za-z0-9_./-])" + re.escape(path) + r"(?![A-Za-z0-9_/-])(?!\.[A-Za-z0-9_])"
sys.exit(0 if re.search(pattern, text) else 1)
PY
}

# workflow_review <report file>: prints what is missing of the section, or nothing when it is complete.
workflow_review() {
    python3 -I - "$1" <<'PY'
import re, sys
LABELS = ["Bottlenecks", "Time lost", "Done badly", "Proposals"]
lines = open(sys.argv[1], encoding="utf-8", errors="replace").read().splitlines()
def bare(line):  # the line without list, quote and emphasis marks
    return re.sub(r"[*_`]", "", re.sub(r"^\s*(?:[-+>]\s+|\*\s+)?", "", line)).strip()
def heading(line):
    return re.match(r"\s*#{1,6}\s+\S", line) or re.fullmatch(r"\s*\*\*[^*]+\*\*\s*", line)
start = [i for i, l in enumerate(lines) if heading(l) and re.sub(r"^#+\s*", "", bare(l)).rstrip(":").lower() == "workflow review"]
if not start:
    print("the section"); sys.exit()
body = []
for line in lines[start[-1] + 1:]:
    if heading(line) and not any(bare(line).lower().startswith(x.lower() + ":") for x in LABELS):
        break
    body.append(bare(line))
text, label = {}, None
for line in body:
    for name in LABELS:
        if line.lower().startswith(name.lower() + ":"):
            label, line = name, line[len(name) + 1:]
            text.setdefault(name, "")
            break
    if label:
        text[label] += line.strip()
print(", ".join(name + ":" for name in LABELS if not text.get(name)))
PY
}

check() {
    local report="$1" base="$2" final="$3" out files f missing=0 n lacks review=0
    [ -r "$report" ] || { echo "check-report: cannot read $report" >&2; return 2; }
    out="$("$CLASSIFIER" --base "$base" 2>&1)" || { echo "check-report: the classifier failed: $out" >&2; return 2; }
    files="$(printf '%s\n' "$out" | sed '1d' | sed 's/  (.*$//' | sed '/^$/d')"
    n="$(printf '%s' "$files" | grep -c . || true)"
    if [ "$final" = 1 ]; then
        lacks="$(workflow_review "$report")" || { echo "check-report: the Workflow review could not be read" >&2; return 2; }
        if [ -z "$lacks" ]; then echo "WORKFLOW_REVIEW ok"; else echo "WORKFLOW_REVIEW MISSING $lacks"; review=1; fi
    fi
    echo "PROTECTED_CHANGED $n"
    [ -n "$files" ] || return "$review"
    while IFS= read -r f; do
        if names_path "$f" "$report"; then echo "  listed   $f"; else echo "  MISSING  $f"; missing=$((missing + 1)); fi
    done <<EOF2
$files
EOF2
    if [ "$missing" -gt 0 ]; then echo "check-report: $missing protected file(s) changed by the run are not named in $report" >&2; return 1; fi
    return "$review"
}

self_test() {
    local tmp fails=0 out rc
    tmp="$(mktemp -d)"; trap 'rm -rf -- "$tmp"' EXIT
    printf '#!/bin/sh\nprintf "protected\\n.claude/skills/x/SKILL.md  (.claude/)\\nBOARD.md  (/BOARD.md)\\n"\n' > "$tmp/classify"
    printf '#!/bin/sh\nprintf "unprotected\\n"\n' > "$tmp/none"
    chmod +x "$tmp/classify" "$tmp/none"
    t() { # t <description> <expected substring> <expected exit> <classifier> <report text>
        printf '%s\n' "$5" > "$tmp/report"
        out="$(TM_PROTECTED_CLASSIFIER="$4" bash "$SELF" "$tmp/report" 2>&1)" && rc=0 || rc=$?
        if [ "$rc" = "$3" ] && printf '%s' "$out" | grep -qF -- "$2"; then echo "ok   $1"
        else echo "FAIL $1: expected exit $3 and '$2', got exit $rc: $out" >&2; fails=$((fails + 1)); fi
    }
    t "every protected file named passes" "PROTECTED_CHANGED 2" 0 "$tmp/classify" "changed .claude/skills/x/SKILL.md and BOARD.md"
    t "a file left out fails" "MISSING  BOARD.md" 1 "$tmp/classify" "changed .claude/skills/x/SKILL.md only"
    t "the failure says how many" "1 protected file(s) changed by the run are not named" 1 "$tmp/classify" ".claude/skills/x/SKILL.md"
    t "a path inside a longer one does not name it" "MISSING  BOARD.md" 1 "$tmp/classify" ".claude/skills/x/SKILL.md and docs/BOARD.md"
    t "a longer path that continues it does not name it" "MISSING  .claude/skills/x/SKILL.md" 1 "$tmp/classify" ".claude/skills/x/SKILL.md.bak and BOARD.md"
    t "a path before a sentence's period or in backticks is named" "PROTECTED_CHANGED 2" 0 "$tmp/classify" "changed \`.claude/skills/x/SKILL.md\`, and BOARD.md."
    t "no protected file passes" "PROTECTED_CHANGED 0" 0 "$tmp/none" "nothing"
    t "a classifier that fails is an error" "the classifier failed" 2 "$tmp/missing-classifier" "x"
    r() { # r <description> <expected substring> <expected exit> <classifier> <report text>: with --final-report
        printf '%s\n' "$5" > "$tmp/report"
        out="$(TM_PROTECTED_CLASSIFIER="$4" bash "$SELF" "$tmp/report" --final-report 2>&1)" && rc=0 || rc=$?
        if [ "$rc" = "$3" ] && printf '%s' "$out" | grep -qF -- "$2"; then echo "ok   $1"
        else echo "FAIL $1: expected exit $3 and '$2', got exit $rc: $out" >&2; fails=$((fails + 1)); fi
    }
    local full=$'## Workflow review\n\n- **Bottlenecks:** the gate\n- **Time lost:** 12 min, gate log\n- **Done badly:** none\n- **Proposals:** none'
    r "a complete Workflow review passes" "WORKFLOW_REVIEW ok" 0 "$tmp/none" "$full"
    r "plain labels with the text below them pass" "WORKFLOW_REVIEW ok" 0 "$tmp/none" $'**Workflow review**\nBottlenecks:\n- CI\nTime lost: none\nDone badly: none\nProposals:\n- a script'
    r "a label line in bold alone is not the next heading" "WORKFLOW_REVIEW ok" 0 "$tmp/none" $'# Workflow review\n**Bottlenecks: CI**\n**Time lost:**\nnone\n**Done badly:**\nnone\n**Proposals:**\nnone'
    r "no section fails" "WORKFLOW_REVIEW MISSING the section" 1 "$tmp/none" "Done. The workflow review is in the PR."
    r "an empty section fails with the four labels" "MISSING Bottlenecks:, Time lost:, Done badly:, Proposals:" 1 "$tmp/none" $'## Workflow review\n\n## Next\ntext'
    r "a label without a text fails" "WORKFLOW_REVIEW MISSING Time lost:" 1 "$tmp/none" "${full/12 min, gate log/}"
    r "a label after the next heading does not count" "WORKFLOW_REVIEW MISSING Proposals:" 1 "$tmp/none" $'## Workflow review\nBottlenecks: a\nTime lost: b\nDone badly: c\n## Other\nProposals: d'
    r "a missing review fails although every protected file is named" "WORKFLOW_REVIEW MISSING the section" 1 "$tmp/classify" ".claude/skills/x/SKILL.md and BOARD.md"
    r "a missing protected file fails although the review is complete" "MISSING  BOARD.md" 1 "$tmp/classify" ".claude/skills/x/SKILL.md"$'\n'"$full"
    t "without --final-report no review is asked for" "PROTECTED_CHANGED 0" 0 "$tmp/none" "nothing"
    out="$(TM_PROTECTED_CLASSIFIER="$tmp/none" bash "$SELF" "$tmp/report" --final-report --base main 2>&1)"; rc=$?
    if [ "$rc" = 1 ] && printf '%s' "$out" | grep -qF "WORKFLOW_REVIEW MISSING"; then echo "ok   --final-report and --base in any order"
    else echo "FAIL option order: exit $rc: $out" >&2; fails=$((fails + 1)); fi
    out="$(bash "$SELF" "$tmp/report" --final 2>&1)"; rc=$?
    if [ "$rc" = 2 ]; then echo "ok   an unknown option exits 2"; else echo "FAIL unknown option: exit $rc" >&2; fails=$((fails + 1)); fi
    out="$(bash "$SELF" 2>&1)"; rc=$?
    if [ "$rc" = 2 ]; then echo "ok   usage error exits 2"; else echo "FAIL usage error: exit $rc" >&2; fails=$((fails + 1)); fi
    if [ "$fails" = 0 ]; then echo "check-report.sh self-test: all passed"; else echo "check-report.sh self-test: $fails failed" >&2; fi
    [ "$fails" = 0 ]; exit $?
}

case "${1:-}" in
    --self-test) [ "$#" = 1 ] || { echo "$USAGE" >&2; exit 2; }; self_test ;;
    "" | -*) echo "$USAGE" >&2; exit 2 ;;
    *)
        REPORT="$1"; BASE=origin/main; FINAL=0; shift
        while [ "$#" -gt 0 ]; do
            case "$1" in
                --base) [ "$#" -ge 2 ] || { echo "$USAGE" >&2; exit 2; }; BASE="$2"; shift 2 ;;
                --final-report) FINAL=1; shift ;;
                *) echo "$USAGE" >&2; exit 2 ;;
            esac
        done
        check "$REPORT" "$BASE" "$FINAL"; exit $? ;;
esac
