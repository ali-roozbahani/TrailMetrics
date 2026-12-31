"""The start check of an epic run (epic-orchestration, running-an-epic.md, step 1, items 2 to 6) and the checks of a plan.

Run through scripts/epic/start-check.sh (the entry point; its header has the options, the output and the exit codes).
Standard library only, so it runs on the stock python3 of macOS and ubuntu-latest.

The plan is read in the subset of YAML that plan-format.md writes (PLAN YAML below); anything outside it is a stop, never a
silent pass. The project's facts come from the settings: the owner's login and the platform ids from
config/workflow/project.json (read by scripts/lib/project-config.sh, its only reader), the path rules and the owner's names
from config/workflow/plan-checks.json (read here, the file's only reader; its form is checked by
scripts/check-workflow-config.sh too).
"""

import json
import os
import datetime
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
CLASSIFIER = os.environ.get("START_CHECK_CLASSIFIER", str(HERE.parent / "check-protected-paths.sh"))
CONFIG = os.environ.get("START_CHECK_CONFIG", str(HERE.parent / "lib" / "project-config.sh"))
QUEUE = os.environ.get("START_CHECK_QUEUE", str(HERE.parent / "queue" / "queue.sh"))
GH = os.environ.get("START_CHECK_GH", "gh")
PLAN_CHECKS = Path("config") / "workflow" / "plan-checks.json"
REFUSED_EDITS = (".claude/settings.json", ".github/workflows/pr-review.yml")
REQUIRED = ("branch", "skills", "allowed_paths", "acceptance", "tier2")
SCALAR_LISTS = {"skills", "depends_on", "gate_with", "duties", "allowed_paths", "protected_edits", "acceptance", "kept"}
MAPS = {"waive"}
MAP_LISTS = {"removes"}
DATE = re.compile(r"\b\d{4}-\d{2}-\d{2}\b")
# The words that negate an approval (plan-format.md, "Approved by"): each a whole word anywhere in the line, any case, and
# every word that ends in n't. A word that only contains one (notes, nothing) is no negation; plain `no` is not one.
NEGATIONS = ("not", "never", "pending", "until", "unless", "yet", "to be", "without", "denied", "withdrawn", "revoked",
             "rejected", "unapproved", "tbd")
NEGATION = re.compile(r"(?<!\w)(?:" + "|".join(re.escape(w).replace(r"\ ", r"\s+") for w in NEGATIONS)
                      + r")(?!\w)|\w+n['\u2019]t(?!\w)", re.I)
KEY = re.compile(r"^([A-Za-z_][A-Za-z0-9_-]*):(?:\s+(.*))?$")
USAGE = ("usage: scripts/epic/start-check.sh <slug> | --plan <file> [--names | --wave <id>,<id>...] | --acceptance <file> <id>"
         " | --self-test")


class Stop(Exception):
    """A check that failed: the run stops at it."""


class Unknown(Exception):
    """A fact that could not be read (git, gh, the queue, the settings): never read as a pass."""


def run(cmd, check=True, cwd=None):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, cwd=cwd)
    except OSError as e:
        raise Unknown(f"{cmd[0]}: {e}")
    if check and p.returncode != 0:
        raise Unknown(f"{' '.join(cmd[:4])}: exit {p.returncode}: {(p.stderr or p.stdout).strip()[:300]}")
    return p


# ---------------------------------------------------------------------------------------------------------------- PLAN YAML
# A list of maps. A map's value is a scalar (plain or quoted, continued on more indented lines), a flow list `[a, b]`, a
# block list of scalars (SCALAR_LISTS; an item `path: text` stays one scalar), a block map of scalars (MAPS) or a block list
# of maps (MAP_LISTS). Blank lines and lines that hold only a comment are skipped; ` # ` starts a comment after a value.

def _strip_comment(text):
    i = text.find(" # ")
    return text[:i].rstrip() if i >= 0 else text.rstrip()


def _unquote(v):
    v = v.strip()
    if len(v) >= 2 and v[0] == v[-1] and v[0] in "\"'":
        return v[1:-1]
    return v


def _flow_list(v, where):
    inner = v.strip()[1:-1].strip()
    if not inner:
        return []
    if any(c in inner for c in "[]{}"):
        raise Stop(f"plan yaml not in the plan format's form: nested flow list at {where}")
    return [_unquote(x) for x in inner.split(",")]


def parse_plan_yaml(text):
    lines = []
    for n, raw in enumerate(text.split("\n"), 1):
        if "\t" in raw[: len(raw) - len(raw.lstrip())]:
            raise Stop(f"plan yaml not in the plan format's form: a tab in the indent of line {n}")
        if not raw.strip() or raw.strip().startswith("#"):
            continue
        lines.append((len(raw) - len(raw.lstrip(" ")), raw.strip(), n))
    pos = [0]

    def peek():
        return lines[pos[0]] if pos[0] < len(lines) else None

    def continuation(indent, first):
        parts = [first] if first else []
        while peek() and peek()[0] > indent:
            parts.append(_strip_comment(peek()[1]))
            pos[0] += 1
        return " ".join(p for p in parts if p)

    def scalar_list(indent, key):
        items = []
        while peek() and peek()[0] == indent and peek()[1].startswith("- "):
            ind, body, _ = peek()
            pos[0] += 1
            items.append(_unquote(continuation(ind, _strip_comment(body[2:]))))
        if peek() and peek()[0] > indent:
            raise Stop(f"plan yaml not in the plan format's form: line {peek()[2]} under `{key}`")
        return items

    def scalar_map(indent, key):
        out = {}
        while peek() and peek()[0] == indent:
            ind, body, n = peek()
            m = KEY.match(_strip_comment(body))
            if not m:
                raise Stop(f"plan yaml not in the plan format's form: line {n} under `{key}`")
            pos[0] += 1
            if m.group(1) in out:
                raise Stop(f"plan yaml not in the plan format's form: `{m.group(1)}` twice under `{key}` (line {n})")
            out[m.group(1)] = _unquote(continuation(ind, m.group(2) or ""))
        return out

    def mapping(indent, first_body, first_line):
        out = {}
        body, n = first_body, first_line
        while True:
            m = KEY.match(_strip_comment(body))
            if not m:
                raise Stop(f"plan yaml not in the plan format's form: line {n} is not `key: value`")
            key, value = m.group(1), (m.group(2) or "").strip()
            if key in out:
                raise Stop(f"plan yaml not in the plan format's form: `{key}` twice (line {n})")
            nxt = peek()
            if value.startswith("["):
                if not value.endswith("]"):
                    raise Stop(f"plan yaml not in the plan format's form: unclosed `[` at line {n}")
                out[key] = _flow_list(value, f"line {n}")
            elif value.startswith("{"):
                raise Stop(f"plan yaml not in the plan format's form: a flow map at line {n} (write `{key}:` as a block)")
            elif value[:1] in ("|", ">"):
                raise Stop(f"plan yaml not in the plan format's form: a block scalar at line {n} (write the text on the line)")
            elif value:
                out[key] = _unquote(continuation(indent, value))
            elif nxt and nxt[0] > indent:
                child = nxt[0]
                if key in MAP_LISTS:
                    out[key] = map_list(child, key)
                elif key in MAPS:
                    out[key] = scalar_map(child, key)
                elif nxt[1].startswith("- "):
                    out[key] = scalar_list(child, key)
                else:
                    out[key] = scalar_map(child, key)
            elif nxt and nxt[0] == indent and nxt[1].startswith("- ") and key in SCALAR_LISTS | MAP_LISTS:
                out[key] = map_list(indent, key) if key in MAP_LISTS else scalar_list(indent, key)
            else:
                out[key] = ""
            nxt = peek()
            if not nxt or nxt[0] != indent or nxt[1].startswith("- "):
                return out
            pos[0] += 1
            body, n = nxt[1], nxt[2]

    def map_list(indent, key):
        items = []
        while peek() and peek()[0] == indent and peek()[1].startswith("- "):
            ind, body, n = peek()
            pos[0] += 1
            items.append(mapping(ind + 2, body[2:], n))
        if peek() and peek()[0] > indent:
            raise Stop(f"plan yaml not in the plan format's form: line {peek()[2]} under `{key}`")
        return items

    if not lines:
        raise Stop("plan yaml not in the plan format's form: the block is empty")
    if lines[0][0] != 0 or not lines[0][1].startswith("- "):
        raise Stop("plan yaml not in the plan format's form: the block is not a list of subtasks")
    subtasks = map_list(0, "the subtask list")
    if peek():
        raise Stop(f"plan yaml not in the plan format's form: line {peek()[2]}")
    return subtasks


def plan_yaml(text):
    blocks = re.findall(r"^```yaml\n(.*?)^```", text, re.M | re.S)
    if len(blocks) != 1:
        raise Stop(f"the plan has {len(blocks)} ```yaml blocks, the plan format has one")
    return parse_plan_yaml(blocks[0])


def header_field(text, name):
    m = re.search(r"^- \*\*" + re.escape(name) + r":\*\*\s*(.*)$", text, re.M)
    return m.group(1).strip() if m else None


def section(text, heading):
    m = re.search(r"^## " + re.escape(heading) + r"\b[^\n]*\n(.*?)(?=^## |\Z)", text, re.M | re.S)
    return m.group(1) if m else None


