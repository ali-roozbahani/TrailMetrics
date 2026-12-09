#!/usr/bin/env python3
"""iOS (Swift) package coverage: the logic-file line coverage of each package against its floor in
config/ios-package-coverage-floors.properties, and the ratchet of that file (floors only go up).

Run through scripts/check-ios-coverage.sh (the entry point). Standard library only, so it runs on
the stock python3 of macOS and ubuntu-latest without installing anything.

  check-ios-coverage.sh [--repo <dir>] --base <ref>                 the floors file against <ref>
  check-ios-coverage.sh [--repo <dir>] --results <dir> [<Package>...]   coverage against the floors
  check-ios-coverage.sh --self-test                                  run the fixtures

A package is every iosApp/Packages/<Name>/ with a Package.swift and a Tests/ directory (the gate's
and CI's package test steps test exactly those).

The floors file: `<Package>=<integer>` (0 to 100, no leading zeros) for every package, and at most
one `exclude.<Package>=<path>,<path>...` per package: the files left out of the count (the SwiftUI
view files, which only the app's UI tests reach; docs/quality/ios-coverage.md), each a path
relative to the package's directory. Blank lines and `#` comments are ignored; spaces or tabs
around `=` and after a comma are allowed; anything else fails.

--base (no Xcode; the gate in every classification, CI's tooling job): fails on an invalid file, a
package without a floor, a floor or an exclude line without a package, an excluded path that is not
a file of the working tree, and a floor lower than on <ref>. A base without the file passes (every
floor is new). Each excluded path that is new or gone against the base is printed on its own line,
so a review sees a file enter or leave the count.

--results (after the package tests; the gate and CI's ios-build job): <dir>/<Name>.json is
`xcrun xccov view --report --json` of the package's result bundle. The package's coverage is the
sum of coveredLines and executableLines over the files of the report's target named <Name>, minus
the excluded files. It reads the report's JSON fields only, never text a compiler or Xcode prints.
Prints one line per package (its numbers and its floor) on every run. Fails when a package is under
its floor, its report is missing or has no target <Name>, a report file is outside the package, the
logic files have no executable line, or a named package does not exist. With package names, only
those are checked (a test-only gate run); without, every package.

Exit 0 pass (a report on stdout), 1 a violation (messages on stderr, the report on stdout), 2 a
usage, git or file error, which callers treat as a failure, never as a pass.
"""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

USAGE = ("usage: check-ios-coverage.sh [--repo <dir>] --base <ref> | "
         "[--repo <dir>] --results <dir> [<Package>...] | --self-test")

FLOORS_FILE = "config/ios-package-coverage-floors.properties"
PACKAGES_DIR = "iosApp/Packages"

ENTRY_RE = re.compile(r"((?:exclude\.)?[A-Za-z][A-Za-z0-9_-]*)[ \t]*=[ \t]*(.*?)[ \t]*")
VALUE_RE = re.compile(r"0|[1-9][0-9]?|100")
PATH_RE = re.compile(r"[A-Za-z0-9_+.-]+(?:/[A-Za-z0-9_+.-]+)*")


class UsageError(Exception):
    pass


class Violation(Exception):
    def __init__(self, problems):
        super().__init__("; ".join(problems))
        self.problems = problems


class ViolationWithReport(Violation):
    """A violation whose report (the numbers) is still printed on stdout."""

    def __init__(self, problems, report):
        super().__init__(problems)
        self.report = report


def parse_floors(data, where):
    """({package: floor}, {package: [paths]}) from the bytes of a floors file, or raises Violation."""
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError:
        raise Violation([f"{where}: not valid UTF-8"])
    floors, excludes, problems = {}, {}, []
    for number, line in enumerate(text.split("\n"), start=1):
        line = line[:-1] if line.endswith("\r") else line
        if not line.strip() or line.startswith("#"):
            continue
        match = ENTRY_RE.fullmatch(line)
        if not match:
            problems.append(f"{where}, line {number}: unknown syntax {line!r} (expected "
                            "`<Package>=<integer>`, `exclude.<Package>=<path>,...` or a `#` comment)")
            continue
        key, value = match.group(1), match.group(2)
        if key.startswith("exclude."):
            package = key[len("exclude."):]
            paths = [p.strip() for p in value.split(",")]
            bad = [p for p in paths if not PATH_RE.fullmatch(p) or ".." in p.split("/")]
            if not value or bad:
                problems.append(f"{where}, line {number}: `{key}` has an empty or invalid path "
                                f"{bad[0] if bad else ''!r} (a path relative to the package)")
            elif package in excludes:
                problems.append(f"{where}, line {number}: a second `{key}` line")
            elif len(set(paths)) != len(paths):
                problems.append(f"{where}, line {number}: `{key}` names a path twice")
            else:
                excludes[package] = paths
        elif not value:
            problems.append(f"{where}, line {number}: `{key}` has a blank value")
        elif not VALUE_RE.fullmatch(value):
            problems.append(f"{where}, line {number}: `{key}` is {value!r}, not an integer from 0 to 100")
        elif key in floors:
            problems.append(f"{where}, line {number}: duplicate key `{key}`")
        else:
            floors[key] = int(value)
    if problems:
        raise Violation(problems)
    return floors, excludes


