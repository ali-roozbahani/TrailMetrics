"""The start commit's push hooks and the working tree's push hooks judge the same command. Run through
scripts/checks/parity/start-hooks.sh (usage, exit codes)."""

import argparse
import json
import os
import sys
import tarfile
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import parity_lib as lib  # noqa: E402
from parity_lib import ParityError, git  # noqa: E402
from start_gate import extract  # noqa: E402

HOOKS = (lib.PUSH_HOOK, lib.REVIEW_HOOK)


def ask(scripts, hook, want, label, text, cwd, work):
    """One hook's answer to the input: (exit code, message). The content of the script bash ran has to be `want`."""
    folder = work / f"witness-{label}-{Path(hook).stem}"
    folder.mkdir()
    witness = lib.Witness(folder, [Path(hook).name])
    env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
    env.update(witness.env(), GIT_OPTIONAL_LOCKS="0", PYTHONDONTWRITEBYTECODE="1")
    done = lib.run(["bash", scripts / hook], env=env, cwd=cwd, stdin=text, timeout=120)
    starts = witness.starts()
    if not starts:
        raise ParityError(f"{label} {Path(hook).name}: nothing is known about the script that answered")
    if starts[-1][1] != want:
        raise ParityError(f"{label} {Path(hook).name}: another version answered: the content {starts[-1][1][:12]} of "
                          f"{starts[-1][2]}, not {want[:12]}")
    if done.code not in (0, 2) or (done.code == 2 and not done.err.strip()):
        raise ParityError(f"{label} {Path(hook).name}: exit {done.code} is no hook answer: {lib.short(done.err)}")
    message = lib.normalise(done.err + done.out, [(Path(scripts) / "scripts", "<scripts>")]).strip()
    print(f"{label} {Path(hook).name} (content {want[:12]}): exit {done.code}, {'block' if done.code else 'no objection'}")
    print("".join(f"    {line}\n" for line in message.splitlines()), end="")
    return done.code, message


def main(argv):
    parser = argparse.ArgumentParser(prog="scripts/checks/parity/start-hooks.sh", allow_abbrev=False)
    parser.add_argument("start")
    parser.add_argument("--cwd", default=None)
    command = parser.add_mutually_exclusive_group(required=True)
    command.add_argument("--command")
    command.add_argument("--command-file")
    parser.add_argument("--expect", choices=["allow", "block"], default=None)
    parser.add_argument("--root", default=None)
    args = parser.parse_args(argv)
    root = Path(args.root).resolve() if args.root else lib.repo_root(__file__)
    start = head = "unknown"
    answer, code = "differ", 2
    try:
        start = lib.resolve_commit(root, args.start)
        cwd = Path(args.cwd or root).resolve()
        head = git(cwd, "rev-parse", "HEAD")
        text = args.command if args.command is not None else Path(args.command_file).read_text(encoding="utf-8").rstrip("\n")
        if not text.strip():
            raise ParityError("the command is empty")
        data = json.dumps({"hook_event_name": "PreToolUse", "tool_name": "Bash", "tool_input": {"command": text}, "cwd": str(cwd)})
        with lib.Scratch() as work:
            old = work / "start"
            extract(root, start, "scripts", old / "scripts", strip=True)
            if lib.git_ok(root, "cat-file", "-e", f"{start}:{lib.SETTINGS_DIR}"):
                extract(root, start, lib.SETTINGS_DIR, old, strip=False)
            before = [ask(old, hook, git(root, "rev-parse", f"{start}:{hook}"), "start", data, cwd, work) for hook in HOOKS]
            after = [ask(root, hook, lib.content_hash(root / hook), "current", data, cwd, work) for hook in HOOKS]
        if before == after:
            answer = "block" if any(exit_code for exit_code, _ in before) else "allow"
            code = 0
            if args.expect and args.expect != answer:
                print(f"expected {args.expect}, both versions answer {answer}")
                code = 1
        else:
            code = 1
            for hook, one, two in zip(HOOKS, before, after):
                if one != two:
                    print(f"DIFFERENT {Path(hook).name}: exit {one[0]} and {two[0]}; {lib.first_difference(one[1], two[1])}")
    except (ParityError, OSError, tarfile.TarError, UnicodeDecodeError) as error:
        print(f"ERROR {error}")
        answer, code = "differ", 2
    print(f"START_HOOKS {answer} START {start} HEAD {head}")
    return code