# ---------------------------------------------------------------------------------------------------------------- THE TREE
class Tree:
    """The files the checks read: a commit (`ref`, the start check reads origin/main) or the working tree (`--plan`)."""

    def __init__(self, ref=None):
        self.ref = ref
        cmd = ["git", "ls-tree", "-r", "--name-only", ref] if ref else ["git", "ls-files"]
        self.files = [f for f in run(cmd).stdout.split("\n") if f]

    def read(self, path):
        if self.ref:
            p = run(["git", "show", f"{self.ref}:{path}"], check=False)
            return p.stdout if p.returncode == 0 else None
        try:
            return Path(path).read_text(encoding="utf-8")
        except OSError:
            return None

    def exists(self, path):
        if self.ref:
            return run(["git", "cat-file", "-e", f"{self.ref}:{path}"], check=False).returncode == 0
        return Path(path).is_file()

    def grep(self, needle):
        cmd = ["git", "grep", "-F", "-l", "-e", needle] + ([self.ref] if self.ref else ["--untracked"])
        p = run(cmd, check=False)
        if p.returncode not in (0, 1):
            raise Unknown(f"git grep: exit {p.returncode}: {p.stderr.strip()[:200]}")
        out = [x for x in p.stdout.split("\n") if x]
        return [x[len(self.ref) + 1:] if self.ref and x.startswith(self.ref + ":") else x for x in out]


# ---------------------------------------------------------------------------------------------------------------- PATHS
def entry_dir(entry):
    return entry[:-2] if entry.endswith("/**") else None


def matches(entry, path):
    d = entry_dir(entry)
    return path.startswith(d) if d is not None else path == entry


def covered(entries, path):
    return any(matches(e, path) for e in entries)


def path_form_problem(entry):
    if not entry or entry.startswith("/") or entry.startswith("-"):
        return "not a repository path"
    body = entry[:-3] if entry.endswith("/**") else entry
    if "*" in body or "?" in body or "[" in body:
        return "a glob in another form than `dir/**`"
    if entry.endswith("/") and not entry.endswith("/**"):
        return "a directory not written `dir/**`"
    parts = body.split("/")
    if "" in parts:
        return "an empty path part"
    if "." in parts:
        return "a `.` path part"
    if ".." in parts:
        return "`..`"
    if ".git" in parts:
        return "a path under .git"
    return None


_PROTECTED = {}


def classify(paths):
    """The protected paths among `paths`, by scripts/check-protected-paths.sh --files (CODEOWNERS), each path asked once."""
    ask = sorted({p for p in paths if p not in _PROTECTED})
    for i in range(0, len(ask), 400):
        part = ask[i:i + 400]
        p = run([CLASSIFIER, "--files"] + part)
        rows = p.stdout.split("\n")
        if not rows or rows[0] not in ("protected", "unprotected"):
            raise Unknown(f"check-protected-paths.sh: unexpected output: {rows[:1]}")
        found = {row.split("  (")[0] for row in rows[1:] if row.strip()}
        for x in part:
            _PROTECTED[x] = x in found
    return {p for p in paths if _PROTECTED.get(p)}


def codeowners_lines(tree):
    text = tree.read(".github/CODEOWNERS")
    if text is None:
        raise Unknown("no .github/CODEOWNERS")
    rows = []
    for raw in text.split("\n"):
        parts = raw.split("#", 1)[0].split()
        if parts:
            rows.append((parts[0], len(parts) > 1))
    return rows


def entry_kind(entry, tree, rows, protected_named):
    """`narrow`, `wide` or `plain` for a `dir/**` entry (plan-format.md, "Protected edits")."""
    d = entry_dir(entry)
    under = [f for f in tree.files if f.startswith(d)] + [p for p in protected_named if p.startswith(d)]
    holds = bool(classify(under) | {p for p in protected_named if p.startswith(d)})
    if d == ".github/" or d.startswith(".github/"):
        return "wide" if holds else "plain"
    inside = False
    below = False
    for pattern, owned in rows:
        p = pattern.lstrip("/")
        if not p.endswith("/"):
            if p.startswith(d) and p != d:
                below = True
            continue
        anchored = pattern.startswith("/")
        if owned and (d == p or d.startswith(p) or (not anchored and ("/" + p) in ("/" + d))):
            inside = True
        if p.startswith(d) and p != d:
            below = True
    if inside and not below:
        return "narrow"
    return "wide" if holds else "plain"


# ---------------------------------------------------------------------------------------------------------------- SETTINGS
def project_get(key):
    return run([CONFIG, "--get", key]).stdout.strip()


def platform_ids():
    return [row.split("\t")[0] for row in run([CONFIG, "--list", "platforms"]).stdout.split("\n") if row.strip()]


def read_plan_checks(tree):
    """(rules, owner names, a line for the report), from the tree the plan is read from (origin/main at the start, the
    working tree in --plan). A missing file is no rule; an unreadable or invalid one is a stop."""
    if tree.ref:
        there = run(["git", "cat-file", "-e", f"{tree.ref}:{PLAN_CHECKS}"], check=False).returncode == 0
    else:
        there = os.path.lexists(PLAN_CHECKS)
    if not there:
        return [], [], f"path rules: not configured ({PLAN_CHECKS} not there)"
    text = tree.read(str(PLAN_CHECKS))
    if text is None:
        raise Stop(f"{PLAN_CHECKS}: is there and cannot be read")
    def no_duplicates(pairs):
        if len({k for k, _ in pairs}) != len(pairs):
            raise ValueError("a key twice")
        return dict(pairs)

    try:
        data = json.loads(text, object_pairs_hook=no_duplicates,
                          parse_constant=lambda name: (_ for _ in ()).throw(ValueError(f"{name} is not a JSON value")))
    except ValueError as e:
        raise Stop(f"{PLAN_CHECKS}: cannot be read: {e}")
    problems = plan_checks_problems(data)
    if problems:
        raise Stop(f"{PLAN_CHECKS}: " + "; ".join(problems))
    rules = data.get("path_rules", [])
    return rules, data.get("owner_names", []), "path rules: " + ", ".join(r["id"] for r in rules) if rules else \
        "path rules: none"


def plan_checks_problems(data):
    """The problems of plan-checks.json's form: the same rules as plan_checks_form in scripts/check-workflow-config.py."""
    out = []
    if not isinstance(data, dict):
        return ["not an object"]
    for k in data:
        if k not in ("path_rules", "owner_names", "comment"):
            out.append(f"unknown key {k}")
    if "comment" in data and not (isinstance(data["comment"], str) and data["comment"].strip()):
        out.append("comment is not a text")
    names = data.get("owner_names", [])
    if not isinstance(names, list) or not all(isinstance(x, str) and x.strip() for x in names):
        out.append("owner_names is not a list of names")
    rules = data.get("path_rules", [])
    if not isinstance(rules, list):
        return out + ["path_rules is not a list"]
    seen = set()
    for i, r in enumerate(rules):
        if not isinstance(r, dict) or set(r) != {"id", "reaches", "requires", "why"}:
            out.append(f"path_rules[{i}] needs exactly id, reaches, requires, why")
            continue
        if not isinstance(r["id"], str) or not re.fullmatch(r"[a-z0-9][a-z0-9-]*", r["id"]) or r["id"] in seen:
            out.append(f"path_rules[{i}].id is not a new lowercase id")
        seen.add(r["id"] if isinstance(r.get("id"), str) else None)
        reaches = r["reaches"]
        if not isinstance(reaches, list) or not reaches or not all(
                isinstance(x, str) and x.endswith("/") and not path_form_problem(x[:-1]) for x in reaches):
            out.append(f"path_rules[{i}].reaches is not a list of folders written `dir/`")
        if not isinstance(r["requires"], str) or path_form_problem(r["requires"]):
            out.append(f"path_rules[{i}].requires is not an allowed_paths entry")
        if not isinstance(r["why"], str) or not r["why"].strip():
            out.append(f"path_rules[{i}].why is empty")
    return out


# ---------------------------------------------------------------------------------------------------------------- CHECKS
class Report:
    def __init__(self):
        self.lines = []
        self.defects = []

    def note(self, line):
        self.lines.append(line)

    def defect(self, line):
        self.defects.append(line)


def check_plan(text, slug, tree, rep, rules, mode):
    """Item 1.4 and the plan checks: every defect is listed (rep.defect), the report lines too (rep.note)."""
    subtasks = plan_yaml(text)
    ids = [s.get("id", "") for s in subtasks]
    byid = {}
    for s in subtasks:
        sid = s.get("id")
        if not sid:
            rep.defect("a subtask has no id")
            continue
        if sid in byid:
            rep.defect(f"id {sid} twice")
        byid[sid] = s
        for f in REQUIRED:
            if f not in s or s[f] in ("", [], None):
                rep.defect(f"{sid}: no `{f}`")
        for k in ("skills", "depends_on", "gate_with", "allowed_paths", "acceptance", "duties", "protected_edits"):
            if k in s and not isinstance(s[k], list):
                rep.defect(f"{sid}: `{k}` is not a list")
                s[k] = []
    # depends_on, cycle
    for sid, s in byid.items():
        for d in s.get("depends_on", []) + s.get("gate_with", []):
            if d not in byid:
                rep.defect(f"{sid}: depends_on or gate_with names {d}, which is no subtask")
    state = {}

    def visit(n, trail):
        if state.get(n) == 1:
            rep.defect("depends_on has a cycle: " + " -> ".join(trail + [n]))
            return
        if state.get(n) == 2 or n not in byid:
            return
        state[n] = 1
        for d in byid[n].get("depends_on", []):
            visit(d, trail + [n])
        state[n] = 2

    for sid in byid:
        visit(sid, [])
    # branches
    branches = {}
    form = re.compile(r"^(feature|bugfix|chore)/" + re.escape(slug) + r"-[a-z0-9][a-z0-9-]*$") if slug else \
        re.compile(r"^(feature|bugfix|chore)/[a-z0-9][a-z0-9-]*-[a-z0-9][a-z0-9-]*$")
    for sid, s in byid.items():
        b = s.get("branch", "")
        if not isinstance(b, str) or not form.match(b):
            rep.defect(f"{sid}: branch `{b}` is not <feature|bugfix|chore>/{slug or '<slug>'}-<subtask-slug>")
        if b in branches:
            rep.defect(f"{sid}: branch {b} is also {branches[b]}'s")
        branches[b] = sid
    remote = run(["git", "ls-remote", "--heads", "origin"], check=False)
    if remote.returncode != 0:
        raise Unknown("git ls-remote --heads origin: " + remote.stderr.strip()[:200])
    on_origin = {ln.split("refs/heads/", 1)[1] for ln in remote.stdout.split("\n") if "refs/heads/" in ln}
    for b, sid in branches.items():
        local = run(["git", "show-ref", "--verify", "--quiet", f"refs/heads/{b}"], check=False).returncode == 0
        if local or b in on_origin:
            where = "locally" if local else "on origin"
            if mode == "resume":
                rep.note(f"BRANCH_EXISTS {sid} {b} ({where}; a resume)")
            else:
                rep.defect(f"{sid}: branch {b} exists {where}")
    # allowed_paths forms, ui_risk, skills
    for sid, s in byid.items():
        for e in s.get("allowed_paths", []):
            prob = path_form_problem(e)
            if prob:
                rep.defect(f"{sid}: allowed_paths `{e}`: {prob}")
        if "ui_risk" not in s or not str(s.get("ui_risk", "")).strip():
            rep.note(f"NO_UI_RISK {sid} (its gate runs the UI tests)")
        for sk in s.get("skills", []):
            if not tree.exists(f".claude/skills/{sk}/SKILL.md"):
                rep.defect(f"{sid}: skill {sk} is not under .claude/skills/")
    check_waves(text, byid, tree, rep)
    check_protected_edits(byid, tree, rep)
    check_path_rules(byid, rules, rep)
    check_removes(byid, tree, rep, plan_paths(slug, mode))
    check_edge_cases(text, byid, tree, rep)
    check_acceptance_paths(byid, rep)
    check_size(byid, rep)
    return byid