def packages(repo):
    root = Path(repo) / PACKAGES_DIR
    if not root.is_dir():
        return []
    return sorted(p.name for p in root.iterdir()
                  if (p / "Package.swift").is_file() and (p / "Tests").is_dir())


def read_floors(repo):
    path = Path(repo) / FLOORS_FILE
    if not path.is_file():
        raise Violation([f"{FLOORS_FILE} is missing in the working tree"])
    return parse_floors(path.read_bytes(), FLOORS_FILE)


def entry_problems(repo, floors, excludes):
    found, problems = packages(repo), []
    for name in found:
        if name not in floors:
            problems.append(f"package {name} has Tests/ but no floor `{name}=` in {FLOORS_FILE}")
    for name in sorted(floors):
        if name not in found:
            problems.append(f"floor `{name}` in {FLOORS_FILE} has no package "
                            f"({PACKAGES_DIR}/{name}/ with Package.swift and Tests/)")
    for name in sorted(excludes):
        if name not in floors:
            problems.append(f"`exclude.{name}` in {FLOORS_FILE} has no floor `{name}=`")
            continue
        for rel in excludes[name]:
            if not (Path(repo) / PACKAGES_DIR / name / rel).is_file():
                problems.append(f"`exclude.{name}` names {rel}, which is not a file of "
                                f"{PACKAGES_DIR}/{name}/")
    return problems


def git(repo, args):
    result = subprocess.run(["git", "-C", str(repo), "--literal-pathspecs"] + args, capture_output=True)
    if result.returncode != 0:
        message = result.stderr.decode("utf-8", "replace").strip().splitlines()
        raise UsageError(f"git {args[0]} failed: {message[0] if message else 'no message'}")
    return result.stdout


def check_base(repo, ref):
    result = subprocess.run(["git", "-C", str(repo), "rev-parse", "--verify", "--quiet",
                             "--end-of-options", f"{ref}^{{commit}}"], capture_output=True)
    if result.returncode != 0:
        raise UsageError(f"'{ref}' is not a commit in {repo}")
    sha = result.stdout.decode().strip()
    floors, excludes = read_floors(repo)
    problems = entry_problems(repo, floors, excludes)
    on_base = git(repo, ["ls-tree", "--name-only", sha, "--", FLOORS_FILE]).strip()
    if on_base:
        base_floors, base_excludes = parse_floors(
            git(repo, ["cat-file", "blob", f"{sha}:{FLOORS_FILE}"]), f"{FLOORS_FILE} at {ref}")
        report = [f"base floors: {FLOORS_FILE} at {ref}"]
    else:
        base_floors, base_excludes = {}, {}
        report = [f"base floors: none ({ref} has no {FLOORS_FILE}; every floor is new)"]
    for name in sorted(set(base_floors) | set(floors)):
        old, new = base_floors.get(name), floors.get(name)
        if old is None:
            report.append(f"  {name}: new, {new}")
        elif new is None:
            if name in packages(repo):
                problems.append(f"{name}: floor {old} (base) removed while the package still has Tests/")
            else:
                report.append(f"  {name}: {old} on the base, gone with its package")
        elif new < old:
            problems.append(f"{name}: floor lowered from {old} (base) to {new} (new)")
        else:
            report.append(f"  {name}: {old} -> {new} ({'equal' if new == old else 'raised'})")
    for name in sorted(set(base_excludes) | set(excludes)):
        old, new = set(base_excludes.get(name, [])), set(excludes.get(name, []))
        report += [f"  exclude.{name}: + {rel} (left out of the count from now on)" for rel in sorted(new - old)]
        report += [f"  exclude.{name}: - {rel} (counted from now on, or gone)" for rel in sorted(old - new)]
    report.append(f"ios coverage floors: {'FAILED' if problems else 'ok'} ({len(floors)} packages, "
                  f"{sum(len(v) for v in excludes.values())} excluded files)")
    if problems:
        raise ViolationWithReport(problems, report)
    return report


