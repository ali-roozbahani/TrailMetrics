#!/usr/bin/env python3
"""Checks the links between the roadmap, the designs, the board records and the epic plans, both ways.

Run through scripts/check-roadmap-links.sh (the entry point). Standard library only.

  check-roadmap-links.sh              check the tree (exit 0 = OK, 1 = a link is missing or points to nothing, or a source
                                      cannot be read; 2 = usage or an internal error)
  check-roadmap-links.sh --self-test  run the cases in scripts/check-roadmap-links-fixtures/
  --root <dir>                        check another tree (used by the fixtures); default: repo root

The sources (docs/roadmap.md, "How the links work"; pr-workflow board.md; epic-orchestration plan-format.md;
design-folder, "A delivery for a roadmap step"):
  - docs/roadmap.md: each step `### <P|W><n> ...`, its `Design:` line (the design ids as `design/<id>/`), its `Board:` line
    (its board records and its epic, in backticks) and its definition-of-done lines (`- [ ]`, `- [x]`). A step is ticked when
    it has such lines and every one is `- [x]` (owner decision of 2026-12-16). A box in another form in a step (indented,
    another bullet, at the end of a bullet line) is a problem, because it is not read.
  - BOARD.md, read with check-board.py's parser: the link fields Roadmap step, Design ids and Epic of a record.
  - design/<id>/spec.md: the header lines `design_id`, `roadmap_step` and `board_records`, before the first `## ` heading.
  - docs/epics/<name>.md: the header lines `- **Roadmap step:**`, `- **Design ids:**` and `- **Board records:**`, before the
    first `## ` heading.

Scope: a record, spec or plan with none of its link fields predates the rule and is not checked; one with some of them is.
A roadmap `Board:` name that is no record and no plan is allowed (a record is deleted with its work, pr-workflow board.md
rule 2; owner decision of 2026-12-16) and printed as a notice. A source that cannot be read, or a roadmap with no step,
fails the check; nothing is skipped.
"""

import importlib.util
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

STEP_RE = re.compile(r"^[PW][1-9][0-9]*$")
NAME_RE = re.compile(r"^[a-z0-9]+(?:-[a-z0-9]+)*$")
# STEP_HEADING_RE, ANY_HEADING_RE, SPEC_KEY_RE and ROADMAP_BOARD_KEY come from check-board.py (load_board_parser), so the
# board check and this check read a step's Board: line and a spec's header alike. Until they are loaded they are None, and a
# run that cannot load them fails (fail closed).
STEP_HEADING_RE = ANY_HEADING_RE = SPEC_KEY_RE = ROADMAP_BOARD_KEY = None
SHARED_PATTERNS = ["STEP_HEADING_RE", "ANY_HEADING_RE", "SPEC_KEY_RE"]
DOD_RE = re.compile(r"^- \[([ xX])\] ")
# A box in another form (indented, another bullet, no space after it, at the end of a bullet line): not read as a
# definition-of-done line, so it is a problem, as for spec and plan keys (review of 385 PR 4, a87697ee).
DOD_LOOSE_RE = re.compile(r"^\s*(?:[-*+]|\d+[.)])?\s*\[[ xX]\]|^\s*(?:[-*+]|\d+[.)])\s.*\[[ xX]\]\s*$")
DESIGN_PATH_RE = re.compile(r"design/([^/`\s]+)/?")
BACKTICKED_RE = re.compile(r"`([^`\n]+)`")

SPEC_KEYS = ["design_id", "roadmap_step", "board_records"]
SPEC_KEY_LOOSE_RE = re.compile(r"(?i)\b(design[\s_-]*id|roadmap[\s_-]*step|board[\s_-]*records?)\b`?(?:\*\*)?\s*:")

PLAN_KEYS = ["Roadmap step", "Design ids", "Board records"]
PLAN_KEY_RE = re.compile(r"^- \*\*(Roadmap step|Design ids|Board records):\*\*\s*(.*?)\s*$")
PLAN_KEY_LOOSE_RE = re.compile(r"(?i)\b(roadmap[\s_-]*steps?|design[\s_-]*ids?|board[\s_-]*records?)\b[^:\n]{0,4}:")

