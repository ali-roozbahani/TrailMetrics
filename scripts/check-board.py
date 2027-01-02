#!/usr/bin/env python3
"""Checks BOARD.md's record format and prints the record to take next.

Run through scripts/check-board.sh (the entry point). Standard library only, so it runs on
the stock python3 of macOS and ubuntu-latest without installing anything.

  check-board.sh              check BOARD.md and the board mentions in the skills and docs
                              (a gone slug under docs/epics/ only prints a notice)
  check-board.sh --next       print the first record in Order whose After slugs are all gone
  check-board.sh --self-test  run the fixtures in scripts/check-board-fixtures/
  --root <dir>                check another tree (used by the fixtures); default: repo root
  --base <rev>                also fail when the slug of a record that BOARD.md has at <rev> and
                              no longer has is still named in any other file (docs/epics/ only
                              prints a notice, and so does the name in its own position in a
                              roadmap link line of the record's own step or design: a step's
                              Board: line, a spec's board_records line; see link_lines). The name
                              of a design folder is not a mention of a record of the same name: see
                              without_design_folder. The gate passes the merge-base with origin/main; in
                              a pull_request run of GitHub Actions without --base the base branch is
                              fetched (depth 1), so CI needs no extra flag.
  --base-board <file>         the same with the old BOARD.md read from a file (the fixtures)

The record format is described in BOARD.md's header; the rules in pr-workflow → "Board". The optional link fields
Roadmap step, Design ids and Epic (after Refs) are checked for form only (check_link_fields), and a line that looks like a
field but is none is refused; whether a step, design or plan exists is not checked here.
"""

import contextlib
import io
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

SECTION_TYPES = {"Epics": "epic", "Tasks": "task", "Drift": "drift"}
# The link fields of a record of a roadmap step (docs/roadmap.md, "How the links work"; owner decision of 2026-12-16):
# optional, after Refs. Their values are checked for form only; whether the step, design or epic exists is the link
# check's (scripts/check-roadmap-links.sh), not this script's.
LINK_FIELDS = ["Roadmap step", "Design ids", "Epic"]
FIELDS = ["Type", "Area", "Order", "After", "Source", "Problem", "Done when", "Refs"] + LINK_FIELDS
OPTIONAL_FIELDS = {"After"} | set(LINK_FIELDS)
STEP_RE = re.compile(r"^[PW][1-9][0-9]*$")
# A line that looks like a field but is not one (`- roadmap_step: P1`, `- Roadmap Step: P1`): refused, never glued onto
# the field before it, so a link field cannot be written where the check does not read it.
FIELD_LIKE_RE = re.compile(r"^- [A-Za-z][A-Za-z_ -]{0,40}:")

SLUG_RE = re.compile(r"^[a-z0-9]+(?:-[a-z0-9]+)*$")
FIELD_RE = re.compile(r"^- ([A-Z][A-Za-z]*(?: [a-z]+)?): ?(.*)$")

# Line numbers go stale with every edit, so the board refers to code by symbol only.
# "400-line limit" or "284 lines:" are sizes, not line numbers: the number must follow "line".
LINE_NUMBER_PATTERNS = [
    (re.compile(r"\b[\w./-]+\.[A-Za-z]{1,10}:\d+"), "file:line reference"),
    (re.compile(r"\blines? \d+(?:[-–]\d+)?", re.IGNORECASE), "'line N' reference"),
    (re.compile(r"(?<![\w-])#?L\d+\b"), "'LN' reference"),
]

# board `slug`, board record `slug`, and lists continued with commas: board `a`, `b`.
BOARD_MENTION_RE = re.compile(r"\bboard (?:record )?(`[^`\n]+`(?:,\s*`[^`\n]+`)*)", re.IGNORECASE)
BACKTICKED_RE = re.compile(r"`([^`\n]+)`")

# Epic plans are historical: they stay as written once the epic runs, so a mention of a record
# that is gone is a notice there, not a failure. This one directory is the whole exception;
# a mention in a skill, CLAUDE.md, README.md, another doc or BOARD.md itself still fails.
HISTORICAL_PLAN_DIR = Path("docs") / "epics"