def package_coverage(results, name, excluded):
    """(covered, executable, excluded covered, excluded executable) of the package's report."""
    path = Path(results) / f"{name}.json"
    if not path.is_file():
        raise Violation([f"{name}: no coverage report {path}"])
    try:
        report = json.loads(path.read_bytes())
        targets = [t for t in report["targets"] if t.get("name") == name]
    except (ValueError, KeyError, TypeError, AttributeError) as error:
        raise Violation([f"{name}: {path} is not an xccov JSON report ({error})"])
    if len(targets) != 1:
        raise Violation([f"{name}: {path} has {len(targets)} targets named {name}, expected 1"])
    marker = f"/{PACKAGES_DIR}/{name}/"
    counts, problems = [0, 0, 0, 0], []
    for item in targets[0].get("files", []):
        try:
            file_path, covered, executable = item["path"], int(item["coveredLines"]), int(item["executableLines"])
        except (KeyError, TypeError, ValueError) as error:
            raise Violation([f"{name}: a file entry of {path} lacks a field ({error})"])
        if marker not in file_path:
            problems.append(f"{name}: report file {file_path} is outside {PACKAGES_DIR}/{name}/")
            continue
        rel = file_path.split(marker, 1)[1]
        offset = 2 if rel in excluded else 0
        counts[offset] += covered
        counts[offset + 1] += executable
    if problems:
        raise Violation(problems)
    return tuple(counts)


def check_results(repo, results, names):
    floors, excludes = read_floors(repo)
    problems = entry_problems(repo, floors, excludes)
    found = packages(repo)
    for name in names:
        if name not in found:
            raise UsageError(f"package {name} is not a package with Tests/ under {PACKAGES_DIR}/")
    report = [f"ios coverage (logic files, line coverage; floors: {FLOORS_FILE}; results: {results})"]
    for name in names or found:
        floor = floors.get(name)
        if floor is None:
            continue
        excluded = set(excludes.get(name, []))
        try:
            covered, executable, ex_covered, ex_executable = package_coverage(results, name, excluded)
        except Violation as violation:
            problems += violation.problems
            report.append(f"  {name:<14} no result  floor {floor}  FAILED")
            continue
        if executable == 0:
            problems.append(f"{name}: no executable line in its logic files")
            report.append(f"  {name:<14} 0/0  floor {floor}  FAILED")
            continue
        ok = covered * 100 >= floor * executable
        percent = covered * 100.0 / executable
        report.append(f"  {name:<14} {covered}/{executable} = {percent:.1f} %  floor {floor}  "
                      f"{'ok' if ok else 'UNDER'}  ({len(excluded)} excluded files: "
                      f"{ex_covered}/{ex_executable} lines)")
        if not ok:
            problems.append(f"{name}: logic coverage {percent:.1f} % ({covered}/{executable}) is under "
                            f"its floor {floor}")
    report.append(f"ios coverage: {'FAILED' if problems else 'ok'}")
    if problems:
        raise ViolationWithReport(problems, report)
    return report


# --- self-test ------------------------------------------------------------------------------

FIXTURES = "check-ios-coverage-fixtures"


def write_tree(repo, tree):
    """Fixture trees spell Package.swift as Package.swift.fixture, so no tool takes them for a
    package; an empty directory is kept with a `.keep` file."""
    for child in repo.iterdir():
        if child.name != ".git":
            shutil.rmtree(child) if child.is_dir() else child.unlink()
    if tree.is_dir():
        for src in sorted(p for p in tree.rglob("*") if p.is_file()):
            rel = src.relative_to(tree)
            if rel.name == "Package.swift.fixture":
                rel = rel.with_name("Package.swift")
            dst = repo / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            dst.write_bytes(src.read_bytes())


def self_git(repo, *args):
    subprocess.run(["git", "-C", str(repo), "-c", "user.name=self-test",
                    "-c", "user.email=self-test@example.invalid", "-c", "commit.gpgsign=false",
                    "-c", "core.hooksPath=/dev/null", "-c", "gc.auto=0"] + list(args),
                   check=True, capture_output=True)