def plan_paths(slug, mode):
    """The plan's own files, which name what it removes: the plan on main, and in `--plan` the file checked."""
    own = {f"docs/epics/{slug}.md"} if slug else set()
    return own | ({mode} if mode and mode not in ("new", "resume") else set())


def plan_waves(text, rep):
    body = section(text, "Waves")
    if body is None:
        rep.defect("the plan has no `## Waves` section")
        return []
    waves = []
    for line in body.split("\n"):
        m = re.match(r"^- Wave [^:]+:\s*(.*)$", line)
        if not m:
            continue
        lead = re.match(r"^([A-Za-z][A-Za-z0-9]*(?:\s*(?:∥|\|\||,)\s*[A-Za-z][A-Za-z0-9]*)*)", m.group(1).strip())
        if not lead:
            rep.defect(f"Waves: `{line.strip()}` names no subtask id first (`- Wave <n>: <id> ∥ <id> ...`)")
            continue
        waves.append([w for w in re.split(r"\s*(?:∥|\|\||,)\s*", lead.group(1)) if w])
    if not any(re.match(r"^- Wave [^:]+:", ln) for ln in body.split("\n")):
        rep.defect("the `## Waves` section has no `- Wave <n>: ...` line")
    return waves


def check_waves(text, byid, tree, rep, only=None):
    tracked = tree.files
    for wave in ([only] if only is not None else plan_waves(text, rep)):
        for w in wave:
            if w not in byid:
                rep.defect(f"Waves: {w} is no subtask")
        wave = [w for w in wave if w in byid]
        for i, a in enumerate(wave):
            for b in wave[i + 1:]:
                pa, pb = byid[a].get("allowed_paths", []), byid[b].get("allowed_paths", [])
                both = sorted(f for f in tracked if covered(pa, f) and covered(pb, f))
                new = sorted({e for e in pa if not entry_dir(e) and e not in tracked and covered(pb, e)} |
                             {e for e in pb if not entry_dir(e) and e not in tracked and covered(pa, e)})
                if both or new:
                    rep.defect(f"Waves: {a} and {b} share {', '.join((both + new)[:5])}"
                               + (" ..." if len(both + new) > 5 else ""))


def protected_edit_items(s, sid, rep):
    out = []
    for item in s.get("protected_edits", []):
        m = re.match(r"^`?([^`\s:]+)`?:\s*(.*)$", item)
        if not m:
            rep.defect(f"{sid}: protected_edits `{item}` is not `<exact file path>: <what changes in it>`")
            continue
        out.append((m.group(1), m.group(2).strip()))
    return out


def check_protected_edits(byid, tree, rep):
    rows = codeowners_lines(tree)
    _PROTECTED.clear()
    want = set()
    for s in byid.values():
        for e in s.get("allowed_paths", []):
            d = entry_dir(e)
            if path_form_problem(e):
                continue
            want |= {f for f in tree.files if f.startswith(d)} if d is not None else {e}
        for item in s.get("protected_edits", []):
            m = re.match(r"^`?([^`\s:]+)`?:", item)
            if m and not path_form_problem(m.group(1)):
                want.add(m.group(1))
    classify(want)
    for sid, s in byid.items():
        edits = protected_edit_items(s, sid, rep)
        named = [p for p, _ in edits] + [e for e in s.get("allowed_paths", []) if not entry_dir(e)]
        named_protected = classify([p for p in named if not path_form_problem(p)])
        wide = []
        for e in s.get("allowed_paths", []):
            if entry_dir(e) is not None and not path_form_problem(e):
                kind = entry_kind(e, tree, rows, named_protected)
                if kind == "wide":
                    wide.append(e)
        protected_edits = classify([p for p, _ in edits if not path_form_problem(p) and not p.endswith("/")])
        for p, what in edits:
            if path_form_problem(p) or p.endswith("/") or p.endswith("/**") or "*" in p:
                rep.defect(f"{sid}: protected_edits `{p}` is not one file")
                continue
            if not what:
                rep.defect(f"{sid}: protected_edits `{p}` does not say what changes in it")
            if p in REFUSED_EDITS:
                rep.defect(f"{sid}: protected_edits `{p}` is a file the owner changes alone")
                continue
            if p.startswith(".github/workflows/") and re.search(r"\bsecrets\b", what):
                rep.defect(f"{sid}: protected_edits `{p}` adds a `secrets` reference to a workflow file")
                continue
            if p not in protected_edits:
                rep.defect(f"{sid}: protected_edits `{p}` is not a protected path")
                continue
            if not any(matches(w, p) for w in wide):
                rep.defect(f"{sid}: protected_edits `{p}` lies under no wide `dir/**` entry of {sid}")
        for w in wide:
            if not any(matches(w, p) for p, _ in edits):
                rep.note(f"WIDE_NO_PROTECTED_EDITS {sid} {w} (its protected files stay a stop at subtask-merge.md, step 5)")


def reaches(entries, folder):
    for e in entries:
        d = entry_dir(e)
        if d is None and e.startswith(folder):
            return True
        if d is not None and (d.startswith(folder) or folder.startswith(d)):
            return True
    return False


def waive_block(rule_id, reason):
    """The waiver as the plan writes it, under a subtask (two-space indent): a `waive:` block, never a flow map."""
    return f"  waive:\n    {rule_id}: {reason}\n"


def waive_hint(rule_id):
    return "the lines `" + "` and `".join(x.strip() for x in waive_block(rule_id, "<reason>").strip("\n").split("\n")) + \
        "` under the subtask"


def check_path_rules(byid, rules, rep):
    ids = {r["id"] for r in rules}
    for sid, s in byid.items():
        waive = s.get("waive", {})
        if not isinstance(waive, dict):
            rep.defect(f"{sid}: `waive` is not a map of <rule id>: <reason>")
            waive = {}
        for rid, reason in waive.items():
            if rid not in ids:
                rep.defect(f"{sid}: waive names {rid}, which is no path rule")
            elif not str(reason).strip():
                rep.defect(f"{sid}: waive {rid} has no reason")
        entries = s.get("allowed_paths", [])
        for r in rules:
            if not any(reaches(entries, f) for f in r["reaches"]):
                continue
            if r["requires"] in entries or (entry_dir(r["requires"]) is None and covered(entries, r["requires"])) or \
                    any(entry_dir(e) and entry_dir(r["requires"]) and entry_dir(r["requires"]).startswith(entry_dir(e))
                        for e in entries):
                continue
            hit = [f for f in r["reaches"] if reaches(entries, f)]
            reason = str(waive.get(r["id"], "")).strip()
            if reason:
                rep.note(f"WAIVED {sid} {r['id']}: {reason}")
            else:
                rep.defect(f"{sid}: its allowed_paths reach {', '.join(hit)} and lack {r['requires']} "
                           f"(path rule {r['id']}: {r['why']}); add it, or waive the rule: {waive_hint(r['id'])}")


def check_removes(byid, tree, rep, plan_files, names_only=False):
    for sid, s in byid.items():
        removes = s.get("removes", [])
        if not isinstance(removes, list):
            rep.defect(f"{sid}: `removes` is not a list")
            continue
        for item in removes:
            if not isinstance(item, dict) or not str(item.get("name", "")).strip() or set(item) - {"name", "kept"}:
                rep.defect(f"{sid}: a `removes` item is not `name:` with an optional `kept:` list")
                continue
            name = item["name"]
            kept = {}
            for k in item.get("kept", []) if isinstance(item.get("kept", []), list) else []:
                m = re.match(r"^`?([^`\s:]+)`?:\s*(.*)$", k)
                if not m or not m.group(2).strip():
                    rep.defect(f"{sid}: removes `{name}`: kept `{k}` is not `<file>: <why it keeps the name>`")
                    continue
                kept[m.group(1)] = m.group(2).strip()
            hits = [h for h in tree.grep(name) if h not in plan_files]
            for h in hits:
                if covered(s.get("allowed_paths", []), h):
                    where = "inside"
                elif h in kept:
                    where = "kept"
                else:
                    where = "OUTSIDE"
                    rep.defect(f"{sid}: removes `{name}`, which {h} still holds outside its allowed_paths "
                               f"(add the path, or list it under kept: with the reason)")
                if names_only:
                    rep.note(f"NAME {sid} `{name}` {where} {h}")
            for k in kept:
                if k not in hits:
                    rep.note(f"KEPT_UNUSED {sid} `{name}` {k} (holds no such name)")
            if names_only and not hits:
                rep.note(f"NAME {sid} `{name}` no hit")


