"""Give OpenCode sessions in this project another folder, like Claude Code's /add-dir.

OpenCode has no add-dir; it has project references (named folders it lists to the model and
lets it read). This keeps them in the project's .opencode/opencode.json, which OpenCode
reloads while it runs, so a session already open picks a new one up on its next turn. That
file is git-ignored globally (configs/git.nix). Type `!add-dir PATH` in OpenCode.

usage: add-dir                     pick a folder (fuzzy, from zoxide's list) and add it
       add-dir WORDS... [--as NAME]  add a path, or your best zoxide match for WORDS, like `z`
       add-dir --list                this project's references
       add-dir --rm NAME             remove one
"""

import json
import os
import subprocess
import sys
import tempfile


def project_root():
    out = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    return out.stdout.strip() if out.returncode == 0 else os.getcwd()


def pick():
    """zoxide's interactive picker (fzf): here if there's a terminal, else in a Rex pane below."""
    if sys.stdin.isatty():
        out = subprocess.run(["zoxide", "query", "-i"], stdout=subprocess.PIPE, text=True)
        return out.stdout.strip()
    block = os.environ.get("REX_BLOCK")
    if not block:
        return ""
    fd, tmp = tempfile.mkstemp(prefix="add-dir.")
    os.close(fd)
    new = subprocess.run(
        ["rex", "split", "-s", block, "-b", block, "--split=below", "--ratio", "40", "--label", "add-dir",
         "--", "env", f"PATH={os.environ['PATH']}", "sh", "-c", 'zoxide query -i > "$1"', "_", tmp],
        capture_output=True, text=True,
    ).stdout.strip()
    if new:
        subprocess.run(["rex", "wait", "-s", block, new, "--for", "5m"], capture_output=True)
        subprocess.run(["rex", "block", "close", "-s", block, new], capture_output=True)
    with open(tmp) as f:
        chosen = f.read().strip()
    os.unlink(tmp)
    return chosen


def resolve(words):
    """A path that exists as given, else zoxide's best match for the words."""
    target = os.path.expanduser(" ".join(words))
    if os.path.isdir(target):
        return os.path.realpath(target)
    out = subprocess.run(["zoxide", "query", "--", *words], capture_output=True, text=True)
    return out.stdout.strip()


def main(args):
    root = project_root()
    path = os.path.join(root, ".opencode", "opencode.json")
    rel = os.path.relpath(path, root)
    tracked = subprocess.run(["git", "-C", root, "ls-files", "--error-unmatch", rel], capture_output=True)
    data = {}
    if os.path.exists(path):
        with open(path) as f:
            data = json.load(f)
    refs = data.setdefault("references", {})
    rules = data.setdefault("permissions", [])

    def grant(folder, on):
        """OpenCode asks before every tool use outside the project; an added folder is in."""
        rule = {"action": "external_directory", "resource": os.path.join(folder, "*"), "effect": "allow"}
        rules[:] = [r for r in rules if r != rule] + ([rule] if on else [])

    if args[:1] == ["--list"]:
        for name, ref in refs.items():
            print(f"{name}\t{ref['path'] if isinstance(ref, dict) else ref}")
        if not refs:
            print(f"no references in {root}")
        return 0
    if args[:1] in (["-h"], ["--help"]):
        print(__doc__.split("usage:", 1)[1].strip())
        return 0
    if tracked.returncode == 0:
        print(f"{path} is committed in this repo: edit it by hand instead", file=sys.stderr)
        return 1

    if args[:1] == ["--rm"]:
        if len(args) < 2 or args[1] not in refs:
            print(f"no reference named {args[1] if len(args) > 1 else '?'}", file=sys.stderr)
            return 1
        ref = refs.pop(args[1])
        grant(ref["path"] if isinstance(ref, dict) else ref, False)
        print(f"removed {args[1]}")
    else:
        name = None
        if "--as" in args:
            i = args.index("--as")
            name, args = (args[i + 1] if i + 1 < len(args) else None), args[:i] + args[i + 2:]
        elif len(args) == 2 and os.path.isdir(os.path.expanduser(args[0])):
            name, args = args[1], args[:1]  # the old form: PATH NAME
        target = resolve(args) if args else pick()
        if not target:
            print("no folder chosen" if not args else f"no folder matches: {' '.join(args)}", file=sys.stderr)
            return 1
        if not os.path.isdir(target):
            print(f"not a folder: {target}", file=sys.stderr)
            return 1
        name = name or os.path.basename(target)
        refs[name] = {"path": target, "description": f"Folder added with add-dir ({target})"}
        grant(target, True)
        print(f"added {name} -> {target}")

    if not rules:
        del data["permissions"]
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        json.dump(data, f, indent=2)
        f.write("\n")
    return 0


sys.exit(main(sys.argv[1:]))