# The two lines that name a roadmap step's records by design and that an agent may not change for one record: a step's
# `Board:` line in docs/roadmap.md and the `board_records` line in the header of design/<id>/spec.md (design-folder, "A
# delivery for a roadmap step"). A record deleted with its work stays named there (pr-workflow, board.md, rule 2), so the
# deleted-slug check skips that one name in that one position, and only for a record whose link fields named that step or
# that design. scripts/check-roadmap-links.py reads its patterns for these lines from here, so the two checks read the
# lines alike; it fails when it cannot load them.
ROADMAP_FILE = Path("docs") / "roadmap.md"
ROADMAP_BOARD_KEY = "Board:"
# A step's link line starts with one of these (docs/roadmap.md: "Design: ... Board: ..." or "Board: ..."); a definition-of-done
# line or prose that happens to hold "Board:" is not one.
ROADMAP_LINK_LINE_STARTS = ("Design:", ROADMAP_BOARD_KEY)
# The list after "Board:": backticked names separated by commas, up to the first text that is not one (a note after it).
LEADING_NAME_LIST_RE = re.compile(r"^\s*(`[^`\n]+`(?:\s*,\s*`[^`\n]+`)*)")
STEP_HEADING_RE = re.compile(r"^### ([PW][1-9][0-9]*)\b")
ANY_HEADING_RE = re.compile(r"^#{1,3} ")
SPEC_KEY_RE = re.compile(
    r"^\s*(?:[-*+]\s+)?(?:\*\*)?`?(design_id|roadmap_step|board_records)`?(?:\*\*)?\s*:\s*(?:\*\*)?\s*(.*?)\s*$")


class Record:
    def __init__(self, slug, section, line):
        self.slug = slug
        self.section = section
        self.line = line
        self.fields = []  # (name, value, line)

    def get(self, name):
        for field_name, value, _ in self.fields:
            if field_name == name:
                return value
        return None

    @property
    def order(self):
        value = self.get("Order")
        return int(value) if value is not None and value.strip().isdigit() else None

    @property
    def after(self):
        value = self.get("After")
        if value is None:
            return []
        return [s.strip().strip("`") for s in value.split(",") if s.strip()]


def parse_board(text, problems):
    records = []
    section = None
    record = None
    for number, line in enumerate(text.splitlines(), start=1):
        if line.startswith("## "):
            section = line[3:].strip()
            record = None
            if section not in SECTION_TYPES:
                problems.append(f"BOARD.md:{number}: unknown section '{section}' "
                                f"(expected one of {', '.join(SECTION_TYPES)})")
            continue
        if line.startswith("### "):
            record = Record(line[4:].strip(), section, number)
            records.append(record)
            if section is None:
                problems.append(f"BOARD.md:{number}: record '{record.slug}' is not under a section")
            continue
        if record is None:
            continue
        match = FIELD_RE.match(line)
        if match:
            record.fields.append((match.group(1), match.group(2), number))
        elif FIELD_LIKE_RE.match(line):
            problems.append(f"BOARD.md:{number}: '{record.slug}': '{line.split(':', 1)[0][2:]}' looks like a field but "
                            f"is no field name ({', '.join(FIELDS)})")
        elif line.strip() and record.fields:
            name, value, field_line = record.fields[-1]
            record.fields[-1] = (name, value + " " + line.strip(), field_line)
        elif line.strip():
            problems.append(f"BOARD.md:{number}: '{record.slug}': text before the first field")
    return records


