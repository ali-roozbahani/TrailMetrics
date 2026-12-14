"""Every rule sentence of the start commit is still there. Run through scripts/checks/parity/rule-ledger.sh (usage, exit codes).

The rule words and the split into sentences are the start commit's own: its scripts/check-skill-rule-changes.py is loaded
from git, not copied here. That script judges single removed lines; here the lines of a paragraph or of a list item are
joined first, because a rule wraps: the part after the break often has no rule word of its own, and a change of it would
be missed (`unless the task's Scope` / `names it`).
"""

import argparse
import importlib.util
import os
import re
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import parity_lib as lib  # noqa: E402
from parity_lib import ParityError, git  # noqa: E402

AGENTS = ".claude/agents/"


def load_rules(root, start, work):
    """The rule-change script of the start commit, as a module."""
    path = work / "start_rules.py"
    path.write_bytes(lib.git_bytes(root, "show", f"{start}:{lib.RULE_CHANGES}"))
    spec = importlib.util.spec_from_file_location("start_rules", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    for name in ("covered", "sentences", "has_rule_word", "LIST_MARKER"):
        if not hasattr(module, name):
            raise ParityError(f"{lib.RULE_CHANGES} at {start[:12]} has no {name}: its rules cannot be used")
    return module


def is_ledger_file(rules, name):
    return rules.covered(name) or (name.startswith(AGENTS) and name.endswith(".md"))


FENCE = re.compile(r"\s*(```|~~~)")
OWN_LINE = re.compile(r"\s*(#{1,6}\s|\||---\s*$)")   # a heading, a table row, a rule or the edge of the front matter


def blocks(rules, text):
    """[(line number, line), ...] per block: a paragraph or a list item with its wrapped lines. A heading, a table row and a
    line of a code block are blocks of their own; an empty line and a list marker start a new one."""
    found, current, fenced = [], [], False

    def close():
        nonlocal current
        if current:
            found.append(current)
        current = []

    for number, line in enumerate(text.split("\n"), 1):
        fence = FENCE.match(line) is not None
        if fence or fenced or OWN_LINE.match(line):
            close()
            found.append([(number, line)])
            fenced = fenced != fence
            continue
        words = line.split()
        if not words or rules.LIST_MARKER.fullmatch(words[0]):
            close()
        if words:
            current.append((number, line))
    close()
    return found


def block_sentences(rules, block):
    """[(line its first word is on, words)]: the start commit's split, on the joined lines."""
    numbers = [number for number, line in block for _ in line.split()]
    sentences = rules.sentences(" ".join(line for _, line in block))
    at = len(numbers) - sum(len(words) for words in sentences)   # a leading list marker is in no sentence
    found = []
    for words in sentences:
        found.append((numbers[at], words))
        at += len(words)
    return found


def rule_sentences(rules, root, start):
    """[(file, line, words)] of the start commit. A binary file has no sentences and is an error, not a pass."""
    found = []
    for raw in lib.git_bytes(root, "ls-tree", "-r", "--name-only", "-z", start).split(b"\0"):
        name = os.fsdecode(raw)
        if not name or not is_ledger_file(rules, name):
            continue
        content = lib.git_bytes(root, "show", f"{start}:{name}")
        if b"\0" in content:
            raise ParityError(f"{name} is a binary file at {start[:12]}: its rules cannot be read")
        for block in blocks(rules, content.decode("utf-8", "replace")):
            found += [(name, number, words) for number, words in block_sentences(rules, block) if rules.has_rule_word(" ".join(words))]
    return found


def haystacks(rules, tree):
    """The words of each file of the working tree, each word between line breaks, so only whole words are found."""
    texts = {}
    for name in lib.working_files(tree):
        path = Path(tree) / name
        if is_ledger_file(rules, name) and path.is_file():
            texts[name] = joined(path.read_bytes().decode("utf-8", "replace").split())
    return texts


def joined(words):
    return "\n" + "\n".join(words) + "\n"


def read_renames(path):
    pairs = []
    for line in lib.read_list(path):
        old, tab, new = line.partition("\t")
        if not tab or not old:
            raise ParityError(f"{path}: not <old><TAB><new>: {line}")
        pairs.append((old, new))
    return pairs


def renamed(words, pairs):
    text = " ".join(words)
    for old, new in pairs:
        text = text.replace(old, new)
    return text.split()


def main(argv):
    parser = argparse.ArgumentParser(prog="scripts/checks/parity/rule-ledger.sh", allow_abbrev=False)
    parser.add_argument("start")
    parser.add_argument("--renames", default=None)
    parser.add_argument("--root", default=None)
    args = parser.parse_args(argv)
    root = Path(args.root).resolve() if args.root else lib.repo_root(__file__)
    try:
        start = lib.resolve_commit(root, args.start)
        pairs = read_renames(args.renames) if args.renames else []
        with lib.Scratch() as work:
            rules = load_rules(root, start, work)
            old = rule_sentences(rules, root, start)
            texts = haystacks(rules, root)
        if not old or not texts:
            raise ParityError(f"{len(old)} rule sentences at {start[:12]} and {len(texts)} files now: nothing to compare")
        lost = 0
        everything = list(texts.values())
        for name, line, words in old:
            if any(joined(words) in text for text in everything):
                continue
            new = renamed(words, pairs)
            if new != words and new and any(joined(new) in text for text in everything):
                print(f"RENAMED {name}:{line}: {' '.join(words)}  ->  {' '.join(new)}")
                continue
            lost += 1
            print(f"LOST {name}:{line}: {' '.join(words)}")
    except (ParityError, OSError, SyntaxError) as error:
        print(f"ERROR {error}", file=sys.stderr)
        return 2
    print(f"LEDGER {len(old) - lost} found, {lost} lost of {len(old)}")
    return 1 if lost else 0


# --- self-test --------------------------------------------------------------------------------------------------------

def self_test():
    import contextlib
    import io
    failed = []

    def check(name, ok, detail=""):
        print(f"{'ok  ' if ok else '!! FAIL'} {name}")
        if not ok:
            failed.append(name)
            print("".join(f"!!      {line}\n" for line in detail.splitlines()[-12:]), end="")

    skill, other, agent = ".claude/skills/one/SKILL.md", ".claude/skills/two/topic.md", ".claude/agents/worker.md"
    base = {
        skill: "# One\n\n- Never push to `main`. The branch is short.\n- You must run the gate\n  before a push, and only then.\n",
        "CLAUDE.md": "Always ask `tm-old` first.\n",
        "app/CLAUDE.md": "At most two attempts.\n",
        agent: "Do not start another agent.\n",
        "README.md": "Never read this file for rules.\n",
    }
    with lib.Scratch() as work:
        own = lib.repo_root(__file__) / lib.RULE_CHANGES

        def run(name, changes, *extra, start_files=None):
            repo = lib.init_repo(work / name)
            files = dict(base, **(start_files or {}))
            files[lib.RULE_CHANGES] = own.read_text(encoding="utf-8")
            for path, text in files.items():
                (repo / path).parent.mkdir(parents=True, exist_ok=True)
                (repo / path).write_text(text, encoding="utf-8")
            start = lib.commit_all(repo, "start")
            for path, text in changes.items():
                (repo / path).parent.mkdir(parents=True, exist_ok=True)
                if text is None:
                    (repo / path).unlink()
                else:
                    (repo / path).write_text(text, encoding="utf-8")
            out, err = io.StringIO(), io.StringIO()
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                code = main([start, "--root", str(repo), *extra])
            return code, out.getvalue() + err.getvalue()

        code, out = run("same", {})
        check("an unchanged tree loses nothing", code == 0 and out == "LEDGER 5 found, 0 lost of 5\n", out)
        moved = {skill: "# One\n\nSee two.\n", other: "Never push to\n`main`. It moved. You must run the gate before a push,\nand only then.\n"}
        code, out = run("moved", moved)
        check("a sentence may move to another file and wrap elsewhere", code == 0 and "0 lost" in out, out)
        code, out = run("reworded", {skill: base[skill].replace("Never push to `main`.", "Avoid a push to `main`.")})
        check("a reworded rule is lost, with its old file and line", code == 1 and f"LOST {skill}:3: Never push to `main`." in out, out)
        code, out = run("elsewhere", {skill: None, "README.md": base[skill]})
        check("a rule outside the skills and CLAUDE.md files does not count", code == 1 and "2 lost of 5" in out, out)
        code, out = run("agent", {agent: "Start no other agent.\n"})
        check("an agent file's rule is covered", code == 1 and f"LOST {agent}:1: Do not start another agent." in out, out)
        code, out = run("wrapped-tail", {skill: base[skill].replace("before a push, and", "before a release, and")})
        check("a change in the wrapped part of a rule is a loss", code == 1 and f"LOST {skill}:4: You must run the gate before a push," in out, out)
        code, out = run("no-rule-word-in-tail", {"docs/CLAUDE.md": "Never add a library unless the task\n  does not forbid it. Then go on.\n"}, start_files={"docs/CLAUDE.md": "Never add a library unless the task\n  names it. Then go on.\n"})
        check("the part without a rule word on its line is covered", code == 1 and "LOST docs/CLAUDE.md:1: Never add a library unless the task names it." in out, out)
        code, out = run("blocks", {}, start_files={"docs/CLAUDE.md": "# Never a title\nNever one.\n\n| a | never b |\n| c | d |\n```\n# never in code\nls\n```\n- at most two\n- three\n"})
        check("headings, table rows, code lines and list items are sentences of their own", code == 0 and "LEDGER 10 found, 0 lost of 10" in out, out)
        code, out = run("part-of-word", {"app/CLAUDE.md": "At most two attempts.x\n"})
        check("words are compared whole", code == 1 and "LOST app/CLAUDE.md:1:" in out, out)
        table = work / "renames.txt"
        table.write_text("# old and new names\ntm-old\tnew\n", encoding="utf-8")
        changed = {"CLAUDE.md": "Always ask `new` first.\n"}
        code, out = run("renamed-unlisted", changed)
        check("a renamed word without a table is a loss", code == 1 and "LOST CLAUDE.md:1:" in out, out)
        code, out = run("renamed", changed, "--renames", str(table))
        check("with the table it is listed as renamed", code == 0 and "RENAMED CLAUDE.md:1:" in out and "0 lost" in out, out)
        (work / "bad.txt").write_text("no tab here\n", encoding="utf-8")
        code, out = run("bad-table", {}, "--renames", str(work / "bad.txt"))
        check("a malformed table is exit 2", code == 2, out)
        code = main_quiet(["no-such-commit", "--root", str(work / "same")])
        check("an unknown start commit is exit 2", code == 2)
    print(f"rule-ledger self-test: {'all passed' if not failed else f'{len(failed)} FAILED'}")
    return 1 if failed else 0


def main_quiet(argv):
    import contextlib
    import io
    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
        return main(argv)


if __name__ == "__main__":
    sys.exit(self_test() if sys.argv[1:] == ["--self-test"] else main(sys.argv[1:]))
