#!/usr/bin/env bash
# Whether the local gate passed on a PR's current head: merge condition 7 (tm-agent-loop, section 8, merge.md). Read-only.
#
#   scripts/queue/gate-evidence.sh <PR number>     in the clone that ran the gate
#   scripts/queue/gate-evidence.sh --self-test
#
# Two facts must hold for the head SHA of the PR as GitHub has it now (`gh api repos/{owner}/{repo}/pulls/<N>`):
#   1. the SHA is a line of `.gate-passed-heads` in this checkout's git dir, which scripts/pre-push-check.sh appends to when
#      it passes on that very commit (GATE_PASSED_HEADS replaces the path, for the self-test);
#   2. the PR description's Tier 1 section quotes the gate's last line for it, `GATE_EXIT 0 HEAD <that sha>`, the line
#      scripts/check-pr-description.sh --final requires before the push.
# A head that GitHub made (a branch update) or that was pushed after the gate passes neither. Why: the Android and iOS
# builds do not run on pull requests, so the local gate on the exact head is their only check before the merge.
#
# Output, one line:
#   GATE_OK <head sha>          exit 0
#   GATE_MISSING <reason>       exit 1
# Exit 2: usage error, not in a git repository, a failed `gh` call, unreadable data. Bash 3.2 compatible; python3 (standard
# library) reads the PR.
set -u -o pipefail

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
USAGE="usage: scripts/queue/gate-evidence.sh <PR number> | --self-test"

die() { echo "gate-evidence: $*" >&2; exit 2; }

evidence() {
    local pr="$1" json parsed head tier1 passed
    if [ -n "${GATE_PASSED_HEADS:-}" ]; then
        passed="$GATE_PASSED_HEADS"
    else
        passed="$(git rev-parse --path-format=absolute --git-path .gate-passed-heads 2>/dev/null)" || die "not in a git repository"
    fi
    json="$(gh api "repos/{owner}/{repo}/pulls/$pr" 2>/dev/null)" || die "gh api failed reading PR $pr"
    # First line: the head SHA; then 0 when Tier 1 quotes `GATE_EXIT 0 HEAD <head>`, else the SHAs it quotes (or `none`).
    parsed="$(printf '%s' "$json" | python3 -I -c '
import json, re, sys
pr = json.load(sys.stdin)
head = (pr.get("head") or {}).get("sha") or ""
print(head)
tier1, inside = [], False
for l in (pr.get("body") or "").replace("\r", "").split("\n"):
    m = re.match(r"^\s*#{1,6}\s+(.*)$", l)
    if m:
        inside = re.sub(r"[*_`]", "", m.group(1)).strip().lower().startswith("tier 1")
        continue
    if inside:
        tier1.append(l)
gates = re.findall(r"\bGATE_EXIT (\d+) HEAD ([0-9a-f]{40})\b", "\n".join(tier1))
if any(code == "0" and sha == head for code, sha in gates):
    print("0")
else:
    print(" ".join("GATE_EXIT %s HEAD %s" % g for g in gates) or "none")
' 2>/dev/null)" || die "unreadable data for PR $pr"
    head="$(printf '%s\n' "$parsed" | sed -n 1p)"
    tier1="$(printf '%s\n' "$parsed" | sed -n 2p)"
    [[ "$head" =~ ^[0-9a-f]{40}$ ]] || die "PR $pr has no head sha"
    if [ ! -f "$passed" ] || ! grep -qxF "$head" "$passed"; then
        echo "GATE_MISSING the head ${head:0:12} has no passed gate in this clone (not in $(basename "$passed"))"
        exit 1
    fi
    if [ "$tier1" != 0 ]; then
        echo "GATE_MISSING the description's Tier 1 does not quote GATE_EXIT 0 HEAD ${head:0:12} (it quotes: $tier1)"
        exit 1
    fi
    echo "GATE_OK $head"
    exit 0
}