def check_fields(records, problems):
    seen = {}
    for r in records:
        where = f"BOARD.md:{r.line}: '{r.slug}'"
        if not SLUG_RE.match(r.slug):
            problems.append(f"{where}: slug is not kebab-case")
        if r.slug in seen:
            problems.append(f"{where}: duplicate slug (also at BOARD.md:{seen[r.slug]})")
        else:
            seen[r.slug] = r.line

        names = [name for name, _, _ in r.fields]
        for name in names:
            if name not in FIELDS:
                problems.append(f"{where}: unknown field '{name}'")
            elif names.count(name) > 1:
                problems.append(f"{where}: field '{name}' appears {names.count(name)} times")
        missing = [f for f in FIELDS if f not in OPTIONAL_FIELDS and f not in names]
        for name in missing:
            problems.append(f"{where}: missing field '{name}'")
        known = [n for n in names if n in FIELDS]
        if not missing and known != [f for f in FIELDS if f in known]:
            problems.append(f"{where}: fields out of order: {', '.join(known)} "
                            f"(expected {', '.join(FIELDS)}; After and the link fields are optional)")
        check_link_fields(r, where, problems)

        expected_type = SECTION_TYPES.get(r.section)
        actual_type = r.get("Type")
        if expected_type and actual_type is not None and actual_type.strip() != expected_type:
            problems.append(f"{where}: Type '{actual_type.strip()}' does not match section "
                            f"'{r.section}' (expected '{expected_type}')")


def check_link_fields(r, where, problems):
    """The form of the link fields: one step id `P<n>` or `W<n>`; design ids and the epic as names (kebab-case, no path,
    no `.md`); no empty value; Design ids and Epic only with Roadmap step. Links are not resolved here."""
    for name in LINK_FIELDS:
        value = r.get(name)
        if value is None:
            continue
        items = [x.strip().strip("`").strip() for x in value.split(",")]
        if not value.strip() or not all(items):
            problems.append(f"{where}: field '{name}' is empty or has an empty item")
            continue
        if name == "Roadmap step":
            if len(items) != 1 or not STEP_RE.match(items[0]):
                problems.append(f"{where}: Roadmap step '{value.strip()}' is not one step id of the form P<n> or W<n>")
        elif name == "Epic" and len(items) != 1:
            problems.append(f"{where}: Epic '{value.strip()}' names more than one plan")
        else:
            for item in items:
                if not SLUG_RE.match(item):
                    problems.append(f"{where}: {name} '{item}' is not a folder or plan name (kebab-case, no path, no .md)")
    if (r.get("Design ids") is not None or r.get("Epic") is not None) and r.get("Roadmap step") is None:
        problems.append(f"{where}: Design ids or Epic without Roadmap step")


def check_order(records, problems):
    by_slug = {r.slug: r for r in records}
    orders = {}
    for r in records:
        where = f"BOARD.md:{r.line}: '{r.slug}'"
        value = r.get("Order")
        if value is None:
            continue
        if r.order is None:
            problems.append(f"{where}: Order '{value.strip()}' is not a non-negative integer")
            continue
        if r.order in orders:
            problems.append(f"{where}: Order {r.order} is also used by '{orders[r.order]}'")
        else:
            orders[r.order] = r.slug

    for section in SECTION_TYPES:
        in_section = [r for r in records if r.section == section and r.order is not None]
        for prev, cur in zip(in_section, in_section[1:]):
            if cur.order < prev.order:
                problems.append(f"BOARD.md:{cur.line}: '{cur.slug}' (Order {cur.order}) comes after "
                                f"'{prev.slug}' (Order {prev.order}); sort the {section} section by Order")

    for r in records:
        where = f"BOARD.md:{r.line}: '{r.slug}'"
        for slug in r.after:
            if slug == r.slug:
                problems.append(f"{where}: After names the record itself")
            elif slug not in by_slug:
                problems.append(f"{where}: After '{slug}' is not a record on the board")
            elif r.order is not None and by_slug[slug].order is not None \
                    and by_slug[slug].order >= r.order:
                problems.append(f"{where}: After '{slug}' has Order {by_slug[slug].order}, "
                                f"not lower than this record's {r.order}")

    # Cycles: already ruled out when every After has a lower Order, but checked on their own
    # so the message names the cycle when the Orders are wrong too.
    graph = {r.slug: [s for s in r.after if s in by_slug and s != r.slug] for r in records}
    state = {}
    reported = set()

    def visit(slug, path):
        state[slug] = "active"
        for dep in graph.get(slug, []):
            if state.get(dep) == "active":
                cycle = path[path.index(dep):] + [dep]
                key = frozenset(cycle)
                if key not in reported:
                    reported.add(key)
                    problems.append(f"BOARD.md: After cycle: {' -> '.join(cycle)}")
            elif dep not in state:
                visit(dep, path + [dep])
        state[slug] = "done"

    for slug in graph:
        if slug not in state:
            visit(slug, [slug])