def spec_edge_cases(text):
    body = section(text, "Edge cases")
    if body is None:
        return None
    items, cur = [], None
    for line in body.split("\n"):
        if line.startswith("- "):
            cur = [line[2:].strip()]
            items.append(cur)
        elif cur is not None and line.startswith(" ") and line.strip():
            cur.append(line.strip())
        elif not line.strip():
            cur = None if cur is None else cur
        else:
            cur = None
    return [" ".join(i) for i in items]


def table_rows(body):
    rows = []
    for line in body.split("\n"):
        t = line.strip()
        if t.startswith("|") and t.endswith("|"):
            cells = [c.strip() for c in t[1:-1].split("|")]
            if all(re.fullmatch(r":?-+:?", c) for c in cells):
                continue
            rows.append(cells)
    return rows


def check_edge_cases(text, byid, tree, rep):
    design = header_field(text, "Design ids")
    if design is None:
        rep.note("EDGE_CASES no `Design ids` line: no spec to check")
        return
    ids = [x.strip(" `") for x in re.split(r"[,;]", re.sub(r"\(.*?\)", "", design)) if x.strip(" `")]
    if not ids or ids[0].lower().startswith("none"):
        return
    platforms = platform_ids()
    body = section(text, "Edge cases per platform")
    if body is None:
        rep.defect("the plan links a design (Design ids) and has no `## Edge cases per platform` section")
        return
    parts = re.split(r"^### ", body, flags=re.M)
    tables = {}
    for p in parts[1:]:
        head, _, rest = p.partition("\n")
        tables[head.strip(" `")] = table_rows(rest)
    for did in ids:
        spec = tree.read(f"design/{did}/spec.md")
        if spec is None:
            rep.defect(f"Edge cases: design/{did}/spec.md is not there")
            continue
        cases = spec_edge_cases(spec)
        if not cases:
            rep.note(f"EDGE_CASES design/{did}/spec.md has no list under `## Edge cases`")
            continue
        rows = tables.get(did)
        if rows is None:
            rep.defect(f"Edge cases: no `### {did}` table for design/{did}/spec.md")
            continue
        if not rows:
            rep.defect(f"Edge cases ({did}): the `### {did}` table is empty")
            continue
        header, data = rows[0], rows[1:]
        cols = {}
        for pid in platforms:
            if pid not in header:
                rep.defect(f"Edge cases ({did}): the table has no `{pid}` column")
            else:
                cols[pid] = header.index(pid)
        used = set()
        for case in cases:
            hit = [r for r in data if r and r[0].strip("`\"' ") and case.startswith(r[0].strip("`\"' "))]
            if not hit:
                rep.defect(f"Edge cases ({did}): no row for \"{case[:60]}\"")
                continue
            if len(hit) > 1:
                rep.defect(f"Edge cases ({did}): more than one row for \"{case[:60]}\"")
            row = hit[0]
            used.add(id(row))
            for pid, i in cols.items():
                cell = row[i] if i < len(row) else ""
                reason = re.match(r"^not on this platform:\s*(.*)$", cell)
                if reason:
                    if not reason.group(1).strip():
                        rep.defect(f"Edge cases ({did}): \"{row[0]}\" on {pid}: `not on this platform` with no reason")
                    continue
                named = [x for x in re.split(r"[,\s]+", cell) if x]
                if not named:
                    rep.defect(f"Edge cases ({did}): \"{row[0]}\" has no subtask on {pid} and no reason")
                for x in named:
                    if x not in byid:
                        rep.defect(f"Edge cases ({did}): \"{row[0]}\" on {pid} names {x}, which is no subtask")
        for r in data:
            cell = r[0].strip("`\"' ") if r else ""
            covers = [c for c in cases if cell and c.startswith(cell)]
            if len(covers) > 1:
                rep.defect(f"Edge cases ({did}): the row \"{r[0]}\" matches {len(covers)} edge cases; give enough words to "
                           f"tell one from the others")
        for r in data:
            if id(r) not in used:
                rep.defect(f"Edge cases ({did}): the row \"{r[0] if r else ''}\" is no edge case of the spec")


# One reviewer reads up to this many changed files (MAX_FILES of scripts/local-review-gate.sh, which splits a larger review;
# the self-test compares the two).
ONE_REVIEW_FILES = 40
# Changed files per subtask of the epics up to 2026-12-27: 5 and 7 (route-redesign, route-completion-to-domain), 9 to 63 in the
# other six. The paths a plan names do not tell the size: the Tracking redesign named 19 files and changed 268.
FILES_PER_SUBTASK = 7


def check_size(byid, rep):
    """A report line, not a defect: a plan can only be estimated, and the split review reads a large diff too."""
    named = {e for s in byid.values() for e in s.get("allowed_paths", []) if isinstance(e, str) and not entry_dir(e)}
    files = max(len(named), FILES_PER_SUBTASK * len(byid))
    if files > ONE_REVIEW_FILES:
        rep.note(f"LARGE_DIFF about {files} changed files or more ({len(byid)} subtasks, {len(named)} files named); one "
                 f"reviewer reads {ONE_REVIEW_FILES}: split the epic, or plan its final review as a split review")


def check_acceptance_paths(byid, rep):
    for sid, s in byid.items():
        for line in s.get("acceptance", []):
            for tok in re.findall(r"`([^`\s]+)`", line):
                p = tok.split("#", 1)[0]
                if "/" not in p or p.startswith("/") or p.startswith("http") or path_form_problem(p):
                    continue
                if not covered(s.get("allowed_paths", []), p) and not covered(s.get("allowed_paths", []), p + "/"):
                    rep.note(f"ACCEPTANCE_PATH_OUTSIDE {sid} {p}")


# ---------------------------------------------------------------------------------------------------------------- ITEMS
def approval_problem(line, owner, owner_names):
    """None when an `Approved by` line has the form of plan-format.md: the owner's name (`the owner` in any case,
    owner_login, or a name of owner_names), then ` on ` or `, `, then a calendar date YYYY-MM-DD, then the end of the line
    or a reason after a space or one of : , . ; ( ), and no word of NEGATIONS anywhere. Else what is wrong."""
    neg = NEGATION.search(line)
    if neg:
        return f"holds `{neg.group(0)}`, which negates the approval"
    who = "|".join(["(?i:the owner)", re.escape(owner)] + [re.escape(n) for n in owner_names if n])
    m = re.match(r"(?:" + who + r")(?: on |, )(\d{4}-\d{2}-\d{2})(?=$|[\s:,.;()])", line)
    if not m:
        return "is not `<owner> on <YYYY-MM-DD>` or `<owner>, <YYYY-MM-DD>` (a reason may follow)"
    try:
        datetime.date.fromisoformat(m.group(1))
    except ValueError:
        return f"has {m.group(1)}, which is not a calendar date"
    return None


def item_approved(slug, tree, owner_names):
    path = f"docs/epics/{slug}.md"
    text = tree.read(path)
    if text is None:
        raise Stop(f"{path} is not on origin/main (a plan in an open PR is not approved: it waits for the owner)")
    approved = header_field(text, "Approved by")
    owner = project_get("owner_login")
    if not owner.strip():
        raise Stop("owner_login of config/workflow/project.json is empty: no Approved by line can name the owner")

    def names(name, where, flags=0):
        return re.search(r"(?<![\w-])" + re.escape(name) + r"(?![\w-])", where, flags) is not None

    if not approved or "pending" in approved.lower() or not DATE.search(approved) or not (
            names("the owner", approved, re.I) or names(owner, approved) or any(names(n, approved) for n in owner_names)):
        raise Stop(f"`Approved by` does not name the owner and a date: {approved!r} (it waits for the owner)")
    # Only refuses more than the check above (start-check-approved-by-form): its form, a calendar date, no negation.
    problem = approval_problem(approved, owner, owner_names)
    if problem:
        raise Stop(f"`Approved by` {problem}: {approved!r} (plan-format.md, \"Approved by\"; it waits for the owner)")
    branch = (header_field(text, "Integration branch") or "").strip("` ")
    if branch.split()[0:1] != [f"feature/epic/{slug}"]:
        raise Stop(f"`Integration branch` is {branch!r}, not feature/epic/{slug}")
    board = tree.read("BOARD.md") or ""
    if path in board:
        return text, "BOARD a record points to the plan"
    source = (header_field(text, "Board records") or "") + " " + (header_field(text, "Source") or "")
    records = (header_field(text, "Board records") or "").strip()
    if "BOARD.md" in source or (records and not re.match(r"^\W*none\b", records, re.I)):
        return text, "BOARD no record points to the plan; its Source or Board records names the records it resolves"
    raise Stop("no board record points to the plan, and its Source names no board record")


def item_queue():
    first = run([QUEUE, "next"])
    lines = first.stdout.split("\n")
    answer = lines[0].strip() if lines else ""
    for ln in lines[1:]:
        if ln.startswith("MAIN_RED "):
            raise Stop(f"an unacknowledged red run of main: {ln}")
        if ln.startswith("MAIN_UNKNOWN"):
            raise Unknown(f"queue.sh next: {ln}")
    if not (answer == "DONE" or re.fullmatch(r"WAIT \S+ #\S+ owner", answer)):
        raise Stop(f"queue work is open: `{answer}` (finish it first: agent-loop, section 9)")
    waiting = [x for x in run([QUEUE, "waiting"]).stdout.split("\n") if x.strip()]
    return f"QUEUE {answer}; waiting: {' '.join(waiting) if waiting else 'none'}"


