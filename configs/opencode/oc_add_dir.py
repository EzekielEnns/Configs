"""Give OpenCode sessions in this project another folder, like Claude Code's /add-dir.

OpenCode has no add-dir; it has project references (named folders it lists to the model and
lets it read). This keeps them in the project's .opencode/opencode.json, which OpenCode
reloads while it runs, so a session already open picks a new one up on its next turn. That
file is git-ignored globally (configs/git.nix). `/add-dir` in OpenCode runs this.

usage: oc-add-dir                 list this project's references
       oc-add-dir PATH [NAME]     add PATH (NAME defaults to its folder name)
       oc-add-dir --rm NAME       remove one
"""

import json
import os
import subprocess
import sys


def project_root():
    out = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    return out.stdout.strip() if out.returncode == 0 else os.getcwd()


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

    if not args:
        for name, ref in refs.items():
            print(f"{name}\t{ref['path'] if isinstance(ref, dict) else ref}")
        if not refs:
            print(f"no references in {root}")
        return 0
    if args[0] in ("-h", "--help"):
        print(__doc__.split("usage:", 1)[1].strip())
        return 0
    if tracked.returncode == 0:
        print(f"{path} is committed in this repo: edit it by hand instead", file=sys.stderr)
        return 1

    if args[0] == "--rm":
        if len(args) < 2 or args[1] not in refs:
            print(f"no reference named {args[1] if len(args) > 1 else '?'}", file=sys.stderr)
            return 1
        del refs[args[1]]
        print(f"removed {args[1]}")
    else:
        target = os.path.realpath(os.path.expanduser(args[0]))
        if not os.path.isdir(target):
            print(f"not a folder: {target}", file=sys.stderr)
            return 1
        name = args[1] if len(args) > 1 else os.path.basename(target)
        refs[name] = {"path": target, "description": f"Folder added with /add-dir ({target})"}
        print(f"added {name} -> {target}")

    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        json.dump(data, f, indent=2)
        f.write("\n")
    return 0


sys.exit(main(sys.argv[1:]))