def check_line_numbers(text, problems):
    for number, line in enumerate(text.splitlines(), start=1):
        for pattern, label in LINE_NUMBER_PATTERNS:
            for match in pattern.finditer(line):
                problems.append(f"BOARD.md:{number}: {label} '{match.group(0)}'; "
                                f"refer to code by symbol, not line number")


def doc_files(root):
    files = [root / "CLAUDE.md", root / "README.md", root / "BOARD.md"]
    files += sorted((root / ".claude" / "skills").glob("**/SKILL.md"))
    files += sorted((root / "docs").glob("**/*.md"))
    return [f for f in files if f.is_file()]


def check_mentions(root, records, problems, notices):
    slugs = {r.slug for r in records}
    for path in doc_files(root):
        rel = path.relative_to(root)
        text = path.read_text(encoding="utf-8")
        for number, line in enumerate(text.splitlines(), start=1):
            for match in BOARD_MENTION_RE.finditer(line):
                for slug in BACKTICKED_RE.findall(match.group(1)):
                    if "<" in slug:
                        continue  # a placeholder such as `<slug>`
                    if slug in slugs:
                        continue
                    message = f"{rel}:{number}: board `{slug}` is not a record in BOARD.md"
                    if HISTORICAL_PLAN_DIR in rel.parents:
                        notices.append(f"notice: {message} (historical plan, not a failure)")
                    else:
                        problems.append(message)


SKIP_DIRS = {".git", "build", ".build", "node_modules", "DerivedData", "Pods"}


def candidate_files(root):
    """Tracked files when root is a git work tree, else a walk; fixtures and build output skipped."""
    files = []
    result = subprocess.run(["git", "-C", str(root), "ls-files", "-z"], capture_output=True)
    if result.returncode == 0 and result.stdout and (root / ".git").exists():
        files = [root / name for name in result.stdout.decode("utf-8", "replace").split("\0") if name]
    else:
        for dirpath, dirnames, filenames in os.walk(root):
            dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
            files += [Path(dirpath) / name for name in filenames]
    kept = []
    for path in files:
        parts = path.relative_to(root).parts
        if any(part.endswith("-fixtures") for part in parts[:-1]) or not path.is_file():
            continue
        kept.append(path)
    return kept


def link_lines(rel, text):
    """The roadmap link lines of a file: {line number: (kind, owner, start)}. kind is "step" for a step's `Board:` line in
    docs/roadmap.md (owner: the step id) and "design" for the `board_records` line in the header of design/<id>/spec.md
    (owner: the design id); start is where the line's list of names begins. Any other file has none."""
    lines = {}
    if rel == ROADMAP_FILE:
        step = None
        for number, line in enumerate(text.splitlines(), start=1):
            heading = STEP_HEADING_RE.match(line)
            if heading:
                step = heading.group(1)
                continue
            if ANY_HEADING_RE.match(line):
                step = None
                continue
            at = line.find(ROADMAP_BOARD_KEY)
            if step is not None and at >= 0 and line.lstrip().startswith(ROADMAP_LINK_LINE_STARTS):
                lines[number] = ("step", step, at + len(ROADMAP_BOARD_KEY))
    elif len(rel.parts) == 3 and rel.parts[0] == "design" and rel.parts[2] == "spec.md":
        for number, line in enumerate(text.splitlines(), start=1):
            if line.startswith("## "):
                break  # the header is the lines before the first `## ` heading
            match = SPEC_KEY_RE.match(line)
            if match and match.group(1) == "board_records":
                lines[number] = ("design", rel.parts[1], match.start(2))
    return lines