self_test() {
    local tmp fails=0 out rc A B
    tmp="$(mktemp -d)"
    trap 'rm -rf -- "$tmp"' EXIT
    A="$(printf 'a%.0s' $(seq 40))"; B="$(printf 'b%.0s' $(seq 40))"
    mkdir -p "$tmp/bin"
    # A stub `gh` that answers the PR read with the file $STUB_PR, or fails with STUB_GH_FAIL.
    printf '%s\n' '#!/usr/bin/env bash' \
        '[ -z "${STUB_GH_FAIL:-}" ] || { echo "stub gh: failure" >&2; exit 1; }' \
        'case "$*" in "api repos/{owner}/{repo}/pulls/7") cat "$STUB_PR" ;; *) echo "stub gh: unexpected $*" >&2; exit 1 ;; esac' \
        > "$tmp/bin/gh"
    chmod +x "$tmp/bin/gh"
    pr() { # pr <head sha> <Tier 1 text>: writes the PR JSON
        python3 -I -c 'import json, sys; print(json.dumps({"head": {"sha": sys.argv[1]}, "body": "## What changed\nx\n\n## Tier 1\n" + sys.argv[2] + "\n\n## Tier 2\n`GATE_EXIT 0 HEAD " + sys.argv[1] + "` outside Tier 1\n"}))' "$1" "$2" > "$tmp/pr.json"
    }
    expect() { # expect <description> <expected output> <expected exit>
        out="$(STUB_PR="$tmp/pr.json" GATE_PASSED_HEADS="$tmp/passed" PATH="$tmp/bin:$PATH" bash "$SELF" 7 2>&1)" && rc=0 || rc=$?
        if [ "$rc" = "$3" ] && [ "$out" = "$2" ]; then echo "ok   $1"; else
            echo "FAIL $1: expected exit $3 and '$2', got exit $rc: $out" >&2; fails=$((fails + 1)); fi
    }
    printf '%s\n' "$B" "$A" > "$tmp/passed"
    pr "$A" "Gate: \`GATE_EXIT 0 HEAD $A\`, every step."
    expect "the head passed the gate and Tier 1 quotes it" "GATE_OK $A" 0
    pr "$B" "Gate: \`GATE_EXIT 0 HEAD $B\`."
    expect "an older head that passed counts too" "GATE_OK $B" 0
    printf '%s\n' "$B" > "$tmp/passed"
    pr "$A" "Gate: \`GATE_EXIT 0 HEAD $A\`."
    expect "a head with no passed gate (a branch update GitHub made)" "GATE_MISSING the head ${A:0:12} has no passed gate in this clone (not in passed)" 1
    rm -f "$tmp/passed"
    expect "no record file at all" "GATE_MISSING the head ${A:0:12} has no passed gate in this clone (not in passed)" 1
    printf '%s\n' "$A" > "$tmp/passed"
    pr "$A" "Gate: \`GATE_EXIT 0 HEAD $B\`."
    expect "Tier 1 quotes another commit" "GATE_MISSING the description's Tier 1 does not quote GATE_EXIT 0 HEAD ${A:0:12} (it quotes: GATE_EXIT 0 HEAD $B)" 1
    pr "$A" "Gate: \`GATE_EXIT 1 HEAD $A\`."
    expect "Tier 1 quotes a failed gate" "GATE_MISSING the description's Tier 1 does not quote GATE_EXIT 0 HEAD ${A:0:12} (it quotes: GATE_EXIT 1 HEAD $A)" 1
    pr "$A" "To be filled in from the gate run."
    expect "a line outside Tier 1 does not count" "GATE_MISSING the description's Tier 1 does not quote GATE_EXIT 0 HEAD ${A:0:12} (it quotes: none)" 1
    printf '{"head": {"sha": "abc"}, "body": ""}' > "$tmp/pr.json"
    out="$(STUB_PR="$tmp/pr.json" GATE_PASSED_HEADS="$tmp/passed" PATH="$tmp/bin:$PATH" bash "$SELF" 7 2>&1)"; rc=$?
    [ "$rc" = 2 ] && echo "ok   a PR with no head sha exits 2" || { echo "FAIL no head sha: exit $rc: $out" >&2; fails=$((fails + 1)); }
    out="$(STUB_GH_FAIL=1 GATE_PASSED_HEADS="$tmp/passed" PATH="$tmp/bin:$PATH" bash "$SELF" 7 2>&1)"; rc=$?
    [ "$rc" = 2 ] && echo "ok   a failed gh call exits 2" || { echo "FAIL a failed gh call: exit $rc: $out" >&2; fails=$((fails + 1)); }
    out="$(bash "$SELF" abc 2>&1)"; rc=$?
    [ "$rc" = 2 ] && echo "ok   usage error exits 2" || { echo "FAIL usage error: exit $rc" >&2; fails=$((fails + 1)); }
    if [ "$fails" = 0 ]; then echo "gate-evidence.sh self-test: all passed"; else echo "gate-evidence.sh self-test: $fails failed" >&2; fi
    [ "$fails" = 0 ]
    exit $?
}

[ "$#" = 1 ] || { echo "$USAGE" >&2; exit 2; }
[ "$1" != --self-test ] || self_test
[[ "$1" =~ ^[0-9]+$ ]] || { echo "$USAGE" >&2; exit 2; }
evidence "$1"