# Link-field text in a record that is not read as a link field (an indented line, a `*` bullet, two spaces after the dash,
# a digit in the name, the name inside another field): the record would look unlinked while it means to be linked.
RECORD_LINK_TEXT_RE = re.compile(r"(?i)\b(roadmap[\s_-]*steps?\w*|design[\s_-]*ids?\w*|epics?\w*)\b(?:\*\*|__)?\s*:")


class Unreadable(Exception):
    pass


def read(path, root):
    try:
        return path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as error:
        raise Unreadable(f"cannot read {path.relative_to(root)}: {error.__class__.__name__}: {error}")


def list_dir(path, root):
    """The entries of a folder; a folder that cannot be listed fails (Path.glob can swallow the error)."""
    try:
        return [path / name for name in os.listdir(path)]
    except OSError as error:
        raise Unreadable(f"cannot read {path.relative_to(root)}/: {error.__class__.__name__}: {error}")


def lstat_or_none(path, root):
    """The entry's own stat (a link not followed), or None when it is not there; any other error is Unreadable."""
    try:
        return os.lstat(path)
    except FileNotFoundError:
        return None
    except OSError as error:
        raise Unreadable(f"cannot read {path.relative_to(root)}: {error.__class__.__name__}: {error}")


def is_folder(path, root):
    """Whether an entry of a folder is a folder, following a link; a link to nothing, or an entry that cannot be read,
    is Unreadable (Path.is_dir() reads both as "not a folder", so a design folder would be skipped)."""
    entry = lstat_or_none(path, root)
    if entry is None:
        return False
    if stat.S_ISLNK(entry.st_mode):
        try:
            entry = os.stat(path)
        except FileNotFoundError:
            raise Unreadable(f"cannot read {path.relative_to(root)}: a link to nothing ({os.readlink(path)})")
        except OSError as error:
            raise Unreadable(f"cannot read {path.relative_to(root)}: {error.__class__.__name__}: {error}")
    return stat.S_ISDIR(entry.st_mode)


def split_list(value):
    """`a, b` or `none` -> list of names (backticks dropped); None for an empty item."""
    if value.strip().strip("`").strip().lower() == "none":
        return []
    items = [x.strip().strip("`").strip() for x in value.split(",")]
    return None if not all(items) else items