def link_names(kind, value):
    """The names of a link line's list: the backticked names right after `Board:` (not those of a note after the list), or
    the comma-separated items of board_records."""
    if kind == "step":
        listed = LEADING_NAME_LIST_RE.match(value)
        return BACKTICKED_RE.findall(listed.group(1)) if listed else []
    return [item.strip().strip("`").strip() for item in value.split(",")]


def design_ids(record):
    """The designs that a record's `Design ids` field names."""
    return [d.strip().strip("`") for d in (record.get("Design ids") or "").split(",")]


def is_kept_link_name(slug, pattern, base_record, link, line):
    """True when every mention of `slug` in `line` is one name of the line's list, and the deleted record's link fields
    named the line's step or design. Anything else on the line (its Design: part, a note after the list) still counts."""
    if link is None or base_record is None:
        return False
    kind, owner, start = link
    if kind == "step":
        if (base_record.get("Roadmap step") or "").strip().strip("`") != owner:
            return False
    else:
        if owner not in design_ids(base_record):
            return False
    names = link_names(kind, line[start:])
    return names.count(slug) >= 1 and len(pattern.findall(line)) == names.count(slug)


def without_design_folder(root, rel, number, line, slug, base_record, header_end):
    """`line` with the name of the design folder design/<slug>/ masked, and how often it was. A record can have the name of
    its design's folder; two forms then name the folder and not the record (owner decisions of 2026-12-24):
    - the path form design/<slug>/, from the repository root, of a folder that exists;
    - the `design_id: <slug>` line in the header of design/<slug>/spec.md, when the record's Design ids name that design.
    The mask has the length of the name, so the positions of link_lines still fit; every other mention stays in the line."""
    if not (root / "design" / slug).is_dir():
        return line, 0
    mask = "_" * len(slug)
    line, count = re.subn(r"(?<![\w./-])design/" + re.escape(slug) + "/", f"design/{mask}/", line)
    key = SPEC_KEY_RE.match(line)
    if rel == Path("design") / slug / "spec.md" and number < header_end and key and key.group(1) == "design_id" \
            and key.group(2).strip("`") == slug and slug in design_ids(base_record):
        line = line[:key.start(2)] + key.group(2).replace(slug, mask) + line[key.end(2):]
        count += 1
    return line, count


def check_deleted_slugs(root, records, base_text, problems, notices):
    """A record deleted since the base: its slug must not be named in any other file. Two exceptions, each with a notice: a
    roadmap link line (link_lines) that names a record of its own step or design keeps the name of a record deleted with
    its work, and the name of the design folder design/<slug>/ is not a mention of the record (without_design_folder)."""
    base_records = {r.slug: r for r in parse_board(base_text, [])}
    gone = sorted(set(base_records) - {r.slug for r in records})
    if not gone:
        return
    patterns = {slug: re.compile(r"(?<![\w-])" + re.escape(slug) + r"(?![\w-])") for slug in gone}
    folder_mentions = dict.fromkeys(gone, 0)
    for path in candidate_files(root):
        rel = path.relative_to(root)
        try:
            text = path.read_text(encoding="utf-8")
        except (UnicodeDecodeError, OSError):
            continue
        links = link_lines(rel, text)
        lines = text.splitlines()
        # The header of a spec is the lines before the first `## ` heading, as in link_lines.
        header_end = next((n for n, line in enumerate(lines, start=1) if line.startswith("## ")), len(lines) + 1)
        for number, full_line in enumerate(lines, start=1):
            for slug, pattern in patterns.items():
                if not pattern.search(full_line):
                    continue
                line, masked = without_design_folder(root, rel, number, full_line, slug, base_records[slug], header_end)
                folder_mentions[slug] += masked
                if pattern.search(line):
                    message = (f"{rel}:{number}: names `{slug}`, a board record deleted since the "
                               f"base; remove or reword the mention")
                    if is_kept_link_name(slug, pattern, base_records[slug], links.get(number), line):
                        notices.append(f"notice: {rel}:{number}: names `{slug}`, a board record deleted since the base, "
                                       f"in a roadmap link line of its own step or design (deleted with its work, not "
                                       f"a failure)")
                    elif HISTORICAL_PLAN_DIR in rel.parents:
                        notices.append(f"notice: {message} (historical plan, not a failure)")
                    else:
                        problems.append(message)
    for slug, count in folder_mentions.items():
        if count:
            notices.append(f"notice: `{slug}`, a board record deleted since the base, is also the design folder "
                           f"design/{slug}/: {count} mention(s) of that folder not counted")