def item_ruleset(slug):
    repo = run([GH, "repo", "view", "--json", "nameWithOwner", "--jq", ".nameWithOwner"]).stdout.strip()
    data = json.loads(run([GH, "api", f"repos/{repo}/rulesets"]).stdout or "[]")
    ref = f"refs/heads/feature/epic/{slug}"

    def rx(g):
        return re.compile("^" + re.escape(g).replace(r"\*\*", ".*").replace(r"\*", "[^/]*") + "$")

    bad = []
    for r in data:
        if r.get("enforcement") != "active":
            continue
        full = json.loads(run([GH, "api", f"repos/{repo}/rulesets/{r['id']}"]).stdout)
        if full.get("target") != "branch" or full.get("enforcement") != "active":
            continue
        c = full.get("conditions", {}).get("ref_name", {})
        inc, exc = c.get("include", []), c.get("exclude", [])
        hit = any(g == "~ALL" or rx(g).match(ref) for g in inc) and not any(rx(g).match(ref) for g in exc)
        kinds = [x["type"] for x in full.get("rules", []) if x["type"] in (
            "pull_request", "required_status_checks", "update", "required_linear_history", "non_fast_forward")]
        if hit and kinds:
            bad.append(f"{full['id']} {full.get('name')} {kinds}")
    if bad:
        raise Stop("a ruleset applies to feature/epic/" + slug + ": " + "; ".join(bad) + " (the owner deletes it)")
    return "RULESET none applies"


def item_running(slug):
    b = f"feature/epic/{slug}"
    local = run(["git", "branch", "--list", b]).stdout.strip()
    remote = run(["git", "ls-remote", "--heads", "origin", b]).stdout.strip()
    if local:
        return "resume", f"RUN resume ({b} exists locally: skip step 2, read the state in step 3.1)"
    if remote:
        raise Stop(f"{b} is on origin and not here (someone pushed it; the orchestrator does not guess)")
    return "new", f"RUN new ({b} does not exist)"


def start(slug):
    root = run(["git", "rev-parse", "--show-toplevel"]).stdout.strip()
    os.chdir(root)
    tree = Tree("origin/main")
    rules, owner_names, rules_line = read_plan_checks(tree)
    out = []

    def emit(item, line):
        out.append(line)
        print(f"CHECK {item} ok: {line}")

    text, board = item_approved(slug, tree, owner_names)
    emit("1.2", board)
    emit("1.3", item_queue())
    mode, run_line = item_running(slug)
    rep = Report()
    rep.note(rules_line)
    check_plan(text, slug, tree, rep, rules, mode)
    for ln in rep.lines:
        print(f"REPORT {ln}")
    if rep.defects:
        for d in rep.defects:
            print(f"DEFECT 1.4 {d}")
        raise Stop(f"1.4 the plan has {len(rep.defects)} defect(s)")
    print("CHECK 1.4 ok: the plan can be run")
    emit("1.5", item_ruleset(slug))
    emit("1.6", run_line)


def plan_only(path, names, wave=None):
    root = run(["git", "rev-parse", "--show-toplevel"]).stdout.strip()
    rel = os.path.relpath(os.path.realpath(path), os.path.realpath(root))
    os.chdir(root)
    text = Path(rel).read_text(encoding="utf-8")
    slug = (header_field(text, "Slug") or "").split()[0:1]
    slug = slug[0].strip("`") if slug else ""
    tree = Tree(None)
    rules, _, rules_line = read_plan_checks(tree)
    rep = Report()
    rep.note(rules_line)
    if wave is not None:
        byid = {s.get("id"): s for s in plan_yaml(text)}
        check_waves(text, byid, tree, rep, wave)
    else:
        byid = check_plan(text, slug, tree, rep, rules, rel)
    if names:
        rep.lines = [ln for ln in rep.lines if not ln.startswith("KEPT_UNUSED")]
        rep2 = Report()
        check_removes(byid, tree, rep2, plan_paths(slug, rel), names_only=True)
        rep.lines += rep2.lines
    for ln in rep.lines:
        print(f"REPORT {ln}")
    for d in rep.defects:
        print(f"DEFECT {d}")
    if rep.defects:
        raise Stop(f"the plan has {len(rep.defects)} defect(s)")


def acceptance(path, sid):
    """The read-only mode: the plan's slug, one subtask's branch and its acceptance items, read with the plan parser.
    It reads the one file it is given (no git, no settings); scripts/local-review-gate.sh reads its output."""
    try:
        text = Path(path).read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as e:
        raise Stop(f"the plan {path} cannot be read: {type(e).__name__}")
    slug = (header_field(text, "Slug") or "").split()[0:1]
    slug = slug[0].strip("`") if slug else ""
    if not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", slug):
        raise Stop("the plan has no `Slug` header in its form")
    subtasks = plan_yaml(text)

    def one(i):
        found = [s for s in subtasks if s.get("id") == i]
        if not found:
            raise Stop(f"the plan names no subtask {i}")
        if len(found) > 1:
            raise Stop(f"the plan names the subtask {i} {len(found)} times")
        b = found[0].get("branch")
        if not isinstance(b, str) or not re.fullmatch(r"(feature|bugfix|chore)/" + re.escape(slug) + r"-[a-z0-9][a-z0-9-]*", b):
            raise Stop(f"{i}: branch {b!r} is not <feature|bugfix|chore>/{slug}-<subtask-slug>")
        return found[0], b

    def gate_with(s):
        g = s.get("gate_with", [])
        if not isinstance(g, list) or any(not isinstance(x, str) for x in g):
            raise Stop(f"{s.get('id')}: `gate_with` is not a list of ids")
        return g

    s, branch = one(sid)
    items = s.get("acceptance")
    if not isinstance(items, list) or not items:
        raise Stop(f"{sid}: no `acceptance` list")
    if any(not isinstance(i, str) or not i.strip() or "\n" in i for i in items):
        raise Stop(f"{sid}: an acceptance item is empty")
    # Every other member of its integration unit: the transitive closure over gate_with in both directions (a subtask's
    # gate_with lists it, or it lists the subtask), so a chain S1 -> S3 -> S2 makes S1 and S2 members of one unit.
    partners, todo = [], [sid]
    while todo:
        cur = todo.pop(0)
        cur_s = one(cur)[0]
        for p in gate_with(cur_s) + [o.get("id") for o in subtasks if cur in gate_with(o)]:
            if p != sid and p not in partners:
                partners.append(p)
                todo.append(p)
    lines = [f"GATE_WITH {p} {one(p)[1]}" for p in partners]
    print(f"SLUG {slug}")
    print(f"BRANCH {branch}")
    for i in items:
        print(f"ACCEPTANCE {i}")
    for ln in lines:
        print(ln)


def main(argv):
    try:
        if len(argv) == 1 and argv[0] == "--self-test":
            return self_test()
        if argv[:1] == ["--acceptance"]:
            if len(argv) != 3 or not re.fullmatch(r"[A-Za-z0-9_-]+", argv[2]):
                print(USAGE, file=sys.stderr)
                return 2
            acceptance(argv[1], argv[2])
            print("START_CHECK ok")
            return 0
        if argv[:1] == ["--plan"] and len(argv) in (2, 3) and (len(argv) == 2 or argv[2] == "--names"):
            plan_only(argv[1], len(argv) == 3)
        elif argv[:1] == ["--plan"] and len(argv) == 4 and argv[2] == "--wave" and argv[3].strip():
            plan_only(argv[1], False, [w for w in re.split(r"\s*,\s*", argv[3].strip()) if w])
        elif len(argv) == 1 and re.fullmatch(r"[a-z0-9][a-z0-9-]*", argv[0]):
            start(argv[0])
        else:
            print(USAGE, file=sys.stderr)
            return 2
    except Stop as e:
        print(f"START_CHECK STOP {e}")
        return 1
    except Unknown as e:
        print(f"START_CHECK UNKNOWN {e}")
        return 4
    except Exception as e:  # a case the checks do not foresee: never a pass, never a bare traceback
        print(f"START_CHECK UNKNOWN internal error: {type(e).__name__}: {e}")
        return 4
    print("START_CHECK ok")
    return 0


# ---------------------------------------------------------------------------------------------------------------- SELF-TEST
# A scratch repository with a plan, a spec, a CODEOWNERS, skills, a fake queue and a fake gh; each case changes one thing
# and names the line it expects. The plan's platform columns are the ids of this project's settings, copied in.

BASE_PLAN = """# Epic: demo

- **Slug:** demo
- **Integration branch:** feature/epic/demo
- **Approved by:** the owner on 2026-12-20
- **Design ids:** demo
- **Board records:** `demo-record`

## Subtasks

```yaml
- id: S1
  title: Add the rule
  branch: chore/demo-shared
  skills: [skill-a]
  depends_on: []
  gate_with: []
  duties: []
  allowed_paths:
    - lib/src/main/Rule.txt
    - dump/**
  ui_risk: none
  acceptance:
    - The rule holds; see `lib/src/main/Rule.txt`.
  tier2: none, a demo

- id: S2
  title: Use the rule on one platform
  branch: chore/demo-one
  skills: [skill-a]
  depends_on: [S1]
  allowed_paths:
    - app-one/**
  ui_risk: none
  removes:
    - name: "Old Label"
  acceptance:
    - The label is gone.
  tier2: none, a demo

- id: S3
  title: Use the rule on the other platform
  branch: chore/demo-two
  skills: [skill-a]
  depends_on: [S1]
  allowed_paths:
    - app-two/**
  ui_risk: none
  acceptance:
    - The same.
  tier2: none, a demo
```

## Waves

- Wave 1: S1
- Wave 2: S2 ∥ S3   (disjoint: two apps)

## Edge cases per platform

### demo
{EDGE}
"""

SPEC = """# Demo

## Edge cases

- Large text: the panel scrolls.
- Dark theme (both platforms): the pin keeps its color,
  in every state.

## Next
"""

CODEOWNERS = """# demo
/conf/ @owner
/tools/guard.sh @owner
/.github/ @owner
"""