# --- self-test --------------------------------------------------------------------------------------------------------

FAKE_HOOK = """#!/usr/bin/env bash
# @VERSION@ hook of the self-test
input="$(cat)"
case "$input" in
    *push*) [ "@PUSH@" = allow ] || { echo "Blocked: the @RULE@ rule" >&2; exit 2; } ;;
esac
exit 0
"""


def self_test():
    import contextlib
    import io
    failed = []

    def check(name, ok, detail=""):
        print(f"{'ok  ' if ok else '!! FAIL'} {name}")
        if not ok:
            failed.append(name)
            print("".join(f"!!      {line}\n" for line in detail.splitlines()[-12:]), end="")

    def hook(version, push="block", rule="old"):
        return FAKE_HOOK.replace("@VERSION@", version).replace("@PUSH@", push).replace("@RULE@", rule)

    with lib.Scratch() as work:
        def project(name, old, new):
            repo = lib.init_repo(work / name)
            for path in HOOKS:
                lib.write_executable(repo / path, old)
            start = lib.commit_all(repo, "old")
            lib.write_executable(repo / HOOKS[0], new)
            return repo, start

        def run(repo, start, *extra):
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = main([start, "--root", str(repo), *extra])
            return code, out.getvalue()

        pushing = ("--command", "git push -u origin x")
        repo, start = project("alike", hook("old"), hook("newer"))
        code, out = run(repo, start, *pushing, "--expect", "block")
        check("both versions block: alike", code == 0 and out.splitlines()[-1].startswith(f"START_HOOKS block START {start} "), out)
        check("each version's own content answered", out.count("(content ") == 4 and len({line.split("content ")[1][:12] for line in out.splitlines() if "(content " in line}) == 2, out)
        code, out = run(repo, start, "--command", "git status", "--expect", "allow")
        check("both versions allow another command", code == 0 and "START_HOOKS allow" in out, out)
        code, out = run(repo, start, *pushing, "--expect", "allow")
        check("another answer than the expected one is exit 1", code == 1 and "START_HOOKS block" in out, out)
        (work / "command.txt").write_text("git push -u origin x\n", encoding="utf-8")
        code, out = run(repo, start, "--command-file", str(work / "command.txt"))
        check("the command can come from a file", code == 0 and "START_HOOKS block" in out, out)
        repo, start = project("lets-through", hook("old"), hook("newer", push="allow"))
        code, out = run(repo, start, *pushing)
        check("a planted newer version that lets the push through is found", code == 1 and "START_HOOKS differ" in out and "DIFFERENT block-git-push.sh: exit 2 and 0" in out, out)
        repo, start = project("message", hook("old"), hook("newer", rule="new"))
        code, out = run(repo, start, *pushing)
        check("another reason is a difference", code == 1 and "START_HOOKS differ" in out, out)
        # A start version that hands over to the newer one gives the newer one's answer under its own name.
        handing_over = f"#!/usr/bin/env bash\nexec bash '{work / 'hands-over' / HOOKS[0]}'\n"
        repo, start = project("hands-over", handing_over, hook("newer"))
        code, out = run(repo, start, *pushing)
        check("a planted newer version that answers for the start one is found", code == 2 and "another version answered" in out, out)
    print(f"start-hooks self-test: {'all passed' if not failed else f'{len(failed)} FAILED'}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(self_test() if sys.argv[1:] == ["--self-test"] else main(sys.argv[1:]))