def is_shallow(root):
    result = subprocess.run(["git", "-C", str(root), "rev-parse", "--is-shallow-repository"],
                            capture_output=True, text=True)
    return result.returncode == 0 and result.stdout.strip() == "true"


def fetch_base_branch(root, ref):
    """Fetch the base branch into FETCH_HEAD. At depth 1 only when the checkout is already shallow (CI's
    actions/checkout): a depth on a full clone would cut its history at the fetched commit, so a full
    clone gets a plain fetch and stays full."""
    depth = ["--depth=1"] if is_shallow(root) else []
    return subprocess.run(["git", "-C", str(root), "fetch", "--no-tags", "--quiet", *depth, "origin", ref],
                          capture_output=True, text=True)


def base_board_text(root, base, base_board, auto_base):
    """The old BOARD.md: from a file, from a revision, or (pull_request run without --base) from
    the base branch fetched (at depth 1 in a shallow checkout only). None when no base applies (a local run without --base)."""
    if base_board:
        return Path(base_board).read_text(encoding="utf-8")
    if not base and auto_base and os.environ.get("GITHUB_EVENT_NAME") == "pull_request" and os.environ.get("GITHUB_BASE_REF"):
        fetch = fetch_base_branch(root, os.environ["GITHUB_BASE_REF"])
        if fetch.returncode != 0:
            raise RuntimeError("cannot fetch the base branch: " + fetch.stderr.strip())
        base = "FETCH_HEAD"
    if not base:
        return None
    show = subprocess.run(["git", "-C", str(root), "show", f"{base}:BOARD.md"], capture_output=True, text=True)
    if show.returncode != 0:
        raise RuntimeError(f"cannot read BOARD.md at {base}: {show.stderr.strip()}")
    return show.stdout


def next_record(records):
    open_slugs = {r.slug for r in records}
    candidates = sorted((r for r in records if r.order is not None), key=lambda r: r.order)
    for r in candidates:
        if not any(slug in open_slugs for slug in r.after if slug != r.slug):
            return r
    return None


def run_check(root, want_next, base=None, base_board=None, auto_base=False):
    board = root / "BOARD.md"
    if not board.is_file():
        print(f"check-board: {board} not found", file=sys.stderr)
        return 2
    text = board.read_text(encoding="utf-8")
    problems = []
    notices = []
    records = parse_board(text, problems)

    if want_next:
        # Picks from the board as written; validity is the plain check's job (it runs in the
        # gate and CI), so this mode prints exactly one line or nothing.
        r = next_record(records)
        if r is None:
            print("check-board: no record can start", file=sys.stderr)
            return 1
        rtype = (r.get("Type") or "?").strip()
        suffix = ", needs an approved plan" if rtype == "epic" else ""
        print(f"{r.slug} ({rtype}, Order {r.order}{suffix})")
        return 0

    check_fields(records, problems)
    check_order(records, problems)
    check_line_numbers(text, problems)
    check_mentions(root, records, problems, notices)
    try:
        base_text = base_board_text(root, base, base_board, auto_base)
    except (RuntimeError, OSError) as error:
        print(f"check-board: {error}", file=sys.stderr)
        return 2
    if base_text is not None:
        check_deleted_slugs(root, records, base_text, problems, notices)
    for notice in notices:
        print(notice)
    for problem in problems:
        print(problem)
    if problems:
        print(f"check-board: FAILED, {len(problems)} problem(s) in {len(records)} records")
        return 1
    print(f"check-board: OK, {len(records)} records")
    return 0