def run_fixture(entry, fixture):
    """`base/` (committed) and `head/` (the working tree) trees, `results/` (the --results
    directory; in its JSON, `@PKG@` stands for <repo>/iosApp/Packages), and `expect`: `exit: N`,
    `args: ...` (BASE is the base commit, RESULTS the results directory), and any number of
    `stdout:`, `stderr:` and `absent:` lines."""
    expect = {"exit": None, "stdout": [], "stderr": [], "absent": [], "args": "--base BASE"}
    for line in (fixture / "expect").read_text(encoding="utf-8").splitlines():
        key, _, value = line.partition(": ")
        if key == "exit":
            expect["exit"] = int(value)
        elif key in ("stdout", "stderr", "absent"):
            expect[key].append(value)
        elif key == "args":
            expect["args"] = value
        elif line.strip():
            raise ValueError(f"{fixture.name}/expect: unknown line '{line}'")
    if expect["exit"] is None:
        raise ValueError(f"{fixture.name}/expect: no 'exit:' line")
    tmp = tempfile.mkdtemp(prefix="tm-ios-coverage-")
    try:
        repo = Path(tmp) / "repo"
        results = Path(tmp) / "results"
        repo.mkdir()
        results.mkdir()
        self_git(repo, "init", "-q")
        write_tree(repo, fixture / "base")
        self_git(repo, "add", "-A")
        self_git(repo, "commit", "-q", "--allow-empty", "-m", "base")
        sha = subprocess.run(["git", "-C", str(repo), "rev-parse", "HEAD"], check=True,
                             capture_output=True, text=True).stdout.strip()
        write_tree(repo, fixture / "head")
        if (fixture / "results").is_dir():
            for src in (fixture / "results").iterdir():
                text = src.read_text(encoding="utf-8").replace("@PKG@", str(repo / PACKAGES_DIR))
                (results / src.name).write_text(text, encoding="utf-8")
        args = [sha if a == "BASE" else str(results) if a == "RESULTS" else a
                for a in expect["args"].split()]
        result = subprocess.run(["bash", str(entry), "--repo", str(repo)] + args,
                                capture_output=True, text=True, env=dict(os.environ, LC_ALL="C"))
        out = result.stdout.replace(sha, "<base>").replace(tmp, "<tmp>")
        err = result.stderr.replace(sha, "<base>").replace(tmp, "<tmp>")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    errors = []
    if result.returncode != expect["exit"]:
        errors.append(f"exit {result.returncode}, expected {expect['exit']}")
    errors += [f"stdout is missing: {s}" for s in expect["stdout"] if s not in out]
    errors += [f"stderr is missing: {s}" for s in expect["stderr"] if s not in err]
    errors += [f"output contains: {s}" for s in expect["absent"] if s in out + err]
    return errors, result.returncode, out + err


def self_test(script_dir):
    fixtures = script_dir / FIXTURES
    entry = script_dir / "check-ios-coverage.sh"
    print(f"--- fixtures ({FIXTURES}/, scripts/check-ios-coverage.sh in a temporary git repo)")
    cases = sorted(p for p in fixtures.iterdir() if p.is_dir()) if fixtures.is_dir() else []
    failed = 0
    for fixture in cases:
        try:
            errors, code, output = run_fixture(entry, fixture)
        except (OSError, ValueError, subprocess.CalledProcessError) as error:
            errors, code, output = [f"fixture error: {error}"], "-", ""
        failed += bool(errors)
        print(f"    {'FAIL' if errors else 'ok  '} {fixture.name}: exit {code}")
        print("".join(f"         | {line}\n" for line in output.splitlines()), end="")
        print("".join(f"         SELF-TEST FAIL: {e}\n" for e in errors), end="")
    total = len(cases)
    if not cases:
        total, failed = 1, 1
        print(f"    FAIL no fixtures found in {fixtures}")
    print(f"check-ios-coverage self-test: {total - failed}/{total} cases passed")
    return 1 if failed else 0


def main(argv):
    script_dir = Path(__file__).resolve().parent
    if argv == ["--self-test"]:
        return self_test(script_dir)
    repo, ref, results, args = Path.cwd(), None, None, list(argv)
    try:
        while args and args[0] in ("--repo", "--base", "--results"):
            option = args.pop(0)
            if not args or not args[0] or args[0].startswith("-"):
                raise UsageError(f"{option} needs a value")
            value = args.pop(0)
            if option == "--repo":
                repo = Path(value)
            elif option == "--base":
                ref = value
            else:
                results = value
        if (ref is None) == (results is None) or (ref is not None and args):
            raise UsageError(f"{USAGE} (got {' '.join(argv) or 'no arguments'})")
        bad = [a for a in args if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_-]*", a)]
        if bad:
            raise UsageError(f"not a package name: {bad[0]!r}")
        if results is not None and not Path(results).is_dir():
            raise UsageError(f"--results {results} is not a directory")
        report = check_base(repo, ref) if ref is not None else check_results(repo, results, args)
    except UsageError as error:
        print(f"check-ios-coverage: {error}", file=sys.stderr)
        return 2
    except Violation as violation:
        if isinstance(violation, ViolationWithReport):
            print("\n".join(violation.report))
        for problem in violation.problems:
            print(f"check-ios-coverage: {problem}", file=sys.stderr)
        return 1
    print("\n".join(report))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