def edge_table(pids, rows):
    head = "| Edge case | " + " | ".join(pids) + " |\n|---|" + "---|" * len(pids) + "\n"
    return head + "".join("| " + r[0] + " | " + " | ".join(r[1:]) + " |\n" for r in rows)


def self_test():
    pids = platform_ids()
    if len(pids) < 2:
        print("self-test needs two platform ids in the settings")
        return 1
    p1, p2 = pids[0], pids[1]
    good_edges = [["Large text", "S2", "S3"], ["Dark theme", "S2", "S3"]]
    tmp = tempfile.mkdtemp(prefix="start-check-")
    try:
        return _self_test(tmp, pids, p1, p2, good_edges)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def _self_test(tmp, pids, p1, p2, good_edges):
    repo, bare = os.path.join(tmp, "repo"), os.path.join(tmp, "origin.git")
    real_root = run(["git", "rev-parse", "--show-toplevel"], cwd=str(HERE)).stdout.strip()

    def w(rel, text, mode=None):
        p = Path(repo) / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8")
        if mode:
            p.chmod(mode)

    run(["git", "init", "-q", "-b", "main", repo])
    run(["git", "init", "-q", "--bare", bare])
    for rel in ("lib/src/main/Rule.txt", "app-one/View.txt", "app-two/View.txt", "dump/api.txt", "tools/guard.sh",
                "tools/open/a.txt", "conf/x.json", ".github/workflows/ci.yml", ".claude/skills/skill-a/SKILL.md"):
        w(rel, "x\n")
    w("app-one/View.txt", "Old Label\n")
    w(".github/CODEOWNERS", CODEOWNERS)
    w("design/demo/spec.md", SPEC)
    w("BOARD.md", "# Board\n")
    w("config/workflow/project.json", (Path(real_root) / "config/workflow/project.json").read_text(encoding="utf-8"))
    w("config/workflow/plan-checks.json", json.dumps({"path_rules": [{"id": "dump-rule", "reaches": ["lib/src/main/"],
                                                                      "requires": "dump/**", "why": "the dump"}]}))
    w("docs/epics/demo.md", BASE_PLAN.replace("{EDGE}", edge_table(pids, good_edges)))
    for cmd in (["git", "-C", repo, "add", "-A"], ["git", "-C", repo, "-c", "user.name=t", "-c", "user.email=t@t",
                                                    "commit", "-q", "-m", "base"],
                ["git", "-C", repo, "remote", "add", "origin", bare], ["git", "-C", repo, "push", "-q", "origin", "main"]):
        run(cmd)
    fake_q = os.path.join(tmp, "queue.sh")
    Path(fake_q).write_text('#!/bin/sh\ncase "$1" in next) cat "$FAKE_Q_NEXT";; waiting) echo waiting-one;; esac\n')
    Path(fake_q).chmod(0o755)
    fake_gh = os.path.join(tmp, "gh")
    Path(fake_gh).write_text('#!/bin/sh\ncase "$*" in "repo view"*) echo o/r;; "api repos/o/r/rulesets") cat "$FAKE_GH_LIST";;'
                             ' "api repos/o/r/rulesets/"*) cat "$FAKE_GH_ONE";; esac\n')
    Path(fake_gh).chmod(0o755)
    qn, gl, go = (os.path.join(tmp, n) for n in ("q-next", "gh-list", "gh-one"))
    env_base = dict(os.environ, START_CHECK_QUEUE=fake_q, START_CHECK_GH=fake_gh, FAKE_Q_NEXT=qn, FAKE_GH_LIST=gl,
                    FAKE_GH_ONE=go, START_CHECK_CLASSIFIER=CLASSIFIER, START_CHECK_CONFIG=CONFIG)
    script = str(HERE / "start-check.sh")
    fake_config = os.path.join(tmp, "config.sh")
    Path(fake_config).write_text(f'#!/bin/sh\nif [ "$*" = "--get owner_login" ]; then echo ""; exit 0; fi\nexec "{CONFIG}" "$@"\n')
    Path(fake_config).chmod(0o755)
    failures = []

    def setup(queue="WAIT x #- owner\n", rulesets="[]", one="{}"):
        Path(qn).write_text(queue)
        Path(gl).write_text(rulesets)
        Path(go).write_text(one)

    def case(name, plan_change, want_exit, want, mode="plan", queue="WAIT x #- owner\n", rulesets="[]", one="{}",
             files=None, extra_args=(), drop_checks=False, bad_checks=None, config=None, owner_names=None,
             unwanted=()):
        setup(queue, rulesets, one)
        text = BASE_PLAN.replace("{EDGE}", edge_table(pids, good_edges))
        text = plan_change(text) if plan_change else text
        pc = Path(repo) / PLAN_CHECKS
        saved = pc.read_text()
        if owner_names is not None:
            bad_checks = json.dumps(dict(json.loads(saved), owner_names=owner_names))
        if drop_checks:
            pc.unlink()
        if bad_checks is not None:
            pc.write_text(bad_checks)
        changed = []
        for rel, content in (files or {}).items():
            changed.append(rel)
            w(rel, content)
        planfile = os.path.join(repo, "docs/epics/demo-draft.md")
        if mode == "plan":
            Path(planfile).write_text(text)
            cmd = [script, "--plan", planfile] + list(extra_args)
        else:
            run(["git", "-C", repo, "add", "-A"])
            run(["git", "-C", repo, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "--allow-empty", "-m",
                 name])
            Path(repo, "docs/epics/demo.md").write_text(text)
            run(["git", "-C", repo, "add", "-A"])
            run(["git", "-C", repo, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "--allow-empty", "-m",
                 name + " plan"])
            run(["git", "-C", repo, "push", "-q", "origin", "HEAD:main"])
            run(["git", "-C", repo, "fetch", "-q", "origin"])
            cmd = [script, "demo"]
        env = dict(env_base, START_CHECK_CONFIG=config) if config else env_base
        p = subprocess.run(cmd, capture_output=True, text=True, cwd=repo, env=env)
        out = p.stdout + p.stderr
        ok = p.returncode == want_exit and all(x in out for x in want) and not any(x in out for x in unwanted)
        if not ok:
            failures.append(f"FAIL {name}: exit {p.returncode} (want {want_exit}), want {want}, not {unwanted}\n{out}")
        if mode == "plan":
            Path(planfile).unlink()
        for rel in changed:
            run(["git", "-C", repo, "checkout", "-q", "--", rel], check=False)
            if not run(["git", "-C", repo, "ls-files", "--error-unmatch", rel], check=False).returncode == 0:
                (Path(repo) / rel).unlink()
        if pc.is_dir():
            shutil.rmtree(pc)
        if drop_checks or bad_checks is not None:
            pc.write_text(saved)
        print(("ok   " if ok else "FAIL ") + name)

    sub = lambda a, b: (lambda t: t.replace(a, b, 1))
    case("a valid plan passes", None, 0, ["START_CHECK ok", "REPORT path rules: dump-rule"])
    case("yaml outside the subset is a stop", sub("  depends_on: []\n  gate_with: []", "  depends_on: {a: b}\n"
                                                  "  gate_with: []"), 1, ["flow map"])
    case("a duplicate id", sub("- id: S3", "- id: S2"), 1, ["id S2 twice"])
    case("an unknown depends_on", sub("depends_on: [S1]", "depends_on: [S9]"), 1, ["names S9"])
    case("a cycle", sub("  depends_on: []\n  gate_with: []", "  depends_on: [S2]\n  gate_with: []"), 1, ["cycle"])
    case("a missing tier2", sub("  tier2: none, a demo\n\n- id: S2", "\n- id: S2"), 1, ["S1: no `tier2`"])
    case("a branch in another form", sub("chore/demo-two", "docs/demo-two"), 1, ["branch `docs/demo-two`"])
    case("a branch with no prefix", sub("chore/demo-two", "main-x"), 1, ["is not <feature"])
    run(["git", "-C", repo, "branch", "chore/demo-old"])
    case("a branch that exists locally", sub("chore/demo-two", "chore/demo-old"), 1, ["chore/demo-old exists locally"])
    case("a glob in another form", sub("    - app-two/**", "    - app-two/*.txt"), 1, ["a glob in another form"])
    case("a directory not written dir/**", sub("    - app-two/**", "    - app-two/"), 1, ["not written `dir/**`"])
    case("a path that starts with -", sub("    - app-two/**", "    - -app-two/**"), 1, ["not a repository path"])
    case("a block scalar", sub("  tier2: none, a demo\n\n- id: S2", "  tier2: |\n    none\n\n- id: S2"), 1,
         ["a block scalar"])
    case("a key twice in a map", sub("    - lib/src/main/Rule.txt\n    - dump/**\n", "    - lib/src/main/Rule.txt\n  waive:\n"
                                     "    dump-rule: a\n    dump-rule: b\n"), 1, ["`dump-rule` twice"])
    case("a path with a . part", sub("    - app-two/**", "    - ./app-two/**"), 1, ["a `.` path part"])
    case("a wave line with no id first", sub("- Wave 2: S2 ∥ S3", "- Wave 2: (S2 and S3)"), 1, ["names no subtask id first"])
    case("a Waves section with no wave line", sub("- Wave 1: S1\n- Wave 2: S2 ∥ S3   (disjoint: two apps)\n", "S1, then S2 and S3\n"),
         1, ["has no `- Wave <n>: ...` line"])
    case("an empty edge-case table", lambda t: t.replace(edge_table(pids, good_edges), ""), 1, ["table is empty"])
    case("a path with ..", sub("    - app-two/**", "    - app-two/../x"), 1, ["`..`"])
    case("a path under .git", sub("    - app-two/**", "    - .git/config"), 1, ["under .git"])
    case("no ui_risk is a report line", sub("  ui_risk: none\n  acceptance:\n    - The same.", "  acceptance:\n"
                                            "    - The same."), 0, ["NO_UI_RISK S3"])
    case("an unknown skill", sub("skills: [skill-a]", "skills: [skill-z]"), 1, ["skill skill-z"])
    case("overlapping paths in a wave", sub("    - app-two/**", "    - app-two/**\n    - app-one/View.txt"), 1,
         ["S2 and S3 share app-one/View.txt"])
    case("--wave checks the set it is given", sub("    - app-two/**", "    - app-two/**\n    - lib/src/main/Rule.txt"), 1,
         ["S1 and S3 share lib/src/main/Rule.txt"], extra_args=("--wave", "S1,S3"))
    case("--wave with an id that is no subtask", None, 1, ["Waves: S9 is no subtask"], extra_args=("--wave", "S1,S9"))
    case("a new path both name in a wave", sub("    - app-two/**", "    - app-two/**\n    - app-one/New.txt"), 1,
         ["S2 and S3 share app-one/New.txt"])
    wide = "    - app-two/**\n    - tools/**\n  protected_edits:\n"
    case("protected_edits under a wide entry passes", sub("    - app-two/**\n", wide + "    - tools/guard.sh: a line\n"),
         0, ["START_CHECK ok"])
    case("a wide entry with no protected_edits is a report line", sub("    - app-two/**\n", "    - app-two/**\n"
                                                                      "    - tools/**\n"), 0,
         ["WIDE_NO_PROTECTED_EDITS S3 tools/**"])
    case("a narrow entry is no wide one", sub("    - app-two/**\n", "    - app-two/**\n    - conf/**\n"), 0,
         ["START_CHECK ok"])
    case("protected_edits of a directory", sub("    - app-two/**\n", wide + "    - tools/open/: a line\n"), 1,
         ["is not one file"])
    case("protected_edits of an unprotected file", sub("    - app-two/**\n", wide + "    - tools/open/a.txt: a line\n"),
         1, ["is not a protected path"])
    case("protected_edits under no wide entry", sub("    - app-two/**\n", "    - app-two/**\n  protected_edits:\n"
                                                    "    - tools/guard.sh: a line\n"), 1, ["under no wide"])
    case("protected_edits of the settings", sub("    - app-two/**\n", "    - app-two/**\n    - .claude/**\n"
                                                "  protected_edits:\n    - .claude/settings.json: x\n"), 1,
         ["the owner changes alone"])
    case("protected_edits of pr-review.yml", sub("    - app-two/**\n", "    - app-two/**\n    - .github/**\n"
                                                 "  protected_edits:\n    - .github/workflows/pr-review.yml: x\n"), 1,
         ["the owner changes alone"])
    case("protected_edits adding secrets", sub("    - app-two/**\n", "    - app-two/**\n    - .github/**\n"
                                               "  protected_edits:\n    - .github/workflows/ci.yml: reads secrets.TOKEN\n"),
         1, ["adds a `secrets` reference"])
    case("a path rule flags a missing path", sub("    - lib/src/main/Rule.txt\n    - dump/**\n",
                                                 "    - lib/src/main/Rule.txt\n"), 1, ["lack dump/**", "dump-rule"])
    case("a path rule waived with a reason", sub("    - lib/src/main/Rule.txt\n    - dump/**\n",
                                                 "    - lib/src/main/Rule.txt\n  waive:\n    dump-rule: adds nothing\n"), 0,
         ["REPORT WAIVED S1 dump-rule: adds nothing"])
    case("the waiver the hint names passes", sub("    - lib/src/main/Rule.txt\n    - dump/**\n",
                                                 "    - lib/src/main/Rule.txt\n" + waive_block("dump-rule", "adds nothing")), 0,
         ["REPORT WAIVED S1 dump-rule: adds nothing"])
    case("the hint names the block form", sub("    - lib/src/main/Rule.txt\n    - dump/**\n", "    - lib/src/main/Rule.txt\n"), 1,
         ["waive the rule: the lines `waive:` and `dump-rule: <reason>` under the subtask"])
    case("a waiver with no reason", sub("    - lib/src/main/Rule.txt\n    - dump/**\n",
                                        "    - lib/src/main/Rule.txt\n  waive:\n    dump-rule: \"\"\n"), 1,
         ["waive dump-rule has no reason"])
    case("a waiver of an unknown rule", sub("  ui_risk: none\n  removes:", "  waive:\n    no-rule: x\n  ui_risk: none\n"
                                            "  removes:"), 1, ["no-rule, which is no path rule"])
    case("a subtask outside the rule's folders is not flagged", sub("    - app-two/**\n", "    - app-two/**\n"
                                                                    "    - lib/src/test/**\n"), 0, ["START_CHECK ok"])
    case("a missing plan-checks.json passes", sub("    - dump/**\n", ""), 0,
         ["path rules: not configured"], drop_checks=True)
    case("a plan-checks.json that cannot be read is a stop", None, 1, ["is there and cannot be read"], drop_checks=True,
         files={str(PLAN_CHECKS) + "/x": "a directory in its place\n"})
    case("an invalid plan-checks.json is a stop", None, 1, ["plan-checks.json"], bad_checks='{"path_rules": [{"id": 1}]}')
    case("a removed name a test outside the paths holds", None, 1, ["removes `Old Label`, which app-two/Test.txt"],
         files={"app-two/Test.txt": "Old Label\n"}, extra_args=())
    case("a removed name outside the paths", sub("    - app-one/**\n", "    - app-one/Main.txt\n"), 1,
         ["app-one/View.txt still holds"])
    case("a removed name listed under kept", sub('    - name: "Old Label"\n', '    - name: "Old Label"\n      kept:\n'
                                                 '        - app-two/Test.txt: a test of the old screen\n'), 0,
         ["START_CHECK ok"], files={"app-two/Test.txt": "Old Label\n"})
    case("--names lists the files per name", None, 0, ["NAME S2 `Old Label` inside app-one/View.txt"],
         extra_args=("--names",))
    case("an edge case one platform covers is a stop", lambda t: t.replace(
        edge_table(pids, good_edges), edge_table(pids, [["Large text", "S2", ""], ["Dark theme", "S2", "S3"]])), 1,
        [f"\"Large text\" has no subtask on {p2}"])
    case("an edge case not on a platform with a reason", lambda t: t.replace(
        edge_table(pids, good_edges), edge_table(pids, [["Large text", "S2", "not on this platform: the design says so"],
                                                        ["Dark theme", "S2", "S3"]])), 0, ["START_CHECK ok"])
    case("a row that matches two edge cases", lambda t: t.replace(edge_table(pids, good_edges), edge_table(
        pids, [["Dark", "S2", "S3"]])), 1, ["the row \"Dark\" matches 2 edge cases"],
        files={"design/demo/spec.md": SPEC.replace("- Large text:", "- Dark large text:")})
    case("a missing edge-case row", lambda t: t.replace(edge_table(pids, good_edges),
                                                        edge_table(pids, [["Large text", "S2", "S3"]])), 1,
         ["no row for \"Dark theme"])
    case("an edge case naming an unknown subtask", lambda t: t.replace(
        edge_table(pids, good_edges), edge_table(pids, [["Large text", "S2", "S9"], ["Dark theme", "S2", "S3"]])), 1,
        ["names S9"])
    case("an acceptance path outside is a report line", sub("    - The same.", "    - Like `app-one/View.txt`."), 0,
         ["REPORT ACCEPTANCE_PATH_OUTSIDE S3 app-one/View.txt"])

    def named_files(count):  # S1 names one more
        paths = "".join(f"    - app-two/New{n}.txt\n" for n in range(count - 1))
        return sub("    - app-two/**\n", "    - app-two/**\n" + paths)

    def three_more(text):
        s3 = text[text.index("- id: S3"):text.index("```\n\n## Waves")]
        more = "".join("\n" + s3.replace("S3", f"S{n}").replace("demo-two", f"demo-part-{n}").replace("app-two/", f"part-{n}/")
                       for n in (4, 5, 6))
        return text.replace(s3, s3 + more).replace("S2 ∥ S3 ", "S2 ∥ S3 ∥ S4 ∥ S5 ∥ S6 ")

    case("as many named files as one reviewer reads get no warning", named_files(ONE_REVIEW_FILES), 0, ["START_CHECK ok"],
         unwanted=["LARGE_DIFF"])
    case("more named files are a report line", named_files(ONE_REVIEW_FILES + 1), 0,
         ["REPORT LARGE_DIFF about 41 changed files or more (3 subtasks, 41 files named)"])
    case("six subtasks are a report line", three_more, 0,
         ["REPORT LARGE_DIFF about 42 changed files or more (6 subtasks, 1 files named)"])
    limit = re.search(r"^MAX_FILES, MAX_LINES = (\d+), \d+$",
                      (Path(real_root) / "scripts/local-review-gate.sh").read_text(encoding="utf-8"), re.M)
    same = limit is not None and int(limit[1]) == ONE_REVIEW_FILES
    print(("ok   " if same else "FAIL ") + "the limit of one review is the split review's")
    if not same:
        failures.append("FAIL ONE_REVIEW_FILES is not MAX_FILES of scripts/local-review-gate.sh")
    # the read-only mode --acceptance (scripts/local-review-gate.sh reads it)
    def acc(name, plan_change, args, want_exit, want, exact=None):
        text = BASE_PLAN.replace("{EDGE}", edge_table(pids, good_edges))
        text = plan_change(text) if plan_change else text
        planfile = os.path.join(tmp, "acc-plan.md")
        Path(planfile).write_text(text)
        argv = [a.replace("@PLAN@", planfile) for a in args]
        p = subprocess.run([script, "--acceptance"] + argv, capture_output=True, text=True, cwd=repo, env=env_base)
        out = p.stdout + p.stderr
        ok = p.returncode == want_exit and all(x in out for x in want) and (exact is None or p.stdout == exact)
        if not ok:
            failures.append(f"FAIL {name}: exit {p.returncode} (want {want_exit}), want {want}\n{out}")
        Path(planfile).unlink()
        print(("ok   " if ok else "FAIL ") + name)

    acc("--acceptance prints the slug, the branch and the items", None, ["@PLAN@", "S2"], 0, [],
        exact="SLUG demo\nBRANCH chore/demo-one\nACCEPTANCE The label is gone.\nSTART_CHECK ok\n")
    acc("--acceptance: a subtask the plan does not name", None, ["@PLAN@", "S9"], 1, ["names no subtask S9"])
    acc("--acceptance: a missing plan file", None, [os.path.join(tmp, "none.md"), "S2"], 1, ["cannot be read"])
    acc("--acceptance: two yaml blocks", lambda t: t + "\n```yaml\n- id: S4\n```\n", ["@PLAN@", "S2"], 1, ["2 ```yaml blocks"])
    acc("--acceptance: yaml outside the subset", sub("  depends_on: [S1]\n  allowed_paths:\n    - app-one/**",
                                                     "  depends_on: {a: b}\n  allowed_paths:\n    - app-one/**"),
        ["@PLAN@", "S2"], 1, ["flow map"])
    acc("--acceptance: no acceptance", sub("  acceptance:\n    - The label is gone.\n", ""), ["@PLAN@", "S2"], 1,
        ["S2: no `acceptance` list"])
    acc("--acceptance: an empty branch", sub("  branch: chore/demo-one\n", "  branch: \"\"\n"), ["@PLAN@", "S2"], 1,
        ["S2: branch ''"])
    acc("--acceptance: no Slug header", sub("- **Slug:** demo\n", ""), ["@PLAN@", "S2"], 1, ["no `Slug` header"])
    acc("--acceptance: an id twice", sub("- id: S3", "- id: S2"), ["@PLAN@", "S2"], 1, ["names the subtask S2 2 times"])
    gw = sub("  depends_on: [S1]\n  allowed_paths:\n    - app-one/**", "  depends_on: [S1]\n  gate_with: [S3]\n  allowed_paths:\n"
                                                                     "    - app-one/**")
    acc("--acceptance: a partner the subtask's gate_with lists", gw, ["@PLAN@", "S2"], 0, [],
        exact="SLUG demo\nBRANCH chore/demo-one\nACCEPTANCE The label is gone.\nGATE_WITH S3 chore/demo-two\nSTART_CHECK ok\n")
    acc("--acceptance: a partner whose gate_with lists the subtask", gw, ["@PLAN@", "S3"], 0, [],
        exact="SLUG demo\nBRANCH chore/demo-two\nACCEPTANCE The same.\nGATE_WITH S2 chore/demo-one\nSTART_CHECK ok\n")
    chain = lambda t: t.replace("  gate_with: []", "  gate_with: [S3]", 1).replace(
        "  depends_on: [S1]\n  allowed_paths:\n    - app-two/**", "  depends_on: [S1]\n  gate_with: [S2]\n  allowed_paths:\n"
                                                                 "    - app-two/**", 1)
    acc("--acceptance: a chain S1 -> S3 -> S2 is one unit", chain, ["@PLAN@", "S2"], 0, [],
        exact="SLUG demo\nBRANCH chore/demo-one\nACCEPTANCE The label is gone.\nGATE_WITH S3 chore/demo-two\n"
              "GATE_WITH S1 chore/demo-shared\nSTART_CHECK ok\n")
    acc("--acceptance: a gate_with id that is no subtask", sub("gate_with: []", "gate_with: [S9]"), ["@PLAN@", "S1"], 1,
        ["names no subtask S9"])
    acc("--acceptance: a usage error", None, ["@PLAN@"], 2, ["usage:"])
    acc("--acceptance: an id not in its form", None, ["@PLAN@", "S 2"], 2, ["usage:"])
    # The form of the `Approved by` line, on the function alone (approval_problem; the start cases below run it whole).
    for line, want in (
            ("the owner on 2026-12-20", None), ("The owner on 2026-12-20", None), ("demo-owner on 2026-12-20", None),
            ("Demo Person, 2026-12-20 (with D1 to D9 as written)", None),
            ("the owner, 2026-12-17, by merging the PR that adds this plan (`/docs/epics/` is a protected path).", None),
            ("the owner on 2026-12-20: D1 to D9 as written", None), ("the owner on 2026-12-20; no changes needed", None),
            ("the owner on 2026-12-20, notes below and nothing else", None),
            ("the owner on 2026-12-20, yetis and tobedone", None), ("the owner on 2028-02-29", None),
            ("to be approved by the owner on 2026-12-20", "negates"), ("not the owner, 2026-12-20", "negates"),
            ("the owner, 2026-12-20, not yet", "negates"), ("the owner on 2026-12-20, NOT for S3", "negates"),
            ("the owner on 2026-12-20, until the answers come", "negates"),
            ("the owner on 2026-12-20 (approval withdrawn)", "negates"), ("the owner on 2026-12-20; to be confirmed", "negates"),
            ("the owner on 2026-12-20, he hasn't read S3", "negates"), ("the owner on 2026-12-20, he won\u2019t", "negates"),
            ("the owner on 2026-12-20, without S3", "negates"), ("the owner on 2026-12-20, denied", "negates"),
            ("the owner, 2026-12-20, not-yet", "negates"), ("Demo Person has not approved it, 2026-12-20", "negates"),
            ("the owner 2026-12-20", "is not `<owner>"), ("the owner,2026-12-20", "is not `<owner>"),
            ("the ownership group on 2026-12-20", "is not `<owner>"), ("someone else on 2026-12-20", "is not `<owner>"),
            ("Demo-Person on 2026-12-20", "is not `<owner>"), ("the owner on 2026-12-200", "is not `<owner>"),
            ("the owner on 2026-12-20x", "is not `<owner>"),
            ("the owner on 2026-02-30", "not a calendar date"), ("the owner on 2026-13-45", "not a calendar date")):
        got = approval_problem(line, "demo-owner", ["Demo Person"])
        ok = got is None if want is None else (got is not None and want in got)
        if not ok:
            failures.append(f"FAIL Approved by {line!r}: got {got!r}, want {want or 'passes'}")
        print(("ok   " if ok else "FAIL ") + f"Approved by {line!r}: " + ("passes" if want is None else want))
    # the start check
    case("start: all items pass", None, 0, ["CHECK 1.2 ok", "CHECK 1.3 ok: QUEUE WAIT x #- owner; waiting: waiting-one",
                                            "CHECK 1.4 ok", "CHECK 1.5 ok", "CHECK 1.6 ok: RUN new", "START_CHECK ok"],
         mode="start")
    case("start: Board records `none.` names no record", lambda t: t.replace("- **Board records:** `demo-record`",
                                                                             "- **Board records:** none."), 1,
         ["no board record points to the plan"], mode="start")
    case("start: `the owner` inside another word is no owner", sub("the owner on 2026-12-20", "the ownership group on 2026-12-20"),
         1, ["does not name the owner"], mode="start")
    case("start: an empty owner_login is a stop", None, 1, ["owner_login of config/workflow/project.json is empty"],
         mode="start", config=fake_config)
    case("start: a pending approval", sub("the owner on 2026-12-20", "pending"), 1, ["waits for the owner"], mode="start")
    # The form of the line (start-check-approved-by-form): a negated line, a date that is no calendar date and a line
    # without the form are stops; a reason after the date passes.
    case("start: a negated approval", sub("the owner on 2026-12-20", "to be approved by the owner on 2026-12-20"), 1,
         ["negates the approval", "waits for the owner"], mode="start")
    case("start: a negation after the date", sub("the owner on 2026-12-20", "the owner, 2026-12-20, not yet"), 1,
         ["negates the approval"], mode="start")
    case("start: a date that is no calendar date", sub("the owner on 2026-12-20", "the owner on 2026-02-30"), 1,
         ["is not a calendar date"], mode="start")
    case("start: the owner's name without `on` or a comma", sub("the owner on 2026-12-20", "the owner 2026-12-20"), 1,
         ["is not `<owner> on <YYYY-MM-DD>`"], mode="start")
    case("start: a reason after the date passes",
         sub("the owner on 2026-12-20", "the owner, 2026-12-20, by merging the PR that adds this plan (notes below)."), 0,
         ["CHECK 1.2 ok", "START_CHECK ok"], mode="start")
    case("start: a name of owner_names passes",
         sub("the owner on 2026-12-20", "Demo Person on 2026-12-20: D1 as written"), 0, ["START_CHECK ok"], mode="start",
         owner_names=["Demo Person"])
    case("start: queue work open", None, 1, ["queue work is open: `BUILD x`"], mode="start", queue="BUILD x\n")
    case("start: a red run of main", None, 1, ["unacknowledged red run"], mode="start",
         queue="WAIT x #- owner\nMAIN_RED 1 abc #1 failure\n")
    rs = '[{"id": 7, "enforcement": "active"}]'
    one = ('{"id": 7, "name": "epics", "target": "branch", "enforcement": "active", "conditions": {"ref_name": '
           '{"include": ["refs/heads/feature/epic/**"], "exclude": []}}, "rules": [{"type": "pull_request"}]}')
    case("start: a ruleset applies", None, 1, ["a ruleset applies"], mode="start", rulesets=rs, one=one)
    case("start: a ruleset elsewhere", None, 0, ["CHECK 1.5 ok"], mode="start", rulesets=rs,
         one=one.replace("feature/epic/**", "release/**"))
    run(["git", "-C", repo, "push", "-q", "origin", "main:refs/heads/feature/epic/demo"])
    case("start: the epic branch only on origin", None, 1, ["is on origin and not here"], mode="start")
    run(["git", "-C", repo, "branch", "feature/epic/demo", "origin/main"])
    case("start: a local epic branch is a resume", None, 0, ["RUN resume"], mode="start")
    if failures:
        print("\n".join(failures))
        print(f"start-check self-test: {len(failures)} failed")
        return 1
    print("start-check self-test: all passed")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