def self_test(script_dir):
    """Each fixture dir holds a BOARD.md (plus any docs) and an `expect` file:
    `args: ...`, `exit: N`, `contains: text` and `absent: text` lines (`{BASE}` in args is the fixture's
    `base-BOARD.md`, the BOARD.md of the base, kept out of the tree under check). A fixture's skills live
    in `dot-claude/` so Claude Code never loads them; the fixture is checked from a temporary
    copy where it is renamed to `.claude/`."""
    fixtures = sorted(p for p in (script_dir / "check-board-fixtures").iterdir() if p.is_dir())
    entry = script_dir / "check-board.sh"
    failed = 0
    for fixture in fixtures:
        args, exit_code, contains, absent = [], 0, [], []
        for line in (fixture / "expect").read_text(encoding="utf-8").splitlines():
            key, _, value = line.partition(": ")
            if key == "args":
                args = value.split()
            elif key == "exit":
                exit_code = int(value)
            elif key == "contains":
                contains.append(value)
            elif key == "absent":
                absent.append(value)
        with tempfile.TemporaryDirectory() as tmp:
            tree = Path(tmp) / fixture.name
            shutil.copytree(fixture, tree, copy_function=shutil.copy)  # not the old dates: macOS cleans old temporary files
            if (tree / "dot-claude").is_dir():
                (tree / "dot-claude").rename(tree / ".claude")
            # The old BOARD.md and `expect` are not part of the tree under check.
            base_file = Path(tmp) / "base-BOARD.md"
            if (tree / "base-BOARD.md").exists():
                shutil.move(str(tree / "base-BOARD.md"), str(base_file))
            (tree / "expect").unlink()
            run_args = [a.replace("{BASE}", str(base_file)) for a in args]
            result = subprocess.run(["bash", str(entry), "--root", str(tree)] + run_args,
                                    capture_output=True, text=True)
        output = result.stdout + result.stderr
        errors = []
        if result.returncode != exit_code:
            errors.append(f"exit {result.returncode}, expected {exit_code}")
        errors += [f"missing: {c}" for c in contains if c not in output]
        errors += [f"unexpected: {a}" for a in absent if a in output]
        print(f"--- {fixture.name} ({' '.join(['check-board.sh'] + args)}): exit {result.returncode}")
        print("".join(f"    {line}\n" for line in output.splitlines()), end="")
        if errors:
            failed += 1
            print("".join(f"    SELF-TEST FAIL: {e}\n" for e in errors), end="")
    print(f"check-board self-test: {len(fixtures) - failed}/{len(fixtures)} fixtures passed")
    fetch_failed = fetch_self_test()
    tree_failed = git_tree_self_test()
    return 1 if failed or fetch_failed or tree_failed else 0


def git_tree_self_test():
    """Inside a git work tree the files to search are git's list, so an untracked build folder (here `.gradle`, which
    SKIP_DIRS no longer names) changes nothing: the same files, and the same result of a deleted-slug check. Returns the
    number of failures."""
    def git(cwd, *args):
        return subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.invalid", "-c", "commit.gpgsign=false",
                               "-c", "core.hooksPath=/dev/null", "-C", str(cwd), *args], capture_output=True, text=True)
    errors = []
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp).resolve() / "tree"
        root.mkdir()
        git(root, "init", "-q")
        (root / "BOARD.md").write_text("# Board\n", encoding="utf-8")
        # A tracked mention, so that the check really searches: it fails the same way with and without the folder.
        (root / "notes.md").write_text("see gone-record\n", encoding="utf-8")
        git(root, "add", "-A")
        git(root, "commit", "-q", "-m", "tree")
        base = Path(tmp) / "base-BOARD.md"
        base.write_text("# Board\n\n## Tasks\n\n### gone-record\n- Type: task\n", encoding="utf-8")

        def look():
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = run_check(root, False, base_board=str(base))
            return sorted(str(p.relative_to(root)) for p in candidate_files(root)), code, out.getvalue()

        without = look()
        (root / ".gradle" / "caches").mkdir(parents=True)
        (root / ".gradle" / "caches" / "notes.txt").write_text("gone-record\n", encoding="utf-8")
        with_folder = look()
        if with_folder[0] != without[0]:
            errors.append(f"the files differ: {without[0]} -> {with_folder[0]}")
        if with_folder[1:] != without[1:]:
            errors.append(f"the result differs: exit {without[1]} -> {with_folder[1]}")
        if "notes.md:1: names `gone-record`" not in without[2]:
            errors.append("the tracked mention was not found, so the case proves nothing")
        if ".gradle" in with_folder[2]:
            errors.append("the untracked .gradle folder was searched")
    print(f"--- a .gradle folder inside a git work tree changes nothing: {'FAIL' if errors else 'ok'}")
    print("".join(f"    SELF-TEST FAIL: {e}\n" for e in errors), end="")
    print(f"check-board git-tree self-test: {1 - bool(errors)}/1 cases passed")
    return int(bool(errors))