def load_board_parser(script_dir):
    """check-board.py as a module, with the patterns this check shares with it set here. Anything that goes wrong (no
    file, a file that does not load, a pattern missing or of the wrong kind) is Unreadable: the check fails, never reads
    the roadmap with patterns of its own."""
    global STEP_HEADING_RE, ANY_HEADING_RE, SPEC_KEY_RE, ROADMAP_BOARD_KEY
    path = script_dir / "check-board.py"
    try:
        spec = importlib.util.spec_from_file_location("check_board", path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
    except Exception as error:  # noqa: BLE001 - any failure to load is a failed check (fail closed)
        raise Unreadable(f"cannot load {path.name}: {type(error).__name__}: {error}") from error
    patterns = {name: getattr(module, name, None) for name in SHARED_PATTERNS}
    missing = [name for name, value in patterns.items() if not isinstance(value, re.Pattern)]
    board_key = getattr(module, "ROADMAP_BOARD_KEY", None)
    if not isinstance(board_key, str) or not board_key:
        missing.append("ROADMAP_BOARD_KEY")
    if not callable(getattr(module, "parse_board", None)):
        missing.append("parse_board")
    if missing:
        raise Unreadable(f"cannot load the shared patterns from {path.name}: missing {', '.join(missing)}")
    STEP_HEADING_RE, ANY_HEADING_RE, SPEC_KEY_RE = (patterns[name] for name in SHARED_PATTERNS)
    ROADMAP_BOARD_KEY = board_key
    return module


# --- the sources -------------------------------------------------------------------------------------------------------

class Step:
    def __init__(self, step_id, line):
        self.id = step_id
        self.line = line
        self.design_ids = []
        self.board_names = []
        self.dod = []  # True for a ticked line

    @property
    def ticked(self):
        return bool(self.dod) and all(self.dod)


def parse_roadmap(text, problems):
    steps = {}
    step = None
    for number, line in enumerate(text.splitlines(), start=1):
        match = STEP_HEADING_RE.match(line)
        if match:
            if match.group(1) in steps:
                problems.append(f"docs/roadmap.md:{number}: step {match.group(1)} appears twice")
            step = Step(match.group(1), number)
            steps[step.id] = step
            continue
        if ANY_HEADING_RE.match(line):
            step = None
            continue
        if step is None:
            continue
        dod = DOD_RE.match(line)
        if dod:
            step.dod.append(dod.group(1) in "xX")
            continue
        if DOD_LOOSE_RE.search(line):
            problems.append(f"docs/roadmap.md:{number}: a definition-of-done box that is not read: it is read only as "
                            f"`- [ ] ` or `- [x] ` at the start of the line ('{line}')")
            continue
        design_at = line.find("Design:")
        board_at = line.find(ROADMAP_BOARD_KEY)
        if design_at >= 0:
            end = board_at if board_at > design_at else len(line)
            step.design_ids += DESIGN_PATH_RE.findall(line[design_at:end])
        if board_at >= 0:
            step.board_names += BACKTICKED_RE.findall(line[board_at + len(ROADMAP_BOARD_KEY):])
    if not steps:
        problems.append("docs/roadmap.md: no step (`### P<n> ...` or `### W<n> ...`) found: the roadmap cannot be read")
    return steps


def header_lines(text):
    """The lines before the first `## ` heading, with their numbers, and the lines after it."""
    lines = list(enumerate(text.splitlines(), start=1))
    for index, (_, line) in enumerate(lines):
        if line.startswith("## "):
            return lines[:index], lines[index:]
    return lines, []


class Spec:
    def __init__(self, design_id, path):
        self.design_id = design_id
        self.path = path
        self.values = {}

    @property
    def linked(self):
        return bool(self.values)


def parse_spec(design_id, text, rel, problems):
    spec = Spec(design_id, rel)
    head, body = header_lines(text)
    for number, line in head:
        match = SPEC_KEY_RE.match(line)
        if match:
            if match.group(1) in spec.values:
                problems.append(f"{rel}:{number}: '{match.group(1)}' appears twice")
            spec.values[match.group(1)] = match.group(2)
        elif SPEC_KEY_LOOSE_RE.search(line):
            problems.append(f"{rel}:{number}: a link line not in the form `design_id: <id>`, `roadmap_step: <id>` or "
                            f"`board_records: <names>`, so it is not read")
    for number, line in body:
        if SPEC_KEY_RE.match(line):
            problems.append(f"{rel}:{number}: '{SPEC_KEY_RE.match(line).group(1)}' after the first `## ` heading, "
                            f"where it is not read (the header is the lines before it)")
    if spec.linked:
        for key in SPEC_KEYS:
            if key not in spec.values:
                problems.append(f"{rel}: the header has {', '.join(sorted(spec.values))} but not '{key}'")
    return spec


class Plan:
    def __init__(self, name, path):
        self.name = name
        self.path = path
        self.values = {}

    @property
    def linked(self):
        return bool(self.values)


def parse_plan(name, text, rel, problems):
    plan = Plan(name, rel)
    head, body = header_lines(text)
    for number, line in head:
        match = PLAN_KEY_RE.match(line)
        if match:
            if match.group(1) in plan.values:
                problems.append(f"{rel}:{number}: '{match.group(1)}' appears twice")
            plan.values[match.group(1)] = match.group(2)
        elif PLAN_KEY_LOOSE_RE.search(line):
            problems.append(f"{rel}:{number}: a link line not in the form `- **Roadmap step:** ...`, "
                            f"`- **Design ids:** ...` or `- **Board records:** ...`, so it is not read")
    for number, line in body:
        if PLAN_KEY_RE.match(line):
            problems.append(f"{rel}:{number}: '{PLAN_KEY_RE.match(line).group(1)}' after the first `## ` heading, "
                            f"where it is not read (the header is the lines before it)")
    if plan.linked:
        for key in PLAN_KEYS:
            if key not in plan.values:
                problems.append(f"{rel}: the header has {', '.join(sorted(plan.values))} but not '{key}'")
    return plan


def record_link_text(text, check_board):
    """(slug, line, text) for each piece of link-field text in a record that is not a link field line."""
    found = []
    slug = None
    for number, line in enumerate(text.splitlines(), start=1):
        if line.startswith("## "):
            slug = None
            continue
        if line.startswith("### "):
            slug = line[4:].strip()
            # A link field in the heading is not read either.
            rest = line[4:]
        elif slug is None:
            continue
        else:
            rest = line
            match = check_board.FIELD_RE.match(line)
            if match and match.group(1) in check_board.LINK_FIELDS:
                rest = match.group(2)
        hit = RECORD_LINK_TEXT_RE.search(rest)
        if hit:
            found.append((slug, number, line.strip()))
    return found


# --- the check ---------------------------------------------------------------------------------------------------------

def run_check(root, script_dir):
    problems, notices = [], []
    try:
        check_board = load_board_parser(script_dir)
        roadmap_path = root / "docs" / "roadmap.md"
        board_path = root / "BOARD.md"
        design_dir = root / "design"
        epics_dir = root / "docs" / "epics"
        for required in (roadmap_path, board_path):
            if not required.is_file():
                raise Unreadable(f"cannot read {required.relative_to(root)}: not found")
        for required in (design_dir, epics_dir):
            if not required.is_dir():
                raise Unreadable(f"cannot read {required.relative_to(root)}/: not found")

        steps = parse_roadmap(read(roadmap_path, root), problems)
        board_text = read(board_path, root)
        records = {r.slug: r for r in check_board.parse_board(board_text, [])}

        specs = {}
        for folder in sorted(p for p in list_dir(design_dir, root) if is_folder(p, root)):
            spec_path = folder / "spec.md"
            if lstat_or_none(spec_path, root) is not None:
                rel = str(spec_path.relative_to(root))
                specs[folder.name] = parse_spec(folder.name, read(spec_path, root), rel, problems)
        plans = {}
        for path in sorted(p for p in list_dir(epics_dir, root) if p.name.endswith(".md")):
            rel = str(path.relative_to(root))
            plans[path.stem] = parse_plan(path.stem, read(path, root), rel, problems)
    except Unreadable as error:
        print(f"check-roadmap-links: FAILED: {error}")
        return 1

    # Link-field text that is not read as a field (review of #649).
    for slug, number, line in record_link_text(board_text, check_board):
        problems.append(f"BOARD.md:{number}: '{slug}': link-field text that is not a link field ('{line}'), so the "
                        f"record reads as unlinked; write it as `- Roadmap step: ...`, `- Design ids: ...` or `- Epic: ...`")

    def step_of(value, where):
        if value is None:
            return None
        value = value.strip().strip("`").strip()
        if value.lower() == "none":
            return "none"
        if not STEP_RE.match(value) or value not in steps:
            problems.append(f"{where}: Roadmap step '{value}' is not a step of docs/roadmap.md")
            return None
        return value

    # Records with link fields.
    linked_records = {}
    for slug, r in records.items():
        if all(r.get(name) is None for name in check_board.LINK_FIELDS):
            continue
        linked_records[slug] = r
        where = f"BOARD.md:{r.line}: '{slug}'"
        step = step_of(r.get("Roadmap step"), where) if r.get("Roadmap step") is not None else None
        if r.get("Roadmap step") is None:
            problems.append(f"{where}: Design ids or Epic without Roadmap step")
        if step == "none":
            problems.append(f"{where}: Roadmap step 'none': a record's step is a step id")
            step = None
        design_ids = split_list(r.get("Design ids") or "none") or []
        for design_id in design_ids:
            if design_id not in specs:
                problems.append(f"{where}: Design ids '{design_id}' has no design/{design_id}/spec.md")
                continue
            spec = specs[design_id]
            if step and design_id not in steps[step].design_ids:
                problems.append(f"{where}: names design '{design_id}', but {step}'s Design: line does not list it")
            if not spec.linked:
                problems.append(f"{where}: names design '{design_id}', but {spec.path} has no header naming its "
                                f"board records")
                continue
            if slug not in (split_list(spec.values.get("board_records", "")) or []):
                problems.append(f"{where}: names design '{design_id}', but {spec.path}'s board_records does not list it")
            spec_step = spec.values.get("roadmap_step", "").strip().strip("`")
            if step and spec_step != step:
                problems.append(f"{where}: names {step}, but its design '{design_id}' names '{spec_step}'")
        epic = r.get("Epic")
        if epic is not None:
            epic = epic.strip().strip("`").strip()
            plan = plans.get(epic)
            if plan is None:
                problems.append(f"{where}: Epic '{epic}' has no docs/epics/{epic}.md")
            elif not plan.linked:
                problems.append(f"{where}: Epic '{epic}', but {plan.path} has no header naming its board records")
            else:
                if slug not in (split_list(plan.values.get("Board records", "")) or []):
                    problems.append(f"{where}: Epic '{epic}', but {plan.path}'s Board records does not list it")
                plan_step = plan.values.get("Roadmap step", "").strip().strip("`")
                if step and plan_step != step:
                    problems.append(f"{where}: names {step}, but its epic '{epic}' names '{plan_step}'")
        if step:
            if slug not in steps[step].board_names:
                problems.append(f"{where}: names {step}, but {step}'s Board: line in docs/roadmap.md does not list it")
            if steps[step].ticked:
                problems.append(f"{where}: {step} is ticked (every definition-of-done line `- [x]`), but its record is "
                                f"still on the board")

    # The roadmap's side: Design: and Board: lines.
    for step in steps.values():
        for design_id in step.design_ids:
            if design_id not in specs:
                problems.append(f"docs/roadmap.md:{step.line}: {step.id}'s Design: line lists '{design_id}', which has "
                                f"no design/{design_id}/spec.md")
        for name in step.board_names:
            if name in records:
                r = records[name]
                named = r.get("Roadmap step")
                if named is not None and named.strip().strip("`").strip() != step.id:
                    problems.append(f"docs/roadmap.md:{step.line}: {step.id}'s Board: line lists '{name}', which names "
                                    f"'{named.strip()}'")
            elif name in plans:
                plan = plans[name]
                named = plan.values.get("Roadmap step")
                if named is not None and named.strip().strip("`").strip() != step.id:
                    problems.append(f"docs/roadmap.md:{step.line}: {step.id}'s Board: line lists epic '{name}', which "
                                    f"names '{named.strip()}'")
            else:
                notices.append(f"docs/roadmap.md:{step.line}: {step.id}'s Board: line lists '{name}', which is no record "
                               f"and no plan (deleted with its work, or a wrong name)")

    # Specs with a header.
    for design_id, spec in specs.items():
        if not spec.linked or any(k not in spec.values for k in SPEC_KEYS):
            continue
        where = spec.path
        named_id = spec.values["design_id"].strip().strip("`")
        if named_id != design_id:
            problems.append(f"{where}: design_id '{named_id}' is not its folder name '{design_id}'")
        step = step_of(spec.values["roadmap_step"], where)
        if step == "none":
            problems.append(f"{where}: roadmap_step 'none': a spec's step is a step id")
            step = None
        names = split_list(spec.values["board_records"])
        if names is None:
            problems.append(f"{where}: board_records has an empty item")
            names = []
        for name in names:
            if not NAME_RE.match(name):
                problems.append(f"{where}: board_records '{name}' is not a record name")
                continue
            r = records.get(name)
            if r is None:
                continue  # deleted with its work (board.md rule 2); a ticked step has none left
            r_step = (r.get("Roadmap step") or "").strip().strip("`")
            if r_step != (step or ""):
                problems.append(f"{where}: board_records lists '{name}', which names step '{r_step or 'none'}'")
            if design_id not in (split_list(r.get("Design ids") or "none") or []):
                problems.append(f"{where}: board_records lists '{name}', which does not name design '{design_id}'")
        if step:
            if design_id not in steps[step].design_ids:
                problems.append(f"{where}: names {step}, but {step}'s Design: line does not list '{design_id}'")

    # Plans with a header.
    for name, plan in plans.items():
        if not plan.linked or any(k not in plan.values for k in PLAN_KEYS):
            continue
        where = plan.path
        step = step_of(plan.values["Roadmap step"], where)
        for key in ("Design ids", "Board records"):
            if split_list(plan.values[key]) is None:
                problems.append(f"{where}: {key} has an empty item")
        for design_id in split_list(plan.values["Design ids"]) or []:
            if design_id not in specs:
                problems.append(f"{where}: Design ids '{design_id}' has no design/{design_id}/spec.md")
        for record_name in split_list(plan.values["Board records"]) or []:
            r = records.get(record_name)
            if r is None:
                continue  # deleted with its work
            epic = (r.get("Epic") or "").strip().strip("`")
            if epic != name:
                problems.append(f"{where}: Board records lists '{record_name}', whose Epic is '{epic or 'none'}'")
            r_step = (r.get("Roadmap step") or "").strip().strip("`")
            if step and step != "none" and r_step != step:
                problems.append(f"{where}: Board records lists '{record_name}', which names step '{r_step or 'none'}'")

    for notice in notices:
        print(f"notice: {notice}")
    if problems:
        for problem in problems:
            print(problem)
        print(f"check-roadmap-links: FAILED, {len(problems)} problem(s)")
        return 1
    linked_specs = sum(1 for s in specs.values() if s.linked)
    linked_plans = sum(1 for p in plans.values() if p.linked)
    print(f"check-roadmap-links: OK, {len(steps)} steps, {len(linked_records)} linked records, {linked_specs} linked "
          f"specs, {linked_plans} linked plans")
    return 0


# --- the self-test -----------------------------------------------------------------------------------------------------

def self_test(script_dir):
    """`base/` is a valid tree. Each folder of `cases/` holds an `expect` file and the case's changes to a copy of base:
    a file there replaces base's file at the same path, `<path>.append` is appended to it; in `expect`, `sub: <path> | <old>
    | <new>` replaces text (`\\n` for a newline), `delete: <path>` removes a file or folder, `unreadable: <path>` takes its read
    permission away (a file or a folder), `symlink: <path> | <target>` makes a link, and `exit: N`, `contains: text`, `absent: text` are the expectations."""
    fixtures = script_dir / "check-roadmap-links-fixtures"
    cases = sorted(p for p in (fixtures / "cases").iterdir() if p.is_dir())
    entry = script_dir / "check-roadmap-links.sh"
    failed = 0
    for case in cases:
        exit_code, contains, absent, subs, deletes, unreadable, links = 0, [], [], [], [], [], []
        for line in (case / "expect").read_text(encoding="utf-8").splitlines():
            key, _, value = line.partition(": ")
            if key == "exit":
                exit_code = int(value)
            elif key == "contains":
                contains.append(value)
            elif key == "absent":
                absent.append(value)
            elif key == "sub":
                path, old, new = [part.strip() for part in value.split(" | ")]
                subs.append((path, old.replace("\\n", "\n"), new.replace("\\n", "\n")))
            elif key == "delete":
                deletes.append(value)
            elif key == "unreadable":
                unreadable.append(value)
            elif key == "symlink":
                links.append([part.strip() for part in value.split(" | ")])
        errors = []
        with tempfile.TemporaryDirectory() as tmp:
            tree = Path(tmp) / "tree"
            shutil.copytree(fixtures / "base", tree, copy_function=shutil.copy)  # not the old dates: macOS cleans old temporary files
            for source in sorted(p for p in case.rglob("*") if p.is_file() and p.name != "expect"):
                rel = source.relative_to(case)
                if rel.name.endswith(".append"):
                    target = tree / rel.parent / rel.name[: -len(".append")]
                    with open(target, "a", encoding="utf-8") as out:
                        out.write(source.read_text(encoding="utf-8"))
                else:
                    (tree / rel).parent.mkdir(parents=True, exist_ok=True)
                    shutil.copyfile(source, tree / rel)
            for path, old, new in subs:
                text = (tree / path).read_text(encoding="utf-8")
                if text.count(old) != 1:
                    errors.append(f"sub: '{old}' is not once in {path}")
                (tree / path).write_text(text.replace(old, new), encoding="utf-8")
            for path in deletes:
                if (tree / path).is_dir():
                    shutil.rmtree(tree / path)
                else:
                    (tree / path).unlink()
            for path, target in links:
                os.symlink(target, tree / path)
            for path in unreadable:
                os.chmod(tree / path, 0)
            result = subprocess.run(["bash", str(entry), "--root", str(tree)], capture_output=True, text=True)
            for path in unreadable:
                os.chmod(tree / path, 0o755 if (tree / path).is_dir() else 0o644)
        output = result.stdout + result.stderr
        if result.returncode != exit_code:
            errors.append(f"exit {result.returncode}, expected {exit_code}")
        errors += [f"missing: {c}" for c in contains if c not in output]
        errors += [f"unexpected: {a}" for a in absent if a in output]
        print(f"--- {case.name}: exit {result.returncode}")
        print("".join(f"    {line}\n" for line in output.splitlines()), end="")
        if errors:
            failed += 1
            print("".join(f"    SELF-TEST FAIL: {e}\n" for e in errors), end="")
    print(f"check-roadmap-links self-test: {len(cases) - failed}/{len(cases)} cases passed")
    load_failed = load_self_test(script_dir)
    return 1 if failed or load_failed else 0


# check-board.py stand-ins next to a copy of this script: each must make the check fail (fail closed), never pass with
# patterns of its own. None: no check-board.py at all.
LOAD_CASES = [
    ("no-check-board", None),
    ("check-board-does-not-load", "def parse_board(:\n"),
    ("check-board-without-a-pattern",
     "import re\nSTEP_HEADING_RE = re.compile('x')\nANY_HEADING_RE = re.compile('x')\nROADMAP_BOARD_KEY = 'Board:'\n"
     "def parse_board(text, problems):\n    return []\n"),
    ("check-board-without-the-board-key",
     "import re\nSTEP_HEADING_RE = re.compile('x')\nANY_HEADING_RE = re.compile('x')\nSPEC_KEY_RE = re.compile('x')\n"
     "def parse_board(text, problems):\n    return []\n"),
]


def load_self_test(script_dir):
    """The check run from a copy of itself whose check-board.py is missing, does not load, or lacks a shared pattern, on the
    valid base tree: exit 1 with "cannot load", for every case."""
    failed = 0
    for name, board_source in LOAD_CASES:
        with tempfile.TemporaryDirectory() as tmp:
            scripts = Path(tmp) / "scripts"
            scripts.mkdir()
            for script in ("check-roadmap-links.py", "check-roadmap-links.sh"):
                shutil.copyfile(script_dir / script, scripts / script)
            if board_source is not None:
                (scripts / "check-board.py").write_text(board_source, encoding="utf-8")
            tree = Path(tmp) / "tree"
            shutil.copytree(script_dir / "check-roadmap-links-fixtures" / "base", tree, copy_function=shutil.copy)
            result = subprocess.run(["bash", str(scripts / "check-roadmap-links.sh"), "--root", str(tree)],
                                    capture_output=True, text=True)
        output = result.stdout + result.stderr
        errors = []
        if result.returncode != 1:
            errors.append(f"exit {result.returncode}, expected 1")
        if "check-roadmap-links: FAILED: cannot load" not in output:
            errors.append("missing: check-roadmap-links: FAILED: cannot load")
        print(f"--- load: {name}: exit {result.returncode}")
        print("".join(f"    {line}\n" for line in output.splitlines()), end="")
        if errors:
            failed += 1
            print("".join(f"    SELF-TEST FAIL: {e}\n" for e in errors), end="")
    print(f"check-roadmap-links load self-test: {len(LOAD_CASES) - failed}/{len(LOAD_CASES)} cases passed")
    return failed


def main(argv):
    script_dir = Path(__file__).resolve().parent
    root = script_dir.parent
    args = list(argv)
    while args:
        arg = args.pop(0)
        if arg == "--self-test":
            return self_test(script_dir)
        if arg == "--root" and args:
            root = Path(args.pop(0)).resolve()
        else:
            print(f"usage: check-roadmap-links.sh [--self-test] [--root <dir>] (got '{arg}')", file=sys.stderr)
            return 2
    try:
        return run_check(root, script_dir)
    except Exception as error:  # an internal error never reads as a pass
        print(f"check-roadmap-links: FAILED: internal error: {error.__class__.__name__}: {error}")
        return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