def fetch_self_test():
    """The base fetch of a pull_request run, in scratch clones: a full clone stays full (the case of CI's
    variables set by hand in a real clone), a shallow checkout (CI's) stays shallow. Returns the number of failures."""
    def git(cwd, *args):
        return subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.invalid", "-c", "init.defaultBranch=main",
                               "-C", str(cwd), *args], capture_output=True, text=True)
    failures = 0
    with tempfile.TemporaryDirectory() as tmp:
        origin = Path(tmp) / "origin"
        origin.mkdir()
        git(origin, "init", "-q")
        for name in ("one", "two", "three"):
            git(origin, "commit", "-q", "--allow-empty", "-m", name)
        for label, flags, want_shallow in (("full clone, base fetched, stays full", [], False),
                                           ("shallow checkout, base fetched, stays shallow", ["--depth=1"], True)):
            clone = Path(tmp) / label.split(",")[0].replace(" ", "-")
            subprocess.run(["git", "clone", "-q", *flags, f"file://{origin}", str(clone)], capture_output=True)
            git(origin, "commit", "-q", "--allow-empty", "-m", "later " + label)
            before = git(clone, "rev-list", "--count", "HEAD").stdout.strip()
            fetch = fetch_base_branch(clone, "main")
            after = git(clone, "rev-list", "--count", "HEAD").stdout.strip()
            tip = git(clone, "rev-parse", "FETCH_HEAD").stdout.strip()
            want_tip = git(origin, "rev-parse", "HEAD").stdout.strip()
            errors = []
            if fetch.returncode != 0:
                errors.append("fetch failed: " + fetch.stderr.strip())
            if is_shallow(clone) != want_shallow:
                errors.append(f"is-shallow is {not want_shallow}, expected {want_shallow}")
            if before != after:
                errors.append(f"HEAD history changed from {before} to {after} commits")
            if tip != want_tip:
                errors.append("FETCH_HEAD is not the origin's tip")
            print(f"--- base fetch: {label}: {'FAIL' if errors else 'ok'}")
            print("".join(f"    SELF-TEST FAIL: {e}\n" for e in errors), end="")
            failures += bool(errors)
    print(f"check-board base-fetch self-test: {2 - failures}/2 cases passed")
    return failures


def main(argv):
    script_dir = Path(__file__).resolve().parent
    root = script_dir.parent
    want_next = False
    base = None
    base_board = None
    auto_base = True  # the base branch is fetched in a pull_request run only for the repo itself, not for --root
    args = list(argv)
    while args:
        arg = args.pop(0)
        if arg == "--next":
            want_next = True
        elif arg == "--self-test":
            return self_test(script_dir)
        elif arg == "--base" and args:
            base = args.pop(0)
        elif arg == "--base-board" and args:
            base_board = args.pop(0)
        elif arg == "--root" and args:
            root = Path(args.pop(0)).resolve()
            auto_base = False
        else:
            print(f"usage: check-board.sh [--next] [--self-test] [--root <dir>] [--base <rev>] (got '{arg}')",
                  file=sys.stderr)
            return 2
    return run_check(root, want_next, base, base_board, auto_base)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
